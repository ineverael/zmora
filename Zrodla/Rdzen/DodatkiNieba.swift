import Foundation

// Another sky, as the assistant proposes it. What is left out stays as it is.
struct SkyEdit {
    enum Picture {case kind(NewSky.Kind),film(String),none}
    var picture:Picture?
    var numbers:[(String,WritableKeyPath<NewSky,Double>,Double)] = []
    var flip:Bool?,follows:Bool?
    static let fields:[(String,WritableKeyPath<NewSky,Double>,ClosedRange<Double>)] = [("w_poziomie",\.x,-1...1),("w_pionie",\.y,-1...1),("wielkosc_nieba",\.size,0.5...3),("miekkosc_brzegu",\.soft,0...1),("jasnosc_nieba",\.light,-2...2),("swiatlo_na_ziemi",\.match,0...1)]
    static let keys = ["niebo","odbij","za_kamera"]+fields.map{$0.0}
    static let words = """
     podmien_niebo: element albo elementy oraz niebo: czyste, chmury, zachod albo pochmurne (rysowane przez Zmorę), zdjęcie z biblioteki, np. F3, albo „brak”, które przywraca nagrane niebo. Dalej dowolne z pól w_poziomie, w_pionie, wielkosc_nieba, miekkosc_brzegu, jasnosc_nieba, swiatlo_na_ziemi, odbij i za_kamera. Pominięte pola zostają bez zmian.
    """
    static let guidance = """
     Nowe niebo (podmien_niebo) proponuj tylko, gdy użytkownik o to prosi. Zmora sama szuka nieba w każdej klatce, a nowe idzie za kamerą. Jasna gładka ściana, śnieg i woda mogą zostać wzięte za niebo, a przybliżania obiektywem nowe niebo nie naśladuje: powiedz o tym i poproś o obejrzenie całego ujęcia. swiatlo_na_ziemi zwykle 0.2–0.5. Gdy ruch_pewny jest poniżej 0.85, powiedz to i zaproponuj za_kamera: false albo inne ujęcie. Korekcja ujęcia nie zmienia nowego nieba, zmieniają je jego pola, styl i LUT. \
    Miejsca typu obiekt, niebo i glebia Zmora znajduje sama w każdej klatce: niebo bez żadnych pól, obiekt po kliknięciach, glebia po odległości (0 daleko, 1 blisko) i tylko z pobranym modelem (pole model_glebi). Do nieba bierz typ niebo zamiast barwy z gradientem, a do rzeczy wskazanej przez użytkownika typ obiekt. Kliknięcia podawaj tylko z klatki albo ze słów użytkownika, po jednym w każdej części obiektu o innej barwie. Kliknięć użytkownika nie zmieniaj bez prośby. Nowych miejsc tego typu nie zmierzysz przed zastosowaniem, bo Zmora liczy je dopiero potem w tle: numery w bez_ksztaltu jeszcze nie działają. Po zastosowaniu poczekaj, aż to pole zniknie, i dopiero wtedy sprawdź pole miejsca. \
    Krzywe barw (krzywe_barw) zmieniają barwy wybrane po odcieniu, jasności lub nasyceniu, płynniej niż barwy. Zwykle wystarczy jeden garb: punkt ze zmianą i po obu stronach punkty 0, np. bardziej nasycone niebo to odcien_nasycenie [[170,0],[210,0.3],[250,0]]. Zmiany do 0.3 wyglądają naturalnie.
    """
    static var schema:[String:Any] {
        var d:[String:Any] = ["niebo":["type":"string","description":"tylko dla podmien_niebo: "+NewSky.Kind.allCases.map{$0.rawValue}.joined(separator:", ")+", zdjęcie z biblioteki, np. F3, albo „brak”"],
            "odbij":["type":"boolean","description":"dla podmien_niebo: odbicie w poziomie"],"za_kamera":["type":"boolean","description":"dla podmien_niebo: niebo idzie za ruchem kamery, domyślnie true"]]
        let about = ["przesunięcie w szerokościach obrazu, dodatnie w prawo","przesunięcie w wysokościach obrazu, dodatnie w dół","1 = zwykła","miękkość brzegu nieba","w działkach EV","ile reszta kadru bierze z barwy i jasności nieba, domyślnie 0.3"]
        for (n,f) in fields.enumerated() {d[f.0] = ["type":"number","minimum":f.2.lowerBound,"maximum":f.2.upperBound,"description":"dla podmien_niebo: "+about[n]] as [String:Any]}
        return d
    }
    static func read(_ c:[String:Any]) throws->SkyEdit {
        var e = SkyEdit()
        if let v = c["niebo"] {
            guard let w = v as? String,!w.isEmpty else {throw Failure.message("Pole niebo: "+NewSky.Kind.allCases.map{$0.rawValue}.joined(separator:", ")+", zdjęcie z biblioteki, np. F3, albo „brak”.")}
            e.picture = w.lowercased()=="brak" ? Picture.none:NewSky.Kind(rawValue:w).map{.kind($0)} ?? .film(w)
        }
        for (n,k,r) in fields {if let v = c[n] {e.numbers.append((n,k,try Assistant.number(v,n,r)))}}
        e.flip = try Assistant.yes(c["odbij"],"odbij");e.follows = try Assistant.yes(c["za_kamera"],"za_kamera")
        guard e.picture != nil || !e.numbers.isEmpty || e.flip != nil || e.follows != nil else {throw Failure.message("Zmiana „podmien_niebo” potrzebuje pola niebo albo ustawień nieba.")}
        return e
    }
    func on(_ c:Clip,_ reach:Reach) throws->NewSky? {
        if case .some(.none) = picture {
            guard numbers.isEmpty,flip==nil,follows==nil else {throw Failure.message("Przy niebo „brak” nie podawaj innych pól nieba.")};return nil
        }
        guard c.show==nil else {throw Failure.message("to grupa zdjęć, w której nieba nie da się wymienić.")}
        guard var s = c.sky ?? (picture==nil ? nil:NewSky(at:c.start)) else {throw Failure.message("nie ma nowego nieba. Podaj pole niebo.")}
        switch picture {
        case .kind(let k):s.path = nil;s.kind = k
        case .film(let label):
            let f = try reach.film(label);guard f.clip.still else {throw Failure.message(": "+f.label+" to film. Nowe niebo musi być zdjęciem.")}
            s.path = f.clip.path
        default:break
        }
        for (_,k,v) in numbers {s[keyPath:k] = v}
        if let flip {s.flip = flip};if let follows {s.still = !follows}
        return s
    }
}
extension NewSky {
    // Without the name of the user's file.
    func told(_ c:Clip,_ fps:Int,_ store:SmoothStore?)->[String:Any] {
        var d:[String:Any] = ["niebo":path==nil ? kind.rawValue:"obraz użytkownika","odbij":flip,"za_kamera":!still]
        for (n,k,_) in SkyEdit.fields {d[n] = Assistant.round(self[keyPath:k])}
        if let store {
            d["gotowe"] = FoundStore(folder:store.folder).missing(FoundStore.needs(.sky,c,fps)).isEmpty && (c.skyNeed(fps).map{PrepStore(folder:store.folder).find($0) != nil} ?? true)
            if let p = PrepShelf.shared.drift(c) {d["ruch_pewny"] = Assistant.round(p.trust(c.start,c.end))}
        }
        return d
    }
    var inWords:String {path==nil ? kind.title.lowercased():"Twoje zdjęcie"}
}
extension Clip {
    // Numbers of the places whose shapes were not found yet. They do nothing until then.
    func unfound(_ grade:Grade,_ fps:Int,_ store:SmoothStore?)->[Int] {
        guard show==nil else {return []}
        let shapes = store.map{FoundStore(folder:$0.folder)}
        return grade.masks.indices.filter{k in
            !grade.masks[k].off && grade.masks[k].areas.contains{a in
                guard let q = a.quest else {return a.kind == .object}
                guard let shapes else {return true}
                let all = FoundStore.needs(q,self,fps);FoundShelf.shared.load(all,shapes);return !shapes.missing(all).isEmpty
            }
        }.map{$0+1}
    }
}
