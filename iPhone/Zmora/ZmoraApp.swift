import SwiftUI
import AVFoundation

@main struct ZmoraApp:App {
    init() {
        Language.now = .polish      // screens are only in Polish so far, so messages of the engine are too
        MenuKind.settle()
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        Task.detached(priority:.utility) {Dots.warm()}
    }
    var body:some Scene {WindowGroup {Root().preferredColorScheme(.dark).tint(Shade.copper)}}
}
struct Root:View {
    @StateObject private var shelf = Shelf()
    @State private var open:Montage?
    var body:some View {
        ZStack {
            Shade.ground.ignoresSafeArea()
            if let m = open {EditorView(m:m) {m.close();shelf.read();open = nil;shelf.editing = false}.id(m.url).transition(.move(edge:.trailing))}
            else {ShelfView(shelf:shelf) {e,fresh in
                do {let p = try shelf.open(e);shelf.editing = true;open = Montage(url:e.url,project:p,fresh:fresh)} catch {shelf.problem = error.localizedDescription}
            }.transition(.move(edge:.leading))}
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
    static let ground = Color(white:0.086)
    static let panel = Color(white:0.06)
    static let card = Color(white:0.118)
    static let key = Color(white:0.17)
    static let line = Color(white:0.18)
    static let ink = Color(white:0.88)
    static let faint = Color(white:0.64)
    static let copper = Color(red:0.85,green:0.54,blue:0.36)
    static let ember = Color(red:0.67,green:0.36,blue:0.23)
    static let glow = Color(red:0.21,green:0.15,blue:0.12)
    static let head = Color(red:1,green:0.86,blue:0.75)
    static let sound = Color(red:0.40,green:0.70,blue:0.93)
    static let soundDark = Color(red:0.08,green:0.17,blue:0.25)
    static let gold = Color(red:0.93,green:0.76,blue:0.38)
    static let goldDark = Color(red:0.34,green:0.27,blue:0.12)
}
struct Key:ButtonStyle {
    var main = false,height = 52.0
    @Environment(\.isEnabled) private var on
    func makeBody(configuration c:Configuration)->some View {
        c.label.font(.body.weight(.semibold)).frame(maxWidth:.infinity,minHeight:height).foregroundStyle(main ? Color.black:Shade.ink)
            .background(main ? AnyShapeStyle(LinearGradient(colors:[Shade.copper,Shade.ember],startPoint:.top,endPoint:.bottom)):AnyShapeStyle(Shade.key),in:RoundedRectangle(cornerRadius:12))
            .opacity(on ? (c.isPressed ? 0.7:1):0.4)
    }
}
// A round place for a finger around a sign.
struct Sign:View {
    let name:String,label:String,act:()->Void
    init(_ name:String,_ label:String,_ act:@escaping ()->Void) {self.name = name;self.label = label;self.act = act}
    @Environment(\.isEnabled) private var on
    var body:some View {
        Button(action:act) {Image(systemName:name).font(.system(size:19,weight:.medium)).frame(width:44,height:44).contentShape(Rectangle())}
            .buttonStyle(.plain).opacity(on ? 1:0.35).accessibilityLabel(label)
    }
}
extension View {
    func problem(_ text:Binding<String?>)->some View {
        alert("Coś poszło nie tak",isPresented:Binding(get:{text.wrappedValue != nil},set:{if !$0 {text.wrappedValue = nil}})) {Button("OK") {}} message:{Text(text.wrappedValue ?? "")}
    }
}
enum Say {
    static func number(_ v:Double,_ d:Int = 1)->String {String(format:"%.\(d)f",v).replacingOccurrences(of:".",with:comma)}
    static func exact(_ s:Double)->String {let n = Int((max(0,s)*10).rounded(.down)+0.001);return String(format:"%d:%02d",n/600,n/10%60)+comma+"\(n%10)"}
    static func short(_ s:Double)->String {let n = Int(max(0,s).rounded());return String(format:"%d:%02d",n/60,n%60)}
    static func size(_ b:Int64)->String {let m = Double(b)/1_000_000;return m>=1000 ? number(m/1000)+" GB":"\(max(1,Int(m.rounded()))) MB"}
    static func count(_ n:Int,_ one:String,_ few:String,_ many:String)->String {
        "\(n) "+(n==1 ? one:(2...4).contains(n%10) && !(12...14).contains(n%100) ? few:many)
    }
}
