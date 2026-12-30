import SwiftUI
import AVFoundation

@main struct ZmoraApp:App {
    init() {
        Language.now = Language.phone
        MenuKind.settle()
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        Task.detached(priority:.utility) {Dots.warm()}
    }
    var body:some Scene {WindowGroup {Dressed()}}
}
// Light or dark, and letters a little smaller than usual in the system. Whoever has set big letters keeps them.
private struct Dressed:View {
    @AppStorage("lookDark") private var dark = false
    @Environment(\.dynamicTypeSize) private var size
    private var small:DynamicTypeSize {
        let all = DynamicTypeSize.allCases
        guard size<=DynamicTypeSize.xxxLarge,let i = all.firstIndex(of:size) else {return size};return all[max(0,i-3)]
    }
    var body:some View {Root().preferredColorScheme(dark ? .dark:.light).dynamicTypeSize(small).tint(Shade.fire)}
}
struct Root:View {
    @StateObject private var shelf = Shelf()
    @State private var open:Montage?
    @State private var language = Language.now
    var body:some View {
        ZStack {
            Shade.ground.ignoresSafeArea()
            if let m = open {EditorView(m:m) {m.close();shelf.read();open = nil;shelf.editing = false}.id(m.url).transition(.move(edge:.trailing))}
            else {ShelfView(shelf:shelf,language:$language) {e,fresh in
                do {let p = try shelf.open(e);shelf.editing = true;open = Montage(url:e.url,project:p,fresh:fresh)} catch {shelf.problem = error.localizedDescription}
            }.id(language).transition(.move(edge:.leading))}
        }.foregroundStyle(Shade.ink).animation(.easeOut(duration:0.22),value:open?.url)
    }
}
// The screen stays on as long as any long work needs it.
@MainActor enum Awake {
    private static var who = Set<String>()
    static func keep(_ name:String,_ on:Bool) {if on {who.insert(name)} else {who.remove(name)};UIApplication.shared.isIdleTimerDisabled = !who.isEmpty}
}
// The same colours as on the Mac: blue is sound, gold is titles and changed values.
enum Shade {
    private static func ink(_ h:UInt32,_ a:Double = 1)->UIColor {UIColor(red:Double(h>>16&255)/255,green:Double(h>>8&255)/255,blue:Double(h&255)/255,alpha:a)}
    // One colour for the light look and one for the dark.
    static func duo(_ light:UInt32,_ dark:UInt32,_ a:Double = 1,_ b:Double = 1)->Color {
        let l = ink(light,a),d = ink(dark,b);return Color(uiColor:UIColor {$0.userInterfaceStyle == .dark ? d:l})
    }
    static let ground = duo(0xF3F3F3,0x161616)
    static let panel = duo(0xF3F3F3,0x0F0F0F)
    static let card = duo(0xFFFFFF,0x1E1E1E)
    static let key = duo(0xE8E7E6,0x2B2B2B)
    static let tab = duo(0xFFFFFF,0x474747)
    static let line = duo(0xD9D7D5,0x2E2E2E)
    static let ink = duo(0x1D1A18,0xE0E0E0)
    static let faint = duo(0x5F5955,0xA3A3A3)
    static let copper = duo(0x92441C,0xD98A5C)      // letters, signs and frames
    static let fire = duo(0xB25A2A,0xD98A5C)        // the ground of the main button goes from this to the next one
    static let ember = duo(0x8D411B,0xAB5C3B)
    static let on = duo(0xFFFFFF,0x000000)          // letters on it
    static let glow = duo(0xF9E7DC,0x36261F)
    static let head = duo(0x1D1A18,0xFFDBBF)
    static let sound = duo(0x124D7A,0x66B3ED)
    static let soundDark = duo(0xD2E5F5,0x142B40)
    static let gold = duo(0x674900,0xEDC261)
    static let goldDark = duo(0xF4E2AE,0x57451F)
    static let spark = duo(0x57389A,0xCCB3F5)       // effects on the timeline
    static let sparkDark = duo(0xE7DEF8,0x36294F)
    static let edge = duo(0x462D1E,0xFFFFFF,0.16,0.2)      // a thin line around glass
    static let halo = duo(0xFFFFFF,0x000000)        // behind letters on the film
    // A plate under letters that lie on the film.
    static func veil(_ o:Double)->Color {duo(0xFFFFFF,0,min(1,o*(1.9-0.9*o)),o)}
}
struct Around:View {
    @AppStorage("filmGround") private var ground = FilmGround.auto
    var body:some View {ground.color}
}
// What is seen around the film. It has no colour of its own, so it does not deceive the eye.
enum FilmGround:String,CaseIterable {
    case auto,light,grey,black
    static let shown:[FilmGround] = [.light,.grey,.black]
    var title:String {switch self {case .auto,.light:"Jasne";case .grey:"Szare";case .black:"Czarne"}}
    var color:Color {switch self {case .auto:Shade.duo(0xD2D2D2,0);case .light:Shade.duo(0xD2D2D2,0xD2D2D2);case .grey:Shade.duo(0x8C8C8C,0x8C8C8C);case .black:.black}}
}
struct Key:ButtonStyle {
    var main = false,height = 42.0
    @Environment(\.isEnabled) private var on
    func makeBody(configuration c:Configuration)->some View {
        c.label.font(.body.weight(.semibold)).lineLimit(height<40 ? 1:2).minimumScaleFactor(0.75).padding(.horizontal,6).frame(maxWidth:.infinity,minHeight:height).foregroundStyle(main ? Shade.on:Shade.ink)
            .background(main ? AnyShapeStyle(LinearGradient(colors:[Shade.fire,Shade.ember],startPoint:.top,endPoint:.bottom)):AnyShapeStyle(Shade.key),in:RoundedRectangle(cornerRadius:12))
            .opacity(on ? (c.isPressed ? 0.7:1):0.4)
    }
}
// A round place for a finger around a sign.
struct Sign:View {
    let name:String,label:String,act:()->Void
    init(_ name:String,_ label:String,_ act:@escaping ()->Void) {self.name = name;self.label = label;self.act = act}
    @Environment(\.isEnabled) private var on
    var body:some View {
        Button(action:act) {Image(systemName:name).font(.system(size:18,weight:.medium)).frame(width:44,height:44).contentShape(Rectangle())}
            .buttonStyle(.plain).opacity(on ? 1:0.35).accessibilityLabel(trName(label))
    }
}
extension View {
    func problem(_ text:Binding<String?>)->some View {
        alert(tr("Coś poszło nie tak"),isPresented:Binding(get:{text.wrappedValue != nil},set:{if !$0 {text.wrappedValue = nil}})) {Button("OK") {}} message:{Text(text.wrappedValue ?? "")}
    }
}
enum Say {
    static func number(_ v:Double,_ d:Int = 1)->String {String(format:"%.\(d)f",v).replacingOccurrences(of:".",with:comma)}
    static func exact(_ s:Double)->String {let n = Int((max(0,s)*10).rounded(.down)+0.001);return String(format:"%d:%02d",n/600,n/10%60)+comma+"\(n%10)"}
    static func short(_ s:Double)->String {let n = Int(max(0,s).rounded());return String(format:"%d:%02d",n/60,n%60)}
    static func size(_ b:Int64)->String {let m = Double(b)/1_000_000;return m>=1000 ? number(m/1000)+" GB":"\(max(1,Int(m.rounded()))) MB"}
    static func count(_ n:Int,_ one:String,_ few:String,_ many:String)->String {
        if Language.now == .english {let w = PhoneEnglish.counted[one] ?? (one,few);return "\(n) "+(n==1 ? w.0:w.1)}
        return "\(n) "+(n==1 ? one:(2...4).contains(n%10) && !(12...14).contains(n%100) ? few:many)
    }
}
