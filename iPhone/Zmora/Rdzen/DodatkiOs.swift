import Foundation

// What the assistant may do with tracks, places in the frame, curves of speed and a fitted song.
struct PlacingEdit {
    var reset = false,corner:Placing.Corner?
    var x:Double?,y:Double?,scale:Double?,turn:Double?,opacity:Double?,mirror:Bool?
    static let keys = ["skala","obrot","poziomo","pionowo","krycie","odbicie","rog"]
    func on(_ old:Placing,_ frame:CGSize)->Placing {
        if reset {return Placing()}
        var p = old
        if let corner {let c = Placing.corner(corner,scale:scale ?? 0.35,frame);p.x = c.x;p.y = c.y;p.scale = c.scale}
        if let x {p.x = x};if let y {p.y = y};if let scale {p.scale = scale};if let turn {p.turn = turn};if let opacity {p.opacity = opacity};if let mirror {p.mirror = mirror}
        return p
    }
    static func read(_ c:[String:Any]) throws->PlacingEdit {
        var e = PlacingEdit()
        if let on = try Assistant.yes(c["wlacz"],"wlacz") {
            guard !on,keys.allSatisfy({c[$0]==nil}) else {throw Failure.message("Pole wlacz: false zeruje transformację i nie łączy się z innymi polami.")}
            e.reset = true;return e
        }
        guard keys.contains(where:{c[$0] != nil}) else {throw Failure.message("Podaj co najmniej jedno pole: "+keys.joined(separator:", ")+" albo wlacz: false.")}
        if let raw = c["rog"] {
            guard let w = raw as? String,let k = Placing.Corner(rawValue:w) else {throw Failure.message("Pole rog: "+Placing.Corner.allCases.map{$0.rawValue}.joined(separator:", ")+".")}
            guard c["poziomo"]==nil,c["pionowo"]==nil else {throw Failure.message("Podaj rog albo poziomo i pionowo.")}
            e.corner = k
        }
        e.scale = try c["skala"].map{try Assistant.number($0,"skala",Placing.sizes)};e.turn = try c["obrot"].map{try Assistant.number($0,"obrot",-180...180)}
        e.x = try c["poziomo"].map{try Assistant.number($0,"poziomo",-1.5...1.5)};e.y = try c["pionowo"].map{try Assistant.number($0,"pionowo",-1.5...1.5)}
        e.opacity = try c["krycie"].map{try Assistant.number($0,"krycie",0...1)};e.mirror = try Assistant.yes(c["odbicie"],"odbicie")
        return e
    }
}
extension Placing {
    var told:[String:Any] {["skala":Assistant.round(scale),"obrot":Assistant.round(turn),"poziomo":Assistant.round(x),"pionowo":Assistant.round(y),"krycie":Assistant.round(opacity),"odbicie":mirror]}
    var text:String {
        var d = ["wielkość "+Blur.percent(scale)]
        if turn != 0 {d.append("obrót \(Int(turn.rounded()))°")}
        if x != 0 || y != 0 {d.append("przesunięcie w prawo "+Blur.percent(x)+", w dół "+Blur.percent(y))}
        if opacity<1 {d.append("krycie "+Blur.percent(opacity))}
        if mirror {d.append("odbicie lustrzane")}
        return d.joined(separator:", ")
    }
}
extension Pace {
    static func read(_ raw:Any?) throws->Pace {
        if let w = raw as? String {
            guard let r = ready.first(where:{$0.word==w}) else {throw Failure.message("Pole krzywa: "+ready.map{$0.word}.joined(separator:", ")+" albo lista punktów.")}
            return r.pace
        }
        guard let list = raw as? [[String:Any]],list.allSatisfy({Set($0.keys)==["t","predkosc"]}) else {throw Failure.message("Pole krzywa: nazwa albo lista punktów {t: 0–1, predkosc: 0.1–8}. Pierwszy ma t 0, ostatni 1.")}
        let p = Pace(try list.map{(try Assistant.number($0["t"],"t",0...1),try Assistant.number($0["predkosc"],"predkosc",0.1...8))})
        guard p.valid else {throw Failure.message("Krzywa ma od 2 do \(Clip.mostKnots+2) punktów. Pierwszy ma t 0, ostatni t 1, a każdy następny jest dalej o co najmniej 0.01.")}
        return p
    }
    var text:String {points.map{Proposal.times($0.speed)}.joined(separator:" → ")}
    var told:[[String:Double]] {points.map{["t":Assistant.round($0.at),"predkosc":Assistant.round($0.speed)]}}
}
extension Project {
    // For reading: what is locked, switched off or exported alone.
    var switches:[String:Any] {
        var d:[String:Any] = ["glowna_sciezka":["zablokowana":main.locked,"obraz":!main.hidden,"dzwiek":!main.silent]]
        if let r = part {d["fragment_eksportu_s"] = [Assistant.round(r.lowerBound),Assistant.round(r.upperBound)]}
        return d
    }
    func told(_ i:Reach.Item)->[String:Any] {
        var d:[String:Any] = [:]
        let l = layers.first{$0.clip.id==i.id}
        if i.kind != .dzwiek {
            let s = slot(i.id);if !i.clip.covers(s) {d["transformacja"] = i.clip.placing(s).told}
        }
        if i.kind != .dzwiek,!i.clip.tricks.isEmpty {d["efekty_ujecia"] = i.clip.toldTricks}
        if i.clip.curved {d["krzywa"] = Pace(i.clip).told}
        if !i.clip.still {let r = slack(i.id);if r.upperBound-r.lowerBound>0.05 {d["zapas_nagrania_s"] = [Assistant.round(r.lowerBound),Assistant.round(r.upperBound)]}}
        if let l {
            d["sciezka"] = (rows(l.kind)[l.id] ?? 0)+1
            if l.locked {d["zablokowany"] = true};if l.off {d["wylaczony"] = true}
        }
        return d
    }
}
extension Extra {
    static let trackTypes = ["transformacja","sciezka","wlacz_sciezke","zablokuj_sciezke","krzywa","przesun_zawartosc","przesun_ciecie","fragment_eksportu","dopasuj_muzyke"]
    static let trackWords = """
     transformacja: element z obrazem oraz dowolne z pól skala, obrot, poziomo, pionowo, krycie, odbicie, rog, albo wlacz: false, które wszystko zeruje. Wokół zmniejszonego obrazu widać to, co leży niżej. \
    sciezka: element i na_sciezke. 0 to główna ścieżka, 1 leży tuż nad nią, wyższa zasłania niższą, a dla dźwięku 1 leży tuż pod główną. Opcjonalnie start_na_osi. Ujęcie przeniesione z głównej ścieżki wyżej skraca film. \
    wlacz_sciezke: element i wlacz, false ukrywa albo wycisza całą ścieżkę tego elementu w podglądzie i w gotowym filmie. Dla głównej ścieżki podaj też czesc: obraz albo dzwiek. zablokuj_sciezke: element, całej ścieżki nie da się potem zmienić. Odblokowuje tylko użytkownik. \
    krzywa: element i krzywa, prędkość całego ujęcia zmienia się płynnie przez podane punkty. przesun_zawartosc: element i o_s, ujęcie zostaje w miejscu, a pokazuje nagranie późniejsze (plus) albo wcześniejsze (minus) o tyle sekund, w granicach zapas_nagrania_s. \
    przesun_ciecie: element i o_s, cięcie przed tym ujęciem przesuwa się na osi, poprzednie ujęcie się wydłuża (plus) albo skraca (minus), długość filmu zostaje. fragment_eksportu: od i do w sekundach osi po zmianach, eksport zapisze tylko ten kawałek, wlacz: false wraca do całego filmu. \
    dopasuj_muzyke: element z muzyką i opcjonalnie do (sekunda osi, domyślnie koniec filmu), Zmora wycina albo powtarza takty w środku utworu, początek i koniec zostają. Daj to w osobnej propozycji, gdy długość filmu jest już gotowa.
    """
    static let trackGuidance = """
     Elementy na zablokowanej ścieżce (zablokowany, glowna_sciezka) zostaw bez zmian: Zmora odrzuci taką propozycję. Elementów wylaczony nie widać i nie słychać w filmie. \
    Obraz w obrazie: połóż film na wyższej ścieżce (sciezka), a potem daj mu transformacja, np. rog prawy_dolny i skala 0.35. Wyostrzenie (wyostrzenie w korekcja) zwykle 0.2–0.4, przy ziarnistym nagraniu mniej. \
    Do dynamicznych ujęć użyj krzywa: bohater zwalnia w środku, skok przyspiesza w środku. Odcinki w typie predkosc są lepsze, gdy zmiana ma wypaść w dokładnej chwili.
    """
    static var trackSchema:[String:Any] {
        func n(_ a:Double,_ b:Double,_ t:String)->[String:Any] {["type":"number","minimum":a,"maximum":b,"description":"tylko dla transformacja: "+t]}
        return ["skala":n(0.05,4,"1 = cały kadr, 0.35 = mały obraz w rogu"),"obrot":n(-180,180,"stopnie, plus w prawo"),"poziomo":n(-1.5,1.5,"przesunięcie środka w częściach szerokości, plus w prawo"),"pionowo":n(-1.5,1.5,"w częściach wysokości, plus w dół"),"krycie":n(0,1,"0 = niewidoczny"),
            "odbicie":["type":"boolean","description":"tylko dla transformacja: odbicie lustrzane"],"rog":["type":"string","enum":Placing.Corner.allCases.map{$0.rawValue},"description":"tylko dla transformacja"],
            "na_sciezke":["type":"integer","minimum":0,"maximum":50,"description":"tylko dla sciezka"],"czesc":["type":"string","enum":["obraz","dzwiek"],"description":"tylko dla wlacz_sciezke na głównej ścieżce"],
            "krzywa":["description":"tylko dla krzywa: "+Pace.ready.map{$0.word}.joined(separator:", ")+" albo lista punktów {t, predkosc}. t to część nagrania od 0 do 1"],
            "o_s":["type":"number","minimum":-3600,"maximum":3600,"description":"dla przesun_zawartosc i przesun_ciecie"]]
    }
    static func readTrack(_ kind:String,_ c:[String:Any]) throws->Extra? {
        guard trackTypes.contains(kind),kind != "dopasuj_muzyke" else {return nil}
        func only(_ keys:[String]) throws {guard c.keys.allSatisfy((keys+["typ"]).contains) else {throw Failure.message("Zmiana „\(kind)” ma pola: "+keys.joined(separator:", "))}}
        func label() throws->String {guard let v = c["element"] as? String,!v.isEmpty else {throw Failure.message("Zmiana „\(kind)” potrzebuje pola element.")};return v}
        switch kind {
        case "transformacja":try only(["element","wlacz"]+PlacingEdit.keys);return .place(try label(),try PlacingEdit.read(c))
        case "sciezka":
            try only(["element","na_sciezke","start_na_osi"])
            return .row(try label(),Int(try Assistant.number(c["na_sciezke"],"na_sciezke",0...50)),at:try c["start_na_osi"].map{try Assistant.number($0,"start_na_osi",0...360000)})
        case "wlacz_sciezke":
            try only(["element","wlacz","czesc"])
            guard let on = try Assistant.yes(c["wlacz"],"wlacz") else {throw Failure.message("Zmiana „wlacz_sciezke” potrzebuje pola wlacz.")}
            let half = c["czesc"] as? String;guard c["czesc"]==nil || half=="obraz" || half=="dzwiek" else {throw Failure.message("Pole czesc: obraz albo dzwiek.")}
            return .turn(try label(),on,sound:half.map{$0=="dzwiek"})
        case "zablokuj_sciezke":try only(["element"]);return .lock(try label())
        case "krzywa":try only(["element","krzywa"]);return .curve(try label(),try Pace.read(c["krzywa"]))
        case "przesun_zawartosc":try only(["element","o_s"]);return .slide(try label(),try Assistant.number(c["o_s"],"o_s",-3600...3600))
        case "przesun_ciecie":try only(["element","o_s"]);return .roll(try label(),try Assistant.number(c["o_s"],"o_s",-3600...3600))
        default:
            try only(["od","do","wlacz"])
            if let on = try Assistant.yes(c["wlacz"],"wlacz") {
                guard !on,c["od"]==nil,c["do"]==nil else {throw Failure.message("Pole wlacz: false wraca do całego filmu. Fragment podaj polami od i do.")}
                return .fragment(nil)
            }
            let f = Fragment(from:try Assistant.number(c["od"],"od",0...360000),to:try Assistant.number(c["do"],"do",0...360000))
            guard f.valid else {throw Failure.message("Fragment musi trwać co najmniej 0,1 s.")}
            return .fragment(f)
        }
    }
    // The song is listened to before the proposal is made, so making it stays quick.
    static func readSong(_ c:[String:Any],_ r:Reach) async throws->Extra {
        guard c.keys.allSatisfy(["typ","element","do"].contains),let label = c["element"] as? String else {throw Failure.message("Zmiana „dopasuj_muzyke” ma pola: element, do")}
        let i = try r.item(label),end = try c["do"].map{try Assistant.number($0,"do",0...360000)}
        guard i.kind == .dzwiek,let l = r.layer(i),r.project.sort(l) == .muzyka else {throw Failure.message("Element \(i.label) to nie muzyka na osi. Podaj np. D1.")}
        guard i.whole else {throw Failure.message("Element \(i.label) wystaje poza wybrany zakres.")}
        let ask = try r.project.refitting(l.id,to:end)
        return .song(label,try await Refit.plan(ask.path,from:ask.from,to:ask.to,long:ask.long))
    }
    func applyTrack(_ n:inout Project,_ reach:Reach,timed:(String)->Bool) throws->[String] {
        func whole(_ label:String,picture:Bool = false) throws->Reach.Item {
            let i = try reach.item(label)
            guard i.whole else {throw Failure.message("Element \(i.label) wystaje poza wybrany zakres.")}
            guard !picture || i.kind != .dzwiek else {throw Failure.message("Element \(i.label) to dźwięk, nie ma obrazu.")}
            return i
        }
        func free(_ i:Reach.Item) throws {guard !timed(i.label) else {throw Failure.message("Element \(i.label) ma w tej propozycji także cięcie lub zmianę prędkości. Zaproponuj to osobno.")}}
        func name(_ i:Reach.Item)->String {(i.kind == .ujecie ? "Ujęcie ":(i.kind == .przebitka ? "Przebitka ":"Dźwięk "))+i.label}
        func seconds(_ t:Double)->String {String(format:"%.2f s",abs(t)).replacingOccurrences(of:".",with:",")}
        func layer(_ i:Reach.Item)->Layer? {n.layers.first{$0.clip.id==i.id}}
        switch self {
        case .place(let label,let e):
            let i = try whole(label,picture:true),slot = Slot(format:n.format,pane:reach.layer(i)?.pane)
            guard let old = n.clips.first(where:{$0.id==i.id}) ?? layer(i)?.clip else {throw Failure.message("Brak elementu \(i.label).")}
            let new = e.on(old.placing(slot),slot.size);guard new != old.placing(slot) else {return []}
            if let k = n.clips.firstIndex(where:{$0.id==i.id}) {n.clips[k].setPlacing(new,slot)} else if let k = n.layers.firstIndex(where:{$0.clip.id==i.id}) {n.layers[k].clip.setPlacing(new,slot)}
            return [name(i)+" • transformacja: "+(new==Placing() ? "bez zmian obrazu":new.text)]
        case .row(let label,let row,let at):
            let i = try whole(label);try free(i)
            if let t = at {guard t>=0,t<n.length-0.05 else {throw Failure.message(String(format:"Pole start_na_osi: od 0 do %.3f s.",n.length))}}
            if let k = n.clips.firstIndex(where:{$0.id==i.id}) {
                guard row>0 else {throw Failure.message("Ujęcie \(i.label) już leży na głównej ścieżce. Kolejność zmienia typ zamien.")}
                let t = at ?? n.offset(k);try n.lift(k,to:t,row:row-1)
                return [name(i)+" • na ścieżkę \(row) nad główną, od "+clock(t)+". Dalsza część głównej ścieżki przesunie się w lewo"]
            }
            guard let l = layer(i) else {throw Failure.message("Brak elementu \(i.label).")}
            guard l.pane==nil else {throw Failure.message("Element \(i.label) to pole podziału ekranu.")}
            if row==0 {
                guard l.kind == .video else {throw Failure.message("Dźwięk nie może leżeć na głównej ścieżce.")}
                let t = at ?? n.origin(l);try n.lower(l.id,at:n.landing(-1,t));return [name(i)+" • na główną ścieżkę. Dalsze ujęcia przesuną się w prawo"]
            }
            let before = n;if let at {try n.moveLayer(l.id,to:at)}
            if n.rows(l.kind)[l.id] != row-1 {try n.place(l.id,row:row-1)}
            return n==before ? []:[name(i)+" • na ścieżkę \(row)"+(at.map{", od "+clock($0)} ?? "")]
        case .turn(let label,let on,let sound):
            let i = try whole(label),before = n
            if let l = layer(i) {
                guard sound==nil else {throw Failure.message("Pole czesc jest tylko dla głównej ścieżki.")}
                n.set(.off,!on,l.kind,row:n.rows(l.kind)[l.id] ?? 0)
                return l.off==(!on) ? {n = before;return []}():["Ścieżka z elementem "+i.label+(on ? " • włączona":" • wyłączona w podglądzie i w filmie")]
            }
            guard let sound else {throw Failure.message("Dla głównej ścieżki podaj pole czesc: obraz albo dzwiek.")}
            if sound {n.main.silent = !on} else {n.main.hidden = !on}
            return n.main==before.main ? []:["Główna ścieżka • "+(sound ? "dźwięk":"obraz")+(on ? " włączony":" wyłączony w podglądzie i w filmie")]
        case .lock(let label):
            let i = try whole(label)
            if let l = layer(i) {if l.locked {return []};n.set(.locked,true,l.kind,row:n.rows(l.kind)[l.id] ?? 0);return ["Ścieżka z elementem "+i.label+" • zablokowana"]}
            if n.main.locked {return []};n.main.locked = true;return ["Główna ścieżka • zablokowana"]
        case .curve(let label,let p):
            let i = try whole(label);try free(i)
            guard !i.clip.still else {throw Failure.message("Element \(i.label) to zdjęcie, nie ma prędkości.")}
            if let k = n.clips.firstIndex(where:{$0.id==i.id}) {
                guard Pace(n.clips[k]) != p else {return []};try n.setPace(k,p)
            } else if let k = n.layers.firstIndex(where:{$0.clip.id==i.id}) {
                guard n.layers[k].pane==nil,n.layers[k].kind == .video else {throw Failure.message("Krzywa działa na ujęcia i przebitki, nie na pola podziału ani dźwięk.")}
                guard Pace(n.layers[k].clip) != p else {return []};n.layers[k].clip.setPace(p)
            }
            return [name(i)+" • krzywa prędkości: "+p.text]
        case .slide(let label,let d):
            let i = try whole(label);try free(i);let r = n.slack(i.id)
            guard d>=r.lowerBound-0.001,d<=r.upperBound+0.001 else {throw Failure.message(String(format:"Nagranie elementu %@ ma zapas od %.3f do %.3f s.",i.label,r.lowerBound,r.upperBound))}
            let before = n;try n.slide(i.id,by:d);return n==before ? []:[name(i)+" • pokazuje nagranie "+(d>0 ? "późniejsze o ":"wcześniejsze o ")+seconds(d)]
        case .roll(let label,let d):
            let i = try whole(label);try free(i)
            guard let k = n.clips.firstIndex(where:{$0.id==i.id}),k>0 else {throw Failure.message("Podaj ujęcie z głównej ścieżki, które ma przed sobą inne ujęcie.")}
            guard let j = reach.items.first(where:{$0.id==n.clips[k-1].id}),j.whole else {throw Failure.message("Ujęcie przed elementem \(i.label) nie leży w wybranym zakresie.")}
            try free(j);let r = n.play(k)
            guard d>=r.lowerBound-0.001,d<=r.upperBound+0.001 else {throw Failure.message(String(format:"To cięcie można przesunąć od %.3f do %.3f s.",r.lowerBound,r.upperBound))}
            let before = n;try n.roll(k,by:d);return n==before ? []:["Cięcie przed ujęciem \(i.label) • "+(d>0 ? "później o ":"wcześniej o ")+seconds(d)]
        case .fragment(let f):
            guard n.chosen != f else {return []}
            n.chosen = f;return [f.map{"Eksport tylko fragmentu "+clock($0.from)+"–"+clock($0.to)} ?? "Eksport całego filmu"]
        case .song(let label,let plan):
            let i = try whole(label);guard let l = layer(i) else {throw Failure.message("Brak elementu \(i.label).")}
            let before = n;try n.refit(l.id,plan)
            return n==before ? []:["Muzyka "+i.label+" • dopasowana do długości filmu, miejsc połączenia: \(plan.pieces.count-1)"]
        default:return []
        }
    }
}
