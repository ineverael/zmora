import Foundation

// Sky found by its colour, place and evenness, without any model. It begins at the top of the picture and ends where the picture changes.
struct SkyFinder {
    static let width = 480
    // Remembered between frames, so the edge does not jump: colours of the sky and of the rest, and the last mask.
    private var sky:Palette?,rest:Palette?,last:[Float]?,size = (0,0)
    init() {}
    // The rough mask in the size of the plate. Empty when there is no sky.
    mutating func next(_ p:Plate)->[Float] {
        let w = p.w,h = p.h,n = w*h,none = [Float](repeating:0,count:n)
        if size != (w,h) {sky = nil;rest = nil;last = nil;size = (w,h)}
        let s = p.soft(1),places = Palette.places(s)
        guard let start = SkyFinder.first(p,s) else {
            // One doubtful frame does not switch the sky off when its colours are still there.
            guard let a = sky,let b = rest,let old = last else {return none}
            let score = a.against(b),top = (0..<w*max(1,h/12)).reduce(Float(0)){$0+(score[Int(places[$1])]>0 ? 1:0)}/Float(w*max(1,h/12))
            guard top>0.5 else {sky = nil;rest = nil;last = nil;return none}
            return finish(p,s,places,old,a,b)
        }
        let low = Planes.grown(start,w,h,3)
        guard let a = Palette(places,start),let b = Palette(places,low.map{1-$0}) ?? Optional(Palette()) else {return none}
        let k:Float = 0.15,ca = sky?.mixed(a,k) ?? a,cb = rest?.mixed(b,k) ?? b
        sky = ca;rest = cb
        return finish(p,s,places,start,ca,cb)
    }
    private mutating func finish(_ p:Plate,_ s:Plate,_ places:[Int32],_ start:[Float],_ a:Palette,_ b:Palette)->[Float] {
        let w = p.w,h = p.h,n = w*h,score = a.against(b),edge = Parting.edges(p,0.9)
        // How busy the surroundings are: leaves and walls are, sky is not.
        let d = SkyFinder.change(p),busy = Planes.blur(d,w,h,3)
        var lowest = [Int](repeating:-1,count:w);for x in 0..<w {for y in (0..<h).reversed() where start[y*w+x]>0.5 {lowest[x] = y;break}}
        // A clear sky changes evenly over the picture, so its colour can be foretold also between branches. Among clouds this says little.
        let even = SkyFinder.even(s,start)
        // Straight down as long as the sky goes on, for narrow gaps between houses.
        for x in 0..<w {var y = lowest[x]+1;while y<h,y>0,even[y*w+x]>0.4 {lowest[x] = y;y += 1}}
        // The skyline of neighbours, so a tree in front does not hide the sky under its branches.
        var line = lowest;for x in 0..<w {for j in max(0,x-w/12)...min(w-1,x+w/12) {line[x] = max(line[x],lowest[j])}}
        var wide = line;for x in 0..<w {for j in stride(from:max(0,x-w/4),through:min(w-1,x+w/4),by:4) {wide[x] = max(wide[x],lowest[j])}}
        var want = [Float](repeating:0,count:n)
        for y in 0..<h {for x in 0..<w {
            let i = y*w+x;var v = max(-3,min(3,score[Int(places[i])]))*0.5
            v -= min(1.2,max(0,busy[i]-0.035)*16)*(1-max(0,min(1,even[i])))
            v += start[i]>0.5 ? 0.35:-0.25
            v += even[i]*1.3
            let under = even[i]>0.4 ? wide[x]:line[x]
            if y>under+h/40 {v -= 0.4+min(2.5,Float(y-under)/Float(h)*12)}
            if let last {v += (last[i]-0.5)*0.5}
            want[i] = v*0.5
        }}
        var m = Parting.solve(want,edge,w,h,from:start,rounds:last==nil ? 160:90)
        // A sky reaches the top or lies close under the skyline, in pieces between branches.
        let (label,sizes) = Planes.parts(m,w,h);var keep = [Bool](repeating:false,count:sizes.count),above = [Int](repeating:0,count:sizes.count)
        for x in 0..<w {keep[Int(label[x])] = true};for i in 0..<n where i/w<=wide[i%w]+2 {above[Int(label[i])] += 1}
        for j in 1..<max(1,sizes.count) where !keep[j] {keep[j] = above[j]*10>sizes[j]*8 && sizes[j]>=3}
        keep[0] = false;for i in 0..<n where !keep[Int(label[i])] {m[i] = min(m[i],0.3)*0}
        guard m.reduce(0,+)>Float(n)*0.004 else {last = nil;return [Float](repeating:0,count:n)}
        last = m;return m
    }
    // How well every point agrees with an even change of colour over the sky: 1 fully, below 0 not at all. Near 0 everywhere when the sky itself is uneven.
    private static func even(_ s:Plate,_ sky:[Float])->[Float] {
        let w = s.w,h = s.h,n = w*h;var H = [Double](repeating:0,count:16),g = [[Double]](repeating:[0,0,0,0],count:3),deep = 0
        func basis(_ i:Int,_ most:Int)->[Double] {let x = Double(i%w)/Double(w)-0.5,y = Double(min(most,i/w))/Double(h);return [1,x,y,y*y]}
        for i in stride(from:0,to:n,by:5) where sky[i]>0.5 {
            let q = basis(i,h),v = [Double(s.l[i]),Double(s.a[i])*2,Double(s.b[i])*2];deep = max(deep,i/w)
            for a in 0..<4 {for b in 0..<4 {H[a*4+b] += q[a]*q[b]};for c in 0..<3 {g[c][a] += q[a]*v[c]}}
        }
        for a in 0..<4 {H[a*5] += 1e-4}
        let k = g.compactMap{Planes.solve(H,$0)};guard k.count==3 else {return [Float](repeating:0,count:n)}
        var off = [Float](repeating:0,count:n),sum = 0.0,count = 0.0
        for i in 0..<n {
            let q = basis(i,deep);func d(_ c:Int,_ v:Float)->Double {let e = q[0]*k[c][0]+q[1]*k[c][1]+q[2]*k[c][2]+q[3]*k[c][3]-Double(v);return e*e}
            let e = d(0,s.l[i])+d(1,s.a[i]*2)+d(2,s.b[i]*2);off[i] = Float(e);if sky[i]>0.5 {sum += min(e,0.02);count += 1}
        }
        let usual = Float(sum/max(1,count))+0.00015,trust = min(1,0.0016/(usual+0.0004))
        return off.map{max(-1,1.15-$0/(usual*6))*trust}
    }
    // The fine edge, on the large picture. In a clear sky every gap between leaves and every twig is told by its colour alone.
    static func fine(_ p:Plate,_ m:[Float],_ w:Int,_ h:Int)->[Float] {
        var o = Rim.fine(p,m,w,h,reach:4)
        guard o.contains(where:{$0>0.5}) else {return o}
        let W = p.w,H = p.h,far = max(4,W/14),e = even(p,o),share = Planes.blur(Planes.blur(o,W,H,far),W,H,far/2)
        // How far down the sky reaches around every column.
        var low = [Int](repeating:0,count:W);for x in 0..<W {for y in (0..<H).reversed() where o[y*W+x]>0.5 {low[x] = y;break}}
        var line = low;for x in 0..<W {for j in stride(from:max(0,x-far),through:min(W-1,x+far),by:3) {line[x] = max(line[x],low[j])}}
        for i in 0..<W*H where share[i]>0.12 && share[i]<0.985 && i/W<=line[i%W] {
            // Fully agreeing is sky, clearly different is not. A mixed point on a plain border is already right, so only large differences count.
            let v:Float = e[i]>0.35 ? min(1,(e[i]-0.35)/0.35):(e[i] < -0.3 ? max(0,1+(e[i]+0.3)/0.4):o[i])
            if abs(v-o[i])>0.8 {o[i] = v}
        }
        return o
    }
    private static func change(_ p:Plate)->[Float] {
        let w = p.w,h = p.h;var d = [Float](repeating:0,count:w*h)
        for y in 0..<h {for x in 0..<w {
            let i = y*w+x,r = x<w-1 ? i+1:i-1,u = y<h-1 ? i+w:i-w
            d[i] = abs(p.l[r]-p.l[i])+abs(p.l[u]-p.l[i])+2*(abs(p.a[r]-p.a[i])+abs(p.a[u]-p.a[i])+abs(p.b[r]-p.b[i])+abs(p.b[u]-p.b[i]))
        }}
        return d
    }
    // The first guess: from the top of every column down to the first clear change. Several limits are tried, and the one that parts the picture best wins.
    private static func first(_ p:Plate,_ s:Plate)->[Float]? {
        let w = p.w,h = p.h,n = w*h
        var d = [Float](repeating:0,count:n)
        // A change over a few points, so noise and slow brightening of the sky are not edges.
        for y in 0..<h {for x in 0..<w {
            let i = y*w+x,a = max(0,y-2)*w+x,b = min(h-1,y+2)*w+x,c = y*w+max(0,x-2),e = y*w+min(w-1,x+2)
            d[i] = max(abs(s.l[a]-s.l[b])+2*abs(s.a[a]-s.a[b])+2*abs(s.b[a]-s.b[b]),abs(s.l[c]-s.l[e])+2*abs(s.a[c]-s.a[e])+2*abs(s.b[c]-s.b[e]))
        }}
        var best:(Float,[Float])?
        for limit:Float in [0.05,0.07,0.10,0.14,0.19,0.26] {
            var m = [Float](repeating:0,count:n),deep = 0
            for x in 0..<w {var y = 0;while y<h,d[y*w+x]<limit {m[y*w+x] = 1;y += 1};deep += y}
            let part = Float(deep)/Float(n);guard part>0.02,part<0.97 else {continue}
            // Tight colours above, different ones below.
            func stats(_ inside:Bool)->(SIMD3<Float>,Float) {
                var c = SIMD3<Float>(),q:Float = 0,k:Float = 0
                for i in stride(from:0,to:n,by:3) where (m[i]>0.5)==inside {let v = SIMD3(p.l[i],2*p.a[i],2*p.b[i]);c += v;q += (v*v).sum();k += 1}
                guard k>0 else {return (c,1)};c /= k;return (c,max(0,q/k-(c*c).sum()))
            }
            let a = stats(true),b = stats(false),far = ((a.0-b.0)*(a.0-b.0)).sum()
            let value = (far+0.3*b.1)/(a.1+0.004)*(0.4+min(0.6,part))
            guard looksLikeSky(a.0,a.1,part,b.0) else {continue}
            if best==nil || value>best!.0 {best = (value,m)}
        }
        guard let best else {return nil}
        return best.1
    }
    // l, red-green and yellow-blue of the upper part.
    private static func looksLikeSky(_ c:SIMD3<Float>,_ spread:Float,_ part:Float,_ under:SIMD3<Float>)->Bool {
        let blue = -c.z,green = -c.y
        guard spread<0.05,green<0.10 || blue>0.10 else {return false}
        // Blue, or bright, or warm and brighter than what is under it.
        if blue>0.05 {return true}
        return c.x>under.x+0.06 && c.x>0.32
    }
}
