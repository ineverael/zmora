import SwiftUI

// Chooses what the colour tools change: the whole picture or one mask.
struct MaskBar:View {
    @ObservedObject var s:Studio
    let clip:Clip
    private var all:Grade {s.draft ?? s.side(clip)}
    private func with(_ i:Int,_ f:(inout Mask)->Void)->Grade {var o=all;f(&o.masks[i]);return o}
    private func dial(_ title:String,_ i:Int,_ key:WritableKeyPath<Mask,Double>,_ range:ClosedRange<Double>,_ standard:Double,degrees:Bool=false)->some View {
        Dial(title:title,value:s.side(clip).masks[i][keyPath:key],range:range,standard:standard,scale:degrees ? 1:100,format:{degrees ? "\(Int($0.rounded()))°":"\(Int(($0*100).rounded()))%"},
             live:{v in s.live(with(i){$0[keyPath:key]=v})}){v in s.grade(with(i){$0[keyPath:key]=v})}
    }
    private func add(_ k:Mask.Kind) {var o=all;o.masks.append(Mask.fresh(k));s.grade(o);s.mask=o.masks.count-1}
    var body:some View {
        let n=s.side(clip).masks
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Heading(tr("Gdzie"));Spacer()
                Button(tr("+ Gradient")){add(.gradient)}.help(tr("Przejście przez kadr, np. samo niebo"))
                Button(tr("+ Owal")){add(.oval)}.help(tr("Miejsce w kadrze, np. twarz"))
            }.controlSize(.small).disabled(n.count>=Mask.most || !s.ready)
            HStack(spacing:4) {
                Button{s.mask=nil} label:{Text(tr("Cały kadr")).frame(maxWidth:140)}.buttonStyle(KeyStyle(tone:s.activeMask==nil ? .steel:.plain)).accessibilityAddTraits(s.activeMask==nil ? .isSelected:[])
                ForEach(n.indices,id:\.self){i in
                    Button{s.mask=i} label:{HStack(spacing:4){Image(systemName:n[i].kind == .gradient ? "square.tophalf.filled":"oval");Text(String(i+1))}}
                        .buttonStyle(KeyStyle(tone:s.activeMask==i ? .steel:.plain)).help(tr("Maska \(i+1), ")+n[i].title).accessibilityLabel(tr("Maska \(i+1), ")+n[i].title).accessibilityAddTraits(s.activeMask==i ? .isSelected:[])
                }
            }.controlSize(.small)
            if let i=s.activeMask,n.indices.contains(i) {
                let fresh=Mask.fresh(n[i].kind)
                Knobs() {
                    dial(tr("Poziomo"),i,\.x,0...1,fresh.x);dial(tr("Pionowo"),i,\.y,0...1,fresh.y)
                    dial(tr("Miękkość"),i,\.soft,0...1,fresh.soft);dial(tr("Kąt"),i,\.angle,-180...180,0,degrees:true)
                }.id(i)
                HStack(alignment:.center,spacing:8) {
                    if n[i].kind == .oval {
                        HStack(alignment:.top,spacing:0){dial(tr("Szerokość"),i,\.width,0.05...2,fresh.width);dial(tr("Wysokość"),i,\.height,0.05...2,fresh.height)}.frame(width:130).id(i)
                    }
                    VStack(alignment:.leading,spacing:8) {
                    Toggle(tr("Odwróć"),isOn:Binding(get:{n[i].invert},set:{v in s.grade(with(i){$0.invert=v})})).fixedSize()
                    Button(tr("Usuń")){var o=all;o.masks.remove(at:i);s.mask=nil;s.grade(o)}.help(tr("Usuń maskę \(i+1) razem z jej korekcją"))
                    }
                }.controlSize(.small)
                if n[i].kind == .oval {
                    if let x=s.tracking {
                        HStack {Text(tr("Śledzę obiekt  •  \(Int(x*100))%")).font(.small).foregroundColor(.copper);Spacer();Button(tr("Przerwij")){s.trackTask?.cancel()}.controlSize(.small)}
                    } else if clip.trail != nil {
                        Toggle(tr("Maska idzie za obiektem"),isOn:Binding(get:{n[i].follow==true},set:{s.followMask(i,$0)})).font(.small)
                    } else {
                        Button(tr("Śledź to miejsce")){
                            let m=all.masks[i];s.track(CGRect(x:m.x-m.width/2,y:m.y-m.height/2,width:m.width,height:m.height).intersection(CGRect(x:0,y:0,width:1,height:1))){
                                func set(_ g:inout Grade) {if g.masks.indices.contains(i) {g.masks[i].follow=true}}
                                set(&$0.grade);if $0.gradeEnd != nil {set(&$0.gradeEnd!)}
                            }
                        }.controlSize(.small).help(tr("Obejmij maską obiekt i kliknij. Maska pójdzie za nim przez całe ujęcie."))
                    }
                }
                Text((clip.gradeEnd==nil ? "":tr("Maska może mieć inne miejsce na początku i na końcu ujęcia. "))+tr("Ustaw maskę kółkami na podglądzie. Pokrętła poniżej zmieniają tylko to miejsce.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
}
// Outline and handles over the preview.
struct MaskOverlay:View {
    @ObservedObject var s:Studio
    @State private var held:(spot:Int,shift:CGSize)?
    var body:some View {
        if s.ready,!s.playing,!s.pointing,let i=s.activeMask,let c=s.target,let place=s.place(of:c) {
            GeometryReader {g in
                let size=s.project.format.size,k=min(g.size.width/size.width,g.size.height/size.height),fw=k*size.width,fh=k*size.height
                let r=CGRect(x:(g.size.width-fw)/2+place.minX*fw,y:(g.size.height-fh)/2+place.minY*fh,width:place.width*fw,height:place.height*fh)
                let all=s.draft ?? s.side(c)
                if all.masks.indices.contains(i) {
                    let d=all.masks[i].follow==true ? s.drift(c):(0,0,1),m=Follow.on(all.masks[i],d),spots=MaskOverlay.spots(m,r)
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
                        if let h=held,h.spot>=0,d.translation != .zero {s.live(moved(all,i,h,d.location,r,s.drift(c)))}
                    }.onEnded{d in
                        if let h=held,h.spot>=0,d.translation != .zero {s.grade(moved(all,i,h,d.location,r,s.drift(c)))}
                        held=nil
                    }).accessibilityHidden(true)
                }
            }.clipped()
        }
    }
    private func moved(_ g:Grade,_ i:Int,_ h:(spot:Int,shift:CGSize),_ p:CGPoint,_ r:CGRect,_ drift:(x:Double,y:Double,size:Double))->Grade {
        let d=g.masks[i].follow==true ? drift:(0,0,1)
        var o=g;o.masks[i]=Follow.back(MaskOverlay.move(Follow.on(o.masks[i],d),h.spot,CGPoint(x:p.x+h.shift.width,y:p.y+h.shift.height),r),d);return o
    }
    private static func go(_ p:CGPoint,_ x:Double,_ y:Double)->CGPoint {CGPoint(x:p.x+x,y:p.y+y)}
    // The first handle is the middle. A gradient has one more, on the side it changes. An oval has its two radii.
    static func spots(_ m:Mask,_ r:CGRect)->[CGPoint] {
        let c=CGPoint(x:r.minX+m.x*r.width,y:r.minY+m.y*r.height),a=m.angle * .pi/180
        if m.kind == .gradient {
            let k:Double=max(0.06,m.firm/2)*r.height*(m.invert ? -1:1)
            return [c,go(c,sin(a)*k,-cos(a)*k)]
        }
        let w:Double=m.width*r.width/2,h:Double=m.height*r.height/2
        return [c,go(c,cos(a)*w,sin(a)*w),go(c,-sin(a)*h,cos(a)*h)]
    }
    static func move(_ old:Mask,_ spot:Int,_ p:CGPoint,_ r:CGRect)->Mask {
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
    static func lines(_ m:Mask,_ r:CGRect)->[(Path,Bool)] {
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
