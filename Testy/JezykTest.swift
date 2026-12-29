import Foundation

// Texts in quotation marks of one source file, with {} in place of values. Texts inside values are given too.
private func literals(_ s:[Character])->[(before:String,text:String)] {
    var out:[(String,String)] = [],i = 0
    func one(_ start:Int)->(String,Int) {
        var j = start+1,t = ""
        while s[j] != "\"" {
            guard s[j]=="\\" else {t.append(s[j]);j += 1;continue}
            switch s[j+1] {
            case "(":
                var depth = 1;j += 2
                while depth>0 {
                    if s[j]=="\"" {let p = String(s[max(0,j-12)..<j]),(x,e) = one(j);out.append((p,x));j = e;continue}
                    if s[j]=="(" {depth += 1} else if s[j]==")" {depth -= 1}
                    j += 1
                }
                t += "{}"
            case "u":while s[j] != "}" {j += 1};j += 1
            case "n":t += "\n";j += 2
            default:t.append(s[j+1]);j += 2
            }
        }
        return (t,j+1)
    }
    while i<s.count {
        if s[i]=="/",i+1<s.count,s[i+1]=="/" {while i<s.count,s[i] != "\n" {i += 1};continue}
        if s[i]=="\"" {
            if i+2<s.count,s[i+1]=="\"",s[i+2]=="\"" {
                i += 3;while !(s[i]=="\"" && s[i+1]=="\"" && s[i+2]=="\"") {i += 1};i += 3;continue
            }
            if i>0,s[i-1]=="#" {i += 1;while !(s[i]=="\"" && s[i+1]=="#") {i += 1};i += 2;continue}
            let p = String(s[max(0,i-12)..<i]),(t,e) = one(i);out.append((p,t));i = e;continue
        }
        i += 1
    }
    return out
}
func testLanguage(_ dir:URL) throws {
    defer {Language.now = .polish}
    let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Zrodla")
    var files:[(String,String)] = []
    for f in try [root,root.appendingPathComponent("Rdzen")].flatMap({try FileManager.default.contentsOfDirectory(at:$0,includingPropertiesForKeys:nil)}) where f.pathExtension=="swift" {
        files.append((f.lastPathComponent,try String(contentsOf:f,encoding:.utf8)))
    }
    check(files.count>60,"pliki programu \(files.count)")

    // Every text of the program has its English, with the same values.
    var used = Set<String>(),missing:[String] = [],holes:[String] = []
    let polish = CharacterSet(charactersIn:"ąćęłńóśźżĄĆĘŁŃÓŚŹŻ")
    for (_,s) in files {
        for l in literals(Array(s)) where l.before.hasSuffix("tr(") {used.insert(Words.core(l.text).0)}
    }
    func marks(_ t:String)->Int {t.components(separatedBy:"{").count}
    for k in used {if let e = English.table[k] {if marks(k) != marks(e) {holes.append(k)}} else {missing.append(k)}}
    check(used.count>700,"teksty \(used.count)");check(missing.isEmpty,"brak angielskich: \(missing.sorted())");check(holes.isEmpty,"inna liczba wartości: \(holes)")
    check(English.read(English.words).count==English.table.count,"powtórzone teksty: \(Dictionary(grouping:English.read(English.words)){$0.0}.filter{$1.count>1}.keys)")
    let left = English.table.filter{$1.rangeOfCharacter(from:polish) != nil || $1.isEmpty}.keys;check(left.isEmpty,"polskie litery w angielskim: \(left)")

    // Names shown from data.
    Language.now = .english
    var names:[String] = Bands.names
    names += Tile.allCases.map{$0.title};names += Effects.all.map{$0.title};names += Prep.Kind.allCases.map{$0.stage}
    names += Storage.Piece.Kind.allCases.map{$0.rawValue};names += Erase.Way.allCases.map{$0.title};names += Pane.Layout.allCases.map{$0.title}
    names += [Planned.Kind.added,.changed,.removed].map{$0.rawValue};names += Styles.built.map{$0.name};names += ["Dorabiam klatki","Zapisuję film","Usuwam obiekt"]
    names += Preset.built.map{$0.name}+Vibe.all.map{$0.name}+Preset.Keep.allCases.map{$0.rawValue}+Drift.allCases.map{$0.rawValue}
    names += HueCurves.Kind.allCases.map{$0.title}+NewSky.Kind.allCases.map{$0.title}+Quest.Kind.allCases.map{$0.stage};names.append(DepthPackage.author)
    names += Match.Doubt.allCases.map{$0.rawValue}+Topic.allCases.map{$0.title}
    names += Way.allCases.map{$0.title}+Show.Kind.allCases.map{$0.title}+Title.fonts.prefix(1).map{$0.title};names += Bank.all.flatMap{[$0.name,$0.about]}
    for n in names {check(English.table[n] != nil,"nazwa \(n)")}
    check(trName("Moja Zosia")=="Moja Zosia","własna nazwa zostaje")

    // Lines of a proposal: each piece of text they are made of.
    var lines = Set<String>()
    for (f,s) in files where ["Propozycja.swift","Dodatki.swift","Pasy.swift","Roznice.swift","WspolneAI.swift","GrupyKoloru.swift","DodatkiMontazu.swift"].contains(f) {
        for row in s.components(separatedBy:"\n") where !row.contains("Failure.message") && ["lines.append","d.append","w.append","what.append","return [","who","d=[","static let faint","\"smuga","add(.","pinned(","lines = [","parts.append","main = ","line:\"","after = "].contains(where:row.contains) {
            for l in literals(Array(row)) where !l.text.hasPrefix("tylko dla pasy") && !l.text.hasPrefix("np. ") {lines.insert(l.text.replacingOccurrences(of:"{}",with:"1"))}
        }
    }
    let bad = lines.map{($0,English.line($0))}.filter{$1.rangeOfCharacter(from:polish) != nil}
    check(lines.count>100 && bad.isEmpty,"wiersze propozycji \(lines.count): \(bad)")
    if ProcessInfo.processInfo.environment["POKAZ"] != nil {for l in lines.sorted() {print(l," → ",English.line(l))}}
    check(English.line("Ujęcie 3 • prędkość 1× → 0,5×, długość 0:04 → 0:08")=="Clip 3 • speed 1× → 0.5×, length 0:04 → 0:08","wiersz \(English.line("Ujęcie 3 • prędkość 1× → 0,5×, długość 0:04 → 0:08"))")
    for (a,b) in [("Ujęcie 1 • nowe niebo: zachód słońca, światło na ziemi 0,50, odbite w poziomie","Clip 1 • new sky: sunset, light on the ground 0.50, mirrored horizontally"),("Ujęcie 1 • nagrane niebo z powrotem","Clip 1 • the recorded sky is back"),("Ujęcie 2 • Barwy: krzywa barw odcień → nasycenie","Clip 2 • Colors: hue curve hue → saturation")] {check(English.line(a)==b,"wiersz \(English.line(a))")}
    check(English.line("Napis N1 • usunięcie „Nad morze od rana”")=="Title N1 • removed “Nad morze od rana”","słowa użytkownika zostają")

    // Values, edges and the language itself.
    check(tr(" Tempo ")==" Tempo " && tr("Eksportuję ")=="Exporting ","brzegi");check(tr("Skopiowano \(3) z \(7)")=="Copied 3 of 7","wartości")
    check(tr("Czegoś takiego nie ma \("{}")")=="Czegoś takiego nie ma {}","brak wpisu i nawiasy w wartości")
    check(English.remark("Podaj element albo przebitka, nie oba pola.") != "Podaj element albo przebitka, nie oba pola." && English.remark("The clip is too short.")=="The clip is too short.","uwagi dla asystenta")
    check(Chat.rules("").contains("in English"),"asystent po angielsku")
    Language.now = .polish
    check(tr("Skopiowano \(3) z \(7)")=="Skopiowano 3 z 7" && !Chat.rules("").contains("in English"),"po polsku bez zmian")
    let name = "zmora-test-"+UUID().uuidString,d = UserDefaults(suiteName:name)!;defer {d.removePersistentDomain(forName:name)}
    check(Language.saved(d,system:["en-GB","pl-PL"]) == .polish && Language.saved(d,system:["de-DE"]) == .english,"wybór pierwszy raz")
    Language.set(.english,d);check(Language.saved(d,system:["pl-PL"]) == .english && Language.now == .english,"zapamiętany")
}
