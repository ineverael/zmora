import Foundation

// Real recordings that come with the program. All are CC0 from Freesound, the authors are listed in Baza/AUTORZY.md.
struct Bank {
    enum Group:String,CaseIterable {case whoosh,hit,bike,drone
        var title:String {[tr("Świsty"),tr("Mocne uderzenia"),tr("Rower"),tr("Dron")][Group.allCases.firstIndex(of:self)!]}
    }
    struct Sound:Identifiable,Equatable {
        let word:String,name:String,group:Group,about:String,length:Double
        let peak:Double     // the strongest moment, 0 for an even sound
        var id:String {word}
        // Where a sound begins, so that its strongest moment falls on t.
        func start(_ t:Double)->Double {t-peak}
        // The film keeps a copy next to its other files, because the folder of the program changes with every installation.
        func clip() throws->Clip {
            let to = Bank.folder.appendingPathComponent("baza-"+word+".m4a"),f = FileManager.default
            if !f.fileExists(atPath:to.path) {
                guard let from = Bank.source(word) else {throw Failure.message(tr("Brakuje dźwięku „")+name+"”.")}
                try f.createDirectory(at:Bank.folder,withIntermediateDirectories:true);try f.copyItem(at:from,to:to)
            }
            return Clip(path:to.path,start:0,end:length)
        }
    }
    // The app sets both when it starts. home: where the recordings lie when they are not inside the program, as in tests.
    static var folder = FileManager.default.temporaryDirectory,home:URL?
    static func source(_ word:String)->URL? {
        if let home {return home.appendingPathComponent("baza-"+word+".m4a")}
        return Bundle.main.url(forResource:"baza-"+word,withExtension:"m4a") ?? Bundle.main.url(forResource:"baza-"+word,withExtension:"m4a",subdirectory:"Baza")}
    static func find(_ word:String)->Sound? {let w = word.lowercased();return all.first{$0.word==w}}
    static func at(_ path:String)->Sound? {
        let n = URL(fileURLWithPath:path).deletingPathExtension().lastPathComponent;return n.hasPrefix("baza-") ? find(String(n.dropFirst(5))):nil
    }
    static let all:[Sound] = [
        .init(word:"piasta",name:"Piasta",group:.bike,about:"klikanie zapadek piasty z bliska",length:9.42,peak:0.00),
        .init(word:"piasta_szybka",name:"Szybka piasta",group:.bike,about:"szybkie, równe klikanie wolnobiegu",length:11.55,peak:0.00),
        .init(word:"kolo",name:"Koło w biegu",group:.bike,about:"koło toczy się i cyka, średnia prędkość",length:25.10,peak:0.00),
        .init(word:"kolo_zwalnia",name:"Koło zwalnia",group:.bike,about:"koło cyka coraz wolniej",length:24.35,peak:0.00),
        .init(word:"szuter",name:"Szuter",group:.bike,about:"jazda po szutrze",length:15.40,peak:0.00),
        .init(word:"hamowanie",name:"Hamowanie na szutrze",group:.bike,about:"dojazd i hamowanie na szutrze",length:4.70,peak:0.00),
        .init(word:"poslizg",name:"Poślizg",group:.bike,about:"krótkie, ostre hamowanie na ziemi",length:2.10,peak:0.65),
        .init(word:"zatrzymanie",name:"Zatrzymanie",group:.bike,about:"rower hamuje na żwirze",length:3.40,peak:1.73),
        .init(word:"hamulce",name:"Hamulce",group:.bike,about:"hamulce roweru z bliska",length:3.60,peak:1.71),
        .init(word:"bieg",name:"Zmiana biegu",group:.bike,about:"klik przerzutki",length:0.85,peak:0.17),
        .init(word:"przelot",name:"Przelot drona",group:.drone,about:"dron przelatuje tuż obok",length:4.80,peak:1.89),
        .init(word:"przeloty",name:"Przeloty drona",group:.drone,about:"kilka przelotów po kolei",length:22.00,peak:0.00),
        .init(word:"wznoszenie",name:"Dron w górę",group:.drone,about:"mały dron szybko się wznosi",length:3.99,peak:0.00),
        .init(word:"dron",name:"Lot drona",group:.drone,about:"start, lot i lądowanie małego drona",length:32.80,peak:0.00),
        .init(word:"swist",name:"Świst krótki",group:.whoosh,about:"krótki, wyraźny świst na szybkie cięcie",length:0.75,peak:0.17),
        .init(word:"swist_gleboki",name:"Świst głęboki",group:.whoosh,about:"niski, mocny świst na duże przejście",length:2.90,peak:0.45),
        .init(word:"machniecie",name:"Machnięcie",group:.whoosh,about:"bardzo krótkie machnięcie",length:0.45,peak:0.07),
        .init(word:"swist_wsteczny",name:"Świst wsteczny",group:.whoosh,about:"narasta i urywa się na cięciu",length:0.66,peak:0.47),
        .init(word:"swist_przejscie",name:"Świst przejścia",group:.whoosh,about:"miękkie przejście",length:0.90,peak:0.07),
        .init(word:"swist_lekki",name:"Świst lekki",group:.whoosh,about:"delikatny powiew",length:1.80,peak:0.47),
        .init(word:"uderzenie",name:"Uderzenie",group:.hit,about:"mocne filmowe uderzenie",length:3.85,peak:0.23),
        .init(word:"uderzenie_miekkie",name:"Miękkie uderzenie",group:.hit,about:"niskie, łagodne uderzenie",length:5.50,peak:0.05),
        .init(word:"uderzenie_krotkie",name:"Krótkie uderzenie",group:.hit,about:"suche, krótkie uderzenie",length:1.80,peak:0.03),
        .init(word:"narastanie",name:"Narastanie krótkie",group:.hit,about:"narasta do najmocniejszej chwili na końcu",length:2.00,peak:1.97),
        .init(word:"narastanie_dlugie",name:"Narastanie długie",group:.hit,about:"długa fala, najmocniejsza przed połową",length:5.20,peak:1.71)
    ]
}
extension Project {
    // Lies with the clip under its beginning, so it moves together with the picture.
    @discardableResult mutating func addSound(_ s:Bank.Sound,at t:Double,volume:Double = 0.7) throws->UUID {
        guard t>=0,t<=length else {throw Failure.message(tr("Dźwięk wypada poza filmem."))}
        let c = try s.clip(),want = s.start(t),from = max(0,want),skip = from-want,long = min(s.length-skip,length-from)
        guard long>=0.1,let i = index(at:from) else {throw Failure.message(tr("Dźwięk wypada poza filmem."))}
        var x = c;x.start = skip;x.end = skip+long;x.volume = volume
        // Cut by an edge of the film, so it must not click.
        if skip>0.001 {x.fadeIn = min(0.05,long/4)};if long<s.length-skip-0.001 {x.fadeOut = min(0.4,long/4)}
        let l = Layer(kind:.audio,clip:x,anchor:clips[i].id,at:from-offset(i),limit:s.length)
        layers.append(l);try validate();return l.id
    }
}
