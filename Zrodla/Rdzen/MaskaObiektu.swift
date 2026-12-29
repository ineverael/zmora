import Foundation

// One object pointed at with clicks, and led through the next frames by its movement, colours and edges, without any model.
struct ObjectFinder {
    static let width = 480
    // Places in the picture, 0...1 from the top left corner. inside: belongs to the object.
    struct Touch:Codable,Hashable {var x:Double;var y:Double;var inside = true}
    private var body:Palette,world:Palette,recent:Palette?,recentWorld:Palette?
    private(set) var mask:[Float]
    private var before:Plate,area:Float
    // The whole object as it was seen lately. What a pole hides for a moment comes back from here.
    private var shape:[Float]
    // From here on the object was not found. Nothing is guessed later.
    private(set) var lost = false
    private var weak = 0,drift = SIMD4<Float>(0,0,0,0)
    // The first frame. Nothing when the clicks do not show any object.
    init?(_ p:Plate,_ touches:[Touch]) {
        let w = p.w,h = p.h,n = w*h
        func at(_ t:Touch)->(Int,Int) {(min(w-1,max(0,Int(t.x*Double(w)))),min(h-1,max(0,Int(t.y*Double(h)))))}
        let ins = touches.filter{$0.inside}.map(at),outs = touches.filter{!$0.inside}.map(at)
        guard !ins.isEmpty else {return nil}
        let s = p.soft(1)
        var m = [Float](repeating:0,count:n)
        for t in ins {let one = ObjectFinder.flood(s,t,outs);for i in 0..<n where one[i]>0.5 {m[i] = 1}}
        // Firm places around every click.
        var firm = [Float](repeating:0,count:n);let r = max(2,w/160)
        for (all,v) in [(ins,Float(1)),(outs,-1)] {for (x,y) in all {for dy in -r...r {for dx in -r...r where dx*dx+dy*dy<=r*r {let a = x+dx,b = y+dy;if a>=0,a<w,b>=0,b<h {firm[b*w+a] = v}}}}}
        let places = Palette.places(s),edge = Parting.edges(p,1.4)
        var made:(Palette,Palette)?
        for _ in 0..<3 {
            let size = Float(m.reduce(0,+)),reach = max(6,Int(size.squareRoot()*0.22))
            let far = Planes.grown(m,w,h,2).map{1-$0}
            let near = Planes.grown(m,w,h,reach)
            guard let a = Palette(places,m),let b = Palette(places,far) else {break}
            made = (a,b);let score = a.against(b);var want = [Float](repeating:-3,count:n)
            for i in 0..<n where near[i]>0.5 {want[i] = max(-3,min(3,score[Int(places[i])]))*0.35+(m[i]-0.5)*0.5}
            for i in 0..<n where firm[i] != 0 {want[i] = firm[i]*4}
            let u = Parting.solve(want,edge,w,h,from:m,rounds:140)
            // Only what hangs together with a click.
            let (label,_) = Planes.parts(u,w,h);var keep = Set<Int32>();for (x,y) in ins {keep.insert(label[y*w+x])};keep.remove(0)
            m = Planes.filled(zip(u,label).map{keep.contains($1) ? $0:0},w,h){firm[$0]<0 ? -9:score[Int(places[$0])]}
        }
        let size = m.reduce(0,+);guard let made,size>=12,size<Float(n)*0.9 else {return nil}
        body = made.0;world = made.1;mask = m;before = p;area = size;shape = m
    }
    // Goes on from a mask found before, for work done in pieces. The colours come from the frame that was clicked.
    init(going from:ObjectFinder,mask:[Float],_ p:Plate) {
        self = from;self.mask = mask;before = p;shape = mask;recent = nil;recentWorld = nil;weak = 0;drift = SIMD4(0,0,0,0);lost = mask.reduce(0,+)<4
    }
    // The region of a click: grows over ever larger changes of colour, and stops where its border is the clearest.
    private static func flood(_ p:Plate,_ c:(Int,Int),_ outs:[(Int,Int)])->[Float] {
        let w = p.w,h = p.h,n = w*h,at = c.1*w+c.0
        func v(_ i:Int)->SIMD3<Float> {SIMD3(p.l[i],2*p.a[i],2*p.b[i])}
        var home = SIMD3<Float>(),k:Float = 0
        for y in max(0,c.1-2)...min(h-1,c.1+2) {for x in max(0,c.0-2)...min(w-1,c.0+2) {home += v(y*w+x);k += 1}};home /= k
        // Points in order of the largest change on the way to them, in 512 steps.
        let steps = 512;var level = [Int16](repeating:-1,count:n),queue = [[Int32]](repeating:[],count:steps)
        queue[0].append(Int32(at))
        var stop = steps;let banned = Set(outs.map{$0.1*w+$0.0})
        func far(_ a:SIMD3<Float>,_ b:SIMD3<Float>)->Float {let d = a-b;return (d*d).sum().squareRoot()}
        search:for q in 0..<steps {
            var i = 0
            while i<queue[q].count {
                let j = Int(queue[q][i]);i += 1
                if level[j]>=0 {continue}
                if banned.contains(j) {stop = q;break search}
                level[j] = Int16(q);let x = j%w,here = v(j)
                func go(_ o:Int) {
                    guard level[o]<0 else {return}
                    let u = v(o),cost = max(far(u,here)*1.0,max(0,far(u,home)-0.02)*0.45)
                    queue[max(q,min(steps-1,Int(cost*900)))].append(Int32(o))
                }
                if x>0 {go(j-1)};if x<w-1 {go(j+1)};if j>=w {go(j-w)};if j+w<n {go(j+w)}
            }
        }
        // How clear the border of every region is. All are measured in one pass over neighbouring points.
        var sum = [Float](repeating:0,count:steps+1),count = sum,size = [Int](repeating:0,count:steps),rim = [Int](repeating:0,count:steps)
        for y in 0..<h {for x in 0..<w {
            let i = y*w+x,a = level[i]<0 ? steps:Int(level[i]);if a<steps {size[a] += 1;if x==0 || y==0 || x==w-1 || y==h-1 {rim[a] += 1}}
            for (ok,o) in [(x+3<w,i+3),(y+3<h,i+3*w)] where ok {
                let b = level[o]<0 ? steps:Int(level[o]);if a==b {continue}
                let d = min(0.5,far(v(i),v(o))),lo = min(a,b),hi = max(a,b);sum[lo] += d;sum[hi] -= d;count[lo] += 1;count[hi] -= 1
            }
        }}
        var best = (Float(-1),0),s:Float = 0,c:Float = 0,all = 0,touch = 0
        for q in 0..<min(steps,stop) {
            s += sum[q];c += count[q];all += size[q];touch += rim[q]
            guard all>=max(12,n/12000),all<n*7/10,c>4 else {continue}
            // Large regions and regions along the frame are more often the background. A round one beats a ragged one of the same clearness.
            let part = Float(all)/Float(n),clear = s/c,ragged = c/3/(Float(all).squareRoot()*4)
            let value = clear*(1-0.5*part)*(1-0.6*min(1,Float(touch)/Float(w+h)))/(1+0.12*max(0,ragged-1))*min(1,0.55+0.09*log(Float(all)/Float(max(12,n/12000))))
            if value>best.0 {best = (value,q)}
        }
        return level.map{$0>=0 && Int($0)<=best.1 ? 1:0}
    }
    // Movement, turn and growth between two frames, looked for only on the object: x, y, and the two numbers of a turned scale.
    static func move(_ a:Plate,_ b:Plate,_ m:[Float],from start:SIMD4<Float>)->(way:SIMD4<Float>,error:Float) {
        var pa = [a.soft(1)],pb = [b.soft(1)],pm = [m];while min(pa.last!.w,pa.last!.h)>40 {
            let q = pa.last!;var t = Plate(w:q.w,h:q.h);t.l = pm.last!;pm.append(t.half.l);pa.append(q.half);pb.append(pb.last!.half)
        }
        var c = SIMD2<Float>(),k:Float = 0;for i in m.indices where m[i]>0.5 {c += SIMD2(Float(i%a.w),Float(i/a.w));k += 1}
        guard k>0 else {return (start,1)};c /= k
        func run(_ first:SIMD4<Float>)->(SIMD4<Float>,Float) {
            var way = first,error:Float = 1
            for level in pa.indices.reversed() {
                let A = pa[level],B = pb[level],M = pm[level],z = Float(1<<level),w = A.w,h = A.h
                var pts:[Int] = [];for i in M.indices where M[i]>0.4 {pts.append(i)};if pts.count<6 {continue}
                let skip = max(1,pts.count/2500)
                for round in 0..<(level==pa.count-1 ? 14:7) {
                    var H = [Double](repeating:0,count:16),g = [Double](repeating:0,count:4),e:Float = 0,mass:Float = 0
                    for t in stride(from:0,to:pts.count,by:skip) {
                        let i = pts[t],x = Float(i%w),y = Float(i/w),dx = x-c.x/z,dy = y-c.y/z
                        let u = x+way.x/z+way.z*dx-way.w*dy,v = y+way.y/z+way.w*dx+way.z*dy
                        guard u>=1,v>=1,u<Float(w-2),v<Float(h-2) else {continue}
                        let x0 = Int(u),y0 = Int(v),fx = u-Float(x0),fy = v-Float(y0),j = y0*w+x0
                        func one(_ s:[Float],_ f:[Float],_ k:Float) {
                            let p = f[j],q = f[j+1],r = f[j+w],o = f[j+w+1]
                            let d = ((p*(1-fx)+q*fx)*(1-fy)+(r*(1-fx)+o*fx)*fy-s[i])*k,gx = ((q-p)*(1-fy)+(o-r)*fy)*k,gy = ((r-p)*(1-fx)+(o-q)*fx)*k
                            let s2:Float = 0.05,wt = 1/(1+(d/s2)*(d/s2)),J = (gx,gy,gx*dx+gy*dy,gy*dx-gx*dy)
                            e += min(0.3,abs(d));mass += 1
                            let all = [J.0,J.1,J.2,J.3];for a in 0..<4 {g[a] += Double(wt*all[a]*d);for b in a..<4 {H[a*4+b] += Double(wt*all[a]*all[b])}}
                        }
                        one(A.l,B.l,1);one(A.a,B.a,2);one(A.b,B.b,2)
                    }
                    guard mass>12 else {break}
                    error = e/mass
                    for a in 0..<4 {for b in 0..<a {H[a*4+b] = H[b*4+a]}}
                    // A smooth object says little about turning, so small turns win.
                    let calm = Double(mass)*2e-6,wide = Double(k/(z*z));H[0] += calm;H[5] += calm;H[10] += calm*wide+1e-9;H[15] += calm*wide+1e-9
                    guard let d = Planes.solve(H,g) else {break}
                    way.x -= Float(d[0])*z;way.y -= Float(d[1])*z
                    if level<pa.count-1 {way.z = min(0.25,max(-0.25,way.z-Float(d[2])));way.w = min(0.35,max(-0.35,way.w-Float(d[3])))}
                    if round>2,abs(d[0])+abs(d[1])<0.01 {break}
                }
            }
            return (way,error)
        }
        var best = run(start);if best.1>0.02 {let o = run(SIMD4(0,0,0,0));if o.1<best.1 {best = o}}
        return (best.0,best.1)
    }
    private static func moved(_ m:[Float],_ w:Int,_ h:Int,_ way:SIMD4<Float>,around:[Float])->[Float] {
        var c = SIMD2<Float>(),k:Float = 0;for i in m.indices where around[i]>0.5 {c += SIMD2(Float(i%w),Float(i/w));k += 1};guard k>0 else {return m};c /= k
        // The other way round: where every new point came from.
        let s = 1+way.z,t = way.w,d = s*s+t*t;var o = [Float](repeating:0,count:w*h)
        for y in 0..<h {for x in 0..<w {
            let a = Float(x)-c.x-way.x,b = Float(y)-c.y-way.y,u = (s*a+t*b)/d+c.x,v = (s*b-t*a)/d+c.y
            guard u>=0,v>=0,u<=Float(w-1),v<=Float(h-1) else {continue}
            let x0 = min(w-2,Int(u)),y0 = min(h-2,Int(v)),fx = u-Float(x0),fy = v-Float(y0),j = y0*w+x0
            o[y*w+x] = (m[j]*(1-fx)+m[j+1]*fx)*(1-fy)+(m[j+w]*(1-fx)+m[j+w+1]*fx)*fy
        }}
        return o
    }
    // The next frame, or the one before when a film is read backwards. Empty once the object is lost.
    mutating func next(_ p:Plate)->[Float] {
        let w = p.w,h = p.h,n = w*h,none = [Float](repeating:0,count:n)
        guard !lost else {return none}
        let (way,error) = ObjectFinder.move(before,p,mask,from:drift)
        let turned = ObjectFinder.moved(mask,w,h,way,around:mask),whole = ObjectFinder.moved(shape,w,h,way,around:mask),speed = (way.x*way.x+way.y*way.y).squareRoot()
        let band = min(14,max(5,Int(4+speed*0.15+error*60)))
        let s = p.soft(1),places = Palette.places(s)
        let a = recent.map{body.mixed($0,0.4)} ?? body,b = recentWorld.map{world.mixed($0,0.6)} ?? world,score = a.against(b)
        // Behind something that covers it the object goes on.
        var guess = turned;for i in 0..<n where whole[i]>0.5 && score[Int(places[i])]>0.5 {guess[i] = max(guess[i],whole[i])}
        // Colours close to every point, on both sides of the expected border.
        let inside = Planes.shrunk(guess,w,h,2),near = Planes.grown(guess,w,h,band),outside = Planes.grown(guess,w,h,3).map{1-$0},r = 16
        let wi = Planes.blur(inside,w,h,r),wo = Planes.blur(outside,w,h,r)
        func stats(_ v:[Float],_ s:[Float],_ all:[Float],_ k:Float)->([Float],[Float]) {
            var m1 = v,m2 = v;for i in 0..<n {let x = v[i]*k;m1[i] = x*s[i];m2[i] = x*x*s[i]};m1 = Planes.blur(m1,w,h,r);m2 = Planes.blur(m2,w,h,r)
            for i in 0..<n where all[i]>0.0005 {m1[i] /= all[i];m2[i] = max(0,m2[i]/all[i]-m1[i]*m1[i])+0.0006};return (m1,m2)
        }
        var local = [Float](repeating:0,count:n)
        for (v,k) in [(s.l,Float(1)),(s.a,2),(s.b,2)] {
            let (mi,vi) = stats(v,inside,wi,k),(mo,vo) = stats(v,outside,wo,k)
            for i in 0..<n where near[i]>0.5 && wi[i]>0.01 && wo[i]>0.01 {let x = v[i]*k,di = x-mi[i],d2 = x-mo[i];local[i] += 0.5*(d2*d2/vo[i]-di*di/vi[i]+log(vo[i]/vi[i]))}
        }
        let place = Planes.blur(Planes.blur(guess,w,h,band/2+1),w,h,band/2+1)
        var want = [Float](repeating:-3,count:n)
        for i in 0..<n where near[i]>0.5 {
            want[i] = max(-2.5,min(2.5,local[i]))*0.22+max(-3,min(3,score[Int(places[i])]))*0.18+(place[i]-0.5)*1.5
        }
        var m = Parting.solve(want,Parting.edges(p,1.2),w,h,from:guess,rounds:70)
        m = Planes.filled(m,w,h){score[Int(places[$0])]}
        // Crumbs apart from the object go.
        let (label,sizes) = Planes.parts(m,w,h);let top = sizes.dropFirst().max() ?? 0
        for i in 0..<n where label[i]==0 || sizes[Int(label[i])]*12<top {m[i] = min(m[i],0.49)*(label[i]==0 ? 1:0)}
        let size = m.reduce(0,+);var fit:Float = 0,k:Float = 0,first = body.against(world)
        for i in 0..<n where m[i]>0.5 {fit += first[Int(places[i])];k += 1};first = []
        fit = k>0 ? fit/k:-9
        // Too little of it left, or other colours than at the click: it went behind something or out of the picture.
        weak = size<area*0.12 || fit < -0.2 || size>area*6 ? weak+1:0
        if size<12 || weak>=4 {lost = true;mask = none;return none}
        if fit>0.3,size>area*0.5 {
            let core = Planes.shrunk(m,w,h,2),far = Planes.grown(m,w,h,4).map{1-$0}
            if let x = Palette(places,core) {recent = recent?.mixed(x,0.1) ?? x};if let x = Palette(places,far) {recentWorld = recentWorld?.mixed(x,0.1) ?? x}
        }
        // Slow growth and shrinking is followed.
        area += (size-area)*0.02
        drift = SIMD4(way.x,way.y,0,0);mask = m;before = p
        for i in 0..<n {shape[i] = whole[i]+(m[i]-whole[i])*(m[i]>whole[i] ? 0.5:0.03)}
        return m
    }
}
