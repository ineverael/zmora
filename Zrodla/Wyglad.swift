import SwiftUI
import Combine

// Neutral greys around the picture, copper only on small active parts. Blue is sound, gold is titles and changed values, coral is too loud.
extension Color {
    static let ground=Color(white:0.086)
    static let panel=Color(white:0.06)
    static let key=Color(white:0.17)
    static let line=Color(white:0.17)
    static let ink=Color(white:0.88)
    static let faint=Color(white:0.62)
    static let copper=Color(red:0.85,green:0.54,blue:0.36)
    static let copperDark=Color(red:0.67,green:0.36,blue:0.23)
    static let steel=Color(red:0.42,green:0.50,blue:0.58)
    static let steelLight=Color(red:0.66,green:0.74,blue:0.80)
    static let head=Color(red:1,green:0.86,blue:0.75)
    static let sound=Color(red:0.40,green:0.70,blue:0.93)
    static let soundDark=Color(red:0.24,green:0.47,blue:0.68)
    static let gold=Color(red:0.93,green:0.76,blue:0.38)
    static let coral=Color(red:0.96,green:0.42,blue:0.36)
    static let warn=Color(red:0.96,green:0.79,blue:0.30)
}
extension Font {
    static let small=Font.system(size:11)
}
extension View {
    // Sheets and extra windows do not inherit styles from the main window.
    func studioLook()->some View {
        Tongue(view:self).foregroundColor(.ink).buttonStyle(KeyStyle()).toggleStyle(LampStyle()).tint(.copper).preferredColorScheme(.dark)
    }
    func plate(_ pad:Double=10)->some View {
        padding(pad).background(RoundedRectangle(cornerRadius:6).fill(Color.panel)).overlay(RoundedRectangle(cornerRadius:6).stroke(Color.line,lineWidth:1))
    }
}
struct Rule:View {
    var vertical=false
    var body:some View {Rectangle().fill(Color.line).frame(width:vertical ? 1:nil,height:vertical ? nil:1)}
}
struct Heading:View {
    let text:String
    init(_ t:String){text=t}
    var body:some View {Text(text).textCase(.uppercase).font(.system(size:11,weight:.semibold)).tracking(1.4).lineLimit(1)}
}
struct KeyStyle:ButtonStyle {
    enum Tone {case plain,copper,steel}
    var tone=Tone.plain
    func makeBody(configuration c:Configuration)->some View {Face(c:c,tone:tone)}
    struct Face:View {
        let c:ButtonStyle.Configuration
        let tone:Tone
        @Environment(\.isEnabled) private var enabled
        @Environment(\.controlSize) private var size
        @State private var over=false
        private var fill:[Color] {
            switch tone {
            case .copper:return [.copper,.copperDark]
            case .steel:return [Color(red:0.50,green:0.59,blue:0.67),.steel]
            case .plain:return [Color(white:over ? 0.25:0.20),Color(white:over ? 0.20:0.155)]
            }
        }
        var body:some View {
            let small=size == .small || size == .mini
            c.label.font(.system(size:small ? 11:12,weight:tone == .plain ? .medium:.semibold)).lineLimit(1)
                .foregroundColor(tone == .plain ? .ink:Color(white:0.05))
                .padding(.horizontal,small ? 7:10).padding(.vertical,small ? 3.5:5.5)
                .background(RoundedRectangle(cornerRadius:4).fill(LinearGradient(colors:fill,startPoint:.top,endPoint:.bottom)))
                .overlay(RoundedRectangle(cornerRadius:4).stroke(Color.black.opacity(0.8),lineWidth:1))
                .brightness(c.isPressed ? -0.08:(over && tone != .plain ? 0.05:0))
                .opacity(enabled ? 1:0.38).contentShape(Rectangle()).onHover{over=$0 && enabled}
        }
    }
}
struct LampStyle:ToggleStyle {
    func makeBody(configuration c:Configuration)->some View {
        Button{c.isOn.toggle()} label:{
            HStack(spacing:7) {
                Capsule().fill(c.isOn ? LinearGradient(colors:[.copper,.copperDark],startPoint:.leading,endPoint:.trailing):LinearGradient(colors:[Color(white:0.2)],startPoint:.leading,endPoint:.trailing))
                    .frame(width:22,height:10).overlay(Capsule().stroke(Color.black,lineWidth:1)).shadow(color:.copper.opacity(c.isOn ? 0.5:0),radius:4)
                c.label
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(c.isOn ? .isSelected:[])
    }
}
struct Segments<T:Hashable>:View {
    @Binding var selection:T
    let items:[(T,String)]
    @Environment(\.controlSize) private var size
    var widest=118.0
    init(_ s:Binding<T>,_ i:[(T,String)],widest:Double=118){_selection=s;items=i;self.widest=widest}
    var body:some View {
        HStack(spacing:4) {
            ForEach(items,id:\.0){v,name in
                Button{selection=v} label:{Text(name).frame(maxWidth:.infinity)}
                    .buttonStyle(KeyStyle(tone:v==selection ? (size == .small ? .steel:.copper):.plain)).accessibilityAddTraits(v==selection ? .isSelected:[])
            }
        }.frame(maxWidth:Double(items.count)*widest)
    }
}
// A thin fader. Clicking anywhere moves it there.
struct Fader:View {
    @Binding var value:Double
    let range:ClosedRange<Double>
    var centre=false
    var ended:(()->Void)?
    @Environment(\.isEnabled) private var enabled
    var body:some View {
        GeometryReader {g in
            let w=max(1,g.size.width-8),span=max(range.upperBound-range.lowerBound,0.000001)
            let f=min(1,max(0,(value-range.lowerBound)/span)),x=f*w+4,mid=w/2+4
            let long:Double=centre ? abs(x-mid):x,from:Double=centre ? min(x,mid):0
            ZStack(alignment:.leading) {
                Capsule().fill(Color.black).frame(height:4)
                Capsule().fill(Color.copper).frame(width:long,height:2).offset(x:from)
                RoundedRectangle(cornerRadius:2).fill(LinearGradient(colors:[Color(white:0.62),Color(white:0.36)],startPoint:.top,endPoint:.bottom))
                    .overlay(Rectangle().fill(Color.black.opacity(0.7)).frame(width:1))
                    .overlay(RoundedRectangle(cornerRadius:2).stroke(Color.black,lineWidth:1)).frame(width:8,height:15).offset(x:x-4)
            }.frame(maxHeight:.infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0)
                .onChanged{d in value=range.lowerBound+min(1,max(0,(d.location.x-4)/w))*span}
                .onEnded{_ in ended?()})
        }.frame(height:18).opacity(enabled ? 1:0.4)
        .accessibilityRepresentation{Slider(value:$value,in:range){if !$0 {ended?()}}}
    }
}
// While a number is typed, single-key shortcuts (Delete, I, O, Space) must not touch the montage.
@MainActor final class Typing:ObservableObject {
    static let shared=Typing()
    @Published var on=false
    // Asks the open field to keep its number and close.
    let leave=PassthroughSubject<Void,Never>()
}
// The mouse wheel over a knob. One monitor serves all of them.
@MainActor final class KnobWheel {
    static let shared=KnobWheel()
    // A part of the range to add, or nil when the turning is over.
    let turn=PassthroughSubject<(id:UUID,by:Double?),Never>()
    private var spin=Spin(),watch:Any?,late:DispatchWorkItem?,held:UUID?
    func enter(_ id:UUID) {
        if watch==nil {watch=NSEvent.addLocalMonitorForEvents(matching:.scrollWheel){e in var mine=false;MainActor.assume{mine=KnobWheel.shared.take(e)};return mine ? nil:e}}
        spin.enter(id,at:ProcessInfo.processInfo.systemUptime)
    }
    func leave(_ id:UUID) {spin.leave(id);if held==id {finish()}}
    func ready(_ id:UUID)->Bool {spin.ready(at:ProcessInfo.processInfo.systemUptime,mouse:NSEvent.mouseLocation)==id}
    private func take(_ e:NSEvent)->Bool {
        guard e.window?.attachedSheet==nil else {return false}
        let beat:Spin.Beat = !e.momentumPhase.isEmpty ? .glide:(e.phase.isEmpty ? .notch:(e.phase.contains(.began) || e.phase.contains(.mayBegin) ? .began:.going))
        switch spin.take(beat,at:ProcessInfo.processInfo.systemUptime,mouse:NSEvent.mouseLocation) {
        case .panel:return false
        case .nobody:return true
        case .knob(let id):
            // With Shift a wheel reports the sideways direction.
            let slow=e.modifierFlags.contains(.shift),d=e.scrollingDeltaY==0 && slow ? e.scrollingDeltaX:e.scrollingDeltaY
            if d != 0 {held=id;turn.send((id,Spin.step(d,precise:e.hasPreciseScrollingDeltas,inverted:e.isDirectionInvertedFromDevice,slow:slow)))}
            // The whole turn is one edit, so one undo.
            late?.cancel();let w=DispatchWorkItem{MainActor.assume{KnobWheel.shared.finish()}};late=w
            DispatchQueue.main.asyncAfter(deadline:.now()+0.4,execute:w);return true
        }
    }
    private func finish() {late?.cancel();late=nil;if let h=held {held=nil;turn.send((h,nil))}}
}
// A knob that edits once, when released. Double-click restores the default, clicking the number lets you type it.
struct Dial:View {
    let title:String
    let value:Double
    let range:ClosedRange<Double>
    var standard=0.0
    var scale=1.0
    var log=false
    var format:(Double)->String={String(format:"%.2f",$0)}
    var live:((Double)->Void)?
    let commit:(Double)->Void
    @State private var draft:Double?
    @State private var last:CGSize?
    @State private var place=0.0
    @State private var typed:String?
    @State private var id=UUID()
    @State private var hot=false
    @State private var inside=false
    @FocusState private var focus:Bool
    @Environment(\.isEnabled) private var enabled
    static let turn=2.36
    private var now:Double {draft ?? value}
    private func part(_ v:Double)->Double {
        let x=min(range.upperBound,max(range.lowerBound,v))
        if log {return Foundation.log(x/range.lowerBound)/Foundation.log(range.upperBound/range.lowerBound)}
        return (x-range.lowerBound)/(range.upperBound-range.lowerBound)
    }
    private func whole(_ p:Double)->Double {
        log ? range.lowerBound*pow(range.upperBound/range.lowerBound,p):range.lowerBound+p*(range.upperBound-range.lowerBound)
    }
    // Accepts "1,5", "150%", "0.5 s".
    static func number(_ s:String,scale:Double,range:ClosedRange<Double>)->Double? {
        let t=s.replacingOccurrences(of:",",with:".").replacingOccurrences(of:"−",with:"-").filter{"0123456789.-+".contains($0)}
        guard let v=Double(t),v.isFinite else {return nil}
        return min(range.upperBound,max(range.lowerBound,v/scale))
    }
    var body:some View {
        VStack(spacing:2){
            face.frame(width:48,height:48).contentShape(Circle())
                .onContinuousHover{h in
                    guard case .active=h,enabled else {away();return}
                    if !inside {inside=true;KnobWheel.shared.enter(id)}
                    if !hot {light()}
                }
                .gesture(DragGesture(minimumDistance:1).onChanged{d in
                    if last==nil {last = .zero;place=part(value)}
                    let was=last ?? .zero
                    // Shift moves four times slower.
                    let step=((d.translation.width-was.width)-(d.translation.height-was.height))/(NSEvent.modifierFlags.contains(.shift) ? 720:180)
                    last=d.translation;place=min(1,max(0,place+step))
                    draft=whole(place);live?(whole(place))
                }.onEnded{_ in last=nil;if let d=draft {draft=nil;commit(d)}})
                .onTapGesture(count:2){draft=nil;commit(standard)}
                .help(tr("Przeciągnij w górę lub w dół. Shift spowalnia. Dwuklik przywraca ustawienie domyślne. Zatrzymaj kursor na pokrętle, aby kręcić kółkiem lub gładzikiem myszy."))
            Text(title).font(.small).lineLimit(1).minimumScaleFactor(0.8)
            // A closing field writes its text once more. That must not open it again.
            if typed != nil {
                TextField("",text:Binding(get:{typed ?? ""},set:{if typed != nil {typed=$0}})).textFieldStyle(.plain).multilineTextAlignment(.center)
                    .font(.small.monospacedDigit()).frame(height:16).background(Color.black).focused($focus)
                    .onSubmit{finish(true)}.onExitCommand{finish(false)}
                    .onChange(of:focus){if !$0 {finish(true)}}
                    .onAppear{DispatchQueue.main.async{focus=true}}
            } else {
                Text(format(now)).font(.small.monospacedDigit()).foregroundColor(value==standard && draft==nil ? .faint:.gold).frame(height:16)
                    .frame(maxWidth:.infinity).contentShape(Rectangle())
                    .onTapGesture{if enabled {typed=String(format:"%g",(value*scale*100).rounded()/100);Typing.shared.on=true}}
                    .help(tr("Kliknij, aby wpisać wartość"))
            }
        }.frame(maxWidth:.infinity).opacity(enabled ? 1:0.4)
        .onChange(of:enabled){if !$0 {finish(false);away()}}
        .onDisappear{finish(false);away()}
        .onReceive(KnobWheel.shared.turn){m in
            guard m.id==id,typed==nil,last==nil else {return}
            guard let by=m.by else {if let d=draft {draft=nil;if d != value {commit(d)}};return}
            if draft==nil {place=part(value)}
            place=min(1,max(0,place+by));draft=whole(place);live?(whole(place))
        }
        .onReceive(Typing.shared.leave){finish(true)}
        .accessibilityElement(children:.ignore).accessibilityLabel(title).accessibilityValue(format(now))
        .accessibilityAdjustableAction{d in
            let p=min(1,max(0,part(value)+(d == .increment ? 0.05:-0.05)));commit(whole(p))
        }
    }
    // The ring shows that the wheel turns this knob now.
    private func light() {
        DispatchQueue.main.asyncAfter(deadline:.now()+Spin.rest+0.02){if inside {hot=KnobWheel.shared.ready(id)}}
    }
    @MainActor private func away() {inside=false;hot=false;KnobWheel.shared.leave(id)}
    @MainActor private func finish(_ keep:Bool) {
        guard let t=typed else {return}
        typed=nil;Typing.shared.on=false
        if keep,let v=Dial.number(t,scale:scale,range:range) {commit(v)}
    }
    private var face:some View {
        Canvas {ctx,size in
            let c=CGPoint(x:size.width/2,y:size.height/2),p=part(now),zero=part(standard)
            func spot(_ f:Double,_ r:Double)->CGPoint {let a=(f*2-1)*Dial.turn;return CGPoint(x:c.x+r*sin(a),y:c.y-r*cos(a))}
            for i in 0...24 {
                let f=Double(i)/24,q=spot(f,21.5)
                let on=p>=zero ? f>=zero-0.001 && f<=p+0.001 : f<=zero+0.001 && f>=p-0.001
                ctx.fill(Path(ellipseIn:CGRect(x:q.x-1.2,y:q.y-1.2,width:2.4,height:2.4)),with:.color(on ? .copper:Color(white:0.3)))
            }
            let r=16.0,body=Path(ellipseIn:CGRect(x:c.x-r,y:c.y-r,width:2*r,height:2*r))
            ctx.fill(body,with:.linearGradient(Gradient(colors:[Color(white:0.24),Color(white:0.12)]),startPoint:CGPoint(x:c.x,y:c.y-r),endPoint:CGPoint(x:c.x,y:c.y+r)))
            ctx.stroke(body,with:.color(hot ? .copper:.black),lineWidth:1.5)
            var needle=Path();needle.move(to:spot(p,6));needle.addLine(to:spot(p,14))
            ctx.stroke(needle,with:.color(Color(white:0.93)),style:StrokeStyle(lineWidth:2.5,lineCap:.round))
        }
    }
}
// Peak meter of the montage under the playhead.
@MainActor final class MeterModel:ObservableObject {
    @Published var shown=SIMD2<Double>(-60,-60)
    @Published var over=false
    private var peaks:[String:[SIMD2<Float>]]=[:]
    private var was=false
    static func paths(_ p:Project)->Set<String> {Set((p.clips+p.layers.map{$0.clip}).filter{!$0.muted}.map{$0.path})}
    func load(_ paths:Set<String>) async {
        peaks=peaks.filter{paths.contains($0.key)}
        for path in paths where peaks[path]==nil {
            if let p=try? await Waves.shared.stereo(path) {
                if Task.isCancelled {return}
                peaks[path]=p
            }
        }
    }
    func tick(_ s:Studio) {
        if s.playing && !was {over=false}
        was=s.playing
        var next=shown
        let v=s.playing ? Meter.level(s.project,s.position,peaks):.zero
        for i in 0..<2 {
            let db=v[i]>0.001 ? 20*log10(v[i]):-60
            next[i]=max(db,max(-60,shown[i]-1.6))
            if db>0.05 {over=true}
        }
        if next != shown {shown=next}
    }
}
struct MeterView:View {
    let s:Studio
    @StateObject private var m=MeterModel()
    private let low = -48.0,high=6.0
    let paths:Set<String>
    var body:some View {
        VStack(spacing:5) {
            Circle().fill(m.over ? Color.coral:Color(white:0.2)).frame(width:7,height:7).shadow(color:.red.opacity(m.over ? 0.8:0),radius:4)
                .onTapGesture{m.over=false}
            Canvas {ctx,size in
                func y(_ db:Double)->Double {size.height*(1-min(1,max(0,(db-low)/(high-low))))}
                for i in 0..<2 {
                    let x=2+Double(i)*8,h=y(m.shown[i])
                    ctx.fill(Path(CGRect(x:x,y:0,width:6,height:size.height)),with:.color(.black))
                    for (a,b,c) in [(low,-12.0,Color.soundDark),(-12.0,-3.0,Color.sound),(-3.0,high,Color.coral)] {
                        let top=max(h,y(b)),bottom=y(a)
                        if bottom>top {ctx.fill(Path(CGRect(x:x,y:top,width:6,height:bottom-top)),with:.color(c))}
                    }
                }
                for db in [6.0,0,-6,-12,-24,-36,-48] {
                    let t=ctx.resolve(Text(db>0 ? "+6":String(Int(db))).font(.system(size:9)).foregroundColor(db==0 ? .ink:.faint))
                    ctx.draw(t,at:CGPoint(x:21,y:min(size.height-6,max(6,y(db)))),anchor:.leading)
                }
            }
            Text("dB").font(.system(size:10)).foregroundColor(.faint)
        }.padding(.vertical,8).frame(width:44).background(Color.panel)
        .help(tr("Szczyt głośności lewego i prawego kanału podczas odtwarzania. Czerwona lampka: przesterowanie."))
        .task(id:paths){await m.load(paths)}
        .onReceive(Timer.publish(every:0.05,on:.main,in:.common).autoconnect()){_ in m.tick(s)}
        .accessibilityElement(children:.ignore).accessibilityLabel(m.over ? tr("Miernik głośności, przesterowanie"):tr("Miernik głośności"))
    }
}
