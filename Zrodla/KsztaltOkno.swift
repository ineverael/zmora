import SwiftUI

// A shape being drawn, before it is a place. Points are parts of the upright picture.
struct Sketch:Equatable {
    var points:[(x:Double,y:Double,round:Bool)]=[]
    var round=false             // what the next point will be
    var place:Int?              // the place that gets one more shape, or a new place
    static func ==(a:Sketch,b:Sketch)->Bool {a.round==b.round && a.place==b.place && a.points.count==b.points.count && zip(a.points,b.points).allSatisfy{$0.x==$1.x && $0.y==$1.y && $0.round==$1.round}}
}
// A shape being put back on its object. The way it was seen, and where it is held now.
struct Mending:Equatable {let clip:UUID,place:Int,shape:Int,was:Area,at:Double;var now:Area
    var by:Moved {(now.x-was.x,now.y-was.y,now.width/max(0.001,was.width))}
}
extension Studio {
    func sketch(_ place:Int?) {pause();picking=nil;pointing=false;mending=nil;sketching=Sketch(place:place)}
    // Ends the drawing. Nothing happens to a shape with too few points.
    func finishSketch() {
        guard let q=sketching,let c=target else {return}
        guard q.points.count>=Corner.least else {note=tr("Postaw co najmniej \(Corner.least) punkty.");return}
        guard let r=place(of:c) else {sketching=nil;return}
        let size=project.format.size,a=Area.path(q.points,CGSize(width:r.width*size.width,height:r.height*size.height))
        sketching=nil;if let i=q.place {put(a,in:i)} else {put(a)}
        note=tr("Kształt gotowy")
    }
    // The chosen shape as it is seen now, with its movement.
    func seen(_ c:Clip,_ i:Int,_ k:Int)->Area? {
        let g=draft ?? side(c);guard g.masks.indices.contains(i),g.masks[i].areas.indices.contains(k) else {return nil}
        let a=g.masks[i].areas[k];return Follow.on(a,c.drift(part(of:c)*c.length,of:a))
    }
    // Changes the points of the chosen shape in one step of history.
    func points(_ i:Int,_ k:Int,_ f:(inout Area,CGSize)->Void) {
        guard let c=target,let r=place(of:c) else {return}
        let size=project.format.size;var g=side(c);guard g.masks.indices.contains(i),g.masks[i].areas.indices.contains(k) else {return}
        f(&g.masks[i].areas[k],CGSize(width:r.width*size.width,height:r.height*size.height));grade(g)
    }
    func dropCorner()->Bool {
        guard let i=activeMask,let c=target,let n=corner,let a=seen(c,i,shape),let p=a.points,p.indices.contains(n) else {return false}
        guard p.count>Corner.least else {note=tr("Kształt musi mieć co najmniej \(Corner.least) punkty.");return true}
        corner=nil;points(i,shape){$0.dropPoint(n,$1)};return true
    }
    // One way through the recording for one shape. It begins at the playhead, where the shape lies on its object.
    func trackShape(_ i:Int,_ k:Int) {
        guard let c=target,let a=seen(c,i,k) else {return}
        let t=part(of:c)*c.length
        follow(c,both:true,box:{a.reach($0.size)}){trail in self.change{$0.tie(i,k,.own(trail),at:t)}}
    }
    func tie(_ i:Int,_ k:Int,_ to:Clip.Tie) {guard let c=target else {return};let t=part(of:c)*c.length;change{$0.tie(i,k,to,at:t)}}
    func startMending(_ i:Int,_ k:Int) {
        guard ready,let c=target,let a=seen(c,i,k) else {return}
        pause();draft=nil;corner=nil;mending=Mending(clip:c.id,place:i,shape:k,was:a,at:part(of:c)*c.length,now:a)
    }
    // again: the object is looked for once more from here on. Otherwise the shape is only moved.
    func mend(_ again:Bool) {
        guard let m=mending,let c=target,c.id==m.clip else {mending=nil;return}
        guard again else {mending=nil;change{$0.mend(m.place,m.shape,at:m.at,by:m.by)};note=tr("Poprawiono położenie kształtu");return}
        let old=m.was.follow==true ? c.trail:c.way(m.was.track),s=c.source(at:m.at)
        follow(c,both:false,ahead:old?.ahead(s) ?? true,box:{m.now.reach($0.size)}){trail in self.mending=nil;self.change{$0.mend(m.place,m.shape,at:m.at,by:m.by,trail)}}
    }
    // Moves the playhead to a moment of a clip.
    func go(_ c:Clip,_ t:Double) {
        let a=project.clips.firstIndex{$0.id==c.id}.map{project.offset($0)} ?? project.layers.first{$0.clip.id==c.id}.map{project.origin($0)} ?? 0
        pause();seek(a+min(max(0,c.length-1/Double(project.fps)),max(0,t)))
    }
}
// Shown while a shape is drawn, in the panel next to the preview.
struct SketchTools:View {
    @ObservedObject var s:Studio
    var body:some View {
        if let q=s.sketching {
            VStack(alignment:.leading,spacing:6) {
                Text(q.points.count<Corner.least ? tr("Klikaj na podglądzie wokół miejsca. Każde kliknięcie stawia punkt."):tr("Kliknij pierwszy punkt albo „Gotowe”, aby zamknąć kształt.")).font(.small).foregroundColor(.copper).fixedSize(horizontal:false,vertical:true)
                Segments(Binding(get:{q.round},set:{s.sketching?.round=$0}),[(false,tr("Prosto")),(true,tr("Łuk"))]).controlSize(.small).help(tr("Jak kształt przechodzi przez następne punkty. Potem można to zmienić w każdym punkcie."))
                HStack(spacing:4) {
                    Button(tr("Gotowe")){s.finishSketch()}.disabled(q.points.count<Corner.least)
                    Button(tr("Cofnij punkt")){s.sketching?.points.removeLast()}.disabled(q.points.isEmpty)
                    Button(tr("Anuluj")){s.sketching=nil}
                }.controlSize(.small)
            }
        }
    }
}
// Points of a shape that is already there.
struct CornerTools:View {
    @ObservedObject var s:Studio
    let i:Int,k:Int,area:Area
    var body:some View {
        let all=area.points ?? [],n=s.corner.flatMap{all.indices.contains($0) ? $0:nil}
        VStack(alignment:.leading,spacing:6) {
            Text(n.map{tr("Punkt \($0+1) z \(all.count)")} ?? tr("Punkty: \(all.count). Kliknij któryś na podglądzie.")).font(.small)
            HStack(spacing:4) {
                if let n {
                    Segments(Binding(get:{all[n].round},set:{v in s.points(i,k){a,z in a.points![n].round=v;a=a.settled(z)}}),[(false,tr("Prosto")),(true,tr("Łuk"))]).controlSize(.small)
                    Button{_=s.dropCorner()} label:{Image(systemName:"minus.circle")}.controlSize(.small).disabled(all.count<=Corner.least).help(tr("Usuń punkt")).accessibilityLabel(tr("Usuń punkt"))
                } else {
                    Button(tr("Wszędzie prosto")){round(false)}.controlSize(.small).disabled(!all.contains{$0.round})
                    Button(tr("Wszędzie łuki")){round(true)}.controlSize(.small).disabled(!all.contains{!$0.round})
                }
            }
        }
    }
    private func round(_ v:Bool) {s.points(i,k){a,z in for j in a.points!.indices {a.points![j].round=v};a=a.settled(z)}}
}
// What a shape goes with, how long its object is seen, and how to put it right.
struct TieTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    let i:Int,k:Int,area:Area
    private var trail:Trail? {area.follow==true ? clip.trail:clip.way(area.track)}
    private func text(_ t:String)->some View {Text(t).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            if let x=s.tracking {
                HStack {Text(tr("Śledzę obiekt  •  \(Int(x*100))%")).font(.small).foregroundColor(.copper);Spacer();Button(tr("Przerwij")){s.trackTask?.cancel()}.controlSize(.small)}
            } else if let m=s.mending,m.place==i,m.shape==k {
                text(tr("Przeciągnij kształt na obiekt w tej klatce. Drugim kółkiem zmienisz jego wielkość.")).foregroundColor(.copper)
                HStack(spacing:4) {
                    Button(tr("Śledź dalej")){s.mend(true)}.help(tr("Zmora szuka obiektu od tego miejsca jeszcze raz."))
                    Button(tr("Tylko przesuń")){s.mend(false)}.help(tr("Dalszy ślad zostaje taki sam, tylko przesunięty. Dobre, gdy obiektu nie widać."))
                    Button(tr("Anuluj")){s.mending=nil}
                }.controlSize(.small)
            } else {
                HStack(spacing:6) {
                    Text(tr("Ruch")).font(.small)
                    Menu(area.follow==true ? tr("Za obiektem ujęcia"):(trail != nil ? tr("Własny ślad"):tr("Stoi w miejscu"))) {
                        Button(tr("Stoi w miejscu")){s.tie(i,k,.none)}
                        if clip.trail != nil {Button(tr("Za obiektem ujęcia")){s.tie(i,k,.shared)}}
                        Button(tr("Własny ślad, zacznij tutaj")){s.trackShape(i,k)}
                    }.menuStyle(.borderlessButton).font(.small).fixedSize().disabled(!s.ready)
                }
                if let trail {
                    let g=trail.gone(clip)
                    if let b=g.before {missing(tr("Obiektu nie widać przed ")+clock(clip.moment(of:b))+tr(" ujęcia. Kształt czeka w pierwszym znanym miejscu."),clip.moment(of:b)-0.2)}
                    if let a=g.after {missing(tr("Obiekt zniknął w ")+clock(clip.moment(of:a))+tr(" ujęcia. Dalej kształt stoi w ostatnim miejscu."),clip.moment(of:a)+0.2)}
                    Button(tr("Popraw od tego miejsca")){s.startMending(i,k)}.controlSize(.small).disabled(!s.ready || s.place(of:clip)==nil).help(tr("Ustaw głowicę tam, gdzie kształt zszedł z obiektu, i kliknij."))
                } else {
                    Button(tr("Śledź to miejsce")){s.trackShape(i,k)}.controlSize(.small).disabled(!s.ready).help(tr("Obejmij kształtem obiekt i kliknij. Ten kształt pójdzie za nim własnym śladem, niezależnie od innych."))
                }
            }
        }
    }
    private func missing(_ t:String,_ at:Double)->some View {
        HStack(alignment:.top) {text(t).foregroundColor(.warn);Spacer();Button(tr("Pokaż")){s.go(clip,at)}.controlSize(.small).help(tr("Przenosi głowicę w to miejsce"))}
    }
}
// Clicks on the preview put points of a new shape.
struct SketchOverlay:View {
    @ObservedObject var s:Studio
    @State private var hover:CGPoint?
    var body:some View {
        if s.ready,!s.playing,let q=s.sketching,let c=s.target,let place=s.place(of:c) {
            GeometryReader {g in
                let r=MaskOverlay.picture(s,place,g.size),dots=q.points.map{CGPoint(x:r.minX+$0.x*r.width,y:r.minY+$0.y*r.height)}
                Canvas {ctx,_ in
                    let ahead=q.points+(hover.map{[(x:($0.x-r.minX)/r.width,y:($0.y-r.minY)/r.height,round:q.round)]} ?? [])
                    if ahead.count>=Corner.least {
                        let p=Path(Area.path(ahead,r.size).outline(r.size)).offsetBy(dx:r.minX,dy:r.minY)
                        ctx.fill(p,with:.color(.white.opacity(0.08)));ctx.stroke(p,with:.color(.black.opacity(0.6)),lineWidth:3);ctx.stroke(p,with:.color(.white.opacity(0.9)),style:StrokeStyle(lineWidth:1,dash:[5,4]))
                    } else if let a=dots.first,let b=hover ?? dots.last {
                        var p=Path();p.move(to:a);for d in dots.dropFirst() {p.addLine(to:d)};p.addLine(to:b);ctx.stroke(p,with:.color(.white.opacity(0.9)),lineWidth:1)
                    }
                    for (n,d) in dots.enumerated() {MaskOverlay.dot(ctx,d,round:q.points[n].round,tone:n==0 ? .copper:.white)}
                }.contentShape(Rectangle()).onContinuousHover{h in if case .active(let p)=h {hover=p} else {hover=nil}}
                .gesture(SpatialTapGesture().onEnded{t in
                    let p=t.location
                    if let a=dots.first,dots.count>=Corner.least,hypot(a.x-p.x,a.y-p.y)<12 {s.finishSketch();return}
                    guard q.points.count<Corner.most else {s.note=tr("Kształt może mieć najwyżej \(Corner.most) punkty.");return}
                    // Points may lie a little beside the picture, so a shape can reach its very edge.
                    let x=(p.x-r.minX)/r.width,y=(p.y-r.minY)/r.height;guard (-0.5...1.5).contains(x),(-0.5...1.5).contains(y) else {return}
                    s.sketching?.points.append((x,y,q.round))
                }).accessibilityLabel(tr("Stawianie punktów kształtu na podglądzie"))
            }.clipped()
        }
    }
}
