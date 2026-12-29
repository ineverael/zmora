import Foundation

// One look of the whole film for the assistant: clips matched to a model, and groups with a shared correction.
enum SharedEdit {
    case matched(String,[Match.Result])      // the model and what was measured
    case new([String],String,Grade)
    case change(String,add:[String],name:String?,grade:Grade?,on:Bool?)
    case leave([String])
    var about:[String] {
        switch self {
        case .matched(_,let all):return all.map{$0.label}
        case .new(let l,_,_),.leave(let l):return l
        case .change(_,let l,_,_,_):return l
        }
    }
}
extension Extra {
    static let sharedTypes = ["dopasuj_kolor","grupa_koloru","usun_z_grupy"]
    static let sharedWords = """
     dopasuj_kolor: wzor (jedno ujęcie) oraz elementy albo caly_film: true. Zmora sama mierzy obrazy i dobiera w tych ujęciach Biel, Światło i nasycenie, żeby pasowały do wzoru. Ujęcia zbyt inne zostawia bez zmian i podaje powód. \
    grupa_koloru: wspólna korekcja kilku ujęć. Nowa: elementy, nazwa i korekcja. Istniejąca: grupa, np. G1, oraz dowolne z pól korekcja, nazwa, wlacz i elementy (dołącza ujęcia). usun_z_grupy: elementy.
    """
    static let sharedGuidance = """
     Wspólny wygląd ujęć: najpierw typ dopasuj_kolor ze wzorem wskazanym przez użytkownika albo najlepszym technicznie, nie dobieraj tego ręcznie. Daj go w osobnej propozycji, bez zmian typu kolor, wyrownaj_jasnosc i grupa_koloru dla tych samych ujęć. \
    Gdy kilka ujęć ma dostać tę samą zmianę, a użytkownik będzie ją jeszcze poprawiał, daj grupa_koloru. Grupa działa po kafelkach i miejscach każdego ujęcia, a przed Wyglądem, i ma tylko Biel, Światło i Barwy, bez odszumiania i zamglenia. Każda zmiana grupy działa we wszystkich jej ujęciach, więc gdy chodzi o jedno, użyj typu kolor. Grup użytkownika nie zmieniaj bez prośby. Przed propozycją wypróbuj ją w zmierz_obraz polem korekcja_grupy. \
    Skóra: miejsce typu barwa z odcien 24, zakres 44, nasycenie [0.09, 0.72], jasnosc [0.08, 0.97], nazwa Skóra, a gdy w kadrze jest drewno lub piasek, w ksztalty dodaj osoba z laczenie wspolna. Pasuje do każdej karnacji. Pole skora w zmierz_obraz mówi, czy odcień jest naturalny. To wskazówka, a nie cel sam w sobie: nie rozjaśniaj ani nie przyciemniaj karnacji bez prośby.
    """
    static var sharedSchema:[String:Any] {
        ["wzor":["type":"string","description":"tylko dla dopasuj_kolor: ujęcie albo przebitka, np. 2"],"grupa":["type":"string","description":"tylko dla grupa_koloru: np. G1 z grupy_koloru"]]
    }
    private static func list(_ raw:Any?) throws->[String] {
        guard let l = raw as? [String],(1...200).contains(l.count),Set(l.map{$0.lowercased()}).count==l.count else {throw Failure.message("Pole elementy: lista różnych ujęć, np. [\"1\",\"2\"].")}
        return l
    }
    static func shared(_ raw:Any?,over g:Grade) throws->Grade {
        let n = try GradeText.read(raw,over:g)
        guard Team(name:"x",grade:n).valid else {throw Failure.message("Korekcja grupy ma tylko pola: ekspozycja, temperatura, odcien, kontrast, swiatla, cienie, nasycenie, kola, krzywe, krzywe_barw i barwy.")}
        return n
    }
    // Pictures are measured before the proposal is made, so making it stays quick.
    static func readShared(_ kind:String,_ c:[String:Any],_ r:Reach,cpu:Bool) async throws->Extra {
        func only(_ keys:String...) throws {guard c.keys.allSatisfy((keys+["typ"]).contains) else {throw Failure.message("Zmiana „\(kind)” ma pola: "+keys.joined(separator:", "))}}
        switch kind {
        case "dopasuj_kolor":
            try only("wzor","elementy","caly_film")
            guard let label = c["wzor"] as? String else {throw Failure.message("Zmiana „dopasuj_kolor” potrzebuje pola wzor.")}
            let all = try Assistant.yes(c["caly_film"],"caly_film") ?? false;guard all != (c["elementy"] != nil) else {throw Failure.message("Podaj elementy albo caly_film: true, nie oba naraz.")}
            let model = try r.item(label),items = try all ? r.items.filter{$0.kind != .dzwiek && $0.whole && $0.id != model.id}:list(c["elementy"]).map(r.item)
            guard model.kind != .dzwiek,items.allSatisfy({$0.kind != .dzwiek && $0.whole}) else {throw Failure.message("Wzór i elementy muszą mieć obraz, a elementy mieścić się w całości w wybranym zakresie.")}
            guard !items.isEmpty,!items.contains(where:{$0.id==model.id}) else {throw Failure.message("Podaj ujęcia inne niż wzór.")}
            let found = try await Match.run(model,items,r,cpu:cpu)
            guard found.contains(where:{if case .done = $0.outcome {return true};return false}) else {throw Failure.message("Nie ma czego dopasować. "+found.map(SharedEdit.told).joined(separator:" "))}
            return .shared(.matched(model.label,found))
        case "grupa_koloru":
            try only("elementy","nazwa","korekcja","grupa","wlacz")
            let name = (c["nazwa"] as? String).map{Proposal.text($0,60)};guard name?.isEmpty != true else {throw Failure.message("Pole nazwa jest puste.")}
            guard let label = c["grupa"] as? String else {
                guard c["wlacz"]==nil else {throw Failure.message("Pole wlacz działa tylko z polem grupa.")}
                return .shared(.new(try list(c["elementy"]),name ?? "",try shared(c["korekcja"] ?? [String:Any](),over:Grade())))
            }
            let t = try r.team(label)
            guard c.count>2 else {throw Failure.message("Podaj, co zmienić w grupie: korekcja, nazwa, wlacz albo elementy.")}
            return .shared(.change(label,add:try c["elementy"].map(list) ?? [],name:name,grade:try c["korekcja"].map{try shared($0,over:t.grade)},on:try Assistant.yes(c["wlacz"],"wlacz")))
        default:
            try only("elementy");return .shared(.leave(try list(c["elementy"])))
        }
    }
    // Two colours for one clip, or measurements taken before a group changed, would not give what was promised.
    static func clash(_ all:[Change]) throws {
        var one = Set<String>(),matched = Set<String>(),team = false
        for c in all {
            switch c {
            case .grade(let l,_),.more(.wearLook(let l,_)):one.insert(l.lowercased())
            case .more(.shared(.matched(_,let r))):for x in r {guard matched.insert(x.label.lowercased()).inserted else {throw Failure.message("Ujęcie \(x.label) jest dopasowywane dwa razy.")}}
            // Evened brightness changes the picture that was measured.
            case .more(.even(let l,_)):one.insert(l.lowercased())
            case .more(.shared):team = true
            default:break
            }
        }
        guard matched.isDisjoint(with:one) else {throw Failure.message("To samo ujęcie ma w tej propozycji dopasowanie i własną korekcję albo wyrównanie jasności. Zaproponuj to osobno.")}
        guard matched.isEmpty || !team else {throw Failure.message("Dopasowanie i grupy koloru zaproponuj osobno, bo grupa zmienia obraz, który był mierzony.")}
    }
}
extension Reach {
    func team(_ label:String) throws->Team {
        guard let t = project.teams.indices.first(where:{"g\($0+1)"==label.lowercased()}).map({project.teams[$0]}) else {throw Failure.message("Nie ma grupy koloru „"+String(label.prefix(12))+"”. Sprawdź grupy_koloru w odczytaj_montaz.")}
        return t
    }
    // A shared correction reaches every clip of its group, so all of them must be allowed.
    func members(_ t:Team) throws->[Item] {
        let ids = project.members(t.id),mine = items.filter{ids.contains($0.id)}
        guard mine.count==ids.count,mine.allSatisfy({$0.whole}) else {throw Failure.message("Grupa „"+t.name+"” ma też ujęcia poza wybranym zakresem, więc nie można jej zmienić.")}
        return mine
    }
    var toldTeams:[[String:Any]] {
        project.teams.enumerated().compactMap{k,t in
            let ids = project.members(t.id),mine = items.filter{ids.contains($0.id)};guard !mine.isEmpty else {return nil}
            var g = GradeText.write(t.grade);for (n,_) in GradeText.simple where g[n] as? Double==0 {g[n] = nil}
            return ["grupa":"G\(k+1)","nazwa":t.name,"elementy":mine.map{$0.label},"poza_zakresem":ids.count-mine.count,"wlaczona":!t.off,"korekcja":g]
        }
    }
    // The same montage with a shared correction being tried on these items.
    func trying(_ raw:Any?,_ items:[Item]) throws->Reach {
        guard let raw else {return self}
        var p = project;let teams = Set(items.map{i in p.painted.first{$0.id==i.id}?.team})
        if teams.count==1,let id = teams.first ?? nil,let k = p.teams.firstIndex(where:{$0.id==id}) {p.teams[k].grade = try Extra.shared(raw,over:p.teams[k].grade);p.teams[k].off = false}
        else {_ = try p.group(Set(items.map{$0.id}),"",try Extra.shared(raw,over:Grade()))}
        return Reach(p,range)
    }
}
extension SharedEdit {
    static func told(_ r:Match.Result)->String {
        switch r.outcome {
        case .near:return "Ujęcie \(r.label) już pasuje do wzoru."
        case .no(let d):return "Ujęcie \(r.label): \(d.rawValue)."
        case .done:return ""
        }
    }
    func apply(_ n:inout Project,_ reach:Reach) throws->[String] {
        func whole(_ label:String) throws->Reach.Item {
            let i = try reach.item(label);guard i.whole,i.kind != .dzwiek else {throw Failure.message("Element \(i.label) musi mieć obraz i mieścić się w całości w wybranym zakresie.")};return i
        }
        func name(_ i:Reach.Item)->String {(i.kind == .ujecie ? "Ujęcie ":"Przebitka ")+i.label}
        func who(_ l:[Reach.Item])->String {(l.count==1 ? "ujęcie ":"ujęcia ")+l.map{$0.label}.joined(separator:", ")}
        var lines:[String] = []
        switch self {
        case .matched(let model,let all):
            for r in all {
                let i = try whole(r.label)
                switch r.outcome {
                case .done(let t,let only):
                    let d = Proposal.differences(i.clip.grade,t.from)
                    n.take([r]);lines.append(name(i)+" • dopasowanie do wzoru \(model): "+d.joined(separator:", ")+(only ? ". Tylko światło, bo sceny mają inne kolory":""))
                case .no(let d):lines.append(name(i)+" • bez dopasowania: "+d.rawValue)
                case .near:break
                }
            }
        case .new(let labels,let raw,let g):
            let items = try labels.map(whole),id = try n.group(Set(items.map{$0.id}),raw,g),t = n.teams.first{$0.id==id}!
            let d = Proposal.differences(Grade(),g);lines.append("Nowa grupa koloru „"+t.name+"”, "+who(items)+(d.isEmpty ? "":" • "+d.joined(separator:", ")))
        case .change(let label,let add,let raw,let g,let on):
            let t = try reach.team(label),mine = try reach.members(t),more = try add.map(whole).filter{i in !mine.contains{$0.id==i.id}}
            guard let k = n.teams.firstIndex(where:{$0.id==t.id}) else {throw Failure.message("Grupa \(label) już nie istnieje po poprzednich zmianach.")}
            var d:[String] = []
            if let g {n.teams[k].grade = g;d += Proposal.differences(t.grade,g)}
            if let on,on==t.off {n.teams[k].off = !on;d.append(on ? "włączona":"wyłączona")}
            if !more.isEmpty {n.join(Set(more.map{$0.id}),t.id);d.append("dołącza "+who(more))}
            if let raw,raw != t.name {n.rename(t.id,raw);d.append("nowa nazwa „"+(n.teams.first{$0.id==t.id}?.name ?? raw)+"”")}
            if !d.isEmpty {lines.append("Grupa koloru „"+t.name+"”, "+who(mine)+" • "+d.joined(separator:", "))}
        case .leave(let labels):
            let items = try labels.map(whole)
            for i in items {
                guard let t = n.painted.first(where:{$0.id==i.id}).flatMap({n.team(of:$0)}) else {throw Failure.message("Element \(i.label) nie jest w żadnej grupie koloru.")}
                lines.append(name(i)+" • poza grupą koloru „"+t.name+"”")
            }
            n.join(Set(items.map{$0.id}),nil)
        }
        return lines
    }
}
