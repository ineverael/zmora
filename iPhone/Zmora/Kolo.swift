import SwiftUI
import Combine

// Where the tools live: a wheel under the thumb, a column at the edge of the film, or the row at the bottom.
enum MenuKind:String,CaseIterable {
    case wheel,lens,side,plain
    var title:String {switch self {case .wheel,.lens:"Koło";case .side:tr("Z boku",en:"Side");case .plain:"Normalne"}}
    var round:Bool {self == .wheel || self == .lens}
    static let shown:[MenuKind] = [.lens,.side,.plain]
    // Before there was a wheel, the choice was only yes or no.
    static func settle() {
        let d = UserDefaults.standard
        if d.string(forKey:"menuKind")==nil,d.object(forKey:"menuThumb") != nil {d.set((d.bool(forKey:"menuThumb") ? MenuKind.side:.plain).rawValue,forKey:"menuKind")}
        // There is one wheel now.
        if d.string(forKey:"menuKind")==MenuKind.wheel.rawValue {d.set(MenuKind.lens.rawValue,forKey:"menuKind")}
    }
}
// Two ways to use the wheel: everything set on it, and led from the corner of the screen.
enum WheelWay {
    static var full:Bool {let d = UserDefaults.standard;return d.bool(forKey:"wheelFull") && MenuKind(rawValue:d.string(forKey:"menuKind") ?? "")?.round==true}
}
enum WheelSize:String,CaseIterable {
    case small,middle,large
    var title:String {switch self {case .small:"Małe";case .middle:tr("Średnie",en:"Medium");case .large:"Duże"}}
    var radii:(Double,Double,Double) {switch self {case .small:(31,90,38);case .middle:(34,100,43);case .large:(40,118,50)}}
}
// What the middle of the wheel does for a chosen shot: its upper part plays, and two taps go to the next shot.
struct WheelHeart {let playing:Bool,toggle:()->Void,next:()->Void}
// One field of the wheel.
struct Petal {
    enum Tint {case plain,sound,words}
    let name:String,icon:String
    var tint = Tint.plain,off:String?,changed = false,on = false,ai = false,stay = false,deep = false       // deep: a longer touch goes there
    var image:UIImage?,bare = false /* no name on it */,face:String?,value:String? /* what is set now */,sub:[Petal] = [],live:(()->Void)?
    var act:()->Void = {}
    // The name is also a key: signs, tools and what was open are found by it. So only what is drawn changes with the language.
    var shown:String {trName(ai ? "Asystent":name)}
    var spoken:String {trName(ai ? "Asystent AI":name)}
}
// The finger and what is open. One touch can lead through all the wheels, so it is kept here and not in the views, which come and go.
@MainActor final class WheelHand:ObservableObject {
    enum Touch {case down(CGPoint),move(CGPoint),rest,up,lost,still,tap}      // of the corner. still: the thumb is up, tap: does what is pointed at. The views hear it a moment later, so they cannot ask the hand
    static let pause = 160              // milliseconds. Shorter on a field, from the corner, means only passing it
    static let rest = 0.5               // so long on a field means: go there
    @Published var open = false
    @Published var at:CGPoint?          // where the thumb asked for it
    @Published var sub:Int?
    @Published var hot:Int?
    @Published var hotSub:Int?
    @Published var dot:CGPoint?         // what is pointed at, when it is not under the finger
    @Published private(set) var before:Bool?    // a long hold shows the film without the changes, then with them, in turns
    private var turns:Task<Void,Never>?
    @Published var pill:Pill?           // what has just been done
    @Published fileprivate var seat:Seat? {didSet {moved(oldValue)}}
    @Published private(set) var charge = 0      // counts the longer touches, 0 when there is none
    let touches = PassthroughSubject<Touch,Never>()
    var want:String?                    // the setting to begin with
    var live = false                    // playing was started from the wheel, so it stays open
    var twice = false                   // two quick taps in the middle mean something
    var own = false                     // the wheel itself has changed what is chosen
    var room = CGSize.zero
    private(set) var down = false
    private(set) var flick = false      // began on the film: here only the direction counts
    @Published private(set) var remote = false  // led from the corner, so nothing is covered
    private(set) var led = false        // the same, but it stays when the thumb is up. For the views, which hear of a touch a moment later
    var held = false                    // the open second ring was chosen with a tap, so going over other fields does not change it
    @Published private(set) var lean = CGSize.zero  // where the thumb is from the middle of the corner
    @Published var news = false
    var band:ClosedRange<Double>?        // how far from the middle the dot goes while it turns a scale
    private var last = CGPoint.zero
    var inside:Bool {if let r = rel,let s = seat?.s {hypot(r.x,r.y)<s.i-8} else {false}}      // over the words in the middle
    private(set) var rel:CGPoint?       // what the corner points at, from the middle of the wheel
    private var tapped = Date.distantPast
    private var went = false,opened = false
    private var finger = CGPoint.zero,start = CGPoint.zero,shift = CGSize.zero,anchor:CGPoint?,lead = false,fresh = false
    fileprivate var owner:UUID?         // the wheel that answers, while another one still fades
    private var key:String?,spot = CGPoint.zero,count = 0,resting:Task<Void,Never>?
    private var from:CGPoint?,dead = false,wait:Task<Void,Never>?
    func say(_ name:String,_ icon:String,_ p:CGPoint) {
        let new = Pill(name:name,icon:icon,at:p);withAnimation(.easeOut(duration:0.15)) {pill = new}
        Task {try? await Task.sleep(for:.seconds(1.1));if pill==new {withAnimation(.easeOut(duration:0.2)) {pill = nil}}}
    }
    func show(_ p:CGPoint?) {forget();live = false;held = false;pill = nil;hot = nil;hotSub = nil;sub = nil;at = p;open = true}
    func shut() {forget();live = false;held = false;open = false;hot = nil;hotSub = nil;sub = nil}
    // The film.
    func touch(_ d:DragGesture.Value,can:Bool,go:@escaping ()->Void) {
        if from==nil {
            from = d.startLocation;dead = false;down = false;wait?.cancel()
            guard can,!open else {return}
            wait = Task {
                try? await Task.sleep(for:.milliseconds(230))
                guard !Task.isCancelled,let p = from,!dead else {return}
                go();show(p);finger = p;self.start = p;anchor = p;shift = .zero;flick = true;lead = true;fresh = true;led = false;down = true
            }
        }
        if down {move(d.location);return}
        if hypot(d.translation.width,d.translation.height)>9 {dead = true;wait?.cancel()}
    }
    // True when it was only a touch.
    func lift()->Bool {
        wait?.cancel();from = nil
        if down {up();return false}
        return !dead
    }
    // The corner works as a trackpad: the dot waits where it was left, and goes on from there. A new wheel begins in the middle.
    func grip(_ p:CGPoint,tool:Bool) {
        wait?.cancel();from = nil;opened = !open && !tool
        if opened {show(CGPoint(x:room.width/2,y:room.height/2))}
        finger = p;start = p;anchor = p;shift = .zero;lean = .zero;flick = true;lead = false;fresh = false;went = false;remote = true;led = true;down = true;put(rel ?? .zero)
        if !opened {look(after:1)}
    }
    // Goes on until the finger moves or goes up. After it the touch does nothing more.
    func look(after:Double = 0) {
        turns?.cancel()
        turns = Task {
            if after>0 {try? await Task.sleep(for:.seconds(after))}
            guard !Task.isCancelled,down else {return}
            went = true;anchor = finger;Feel.bump();var b = true
            while !Task.isCancelled {before = b;try? await Task.sleep(for:.seconds(2));b.toggle()}
        }
    }
    private func seen() {turns?.cancel();turns = nil;if before != nil {before = nil}}
    // Going around only shows. A touch without going anywhere does what is pointed at.
    func release() {
        let tap = remote && !went && !opened && (twice && inside || Date.now.timeIntervalSince(tapped)>0.3);up();remote = false;withAnimation(Glass.spring) {lean = .zero}
        if tap {tapped = .now;Feel.bump();touches.send(.tap)}
    }
    func forget() {rel = nil;dot = nil;band = nil}
    // Points at a place counted from the middle of the wheel.
    func put(_ p:CGPoint) {rel = p;if let s = seat?.s {dot = CGPoint(x:s.x+p.x,y:s.y+p.y)}}
    // The wheel itself.
    func press(_ p:CGPoint) {led = false;finger = p;anchor = nil;shift = .zero;flick = false;lead = true;fresh = false;forget();down = true;touches.send(.down(p))}
    func move(_ p:CGPoint) {
        guard down else {return}
        if remote {
            finger = p;lean = CGSize(width:p.x-start.x,height:p.y-start.y)
            if let a = anchor {if hypot(p.x-a.x,p.y-a.y)<12 {return};seen();anchor = nil;went = true;last = p;return}
            guard let s = seat?.s else {return}
            // The whole way from the middle to the edge of the wheel is short for the thumb, whatever the size.
            let k = s.z/80;var x = (rel?.x ?? 0)+(p.x-last.x)*k,y = (rel?.y ?? 0)+(p.y-last.y)*k;last = p
            let d = hypot(x,y),most = band?.upperBound ?? s.z-6,least = band?.lowerBound ?? 0,f = d<0.001 ? 1:min(most,max(least,d))/d;x *= f;y *= f
            put(CGPoint(x:x,y:y));touches.send(.move(CGPoint(x:s.x+x,y:s.y+y)));return
        }
        let dx = p.x-finger.x,dy = p.y-finger.y,way = hypot(dx,dy);guard way>0 else {return}
        // What is pointed at comes under the finger on the way, at the latest at the edge of the screen. So every field can be reached.
        func nearer(_ v:Double,_ d:Double,_ was:Double,_ now:Double,_ most:Double)->Double {
            if v<0,d>0 {return v*max(0,min(1,(most-8-now)/max(1,most-8-was)))}
            if v>0,d<0 {return v*max(0,min(1,(now-8)/max(1,was-8)))}
            return v
        }
        shift.width = nearer(shift.width,dx,finger.x,p.x,room.width);shift.height = nearer(shift.height,dy,finger.y,p.y,room.height)
        let far = hypot(shift.width,shift.height),k = far>0 ? max(0,far-way*0.25)/far:0;shift.width *= k;shift.height *= k
        finger = p
        if let a = anchor {if hypot(p.x-a.x,p.y-a.y)<(flick ? 6:12) {return};seen();anchor = nil;lead = true}
        if flick,let s = seat?.s {let a = aim(p,s),q = CGPoint(x:s.x+a.x,y:s.y+a.y);dot = hypot(q.x-p.x,q.y-p.y)>10 ? q:nil;touches.send(.move(q));return}
        let q = CGPoint(x:p.x+shift.width,y:p.y+shift.height);dot = far*k>10 ? q:nil
        touches.send(.move(q))
    }
    // From the film the way of the finger goes from the middle, always in the same direction. Where there is little room to the edge of the screen, it counts for more.
    private func aim(_ p:CGPoint,_ s:WheelSpot)->CGPoint {
        let dx = p.x-start.x,dy = p.y-start.y,d = hypot(dx,dy);guard d>0.5 else {return .zero}
        func free(_ v:Double,_ from:Double,_ most:Double)->Double {abs(v)<0.001 ? .infinity:(v>0 ? most-from:from)/abs(v)*d}
        let place = max(24,min(free(dx,start.x,room.width),free(dy,start.y,room.height+150))-8),end = s.z-6,mid = (s.i+s.r)/2
        let knee = min(mid,place*0.55),f = place>=end ? min(end,d):d<knee ? d/knee*mid:min(end,mid+(d-knee)/(place-knee)*(end-mid))
        return CGPoint(x:dx/d*f,y:dy/d*f)
    }
    func up() {
        guard down else {return}
        seen();let still = anchor != nil;down = false;if !remote {dot = nil};anchor = nil;stay(nil)
        if !still {touches.send(remote ? .still:.up)}
        flick = false
    }
    func lost() {seen();wait?.cancel();from = nil;guard down else {return};stay(nil);down = false;if !remote {dot = nil};anchor = nil;flick = false;remote = false;lean = .zero;touches.send(.lost)}
    // Goes on to the next wheel. A finger that only stays there chooses nothing in it.
    func pass() {
        stay(nil);anchor = finger;shift = .zero;dot = nil;flick = false;lead = false}
    // The finger is on something that a longer touch can use. Going around on it begins anew.
    func stay(_ name:String?,_ p:CGPoint = .zero,time:Double = rest,slack:Double = 14,show:Bool = false) {
        let k = led ? nil:name       // led from the corner nothing happens by waiting
        if k==key,k==nil || hypot(p.x-spot.x,p.y-spot.y)<slack {return}
        resting?.cancel();key = k;spot = p
        if show {count += 1};if charge != (show ? count:0) {charge = show ? count:0}
        guard k != nil else {return}
        resting = Task {
            try? await Task.sleep(for:.seconds(time))
            guard !Task.isCancelled,down else {return}
            charge = 0;touches.send(.rest)
        }
    }
    // The wheel has moved, and what is pointed at moves with it.
    private func moved(_ was:Seat?) {
        if let a = rel {dot = seat.map{CGPoint(x:$0.s.x+a.x,y:$0.s.y+a.y)}}
        guard down,lead,let n = seat?.s else {return}
        let o = fresh ? finger:was.map{CGPoint(x:$0.s.x,y:$0.s.y)} ?? CGPoint(x:n.x,y:n.y);fresh = false
        shift.width += n.x-o.x;shift.height += n.y-o.y
    }
}
fileprivate struct Seat:Equatable {let s:WheelSpot,fan:Fan?}

// MARK: measures
struct WheelSpot:Equatable {
    var x,y,i,r,g,z,k:Double
    var pad = 3.0       // room for the marks around
    // The wheel opens right under the thumb. Only the edge of the film moves it away.
    init(_ size:WheelSize,_ room:CGSize,_ at:CGPoint?,_ left:Bool,clear:ClosedRange<Double>? = nil,pad:Double = 3) {
        let (a,b,c) = size.radii,all = b+6+c+pad-3;self.pad = pad
        k = max(0.4,min(1,(room.width-6)/2/all,(room.height-4)/2/all))
        i = a*k;g = (b+6)*k
        let far = (b+6+c)*k,near = b*k;z = far;r = near
        func fit(_ v:Double,_ lo:Double,_ hi:Double)->Double {lo>hi ? (lo+hi)/2:min(hi,max(lo,v))}
        x = fit(at.map{Double($0.x)} ?? (left ? 0:room.width),near+pad,room.width-near-pad)
        y = fit(at.map{Double($0.y)} ?? room.height,near+pad-1,room.height-near-pad+1)
        // What is being set has to be seen. When there is no place over it, the wheel may go down a little over the timeline.
        if let c = clear {y = c.lowerBound>=2*far+8 ? min(y,c.lowerBound-far-6):min(room.height+130-far,max(y,c.upperBound+far+6))}
    }
}
private let up = -Double.pi/2,whole = Double.pi*2,low = up-Double.pi*5/6,span = Double.pi*5/3
private func turn(_ a:Double,_ b:Double)->Double {var d = (a-b).truncatingRemainder(dividingBy:whole);if d>Double.pi {d -= whole};if d < -Double.pi {d += whole};return d}
fileprivate struct Fan:Equatable {
    var step:Double,at:[Double]
    init?(_ mid:Double,_ n:Int,_ s:WheelSpot,_ left:Bool) {
        guard n>0 else {return nil}
        let w = min(whole/Double(n),max(0.36,58*s.k/((s.g+s.z)/2)));step = w
        at = (0..<n).map{mid+(left ? -1:1)*(Double($0)-Double(n-1)/2)*w}
    }
}
private extension WheelSpot {
    // The second ring needs more room. The wheel moves only as much as its fields ask for.
    func making(_ fan:Fan?,_ room:CGSize,up:Bool = true)->WheelSpot {
        guard let fan else {return self}
        var n = self,xs = [-r,r],ys = [-r,r]
        for a in fan.at {for t in [-0.5,-0.25,0,0.25,0.5] {let q = a+t*fan.step;xs.append(z*cos(q));ys.append(z*sin(q))}}
        func fit(_ v:Double,_ all:[Double],_ most:Double,_ m:Double)->Double {let lo = m-all.min()!,hi = most-m-all.max()!;return lo>hi ? (lo+hi)/2:min(hi,max(lo,v))}
        n.x = fit(x,xs,room.width,pad);if up {n.y = fit(y,ys,room.height,pad-1)}
        return n
    }
}
private func way(_ i:Int,_ n:Int,_ left:Bool)->Double {up+(left ? -1:1)*Double(i)*whole/Double(n)}
private func wide(_ n:Int)->Double {min(whole/Double(max(1,n)),whole/3)}
private enum Hit:Equatable {
    case middle,main(Int),ring(Int),dial(Double),none,out
    // The point counts from the middle of the wheel. While the thumb holds the film, only the direction matters outside.
    static func at(_ p:CGPoint,_ s:WheelSpot,_ n:Int,_ fan:Fan?,_ left:Bool,dial:Bool = false,far:Bool = false,led:Bool = false,lens:Lens? = nil)->Hit {
        let d = hypot(p.x,p.y),a = atan2(p.y,p.x)
        if d<(far && !led ? min(20,s.i):s.i) {return .middle}
        if let fan,d>s.r+3*s.k,d<s.z+6 || far,let j = fan.at.indices.min(by:{abs(turn(a,fan.at[$0]))<abs(turn(a,fan.at[$1]))}),abs(turn(a,fan.at[j]))<fan.step/2+(far ? 0.12:0.01) {return .ring(j)}
        guard d<s.r+4 || far else {return .out}
        if dial {return .dial(a)}
        let q = lens?.rest(a) ?? a
        guard n>0,let j = (0..<n).min(by:{abs(turn(q,way($0,n,left)))<abs(turn(q,way($1,n,left)))}),abs(turn(q,way(j,n,left)))<=wide(n)/2+0.01 else {return .none}
        return .main(j)
    }
}

// MARK: shapes
private struct Wedge:Shape {
    var r0,r1,a,w:Double
    var gap = 1.6
    func path(in r:CGRect)->Path {
        let c = CGPoint(x:r.midX,y:r.midY);var p = Path()
        func e(_ q:Double,_ s:Double)->Angle {.radians(a+s*(w/2-gap/q))}
        p.addArc(center:c,radius:r1,startAngle:e(r1,-1),endAngle:e(r1,1),clockwise:false)
        p.addArc(center:c,radius:r0,startAngle:e(r0,1),endAngle:e(r0,-1),clockwise:true)
        p.closeSubpath();return p
    }
}
private struct Wedges:Shape {
    let all:[Wedge]
    func path(in r:CGRect)->Path {var p = Path();for w in all {p.addPath(w.path(in:r))};return p}
}
private struct Rim:Shape {
    let r,a,w:Double
    func path(in q:CGRect)->Path {var p = Path();p.addArc(center:CGPoint(x:q.midX,y:q.midY),radius:r-1.5,startAngle:.radians(a-w/2+4/r),endAngle:.radians(a+w/2-4/r),clockwise:false);return p}
}
// Everything that takes a touch. The rest belongs to the film.
private struct Touchable:Shape {
    let seat:Seat?
    func path(in q:CGRect)->Path {
        guard let s = seat?.s else {return Path()}
        let box = CGRect(x:s.x-s.z,y:s.y-s.z,width:2*s.z,height:2*s.z)
        var p = Path(ellipseIn:CGRect(x:s.x-s.r-4,y:s.y-s.r-4,width:2*s.r+8,height:2*s.r+8))
        if let fan = seat?.fan {for a in fan.at {p.addPath(Wedge(r0:s.r,r1:s.z,a:a,w:fan.step,gap:0).path(in:box))}}
        return p
    }
}
// The wheel that is seen says where it is, and gets what the finger does.
private struct Seated:ViewModifier {
    private final class Last {var seat:Seat?}
    let wheel:WheelHand,seat:Seat,act:(WheelHand.Touch)->Void
    @State private var id = UUID()
    @State private var last = Last()
    func body(content c:Self.Content)->some View {
        last.seat = seat
        return c.onAppear {wheel.owner = id;wheel.seat = seat}.onChange(of:seat) {_,n in tell(n)}
            .onDisappear {if wheel.owner==id {wheel.owner = nil;wheel.seat = nil}}
            .onReceive(wheel.touches) {if wheel.owner==id {act($0)}}
    }
    // When the wheel moves twice in one frame, onChange misses the second one, and touches would go past the fields. So it looks once more a moment later.
    private func tell(_ n:Seat) {
        guard wheel.owner==id else {return};wheel.seat = n
        Task {try? await Task.sleep(for:.milliseconds(30));if wheel.owner==id,let s = last.seat,s != wheel.seat {wheel.seat = s}}
    }
}
// Lies over the wheels and stays while they change, so the finger need not be lifted.
struct WheelPad:View {
    @ObservedObject var wheel:WheelHand
    let on:Bool,room:CGSize
    @State private var began = false
    @GestureState private var down = false
    var body:some View {
        Color.clear.contentShape(Touchable(seat:on ? wheel.seat:nil))
            .gesture(DragGesture(minimumDistance:0).updating($down) {_,x,_ in x = true}.onChanged {d in
                if began {wheel.move(d.location)} else {began = true;wheel.press(d.location)}
            }.onEnded {d in began = false;wheel.move(d.location);wheel.up()})
            .onChange(of:down) {_,on in if !on {Task {try? await Task.sleep(for:.milliseconds(80));if began,!down {began = false;wheel.lost()}}}}
            .onChange(of:room,initial:true) {wheel.room = room}
            .overlay(alignment:.topLeading) {if wheel.before==nil,let p = wheel.dot {Circle().fill(.white).frame(width:wheel.remote ? 16:12,height:wheel.remote ? 16:12).overlay(Circle().stroke(.black.opacity(0.6),lineWidth:2)).opacity(wheel.inside ? 0.35:1).position(p).allowsHitTesting(false)}}
            .overlay {if let p = wheel.pill {PillView(p:p,room:room).id(p.id).transition(.opacity)}}
            .accessibilityHidden(true)
    }
}

// MARK: letters
// The same letters as the time over the timeline. A title shows its own font.
private func letters(_ face:String?,_ size:Double)->Font {face.map{.custom($0,fixedSize:size)} ?? .system(size:size,weight:.semibold).monospacedDigit()}
// Looks for the biggest letters, and a place where the sign and all the words lie inside the field.
@MainActor enum PetalText {
    struct Place {var x,y,sign,size:Double,lines:[String]}
    private static var kept:[String:Place] = [:],widths:[String:Double] = [:]
    // Long words are divided, when the letters would be too small.
    private static let parts = ["Stabilization":"Stabili-zation","Temperature":"Tempe-rature","Transparency":"Transpa-rency","Kaleidoscope":"Kaleido-scope","Transition":"Transi-tion","Saturation":"Satu-ration","Background":"Back-ground","Highlights":"High-lights","Sensitivity":"Sensi-tivity","Thickness":"Thick-ness","Subtitles":"Sub-titles","Stabilizacja":"Stabili-zacja","Temperatura":"Tempe-ratura","Ekspozycja":"Ekspo-zycja","Porównanie":"Porów-nanie","Nasycenie":"Nasy-cenie","Przezroczystość":"Przezro-czystość","Przenikanie":"Przeni-kanie","Kalejdoskop":"Kalejdo-skop","Powiększenie":"Powięk-szenie","Dopasowanie":"Dopaso-wanie","Stroboskop":"Strobo-skop","Błyskawica":"Błyska-wica","Narastanie":"Naras-tanie","Śledzenie":"Śledze-nie","Biblioteka":"Biblio-teka","Wysuwanie":"Wysu-wanie","Instrukcja":"Instruk-cja","Przepalenie światłem":"Przepa-lenie światłem"]
    private static func width(_ t:String,_ face:String)->Double {
        if let w = widths[face+t] {return w}
        let w = (t as NSString).size(withAttributes:[.font:UIFont(name:face,size:20) ?? .monospacedDigitSystemFont(ofSize:20,weight:.semibold)]).width/20
        widths[face+t] = w;return w
    }
    private static func ways(_ n:String)->[[String]] {
        let s = n.split(separator:" ").map(String.init);var out = [[n]]
        func join(_ a:Int,_ b:Int)->String {s[a..<b].joined(separator:" ")}
        for i in 1..<max(2,s.count) where s.count>1 {out.append([join(0,i),join(i,s.count)])}
        if s.count>2 {for i in 1..<s.count-1 {for j in i+1..<s.count {out.append([join(0,i),join(i,j),join(j,s.count)])}}}
        if let p = parts[n] {let b = p.split(separator:"-").map(String.init);out.append([b[0]+"-",b[1]])}
        return out
    }
    static func place(_ n:String,_ r0:Double,_ r1:Double,_ a:Double,_ w:Double,_ most:Double,_ sign:Double,_ face:String?)->Place {
        let f = face ?? "",key = "\(n)|\(Int(r0*10))|\(Int(r1*10))|\(Int(a*1000))|\(Int(w*1000))|\(sign>0)|\(f)"
        if let k = kept[key] {return k}
        let rm = (r0+r1)/2+(r1-r0)*0.02,px = rm*cos(a),py = rm*sin(a),m = 2.5
        let p = a-w/2,q = a+w/2,n1 = (-sin(p),cos(p)),n2 = (sin(q),-cos(q))
        func inside(_ x0:Double,_ y0:Double,_ x1:Double,_ y1:Double)->Bool {
            let nx = min(x1,max(x0,0)),ny = min(y1,max(y0,0))
            if hypot(nx,ny)<r0+m {return false}
            for x in [x0,x1] {for y in [y0,y1] where hypot(x,y)>r1-m || x*n1.0+y*n1.1<m || x*n2.0+y*n2.1<m {return false}}
            return true
        }
        var best:Place?,score = 0.0
        for lines in ways(n) {
            let ws = lines.map{width($0,f)},cost = lines.count>1 && lines[0].hasSuffix("-") ? 1.6:lines.count>2 ? 0.8:0
            var size = most
            while size>=5,size-cost>score {
                let s = sign>0 ? min(sign,size*2):0,top = s>0 ? s+size*0.28:0,h = top+Double(lines.count)*size*1.08
                var near = Double.infinity,got:(Double,Double)?
                for dx in stride(from:-12.0,through:12,by:2) {
                    for dy in stride(from:-14.0,through:14,by:2) where dx*dx+dy*dy<near {
                        let x = px+dx,y0 = py+dy-h/2
                        if s>0,!inside(x-s*0.45,y0+s*0.06,x+s*0.45,y0+s*0.94) {continue}
                        if ws.indices.allSatisfy({i in let y = y0+top+Double(i)*size*1.08;return inside(x-ws[i]*size/2-1.2,y+size*0.06,x+ws[i]*size/2+1.2,y+size*1.04)}) {near = dx*dx+dy*dy;got = (x,y0)}
                    }
                }
                if let got {best = Place(x:got.0,y:got.1,sign:s,size:size,lines:lines);score = size-cost;break}
                size -= 0.5
            }
        }
        let out = best ?? Place(x:px,y:py-10,sign:sign>0 ? 14:0,size:6,lines:[n])
        if kept.count>600 {kept = [:]}
        kept[key] = out;return out
    }
}

// MARK: the wheel itself
private struct Field:View {
    let x:Petal,s:WheelSpot,r0:Double,r1:Double,a:Double,w:Double,hot:Bool,dim:Double,busy:Bool,news:Bool
    var charge = 0
    var layer = Layer.all       // glass lies between the ground and the signs
    enum Layer {case all,ground,signs}
    private var tint:(Color,Color,Color) {
        switch x.tint {
        case .plain:(Shade.ember,Shade.head,Color(red:0.94,green:0.64,blue:0.45))
        case .sound:(Color(red:0.16,green:0.42,blue:0.61),Color(red:0.75,green:0.89,blue:0.98),Color(red:0.66,green:0.85,blue:0.97))
        case .words:(Color(red:0.55,green:0.42,blue:0.10),Color(red:1,green:0.91,blue:0.68),Color(red:0.96,green:0.84,blue:0.53))
        }
    }
    var body:some View {
        let ring = r0>s.r,wedge = Wedge(r0:r0,r1:r1,a:a,w:w),name = x.shown
        let f = PetalText.place(name,r0,r1,a,w,(x.icon.isEmpty && !x.ai ? 15:ring ? 13:14)*s.k,x.icon.isEmpty && !x.ai ? 0:(ring ? 20:23)*s.k,x.face)
        ZStack {
            if layer != .signs {
            wedge.fill(hot ? tint.0.opacity(0.88):x.on ? Color(red:0.35,green:0.21,blue:0.14).opacity(0.85):Color(red:0.118,green:0.094,blue:0.082).opacity(dim*0.95))
            if let i = x.image {Image(uiImage:i).resizable().scaledToFill().frame(width:150*s.k,height:150*s.k).offset(x:(r0+r1)/2*cos(a),y:(r0+r1)/2*sin(a)).frame(width:2*s.z,height:2*s.z).clipShape(wedge).accessibilityHidden(true)}
            wedge.stroke(hot && x.image != nil ? Shade.copper:.white.opacity(0.2),lineWidth:hot && x.image != nil ? 3:1)
            }
            if layer != .ground {
            if hot || x.on {Rim(r:r1,a:a,w:w).stroke(hot ? tint.1:Shade.copper,style:StrokeStyle(lineWidth:2.5,lineCap:.round))}
            if hot,charge>0 {Charge(r:r1,a:a,w:w).id(charge)}
            ZStack {
                if x.ai {
                    ZStack {Circle().fill(LinearGradient(colors:[Shade.fire,Shade.ember],startPoint:.top,endPoint:.bottom));if busy {ProgressView().controlSize(.mini).tint(Shade.on)} else {Text(tr("AI")).font(.system(size:f.sign*0.52,weight:.bold)).foregroundStyle(Shade.on)}}
                        .frame(width:f.sign*1.12,height:f.sign*1.12).overlay(alignment:.topTrailing) {if news,!busy {Circle().fill(Shade.gold).frame(width:9,height:9)}}.offset(x:f.x,y:f.y+f.sign/2)
                } else if !x.icon.isEmpty {
                    Image(systemName:x.icon).font(.system(size:f.sign*0.76,weight:.medium)).foregroundStyle(hot ? .white:x.changed || x.tint != .plain ? tint.2:.white).offset(x:f.x,y:f.y+f.sign/2)
                }
                if !x.bare {ForEach(f.lines.indices,id:\.self) {i in
                    Text(f.lines[i]).font(letters(x.face,f.size)).foregroundStyle(.white).fixedSize().offset(x:f.x,y:f.y+(f.sign>0 ? f.sign+f.size*0.28:0)+(Double(i)+0.54)*f.size*1.08)
                }}
            }.shadow(color:.black.opacity(0.9),radius:1).shadow(color:.black.opacity(0.6),radius:2).opacity(x.off==nil ? 1:0.38)
            }
        }.frame(width:2*s.z,height:2*s.z).contentShape(.accessibility,wedge)
    }
}
// Fills while the finger rests, and then the wheel goes further.
private struct Charge:View {
    let r,a,w:Double
    @State private var full = false
    var body:some View {Rim(r:r-2,a:a,w:w).trim(from:0,to:full ? 1:0).stroke(.white,style:StrokeStyle(lineWidth:5,lineCap:.round)).onAppear {withAnimation(.linear(duration:WheelHand.rest-0.1).delay(0.1)) {full = true}}}
}
private struct Round:View,Animatable {
    var v:Double
    let k:Knob,s:WheelSpot,dim:Double
    var glass = false
    var animatableData:Double {get {v} set {v = newValue}}
    static func angle(_ v:Double,_ r:ClosedRange<Double>)->Double {low+(min(r.upperBound,max(r.lowerBound,v))-r.lowerBound)/(r.upperBound-r.lowerBound)*span}
    var body:some View {
        Canvas {x,size in
            guard case .dial(_,let range,let usual,_,_) = k.kind else {return}
            let c = CGPoint(x:size.width/2,y:size.height/2),a = Self.angle(v,range),u = Self.angle(usual,range)
            func at(_ r:Double,_ a:Double)->CGPoint {CGPoint(x:c.x+r*cos(a),y:c.y+r*sin(a))}
            func arc(_ r:Double,_ a:Double,_ b:Double)->Path {var p = Path();p.addArc(center:c,radius:r,startAngle:.radians(min(a,b)),endAngle:.radians(max(a,b)),clockwise:false);return p}
            func line(_ r0:Double,_ r1:Double,_ a:Double)->Path {var p = Path();p.move(to:at(r0,a));p.addLine(to:at(r1,a));return p}
            func box(_ r:Double)->CGRect {CGRect(x:c.x-r,y:c.y-r,width:2*r,height:2*r)}
            func thick(_ w:Double)->StrokeStyle {StrokeStyle(lineWidth:w,lineCap:.round)}
            var disc = Path(ellipseIn:box(s.r));disc.addEllipse(in:box(s.i+2))
            x.fill(disc,with:.color(Color(red:0.118,green:0.094,blue:0.082).opacity(dim*0.95)),style:FillStyle(eoFill:true))
            if glass {var g = x;g.translateBy(x:c.x,y:c.y);Glass.lay(g,disc.offsetBy(dx:-c.x,dy:-c.y),s.i+2,s.r,Glass.from)}
            x.stroke(Path(ellipseIn:box(s.r)),with:.color(.white.opacity(0.2)),lineWidth:1)
            for i in 0...40 {
                let big = i%5==0,l = line(s.r-(big ? 26:21)*s.k,s.r-14*s.k,low+Double(i)/40*span)
                x.stroke(l,with:.color(.black.opacity(0.55)),style:thick(4.5));x.stroke(l,with:.color(.white.opacity(big ? 0.95:0.55)),style:thick(big ? 2.4:1.6))
            }
            let w = s.i+22*s.k
            x.stroke(arc(w,low,low+span),with:.color(.black.opacity(0.35)),style:thick(12))
            if abs(a-u)>0.01 {x.stroke(arc(w,u,a),with:.linearGradient(Gradient(colors:[Shade.copper,Shade.ember]),startPoint:CGPoint(x:c.x,y:c.y-w),endPoint:CGPoint(x:c.x,y:c.y+w)),style:thick(9))}
            x.fill(Path(ellipseIn:CGRect(x:at(w,u).x-3,y:at(w,u).y-3,width:6,height:6)),with:.color(.white))
            let n = line(s.i+10*s.k,s.r-9*s.k,a)
            x.stroke(n,with:.color(.black.opacity(0.55)),style:thick(9));x.stroke(n,with:.color(Shade.gold),style:thick(5))
        }.frame(width:2*s.z,height:2*s.z)
        .overlay {if case .dial(_,_,let usual,_,_) = k.kind,abs(v-usual)>0.0001 {Image(systemName:"arrow.counterclockwise").font(.system(size:18*s.k,weight:.semibold)).foregroundStyle(.white).shadow(color:.black,radius:2).offset(y:(s.i+s.r)/2)}}
    }
}
private struct Disc:View {
    let s:WheelSpot,left:Bool,clear:Double
    var inner:[Petal] = [],outer:[Petal] = [],fan:Fan?
    var knob:Knob?,value = 0.0          // the round scale instead of the inner fields
    let title:String,text:String,strong:Bool,back:String
    var hot:Int?,hotSub:Int?,turning = false,busy = false,news = false,charge = 0
    var lens:Lens?,words = LensWords(),held = false,fixed = false,heart:WheelHeart?,lit = false,alone = false
    let tap:(Hit)->Void,nudge:(Double)->Void
    @AppStorage("wheelGlass") private var glassy = false
    @AppStorage("lensGlass") private var shiny = true
    var body:some View {
        if let lens {
            LensDisc(s:s,lens:lens,look:LensLook(glass:shiny,clear:clear),inner:inner,rests:inner.indices.map{way($0,inner.count,left)},width:wide(inner.count),outer:outer,ats:fan?.at ?? [],step:fan?.step ?? 0,scale:scale,fixed:fixed,heart:heart,lit:lit,alone:alone,words:words,back:back,hot:hot,hotSub:hotSub,held:held,turning:turning,busy:busy,news:news,charge:charge,
                tap:{ring,i in tap(ring ? .ring(i):.main(i))},middle:{tap(.middle)},nudge:nudge)
        } else {plain}
    }
    private var scale:(value:Double,range:ClosedRange<Double>,usual:Double)? {if let knob,case .dial(_,let r,let u,_,_) = knob.kind {(value,r,u)} else {nil}}
    // The usual wheel has one sheet of glass over all its fields, under the signs.
    private func sheet(_ all:[Wedge])->some View {
        let box = CGRect(x:0,y:0,width:2*s.z,height:2*s.z),a = hotSub.flatMap{j in fan.flatMap{j<$0.at.count ? $0.at[j]:nil}} ?? hot.flatMap{inner.isEmpty ? nil:way($0,inner.count,left)}
        return GlassSheet(parts:all.map{.init(path:$0.path(in:box),r0:$0.r0,r1:$0.r1)},side:2*s.z,heart:nil,light:Glass.light(a)).animation(Glass.spring,value:a)
    }
    @ViewBuilder private func fields(_ layer:Field.Layer)->some View {
        let n = inner.count,dim = (1-clear*0.92)*(turning ? 0.55:1)
        if knob==nil {
            ForEach(inner.indices,id:\.self) {i in
                let f = Field(x:inner[i],s:s,r0:s.i+3,r1:s.r,a:way(i,n,left),w:wide(n),hot:hot==i,dim:dim,busy:busy,news:news,charge:charge,layer:layer)
                if layer == .ground {f.accessibilityHidden(true)} else {f.modifier(Spoken(x:inner[i],n:.main(i),tap:tap))}
            }
        }
        if let fan {
            ForEach(outer.indices,id:\.self) {j in
                let f = Field(x:outer[j],s:s,r0:s.g,r1:s.z,a:fan.at[j],w:fan.step,hot:hotSub==j,dim:dim,busy:false,news:false,charge:charge,layer:layer)
                if layer == .ground {f.accessibilityHidden(true)} else {f.modifier(Spoken(x:outer[j],n:.ring(j),tap:tap))}
            }.opacity(turning ? 0:1)
        }
    }
    private var plain:some View {
        let dim = (1-clear*0.92)*(turning ? 0.55:1),n = inner.count
        let glass:[Wedge] = (knob==nil ? inner.indices.map{Wedge(r0:s.i+3,r1:s.r,a:way($0,n,left),w:wide(n))}:[])+(turning ? []:(fan?.at ?? []).map{Wedge(r0:s.g,r1:s.z,a:$0,w:fan!.step)})
        return ZStack {
            Group {
                Wedges(all:glass).fill(.ultraThinMaterial).opacity(alone ? 0:1)
                Circle().fill(.ultraThinMaterial).frame(width:2*(knob==nil ? s.i:s.r),height:2*(knob==nil ? s.i:s.r))
            }.environment(\.colorScheme,.dark).opacity(pow(1-clear,1.3)*(turning ? 0.4:1))
            if let k = knob {
                Round(v:value,k:k,s:s,dim:dim,glass:glassy).accessibilityElement().accessibilityLabel(trName(k.name)).accessibilityValue(text).accessibilityAdjustableAction {nudge($0 == .increment ? 1:-1)}
            }
            Group {if glassy {fields(.ground);sheet(glass);fields(.signs)} else {fields(.all)}}.opacity(alone ? 0:1).animation(.easeOut(duration:0.25),value:alone)
            Circle().fill(Color(white:0.045).opacity(0.25+dim*0.7)).overlay(Circle().stroke(.white.opacity(0.22),lineWidth:1)).frame(width:2*s.i-2,height:2*s.i-2)
            if glassy {GlassSheet(parts:[],side:2*s.i+4,heart:s.i-1,light:Glass.from)}
            VStack(spacing:1) {
                if let heart {Image(systemName:heart.playing ? "pause.fill":"play.fill").font(.system(size:14*s.k)).foregroundStyle(lit ? Shade.gold:.white).padding(.bottom,4)}
                if !text.isEmpty {Text(title).font(letters(nil,10.5*s.k)).foregroundStyle(Shade.ink).lineLimit(1).minimumScaleFactor(0.6).frame(width:s.i*1.35)}
                Text(text.isEmpty ? title:text).font(letters(nil,(knob==nil ? 13.5:20)*s.k)).foregroundStyle(strong ? Shade.gold:.white).lineLimit(knob==nil ? 2:1).minimumScaleFactor(0.5).multilineTextAlignment(.center).frame(width:s.i*1.72)
                Image(systemName:back).font(.system(size:11*s.k,weight:.bold)).foregroundStyle(.white).padding(.top,3)
            }.shadow(color:.black,radius:1.5).frame(width:2*s.i,height:2*s.i).accessibilityElement().accessibilityLabel(back=="xmark" ? tr("Zamknij menu"):tr("Wróć do narzędzi")).accessibilityAddTraits(.isButton).accessibilityAction {tap(.middle)}
        }.frame(width:2*s.z,height:2*s.z).allowsHitTesting(false)
    }
}
private struct Spoken:ViewModifier {
    let x:Petal,n:Hit,tap:(Hit)->Void
    func body(content c:Self.Content)->some View {c.accessibilityElement().accessibilityLabel(x.spoken).accessibilityAddTraits(x.on ? [.isButton,.isSelected]:.isButton).accessibilityAction {tap(n)}}
}

// MARK: tools to choose
struct WheelList:View {
    @ObservedObject var wheel:WheelHand
    let title:String,slices:[Petal],room:CGSize,size:WheelSize,left:Bool,clear:Double,busy:Bool,news:Bool,say:(String)->Void
    var heart:WheelHeart?
    let close:()->Void
    @State private var middle = false
    @State private var top = false              // the finger is on the upper part of the middle
    @State private var born = Date.distantPast
    private static let pair = 320       // milliseconds for the second tap
    @State private var leaving:Task<Void,Never>?
    @State private var lens = Lens()
    @State private var making:Task<Void,Never>?
    @State private var soon:Task<Void,Never>?
    @AppStorage("menuKind") private var kind = MenuKind.side
    private var bent:Bool {kind == .lens}
    private func spot()->WheelSpot {WheelSpot(size,room,wheel.at,left,pad:bent ? 12:3)}
    // What the middle says.
    private var words:LensWords {
        func many(_ n:Int)->String {n==1 && Language.now == .english ? "1 tool":"\(n) "+(n>1 && n<5 ? tr("narzędzia"):tr("narzędzi"))}
        if let j = wheel.hotSub,let i = wheel.sub,i<slices.count,j<slices[i].sub.count {let x = slices[i].sub[j];return LensWords(big:x.shown,small:x.value ?? slices[i].shown)}
        guard let i = wheel.hot ?? wheel.sub,i<slices.count else {return LensWords(big:title)}
        let x = slices[i];return x.ai ? LensWords(big:"AI"):LensWords(big:x.shown,small:x.value ?? (x.sub.isEmpty ? title:many(x.sub.count)))
    }
    var body:some View {
        let s = spot(),n = slices.count,sub = wheel.sub.flatMap{$0<n ? slices[$0].sub:nil} ?? []
        let fan = wheel.sub.flatMap{Fan(way($0,n,left)+(bent ? lens.off:0),sub.count,s,left)}
        let seen = wheel.hotSub.flatMap{$0<sub.count ? sub[$0]:nil} ?? (wheel.hot ?? wheel.sub).flatMap{$0<n ? slices[$0]:nil}
        ZStack(alignment:.topLeading) {
            Disc(s:s,left:left,clear:clear,inner:slices,outer:sub,fan:fan,title:title,text:seen.map{$0.spoken} ?? "",strong:false,back:"xmark",hot:wheel.hot ?? (wheel.hotSub==nil ? wheel.sub:nil),hotSub:wheel.hotSub,busy:busy,news:news,charge:wheel.charge,lens:bent ? lens:nil,words:words,held:wheel.down,heart:alone || wheel.hot==nil && wheel.hotSub==nil ? heart:nil,lit:wheel.led ? wheel.inside && high(wheel.rel ?? .zero,s):wheel.down && middle && top,alone:alone,tap:{pick($0);if bent {park()}},nudge:{_ in})
                .opacity(heart?.playing==true && !wheel.down ? 0.3:1)
                .position(x:s.x,y:s.y)
        }.frame(width:room.width,height:room.height,alignment:.topLeading)
        .onChange(of:[wheel.hot ?? -1,wheel.hotSub ?? -1]) {_,n in if n != [-1,-1],wheel.down {Feel.tick()}}
        .onChange(of:wheel.sub) {settle()}
        // The dot stays in the middle as long as there is nothing else.
        .onChange(of:alone) {_,on in wheel.band = on ? 0...(s.i-9):nil;if on {soon?.cancel();wheel.hot = nil;wheel.hotSub = nil;if let r = wheel.rel,hypot(r.x,r.y)>s.i-9 {wheel.put(.zero)}}}
        .onChange(of:heart != nil,initial:true) {_,x in wheel.twice = x}.onAppear {born = .now}
        .modifier(Seated(wheel:wheel,seat:Seat(s:s,fan:fan)) {touch($0,s,fan)})
    }
    private var alone:Bool {heart?.playing==true}
    private func high(_ p:CGPoint,_ s:WheelSpot)->Bool {heart != nil && p.y < -s.i*0.22}
    // A tap in the middle. One closes the wheel, but it waits a moment for the second one.
    private func core(_ top:Bool,_ leave:@escaping ()->Void) {
        guard let heart else {leave();return}
        if top {leaving?.cancel();leaving = nil;Feel.bump();wheel.live = true;heart.toggle();return}
        if let l = leaving {
            l.cancel();leaving = nil;Feel.bump();mine();wheel.held = false;withAnimation(.easeOut(duration:0.15)) {wheel.sub = nil};heart.next();return
        }
        // The second of two taps that brought the wheel here.
        guard Date.now.timeIntervalSince(born)>0.35 else {return}
        leaving = Task {try? await Task.sleep(for:.milliseconds(Self.pair));if !Task.isCancelled {leaving = nil;leave()}}
    }
    // The wheel chooses another shot itself, and that should not close it.
    private func mine() {wheel.own = true;Task {try? await Task.sleep(for:.milliseconds(60));wheel.own = false}}
    private var aimed:Petal? {
        if let j = wheel.hotSub,let i = wheel.sub,i<slices.count,j<slices[i].sub.count {return slices[i].sub[j]}
        return wheel.hot.flatMap{$0<slices.count ? slices[$0]:nil}
    }
    private func touch(_ x:WheelHand.Touch,_ s:WheelSpot,_ fan:Fan?) {
        switch x {
        case .down(let p),.move(let p):
            let q = CGPoint(x:p.x-s.x,y:p.y-s.y),h = Hit.at(q,s,slices.count,fan,left,far:wheel.flick || wheel.led,led:wheel.led,lens:bent ? lens:nil)
            // The fields are hidden while the film plays, so they do nothing.
            if alone,h != .middle {middle = false;wheel.stay(nil);return}
            if bent {
                switch h {
                case .main:if case .down = x {lens.grab(atan2(q.y,q.x))} else {lens.lead(atan2(q.y,q.x))}
                case .ring:break
                default:lens.loosen(wheel.sub != nil && !wheel.flick && !wheel.led)
                }
            }
            top = high(q,s);point(h,keep:!wheel.flick && !wheel.led)
            if let x = aimed,x.off==nil,x.deep || !x.sub.isEmpty {wheel.stay("\(wheel.hot ?? -1) \(wheel.hotSub ?? -1)",p,show:x.deep)} else if h == .middle,!wheel.flick {wheel.stay("middle",p,time:1)} else {wheel.stay(nil)}
        case .rest:
            guard let x = aimed else {if middle {wheel.look()};return}
            if x.deep {run(x);wheel.pass()} else {settle(always:true)}
        case .still:settle()
        case .up:
            if let j = wheel.hotSub {pick(.ring(j))} else if let i = wheel.hot {pick(.main(i))}
            else if wheel.flick {withAnimation(.easeOut(duration:0.15)) {wheel.shut()}} else if middle {core(top) {pick(.middle)}} else if alone {core(true) {}}
            if bent {park()};settle()
        case .tap:
            let was = (wheel.hot,wheel.hotSub),x = aimed
            if x==nil {
                // The wheel has changed under the dot: first it is shown what lies there.
                if let r = wheel.rel,hypot(r.x,r.y)>=s.i {point(Hit.at(r,s,slices.count,fan,left,far:true,led:true,lens:bent ? lens:nil),keep:false)} else {core(high(wheel.rel ?? .zero,s)) {withAnimation(.easeOut(duration:0.15)) {wheel.shut()}}}
                return
            }
            guard let x else {return}
            // This ring stays now, whatever the thumb goes over on the way to it.
            if !x.sub.isEmpty {soon?.cancel();wheel.held = true;if wheel.sub != wheel.hot {withAnimation(.easeOut(duration:0.15)) {wheel.sub = wheel.hot}};settle(always:true);return}
            soon?.cancel()
            run(x);if x.stay || x.off != nil {wheel.hot = was.0;wheel.hotSub = was.1}
        case .lost:wheel.hot = nil;wheel.hotSub = nil;if bent {park()};settle()
        }
    }
    private func park() {wheel.hot = nil;wheel.hotSub = nil;lens.park(wheel.sub.map{way($0,slices.count,left)})}
    // Makes room for the second ring, and stays there. Not under a finger that only passes.
    private func settle(always:Bool = false) {
        guard wheel.open,always || !wheel.down || wheel.flick,let i = wheel.sub,i<slices.count else {return}
        let s = spot(),n = s.making(Fan(way(i,slices.count,left)+(bent ? lens.off:0),slices[i].sub.count,s,left),room)
        if n != s {withAnimation(.easeOut(duration:0.15)) {wheel.at = CGPoint(x:n.x,y:n.y)}}
    }
    private func point(_ h:Hit,keep:Bool) {
        middle = h == .middle
        var hot:Int?,ring:Int?,sub = wheel.sub
        switch h {
        case .main(let i):hot = i;sub = slices[i].sub.isEmpty ? nil:i
        case .ring(let j):ring = j
        case .middle:if !keep {sub = nil}
        default:break
        }
        if wheel.led {
            // From the corner a ring changes only where the thumb stops for a moment. A chosen one waits for a tap.
            if wheel.hot != hot || wheel.hotSub != ring {
                soon?.cancel()
                if !wheel.held,hot != nil,wheel.sub != sub {soon = Task {try? await Task.sleep(for:.milliseconds(WheelHand.pause));if !Task.isCancelled,wheel.open,wheel.hot==hot {self.ring(sub)}}}
            }
        } else if wheel.sub != sub {self.ring(sub)}
        if wheel.hot != hot {wheel.hot = hot}
        if wheel.hotSub != ring {wheel.hotSub = ring}
    }
    private func ring(_ sub:Int?) {
        withAnimation(.easeOut(duration:0.15)) {wheel.sub = sub}
        // The lens does not wait so long with making room.
        making?.cancel()
        if bent,let sub {making = Task {try? await Task.sleep(for:.milliseconds(120));if !Task.isCancelled,wheel.down,wheel.sub==sub {settle(always:true)}}}
    }
    private func pick(_ h:Hit) {
        switch h {
        case .middle:withAnimation(.easeOut(duration:0.15)) {wheel.shut()};close()
        case .main(let i) where i<slices.count:
            if slices[i].sub.isEmpty {run(slices[i])} else {withAnimation(.easeOut(duration:0.15)) {wheel.sub = i};wheel.hot = nil;wheel.hotSub = nil}
        case .ring(let j):if let i = wheel.sub,i<slices.count,j<slices[i].sub.count {run(slices[i].sub[j])}
        default:break
        }
    }
    private func run(_ x:Petal) {
        wheel.hot = nil;wheel.hotSub = nil
        if let why = x.off {say(trName(why));return}
        // Splitting and copying choose another shot, and that should not open the wheel again.
        mine();if let heart,heart.playing {heart.toggle()}
        Feel.bump()
        if !x.stay {wheel.open = false;wheel.sub = nil}
        x.act()
    }
}

// MARK: a tool
// Effects are too many for one circle, so the inner fields are their kinds.
struct WheelGroup {let name:String,icon:String,all:[Petal]}
struct WheelTool:View {
    @ObservedObject var wheel:WheelHand
    let title:String,knobs:[Knob]
    @Binding var now:String?
    var groups:[WheelGroup] = [],images:[UIImage?] = [],clearOf:ClosedRange<Double>?
    let room:CGSize,size:WheelSize,left:Bool,clear:Double,playing:Bool,still:()->Void,back:()->Void
    private struct Turn {var angle:Double,v:Double,from:Double}
    @State private var turned:Turn?             // the scale is in the hand
    @State private var hot:Hit?
    @State private var tried:Double?            // the field of a list under the finger
    @State private var tapped:(CGPoint,Double)? // a touch of the scale that has not moved yet
    @State private var loose:Double?            // the scale is let go, but turning takes it again
    @State private var eager = true             // the setting has just been chosen, so its scale is taken without waiting
    @State private var group = 0
    @State private var kept = false             // the kind was chosen with a tap, so its ring stays
    @State private var fixed = false            // the value was confirmed with a tap, so the scale does not take the thumb
    @State private var aim:String?              // the name under the thumb. The ring may change before the tap
    @State private var soon:Task<Void,Never>?
    @State private var lens = Lens()
    @AppStorage("menuKind") private var kind = MenuKind.side
    private var bent:Bool {kind == .lens}
    private var knob:Knob? {knobs.first{$0.name==now && $0.value != nil} ?? knobs.first{$0.value != nil}}
    private var grouped:Bool {!groups.isEmpty && knob?.name==knobs.first?.name}
    private static let signs = ["Na cały film":"film","Zeruj":"arrow.counterclockwise","Na osobę":"person.crop.circle.badge.checkmark","Szukam…":"hourglass","Pokaż":"play","Tutaj":"pin","Do rytmu":"metronome","Słucham…":"ear","Wyłącz":"trash","Pisz":"pencil","Taki sam wszędzie":"square.on.square","Tak samo wszędzie":"square.on.square","Różny na wszystkich":"shuffle","Powolny najazd":"plus.viewfinder","Wycisz":"speaker.slash","Ścisz pod mową":"person.wave.2","Tylko do montażu":"headphones","Zmienna":"chart.line.uptrend.xyaxis","Płynne zwolnienie":"tortoise","Środek za obiektem":"scope","Łagodnie":"cloud"]
    private var ring:[Petal] {
        if grouped {return groups[min(group,groups.count-1)].all}
        return knobs.map{k in
            switch k.kind {
            case .flag(let on,let set):Petal(name:k.name,icon:Self.signs[k.name] ?? "checkmark",on:on) {set(!on)}
            case .act(let f):Petal(name:k.name.hasPrefix("Pierwsze ujęcie") ? "Idź do ujęcia 2":k.name,icon:(k.name=="Czyść" || k.name.hasPrefix(tr("Czyść")+" (")) ? "xmark":Self.signs[k.name] ?? "arrow.right",off:k.off ? "":nil,act:f)
            default:Petal(name:k.name,icon:k.icon,changed:k.changed,on:k.name==knob?.name,deep:true) {now = k.name}
            }
        }
    }
    private static func swatch(_ c:Color)->UIImage {UIGraphicsImageRenderer(size:CGSize(width:4,height:4)).image {x in UIColor(c).setFill();x.fill(CGRect(x:0,y:0,width:4,height:4))}}
    private func inner(_ all:[Petal])->[Petal] {
        if grouped {return groups.enumerated().map{i,g in Petal(name:g.name,icon:g.icon,changed:g.all.contains{$0.on},on:kept && i==group) {group = i}}}
        guard let k = knob else {return all}
        if case .list(let names,_,let faces) = k.kind {
            if !k.inks.isEmpty {return zip(names,k.inks).map{Petal(name:$0,icon:"",image:Self.swatch($1),bare:true)}}
            let pictures = k.name==knobs.first?.name ? images:[]
            return names.enumerated().map{i,n in Petal(name:n,icon:"",image:pictures.indices.contains(i) ? pictures[i]:nil,face:faces.indices.contains(i) ? faces[i]:nil)}
        }
        return []
    }
    var body:some View {
        let base = WheelSpot(size,room,wheel.at,left,clear:clearOf,pad:bent ? 12:3),all = ring,k = knob,mid = inner(all),dial = k.map{if case .dial = $0.kind {true} else {false}} ?? false
        // With nothing to set, what can be done lies inside.
        let outer = k==nil ? []:all,mean = left ? -Double.pi*0.72:-Double.pi*0.28,fan = Fan(mean,outer.count,base,left)
        // The groups have rings of different length. The wheel stands where the longest fits, so it does not jump between them.
        let s = base.making(Fan(mean,max(outer.count,groups.map{$0.all.count}.max() ?? 0),base,left),room,up:clearOf==nil),v = turned?.v ?? tried ?? k?.value ?? 0
        let turning = dial && turned != nil
        let over:Int? = {if case .main(let i) = hot {i} else {nil}}()
        let near:Int? = grouped ? (over.flatMap{groups.indices.contains($0) ? $0:nil} ?? group):(dial ? nil:(k==nil ? over:Optional(Int(v.rounded()))))      // a scale has no fields inside, and its value may be below zero
        let ringHot:Int? = {if case .ring(let j) = hot,j<outer.count {j} else {nil}}()
        let strong = ringHot==nil && dial && k!.usual.map{abs(snapped(k!,v)-$0)>0.0001} ?? false
        ZStack(alignment:.top) {
            Disc(s:s,left:left,clear:clear,inner:mid,outer:outer,fan:fan,knob:dial ? k:nil,value:dial ? v:0,title:grouped || k==nil ? title:trName(k!.name),text:ringHot.map{outer[$0].shown} ?? text(k,v),strong:strong,back:"chevron.down",hot:near,hotSub:ringHot,turning:turning,charge:wheel.charge,lens:bent ? lens:nil,words:ringHot.map{LensWords(big:outer[$0].shown,small:title)} ?? LensWords(big:text(k,v),small:hint(dial) ?? (grouped || k==nil ? title:trName(k!.name)),number:dial,strong:strong),held:wheel.down,fixed:fixed && dial,tap:{pick($0)},nudge:nudge)
                .opacity(playing && !wheel.down ? 0.35:1)
                .position(x:s.x,y:s.y)
            if let n = k?.note,!grouped {Text(trName(n)).font(.caption.weight(.semibold)).foregroundStyle(Shade.head).padding(.horizontal,12).padding(.vertical,8).background(Shade.veil(0.75),in:Capsule()).padding(.top,54).allowsHitTesting(false)}
        }.frame(width:room.width,height:room.height,alignment:.topLeading)
        .animation(.easeOut(duration:0.15),value:turning)
        .onChange(of:tick) {if wheel.down {Feel.tick()}}
        .modifier(Seated(wheel:wheel,seat:Seat(s:s,fan:fan)) {touch($0,s,mid.count,fan,dial)})
        .onAppear {let w = wheel.want;if let w {now = w;wheel.want = nil};grab(s,w.flatMap{w in knobs.first{$0.name==w}} ?? k)}
        .onChange(of:k?.name) {grab(s,k)}.onDisappear {soon?.cancel();wheel.band = nil}
    }
    // What a tap would do now, when it is led from the corner.
    private func hint(_ dial:Bool)->String? {
        guard wheel.led else {return nil}
        if hot == .middle {return tr("Wróć")}
        if dial,case .dial = hot {return tr("Zmień")}
        return nil
    }
    private func later(_ f:@escaping ()->Void) {soon = Task {try? await Task.sleep(for:.milliseconds(WheelHand.pause));if !Task.isCancelled {f()}}}
    private var tick:Int {
        if case .ring(let j) = hot {return 1000+j}
        guard let k = knob else {if case .main(let i) = hot {return i} else {return -1}}
        if grouped {if case .main(let i) = hot {return 2000+i};return 2000+group}
        if case .dial(_,let r,_,_,_) = k.kind {return turned.map{Int(((snapped(k,$0.v)-r.lowerBound)/(r.upperBound-r.lowerBound)*40).rounded(.down))} ?? -1}
        return tried.map{Int($0)} ?? -1
    }
    private func text(_ k:Knob?,_ v:Double)->String {
        if grouped {if wheel.led,case .main(let i) = hot,groups.indices.contains(i) {return groups[i].name};let n = groups.flatMap{$0.all}.filter{$0.on}.count;return n==0 ? groups[min(group,groups.count-1)].name:"\(n) z \(Trick.most)"}
        guard let k else {return ""}
        switch k.kind {case .dial(_,_,_,_,let t):return t(snapped(k,v));case .list(let all,_,_):return all[min(all.count-1,max(0,Int(v.rounded())))];default:return ""}
    }
    private func snapped(_ k:Knob,_ v:Double)->Double {
        guard case .dial(_,let r,let usual,let stops,_) = k.kind else {return v.rounded()}
        return ([usual]+stops).first{abs(v-$0)/(r.upperBound-r.lowerBound)*span<0.05} ?? v
    }
    private func touch(_ x:WheelHand.Touch,_ s:WheelSpot,_ n:Int,_ fan:Fan?,_ dial:Bool) {
        switch x {
        case .down(let p):
            reset();let q = CGPoint(x:p.x-s.x,y:p.y-s.y),h = Hit.at(q,s,n,fan,left,dial:dial,lens:bent ? lens:nil)
            if bent,case .main = h {lens.grab(atan2(q.y,q.x))}
            if case .dial(let a) = h {tapped = (p,a);hot = h} else {go(h,p,preview:false)}
        case .move(let p):
            let q = CGPoint(x:p.x-s.x,y:p.y-s.y),a = atan2(q.y,q.x)
            // From the corner a scale that is in the hand takes every move, until a tap.
            if wheel.led,dial,!fixed {
                guard let k = knob,case .dial(_,let r,_,_,_) = k.kind,let v = k.value else {return}
                if wheel.band==nil {grab(s,k);return}
                if turned==nil {let n = Self.angle(v,r);take(abs(turn(a,n))<1.5 ? n:a)}
                guard var t = turned else {return}
                let was = t.v,raw = t.v+turn(a,t.angle)/span*(r.upperBound-r.lowerBound);t.v = min(r.upperBound,max(r.lowerBound,raw));t.angle = a
                // At the end of the scale the dot waits with the pointer.
                if raw != t.v {let n = Self.angle(t.v,r),d = hypot(q.x,q.y);t.angle = n;wheel.put(CGPoint(x:d*cos(n),y:d*sin(n)))}
                turned = t;if snapped(k,t.v) != snapped(k,was) {k.live(snapped(k,t.v))}
                return
            }
            if let (o,_) = tapped {if hypot(p.x-o.x,p.y-o.y)<6 {return};tapped = nil;take(a)}
            if var t = turned {
                guard let k = knob,case .dial(_,let r,_,_,_) = k.kind else {turned = nil;return}
                if hypot(q.x,q.y)>22 {let was = t.v;t.v = min(r.upperBound,max(r.lowerBound,t.v+turn(a,t.angle)/span*(r.upperBound-r.lowerBound)));t.angle = a;turned = t;if snapped(k,t.v) != snapped(k,was) {k.live(snapped(k,t.v))}}
                wheel.stay("turn",p,time:0.8,slack:4);return
            }
            let h = Hit.at(q,s,n,fan,left,dial:dial,far:wheel.led,led:wheel.led,lens:bent ? lens:nil)
            if bent {if case .main = h {lens.lead(a)} else {lens.loosen(false)}}
            go(h,p,preview:true)
        case .rest:rested()
        case .still:
            // What is pointed at stays, and is only looked at. A turned value is kept.
            if turned != nil {leave()}
            tapped = nil;loose = nil
        case .tap:
            if dial,!fixed {settle(s,fan);return}
            switch hot {
            case .main(let i):soon?.cancel();tried = nil;if grouped {kept = true};pick(.main(i))
            case .ring(let j):
                let all = ring;guard j<all.count,all[j].shown==aim else {look(s,n,fan,dial);return}
                guard all[j].off==nil else {return}
                if all[j].deep,!grouped,all[j].name==knob?.name {if dial {grab(s,knob)};return}
                if all[j].deep {hot = nil;aim = nil}
                pick(.ring(j))
            case .dial:grab(s,knob)
            case .middle:untry();reset();back()
            default:look(s,n,fan,dial)
            }
        case .up:
            if turned != nil {leave()}
            else if let (_,a) = tapped,let k = knob,case .dial(_,let r,let usual,_,_) = k.kind {
                if abs(turn(a,Double.pi/2))<(whole-span)/2 {set(k,usual)}
                else {
                    var q = (a-low).truncatingRemainder(dividingBy:whole);if q<0 {q += whole}
                    set(k,snapped(k,r.lowerBound+q/span*(r.upperBound-r.lowerBound)))
                }
            } else if let h = hot {tried = nil;pick(h)}
            reset()
        case .lost:if turned != nil {leave()};untry();reset()
        }
    }
    private static func band(_ s:WheelSpot)->ClosedRange<Double> {s.i+8...max(s.i+9,s.r-6)}
    private static func angle(_ v:Double,_ r:ClosedRange<Double>)->Double {low+(min(r.upperBound,max(r.lowerBound,v))-r.lowerBound)/(r.upperBound-r.lowerBound)*span}
    // Led from the corner, an opened scale is at once in the hand: the dot stands at its pointer.
    private func grab(_ s:WheelSpot,_ k:Knob?) {
        fixed = false;wheel.band = nil
        guard wheel.led,let k,case .dial(_,let r,_,_,_) = k.kind,let v = k.value else {return}
        reset();let a = Self.angle(v,r),d = (s.i+s.r)/2;wheel.band = Self.band(s);wheel.put(CGPoint(x:d*cos(a),y:d*sin(a)))
    }
    // The value is good. The dot goes back to the field of this setting, so the next one is near, and the scale does not take the thumb any more.
    private func settle(_ s:WheelSpot,_ fan:Fan?) {
        leave();reset();fixed = true;wheel.band = nil
        guard let fan,let j = ring.firstIndex(where:{$0.name==knob?.name}),j<fan.at.count else {hot = .middle;wheel.put(.zero);return}
        let d = (s.g+s.z)/2;hot = .ring(j);aim = ring[j].shown;wheel.put(CGPoint(x:d*cos(fan.at[j]),y:d*sin(fan.at[j])))
    }
    // The wheel has changed under the dot: a tap first shows what lies there.
    private func look(_ s:WheelSpot,_ n:Int,_ fan:Fan?,_ dial:Bool) {
        hot = nil;guard let r = wheel.rel else {return}
        go(Hit.at(r,s,n,fan,left,dial:dial,far:true,led:true,lens:bent ? lens:nil),.zero,preview:true)
    }
    // The finger is over this.
    private func go(_ h:Hit,_ p:CGPoint,preview:Bool) {
        let old = hot;hot = h;if old != h {soon?.cancel()}
        if case .dial(let a) = h {
            untry();if wheel.led {return}
            if case .dial = old {} else if eager {loose = a}
            if let l = loose,abs(turn(a,l))>0.2 {take(a)} else {wheel.stay("dial",p)}
            return
        }
        loose = nil
        switch h {
        case .main(let i) where grouped && wheel.led:
            // Another ring only where the thumb stops, so the shortest way to a field may go over the others.
            if old != h,!kept,i != group {later {withAnimation(.easeOut(duration:0.15)) {group = i}}}
        case .main(let i) where grouped:if i != group {withAnimation(.easeOut(duration:0.15)) {group = i}};wheel.stay(nil)
        case .main(let i):
            guard let k = knob else {wheel.stay(nil);return}
            if wheel.led {if old != h {tried = Double(i);later {still();k.live(Double(i))}};return}
            if preview,tried ?? k.value != Double(i) {still();k.live(Double(i))}
            tried = Double(i)
            if k.value != Double(i) {wheel.stay("main \(i)",p,show:true)} else {wheel.stay(nil)}
        case .ring(let j):
            untry();let all = ring;guard j<all.count else {wheel.stay(nil);return}
            aim = all[j].shown;if old != h {all[j].live?()}
            if all[j].deep,all[j].off==nil {wheel.stay("ring \(j)",p,show:true)} else {wheel.stay(nil)}
        case .middle:untry();wheel.stay("middle",p)
        default:untry();wheel.stay(nil)
        }
    }
    // Long enough on one thing.
    private func rested() {
        if let t = turned {leave();loose = t.angle;hot = .dial(t.angle);Feel.bump();return}
        switch hot {
        case .dial(let a):tapped = nil;take(a);Feel.bump()
        case .ring(let j):let all = ring;guard j<all.count,all[j].deep else {return};reset();eager = true;wheel.pass();all[j].act();Feel.bump()
        case .main(let i):guard let k = knob,!grouped else {return};reset();wheel.pass();set(k,Double(i));Feel.bump()
        case .middle:reset();wheel.pass();back();Feel.bump()
        default:break
        }
    }
    private func take(_ a:Double) {guard let v = knob?.value else {return};still();loose = nil;hot = nil;eager = false;turned = Turn(angle:a,v:v,from:v)}
    private func leave() {if let t = turned,let k = knob {let v = snapped(k,t.v);if v != t.from {k.done(v)}};turned = nil}
    // Only looked at, so it goes back to what was chosen.
    private func untry() {soon?.cancel();if let t = tried,let k = knob,let v = k.value,t != v {k.live(v)};tried = nil}
    private func reset() {if bent {lens.park(nil)};hot = nil;tried = nil;tapped = nil;loose = nil;turned = nil}
    private func set(_ k:Knob,_ v:Double) {guard v != k.value else {return};withAnimation(.easeOut(duration:0.2)) {k.done(v)}}
    private func pick(_ h:Hit) {
        switch h {
        case .middle:back()
        case .ring(let j):let all = ring;if j<all.count,all[j].off==nil {all[j].act()}
        case .main(let i):
            if grouped {withAnimation(.easeOut(duration:0.15)) {group = i}}
            else if let k = knob {set(k,Double(i))}
            else {let all = ring;if i<all.count,all[i].off==nil {all[i].act()}}
        default:break
        }
    }
    private func nudge(_ d:Double) {
        guard let k = knob,case .dial(let v,let r,_,_,_) = k.kind else {return}
        set(k,min(r.upperBound,max(r.lowerBound,v+d*(r.upperBound-r.lowerBound)/20)))
    }
}
// The corner that leads the wheel, as a remote does. It lies where the thumb is, far from what is seen.
struct WheelCorner:View {
    @ObservedObject var wheel:WheelHand
    let left:Bool,tool:Bool,busy:Bool,usual:Double,placing:Bool,playing:Bool,grab:()->Void,tap:()->Void
    // The place, as parts of the screen: from the side of the hand and from the top. Nothing chosen: where the film meets the timeline.
    @AppStorage("cornerSide") private var side = -1.0
    @AppStorage("cornerTop") private var top = -1.0
    static let half = 42.0
    @State private var pulled = CGSize.zero
    @State private var began = false
    @GestureState private var down = false
    private func spot(_ s:CGSize)->CGPoint {
        func fit(_ v:Double,_ most:Double)->Double {min(max(Self.half,most-Self.half),max(Self.half,v))}
        let x = side<0 ? Self.half+4:side*s.width,y = top<0 ? usual-Self.half+4:top*s.height
        return CGPoint(x:fit((left ? x:s.width-x)+pulled.width,s.width),y:fit(y+pulled.height,s.height))
    }
    var body:some View {
        GeometryReader {g in
            if placing {
                button(g.size).overlay {Circle().stroke(Shade.copper,style:StrokeStyle(lineWidth:2.5,dash:[6,5])).padding(3)}.position(spot(g.size))
                    .gesture(DragGesture(minimumDistance:0,coordinateSpace:.global).onChanged {pulled = $0.translation}.onEnded {_ in
                        let p = spot(g.size);pulled = .zero;side = (left ? p.x:g.size.width-p.x)/g.size.width;top = p.y/g.size.height;Feel.bump()
                    })
                    .accessibilityElement().accessibilityLabel(tr("Miejsce przycisku"))
            } else {steered(g.size).position(spot(g.size))}
        }
    }
    private func button(_ room:CGSize)->some View {
        let far = hypot(wheel.lean.width,wheel.lean.height),k = far>26 ? 26/far:1,on = wheel.remote
        return ZStack {
            Circle().fill(.thinMaterial);Circle().fill(Shade.veil(on ? 0.35:0.55));Circle().stroke(on ? Shade.copper:Shade.edge,lineWidth:on ? 2:1)
            Image(systemName:"circle.hexagongrid.fill").font(.system(size:22)).foregroundStyle(Shade.copper).opacity(on ? 0.25:1)
            if on {Circle().fill(LinearGradient(colors:[Shade.fire,Shade.ember],startPoint:.top,endPoint:.bottom)).frame(width:22,height:22).offset(x:wheel.lean.width*k,y:wheel.lean.height*k)}
            if busy {ProgressView().controlSize(.small).tint(Shade.copper)}
        }.frame(width:68,height:68).overlay(alignment:.topTrailing) {if wheel.news,!on {Circle().fill(Shade.gold).frame(width:12,height:12).overlay(Circle().stroke(Shade.card,lineWidth:2)).padding(4)}}
        // Only the picture fades while the film plays. The place to touch stays whole, or the film under it would get the touch.
        .opacity(playing && !on ? 0.22:1).animation(.easeOut(duration:0.25),value:playing).animation(.easeOut(duration:0.15),value:on)
        .padding(8).background(Color.white.opacity(0.001)).contentShape(Rectangle())
    }
    private func steered(_ room:CGSize)->some View {
        button(room)
        .gesture(DragGesture(minimumDistance:0,coordinateSpace:.global).updating($down) {_,x,_ in x = true}.onChanged {d in
            if !began {began = true;grab();wheel.grip(d.startLocation,tool:tool);Feel.bump()}
            wheel.move(d.location)
        }.onEnded {d in guard began else {return};began = false;wheel.move(d.location);wheel.release()})
        .onChange(of:down) {_,on in if !on {Task {try? await Task.sleep(for:.milliseconds(80));if began,!down {began = false;wheel.lost()}}}}
        .onDisappear {if began {began = false;wheel.lost()}}
        .accessibilityElement().accessibilityLabel(wheel.open || tool ? tr("Zamknij menu"):tr("Otwórz menu")).accessibilityAddTraits(.isButton)
        .accessibilityAction {if wheel.open || tool {tap()} else {grab();wheel.show(CGPoint(x:wheel.room.width/2,y:wheel.room.height/2))}}
    }
}
// Hides what would lie over the open wheel.
struct WheelAside<X:View>:View {
    @ObservedObject var wheel:WheelHand
    @ViewBuilder let x:()->X
    var body:some View {if !wheel.open {x()}}
}

// MARK: settings
struct MenuSettings:View {
    let place:()->Void,done:()->Void
    @AppStorage("menuKind") private var kind = MenuKind.side
    @AppStorage("menuLeft") private var left = false
    @AppStorage("wheelSize") private var size = WheelSize.middle
    @AppStorage("assistantClear") private var clear = 0.35
    @AppStorage("panelsClear") private var glass = false
    @AppStorage("wheelGlass") private var glassy = false
    @AppStorage("lensGlass") private var shiny = true
    @AppStorage("menuShake") private var shake = Buzz.middle
    @AppStorage("menuClick") private var click = Click.none
    @AppStorage("lookDark") private var dark = false
    @AppStorage("filmGround") private var around = FilmGround.auto
    @AppStorage("wheelClear") private var own = -1.0
    @AppStorage("wheelFull") private var full = false
    @AppStorage("wheelRemote") private var remote = false
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {Text(tr("Menu")).font(.headline);Spacer();Button(tr("Gotowe"),action:done).fontWeight(.semibold).foregroundStyle(Shade.copper).frame(minHeight:44)}
            HStack(spacing:8) {
                ForEach(MenuKind.shown,id:\.self) {k in
                    let on = k==kind
                    Button {kind = k;Feel.bump()} label:{
                        VStack(spacing:5) {Picture(kind:k,left:left).frame(width:34,height:kind.round ? 40:50);Text(trName(k.title)).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal,2)}
                            .frame(maxWidth:.infinity).padding(.vertical,8).background(on ? Shade.glow:Shade.card,in:RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(on ? Shade.copper:.clear,lineWidth:1.5)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
                }
            }
            VStack(spacing:0) {
                if kind.round {turn("Pełne koło",$full);turn("Sterowanie z rogu",$remote)
                    if remote {Button(action:place) {HStack {Text(tr("Miejsce przycisku")).font(.subheadline);Spacer();Image(systemName:"arrow.up.and.down.and.arrow.left.and.right").font(.system(size:15,weight:.medium)).foregroundStyle(Shade.copper)}.frame(height:42).contentShape(Rectangle())}.buttonStyle(.plain)}
                    step("Wielkość",WheelSize.allCases,size,\.title) {size = $0}}
if kind.round {
                    row("Szkło koła",shiny ? percent(ring):"Brak") {Slider(value:Binding(get:{shiny ? ring:0},set:{own = $0;shiny = $0>0.02}),in:0...1).accessibilityLabel(tr("Szkło koła")).accessibilityValue(shiny ? percent(ring):tr("Brak"))}
                    row("Szkło paneli",clear>0.02 ? percent(clear):"Brak") {Slider(value:Binding(get:{clear},set:{if own<0 {own = ring};clear = $0;glass = $0>0.02}),in:0...1).accessibilityLabel(tr("Szkło paneli")).accessibilityValue(clear>0.02 ? percent(clear):tr("Brak"))}
                } else {row("Szkło",thin ? percent(clear):"Brak") {Slider(value:Binding(get:{thin ? clear:0},set:{glaze($0)}),in:0...1).accessibilityLabel(tr("Szkło")).accessibilityValue(thin ? percent(clear):tr("Brak"))}}
                if kind != .plain {
                    step("Wibracje",Buzz.allCases,shake,\.title) {shake = $0;Feel.bump()}
                    step("Dźwięk",Click.allCases,click,\.title) {click = $0;Feel.bump()}
                    turn("Lewa ręka",$left)
                }
                turn("Ciemny wygląd",$dark)
                HStack(spacing:14) {
                    Text(tr("Tło filmu")).font(.subheadline);Spacer()
                    ForEach(FilmGround.shown,id:\.self) {g in
                        let on = around==g || around == .auto && g==(dark ? .black:.light)
                        Button {around = g} label:{Circle().fill(g.color).overlay(Circle().stroke(Shade.edge,lineWidth:1)).frame(width:24,height:24).padding(3).overlay(Circle().stroke(on ? Shade.copper:.clear,lineWidth:2)).frame(width:36,height:40).contentShape(Rectangle())}
                            .buttonStyle(.plain).accessibilityLabel(trName(g.title)).accessibilityAddTraits(on ? .isSelected:[])
                    }
                }.frame(height:42)
            }.padding(.horizontal,14).background(Shade.card,in:RoundedRectangle(cornerRadius:14))
            Spacer(minLength:0)
        }.padding(.horizontal,16).padding(.top,8).foregroundStyle(Shade.ink).preferredColorScheme(dark ? .dark:.light).presentationDetents([.height(kind == .plain ? 300:kind == .side ? 426:remote ? 604:562)]).presentationBackground(Shade.ground).presentationBackgroundInteraction(.enabled)
    }
    private var ring:Double {own<0 ? clear:own}
    // One slider for the glass and for how much is seen through it. At its beginning there is no glass.
    private var thin:Bool {kind == .plain ? glass:shiny}
    private func glaze(_ v:Double) {clear = v;shiny = v>0.02;glass = v>0.02}
    private func row(_ n:String,_ now:String,@ViewBuilder _ x:()->some View)->some View {
        HStack(spacing:10) {Text(trName(n)).font(.subheadline).lineLimit(1).minimumScaleFactor(0.8).frame(width:74,alignment:.leading);x();Text(trName(now)).font(.footnote.monospacedDigit()).foregroundStyle(Shade.faint).lineLimit(1).minimumScaleFactor(0.8).frame(width:56,alignment:.trailing)}.frame(height:42)
    }
    private func step<X:Equatable>(_ n:String,_ all:[X],_ now:X,_ name:KeyPath<X,String>,_ set:@escaping (X)->Void)->some View {
        let i = all.firstIndex(of:now) ?? 0
        return row(n,now[keyPath:name]) {Slider(value:Binding(get:{Double(i)},set:{let k = min(all.count-1,max(0,Int($0.rounded())));if k != i {set(all[k])}}),in:0...Double(all.count-1),step:1).accessibilityLabel(trName(n)).accessibilityValue(trName(now[keyPath:name]))}
    }
    private func turn(_ n:String,_ on:Binding<Bool>)->some View {Toggle(trName(n),isOn:on).font(.subheadline).tint(Shade.fire).frame(height:42)}
    // A small phone with the menu in its place.
    private struct Picture:View {
        let kind:MenuKind,left:Bool
        var body:some View {
            Canvas {x,s in
                let r = CGRect(origin:.zero,size:s).insetBy(dx:1,dy:1)
                x.stroke(Path(roundedRect:r,cornerRadius:8),with:.color(Shade.faint),lineWidth:1.5)
                x.fill(Path(CGRect(x:6,y:s.height*0.7,width:s.width-12,height:4)),with:.color(Shade.faint.opacity(0.6)))
                switch kind {
                case .wheel:
                    let c = CGPoint(x:s.width/2,y:s.height*0.38),q = 13.0
                    for i in 0..<8 {var p = Path();let a = Double(i)*Double.pi/4;p.addArc(center:c,radius:q-3,startAngle:.radians(a+0.12),endAngle:.radians(a+0.66),clockwise:false);x.stroke(p,with:.color(Shade.copper),lineWidth:7)}
                case .lens:
                    // One field is bigger.
                    let c = CGPoint(x:s.width/2,y:s.height*0.38)
                    for (a,w,big) in [(-2.2,1.5,true),(-0.95,0.72,false),(-0.15,0.56,false),(0.5,0.46,false),(1.05,0.42,false),(1.6,0.46,false),(2.25,0.56,false),(3.05,0.72,false)] {var p = Path();p.addArc(center:c,radius:big ? 11:10,startAngle:.radians(a-w/2+0.12),endAngle:.radians(a+w/2-0.12),clockwise:false);x.stroke(p,with:.color(big ? Shade.head:Shade.copper),lineWidth:big ? 9:6.5)}
                case .side:for i in 0..<5 {x.fill(Path(ellipseIn:CGRect(x:left ? 5:s.width-10,y:12+Double(i)*7,width:4.5,height:4.5)),with:.color(Shade.copper))}
                case .plain:for i in 0..<4 {x.fill(Path(ellipseIn:CGRect(x:7+Double(i)*8,y:s.height-11,width:5,height:5)),with:.color(Shade.copper))}
                }
            }.accessibilityHidden(true)
        }
    }
}
