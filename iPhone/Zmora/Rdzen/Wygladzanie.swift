import Foundation
import CoreImage
import simd

// How a clip is steadied with the camera's own gyroscope. Nothing means that shaking is measured in the picture instead.
struct Gyro:Codable,Equatable,Hashable {
    var most = 1.3              // greatest enlargement that may hide the edges
    var straight = 0.0          // how much the bend of the lens is taken out
    var level = 0.0             // how much the horizon is kept level
    var rows = true             // every row of the picture has its own moment
    var repair = 0.0            // how much the movement of the picture may correct the gyroscope
    static let range = 1.05...2.0
    var valid:Bool {Gyro.range.contains(most) && [straight,level,repair].allSatisfy{(0...1).contains($0)}}
}
extension Gyro {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init(most:try c.decodeIfPresent(Double.self,forKey:.most) ?? 1.3,straight:try c.decodeIfPresent(Double.self,forKey:.straight) ?? 0,level:try c.decodeIfPresent(Double.self,forKey:.level) ?? 0,
                  rows:try c.decodeIfPresent(Bool.self,forKey:.rows) ?? true,repair:try c.decodeIfPresent(Double.self,forKey:.repair) ?? 0)
    }
}
// A calm way of the camera next to the real one, for one clip. Every point of the finished picture is a ray; the calm camera says
// where the ray goes, the real one says which point of the recording saw it, in the moment when that very row was read.
final class Glide:@unchecked Sendable {
    let clip:Clip,motion:Motion,set:Gyro,zoom:Double,plain:Double     // plain: enlargement without any movement
    private let limit:Double,frames:[Double],calm:[simd_quatd]
    private var w:Double {motion.lens.width}
    private var h:Double {motion.lens.height}
    static let columns = 65,lines = 37
    // Up to this width of time a movement counts as shaking.
    static func width(_ strength:Double)->Double {0.15+1.25*strength}
    // From a distance in the finished picture to the angle of its ray, both without the focal length.
    private static func open(_ r:Double,_ l:Motion.Lens,_ limit:Double,_ straight:Double)->Double {
        let a = l.angle(r,limit);return straight==0 ? a:a+(atan(r)-a)*straight
    }
    private static func ray(_ x:Double,_ y:Double,_ zoom:Double,_ l:Motion.Lens,_ limit:Double,_ straight:Double)->SIMD3<Double> {
        let p = SIMD2(x-l.width/2,y-l.height/2)/(l.f*zoom),r = simd_length(p)
        guard r>1e-9 else {return SIMD3(0,0,1)}
        let a = open(r,l,limit,straight),s = sin(a)/r;return SIMD3(p.x*s,p.y*s,cos(a))
    }
    private static func land(_ d:SIMD3<Double>,_ l:Motion.Lens,_ limit:Double)->SIMD2<Double> {
        let s = (d.x*d.x+d.y*d.y).squareRoot()
        guard s>1e-9 else {return SIMD2(l.width/2,l.height/2)}
        // What the lens cannot see goes far outside, never back into the picture.
        let a = atan2(s,d.z),r = a<=limit ? l.bend(a):l.bend(limit)+(a-limit)*4
        return SIMD2(d.x/s*r*l.f+l.width/2,d.y/s*r*l.f+l.height/2)
    }
    // The real camera while one picture was read out, from its first row to its last, turned back.
    private struct Rows {
        let back:[simd_quatd],h:Double
        init(_ m:Motion,_ t:Double,_ on:Bool,_ n:Int) {
            h = m.lens.height
            back = on && m.readout>0 ? (0...n).map{m.turn(t+m.readout*(Double($0)/Double(n)-0.5)).inverse}:[m.turn(t).inverse]
        }
        func at(_ y:Double)->simd_quatd {
            if back.count==1 {return back[0]}
            let u = min(Double(back.count-1),max(0,y/h*Double(back.count-1))),i = min(back.count-2,Int(u))
            return Motion.mix(back[i],back[i+1],u-Double(i))
        }
        // Which row saw the ray is known only when the point is, so it is asked again until it stands still.
        func find(_ world:SIMD3<Double>,_ l:Motion.Lens,_ limit:Double,from y:Double)->SIMD2<Double> {
            var p = Glide.land(at(y).act(world),l,limit)
            if back.count>1 {for _ in 0..<3 {let q = Glide.land(at(p.y).act(world),l,limit),d = abs(q.y-p.y);p = q;if d<0.05 {break}}}
            return p
        }
    }
    private static func border(_ l:Motion.Lens)->[SIMD2<Double>] {
        (0..<16).flatMap{i->[SIMD2<Double>] in let k = Double(i)/16;return [SIMD2(k*l.width,0),SIMD2(l.width,k*l.height),SIMD2((1-k)*l.width,l.height),SIMD2(0,(1-k)*l.height)]}
    }
    private static func fits(_ zoom:Double,_ q:simd_quatd,_ r:Rows,_ l:Motion.Lens,_ limit:Double,_ straight:Double,_ edge:[SIMD2<Double>])->Bool {
        edge.allSatisfy{e in
            let p = r.find(q.act(ray(e.x,e.y,zoom,l,limit,straight)),l,limit,from:e.y)
            return p.x>=0 && p.y>=0 && p.x<=l.width && p.y<=l.height
        }
    }
    private static func needed(_ q:simd_quatd,_ r:Rows,_ l:Motion.Lens,_ limit:Double,_ straight:Double,_ edge:[SIMD2<Double>],atLeast:Double)->Double {
        if fits(atLeast,q,r,l,limit,straight,edge) {return atLeast}
        var low = atLeast,high = max(2,atLeast*1.5);while high<64,!fits(high,q,r,l,limit,straight,edge) {low = high;high *= 1.5}
        for _ in 0..<12 {let k = (low+high)/2;if fits(k,q,r,l,limit,straight,edge) {high = k} else {low = k}}
        return high
    }
    // The part of the recording a clip shows, with what dissolves show beyond its edges.
    static func span(_ c:Clip,_ beyond:(Double,Double))->ClosedRange<Double> {(c.start-beyond.0)...max(c.start-beyond.0,c.end+beyond.1)}
    static let margin = 4.5     // seconds of movement needed around a clip
    init(_ m:Motion,_ c:Clip,_ g:Gyro,beyond:(Double,Double) = (0,0)) {
        clip = c;motion = m;set = g;Glide.warm()
        let l = m.lens,limit = l.limit,edge = Glide.border(l),span = Glide.span(c,beyond),straight = g.straight;self.limit = limit
        let still = Rows(Motion(lens:l,readout:0,frames:[],times:[0,1],turns:[Glide.none,Glide.none]),0,false,1)
        // A straightened picture has spare parts at its sides, so it may even be made smaller.
        let plain = straight==0 ? 1:Glide.needed(Glide.none,still,l,limit,straight,edge,atLeast:0.6);self.plain = plain
        // A light touch also takes less of the picture.
        let force = min(1,max(0,c.steady)),most = plain*(1+(g.most-1)*(0.4+0.6*force))
        // Readings every 5 ms, without what is quicker than that.
        let step = 0.005,first = m.times[0],n = max(2,Int(((m.times[m.times.count-1]-first)/step).rounded(.down))+1)
        var j = 0,raw = [simd_quatd]();raw.reserveCapacity(n)
        for i in 0..<n {
            let t = first+Double(i)*step;while j<m.times.count,m.times[j]<t-step {j += 1}
            var k = j,s = SIMD4<Double>(repeating:0);let near = m.turn(t).vector
            while k<m.times.count,m.times[k]<=t+step {let v = m.turns[k].vector,x = 1-abs(m.times[k]-t)/step;s += (simd_dot(v,near)<0 ? -v:v)*x;k += 1}
            raw.append(simd_length(s)>0.01 ? simd_quatd(vector:simd_normalize(s)):m.turn(t))
        }
        // The same way, calmer and calmer. Every next one is made from the one before.
        let pace = min(4,max(0.25,c.span/max(0.01,c.length))),top = Glide.width(force)*pace
        var widths = [min(0.03,top/2)];while widths.last!*2<top*0.8 {widths.append(widths.last!*2)};widths.append(top)
        var ways:[[simd_quatd]] = [],was = 0.0
        for x in widths {
            let more = (x*x-was*was).squareRoot(),hop = max(1,Int(max(was,more/8)/step/2)),reach = max(1,Int((3*more/step/Double(hop)).rounded(.up))),src = ways.last ?? raw
            let weights = (0...reach).map{exp(-pow(Double($0*hop)*step/more,2)/2)}
            ways.append(Glide.parallel(n){i in
                // Beyond both ends the turning goes on as it was.
                func at(_ k:Int)->simd_quatd {
                    if k<0 {let q = src[min(n-1,-k)];return src[0]*q.inverse*src[0]}
                    if k>=n {let q = src[max(0,2*(n-1)-k)];return src[n-1]*q.inverse*src[n-1]}
                    return src[k]
                }
                let mid = src[i].vector;var s = mid*weights[0]
                for r in 1...reach {for k in [i-r*hop,i+r*hop] {let v = at(k).vector;s += (simd_dot(v,mid)<0 ? -v:v)*weights[r]}}
                return simd_quatd(vector:simd_normalize(s))
            })
            was = x
        }
        let nodes = ways,steps = Double(widths.count-1)
        func way(_ k:Int,_ t:Double)->simd_quatd {let u = min(Double(n-1),max(0,(t-first)/step)),i = min(n-2,Int(u));return Motion.mix(nodes[k][i],nodes[k][i+1],u-Double(i))}
        func aim(_ t:Double,_ u:Double)->simd_quatd {
            let i = min(widths.count-2,Int(u)),q = Motion.mix(way(i,t),way(i+1,t),u-Double(i))
            guard g.level>0 else {return q}
            // Straight up or down there is no horizon to keep, and upside down it would turn the picture over.
            let d = q.inverse.act(SIMD3(0,0,1))
            func ease(_ a:Double,_ b:Double,_ v:Double)->Double {let x = min(1,max(0,(v-a)/(b-a)));return x*x*(3-2*x)}
            let k = g.level*min(1,u/steps)*ease(0.2,0.6,hypot(d.x,d.y))*ease(0,0.4,d.y)
            return q*simd_quatd(angle:-atan2(d.x,d.y)*k,axis:SIMD3(0,0,1))
        }
        // A little beyond the clip, so that its first and last picture are held like the others.
        var all = m.frames.filter{$0>=span.lowerBound-1 && $0<=span.upperBound+1};if all.isEmpty {all = [span.lowerBound]}
        let times = all
        // How calm it may be in every moment before the edges come into sight.
        let free = Glide.parallel(times.count){i->Double in
            let t = times[i],r = Rows(m,t,g.rows,6),now = way(0,t).inverse
            // Far from the real camera the mean of its turns means little, as in a flip.
            func ok(_ u:Double)->Bool {let q = aim(t,u);return abs((now*q).real)>0.992 && Glide.fits(most,q,r,l,limit,straight,edge)}
            var good = 0.0;while good<steps,ok(min(steps,good+1)) {good = min(steps,good+1)}
            if good<steps {var a = good,b = good+1;for _ in 0..<4 {let k = (a+b)/2;if ok(k) {a = k} else {b = k}};good = a}
            return good
        }
        // The change comes slowly, so it is not seen as a jerk.
        func around(_ v:[Double],_ x:Double,_ f:(ArraySlice<Double>)->Double)->[Double] {
            var a = 0,b = 0
            return v.indices.map{i in while times[i]-times[a]>x {a += 1};while b+1<v.count,times[b+1]-times[i]<=x {b += 1};return f(v[a...b])}
        }
        func mean(_ v:ArraySlice<Double>)->Double {v.reduce(0,+)/Double(v.count)}
        let far = 0.6*pace+0.5*top,held = around(around(around(free,far){$0.min()!},far/2,mean),far/2,mean)
        let soft = Glide.parallel(times.count){aim(times[$0],held[$0])}
        // Pictures shown in the clip decide about the enlargement. The one shown at its start may have begun before it.
        let mine = times.indices.filter{times[$0]>=span.lowerBound-0.05 && times[$0]<=span.upperBound+0.05}
        let worst = Glide.parallel(mine.count){k in Glide.needed(soft[mine[k]],Rows(m,times[mine[k]],g.rows,12),l,limit,straight,edge,atLeast:plain)}.max() ?? plain
        zoom = worst*1.003;frames = times;calm = soft
    }
    private static let none = simd_quatd(ix:0,iy:0,iz:0,r:1)
    private static func parallel<T>(_ n:Int,_ f:(Int)->T)->[T] {
        guard n>0 else {return []}
        let parts = min(n,16)
        var out = [[T]](repeating:[],count:parts)
        out.withUnsafeMutableBufferPointer{p in
            let base = Spot(p:p.baseAddress!)
            DispatchQueue.concurrentPerform(iterations:parts){k in base.p[k] = (n*k/parts..<n*(k+1)/parts).map(f)}
        }
        return out.flatMap{$0}
    }
    private struct Spot<T>:@unchecked Sendable {let p:UnsafeMutablePointer<[T]>}
    // The recorded picture on the screen at a moment of the recording. dense: how many pictures were made out of each one.
    func shown(_ t:Double,dense:Int = 1)->Double {
        let f = motion.frames
        // The system rounds to its own ticks.
        var low = 0,high = f.count;while low<high {let k = (low+high)/2;if f[k]<=t+0.00005 {low = k+1} else {high = k}}
        guard low>0 else {return f[0]}
        guard dense>1,low<f.count else {return f[low-1]}
        let a = f[low-1],d = (f[low]-a)/Double(dense);return a+d*((t+0.00005-a)/d).rounded(.down)
    }
    func aim(_ t:Double)->simd_quatd {
        if t<=frames[0] {return calm[0]};if t>=frames[frames.count-1] {return calm[calm.count-1]}
        var low = 0,high = frames.count-1
        while high-low>1 {let k = (low+high)/2;if frames[k]<=t {low = k} else {high = k}}
        return Motion.mix(calm[low],calm[high],(t-frames[low])/(frames[high]-frames[low]))
    }
    private lazy var rays:[SIMD3<Double>] = (0..<Glide.lines).flatMap{j in (0..<Glide.columns).map{i in
        Glide.ray(Double(i)/Double(Glide.columns-1)*w,Double(j)/Double(Glide.lines-1)*h,zoom,motion.lens,limit,set.straight)
    }}
    private let lock = NSLock()
    // For every knot of a net over the finished picture, the place in the recorded one, from its top left corner.
    func net(_ t:Double)->[SIMD2<Double>] {
        lock.lock();let rays = self.rays;lock.unlock()
        let q = aim(t),r = Rows(motion,t,set.rows,32)
        return rays.indices.map{k in r.find(q.act(rays[k]),motion.lens,limit,from:Double(k/Glide.columns)/Double(Glide.lines-1)*h)}
    }
    // Where a point of the recorded picture went, with its surroundings: what follows an object goes the same way.
    func move(_ t:Double,at p:CGPoint)->CGAffineTransform {
        let l = motion.lens,q = aim(t).inverse,r = Rows(motion,t,set.rows,32)
        func go(_ x:Double,_ y:Double)->SIMD2<Double> {
            let d = q.act(r.at(y).inverse.act(Glide.ray(x,y,1,l,limit,0))),s = hypot(d.x,d.y),a = min(atan2(s,d.z),limit)
            guard s>1e-9 else {return SIMD2(l.width/2,l.height/2)}
            var low = 0.0,high = 8.0;for _ in 0..<40 {let k = (low+high)/2;if Glide.open(k,l,limit,set.straight)<a {low = k} else {high = k}}
            let k = low*l.f*zoom/s;return SIMD2(d.x*k+l.width/2,d.y*k+l.height/2)
        }
        let x = Double(p.x),y = Double(p.y),e = 4.0,a = go(x,y),u = (go(x+e,y)-go(x-e,y))/(2*e),v = (go(x,y+e)-go(x,y-e))/(2*e)
        return CGAffineTransform(a:u.x,b:u.y,c:v.x,d:v.y,tx:a.x-u.x*x-v.x*y,ty:a.y-u.y*x-v.y*y)
    }
    // The steadied picture, of the same size as the recorded one.
    func draw(_ image:CIImage,_ t:Double,cpu:Bool = false)->CIImage {
        let e = image.extent,n = net(t);var v = [Float]();v.reserveCapacity(n.count*4)
        for j in 0..<Glide.lines {for i in 0..<Glide.columns {let p = n[j*Glide.columns+i];v += [Float(p.x/w*e.width),Float((h-p.y)/h*e.height),0,1]}}
        let net = CIImage(bitmapData:v.withUnsafeBytes{Data($0)},bytesPerRow:Glide.columns*16,size:CGSize(width:Glide.columns,height:Glide.lines),format:.RGBAf,colorSpace:nil),whole = net.extent
        guard let k = cpu ? Glide.old:(Glide.new ?? Glide.old) else {return image}
        return k.apply(extent:e,roiCallback:{i,_ in i==0 ? e:whole},arguments:[image.clampedToExtent(),net,CIVector(x:e.width,y:e.height,z:CGFloat(Glide.columns),w:CGFloat(Glide.lines))]) ?? image
    }
    // Catmull and Rom's curve through four points each way keeps the enlarged picture sharp. Pairs of points are read at once, so nine readings do for sixteen.
    private static let work = """
     g = g/size.xy*(size.zw-1.0)+0.5;
     vec2 p = READ(net,g).xy, c = floor(p-0.5)+0.5, f = p-c;
     vec2 a = f*(-0.5+f*(1.0-0.5*f)), b = 1.0+f*f*(-2.5+1.5*f), d = f*(0.5+f*(2.0-1.5*f)), e = f*f*(-0.5+0.5*f), m = b+d;
     vec2 x = c-1.0, y = c+d/m, z = c+2.0;
     vec4 r = READ(src,vec2(x.x,x.y))*a.x*a.y+READ(src,vec2(y.x,x.y))*m.x*a.y+READ(src,vec2(z.x,x.y))*e.x*a.y
       +READ(src,vec2(x.x,y.y))*a.x*m.y+READ(src,vec2(y.x,y.y))*m.x*m.y+READ(src,vec2(z.x,y.y))*e.x*m.y
       +READ(src,vec2(x.x,z.y))*a.x*e.y+READ(src,vec2(y.x,z.y))*m.x*e.y+READ(src,vec2(z.x,z.y))*e.x*e.y;
     return vec4(max(r.rgb,vec3(0.0)),1.0);
    """
    private static let new:CIKernel? = {
        let text = work.replacingOccurrences(of:"READ(net,g)",with:"net.sample(net.transform(g))").replacingOccurrences(of:#"READ\(src,(vec2\([^)]*\))\)"#,with:"src.sample(src.transform($1))",options:.regularExpression)
            .replacingOccurrences(of:"vec",with:"float")
        return try? CIKernel.kernels(withMetalString:"#include <CoreImage/CoreImage.h>\nusing namespace metal;\nextern \"C\" { [[ stitchable ]] float4 glide(coreimage::sampler src,coreimage::sampler net,float4 size,coreimage::destination dest) {\n float2 g = dest.coord();\n\(text)\n}}").first
    }()
    // Drawing without a graphics card knows only the older language.
    private static let old:CIKernel? = {
        let text = work.replacingOccurrences(of:"READ(net,g)",with:"sample(net,samplerTransform(net,g))").replacingOccurrences(of:#"READ\(src,(vec2\([^)]*\))\)"#,with:"sample(src,samplerTransform(src,$1))",options:.regularExpression)
        return CIKernel(source:"kernel vec4 glide(sampler src,sampler net,vec4 size) {\n vec2 g = destCoord();\n\(text)\n}")
    }()
    // The first use of a kernel takes a moment, so it is made before it is needed.
    static func warm() {_ = new;_ = old}
}
