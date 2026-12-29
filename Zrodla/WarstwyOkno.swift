import SwiftUI

// Size, place and turn of a picture in the frame, with handles on the preview.
extension Studio {
    // Handles are for a picture that lies over others or that was already placed. A plain clip is framed by dragging as before.
    var shaping:Bool {
        guard handles,ready,!playing,!pointing,picking==nil,eraser.aim==nil,eraser.draft==nil,activeMask==nil,caption==nil,let c=target,let at=reach(of:c) else {return false}
        return at.contains(position) && (chosen.map{$0.kind == .video && $0.pane==nil} ?? false || !c.covers(slot))
    }
    // When the chosen picture is on screen.
    func reach(of c:Clip)->ClosedRange<Double>? {
        if let l=chosen {return l.kind == .video && !l.off ? project.visible(l).map{$0.0...($0.0+$0.1.length)}:nil}
        return project.clips.indices.contains(index) && !project.main.hidden ? project.offset(index)...project.offset(index+1):nil
    }
    // Tools that work on the recorded picture see it whole and straight.
    var flatClip:UUID? {
        guard let c=target,!c.covers(slot),pointing || picking != nil || activeMask != nil || (eraser.clip==c.id && (eraser.aim != nil || eraser.draft != nil)) else {return nil}
        return c.id
    }
    func placingNow(_ c:Clip)->Placing {draftPlacing ?? c.placing(slot)}
    func livePlacing(_ v:Placing) {
        guard ready,let c=target else {return}
        draftPlacing=v
        if c.covers(slot) {open(c.id)}
        movie?.grades.set(with(v,c,project));redraw()
    }
    private func with(_ v:Placing,_ c:Clip,_ project:Project)->Project {
        var p=project;let here=slot
        for i in p.clips.indices where p.clips[i].id==c.id {p.clips[i].setPlacing(v,here)}
        for i in p.layers.indices where p.layers[i].clip.id==c.id {p.layers[i].clip.setPlacing(v,here)}
        return p
    }
    func placing(_ v:Placing) {
        draftPlacing=nil
        guard let c=target else {return}
        if c.placing(slot)==v {movie?.grades.set(project);redraw();return}
        let here=slot;change{$0.setPlacing(v,here)}
    }
    // Normally what is covered is not decoded. When a picture begins to shrink, the preview quietly gets what lies below it too.
    private func open(_ id:UUID) {
        guard opened != id else {return}
        opened=id
        let before=project,map=useProxy ? proxies.store.map(project.used):[:]
        Task {
            var p=before;let here=slot
            for i in p.clips.indices where p.clips[i].id==id {p.clips[i].spots[here.key]=Placing()}
            for i in p.layers.indices where p.layers[i].clip.id==id {p.layers[i].clip.spots[here.key]=Placing()}
            guard let m=try? await Movie.make(p,proxies:map,preview:true,cpu:cpu,smooth:SmoothStore(folder:proxies.folder)),project.apart==before.apart,ready,!busy else {return}
            m.grades.compare=compare
            if let v=draftPlacing,let c=target {m.grades.set(with(v,c,project))} else {m.grades.set(project)}
            show(movie:m)
        }
    }
    func shift(_ up:Bool) {if let l=chosen {attempt{try $0.shift(l.id,up:up)}}}
    func raise() {
        guard current != nil,layer==nil else {return}
        let t=offset
        attempt{layer=try $0.lift(index,to:t,row:$0.rows(.video).values.max().map{$0+1} ?? 0)}
    }
    func lower() {
        guard let l=chosen,l.kind == .video else {return}
        var p=project
        do {let n=p.landing(-1,p.origin(l)),id=try p.lower(l.id,at:n);layer=nil;let i=p.clips.firstIndex{$0.id==id} ?? index;update(p,at:i,seek:p.offset(i))} catch {alert=error.localizedDescription}
    }
    func toggle(_ x:Project.Switch,_ kind:Layer.Kind,_ row:Int) {
        let r=project.rows(kind),on=project.layers.contains{$0.kind==kind && r[$0.id]==row && (x == .locked ? $0.locked:$0.off)}
        attempt{$0.set(x,!on,kind,row:row)}
    }
    func toggleMain(_ k:WritableKeyPath<MainTrack,Bool>) {attempt{$0.main[keyPath:k].toggle()}}
}
struct PlacingTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    let layer:Layer?
    private var v:Placing {s.placingNow(clip)}
    private func dial(_ title:String,_ key:WritableKeyPath<Placing,Double>,_ range:ClosedRange<Double>,_ standard:Double,log:Bool=false,_ unit:String="%")->some View {
        Dial(title:title,value:clip.placing(s.slot)[keyPath:key],range:range,standard:standard,scale:unit=="%" ? 100:1,log:log,format:{"\(Int(($0*(unit=="%" ? 100:1)).rounded()))"+unit},
             live:{x in var n=v;n[keyPath:key]=x;s.livePlacing(n)}){x in var n=clip.placing(s.slot);n[keyPath:key]=x;s.placing(n)}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Heading(tr("Transformacja"));Spacer()
                Toggle(tr("Uchwyty"),isOn:$s.handles).font(.small).help(tr("Uchwyty na podglądzie: środek przesuwa, rogi zmieniają wielkość, kółko nad obrazem obraca"))
            }
            Knobs() {
                dial(tr("Wielkość"),\.scale,Placing.sizes,1,log:true)
                dial(tr("Obrót"),\.turn,-180...180,0,"°")
                dial(tr("W prawo"),\.x,-1...1,0)
                dial(tr("W dół"),\.y,-1...1,0)
                dial(tr("Krycie"),\.opacity,0...1,1)
            }
            Toggle(tr("Odbicie lustrzane"),isOn:Binding(get:{clip.placing(s.slot).mirror},set:{on in var n=clip.placing(s.slot);n.mirror=on;s.placing(n)})).font(.small)
            HStack(spacing:4) {
                ForEach([(Placing.Corner.topLeft,"arrow.up.left",tr("Mały obraz w lewym górnym rogu")),(.topRight,"arrow.up.right",tr("Mały obraz w prawym górnym rogu")),(.bottomLeft,"arrow.down.left",tr("Mały obraz w lewym dolnym rogu")),(.bottomRight,"arrow.down.right",tr("Mały obraz w prawym dolnym rogu"))],id:\.1){k,icon,name in
                    Button{var n=Placing.corner(k,s.slot.size);n.mirror=v.mirror;n.opacity=v.opacity;s.placing(n)} label:{Image(systemName:icon)}.help(name).accessibilityLabel(name)
                }
                Button(tr("Zeruj")){s.placing(Placing())}.disabled(clip.placing(s.slot)==Placing())
            }.controlSize(.small)
            if let l=layer {
                let row=s.project.rows(.video)[l.id] ?? 0
                HStack(spacing:4) {
                    Button(tr("Wyżej")){s.shift(true)}.disabled(row>=(s.project.rows(.video).values.max() ?? 0)).help(tr("Zasłania to, co leży niżej"))
                    Button(tr("Niżej")){s.shift(false)}.disabled(row==0)
                    Button(tr("Na główną ścieżkę")){s.lower()}
                }.controlSize(.small)
            } else {
                Button(tr("Na ścieżkę wyżej")){s.raise()}.controlSize(.small).disabled(s.project.clips.count<2).help(tr("Ujęcie położy się nad innymi, a oś pod nim się zsunie. Możesz je też przeciągnąć w górę."))
            }
            Text(tr("Wokół zmniejszonego obrazu widać to, co leży niżej na osi.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
        }
    }
}
struct PlacingOverlay:View {
    @ObservedObject var s:Studio
    @AppStorage("inspectorTab") private var tab=0
    @State private var began:Placing?
    var body:some View {
        if tab==0,s.shaping,let c=s.target {
            GeometryReader {g in
                let size=s.project.format.size,k=min(g.size.width/size.width,g.size.height/size.height),slot=s.slot,v=s.placingNow(c)
                let zero=CGPoint(x:(g.size.width-size.width*k)/2+slot.rect.minX*k,y:(g.size.height-size.height*k)/2+slot.rect.minY*k)
                let spot={(a:Double,b:Double)->CGPoint in let p=v.point(a,b,slot.size);return CGPoint(x:zero.x+p.x*k,y:zero.y+p.y*k)}
                let mid=spot(0.5,0.5),all=[spot(0,0),spot(1,0),spot(1,1),spot(0,1)]
                // Handles of a large picture stay within reach at the edges of the preview.
                let near={(p:CGPoint)->CGPoint in CGPoint(x:min(g.size.width-9,max(9,p.x)),y:min(g.size.height-9,max(9,p.y)))}
                let top=spot(0.5,0),long=max(1,hypot(top.x-mid.x,top.y-mid.y)),knob=near(CGPoint(x:top.x+(top.x-mid.x)/long*24,y:top.y+(top.y-mid.y)/long*24))
                let outline=Path{p in p.addLines(all);p.closeSubpath()}
                ZStack {
                    outline.fill(Color.white.opacity(0.001)).contentShape(outline).gesture(drag(c){b,d in
                        var n=b
                        n.x=held(b.x+Double(d.translation.width)/(slot.size.width*k),b);n.y=held(b.y+Double(d.translation.height)/(slot.size.height*k),b);return n
                    }).accessibilityHidden(true)
                    outline.stroke(Color.copper,lineWidth:1.5).allowsHitTesting(false)
                    Path{p in p.move(to:near(top));p.addLine(to:knob)}.stroke(Color.copper,lineWidth:1).allowsHitTesting(false)
                    ForEach(0..<4,id:\.self){i in
                        RoundedRectangle(cornerRadius:2).fill(Color.copper).overlay(RoundedRectangle(cornerRadius:2).stroke(Color.black,lineWidth:1)).frame(width:11,height:11)
                            .contentShape(Rectangle().inset(by:-6)).position(near(all[i])).gesture(drag(c){b,d in
                                var n=b;let a=hypot(d.startLocation.x-mid.x,d.startLocation.y-mid.y),z=hypot(d.location.x-mid.x,d.location.y-mid.y)
                                n.scale=min(Placing.sizes.upperBound,max(Placing.sizes.lowerBound,b.scale*Double(z/max(6,a))));if abs(n.scale-1)<0.015 {n.scale=1};return n
                            }).accessibilityHidden(true)
                    }
                    Circle().fill(Color.head).overlay(Circle().stroke(Color.black,lineWidth:1)).frame(width:13,height:13).contentShape(Rectangle().inset(by:-6)).position(knob).gesture(drag(c){b,d in
                        func angle(_ p:CGPoint)->Double {atan2(Double(p.y-mid.y),Double(p.x-mid.x))*180/Double.pi}
                        var n=b;n.turn=Placing.settled(b.turn+angle(d.location)-angle(d.startLocation));return n
                    }).accessibilityHidden(true)
                    if began != nil {
                        Text("\(Int((v.scale*100).rounded()))%   \(Int(v.turn.rounded()))°").font(.small.monospacedDigit()).padding(.horizontal,7).padding(.vertical,3)
                            .background(Capsule().fill(Color.black.opacity(0.75))).position(near(CGPoint(x:mid.x,y:mid.y))).allowsHitTesting(false)
                    }
                }.coordinateSpace(name:"kadr")
            }.clipped()
        }
    }
    // The middle and the edges of the frame catch a moving picture.
    private func held(_ t:Double,_ v:Placing)->Double {
        let edge=abs(1-v.scale)/2
        return ([0]+(v.turn==0 ? [-edge,edge]:[])).first{abs(t-$0)<0.012} ?? min(1.5,max(-1.5,t))
    }
    private func drag(_ c:Clip,_ f:@escaping (Placing,DragGesture.Value)->Placing)->some Gesture {
        DragGesture(minimumDistance:1,coordinateSpace:.named("kadr")).onChanged{d in
            let b=began ?? c.placing(s.slot);if began==nil {began=b}
            s.livePlacing(f(b,d))
        }.onEnded{d in
            if let b=began {began=nil;s.placing(f(b,d))}
        }
    }
}
// Which part of the recording a clip shows. The place on the timeline stays.
struct SlipTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    let id:UUID
    var body:some View {
        let r=s.project.slack(id)
        VStack(alignment:.leading,spacing:8) {
            Heading(tr("Zawartość ujęcia"))
            Dial(title:tr("Od sekundy"),value:clip.start,range:(clip.start+r.lowerBound)...max(clip.start+r.lowerBound+0.05,clip.start+r.upperBound),standard:clip.start,format:{String(clock($0).prefix(7))}){v in s.attempt{try $0.slide(id,by:v-clip.start)}}
                .disabled(r.upperBound-r.lowerBound<0.05)
            Text(tr("Ujęcie zostaje w tym samym miejscu, zmienia się pokazywany kawałek nagrania. Na osi: przeciągnij ujęcie, trzymając ⌥.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
        }
    }
}
// Speed as a line over the recorded fragment. Points are dragged, a double click adds or removes one.
struct CurveTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    let layer:Layer?
    @State private var held:Int?
    @State private var draft:Pace?
    @State private var tapped:(when:Date,at:CGPoint)?
    private static let low=0.1,high=8.0
    private var pace:Pace {draft ?? Pace(clip)}
    private func up(_ v:Double,_ h:Double)->Double {h*(1-log(v/CurveTools.low)/log(CurveTools.high/CurveTools.low))}
    private func speed(_ y:Double,_ h:Double)->Double {
        let v=CurveTools.low*pow(CurveTools.high/CurveTools.low,1-min(h,max(0,y))/h)
        return abs(v-1)<0.06 ? 1:(v*20).rounded()/20
    }
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text(tr("Krzywa prędkości")).font(.small);Spacer()
                Menu(tr("Gotowe krzywe")) {
                    ForEach(Pace.ready,id:\.word){r in Button(trName(r.title)+(Pace.word(clip)==r.word ? "  ✓":"")){s.pace(r.pace)}}
                }.menuStyle(.borderlessButton).font(.small).frame(width:112)
                Button(tr("Zeruj")){s.speed(1,1)}.controlSize(.small).disabled(clip.constant && clip.speed==1)
            }
            GeometryReader {g in
                let w=g.size.width-12,h=g.size.height-12,p=pace.points
                ZStack(alignment:.topLeading) {
                    ForEach([0.5,1,2,4],id:\.self){v in
                        Path{q in q.move(to:CGPoint(x:6,y:6+up(v,h)));q.addLine(to:CGPoint(x:6+w,y:6+up(v,h)))}.stroke(Color.white.opacity(v==1 ? 0.28:0.1),lineWidth:1)
                        Text(String(format:"%g×",v)).font(.system(size:9)).foregroundColor(.faint).offset(x:8,y:6+up(v,h)-11)
                    }
                    Path{q in q.addLines(p.map{CGPoint(x:6+$0.at*w,y:6+up($0.speed,h))})}.stroke(Color.copper,lineWidth:2)
                    ForEach(p.indices,id:\.self){i in
                        Circle().fill(held==i ? Color.head:Color.copper).overlay(Circle().stroke(Color.black,lineWidth:1)).frame(width:11,height:11).position(x:6+p[i].at*w,y:6+up(p[i].speed,h))
                    }
                    if let i=held,p.indices.contains(i) {Text(String(format:"%.2f×",p[i].speed)).font(.small.monospacedDigit()).padding(3).background(Color.black.opacity(0.7)).position(x:min(w-14,max(26,6+p[i].at*w)),y:max(12,6+up(p[i].speed,h)-16)).allowsHitTesting(false)}
                }.contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0).onChanged{d in
                    var n=pace
                    if held==nil {
                        guard let i=n.points.indices.min(by:{far(n.points[$0],d.startLocation,w,h)<far(n.points[$1],d.startLocation,w,h)}),far(n.points[i],d.startLocation,w,h)<14 else {return}
                        held=i
                    }
                    guard let i=held,abs(d.translation.width)+abs(d.translation.height)>2 || draft != nil else {return}
                    n.points[i].speed=speed(d.location.y-6,h)
                    if i>0,i<n.points.count-1 {n.points[i].at=min(n.points[i+1].at-0.02,max(n.points[i-1].at+0.02,(d.location.x-6)/w))}
                    draft=n
                }.onEnded{d in
                    held=nil
                    if let n=draft {draft=nil;tapped=nil;s.pace(n);return}
                    // The drag takes every press, so a double click is told by two short ones in one place.
                    let q=d.location,now=Date()
                    guard let t=tapped,now.timeIntervalSince(t.when)<0.5,hypot(t.at.x-q.x,t.at.y-q.y)<8 else {tapped=(now,q);return}
                    tapped=nil;toggle(q,w,h)
                })
            }.frame(height:112).background(RoundedRectangle(cornerRadius:6).fill(Color.panel)).overlay(RoundedRectangle(cornerRadius:6).stroke(Color.line,lineWidth:1))
            .accessibilityElement().accessibilityLabel(tr("Krzywa prędkości, punktów: \(pace.points.count)"))
            Text(tr("Przeciągnij punkt. Dwuklik dodaje albo usuwa punkt. Od lewej do prawej biegnie nagranie.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
        }
    }
    // Takes away the point under the mouse, or puts a new one there.
    private func toggle(_ q:CGPoint,_ w:Double,_ h:Double) {
        var n=Pace(clip)
        if let i=n.points.indices.first(where:{far(n.points[$0],q,w,h)<14}) {if i>0,i<n.points.count-1 {n.points.remove(at:i);s.pace(n)};return}
        let at=min(0.98,max(0.02,(q.x-6)/w));guard n.points.count<Clip.mostKnots+2,!n.points.contains(where:{abs($0.at-at)<0.02}) else {return}
        n.points.insert(Pace.Point(at:at,speed:speed(q.y-6,h)),at:n.points.firstIndex{$0.at>at}!);s.pace(n)
    }
    private func far(_ p:Pace.Point,_ q:CGPoint,_ w:Double,_ h:Double)->Double {hypot(6+p.at*w-q.x,6+up(p.speed,h)-q.y)}
}
extension Studio {
    func pace(_ p:Pace) {
        guard p.valid else {return}
        if chosen != nil {change{$0.setPace(p)};return}
        attempt{try $0.setPace(index,p)}
    }
    // Makes the chosen song as long as the film.
    func fitSong(_ id:UUID) {
        guard !busy else {return}
        pause();let before=project
        do {
            let ask=try project.refitting(id)
            busy=true;note=tr("Dopasowuję muzykę do filmu…")
            Task {
                defer {busy=false}
                do {
                    let plan=try await Refit.plan(ask.path,from:ask.from,to:ask.to,long:ask.long)
                    busy=false
                    guard project==before else {return}
                    var p=project;let first=try p.refit(id,plan)
                    replaced=plan.pieces.count==1 ? tr("Muzyka już pasuje do długości filmu."):tr("Muzyka dopasowana, miejsc połączenia: \(plan.pieces.count-1). Posłuchaj ich.")
                    if p==project {note=replaced!;replaced=nil} else {layer=first;update(p,at:index,seek:position)}
                } catch {alert=error.localizedDescription;note=tr("Muzyka została bez zmian.")}
            }
        } catch {alert=error.localizedDescription}
    }
}
