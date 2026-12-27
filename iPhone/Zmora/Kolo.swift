import SwiftUI
import Combine

// Where the tools live: a wheel under the thumb, a column at the edge of the film, or the row at the bottom.
enum MenuKind:String,CaseIterable {
    case wheel,side,plain
    var title:String {switch self {case .wheel:"Koło";case .side:"Z boku";case .plain:"Normalne"}}
    // Before there was a wheel, the choice was only yes or no.
    static func settle() {
        let d = UserDefaults.standard
        if d.string(forKey:"menuKind")==nil,d.object(forKey:"menuThumb") != nil {d.set((d.bool(forKey:"menuThumb") ? MenuKind.side:.plain).rawValue,forKey:"menuKind")}
    }
}
enum WheelSize:String,CaseIterable {
    case small,middle,large
    var title:String {switch self {case .small:"Małe";case .middle:"Średnie";case .large:"Duże"}}
    var radii:(Double,Double,Double) {switch self {case .small:(38,108,52);case .middle:(47,123,59);case .large:(50,132,62)}}
}
// One field of the wheel.
struct Petal {
    enum Tint {case plain,sound,words}
    let name:String,icon:String
    var tint = Tint.plain,off:String?,changed = false,on = false,ai = false,stay = false,deep = false       // deep: a longer touch goes there
    var image:UIImage?,face:String?,sub:[Petal] = [],live:(()->Void)?
    var act:()->Void = {}
}
// The finger and what is open. One touch can lead through all the wheels, so it is kept here and not in the views, which come and go.
@MainActor final class WheelHand:ObservableObject {
    enum Touch {case down(CGPoint),move(CGPoint),rest,up,lost}
    static let rest = 0.5               // so long on a field means: go there
    @Published var open = false
    @Published var at:CGPoint?          // where the thumb asked for it
    @Published var sub:Int?
    @Published var hot:Int?
    @Published var hotSub:Int?
    @Published var dot:CGPoint?         // what is pointed at, when it is not under the finger
    @Published fileprivate var seat:Seat? {didSet {moved(oldValue)}}
    @Published private(set) var charge = 0      // counts the longer touches, 0 when there is none
    let touches = PassthroughSubject<Touch,Never>()
    var want:String?                    // the setting to begin with
    var own = false                     // the wheel itself has changed what is chosen
    var room = CGSize.zero
    private(set) var down = false
    private(set) var flick = false      // began on the film: here only the direction counts
    private var finger = CGPoint.zero,start = CGPoint.zero,shift = CGSize.zero,anchor:CGPoint?,lead = false,fresh = false
    fileprivate var owner:UUID?         // the wheel that answers, while another one still fades
    private var key:String?,spot = CGPoint.zero,count = 0,resting:Task<Void,Never>?
    private var from:CGPoint?,dead = false,wait:Task<Void,Never>?
    func show(_ p:CGPoint?) {hot = nil;hotSub = nil;sub = nil;at = p;open = true}
    func shut() {open = false;hot = nil;hotSub = nil;sub = nil}
    // The film.
    func touch(_ d:DragGesture.Value,can:Bool,go:@escaping ()->Void) {
        if from==nil {
            from = d.startLocation;dead = false;down = false;wait?.cancel()
            guard can,!open else {return}
            wait = Task {
                try? await Task.sleep(for:.milliseconds(230))
                guard !Task.isCancelled,let p = from,!dead else {return}
                go();show(p);finger = p;self.start = p;anchor = p;shift = .zero;flick = true;lead = true;fresh = true;down = true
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
    // The wheel itself.
    func press(_ p:CGPoint) {finger = p;anchor = nil;shift = .zero;flick = false;lead = true;fresh = false;dot = nil;down = true;touches.send(.down(p))}
    func move(_ p:CGPoint) {
        guard down else {return}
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
        if let a = anchor {if hypot(p.x-a.x,p.y-a.y)<(flick ? 6:12) {return};anchor = nil;lead = true}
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
        let still = anchor != nil;down = false;dot = nil;anchor = nil;stay(nil)
        if !still {touches.send(.up)}
        flick = false
    }
    func lost() {wait?.cancel();from = nil;guard down else {return};stay(nil);down = false;dot = nil;anchor = nil;flick = false;touches.send(.lost)}
    // Goes on to the next wheel. A finger that only stays there chooses nothing in it.
    func pass() {stay(nil);anchor = finger;shift = .zero;dot = nil;flick = false;lead = false}
    // The finger is on something that a longer touch can use. Going around on it begins anew.
    func stay(_ k:String?,_ p:CGPoint = .zero,time:Double = rest,slack:Double = 14,show:Bool = false) {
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
        guard down,lead,let n = seat?.s else {return}
        let o = fresh ? finger:was.map{CGPoint(x:$0.s.x,y:$0.s.y)} ?? CGPoint(x:n.x,y:n.y);fresh = false
        shift.width += n.x-o.x;shift.height += n.y-o.y
    }
}
fileprivate struct Seat:Equatable {let s:WheelSpot,fan:Fan?}

// MARK: measures
struct WheelSpot:Equatable {
    var x,y,i,r,g,z,k:Double
    // The wheel opens right under the thumb. Only the edge of the film moves it away.
    init(_ size:WheelSize,_ room:CGSize,_ at:CGPoint?,_ left:Bool,clear:ClosedRange<Double>? = nil) {
        let (a,b,c) = size.radii,all = b+6+c
        k = max(0.4,min(1,(room.width-6)/2/all,(room.height-4)/2/all))
        i = a*k;g = (b+6)*k
        let far = all*k,near = b*k;z = far;r = near
        func fit(_ v:Double,_ lo:Double,_ hi:Double)->Double {lo>hi ? (lo+hi)/2:min(hi,max(lo,v))}
        x = fit(at.map{Double($0.x)} ?? (left ? 0:room.width),near+3,room.width-near-3)
        y = fit(at.map{Double($0.y)} ?? room.height,near+2,room.height-near-2)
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
        let w = min(whole/Double(n),max(0.4,76*s.k/((s.g+s.z)/2)));step = w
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
        n.x = fit(x,xs,room.width,3);if up {n.y = fit(y,ys,room.height,2)}
        return n
    }
}
private func way(_ i:Int,_ n:Int,_ left:Bool)->Double {up+(left ? -1:1)*Double(i)*whole/Double(n)}
private func wide(_ n:Int)->Double {min(whole/Double(max(1,n)),whole/3)}
private enum Hit:Equatable {
    case middle,main(Int),ring(Int),dial(Double),none,out
    // The point counts from the middle of the wheel. While the thumb holds the film, only the direction matters outside.
    static func at(_ p:CGPoint,_ s:WheelSpot,_ n:Int,_ fan:Fan?,_ left:Bool,dial:Bool = false,far:Bool = false)->Hit {
        let d = hypot(p.x,p.y),a = atan2(p.y,p.x)
        if d<(far ? min(20,s.i):s.i) {return .middle}
        if let fan,d>s.r+3*s.k,d<s.z+6 || far,let j = fan.at.indices.min(by:{abs(turn(a,fan.at[$0]))<abs(turn(a,fan.at[$1]))}),abs(turn(a,fan.at[j]))<fan.step/2+(far ? 0.12:0.01) {return .ring(j)}
        guard d<s.r+4 || far else {return .out}
        if dial {return .dial(a)}
        guard n>0,let j = (0..<n).min(by:{abs(turn(a,way($0,n,left)))<abs(turn(a,way($1,n,left)))}),abs(turn(a,way(j,n,left)))<=wide(n)/2+0.01 else {return .none}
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
    let wheel:WheelHand,seat:Seat,act:(WheelHand.Touch)->Void
    @State private var id = UUID()
    func body(content c:Self.Content)->some View {
        c.onAppear {wheel.owner = id;wheel.seat = seat}.onChange(of:seat) {if wheel.owner==id {wheel.seat = seat}}
            .onDisappear {if wheel.owner==id {wheel.owner = nil;wheel.seat = nil}}
            .onReceive(wheel.touches) {if wheel.owner==id {act($0)}}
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
            .overlay(alignment:.topLeading) {if let p = wheel.dot {Circle().fill(.white).frame(width:14,height:14).overlay(Circle().stroke(.black.opacity(0.6),lineWidth:2)).position(p).allowsHitTesting(false)}}
            .accessibilityHidden(true)
    }
}

// MARK: letters
// The same letters as the time over the timeline. A title shows its own font.
private func letters(_ face:String?,_ size:Double)->Font {face.map{.custom($0,fixedSize:size)} ?? .system(size:size,weight:.semibold).monospacedDigit()}
// Looks for the biggest letters, and a place where the sign and all the words lie inside the field.
@MainActor private enum Letters {
    struct Place {var x,y,sign,size:Double,lines:[String]}
    private static var kept:[String:Place] = [:],widths:[String:Double] = [:]
    // Long words are divided, when the letters would be too small.
    private static let parts = ["Stabilizacja":"Stabili-zacja","Temperatura":"Tempe-ratura","Ekspozycja":"Ekspo-zycja","Porównanie":"Porów-nanie","Nasycenie":"Nasy-cenie","Przezroczystość":"Przezro-czystość","Przenikanie":"Przeni-kanie","Kalejdoskop":"Kalejdo-skop","Powiększenie":"Powięk-szenie","Dopasowanie":"Dopaso-wanie","Stroboskop":"Strobo-skop","Błyskawica":"Błyska-wica","Narastanie":"Naras-tanie","Śledzenie":"Śledze-nie","Biblioteka":"Biblio-teka","Wysuwanie":"Wysu-wanie","Instrukcja":"Instruk-cja","Przepalenie światłem":"Przepa-lenie światłem"]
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
    private var tint:(Color,Color,Color) {
        switch x.tint {
        case .plain:(Shade.ember,Shade.head,Color(red:0.94,green:0.64,blue:0.45))
        case .sound:(Color(red:0.16,green:0.42,blue:0.61),Color(red:0.75,green:0.89,blue:0.98),Color(red:0.66,green:0.85,blue:0.97))
        case .words:(Color(red:0.55,green:0.42,blue:0.10),Color(red:1,green:0.91,blue:0.68),Color(red:0.96,green:0.84,blue:0.53))
        }
    }
    var body:some View {
        let ring = r0>s.r,wedge = Wedge(r0:r0,r1:r1,a:a,w:w),name = x.ai ? "Asystent":x.name
        let f = Letters.place(name,r0,r1,a,w,(x.icon.isEmpty && !x.ai ? 15:ring ? 13:14)*s.k,x.icon.isEmpty && !x.ai ? 0:(ring ? 20:23)*s.k,x.face)
        ZStack {
            wedge.fill(hot ? tint.0.opacity(0.88):x.on ? Color(red:0.35,green:0.21,blue:0.14).opacity(0.85):Color(red:0.118,green:0.094,blue:0.082).opacity(dim*0.95))
            if let i = x.image {Image(uiImage:i).resizable().scaledToFill().frame(width:150*s.k,height:150*s.k).offset(x:(r0+r1)/2*cos(a),y:(r0+r1)/2*sin(a)).frame(width:2*s.z,height:2*s.z).clipShape(wedge).accessibilityHidden(true)}
            wedge.stroke(hot && x.image != nil ? Shade.copper:.white.opacity(0.2),lineWidth:hot && x.image != nil ? 3:1)
            if hot || x.on {Rim(r:r1,a:a,w:w).stroke(hot ? tint.1:Shade.copper,style:StrokeStyle(lineWidth:2.5,lineCap:.round))}
            if hot,charge>0 {Charge(r:r1,a:a,w:w).id(charge)}
            ZStack {
                if x.ai {
                    ZStack {Circle().fill(LinearGradient(colors:[Shade.copper,Shade.ember],startPoint:.top,endPoint:.bottom));if busy {ProgressView().controlSize(.mini).tint(.black)} else {Text("AI").font(.system(size:f.sign*0.52,weight:.bold)).foregroundStyle(.black)}}
                        .frame(width:f.sign*1.12,height:f.sign*1.12).overlay(alignment:.topTrailing) {if news,!busy {Circle().fill(Shade.gold).frame(width:9,height:9)}}.offset(x:f.x,y:f.y+f.sign/2)
                } else if !x.icon.isEmpty {
                    Image(systemName:x.icon).font(.system(size:f.sign*0.76,weight:.medium)).foregroundStyle(hot ? .white:x.changed || x.tint != .plain ? tint.2:.white).offset(x:f.x,y:f.y+f.sign/2)
                }
                ForEach(f.lines.indices,id:\.self) {i in
                    Text(f.lines[i]).font(letters(x.face,f.size)).foregroundStyle(.white).fixedSize().offset(x:f.x,y:f.y+(f.sign>0 ? f.sign+f.size*0.28:0)+(Double(i)+0.54)*f.size*1.08)
                }
            }.shadow(color:.black.opacity(0.9),radius:1).shadow(color:.black.opacity(0.6),radius:2).opacity(x.off==nil ? 1:0.38)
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
    let tap:(Hit)->Void,nudge:(Double)->Void
    var body:some View {
        let dim = (1-clear*0.92)*(turning ? 0.55:1),n = inner.count
        let glass = (knob==nil ? inner.indices.map{Wedge(r0:s.i+3,r1:s.r,a:way($0,n,left),w:wide(n))}:[])+(turning ? []:(fan?.at ?? []).map{Wedge(r0:s.g,r1:s.z,a:$0,w:fan!.step)})
        ZStack {
            Group {
                Wedges(all:glass).fill(.ultraThinMaterial)
                Circle().fill(.ultraThinMaterial).frame(width:2*(knob==nil ? s.i:s.r),height:2*(knob==nil ? s.i:s.r))
            }.environment(\.colorScheme,.dark).opacity(pow(1-clear,1.3)*(turning ? 0.4:1))
            if let k = knob {
                Round(v:value,k:k,s:s,dim:dim).accessibilityElement().accessibilityLabel(k.name).accessibilityValue(text).accessibilityAdjustableAction {nudge($0 == .increment ? 1:-1)}
            } else {
                ForEach(inner.indices,id:\.self) {i in
                    Field(x:inner[i],s:s,r0:s.i+3,r1:s.r,a:way(i,n,left),w:wide(n),hot:hot==i,dim:dim,busy:busy,news:news,charge:charge).modifier(Spoken(x:inner[i],n:.main(i),tap:tap))
                }
            }
            if let fan {
                ForEach(outer.indices,id:\.self) {j in
                    Field(x:outer[j],s:s,r0:s.g,r1:s.z,a:fan.at[j],w:fan.step,hot:hotSub==j,dim:dim,busy:false,news:false,charge:charge).modifier(Spoken(x:outer[j],n:.ring(j),tap:tap))
                }.opacity(turning ? 0:1)
            }
            Circle().fill(Color(white:0.045).opacity(0.25+dim*0.7)).overlay(Circle().stroke(.white.opacity(0.22),lineWidth:1)).frame(width:2*s.i-2,height:2*s.i-2)
            VStack(spacing:1) {
                if !text.isEmpty {Text(title).font(letters(nil,10.5*s.k)).foregroundStyle(Shade.ink).lineLimit(1).minimumScaleFactor(0.6).frame(width:s.i*1.35)}
                Text(text.isEmpty ? title:text).font(letters(nil,(knob==nil ? 13.5:20)*s.k)).foregroundStyle(strong ? Shade.gold:.white).lineLimit(knob==nil ? 2:1).minimumScaleFactor(0.5).multilineTextAlignment(.center).frame(width:s.i*1.72)
                Image(systemName:back).font(.system(size:11*s.k,weight:.bold)).foregroundStyle(.white).padding(.top,3)
            }.shadow(color:.black,radius:1.5).frame(width:2*s.i,height:2*s.i).accessibilityElement().accessibilityLabel(back=="xmark" ? "Zamknij menu":"Wróć do narzędzi").accessibilityAddTraits(.isButton).accessibilityAction {tap(.middle)}
        }.frame(width:2*s.z,height:2*s.z).allowsHitTesting(false)
    }
}
private struct Spoken:ViewModifier {
    let x:Petal,n:Hit,tap:(Hit)->Void
    func body(content c:Self.Content)->some View {c.accessibilityElement().accessibilityLabel(x.ai ? "Asystent AI":x.name).accessibilityAddTraits(x.on ? [.isButton,.isSelected]:.isButton).accessibilityAction {tap(n)}}
}

// MARK: tools to choose
struct WheelList:View {
    @ObservedObject var wheel:WheelHand
    let title:String,slices:[Petal],room:CGSize,size:WheelSize,left:Bool,clear:Double,busy:Bool,news:Bool,say:(String)->Void,close:()->Void
    @State private var middle = false
    var body:some View {
        let s = WheelSpot(size,room,wheel.at,left),n = slices.count,sub = wheel.sub.flatMap{$0<n ? slices[$0].sub:nil} ?? []
        let fan = wheel.sub.flatMap{Fan(way($0,n,left),sub.count,s,left)}
        let seen = wheel.hotSub.flatMap{$0<sub.count ? sub[$0]:nil} ?? (wheel.hot ?? wheel.sub).flatMap{$0<n ? slices[$0]:nil}
        ZStack(alignment:.topLeading) {
            Disc(s:s,left:left,clear:clear,inner:slices,outer:sub,fan:fan,title:title,text:seen.map{$0.ai ? "Asystent AI":$0.name} ?? "",strong:false,back:"xmark",hot:wheel.hot ?? (wheel.hotSub==nil ? wheel.sub:nil),hotSub:wheel.hotSub,busy:busy,news:news,charge:wheel.charge,tap:{pick($0)},nudge:{_ in})
                .position(x:s.x,y:s.y)
        }.frame(width:room.width,height:room.height,alignment:.topLeading)
        .onChange(of:[wheel.hot ?? -1,wheel.hotSub ?? -1]) {_,n in if n != [-1,-1],wheel.down {Feel.tick()}}
        .onChange(of:wheel.sub) {settle()}
        .modifier(Seated(wheel:wheel,seat:Seat(s:s,fan:fan)) {touch($0,s,fan)})
    }
    private var aimed:Petal? {
        if let j = wheel.hotSub,let i = wheel.sub,i<slices.count,j<slices[i].sub.count {return slices[i].sub[j]}
        return wheel.hot.flatMap{$0<slices.count ? slices[$0]:nil}
    }
    private func touch(_ x:WheelHand.Touch,_ s:WheelSpot,_ fan:Fan?) {
        switch x {
        case .down(let p),.move(let p):
            point(Hit.at(CGPoint(x:p.x-s.x,y:p.y-s.y),s,slices.count,fan,left,far:wheel.flick),keep:!wheel.flick)
            if let x = aimed,x.off==nil,x.deep || !x.sub.isEmpty {wheel.stay("\(wheel.hot ?? -1) \(wheel.hotSub ?? -1)",p,show:x.deep)} else {wheel.stay(nil)}
        case .rest:
            guard let x = aimed else {return}
            if x.deep {run(x);wheel.pass();Feel.bump()} else {settle(always:true)}
        case .up:
            if let j = wheel.hotSub {pick(.ring(j))} else if let i = wheel.hot {pick(.main(i))}
            else if wheel.flick {withAnimation(.easeOut(duration:0.15)) {wheel.shut()}} else if middle {pick(.middle)}
            settle()
        case .lost:wheel.hot = nil;wheel.hotSub = nil;settle()
        }
    }
    // Makes room for the second ring, and stays there. Not under a finger that only passes.
    private func settle(always:Bool = false) {
        guard wheel.open,always || !wheel.down || wheel.flick,let i = wheel.sub,i<slices.count else {return}
        let s = WheelSpot(size,room,wheel.at,left),n = s.making(Fan(way(i,slices.count,left),slices[i].sub.count,s,left),room)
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
        if wheel.sub != sub {withAnimation(.easeOut(duration:0.15)) {wheel.sub = sub}}
        if wheel.hot != hot {wheel.hot = hot}
        if wheel.hotSub != ring {wheel.hotSub = ring}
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
        if let why = x.off {say(why);return}
        // Splitting and copying choose another shot, and that should not open the wheel again.
        wheel.own = true;Task {try? await Task.sleep(for:.milliseconds(60));wheel.own = false}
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
    private var knob:Knob? {knobs.first{$0.name==now && $0.value != nil} ?? knobs.first{$0.value != nil}}
    private var grouped:Bool {!groups.isEmpty && knob?.name==knobs.first?.name}
    private static let signs = ["Na cały film":"film","Zeruj":"arrow.counterclockwise","Na osobę":"person.crop.circle.badge.checkmark","Szukam…":"hourglass","Pokaż":"play","Tutaj":"pin","Do rytmu":"metronome","Słucham…":"ear","Wyłącz":"trash","Pisz":"pencil","Taki sam wszędzie":"square.on.square","Tak samo wszędzie":"square.on.square","Różny na wszystkich":"shuffle","Powolny najazd":"plus.viewfinder","Wycisz":"speaker.slash","Ścisz pod mową":"person.wave.2","Tylko do montażu":"headphones","Zmienna":"chart.line.uptrend.xyaxis","Płynne zwolnienie":"tortoise","Środek za obiektem":"scope","Złoty":"paintbrush","Łagodnie":"cloud"]
    private var ring:[Petal] {
        if grouped {return groups[min(group,groups.count-1)].all}
        return knobs.map{k in
            switch k.kind {
            case .flag(let on,let set):Petal(name:k.name,icon:Self.signs[k.name] ?? "checkmark",on:on) {set(!on)}
            case .act(let f):Petal(name:k.name.hasPrefix("Pierwsze ujęcie") ? "Idź do ujęcia 2":k.name,icon:k.name.hasPrefix("Czyść") ? "xmark":Self.signs[k.name] ?? "arrow.right",off:k.off ? "":nil,act:f)
            default:Petal(name:k.name,icon:k.icon,changed:k.changed,on:k.name==knob?.name,deep:true) {now = k.name}
            }
        }
    }
    private func inner(_ all:[Petal])->[Petal] {
        if grouped {return groups.enumerated().map{i,g in Petal(name:g.name,icon:g.icon,changed:g.all.contains{$0.on}) {group = i}}}
        guard let k = knob else {return all}
        if case .list(let names,_,let faces) = k.kind {
            let pictures = k.name==knobs.first?.name ? images:[]
            return names.enumerated().map{i,n in Petal(name:n,icon:"",image:pictures.indices.contains(i) ? pictures[i]:nil,face:faces.indices.contains(i) ? faces[i]:nil)}
        }
        return []
    }
    var body:some View {
        let base = WheelSpot(size,room,wheel.at,left,clear:clearOf),all = ring,k = knob,mid = inner(all),dial = k.map{if case .dial = $0.kind {true} else {false}} ?? false
        // With nothing to set, what can be done lies inside.
        let outer = k==nil ? []:all,mean = left ? -Double.pi*0.72:-Double.pi*0.28,fan = Fan(mean,outer.count,base,left)
        // The groups have rings of different length. The wheel stands where the longest fits, so it does not jump between them.
        let s = base.making(Fan(mean,max(outer.count,groups.map{$0.all.count}.max() ?? 0),base,left),room,up:clearOf==nil),v = turned?.v ?? tried ?? k?.value ?? 0
        let turning = dial && turned != nil
        let near:Int? = grouped ? group:k==nil ? {if case .main(let i) = hot {i} else {nil}}():Int(v.rounded())
        let ringHot:Int? = {if case .ring(let j) = hot,j<outer.count {j} else {nil}}()
        ZStack(alignment:.top) {
            Disc(s:s,left:left,clear:clear,inner:mid,outer:outer,fan:fan,knob:dial ? k:nil,value:dial ? v:0,title:grouped || k==nil ? title:k!.name,text:ringHot.map{outer[$0].name} ?? text(k,v),strong:ringHot==nil && dial && k!.usual.map{abs(snapped(k!,v)-$0)>0.0001} ?? false,back:"chevron.down",hot:near,hotSub:ringHot,turning:turning,charge:wheel.charge,tap:{pick($0)},nudge:nudge)
                .opacity(playing && !wheel.down ? 0.35:1)
                .position(x:s.x,y:s.y)
            if let n = k?.note,!grouped {Text(n).font(.caption.weight(.semibold)).foregroundStyle(Shade.head).padding(.horizontal,12).padding(.vertical,8).background(.black.opacity(0.75),in:Capsule()).padding(.top,54).allowsHitTesting(false)}
        }.frame(width:room.width,height:room.height,alignment:.topLeading)
        .animation(.easeOut(duration:0.15),value:turning)
        .onChange(of:tick) {if wheel.down {Feel.tick()}}
        .modifier(Seated(wheel:wheel,seat:Seat(s:s,fan:fan)) {touch($0,s,mid.count,fan,dial)})
        .onAppear {if let w = wheel.want {now = w;wheel.want = nil}}
    }
    private var tick:Int {
        if case .ring(let j) = hot {return 1000+j}
        guard let k = knob else {if case .main(let i) = hot {return i} else {return -1}}
        if grouped {return 2000+group}
        if case .dial(_,let r,_,_,_) = k.kind {return turned.map{Int(((snapped(k,$0.v)-r.lowerBound)/(r.upperBound-r.lowerBound)*40).rounded(.down))} ?? -1}
        return tried.map{Int($0)} ?? -1
    }
    private func text(_ k:Knob?,_ v:Double)->String {
        if grouped {let n = groups.flatMap{$0.all}.filter{$0.on}.count;return n==0 ? groups[min(group,groups.count-1)].name:"\(n) z \(Trick.most)"}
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
            reset();let h = Hit.at(CGPoint(x:p.x-s.x,y:p.y-s.y),s,n,fan,left,dial:dial)
            if case .dial(let a) = h {tapped = (p,a);hot = h} else {go(h,p,preview:false)}
        case .move(let p):
            let q = CGPoint(x:p.x-s.x,y:p.y-s.y),a = atan2(q.y,q.x)
            if let (o,_) = tapped {if hypot(p.x-o.x,p.y-o.y)<6 {return};tapped = nil;take(a)}
            if var t = turned {
                guard let k = knob,case .dial(_,let r,_,_,_) = k.kind else {turned = nil;return}
                if hypot(q.x,q.y)>22 {let was = t.v;t.v = min(r.upperBound,max(r.lowerBound,t.v+turn(a,t.angle)/span*(r.upperBound-r.lowerBound)));t.angle = a;turned = t;if snapped(k,t.v) != snapped(k,was) {k.live(snapped(k,t.v))}}
                wheel.stay("turn",p,time:0.8,slack:4);return
            }
            go(Hit.at(q,s,n,fan,left,dial:dial),p,preview:true)
        case .rest:rested()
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
    // The finger is over this.
    private func go(_ h:Hit,_ p:CGPoint,preview:Bool) {
        let old = hot;hot = h
        if case .dial(let a) = h {
            untry()
            if case .dial = old {} else if eager {loose = a}
            if let l = loose,abs(turn(a,l))>0.2 {take(a)} else {wheel.stay("dial",p)}
            return
        }
        loose = nil
        switch h {
        case .main(let i) where grouped:if i != group {withAnimation(.easeOut(duration:0.15)) {group = i}};wheel.stay(nil)
        case .main(let i):
            guard let k = knob else {wheel.stay(nil);return}
            if preview,tried ?? k.value != Double(i) {still();k.live(Double(i))}
            tried = Double(i)
            if k.value != Double(i) {wheel.stay("main \(i)",p,show:true)} else {wheel.stay(nil)}
        case .ring(let j):
            untry();let all = ring;guard j<all.count else {wheel.stay(nil);return}
            if old != h {all[j].live?()}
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
    private func untry() {if let t = tried,let k = knob,let v = k.value,t != v {k.live(v)};tried = nil}
    private func reset() {hot = nil;tried = nil;tapped = nil;loose = nil;turned = nil}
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
// Hides what would lie over the open wheel.
struct WheelAside<X:View>:View {
    @ObservedObject var wheel:WheelHand
    @ViewBuilder let x:()->X
    var body:some View {if !wheel.open {x()}}
}

// MARK: settings
struct MenuSettings:View {
    let done:()->Void
    @AppStorage("menuKind") private var kind = MenuKind.side
    @AppStorage("menuLeft") private var left = false
    @AppStorage("wheelSize") private var size = WheelSize.middle
    @AppStorage("assistantClear") private var clear = 0.35
    @AppStorage("panelsClear") private var glass = false
    @AppStorage("menuShake") private var shake = Buzz.middle
    @AppStorage("menuClick") private var click = Click.none
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {Text("Menu").font(.headline);Spacer();Button("Gotowe",action:done).fontWeight(.semibold).foregroundStyle(Shade.copper).frame(minHeight:44)}
            HStack(spacing:8) {
                ForEach(MenuKind.allCases,id:\.self) {k in
                    let on = k==kind
                    Button {kind = k} label:{
                        VStack(spacing:8) {Picture(kind:k,left:left).frame(width:44,height:66);Text(k.title).font(.subheadline.weight(.semibold))}
                            .frame(maxWidth:.infinity).padding(.vertical,10).background(on ? Shade.glow:Shade.card,in:RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(on ? Shade.copper:.clear,lineWidth:1.5)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
                }
            }
            if kind == .plain {row("Przezroczyste") {Choice(all:[(false,"Nie"),(true,"Tak")],now:glass) {glass = $0}}}
            else {
                row("Ręka") {Choice(all:[(true,"Lewa"),(false,"Prawa")],now:left) {left = $0}}
                if kind == .wheel {row("Wielkość") {Choice(all:WheelSize.allCases.map{($0,$0.title)},now:size) {size = $0}}}
                row("Przezroczystość") {HStack(spacing:8) {Slider(value:$clear,in:0...1).accessibilityLabel("Przezroczystość");Text(percent(clear)).font(.footnote.monospacedDigit()).foregroundStyle(Shade.gold).frame(width:42,alignment:.trailing)}}
                row("Wibracje") {Choice(all:Buzz.allCases.map{($0,$0.title)},now:shake) {shake = $0;Feel.bump()}}
                row("Dźwięk") {Choice(all:Click.allCases.map{($0,$0.title)},now:click) {click = $0;Feel.bump()}}
            }
            Spacer(minLength:0)
        }.padding(.horizontal,16).padding(.top,14).foregroundStyle(Shade.ink).presentationDetents([.height(kind == .plain ? 236:kind == .side ? 408:466)]).presentationBackground(Shade.ground).presentationBackgroundInteraction(.enabled)
    }
    private func row(_ n:String,@ViewBuilder _ x:()->some View)->some View {HStack(spacing:10) {Text(n).font(.subheadline).lineLimit(1).minimumScaleFactor(0.8).frame(width:112,alignment:.leading);x()}.frame(minHeight:44)}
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
                case .side:for i in 0..<5 {x.fill(Path(ellipseIn:CGRect(x:left ? 5:s.width-10,y:12+Double(i)*7,width:4.5,height:4.5)),with:.color(Shade.copper))}
                case .plain:for i in 0..<4 {x.fill(Path(ellipseIn:CGRect(x:7+Double(i)*8,y:s.height-11,width:5,height:5)),with:.color(Shade.copper))}
                }
            }.accessibilityHidden(true)
        }
    }
}
