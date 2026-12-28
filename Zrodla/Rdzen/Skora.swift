import Foundation
import simd

// Skin: a ready range of colours, and how near its natural hue it is. Skin of every complexion has nearly the same hue and differs in brightness and strength of colour.
enum Skin {
    // Angle on a vectorscope with blue-yellow to the right and red-cyan up.
    static let line = 123.0
    static let name = "Skóra"
    // Difference from the line that is still ordinary for skin, towards red and towards yellow.
    static let near = -15.0...32.0      // rosy complexions reach -14, light golden ones 29
    static func chroma(_ c:SIMD3<Double>)->SIMD2<Double> {let y = simd_dot(c,Grader.luma);return SIMD2((c.z-y)/1.8556,(c.x-y)/1.5748)}
    static func angle(_ c:SIMD3<Double>)->Double {let v = chroma(c),a = atan2(v.y,v.x)*180 / .pi;return a<0 ? a+360:a}
    static var tone:Tone {var t = Tone();t.hue = 24;t.width = 44;t.dull = 0.09;t.vivid = 0.72;t.dark = 0.08;t.bright = 0.97;t.soft = 0.25;return t}
    static var place:Mask {var a = Area.fresh(.colour);a.tone = tone;var m = Mask(a);m.name = tr("Skóra");return m}
    enum Verdict:Equatable {
        case natural,yellow,pink,pale,none      // none: there is next to nothing in the place
        var text:String {
            switch self {
            case .natural:return tr("Odcień skóry mieści się w naturalnym zakresie.")
            case .yellow:return tr("Skóra jest za żółta lub zielonkawa. Dodaj trochę różu pokrętłem Odcień.")
            case .pink:return tr("Skóra jest za różowa lub czerwona. Odejmij różu pokrętłem Odcień albo ociepl obraz.")
            case .pale:return tr("Skóra ma za mało koloru, żeby ocenić odcień.")
            case .none:return tr("W tym miejscu prawie nic nie ma. Wskaż skórę pipetą.")
            }
        }
        // For the assistant.
        var word:String {switch self {case .natural:return "naturalna";case .yellow:return "za_zolta_lub_zielona";case .pink:return "za_rozowa_lub_czerwona";case .pale:return "za_malo_koloru";case .none:return "brak"}}
    }
    static func judge(_ c:SIMD3<Double>,share:Double)->(verdict:Verdict,off:Double) {
        guard share>=0.002 else {return (.none,0)}
        var off = angle(c)-line;if off>180 {off -= 360};if off < -180 {off += 360}
        if simd_length(chroma(c))<0.009 {return (.pale,0)}
        return (near.contains(off) ? .natural:(off>0 ? .yellow:.pink),off)
    }
}
extension Skin {
    // One place of one clip in the finished picture, without building the rest of the film.
    static func look(_ c:Clip,_ place:Int,_ p:Project,cpu:Bool) async throws->(verdict:Verdict,off:Double)? {
        var one = Project(),c = c;let f = c.framing(p.slot(c.id));c.frames = [:];c.setFraming(f,p.format)
        one.format = p.format;one.fps = p.fps;one.teams = p.teams;one.clips = [c]
        let r = Reach(one,nil);guard !r.items.isEmpty else {return nil}
        return try await Probe.look(r.items,r,trial:[],samples:2,cpu:cpu).first?.places.first{$0.number==place+1}?.skin
    }
}
extension Mask {
    // Meant for skin: it looks for its hue, and either says so in its name or is kept to a person.
    var skin:Bool {
        guard areas.contains(where:{a in a.tone.map{t in var d = abs(t.hue-Skin.tone.hue);if d>180 {d = 360-d};return d<=20 && t.width<=90} ?? false}) else {return false}
        let n = (name ?? "").lowercased();return ["skór","skor","skin","twarz","face"].contains{n.contains($0)} || areas.contains{$0.kind == .person}
    }
    // Colours of skin are also in wood and sand. A person around it leaves only the skin.
    var skinOnPerson:Bool {areas.contains{$0.kind == .person && $0.join == .common}}
}
extension Measured.Place {
    var skin:(verdict:Skin.Verdict,off:Double) {Skin.judge(inside.map{SIMD3($0.r,$0.g,$0.b)} ?? .zero,share:inside==nil ? 0:share)}
}
