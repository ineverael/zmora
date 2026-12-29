import Foundation
import AVFoundation
import CoreImage

// How the sky moves in a recording, so a new one goes with the camera. Measured on clouds and on what lies far away, just under the edge of the sky.
// Things near the camera move differently, therefore the shaking of the whole picture is not enough here.
struct SkyPath:Codable,Equatable {
    var from:Double
    var to:Double
    var tall:Double             // height of the upright picture in its widths
    var times:[Double] = []
    var x:[Double] = []         // where the middle of the first picture is now, in widths
    var y:[Double] = []
    var turn:[Double] = []      // clockwise, in radians
    var sure:[Double] = []      // 0...1, how well the points agreed
    var valid:Bool {
        let n = times.count
        return n>0 && [x,y,turn,sure].allSatisfy{$0.count==n && $0.allSatisfy{$0.isFinite}} && tall>0 && tall.isFinite && zip(times,times.dropFirst()).allSatisfy{$0<$1}
    }
    // Movement in a picture whose middle is 0, in its widths, measured from the top.
    struct Pose:Equatable {
        var x = 0.0,y = 0.0,turn = 0.0
        func callAsFunction(_ p:SIMD2<Double>)->SIMD2<Double> {let c = cos(turn),s = sin(turn);return SIMD2(p.x*c-p.y*s+x,p.x*s+p.y*c+y)}
        // First this one, then the next.
        func then(_ n:Pose)->Pose {let p = n(SIMD2(x,y));return Pose(x:p.x,y:p.y,turn:turn+n.turn)}
        var back:Pose {let c = cos(turn),s = sin(turn);return Pose(x:-(x*c+y*s),y:x*s-y*c,turn:-turn)}
    }
    func pose(_ t:Double)->Pose {
        guard let k = times.lastIndex(where:{$0<=t+0.0005}) else {return Pose(x:x[0],y:y[0],turn:turn[0])}
        guard k+1<times.count else {return Pose(x:x[k],y:y[k],turn:turn[k])}
        let f = max(0,(t-times[k])/(times[k+1]-times[k]));func mid(_ a:[Double])->Double {a[k]+(a[k+1]-a[k])*f}
        return Pose(x:mid(x),y:mid(y),turn:mid(turn))
    }
    // From the picture at one moment to the picture at another, both upright, in points from the top left corner.
    func move(_ a:Double,_ b:Double,_ size:CGSize)->CGAffineTransform {
        let m = pose(a).back.then(pose(b)),w = size.width
        return CGAffineTransform(translationX:-w/2,y:-size.height/2).concatenating(CGAffineTransform(rotationAngle:m.turn)).concatenating(CGAffineTransform(translationX:w/2+m.x*w,y:size.height/2+m.y*w))
    }
    // The part of a recording in which the movement is certain, 0...1.
    func trust(_ a:Double,_ b:Double)->Double {
        let all = times.indices.filter{times[$0]>=a-0.02 && times[$0]<=b+0.02};guard !all.isEmpty else {return 0}
        return Double(all.filter{sure[$0]>=0.5}.count)/Double(all.count)
    }
    // rate: of the masks of the sky, which are found first when they are missing.
    static func measure(_ m:Media,_ path:String,from:Double,to:Double,rate:Int,store:FoundStore,rest:@escaping @Sendable () async->Void,progress:@escaping (Double)->Void) async throws->SkyPath {
        try await FoundMaker.run(FoundStore.needs(.sky,path,from,to,rate:rate),in:store,rest:rest){progress($0*0.6)}
        let s = m.upright,k = min(1,480/max(s.width,s.height)),w = max(32,Int(s.width*k)),h = max(32,Int(s.height*k))
        var out = SkyPath(from:from,to:to,tall:Double(h)/Double(w)),eye = SkyEye(w,h)
        try await SilhouetteMaker.frames(m,from,to,min(60,rate)){b,t in
            await rest();try Task.checkCancellation()
            guard out.times.last.map({t>$0+0.0005}) ?? true else {return}
            let (p,a) = autoreleasepool{()->(Pose,Double) in
                let full = CGRect(x:0,y:0,width:w,height:h)
                func read(_ i:CIImage)->[UInt8] {
                    var d = [UInt8](repeating:0,count:w*h*4),e = i.extent;if e.isInfinite || e.isEmpty {e = full}
                    Renderer.gpu.render(i.transformed(by:CGAffineTransform(scaleX:Double(w)/e.width,y:Double(h)/e.height)),toBitmap:&d,rowBytes:w*4,bounds:full,format:.RGBA8,colorSpace:nil);return d
                }
                let c = read(SilhouetteMaker.upright(b,m)),l = (0..<w*h).map{(i:Int)->Float in let r = Float(c[i*4]),g = Float(c[i*4+1]),u = Float(c[i*4+2]);return (0.3*r+0.59*g+0.11*u)/255}
                let sky = FoundShelf.shared.mask(.sky,path,t).map{i in let d = read(i);return (0..<w*h).map{Float(d[$0*4])/255}} ?? [Float](repeating:0,count:w*h)
                return eye.next(l,sky)
            }
            out.times.append(t);out.x.append(p.x);out.y.append(p.y);out.turn.append(p.turn);out.sure.append(a);progress(min(0.99,0.6+0.39*max(0,(t-from)/max(0.1,to-from))))
        }
        guard out.valid else {throw Failure.message(tr("Nie udało się zmierzyć ruchu nieba."))}
        return out
    }
}
// Follows the far part of a picture from frame to frame. Every frame is compared with one kept from before, so small errors do not add up.
struct SkyEye {
    let w:Int,h:Int
    private struct Point {let x:Int,y:Int,sky:Bool}
    private struct Kept {var l:[Float],small:[Float],points:[Point],pose:SkyPath.Pose}
    private var key:Kept?,last:(l:[Float],small:[Float],sky:[Float])?,pose = SkyPath.Pose(),near = SkyPath.Pose()    // near: from the kept frame to the last one
    private static let patch = 5
    init(_ w:Int,_ h:Int) {self.w = w;self.h = h}
    // Slow changes of light are taken away, so only details are compared.
    private func sharp(_ l:[Float],_ w:Int,_ h:Int,_ r:Int)->[Float] {let b = Planes.blur(l,w,h,r);return zip(Planes.blur(l,w,h,1),b).map{$0-$1}}
    private func quarter(_ l:[Float])->[Float] {
        let a = w/4,b = h/4;var o = [Float](repeating:0,count:a*b)
        for y in 0..<b {for x in 0..<a {var s:Float = 0;for j in 0..<4 {for i in 0..<4 {s += l[(y*4+j)*w+x*4+i]}};o[y*a+x] = s/16}}
        return sharp(o,a,b,5)
    }
    mutating func next(_ light:[Float],_ sky:[Float])->(SkyPath.Pose,Double) {
        let l = sharp(light,w,h,8),small = quarter(light);defer {last = (l,small,sky)}
        guard let old = last else {key = kept(l,small,sky,pose);return (pose,1)}
        // Without any sky there is nothing to put in its place, so nothing can go wrong either.
        let none = sky.reduce(0,+)<Float(w*h)*0.004
        var found = key.flatMap{match($0,l,small,near)}
        if found == nil || found!.sure<0.6 || hypot(found!.pose.x,found!.pose.y)>0.09 || abs(found!.pose.turn)>0.05 {
            // The last frame takes the place of the kept one. What it is compared with stays when it is no better.
            let fresh = kept(old.l,old.small,old.sky,pose),other = match(fresh,l,small,SkyPath.Pose())
            if let other,other.sure>=(found?.sure ?? 0) || hypot(found!.pose.x,found!.pose.y)>0.09 {key = fresh;found = other}
        }
        guard let f = found,let k = key,f.sure>0.25 else {
            key = kept(l,small,sky,pose);near = SkyPath.Pose();return (pose,none ? 1:0)
        }
        near = f.pose;pose = k.pose.then(f.pose);return (pose,none ? 1:f.sure)
    }
    // Places with corners: in clouds, and in a band under the edge of the sky.
    private func kept(_ l:[Float],_ small:[Float],_ sky:[Float],_ pose:SkyPath.Pose)->Kept {
        let r = SkyEye.patch+7
        guard w>r*2+2,h>r*2+2 else {return Kept(l:l,small:small,points:[],pose:pose)}
        var gx = [Float](repeating:0,count:w*h),gy = gx,gz = gx
        for y in 1..<h-1 {for x in 1..<w-1 {let i = y*w+x,a = (l[i+1]-l[i-1])/2,b = (l[i+w]-l[i-w])/2;gx[i] = a*a;gy[i] = b*b;gz[i] = a*b}}
        gx = Planes.blur(gx,w,h,3);gy = Planes.blur(gy,w,h,3);gz = Planes.blur(gz,w,h,3)
        var low = [Int](repeating:-1,count:w);for x in 0..<w {for y in (0..<h).reversed() where sky[y*w+x]>0.5 {low[x] = y;break}}
        let known = low.contains{$0>=0},deep = max(20,h/6),cells = 20,tall = max(1,cells*h/w)
        var best = [(v:Float,p:Point)?](repeating:nil,count:cells*tall*2)
        for y in r..<h-r {for x in r..<w-r {
            let i = y*w+x,inside = sky[i]>0.9 && low[x]-y>SkyEye.patch+2
            if known,!inside {guard low[x]>=0,sky[i]<0.5 || y>=low[x]-2,y-low[x]<deep else {continue}}
            let a = gx[i],b = gy[i],c = gz[i],v = (a+b)/2-(((a-b)/2)*((a-b)/2)+c*c).squareRoot()
            guard v>(inside ? 0.0000015:0.00001) else {continue}
            let n = (y*tall/h*cells+x*cells/w)*2+(inside ? 0:1);if v>(best[n]?.v ?? 0) {best[n] = (v,Point(x:x,y:y,sky:inside))}
        }}
        let all = best.compactMap{$0}.sorted{$0.v>$1.v}
        return Kept(l:l,small:small,points:(all.filter{$0.p.sky}.prefix(50)+all.filter{!$0.p.sky}.prefix(60)).map{$0.p},pose:pose)
    }
    private func match(_ k:Kept,_ l:[Float],_ small:[Float],_ guess:SkyPath.Pose)->(pose:SkyPath.Pose,sure:Double)? {
        guard k.points.count>=6 else {return nil}
        let u = Double(w),mx = Double(w)/2,my = Double(h)/2
        func aimed(_ p:Point)->SIMD2<Double> {let q = guess(SIMD2((Double(p.x)-mx)/u,(Double(p.y)-my)/u));return SIMD2(q.x*u+mx,q.y*u+my)}
        // Roughly first, on a small picture and with all points together.
        let a = w/4,b = h/4;var bestCost = Float.infinity,shift = (0,0)
        k.small.withUnsafeBufferPointer{s in small.withUnsafeBufferPointer{n in
            let spots = k.points.map{p->(Int,Int,Int,Int) in let q = aimed(p);return (p.x/4,p.y/4,Int((q.x/4).rounded(.down)),Int((q.y/4).rounded(.down)))}
            for dy in -14...14 {for dx in -14...14 {
                var cost:Float = 0,many:Float = 0
                for (x,y,qx,qy) in spots {
                    let ex = qx+dx,ey = qy+dy;guard x>1,y>1,x<a-2,y<b-2,ex>1,ey>1,ex<a-2,ey<b-2 else {continue}
                    var c:Float = 0;for j in -1...1 {for i in -1...1 {c += abs(s[(y+j)*a+x+i]-n[(ey+j)*a+ex+i])}}
                    cost += min(c,0.5);many += 1
                }
                guard many>=Float(spots.count)*0.4 else {continue}
                // Of two equal answers the smaller movement is taken.
                cost = cost/many+0.00002*Float(dx*dx+dy*dy);if cost<bestCost {bestCost = cost;shift = (dx*4,dy*4)}
            }}
        }}
        var pairs:[(p:SIMD2<Double>,q:SIMD2<Double>,sky:Bool)] = [];let r = SkyEye.patch,reach = 5,side = reach*2+1
        k.l.withUnsafeBufferPointer{s in l.withUnsafeBufferPointer{n in
            for p in k.points {
                let t = aimed(p),cx = Int(t.x.rounded())+shift.0,cy = Int(t.y.rounded())+shift.1
                guard cx-r-reach>=0,cy-r-reach>=0,cx+r+reach<w,cy+r+reach<h else {continue}
                var cost = [Float](repeating:0,count:side*side),least = Float.infinity,at = 0
                for dy in 0..<side {for dx in 0..<side {
                    var c:Float = 0
                    for j in -r...r {let o = (p.y+j)*w+p.x,e = (cy+dy-reach+j)*w+cx+dx-reach;for i in -r...r {let d = s[o+i]-n[e+i];c += d*d}}
                    cost[dy*side+dx] = c;if c<least {least = c;at = dy*side+dx}
                }}
                let x = at%side,y = at/side;guard x>0,y>0,x<side-1,y<side-1 else {continue}
                var own:Float = 0;for j in -r...r {for i in -r...r {let v = s[(p.y+j)*w+p.x+i];own += v*v}}
                guard least<own*0.5 else {continue}
                // Between pixels: moved step by step the way the details lean, until both agree.
                var gxx:Float = 0,gyy:Float = 0,gxy:Float = 0
                for j in -r...r {let o = (p.y+j)*w+p.x;for i in -r...r {let a = (s[o+i+1]-s[o+i-1])/2,b = (s[o+i+w]-s[o+i-w])/2;gxx += a*a;gyy += b*b;gxy += a*b}}
                let det = gxx*gyy-gxy*gxy;guard det>1e-12 else {continue}
                let bx = cx+x-reach,by = cy+y-reach;var ux:Float = 0,uy:Float = 0
                for _ in 0..<5 {
                    let kx = Int(ux.rounded(.down)),ky = Int(uy.rounded(.down)),f = ux-Float(kx),e = uy-Float(ky);var ex:Float = 0,ey:Float = 0
                    guard bx+kx-r>0,by+ky-r>0,bx+kx+r+1<w,by+ky+r+1<h else {break}
                    for j in -r...r {
                        let o = (p.y+j)*w+p.x,q = (by+ky+j)*w+bx+kx
                        for i in -r...r {
                            let top = n[q+i]*(1-f)+n[q+i+1]*f,low = n[q+i+w]*(1-f)+n[q+i+w+1]*f,d = top*(1-e)+low*e-s[o+i]
                            ex += d*(s[o+i+1]-s[o+i-1])/2;ey += d*(s[o+i+w]-s[o+i-w])/2
                        }
                    }
                    ux -= (gyy*ex-gxy*ey)/det;uy -= (gxx*ey-gxy*ex)/det
                    guard abs(ux)<1.5,abs(uy)<1.5 else {break}
                }
                guard abs(ux)<1.5,abs(uy)<1.5 else {continue}
                let fx = Double(ux),fy = Double(uy)
                pairs.append((SIMD2((Double(p.x)-mx)/u,(Double(p.y)-my)/u),SIMD2((Double(cx+x-reach)+fx-mx)/u,(Double(cy+y-reach)+fy-my)/u),p.sky))
            }
        }}
        // Clouds tell the truth about the sky. The land under it only when there are too few of them.
        let clouds = pairs.filter{$0.sky};let many = k.points.filter{$0.sky}.count
        if many>=12,let f = SkyEye.fit(clouds.map{($0.p,$0.q)},1.2/u),Double(f.count)>=Double(many)*0.6 {return (f.pose,min(1,Double(f.count)/Double(many)/0.8))}
        guard let f = SkyEye.fit(pairs.map{($0.p,$0.q)},1.2/u) else {return nil}
        return (f.pose,min(1,Double(f.count)/Double(max(8,k.points.count))/0.7)*min(1,Double(f.count)/10))
    }
    // A shift and a turn with which most points agree.
    static func fit(_ all:[(SIMD2<Double>,SIMD2<Double>)],_ near:Double)->(pose:SkyPath.Pose,count:Int)? {
        guard all.count>=5 else {return nil}
        func solve(_ p:[(SIMD2<Double>,SIMD2<Double>)])->SkyPath.Pose {
            let n = Double(p.count),a = p.reduce(SIMD2(0,0)){$0+$1.0}/n,b = p.reduce(SIMD2(0,0)){$0+$1.1}/n;var c = 0.0,s = 0.0
            for (x,y) in p {let u = x-a,v = y-b;c += u.x*v.x+u.y*v.y;s += u.x*v.y-u.y*v.x}
            let r = c==0 && s==0 ? 0:atan2(s,c),q = SkyPath.Pose(turn:r)(a);return SkyPath.Pose(x:b.x-q.x,y:b.y-q.y,turn:r)
        }
        func good(_ m:SkyPath.Pose,_ d:Double)->[(SIMD2<Double>,SIMD2<Double>)] {all.filter{let e = m($0.0)-$0.1;return e.x*e.x+e.y*e.y<d*d}}
        var best:[(SIMD2<Double>,SIMD2<Double>)] = [],seed:UInt64 = 88172645463325252
        func dice()->Int {seed ^= seed<<13;seed ^= seed>>7;seed ^= seed<<17;return Int(seed%UInt64(all.count))}
        for _ in 0..<120 {
            let i = dice(),j = dice(),d = all[i].0-all[j].0;guard d.x*d.x+d.y*d.y>0.004 else {continue}
            let m = solve([all[i],all[j]]);guard abs(m.turn)<0.25 else {continue}
            let g = good(m,near);if g.count>best.count {best = g}
        }
        guard best.count>=5 else {return nil}
        var m = solve(best);for _ in 0..<3 {let g = good(m,near);guard g.count>=5 else {break};best = g;m = solve(g)}
        return (m,best.count)
    }
}
