import Foundation
import simd

// Movement of light and film faults over the picture. Everything 0...1, zero is off.
struct Effects:Codable,Hashable {
    var glow = 0.0        // soft light around bright places
    var halation = 0.0    // red edge of strong lights
    var leak = 0.0        // warm light coming in at the edges
    var dust = 0.0        // specks and scratches
    var fringe = 0.0      // colours apart near the edges
    var tape = 0.0        // video cassette
    static let all:[(word:String,title:String,key:WritableKeyPath<Effects,Double>)] = [("poswiata","Poświata",\.glow),("halacja","Czerwona obwódka",\.halation),("przeblyski","Przebłyski",\.leak),
        ("kurz","Kurz i rysy",\.dust),("rozjechanie","Rozjechane kolory",\.fringe),("kaseta","Kaseta VHS",\.tape)]
    var valid:Bool {Effects.all.allSatisfy{(0...1).contains(self[keyPath:$0.key])}}
    var empty:Bool {self==Effects()}
    static func * (_ e:Effects,_ k:Double)->Effects {var n = e;for x in all {n[keyPath:x.key] = e[keyPath:x.key]*k};return n}
}
// A ready look. It is a layer of its own over the correction, which it never touches.
struct Style:Codable,Hashable {
    var id:String
    var name:String
    var grade:Grade
    var effects = Effects()
    var grey = false      // black and white made after everything else, so families of colours still set the brightness
    var valid:Bool {
        !id.isEmpty && id.count<=80 && !name.isEmpty && name.count<=60 && grade.valid && grade.masks.isEmpty && !grade.log && effects.valid
    }
    init(id:String,name:String,grade:Grade,effects:Effects = Effects(),grey:Bool = false) {self.id = id;self.name = name;self.grade = grade;self.effects = effects;self.grey = grey}
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init(id:try c.decode(String.self,forKey:.id),name:try c.decode(String.self,forKey:.name),grade:try c.decode(Grade.self,forKey:.grade),
                  effects:try c.decodeIfPresent(Effects.self,forKey:.effects) ?? Effects(),grey:try c.decodeIfPresent(Bool.self,forKey:.grey) ?? false)
        grade = grade.tidy;for x in Effects.all {effects[keyPath:x.key] = Grade.tidy(effects[keyPath:x.key])}
    }
}
extension Grade {
    // JSON in macOS 13 reads some numbers back one bit away, for example -0.07. An untouched style would then look changed.
    static func tidy(_ v:Double)->Double {(v*1e9).rounded()/1e9}
    var tidy:Grade {
        var g = self
        for k in Grade.numbers {g[keyPath:k] = Grade.tidy(g[keyPath:k])}
        for k in [\Grade.lift,\.gamma,\.gain] {let w = g[keyPath:k];g[keyPath:k] = Wheel(x:Grade.tidy(w.x),y:Grade.tidy(w.y),level:Grade.tidy(w.level))}
        for k in [\Grade.master,\.red,\.green,\.blue] {g[keyPath:k] = g[keyPath:k].map{Dot(x:Grade.tidy($0.x),y:Grade.tidy($0.y))}}
        g.bands = g.bands.map{var b = $0;b.hue = Grade.tidy(b.hue);b.saturation = Grade.tidy(b.saturation);b.light = Grade.tidy(b.light);return b}
        return g
    }
}
// A full copy lies in the clip, so changing or deleting a style on the list changes no film.
struct Worn:Codable,Hashable {
    var style:Style
    var strength = 1.0
    var valid:Bool {style.valid && (0...1).contains(strength)}
    // Colour of the style as one cube sees it.
    var dye:Dye? {
        let d = Dye(grade:style.grade.plain,grey:style.grey,strength:strength)
        return strength==0 || (d.grade==Grade() && !d.grey) ? nil:d
    }
    var effects:Effects {style.effects*strength}
    // The clip's own vignette or grain wins over that of the style.
    func finish(_ g:Grade)->Grade {
        var n = g
        if g.vignette==0 {n.vignette = style.grade.vignette*strength;n.vignetteSize = style.grade.vignetteSize}
        if g.grain==0 {n.grain = style.grade.grain*strength;n.grainSize = style.grade.grainSize}
        return n
    }
    var changed:Bool {Styles.built.first{$0.id==style.id}.map{$0 != style} ?? false}
}
struct Dye:Hashable {let grade:Grade;let grey:Bool;let strength:Double}
extension Grade {
    // Evening out of a clip: light and white balance. The rest is its look.
    var level:Grade {var g = Grade();g.exposure = exposure;g.temperature = temperature;g.tint = tint;g.profile = profile;g.inputLut = inputLut;g.masks = masks;return g}
    var looking:Grade {var g = self;g.exposure = 0;g.temperature = 0;g.tint = 0;g.profile = nil;g.inputLut = nil;g.masks = [];return g}
}
extension Clip {
    // The look of this clip as a style. A style that is already on the clip is saved as it is, with its changed effects.
    func styled(_ raw:String,id:String = "u-"+UUID().uuidString.lowercased()) throws->Style {
        let name = Proposal.text(raw,60)
        guard !name.isEmpty else {throw Failure.message(tr("Wpisz nazwę stylu."))}
        if let worn {return Style(id:id,name:name,grade:worn.style.grade,effects:worn.style.effects,grey:worn.style.grey)}
        guard grade.looking != Grade() else {throw Failure.message(tr("To ujęcie ma tylko wyrównanie koloru. Najpierw ustaw wygląd, na przykład kontrast, koła albo krzywe."))}
        return Style(id:id,name:name,grade:grade.looking)
    }
    // Why the look cannot move to a style without changing the picture.
    var unmovable:String? {
        if worn != nil {return "Ujęcie ma już styl."}
        if !grade.masks.isEmpty {return "Ujęcie ma maski, które działają przed stylem."}
        if gradeEnd != nil {return "Kolor zmienia się w czasie, a styl jest stały."}
        if grade.looking==Grade() {return "Ujęcie ma samo wyrównanie, bez wyglądu."}
        return nil
    }
    mutating func moveLook(_ name:String) throws {
        if let why = unmovable {throw Failure.message(why)}
        let s = try styled(name);grade = grade.level;worn = Worn(style:s)
    }
}
extension Project {
    // One style on every clip and overlay.
    mutating func wear(_ w:Worn?) {
        for i in clips.indices {clips[i].worn = w}
        for i in layers.indices where layers[i].kind == .video {layers[i].clip.worn = w}
    }
}
enum Styles {
    static let built:[Style] = {
        let raw = #"""
        [{"id":"mroczny","nazwa":"Mroczny","korekcja":{"ekspozycja":-0.35,"temperatura":-0.05,"kontrast":0.18,"cienie":0.08,"swiatla":-0.55,"nasycenie":-0.11,"kola":{"cienie":{"x":-0.05,"y":-0.035},"srednie":{"x":-0.015,"y":-0.012},"swiatla":{"x":0.02,"y":0.006}},"krzywe":{"rgb":[[0,0.012],[0.2,0.145],[0.5,0.44],[0.8,0.73],[1,0.9]]},"barwy":{"zolty":{"odcien":-0.12,"nasycenie":-0.23,"jasnosc":-0.2},"zielony":{"odcien":0.12,"nasycenie":-0.3,"jasnosc":-0.25},"niebieski":{"odcien":-0.15,"nasycenie":-0.25,"jasnosc":-0.3},"morski":{"jasnosc":-0.05}},"winieta":0.32,"ziarno":0.08},"efekty":{}},
        {"id":"hapoja","nazwa":"Hapoja","korekcja":{"nasycenie":-0.1,"krzywe":{"rgb":[[0,0.008],[0.1,0.045],[0.2,0.11],[0.35,0.225],[0.5,0.37],[0.65,0.53],[0.8,0.71],[0.9,0.84],[1,0.965]],"r":[[0,0.004],[0.31,0.278],[0.55,0.51],[0.8,0.785],[1,1]],"g":[[0,0],[0.31,0.317],[0.55,0.555],[1,1]],"b":[[0,0.014],[0.31,0.362],[0.55,0.595],[0.8,0.82],[1,0.98]]},"barwy":{"czerwony":{"nasycenie":0.15},"pomaranczowy":{"odcien":-0.1,"nasycenie":0.12},"zolty":{"odcien":-0.35,"nasycenie":-0.25,"jasnosc":-0.15},"zielony":{"odcien":-0.75,"nasycenie":-0.45,"jasnosc":-0.25},"niebieski":{"odcien":-0.25,"nasycenie":-0.3,"jasnosc":-0.2},"fioletowy":{"nasycenie":-0.4,"jasnosc":-0.1},"rozowy":{"nasycenie":-0.35,"jasnosc":-0.1}},"winieta":0.18},"efekty":{}},
        {"id":"filmowy","nazwa":"Filmowy","korekcja":{"ekspozycja":-0.05,"temperatura":0.03,"kontrast":0.12,"cienie":0.08,"swiatla":-0.35,"nasycenie":-0.05,"kola":{"cienie":{"x":-0.05,"y":-0.03},"swiatla":{"x":0.055,"y":0.015}},"krzywe":{"rgb":[[0,0.03],[0.2,0.185],[0.5,0.5],[0.8,0.79],[1,0.95]]},"barwy":{"zolty":{"odcien":-0.12,"nasycenie":-0.12},"zielony":{"odcien":-0.2,"nasycenie":-0.25},"niebieski":{"odcien":-0.15,"nasycenie":-0.15,"jasnosc":-0.08}},"winieta":0.15,"ziarno":0.08},"efekty":{"poswiata":0.2,"halacja":0.2}},
        {"id":"zachod","nazwa":"Zachód słońca","korekcja":{"ekspozycja":-0.05,"temperatura":0.28,"odcien":0.04,"kontrast":0.06,"cienie":0.12,"swiatla":-0.4,"nasycenie":0.04,"kola":{"srednie":{"x":0.03,"y":0.01},"swiatla":{"x":0.08,"y":0.03}},"krzywe":{"rgb":[[0,0.035],[0.5,0.51],[1,0.95]]},"barwy":{"zolty":{"odcien":-0.25},"zielony":{"odcien":-0.35,"nasycenie":-0.25},"niebieski":{"nasycenie":-0.4}},"winieta":0.18},"efekty":{"poswiata":0.3,"przeblyski":0.25}},
        {"id":"reklama","nazwa":"Reklama","korekcja":{"ekspozycja":0.08,"kontrast":0.16,"cienie":0.12,"swiatla":-0.25,"nasycenie":0.12,"krzywe":{"rgb":[[0,0],[0.2,0.18],[0.5,0.52],[0.8,0.84],[1,1]]},"barwy":{"zielony":{"odcien":-0.1,"nasycenie":-0.08},"niebieski":{"nasycenie":0.08,"jasnosc":-0.1}}},"efekty":{}},
        {"id":"mgla","nazwa":"Mgła","korekcja":{"ekspozycja":0.12,"temperatura":-0.08,"kontrast":-0.22,"cienie":0.2,"swiatla":-0.2,"nasycenie":-0.32,"kola":{"cienie":{"x":-0.03,"y":-0.03}},"krzywe":{"rgb":[[0,0.09],[0.5,0.55],[1,0.95]]},"barwy":{"zielony":{"nasycenie":-0.25},"zolty":{"nasycenie":-0.25}}},"efekty":{"poswiata":0.25}},
        {"id":"czarnobialy","nazwa":"Czarno-biały","szary":true,"korekcja":{"kontrast":0.24,"cienie":0.05,"swiatla":-0.3,"krzywe":{"rgb":[[0,0.015],[0.2,0.16],[0.5,0.5],[0.8,0.83],[1,0.97]]},"barwy":{"zolty":{"jasnosc":-0.3},"zielony":{"jasnosc":-0.35}},"winieta":0.25,"ziarno":0.16},"efekty":{"kurz":0.1}}]
        """#
        let list = (try? JSONSerialization.jsonObject(with:Data(raw.utf8))) as? [[String:Any]] ?? []
        return list.compactMap{d in
            guard let id = d["id"] as? String,let name = d["nazwa"] as? String,let g = try? GradeText.read(d["korekcja"],over:Grade()) else {return nil}
            var e = Effects();for x in Effects.all {if let v = (d["efekty"] as? [String:Any])?[x.word] as? Double {e[keyPath:x.key] = v}}
            return Style(id:id,name:name,grade:g,effects:e,grey:d["szary"] as? Bool ?? false)
        }
    }()
}
// Styles saved by the user, one file for each. A damaged file is left alone and only mentioned.
struct StyleShelf {
    static let most = 100
    let folder:URL
    private(set) var own:[Style] = []
    private(set) var broken:[String] = []
    private var files:[String:URL] = [:]
    init(_ folder:URL) {
        self.folder = folder
        let all = ((try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.creationDateKey,.fileSizeKey])) ?? []).filter{$0.pathExtension=="json"}
        var read:[(Style,Date)] = []
        for u in all {
            let v = try? u.resourceValues(forKeys:[.creationDateKey,.fileSizeKey])
            guard (v?.fileSize ?? 0)<1_000_000,let d = try? Data(contentsOf:u),let s = try? JSONDecoder().decode(Style.self,from:d),s.valid,files[s.id]==nil,!Styles.built.contains(where:{$0.id==s.id}) else {broken.append(u.lastPathComponent);continue}
            files[s.id] = u;read.append((s,v?.creationDate ?? .distantPast))
        }
        own = read.sorted{$0.1==$1.1 ? $0.0.id<$1.0.id:$0.1<$1.1}.map{$0.0}
    }
    var all:[Style] {Styles.built+own}
    // Labels for the assistant, which never sees the user's names.
    func label(_ s:Style)->String? {Styles.built.contains{$0.id==s.id} ? s.id:own.firstIndex{$0.id==s.id}.map{"U\($0+1)"}}
    func find(_ word:String)->Style? {
        let w = word.lowercased()
        if let s = Styles.built.first(where:{$0.id==w || $0.name.lowercased()==w}) {return s}
        return own.indices.first{"u\($0+1)"==w}.map{own[$0]}
    }
    mutating func save(_ s:Style) throws {
        guard s.valid,!Styles.built.contains(where:{$0.id==s.id}) else {throw Failure.message(tr("Nie można zapisać tego stylu."))}
        let old = files[s.id]
        guard old != nil || own.count<StyleShelf.most else {throw Failure.message(tr("Możesz mieć najwyżej \(StyleShelf.most) własnych stylów. Usuń któryś."))}
        let target = old ?? folder.appendingPathComponent("styl-"+UUID().uuidString.lowercased()+".json")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try JSONEncoder().encode(s).write(to:target,options:.atomic)
        files[s.id] = target
        if let i = own.firstIndex(where:{$0.id==s.id}) {own[i] = s} else {own.append(s)}
    }
    mutating func delete(_ id:String) throws {
        guard let u = files[id] else {return}
        try FileManager.default.removeItem(at:u);files[id] = nil;own.removeAll{$0.id==id}
    }
}
