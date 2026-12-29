import Foundation

// A picture made small for looking for things in it: brightness and two colours, 0...1 and -0.5...0.5, row by row from the top.
struct Plate {
    let w:Int,h:Int
    var l:[Float],a:[Float],b:[Float]
    init(w:Int,h:Int) {self.w = w;self.h = h;l = [Float](repeating:0,count:w*h);a = l;b = l}
    // Four bytes a point, red first.
    init(rgba p:UnsafePointer<UInt8>,_ w:Int,_ h:Int,row:Int) {
        self.init(w:w,h:h)
        for y in 0..<h {for x in 0..<w {
            let q = p+y*row+x*4,r = Float(q[0])/255,g = Float(q[1])/255,u = Float(q[2])/255,i = y*w+x
            l[i] = 0.3*r+0.59*g+0.11*u;a[i] = (r-g)*0.5;b[i] = (r+g)*0.25-u*0.5
        }}
    }
    // Averages of squares.
    var half:Plate {
        let nw = max(1,w/2),nh = max(1,h/2);var o = Plate(w:nw,h:nh)
        func one(_ s:[Float])->[Float] {
            var d = [Float](repeating:0,count:nw*nh)
            for y in 0..<nh {for x in 0..<nw {let i = y*2*w+x*2,r = x*2+1<w ? 1:0,u = y*2+1<h ? w:0;d[y*nw+x] = (s[i]+s[i+r]+s[i+u]+s[i+u+r])/4}}
            return d
        }
        o.l = one(l);o.a = one(a);o.b = one(b);return o
    }
    func soft(_ r:Int)->Plate {var o = self;o.l = Planes.blur(l,w,h,r);o.a = Planes.blur(a,w,h,r);o.b = Planes.blur(b,w,h,r);return o}
}
enum Planes {
    // The average of a square around every point. At the edges only what is there counts.
    static func blur(_ v:[Float],_ w:Int,_ h:Int,_ r:Int)->[Float] {
        guard r>0 else {return v}
        var t = [Float](repeating:0,count:w*h),o = t,line = [Float](repeating:0,count:w)
        v.withUnsafeBufferPointer{v in t.withUnsafeMutableBufferPointer{t in o.withUnsafeMutableBufferPointer{o in line.withUnsafeMutableBufferPointer{line in
            for y in 0..<h {
                var s:Float = 0,n:Float = 0;let k = y*w
                for x in 0..<min(w,r) {s += v[k+x];n += 1}
                for x in 0..<w {
                    if x+r<w {s += v[k+x+r];n += 1}
                    if x-r-1>=0 {s -= v[k+x-r-1];n -= 1}
                    t[k+x] = s/n
                }
            }
            var n:Float = 0
            for y in 0..<min(h,r) {for x in 0..<w {line[x] += t[y*w+x]};n += 1}
            for y in 0..<h {
                if y+r<h {for x in 0..<w {line[x] += t[(y+r)*w+x]};n += 1}
                if y-r-1>=0 {for x in 0..<w {line[x] -= t[(y-r-1)*w+x]};n -= 1}
                let k = 1/n;for x in 0..<w {o[y*w+x] = line[x]*k}
            }
        }}}}
        return o
    }
    // Points at least r inside, and points at most r outside.
    static func shrunk(_ m:[Float],_ w:Int,_ h:Int,_ r:Int)->[Float] {blur(m.map{$0>0.5 ? 1:0},w,h,r).map{$0>0.9995 ? 1:0}}
    static func grown(_ m:[Float],_ w:Int,_ h:Int,_ r:Int)->[Float] {blur(m.map{$0>0.5 ? 1:0},w,h,r).map{$0>0.0005 ? 1:0}}
    static func scaled(_ v:[Float],_ w:Int,_ h:Int,_ tw:Int,_ th:Int)->[Float] {
        guard w != tw || h != th else {return v}
        var o = [Float](repeating:0,count:tw*th)
        for y in 0..<th {
            let fy = min(Float(h-1),max(0,(Float(y)+0.5)*Float(h)/Float(th)-0.5)),y0 = Int(fy),y1 = min(h-1,y0+1),ky = fy-Float(y0)
            for x in 0..<tw {
                let fx = min(Float(w-1),max(0,(Float(x)+0.5)*Float(w)/Float(tw)-0.5)),x0 = Int(fx),x1 = min(w-1,x0+1),kx = fx-Float(x0)
                let p = v[y0*w+x0]*(1-kx)+v[y0*w+x1]*kx,q = v[y1*w+x0]*(1-kx)+v[y1*w+x1]*kx
                o[y*tw+x] = p*(1-ky)+q*ky
            }
        }
        return o
    }
    // Numbers of connected parts, and how large they are. Part 0 is what does not belong.
    static func parts(_ m:[Float],_ w:Int,_ h:Int)->(label:[Int32],sizes:[Int]) {
        var out = [Int32](repeating:0,count:w*h),sizes = [0],stack:[Int] = []
        for s in 0..<w*h where m[s]>0.5 && out[s]==0 {
            let n = Int32(sizes.count);var k = 0;stack.append(s);out[s] = n
            while let i = stack.popLast() {
                k += 1;let x = i%w
                if x>0,m[i-1]>0.5,out[i-1]==0 {out[i-1] = n;stack.append(i-1)}
                if x<w-1,m[i+1]>0.5,out[i+1]==0 {out[i+1] = n;stack.append(i+1)}
                if i>=w,m[i-w]>0.5,out[i-w]==0 {out[i-w] = n;stack.append(i-w)}
                if i+w<w*h,m[i+w]>0.5,out[i+w]==0 {out[i+w] = n;stack.append(i+w)}
            }
            sizes.append(k)
        }
        return (out,sizes)
    }
    // Four equations with four unknowns.
    static func solve(_ H:[Double],_ g:[Double])->[Double]? {
        let n = 4;var a = H,b = g
        for c in 0..<n {
            var p = c;for r in c..<n where abs(a[r*n+c])>abs(a[p*n+c]) {p = r}
            guard abs(a[p*n+c])>1e-12 else {return nil}
            if p != c {for k in 0..<n {a.swapAt(p*n+k,c*n+k)};b.swapAt(p,c)}
            for r in c+1..<n {let f = a[r*n+c]/a[c*n+c];for k in c..<n {a[r*n+k] -= f*a[c*n+k]};b[r] -= f*b[c]}
        }
        for c in (0..<n).reversed() {for k in c+1..<n {b[c] -= a[c*n+k]*b[k]};b[c] /= a[c*n+c]}
        return b
    }
    // Small openings all around closed by the object belong to it, such as windows of a car, unless the background shows through them.
    static func filled(_ m:[Float],_ w:Int,_ h:Int,_ like:(Int)->Float)->[Float] {
        let (label,sizes) = parts(m.map{1-$0},w,h);guard sizes.count>1 else {return m}
        var open = [Bool](repeating:false,count:sizes.count),sum = [Float](repeating:0,count:sizes.count)
        for x in 0..<w {open[Int(label[x])] = true;open[Int(label[(h-1)*w+x])] = true};for y in 0..<h {open[Int(label[y*w])] = true;open[Int(label[y*w+w-1])] = true}
        for i in 0..<w*h where !open[Int(label[i])] {sum[Int(label[i])] += like(i)}
        let all = m.reduce(0,+);var o = m
        for i in 0..<w*h {let k = Int(label[i]);if k>0,!open[k],Float(sizes[k])<all*0.3,sum[k]/Float(sizes[k]) > -0.7 {o[i] = 1}}
        return o
    }
}
// Which colours are in a part of the picture: a soft count of colours in 20×20×20 boxes.
struct Palette {
    static let n = 20
    var bins = [Float](repeating:0,count:n*n*n)
    static func place(_ l:Float,_ a:Float,_ b:Float)->Int {
        // Colours of ordinary pictures are close to grey, so boxes are finer there.
        func k(_ v:Float)->Int {min(n-1,max(0,Int((v<0 ? -(-v*2).squareRoot():(v*2).squareRoot())*Float(n)*0.5+Float(n)*0.5)))}
        return (min(n-1,max(0,Int(l*Float(n))))*n+k(a))*n+k(b)
    }
    static func places(_ p:Plate)->[Int32] {(0..<p.w*p.h).map{Int32(place(p.l[$0],p.a[$0],p.b[$0]))}}
    init() {}
    init?(_ places:[Int32],_ weight:[Float]) {
        var all:Float = 0
        for i in places.indices where weight[i]>0 {bins[Int(places[i])] += weight[i];all += weight[i]}
        guard all>=8 else {return nil}
        let n = Palette.n
        for step in [1,n,n*n] {
            let s = bins
            for i in 0..<s.count {let c = i/step%n;bins[i] = s[i]*0.5+(c>0 ? s[i-step]:s[i])*0.25+(c<n-1 ? s[i+step]:s[i])*0.25}
        }
        for i in bins.indices {bins[i] /= all}
    }
    func mixed(_ o:Palette,_ k:Float)->Palette {var n = self;for i in bins.indices {n.bins[i] = bins[i]*(1-k)+o.bins[i]*k};return n}
    // How much more likely every colour is here than there, as a logarithm.
    func against(_ o:Palette)->[Float] {zip(bins,o.bins).map{log(($0+0.0004)/($1+0.0004))}}
}
// Cuts a picture in two along its edges. Every point says how much it wants to be inside, and a long border costs.
enum Parting {
    // How much a border costs at every point: little where the picture changes, much where it is even.
    static func edges(_ p:Plate,_ k:Float)->[Float] {
        let w = p.w,h = p.h;var d = [Float](repeating:0,count:w*h),sum = 0.0
        for y in 0..<h {for x in 0..<w {
            let i = y*w+x,r = x<w-1 ? i+1:i,u = y<h-1 ? i+w:i
            func s(_ v:[Float],_ f:Float)->Float {let p = (v[r]-v[i])*f,q = (v[u]-v[i])*f;return p*p+q*q}
            d[i] = s(p.l,1)+s(p.a,2)+s(p.b,2);sum += Double(d[i])
        }}
        let mean = Float(sum/Double(w*h))+0.00008
        return d.map{k*(0.06+exp(-$0/(1.5*mean)))}
    }
    // want: above 0 inside, below 0 outside. The result is nearly 0 or 1 everywhere. Always the same for the same numbers.
    static func solve(_ want:[Float],_ edge:[Float],_ w:Int,_ h:Int,from start:[Float],rounds:Int)->[Float] {
        var u = start,z = start,px = [Float](repeating:0,count:w*h),py = px
        let s:Float = 0.35
        want.withUnsafeBufferPointer{c in edge.withUnsafeBufferPointer{g in u.withUnsafeMutableBufferPointer{u in z.withUnsafeMutableBufferPointer{z in px.withUnsafeMutableBufferPointer{px in py.withUnsafeMutableBufferPointer{py in
            for _ in 0..<rounds {
                for y in 0..<h {
                    let k = y*w,down = y<h-1 ? w:0
                    for x in 0..<w-1 {
                        let i = k+x,a = px[i]+s*(z[i+1]-z[i]),b = py[i]+s*(z[i+down]-z[i]),n = max(1,(a*a+b*b).squareRoot()/g[i])
                        px[i] = a/n;py[i] = b/n
                    }
                    let i = k+w-1,b = py[i]+s*(z[i+down]-z[i]);px[i] = 0;py[i] = max(-g[i],min(g[i],b))
                }
                for y in 0..<h {
                    let k = y*w
                    for x in 0..<w {
                        let i = k+x,left = x>0 ? px[i-1]:0,up = y>0 ? py[i-w]:0
                        let v = min(1,max(0,u[i]+s*(px[i]-left+py[i]-up+c[i])))
                        z[i] = 2*v-u[i];u[i] = v
                    }
                }
            }
        }}}}}}
        return u
    }
}
// The fine edge. A point on a border is a mixture of the colours on its two sides, and the share of the inner one is the mask.
enum Rim {
    // mask: a rough one, of any size. reach: how far from its border the real one may be, in points of the large picture.
    static func fine(_ p:Plate,_ mask:[Float],_ mw:Int,_ mh:Int,reach:Int)->[Float] {
        let w = p.w,h = p.h,m = Planes.scaled(mask,mw,mh,w,h),n = w*h
        let inside = Planes.shrunk(m,w,h,reach),near = Planes.grown(m,w,h,reach),outside = near.map{1-$0}
        // Colours a little farther on both sides.
        let r = reach*2+2,wi = Planes.blur(inside,w,h,r),wo = Planes.blur(outside,w,h,r)
        func mean(_ v:[Float],_ s:[Float],_ all:[Float])->[Float] {
            var t = v;for i in 0..<n {t[i] *= s[i]};t = Planes.blur(t,w,h,r);for i in 0..<n {t[i] = all[i]>0.001 ? t[i]/all[i]:0};return t
        }
        let i0 = mean(p.l,inside,wi),i1 = mean(p.a,inside,wi),i2 = mean(p.b,inside,wi),o0 = mean(p.l,outside,wo),o1 = mean(p.a,outside,wo),o2 = mean(p.b,outside,wo)
        // How uneven each side is: with much texture the colour says little.
        let q = mean(p.l.map{$0*$0},inside,wi),z = mean(p.l.map{$0*$0},outside,wo)
        let soft = Planes.blur(m,w,h,1)
        var out = m
        for i in 0..<n {
            if inside[i]>0.5 {out[i] = 1;continue};if outside[i]>0.5 {out[i] = 0;continue}
            let rough = min(1,max(0,(soft[i]-0.5)*1.6+0.5));out[i] = rough
            guard wi[i]>0.01,wo[i]>0.01 else {continue}
            let d0 = i0[i]-o0[i],d1 = (i1[i]-o1[i])*2,d2 = (i2[i]-o2[i])*2,dd = d0*d0+d1*d1+d2*d2
            let share = ((p.l[i]-o0[i])*d0+(p.a[i]-o1[i])*2*d1+(p.b[i]-o2[i])*2*d2)/max(dd,1e-6)
            let uneven = max(0,q[i]-i0[i]*i0[i])+max(0,z[i]-o0[i]*o0[i]),sure = min(1,max(0,dd/(dd+4*uneven+0.0012)*1.5-0.35))
            // Colours further from the rough border need to be clearer.
            out[i] = rough+(min(1,max(0,(share-0.08)/0.84))-rough)*sure
        }
        return out
    }
}
