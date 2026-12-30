import SwiftUI

// A row of small choices that can be moved sideways.
struct Chips<X:Hashable>:View {
    struct One {let id:X,name:String,icon:String?,on:Bool}
    let all:[One],now:X?,pick:(X)->Void
    var body:some View {
        ScrollViewReader {bar in
            ScrollView(.horizontal) {
                HStack(spacing:6) {
                    ForEach(all,id:\.id) {o in
                        let here = o.id==now
                        Button {pick(o.id)} label:{
                            HStack(spacing:6) {
                                if let i = o.icon {Image(systemName:i).font(.system(size:14)).foregroundStyle(o.on ? Shade.copper:Shade.faint)}
                                Text(trName(o.name)).font(.subheadline)
                                if o.on,o.icon != nil {Image(systemName:"checkmark").font(.caption2.bold()).foregroundStyle(Shade.copper)}
                            }.padding(.horizontal,13).frame(minHeight:32).background(here || o.on ? Shade.glow:Shade.card,in:RoundedRectangle(cornerRadius:10))
                            .overlay(RoundedRectangle(cornerRadius:10).stroke(here ? Shade.copper:.clear,lineWidth:1.5)).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(o.on || here ? .isSelected:[]).id(o.id)
                    }
                }.padding(.horizontal,1)
            }.scrollIndicators(.hidden).onAppear {if let now {bar.scrollTo(now,anchor:.center)}}
        }
    }
}
extension Trick {
    // Tenths are enough. Near zero it stays on.
    static func tidy(_ v:Double)->Double {v<0.3 ? 0:min(3,max(0.5,(v*10).rounded()/10))}
    static func pace(_ v:Double)->String {let b = tidy(v);return b==0 ? tr("wyłączone"):Say.number(b,1)+tr(" na s")}
}
extension Trick.Kind {
    var icon:String {
        switch self {
        case .snow:"snowflake";case .rain:"cloud.rain";case .fog:"cloud.fog";case .lightning:"bolt";case .rays:"sun.max"
        case .soft:"person.crop.rectangle";case .solo:"person.fill"
        case .shake:"waveform.path";case .push:"arrow.up.left.and.arrow.down.right";case .punch:"burst"
        case .flash:"light.max";case .glitch:"tv";case .strobe:"rays";case .negative:"circle.righthalf.filled";case .echo:"square.3.layers.3d"
        case .film:"film";case .comic:"text.bubble";case .pixels:"squareshape.split.3x3";case .kaleidoscope:"hexagon";case .mirror:"rectangle.split.2x1"
        case .cloud:"aqi.medium";case .ascii:"character.textbox";case .xray:"waveform.path.ecg.rectangle";case .bones:"figure.stand"
        }
    }
}
// Effects of one shot. Cutting out a person is left to the Mac.
struct EffectsPanel:View {
    @ObservedObject var m:Montage
    let clip:Clip
    @State private var group = Trick.Group.weather
    @State private var kind:Trick.Kind?
    private var now:Trick? {kind.flatMap{clip.trick($0)}}
    private var full:Bool {clip.tricks.count>=Trick.most}
    var body:some View {
        Group {
            Choice(all:[(.weather,"Pogoda"),(.motion,"Ruch"),(.accent,"Akcenty"),(.style,"Styl")],now:group) {g in group = g;kind = clip.tricks.first{$0.kind.group==g}?.kind}
            Chips(all:Trick.Kind.allCases.filter{$0.group==group}.map{.init(id:$0,name:$0.title,icon:$0.icon,on:clip.trick($0) != nil)},now:now?.kind) {k in
                if clip.trick(k) != nil {kind = k} else if !full {kind = k;m.edit {$0.setTrick(.fresh(k,$0))};show()}
            }.id(group)
            if full {Text(tr("Ujęcie ma już \(Trick.most) efektów, więcej się nie zmieści.")).font(.footnote).foregroundStyle(Shade.copper)}
            if let t = now {
                Dial(name:"Siła",value:t.power,range:0.05...1,usual:t.kind.usual,text:percent,live:{v in m.liveEdit {$0.setTrick(with(t){$0.power = v})}}) {v in m.edit {$0.setTrick(with(t){$0.power = v})}}
                if t.kind.sided {
                    Dial(name:"Kierunek",value:t.side,range:-1...1,text:{abs($0)<0.05 ? tr("prosto"):$0<0 ? tr("w lewo"):tr("w prawo")},live:{v in m.liveEdit {$0.setTrick(with(t){$0.side = v})}}) {v in m.edit {$0.setTrick(with(t){$0.side = abs(v)<0.05 ? 0:v})}}
                }
                if t.kind.blinks {
                    // Always there: a row that came during the drag would push the slider away from the finger.
                    Dial(name:"Miganie",value:t.blink,range:0...3,text:Trick.pace,live:{v in m.liveEdit {$0.setTrick(with(t){$0.blink = Trick.tidy(v)})}}) {v in m.edit {$0.setTrick(with(t){$0.blink = Trick.tidy(v)})};show()}.disabled(!t.hits.isEmpty).opacity(t.hits.isEmpty ? 1:0.4)
                    Dial(name:"Siła migania",value:t.dip,range:Trick.dips,usual:1,text:percent,live:{v in m.liveEdit {$0.setTrick(with(t){$0.dip = v})}}) {v in m.edit {$0.setTrick(with(t){$0.dip = v})};show()}.disabled(t.blink==0 || !t.hits.isEmpty).opacity(t.blink>0 && t.hits.isEmpty ? 1:0.4)
                }
                if t.kind.timed {moments(t)}
                HStack(spacing:8) {
                    Button(tr("Wyłącz")) {kind = nil;m.edit {$0.tricks.removeAll{$0.kind==t.kind}}}.buttonStyle(Key(height:32))
                    Button(tr("Pokaż")) {show()}.buttonStyle(Key(height:32))
                    Button(tr("Na cały film")) {if let i = m.pick {m.change(resume:true) {$0.spreadTrick(i,t.kind)}}}.buttonStyle(Key(height:32)).disabled(m.project.clips.count<2)
                }.lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .onAppear {if let k = m.spotted {m.spotted = nil;group = k.group;kind = k} else if let t = clip.tricks.first(where:{$0.kind.group != .person}) {group = t.kind.group;kind = t.kind}}
        .onChange(of:clip.id) {if now==nil {kind = nil}}
    }
    private func with(_ t:Trick,_ f:(inout Trick)->Void)->Trick {var n = t;f(&n);return n}
    // Without chosen moments an accent comes once at the start, and the others last the whole shot.
    @ViewBuilder private func moments(_ t:Trick)->some View {
        let n = clip.hits(t).count,start = m.pick.map{m.project.offset($0)} ?? 0,music = m.project.layers.contains{m.project.sort($0) == .muzyka}
        let marks = m.pulse.filter{$0.t>=start-0.001 && $0.t<start+clip.length-0.05},strong = marks.filter{$0.strong}
        HStack(spacing:8) {
            Button(tr("Tutaj")) {add(t,[m.head.t-start])}.buttonStyle(Key(height:32)).accessibilityLabel(tr("Efekt w miejscu kreski"))
            Button(!m.beating.isEmpty ? tr("Słucham…"):tr("Do rytmu")) {m.edit {$0.setTrick(with(t){$0.hits = clip.pinned((strong.isEmpty ? marks:strong).map{$0.t-start})})};show()}.buttonStyle(Key(height:32)).disabled(marks.isEmpty)
            Button(n==0 ? tr("Czyść"):tr("Czyść (\(n))")) {m.edit {$0.setTrick(with(t){$0.hits = []})}}.buttonStyle(Key(height:32)).disabled(t.hits.isEmpty)
        }.lineLimit(1).minimumScaleFactor(0.8).onAppear {if music {m.listen()}}
    }
    private func add(_ t:Trick,_ at:[Double]) {
        var out:[Double] = []
        for s in (t.hits+clip.pinned(at.map{max(0,min(clip.length-0.05,$0))})).sorted() where out.last.map({s>$0+0.05}) ?? true {out.append(s)}
        m.edit {$0.setTrick(with(t){$0.hits = Array(out.prefix(Trick.mostHits))})}
    }
    private func show() {m.playTrick(kind)}
}
// Blur of movement: a trail behind everything that moves, and rush towards the middle.
struct BlurPanel:View {
    @ObservedObject var m:Montage
    let clip:Clip
    @State private var fps = 0.0
    private enum Shape:Hashable {case even,up,down}
    private var shape:Shape {clip.rush==clip.rushEnd ? .even:clip.rush<clip.rushEnd ? .up:.down}
    private var top:Double {max(clip.rush,clip.rushEnd)}
    private func set(_ c:inout Clip,_ v:Double,_ s:Shape) {c.rush = s == .up ? 0:v;c.rushEnd = s == .down ? 0:v}
    var body:some View {
        Group {
            Dial(name:"Smuga",value:clip.blend,range:0...1,text:percent) {v in m.edit {$0.blend = v<0.02 ? 0:v}}
            if clip.blend>0,fps>0,Clip.samples(clip.blend,speed:max(clip.speed,clip.speedEnd),fps:fps,out:Double(m.project.fps))<2 {Text(tr("Smugi prawie nie widać przy tej prędkości. Przyspiesz ujęcie.")).font(.footnote).foregroundStyle(Shade.copper)}
            Dial(name:"Pęd",value:top,range:0...1,text:percent,live:{v in m.liveEdit {set(&$0,v,shape)}}) {v in m.edit {set(&$0,v<0.02 ? 0:v,shape)}}
            // Always there: a row that came during the drag would push the slider away from the finger.
            Choice(all:[(Shape.even,"Stały"),(.up,"Rośnie"),(.down,"Maleje")],now:top>0 ? shape:nil) {s in m.edit {set(&$0,top,s)}}.disabled(top==0).opacity(top>0 ? 1:0.4)
            if top>0,clip.trail != nil {Flag("Środek pędu za obiektem",clip.spotFollows) {on in m.edit {$0.spotFollows = on}}}
            HStack(spacing:8) {
                Button(tr("Pokaż")) {if let i = m.pick {m.pause();m.go(m.project.offset(i));m.play()}}.buttonStyle(Key(height:32))
                Button(tr("Na cały film")) {let c = clip;m.edit(all:true) {$0.blend = c.blend;$0.rush = c.rush;$0.rushEnd = c.rushEnd}}.buttonStyle(Key(height:32)).disabled(m.project.clips.count<2)
            }
        }.task(id:clip.path) {fps = (try? await MediaCache.shared.get(clip.path).fps) ?? 0}
    }
}
