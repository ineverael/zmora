import Foundation
import AVFoundation

extension Erase {
    // The object was pointed at again after it had been lost. The two ways become one.
    mutating func rejoin(_ new:Trail,_ box:CGRect) throws {
        guard var t = trail,!new.times.isEmpty else {throw Failure.message(tr("Ten obiekt stoi w miejscu, nie ma czego wskazywać ponownie."))}
        let end = known.upperBound-0.06,next = new.times.filter{$0>end}
        guard let first = next.first else {throw Failure.message(tr("Wskaż obiekt dalej, po chwili, w której się zgubił."))}
        guard first-end<0.35 else {throw Failure.message(tr("Między ")+clock(end)+tr(" a ")+clock(first)+tr(" nagrania nadal nie wiadomo, gdzie jest obiekt. Wskaż go bliżej miejsca, w którym się zgubił."))}
        let was = t.at(t.from),now = new.at(new.from),k = min(20,max(0.05,(box.width*box.height/(width*height)).squareRoot()))*was.size/now.size
        let keep = t.times.indices.filter{t.times[$0]<=end+0.0005}
        t.times = keep.map{t.times[$0]};t.xs = keep.map{t.xs[$0]};t.ys = keep.map{t.ys[$0]};t.sizes = keep.map{t.sizes[$0]}
        // In the numbers of the old way: its middle at the first moment belongs to the middle of the object.
        for i in new.times.indices where new.times[i]>end+0.0005 {
            t.times.append(new.times[i]);t.xs.append(new.xs[i]-now.x+Double(box.midX)-x+was.x);t.ys.append(new.ys[i]-now.y+Double(box.midY)-y+was.y);t.sizes.append(min(20,max(0.05,new.sizes[i]*k)))
        }
        t.lost = new.lost
        guard t.valid else {throw Failure.message(tr("Śledzenie się nie udało. Wskaż obiekt jeszcze raz."))}
        trail = t
    }
    // Small things are followed together with a little of what is around them.
    static func wide(_ b:CGRect)->CGRect {
        let w = max(0.03,b.width*1.15),h = max(0.03,b.height*1.15);return CGRect(x:b.midX-w/2,y:b.midY-h/2,width:w,height:h).intersection(CGRect(x:0,y:0,width:1,height:1))
    }
}
// Trials made for the assistant. They wait here until a proposal uses them.
@MainActor final class EraseShelf {
    static let shared = EraseShelf()
    struct Key:Equatable {let clip:UUID,path:String;let low:Double,high:Double,at:Double;let box:[Double],still:Bool,way:Erase.Way?,round:Bool,others:[Erase]}
    private var work:[(key:Key,task:Task<EraseMaker.Trial,Error>)] = [],done:[Int:Result<EraseMaker.Trial,Error>] = [:]
    var folder = FileManager.default.temporaryDirectory.appendingPathComponent("ZmoraProby")
    // Finished ones may be read from anywhere.
    final class Good:@unchecked Sendable {
        private let lock = NSLock();private var all:[Int:(Key,EraseMaker.Trial)] = [:]
        func put(_ n:Int,_ k:Key,_ t:EraseMaker.Trial) {lock.lock();all[n] = (k,t);lock.unlock()}
        func callAsFunction(_ label:String)->(key:Key,trial:EraseMaker.Trial)? {
            guard label.uppercased().hasPrefix("W"),let n = Int(label.dropFirst()) else {return nil}
            lock.lock();defer {lock.unlock()};return all[n]
        }
    }
    nonisolated static let good = Good()
    func ask(_ k:Key,_ known:Trail?,_ painter:Painter?)->(label:String,result:Result<EraseMaker.Trial,Error>?) {
        if let n = work.lastIndex(where:{$0.key==k}) {
            if let r = done[n],case .failure = r {done[n] = nil;work[n].task = start(n,k,known,painter);return ("W\(n+1)",r)}
            return ("W\(n+1)",done[n])
        }
        work.append((k,Task{throw CancellationError()}));let n = work.count-1;work[n].task = start(n,k,known,painter);return ("W\(n+1)",nil)
    }
    private func start(_ n:Int,_ k:Key,_ known:Trail?,_ painter:Painter?)->Task<EraseMaker.Trial,Error> {
        let folder = folder,task = Task.detached(priority:.userInitiated){()->EraseMaker.Trial in
            var e = Erase(x:k.box[0],y:k.box[1],width:k.box[2],height:k.box[3],round:k.round);if let w = k.way {e.way = w}
            if !k.still {
                if let known {e.trail = known} else {e.trail = try await Tracker.follow(k.path,in:max(0,k.low-1.5)...(k.high+1.5),from:k.at,box:Erase.wide(CGRect(x:e.x-e.width/2,y:e.y-e.height/2,width:e.width,height:e.height)))}
            }
            return try await EraseMaker.trial(k.path,k.low,k.high,k.others+[e],k.others.count,at:k.at,choose:k.way==nil,painter:painter,into:folder)
        }
        Task {let r = await task.result;if case .success(let t) = r {EraseShelf.good.put(n+1,k,t)};done[n] = r};return task
    }
}
extension Erase {
    static let words:[(String,Way?)] = [("auto",nil),("latka",.patch),("tlo",.past),("dorysuj",.drawn)]
    var word:String {Erase.words.first{$0.1==way}!.0}
    func told(_ n:Int,_ c:Clip,ready:Bool?)->[String:Any] {
        var d:[String:Any] = ["numer":n+1,"sposob":word,"staly":trail==nil,"x":Assistant.round(x),"y":Assistant.round(y),"szerokosc":Assistant.round(width),"wysokosc":Assistant.round(height)]
        if let l = Project.lost(self,c) {d["obiekt_ginie_s"] = Assistant.round(c.moment(of:max(c.start,l)))}
        if let ready {d["stan"] = ready ? "gotowe":"jeszcze nie policzone"};return d
    }
}
extension Assistant {
    static let eraseTool:[String:Any] = ["name":"sprawdz_usuniecie","description":"Szybka próba usunięcia obiektu z ujęcia, na komputerze użytkownika. Nic nie zmienia. Podaj element, czas, w którym obiekt dobrze widać, i prostokąt wokół obiektu RAZEM z cieniem, w ułamkach całego obrazu. slad: T1 z sledz_obiekt, jeśli już jest. staly: true tylko dla plamki na obiektywie, która nie rusza się w kadrze. Wynik: oznaczenie próby W1… do zmiany typu usun_obiekt, sposób, ile miejsca ma prawdziwe tło i czy wynik jest dobry. Jeśli w_toku jest true, wywołaj ponownie z tymi samymi polami. klatki: true dodaje obraz przed i po, tylko za zgodą na klatki.",
        "inputSchema":["type":"object","properties":["wersja":["type":"string"],"element":["type":"string"],"czas":["type":"number","minimum":0],
            "x":["type":"number","minimum":0,"maximum":1,"description":"środek obiektu"],"y":["type":"number","minimum":0,"maximum":1],"szerokosc":["type":"number","minimum":0.005,"maximum":1],"wysokosc":["type":"number","minimum":0.005,"maximum":1],
            "ksztalt":["type":"string","enum":["owal","prostokat"],"description":"domyślnie prostokat, obejmuje też rogi"],"slad":["type":"string","description":"np. T1, dla tego samego ujęcia"],"staly":["type":"boolean"],
            "sposob":["type":"string","enum":Erase.words.map{$0.0},"description":"domyślnie auto. latka: czyste miejsce obok, tlo: obraz z innych chwil, dorysuj: wymyśla AI na tym Macu, wymaga modelu"],"klatki":["type":"boolean"]] as [String:Any],
            "required":["wersja","element","czas","x","y","szerokosc","wysokosc"],"additionalProperties":false] as [String:Any],"annotations":["readOnlyHint":true,"destructiveHint":false,"openWorldHint":false]]
    @MainActor static func eraseTry(_ args:[String:Any],_ r:Reach,_ host:AssistantHost) async throws->[String:Any] {
        guard let label = args["element"] as? String else {throw Failure.message("Podaj element.")}
        let i = try r.item(label),c = i.clip
        guard i.kind != .dzwiek else {throw Failure.message("Ten element nie ma obrazu.")}
        guard i.whole else {throw Failure.message("Element \(i.label) wystaje poza wybrany zakres.")}
        guard c.erased.count<Erase.most else {throw Failure.message("W ujęciu \(i.label) są już \(Erase.most) usunięte obiekty.")}
        let t = try number(args["czas"],"czas",0...max(0,c.length)),pictures = try yes(args["klatki"],"klatki") ?? false,still = try yes(args["staly"],"staly") ?? false
        if pictures,!host.framesAllowed {throw Failure.message("Brak zgody na klatki. Poproś użytkownika, aby włączył „Pozwól wysyłać klatki”, albo wywołaj bez pola klatki.")}
        let box = [try number(args["x"],"x",0...1),try number(args["y"],"y",0...1),try number(args["szerokosc"],"szerokosc",Erase.sizes),try number(args["wysokosc"],"wysokosc",Erase.sizes)]
        let shape = args["ksztalt"] as? String ?? "prostokat";guard ["owal","prostokat"].contains(shape) else {throw Failure.message("Pole ksztalt: owal albo prostokat.")}
        let word = args["sposob"] as? String ?? "auto";guard let way = Erase.words.first(where:{$0.0==word}) else {throw Failure.message("Pole sposob: "+Erase.words.map{$0.0}.joined(separator:", ")+".")}
        var at = min(c.end-0.02,max(c.start,c.source(at:t))),known:Trail?
        if let mark = args["slad"] as? String {
            guard !still else {throw Failure.message("Podaj slad albo staly, nie oba.")}
            guard let (k,s) = TrailShelf.shared.trail(mark),k.path==c.path,k.low<=c.start+0.05,k.high>=c.end-0.05 else {throw Failure.message("Ślad „"+String(mark.prefix(8))+"” nie pasuje do elementu \(i.label). Wywołaj sledz_obiekt albo pomiń pole slad.")}
            known = s;at = s.from
        }
        let painter = try host.painter
        if way.1 == .drawn,painter==nil {throw Failure.message("Dorysowanie wymaga modelu AI, którego nie ma na tym Macu. Poproś użytkownika, aby pobrał go w Zmorze: zakładka Ujęcie, Usuń obiekt.")}
        let key = EraseShelf.Key(clip:c.id,path:c.path,low:c.start,high:c.end,at:at,box:box,still:still,way:way.1,round:shape=="owal",others:c.erased),end = Date().addingTimeInterval(20)
        var found = EraseShelf.shared.ask(key,known,painter)
        while found.result==nil,Date()<end {try await Task.sleep(nanoseconds:100_000_000);found = EraseShelf.shared.ask(key,known,painter)}
        guard let result = found.result else {return reply(["wersja":r.revision,"w_toku":true])}
        let x = try result.get();host.log(tr("Próba usunięcia obiektu: \(i.label)"))
        var d:[String:Any] = ["wersja":r.revision,"w_toku":false,"proba":found.label,"element":i.label,"sposob":x.erase.word,"dobry_wynik":x.verdict.good,"czesc_z_prawdziwym_tlem":round(x.verdict.cover),"blad_otoczenia":round(x.verdict.error),"opis":x.verdict.text]
        if let l = x.lost {d["obiekt_ginie_s"] = round(c.moment(of:max(c.start,l)))}
        var out = reply(d)
        if pictures {
            var content = out["content"] as? [[String:Any]] ?? []
            for (name,path) in [("przed",c.path),("po",x.file.path)] {
                let m = try await Media.read(URL(fileURLWithPath:path)),g = AVAssetImageGenerator(asset:m.asset);g.appliesPreferredTrackTransform = true;g.maximumSize = CGSize(width:640,height:640);g.requestedTimeToleranceBefore = time(0.04);g.requestedTimeToleranceAfter = time(0.04)
                guard let f = try? await g.image(at:time(min(x.to-0.06,max(x.from,at)))).image,let j = Probe.jpeg(f) else {continue}
                content.append(["type":"text","text":"Element \(i.label), \(name) usunięciem, bez korekcji koloru"]);content.append(["type":"image","data":j.base64EncodedString(),"mimeType":"image/jpeg"])
            }
            guard host.framesAllowed else {throw Failure.message("Zgoda na klatki została wycofana.")}
            host.log(tr("Wysłano klatki: 2, element \(i.label)"));out["content"] = content
        }
        return out
    }
}
