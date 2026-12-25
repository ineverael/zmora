import Foundation

extension GyroShelf {
    // Whether a recording has readings fit for use. Only its beginning is read.
    func probe(_ path:String)->State {
        if let s = state(path) {return s}
        let m = Result{try Motion.read(path,from:0,to:0.5)}
        if case .success(let m?) = m,!m.held {return .ready}
        return load(path,0,0.5)
    }
}
// What the assistant sets about steadying. Strength is common to both ways, the rest belongs to the gyroscope.
struct SteadyEdit {
    var strength:Double?
    var gyro:Bool?
    var most:Double?,straight:Double?,level:Double?,repair:Double?
    var rows:Bool?
    static let keys = ["sila","zyroskop","najwieksze_powiekszenie","prostowanie","horyzont","falowanie","poprawka_zyroskopu"]
    static var schema:[String:Any] {
        func part(_ t:String)->[String:Any] {["type":"number","minimum":0,"maximum":1,"description":"tylko dla stabilizacja: "+t]}
        return ["zyroskop":["type":"boolean","description":"tylko dla stabilizacja: true liczy z danych kamery, false z obrazu"],
            "najwieksze_powiekszenie":["type":"number","minimum":Gyro.range.lowerBound,"maximum":Gyro.range.upperBound,"description":"tylko dla stabilizacja z żyroskopem, domyślnie 1.3"],
            "prostowanie":part("ile wygięcia obiektywu usunąć"),"horyzont":part("jak mocno trzymać poziom"),"falowanie":["type":"boolean","description":"tylko dla stabilizacja: usuwa falowanie obrazu, domyślnie true"],
            "poprawka_zyroskopu":part("ile błędów żyroskopu poprawić z obrazu")]
    }
    static func read(_ c:[String:Any]) throws->SteadyEdit {
        func part(_ k:String,_ r:ClosedRange<Double> = 0...1) throws->Double? {try c[k].map{try Assistant.number($0,k,r)}}
        let e = SteadyEdit(strength:try part("sila"),gyro:try Assistant.yes(c["zyroskop"],"zyroskop"),most:try part("najwieksze_powiekszenie",Gyro.range),straight:try part("prostowanie"),level:try part("horyzont"),
                           repair:try part("poprawka_zyroskopu"),rows:try Assistant.yes(c["falowanie"],"falowanie"))
        guard keys.contains(where:{c[$0] != nil}) else {throw Failure.message("Zmiana „stabilizacja” potrzebuje pola sila.")}
        guard e.gyro != false || !e.tuned else {throw Failure.message("Pola "+keys[2...].joined(separator:", ")+" działają tylko z żyroskopem.")}
        return e
    }
    private var tuned:Bool {most != nil || straight != nil || level != nil || repair != nil || rows != nil}
    func on(_ c:inout Clip,_ label:String) throws {
        let was = c.steady
        if let strength {c.steady = strength}
        if gyro==false {c.gyro = nil;return}
        // The gyroscope is better, so it is chosen when steadying is switched on.
        let asked = gyro==true || tuned,fresh = was==0 && c.steady>0
        guard asked || (fresh && c.gyro==nil) else {return}
        switch GyroShelf.shared.probe(c.path) {
        case .ready:break
        case .held:if asked {throw Failure.message("Element \(label): kamera sama ustabilizowała to nagranie, więc żyroskopu nie da się użyć.")};return
        case .none,.broken:if asked {throw Failure.message("Element \(label) nie ma danych z żyroskopu. Zostaje stabilizacja z obrazu, bez pola zyroskop.")};return
        }
        guard c.steady>0 else {throw Failure.message("Element \(label) ma wyłączoną stabilizację. Podaj też pole sila.")}
        var g = c.gyro ?? Gyro()
        if let most {g.most = most};if let straight {g.straight = straight};if let level {g.level = level};if let repair {g.repair = repair};if let rows {g.rows = rows}
        c.gyro = g
    }
    static func text(_ c:Clip)->String {
        guard c.steady>0 else {return "bez stabilizacji"}
        var t = "stabilizacja "+Blur.percent(c.steady);guard let g = c.gyro else {return t}
        t += " z żyroskopu, powiększenie do \(Int(((g.most-1)*100).rounded()))%"
        if g.straight>0 {t += ", prostowanie obiektywu "+Blur.percent(g.straight)};if g.level>0 {t += ", trzymanie poziomu "+Blur.percent(g.level)}
        if g.repair>0 {t += ", poprawka żyroskopu "+Blur.percent(g.repair)};if !g.rows {t += ", bez usuwania falowania"}
        return t
    }
}
extension Gyro {
    var told:[String:Any] {["najwieksze_powiekszenie":Assistant.round(most),"prostowanie":Assistant.round(straight),"horyzont":Assistant.round(level),"falowanie":rows,"poprawka_zyroskopu":Assistant.round(repair)]}
}
