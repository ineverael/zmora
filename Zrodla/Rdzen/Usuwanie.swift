import Foundation
import AVFoundation
import VideoToolbox
import CryptoKit
import simd

// A thing taken out of a recording. Positions are parts of the upright picture, from its top left corner.
struct Erase:Identifiable,Codable,Equatable {
    enum Way:String,Codable,CaseIterable {case patch,past,drawn
        var title:String {["Łatka","Tło z innych chwil","Dorysowanie AI"][Way.allCases.firstIndex(of:self)!]}
    }
    var id = UUID()
    var trail:Trail?            // nothing: the place stays still in the frame, like a spot on the lens
    var x:Double,y:Double,width:Double,height:Double    // the middle and size at the moment it was pointed at
    var round = true
    var angle = 0.0             // degrees clockwise
    var soft = 0.15,grow = 0.1
    var way = Way.past
    var fromX = 0.0,fromY = 0.0 // patch only: the way to a clean place
    static let most = 4,sizes = 0.005...1.0
    var valid:Bool {
        [x,y].allSatisfy{(0...1).contains($0)} && Erase.sizes.contains(width) && Erase.sizes.contains(height) && (-180...180).contains(angle) && (0...1).contains(soft) && (0...1).contains(grow)
            && [fromX,fromY].allSatisfy{(-1...1).contains($0)} && (trail?.valid ?? true)
    }
    // Moments at which the place of the object is known. Beyond them nothing is guessed.
    var known:ClosedRange<Double> {
        guard let t = trail,let a = t.times.first,let b = t.times.last else {return -1e6...1e6}
        return a-0.06...max(a,t.lost.map{min($0,b)} ?? b)+0.06
    }
}
extension Project {
    // The first moment of the clip from which the object is lost, in seconds of the recording.
    static func lost(_ e:Erase,_ c:Clip)->Double? {let k = e.known;return k.upperBound<c.end-0.1 ? k.upperBound:nil}
    var emptied:Bool {
        func some(_ c:[Clip],_ l:[Layer])->Bool {(c+l.map{$0.clip}).contains{!$0.erased.isEmpty}}
        return some(clips,layers) || past.contains{some($0.was.clips,$0.was.layers)}
    }
}
struct EraseStore {
    let folder:URL
    struct Need:Equatable {let path:String;let from:Double;let to:Double;let all:[Erase]}
    static let pattern = "usuniete-[0-9a-f]{16}-[0-9a-f]{16}-[0-9]+-[0-9]+\\.mov"
    private static func short(_ s:String)->String {SHA256.hash(data:Data(s.utf8)).prefix(8).map{String(format:"%02x",$0)}.joined()}
    // Beginning of names of every file made from a film, for tidying up.
    func mark(_ path:String)->String? {MediaCache.stamp(path).map{"usuniete-"+EraseStore.short("1|\(Storage.real(path))|\($0)")}}
    private func key(_ n:Need)->String? {
        let e = JSONEncoder();e.outputFormatting = .sortedKeys
        let bare = n.all.map{x->Erase in var y = x;y.id = UUID(uuid:(0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0));if x.way != .patch {y.fromX = 0;y.fromY = 0};return y}
        guard let m = mark(n.path),let d = try? e.encode(bare),let s = String(data:d,encoding:.utf8) else {return nil}
        return m+"-"+EraseStore.short(s)
    }
    func url(_ n:Need)->URL? {key(n).map{folder.appendingPathComponent($0+"-\(Int((n.from*1000).rounded()))-\(Int((n.to*1000).rounded())).mov")}}
    // A longer file serves as well.
    func find(_ n:Need)->(url:URL,from:Double,to:Double)? {
        guard let k = key(n) else {return nil}
        for name in (try? FileManager.default.contentsOfDirectory(atPath:folder.path)) ?? [] where name.hasPrefix(k+"-") && name.hasSuffix(".mov") {
            let p = name.dropFirst(k.count+1).dropLast(4).split(separator:"-").compactMap{Int($0)}
            guard p.count==2 else {continue}
            let a = Double(p[0])/1000,b = Double(p[1])/1000
            if a<=n.from+0.002 && b>=n.to-0.002 {return (folder.appendingPathComponent(name),a,b)}
        }
        return nil
    }
    func missing(_ all:[Need])->[Need] {all.filter{find($0)==nil}}
}
// The place of one object in one frame: an affine way from pixels of the small picture to a unit figure.
struct Spot {
    var a = 0.0,b = 0.0,c = 0.0,d = 0.0,x = 0.0,y = 0.0
    var round = true,band = 0.2,ramp = 0.1
    var box = (x0:0.0,y0:0.0,x1:0.0,y1:0.0)     // everything that changes, in pixels of the small picture
    @inline(__always) func far(_ u:Double,_ v:Double)->Double {
        let p = a*u+c*v+x,q = b*u+d*v+y
        return round ? (p*p+q*q).squareRoot():max(abs(p),abs(q))
    }
    @inline(__always) func weight(_ u:Double,_ v:Double)->Double {
        let t = min(1,max(0,(1+band-far(u,v))/band));return t*t*(3-2*t)
    }
    // 0 where the object still covers the background, 1 a little beyond it.
    @inline(__always) func open(_ u:Double,_ v:Double)->Double {
        let t = min(1,max(0,(far(u,v)-1-band)/ramp));return t*t*(3-2*t)
    }
}
// A frame made small, with ever smaller copies of its brightness.
final class Small {
    let w:Int,h:Int,y:[[Float]],u:[Float],v:[Float]
    init(_ w:Int,_ h:Int,_ y:[Float],_ u:[Float],_ v:[Float]) {
        self.w = w;self.h = h;self.u = u;self.v = v
        var all = [y],x = w,z = h
        while min(x,z)>=48 {
            let n = x/2,m = z/2,last = all[all.count-1]
            var o = [Float](repeating:0,count:n*m)
            last.withUnsafeBufferPointer{p in o.withUnsafeMutableBufferPointer{q in
                for j in 0..<m {for i in 0..<n {let k = 2*j*x+2*i;q[j*n+i] = (p[k]+p[k+1]+p[k+x]+p[k+x+1])*0.25}}
            }}
            all.append(o);x = n;z = m
        }
        self.y = all
    }
}
// Brightness and colour as whole planes, 16 bits, cut out around a place. Pixels of the full picture.
final class Cut16 {
    let x:Int,y:Int,w:Int,h:Int     // even numbers
    var luma:[UInt16],chroma:[UInt16]
    init(x:Int,y:Int,w:Int,h:Int) {self.x = x;self.y = y;self.w = w;self.h = h;luma = Array(repeating:0,count:w*h);chroma = Array(repeating:0,count:w*h/2)}
    var bytes:Int {w*h*3}
}
extension CVPixelBuffer {
    fileprivate var deep:Bool {CVPixelBufferGetPixelFormatType(self)==kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange}
    fileprivate func cut(_ x:Int,_ y:Int,_ w:Int,_ h:Int)->Cut16 {
        let c = Cut16(x:x,y:y,w:w,h:h)
        CVPixelBufferLockBaseAddress(self,.readOnly);defer {CVPixelBufferUnlockBaseAddress(self,.readOnly)}
        for p in 0..<2 {
            let base = CVPixelBufferGetBaseAddressOfPlane(self,p)!,row = CVPixelBufferGetBytesPerRowOfPlane(self,p),ten = deep
            func copy(_ o:UnsafeMutableBufferPointer<UInt16>) {
                for j in 0..<(p==0 ? h:h/2) {
                    let line = base+((p==0 ? y:y/2)+j)*row
                    if ten {let s = line.assumingMemoryBound(to:UInt16.self)+x;for i in 0..<w {o[j*w+i] = s[i]}}
                    else {let s = line.assumingMemoryBound(to:UInt8.self)+x;for i in 0..<w {o[j*w+i] = UInt16(s[i])<<8}}
                }
            }
            if p==0 {c.luma.withUnsafeMutableBufferPointer{copy($0)}} else {c.chroma.withUnsafeMutableBufferPointer{copy($0)}}
        }
        return c
    }
    // Averages of squares, so both passes see exactly the same small picture.
    fileprivate func small(_ k:Int)->Small {
        CVPixelBufferLockBaseAddress(self,.readOnly);defer {CVPixelBufferUnlockBaseAddress(self,.readOnly)}
        let w = CVPixelBufferGetWidth(self)/(2*k)*2,h = CVPixelBufferGetHeight(self)/(2*k)*2,ten = deep
        var y = [Float](repeating:0,count:w*h),u = [Float](repeating:0,count:w*h/4),v = u
        let part = Float(1)/Float(k*k)/65535
        func rows(_ p:Int,_ m:Int,_ f:@escaping (UnsafeMutableRawPointer,Int,Int)->Void) {
            let base = CVPixelBufferGetBaseAddressOfPlane(self,p)!,row = CVPixelBufferGetBytesPerRowOfPlane(self,p)
            DispatchQueue.concurrentPerform(iterations:(m+31)/32){n in for j in n*32..<min(m,n*32+32) {f(base+j*k*row,row,j)}}
        }
        @inline(__always) func sum<T:FixedWidthInteger&UnsignedInteger>(_ s:UnsafeMutableRawPointer,_ row:Int,_ i:Int,_ step:Int,_ off:Int,_ t:T.Type)->UInt32 {
            var all:UInt32 = 0
            for b in 0..<k {let q = (s+b*row).assumingMemoryBound(to:T.self);for a in 0..<k {all &+= UInt32(truncatingIfNeeded:q[(i*k+a)*step+off])}}
            return all
        }
        y.withUnsafeMutableBufferPointer{o in let o = o;rows(0,h){s,r,j in
            if ten {for i in 0..<w {o[j*w+i] = Float(sum(s,r,i,1,0,UInt16.self))*part}} else {for i in 0..<w {o[j*w+i] = Float(sum(s,r,i,1,0,UInt8.self))*part*256}}
        }}
        u.withUnsafeMutableBufferPointer{o in v.withUnsafeMutableBufferPointer{z in let o = o,z = z,n = w/2;rows(1,h/2){s,r,j in
            for i in 0..<n {
                if ten {o[j*n+i] = Float(sum(s,r,i,2,0,UInt16.self))*part;z[j*n+i] = Float(sum(s,r,i,2,1,UInt16.self))*part}
                else {o[j*n+i] = Float(sum(s,r,i,2,0,UInt8.self))*part*256;z[j*n+i] = Float(sum(s,r,i,2,1,UInt8.self))*part*256}
            }
        }}}
        return Small(w,h,y,u,v)
    }
}
@inline(__always) private func mix(_ p:UnsafePointer<Float>,_ w:Int,_ h:Int,_ x:Double,_ y:Double)->Float {
    let u = min(Double(w)-1.001,max(0,x)),v = min(Double(h)-1.001,max(0,y)),i = Int(u),j = Int(v),a = Float(u-Double(i)),b = Float(v-Double(j)),q = p+j*w+i
    return (q[0]*(1-a)+q[1]*a)*(1-b)+(q[w]*(1-a)+q[w+1]*a)*b
}
// Fits one frame to another around the object, with the object itself left out.
struct Fit {
    var h = matrix_identity_double3x3       // pixels of the small picture here -> there
    var gain = 1.0,bias = 0.0               // brightness here = gain × there + bias
    var u = 0.0,v = 0.0                     // colour here = there + this
    var error = 0.0                         // what still differs right around the object, against the contrast there
    @inline(__always) static func to(_ h:simd_double3x3,_ x:Double,_ y:Double)->(Double,Double) {
        let z = h.columns.0.z*x+h.columns.1.z*y+h.columns.2.z
        return ((h.columns.0.x*x+h.columns.1.x*y+h.columns.2.x)/z,(h.columns.0.y*x+h.columns.1.y*y+h.columns.2.y)/z)
    }
    // mine: the object in question. hidden: all objects, here and there.
    static func find(_ a:Small,_ b:Small,from start:Fit,mine:Spot,here:[Spot],there:[Spot],top:Int,looks:Int = 7)->Fit {
        // The surroundings: a few sizes of the object, at least a third of the picture.
        let q = mine.box,cx = min(Double(a.w),max(0,(q.x0+q.x1)/2)),cy = min(Double(a.h),max(0,(q.y0+q.y1)/2))
        let rx = max(Double(a.w)*0.17,(q.x1-q.x0)*1.1),ry = max(Double(a.h)*0.22,(q.y1-q.y0)*1.1)
        let x0 = max(1,cx-rx),x1 = min(Double(a.w)-2,cx+rx),y0 = max(1,cy-ry),y1 = min(Double(a.h)-2,cy+ry)
        guard x1-x0>8,y1-y0>8 else {return start}
        let r = max(x1-x0,y1-y0)/2,mx = (x0+x1)/2,my = (y0+y1)/2
        // Around the middle, in units of the surroundings, all unknowns have a similar size.
        let c = simd_double3x3(simd_double3(1/r,0,0),simd_double3(0,1/r,0),simd_double3(-mx/r,-my/r,1)),d = c.inverse
        var n = c*start.h*d;n = n*(1/n.columns.2.z)
        var p = [n.columns.0.x,n.columns.1.x,n.columns.2.x,n.columns.0.y,n.columns.1.y,n.columns.2.y,n.columns.0.z,n.columns.1.z,start.gain,start.bias],origin = p
        origin[8] = 1;origin[9] = 0
        var best = start
        for level in stride(from:min(top,a.y.count-1,b.y.count-1),through:0,by:-1) {
            let k = Double(1<<level),w = a.w>>level,bw = b.w>>level,bh = b.h>>level,step = max(1,((x1-x0)*(y1-y0)/(k*k)/9000).squareRoot())
            var points:[(x:Double,y:Double,i:Float,w:Double)] = []
            a.y[level].withUnsafeBufferPointer{s in
                var y = y0/k+0.5
                while y<y1/k-0.5 {
                    var x = x0/k+0.5
                    while x<x1/k-0.5 {
                        let i = Int(x),j = Int(y),u = (Double(i)+0.5)*k-0.5,v = (Double(j)+0.5)*k-0.5
                        if here.allSatisfy({$0.open(u,v)>0.99}) {let f = (mine.far(u,v)-1)/2.5;points.append(((u-mx)/r,(v-my)/r,s[j*w+i],1/(1+f*f)))}
                        x += step
                    }
                    y += step
                }
            }
            guard points.count>60 else {continue}
            var sigma = 0.1
            let frame = Around(k:k,r:r,mx:mx,my:my,w:bw,h:bh)
            for look in 0..<looks {
                var A = [Double](repeating:0,count:100),g = [Double](repeating:0,count:10)
                let (miss,mass) = b.y[level].withUnsafeBufferPointer{s in sums(s.baseAddress!,points,p,there,sigma,frame,&A,&g)}
                guard mass>20 else {break}
                sigma = max(0.008,2.2*miss/mass)
                // Where nothing shows a movement, it stays as guessed.
                var mean = 1e-9*mass;for a in 0..<8 {mean += A[a*11]/8}
                let part:[Double] = [3e-4,3e-4,1e-6,3e-4,3e-4,1e-6,3e-3,3e-3]
                for a in 0..<10 {
                    let hold:Double = a<8 ? part[a]*mean:mass*1e-3
                    A[a*11] += hold+1e-12;g[a] += hold*(origin[a]-p[a])
                    for b in 0..<a {A[a*10+b] = A[b*10+a]}
                }
                guard let move = solve(&A,&g) else {break}
                for a in 0..<10 {p[a] += move[a]}
                var most = 0.0;for a in 0..<8 {most = max(most,abs(move[a])*r/k)}
                if look>1,most<0.01 {break}
            }
            guard p.allSatisfy({$0.isFinite}),abs(p[0]-1)<0.7,abs(p[4]-1)<0.7,abs(p[6])<0.5,abs(p[7])<0.5,(0.3...3).contains(p[8]) else {return start}
        }
        best.h = d*simd_double3x3(simd_double3(p[0],p[3],p[6]),simd_double3(p[1],p[4],p[7]),simd_double3(p[2],p[5],1))*c
        best.gain = p[8];best.bias = p[9]
        best.measure(a,b,mine,here,there);return best
    }
    struct Around {let k:Double,r:Double,mx:Double,my:Double,w:Int,h:Int}
    private static func sums(_ s:UnsafePointer<Float>,_ points:[(x:Double,y:Double,i:Float,w:Double)],_ p:[Double],_ there:[Spot],_ sigma:Double,_ f:Around,_ A:inout [Double],_ g:inout [Double])->(Double,Double) {
        var miss = 0.0,mass = 0.0
        let slope:Double = p[8]*f.r/f.k
        withUnsafeTemporaryAllocation(of:Double.self,capacity:10){J in
            for e in points {
                let z:Double = 1/(p[6]*e.x+p[7]*e.y+1),X:Double = (p[0]*e.x+p[1]*e.y+p[2])*z,Y:Double = (p[3]*e.x+p[4]*e.y+p[5])*z
                let u:Double = X*f.r+f.mx,v:Double = Y*f.r+f.my,i:Double = (u+0.5)/f.k-0.5,j:Double = (v+0.5)/f.k-0.5
                guard i>1,j>1,i<Double(f.w)-2,j<Double(f.h)-2,there.allSatisfy({$0.open(u,v)>0.99}) else {continue}
                let t = Double(mix(s,f.w,f.h,i,j))
                let gx = Double(mix(s,f.w,f.h,i+0.5,j)-mix(s,f.w,f.h,i-0.5,j))*slope,gy = Double(mix(s,f.w,f.h,i,j+0.5)-mix(s,f.w,f.h,i,j-0.5))*slope
                let rest:Double = Double(e.i)-p[8]*t-p[9],q:Double = rest/sigma,near:Double = 1+q*q,o:Double = e.w/(near*near),m:Double = -(gx*X+gy*Y)*z
                J[0] = gx*e.x*z;J[1] = gx*e.y*z;J[2] = gx*z;J[3] = gy*e.x*z;J[4] = gy*e.y*z;J[5] = gy*z;J[6] = m*e.x;J[7] = m*e.y;J[8] = t;J[9] = 1
                for a in 0..<10 {let f:Double = J[a]*o;g[a] += f*rest;for b in a..<10 {A[a*10+b] += f*J[b]}}
                miss += abs(rest)*e.w;mass += e.w
            }
        }
        return (miss,mass)
    }
    // Difference of colour, and how well the ring around the object fits.
    mutating func measure(_ a:Small,_ b:Small,_ mine:Spot,_ here:[Spot],_ there:[Spot]) {
        let wide = max(mine.ramp*3,0.6)*0.5,q = mine.box,ex = (q.x1-q.x0)*wide+4,ey = (q.y1-q.y0)*wide+4
        let x0 = max(1,Int(q.x0-ex)),x1 = min(a.w-2,Int(q.x1+ex)),y0 = max(1,Int(q.y0-ey)),y1 = min(a.h-2,Int(q.y1+ey))
        guard x1>x0,y1>y0 else {return}
        let step = max(1,Int((Double((x1-x0)*(y1-y0))/6000).squareRoot()))
        var n = 0.0,s = 0.0,s2 = 0.0,e = 0.0,du = 0.0,dv = 0.0
        a.y[0].withUnsafeBufferPointer{ay in b.y[0].withUnsafeBufferPointer{by in a.u.withUnsafeBufferPointer{au in a.v.withUnsafeBufferPointer{av in b.u.withUnsafeBufferPointer{bu in b.v.withUnsafeBufferPointer{bv in
            for y in stride(from:y0,to:y1,by:step) {for x in stride(from:x0,to:x1,by:step) {
                let u = Double(x),v = Double(y),f = mine.far(u,v)
                guard f<1+mine.band+mine.ramp+2*wide,here.allSatisfy({$0.open(u,v)>0.99}) else {continue}
                let (i,j) = Fit.to(h,u,v)
                guard i>1,j>1,i<Double(b.w)-2,j<Double(b.h)-2,there.allSatisfy({$0.open(i,j)>0.99}) else {continue}
                let t = Double(ay[y*a.w+x]),rest = t-gain*Double(mix(by.baseAddress!,b.w,b.h,i,j))-bias
                n += 1;s += t;s2 += t*t;e += rest*rest
                let cx = (u+0.5)/2-0.5,cy = (v+0.5)/2-0.5,ox = (i+0.5)/2-0.5,oy = (j+0.5)/2-0.5
                du += Double(mix(au.baseAddress!,a.w/2,a.h/2,cx,cy)-mix(bu.baseAddress!,b.w/2,b.h/2,ox,oy));dv += Double(mix(av.baseAddress!,a.w/2,a.h/2,cx,cy)-mix(bv.baseAddress!,b.w/2,b.h/2,ox,oy))
            }}
        }}}}}}
        guard n>12 else {error = 1;return}
        u = du/n;v = dv/n;error = (e/n).squareRoot()/((max(0,s2/n-s*s/n/n)).squareRoot()+0.03)
    }
    static func solve(_ A:inout [Double],_ g:inout [Double])->[Double]? {
        let n = g.count
        for i in 0..<n {
            var s = A[i*n+i];for k in 0..<i {s -= A[i*n+k]*A[i*n+k]}
            guard s>1e-14 else {return nil}
            let d = s.squareRoot();A[i*n+i] = d
            for j in i+1..<n {var t = A[j*n+i];for k in 0..<i {t -= A[j*n+k]*A[i*n+k]};A[j*n+i] = t/d}
        }
        for i in 0..<n {var t = g[i];for k in 0..<i {t -= A[i*n+k]*g[k]};g[i] = t/A[i*n+i]}
        for i in (0..<n).reversed() {var t = g[i];for k in i+1..<n {t -= A[k*n+i]*g[k]};g[i] = t/A[i*n+i]}
        return g
    }
}
// What came out, in numbers and in plain words.
struct Verdict:Equatable {
    var way:Erase.Way
    var cover = 1.0         // part of the place whose real background is seen at some moment
    var error = 0.0         // how badly the surroundings fit
    static let fits = 0.42,enough = 0.9
    var good:Bool {way == .patch ? error<Verdict.fits:(error<Verdict.fits && (way == .drawn || cover>=Verdict.enough))}
    static var bad:String {tr("Tego miejsca nie da się czysto wypełnić. Spróbuj przyciąć ujęcie, zmienić kadr albo przykryć je przebitką.")}
    // For somebody who tries one way after another: what is wrong with this one only.
    var short:String {text.replacingOccurrences(of:Verdict.bad,with:tr("Spróbuj innego sposobu."))}
    var text:String {
        let part = "\(Int((cover*100).rounded(.down)))%"
        switch way {
        case .patch:return good ? tr("Łatka z czystego miejsca obok. Pasuje do otoczenia."):tr("Łatka nie pasuje do otoczenia. ")+Verdict.bad
        case .past:
            if cover<0.02 {return tr("Obiekt zasłania to miejsce przez całe ujęcie, więc tła nigdy nie było widać. ")+Verdict.bad}
            if error>=Verdict.fits {return tr("Tło widać w \(part) miejsca, ale bliskie i dalekie rzeczy przesuwają się różnie. Wynik będzie pływał. ")+Verdict.bad}
            return tr("Tło widać w \(part) miejsca.")+(cover<Verdict.enough ? tr(" Reszta będzie rozmyta. ")+Verdict.bad:"")
        case .drawn:return (cover<0.02 ? tr("Tła nigdy nie było widać. "):tr("Prawdziwe tło widać w \(part) miejsca. "))+tr("Resztę wymyśla AI.")+(error>=Verdict.fits ? tr(" Otoczenie rusza się nierówno, więc wynik może pływać."):"")
        }
    }
}
// Fills a hole in a square picture. Red, green and blue one after another, 0...1. The hole is 1.
protocol Painter:Sendable {
    var side:Int {get}
    func paint(_ picture:[Float],_ hole:[Float]) async throws->[Float]
}
// Everything for one recording: first it looks at all frames, then it draws any of them.
final class Eraser {
    let media:Media,all:[Erase],width:Int,height:Int,shrink:Int,deep:Bool
    private let track:AVAssetTrack,paths:[Trail?],w:Int,h:Int
    private(set) var times:[Double] = []
    private var keys:[Key] = []
    private var chain:[[simd_double3x3]] = []       // for every object, from every frame to the first one
    private var tint:[[[Double]]] = []              // patches: a slope of difference for every frame and channel
    var ways:[Erase.Way]
    final class Key {
        let frame:Int,time:Double,small:Small
        var clean = true,cuts:[Int:Cut16] = [:],drawn = -1       // drawn: the object this picture was invented for
        init(_ f:Int,_ t:Double,_ s:Small) {frame = f;time = t;small = s}
    }
    init(_ m:Media,_ e:[Erase],longest:Int? = nil) throws {
        guard let v = m.video else {throw Failure.message(tr("Brak obrazu."))}
        guard !e.isEmpty,e.allSatisfy({$0.valid}) else {throw Failure.message(tr("Zaznacz obiekt do usunięcia."))}
        media = m;track = v;all = e;ways = e.map{$0.way};deep = m.ten
        let k = longest.map{min(1,Double($0)/Double(max(m.size.width,m.size.height)))} ?? 1
        width = max(32,Int((Double(m.size.width)*k/2).rounded())*2);height = max(32,Int((Double(m.size.height)*k/2).rounded())*2)
        shrink = max(1,Int((Double(max(width,height))/(longest==nil ? 960:640)).rounded(.up)));w = width/(2*shrink)*2;h = height/(2*shrink)*2
        paths = e.map{$0.trail?.calm(0.05)}
    }
    var look:[String:Any] {[kCVPixelBufferPixelFormatTypeKey as String:deep ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange:kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        kCVPixelBufferWidthKey as String:width,kCVPixelBufferHeightKey as String:height,kCVPixelBufferIOSurfacePropertiesKey as String:[String:Any]()]}
    // Calls back for every frame. The picture may be changed.
    func read(_ from:Double,_ to:Double,_ f:(CVPixelBuffer,CMTime) async throws->Void) async throws {
        let reader = try AVAssetReader(asset:media.asset),out = AVAssetReaderTrackOutput(track:track,outputSettings:look)
        out.alwaysCopiesSampleData = true
        reader.timeRange = CMTimeRange(start:time(max(media.range.start.seconds,from)),end:time(min(media.range.end.seconds,to)));reader.add(out)
        guard reader.startReading() else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu."))}
        defer {if reader.status == .reading {reader.cancelReading()}}
        while let s = out.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let b = CMSampleBufferGetImageBuffer(s) else {continue}
            try await f(b,CMSampleBufferGetPresentationTimeStamp(s))
        }
        guard reader.status == .completed else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu do końca."))}
    }
    // Where object number n is at a moment. Nothing when its place is not known.
    func spot(_ n:Int,_ t:Double,anyway:Bool = false)->Spot? {
        let e = all[n];guard anyway || e.known.contains(t) else {return nil}
        var x = e.x,y = e.y,k = 1.0
        if let p = paths[n],let raw = e.trail {let a = p.at(t),b = p.at(raw.from);x += a.x-b.x;y += a.y-b.y;k = min(8,max(0.1,a.size/b.size))}
        let whole = CGRect(origin:.zero,size:media.size).applying(media.transform),W = Double(whole.width),H = Double(whole.height),s = Double(media.size.width)/Double(width)*Double(shrink)
        // Half the size of the part that is replaced completely, never less than a pixel and a half of the small picture.
        let hx = max(1.5*s,e.width*k*W/2*(1+e.grow)),hy = max(1.5*s,e.height*k*H/2*(1+e.grow)),r = -e.angle * .pi/180
        let t = CGAffineTransform(a:s,b:0,c:0,d:s,tx:s/2,ty:s/2).concatenating(media.transform)
            .concatenating(CGAffineTransform(translationX:-whole.minX-x*W,y:-whole.minY-y*H)).concatenating(CGAffineTransform(rotationAngle:r)).concatenating(CGAffineTransform(scaleX:1/hx,y:1/hy))
        let least = min(hx,hy)/s
        var o = Spot(a:t.a,b:t.b,c:t.c,d:t.d,x:t.tx,y:t.ty,round:e.round,band:max(e.soft,1.5/least),ramp:max(0.08,2/least))
        let edge = 1+o.band,back = t.inverted(),c = [(-edge,-edge),(edge,-edge),(edge,edge),(-edge,edge)].map{CGPoint(x:$0.0,y:$0.1).applying(back)}
        o.box = (c.map{$0.x}.min()!-1,c.map{$0.y}.min()!-1,c.map{$0.x}.max()!+1,c.map{$0.y}.max()!+1);return o
    }
    private func spots(_ t:Double)->[Spot] {all.indices.compactMap{spot($0,t)}}
    // A moment is clean when the place of every object is known, or the object had left the picture before it was lost.
    private func clean(_ t:Double)->Bool {
        all.indices.allSatisfy{n in
            let k = all[n].known;if k.contains(t) {return true}
            let edge = t<k.lowerBound ? k.lowerBound+0.06:k.upperBound-0.06,b = spot(n,edge,anyway:true)!.box,x = (b.x1-b.x0)*0.2,y = (b.y1-b.y0)*0.2
            return b.x0<x || b.y0<y || b.x1>Double(w)-x || b.y1>Double(h)-y
        }
    }
    private func inside(_ s:Spot)->Bool {s.box.x1>1 && s.box.y1>1 && s.box.x0<Double(w)-2 && s.box.y0<Double(h)-2}
    private func shift(_ n:Int,_ t:Double)->(Double,Double) {
        let e = all[n],whole = CGRect(origin:.zero,size:media.size).applying(media.transform),b = media.transform.inverted(),s = Double(media.size.width)/Double(width)*Double(shrink)
        var k = 1.0;if let p = paths[n],let raw = e.trail {k = p.at(t).size/p.at(raw.from).size}
        let x = (moves[n]?.0 ?? e.fromX)*k*Double(whole.width),y = (moves[n]?.1 ?? e.fromY)*k*Double(whole.height)
        return ((x*b.a+y*b.c)/s,(x*b.b+y*b.d)/s)
    }
    private(set) var moves:[Int:(Double,Double)] = [:]     // places found for patches
    // The first look: how the background moves around every object.
    func study(_ from:Double,_ to:Double,progress:(Double)->Void = {_ in}) async throws {
        times = [];keys = [];chain = Array(repeating:[],count:all.count);tint = Array(repeating:[],count:all.count)
        let gap = max(0.19,(to-from)/64);var last:Small?,before:[Spot] = [],speed = Array(repeating:Fit(),count:all.count)
        try await read(from,to){b,stamp in
            let t = stamp.seconds,s = b.small(self.shrink),now = self.all.indices.map{self.spot($0,t,anyway:true)!},hidden = self.spots(t)
            for n in self.all.indices {
                guard let last,let sum = self.chain[n].last else {self.chain[n].append(matrix_identity_double3x3);continue}
                // From this frame to the one before. The last movement is the best first guess.
                var guess = speed[n];guess.gain = 1;guess.bias = 0
                let f = Fit.find(s,last,from:guess,mine:now[n],here:hidden,there:before,top:4)
                speed[n] = f;self.chain[n].append(sum*f.h)
            }
            if self.keys.last.map({t-$0.time>=gap-0.004}) ?? true {let k = Key(self.times.count,t,s);k.clean = self.clean(t);self.keys.append(k)}
            self.times.append(t);last = s;before = hidden
            if self.times.count%8==0 {progress(min(1,(t-from)/max(0.1,to-from)))}
        }
        guard times.count>1 else {throw Failure.message(tr("Za mało klatek w tym ujęciu."))}
    }
    private func guess(_ n:Int,_ f:Int,_ k:Key)->simd_double3x3 {chain[n][k.frame].inverse*chain[n][f]}
    private struct Use {let key:Key;var fit:Fit;let away:Double;let hidden:[Spot];let drawn:Bool;let cut:Cut16?}
    @inline(__always) private func open(_ u:Use,_ i:Double,_ j:Double,_ edge:(Double,Double,Double,Double))->Double {
        let m = min(i-edge.0,j-edge.1,edge.2-i,edge.3-j)/2;guard m>0 else {return 0}
        var e = min(1,m);if !u.drawn {for s in u.hidden {e = min(e,s.open(i,j));if e==0 {return 0}}};return e
    }
    // The nearest moments that see the place, for a set of points. Says what is never seen.
    private func plan(_ n:Int,_ f:Int,drawn:Bool,points most:Int = 700)->(uses:[Key],blind:Double,count:Int) {
        guard let s = spot(n,times[f]),inside(s) else {return ([],0,0)}
        let q = s.box,step = max(1,((q.x1-q.x0)*(q.y1-q.y0)/Double(most)).squareRoot());var points:[(Double,Double)] = []
        var y = max(0,q.y0);while y<min(Double(h)-1,q.y1) {var x = max(0,q.x0);while x<min(Double(w)-1,q.x1) {if s.weight(x,y)>0.02 {points.append((x,y))};x += step};y += step}
        guard !points.isEmpty else {return ([],0,0)}
        let all = keys.filter{drawn ? $0.drawn==n:($0.drawn<0 && $0.clean)}.map{(k:$0,d:max(0.02,abs($0.time-times[f])))}.sorted{$0.d<$1.d}
        var near = [[Double]](repeating:[],count:points.count),who = [[Int]](repeating:[],count:points.count),seen = [Bool](repeating:false,count:points.count)
        let edge = (0.0,0.0,Double(w)-1,Double(h)-1)
        for (m,x) in all.enumerated() {
            let H = guess(n,f,x.k),u = Use(key:x.k,fit:Fit(),away:x.d,hidden:spots(x.k.time),drawn:drawn,cut:x.k.cuts[n]),e = drawn ? border(x.k.cuts[n]!):edge;var any = false
            for (p,z) in points.enumerated() {
                if near[p].count>=Eraser.many,near[p][Eraser.many-1]<=x.d {continue}
                any = true
                let (i,j) = Fit.to(H,z.0,z.1),o = open(u,i,j,e);guard o>0.01 else {continue}
                if o>0.5 {seen[p] = true}
                let d = x.d/o,at = near[p].firstIndex{$0>d} ?? near[p].count
                near[p].insert(d,at:at);who[p].insert(m,at:at)
                if near[p].count>Eraser.many {near[p].removeLast();who[p].removeLast()}
            }
            if !any {break}
        }
        var used:[Int:Int] = [:];for p in who {for m in p.prefix(Eraser.many-1) {used[m,default:0] += 1}}
        let few = max(1,points.count/100),best = used.filter{$0.value>=few}.sorted{$0.value>$1.value}.prefix(14).map{$0.key}.sorted()
        return (best.map{all[$0].k},Double(seen.filter{!$0}.count)/Double(points.count),points.count)
    }
    private static let many = 5         // four moments share a place, the fifth says where their part ends
    private func border(_ c:Cut16)->(Double,Double,Double,Double) {
        let k = Double(shrink);return (Double(c.x)/k,Double(c.y)/k,Double(c.x+c.w)/k-1,Double(c.y+c.h)/k-1)
    }
    // Real background seen, over the whole time, and how well the surroundings fit at some of the moments.
    func judge(_ n:Int)->(cover:Double,error:Double) {
        let real = keys.filter{$0.drawn<0},step = max(1,real.count/14);var blind = 0.0,count = 0.0,errors:[Double] = []
        for k in stride(from:0,to:real.count,by:step).map({real[$0]}) {
            let p = plan(n,k.frame,drawn:false);guard p.count>0,let s = spot(n,k.time) else {continue}
            blind += p.blind*Double(p.count);count += Double(p.count)
            let here = spots(k.time)
            for u in p.uses.filter({$0 !== k}).sorted(by:{abs($0.time-k.time)<abs($1.time-k.time)}).prefix(3) {
                errors.append(Fit.find(k.small,u.small,from:Fit(h:guess(n,k.frame,u)),mine:s,here:here,there:spots(u.time),top:1).error)
            }
        }
        errors.sort();return (count>0 ? 1-blind/count:0,errors.isEmpty ? 0:errors[errors.count*3/4])
    }
    // Patches: the most similar place near the object, then how its light differs over time.
    func patch(_ n:Int,search:Bool)->Double {
        let real = keys.filter{$0.drawn<0 && spot(n,$0.time).map(inside)==true};guard !real.isEmpty else {return 1}
        if search {
            let near = real.min{abs($0.time-(all[n].trail?.from ?? times[times.count/2]))<abs($1.time-(all[n].trail?.from ?? times[times.count/2]))}!
            let whole = CGRect(origin:.zero,size:media.size).applying(media.transform),tall = Double(whole.height/whole.width)
            let some = [near]+stride(from:0,to:real.count,by:max(1,real.count/4)).map{real[$0]};var best = Double.infinity
            for far in [1.25,1.6,2.1,2.8] {for a in 0..<16 {
                let r = Double(a)*Double.pi/8,dx = cos(r)*all[n].width*(1+all[n].grow)*(1+all[n].soft)*far,dy = sin(r)*all[n].height*(1+all[n].grow)*(1+all[n].soft)*far
                guard abs(dx)<=1,abs(dy)<=1 else {continue}
                moves[n] = (dx,dy)
                let cost = some.map{ring(n,$0.small,$0.time)?.error ?? 9}.max()!+0.01*hypot(dx,dy*tall)/max(all[n].width,all[n].height*tall)
                if cost<best {best = cost;bestMove = (dx,dy)}
            }}
            moves[n] = best<9 ? bestMove:nil
        }
        let marks = real.map{ring(n,$0.small,$0.time)?.error ?? 1}.sorted();return marks[marks.count*3/4]
    }
    private var bestMove = (0.0,0.0)
    // Brightness and colour of the ring against the ring around the clean place: a slope for every channel.
    private func ring(_ n:Int,_ s:Small,_ t:Double)->(slope:[Double],error:Double)? {
        guard let p = spot(n,t) else {return nil}
        let (dx,dy) = shift(n,t),q = p.box,others = all.indices.filter{$0 != n}.compactMap{spot($0,t)}
        // The clean place must lie in the picture and not on an object.
        let vx0 = max(0,q.x0),vx1 = min(Double(w)-1,q.x1),vy0 = max(0,q.y0),vy1 = min(Double(h)-1,q.y1)
        guard vx1>vx0,vy1>vy0,vx0+dx>=0,vy0+dy>=0,vx1+dx<=Double(w)-1,vy1+dy<=Double(h)-1 else {return nil}
        for j in 0...8 {for i in 0...8 {
            let x = vx0+(vx1-vx0)*Double(i)/8,y = vy0+(vy1-vy0)*Double(j)/8;guard p.weight(x,y)>0 else {continue}
            if p.open(x+dx,y+dy)<=0 || others.contains(where:{$0.open(x+dx,y+dy)<=0}) {return nil}
        }}
        let cx = (q.x0+q.x1)/2,cy = (q.y0+q.y1)/2,rx = (q.x1-q.x0)/2,ry = (q.y1-q.y0)/2,wide = 0.35
        var A = [[Double]](repeating:[Double](repeating:0,count:9),count:3),g = [[Double]](repeating:[0,0,0],count:3),list:[(Double,Double,Double,Double)] = []
        s.y[0].withUnsafeBufferPointer{Y in s.u.withUnsafeBufferPointer{U in s.v.withUnsafeBufferPointer{V in
            let step = max(1,Int((rx*ry*4/2500).squareRoot()))
            for y in stride(from:max(1,Int(cy-ry*1.5-3)),to:min(h-2,Int(cy+ry*1.5+3)),by:step) {for x in stride(from:max(1,Int(cx-rx*1.5-3)),to:min(w-2,Int(cx+rx*1.5+3)),by:step) {
                let u = Double(x),v = Double(y),f = p.far(u,v),i = u+dx,j = v+dy
                guard f>1+p.band,f<1+p.band+max(wide,2*p.ramp),i>1,j>1,i<Double(w)-2,j<Double(h)-2,p.open(i,j)>0.9,others.allSatisfy({$0.open(u,v)>0.9 && $0.open(i,j)>0.9}) else {continue}
                let a = (u-cx)/rx,b = (v-cy)/ry,base = [1,a,b]
                func c(_ z:UnsafeBufferPointer<Float>)->Double {Double(mix(z.baseAddress!,w/2,h/2,(u+0.5)/2-0.5,(v+0.5)/2-0.5)-mix(z.baseAddress!,w/2,h/2,(i+0.5)/2-0.5,(j+0.5)/2-0.5))}
                let mine = Double(Y[y*w+x]),d = [mine-Double(mix(Y.baseAddress!,w,h,i,j)),c(U),c(V)]
                list.append((a,b,d[0],mine))
                for k in 0..<3 {for r in 0..<3 {g[k][r] += base[r]*d[k];for o in 0..<3 {A[k][r*3+o] += base[r]*base[o]}}}
            }}
        }}}
        guard list.count>8 else {return nil}
        var slope:[Double] = []
        for k in 0..<3 {for r in 0..<3 {A[k][r*4] += 0.02*Double(list.count)*(r==0 ? 0.001:1)};guard let x = Fit.solve(&A[k],&g[k]) else {return nil};slope += x}
        let c = Double(list.count),mean = list.reduce(0){$0+$1.3}/c,spread = (list.reduce(0){$0+($1.3-mean)*($1.3-mean)}/c).squareRoot()
        let left = (list.reduce(0){let r = $1.2-slope[0]-slope[1]*$1.0-slope[2]*$1.1;return $0+r*r}/c).squareRoot()
        // Shapes that end at the edge of the patch show at once, so contrast is no excuse here.
        return (slope,left/0.05*0.5+min(0.1,spread*0.1))
    }
    // Cuts out the pieces of recorded moments that drawing will need between two frames.
    func collect(_ from:Double,_ to:Double,most bytes:Int = 1_200_000_000,progress:(Double)->Void = {_ in}) async throws {
        let frames = times.indices.filter{times[$0]>=from-0.0005 && times[$0]<=to+0.0005}
        for n in all.indices where ways[n] == .patch {try await tints(n)}
        while true {
            var boxes:[[Int:(Double,Double,Double,Double)]] = Array(repeating:[:],count:all.count),sum = 0
            for n in all.indices where ways[n] != .patch {
                for f in frames {
                    guard let s = spot(n,times[f]) else {continue}
                    for k in plan(n,f,drawn:false,points:300).uses {
                        let H = guess(n,f,k),q = s.box,c = [(q.x0,q.y0),(q.x1,q.y0),(q.x1,q.y1),(q.x0,q.y1)].map{Fit.to(H,min(Double(w),max(0,$0.0)),min(Double(h),max(0,$0.1)))}
                        let b = (c.map{$0.0}.min()!-5,c.map{$0.1}.min()!-5,c.map{$0.0}.max()!+5,c.map{$0.1}.max()!+5),o = boxes[n][k.frame] ?? b
                        boxes[n][k.frame] = (min(o.0,b.0),min(o.1,b.1),max(o.2,b.2),max(o.3,b.3))
                    }
                }
            }
            func whole(_ b:(Double,Double,Double,Double))->(Int,Int,Int,Int)? {
                let k = Double(shrink),x0 = max(0,Int(b.0*k)/2*2),y0 = max(0,Int(b.1*k)/2*2),x1 = min(width,(Int(b.2*k)/2+1)*2),y1 = min(height,(Int(b.3*k)/2+1)*2)
                return x1-x0>=8 && y1-y0>=8 ? (x0,y0,x1-x0,y1-y0):nil
            }
            for b in boxes {for x in b.values {if let c = whole(x) {sum += c.2*c.3*3}}}
            // Too much for the memory: moments further apart will do.
            if sum>bytes,keys.count>12 {keys = keys.enumerated().filter{$0.offset%2==0}.map{$0.element};continue}
            let wanted = Dictionary(uniqueKeysWithValues:keys.filter{$0.drawn<0}.map{($0.frame,$0)}),last = boxes.flatMap{$0.keys}.max()
            guard let last else {return}
            var f = 0
            try await read(times[0]-0.0005,times[last]+0.001){b,t in
                while f<self.times.count,self.times[f]<t.seconds-0.0005 {f += 1}
                if let k = wanted[f],abs(k.time-t.seconds)<0.001 {for n in self.all.indices {if let x = boxes[n][f],let c = whole(x) {k.cuts[n] = b.cut(c.0,c.1,c.2,c.3)}}}
                if f%8==0 {progress(Double(f)/Double(max(1,last)))}
            }
            return
        }
    }
    private func tints(_ n:Int) async throws {
        var list = [[Double]?](repeating:nil,count:times.count),f = 0
        try await read(times[0]-0.0005,times[times.count-1]+0.001){b,t in
            guard f<self.times.count else {return};list[f] = self.ring(n,b.small(self.shrink),self.times[f])?.slope;f += 1
        }
        // The difference may only change slowly, or the patch would flicker.
        tint[n] = times.indices.map{i in
            var s = [Double](repeating:0,count:9),all = 0.0
            for j in max(0,i-40)...min(times.count-1,i+40) {if let x = list[j] {let d = (times[j]-times[i])/0.15,k = exp(-d*d/2);all += k;for q in 0..<9 {s[q] += x[q]*k}}}
            return all>1e-6 ? s.map{$0/all}:s
        }
    }
    private func ready(_ n:Int,_ f:Int,_ s:Small,_ spot:Spot,_ hidden:[Spot],drawn:Bool)->[Use] {
        let list = plan(n,f,drawn:drawn).uses.filter{$0.cuts[n] != nil};var out = [Use?](repeating:nil,count:list.count)
        out.withUnsafeMutableBufferPointer{o in let o = o;DispatchQueue.concurrentPerform(iterations:list.count){i in
            let k = list[i],there = self.spots(k.time),fit = Fit.find(s,k.small,from:Fit(h:self.guess(n,f,k)),mine:spot,here:hidden,there:there,top:1,looks:5)
            o[i] = Use(key:k,fit:fit,away:max(0.02,abs(k.time-self.times[f])),hidden:there,drawn:drawn,cut:k.cuts[n])
        }}
        return out.compactMap{$0}.sorted{$0.away<$1.away}
    }
    // Takes the objects out of one frame. Pixels beyond the soft edges are not touched.
    func draw(_ b:CVPixelBuffer,_ t:Double) throws {
        guard let f = times.firstIndex(where:{abs($0-t)<0.0006}) else {return}
        let s = b.small(shrink),hidden = spots(t)
        for n in all.indices {
            guard let p = spot(n,t),inside(p),let r = room(p) else {continue}
            let old = b.cut(r.0,r.1,r.2,r.3)
            if ways[n] == .patch {
                // A patch may reach further than the hole.
                let (dx,dy) = shift(n,t),k = Double(shrink);var q = p;q.box = (min(p.box.x0,p.box.x0+dx),min(p.box.y0,p.box.y0+dy),max(p.box.x1,p.box.x1+dx),max(p.box.y1,p.box.y1+dy))
                guard let z = room(q),!tint[n].isEmpty else {continue}
                put(b,old,b.cut(z.0,z.1,z.2,z.3),p,(dx*k,dy*k),tint[n][f]);continue
            }
            let real = ready(n,f,s,p,hidden,drawn:false),made = ways[n] == .drawn ? ready(n,f,s,p,hidden,drawn:true):[]
            paint(b,old,p,real,made,rest(s,p,hidden,real+made),nil)
        }
    }
    private func room(_ p:Spot)->(Int,Int,Int,Int)? {
        let k = Double(shrink),x0 = max(0,Int((p.box.x0-1)*k)/2*2),y0 = max(0,Int((p.box.y0-1)*k)/2*2),x1 = min(width,(Int((p.box.x1+2)*k)/2+1)*2),y1 = min(height,(Int((p.box.y1+2)*k)/2+1)*2)
        return x1-x0>=4 && y1-y0>=4 ? (x0,y0,x1-x0,y1-y0):nil
    }
    // What nobody saw is filled softly from around, on the small picture.
    private struct Rest {let x:Int,y:Int,w:Int,h:Int;var c:[[Float]]}
    private func rest(_ s:Small,_ p:Spot,_ hidden:[Spot],_ uses:[Use])->Rest? {
        let ex = (p.box.x1-p.box.x0)*0.25+4,ey = (p.box.y1-p.box.y0)*0.25+4
        let x0 = max(0,Int(p.box.x0-ex)),y0 = max(0,Int(p.box.y0-ey)),x1 = min(w-1,Int(p.box.x1+ex)),y1 = min(h-1,Int(p.box.y1+ey)),W = x1-x0+1,H = y1-y0+1
        var known = [Float](repeating:0,count:W*H),c = [[Float]](repeating:known,count:3),blind = false
        let edge = (0.0,0.0,Double(w)-1,Double(h)-1)
        for j in 0..<H {for i in 0..<W {
            let u = Double(x0+i),v = Double(y0+j);var o = 1.0,from = (u,v),use:Use?
            for q in hidden {o = min(o,q.open(u,v))}
            if o<0.5 {
                for x in uses {let z = Fit.to(x.fit.h,u,v),e = open(x,z.0,z.1,x.drawn ? border(x.cut!):edge);if e>0.5 {o = e;from = z;use = x;break}}
                if use==nil {if p.weight(u,v)>0 {blind = true};continue}
                if use!.drawn {continue}
            }
            let src = use?.key.small ?? s,at = j*W+i,fit = use?.fit ?? Fit()
            known[at] = 1
            c[0][at] = src.y[0].withUnsafeBufferPointer{Float(fit.gain)*mix($0.baseAddress!,w,h,from.0,from.1)+Float(fit.bias)}
            c[1][at] = src.u.withUnsafeBufferPointer{mix($0.baseAddress!,w/2,h/2,(from.0+0.5)/2-0.5,(from.1+0.5)/2-0.5)+Float(fit.u)}
            c[2][at] = src.v.withUnsafeBufferPointer{mix($0.baseAddress!,w/2,h/2,(from.0+0.5)/2-0.5,(from.1+0.5)/2-0.5)+Float(fit.v)}
        }}
        guard blind else {return nil}
        for k in 0..<3 {c[k] = Eraser.spread(c[k],known,W,H)};return Rest(x:x0,y:y0,w:W,h:H,c:c)
    }
    // Averages of known points in ever larger squares, then back down into the holes.
    static func spread(_ v:[Float],_ known:[Float],_ w:Int,_ h:Int)->[Float] {
        guard known.contains(where:{$0<1}),max(w,h)>1 else {return v}
        let n = (w+1)/2,m = (h+1)/2;var a = [Float](repeating:0,count:n*m),k = a
        for j in 0..<h {for i in 0..<w {let q = known[j*w+i];a[j/2*n+i/2] += v[j*w+i]*q;k[j/2*n+i/2] += q}}
        for i in a.indices where k[i]>0 {a[i] /= k[i];k[i] = min(1,k[i])}
        let up = spread(a,k,n,m);var o = v
        up.withUnsafeBufferPointer{q in for j in 0..<h {for i in 0..<w where known[j*w+i]<1 {
            let x = min(Double(n-1),max(0,(Double(i)+0.5)/2-0.5)),y = min(Double(m-1),max(0,(Double(j)+0.5)/2-0.5)),X = Int(x),Y = Int(y),X1 = min(n-1,X+1),Y1 = min(m-1,Y+1),fx = Float(x-Double(X)),fy = Float(y-Double(Y))
            let s = (q[Y*n+X]*(1-fx)+q[Y*n+X1]*fx)*(1-fy)+(q[Y1*n+X]*(1-fx)+q[Y1*n+X1]*fx)*fy,t = known[j*w+i];o[j*w+i] = v[j*w+i]*t+s*(1-t)
        }}}
        return o
    }
    // Sharp reading between pixels. step: 1 for brightness, 2 for colour pairs.
    @inline(__always) private static func sharp(_ p:UnsafePointer<UInt16>,_ w:Int,_ h:Int,_ step:Int,_ off:Int,_ x:Double,_ y:Double)->Double {
        let i = Int(x.rounded(.down)),j = Int(y.rounded(.down)),a = x-Double(i),b = y-Double(j)
        @inline(__always) func k(_ t:Double)->(Double,Double,Double,Double) {let q = t*t,c = q*t;return (-0.5*c+q-0.5*t,1.5*c-2.5*q+1,-1.5*c+2*q+0.5*t,0.5*c-0.5*q)}
        let u = k(a),v = k(b)
        @inline(__always) func row(_ r:Int)->Double {
            let q = p+min(h-1,max(0,r))*w*step+off
            @inline(__always) func at(_ c:Int)->Double {Double(q[min(w-1,max(0,c))*step])}
            return at(i-1)*u.0+at(i)*u.1+at(i+1)*u.2+at(i+2)*u.3
        }
        return row(j-1)*v.0+row(j)*v.1+row(j+1)*v.2+row(j+2)*v.3
    }
    private func write(_ b:CVPixelBuffer,_ x0:Int,_ y0:Int,_ w:Int,_ h:Int,_ f:@escaping (Int,Int,Int)->(Double,Double,Double)?) {
        // The function takes a plane and a pixel of the whole picture, gives a weight and one or two values, 0...65535.
        CVPixelBufferLockBaseAddress(b,[]);defer {CVPixelBufferUnlockBaseAddress(b,[])}
        let ten = deep
        for p in 0..<2 {
            let base = CVPixelBufferGetBaseAddressOfPlane(b,p)!,row = CVPixelBufferGetBytesPerRowOfPlane(b,p),k = p+1
            DispatchQueue.concurrentPerform(iterations:h/k){j in
                let y = y0/k+j,line = base+y*row
                for i in 0..<w/k {
                    let x = x0/k+i;guard let v = f(p,x,y),v.0>0 else {continue}
                    @inline(__always) func set(_ at:Int,_ new:Double) {
                        if ten {let q = line.assumingMemoryBound(to:UInt16.self)+at,o = Double(q[0]>>6);q[0] = UInt16(min(1023,max(0,(o+(new/64-o)*v.0).rounded())))<<6}
                        else {let q = line.assumingMemoryBound(to:UInt8.self)+at,o = Double(q[0]);q[0] = UInt8(min(255,max(0,(o+(new/256-o)*v.0).rounded())))}
                    }
                    if p==0 {set(x,v.1)} else {set(2*x,v.1);set(2*x+1,v.2)}
                }
            }
        }
    }
    @inline(__always) private func place(_ p:Int,_ x:Int,_ y:Int)->(Double,Double) {
        // Pixels of either plane in pixels of the small picture.
        let k = Double(p+1)/Double(shrink);return ((Double(x)+0.5)*k-0.5,(Double(y)+0.5)*k-0.5)
    }
    private func put(_ b:CVPixelBuffer,_ old:Cut16,_ src:Cut16,_ p:Spot,_ move:(Double,Double),_ s:[Double]) {
        let cx = (p.box.x0+p.box.x1)/2,cy = (p.box.y0+p.box.y1)/2,rx = (p.box.x1-p.box.x0)/2,ry = (p.box.y1-p.box.y0)/2
        src.luma.withUnsafeBufferPointer{Y in src.chroma.withUnsafeBufferPointer{C in let Y = Y,C = C
            write(b,old.x,old.y,old.w,old.h){l,x,y in
                let (u,v) = self.place(l,x,y),m = p.weight(u,v);guard m>0 else {return nil}
                let a = (u-cx)/rx,c = (v-cy)/ry
                @inline(__always) func add(_ k:Int)->Double {(s[k*3]+s[k*3+1]*a+s[k*3+2]*c)*65535}
                if l==0 {return (m,Eraser.sharp(Y.baseAddress!,src.w,src.h,1,0,Double(x-src.x)+move.0,Double(y-src.y)+move.1)+add(0),0)}
                let i = Double(x-src.x/2)+move.0/2,j = Double(y-src.y/2)+move.1/2
                return (m,Eraser.sharp(C.baseAddress!,src.w/2,src.h/2,2,0,i,j)+add(1),Eraser.sharp(C.baseAddress!,src.w/2,src.h/2,2,1,i,j)+add(2))
            }
        }}
    }
    // blind collects the part that only an invention can fill, when a picture for the model is being prepared.
    private func paint(_ b:CVPixelBuffer,_ old:Cut16,_ p:Spot,_ real:[Use],_ made:[Use],_ soft:Rest?,_ blind:UnsafeMutableBufferPointer<Float>?) {
        let k = Double(shrink),edge = (0.0,0.0,Double(w)-1,Double(h)-1),small = (w,h)
        let hold = (real+made).map{($0.cut!.luma,$0.cut!.chroma)};_ = hold
        // Where the piece is, for reading outside of the main thread without checks.
        struct Piece {let y:UnsafePointer<UInt16>,c:UnsafePointer<UInt16>,x0:Int,y0:Int,w:Int,h:Int}
        func pin(_ list:ArraySlice<Use>,_ got:[Piece],_ then:([Piece])->Void) {
            guard let f = list.first else {then(got);return}
            f.cut!.luma.withUnsafeBufferPointer{a in f.cut!.chroma.withUnsafeBufferPointer{c in pin(list.dropFirst(),got+[Piece(y:a.baseAddress!,c:c.baseAddress!,x0:f.cut!.x,y0:f.cut!.y,w:f.cut!.w,h:f.cut!.h)],then)}}
        }
        pin((real+made)[...],[]){pieces in
            @inline(__always) func gather(_ uses:[Use],_ first:Int,_ l:Int,_ u:Double,_ v:Double)->(Double,Double,Double) {
                // Nearest moments first. A moment that only begins to see the place counts as very distant, so nothing jumps.
                var d = (Double.infinity,Double.infinity,Double.infinity,Double.infinity,Double.infinity),who = (0,0,0,0,0),at = (SIMD2(0.0,0.0),SIMD2(0.0,0.0),SIMD2(0.0,0.0),SIMD2(0.0,0.0),SIMD2(0.0,0.0)),seen = 0.0
                for (n,x) in uses.enumerated() {
                    if x.away>=d.4 {break}
                    let z = Fit.to(x.fit.h,u,v),c = pieces[first+n]
                    let e = self.open(x,z.0,z.1,x.drawn ? self.border(x.cut!):edge);guard e>0.01 else {continue}
                    // Never beyond the piece that was kept.
                    let fx = (z.0+0.5)*k-0.5,fy = (z.1+0.5)*k-0.5;guard fx>=Double(c.x0),fy>=Double(c.y0),fx<=Double(c.x0+c.w-1),fy<=Double(c.y0+c.h-1) else {continue}
                    let q = x.away/e,o = SIMD2(z.0,z.1);seen = max(seen,e)
                    if q<d.0 {d = (q,d.0,d.1,d.2,d.3);who = (n,who.0,who.1,who.2,who.3);at = (o,at.0,at.1,at.2,at.3)}
                    else if q<d.1 {d = (d.0,q,d.1,d.2,d.3);who = (who.0,n,who.1,who.2,who.3);at = (at.0,o,at.1,at.2,at.3)}
                    else if q<d.2 {d = (d.0,d.1,q,d.2,d.3);who = (who.0,who.1,n,who.2,who.3);at = (at.0,at.1,o,at.2,at.3)}
                    else if q<d.3 {d = (d.0,d.1,d.2,q,d.3);who = (who.0,who.1,who.2,n,who.3);at = (at.0,at.1,at.2,o,at.3)}
                    else if q<d.4 {d.4 = q}
                }
                guard seen>0 else {return (0,0,0)}
                let end = d.4.isFinite ? 1/(d.4*d.4):0
                var a = (0.0,0.0,0.0,0.0),b = a,g = a
                @inline(__always) func one(_ q:Double,_ n:Int,_ z:SIMD2<Double>)->(Double,Double,Double) {
                    guard q.isFinite else {return (0,0,0)}
                    let c = pieces[first+n],f = uses[n].fit,x = (z.x+0.5)*k,y = (z.y+0.5)*k,m = 1/(q*q)-end+1e-9
                    if l==0 {return (m,Eraser.sharp(c.y,c.w,c.h,1,0,x-0.5-Double(c.x0),y-0.5-Double(c.y0))*f.gain+f.bias*65535,0)}
                    let i = x/2-0.5-Double(c.x0/2),j = y/2-0.5-Double(c.y0/2)
                    return (m,Eraser.sharp(c.c,c.w/2,c.h/2,2,0,i,j)+f.u*65535,Eraser.sharp(c.c,c.w/2,c.h/2,2,1,i,j)+f.v*65535)
                }
                (g.0,a.0,b.0) = one(d.0,who.0,at.0);(g.1,a.1,b.1) = one(d.1,who.1,at.1);(g.2,a.2,b.2) = one(d.2,who.2,at.2);(g.3,a.3,b.3) = one(d.3,who.3,at.3)
                // With three or more, those far from the middle value hardly count.
                if g.2>0 {
                    let lo = min(a.0,a.1),hi = max(a.0,a.1),mid = max(lo,min(hi,a.2))
                    @inline(__always) func trust(_ x:Double)->Double {let r = (x-mid)/1600;return 1/((1+r*r)*(1+r*r))}
                    g = (g.0*trust(a.0),g.1*trust(a.1),g.2*trust(a.2),g.3*trust(a.3))
                }
                let sum = g.0+g.1+g.2+g.3
                return (seen,(a.0*g.0+a.1*g.1+a.2*g.2+a.3*g.3)/sum,(b.0*g.0+b.1*g.1+b.2*g.2+b.3*g.3)/sum)
            }
            write(b,old.x,old.y,old.w,old.h){l,x,y in
                let (u,v) = self.place(l,x,y),m = p.weight(u,v);guard m>0 else {return nil}
                let r = gather(real,0,l,u,v);if r.0>=0.999 {return (m,r.1,r.2)}
                let d = made.isEmpty ? (0,0,0):gather(made,real.count,l,u,v)
                if l==0,let blind {blind[(y-old.y)*old.w+x-old.x] = Float(1-max(r.0,d.0))}
                var low = (0.0,0.0)
                if let s = soft {
                    let i = u-Double(s.x),j = v-Double(s.y)
                    func at(_ n:Int)->Double {s.c[n].withUnsafeBufferPointer{Double(mix($0.baseAddress!,s.w,s.h,i,j))*65535}}
                    low = l==0 ? (at(0),0):(at(1),at(2))
                } else if d.0<=0,r.0>0 {return (m,r.1,r.2)}
                else if d.0<=0 {return nil}
                let q = soft==nil ? 1:d.0,A = d.1*q+low.0*(1-q),B = d.2*q+low.1*(1-q)
                return (m,r.1*r.0+A*(1-r.0),r.2*r.0+B*(1-r.0))
            }
        };_ = small
    }
    // Invents what was never seen, in as few pictures as possible. Everything else in them stays real.
    func invent(_ painter:Painter,_ from:Double,_ to:Double,progress:(Double)->Void = {_ in}) async throws {
        let frames = times.indices.filter{times[$0]>=from-0.0005 && times[$0]<=to+0.0005}
        for n in all.indices where ways[n] == .drawn {
            for round in 0..<6 {
                try Task.checkCancellation()
                let step = max(1,frames.count/90),mid = Double(frames.count)/2
                // The largest hole. Of equal ones the middle, so that the picture travels least.
                let holes = stride(from:0,to:frames.count,by:step).map{i->(Int,Double)in
                    let f = frames[i],a = plan(n,f,drawn:false,points:200);guard a.count>0,a.blind>0.02 else {return (f,0)}
                    return (f,(round==0 ? a.blind:min(a.blind,plan(n,f,drawn:true,points:200).blind))-0.1*abs(Double(i)-mid)/mid)
                }
                guard let worst = holes.max(by:{$0.1<$1.1}),worst.1>0.03,!keys.contains(where:{$0.drawn==n && $0.frame==worst.0}) else {break}
                let f = worst.0,t = times[f]
                var done = false,key:Key?,task:(Cut16,Cut16,[Float])?
                try await read(t-0.0005,t+0.05){b,stamp in
                    guard !done,abs(stamp.seconds-t)<0.0006,let p = self.spot(n,t) else {return};done = true
                    let s = b.small(self.shrink),hidden = self.spots(t),real = self.ready(n,f,s,p,hidden,drawn:false),made = self.ready(n,f,s,p,hidden,drawn:true)
                    // The model sees a square with plenty of surroundings.
                    let k = Double(self.shrink),q = p.box,side = min(Double(min(self.width,self.height)),max(64,(q.x1-q.x0)*k*Eraser.around,(q.y1-q.y0)*k*Eraser.around))
                    let size = Int(side/2)*2,x = max(0,min(self.width-size,Int((q.x0+q.x1)/2*k-side/2)/2*2)),y = max(0,min(self.height-size,Int((q.y0+q.y1)/2*k-side/2)/2*2))
                    guard let r = self.room(p) else {return}
                    let old = b.cut(r.0,r.1,r.2,r.3);var blind = [Float](repeating:0,count:r.2*r.3)
                    blind.withUnsafeMutableBufferPointer{self.paint(b,old,p,real,made,self.rest(s,p,hidden,real+made),$0)}
                    task = (b.cut(x,y,size,size),old,blind);key = Key(f,t,s)
                }
                guard let key,let (view,old,blind) = task else {break}
                let filled = try await Eraser.ask(painter,view,old,blind)
                // Only the piece around the hole is kept. Pixels that were real stay as they were.
                key.cuts[n] = filled;key.drawn = n;keys.append(key);progress(Double(round+1)/6)
            }
        }
    }
    private static func fuse(_ o:UnsafePointer<Float>,_ n:Int,_ k:Double,_ view:Cut16,_ old:Cut16,_ blind:[Float],_ new:Cut16) {
        func at(_ x:Double,_ y:Double)->(Double,Double,Double) {
            let i:Double = (x+0.5)/k-0.5,j:Double = (y+0.5)/k-0.5
            let r = Double(mix(o,n,n,i,j)),g = Double(mix(o+n*n,n,n,i,j)),b = Double(mix(o+2*n*n,n,n,i,j))
            let Y:Double = 0.2126*r+0.7152*g+0.0722*b;return (Y,(b-Y)/1.8556,(r-Y)/1.5748)
        }
        for y in 0..<view.h {for x in 0..<view.w {
            let i = x+view.x-old.x,j = y+view.y-old.y;guard i>=0,j>=0,i<old.w,j<old.h else {continue}
            let b = Double(blind[j*old.w+i]);guard b>0 else {continue}
            func set(_ was:UInt16,_ v:Double)->UInt16 {UInt16(min(65535,max(0,Double(was)*(1-b)+v*65535*b)))}
            let p = y*view.w+x,Y:Double = at(Double(x),Double(y)).0*219/256+0.0625;new.luma[p] = set(view.luma[p],Y)
            guard x%2==0,y%2==0 else {continue}
            let c = at(Double(x)+0.5,Double(y)+0.5),q = y/2*view.w+x
            new.chroma[q] = set(view.chroma[q],c.1*224/256+0.5);new.chroma[q+1] = set(view.chroma[q+1],c.2*224/256+0.5)
        }}
    }
    // How much of the picture the model sees, in sizes of the hole. With 2.2 colours drifted almost three times as much.
    static let around = 3.0
    // Code values of the recording go through the model as they are, so logarithmic pictures come back logarithmic.
    static func ask(_ m:Painter,_ view:Cut16,_ old:Cut16,_ blind:[Float]) async throws->Cut16 {
        let n = m.side,k = Double(view.w)/Double(n);var rgb = [Float](repeating:0,count:3*n*n),hole = [Float](repeating:0,count:n*n)
        let few = max(1,Int(k.rounded()))
        for j in 0..<n {for i in 0..<n {
            var y = 0.0,u = 0.0,v = 0.0,b:Float = 0
            for q in 0..<few {for p in 0..<few {
                let x = (Double(i)+(Double(p)+0.5)/Double(few))*k-0.5,z = (Double(j)+(Double(q)+0.5)/Double(few))*k-0.5
                y += view.luma.withUnsafeBufferPointer{sharp($0.baseAddress!,view.w,view.h,1,0,x,z)}
                view.chroma.withUnsafeBufferPointer{u += sharp($0.baseAddress!,view.w/2,view.h/2,2,0,x/2-0.25,z/2-0.25);v += sharp($0.baseAddress!,view.w/2,view.h/2,2,1,x/2-0.25,z/2-0.25)}
                let ox = Int(x.rounded())+view.x-old.x,oy = Int(z.rounded())+view.y-old.y;if ox>=0,oy>=0,ox<old.w,oy<old.h {b = max(b,blind[oy*old.w+ox])}
            }}
            let c = Double(few*few)*65535,Y = (y/c-16.0/256)*256/219,U = (u/c-0.5)*256/224,V = (v/c-0.5)*256/224
            rgb[j*n+i] = Float(min(1,max(0,Y+1.5748*V)));rgb[n*n+j*n+i] = Float(min(1,max(0,Y-0.1873*U-0.4681*V)));rgb[2*n*n+j*n+i] = Float(min(1,max(0,Y+1.8556*U)));hole[j*n+i] = b>0.02 ? 1:0
        }}
        let out = try await m.paint(rgb,hole);guard out.count==3*n*n,out.allSatisfy({$0.isFinite}) else {throw Failure.message(tr("Model AI zwrócił zły obraz."))}
        let new = Cut16(x:view.x,y:view.y,w:view.w,h:view.h);new.luma = view.luma;new.chroma = view.chroma
        out.withUnsafeBufferPointer{o in fuse(o.baseAddress!,n,k,view,old,blind,new)}
        return new
    }
}
enum EraseMaker {
    static let spare = 1.5,longest = 120.0
    static func bytes(_ from:Double,_ to:Double,_ m:Media)->Int64 {Int64((to-from)*rate(m.size,m.fps)/8*1.1)}
    private static func rate(_ s:CGSize,_ fps:Double)->Double {min(400_000_000,Double(s.width*s.height)*0.25*max(24,fps))}
    struct Trial {var erase:Erase;var verdict:Verdict;var lost:Double?;var file:URL;var from:Double;var to:Double}
    // Two seconds around a moment in a small picture. Looks at the whole clip, so the numbers hold for all of it. choose: Zmora picks the way.
    static func trial(_ path:String,_ from:Double,_ to:Double,_ all:[Erase],_ n:Int,at t:Double,choose:Bool,painter:Painter? = nil,into folder:URL,progress:@escaping (Double)->Void = {_ in}) async throws->Trial {
        let m = try await Media.read(URL(fileURLWithPath:path));var e = all[n]
        let a = max(m.range.start.seconds,from-spare),b = min(m.range.end.seconds,to+spare);guard b-a<=longest+2*spare else {throw Failure.message(tr("Usuwanie działa w ujęciach do 2 minut nagrania. Podziel ujęcie."))}
        let x = try Eraser(m,all,longest:960)
        try await x.study(a,b){progress($0*0.6)}
        let past = x.judge(n);var v = Verdict(way:e.way,cover:past.cover,error:past.error)
        if choose {
            v.way = .past
            if !v.good {
                let p = x.patch(n,search:true)
                if p<Verdict.fits,let q = x.moves[n] {v = Verdict(way:.patch,error:p);e.fromX = q.0;e.fromY = q.1}
                else if painter != nil {v.way = .drawn}
            }
        } else if e.way == .patch {
            let own = e.fromX != 0 || e.fromY != 0,p = x.patch(n,search:!own)
            if !own {guard let q = x.moves[n] else {throw Failure.message(tr("Obok nie ma czystego miejsca na łatkę."))};e.fromX = q.0;e.fromY = q.1}
            v = Verdict(way:.patch,error:p)
        }
        e.way = v.way;x.ways[n] = v.way
        if x.ways.contains(.drawn),painter==nil {throw Failure.message(tr("Dorysowanie wymaga pobranego modelu AI."))}
        let low = max(a,min(t-1,b-2)),high = min(b,low+2)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let file = folder.appendingPathComponent("proba-"+UUID().uuidString+".mov")
        do {
            try await x.collect(low,high){progress(0.6+0.1*$0)}
            if let painter {try await x.invent(painter,low,high)}
            try await write(x,m,low,high,to:file,rest:{}){progress(0.7+0.3*$0)}
        } catch {try? FileManager.default.removeItem(at:file);throw error}
        progress(1);return Trial(erase:e,verdict:v,lost:e.trail == nil ? nil:(e.known.upperBound<to-0.1 ? e.known.upperBound:nil),file:file,from:low,to:high)
    }
    // rest lets playback go first.
    static func make(_ need:EraseStore.Need,in store:EraseStore,painter:Painter? = nil,free:(URL)->Int64? = ProxyStore.free,rest:@escaping () async->Void = {},progress:@escaping (Double)->Void = {_ in}) async throws->URL {
        if let f = store.find(need) {return f.url}
        let m = try await Media.read(URL(fileURLWithPath:need.path))
        guard need.to-need.from<=longest else {throw Failure.message(tr("Usuwanie działa w ujęciach do 2 minut nagrania. Podziel ujęcie."))}
        if need.all.contains(where:{$0.way == .drawn}),painter==nil {throw Failure.message(tr("Dorysowanie wymaga pobranego modelu AI."))}
        let wide = EraseStore.Need(path:need.path,from:min(need.from,max(m.range.start.seconds,need.from-spare)),to:max(need.to,min(m.range.end.seconds,need.to+spare)),all:need.all)
        guard let target = store.url(wide) else {throw Failure.message(tr("Brakuje pliku źródłowego."))}
        if let space = free(store.folder),space<bytes(wide.from,wide.to,m)+1_000_000_000 {
            throw Failure.message(tr("Za mało miejsca na usunięcie obiektu. Potrzeba około ")+ByteCountFormatter.string(fromByteCount:bytes(wide.from,wide.to,m),countStyle:.file)+tr(" i 1 GB zapasu."))
        }
        let files = FileManager.default;try files.createDirectory(at:store.folder,withIntermediateDirectories:true)
        let partial = store.folder.appendingPathComponent("niepelne-"+UUID().uuidString+".mov");defer {try? files.removeItem(at:partial)}
        let x = try Eraser(m,need.all)
        try await x.study(wide.from,wide.to){progress($0*0.35)};await rest()
        for (n,e) in need.all.enumerated() where e.way == .patch && e.fromX==0 && e.fromY==0 {_ = x.patch(n,search:true)}
        try await x.collect(wide.from,wide.to){progress(0.35+0.15*$0)}
        if let painter {try await x.invent(painter,wide.from,wide.to)}
        try await write(x,m,wide.from,wide.to,to:partial,space:{free(store.folder)},rest:rest){progress(0.5+0.49*$0)}
        guard store.url(wide)==target else {throw Failure.message(tr("Film zmienił się podczas przeliczania."))}
        let check = try await Media.read(partial)
        guard check.size==m.size,check.hdr==m.hdr,check.range.end.seconds>=wide.to-0.1 else {throw Failure.message(tr("Film bez obiektu zapisał się niepełny. Spróbuj ponownie."))}
        try Task.checkCancellation()
        if !files.fileExists(atPath:target.path) {try files.moveItem(at:partial,to:target)};progress(1);return target
    }
    private static func write(_ x:Eraser,_ m:Media,_ from:Double,_ to:Double,to file:URL,space:()->Int64? = {nil},rest:() async->Void,progress:(Double)->Void) async throws {
        let track = m.video!,writer = try AVAssetWriter(outputURL:file,fileType:.mov)
        var settings:[String:Any] = [AVVideoCodecKey:AVVideoCodecType.hevc,AVVideoWidthKey:x.width,AVVideoHeightKey:x.height,
            AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:Int(rate(CGSize(width:x.width,height:x.height),m.fps)),AVVideoMaxKeyFrameIntervalKey:15,AVVideoAllowFrameReorderingKey:false,
                AVVideoProfileLevelKey:(x.deep ? kVTProfileLevel_HEVC_Main10_AutoLevel:kVTProfileLevel_HEVC_Main_AutoLevel) as String]]
        let marks = (try await track.load(.formatDescriptions).first).flatMap{CMFormatDescriptionGetExtensions($0) as? [String:Any]} ?? [:]
        if let p = marks[kCMFormatDescriptionExtension_ColorPrimaries as String],let t = marks[kCMFormatDescriptionExtension_TransferFunction as String],let y = marks[kCMFormatDescriptionExtension_YCbCrMatrix as String] {
            settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey:p,AVVideoTransferFunctionKey:t,AVVideoYCbCrMatrixKey:y]
        }
        let input = AVAssetWriterInput(mediaType:.video,outputSettings:settings)
        input.mediaTimeScale = try await track.load(.naturalTimeScale);input.transform = m.transform
        // A recording that does not say what its numbers mean must stay silent, or its profile would be read wrongly.
        let plain = settings[AVVideoColorPropertiesKey]==nil
        let feed = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:x.look);writer.add(input)
        guard writer.startWriting() else {throw writer.error ?? Failure.message(tr("Nie można zapisać filmu bez obiektu."))}
        writer.startSession(atSourceTime:.zero)
        do {
            var n = 0
            try await x.read(from,to){b,t in
                await rest();try autoreleasepool{try x.draw(b,t.seconds)}
                while !input.isReadyForMoreMediaData {
                    if writer.status == .failed {throw writer.error ?? Failure.message(tr("Nie można zapisać filmu bez obiektu."))}
                    try Task.checkCancellation();try? await Task.sleep(nanoseconds:2_000_000)
                }
                if plain {CVBufferRemoveAllAttachments(b)}
                guard feed.append(b,withPresentationTime:t) else {throw writer.error ?? Failure.message(tr("Nie można zapisać filmu bez obiektu."))}
                n += 1;if n%5==0 {progress(min(1,(t.seconds-from)/max(0.1,to-from)))}
                if n%200==0,let s = space(),s<500_000_000 {throw Failure.message(tr("Kończy się miejsce na dysku. Przerwano usuwanie obiektu."))}
            }
        } catch {writer.cancelWriting();throw error}
        input.markAsFinished();writer.endSession(atSourceTime:time(to));await writer.finishWriting()
        guard writer.status == .completed else {throw writer.error ?? Failure.message(tr("Nie można zapisać filmu bez obiektu."))}
    }
}
extension Project {
    // Pieces of recordings to be made without their objects.
    func eraseNeeds(_ media:MediaCache = .shared) async->[EraseStore.Need] {
        var all:[EraseStore.Need] = []
        for c in clips+layers.filter({$0.kind == .video}).map({$0.clip}) where !c.erased.isEmpty {
            if let m = try? await media.get(c.path),let n = eraseNeed(c,m),!all.contains(n) {all.append(n)}
        }
        return all
    }
    func eraseNeed(_ c:Clip,_ m:Media)->EraseStore.Need? {
        guard !c.erased.isEmpty,m.video != nil else {return nil}
        let (a,b) = beyond(c)
        return EraseStore.Need(path:c.path,from:max(m.range.start.seconds,c.start-a),to:min(m.range.end.seconds,c.end+b),all:c.erased)
    }
}
