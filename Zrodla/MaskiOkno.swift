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
            settings(a).id("\(i) \(k) \(s.atEnd)")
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
        case .gradient,.oval:
            Knobs() {
                dial(tr("Poziomo"),\.x,0...1,fresh.x);dial(tr("Pionowo"),\.y,0...1,fresh.y)
                dial(tr("Miękkość"),\.soft,0...1,fresh.soft);dial(tr("Kąt"),\.angle,-180...180,0,degrees:true)
                if a.kind == .oval {dial(tr("Szerokość"),\.width,0.05...2,fresh.width);dial(tr("Wysokość"),\.height,0.05...2,fresh.height)}
            }
            if a.kind == .oval {track(a)}
            hint((clip.gradeEnd==nil ? "":tr("Kształt może mieć inne miejsce na początku i na końcu ujęcia. "))+tr("Ustaw go kółkami na podglądzie."))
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
            hint(clip.gradeEnd==nil ? tr("Kolor jest liczony z obrazu sprzed korekcji, więc inne kafelki go nie zmienią."):tr("Kolor jest liczony z obrazu sprzed korekcji. Zakres barwy jest wspólny dla początku i końca ujęcia."))
        case .person:
            Knobs {dial(tr("Rozm. brzegu"),\.edge,0...1,0.05)}
            if clip.show != nil {hint(tr("W grupie zdjęć osoby nie da się wybrać. Użyj owalu albo barwy.")).foregroundColor(.warn)}
            else {
                WorkLine(s:s,stage:Prep.Kind.person.stage)
                hint(tr("Zmora szuka osoby w każdej klatce w tle i zapamiętuje wynik. Do tego czasu podgląd pokazuje miejsce tylko w gotowych klatkach."))
            }
        }
    }
    @ViewBuilder private func track(_ a:Area)->some View {
        if let x=s.tracking {
            HStack {Text(tr("Śledzę obiekt  •  \(Int(x*100))%")).font(.small).foregroundColor(.copper);Spacer();Button(tr("Przerwij")){s.trackTask?.cancel()}.controlSize(.small)}
        } else if clip.trail != nil {
            Toggle(tr("Kształt idzie za obiektem"),isOn:Binding(get:{a.follow==true},set:{s.followMask(i,k,$0)})).font(.small)
        } else {
            Button(tr("Śledź to miejsce")){
                let i=i,k=k
                s.track(CGRect(x:a.x-a.width/2,y:a.y-a.height/2,width:a.width,height:a.height).intersection(CGRect(x:0,y:0,width:1,height:1))){
                    func set(_ g:inout Grade) {if g.masks.indices.contains(i),g.masks[i].areas.indices.contains(k),g.masks[i].areas[k].kind == .oval {g.masks[i].areas[k].follow=true}}
                    set(&$0.grade);if $0.gradeEnd != nil {set(&$0.gradeEnd!)}
                }
            }.controlSize(.small).help(tr("Obejmij owalem obiekt i kliknij. Kształt pójdzie za nim przez całe ujęcie."))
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
    @State private var held:(spot:Int,shift:CGSize)?
    var body:some View {
        if s.ready,!s.playing,!s.pointing,s.picking==nil,let i=s.activeMask,let c=s.target,let place=s.place(of:c) {
            GeometryReader {g in
                let size=s.project.format.size,k=min(g.size.width/size.width,g.size.height/size.height),fw=k*size.width,fh=k*size.height
                let r=CGRect(x:(g.size.width-fw)/2+place.minX*fw,y:(g.size.height-fh)/2+place.minY*fh,width:place.width*fw,height:place.height*fh)
                let all=s.draft ?? s.side(c)
                if all.masks.indices.contains(i),case let k=all.masks[i].areas.indices.contains(s.shape) ? s.shape:0,all.masks[i].areas[k].drawn {
                    let a=all.masks[i].areas[k],d=a.follow==true ? s.drift(c):(0,0,1),m=Follow.on(a,d),spots=MaskOverlay.spots(m,r)
                    Canvas {ctx,_ in
                        for (path,dash) in MaskOverlay.lines(m,r) {
                            let clipped=path
                            ctx.stroke(clipped,with:.color(.black.opacity(0.6)),lineWidth:3)
                            ctx.stroke(clipped,with:.color(.white.opacity(0.9)),style:StrokeStyle(lineWidth:1,dash:dash ? [5,4]:[]))
                        }
                        var arm=Path();for p in spots.dropFirst() {arm.move(to:spots[0]);arm.addLine(to:p)}
                        ctx.stroke(arm,with:.color(.white.opacity(0.5)),lineWidth:1)
                        for (n,p) in spots.enumerated() {
                            let e=Path(ellipseIn:CGRect(x:p.x-6,y:p.y-6,width:12,height:12))
                            ctx.fill(e,with:.color(n==0 ? .copper:.white));ctx.stroke(e,with:.color(.black),lineWidth:1)
                        }
                    }.contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance:0).onChanged{d in
                        if held==nil {
                            let near=spots.indices.min{hypot(spots[$0].x-d.startLocation.x,spots[$0].y-d.startLocation.y)<hypot(spots[$1].x-d.startLocation.x,spots[$1].y-d.startLocation.y)}!
                            let gap=CGSize(width:spots[near].x-d.startLocation.x,height:spots[near].y-d.startLocation.y)
                            held=(hypot(gap.width,gap.height)<16 ? near : -1,gap)
                        }
                        if let h=held,h.spot>=0,d.translation != .zero {s.live(moved(all,i,k,h,d.location,r,s.drift(c)))}
                    }.onEnded{d in
                        if let h=held,h.spot>=0,d.translation != .zero {s.grade(moved(all,i,k,h,d.location,r,s.drift(c)))}
                        held=nil
                    }).accessibilityHidden(true)
                }
            }.clipped()
        }
    }
    private func moved(_ g:Grade,_ i:Int,_ k:Int,_ h:(spot:Int,shift:CGSize),_ p:CGPoint,_ r:CGRect,_ drift:(x:Double,y:Double,size:Double))->Grade {
        let d=g.masks[i].areas[k].follow==true ? drift:(0,0,1)
        var o=g;o.masks[i].areas[k]=Follow.back(MaskOverlay.move(Follow.on(o.masks[i].areas[k],d),h.spot,CGPoint(x:p.x+h.shift.width,y:p.y+h.shift.height),r),d);return o
    }
    private static func go(_ p:CGPoint,_ x:Double,_ y:Double)->CGPoint {CGPoint(x:p.x+x,y:p.y+y)}
    // The first handle is the middle. A gradient has one more, on the side it changes. An oval has its two radii.
    static func spots(_ m:Area,_ r:CGRect)->[CGPoint] {
        let c=CGPoint(x:r.minX+m.x*r.width,y:r.minY+m.y*r.height),a=m.angle * .pi/180
        if m.kind == .gradient {
            let k:Double=max(0.06,m.firm/2)*r.height*(m.invert ? -1:1)
            return [c,go(c,sin(a)*k,-cos(a)*k)]
        }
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
        return [1,1-m.firm].filter{$0>0.02}.map{(k:Double)->(Path,Bool) in
            let w=m.width*r.width*k,h=m.height*r.height*k
            return (Path(ellipseIn:CGRect(x:-w/2,y:-h/2,width:w,height:h)).applying(CGAffineTransform(rotationAngle:a).concatenating(CGAffineTransform(translationX:c.x,y:c.y))),k<1)
        }
    }
}
