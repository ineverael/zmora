import SwiftUI

// The menu at the edge of the film, made for one thumb: a column of small signs, and a scale instead of sliders.
extension Montage.Panel {
    // Tools open as a panel at the bottom. With the full wheel they are set on the wheel itself, except where the wheel is not enough.
    var scaled:Bool {guard WheelWay.full else {return false};switch self {case .split,.follow,.erase,.beat:return false;default:return true}}
}
// One thing that a tool can set.
struct Knob {
    enum Kind {
        case dial(Double,ClosedRange<Double>,usual:Double,stops:[Double],text:(Double)->String)
        case list([String],Int,faces:[String?])
        case flag(Bool,(Bool)->Void)
        case act(()->Void)
    }
    let name:String,icon:String,kind:Kind
    var live:(Double)->Void = {_ in}
    var done:(Double)->Void = {_ in}
    var inks:[Color] = []       // colours of a list
    var changed = false,off = false,note:String?,extra:(name:String,act:()->Void)?
    var value:Double? {switch kind {case .dial(let v,_,_,_,_):v;case .list(_,let i,_):Double(i);default:nil}}
    var usual:Double? {if case .dial(_,_,let u,_,_) = kind {u} else {nil}}
    static func dial(_ n:String,_ icon:String,_ v:Double,_ r:ClosedRange<Double>,_ usual:Double = 0,stops:[Double] = [],text:@escaping (Double)->String,note:String? = nil,live:@escaping (Double)->Void = {_ in},done:@escaping (Double)->Void)->Knob {
        Knob(name:n,icon:icon,kind:.dial(v,r,usual:usual,stops:stops,text:text),live:live,done:done,changed:abs(v-usual)>0.0001,note:note)
    }
    static func list<X:Equatable>(_ n:String,_ icon:String,_ all:[(X,String)],_ now:X?,faces:[String?] = [],note:String? = nil,live:@escaping (X)->Void = {_ in},done:@escaping (X)->Void)->Knob {
        let i = all.firstIndex{$0.0==now} ?? 0
        func at(_ v:Double)->X {all[min(all.count-1,max(0,Int(v.rounded())))].0}
        return Knob(name:n,icon:icon,kind:.list(all.map{trName($0.1)},i,faces:faces),live:{live(at($0))},done:{done(at($0))},changed:i>0,note:note)
    }
    static func flag(_ n:String,_ on:Bool,_ set:@escaping (Bool)->Void)->Knob {Knob(name:n,icon:"checkmark",kind:.flag(on,set))}
    static func act(_ n:String,off:Bool = false,_ f:@escaping ()->Void)->Knob {Knob(name:n,icon:"",kind:.act(f),off:off)}
}
private let cell = 38.0,bend = 28.0

// The dark place at the edge, bent softly into it.
private struct Bay:Shape {
    let left:Bool
    var shut = true
    func path(in r:CGRect)->Path {
        func p(_ x:Double,_ y:Double)->CGPoint {CGPoint(x:left ? r.minX+x:r.maxX-x,y:y)}
        var a = Path();let w = r.width,h = r.height,o = bend
        a.move(to:p(-2,0));a.addCurve(to:p(w,o+8),control1:p(0,o*0.55),control2:p(w,o*0.45))
        a.addLine(to:p(w,h-o-8));a.addCurve(to:p(-2,h),control1:p(w,h-o*0.45),control2:p(0,h-o*0.55))
        if shut {a.closeSubpath()}
        return a
    }
}
private struct Ground:View {
    let left:Bool,clear:Double
    var body:some View {ZStack {Bay(left:left).fill(.thinMaterial);Bay(left:left).fill(Shade.veil(0.8-clear*0.6));Bay(left:left,shut:false).stroke(Shade.edge,lineWidth:1)}}
}
private extension View {
    // A small dark plate, so letters can be read on any film.
    func plate(_ clear:Double)->some View {shadow(color:Shade.halo,radius:2).padding(.horizontal,9).frame(minHeight:28).background(Shade.veil(0.3+(1-clear)*0.45),in:RoundedRectangle(cornerRadius:9))}
    // Beside the column, with its middle at the given height.
    func beside(_ y:Double,_ left:Bool,_ wide:Double)->some View {frame(height:cell).fixedSize().frame(maxWidth:.infinity,alignment:left ? .leading:.trailing).padding(left ? .leading:.trailing,wide+7).offset(y:y-cell/2)}
}

struct ThumbMenu:View {
    @ObservedObject var m:Montage
    @ObservedObject var h:Helper
    @ObservedObject var c:Chat
    let quiet:Bool      // something else needs the place
    let acts:Acts,kind:MenuKind
    @ObservedObject var wheel:WheelHand
    @AppStorage("wheelSize") private var size = WheelSize.middle
    @AppStorage("menuLeft") private var left = false
    @AppStorage("assistantClear") private var clear = 0.35
    @AppStorage("wheelFull") private var full = false
    @AppStorage("wheelRemote") private var remote = false
    @AppStorage("wheelClear") private var own = -1.0      // the wheel has its own glass; until it is set, the same as the panels
    private var thin:Double {own<0 ? clear:own}
    @State private var usual = GradeTable.Compare.graded       // what was seen before a long hold
    @State private var tucked = false
    @State private var more = false
    @State private var kept = 0.0
    @State private var said:String?
    @State private var hush:Task<Void,Never>?
    @State private var news = false
    var body:some View {
        GeometryReader {g in
            // On the left the column leaves the corner to the way back.
            let most = max(5,min(10,Int((g.size.height-2*bend-(left ? cell:0))/cell)))
            ZStack(alignment:.topLeading) {
                if !quiet {
                    if kind.round {
                        Group {
                        if let p = m.panel {if p.scaled {ThumbTool(m:m,panel:p,room:g.size,most:most,left:left,clear:thin,tuck:tuck,say:say,wheel:wheel,size:size).id(p).transition(.opacity)}}
                        else if wheel.open {WheelDeeds(m:m,head:m.head,wheel:wheel,acts:acts,room:g.size,size:size,left:left,clear:thin,busy:c.busy,news:news || h.proposal != nil,say:say).transition(.scale(scale:0.86).combined(with:.opacity))}
                        else if !m.playing,!remote {opener}
                        }.opacity(wheel.before==nil ? 1:0)
                        WheelPad(wheel:wheel,on:m.panel.map{$0.scaled} ?? wheel.open,room:g.size)
                    }
                    else if tucked {tab(g.size)}
                    else if let p = m.panel {if p.scaled {ThumbTool(m:m,panel:p,room:g.size,most:most,left:left,clear:clear,tuck:tuck,say:say).id(p)}}
                    else {ThumbList(m:m,head:m.head,room:g.size,most:most,left:left,clear:clear,busy:c.busy,news:news || h.proposal != nil,more:$more,kept:$kept,tuck:tuck,say:say,acts:acts)}
                }
                if let b = wheel.before {Text(tr(b ? "Przed":"Po")).font(.footnote.weight(.semibold)).foregroundStyle(b ? Shade.ink:Shade.copper).padding(.horizontal,12).padding(.vertical,6).background(Shade.veil(0.8),in:Capsule()).frame(maxWidth:.infinity).padding(.top,12).allowsHitTesting(false).transition(.opacity)}
                if let said {Text(said).font(.footnote).padding(.horizontal,14).padding(.vertical,9).background(Shade.veil(0.8),in:Capsule()).frame(maxWidth:.infinity).padding(.top,12).allowsHitTesting(false).transition(.opacity)}
            }.frame(width:g.size.width,height:g.size.height,alignment:.topLeading)
        }
        .animation(.easeOut(duration:0.18),value:said).animation(.easeOut(duration:0.18),value:tucked).animation(.easeOut(duration:0.18),value:wheel.before).animation(.easeOut(duration:wheel.open ? 0.16:0.24),value:wheel.open)
        .onChange(of:c.busy) {was,now in if was,!now {news = true}}.onChange(of:news || h.proposal != nil,initial:true) {_,n in wheel.news = n}
        .onChange(of:quiet) {_,q in if q {news = false}}
        .onChange(of:m.chosen) {_,id in
            more = false;tucked = false
            // What was touched on the timeline has its own bar or panel.
            if kind.round,!wheel.own {wheel.shut()}
        }
        .onChange(of:m.panel) {more = false;tucked = false}
        .onChange(of:wheel.before) {was,b in if was==nil {usual = m.compare};m.compare = b.map{$0 ? .original:.graded} ?? usual}
        .onChange(of:m.playing) {_,p in if p,m.panel==nil,!wheel.live {wheel.shut()}}
        .onChange(of:quiet) {_,q in if q {wheel.shut()}}
        .onAppear {m.touched = {[weak wheel,weak m] in if m?.panel==nil {wheel?.shut()}}}
    }
    // The wheel opens with a touch of the film. This sign says so, and shows that AI has an answer.
    // Only a sign: the touch goes to the film under it, so the wheel can be led from here too.
    private var opener:some View {
        Image(systemName:"circle.hexagongrid.fill").font(.system(size:18)).foregroundStyle(Shade.copper).frame(width:40,height:40).background(Shade.veil(0.55),in:Circle())
            .overlay(alignment:.topTrailing) {if news || h.proposal != nil {Circle().fill(Shade.gold).frame(width:11,height:11).overlay(Circle().stroke(Shade.card,lineWidth:2))}}
            .overlay {if c.busy {ProgressView().controlSize(.small).tint(Shade.copper)}}
            .frame(width:52,height:52)
            .accessibilityElement().accessibilityLabel(tr("Otwórz menu")).accessibilityAddTraits(.isButton).accessibilityAction {m.pause();wheel.show(nil)}
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:left ? .bottomLeading:.bottomTrailing).padding(.horizontal,6).padding(.bottom,2).allowsHitTesting(false)
    }
    private func tuck() {tucked = true}
    private func say(_ t:String) {
        said = t;hush?.cancel()
        hush = Task {try? await Task.sleep(for:.seconds(1.8));if !Task.isCancelled {said = nil}}
    }
    private func tab(_ room:CGSize)->some View {
        ZStack(alignment:left ? .leading:.trailing) {
            Ground(left:left,clear:clear).frame(width:9,height:120)
            Capsule().fill(Shade.copper).frame(width:3,height:32).padding(left ? .leading:.trailing,3)
        }.frame(width:cell,height:140,alignment:left ? .leading:.trailing).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance:0).onEnded {_ in tucked = false})
        .accessibilityElement().accessibilityLabel(tr("Pokaż menu")).accessibilityAddTraits(.isButton).accessibilityAction {tucked = false}
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:left ? .bottomLeading:.bottomTrailing).padding(.bottom,70)
    }
}

// What the menus can do outside of the montage.
struct Acts {let ai:()->Void,export:()->Void,library:()->Void,preset:()->Void,save:()->Void,shape:()->Void,music:(Bool)->Void,record:()->Void,sounds:()->Void,words:()->Void,help:()->Void,settings:()->Void,proxy:()->Void}
struct Deed {let name:String,icon:String;var off:String?,on = false;let act:()->Void}
// The same tools for the column and for the wheel.
@MainActor struct Deeds {
    let m:Montage,t:Double,acts:Acts
    private typealias Item = Deed
    private var empty:Bool {m.project.clips.isEmpty}
    private var none:String? {empty ? tr("Najpierw dodaj film"):nil}
    private var cut:String? {m.cuttable(t) == nil ? (empty ? none:tr("Ustaw kreskę w środku ujęcia")):nil}
    var more:[Deed] {
        [
            Item(name:"Cięcia do rytmu",icon:"metronome",off:none) {m.choose(nil);m.open(.beat)},
            Item(name:"Zapisz jako preset",icon:"star",off:none,act:acts.save),
            Item(name:"Pasy kinowe",icon:"rectangle.compress.vertical",off:none) {m.addBars()},
            Item(name:"Napisy z mowy",icon:"waveform.and.person.filled",off:none) {m.speechToTitles()},
            Item(name:"Dyktuj napisy",icon:"mic",off:none) {m.dictate()},
            Item(name:"Lista napisów",icon:"list.bullet",off:empty ? none:m.project.titles.isEmpty ? "Nie ma jeszcze napisów":nil) {m.pause();m.listing = true},
            Item(name:"Napisy z pliku SRT",icon:"captions.bubble",off:none,act:acts.words),
            Item(name:"Format i klatki",icon:"rectangle.portrait.on.rectangle.portrait",act:acts.shape),
            Item(name:"Menu",icon:"slider.horizontal.3",act:acts.settings),
            Item(name:"Proxy",icon:"hare",act:acts.proxy),
            Item(name:"Instrukcja",icon:"questionmark.circle",act:acts.help)
        ]
    }
    func now(_ more:@escaping ()->Void)->[Deed] {
        if let i = m.pick {
            let c = m.project.clips[i],f = m.project.format
            func tool(_ n:String,_ icon:String,_ p:Montage.Panel,_ on:Bool = false)->Item {Item(name:n,icon:icon,on:on) {m.open(p)}}
            let all = [
                Item(name:"Podziel",icon:"scissors",off:cut) {m.cut(.split)},Item(name:"Usuń",icon:"trash") {m.remove()},
                tool("Ruch","arrow.up.left.and.down.right.magnifyingglass",.still,c.ends[f.rawValue] != nil),
                tool("Kadr","crop",.frame,c.framing(f) != Framing() || c.ends[f.rawValue] != nil),
                tool("Kolor","camera.filters",.colour,c.worn != nil || c.grade != Grade()),
                tool("Efekty","sparkles",.effects,!c.tricks.isEmpty),
                tool("Dźwięk","speaker.wave.2",.sound,c.volume != 1 || c.muted || c.fadeIn>0 || c.fadeOut>0 || c.wind>0),
                Item(name:"Oddziel dźwięk",icon:"waveform.path.badge.plus",off:c.muted ? "To ujęcie jest wyciszone":nil) {m.detach()},
                tool("Prędkość","gauge.with.needle",.speed,!c.constant || c.speed != 1),
                tool("Rozmycie","wind",.blur,c.blend>0 || c.rush>0 || c.rushEnd>0),
                tool("Przejście","square.on.square.dashed",.join,c.join != nil),
                tool("Stabilizacja","camera.metering.center.weighted",.steady,c.steady>0),
                tool("Podział ekranu","rectangle.split.1x2",.split,!m.project.panes(over:c).isEmpty),
                tool("Śledzenie","person.and.background.dotted",.follow,c.trail != nil),
                tool("Usuń obiekt","eraser",.erase,!c.erased.isEmpty),
                Item(name:"Początek tutaj",icon:"arrow.right.to.line",off:cut) {m.cut(.first)},Item(name:"Koniec tutaj",icon:"arrow.left.to.line",off:cut) {m.cut(.last)},
                Item(name:"Powiel",icon:"plus.square.on.square") {m.double()},
                Item(name:"W lewo",icon:"arrow.left",off:i==0 ? "To ujęcie jest już pierwsze":nil) {m.move(i,to:i-1)},
                Item(name:"W prawo",icon:"arrow.right",off:i==m.project.clips.count-1 ? "To ujęcie jest już ostatnie":nil) {m.move(i,to:i+1)}
            ]
            // A photo has no sound and no speed.
            let less = c.still ? ["Dźwięk","Oddziel dźwięk","Prędkość","Rozmycie","Stabilizacja","Śledzenie","Usuń obiekt"]+(c.show==nil ? []:["Kadr","Podział ekranu"]):["Ruch"]
            return all.filter{!less.contains($0.name)}
        }
        if let id = m.chosen {
            let bin = Item(name:"Usuń",icon:"trash") {m.remove()},kind = m.project.sort(id:id)
            let out = m.layerCuttable(t) ? nil:kind == .sound ? tr("Ustaw kreskę w środku utworu"):tr("Ustaw kreskę w środku obrazu")
            let cuts = [Item(name:"Podziel",icon:"scissors",off:out) {m.cutLayer(.split)},Item(name:"Początek tutaj",icon:"arrow.right.to.line",off:out) {m.cutLayer(.first)},Item(name:"Koniec tutaj",icon:"arrow.left.to.line",off:out) {m.cutLayer(.last)}]
            if kind == .title {return [Item(name:"Pisz",icon:"pencil") {m.open(.title);m.writing = id},Item(name:"Wygląd",icon:"textformat") {m.open(.title)},Item(name:"Ważne słowa",icon:"highlighter") {m.pause();m.listing = true},bin]}
            if kind == .bars {return [Item(name:"Ustawienia",icon:"slider.horizontal.3") {m.open(.bars)},bin]}
            if kind == .trick {return [Item(name:"Ustawienia",icon:"slider.horizontal.3") {m.tune()},bin]}
            if kind == .sound {return [Item(name:"Ustawienia",icon:"slider.horizontal.3") {m.open(.music)},cuts[0],Item(name:"Potnij na dźwięki",icon:"waveform.badge.magnifyingglass") {m.chop()},Item(name:"Zapisz dźwięk",icon:"star") {m.keepSound()},Item(name:"Rytm",icon:"metronome") {m.open(.beat)}]+cuts.dropFirst()+[Item(name:"Zmień utwór",icon:"arrow.triangle.2.circlepath") {acts.music(true)},bin]}
            return cuts+[bin]
        }
        return [
            Item(name:"Biblioteka",icon:"film.stack",act:acts.library),Item(name:"Preset",icon:"movieclapper",off:m.project.library.isEmpty ? "Najpierw dodaj film":nil,act:acts.preset),Item(name:"Podziel",icon:"scissors",off:cut) {m.cut(.split)},
            Item(name:"Muzyka",icon:"music.note",off:none) {acts.music(false)},Item(name:"Napis",icon:"textformat",off:none) {m.addTitle()},
            Item(name:"Kolor",icon:"camera.filters",off:none) {m.open(.colour)},Item(name:"Więcej",icon:"ellipsis",act:more)
        ]
    }
}

// MARK: signs
private struct ThumbList:View {
    typealias Item = Deed
    private struct Grip {let id = UUID(),base:Double;var y:Double,moved = false,held = false,edge = 0.0}
    @ObservedObject var m:Montage
    @ObservedObject var head:Playhead
    let room:CGSize,most:Int,left:Bool,clear:Double,busy:Bool,news:Bool
    @Binding var more:Bool
    @Binding var kept:Double            // where the long list of a shot was left
    let tuck:()->Void,say:(String)->Void
    let acts:Acts
    @AppStorage("menuNamesShown") private var shown = 0
    @State private var grip:Grip?
    @State private var gone = false         // this touch has done its work
    @State private var scroll = 0.0
    @State private var over:Int?
    @State private var names = false
    @State private var fade:Task<Void,Never>?
    @GestureState private var down = false
    private let wide = 42.0
    @Environment(\.accessibilityReduceMotion) private var calm

    private var middle:[Item] {let d = Deeds(m:m,t:head.t,acts:acts);return more ? d.more:d.now {more = true}}
    private var bottom:[Item] {
        if more {return [Item(name:"Wróć",icon:"chevron.down") {more = false}]}
        let e = Item(name:"Eksport",icon:"square.and.arrow.up",off:m.project.clips.isEmpty ? "Najpierw dodaj film":nil,act:acts.export)
        return m.chosen==nil ? [e]:[Item(name:"Zamknij",icon:"xmark") {m.choose(nil)},e]
    }
    var body:some View {
        let mid = middle,low = bottom,all = [Item(name:"Asystent AI",icon:"",act:acts.ai)]+mid+low
        let cells = min(all.count,most),seen = cells-1-low.count,spare = Double(mid.count-seen)*cell,at = min(spare,max(0,scroll))
        let tall = Double(cells)*cell+2*bend,top = room.height-tall+bend
        // The middle of every sign, or nothing when it is scrolled away.
        let place:(Int)->Double? = {i in
            if i==0 {return cell/2}
            if i>mid.count {return Double(cells-low.count+i-1-mid.count)*cell+cell/2}
            let y = Double(i)*cell-at+cell/2;return y>cell+8 && y<Double(1+seen)*cell-8 ? y:nil
        }
        let hit:(Double)->Int = {y in
            if y<cell {return 0}
            if y>=Double(cells-low.count)*cell {return mid.count+1+min(low.count-1,max(0,Int(y/cell)-(cells-low.count)))}
            return min(mid.count,max(1,1+Int((y-cell+at)/cell)))
        }
        ZStack(alignment:.topLeading) {
            ZStack(alignment:.top) {
                Ground(left:left,clear:clear)
                // Goes with the finger from sign to sign.
                if let o = over,let y = place(o) {Circle().fill(LinearGradient(colors:[Shade.fire,Shade.ember],startPoint:.top,endPoint:.bottom)).frame(width:34,height:34).offset(y:bend+y-17).animation(calm ? nil:Glass.spring,value:y).transition(.opacity)}
                ZStack(alignment:.top) {
                    sign(all[0],0,run:all).offset(y:0)
                    ZStack(alignment:.top) {ForEach(mid.indices,id:\.self) {i in sign(mid[i],i+1,run:all).offset(y:Double(i)*cell-at).accessibilityHidden(place(i+1)==nil && spare==0)}}
                        .frame(width:wide,height:Double(seen)*cell,alignment:.top)
                        .mask {VStack(spacing:0) {LinearGradient(colors:[at>4 ? .clear:.black,.black],startPoint:.top,endPoint:.bottom).frame(height:26);Color.black;LinearGradient(colors:[.black,at<spare-4 ? .clear:.black],startPoint:.top,endPoint:.bottom).frame(height:26)}}
                        .offset(y:cell)
                    ForEach(low.indices,id:\.self) {i in sign(low[i],mid.count+1+i,run:all).offset(y:Double(cells-low.count+i)*cell)}
                }.offset(y:bend)
            }
            .frame(width:wide,height:tall,alignment:.top).opacity(m.playing && grip==nil ? 0.5:1).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).updating($down) {_,s,_ in s = true}.onChanged {d in
                guard !gone else {return}
                let y = d.location.y-bend
                if grip==nil {begin(y,at,all,hit)}
                guard var g = grip else {return}
                let dx = left ? d.translation.width:-d.translation.width,dy = d.translation.height
                g.y = y
                if !g.held,!g.moved {
                    if hypot(dx,dy)<7 {return}
                    if dx<0,abs(dx)>abs(dy)*1.3 {if dx < -12 {gone = true;grip = nil;over = nil;names = false;tuck()};return}
                    // A short list needs no scrolling, so the thumb chooses at once.
                    if spare==0 {g.held = true} else {g.moved = true};show()
                }
                if g.held {
                    over = dx>150 ? nil:hit(y)
                    let first = cell,last = Double(1+seen)*cell
                    g.edge = spare==0 ? 0:y>=first && y<first+26 ? -1:y<=last && y>last-26 ? 1:0
                } else {scroll = min(spare,max(0,g.base-dy))}
                grip = g
            }.onEnded {d in
                defer {gone = false}
                guard let g = grip else {return}
                grip = nil;let mine = over;over = nil
                if g.held {names = false;if let i = mine {run(all[i])}}
                else if g.moved {
                    withAnimation(.easeOut(duration:0.3)) {scroll = min(spare,max(0,((g.base-d.predictedEndTranslation.height)/cell).rounded()*cell))}
                    if m.pick != nil {kept = scroll};hide(1100)
                } else {run(all[hit(d.startLocation.y-bend)])}
            })
            .onChange(of:down) {_,on in if !on {lost()}}
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:left ? .bottomLeading:.bottomTrailing)
            if names || over != nil {
                ForEach(all.indices,id:\.self) {i in
                    if let y = place(i) {Text(i==0 ? "AI":trName(all[i].name)).font(.subheadline.weight(.semibold)).foregroundStyle(i==over ? Shade.copper:Shade.ink).plate(clear).scaleEffect(near(i),anchor:left ? .leading:.trailing).animation(calm ? nil:Glass.spring,value:over).opacity(all[i].off==nil ? 1:0.55).beside(top+y,left,wide)}
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .frame(width:room.width,height:room.height,alignment:.topLeading)
        .onChange(of:over) {if over != nil {Feel.tick()}}
        .onAppear {scroll = m.pick==nil ? 0:kept;if shown<6 {shown += 1;names = true;hide(1800)}}
        .onChange(of:m.chosen) {was,_ in scroll = m.pick==nil ? 0:kept}
        .onChange(of:more) {scroll = 0;if more {names = true;hide(1800)}}
    }
    private func begin(_ y:Double,_ at:Double,_ all:[Item],_ hit:@escaping (Double)->Int) {
        let g = Grip(base:at,y:y);grip = g;over = hit(y)
        Task {
            try? await Task.sleep(for:.milliseconds(300))
            guard grip?.id==g.id,grip?.moved==false else {return}
            grip?.held = true;show()
            // At the end of what is seen the list goes on by itself.
            while grip?.id==g.id {
                try? await Task.sleep(for:.milliseconds(130))
                if let e = grip?.edge,e != 0 {withAnimation(.linear(duration:0.12)) {scroll = max(0,min(Double(middle.count)*cell,scroll+e*cell))};if grip?.id==g.id {step(e)}}
            }
        }
    }
    private func step(_ e:Double) {
        let mid = middle.count,seen = min(mid+1+bottom.count,most)-1-bottom.count
        scroll = max(0,min(Double(mid-seen)*cell,scroll))
        over = e>0 ? min(mid,Int(scroll/cell)+seen):Int(scroll/cell)+1
    }
    private func lost() {
        guard let id = grip?.id else {gone = false;return}
        // The system took the touch away.
        Task {try? await Task.sleep(for:.milliseconds(80));if grip?.id==id {grip = nil;over = nil;names = false;gone = false}}
    }
    private func show() {fade?.cancel();names = true}
    private func hide(_ after:Int) {fade?.cancel();fade = Task {try? await Task.sleep(for:.milliseconds(after));if !Task.isCancelled {withAnimation(.easeOut(duration:0.2)) {names = false}}}}
    private func run(_ i:Item) {fade?.cancel();names = false;if m.pick != nil {kept = scroll};if let why = i.off {say(trName(why))} else {Feel.bump();i.act()}}
    // Signs and names close to the finger are a little bigger.
    private func near(_ n:Int)->Double {guard let o = over,!calm else {return 1};return 1+0.16*max(0,1-Double(abs(n-o))/2)}
    // New signs come one after another.
    private struct Enter:ViewModifier {
        let n:Int,calm:Bool
        @State private var here = false
        func body(content c:Self.Content)->some View {c.opacity(here || calm ? 1:0).offset(y:here || calm ? 0:8).onAppear {withAnimation(.spring(response:0.3,dampingFraction:0.8).delay(Double(min(n,10))*0.018)) {here = true}}}
    }
    @ViewBuilder private func sign(_ i:Item,_ n:Int,run all:[Item])->some View {
        let on = over==n,exit = ["Eksport","Zamknij","Wróć"].contains(i.name)
        ZStack {
            if n==0 {
                ZStack {
                    Circle().fill(LinearGradient(colors:[Shade.fire,Shade.ember],startPoint:.top,endPoint:.bottom)).frame(width:28,height:28)
                    if busy {ProgressView().controlSize(.small).tint(Shade.on)} else {Text(tr("AI")).font(.footnote.bold()).foregroundStyle(Shade.on)}
                }.overlay(alignment:.topTrailing) {if !busy,news {Circle().fill(Shade.gold).frame(width:11,height:11).overlay(Circle().stroke(Shade.card,lineWidth:2))}}
            } else {
                Image(systemName:i.icon).font(.system(size:18,weight:.medium)).foregroundStyle(on ? Shade.on:i.on || exit ? Shade.copper:Shade.ink).shadow(color:Shade.halo.opacity(0.7),radius:2)
            }
        }.scaleEffect(near(n)).animation(calm ? nil:Glass.spring,value:over).modifier(Enter(n:n,calm:calm)).id(i.name).frame(width:wide,height:cell).opacity(i.off==nil ? 1:0.35)
        .accessibilityElement().accessibilityLabel(trName(i.name)+(n>0 ? "":busy ? tr(", pracuje"):news ? tr(", coś czeka"):"")).accessibilityAddTraits(.isButton).accessibilityAction {run(i)}
    }
}

// MARK: scale
private struct Ticks:View,Animatable {
    var v:Double
    let k:Knob,left:Bool
    var animatableData:Double {get {v} set {v = newValue}}
    static func unit(_ k:Knob)->Double {if case .dial(_,let r,_,_,_) = k.kind {560/(r.upperBound-r.lowerBound)} else {cell}}
    var body:some View {
        Canvas {x,size in
            let mid = size.height/2,u = Ticks.unit(k)
            func line(_ y:Double,_ long:Double,_ thick:Double,_ c:Color) {
                let a = 1-pow(abs(y-mid)/mid,2.2);guard a>0.02 else {return}
                var p = Path();let e = 7.0
                p.move(to:CGPoint(x:left ? e:size.width-e,y:y));p.addLine(to:CGPoint(x:left ? e+long:size.width-e-long,y:y))
                x.stroke(p,with:.color(c.opacity(a)),style:StrokeStyle(lineWidth:thick,lineCap:.round))
            }
            switch k.kind {
            case .dial(_,let r,let usual,_,_):
                let d = (r.upperBound-r.lowerBound)/40
                for i in 0...40 {let y = mid+(r.lowerBound+Double(i)*d-v)*u;if i%5==0 {line(y,3,4,Shade.ink)} else {line(y,1,2.6,Shade.faint)}}
                line(mid+(usual-v)*u,11,2.5,Shade.copper)
            case .list(let all,_,_):for i in all.indices where i != Int(v.rounded()) {line(mid+(Double(i)-v)*u,1.5,5,Shade.ink)}
            default:break
            }
            line(mid,14,5.5,Shade.gold)
        }
    }
}
private struct ThumbScale:View {
    let knobs:[Knob]
    @Binding var now:String?
    let room:CGSize,most:Int,left:Bool,clear:Double,tuck:()->Void,back:()->Void
    @State private var held:Double?
    @State private var from = 0.0
    @State private var last:Double?         // where the finger was
    @State private var moved = false
    @State private var fine = false
    @State private var gone = false
    @State private var clicked = Date.distantPast
    @GestureState private var down = false
    private let wide = 40.0
    private var knob:Knob? {knobs.first{$0.name==now && $0.value != nil} ?? knobs.first{$0.value != nil}}
    var body:some View {
        let cells = min(most,8),scale = Double(cells-1)*cell,tall = Double(cells)*cell+2*bend,mid = room.height-tall+bend+scale/2
        ZStack(alignment:.topLeading) {
            ZStack(alignment:left ? .topLeading:.topTrailing) {
                Ground(left:left,clear:clear).frame(width:wide)
                if let k = knob {Ticks(v:held ?? k.value ?? 0,k:k,left:left).frame(width:wide,height:scale).offset(y:bend).allowsHitTesting(false)}
            }
            .frame(width:56,height:tall,alignment:left ? .topLeading:.topTrailing)
            .overlay(alignment:.top) {
                if let k = knob {
                    Color.clear.frame(width:56,height:scale+bend).contentShape(Rectangle()).gesture(drag(k,bend+scale/2)).onChange(of:down) {_,on in if !on {lost(k)}}
                        .accessibilityElement().accessibilityLabel(trName(k.name)).accessibilityValue(text(k,k.value ?? 0)).accessibilityAdjustableAction {d in nudge(k,d == .increment ? 1:-1)}
                } else {Color.clear}
            }
            .overlay(alignment:left ? .bottomLeading:.bottomTrailing) {
                Button(action:back) {Image(systemName:"chevron.down").font(.system(size:18,weight:.semibold)).foregroundStyle(Shade.copper).shadow(color:Shade.halo,radius:2).frame(width:wide,height:cell).frame(width:56,height:cell+10,alignment:left ? .topLeading:.topTrailing).contentShape(Rectangle())}.buttonStyle(.plain).padding(.bottom,bend-10).accessibilityLabel(tr("Wróć do narzędzi"))
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:left ? .bottomLeading:.bottomTrailing)
            if let k = knob {labels(k,mid,scale)}
            // Alone it needs no choice of what to set.
            if knobs.count>1 {rail.frame(maxHeight:.infinity,alignment:.bottom)}
        }
        .frame(width:room.width,height:room.height,alignment:.topLeading)
        .onChange(of:tick) {Feel.tick()}
    }
    private var tick:Int {
        guard let k = knob,let v = held else {return 0}
        if case .dial(_,let r,_,_,_) = k.kind {return Int(((snapped(k,v)-r.lowerBound)/(r.upperBound-r.lowerBound)*40).rounded(.down))}
        return Int(v.rounded())
    }
    // MARK: finger
    private func snapped(_ k:Knob,_ v:Double)->Double {
        guard case .dial(_,_,let usual,let stops,_) = k.kind else {return v.rounded()}
        return ([usual]+stops).first{abs(v-$0)*Ticks.unit(k)<5} ?? v
    }
    private func drag(_ k:Knob,_ mid:Double)->some Gesture {
        DragGesture(minimumDistance:0).updating($down) {_,s,_ in s = true}.onChanged {d in
            guard !gone else {return}
            let y = d.location.y,dx = left ? d.translation.width:-d.translation.width
            guard let was = last else {last = y;from = k.value ?? 0;held = from;moved = false;return}
            if !moved {
                if hypot(dx,d.translation.height)<5 {return}
                if dx<0,abs(dx)>abs(d.translation.height)*1.3 {if dx < -12 {gone = true;reset();tuck()};return}
                moved = true;last = y;return
            }
            // Far from the edge the same movement changes less.
            var slow = 1.0,low = 0.0,high = 0.0
            switch k.kind {
            case .dial(_,let r,_,_,_):if dx>110 {slow = 0.2};low = r.lowerBound;high = r.upperBound
            case .list(let all,_,_):low = -0.4;high = Double(all.count)-0.6
            default:break
            }
            fine = slow<1
            let old = held ?? from,v = min(high,max(low,old-(y-was)/Ticks.unit(k)*slow))
            last = y;held = v
            if snapped(k,v) != snapped(k,old) {k.live(snapped(k,v))}
        }.onEnded {d in
            if gone {gone = false;return}
            guard last != nil else {return}
            if moved {finish(k);return}
            reset()
            switch k.kind {
            case .list(let all,_,_):set(k,Double(min(all.count-1,max(0,Int((from+(d.location.y-mid)/cell).rounded())))))
            case .dial(_,_,let usual,_,_):if Date.now.timeIntervalSince(clicked)<0.35 {set(k,usual);clicked = .distantPast} else {clicked = .now}
            default:break
            }
        }
    }
    private func finish(_ k:Knob) {
        let v = snapped(k,held ?? from),start = from
        if v != start {k.done(v)}
        withAnimation(.easeOut(duration:0.15)) {reset()}
    }
    private func reset() {held = nil;last = nil;moved = false;fine = false}
    private func lost(_ k:Knob) {Task {try? await Task.sleep(for:.milliseconds(80));if last != nil,!down {if moved {finish(k)} else {reset()}};if !down {gone = false}}}
    private func set(_ k:Knob,_ v:Double) {guard v != k.value else {return};withAnimation(.easeOut(duration:0.2)) {k.done(v)}}
    private func nudge(_ k:Knob,_ d:Double) {
        let v = k.value ?? 0
        switch k.kind {
        case .dial(_,let r,_,_,_):set(k,min(r.upperBound,max(r.lowerBound,v+d*(r.upperBound-r.lowerBound)/20)))
        case .list(let all,_,_):set(k,min(Double(all.count-1),max(0,v+d)))
        default:break
        }
    }
    private func text(_ k:Knob,_ v:Double)->String {
        switch k.kind {case .dial(_,_,_,_,let t):t(v);case .list(let all,_,_):all[min(all.count-1,max(0,Int(v.rounded())))];default:""}
    }
    // MARK: letters
    @ViewBuilder private func labels(_ k:Knob,_ mid:Double,_ scale:Double)->some View {
        let v = held ?? k.value ?? 0
        switch k.kind {
        case .dial(_,_,let usual,_,let t):
            let s = snapped(k,v)
            Text(t(s)).font(.system(size:27,weight:.bold).monospacedDigit()).foregroundStyle(abs(s-usual)>0.0001 ? Shade.gold:.white).plate(clear).beside(mid,left,wide).allowsHitTesting(false).accessibilityHidden(true)
        case .list(let all,_,let faces):
            let i0 = min(all.count-1,max(0,Int(v.rounded())))
            ForEach(all.indices,id:\.self) {i in
                let off = abs(Double(i)-v),y = (Double(i)-v)*cell,face = faces.indices.contains(i) ? faces[i]:nil
                if i==i0 {
                    HStack(spacing:8) {
                        if let e = k.extra,held==nil {Button(action:e.act) {Text(trName(e.name)).font(.footnote.weight(.bold)).foregroundStyle(Shade.on).padding(.horizontal,12).frame(height:32).background(LinearGradient(colors:[Shade.fire,Shade.ember],startPoint:.top,endPoint:.bottom),in:RoundedRectangle(cornerRadius:9)).frame(height:cell).contentShape(Rectangle())}.buttonStyle(.plain)}
                        HStack(spacing:8) {dot(k,i,22);Text(all[i]).font(face.map{.custom($0,fixedSize:21)} ?? .system(size:19,weight:.bold)).foregroundStyle(Shade.gold)}.plate(clear)
                    }.beside(mid+y,left,wide)
                } else if off<2.7,abs(y)<scale/2-10 {
                    Button {set(k,Double(i))} label:{HStack(spacing:7) {dot(k,i,17);Text(all[i]).font(face.map{.custom($0,fixedSize:16)} ?? .subheadline).foregroundStyle(Shade.ink)}.plate(clear).frame(height:cell).contentShape(Rectangle())}.buttonStyle(.plain).opacity(min(1,1.15-off*0.3)).beside(mid+y,left,wide)
                }
            }
        default:EmptyView()
        }
        if let n = fine ? tr("dokładniej"):held==nil ? k.note.map(trName):nil {
            Text(n).font(.caption).foregroundStyle(fine ? Shade.ink:Shade.copper).plate(clear).beside(mid-(Ticks.unit(k)==cell && k.value != nil && isList(k) ? 3.2*cell:36),left,wide).allowsHitTesting(false)
        }
    }
    @ViewBuilder private func dot(_ k:Knob,_ i:Int,_ d:Double)->some View {if k.inks.indices.contains(i) {Circle().fill(k.inks[i]).overlay(Circle().stroke(.white.opacity(0.5),lineWidth:1)).frame(width:d,height:d)}}
    private func isList(_ k:Knob)->Bool {if case .list = k.kind {true} else {false}}
    // MARK: what to set
    private var rail:some View {
        ScrollViewReader {bar in
            ScrollView(.horizontal) {
                HStack(spacing:4) {ForEach(knobs,id:\.name) {k in button(k).environment(\.layoutDirection,.leftToRight).id(k.name)}}.padding(.horizontal,6).frame(height:52)
            }.scrollIndicators(.hidden).environment(\.layoutDirection,left ? .leftToRight:.rightToLeft)
            .onChange(of:now) {_,n in if let n {withAnimation {bar.scrollTo(n,anchor:.center)}}}
        }.frame(height:52).background(LinearGradient(colors:[.clear,.black.opacity(0.75)],startPoint:.top,endPoint:.bottom)).padding(left ? .leading:.trailing,wide+3)
    }
    @ViewBuilder private func button(_ k:Knob)->some View {
        switch k.kind {
        case .dial,.list:
            let on = k.name==knob?.name
            Button {now = k.name} label:{
                HStack(spacing:6) {Image(systemName:k.icon).font(.system(size:17)).foregroundStyle(on ? Shade.copper:k.changed ? Shade.gold:Shade.ink);if on {Text(trName(k.name)).font(.subheadline.weight(.semibold)).foregroundStyle(Shade.head)}}
                    .padding(.horizontal,on ? 12:0).frame(minWidth:cell,minHeight:cell).background(on ? Shade.glow:.clear,in:RoundedRectangle(cornerRadius:12)).shadow(color:.black.opacity(on ? 0:0.9),radius:2).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(trName(k.name)).accessibilityAddTraits(on ? .isSelected:[])
        case .flag(let on,let set):
            Button {set(!on)} label:{
                HStack(spacing:6) {Image(systemName:on ? "checkmark.circle.fill":"circle").font(.system(size:15)).foregroundStyle(on ? Shade.copper:Shade.faint);Text(trName(k.name)).font(.subheadline.weight(.semibold))}
                    .padding(.horizontal,11).frame(height:36).background(on ? Shade.glow:Shade.key.opacity(0.88),in:RoundedRectangle(cornerRadius:12)).frame(height:cell).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(on ? [.isToggle,.isSelected]:.isToggle)
        case .act(let f):
            Button(action:f) {Text(trName(k.name)).font(.subheadline.weight(.semibold)).padding(.horizontal,12).frame(height:36).background(Shade.key.opacity(0.88),in:RoundedRectangle(cornerRadius:12)).frame(height:cell).contentShape(Rectangle())}
                .buttonStyle(.plain).disabled(k.off).opacity(k.off ? 0.4:1)
        }
    }
}

// MARK: tools
private struct ThumbTool:View {
    @ObservedObject var m:Montage
    let panel:Montage.Panel,room:CGSize,most:Int,left:Bool,clear:Double,tuck:()->Void,say:(String)->Void
    var wheel:WheelHand?,size = WheelSize.middle        // or on the column
    @StateObject private var shots = StyleShots()
    @State private var now:String?
    @State private var spot = Trick.Kind.snow
    @State private var varied = false
    @State private var seeking = false
    @State private var fps = 0.0
    @State private var silent = false
    private var clip:Clip? {m.pick.map{m.project.clips[$0]}}
    var body:some View {
        Group {
            if let wheel {
                WheelTool(wheel:wheel,title:name,knobs:round,now:$now,groups:panel == .effects ? clip.map(groups) ?? []:[],images:panel == .colour ? [shots.shots[""]]+Styles.built.map{shots.shots[$0.id]}:[],clearOf:words,room:room,size:size,left:left,clear:clear,playing:m.playing,still:{m.pause()}) {m.closePanel();wheel.open = true}
                    .onAppear(perform:look).onChange(of:clip) {look()}
            } else {ThumbScale(knobs:knobs,now:$now,room:room,most:most,left:left,clear:clear,tuck:tuck) {m.closePanel()}}
        }
            .onAppear {if let k = m.spotted,panel == .effects {m.spotted = nil;spot = k} else if let t = clip?.tricks.last(where:{$0.kind.group != .person}) {spot = t.kind};if panel == .effects,m.project.layers.contains(where:{m.project.sort($0) == .muzyka}) {m.listen()}}
            .onChange(of:m.chosen) {varied = false}
            // An effect that was only tried goes away.
            .onChange(of:now) {m.live {_ in}}.onDisappear {m.live {_ in}}
            .task(id:clip?.path) {if let p = clip?.path,let x = try? await MediaCache.shared.get(p) {fps = x.fps;silent = x.audio==nil}}
    }
    private var name:String {switch panel {case .frame:tr("Kadr");case .effects:tr("Efekty");case .join:tr("Przejście");case .bars:tr("Pasy kinowe");default:""}}
    // Where the chosen title lies, from the top of the film.
    private var words:ClosedRange<Double>? {
        guard panel == .title,let i = m.titled else {return nil}
        let s = m.project.format.size,k = min(room.width/s.width,room.height/s.height),r = TitleArt.layout(m.project.titles[i],s).1,top = (room.height-s.height*k)/2
        return top+(s.height-r.maxY)*k...top+(s.height-r.minY)*k
    }
    private func look() {if panel == .colour,let c = clip,let i = m.pick {shots.show(c,m.head.t-m.project.offset(i))}}
    // On the column an effect is taken off with the button by its name.
    private var round:[Knob] {
        var k = knobs
        if panel == .effects,let x = spot as Trick.Kind?,clip?.trick(x) != nil,k.count>1 {k.append(.act("Wyłącz") {m.edit {$0.tricks.removeAll{$0.kind==x}};now = nil})}
        return k
    }
    private func groups(_ c:Clip)->[WheelGroup] {
        let signs:[Trick.Group:String] = [.weather:"cloud.snow",.motion:"waveform.path",.accent:"bolt",.style:"film"]
        return Trick.Group.allCases.filter{$0 != .person}.map{g in
            WheelGroup(name:g.title,icon:signs[g] ?? "sparkles",all:Trick.Kind.allCases.filter{$0.group==g}.map{k in
                Petal(name:k.title,icon:k.icon,on:c.trick(k) != nil,deep:true) {
                    if c.trick(k)==nil {
                        if c.tricks.count>=Trick.most {say(tr("Ujęcie ma już \(Trick.most) efektów"));return}
                        spot = k;m.edit {$0.setTrick(.fresh(k,$0))};m.playTrick(k)
                    }
                    spot = k;now = "Siła"
                }
            })
        }
    }
    private var alone:Bool {m.project.clips.count<2}
    private func replay() {if panel == .effects {m.playTrick(spot)} else if let i = m.pick {m.pause();m.go(m.project.offset(i));m.play()}}
    private func all(_ what:String,_ f:@escaping (inout Clip)->Void)->Knob {.act("Na cały film",off:alone) {m.edit(all:true,f);say(trName(what)+tr(" w całym filmie"))}}
    private var knobs:[Knob] {
        switch panel {
        case .music:return m.song.map{song(m.project.layers[$0])} ?? []
        case .title:return m.titled.map{title(m.project.titles[$0])} ?? []
        case .bars:return m.barred.map{bars(m.project.bars[$0])} ?? []
        default:break
        }
        guard let c = clip else {return []}
        switch panel {
        case .frame:return frame(c)
        case .colour:return colour(c)
        case .effects:return effects(c)
        case .sound:return sound(c)
        case .speed:return speed(c)
        case .blur:return blur(c)
        case .join:return join(c)
        case .steady:return steady(c)
        case .still:return still(c)
        default:return []
        }
    }
    private func frame(_ c:Clip)->[Knob] {
        let format = m.project.format,f = c.framing(format)
        func zoomed(_ v:Double)->Framing {var n = f;n.zoom = v;return n}
        return [
            .dial("Powiększenie","plus.magnifyingglass",f.zoom,1...4,1,text:{Say.number($0,2)+"×"},live:{v in m.liveEdit {$0.reframe(zoomed(v),format)}}) {v in m.edit {$0.reframe(zoomed(v),format)}},
            .list("Dopasowanie","arrow.up.left.and.arrow.down.right",[(true,"Wypełnij"),(false,"Cały obraz")],f.fills(format.size)) {v in var n = f;n.fit = v ? .fill:.whole;m.edit {$0.reframe(n,format)}},
            .act(seeking ? "Szukam…":"Na osobę",off:seeking) {seeking = true;Task {await m.aim();seeking = false}},
            .flag("Powolny najazd",c.ends[format.rawValue] != nil) {on in m.edit {$0.ends[format.rawValue] = on ? Clip.nearer(f):nil}},
            .act("Zeruj",off:f==Framing() && c.ends[format.rawValue]==nil) {m.edit {$0.setFraming(Framing(),format);$0.ends[format.rawValue] = nil}}
        ]
    }
    private static let colours:[(String,String,WritableKeyPath<Grade,Double>,Double)] = [("Ekspozycja","sun.max",\.exposure,2),("Kontrast","circle.righthalf.filled",\.contrast,1),("Światła","sun.haze",\.highlights,1),("Cienie","moon",\.shadows,1),("Temperatura","thermometer.medium",\.temperature,1),("Odcień","drop",\.tint,1),("Nasycenie","paintpalette",\.saturation,1)]
    private func colour(_ c:Clip)->[Knob] {
        let styles = [(String?.none,"Bez stylu")]+Styles.built.map{(Optional($0.id),$0.name)}
        func wear(_ id:String?)->Worn? {Styles.built.first{$0.id==id}.map{Worn(style:$0,strength:c.worn?.strength ?? 1)}}
        var out:[Knob] = [.list("Styl","wand.and.stars",styles,c.worn?.style.id,live:{id in m.liveEdit {$0.worn = wear(id)}}) {id in m.edit {$0.worn = wear(id)}}]
        if let w = c.worn {out.append(.dial("Siła","chart.bar.fill",w.strength,0...1,1,text:percent,live:{v in m.liveEdit {$0.worn?.strength = v}}) {v in m.edit {$0.worn?.strength = v}})}
        for (n,icon,k,top) in Self.colours {
            out.append(.dial(n,icon,c.grade[keyPath:k],-top...top,text:{(abs($0)<0.005 ? "":$0>0 ? "+":"−")+Say.number(abs($0),2)},live:{v in m.liveEdit {$0.grade[keyPath:k] = v}}) {v in m.edit {$0.grade[keyPath:k] = v}})
        }
        out.append(.list("Nagranie w LOG","camera.aperture",[(Profile?.none,"Nie")]+Profile.allCases.map{(Optional($0),$0.title)},c.grade.profile) {p in m.edit {$0.grade.profile = p;if p != nil {$0.grade.inputLut = nil}}})
        out.append(.list("Porównanie","square.split.2x1",[(GradeTable.Compare.graded,"Po"),(.original,"Przed"),(.split,"Pół na pół")],m.compare,live:{m.compare = $0}) {m.compare = $0})
        out.append(all("Ten sam kolor") {x in x.worn = c.worn;for (_,_,k,_) in Self.colours {x.grade[keyPath:k] = c.grade[keyPath:k]}})
        out.append(.act("Zeruj",off:c.worn==nil && Self.colours.allSatisfy{c.grade[keyPath:$0.2]==0}) {m.edit {x in x.worn = nil;for (_,_,k,_) in Self.colours {x.grade[keyPath:k] = 0}}})
        return out
    }
    private func effects(_ c:Clip)->[Knob] {
        let kinds = Trick.Kind.allCases.filter{$0.group != .person},t = c.trick(spot),k = spot
        func with(_ f:(inout Trick)->Void)->Trick {var n = t ?? Trick(k);f(&n);return n}
        // What is only tried is seen at the line, although it would come somewhere else.
        func tried(_ x:Trick.Kind)->Trick {var n = Trick(x);if x.timed,let i = m.pick {n.hits = c.pinned([max(0,min(c.length-0.05,m.head.t-m.project.offset(i)-0.04))])};return n}
        var pick = Knob.list("Efekt",spot.icon,kinds.map{($0,(c.trick($0) != nil ? "✓ ":"")+$0.title)},spot,note:tr("\(c.tricks.count) z \(Trick.most)"),live:{x in m.liveEdit {if $0.trick(x)==nil {$0.setTrick(tried(x))}}}) {spot = $0}
        pick.changed = !c.tricks.isEmpty
        pick.extra = (t==nil ? "Dodaj":"Wyłącz",{
            if t != nil {m.edit {$0.tricks.removeAll{$0.kind==k}}}
            else if c.tricks.count>=Trick.most {say(tr("Ujęcie ma już \(Trick.most) efektów"))}
            else {m.edit {$0.setTrick(.fresh(k,$0))};replay()}
        })
        var out = [pick]
        guard let t else {return out}
        out.append(.dial("Siła","chart.bar.fill",t.power,0.05...1,k.usual,text:percent,live:{v in m.liveEdit {$0.setTrick(with{$0.power = v})}}) {v in m.edit {$0.setTrick(with{$0.power = v})}})
        if k.sided {out.append(.dial("Kierunek","arrow.left.and.right",t.side,-1...1,text:{abs($0)<0.05 ? tr("prosto"):$0<0 ? tr("w lewo"):tr("w prawo")},live:{v in m.liveEdit {$0.setTrick(with{$0.side = v})}}) {v in m.edit {$0.setTrick(with{$0.side = abs(v)<0.05 ? 0:v})}})}
        // Chosen moments are short flashes already.
        if k.blinks,t.hits.isEmpty {
            out.append(.dial("Miganie","lightbulb",t.blink,0...3,text:Trick.pace,live:{v in m.liveEdit {$0.setTrick(with{$0.blink = Trick.tidy(v)})}}) {v in m.edit {$0.setTrick(with{$0.blink = Trick.tidy(v)})};replay()})
            if t.blink>0 {out.append(.dial("Siła migania","circle.lefthalf.filled",t.dip,Trick.dips,1,text:percent,live:{v in m.liveEdit {$0.setTrick(with{$0.dip = v})}}) {v in m.edit {$0.setTrick(with{$0.dip = v})};replay()})}
        }
        if k.timed {
            let n = c.hits(t).count,start = m.pick.map{m.project.offset($0)} ?? 0
            let marks = m.pulse.filter{$0.t>=start-0.001 && $0.t<start+c.length-0.05},strong = marks.filter{$0.strong}
            out.append(.act("Tutaj") {
                var got:[Double] = []
                for s in (t.hits+c.pinned([max(0,min(c.length-0.05,m.head.t-start))])).sorted() where got.last.map({s>$0+0.05}) ?? true {got.append(s)}
                m.edit {$0.setTrick(with{$0.hits = Array(got.prefix(Trick.mostHits))})};say(tr("Efekt w miejscu kreski"))
            })
            out.append(.act(m.beating.isEmpty ? "Do rytmu":"Słucham…",off:marks.isEmpty) {m.edit {$0.setTrick(with{$0.hits = c.pinned((strong.isEmpty ? marks:strong).map{$0.t-start})})};replay()})
            out.append(.act(n==0 ? "Czyść":tr("Czyść (\(n))"),off:t.hits.isEmpty) {m.edit {$0.setTrick(with{$0.hits = []})}})
        }
        out.append(.act("Pokaż",replay))
        out.append(.act("Na cały film",off:alone) {if let i = m.pick {m.change(resume:true) {$0.spreadTrick(i,k)}};say(k.title+tr(" w całym filmie"))})
        return out
    }
    private func sound(_ c:Clip)->[Knob] {
        let long = min(3,max(0.1,c.length)),none = silent ? tr("To nagranie nie ma dźwięku"):nil
        return [
            .dial("Głośność","speaker.wave.2",c.volume,0...2,1,text:percent,note:none) {v in m.edit {$0.volume = v;$0.muted = false}},
            .dial("Narastanie","arrow.up.right",c.fadeIn,0...long,text:seconds) {v in m.edit {$0.fadeIn = v}},
            .dial("Zanikanie","arrow.down.right",c.fadeOut,0...long,text:seconds) {v in m.edit {$0.fadeOut = v}},
            .dial("Usuń wiatr","wind",c.wind,0...1,text:percent) {v in m.edit {$0.wind = (v*10).rounded()/10}},
            .flag("Wycisz",c.muted) {on in m.edit {$0.muted = on}},
            all("Ta sama głośność") {$0.volume = c.volume;$0.muted = c.muted}
        ]
    }
    private func song(_ l:Layer)->[Knob] {
        let c = l.clip
        return [
            .dial("Głośność","speaker.wave.2",c.volume,0...1.5,0.7,text:percent) {v in m.editSong {$0.clip.volume = v}},
            .dial("Zacznij od","arrow.right.to.line",c.start,0...max(0.1,l.limit-1),text:{Say.short($0)}) {v in m.editSong {l in
                let whole = l.clip.end>=l.limit-0.01,long = l.clip.span
                l.clip.start = v;l.clip.end = whole ? l.limit:min(l.limit,v+long)
            }},
            .dial("Narastanie","arrow.up.right",c.fadeIn,0...5,text:seconds) {v in m.editSong {$0.clip.fadeIn = v}},
            .dial("Zanikanie","arrow.down.right",c.fadeOut,0...5,1.5,text:seconds) {v in m.editSong {$0.clip.fadeOut = v}},
            .flag("Ścisz pod mową",l.duck>0) {on in m.editSong {$0.duck = on ? 0.6:0}},
            .flag("Tylko do montażu",l.guide) {on in m.editSong {$0.guide = on}}
        ]
    }
    private func speed(_ c:Clip)->[Knob] {
        let ramp = varied || !c.constant
        func real(_ v:Double)->Double {max(0.25,min(4,(exp2(v)*20).rounded()/20))}
        func text(_ v:Double)->String {let r = real(v);return Say.number(r,abs(r*10-(r*10).rounded())<0.01 ? 1:2)+"×"}
        func dial(_ n:String,_ icon:String,_ v:Double,_ f:@escaping (Double)->Void)->Knob {.dial(n,icon,log2(v),-2...2,stops:[-1,1,log2(3)],text:text,note:tr("Ujęcie: \(seconds(c.length))")) {f(real($0))}}
        var out:[Knob] = []
        if ramp {
            out.append(.list(tr("Przebieg",en:"Curve"),"point.topleft.down.to.point.bottomright.curvepath",[(String?.none,"Własny")]+Pace.ready.map{(Optional($0.word),$0.title)},Pace.word(c)) {w in
                if let r = Pace.ready.first(where:{$0.word==w}) {m.pace {try $0.setPace($1,r.pace)}} else {m.pace {try $0.setSpeed($1,c.speed,c.speedEnd)}}
            })
            out.append(dial("Na początku","arrow.right.to.line",c.speed) {v in m.pace {try $0.setSpeed($1,v,c.speedEnd)}})
            out.append(dial("Na końcu","arrow.left.to.line",c.speedEnd) {v in m.pace {try $0.setSpeed($1,c.speed,v)}})
        } else {out.append(dial("Prędkość","gauge.with.needle",c.speed) {v in m.pace {try $0.setSpeed($1,v,v)}})}
        out.append(.flag("Zmienna",ramp) {on in varied = on;now = nil;if !on,!c.constant {m.pace {try $0.setSpeed($1,1,1)}}})
        out.append(.flag("Płynne zwolnienie",c.smooth) {on in m.edit {$0.smooth = on}})
        out.append(.act("Pokaż",replay))
        return out
    }
    private func blur(_ c:Clip)->[Knob] {
        enum Way {case even,up,down}
        let top = max(c.rush,c.rushEnd),way:Way = c.rush==c.rushEnd ? .even:c.rush<c.rushEnd ? .up:.down
        func set(_ x:inout Clip,_ v:Double,_ w:Way) {x.rush = w == .up ? 0:v;x.rushEnd = w == .down ? 0:v}
        let faint = c.blend>0 && fps>0 && Clip.samples(c.blend,speed:max(c.speed,c.speedEnd),fps:fps,out:Double(m.project.fps))<2
        var out:[Knob] = [
            .dial("Smuga","line.3.horizontal.decrease",c.blend,0...1,text:percent,note:faint ? "Prawie nie widać, przyspiesz ujęcie":nil) {v in m.edit {$0.blend = v<0.02 ? 0:v}},
            .dial("Pęd","rays",top,0...1,text:percent,live:{v in m.liveEdit {set(&$0,v,way)}}) {v in m.edit {set(&$0,v<0.02 ? 0:v,way)}}
        ]
        if top>0 {
            out.append(.list("Przebieg pędu","chart.line.uptrend.xyaxis",[(Way.even,"Stały"),(.up,"Rośnie"),(.down,"Maleje")],way) {w in m.edit {set(&$0,top,w)}})
            if c.trail != nil {out.append(.flag("Środek za obiektem",c.spotFollows) {on in m.edit {$0.spotFollows = on}})}
        }
        out.append(.act("Pokaż",replay));out.append(all("To samo rozmycie") {$0.blend = c.blend;$0.rush = c.rush;$0.rushEnd = c.rushEnd})
        return out
    }
    private func join(_ c:Clip)->[Knob] {
        guard let i = m.pick,i>0 else {return [.act("Pierwsze ujęcie nie ma przejścia. Idź do ujęcia 2",off:alone) {m.choose(m.project.clips[1].id);m.open(.join)}]}
        let short = m.project.joint(i).flatMap{r in c.join.flatMap{r.length<$0.length-0.01 ? tr("Skrócone do ")+seconds(r.length):nil}}
        var out:[Knob] = [.list("Przejście","square.on.square.dashed",[(Join.Kind?.none,"Cięcie")]+Join.Kind.allCases.map{(Optional($0),$0.title)},c.join?.kind) {k in m.join(k.map{Join(kind:$0,length:c.join?.length ?? 0.5)})}]
        if let j = c.join {
            out.append(.dial("Długość","clock",j.length,0.2...3,0.5,text:seconds,note:short) {v in var n = j;n.length = v;m.join(n)})
            out.append(.act("Pokaż") {m.join(j)});out.append(.act("Tak samo wszędzie",off:m.project.clips.count<3) {m.join(j,everywhere:true);say(tr("To samo przejście wszędzie"))})
        }
        return out
    }
    private func steady(_ c:Clip)->[Knob] {
        let levels = [(0.0,"Brak"),(0.3,"Lekko"),(0.6,"Średnio"),(1.0,"Mocno")]
        let near = c.steady>0 && m.working==nil ? PrepShelf.shared.steady(c).map{tr("Obraz przybliżony o ")+percent($0.zoom-1)}:nil
        return [.list("Stabilizacja","camera.metering.center.weighted",levels,levels.min{abs($0.0-c.steady)<abs($1.0-c.steady)}?.0,note:near) {v in m.edit {$0.steady = v}},
            all("Ta sama stabilizacja") {$0.steady = c.steady}]
    }
    private func still(_ c:Clip)->[Knob] {
        if let s = c.show {
            return [.list("Zdjęcia","photo.on.rectangle",Show.Kind.allCases.map{($0,$0.title)},s.kind) {k in m.group(k);replay()},
                .dial("Czas","clock",min(15,c.length),0.3...15,Still.length,text:seconds) {v in m.hold(v)},.act("Pokaż",replay)]
        }
        let (d,p) = c.drifting(m.project.format)
        var out:[Knob] = [.list("Ruch","arrow.up.left.and.down.right.magnifyingglass",Drift.allCases.map{($0,$0.title)},d,live:{x in m.liveDrift(x,p)}) {x in m.drift(x,p);if x != .none {replay()}}]
        if d != .none {out.append(.dial("Siła","chart.bar.fill",p,0.02...0.6,Drift.usual,text:percent,live:{v in m.liveDrift(d,v)}) {v in m.drift(d,v)})}
        out.append(.dial("Czas","clock",min(15,c.length),0.3...15,Still.length,text:seconds) {v in m.hold(v)})
        out.append(.act("Pokaż",replay))
        out.append(.act("Różny na wszystkich",off:m.project.clips.filter{$0.still}.count<2) {m.driftAll();say(tr("Każde zdjęcie rusza się inaczej"))})
        return out
    }
    private func title(_ t:Title)->[Knob] {
        let id = t.id,faces = TitlePanel.faces
        var ink = Knob.list("Kolor","paintpalette",Title.inks.map{($0,$0.title)},t.ink,live:{v in m.liveTitle(id) {$0.ink = v}}) {v in m.editTitle(id) {$0.ink = v}}
        ink.inks = Title.inks.map{$0.paint}
        var second = Knob.list("Ważne słowa","highlighter",Title.inks.map{($0,$0.title)},t.second,live:{v in m.liveTitle(id) {$0.second = v}}) {v in m.editTitle(id) {$0.second = v}}
        second.inks = ink.inks
        return [
            .list("Czcionka","textformat",faces,t.font,faces:faces.map{$0.0},live:{f in m.liveTitle(id) {$0.font = f}}) {f in m.editTitle(id) {$0.font = f}},
            ink,
            .list("Wygląd","a.square",Title.Dress.allCases.map{($0,$0.title)},t.dress,live:{v in m.liveTitle(id) {$0.dress = v}}) {v in m.editTitle(id) {$0.dress = v}},
            .list("Osoba","person.and.background.dotted",Title.Person.allCases.map{($0,$0.title)},t.person,live:{v in m.liveTitle(id) {$0.person = v}}) {v in m.editTitle(id) {$0.person = v}},
            second,
            .list("Animacja","sparkles",TitlePanel.moves,t.move) {v in m.move(id,v)},
            .dial("Wielkość","textformat.size",t.size,0.5...2,1,text:percent,live:{v in m.liveTitle(id) {$0.size = v}}) {v in m.editTitle(id) {$0.size = v}},
            .dial("Czas","clock",min(t.length,15),0.2...15,3,text:seconds) {v in m.editTitle(id) {$0.length = v}},
            .act("Pisz") {m.pause();m.writing = id},
            .flag("Łagodnie",t.soft) {on in m.editTitle(id) {$0.soft = on}},
            .act("Taki sam wszędzie",off:m.project.titles.count<2) {m.dress(t);say(tr("Taki wygląd we wszystkich napisach"))}
        ]
    }
    private func bars(_ b:Bars)->[Knob] {
        let usual = Bars.cinema(m.project.format)
        return [
            .dial("Wysokość","rectangle.compress.vertical",b.share(m.project.format),Bars.heights,usual,text:percent,live:{v in m.liveBars {$0.height = v}}) {v in m.editBars {$0.height = abs(v-usual)<0.003 ? nil:v}},
            .dial("Wsuwanie","arrow.up.right",b.slideIn,Bars.slides,0.7,text:seconds) {v in m.editBars {$0.slideIn = v}},
            .dial("Wysuwanie","arrow.down.right",b.slideOut,Bars.slides,0.7,text:seconds) {v in m.editBars {$0.slideOut = v}},
            .act("Pokaż") {if let s = m.project.shown(b) {m.go(max(0,s.from-0.3));m.play()}},
            .act("Na cały film") {m.change {p in p.bars.removeAll{$0.id != b.id};_ = try p.addBars(over:0,p.length,like:b)}}
        ]
    }
}

// MARK: tools on the wheel
private struct WheelDeeds:View {
    @ObservedObject var m:Montage
    let head:Playhead           // not observed: while the film plays, the wheel need not be drawn with every frame
    @State private var line = 0.0
    let wheel:WheelHand,acts:Acts,room:CGSize,size:WheelSize,left:Bool,clear:Double,busy:Bool,news:Bool,say:(String)->Void
    var body:some View {
        let _ = line,(t,all) = fields
        WheelList(wheel:wheel,title:t,slices:all,room:room,size:size,left:left,clear:clear,busy:busy,news:news,say:say,heart:m.pick==nil ? nil:WheelHeart(playing:m.playing,toggle:{m.toggle()},next:next)) {m.choose(nil)}
            .onReceive(head.$t) {if !m.playing,line != $0 {line = $0}}
    }
    // After the last shot comes the first one. A film that plays goes on from there.
    private func next() {
        guard let i = m.pick else {return}
        let all = m.project.clips,n = (i+1)%all.count,on = m.playing
        guard n != i else {say(tr("To jedyne ujęcie"));return}
        m.choose(all[n].id);m.go(m.project.offset(n));if on {m.play()}
    }
    // What is set now, for the middle of the wheel.
    private func worth(_ n:String)->String? {
        guard let i = m.pick else {return nil};let c = m.project.clips[i]
        switch n {
        case "Kolor":return c.worn.map{trName($0.style.name)}
        case "Prędkość":return c.constant ? Say.number(c.speed,2)+"×":tr("zmienna")
        case "Dźwięk":return c.muted ? tr("wyciszony"):percent(c.volume)
        default:return nil
        }
    }
    // The lens says for a moment what it has just done, but only when it was done.
    private func done(_ n:String,_ icon:String,_ stay:Bool,_ act:@escaping ()->Void)->()->Void {
        guard kind == .lens,!stay else {return act}
        return {let was = m.project,p = wheel.at ?? CGPoint(x:room.width/2,y:room.height/2);act();if m.project != was,m.panel==nil {wheel.say(n,icon,p)}}
    }
    @AppStorage("menuKind") private var kind = MenuKind.side
    @AppStorage("wheelFull") private var full = false
    // On the full wheel a longer touch goes right into these.
    private static let deep:Set<String> = ["Kadr","Ruch","Kolor","Efekty","Dźwięk","Prędkość","Rozmycie","Przejście","Stabilizacja","Ustawienia"]
    private var fields:(String,[Petal]) {
        let d = Deeds(m:m,t:head.t,acts:acts),now = d.now {},more = d.more,ai = Petal(name:"Asystent AI",icon:"",ai:true,act:acts.ai)
        func one(_ n:String,_ as:String? = nil,_ tint:Petal.Tint = .plain,stay:Bool = false)->Petal? {(now.first{$0.name==n} ?? more.first{$0.name==n}).map{Petal(name:`as` ?? $0.name,icon:$0.icon,tint:tint,off:$0.off,changed:$0.on,stay:stay,deep:full && Self.deep.contains(n),value:worth(n),act:done($0.name,$0.icon,stay,$0.act))}}
        func fan(_ n:String,_ icon:String,tint:Petal.Tint = .plain,_ s:[Petal?])->Petal? {let s = s.compactMap{$0};return s.isEmpty ? nil:Petal(name:n,icon:icon,tint:tint,changed:s.contains{$0.changed},sub:s)}
        // Opens a tool on one of its settings.
        func set(_ n:String,_ icon:String,_ p:Montage.Panel,_ tint:Petal.Tint = .plain)->Petal? {Petal(name:n,icon:icon,tint:tint,deep:true) {wheel.want = n;m.open(p)}}
        if full,let i = m.pick {
            let still = m.project.clips[i].still
            return (tr("Ujęcie \(i+1)"),[ai,one("Podziel"),fan("Kadr","crop",[one("Ruch"),one("Kadr"),one("Stabilizacja"),one("Podział ekranu"),one("Śledzenie")]),one("Kolor"),
                fan("Efekty","sparkles",[one("Efekty","Wybierz"),one("Przejście"),one("Usuń obiekt")]),fan(tr("Tempo",en:"Speed"),"gauge.with.needle",[one("Prędkość"),one("Rozmycie")]),
                still ? nil:fan("Dźwięk","speaker.wave.2",tint:.sound,[one("Dźwięk","Głośność",.sound),one("Oddziel dźwięk","Oddziel",.sound)]),
                fan("Ujęcie","film",[one("Początek tutaj","Początek"),one("Koniec tutaj","Koniec"),one("Powiel"),one("W lewo",stay:true),one("W prawo",stay:true)]),one("Usuń")].compactMap{$0})
        }
        if full,let id = m.chosen {
            let bin = one("Usuń")
            switch m.project.sort(id:id) {
            case .title:return (tr("Napis"),[ai,one("Pisz",nil,.words),set("Czcionka","textformat",.title,.words),set("Kolor","paintpalette",.title,.words),set("Wygląd","a.square",.title,.words),set("Animacja","sparkles",.title,.words),set("Wielkość","textformat.size",.title,.words),one("Ważne słowa",nil,.words),bin].compactMap{$0})
            case .bars:return (tr("Pasy kinowe"),[ai,set("Wysokość","rectangle.compress.vertical",.bars),set("Wsuwanie","arrow.up.right",.bars),set("Wysuwanie","arrow.down.right",.bars),bin].compactMap{$0})
            case .sound:return (tr("Muzyka"),[ai,set("Głośność","speaker.wave.2",.music,.sound),set("Narastanie","arrow.up.right",.music,.sound),set("Zanikanie","arrow.down.right",.music,.sound),fan("Tnij","scissors",[one("Podziel"),one("Potnij na dźwięki"),one("Początek tutaj"),one("Koniec tutaj")]),one("Zapisz dźwięk",nil,.sound),one("Rytm",nil,.sound),one("Zmień utwór",nil,.sound),bin].compactMap{$0})
            default:break
            }
        }
        if let i = m.pick {
            let still = m.project.clips[i].still
            // The rest of the tools is in the panels: steadying and following beside the frame, blur beside the speed.
            return (tr("Ujęcie \(i+1)"),[ai,one("Podziel"),one("Kadr") ?? one("Ruch"),one("Kolor"),one("Efekty"),still ? nil:one("Prędkość",tr("Tempo",en:"Speed")),one("Dźwięk",nil,.sound),
                fan("Ujęcie","film",[one("Początek tutaj","Początek"),one("Koniec tutaj","Koniec"),one("Powiel"),one("W lewo",stay:true),one("W prawo",stay:true)]),one("Usuń")].compactMap{$0})
        }
        if let id = m.chosen {
            let bin = one("Usuń")
            switch m.project.sort(id:id) {
            case .title:return (tr("Napis"),[ai,one("Pisz",nil,.words),one("Wygląd",nil,.words),one("Ważne słowa",nil,.words),bin].compactMap{$0})
            case .bars:return (tr("Pasy kinowe"),[ai,one("Ustawienia"),bin].compactMap{$0})
            case .trick:return (m.tricked?.kind.title ?? tr("Efekt"),[ai,one("Ustawienia"),bin].compactMap{$0})
            case .sound:return (tr("Muzyka"),[ai,one("Ustawienia",nil,.sound),fan("Tnij","scissors",[one("Podziel"),one("Potnij na dźwięki"),one("Początek tutaj"),one("Koniec tutaj")]),one("Zapisz dźwięk",nil,.sound),one("Rytm",nil,.sound),one("Zmień utwór",nil,.sound),bin].compactMap{$0})
            default:return (tr("Obraz"),[ai,one("Podziel"),one("Początek tutaj"),one("Koniec tutaj"),bin].compactMap{$0})
            }
        }
        let none = m.project.clips.isEmpty ? tr("Najpierw dodaj film"):nil
        return ("Zmora",[ai,one("Biblioteka"),fan("Preset","movieclapper",[one("Preset","Wybierz"),one("Zapisz jako preset","Zapisz swój")]),one("Podziel"),
            one("Muzyka",nil,.sound),one("Napis",nil,.words),one("Kolor"),
            fan("Teksty","captions.bubble",tint:.words,[one("Dyktuj napisy","Dyktuj",.words),one("Napisy z mowy","Z mowy",.words),one("Lista napisów","Lista",.words),one("Napisy z pliku SRT","Z pliku SRT",.words)]),
            fan("Więcej","ellipsis",[one("Cięcia do rytmu","Do rytmu"),one("Pasy kinowe"),one("Format i klatki","Format"),one("Menu"),one("Proxy"),one("Instrukcja")]),
            Petal(name:"Eksport",icon:"square.and.arrow.up",off:none,act:acts.export)].compactMap{$0})
    }
}
