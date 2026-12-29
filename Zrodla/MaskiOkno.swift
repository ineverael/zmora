import SwiftUI

// What a place is made of: its shapes, how they meet, and the settings of the chosen one.
struct PlaceTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    let i:Int
    @State private var naming=false
    @State private var name=""
    private var all:Grade {s.draft ?? s.side(clip)}
    private var m:Mask {s.side(clip).masks[i]}
    private var k:Int {m.areas.indices.contains(s.shape) ? s.shape:0}
    private func place(_ f:(inout Mask)->Void)->Grade {var o=all;if o.masks.indices.contains(i) {f(&o.masks[i])};return o}
    private func with(_ f:(inout Area)->Void)->Grade {place{if $0.areas.indices.contains(k) {f(&$0.areas[k])}}}
    private func dial(_ title:String,_ key:WritableKeyPath<Area,Double>,_ range:ClosedRange<Double>,_ standard:Double,degrees:Bool=false)->some View {
        Dial(title:title,value:m.areas[k][keyPath:key],range:range,standard:standard,scale:degrees ? 1:100,format:{degrees ? "\(Int($0.rounded()))°":Blur.percent($0)},
             live:{v in s.live(with{$0[keyPath:key]=v})}){v in s.grade(with{$0[keyPath:key]=v})}
    }
    // Two ends of a range never pass each other.
    private func tone(_ title:String,_ key:WritableKeyPath<Tone,Double>,_ standard:Double,_ range:ClosedRange<Double> = 0...1,degrees:Bool=false)->some View {
        func set(_ v:Double)->Grade {
            with{a in
                guard var t=a.tone else {return}
                t[keyPath:key]=degrees ? v.rounded():v
                if key == \.dull {t.vivid=max(t.vivid,v)};if key == \.vivid {t.dull=min(t.dull,v)}
                if key == \.dark {t.bright=max(t.bright,v)};if key == \.bright {t.dark=min(t.dark,v)}
                a.tone=t
            }
        }
        return Dial(title:title,value:(m.areas[k].tone ?? Tone())[keyPath:key],range:range,standard:standard,scale:degrees ? 1:100,format:{degrees ? "\(Int($0.rounded()))°":Blur.percent($0)},live:{s.live(set($0))}){s.grade(set($0))}
    }
    private func sign(_ a:Area)->String {switch a.join ?? .add {case .add:return "+";case .subtract:return "−";case .common:return "∩"}}
    var body:some View {
        let a=m.areas[k],n=m.areas.count
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Heading(m.name ?? m.title);Spacer()
                Button{name=m.name ?? "";naming=true} label:{Image(systemName:"pencil")}.help(tr("Zmień nazwę miejsca")).accessibilityLabel(tr("Zmień nazwę miejsca"))
                Button{var o=s.side(clip);s.mask=nil;o.drop(i);s.grade(o)} label:{Image(systemName:"trash")}.help(tr("Usuń miejsce razem z jego korekcją")).accessibilityLabel(tr("Usuń miejsce"))
            }.controlSize(.small)
            Toggle(tr("Pokaż wybrane miejsce"),isOn:$s.reveal).font(.small).help(tr("Reszta obrazu robi się szara i ciemna. Tylko na podglądzie."))
            if m.skin {SkinTools(s:s,clip:clip,i:i)}
            HStack(spacing:4) {
                ForEach(Array(m.areas.enumerated()),id:\.offset){j,x in
                    Button{s.shape=j} label:{HStack(spacing:4){if j>0 {Text(sign(x))};Image(systemName:x.kind.icon)}}
                        .buttonStyle(KeyStyle(tone:j==k ? .steel:.plain)).help(x.title).accessibilityLabel(tr("Kształt \(j+1), ")+x.title).accessibilityAddTraits(j==k ? .isSelected:[])
                }
                Menu {
                    ForEach(Area.Kind.menu,id:\.0){x,title,help in Button{s.addShape(i,x)} label:{Label(title,systemImage:x.icon)}.help(help)}
                } label:{Text(tr("Dodaj kształt"))}.menuStyle(.borderlessButton).font(.small).fixedSize().disabled(!s.ready || n>=Area.most || s.side(clip).shapes>=Mask.shapes)
            }.controlSize(.small)
            if k>0 {
                Segments(Binding(get:{a.join ?? .add},set:{v in s.grade(with{$0.join=v})}),[(Area.Join.add,tr("Dodaj")),(.subtract,tr("Odejmij")),(.common,tr("Wspólna"))]).controlSize(.small)
                    .help(tr("Dodaj powiększa miejsce. Odejmij wycina z niego kształt. Wspólna zostawia tylko to, co jest w obu."))
            }
            settings(a).id("\(i) \(k) \(s.stop)")
            HStack(spacing:12) {
                Toggle(tr("Odwróć kształt"),isOn:Binding(get:{a.invert},set:{v in s.grade(with{$0.invert=v})})).fixedSize()
                if n>1 {
                    Toggle(tr("Odwróć całość"),isOn:Binding(get:{m.outside},set:{v in s.grade(place{$0.outside=v})})).fixedSize()
                }
            }.font(.small)
            if n>1 {Button(tr("Usuń kształt")){let o=place{var l=$0.areas;l.remove(at:k);$0.areas=l};s.shape=0;s.grade(o)}.controlSize(.small)}
        }
        .alert(tr("Nazwa miejsca"),isPresented:$naming){
            TextField(tr("Nazwa"),text:$name)
            Button(tr("Zapisz")){s.grade(place{$0.name=Mask.named(name)})}.keyboardShortcut(.defaultAction)
            Button(tr("Anuluj"),role:.cancel){}
        }
    }
    @ViewBuilder private func settings(_ a:Area)->some View {
        let fresh=Area.fresh(a.kind)
        switch a.kind {
        case .gradient,.oval,.path:
            Knobs() {
                dial(tr("Poziomo"),\.x,0...1,fresh.x);dial(tr("Pionowo"),\.y,0...1,fresh.y)
                dial(tr("Miękkość"),\.soft,0...1,fresh.soft);dial(tr("Kąt"),\.angle,-180...180,0,degrees:true)
                if a.sized {dial(tr("Szerokość"),\.width,0.05...2,fresh.width);dial(tr("Wysokość"),\.height,0.05...2,fresh.height)}
            }
            if a.kind == .path,s.mending==nil {CornerTools(s:s,i:i,k:k,area:a)}
            if a.sized {TieTools(s:s,clip:clip,i:i,k:k,area:a)}
            if s.mending==nil {hint((clip.gradeEnd==nil ? "":tr("Kształt może mieć inne miejsce w każdym punkcie koloru. "))+(a.kind == .path ? tr("Przeciągnij punkt, aby go przesunąć. Kliknij krawędź, aby dodać punkt. Dwa kliknięcia w punkt zmieniają róg w łuk."):tr("Ustaw go kółkami na podglądzie.")))}
        case .colour:
            HStack(spacing:8) {
                Button{s.pause();s.picking = .area(i,k)} label:{Label(tr("Pipeta"),systemImage:"eyedropper")}.controlSize(.small).disabled(!s.ready || !s.canPick(clip)).help(tr("Kliknij na podglądzie kolor, który ma objąć miejsce."))
                if let t=a.tone {
                    RoundedRectangle(cornerRadius:4).fill(LinearGradient(colors:TonePaint.colours(t),startPoint:.leading,endPoint:.trailing)).frame(height:14).overlay(RoundedRectangle(cornerRadius:4).stroke(Color.black,lineWidth:1)).accessibilityHidden(true)
                }
            }
            Knobs {
                tone(tr("Odcień"),\.hue,210,0...360,degrees:true);tone(tr("Zakres"),\.width,60,5...360,degrees:true)
                tone(tr("Nasyc. od"),\.dull,0.12);tone(tr("Nasyc. do"),\.vivid,1)
                tone(tr("Jasność od"),\.dark,0);tone(tr("Jasność do"),\.bright,1)
                tone(tr("Miękkość"),\.soft,0.3);dial(tr("Rozm. brzegu"),\.edge,0...1,0.15)
            }
            hint(clip.gradeEnd==nil ? tr("Kolor jest liczony z obrazu sprzed korekcji, więc inne kafelki go nie zmienią."):tr("Kolor jest liczony z obrazu sprzed korekcji. Zakres barwy jest wspólny dla całego ujęcia."))
        case .object,.sky,.depth:
            FoundTools(s:s,clip:clip,area:a){f in s.grade(with(f))}
            Knobs {dial(tr("Rozm. brzegu"),\.edge,0...1,fresh.edge)}
        case .person:
            Knobs {dial(tr("Rozm. brzegu"),\.edge,0...1,0.05)}
            if clip.show != nil {hint(tr("W grupie zdjęć osoby nie da się wybrać. Użyj owalu albo barwy.")).foregroundColor(.warn)}
            else {
                WorkLine(s:s,stage:Prep.Kind.person.stage)
                hint(tr("Zmora szuka osoby w każdej klatce w tle i zapamiętuje wynik. Do tego czasu podgląd pokazuje miejsce tylko w gotowych klatkach."))
            }
        }
    }
    private func hint(_ t:String)->some View {Text(t).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
}
// The range of a colour as a strip.
enum TonePaint {
    static func colours(_ t:Tone)->[Color] {
        let half=min(180,t.width/2),light=min(1,max(0.25,(t.dark+t.bright)/2+0.25)),vivid=t.width>=360 && t.vivid<0.3 ? t.vivid:max(0.3,(t.dull+t.vivid)/2)
        return (-4...4).map{k in var h=(t.hue+Double(k)/4*half).truncatingRemainder(dividingBy:360);if h<0 {h+=360};return Color(hue:h/360,saturation:vivid,brightness:light)}
    }
}
extension Area {
    // For a dial, which needs a number.
    var edge:Double {get {blur ?? 0} set {blur=newValue}}
}
// Outline and handles over the preview.
struct MaskOverlay:View {
    @ObservedObject var s:Studio
    // The handle under the mouse: 0 is the middle, then others. Negative means the empty picture.
    @State private var held:(spot:Int,shift:CGSize)?
    @State private var last:(spot:Int,when:Date)?
    // Where the picture of a clip lies in the preview.
    static func picture(_ s:Studio,_ place:CGRect,_ room:CGSize)->CGRect {
        let size=s.project.format.size,k=min(room.width/size.width,room.height/size.height),fw=k*size.width,fh=k*size.height
        return CGRect(x:(room.width-fw)/2+place.minX*fw,y:(room.height-fh)/2+place.minY*fh,width:place.width*fw,height:place.height*fh)
    }
    static func dot(_ ctx:GraphicsContext,_ p:CGPoint,round:Bool,tone:Color,_ r:Double=5) {
        let b=CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r),e=round ? Path(ellipseIn:b):Path(b)
        ctx.fill(e,with:.color(tone));ctx.stroke(e,with:.color(.black),lineWidth:1)
    }
    var body:some View {
        if s.ready,!s.playing,!s.pointing,s.picking==nil,s.sketching==nil,let i=s.activeMask,let c=s.target,let place=s.place(of:c) {
            GeometryReader {g in
                let r=MaskOverlay.picture(s,place,g.size),all=s.draft ?? s.side(c)
                if all.masks.indices.contains(i),case let k=all.masks[i].areas.indices.contains(s.shape) ? s.shape:0,all.masks[i].areas[k].drawn {
                    if let m=s.mending,m.clip==c.id,m.place==i,m.shape==k {mend(m,r)}
                    else {edit(c,all,i,k,r)}
                }
            }.clipped()
        }
    }
    private func outline(_ ctx:GraphicsContext,_ m:Area,_ r:CGRect) {
        for (path,dash) in MaskOverlay.lines(m,r) {
            ctx.stroke(path,with:.color(.black.opacity(0.6)),lineWidth:3)
            ctx.stroke(path,with:.color(.white.opacity(0.9)),style:StrokeStyle(lineWidth:1,dash:dash ? [5,4]:[]))
        }
    }
    @ViewBuilder private func edit(_ c:Clip,_ all:Grade,_ i:Int,_ k:Int,_ r:CGRect)->some View {
        let a=all.masks[i].areas[k],d=c.drift(s.part(of:c)*c.length,of:a),m=Follow.on(a,d),spots=MaskOverlay.spots(m,r)
        Canvas {ctx,_ in
            outline(ctx,m,r)
            if m.kind == .path {
                for (n,p) in spots.enumerated().dropFirst() {MaskOverlay.dot(ctx,p,round:m.points![n-1].round,tone:s.corner==n-1 ? .copper:.white,s.corner==n-1 ? 6:5)}
            } else {
                var arm=Path();for p in spots.dropFirst() {arm.move(to:spots[0]);arm.addLine(to:p)}
                ctx.stroke(arm,with:.color(.white.opacity(0.5)),lineWidth:1)
                for p in spots.dropFirst() {MaskOverlay.dot(ctx,p,round:true,tone:.white,6)}
            }
            MaskOverlay.dot(ctx,spots[0],round:true,tone:.copper,6)
        }.contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance:0).onChanged{d0 in
            if held==nil {held=grab(d0.startLocation,m,spots,r)}
            if let h=held,h.spot>=0,d0.translation != .zero {s.live(moved(all,i,k,h,d0.location,r,d))}
        }.onEnded{d0 in
            defer {held=nil}
            let h=held ?? grab(d0.startLocation,m,spots,r)
            if h.spot>=0,d0.translation != .zero {if m.kind == .path,h.spot>0 {s.corner=h.spot-1};s.grade(moved(all,i,k,h,d0.location,r,d));return}
            if d0.translation == .zero,m.kind == .path {tap(d0.location,h.spot,m,i,k,r,d)}
        }).accessibilityHidden(true)
    }
    // Points lie over the middle, so a small shape can still be changed.
    private func grab(_ p:CGPoint,_ m:Area,_ spots:[CGPoint],_ r:CGRect)->(spot:Int,shift:CGSize) {
        func far(_ i:Int)->Double {hypot(spots[i].x-p.x,spots[i].y-p.y)}
        let near=(m.kind == .path ? Array(spots.indices.dropFirst())+[0]:Array(spots.indices)).min{far($0)<far($1)}!
        return (far(near)<16 ? near : -1,CGSize(width:spots[near].x-p.x,height:spots[near].y-p.y))
    }
    private func tap(_ p:CGPoint,_ spot:Int,_ m:Area,_ i:Int,_ k:Int,_ r:CGRect,_ d:Moved) {
        if spot>0 {
            // Two clicks turn a corner into a curve, or the other way.
            if let l=last,l.spot==spot,Date().timeIntervalSince(l.when)<NSEvent.doubleClickInterval {last=nil;s.points(i,k){a,z in a.points![spot-1].round.toggle();a=a.settled(z)};return}
            last=(spot,Date());s.corner=spot-1;return
        }
        last=nil
        let q=CGPoint(x:p.x-r.minX,y:p.y-r.minY)
        guard spot<0,let e=m.side(near:q,r.size),e.far<9 else {s.corner=nil;return}
        guard (m.points?.count ?? 0)<Corner.most else {s.note=tr("Kształt może mieć najwyżej \(Corner.most) punkty.");return}
        var n=m;guard let j=n.addPoint(e.side,at:e.at,r.size) else {return}
        s.points(i,k){a,_ in a=Follow.back(n,d)};s.corner=j
    }
    // Only the place and the size of a shape that is put back on its object.
    @ViewBuilder private func mend(_ m:Mending,_ r:CGRect)->some View {
        let box=Path(m.now.outline(r.size)).offsetBy(dx:r.minX,dy:r.minY),mid=MaskOverlay.spots(m.now,r)[0],arm=CGPoint(x:box.boundingRect.maxX+14,y:mid.y)
        Canvas {ctx,_ in
            outline(ctx,m.now,r)
            var line=Path();line.move(to:mid);line.addLine(to:arm);ctx.stroke(line,with:.color(.white.opacity(0.5)),lineWidth:1)
            MaskOverlay.dot(ctx,arm,round:true,tone:.white,6);MaskOverlay.dot(ctx,mid,round:true,tone:.copper,6)
        }.contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance:0).onChanged{d in
            let p=d.startLocation
            if held==nil {
                let size=hypot(arm.x-p.x,arm.y-p.y)<16
                let wide:Double=abs(Double(arm.x-mid.x))-14,over=hypot(mid.x-p.x,mid.y-p.y)<16 || box.contains(p)
                if size {held=(1,CGSize(width:wide,height:m.now.width))} else if over {held=(0,CGSize(width:mid.x-p.x,height:mid.y-p.y))} else {held=(-1,.zero)}
            }
            guard let h=held,h.spot>=0,d.translation != .zero else {return}
            var n=m.now
            if h.spot==0 {n.x=min(1.5,max(-0.5,(d.location.x+h.shift.width-r.minX)/r.width));n.y=min(1.5,max(-0.5,(d.location.y+h.shift.height-r.minY)/r.height))}
            else {
                let reach:Double=max(4,abs(Double(d.location.x-mid.x))-14),from:Double=max(4,Double(h.shift.width)),w:Double=min(2,max(0.02,Double(h.shift.height)*reach/from)),q:Double=w/n.width
                n.width=w;n.height=min(2,n.height*q)
            }
            s.mending?.now=n
        }.onEnded{_ in held=nil}).accessibilityHidden(true)
    }
    private func moved(_ g:Grade,_ i:Int,_ k:Int,_ h:(spot:Int,shift:CGSize),_ p:CGPoint,_ r:CGRect,_ d:Moved)->Grade {
        var o=g;o.masks[i].areas[k]=Follow.back(MaskOverlay.move(Follow.on(o.masks[i].areas[k],d),h.spot,CGPoint(x:p.x+h.shift.width,y:p.y+h.shift.height),r),d);return o
    }
    private static func go(_ p:CGPoint,_ x:Double,_ y:Double)->CGPoint {CGPoint(x:p.x+x,y:p.y+y)}
    // The first handle is the middle. A gradient has one more, on the side it changes. An oval has its two radii, a drawn shape its points.
    static func spots(_ m:Area,_ r:CGRect)->[CGPoint] {
        let c=CGPoint(x:r.minX+m.x*r.width,y:r.minY+m.y*r.height),a=m.angle * .pi/180
        if m.kind == .gradient {
            let k:Double=max(0.06,m.firm/2)*r.height*(m.invert ? -1:1)
            return [c,go(c,sin(a)*k,-cos(a)*k)]
        }
        if let p=m.points {return [c]+p.map{let q=m.seen($0,r.size);return CGPoint(x:r.minX+q.x,y:r.minY+q.y)}}
        let w:Double=m.width*r.width/2,h:Double=m.height*r.height/2
        return [c,go(c,cos(a)*w,sin(a)*w),go(c,-sin(a)*h,cos(a)*h)]
    }
    static func move(_ old:Area,_ spot:Int,_ p:CGPoint,_ r:CGRect)->Area {
        var m=old
        let c=spots(old,r)[0],a=old.angle * .pi/180
        var v=CGPoint(x:p.x-c.x,y:p.y-c.y)
        // Right angles are easy to hit.
        func turn(_ raw:Double)->Double {
            var d=raw*180 / .pi;let square=(d/90).rounded()*90
            if abs(d-square)<3 {d=square}
            return d>180 ? d-360:(d < -180 ? d+360:d)
        }
        if spot==0 {m.x=min(1,max(0,(p.x-r.minX)/r.width));m.y=min(1,max(0,(p.y-r.minY)/r.height));return m}
        if m.kind == .path {return m.putting(spot-1,at:CGPoint(x:p.x-r.minX,y:p.y-r.minY),r.size)}
        guard hypot(v.x,v.y)>2 else {return m}
        if m.kind == .gradient {
            if m.invert {v=CGPoint(x:-v.x,y:-v.y)}
            m.angle=turn(atan2(v.x,-v.y));m.soft=min(1,max(0,hypot(v.x,v.y)*2/r.height))
        } else if spot==1 {
            m.angle=turn(atan2(v.y,v.x));m.width=min(2,max(0.05,hypot(v.x,v.y)*2/r.width))
        } else {
            let vx=Double(v.x),vy=Double(v.y),tall:Double=vy*cos(a)-vx*sin(a)
            m.height=min(2,max(0.05,abs(tall)*2/r.height))
        }
        return m
    }
    static func lines(_ m:Area,_ r:CGRect)->[(Path,Bool)] {
        let c=spots(m,r)[0],a=m.angle * .pi/180
        if m.kind == .gradient {
            let far=r.width+r.height
            return [-0.5,0,0.5].map{(k:Double)->(Path,Bool) in
                let d:Double=k*m.firm*r.height,q=go(c,sin(a)*d,-cos(a)*d);var p=Path()
                p.move(to:go(q,-cos(a)*far,-sin(a)*far));p.addLine(to:go(q,cos(a)*far,sin(a)*far))
                return (p,k != 0)
            }
        }
        if m.kind == .path {return [(Path(m.outline(r.size)).offsetBy(dx:r.minX,dy:r.minY),false)]}
        return [1,1-m.firm].filter{$0>0.02}.map{(k:Double)->(Path,Bool) in
            let w=m.width*r.width*k,h=m.height*r.height*k
            return (Path(ellipseIn:CGRect(x:-w/2,y:-h/2,width:w,height:h)).applying(CGAffineTransform(rotationAngle:a).concatenating(CGAffineTransform(translationX:c.x,y:c.y))),k<1)
        }
    }
}
