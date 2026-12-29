import Foundation

// Newer things the assistant may propose, beside the ones in Change.
enum Extra {
    case style(items:[String]?,StyleEdit)       // without items: everything in the allowed range
    case keepStyle(String,String)               // look of a clip saved under a name, when the user agrees
    case frameEnd(String,Framing?)
    case steady(String,SteadyEdit)
    case wind(String,Double)
    case even(String,Bool)                      // jumps of brightness made by the camera
    case sky([String],SkyEdit)                  // another sky. Its work is in DodatkiNieba.swift
    case duck(String,Double)
    case guide(String,Bool)
    case swap(String,String)
    case replace(String,String,Double)
    case keepLook(String,String)
    case wearLook(String,Int)
    case metro(Metro?)
    case sound(Bank.Sound,[Double],Double)      // moments of the timeline after all other changes
    case bars(BarsEdit)
    case unbars(String)
    case erase(String,String)
    case unerase(String,Int)
    // Tracks, places in the frame, time. Their work is in DodatkiOs.swift.
    case place(String,PlacingEdit)
    case row(String,Int,at:Double?)
    case turn(String,Bool,sound:Bool?)
    case lock(String)
    case curve(String,Pace)
    case slide(String,Double)
    case roll(String,Double)
    case fragment(Fragment?)
    case song(String,Refit.Plan)
    // Effects. Their work is in DodatkiEfekty.swift.
    case trick([String],TrickEdit)
    case untrick([String],Trick.Kind?)
    // Matching and groups of colour. Their work is in WspolneAI.swift.
    case shared(SharedEdit)
    // These change what lies in a place, so they go after everything that speaks of the old one.
    var late:Bool {switch self {case .swap,.replace,.row,.turn,.lock,.roll,.fragment,.song,.sound:return true;default:return false}}
    var about:[String] {
        switch self {
        case .style(let l,_):return l ?? []
        case .keepStyle(let l,_),.frameEnd(let l,_),.steady(let l,_),.wind(let l,_),.even(let l,_),.duck(let l,_),.guide(let l,_),.replace(let l,_,_),.keepLook(let l,_),.wearLook(let l,_),.erase(let l,_),.unerase(let l,_):return [l]
        case .place(let l,_),.row(let l,_,_),.turn(let l,_,_),.lock(let l),.curve(let l,_),.slide(let l,_),.roll(let l,_),.song(let l,_):return [l]
        case .swap(let a,let b):return [a,b]
        case .trick(let l,_),.untrick(let l,_):return l
        case .sky(let l,_):return l
        case .shared(let e):return e.about
        case .bars(let e):return [e.element,e.over].compactMap{$0}
        case .metro,.unbars,.fragment,.sound:return []
        }
    }
}
struct StyleEdit {
    var style:Style?,label:String?
    var remove = false
    var strength:Double?
    var effects:[String:Double] = [:]
    func on(_ old:Worn?) throws->Worn? {
        if remove {return nil}
        guard var w = style.map({Worn(style:$0,strength:1)}) ?? old else {throw Failure.message("nie ma jeszcze stylu. Podaj pole styl, np. mroczny.")}
        if let strength {w.strength = strength}
        for x in Effects.all {if let v = effects[x.word] {w.style.effects[keyPath:x.key] = v}}
        return w
    }
    // The assistant's own words for the user, with a label in place of the user's name for a style.
    var text:String {
        if remove {return "bez stylu"}
        var d = [(style.map{"styl "+(label?.hasPrefix("U")==true ? label!:$0.name)} ?? "siła stylu")+((strength.map{" "+Blur.percent($0)}) ?? (style==nil ? " bez zmian":""))]
        for x in Effects.all {if let v = effects[x.word] {d.append(x.title.lowercased()+" "+Blur.percent(v))}}
        return d.joined(separator:", ")
    }
    static func read(_ d:[String:Any],_ shelf:StyleShelf) throws->StyleEdit {
        var e = StyleEdit()
        if let raw = d["styl"] {
            guard let w = raw as? String else {throw Failure.message("Pole styl: nazwa z odczytaj_style, np. mroczny albo U1, lub „brak”.")}
            if w.lowercased()=="brak" {e.remove = true}
            else {
                guard let s = shelf.find(w) else {throw Failure.message("Nie ma stylu „"+String(w.prefix(20))+"”. Sprawdź odczytaj_style.")}
                e.style = s;e.label = shelf.label(s)
            }
        }
        e.strength = try d["sila"].map{try Assistant.number($0,"sila",0...1)}
        if let raw = d["efekty"] {
            guard let all = raw as? [String:Any],all.keys.allSatisfy({k in Effects.all.contains{$0.word==k}}) else {throw Failure.message("Pole efekty: "+Effects.all.map{$0.word}.joined(separator:", ")+", każdy od 0 do 1.")}
            for (k,v) in all {e.effects[k] = try Assistant.number(v,k,0...1)}
        }
        guard !e.remove || (e.strength==nil && e.effects.isEmpty) else {throw Failure.message("Styl „brak” nie ma siły ani efektów.")}
        guard e.remove || e.style != nil || e.strength != nil || !e.effects.isEmpty else {throw Failure.message("Podaj styl, sila albo efekty.")}
        return e
    }
}
extension StyleShelf {
    init() {self.init(URL(fileURLWithPath:"/dev/null/Style"))}
}
extension Worn {
    // For the assistant. The user's own names stay here.
    func told(_ shelf:StyleShelf)->[String:Any] {
        var d:[String:Any] = ["styl":shelf.label(style) ?? "zapisany w projekcie","sila":Assistant.round(strength)]
        let e = style.effects.told;if !e.isEmpty {d["efekty"] = e}
        return d
    }
}
extension Effects {
    var told:[String:Double] {Dictionary(uniqueKeysWithValues:Effects.all.filter{self[keyPath:$0.key]>0}.map{($0.word,Assistant.round(self[keyPath:$0.key]))})}
}
extension Style {
    // What it does to a picture, in the same numbers as a LUT.
    var told:[String:Any] {
        let g = Grader(Grade(),dye:Worn(style:self).dye);var v:[SIMD3<Float>] = []
        for b in 0..<17 {for y in 0..<17 {for r in 0..<17 {v.append(SIMD3<Float>(g(SIMD3(Double(r),Double(y),Double(b))/16)))}}}
        var d:[String:Any] = [:]
        for (n,x) in Lut(size:17,values:v).effect {d[n] = Assistant.round(x)}
        if grade.vignette != 0 {d["winieta"] = Assistant.round(grade.vignette)};if grade.grain != 0 {d["ziarno"] = Assistant.round(grade.grain)}
        if !effects.empty {d["efekty"] = effects.told}
        return d
    }
}
extension Extra {
    static let types = ["styl","zapisz_styl","stabilizacja","wiatr","wyrownaj_jasnosc","podmien_niebo","sciszanie","tylko_do_montazu","zamien","podmien","zapisz_wersje","wersja_koloru","metronom","pasy","usun_pasy","usun_obiekt","cofnij_usuniecie","dzwiek_z_bazy"]+trackTypes+trickTypes+sharedTypes
    static let words = """
     styl: elementy albo caly_film: true, oraz styl z odczytaj_style (albo „brak”), sila i efekty. Pominięty styl zmienia tylko siłę lub efekty. zapisz_styl: element i nazwa, zapisuje wygląd ujęcia na listę stylów użytkownika. \
    stabilizacja: element i sila 0–1, usuwa drgania kamery kosztem lekkiego powiększenia. Gdy element ma zyroskop „jest”, działa z danych kamery i ma też pola najwieksze_powiekszenie, prostowanie, horyzont, falowanie i poprawka_zyroskopu, a zyroskop: false wraca do liczenia z obrazu. wiatr: element i sila 0–1, usuwa szum wiatru z jego dźwięku. wyrownaj_jasnosc: element i wlacz, wyrównuje nagłe skoki jasności, które zrobiła kamera, w kafelku Światło. Powolne zmiany zostają. sciszanie: element z muzyką i sila 0–1, o ile muzyka cichnie, gdy ktoś mówi. \
    tylko_do_montazu: element z muzyką i wlacz, słychać ją w podglądzie, a gotowy film jej nie ma. zamien: element i z, dwa ujęcia zamieniają się miejscami. podmien: element, film i od, inny film w miejsce ujęcia z tą samą długością, kolorem i napisami. \
    zapisz_wersje: element i nazwa, zapisuje obecny kolor jako wersję. wersja_koloru: element i numer, wraca do zapisanej wersji. metronom: tempo_bpm, pierwszy_s i takt albo wlacz: false. \
    pasy: czarne pasy kinowe wysuwają się z góry i z dołu. Nowe: przebitka (pełne zamknięcie dokładnie na całą przebitkę) albo element z od i do, oraz wysokosc, wsuwanie, wysuwanie. Istniejące: pasy, np. B1. usun_pasy: pasy. \
    usun_obiekt: element i proba, np. W1 z sprawdz_usuniecie, Zmora wypełni to miejsce tłem w całym ujęciu. cofnij_usuniecie: element i numer z usuniete_obiekty. \
    dzwiek_z_bazy: nagranie (słowo z odczytaj_dzwieki, np. swist), chwile (lista sekund osi po wszystkich zmianach tej propozycji, w nich wypada najmocniejszy moment) i glosnosc, domyślnie 0.7. \
    kadr ma też pole kadr_koniec: kadr na końcu ujęcia, Zmora przesuwa go płynnie, „brak” zatrzymuje ruch.
    """+" "+SkyEdit.words
    static let guidance = """
     Dźwięki z bazy (odczytaj_dzwieki) to prawdziwe nagrania, działają bez internetu: świsty, uderzenia, rower i dron. Używaj ich najpierw, a szukaj_dzwieku dopiero, gdy czegoś brakuje. Świst albo uderzenie na cięciu lub przejściu to typ dzwiek_z_bazy z chwilą równą początkowi ujęcia. Nie dawaj ich na każde cięcie, wystarczą najważniejsze, i zmieniaj nagrania. Piasta, koła, szuter i lot drona to tło ujęcia: typ dodaj_dzwiek, nagranie z bazy i tempo obraz. \
     Wygląd całego filmu to styl: najpierw wyrównaj ujęcia korekcją (ekspozycja, temperatura, odcien), potem daj jeden typ styl z caly_film: true. Wyglądu nie wpisuj do korekcja. Siła zwykle 0.6–1. Efekty oszczędnie, najwyżej dwa naraz. Styl spróbujesz w zmierz_obraz i pokaz_klatki. \
    Przed większą zmianą koloru zapisz obecny kolor typem zapisz_wersje, jeśli użytkownik chce porównywać. Użytkownik sam może cofnąć każdą Twoją zmianę w historii. \
    Mocne drgania (zmierz_filmy, zmierz_obraz) poprawia stabilizacja, zwykle 0.5–0.8. Gdy użytkownik mówi, że po stabilizacji z żyroskopu obraz dalej drży (tak bywa z DJI O4 Pro z 2026 roku), daj poprawka_zyroskopu 1. Prostowanie i horyzont tylko na prośbę, w locie akrobacyjnym horyzont zostaw na 0. Szum wiatru w dźwięku ujęcia usuwa wiatr. Gdy w filmie ktoś mówi, a gra muzyka, dodaj sciszanie około 0.6. \
    Pasy kinowe (pasy) dawaj raz lub dwa razy w filmie. Ruszają na końcu wypowiedzi, pełne zamknięcie wypada na cięciu, najlepiej na uderzeniu muzyki. Nie słyszysz słów: koniec wypowiedzi oceń z zmierz_dzwiek i powiedz, że to przybliżenie. Przed propozycją sprawdź na klatce, jeśli jest zgoda, czy ważne rzeczy, np. głowa, nie leżą w miejscu pasów. \
    Usuwanie rzeczy z obrazu: zaznacz obiekt z cieniem i małym zapasem, zawsze najpierw sprawdz_usuniecie. Gdy dobry_wynik jest false, powiedz to wprost i zaproponuj przycięcie, inny kadr albo przebitkę. Próbuj na początku, w środku i na końcu ujęcia. Nie obiecuj czystego wyniku dla wody, liści tuż przy kamerze i dużych rzeczy. dorysuj to tło wymyślone przez AI: zawsze o tym mów. Modelu nie pobierzesz sam, poproś użytkownika. Gdy mała rzecz tylko razi kolorem, lepsza jest maska albo barwy. \
    Wolny ruch kadru (kadr_koniec z powiekszenie większym o 0.05–0.15) ożywia nieruchome ujęcia. \
    Element z polem zdjecie to nieruchome zdjęcie: dodawaj je na 3–5 s od od_s, potem w osobnej propozycji daj mu wolny ruch kadru. Nie zmieniaj mu prędkości, rozmycia ani stabilizacji. \
    Pole rytm w odczytaj_montaz to uderzenia wystukane przez użytkownika lub metronom, w sekundach osi. Są ważniejsze niż zmierz_rytm: gdy są, tnij do nich. Muzyki z Instagrama nie ma w gotowym filmie: użytkownik doda ją tam sam, a Zmora pokaże, którą sekundę utworu ustawić.
    """
    static var schema:[String:Any] {
        return ["chwile":["type":"array","minItems":1,"maxItems":40,"items":["type":"number","minimum":0],"description":"tylko dla dzwiek_z_bazy: sekundy osi"],"pasy":["type":"string","description":"np. B1, istniejące pasy"],"przebitka":["type":"string","description":"np. P1, tylko dla pasy"],"wysokosc":["description":"tylko dla pasy: część wysokości na jeden pas od 0.03 do 0.3 albo „kinowe”"],"wsuwanie":["type":"number","minimum":0,"maximum":3,"description":"tylko dla pasy, sekundy, domyślnie 0.7"],"wysuwanie":["type":"number","minimum":0,"maximum":3],
            "caly_film":["type":"boolean","description":"dla styl i dopasuj_kolor, zamiast elementy"],"sila":["type":"number","minimum":0,"maximum":1,"description":"dla styl, stabilizacja, wiatr, sciszanie i efekt"],
            "efekty":effects,"z":["type":"string","description":"tylko dla zamien: drugie ujęcie"],"numer":["type":"integer","minimum":1,"description":"dla wersja_koloru i cofnij_usuniecie"],"proba":["type":"string","description":"tylko dla usun_obiekt, np. W1"],
            "tempo_bpm":["type":"number","minimum":40,"maximum":240],"pierwszy_s":["type":"number","minimum":0,"description":"chwila pierwszego mocnego uderzenia na osi"],"takt":["type":"integer","minimum":1,"maximum":12]].merging(trackSchema){a,_ in a}.merging(trickSchema){a,_ in a}.merging(sharedSchema){a,_ in a}.merging(SteadyEdit.schema){a,_ in a}.merging(SkyEdit.schema){a,_ in a}
    }
    static var effects:[String:Any] {
        ["type":"object","description":"efekty stylu, 0 wyłącza","properties":Dictionary(uniqueKeysWithValues:Effects.all.map{($0.word,["type":"number","minimum":0,"maximum":1,"description":$0.title] as [String:Any])}),"additionalProperties":false]
    }
    // Nil when the type is not one of these.
    static func read(_ kind:String,_ c:[String:Any],_ shelf:StyleShelf) throws->Extra? {
        guard types.contains(kind),!sharedTypes.contains(kind) else {return nil}
        if let x = try readTrack(kind,c) {return x}
        if let x = try readTrick(kind,c) {return x}
        func only(_ keys:String...) throws {guard c.keys.allSatisfy((keys+["typ"]).contains) else {throw Failure.message("Zmiana „\(kind)” ma pola: "+keys.joined(separator:", "))}}
        func word(_ k:String) throws->String {guard let v = c[k] as? String,!v.isEmpty else {throw Failure.message("Zmiana „\(kind)” potrzebuje pola \(k).")};return v}
        func part() throws->Double {try Assistant.number(c["sila"],"sila",0...1)}
        switch kind {
        case "styl":
            try only("elementy","caly_film","styl","sila","efekty")
            let all = try Assistant.yes(c["caly_film"],"caly_film") ?? false,list = c["elementy"] as? [String]
            guard all != (c["elementy"] != nil) else {throw Failure.message("Podaj elementy, np. [\"1\",\"2\"], albo caly_film: true, nie oba naraz.")}
            guard all || (1...200).contains(list?.count ?? 0) else {throw Failure.message("Pole elementy: lista ujęć, np. [\"1\",\"2\"].")}
            return .style(items:all ? nil:list,try StyleEdit.read(c,shelf))
        case "zapisz_styl":
            try only("element","nazwa")
            guard shelf.own.count<StyleShelf.most else {throw Failure.message("Użytkownik ma już \(StyleShelf.most) własnych stylów. Najpierw musi któryś usunąć.")}
            return .keepStyle(try word("element"),try word("nazwa"))
        case "stabilizacja":
            guard c.keys.allSatisfy((SteadyEdit.keys+["typ","element"]).contains) else {throw Failure.message("Zmiana „stabilizacja” ma pola: element, "+SteadyEdit.keys.joined(separator:", "))}
            return .steady(try word("element"),try SteadyEdit.read(c))
        case "wiatr":try only("element","sila");return .wind(try word("element"),try part())
        case "podmien_niebo":
            guard c.keys.allSatisfy((SkyEdit.keys+["typ","element","elementy"]).contains) else {throw Failure.message("Zmiana „podmien_niebo” ma pola: element albo elementy, "+SkyEdit.keys.joined(separator:", "))}
            guard (c["element"]==nil) != (c["elementy"]==nil),let l = try c["elementy"]==nil ? [word("element")]:(c["elementy"] as? [String]),(1...200).contains(l.count) else {throw Failure.message("Podaj element albo elementy, np. [\"1\",\"2\"].")}
            return .sky(l,try SkyEdit.read(c))
        case "wyrownaj_jasnosc":try only("element","wlacz");return .even(try word("element"),try Assistant.yes(c["wlacz"],"wlacz") ?? true)
        case "sciszanie":try only("element","sila");return .duck(try word("element"),try part())
        case "tylko_do_montazu":try only("element","wlacz");return .guide(try word("element"),try Assistant.yes(c["wlacz"],"wlacz") ?? true)
        case "dzwiek_z_bazy":
            try only("nagranie","chwile","glosnosc")
            guard let s = Bank.find(try word("nagranie")) else {throw Failure.message("Nie ma takiego nagrania w bazie. Sprawdź odczytaj_dzwieki.")}
            guard let raw = c["chwile"] as? [Any],(1...40).contains(raw.count) else {throw Failure.message("Pole chwile: od 1 do 40 sekund osi.")}
            return .sound(s,try raw.map{try Assistant.number($0,"chwile",0...360000)},try c["glosnosc"].map{try Assistant.number($0,"glosnosc",0...2)} ?? 0.7)
        case "zamien":try only("element","z");return .swap(try word("element"),try word("z"))
        case "podmien":try only("element","film","od");return .replace(try word("element"),try word("film"),try Assistant.number(c["od"],"od",0...360000))
        case "zapisz_wersje":try only("element","nazwa");return .keepLook(try word("element"),try word("nazwa"))
        case "wersja_koloru":try only("element","numer");return .wearLook(try word("element"),Int(try Assistant.number(c["numer"],"numer",1...100)))
        case "pasy":
            guard c.keys.allSatisfy((BarsEdit.keys+["typ"]).contains) else {throw Failure.message("Zmiana „pasy” ma pola: "+BarsEdit.keys.joined(separator:", "))}
            return .bars(try BarsEdit.read(c))
        case "usun_obiekt":try only("element","proba");return .erase(try word("element"),try word("proba"))
        case "cofnij_usuniecie":try only("element","numer");return .unerase(try word("element"),Int(try Assistant.number(c["numer"],"numer",1...Double(Erase.most))))
        case "usun_pasy":try only("pasy");return .unbars(try word("pasy"))
        default:
            try only("wlacz","tempo_bpm","pierwszy_s","takt")
            if try Assistant.yes(c["wlacz"],"wlacz")==false {return .metro(nil)}
            var m = Metro();m.bpm = try Assistant.number(c["tempo_bpm"],"tempo_bpm",40...240)
            if let v = c["pierwszy_s"] {m.from = try Assistant.number(v,"pierwszy_s",0...3600)}
            if let v = c["takt"] {m.bar = Int(try Assistant.number(v,"takt",1...12))}
            return .metro(m)
        }
    }
    // Changes the montage and says what was done. timed: is this element cut or sped up in the same proposal?
    func apply(_ n:inout Project,_ reach:Reach,timed:(String)->Bool,keeps:inout [Style]) throws->[String] {
        func whole(_ label:String,picture:Bool = true) throws->Reach.Item {
            let i = try reach.item(label)
            guard i.whole else {throw Failure.message("Element \(i.label) wystaje poza wybrany zakres.")}
            guard !picture || i.kind != .dzwiek else {throw Failure.message("Element \(i.label) to dźwięk, nie ma obrazu.")}
            return i
        }
        func edit(_ i:Reach.Item,_ f:(inout Clip) throws->Void) rethrows {
            if let k = n.clips.firstIndex(where:{$0.id==i.id}) {try f(&n.clips[k])}
            else if let k = n.layers.firstIndex(where:{$0.clip.id==i.id}) {try f(&n.layers[k].clip)}
        }
        func clip(_ i:Reach.Item)->Clip {n.clips.first{$0.id==i.id} ?? n.layers.first{$0.clip.id==i.id}?.clip ?? i.clip}
        func name(_ i:Reach.Item)->String {(i.kind == .ujecie ? "Ujęcie ":(i.kind == .przebitka ? "Przebitka ":"Dźwięk "))+i.label}
        func main(_ label:String) throws->Reach.Item {
            let i = try whole(label);guard i.kind == .ujecie else {throw Failure.message("Element \(i.label) nie leży na głównej ścieżce.")}
            guard !timed(i.label) else {throw Failure.message("Ujęcie \(i.label) ma w tej propozycji także cięcie lub zmianę prędkości. Zaproponuj to osobno.")}
            return i
        }
        func song(_ label:String) throws->(Reach.Item,Int) {
            let i = try whole(label,picture:false)
            guard i.kind == .dzwiek,let k = n.layers.firstIndex(where:{$0.clip.id==i.id}),n.sort(n.layers[k]) == .muzyka else {throw Failure.message("Element \(i.label) to nie muzyka na osi. Podaj np. D1.")}
            return (i,k)
        }
        switch self {
        case .sound(let s,let all,let volume):
            guard all.allSatisfy({$0<=n.length}) else {throw Failure.message(String(format:"Pole chwile: po zmianach film ma %.2f s.",n.length))}
            for t in all {try n.addSound(s,at:t,volume:volume)}
            return ["Dźwięk „"+s.name+"” • "+all.prefix(6).map{String(format:"%.1f s",$0).replacingOccurrences(of:".",with:",")}.joined(separator:", ")+(all.count>6 ? " i \(all.count-6) więcej":"")+", \(Int((volume*100).rounded()))%"]
        case .style(let labels,let e):
            let pictures = reach.items.filter{$0.kind != .dzwiek},items = try labels.map{try $0.map{try whole($0)}} ?? pictures.filter{$0.whole}
            guard !items.isEmpty,Set(items.map{$0.id}).count==items.count else {throw Failure.message(items.isEmpty ? "W wybranym zakresie nie ma całego ujęcia.":"To samo ujęcie jest podane dwa razy.")}
            for path in [e.style?.grade.lut].compactMap({$0}) {_ = try Luts.shared.load(path)}
            var done = 0
            for i in items {
                do {let old = clip(i).worn,new = try e.on(old);if new != old {done += 1;edit(i){$0.worn = new}}}
                catch {throw Failure.message(name(i)+" "+error.localizedDescription)}
            }
            guard done>0 else {return []}
            let left = labels==nil ? pictures.filter{!$0.whole}.map{$0.label}:[]
            let who = labels==nil ? (reach.range==nil ? "Cały film":"Cały zakres"):(items.count==1 ? name(items[0]):"Elementy "+items.map{$0.label}.joined(separator:", "))
            return [who+" • "+e.text+(left.isEmpty ? "":". Bez ujęć na granicy zakresu: "+left.joined(separator:", "))]
        case .keepStyle(let label,let raw):
            let i = try whole(label),s = try clip(i).styled(raw);keeps.append(s)
            return [name(i)+" • zapis wyglądu jako styl „"+s.name+"”. Cofnięcie tej zmiany nie usunie stylu z listy"]
        case .frameEnd(let label,let f):
            let i = try whole(label),slot = Slot(format:n.format,pane:reach.layer(i)?.pane)
            guard f?.valid ?? true else {throw Failure.message("Nieprawidłowy kadr na końcu elementu \(i.label).")}
            let c = clip(i),new = f==c.framing(slot) ? nil:f
            guard new != c.framingEnd(slot) else {return []}
            edit(i){$0.setFramingEnd(new,slot)}
            return [name(i)+(new==nil ? " • kadr bez ruchu":" • płynny ruch kadru do końca ujęcia")]
        case .steady(let label,let v):
            let i = try whole(label),old = clip(i);var new = old;try v.on(&new,i.label)
            guard new != old else {return []}
            edit(i){$0 = new};return [name(i)+" • "+SteadyEdit.text(new)]
        case .wind(let label,let v):
            let i = try whole(label,picture:false);guard clip(i).wind != v else {return []}
            guard !i.clip.muted || v==0 else {throw Failure.message("Element \(i.label) jest wyciszony.")}
            edit(i){$0.wind = v};return [name(i)+(v==0 ? " • bez usuwania wiatru":" • usuwanie szumu wiatru "+Blur.percent(v))]
        case .even(let label,let on):
            let i = try whole(label);guard clip(i).even != on else {return []}
            guard !on || (!i.clip.still && i.clip.show==nil) else {throw Failure.message("Element \(i.label) to zdjęcie, jego jasność nie skacze.")}
            edit(i){$0.even = on}
            let dark = on && !clip(i).grade.works(.light)
            return [name(i)+" • Światło: "+(on ? "wyrównanie skaczącej jasności":"bez wyrównania jasności")+(dark ? " (kafelek jest wyłączony, nic się nie zmieni)":"")]
        case .sky(let labels,let e):
            let items = try labels.map{try whole($0)};guard Set(items.map{$0.id}).count==items.count else {throw Failure.message("To samo ujęcie jest podane dwa razy.")}
            var lines:[String] = []
            for i in items {
                let old = clip(i),new:NewSky?
                do {new = try e.on(old,reach)} catch {throw Failure.message(name(i)+" "+error.localizedDescription)}
                guard new != old.sky else {continue}
                edit(i){$0.sky = new}
                guard let new else {lines.append(name(i)+" • nagrane niebo z powrotem");continue}
                let was = old.sky ?? NewSky(),fresh = old.sky==nil || was.path != new.path || was.kind != new.kind
                let about = ["w poziomie","w pionie","wielkość","miękkość brzegu","jasność nieba","światło na ziemi"]
                var parts = zip(SkyEdit.fields,about).filter{abs(was[keyPath:$0.0.1]-new[keyPath:$0.0.1])>0.0001}.map{$1+" "+Planned.short(new[keyPath:$0.1])}
                if was.flip != new.flip {parts.append(new.flip ? "odbite w poziomie":"bez odbicia")}
                if was.still != new.still {parts.append(new.still ? "nie idzie za kamerą":"idzie za kamerą")}
                lines.append(name(i)+" • "+(fresh ? "nowe niebo: "+new.inWords:"nowe niebo")+(parts.isEmpty ? "":(fresh ? ", ":": ")+parts.joined(separator:", ")))
            }
            return lines
        case .duck(let label,let v):
            let (i,k) = try song(label);guard n.layers[k].duck != v else {return []}
            n.layers[k].duck = v;return [name(i)+(v==0 ? " • muzyka nie cichnie pod mową":" • muzyka cichnie pod mową o "+Blur.percent(v))]
        case .guide(let label,let on):
            let (i,k) = try song(label);guard n.layers[k].guide != on else {return []}
            n.layers[k].guide = on;return [name(i)+(on ? " • tylko do montażu, gotowy film nie będzie miał tej muzyki":" • muzyka będzie w gotowym filmie")]
        case .swap(let a,let b):
            let x = try main(a),y = try main(b)
            guard x.id != y.id,let i = n.clips.firstIndex(where:{$0.id==x.id}),let k = n.clips.firstIndex(where:{$0.id==y.id}) else {throw Failure.message("Podaj dwa różne ujęcia z głównej ścieżki.")}
            n.swap(i,k);return ["Ujęcia \(x.label) i \(y.label) • zamiana miejscami"]
        case .replace(let label,let film,let from):
            let i = try main(label),f = try reach.film(film)
            guard from>=f.clip.start-0.0005,from<f.clip.end-0.2 else {throw Failure.message(String(format:"Pole od musi leżeć w filmie %@, między %.3f a %.3f s.",f.label,f.clip.start,f.clip.end))}
            guard let k = n.clips.firstIndex(where:{$0.id==i.id}) else {throw Failure.message("Brak ujęcia \(i.label).")}
            let enough = try n.replace(k,with:f.clip,from:from)
            return [name(i)+" • podmiana na film "+f.label+" od "+clock(from)+(enough ? "":". Film jest krótszy, więc ujęcie się skróci")]
        case .keepLook(let label,let raw):
            let i = try whole(label),text = Proposal.text(raw,60);try edit(i){try $0.keepLook(text)}
            return [name(i)+" • zapis obecnego koloru jako wersja „"+text+"”"]
        case .wearLook(let label,let k):
            let i = try whole(label),c = clip(i);guard c.looks.indices.contains(k-1) else {throw Failure.message(c.looks.isEmpty ? "Ujęcie \(i.label) nie ma zapisanych wersji koloru.":"Ujęcie \(i.label) ma wersje od 1 do \(c.looks.count).")}
            guard c.version != k-1 else {return []}
            edit(i){$0.wear(k-1)};return [name(i)+" • wersja koloru „"+c.looks[k-1].name+"”"]
        case .erase(let label,let mark):
            let i = try whole(label)
            guard let (k,t) = EraseShelf.good(mark) else {throw Failure.message("Nie ma próby „"+String(mark.prefix(8))+"”. Najpierw wywołaj sprawdz_usuniecie.")}
            guard k.clip==i.clip.id,k.path==i.clip.path,k.low<=i.clip.start+0.05,k.high>=i.clip.end-0.05 else {throw Failure.message("Próba \(mark.uppercased()) jest dla innego ujęcia. Wywołaj sprawdz_usuniecie dla elementu \(i.label).")}
            guard clip(i).erased.count<Erase.most,!clip(i).erased.contains(where:{$0.id==t.erase.id}) else {throw Failure.message("Tego obiektu nie można dodać jeszcze raz.")}
            edit(i){$0.erased.append(t.erase)}
            return [name(i)+" • usunięcie obiektu, "+t.erase.way.title.lowercased()+(t.erase.way == .drawn ? ". To tło wymyśli AI":"")+(t.verdict.good ? ". Efekt po przeliczeniu":". Uwaga, próba wyszła słabo")]
        case .unerase(let label,let k):
            let i = try whole(label);guard clip(i).erased.indices.contains(k-1),i.clip.erased.indices.contains(k-1) else {throw Failure.message("Element \(i.label) nie ma usuniętego obiektu numer \(k).")}
            let id = i.clip.erased[k-1].id;edit(i){$0.erased.removeAll{$0.id==id}};return [name(i)+" • przywrócenie obiektu \(k)"]
        case .place,.row,.turn,.lock,.curve,.slide,.roll,.fragment,.song:return try applyTrack(&n,reach,timed:timed)
        case .trick,.untrick:return try applyTrick(&n,reach)
        case .shared(let e):return try e.apply(&n,reach)
        case .bars(let e):return try e.apply(&n,reach)
        case .unbars(let label):
            var m = reach.project;m.bars = n.bars;n.bars.remove(at:try BarsEdit.find(label,reach,m));return ["Pasy "+label.uppercased()+" • usunięcie"]
        case .metro(let m):
            guard m != n.metro else {return []}
            guard m?.valid ?? true else {throw Failure.message("Nieprawidłowe tempo.")}
            n.metro = m;return [m.map{"Metronom "+String(format:"%.4g",$0.bpm).replacingOccurrences(of:".",with:",")+" uderzeń na minutę, słychać go tylko w podglądzie"} ?? "Bez metronomu"]
        }
    }
}
