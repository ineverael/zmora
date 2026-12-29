import Foundation

// What the assistant needs from the program to lay out a whole film: the user's own presets, parts of films chosen by hand and the rhythm measured before.
struct Kitchen {
    var own:[Preset] = []
    var parts:[String:[(Double,Double)]] = [:]
    var beats:[String:Beats.Found] = [:]
    var stills:URL?                 // where pictures of stopped films are kept
    // Built-in presets by their name, the user's own as U1, U2…
    func find(_ raw:String)->(Preset,String)? {
        let w = raw.lowercased()
        if let p = Preset.built.first(where:{$0.id==w}) {return (p,p.id)}
        guard w.hasPrefix("u"),let n = Int(w.dropFirst()),own.indices.contains(n-1) else {return nil}
        return (own[n-1],"U\(n)")
    }
}
// A whole film made by a preset. It is ready before the proposal is shown, because the work takes time.
struct Served {
    let project:Project
    let lines:[String]
    let names:[String:String]       // what stands for the labels in the lines
}
// Several photos shown by one clip, new or already on the timeline.
struct GroupEdit {
    var photos:[(label:String,photo:Show.Photo)] = []
    var kind:Show.Kind
    var every:Double?,long:Double?
    var after:String?               // a clip, or „poczatek”. Nothing means the end of the timeline
    var element:String?
    static let start = "poczatek"
}
struct DeliveryEdit {let to:Delivery,line:String}

extension Extra {
    static let cookTypes = ["uloz_presetem","grupa_zdjec","napisy_srt","kolejnosc","potnij","brzegi","powiel","usun_muzyke","odlacz_dzwiek","usun_znacznik","ustawienia_eksportu"]
    static let looks = Vibe.all.map{$0.id}
    static let amounts = ["mniej","polowa","wiecej"],tempos = ["wolne","zwykle","szybkie"]
    static let deliveries:[(String,Delivery.Preset)] = [("film_1080p",.film),("instagram",.instagram),("4k",.four),("wlasne",.own)]
    static let qualities:[(String,Delivery.Quality)] = [("zwykla",.normal),("wysoka",.high),("najwyzsza",.top)]
    static var cookSchema:[String:Any] {
        func word(_ t:String)->[String:Any] {["type":"string","description":t]}
        func pick(_ v:[String],_ t:String)->[String:Any] {["type":"string","enum":v,"description":t]}
        func yes(_ t:String)->[String:Any] {["type":"boolean","description":t]}
        func least(_ v:Double,_ t:String)->[String:Any] {["type":"number","minimum":v,"description":t]}
        let d:[String:Any] = ["preset":word("tylko dla uloz_presetem: nazwa z opis_dzialu, np. fpv, albo własny użytkownika, np. U1"),
            "filmy":["type":"array","minItems":1,"maxItems":Show.most,"items":["type":"string"],"description":"oznaczenia z biblioteki, np. [\"F1\",\"F2\"]. Dla uloz_presetem: z czego ułożyć film, pominięte = wszystko, co zaznaczył użytkownik. Dla grupa_zdjec: same zdjęcia"] as [String:Any],
            "dlugosc_s":least(0,"dla uloz_presetem od 5 do 600, 0 = cały utwór. Dla grupa_zdjec długość całej grupy"),
            "tempo_ciec":pick(tempos,"tylko dla uloz_presetem"),"wyglad":pick(looks,"tylko dla uloz_presetem, pominięty = wygląd presetu"),
            "uklad_zdjec":pick(Way.allCases.map{$0.rawValue},"stack stos, burst seria, grid siatka, prints odbitki, nest zdjęcie w zdjęciu, strip taśma. Tylko dla uloz_presetem: mix mieszane, punch uderzenie, single pojedynczo"),
            "udzial_zdjec":pick(amounts,"tylko dla uloz_presetem, gdy są filmy i zdjęcia"),"wariant":["type":"integer","minimum":0,"maximum":999,"description":"tylko dla uloz_presetem: inna liczba daje inne ujęcia"] as [String:Any],
            "dzwieki_na_cieciach":yes("tylko dla uloz_presetem"),"ruch_napisow":yes("tylko dla uloz_presetem"),"smugi":yes("tylko dla uloz_presetem"),
            "poczatek_utworu_s":least(0,"tylko dla uloz_presetem: od której sekundy utworu"),"mocne_wejscie_s":least(0,"tylko dla uloz_presetem: sekunda utworu, w której wchodzi mocna część"),
            "co_s":least(0.08,"tylko dla grupa_zdjec: co ile sekund następne zdjęcie"),"po":word("tylko dla grupa_zdjec: ujęcie, za którym stanie grupa, albo „poczatek”. Pominięte = koniec osi"),
            "srt":["type":"string","maxLength":200_000,"description":"tylko dla napisy_srt: cała treść napisów SRT, czasy w sekundach osi po wszystkich zmianach"] as [String:Any],
            "poczatek_o_s":["type":"number","description":"tylko dla brzegi: plus wydłuża na początku, minus skraca"] as [String:Any],"koniec_o_s":["type":"number","description":"tylko dla brzegi: plus wydłuża na końcu, minus skraca"] as [String:Any],
            "gotowe":pick(deliveries.map{$0.0},"tylko dla ustawienia_eksportu"),"w_4k":yes("tylko dla ustawienia_eksportu"),"kodek":pick(["h264","hevc"],"tylko dla ustawienia_eksportu"),"jakosc":pick(qualities.map{$0.0},"tylko dla ustawienia_eksportu"),
            "bity_10":yes("tylko dla ustawienia_eksportu, wymaga hevc"),"hdr":yes("tylko dla ustawienia_eksportu, wymaga hevc"),"rowna_glosnosc":yes("tylko dla ustawienia_eksportu: głośność jak na Instagramie i YouTube")]
        return d
    }
    private static func only(_ kind:String,_ c:[String:Any],_ keys:[String]) throws {
        guard c.keys.allSatisfy((keys+["typ"]).contains) else {throw Failure.message("Zmiana „\(kind)” ma pola: "+keys.joined(separator:", "))}
    }
    private static func word(_ kind:String,_ c:[String:Any],_ k:String) throws->String {
        guard let v = c[k] as? String,!v.isEmpty else {throw Failure.message("Zmiana „\(kind)” potrzebuje pola \(k).")};return v
    }
    private static func pick(_ c:[String:Any],_ k:String,_ all:[String]) throws->Int? {
        guard let raw = c[k] else {return nil}
        guard let i = (raw as? String).flatMap({all.firstIndex(of:$0)}) else {throw Failure.message("Pole \(k): "+all.joined(separator:", ")+".")};return i
    }
    // Changes that need nothing but their own fields.
    static func readCook(_ kind:String,_ c:[String:Any]) throws->Extra? {
        func only(_ keys:String...) throws {try Extra.only(kind,c,keys)}
        func word(_ k:String) throws->String {try Extra.word(kind,c,k)}
        switch kind {
        case "napisy_srt":
            try only("srt");let raw = try word("srt")
            guard raw.count<=200_000 else {throw Failure.message("Napisy SRT są za długie.")}
            let all = Subtitles.read(raw)
            guard !all.isEmpty else {throw Failure.message("Pole srt nie zawiera napisów. Każdy napis to wiersz z czasami, np. 00:00:01,000 --> 00:00:03,000, a pod nim tekst.")}
            guard all.count<=2000 else {throw Failure.message("Najwyżej 2000 napisów.")}
            return .subtitles(all)
        case "kolejnosc":
            try only("elementy")
            guard let l = c["elementy"] as? [String],(2...500).contains(l.count) else {throw Failure.message("Pole elementy: co najmniej dwa ujęcia w nowej kolejności, np. [\"3\",\"1\",\"2\"].")}
            return .order(l)
        case "potnij":
            try only("element","chwile_s")
            guard let l = c["chwile_s"] as? [Any],(1...50).contains(l.count) else {throw Failure.message("Pole chwile_s: od 1 do 50 sekund od początku ujęcia.")}
            return .cut(try word("element"),try l.map{try Assistant.number($0,"chwile_s",0...360000)})
        case "brzegi":
            try only("element","poczatek_o_s","koniec_o_s")
            let a = try c["poczatek_o_s"].map{try Assistant.number($0,"poczatek_o_s",-3600...3600)} ?? 0,b = try c["koniec_o_s"].map{try Assistant.number($0,"koniec_o_s",-3600...3600)} ?? 0
            guard a != 0 || b != 0 else {throw Failure.message("Podaj poczatek_o_s albo koniec_o_s.")}
            return .edges(try word("element"),a,b)
        case "usun_muzyke":try only("element");return .unsound(try word("element"))
        case "powiel":try only("element");return .copy(try word("element"))
        case "odlacz_dzwiek":try only("element");return .detach(try word("element"))
        case "usun_znacznik":try only("nazwa","element");return .unmark(try word("nazwa"),c["element"] as? String)
        default:return nil
        }
    }
    static func readDelivery(_ c:[String:Any],_ now:Delivery?) throws->Extra {
        guard let now else {throw Failure.message("Tutaj nie ma ustawień eksportu.")}
        try only("ustawienia_eksportu",c,["gotowe","w_4k","kodek","jakosc","bity_10","hdr","rowna_glosnosc"])
        guard c.count>1 else {throw Failure.message("Podaj gotowe, np. instagram, albo dokładne pola.")}
        var d = now
        if let i = try pick(c,"gotowe",deliveries.map{$0.0}) {let p = deliveries[i].1;if p == .own {d.preset = .own} else {d = Delivery(p);d.even = now.even}}
        // The exact settings are seen in the window only as the user's own ones.
        if ["w_4k","kodek","jakosc","bity_10","hdr"].contains(where:{c[$0] != nil}) {
            guard c["gotowe"]==nil || d.preset == .own else {throw Failure.message("Pola w_4k, kodek, jakosc, bity_10 i hdr działają tylko z gotowe: wlasne.")}
            d.preset = .own
            if let v = try Assistant.yes(c["w_4k"],"w_4k") {d.large = v}
            if let i = try pick(c,"kodek",["h264","hevc"]) {d.codec = i==0 ? .h264:.hevc}
            if let i = try pick(c,"jakosc",qualities.map{$0.0}) {d.quality = qualities[i].1}
            if let v = try Assistant.yes(c["bity_10"],"bity_10") {d.deep = v}
            if let v = try Assistant.yes(c["hdr"],"hdr") {d.hdr = v}
            guard d.codec == .hevc || (c["bity_10"] as? Bool != true && c["hdr"] as? Bool != true) else {throw Failure.message("10 bitów i HDR wymagają kodeka hevc.")}
            if d.codec == .h264 {d.deep = false;d.hdr = false}
        }
        if let v = try Assistant.yes(c["rowna_glosnosc"],"rowna_glosnosc") {d.even = v}
        guard d != now else {throw Failure.message("Te ustawienia eksportu już obowiązują.")}
        return .delivery(DeliveryEdit(to:d,line:"Ustawienia eksportu • "+d.said+". Eksport zaczynasz sam, a cofnięcie tej zmiany ich nie przywróci"))
    }
    @MainActor static func readGroup(_ c:[String:Any],_ r:Reach) async throws->Extra {
        try only("grupa_zdjec",c,["filmy","uklad_zdjec","co_s","dlugosc_s","po","element"])
        let kinds = Show.Kind.allCases.map{$0.rawValue}
        guard let k = try pick(c,"uklad_zdjec",kinds) else {throw Failure.message("Zmiana „grupa_zdjec” potrzebuje pola uklad_zdjec: "+kinds.joined(separator:", ")+".")}
        var e = GroupEdit(kind:Show.Kind.allCases[k])
        if c["element"] != nil {
            guard c.keys.allSatisfy(["typ","element","uklad_zdjec"].contains) else {throw Failure.message("Istniejącej grupie zmienisz tylko uklad_zdjec.")}
            e.element = try word("grupa_zdjec",c,"element");return .group(e)
        }
        guard let labels = c["filmy"] as? [String],(2...Show.most).contains(labels.count) else {throw Failure.message("Pole filmy: od 2 do \(Show.most) zdjęć z biblioteki, np. [\"F1\",\"F2\"].")}
        for l in labels {
            let f = try r.film(l);guard f.clip.still else {throw Failure.message("\(f.label) to film. Grupa składa się z samych zdjęć.")}
            let m = await Still.look(f.clip.path)?.middle ?? CGPoint(x:0.5,y:0.45)
            e.photos.append((f.label,Show.Photo(path:f.clip.path,x:min(1,max(0,m.x)),y:min(1,max(0,m.y)))))
        }
        e.every = try c["co_s"].map{try Assistant.number($0,"co_s",e.kind.least...60)};e.long = try c["dlugosc_s"].map{try Assistant.number($0,"dlugosc_s",0.5...(Still.span-Still.middle))}
        e.after = try c["po"].map{_ in try word("grupa_zdjec",c,"po")}
        return .group(e)
    }
    // The preset sees only the films and music marked by the user. All of the library stays in the project.
    @MainActor static func readPreset(_ c:[String:Any],_ r:Reach,_ kitchen:Kitchen?) async throws->Extra {
        let kind = "uloz_presetem"
        guard let kitchen else {throw Failure.message("Tutaj nie ma presetów.")}
        try only(kind,c,["preset","filmy","utwor","dlugosc_s","tempo_ciec","wyglad","tekst","uklad_zdjec","udzial_zdjec","wariant","dzwieki_na_cieciach","ruch_napisow","smugi","poczatek_utworu_s","mocne_wejscie_s"])
        guard let (preset,label) = kitchen.find(try word(kind,c,"preset")) else {throw Failure.message("Nie ma takiego presetu. Wbudowane: "+Preset.built.map{$0.id}.joined(separator:", ")+(kitchen.own.isEmpty ? ".":", własne: U1–U\(kitchen.own.count)."))}
        guard r.range==nil else {throw Failure.message("Preset układa cały film od nowa. Poproś użytkownika, żeby w zakładce AI wybrał zakres „Cała oś”.")}
        var films = r.films
        if let raw = c["filmy"] {guard let l = raw as? [String],!l.isEmpty else {throw Failure.message("Pole filmy: lista, np. [\"F1\",\"F2\"].")};films = try l.map(r.film)}
        guard !films.isEmpty,Set(films.map{$0.label}).count==films.count else {throw Failure.message(films.isEmpty ? "Użytkownik nie zaznaczył filmów ani zdjęć do przejrzenia w zakładce AI.":"Ten sam film jest podany dwa razy.")}
        let song = try c["utwor"].map{_ in try r.tune(try word(kind,c,"utwor"))}
        var recipe = Recipe();recipe.preset = preset.id;recipe.song = song?.clip.path;recipe.seconds = song==nil ? 30:0
        if let v = c["dlugosc_s"] {
            let s = try Assistant.number(v,"dlugosc_s",0...Recipe.span.upperBound)
            guard s==0 ? song != nil:s>=Recipe.span.lowerBound else {throw Failure.message(s==0 ? "Długość 0 to cały utwór, więc podaj też utwor.":"Film z presetu trwa od 5 do 600 s.")}
            recipe.seconds = s
        }
        if let i = try pick(c,"tempo_ciec",tempos) {recipe.tempo = i}
        if let i = try pick(c,"wyglad",looks) {recipe.look = looks[i]}
        if let i = try pick(c,"uklad_zdjec",Way.allCases.map{$0.rawValue}) {recipe.way = Way.allCases[i]}
        if let i = try pick(c,"udzial_zdjec",amounts) {recipe.photos = i}
        if c["tekst"] != nil {recipe.words = Proposal.text(try word(kind,c,"tekst"),Title.most)}
        if let v = c["wariant"] {recipe.seed = Int(try Assistant.number(v,"wariant",0...999))}
        recipe.sounds = try Assistant.yes(c["dzwieki_na_cieciach"],"dzwieki_na_cieciach") ?? false;recipe.moving = try Assistant.yes(c["ruch_napisow"],"ruch_napisow") ?? true;recipe.blur = try Assistant.yes(c["smugi"],"smugi") ?? true
        guard song != nil || (c["poczatek_utworu_s"]==nil && c["mocne_wejscie_s"]==nil) else {throw Failure.message("Pola poczatek_utworu_s i mocne_wejscie_s potrzebują pola utwor.")}
        if let s = song {
            recipe.begin = try c["poczatek_utworu_s"].map{try Assistant.number($0,"poczatek_utworu_s",s.clip.start...max(s.clip.start,s.clip.end-Recipe.span.lowerBound))}
            recipe.drop = try c["mocne_wejscie_s"].map{try Assistant.number($0,"mocne_wejscie_s",s.clip.start...s.clip.end)}
        }
        // The best places are chosen from the measurements, so all films have to be measured first.
        let end = Date().addingTimeInterval(20)
        var waiting = films.filter{!$0.clip.still && Seen.get($0.clip.path)==nil && FileManager.default.fileExists(atPath:$0.clip.path)}
        while !waiting.isEmpty {
            for f in waiting {if case .success(let t)? = await Survey.shared.ask(f.clip) {Seen.put(f.clip.path,t);waiting.removeAll{$0.label==f.label}} else if case .failure? = await Survey.shared.ask(f.clip) {waiting.removeAll{$0.label==f.label}}}
            if waiting.isEmpty {break}
            guard Date()<end else {throw Failure.message("Filmy \(waiting.map{$0.label}.joined(separator:", ")) jeszcze się mierzą. Wywołuj zmierz_filmy, aż w_toku będzie puste, i zaproponuj preset ponownie.")}
            try await Task.sleep(nanoseconds:150_000_000)
        }
        var beats = kitchen.beats
        if let s = song,beats[s.clip.path]==nil {beats[s.clip.path] = try? await Beats.whole(s.clip)}
        var base = r.project;base.sources = films.map{$0.clip}
        let cook = await Cook.gather(base,recipe,preset,beats,parts:kitchen.parts)
        guard preset.shots.allSatisfy({$0.hold != true}) || kitchen.stills != nil else {throw Failure.message("Tego presetu nie da się teraz użyć.")}
        let dish = try await cook.serve(kitchen.stills ?? URL(fileURLWithPath:NSTemporaryDirectory()))
        var p = dish.project;p.sources = r.project.library
        var lines = ["Cały film od nowa • preset "+label+String(format:", %.1f s, ujęć: %d",p.length,p.clips.count)]
        if !r.project.clips.isEmpty {lines.append("Zastępuje to, co jest teraz na osi: ujęcia, przebitki, dźwięki, napisy i pasy. Biblioteka zostaje")}
        if let s = song {lines.append("Muzyka "+s.label+" • od "+clock(dish.from)+" utworu")}
        if dish.short {lines.append("Materiału wystarczyło na krótszy film")}
        return .preset(Served(project:p,lines:lines,names:[label:preset.own ? preset.name:trName(preset.name)].merging(song.map{[$0.label:$0.clip.name]} ?? [:]){a,_ in a}))
    }
    // timed: is this element cut or sped up in the same proposal?
    func applyCook(_ n:inout Project,_ reach:Reach,timed:(String)->Bool) throws->[String] {
        func whole(_ label:String) throws->Reach.Item {
            let i = try reach.item(label);guard i.whole else {throw Failure.message("Element \(i.label) wystaje poza wybrany zakres.")}
            guard !timed(i.label) else {throw Failure.message("Element \(i.label) ma w tej propozycji także cięcie lub zmianę prędkości. Zaproponuj to osobno.")};return i
        }
        func main(_ label:String) throws->(Reach.Item,Int) {
            let i = try whole(label);guard i.kind == .ujecie else {throw Failure.message("Element \(i.label) nie leży na głównej ścieżce.")}
            guard let k = n.clips.firstIndex(where:{$0.id==i.id}) else {throw Failure.message("Brak ujęcia \(i.label).")};return (i,k)
        }
        func times(_ v:Double)->String {String(format:"%.2f s",abs(v)).replacingOccurrences(of:".",with:",")}
        switch self {
        case .preset(let s):n = s.project;return s.lines
        case .delivery(let e):return [e.line]
        case .subtitles(let all):
            let low = reach.range?.lowerBound ?? 0,high = reach.range?.upperBound ?? .infinity
            guard all.allSatisfy({$0.from>=low-0.001 && $0.to<=high+0.001}) else {throw Failure.message(String(format:"Napisy muszą leżeć w wybranym zakresie, od %.2f do %.2f s osi.",low,high))}
            let had = n.titles.count,lost = n.addSubtitles(all),done = n.titles.count-had
            guard done>0 else {throw Failure.message(String(format:"Żaden napis nie mieści się w filmie, który trwa %.2f s.",n.length))}
            return ["Napisy SRT • dodane: \(done)"+(lost>0 ? ", pominięte za końcem filmu albo za krótkie: \(lost)":"")]
        case .order(let labels):
            let all = try labels.map(main);guard Set(all.map{$0.0.id}).count==all.count else {throw Failure.message("To samo ujęcie jest podane dwa razy.")}
            // The listed clips share the places they have now. A transition belongs to its place, not to the clip.
            let places = all.map{$0.1}.sorted(),new = all.map{n.clips[$0.1]},joins = places.map{n.clips[$0].join}
            guard places != all.map({$0.1}) else {return []}
            for (k,i) in places.enumerated() {n.clips[i] = new[k];n.clips[i].join = joins[k]}
            return ["Nowa kolejność ujęć • "+all.map{$0.0.label}.joined(separator:", ")]
        case .cut(let label,let times):
            let (i,_) = try main(label)
            // From the last one, so the part on the left keeps its identity.
            for t in Set(times).sorted(by:>) {
                guard t>=0.05,t<=i.clip.length-0.05,let k = n.clips.firstIndex(where:{$0.id==i.id}) else {throw Failure.message(String(format:"Pole chwile_s: ujęcie %@ trwa %.3f s, a z każdej strony cięcia musi zostać 0,05 s.",i.label,i.clip.length))}
                try n.cut(k,n.offset(k)+n.clips[k].moment(of:i.clip.source(at:t)),.split)
            }
            return ["Ujęcie \(i.label) • podzielone na części: \(Set(times).count+1)"]
        case .edges(let label,let a,let b):
            let i = try whole(label),before = n
            func ends(_ p:Project)->(Double,Double) {let c = p.clips.first{$0.id==i.id} ?? p.layers.first{$0.clip.id==i.id}?.clip ?? i.clip;return (c.start,c.end)}
            func move(_ e:Edge,_ d:Double) throws {
                if let k = n.clips.firstIndex(where:{$0.id==i.id}) {try n.trim(k,e,by:d)} else if let l = n.layers.first(where:{$0.clip.id==i.id}) {try n.trimLayer(l.id,e,by:d)}
            }
            if a != 0 {try move(.start,-a)}
            if b != 0 {try move(.end,b)}
            let old = ends(before),new = ends(n);var parts:[String] = []
            for (asked,moved,word) in [(a,old.0-new.0,"początek"),(b,new.1-old.1,"koniec")] where asked != 0 {
                guard abs(moved)>0.0005 else {throw Failure.message("Nagranie elementu \(i.label) nie ma zapasu: "+word+" się nie przesunie. Sprawdź zapas_nagrania_s.")}
                parts.append(word+(moved>0 ? " dłuższy o ":" krótszy o ")+times(moved)+" nagrania")
            }
            return [(i.kind == .ujecie ? "Ujęcie ":(i.kind == .przebitka ? "Przebitka ":"Dźwięk "))+i.label+" • "+parts.joined(separator:", ")]
        case .unsound(let label):
            let i = try reach.item(label);guard i.whole else {throw Failure.message("Element \(i.label) wystaje poza wybrany zakres.")}
            guard i.kind == .dzwiek,let k = n.layers.firstIndex(where:{$0.clip.id==i.id}) else {throw Failure.message("Element \(i.label) to nie muzyka na osi. Podaj np. D1.")}
            let what = n.sort(n.layers[k]);guard what != .otoczenie else {throw Failure.message("Element \(i.label) to dźwięk otoczenia, usuwa go usun_dzwiek.")}
            n.layers.remove(at:k)
            return ["Dźwięk \(i.label) • "+(what == .muzyka ? "usunięcie muzyki z osi, plik zostaje w bibliotece":"usunięcie odłączonego dźwięku, jego ujęcie będzie bez dźwięku")]
        case .detach(let label):
            let (i,k) = try main(label);guard !i.clip.still,!n.clips[k].muted else {throw Failure.message("Ujęcie \(i.label) nie ma dźwięku, który można odłączyć.")}
            _ = try n.detachSound(k);return ["Ujęcie \(i.label) • dźwięk odłączony na osobną ścieżkę"]
        case .copy(let label):
            let (i,k) = try main(label);_ = try n.paste(n.copy([i.id]),at:n.offset(k+1));return ["Ujęcie \(i.label) • kopia zaraz za nim"]
        case .unmark(let name,let label):
            let owner = try label.map{try reach.item($0).id}
            let mine = n.marks.filter{m in m.name.lowercased()==name.lowercased() && (owner.map{$0==m.pin.clip} ?? true) && (reach.project.moment(m.pin).map{t in reach.range?.contains(t) ?? true} ?? false)}
            guard mine.count==1 else {throw Failure.message(mine.isEmpty ? "Nie ma znacznika o tej nazwie w wybranym zakresie.":"Jest kilka znaczników o tej nazwie. Podaj też element.")}
            n.marks.removeAll{$0.id==mine[0].id};return ["Znacznik „\(mine[0].name)” • usunięcie"]
        case .group(let e):
            if let label = e.element {
                let i = try reach.item(label);guard i.whole,let k = n.clips.firstIndex(where:{$0.id==i.id}),n.clips[k].show != nil else {throw Failure.message("Element \(i.label) to nie grupa zdjęć z głównej ścieżki.")}
                guard n.clips[k].show?.kind != e.kind else {return []}
                n.clips[k].show?.kind = e.kind;return ["Ujęcie \(i.label) • układ zdjęć: "+e.kind.title]
            }
            let every = max(e.kind.least,e.every ?? max(0.5,e.kind.least)),long = min(Still.span-Still.middle,e.long ?? every*Double(e.photos.count))
            var at = n.clips.count,after = "na końcu osi"
            if let w = e.after?.lowercased() {
                if w==GroupEdit.start {at = 0;after = "na początku osi"} else {let (i,k) = try main(w);at = k+1;after = "za ujęciem "+i.label}
            }
            var c = Clip(path:e.photos[0].photo.path,start:Still.middle,end:Still.middle+long)
            let cuts = (0..<Show.most).map{Still.middle+Double($0)*every}.filter{$0<c.end-0.02}
            c.show = Show(kind:e.kind,photos:e.photos.map{$0.photo},cuts:cuts);guard c.show?.valid==true else {throw Failure.message("Nie da się ułożyć takiej grupy zdjęć.")}
            n.clips.insert(c,at:at);n.version = max(2,n.version)
            return ["Grupa zdjęć: \(e.photos.count) • układ: "+e.kind.title+", "+times(long)+", "+after+(cuts.count<e.photos.count ? ". Starczy czasu na zdjęć: \(cuts.count)":"")]
        default:return []
        }
    }
    // Real names in place of the labels, for the user's eyes.
    var names:[String:String] {if case .preset(let s) = self {return s.names};return [:]}
}
extension Delivery {
    // The montage was set for a size, so the export begins with it.
    // Settings from a proposal the user accepted stay as they were accepted, each time the window opens, until the size of the montage changes.
    func opened(four:Bool,kept:Bool?)->Delivery {
        guard kept != four,preset == (four ? .film:.four) else {return self}
        var d = Delivery(four ? .four:.film);d.even = even;return d
    }
    var word:String {Extra.deliveries.first{$0.1==preset}?.0 ?? ""}
    // In the assistant's language, put together from small words.
    var said:String {
        let main:String
        switch preset {
        case .film:main = "Film 1080p"
        case .instagram:main = "Instagram"
        case .four:main = "4K"
        case .own:main = "własne: "+(large ? "4K":"1080p")+", "+codec.title+", jakość "+["zwykła","wysoka","najwyższa"][Quality.allCases.firstIndex(of:quality)!]+(ten ? ", 10 bitów":"")+(bright ? ", HDR":"")
        }
        return main+(even ? ", równa głośność":", głośność bez zmian")
    }
    var told:[String:Any] {
        ["gotowe":word,"w_4k":large,"kodek":codec.rawValue,"jakosc":Extra.qualities.first{$0.1==quality}!.0,"bity_10":ten,"hdr":bright,"rowna_glosnosc":even]
    }
}
