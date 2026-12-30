import Foundation

// Single sounds in a longer recording: where they are, how they are cut on the timeline, and how the assistant works with them.
enum Pieces {
    // Places louder than the quiet between them. sense 0...1: with more of it also faint sounds count, and shorter gaps part them.
    static func search(_ peaks:[Float],_ rate:Double,_ from:Double,_ to:Double,_ sense:Double)->[(Double,Double)] {
        let a = max(0,Int(from*rate)),b = min(peaks.count,Int((to*rate).rounded(.up)));guard b-a>2 else {return []}
        let raw = peaks[a..<b].map{20*log10(max(0.0005,Double($0)))}
        let v = raw.indices.map{i in raw[max(0,i-1)...min(raw.count-1,i+1)].max()!},order = v.sorted()
        let low = max(-60,order[order.count/20]),high = order[min(order.count-1,order.count*98/100)]
        guard high > -55 else {return []}
        guard high-low>8 else {return [(from,to)]}
        let line = low+(high-low)*(0.75-0.6*sense),gap = 0.3-0.24*sense
        var out:[(Double,Double)] = [],i = 0
        while i<v.count {
            guard v[i]>line else {i += 1;continue}
            var j = i;while j<v.count,v[j]>line {j += 1}
            let s = from+Double(i)/rate,e = min(to,from+Double(j)/rate)
            if let last = out.last,s-last.1<gap {out[out.count-1].1 = e} else {out.append((s,e))}
            i = j
        }
        out = out.filter{$0.1-$0.0>=0.06}
        // A little air around every sound, never into the next one.
        return out.indices.map{k in
            let before = k==0 ? from:(out[k-1].1+out[k].0)/2,after = k==out.count-1 ? to:(out[k].1+out[k+1].0)/2
            return (max(before,out[k].0-0.03),min(after,out[k].1+0.12))
        }
    }
}
// A part of a file to be saved among the user's own sounds. Without a name it gets the name of its recording and a number.
struct Snippet {let path:String,from:Double,to:Double,speed:Double,name:String?}

extension Project {
    // Every part stays at its moment and what lies between them goes away. Parts are in the sound's own seconds on the timeline.
    mutating func chop(_ id:UUID,_ parts:[(Double,Double)]) throws {
        guard let k = layers.firstIndex(where:{$0.id==id}) else {throw Failure.message(tr("Brak dźwięku."))}
        let l = layers[k],from = origin(l),long = l.clip.length
        let new = parts.compactMap{a,b->Layer? in
            let x = a<0.001 ? 0:a,y = b>long-0.001 ? long:b
            guard y-x>=0.05 else {return nil}
            var n = l;n.id = UUID();n.clip = l.clip.part(x,y);n.clip.id = UUID()
            if x>0 {n.clip.fadeIn = 0};if y<long {n.clip.fadeOut = 0}
            if l.anchor==nil {n.at = l.at+x} else {(n.anchor,n.at) = hook(from+x)}
            return n
        }
        guard !new.isEmpty else {throw Failure.message("Kawałki są za krótkie.")}
        layers.replaceSubrange(k...k,with:new);try validate()
    }
    // One of the user's own sounds. It goes along with the shot under it.
    @discardableResult mutating func addOwn(_ c:Clip,at t:Double,volume:Double = 1,guide:Bool) throws->UUID {
        guard !clips.isEmpty else {throw Failure.message("Najpierw dodaj film.")}
        let (a,at) = hook(max(0,min(t,length-0.05)))
        var x = c;x.id = UUID();x.volume = volume
        let l = Layer(kind:.audio,clip:x,anchor:a,at:at,limit:c.end,guide:guide);layers.append(l)
        try validate();return l.id
    }
}

// MARK: for the assistant
extension Extra {
    static let pieceTypes = ["oddziel_dzwiek","potnij_dzwiek","moj_dzwiek"]
    static let pieceWords = """
     oddziel_dzwiek: element (ujęcie), jego dźwięk dostaje własny pasek na osi, a ujęcie milknie. \
    potnij_dzwiek: element (ujęcie albo dźwięk D1) i kawalki z od i do w sekundach od początku elementu, np. z znajdz_dzwieki. Na osi zostają tylko te kawałki, każdy osobno i w swoim miejscu. Dla ujęcia dźwięk najpierw sam się oddziela, więc nie dodawaj oddziel_dzwiek. \
    moj_dzwiek: nagranie (nazwa podana przez użytkownika albo X1 z odczytaj_dzwieki), chwile i glosnosc, domyślnie 1.
    """
    static let pieceGuidance = """
     Wyodrębnianie dźwięków: gdy użytkownik chce wyciągnąć, pociąć albo zapisać dźwięki z klipu lub utworu, wywołaj znajdz_dzwieki, a potem zapisz_dzwieki ze wszystkimi kawałkami, które chce mieć. Zapis trafia do katalogu „Moje dźwięki”, nie zmienia montażu i nie wymaga propozycji ani oddzielania. Gdy chce też widzieć pocięty dźwięk na osi, dodaj propozycję z potnij_dzwiek. Nazwy nadawaj z tego, co powiedział użytkownik, a bez tego pomiń nazwa: rodzaj dźwięku możesz sprawdzić po zapisaniu. Gdy kawałków jest za dużo albo za mało, zmień czulosc. Na końcu powiedz, ile zapisano i gdzie: „Muzyka”, „Dźwięki”, „Moje”. \
    
    """
    private static var parts:[String:Any] {
        ["type":"array","minItems":1,"maxItems":100,"description":"sekundy od początku elementu, po kolei i bez nakładania","items":["type":"object","properties":["od":["type":"number","minimum":0],"do":["type":"number","minimum":0]],"required":["od","do"],"additionalProperties":false] as [String:Any]]
    }
    static var pieceSchema:[String:Any] {["kawalki":parts]}
    static var pieceTools:[[String:Any]] {
        func tool(_ n:String,_ t:String,_ p:[String:Any],_ need:[String],reads:Bool)->[String:Any] {
            ["name":n,"description":t,"inputSchema":["type":"object","properties":p,"required":need,"additionalProperties":false] as [String:Any],"annotations":["readOnlyHint":reads,"destructiveHint":false,"openWorldHint":false]]
        }
        let base:[String:Any] = ["wersja":["type":"string"],"element":["type":"string","description":"ujęcie, np. 1, albo dźwięk, np. D1"],"utwor":["type":"string","description":"np. M1, zamiast element"]]
        let named:[String:Any] = ["type":"array","minItems":1,"maxItems":100,"items":["type":"object","properties":["od":["type":"number","minimum":0],"do":["type":"number","minimum":0],"nazwa":["type":"string","maxLength":40]],"required":["od","do"],"additionalProperties":false] as [String:Any]]
        return [
            tool("znajdz_dzwieki","Znajduje osobne dźwięki między ciszą w dźwięku ujęcia, dźwięku na osi albo utworu z biblioteki. Nic nie zmienia. Zwraca kawałki z od i do w sekundach od początku elementu.",base.merging(["czulosc":["type":"number","minimum":0,"maximum":1,"description":"domyślnie 0.5, więcej to więcej krótszych i cichszych dźwięków"]]){a,_ in a},["wersja"],reads:true),
            tool("zapisz_dzwieki","Zapisuje kawałki dźwięku jako osobne pliki w katalogu „Moje dźwięki” użytkownika, dostępnym we wszystkich projektach. Nie zmienia montażu. Używaj, gdy użytkownik prosi o zapisanie dźwięków.",base.merging(["kawalki":named]){a,_ in a},["wersja","kawalki"],reads:false)
        ]
    }
    private static func source(_ a:[String:Any],_ r:Reach) async throws->Reach.Item {
        guard (a["element"]==nil) != (a["utwor"]==nil) else {throw Failure.message("Podaj element albo utwor.")}
        let i:Reach.Item
        if let u = a["utwor"] as? String {i = Reach.item(try r.tune(u))} else {
            guard let l = a["element"] as? String else {throw Failure.message("Podaj element, np. 1 albo D1.")}
            i = try r.item(l)
        }
        guard try await MediaCache.shared.get(i.clip.path).audio != nil else {throw Failure.message("Element \(i.label) nie ma dźwięku w nagraniu.")}
        return i
    }
    static func findPieces(_ a:[String:Any],_ r:Reach) async throws->[String:Any] {
        let i = try await source(a,r),sense = try a["czulosc"].map{try Assistant.number($0,"czulosc",0...1)} ?? 0.5,c = i.clip
        let peaks = try await Waves.shared.peaks(c.path),rate = Double(Waves.rate)
        let all = Pieces.search(peaks,rate,c.source(at:i.from),c.source(at:i.to),sense)
        let list = all.prefix(100).map{x,y->[String:Any] in
            let p = peaks[min(peaks.count-1,Int(x*rate))...min(peaks.count-1,Int(y*rate))].max() ?? 0
            // Rounded inwards, so that a piece never reaches past the element.
            let from = (c.moment(of:x)*1000).rounded(.up)/1000,to = (c.moment(of:y)*1000).rounded(.down)/1000
            return ["od":from,"do":to,"szczyt_db":Assistant.round(20*log10(max(0.0005,Double(p))))]
        }
        return ["wersja":r.revision,"element":i.label,"czulosc":sense,"znaleziono":all.count,"kawalki":list]
    }
    static func snippets(_ a:[String:Any],_ r:Reach) async throws->[Snippet] {
        let i = try await source(a,r),c = i.clip
        guard let raw = a["kawalki"] as? [[String:Any]],(1...100).contains(raw.count) else {throw Failure.message("Pole kawalki: lista od 1 do 100 kawałków z od i do.")}
        return try raw.map{d in
            let (x,y) = try span(d,i.from,i.to,i.label),name = (d["nazwa"] as? String).map{Proposal.text($0,40)}
            let from = c.source(at:x),to = c.source(at:y)
            return Snippet(path:c.path,from:from,to:to,speed:(to-from)/(y-x),name:name?.isEmpty==false ? name:nil)
        }
    }
    private static func span(_ d:[String:Any],_ low:Double,_ high:Double,_ label:String) throws->(Double,Double) {
        let x = try Assistant.number(d["od"],"od",0...360000),y = try Assistant.number(d["do"],"do",0...360000)
        guard x>=low-0.01,y<=high+0.01,y-x>=0.05 else {throw Failure.message(String(format:"Kawałek %.3f–%.3f nie mieści się w elemencie %@ (%.3f–%.3f s) albo jest krótszy niż 0,05 s.",x,y,label,low,high))}
        return (max(low,x),min(high,y))
    }
    // Some of these need the file, so they are read before the proposal is made.
    @MainActor static func readPieces(_ kind:String,_ c:[String:Any],_ r:Reach,_ host:AssistantHost) async throws->Extra? {
        guard pieceTypes.contains(kind) else {return nil}
        func only(_ k:String...) throws {guard c.keys.allSatisfy((k+["typ"]).contains) else {throw Failure.message("Zmiana „\(kind)” ma pola: "+k.joined(separator:", "))}}
        if kind=="moj_dzwiek" {
            try only("nagranie","chwile","glosnosc")
            guard let name = c["nagranie"] as? String,let raw = c["chwile"] as? [Any],(1...40).contains(raw.count) else {throw Failure.message("Zmiana „moj_dzwiek” potrzebuje pól nagranie i chwile.")}
            let at = try raw.map{try Assistant.number($0,"chwile",0...360000)},v = try c["glosnosc"].map{try Assistant.number($0,"glosnosc",0...2)} ?? 1
            let (clip,guide) = try await host.lend(name);return .own(clip,Proposal.text(name,40),at,v,guide:guide)
        }
        try kind=="oddziel_dzwiek" ? only("element"):only("element","kawalki")
        let i = try await source(["element":c["element"] ?? ""],r)
        guard i.kind != .przebitka else {throw Failure.message("Ta zmiana działa na ujęcia z głównej ścieżki i na dźwięki.")}
        if kind=="oddziel_dzwiek" {
            guard i.kind == .ujecie else {throw Failure.message("Element \(i.label) już jest osobnym dźwiękiem.")}
            return .detach(i.label)
        }
        guard let raw = c["kawalki"] as? [[String:Any]],(1...100).contains(raw.count) else {throw Failure.message("Pole kawalki: lista od 1 do 100 kawałków z od i do.")}
        let all = try raw.map{try span($0,0,i.clip.length,i.label)}
        guard zip(all,all.dropFirst()).allSatisfy({$0.1<=$1.0+0.002}) else {throw Failure.message("Kawałki muszą iść po kolei i nie mogą na siebie nachodzić.")}
        return .chop(i.label,all)
    }
    func applyPieces(_ n:inout Project,_ reach:Reach,timed:(String)->Bool) throws->[String] {
        func free(_ label:String) throws->Reach.Item {
            let i = try reach.item(label)
            guard i.whole else {throw Failure.message("Element \(i.label) wystaje poza wybrany zakres.")}
            guard !timed(i.label) else {throw Failure.message("Element \(i.label) ma w tej propozycji także cięcie lub zmianę prędkości. Zaproponuj to osobno.")}
            return i
        }
        func apart(_ i:Reach.Item) throws->UUID {
            guard let k = n.clips.firstIndex(where:{$0.id==i.id}) else {throw Failure.message("Brak ujęcia \(i.label).")}
            return try n.detachSound(k)
        }
        switch self {
        case .detach(let label):
            let i = try free(label);_ = try apart(i);return ["Ujęcie \(i.label) • dźwięk oddzielony od obrazu"]
        case .chop(let label,let parts):
            let i = try free(label),shot = i.kind == .ujecie
            guard let id = shot ? try apart(i):n.layers.first(where:{$0.clip.id==i.id})?.id else {throw Failure.message("Brak dźwięku \(i.label).")}
            try n.chop(id,parts)
            return [(shot ? "Ujęcie \(i.label) • dźwięk oddzielony i pocięty":"Dźwięk \(i.label) • pocięty")+", liczba kawałków: \(parts.count)"]
        case .own(let c,let name,let at,let v,let guide):
            guard at.allSatisfy({$0<=n.length}) else {throw Failure.message(String(format:"Pole chwile: po zmianach film ma %.2f s.",n.length))}
            for t in at {try n.addOwn(c,at:t,volume:v,guide:guide)}
            return ["Mój dźwięk „"+name+"” • "+at.prefix(6).map{String(format:"%.1f s",$0).replacingOccurrences(of:".",with:",")}.joined(separator:", ")+(at.count>6 ? " i \(at.count-6) więcej":"")]
        default:return []
        }
    }
}
