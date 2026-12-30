import SwiftUI
import AVFoundation

// One slider with its name and value. A tap on the value, or two on the name, brings back the usual one.
struct Dial:View {
    let name:String,value:Double,range:ClosedRange<Double>
    var usual = 0.0
    let text:(Double)->String
    var live:(Double)->Void = {_ in}
    let done:(Double)->Void
    @State private var held:Double?
    @State private var down = false
    @State private var late:Task<Void,Never>?
    // The slider may tell its last value after the finger is up, and it does not always tell that the finger is up.
    // So a moment of quiet decides, a longer one when the finger may still be there.
    private func settle(_ wait:Int) {
        late?.cancel()
        late = Task {
            try? await Task.sleep(for:.milliseconds(wait))
            if !Task.isCancelled,let h = held {held = nil;done(h)}
        }
    }
    var body:some View {
        let v = held ?? value
        HStack(spacing:10) {
            Text(trName(name)).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8).frame(width:84,alignment:.leading).contentShape(Rectangle()).onTapGesture(count:2) {done(usual)}
            Slider(value:Binding(get:{min(range.upperBound,max(range.lowerBound,v))},set:{held = $0;live($0);settle(down ? 450:250)}),in:range) {down = $0;if !$0 {settle(60)}}.accessibilityLabel(trName(name)).accessibilityValue(text(v))
            Text(text(v)).font(.footnote.monospacedDigit()).foregroundStyle(abs(v-usual)>0.0001 ? Shade.gold:Shade.faint).frame(width:52,height:34,alignment:.trailing).contentShape(Rectangle())
                .onTapGesture {late?.cancel();held = nil;done(usual)}.accessibilityHidden(true)
        }.frame(height:34)
    }
}
// Two to four choices beside each other.
struct Choice<X:Hashable>:View {
    let all:[(X,String)],now:X?
    var lines = 1
    let pick:(X)->Void
    var body:some View {
        HStack(spacing:6) {
            ForEach(all,id:\.0) {x,n in
                let on = x==now
                Button {pick(x)} label:{Text(trName(n)).font(.subheadline.weight(.semibold)).lineLimit(lines).multilineTextAlignment(.center).minimumScaleFactor(0.7).padding(.horizontal,4).frame(maxWidth:.infinity,minHeight:lines>1 ? 48:32).background(on ? Shade.glow:Shade.card,in:RoundedRectangle(cornerRadius:10)).overlay(RoundedRectangle(cornerRadius:10).stroke(on ? Shade.copper:.clear,lineWidth:1.5)).contentShape(Rectangle())}
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
            }
        }
    }
}
// Parts of one panel. They look different from choices, because nothing in the film changes with them.
struct Tabs<X:Hashable>:View {
    let all:[(X,String)],now:X,pick:(X)->Void
    var body:some View {
        HStack(spacing:0) {
            ForEach(all,id:\.0) {x,n in
                let on = x==now
                Button {pick(x)} label:{Text(trName(n)).font(.subheadline.weight(.semibold)).foregroundStyle(on ? Shade.copper:Shade.ink).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal,4).frame(maxWidth:.infinity,minHeight:28).background {if on {RoundedRectangle(cornerRadius:8).fill(Shade.tab).shadow(color:.black.opacity(0.1),radius:2,y:1)}}.padding(2).contentShape(Rectangle())}
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
            }
        }.background(Shade.ink.opacity(0.08),in:RoundedRectangle(cornerRadius:10))
    }
}
struct Switch:View {
    let name:String,hint:String?,on:Bool,set:(Bool)->Void
    var body:some View {
        Toggle(isOn:Binding(get:{on},set:set)) {VStack(alignment:.leading,spacing:2) {Text(trName(name)).font(.subheadline);if let hint {Text(trName(hint)).font(.caption).foregroundStyle(Shade.faint)}}}.tint(Shade.fire).frame(minHeight:36)
    }
}
// A small switch that fits beside others.
struct Flag:View {
    let name:String,on:Bool,set:(Bool)->Void
    init(_ name:String,_ on:Bool,_ set:@escaping (Bool)->Void) {self.name = name;self.on = on;self.set = set}
    var body:some View {
        Button {set(!on)} label:{
            HStack(spacing:6) {Image(systemName:on ? "checkmark.circle.fill":"circle").font(.system(size:16)).foregroundStyle(on ? Shade.copper:Shade.faint);Text(trName(name)).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)}
                .padding(.horizontal,8).frame(maxWidth:.infinity,minHeight:32).background(on ? Shade.glow:Shade.card,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? [.isToggle,.isSelected]:.isToggle)
    }
}
extension Montage.Panel {
    var short:String {switch self {case .frame:"Kadr";case .steady:"Stabilizacja";case .split:"Podział";case .follow:"Śledzenie";case .effects:"Efekty";case .erase:"Usuń obiekt";case .speed:"Prędkość";case .blur:"Rozmycie";default:""}}
}
// Held, it shows the film without the changes. A tap divides the picture in half.
private struct PeekButton:View {
    @ObservedObject var m:Montage
    @State private var since:Date?
    @State private var was = GradeTable.Compare.graded
    var body:some View {
        Image(systemName:"square.split.2x1").font(.system(size:16,weight:.medium)).foregroundStyle(m.compare == .graded ? Shade.ink:Shade.copper).frame(width:40,height:44).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged {_ in if since==nil {since = Date();was = m.compare;m.compare = .original}}.onEnded {_ in
                let quick = since.map{Date().timeIntervalSince($0)<0.3} ?? false;since = nil;m.compare = quick ? (was == .split ? .graded:.split):was
            })
            .accessibilityElement().accessibilityLabel(tr("Porównaj z oryginałem")).accessibilityValue(tr(m.compare == .split ? "Pół na pół":m.compare == .original ? "Przed":"Po")).accessibilityAddTraits(.isButton).accessibilityAction {m.compare = m.compare == .graded ? .split:.graded}
    }
}
func percent(_ v:Double)->String {"\(Int((v*100).rounded()))%"}
func seconds(_ v:Double)->String {Say.number(v)+" s"}

struct PanelView:View {
    @ObservedObject var m:Montage
    let panel:Montage.Panel
    var over = false        // lies over the timeline and lets it through
    let swap:()->Void
    // Frosted glass: what lies under is only felt, so everything on it can be read.
    @AppStorage("assistantClear") private var clear = 0.35
    // Tools of a shot, side by side. A group opens where it was left.
    enum Group:Hashable,CaseIterable {
        case frame,colour,effects,join,tempo,sound
        @MainActor static var last:[Group:Montage.Panel] = [:]
        var all:[Montage.Panel] {switch self {case .frame:[.frame,.steady,.split,.follow];case .colour:[.colour];case .effects:[.effects,.erase];case .join:[.join];case .tempo:[.speed,.blur];case .sound:[.sound]}}
        var name:String {switch self {case .frame:"Kadr";case .colour:"Kolor";case .effects:"Efekty";case .join:"Przejście";case .tempo:"Tempo";case .sound:"Dźwięk"}}
        static func of(_ p:Montage.Panel)->Group? {p == .still ? .frame:allCases.first{$0.all.contains(p)}}
    }
    private var still:Bool {m.pick.map{m.project.clips[$0].still} ?? false}
    // A photo has no sound and no speed.
    private var groups:[Group] {still ? [.frame,.colour,.effects,.join]:Group.allCases}
    private func turn(_ p:Montage.Panel) {
        guard p != panel else {return}
        if let g = Group.of(p) {Group.last[g] = p}
        // The place in the film stays, only the tool changes.
        m.closePanel();m.open(p)
    }
    private func tab(_ g:Group,_ on:Bool)->some View {
        Button {guard !on else {return};turn(still ? (g == .frame ? .still:g.all[0]):Group.last[g] ?? g.all[0])} label:{
            Text(g == .tempo ? tr("Tempo",en:"Speed"):trName(g.name)).font(.subheadline.weight(.semibold)).foregroundStyle(on ? Shade.copper:Shade.faint).fixedSize().padding(.horizontal,8).frame(height:44)
                .overlay(alignment:.bottom) {if on {Capsule().fill(Shade.fire).frame(height:2).padding(.horizontal,8).padding(.bottom,7)}}.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
    }
    // One height for all tools, so neither the panel nor the film jumps when they change. What is longer goes up and down inside.
    static let height = 316.0
    // Under a split screen the shot cannot be seen, so nothing can be pointed at.
    private func covered(_ i:Int)->Bool {!m.project.panes(over:m.project.clips[i]).isEmpty}
    private var hidden:some View {Text(tr("To ujęcie zakrywa podział ekranu. Najpierw usuń podział, potem zaznacz obiekt.")).font(.subheadline).foregroundStyle(Shade.copper)}
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:0) {
                if let g = Group.of(panel),m.pick != nil {
                    ScrollViewReader {bar in
                        ScrollView(.horizontal) {HStack(spacing:0) {ForEach(groups,id:\.self) {tab($0,$0==g).id($0)}}}.scrollIndicators(.hidden)
                            .onAppear {bar.scrollTo(g,anchor:.center)}.onChange(of:panel) {withAnimation {bar.scrollTo(g,anchor:.center)}}
                    }
                    if [.colour,.effects].contains(panel) {PeekButton(m:m)}
                } else if panel == .title,!m.typing,let i = m.titled {
                    // The words are written on the film itself.
                    let t = m.project.titles[i]
                    Button {m.writing = t.id} label:{HStack {Text(verbatim:t.text).lineLimit(1);Spacer(minLength:4);Image(systemName:"pencil").foregroundStyle(Shade.copper)}.font(.subheadline.weight(.medium)).padding(.horizontal,12).frame(height:32).background(Shade.card,in:RoundedRectangle(cornerRadius:10)).overlay(RoundedRectangle(cornerRadius:10).stroke(Shade.line,lineWidth:1)).frame(height:44).contentShape(Rectangle())}.buttonStyle(.plain).padding(.leading,8).accessibilityLabel(tr("Zmień tekst")).accessibilityValue(t.text)
                } else {Text(trName(title)).font(.headline).padding(.leading,8);Spacer()}
                if [.title,.bars].contains(panel),!m.typing {Button {m.remove()} label:{Image(systemName:"trash").font(.system(size:15,weight:.medium)).frame(width:38,height:44).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(tr("Usuń"))}
                if m.typing {Button(tr("Gotowe")) {UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)}.fontWeight(.semibold).foregroundStyle(Shade.copper).frame(minWidth:70,minHeight:44)}
                else {Button {close()} label:{Image(systemName:"checkmark").font(.system(size:16,weight:.semibold)).foregroundStyle(Shade.copper).frame(width:44,height:44).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(tr("Gotowe"))}
            }.padding(.horizontal,6).frame(height:44).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:12).onEnded {d in if d.translation.height>30,abs(d.translation.width)<40 {close()}},isEnabled:over)
            if let g = Group.of(panel),!still,g.all.count>1,m.pick != nil {
                Tabs(all:g.all.map{($0,$0.short)},now:panel) {turn($0)}.padding(.horizontal,over ? 10:16).padding(.bottom,6)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:6) {
                    switch panel {
                    case .frame:if let i = m.pick {FramePanel(m:m,clip:m.project.clips[i])}
                    case .sound:if let i = m.pick {SoundPanel(m:m,clip:m.project.clips[i])}
                    case .music:if let k = m.song {SongPanel(m:m,layer:m.project.layers[k],swap:swap)}
                    case .colour:if let i = m.pick {ColourPanel(m:m,clip:m.project.clips[i])}
                    case .effects:if let i = m.pick {EffectsPanel(m:m,clip:m.project.clips[i])}
                    case .blur:if let i = m.pick {BlurPanel(m:m,clip:m.project.clips[i])}
                    case .speed:if let i = m.pick {SpeedPanel(m:m,clip:m.project.clips[i])}
                    case .join:if let i = m.pick {JoinPanel(m:m,clip:m.project.clips[i])}
                    case .steady:if let i = m.pick {SteadyPanel(m:m,clip:m.project.clips[i])}
                    case .split:if let i = m.pick {SplitPanel(m:m,clip:m.project.clips[i])}
                    case .follow:if let i = m.pick {if covered(i) {hidden} else {FollowPanel(m:m,clip:m.project.clips[i])}}
                    case .erase:if let i = m.pick {if covered(i) {hidden} else {ErasePanel(m:m,r:m.rubber,clip:m.project.clips[i])}}
                    case .title:if let i = m.titled {TitlePanel(m:m,title:m.project.titles[i]).id(m.project.titles[i].id)}
                    case .bars:if let i = m.barred {BarsPanel(m:m,bars:m.project.bars[i])}
                    case .beat:BeatPanel(m:m,head:m.head)
                    case .still:if let i = m.pick {StillPanel(m:m,clip:m.project.clips[i])}
                    }
                }.padding(.horizontal,over ? 10:16).padding(.top,1).padding(.bottom,6)
            }.scrollBounceBehavior(.basedOnSize).frame(maxHeight:m.typing ? 0:.infinity)
        }.frame(height:m.typing ? nil:Self.height,alignment:.top)
        .background {
            if over {let s = UnevenRoundedRectangle(topLeadingRadius:18,topTrailingRadius:18);s.fill(.thinMaterial).overlay {s.fill(Shade.ground.opacity(0.88-0.4*clear))}.overlay {s.stroke(Shade.edge,lineWidth:1)}.ignoresSafeArea(edges:.bottom)}
            else {Shade.ground.overlay(alignment:.top) {Rectangle().fill(Shade.line).frame(height:1)}}
        }.contentShape(Rectangle())
    }
    private func close() {
        if m.typing {UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)}
        withAnimation(.easeOut(duration:0.22)) {m.closePanel()}
    }
    private var title:String {switch panel {case .still:"Ruch zdjęcia";case .frame:"Kadr";case .sound:"Dźwięk ujęcia";case .music:"Muzyka";case .colour:"Kolor";case .effects:"Efekty";case .blur:"Rozmycie ruchu";case .speed:"Prędkość";case .join:"Przejście";case .steady:"Stabilizacja";case .split:"Podział ekranu";case .follow:"Śledzenie";case .erase:"Usuń obiekt";case .title:"Napis";case .bars:"Pasy kinowe";case .beat:"Cięcia do rytmu"}}
}

// MARK: frame
extension Clip {
    static let approach = 1.15      // how much closer a slow approach comes
    mutating func reframe(_ f:Framing,_ format:Format) {
        setFraming(f,format)
        if ends[format.rawValue] != nil {ends[format.rawValue] = Clip.nearer(f)}
    }
    static func nearer(_ f:Framing)->Framing {var e = f;e.zoom = min(4,f.zoom*approach);return e}
}
private struct FramePanel:View {
    @ObservedObject var m:Montage
    let clip:Clip
    @State private var seeking = false
    var body:some View {
        let format = m.project.format,f = clip.framing(format)
        Choice(all:[(true,"Wypełnij"),(false,"Cały obraz")],now:f.fills(format.size)) {v in var n = f;n.fit = v ? .fill:.whole;m.edit {$0.reframe(n,format)}}
        Dial(name:"Powiększenie",value:f.zoom,range:1...4,usual:1,text:{Say.number($0,2)+"×"},live:{v in var n = f;n.zoom = v;m.liveEdit {$0.reframe(n,format)}}) {v in var n = f;n.zoom = v;m.edit {$0.reframe(n,format)}}
        HStack(spacing:8) {
            Button(seeking ? tr("Szukam…"):tr("Na osobę")) {seeking = true;Task {await m.aim();seeking = false}}.buttonStyle(Key(height:32)).disabled(seeking)
            Button(tr("Zeruj")) {m.edit {$0.setFraming(Framing(),format);$0.ends[format.rawValue] = nil}}.buttonStyle(Key(height:32)).disabled(f==Framing() && clip.ends[format.rawValue]==nil)
        }
        Flag("Powolny najazd",clip.ends[format.rawValue] != nil) {on in m.edit {$0.ends[format.rawValue] = on ? Clip.nearer(f):nil}}
    }
}
extension Montage {
    // Puts a person, or whatever is most visible, in the middle of the frame.
    func aim() async {
        guard let i = pick else {return}
        let c = project.clips[i],mid = try? await Task.detached {try await Focus.middle(of:c)}.value,size = try? await MediaCache.shared.get(c.path).upright
        guard let mid,let size else {problem = tr("Nie znaleziono osoby ani wyraźnego obiektu.");return}
        guard chosen==c.id else {return}
        let format = project.format;edit {$0.reframe($0.framing(format).centred(mid,size,format.size),format)}
    }
}
// Lies over the preview while the frame is being set.
struct FrameTouch:View {
    @ObservedObject var m:Montage
    @State private var base:Framing?
    @State private var shift = CGSize.zero
    @State private var grow = 1.0
    @State private var touching = 0
    @State private var picture = CGSize.zero
    var body:some View {
        GeometryReader {g in
            Color.clear.contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:3).onChanged {start(1);shift = $0.translation;show(g.size)}.onEnded {_ in stop(1,g.size)}
                    .simultaneously(with:MagnifyGesture().onChanged {start(2);grow = $0.magnification;show(g.size)}.onEnded {_ in stop(2,g.size)}))
        }
        .task(id:m.pick.map{m.project.clips[$0].path}) {if let i = m.pick {picture = (try? await MediaCache.shared.get(m.project.clips[i].path).upright) ?? .zero}}
        .accessibilityHidden(true)
    }
    private func start(_ bit:Int) {
        if base==nil,let i = m.pick {m.pause();base = m.project.clips[i].framing(m.project.format);shift = .zero;grow = 1}
        touching |= bit
    }
    private func moved(_ room:CGSize)->Framing? {
        guard var f = base,picture.width>0 else {return nil}
        let frame = m.project.format.size,k = min(room.width/frame.width,room.height/frame.height)
        f.zoom = min(4,max(1,f.zoom*grow))
        let r = f.place(picture,frame),x = (r.width-frame.width)*k,y = (r.height-frame.height)*k
        if x>1 {f.x = min(1,max(0,f.x-shift.width/x))};if y>1 {f.y = min(1,max(0,f.y-shift.height/y))}
        return f
    }
    private func show(_ room:CGSize) {let format = m.project.format;if let f = moved(room) {m.liveEdit {$0.reframe(f,format)}}}
    private func stop(_ bit:Int,_ room:CGSize) {
        touching &= ~bit;guard touching==0 else {return}
        let format = m.project.format;if let f = moved(room) {m.edit {$0.reframe(f,format)}}
        base = nil
    }
}

// MARK: sound
private struct SoundPanel:View {
    @ObservedObject var m:Montage
    let clip:Clip
    @State private var silent = false
    var body:some View {
        Group {
            if silent {Text(tr("To nagranie nie ma dźwięku.")).font(.subheadline).foregroundStyle(Shade.faint)}
            Dial(name:"Głośność",value:clip.volume,range:0...2,usual:1,text:percent) {v in m.edit {$0.volume = v;$0.muted = false}}
            Dial(name:"Narastanie",value:clip.fadeIn,range:0...min(3,max(0.1,clip.length)),text:seconds) {v in m.edit {$0.fadeIn = v}}
            Dial(name:"Zanikanie",value:clip.fadeOut,range:0...min(3,max(0.1,clip.length)),text:seconds) {v in m.edit {$0.fadeOut = v}}
            Dial(name:"Usuń wiatr",value:clip.wind,range:0...1,text:percent) {v in m.edit {$0.wind = (v*10).rounded()/10}}
            HStack(spacing:6) {
                Flag("Wycisz",clip.muted) {on in m.edit {$0.muted = on}}
                Button(tr("Na cały film")) {let c = clip;m.edit(all:true) {$0.volume = c.volume;$0.muted = c.muted}}.buttonStyle(Key(height:32)).accessibilityLabel(tr("Taka sama głośność w całym filmie"))
            }
            Button(tr("Oddziel dźwięk")) {m.detach()}.buttonStyle(Key(height:32)).disabled(clip.muted || silent)
        }.task(id:clip.path) {if let x = try? await MediaCache.shared.get(clip.path) {silent = x.audio==nil}}
    }
}
private struct SongPanel:View {
    @ObservedObject var m:Montage
    let layer:Layer,swap:()->Void
    var body:some View {
        let c = layer.clip,last = max(0.1,layer.limit-1)
        HStack {
            Text(Picked.title(c.path)).font(.subheadline.weight(.semibold)).lineLimit(1);Text(Say.short(layer.limit)).font(.footnote).foregroundStyle(Shade.faint)
            Spacer()
            Button(tr("Zmień"),action:swap).foregroundStyle(Shade.copper).frame(minWidth:56,minHeight:38)
            Button {m.remove()} label:{Image(systemName:"trash").frame(width:44,height:38)}.foregroundStyle(Shade.ink).accessibilityLabel(tr("Usuń muzykę"))
        }
        Dial(name:"Głośność",value:c.volume,range:0...1.5,usual:0.7,text:percent) {v in m.editSong {$0.clip.volume = v}}
        Dial(name:"Zacznij od",value:c.start,range:0...last,text:{Say.short($0)}) {v in m.editSong {l in
            let whole = l.clip.end>=l.limit-0.01,long = l.clip.span
            l.clip.start = v;l.clip.end = whole ? l.limit:min(l.limit,v+long)
        }}
        Dial(name:"Narastanie",value:c.fadeIn,range:0...5,text:seconds) {v in m.editSong {$0.clip.fadeIn = v}}
        Dial(name:"Zanikanie",value:c.fadeOut,range:0...5,usual:1.5,text:seconds) {v in m.editSong {$0.clip.fadeOut = v}}
        HStack(spacing:6) {
            Flag("Ścisz pod mową",layer.duck>0) {on in m.editSong {$0.duck = on ? 0.6:0}}
            Flag("Tylko do montażu",layer.guide) {on in m.editSong {$0.guide = on}}
        }
    }
}

// MARK: speed
private struct SpeedPanel:View {
    @ObservedObject var m:Montage
    let clip:Clip
    @State private var changing = false
    private func text(_ v:Double)->String {Say.number(v,abs(v*10-(v*10).rounded())<0.01 ? 1:2)+"×"}
    private func speed(_ v:Double)->Double {(exp2(v)*20).rounded()/20}
    private func dial(_ n:String,_ v:Double,_ f:@escaping (Double)->Void)->some View {
        Dial(name:n,value:log2(v),range:-2...2,text:{text(speed($0))}) {f(max(0.25,min(4,speed($0))))}
    }
    var body:some View {
        let ramp = changing || !clip.constant
        Choice(all:[(false,"Stała"),(true,"Zmienna")],now:ramp) {v in changing = v;if !v,!clip.constant {m.pace {try $0.setSpeed($1,1,1)}}}
        if ramp {
            ScrollView(.horizontal) {
                HStack(spacing:6) {
                    ForEach(Pace.ready,id:\.word) {r in
                        let on = Pace.word(clip)==r.word
                        Button {m.pace {try $0.setPace($1,r.pace)}} label:{Text(trName(r.title)).font(.subheadline).padding(.horizontal,14).frame(minHeight:32).background(on ? Shade.glow:Shade.card,in:RoundedRectangle(cornerRadius:10)).overlay(RoundedRectangle(cornerRadius:10).stroke(on ? Shade.copper:.clear,lineWidth:1.5))}.buttonStyle(.plain)
                    }
                }
            }.scrollIndicators(.hidden)
            dial("Na początku",clip.speed) {v in let e = clip.speedEnd;m.pace {try $0.setSpeed($1,v,e)}}
            dial("Na końcu",clip.speedEnd) {v in let a = clip.speed;m.pace {try $0.setSpeed($1,a,v)}}
        } else {
            Choice(all:[0.25,0.5,1,1.5,2,4].map{($0,Say.number($0,$0==0.25 ? 2:$0==0.5 || $0==1.5 ? 1:0)+"×")},now:clip.speed) {v in m.pace {try $0.setSpeed($1,v,v)}}
            dial("Prędkość",clip.speed) {v in m.pace {try $0.setSpeed($1,v,v)}}
        }
        HStack(spacing:12) {
            Flag("Płynne zwolnienie",clip.smooth) {on in m.edit {$0.smooth = on}}
            Text(tr("Ujęcie: ")+seconds(clip.length)).font(.subheadline.monospacedDigit()).foregroundStyle(Shade.faint)
        }
    }
}

// MARK: colour
// Small pictures of one frame in every style.
@MainActor final class StyleShots:ObservableObject {
    @Published private(set) var shots:[String:UIImage] = [:]
    private var key = "",work:Task<Void,Never>?
    func show(_ c:Clip,_ t:Double) {
        let at = c.source(at:min(max(0,t),max(0,c.length-0.05))),new = "\(c.path) \(at.rounded()) \(c.grade.hashValue)"
        guard new != key else {return}
        key = new;work?.cancel()
        work = Task.detached(priority:.utility) {[weak self] in
            try? await Task.sleep(for:.milliseconds(200))
            guard !Task.isCancelled,let m = try? await MediaCache.shared.get(c.path) else {return}
            let g = AVAssetImageGenerator(asset:m.asset);g.maximumSize = CGSize(width:220,height:220);g.appliesPreferredTrackTransform = true
            guard let i = try? await g.image(at:time(at)).image else {return}
            for s in [nil]+Styles.built.map({Optional($0)}) {
                guard !Task.isCancelled,let made = StyleShots.draw(i,c.grade,s) else {return}
                await self?.put(s?.id ?? "",made,new)
            }
        }
    }
    private func put(_ id:String,_ i:CGImage,_ k:String) {if k==key {shots[id] = UIImage(cgImage:i)}}
    nonisolated static func draw(_ i:CGImage,_ grade:Grade,_ s:Style?)->CGImage? {
        let w = i.width,h = i.height;var p = [UInt8](repeating:0,count:w*h*4)
        return p.withUnsafeMutableBytes {b->CGImage? in
            guard let ctx = CGContext(data:b.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else {return nil}
            ctx.draw(i,in:CGRect(x:0,y:0,width:w,height:h))
            let g = Grader(grade.plain,dye:s.map{Worn(style:$0)}?.dye)
            for k in stride(from:0,to:w*h*4,by:4) {
                let v = g(SIMD3(Double(b[k]),Double(b[k+1]),Double(b[k+2]))/255)
                for c in 0..<3 {b[k+c] = UInt8(max(0,min(255,(v[c]*255).rounded())))}
            }
            return ctx.makeImage()
        }
    }
}
private struct ColourPanel:View {
    @ObservedObject var m:Montage
    let clip:Clip
    @AppStorage("colourTab") private var tab = 0
    @StateObject private var shots = StyleShots()
    private typealias One = (String,WritableKeyPath<Grade,Double>,Double)
    private static let light:[One] = [("Ekspozycja",\.exposure,2),("Kontrast",\.contrast,1),("Światła",\.highlights,1),("Cienie",\.shadows,1)]
    private static let tone:[One] = [("Temperatura",\.temperature,1),("Odcień",\.tint,1),("Nasycenie",\.saturation,1)]
    var body:some View {
        Tabs(all:[(0,"Styl"),(1,"Światło"),(2,"Barwa")],now:tab) {tab = $0}
        if tab>0 {
            let some = tab==1 ? Self.light:Self.tone
            ForEach(some,id:\.0) {n,k,top in
                Dial(name:n,value:clip.grade[keyPath:k],range:-top...top,text:{(abs($0)<0.005 ? "":$0>0 ? "+":"−")+Say.number(abs($0),2)},live:{v in m.liveEdit {$0.grade[keyPath:k] = v}}) {v in m.edit {$0.grade[keyPath:k] = abs(v)<0.015 ? 0:v}}
            }
            if tab==2 {
                HStack {
                    Text(tr("Nagranie w LOG")).font(.subheadline.weight(.medium));Spacer()
                    Menu(clip.grade.profile?.title ?? tr("Nie")) {
                        Button(tr("Nie")) {m.edit {$0.grade.profile = nil}}
                        ForEach(Profile.allCases,id:\.self) {p in Button(p.title) {m.edit {$0.grade.profile = p;$0.grade.inputLut = nil}}}
                    }.font(.subheadline.weight(.semibold)).foregroundStyle(Shade.copper).frame(minWidth:80,minHeight:34,alignment:.trailing)
                }
            }
            HStack(spacing:8) {
                Button(tr("Zeruj")) {m.edit {c in for (_,k,_) in some {c.grade[keyPath:k] = 0}}}.buttonStyle(Key(height:32)).disabled(some.allSatisfy{clip.grade[keyPath:$0.1]==0})
                Button(tr("Na cały film")) {let g = clip.grade;m.edit(all:true) {c in for (_,k,_) in some {c.grade[keyPath:k] = g[keyPath:k]}}}.buttonStyle(Key(height:32)).disabled(m.project.clips.count<2)
            }
        } else {
            ScrollView(.horizontal) {
                HStack(alignment:.top,spacing:6) {
                    style(nil,"Bez stylu")
                    ForEach(Styles.built,id:\.id) {style($0,$0.name)}
                }.padding(2)
            }.scrollIndicators(.hidden)
            if let w = clip.worn {
                Dial(name:"Siła",value:w.strength,range:0...1,usual:1,text:percent,live:{v in m.liveEdit {$0.worn?.strength = v}}) {v in m.edit {$0.worn?.strength = v}}
            }
            Button(tr("Na cały film")) {let w = clip.worn;m.edit(all:true) {$0.worn = w}}.buttonStyle(Key(height:32)).disabled(m.project.clips.count<2)
        }
    }
    private func style(_ s:Style?,_ name:String)->some View {
        let on = clip.worn?.style.id==s?.id
        return Button {m.edit {c in c.worn = s.map{Worn(style:$0,strength:c.worn?.strength ?? 1)}}} label:{
            VStack(spacing:3) {
                Group {if let i = shots.shots[s?.id ?? ""] {Image(uiImage:i).resizable().scaledToFill()} else {Shade.card}}.frame(width:52,height:44).clipShape(RoundedRectangle(cornerRadius:8)).overlay(RoundedRectangle(cornerRadius:10).stroke(on ? Shade.copper:.clear,lineWidth:2))
                Text(trName(name)).font(.caption).lineLimit(1).minimumScaleFactor(0.75).frame(width:62)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[]).onAppear {shots.show(clip,start)}.onChange(of:clip) {shots.show(clip,start)}
    }
    private var start:Double {m.pick.map{m.head.t-m.project.offset($0)} ?? 0}
}
