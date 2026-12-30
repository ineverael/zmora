import Foundation

// Effects, as the assistant may propose them.
struct TrickEdit {
    let kind:Trick.Kind
    var power:Double?,side:Double?,behind:Bool?
    var blink:Double?,dip:Double?
    var from:Double?,to:Double?  // seconds from the start of the clip, where the effect begins and ends
    var times:[Double]?          // seconds from the start of the clip as it is now, empty: without moments
    func on(_ old:Trick?,_ c:Clip)->Trick {
        var t = old ?? Trick(kind)
        if let power {t.power = power};if let side {t.side = side};if let behind {t.behind = behind}
        if let blink {t.blink = blink};if let dip {t.dip = dip}
        if let from {t.from = from<0.02 ? nil:c.source(at:from)};if let to {t.to = to>c.length-0.02 ? nil:c.source(at:to)}
        // A piece of its own from now on, or it would still belong to the neighbours.
        if from != nil || to != nil {t.bar = nil}
        if let times {t.hits = c.pinned(times)}
        return t
    }
}
extension Trick {
    // Flashes that follow faster than three a second can cause a seizure in some people.
    static let calm = 1.0/3
    static func calmed(_ times:[Double])->[Double] {
        var out:[Double] = []
        for t in times.sorted() where out.last.map({t-$0>=calm-0.0005}) ?? true {out.append(t)}
        return out
    }
    var text:String {
        var d = [kind.title.lowercased()+" "+Blur.percent(power)]
        if side != 0 {d.append(side<0 ? "w lewo":"w prawo")}
        if behind {d.append("za osobą")}
        if blink>0 {d.append("miganie "+String(format:"%.1f",blink).replacingOccurrences(of:".",with:",")+" na sekundę, siła "+Blur.percent(dip))}
        if !hits.isEmpty {d.append("chwile: \(hits.count)")}
        return d.joined(separator:", ")
    }
}
extension Clip {
    var toldTricks:[[String:Any]] {
        tricks.map{t in
            var d:[String:Any] = ["nazwa":t.kind.word,"sila":Assistant.round(t.power)]
            if t.side != 0 {d["strona"] = Assistant.round(t.side)}
            if t.behind {d["za_osoba"] = true}
            if t.blink>0 {d["miganie"] = Assistant.round(t.blink);d["sila_migania"] = Assistant.round(t.dip)}
            if !t.hits.isEmpty {d["chwile_s"] = hits(t).map(Assistant.round)}
            if let s = section(t) {if let a = s.from {d["od_s"] = Assistant.round(a)};if let b = s.to {d["do_s"] = Assistant.round(b)}} else {d["niewidoczny"] = true}
            return d
        }
    }
}
extension Extra {
    static let trickTypes = ["efekt","usun_efekt"]
    static var trickWords:String {"""
     efekt: element albo elementy, nazwa_efektu (\(Trick.Kind.allCases.map{$0.word}.joined(separator:", "))), sila 0–1, dla śniegu, deszczu, mgły i promieni strona od -1 (lewo) do 1 (prawo), dla śniegu, deszczu i mgły za_osoba: true. \
    chwile_s działa z jednym elementem i efektami \(Trick.Kind.allCases.filter{$0.timed}.map{$0.word}.joined(separator:", ")): sekundy od początku ujęcia przed zmianami, kiedy efekt ma się zdarzyć, [] usuwa chwile. Rentgen i rentgen_osoby mają też miganie: ile razy na sekundę się włączają, od 0.5 do 3, 0 wyłącza miganie, oraz sila_migania 0.1–1, 1 gasi efekt całkiem. Miganie działa bez chwile_s. od i do (jeden element, sekundy od początku ujęcia) zostawiają efekt tylko w części ujęcia, bez nich trwa całe ujęcie. Pominięte pola zostają. usun_efekt: element albo elementy i nazwa_efektu, bez nazwy znikają wszystkie. \
    Typ napis ma też pole za_osoba: true, wtedy człowiek w kadrze zasłania napis.
    """}
    static let trickGuidance = """
     Efekty (efekt) liczy telefon użytkownika. Śnieg, deszcz i mgła są nakładane na obraz: nie bielą ziemi i nie zmieniają pogody w tle, powiedz to, gdy użytkownik prosi o zimę. Pomóż im chłodniejszą temperaturą w korekcja. Nie tworzysz nowych ujęć ani nie dorysowujesz rzeczy. \
    Rozmyte tło, kolorowa osoba i za_osoba działają tylko z człowiekiem w kadrze, najlepiej dobrze widocznym. Gdy tresc nie mówi o człowieku, zapytaj. Napis za osobą rób duży i na środku. \
    Błysk, uderzenie i glitch ustaw w chwile_s na mocnych uderzeniach muzyki, przeliczonych na czas ujęcia. Błyski rzadziej niż co 0,34 s, bo szybsze mogą wywołać atak u osób z padaczką światłoczułą. Zwykle jeden albo dwa efekty na film, siła 0.3–0.6. \
    Przejścia przerzut, zoom, obrot, glitch i przepalenie są mocne: dawaj je na uderzeniach, 0.3–0.6 s, najwyżej kilka w filmie. \
    Gdy użytkownik pyta, co potrafią modele na jego telefonie: rozpoznają, co widać w nagraniu (pole tresc, około 40 słów), znajdują ludzi, twarze i główny obiekt do kadru, śledzą wskazaną rzecz, porównują ruch klatek do stabilizacji, słyszą, kiedy ktoś mówi (ale nie rozumieją słów), wycinają osobę z tła. Działają bez internetu. Nie opisują całej sceny, nie rozpoznają, kto jest na nagraniu, i nie tworzą filmów.
    """
    static var trickSchema:[String:Any] {
        ["nazwa_efektu":["type":"string","enum":Trick.Kind.allCases.map{$0.word},"description":"dla efekt i usun_efekt"],"strona":["type":"number","minimum":-1,"maximum":1,"description":"tylko dla efekt: wiatr albo skąd pada światło, -1 lewo, 1 prawo"],
         "miganie":["type":"number","minimum":0,"maximum":3,"description":"tylko dla rentgen i rentgen_osoby: razy na sekundę, 0 wyłącza"],"sila_migania":["type":"number","minimum":0.1,"maximum":1],
         "za_osoba":["type":"boolean","description":"dla efekt i napis: za człowiekiem w kadrze"],"chwile_s":["type":"array","items":["type":"number","minimum":0],"maxItems":Trick.mostHits,"description":"tylko dla efekt: sekundy od początku ujęcia"]]
    }
    static func readTrick(_ kind:String,_ c:[String:Any]) throws->Extra? {
        guard trickTypes.contains(kind) else {return nil}
        let keys = kind=="efekt" ? ["element","elementy","nazwa_efektu","sila","strona","za_osoba","chwile_s","miganie","sila_migania","od","do"]:["element","elementy","nazwa_efektu"]
        guard c.keys.allSatisfy((keys+["typ"]).contains) else {throw Failure.message("Zmiana „\(kind)” ma pola: "+keys.joined(separator:", "))}
        guard (c["element"]==nil) != (c["elementy"]==nil),let labels = (c["element"] as? String).map({[$0]}) ?? c["elementy"] as? [String],(1...200).contains(labels.count) else {throw Failure.message("Podaj element, np. \"1\", albo elementy, np. [\"1\",\"2\"].")}
        var k:Trick.Kind?
        if let raw = c["nazwa_efektu"] {
            guard let x = Trick.Kind.allCases.first(where:{$0.word==raw as? String}) else {throw Failure.message("Pole nazwa_efektu: "+Trick.Kind.allCases.map{$0.word}.joined(separator:", ")+".")}
            k = x
        }
        if kind=="usun_efekt" {return .untrick(labels,k)}
        guard let k else {throw Failure.message("Zmiana „efekt” potrzebuje pola nazwa_efektu.")}
        var e = TrickEdit(kind:k)
        e.power = try c["sila"].map{try Assistant.number($0,"sila",0.05...1)};e.side = try c["strona"].map{try Assistant.number($0,"strona",-1...1)}
        e.behind = try Assistant.yes(c["za_osoba"],"za_osoba")
        guard e.side==nil || k.sided else {throw Failure.message("Efekt \(k.word) nie ma pola strona.")}
        e.blink = try c["miganie"].map{try Assistant.number($0,"miganie",0...3)};e.dip = try c["sila_migania"].map{try Assistant.number($0,"sila_migania",Trick.dips)}
        guard e.blink==nil && e.dip==nil || k.blinks else {throw Failure.message("Miganie mają tylko efekty rentgen i rentgen_osoby.")}
        guard e.blink.map({$0==0 || Trick.blinking.contains($0)}) ?? true else {throw Failure.message("Pole miganie: 0 albo od 0.5 do 3.")}
        guard e.behind==nil || k.airy else {throw Failure.message("Pole za_osoba jest dla efektów: "+Trick.Kind.allCases.filter{$0.airy}.map{$0.word}.joined(separator:", ")+".")}
        e.from = try c["od"].map{try Assistant.number($0,"od",0...360000)};e.to = try c["do"].map{try Assistant.number($0,"do",0...360000)}
        guard e.from==nil && e.to==nil || labels.count==1 else {throw Failure.message("Pola od i do działają z jednym elementem.")}
        guard (e.to ?? .infinity)-(e.from ?? 0)>=Trick.shortest else {throw Failure.message("Efekt musi trwać co najmniej 0,1 s: do jest za blisko od.")}
        if let raw = c["chwile_s"] {
            guard k.timed else {throw Failure.message("Efekt \(k.word) działa przez całe ujęcie i nie ma pola chwile_s.")}
            guard labels.count==1 else {throw Failure.message("Pole chwile_s działa z jednym elementem.")}
            guard let list = raw as? [Any],list.count<=Trick.mostHits else {throw Failure.message("Pole chwile_s: lista sekund, najwyżej \(Trick.mostHits).")}
            e.times = try list.map{try Assistant.number($0,"chwile_s",0...360000)}
            if [.flash,.negative,.lightning,.xray,.bones].contains(k),let t = e.times,Trick.calmed(t).count<t.count {throw Failure.message("Błyski muszą być co najmniej 0,34 s od siebie, bo szybsze mogą komuś zaszkodzić.")}
        }
        return .trick(labels,e)
    }
    func applyTrick(_ n:inout Project,_ reach:Reach) throws->[String] {
        let labels:[String]
        switch self {case .trick(let l,_),.untrick(let l,_):labels = l;default:return []}
        let items = try labels.map{label->Reach.Item in
            let i = try reach.item(label)
            guard i.whole else {throw Failure.message("Element \(i.label) wystaje poza wybrany zakres.")}
            guard i.kind != .dzwiek else {throw Failure.message("Element \(i.label) to dźwięk, nie ma obrazu.")}
            return i
        }
        guard Set(items.map{$0.id}).count==items.count else {throw Failure.message("To samo ujęcie jest podane dwa razy.")}
        var done:[(Reach.Item,String)] = []
        for i in items {
            func one(_ c:inout Clip) throws {
                let old = c.tricks
                switch self {
                case .trick(_,let e):
                    if let t = e.times,let far = t.first(where:{$0>=i.clip.length}) {throw Failure.message(String(format:"Chwila %.2f s leży poza ujęciem %@, które trwa %.3f s.",far,i.label,i.clip.length))}
                    if let far = [e.from,e.to.map{$0-0.05}].compactMap({$0}).first(where:{$0>=i.clip.length}) {throw Failure.message(String(format:"Czas %.2f s leży poza ujęciem %@, które trwa %.3f s.",far,i.label,i.clip.length))}
                    guard c.trick(e.kind) != nil || c.tricks.count<Trick.most else {throw Failure.message("Element \(i.label) ma już \(Trick.most) efektów. Najpierw któryś usuń.")}
                    // Moments are told in the time of the clip before cuts, and pinned to its recording.
                    let t = e.on(c.trick(e.kind),i.clip);c.setTrick(t);if c.tricks != old {done.append((i,"efekt: "+t.text))}
                case .untrick(_,let k):
                    c.tricks.removeAll{k==nil || $0.kind==k};if c.tricks != old {done.append((i,"bez efektu: "+old.filter{!c.tricks.contains($0)}.map{$0.kind.title.lowercased()}.joined(separator:", ")))}
                default:break
                }
            }
            if let k = n.clips.firstIndex(where:{$0.id==i.id}) {try one(&n.clips[k])} else if let k = n.layers.firstIndex(where:{$0.clip.id==i.id}) {try one(&n.layers[k].clip)}
        }
        // The same thing done to many clips is one line.
        if done.count>1,Set(done.map{$0.1}).count==1 {return ["Elementy "+done.map{$0.0.label}.joined(separator:", ")+" • "+done[0].1]}
        return done.map{($0.0.kind == .ujecie ? "Ujęcie ":"Przebitka ")+$0.0.label+" • "+$0.1}
    }
}
