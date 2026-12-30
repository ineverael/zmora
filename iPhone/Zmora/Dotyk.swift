import SwiftUI
import AudioToolbox

// How the menus answer a finger: with a shake, and with a sound when it is wanted.
enum Buzz:String,CaseIterable {
    case none,light,middle,strong
    var title:String {switch self {case .none:"Brak";case .light:"Lekkie";case .middle:tr("Średnie",en:"Medium");case .strong:"Mocne"}}
}
enum Click:String,CaseIterable {
    case none,quiet,loud
    var title:String {switch self {case .none:"Brak";case .quiet:"Cichy";case .loud:"Głośny"}}
}
@MainActor enum Feel {
    private static let soft = UIImpactFeedbackGenerator(style:.light),firm = UIImpactFeedbackGenerator(style:.medium),hard = UIImpactFeedbackGenerator(style:.heavy)
    private static var sounds:[String:SystemSoundID] = [:],last = 0.0
    private static var shake:Buzz {UserDefaults.standard.string(forKey:"menuShake").flatMap(Buzz.init) ?? .middle}
    private static var click:Click {UserDefaults.standard.string(forKey:"menuClick").flatMap(Click.init) ?? .none}
    // The next field.
    static func tick() {
        // A fast turn of the scale would only buzz.
        let now = CACurrentMediaTime();guard now-last>0.025 else {return};last = now
        switch shake {
        case .none:break
        case .light:soft.impactOccurred(intensity:0.45);soft.prepare()
        case .middle:soft.impactOccurred(intensity:0.85);soft.prepare()
        case .strong:firm.impactOccurred(intensity:1);firm.prepare()
        }
        play(false)
    }
    // Something has been chosen, or the wheel went further.
    static func bump() {
        switch shake {
        case .none:break
        case .light:soft.impactOccurred(intensity:0.9)
        case .middle:firm.impactOccurred(intensity:1)
        case .strong:hard.impactOccurred(intensity:1)
        }
        play(true)
    }
    // A sound of the system: it does not stop the music of other apps, and the silent switch works.
    private static func play(_ deep:Bool) {
        let c = click;guard c != .none else {return}
        let key = c.rawValue+(deep ? "-1":"-0")
        if sounds[key]==nil {
            let u = URL.cachesDirectory.appendingPathComponent("klik-\(key).wav");var id:SystemSoundID = 0
            guard (try? wave(deep,c == .loud ? 0.6:0.16).write(to:u)) != nil,AudioServicesCreateSystemSoundID(u as CFURL,&id)==kAudioServicesNoError else {return}
            sounds[key] = id
        }
        if let id = sounds[key] {AudioServicesPlaySystemSound(id)}
    }
    private static func wave(_ deep:Bool,_ loud:Double)->Data {
        let rate = 44100.0,n = Int(rate*(deep ? 0.07:0.03)),tone = deep ? 720.0:1900.0,fade = deep ? 0.014:0.0045;var d = Data()
        func put<X:FixedWidthInteger>(_ x:X) {withUnsafeBytes(of:x.littleEndian) {d.append(contentsOf:$0)}}
        d.append(Data("RIFF".utf8));put(UInt32(36+2*n));d.append(Data("WAVEfmt ".utf8));put(UInt32(16));put(UInt16(1));put(UInt16(1));put(UInt32(rate));put(UInt32(rate*2));put(UInt16(2));put(UInt16(16));d.append(Data("data".utf8));put(UInt32(2*n))
        for i in 0..<n {let t = Double(i)/rate;put(Int16(32000*loud*min(1,t/0.0008)*exp(-t/fade)*sin(2*Double.pi*tone*t)))}
        return d
    }
}
