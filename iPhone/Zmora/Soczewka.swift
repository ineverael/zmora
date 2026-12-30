import SwiftUI

// The wheel called „Soczewka”: the field under the finger grows and the others make room for it. Glass can lie on it, and on the usual wheel.
private let whole = Double.pi*2
private func turned(_ a:Double,_ b:Double)->Double {var d = (a-b).truncatingRemainder(dividingBy:whole);if d>Double.pi {d -= whole};if d < -Double.pi {d += whole};return d}
private func at(_ r:Double,_ a:Double)->CGPoint {CGPoint(x:r*cos(a),y:r*sin(a))}
private func mix(_ a:Double,_ b:Double,_ p:Double)->Double {a+(b-a)*p}
private func rgb(_ r:Double,_ g:Double,_ b:Double,_ a:Double = 1)->Color {Color(red:r/255,green:g/255,blue:b/255).opacity(a)}

// What is under the finger stays under it, so a field is found as if all of them were equal, and nothing jumps.
struct Lens:Equatable {
    var f = -Double.pi/2,off = 0.0,a = 0.0,held = false
    static let most = 0.1,parked = 0.06
    // Where a field is seen, when its place at rest is known.
    func shown(_ rest:Double,_ w:Double)->(Double,Double) {
        let d = turned(rest+off,f);func g(_ x:Double)->Double {x+a*sin(x)}
        let lo = g(d-w/2),hi = g(d+w/2)
        return (rest+turned(f+(lo+hi)/2,rest),hi-lo)
    }
    // And the other way round.
    func rest(_ seen:Double)->Double {
        if held {return seen-off}
        let g = turned(seen,f);var lo = -Double.pi,hi = Double.pi
        for _ in 0..<30 {let m = (lo+hi)/2;if m+a*sin(m)<g {lo = m} else {hi = m}}
        return f+lo-off
    }
    mutating func grab(_ seen:Double) {let r = rest(seen);f = seen;off = turned(seen,r);a = Lens.most;held = true}
    mutating func lead(_ seen:Double) {if a==0 {off = 0};f = seen;a = Lens.most;held = true}
    mutating func loosen(_ some:Bool) {if some {a = Lens.parked} else {a = 0;off = 0}}
    mutating func park(_ c:Double?) {held = false;off = 0;if let c {f = c;a = Lens.parked} else {a = 0}}
}

// Numbers that move together.
struct Many:VectorArithmetic {
    var v:[Double]
    static var zero:Many {Many(v:[])}
    private static func both(_ a:Many,_ b:Many,_ f:(Double,Double)->Double)->Many {Many(v:(0..<max(a.v.count,b.v.count)).map{f($0<a.v.count ? a.v[$0]:0,$0<b.v.count ? b.v[$0]:0)})}
    static func + (a:Many,b:Many)->Many {both(a,b,+)}
    static func - (a:Many,b:Many)->Many {both(a,b,-)}
    mutating func scale(by k:Double) {for i in v.indices {v[i] *= k}}
    var magnitudeSquared:Double {v.reduce(0){$0+$1*$1}}
}

// MARK: glass
enum Glass {
    static let from = -2.2          // the light comes from the upper left
    static let spring = Animation.spring(response:0.28,dampingFraction:0.8)
    // It goes a little after the finger.
    static func light(_ a:Double?)->Double {a.map{from+0.22*sin(turned($0,from))} ?? from}
    static func conic(_ a:Double,_ s:[(Double,Color)])->GraphicsContext.Shading {.conicGradient(Gradient(stops:s.map{.init(color:$0.1,location:$0.0)}),center:.zero,angle:.radians(a))}
    static func radial(_ c:CGPoint,_ r:Double,_ s:[(Double,Color)])->GraphicsContext.Shading {.radialGradient(Gradient(stops:s.map{.init(color:$0.1,location:$0.0)}),center:c,startRadius:0,endRadius:r)}
    static func round(_ c:CGPoint,_ r:Double)->Path {Path(ellipseIn:CGRect(x:c.x-r,y:c.y-r,width:2*r,height:2*r))}
    static func shine(_ l:Double)->GraphicsContext.Shading {
        let w = rgb(255,250,245)
        return conic(l,[(0,w.opacity(0.95)),(0.14,w.opacity(0.35)),(0.3,w.opacity(0.06)),(0.5,rgb(255,190,150,0.45)),(0.7,w.opacity(0.06)),(0.86,w.opacity(0.35)),(1,w.opacity(0.95))])
    }
    // One reflection lies over all the fields. The middle of the wheel is at zero.
    static func lay(_ x:GraphicsContext,_ p:Path,_ r0:Double,_ r1:Double,_ l:Double,_ power:Double = 1) {
        var c = x;c.clip(to:p,style:FillStyle(eoFill:true));let all = Path(CGRect(x:-r1-2,y:-r1-2,width:2*r1+4,height:2*r1+4)),q = r0/r1,w = rgb(255,250,245)
        c.fill(all,with:radial(.zero,r1,[(q,Shade.duo(0,0,0.05,0.5)),(mix(q,1,0.45),Shade.duo(0,0,0.015,0.14)),(1,.black.opacity(0))]))
        c.fill(all,with:radial(at(r1*0.85,l+Double.pi),r1*0.95,[(0,Shade.duo(0xD9804C,0xE28450,0.24*power,0.4*power)),(1,rgb(226,132,80,0))]))
        c.fill(round(at(r1*0.78,l),r1*1.02),with:.linearGradient(Gradient(stops:[.init(color:w.opacity(0.4*power),location:0),.init(color:w.opacity(0.13*power),location:0.45),.init(color:w.opacity(0.05*power),location:1)]),startPoint:at(r1*1.05,l),endPoint:at(-r1*0.3,l)))
        c.stroke(p,with:shine(l),lineWidth:2.4)
    }
    static func heart(_ x:GraphicsContext,_ r:Double,_ l:Double) {
        let p = round(.zero,r),w = rgb(255,250,245);var c = x;c.clip(to:p)
        c.fill(round(at(r*0.95,l),r),with:.linearGradient(Gradient(colors:[w.opacity(0.3),w.opacity(0.03)]),startPoint:CGPoint(x:0,y:-r),endPoint:CGPoint(x:0,y:r*0.4)))
        x.stroke(p,with:conic(l,[(0,.white.opacity(0.9)),(0.2,.white.opacity(0.12)),(0.5,rgb(255,190,150,0.5)),(0.8,.white.opacity(0.12)),(1,.white.opacity(0.9))]),lineWidth:1.6)
    }
}
// Glass for the usual wheel, one sheet over all its fields. The paths have their middle in the middle of the square.
struct GlassSheet:View,Animatable {
    struct Part {let path:Path,r0:Double,r1:Double}
    let parts:[Part],side:Double
    var heart:Double?,light:Double
    var animatableData:Double {get {light} set {light = newValue}}
    var body:some View {
        Canvas {x,_ in
            x.translateBy(x:side/2,y:side/2)
            for p in parts {Glass.lay(x,p.path.offsetBy(dx:-side/2,dy:-side/2),p.r0,p.r1,light)}
            if let r = heart {Glass.heart(x,r,light)}
        }.frame(width:side,height:side).accessibilityHidden(true)
    }
}

// MARK: drawing
private enum Draw {
    static func color(_ x:Petal)->Color {
        switch x.tint {case .sound:Shade.sound;case .words:Shade.gold;case .plain:x.changed ? Shade.copper:Shade.ink}
    }
    // A piece of a ring with round corners.
    static func wedge(_ r0:Double,_ r1:Double,_ a:Double,_ w:Double,_ round:Double,gap g:Double = 5)->Path {
        let o0 = a-w/2+g/2/r1,o1 = a+w/2-g/2/r1,i0 = a-w/2+g/2/r0,i1 = a+w/2-g/2/r0;var p = Path()
        guard o1>o0,r1>r0+1 else {return p}
        func arc(_ c:CGPoint,_ r:Double,_ s:Double,_ e:Double,back:Bool = false) {p.addArc(center:c,radius:r,startAngle:.radians(s),endAngle:.radians(e),clockwise:back)}
        guard i1>i0 else {arc(.zero,r1,o0,o1);p.addLine(to:at(r0,a));p.closeSubpath();return p}
        let cr = min(round,(r1-r0)/2-0.1,(o1-o0)*r1/2.3),ci = max(0.5,min(cr,(i1-i0)*r0/2.6)),h = Double.pi/2
        let A = asin(cr/(r1-cr)),B = asin(min(0.99,ci/(r0+ci)))
        arc(.zero,r1,o0+A,o1-A);arc(at(r1-cr,o1-A),cr,o1-A,o1+h);arc(at(r0+ci,i1-B),ci,i1+h,i1-B+2*h)
        arc(.zero,r0,i1-B,i0+B,back:true);arc(at(r0+ci,i0+B),ci,i0+B+2*h,i0+3*h);arc(at(r1-cr,o0+A),cr,o0-h,o0+A)
        p.closeSubpath();return p
    }
    static func font(_ s:Double,_ face:String? = nil)->Font {face.map{.custom($0,fixedSize:s)} ?? .system(size:s,weight:.semibold).monospacedDigit()}
    static func sign(_ x:GraphicsContext,_ n:String,_ p:CGPoint,_ s:Double,_ c:Color) {x.draw(Text(Image(systemName:n)).font(.system(size:s,weight:.medium)).foregroundStyle(c),at:p)}
    static func mark(_ x:GraphicsContext,_ p:CGPoint,_ r:Double,busy:Bool,news:Bool,over:Bool = false) {
        x.fill(Glass.round(p,r),with:.linearGradient(Gradient(colors:over ? [.white,rgb(240,232,226)]:[Shade.fire,Shade.ember]),startPoint:CGPoint(x:p.x,y:p.y-r),endPoint:CGPoint(x:p.x,y:p.y+r)))
        x.draw(Text(busy ? "···":tr("AI")).font(.system(size:r*0.98,weight:.bold)).foregroundStyle(over ? rgb(141,65,27):Shade.on),at:p)
        if news,!busy {x.fill(Glass.round(CGPoint(x:p.x+r*0.75,y:p.y-r*0.75),4.5),with:.color(Shade.gold))}
    }
    static func glow(_ x:GraphicsContext,_ p:Path,_ a:Double,_ power:Double) {
        guard power>0.01 else {return}
        let s = Glass.conic(a,[(0,rgb(255,243,228)),(0.06,rgb(255,196,143)),(0.16,rgb(232,135,79)),(0.5,rgb(163,72,42)),(0.84,rgb(232,135,79)),(0.94,rgb(255,216,115)),(1,rgb(255,243,228))])
        for (w,o) in [(17.0,0.09),(12,0.14),(8,0.24),(4.5,0.5)] {var c = x;c.opacity = x.opacity*power*o;c.stroke(p,with:s,style:StrokeStyle(lineWidth:w,lineJoin:.round))}
    }
    static func rim(_ x:GraphicsContext,_ p:Path,_ a:Double,_ power:Double,_ w:Double = 2) {
        var c = x;c.opacity = x.opacity*power
        c.stroke(p,with:Glass.conic(a,[(0,.white),(0.12,rgb(255,199,155)),(0.5,rgb(200,108,66)),(0.88,rgb(255,217,138)),(1,.white)]),lineWidth:w)
    }
    static func ground(_ glass:Bool,_ o:Double,_ r:Double)->GraphicsContext.Shading {
        .linearGradient(Gradient(colors:glass ? [Shade.duo(0xFFFFFF,0x302A27,o,o),Shade.duo(0xE6E2DF,0x201B19,o,o)]:[Shade.duo(0xFFFFFF,0x544B45,o,o),Shade.duo(0xF1EEEC,0x322C28,o,o)]),startPoint:CGPoint(x:0,y:-r),endPoint:CGPoint(x:0,y:r))
    }
    // The field, without what is written on it.
    static func field(_ x:GraphicsContext,_ p:Path,_ q:Petal,_ r0:Double,_ r1:Double,_ a:Double,_ h:Double,lit:Bool,_ look:LensLook,_ light:Double,_ finger:Double) {
        if lit {glow(x,p,finger,h)}
        x.fill(p,with:ground(look.glass,look.cover,r1))
        if h>0.01 {var c = x;c.opacity = x.opacity*h;c.fill(p,with:.linearGradient(Gradient(colors:[rgb(185,96,46),rgb(132,57,15)]),startPoint:CGPoint(x:-r1/2,y:-r1),endPoint:CGPoint(x:r1/2,y:r1)))}
        if let i = q.image {
            var c = x;c.clip(to:p);let m = at((r0+r1)/2,a),side = max(r1-r0,(r1-r0)*0.6+r1*0.5),k = side/min(i.size.width,i.size.height),w = i.size.width*k,v = i.size.height*k
            c.draw(Image(uiImage:i),in:CGRect(x:m.x-w/2,y:m.y-v/2,width:w,height:v))
        }
        if look.glass {Glass.lay(x,p,r0,r1,light,q.image==nil ? 1-0.3*h:0.55)}
        x.stroke(p,with:.color(Shade.edge),lineWidth:1)
        if h>0.01 {rim(x,p,finger,h*(lit ? 1:0.6),lit ? 2:1.5)}
        if q.on,h<0.99 {rim(x,p,a+Double.pi,1-h,2.4)}
    }
    // Sign and name, where they fit best.
    @MainActor static func name(_ x:GraphicsContext,_ q:Petal,_ r0:Double,_ r1:Double,_ a:Double,_ w:Double,_ by:CGPoint,_ k:Double,ring:Bool,hot:Bool = false,cover:Double = 1) {
        let has = !q.icon.isEmpty,f = PetalText.place(q.shown,r0,r1,a,w*0.9,(has ? (ring ? 9.8:10.5):12)*k,has ? 20*k:0,q.face)
        var c = x;c.translateBy(x:by.x,y:by.y)
        // On thin glass the letters need a halo, so they can be read on any film.
        if cover<0.8,!hot,q.image==nil {let k = min(1,(0.8-cover)/0.35);c.addFilter(.shadow(color:Shade.halo.opacity(0.75*k),radius:5));c.addFilter(.shadow(color:Shade.halo.opacity(k),radius:1.5))}
        if has {Draw.sign(c,q.icon,CGPoint(x:f.x,y:f.y+f.sign/2),f.sign*0.78,hot ? .white:color(q))}
        guard !q.bare else {return}
        if q.image != nil {c.addFilter(.shadow(color:.black.opacity(0.75),radius:5));c.addFilter(.shadow(color:.black.opacity(0.95),radius:1.5))}
        for (i,t) in f.lines.enumerated() {c.draw(Text(t).font(font(f.size,q.face)).foregroundStyle(hot || q.image != nil ? .white:Shade.ink),at:CGPoint(x:f.x,y:f.y+(f.sign>0 ? f.sign+f.size*0.28:0)+(Double(i)+0.54)*f.size*1.08))}
    }
}
struct LensLook {
    let glass:Bool,clear:Double
    // Near the end of the slider hardly anything but the signs stays.
    var cover:Double {0.97-(glass ? 0.3*clear+0.52*pow(clear,3):0)}
}

// MARK: fields
private struct LensInner:View,Animatable {
    let all:[Petal],rests:[Double],w:Double,s:WheelSpot,look:LensLook,lit:Bool,busy:Bool,news:Bool,finger:Double,mid:Double,half:Double,ticks:Bool
    var go:Many          // [how much of a lens, light, second ring, off, f, a] and for each field its angle, width and heat
    var animatableData:Many {get {go} set {go = newValue}}
    static let head = 6
    var body:some View {
        let side = 2*(s.z+16)
        Canvas {x,_ in
            x.translateBy(x:side/2,y:side/2)
            guard go.v.count>=Self.head+3*all.count else {return}
            let L = min(1,max(0,go.v[0])),light = go.v[1],open = go.v[2]
            let R = s.r+20;x.fill(Glass.round(.zero,R),with:Glass.radial(.zero,R,[(s.r/R*0.9,.black.opacity(0.24)),(1,.black.opacity(0))]))
            if ticks {scale(x,open)}
            for i in all.indices.sorted(by:{go.v[Self.head+3*$0+2]<go.v[Self.head+3*$1+2]}) {
                let b = Self.head+3*i,a = go.v[b],width = go.v[b+1],h = min(1,max(0,go.v[b+2])),q = all[i],r0 = s.i+5+3*h,r1 = s.r-5*s.k+4*h,m = (r0+r1)/2
                var c = x;let p = Draw.wedge(r0,r1,a,width,12)
                c.opacity = q.off==nil ? 1:0.75;Draw.field(c,p,q,r0,r1,a,h,lit:lit,look,light,finger);c.opacity = q.off==nil ? 1:0.5
                let here = at(m,a)
                if q.ai {Draw.mark(c,here,15*s.k*(1+0.08*h),busy:busy,news:news,over:h>0.5);continue}
                // Every field keeps its name. Under the finger it is only a little bigger.
                let was = at((s.i+s.r-5*s.k+5)/2,rests[i]);var d = c
                d.translateBy(x:here.x,y:here.y);d.scaleBy(x:1+0.08*h,y:1+0.08*h);d.translateBy(x:-was.x,y:-was.y)
                Draw.name(d,q,s.i+5,s.r-5*s.k,rests[i],w,.zero,s.k,ring:false,hot:h>0.5,cover:look.cover)
            }
        }.frame(width:side,height:side)
    }
    // The marks around are close together where the fields are narrow.
    private func scale(_ x:GraphicsContext,_ open:Double) {
        let n = max(1,all.count),each = n>12 ? 3:5,N = n*each,l = Lens(f:go.v[4],off:go.v[3],a:go.v[5]),begin = (rests.first ?? 0)-whole/Double(n)/2
        for i in 0..<N {
            let q = begin+Double(i)*whole/Double(N),a = l.shown(q,0).0,big = i%each==0,out = min(1,max(0,(half+0.05-abs(turned(a,mid)))/0.16+0.5))*open
            let near = lit && abs(turned(a,finger))<0.075,r = mix(s.r,s.z,out)+5
            var p = Path();p.move(to:at(r,a));p.addLine(to:at(r+(big || near ? 6:3.5),a))
            x.stroke(p,with:.color(near ? rgb(255,196,143):.white.opacity(big ? 0.85:0.4)),style:StrokeStyle(lineWidth:near ? 2.4:big ? 1.7:1.2,lineCap:.round))
        }
    }
}
private struct LensOuter:View,Animatable {
    let all:[Petal],at:[Double],step:Double,s:WheelSpot,look:LensLook,lit:Bool,finger:Double
    var go:Many          // light, and the heat of each field
    var animatableData:Many {get {go} set {go = newValue}}
    var body:some View {
        let side = 2*(s.z+16)
        Canvas {x,_ in
            x.translateBy(x:side/2,y:side/2)
            guard go.v.count>all.count else {return}
            for j in all.indices.sorted(by:{go.v[$0+1]<go.v[$1+1]}) {
                let q = all[j],h = min(1,max(0,go.v[j+1])),p = Draw.wedge(s.g,s.z,at[j],step,11);var c = x;c.opacity = q.off==nil ? 1:0.75
                Draw.field(c,p,q,s.g,s.z,at[j],h,lit:lit,look,go.v[0],finger);c.opacity = q.off==nil ? 1:0.5
                Draw.name(c,q,s.g,s.z,at[j],step,.zero,s.k,ring:true,hot:h>0.5,cover:look.cover)
            }
        }.frame(width:side,height:side)
    }
}
// The scale of a value: the marks grow near the pointer.
private struct LensScale:View,Animatable {
    var v:Double,light:Double
    let range:ClosedRange<Double>,usual:Double,s:WheelSpot,look:LensLook
    var animatableData:AnimatablePair<Double,Double> {get {.init(v,light)} set {v = newValue.first;light = newValue.second}}
    static let low = -Double.pi/2-Double.pi*5/6,span = Double.pi*5/3
    var body:some View {
        let side = 2*(s.z+16)
        Canvas {x,_ in
            x.translateBy(x:side/2,y:side/2)
            func angle(_ v:Double)->Double {Self.low+(min(range.upperBound,max(range.lowerBound,v))-range.lowerBound)/(range.upperBound-range.lowerBound)*Self.span}
            let a = angle(v),u = angle(usual),r0 = s.i+5,r1 = s.r-3,R = s.r+20,p = Draw.wedge(r0,r1,Self.low+Self.span/2,Self.span+0.24,14,gap:0)
            x.fill(Glass.round(.zero,R),with:Glass.radial(.zero,R,[(s.r/R*0.9,.black.opacity(0.24)),(1,.black.opacity(0))]))
            x.fill(p,with:Draw.ground(look.glass,look.cover,r1))
            if look.glass {Glass.lay(x,p,r0,r1,light)}
            x.stroke(p,with:.color(Shade.edge),lineWidth:1)
            if abs(a-u)>0.03 {
                var c = x;c.clip(to:p);var q = Path();q.addArc(center:.zero,radius:r1,startAngle:.radians(min(a,u)),endAngle:.radians(max(a,u)),clockwise:false);q.addArc(center:.zero,radius:r0,startAngle:.radians(max(a,u)),endAngle:.radians(min(a,u)),clockwise:true);q.closeSubpath()
                c.fill(q,with:Glass.radial(.zero,r1,[(r0/r1,rgb(171,92,59,0.25)),(1,rgb(232,135,79,0.95))]))
            }
            for i in 0...60 {
                let t = Self.low+Double(i)/60*Self.span,big = i%5==0,n = exp(-pow((t-a)/0.2,2)),l = ((big ? 11:7)+n*16)*s.k
                var q = Path();q.move(to:at(r1-6,t));q.addLine(to:at(r1-6-l,t))
                x.stroke(q,with:.color(Shade.ink.opacity(min(1,(big ? 0.8:0.42)+n*0.5))),style:StrokeStyle(lineWidth:(big ? 1.8:1.3)+n*0.9,lineCap:.round))
            }
            x.fill(Glass.round(at(r0+9,u),2.6),with:.color(Shade.ink))
            var n = Path();n.move(to:at(r0+6,a));n.addLine(to:at(r1+5,a))
            for (w,o) in [(20.0,0.1),(14,0.18),(9,0.35)] {x.stroke(n,with:.color(rgb(255,150,90,o)),style:StrokeStyle(lineWidth:w,lineCap:.round))}
            x.stroke(n,with:.color(Shade.head),style:StrokeStyle(lineWidth:4,lineCap:.round))
            if abs(v-usual)>0.0001 {let c = CGPoint(x:0,y:(r0+r1)/2);x.fill(Glass.round(c,15*s.k),with:.color(Shade.card));Draw.sign(x,"arrow.counterclockwise",c,14*s.k,Shade.ink)}
        }.frame(width:side,height:side)
    }
}
// Fills while the finger rests, and then the wheel goes further.
private struct LensCharge:View {
    let r,a,w:Double
    @State private var full = false
    private struct Arc:Shape {let r,a,w:Double;func path(in q:CGRect)->Path {var p = Path();p.addArc(center:CGPoint(x:q.midX,y:q.midY),radius:r,startAngle:.radians(a-w/2),endAngle:.radians(a+w/2),clockwise:false);return p}}
    var body:some View {Arc(r:r-6,a:a,w:max(0.05,w-0.2)).trim(from:0,to:full ? 1:0).stroke(.white,style:StrokeStyle(lineWidth:4,lineCap:.round)).onAppear {withAnimation(.linear(duration:WheelHand.rest-0.1).delay(0.1)) {full = true}}}
}
// The words in the middle roll along a big circle.
private struct Roll:ViewModifier {
    let p,far:Double
    typealias Body = AnyView
    func body(content c:_ViewModifier_Content<Roll>)->AnyView {AnyView(c.rotationEffect(.radians(p*0.62),anchor:UnitPoint(x:0.5,y:0.5+far)).opacity(1-abs(p)))}
}
struct LensWords:Equatable {var big = "",small = "",number = false,strong = false}
private struct LensHeart:View {
    let words:LensWords,s:WheelSpot,back:String,glass:Bool,light:Double,way:Double
    var play:Bool?,lit = false       // the sign of playing over the words
    // While a number changes, only the number changes.
    private var key:String {words.number ? "# "+words.small:words.big+"|"+words.small}
    var body:some View {
        let k = s.i/47,d = 2*s.i,turn = AnyTransition.asymmetric(insertion:.modifier(active:Roll(p:way,far:1.15),identity:Roll(p:0,far:1.15)),removal:.modifier(active:Roll(p:-way,far:1.15),identity:Roll(p:0,far:1.15)))
        ZStack {
            Circle().fill(LinearGradient(colors:[Shade.duo(0xFFFFFF,0x2B2522),Shade.duo(0xF3EFEC,0x0D0B0A)],startPoint:.top,endPoint:.bottom)).overlay(Circle().stroke(Shade.edge,lineWidth:1)).shadow(color:.black.opacity(0.3),radius:6,y:2)
            if glass {GlassSheet(parts:[],side:d+4,heart:s.i,light:light)}
            ZStack {
                VStack(spacing:0) {
                    Text(words.big).font(.system(size:(words.number ? 27:18)*k,weight:.semibold).monospacedDigit()).foregroundStyle(words.strong ? Shade.gold:Shade.ink).lineLimit(words.big.contains(" ") && !words.number ? 2:1).minimumScaleFactor(0.45).multilineTextAlignment(.center).frame(width:s.i*1.66)
                    if !words.small.isEmpty {Text(words.small).font(.system(size:10.5*k,weight:.medium)).foregroundStyle(Shade.faint).lineLimit(1).minimumScaleFactor(0.6).frame(width:s.i*1.5)}
                }.frame(width:d,height:d*0.66).offset(y:play==nil ? -5*k:4*k).id(key).transition(turn)
            }.frame(width:d,height:d).clipShape(Circle())
            if let play {Image(systemName:play ? "pause.fill":"play.fill").font(.system(size:13*k,weight:.semibold)).foregroundStyle(lit ? Shade.on:Shade.copper).frame(width:27*k,height:27*k).background(lit ? Shade.copper:Shade.glow,in:Circle()).offset(y:-27*k).transition(.opacity)}
            Image(systemName:back).font(.system(size:10*k,weight:.bold)).foregroundStyle(Shade.copper).offset(y:s.i*0.72)
        }.frame(width:d,height:d).animation(.spring(response:0.3,dampingFraction:0.86),value:key)
    }
}

// MARK: all of it
struct LensDisc:View {
    let s:WheelSpot,lens:Lens,look:LensLook,inner:[Petal],rests:[Double],width:Double,outer:[Petal],ats:[Double],step:Double
    var scale:(value:Double,range:ClosedRange<Double>,usual:Double)?
    var fixed = false       // the value is confirmed, so the thumb may go over the scale
    var heart:WheelHeart?,lit = false,alone = false      // alone: only the middle is seen, while the film plays
    let words:LensWords,back:String,hot:Int?,hotSub:Int?,held:Bool,turning:Bool,busy:Bool,news:Bool,charge:Int
    let tap:(_ ring:Bool,_ i:Int)->Void,middle:()->Void,nudge:(Double)->Void
    @State private var way = 1.0
    @Environment(\.accessibilityReduceMotion) private var calm
    var body:some View {
        let seen = zip(rests,inner).map{r,_ in lens.shown(r,width)},ring = !ats.isEmpty && !turning
        let finger = hotSub.flatMap{ats.indices.contains($0) ? ats[$0]:nil} ?? (held && lens.a>0 ? lens.f:hot.flatMap{seen.indices.contains($0) ? seen[$0].0:nil} ?? Glass.from),light = Glass.light(hot==nil && hotSub==nil ? nil:finger)
        let go = Many(v:[lens.a>0 ? 1:0,light,ring ? 1:0,lens.off,lens.f,lens.a]+seen.enumerated().flatMap{i,q in [q.0,q.1,hot==i ? 1:0]})
        let far = Many(v:[light]+outer.indices.map{hotSub==$0 ? 1:0}),names = inner.map(\.name).joined(separator:"|"),rim = outer.map(\.name).joined(separator:"|")
        ZStack {
            Group {
            if let k = scale {
                LensScale(v:k.value,light:light,range:k.range,usual:k.usual,s:s,look:look).opacity(fixed ? 0.5:1).animation(.easeOut(duration:0.15),value:fixed).accessibilityElement().accessibilityLabel(words.small).accessibilityValue(words.big).accessibilityAdjustableAction {nudge($0 == .increment ? 1:-1)}
            } else {
                LensInner(all:inner,rests:rests,w:width,s:s,look:look,lit:held && hotSub==nil,busy:busy,news:news,finger:finger,mid:ats.isEmpty ? 0:(ats.first!+ats.last!)/2,half:step*Double(ats.count)/2,ticks:inner.count>1,go:go)
                    .animation(calm ? nil:Glass.spring,value:go).id(names).transition(.opacity)
            }
            if ring {
                LensOuter(all:outer,at:ats,step:step,s:s,look:look,lit:held,finger:finger,go:far).animation(.easeOut(duration:0.14),value:far).id(rim).transition(.scale(scale:0.8).combined(with:.opacity).animation(calm ? nil:Glass.spring))
            }
            if charge>0 {
                if let j = hotSub,ats.indices.contains(j) {LensCharge(r:s.z,a:ats[j],w:step).id(charge)} else if let i = hot,seen.indices.contains(i) {LensCharge(r:s.r,a:seen[i].0,w:seen[i].1).id(charge)}
            }
            }.opacity(alone ? 0:1).animation(.easeOut(duration:0.25),value:alone)
            LensHeart(words:words,s:s,back:back,glass:look.glass,light:light,way:way,play:heart?.playing,lit:lit).accessibilityElement().accessibilityLabel(back=="xmark" ? tr("Zamknij menu"):tr("Wróć do narzędzi")).accessibilityAddTraits(.isButton).accessibilityAction {middle()}
                .accessibilityActions {if let heart {Button(tr(heart.playing ? "Pauza":"Odtwórz"),action:heart.toggle);Button(tr("Następne ujęcie"),action:heart.next)}}
            if scale==nil,!alone {ForEach(inner.indices,id:\.self) {i in spoken(inner[i],s.i+5,s.r,seen[i].0,seen[i].1) {tap(false,i)}}}
            if ring,!alone {ForEach(outer.indices,id:\.self) {j in spoken(outer[j],s.g,s.z,ats[j],step) {tap(true,j)}}}
        }.frame(width:2*s.z,height:2*s.z).allowsHitTesting(false)
        .onChange(of:hot) {a,b in if let a,let b,a != b,rests.indices.contains(a),rests.indices.contains(b) {way = turned(rests[b],rests[a])>0 ? 1:-1}}
        .onChange(of:hotSub) {a,b in if let a,let b,ats.indices.contains(a),ats.indices.contains(b) {way = turned(ats[b],ats[a])>0 ? 1:-1}}
    }
    private func spoken(_ x:Petal,_ r0:Double,_ r1:Double,_ a:Double,_ w:Double,_ act:@escaping ()->Void)->some View {
        let p = Draw.wedge(r0,r1,a,w,8).offsetBy(dx:s.z,dy:s.z)
        return Color.clear.frame(width:2*s.z,height:2*s.z).contentShape(.accessibility,p).accessibilityElement().accessibilityLabel(x.spoken).accessibilityAddTraits(x.on ? [.isButton,.isSelected]:.isButton).accessibilityAction(.default,act)
    }
}
// What was done, for a moment in the place of the wheel.
struct Pill:Equatable {var id = UUID();let name:String,icon:String,at:CGPoint}
struct PillView:View {
    let p:Pill,room:CGSize
    @State private var broad = false
    var body:some View {
        HStack(spacing:10) {
            Image(systemName:p.icon).font(.system(size:14,weight:.medium)).frame(width:30,height:30).overlay(Circle().stroke(AngularGradient(colors:[.white,rgb(255,199,155),rgb(200,108,66),rgb(255,217,138),.white],center:.center,angle:.degrees(-90)),lineWidth:2)).shadow(color:Shade.copper.opacity(0.7),radius:5)
            if broad {Text(trName(p.name)).font(.system(size:14,weight:.semibold)).fixedSize().padding(.trailing,8).transition(.opacity)}
        }.foregroundStyle(Shade.ink).padding(5).background(Shade.card,in:Capsule()).overlay(Capsule().stroke(Shade.edge,lineWidth:1)).shadow(color:.black.opacity(0.25),radius:8,y:3)
            .position(x:min(room.width-110,max(110,p.at.x)),y:p.at.y).allowsHitTesting(false).accessibilityHidden(true)
            .onAppear {withAnimation(.spring(response:0.34,dampingFraction:0.78)) {broad = true}}
    }
}
