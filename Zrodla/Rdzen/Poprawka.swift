import Foundation
import AVFoundation
import simd

// Some cameras take the trembling of motors for turning, among them a part of the DJI O4 Pro made in 2026. The picture knows better:
// what is left between two frames after the gyroscope has had its say is its error. Errors are kept in the directions of the camera.
struct Mend:Codable {
    static let bands = 6
    var from:Double
    var to:Double
    var gap:Double              // seconds between two bands of rows
    var times:[Double]          // the first band of every frame
    var turns:[[Float]]         // for every pair of frames, three numbers for every band: turned too far by
    var trust:[[Float]]         // for every pair, one number for every band
    var valid:Bool {
        times.count>1 && turns.count==times.count-1 && trust.count==turns.count && gap>=0 && gap<0.1 && zip(times,times.dropFirst()).allSatisfy{$0<$1}
            && turns.allSatisfy{$0.count==3*Mend.bands && $0.allSatisfy{$0.isFinite}} && trust.allSatisfy{$0.count==Mend.bands && $0.allSatisfy{$0.isFinite && $0>=0}}
    }
    // Errors slower than this many times a second stay, because a flight forward looks like slow turning.
    static func slowest(_ strength:Double)->Double {8*pow(0.1,strength)}
    // The error in every band of every frame. Only its changes were seen, so the smallest errors that explain them are taken.
    func solve(_ strength:Double)->[SIMD3<Double>] {
        let b = Mend.bands,n = times.count*b,step = (times[times.count-1]-times[0])/Double(times.count-1)
        let keep = pow(2*Double.pi*Mend.slowest(strength)*step,2),near = 0.05
        // A matrix with b numbers beside its diagonal.
        var m = [Double](repeating:0,count:n*(b+1)),v = [SIMD3<Double>](repeating:.zero,count:n)
        func tie(_ i:Int,_ j:Int,_ w:Double) {m[i*(b+1)] += w;m[j*(b+1)] += w;m[j*(b+1)+j-i] -= w}
        for i in 0..<n {m[i*(b+1)] += keep+1e-6;if i+1<n {tie(i,i+1,near)}}
        for k in turns.indices {for j in 0..<b {
            let w = Double(trust[k][j]),x = SIMD3(Double(turns[k][3*j]),Double(turns[k][3*j+1]),Double(turns[k][3*j+2])),i = k*b+j
            tie(i,i+b,w);v[i] += x*w;v[i+b] -= x*w
        }}
        // Cholesky's way, inside the band.
        for i in 0..<n {
            for d in stride(from:min(b,i),through:0,by:-1) {
                let j = i-d;var s = m[i*(b+1)+d]
                for k in max(0,i-b)..<max(max(0,i-b),j) where j-k<=b {s -= m[i*(b+1)+i-k]*m[j*(b+1)+j-k]}
                m[i*(b+1)+d] = d==0 ? max(1e-12,s).squareRoot():s/m[j*(b+1)]
            }
            for k in max(0,i-b)..<i {v[i] -= v[k]*m[i*(b+1)+i-k]};v[i] /= m[i*(b+1)]
        }
        for i in (0..<n).reversed() {for k in (i+1)..<max(i+1,min(n,i+b+1)) {v[i] -= v[k]*m[k*(b+1)+k-i]};v[i] /= m[i*(b+1)]}
        return v
    }
    func on(_ m:Motion,_ strength:Double)->Motion {
        guard strength>0,valid else {return m}
        let x = solve(strength),b = Mend.bands;var n = m,k = 0
        let spots = x.indices.map{times[$0/b]+gap*Double($0%b)}
        for i in m.times.indices {
            let t = m.times[i];guard t>=spots[0],t<=spots[spots.count-1] else {continue}
            while k+2<spots.count,spots[k+1]<=t {k += 1}
            let u = min(1,max(0,(t-spots[k])/max(1e-6,spots[k+1]-spots[k]))),d = x[k]+(x[k+1]-x[k])*u,a = simd_length(d)
            if a>1e-9 {n.turns[i] = m.turns[i]*simd_quatd(angle:a,axis:d/a)}
        }
        return n
    }
    // How strong the error is on average, in degrees.
    func size(_ strength:Double)->Double {let x = solve(strength);return (x.reduce(0){$0+simd_length_squared($1)}/Double(max(1,x.count))).squareRoot()*180 / .pi}

    // A small grey picture.
    private struct Grey {
        let w:Int,h:Int,p:[Float]
        func half()->Grey {
            let a = w/2,b = h/2;var q = [Float](repeating:0,count:a*b)
            for y in 0..<b {for x in 0..<a {let i = 2*y*w+2*x;q[y*a+x] = (p[i]+p[i+1]+p[i+w]+p[i+w+1])/4}}
            return Grey(w:a,h:b,p:q)
        }
        // Brightness and how it changes to the right and down.
        @inline(__always) func at(_ x:Float,_ y:Float)->SIMD3<Float>? {
            guard x>=1,y>=1,x<Float(w-2),y<Float(h-2) else {return nil}
            let i = Int(x),j = Int(y),a = x-Float(i),b = y-Float(j),k = j*w+i,p00 = p[k],p10 = p[k+1],p01 = p[k+w],p11 = p[k+w+1]
            let top:Float = p00+(p10-p00)*a,low:Float = p01+(p11-p01)*a
            let right:Float = (p10-p00)*(1-b)+(p11-p01)*b
            return SIMD3<Float>(top+(low-top)*b,right,low-top)
        }
    }
    private struct Look {let x:Int,y:Int,ray:SIMD3<Double>,sway:simd_float3x2}   // sway: how the point moves when its ray turns about each axis
    private struct Net {
        let w:Int,h:Int,lens:Motion.Lens,limit:Double,looks:[[Look]]
        init(_ l:Motion.Lens,_ w:Int,_ h:Int,_ every:Int) {
            self.w = w;self.h = h;lens = l;let limit = l.limit;self.limit = limit
            let k = l.width/Double(w)
            func ray(_ x:Int,_ y:Int)->SIMD3<Double> {
                let u = ((Double(x)+0.5)*k-l.width/2)/l.f,v = ((Double(y)+0.5)*k-l.height/2)/l.f
                let r = max(1e-9,hypot(u,v)),a = l.angle(r,limit),s = sin(a)/r
                return SIMD3<Double>(u*s,v*s,cos(a))
            }
            func look(_ x:Int,_ y:Int)->Look {
                let d = ray(x,y),e = 1e-3,o = Net.land(d,l,limit,k)
                func s(_ a:SIMD3<Double>)->SIMD2<Float> {let q = (Net.land(d+simd_cross(a,d)*e,l,limit,k)-o)/e;return SIMD2<Float>(Float(q.x),Float(q.y))}
                return Look(x:x,y:y,ray:d,sway:simd_float3x2(s(SIMD3(1,0,0)),s(SIMD3(0,1,0)),s(SIMD3(0,0,1))))
            }
            var all:[[Look]] = []
            for b in 0..<Mend.bands {
                var one:[Look] = []
                for y in stride(from:max(2,h*b/Mend.bands),to:min(h-2,h*(b+1)/Mend.bands),by:max(1,every/2)) {for x in stride(from:2,to:w-2,by:every) {one.append(look(x,y))}}
                all.append(one)
            }
            looks = all
        }
        static func land(_ d:SIMD3<Double>,_ l:Motion.Lens,_ limit:Double,_ k:Double)->SIMD2<Double> {
            let s = max(1e-12,hypot(d.x,d.y)),r = l.bend(min(limit,atan2(s,d.z)))*l.f/s;return SIMD2((d.x*r+l.width/2)/k-0.5,(d.y*r+l.height/2)/k-0.5)
        }
    }
    // The turn that is still missing in one band, and how sure it is.
    private static func rest(_ a:Grey,_ b:Grey,_ net:Net,_ band:Int,_ was:[simd_quatd],_ now:[simd_quatd],_ start:SIMD3<Double>)->(SIMD3<Double>,Double) {
        func row(_ q:[simd_quatd],_ y:Double)->simd_quatd {let u = min(Double(q.count-1),max(0,y/Double(net.h)*Double(q.count-1))),i = min(q.count-2,Int(u));return Motion.mix(q[i],q[i+1],u-Double(i))}
        var o = start,sure = 0.0;let l = net.lens,k = l.width/Double(net.w)
        // Where the gyroscope says each point went.
        var line = -1,qa = simd_quatd(),qb = simd_quatd()
        let went = net.looks[band].map{p->SIMD3<Double> in
            if p.y != line {line = p.y;qa = row(was,Double(p.y));qb = row(now,Double(p.y))}
            let world = qa.act(p.ray),d = qb.act(world);return row(now,Net.land(d,l,net.limit,k).y).act(world)
        }
        for _ in 0..<4 {
            var m = simd_double3x3(0),v = SIMD3<Double>(repeating:0),n = 0
            for (p,d) in zip(net.looks[band],went) {
                let q = Net.land(d+simd_cross(o,d),l,net.limit,k)
                guard let s = b.at(Float(q.x),Float(q.y)) else {continue}
                let e = s.x-a.p[p.y*a.w+p.x],j = SIMD3<Double>(simd_float2(s.y,s.z)*p.sway),w = Double(1/(1+(e*e)/64))
                v -= j*Double(e)*w;m += simd_double3x3(columns:(j*j.x*w,j*j.y*w,j*j.z*w));n += 1
            }
            guard n>60 else {return (start,0)}
            // A plain wall or sky says nothing, and then nothing is changed.
            let f = net.lens.f/k,soft = f*f*Double(n)*0.02;for i in 0..<3 {m[i][i] += soft}
            let d = m.inverse*v;o += d;sure = min(m[0][0],m[1][1],m[2][2])/(soft*20)
            guard simd_length(o)<0.12 else {return (start,0)}
            if simd_length(d)*f<0.01 {break}
        }
        return (o,min(1,sure))
    }
    static func measure(_ m:Media,_ g:Motion,from:Double,to:Double,progress:@escaping (Double)->Void) async throws->Mend {
        guard let track = m.video else {throw Failure.message(tr("Brak obrazu."))}
        let w = 960,h = max(64,Int((960*g.lens.height/g.lens.width/4).rounded())*4),reader = try AVAssetReader(asset:m.asset)
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,kCVPixelBufferWidthKey as String:w,kCVPixelBufferHeightKey as String:h])
        output.alwaysCopiesSampleData = false;reader.timeRange = CMTimeRange(start:time(from),end:time(to));reader.add(output)
        guard reader.startReading() else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu."))}
        let fine = Net(g.lens,w,h,6),rough = Net(g.lens,w/2,h/2,4)
        var out = Mend(from:from,to:to,gap:g.readout/Double(bands),times:[],turns:[],trust:[]),last:(Double,Grey,Grey)?
        while let s = output.copyNextSampleBuffer() {
            if Task.isCancelled {reader.cancelReading();throw CancellationError()}
            guard let image = CMSampleBufferGetImageBuffer(s) else {continue}
            let t = CMSampleBufferGetPresentationTimeStamp(s).seconds
            var p = [Float](repeating:0,count:w*h)
            CVPixelBufferLockBaseAddress(image,.readOnly)
            if let base = CVPixelBufferGetBaseAddressOfPlane(image,0)?.assumingMemoryBound(to:UInt8.self) {let r = CVPixelBufferGetBytesPerRowOfPlane(image,0);for y in 0..<h {for x in 0..<w {p[y*w+x] = Float(base[y*r+x])}}}
            CVPixelBufferUnlockBaseAddress(image,.readOnly)
            let big = Grey(w:w,h:h,p:p),small = big.half()
            if let (t0,big0,small0) = last {
                func rows(_ t:Double)->[simd_quatd] {(0...12).map{g.turn(t+g.readout*(Double($0)/12-0.5))}}
                let was = rows(t0),now = rows(t).map{$0.inverse},box = Box(bands)
                DispatchQueue.concurrentPerform(iterations:bands){b in
                    let (o,_) = rest(small0,small,rough,b,was,now,.zero);box.p[b] = rest(big0,big,fine,b,was,now,o)
                }
                out.turns.append(box.p.flatMap{[Float($0.0.x),Float($0.0.y),Float($0.0.z)]});out.trust.append(box.p.map{Float($0.1)})
            }
            out.times.append(t-g.readout*(0.5-0.5/Double(bands)));last = (t,big,small)
            if out.times.count%20==0 {progress(min(0.99,max(0,(t-from)/max(0.1,to-from))))}
        }
        guard reader.status == .completed else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu do końca."))}
        guard out.valid else {throw Failure.message(tr("Za mało klatek, żeby sprawdzić żyroskop."))}
        return out
    }
    private final class Box:@unchecked Sendable {
        let p:UnsafeMutableBufferPointer<(SIMD3<Double>,Double)>
        init(_ n:Int) {p = .allocate(capacity:n);p.initialize(repeating:(.zero,0))}
        deinit {p.deallocate()}
    }
}
