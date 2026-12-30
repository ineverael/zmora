import Foundation
import AVFoundation
import SoundAnalysis

// What a sound resembles. The system knows about 300 kinds and works on this device; it is often wrong with short and unusual sounds.
enum Hearing {
    struct Guess:Equatable {let kind:String,sure:Double}
    private final class Notes:NSObject,SNResultsObserving {
        var top:[String:Double] = [:],failure:Error?
        func request(_ request:SNRequest,didProduce result:SNResult) {for c in (result as? SNClassificationResult)?.classifications ?? [] {top[c.identifier] = max(top[c.identifier] ?? 0,c.confidence)}}
        func request(_ request:SNRequest,didFailWithError error:Error) {failure = error}
    }
    static func listen(_ url:URL) async throws->[Guess] {
        try await Task.detached(priority:.userInitiated) {
            let f = try AVAudioFile(forReading:url),form = f.processingFormat,rate = form.sampleRate
            // The first half a minute says enough. A shorter sound than a second gets silence after it, or nothing would be heard at all.
            let read = AVAudioFrameCount(min(Double(f.length),30*rate)),whole = max(read,AVAudioFrameCount(rate*1.05))
            guard read>0,let b = AVAudioPCMBuffer(pcmFormat:form,frameCapacity:whole) else {return []}
            try f.read(into:b,frameCount:read)
            let had = Int(b.frameLength);b.frameLength = whole
            // A quiet recording is made louder, so it does not pass for silence.
            var peak:Float = 0
            for c in 0..<Int(form.channelCount) {guard let p = b.floatChannelData?[c] else {continue};for i in 0..<had {peak = max(peak,abs(p[i]))};for i in had..<Int(whole) {p[i] = 0}}
            guard peak>0.0005 else {return []}
            let k = min(20,0.7/peak);if k>1 {for c in 0..<Int(form.channelCount) {if let p = b.floatChannelData?[c] {for i in 0..<had {p[i] *= k}}}}
            let a = SNAudioStreamAnalyzer(format:form),n = Notes(),r = try SNClassifySoundRequest(classifierIdentifier:.version1)
            r.windowDuration = CMTime(seconds:min(1.5,max(1,Double(whole)/rate-0.05)),preferredTimescale:48000);r.overlapFactor = 0.5
            try a.add(r,withObserver:n);a.analyze(b,atAudioFramePosition:0);a.completeAnalysis()
            if let e = n.failure {throw e}
            return n.top.filter{$0.value>=0.1 && $0.key != "silence"}.sorted{$0.value==$1.value ? $0.key<$1.key:$0.value>$1.value}.prefix(5).map{Guess(kind:$0.key,sure:$0.value)}
        }.value
    }
}

// MARK: for the assistant
extension Extra {
    static let earGuidance = """
     Rozpoznawanie i nazywanie dźwięków: gdy użytkownik prosi, żeby rozpoznać, nazwać albo uporządkować „Moje dźwięki”, wywołaj rozpoznaj_dzwieki, a potem nazwij_dzwieki. Prośba o zmianę nazw jest zgodą, nie pytaj drugi raz. Rozpoznaje telefon, a Ty dostajesz tylko podobieństwa po angielsku. Myli się, zwłaszcza przy krótkich i nietypowych dźwiękach, więc łącz kilka podpowiedzi z długością i z tym, co wiesz o filmie. Dawaj krótkie polskie nazwy, np. „Szczekanie psa”, „Świst krótki”, „Kroki w liściach”, a podobne odróżniaj cechą albo numerem. Gdy najlepsza pewność jest poniżej 0.4, nie zmieniaj nazwy, chyba że użytkownik chce nazwać wszystkie, wtedy daj nazwę ogólną, np. „Krótki stuk”. Na końcu wypisz nowe nazwy i powiedz, które są niepewne. Tak samo możesz nazwać dźwięki dopiero co zapisane przez zapisz_dzwieki: są ostatnie na liście. \
    
    """
    static var earTools:[[String:Any]] {
        func tool(_ n:String,_ t:String,_ p:[String:Any],reads:Bool)->[String:Any] {
            ["name":n,"description":t,"inputSchema":["type":"object","properties":p,"additionalProperties":false] as [String:Any],"annotations":["readOnlyHint":reads,"destructiveHint":false,"openWorldHint":false]]
        }
        let one:[String:Any] = ["type":"string","description":"np. X1"]
        return [
            tool("rozpoznaj_dzwieki","Telefon słucha dźwięków z „Moje dźwięki” i podaje, do czego są podobne, z pewnością od 0 do 1. Nic nie zmienia. Bez pola nagrania słucha wszystkich, najwyżej 60 naraz.",["nagrania":["type":"array","minItems":1,"maxItems":60,"items":one] as [String:Any]],reads:true),
            tool("nazwij_dzwieki","Zmienia nazwy dźwięków w „Moje dźwięki”. Nie zmienia montażu. cofnij: true przywraca nazwy sprzed ostatniej zmiany.",["nazwy":["type":"array","minItems":1,"maxItems":100,"items":["type":"object","properties":["nagranie":one,"nazwa":["type":"string","maxLength":40]],"required":["nagranie","nazwa"],"additionalProperties":false] as [String:Any]] as [String:Any],"cofnij":["type":"boolean"]],reads:false)
        ]
    }
    private static func number(_ raw:Any?,_ count:Int) throws->Int {
        guard let s = raw as? String,s.first=="X" || s.first=="x",let k = Int(s.dropFirst()),(1...max(1,count)).contains(k),count>0 else {throw Failure.message(count==0 ? "Katalog „Moje dźwięki” jest pusty.":"Pole nagranie: od X1 do X\(count).")}
        return k-1
    }
    @MainActor static func hear(_ a:[String:Any],_ host:AssistantHost) async throws->[String:Any] {
        let long = await host.ownSounds();guard !long.isEmpty else {throw Failure.message("Katalog „Moje dźwięki” jest pusty.")}
        var which = Array(long.indices.prefix(60))
        if let raw = a["nagrania"] {
            guard let l = raw as? [Any],(1...60).contains(l.count) else {throw Failure.message("Pole nagrania: od 1 do 60 dźwięków, np. X1.")}
            which = try l.map{try number($0,long.count)}
        }
        let found = try await host.recognise(which)
        return ["wszystkich":long.count,"nagrania":zip(which,found).map{k,g in
            ["nagranie":"X\(k+1)","dlugosc_s":Assistant.round(long[k]),"podobne_do":g.map{["rodzaj":$0.kind,"pewnosc":Assistant.round($0.sure)] as [String:Any]}] as [String:Any]}]
    }
    @MainActor static func name(_ a:[String:Any],_ host:AssistantHost) async throws->Int {
        if let raw = a["cofnij"],try Assistant.yes(raw,"cofnij")==true {
            guard a["nazwy"]==nil else {throw Failure.message("Podaj nazwy albo cofnij, nie oba pola.")}
            return try await host.unname()
        }
        let count = await host.ownSounds().count
        guard let l = a["nazwy"] as? [[String:Any]],(1...100).contains(l.count) else {throw Failure.message("Pole nazwy: od 1 do 100 par nagranie i nazwa.")}
        let all = try l.map{d->(Int,String) in
            let k = try number(d["nagranie"],count),n = Proposal.text(d["nazwa"] as? String ?? "",40).trimmingCharacters(in:.whitespaces)
            guard !n.isEmpty else {throw Failure.message("Nazwa nie może być pusta.")}
            return (k,n)
        }
        guard Set(all.map{$0.0}).count==all.count else {throw Failure.message("Każde nagranie może wystąpić tylko raz.")}
        try await host.name(all);return all.count
    }
}
