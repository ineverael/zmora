import Foundation
import AVFoundation
import Vision
import CoreImage
import simd

// How the picture moved from frame to frame, added up. Shifts are parts of the picture's width, measured from its middle, y grows downwards.
struct Shake:Codable {
    var from:Double
    var to:Double
    var tall:Double         // height of the recorded picture against its width
    var times:[Double]
    var x:[Double]
    var y:[Double]
    var turn:[Double]       // radians
    var size:[Double]       // natural logarithm
    var valid:Bool {
        times.count>1 && [x.count,y.count,turn.count,size.count].allSatisfy{$0==times.count} && (0.05...20).contains(tall) && zip(times,times.dropFirst()).allSatisfy{$0<$1}
            && (x+y+turn+size).allSatisfy{$0.isFinite}
    }
    struct Step {var x = 0.0,y = 0.0,turn = 0.0,size = 0.0}
    // The shift, turn and change of size nearest to a general movement of the picture.
    static func step(_ h:simd_float3x3,_ w:Double,_ t:Double)->Step? {
        // Vision measures from the bottom left corner and says how the later picture has to move to cover the earlier one.
        let back = simd_double3x3(simd_double3(h.columns.0),simd_double3(h.columns.1),simd_double3(h.columns.2)).inverse
        var a = [SIMD2<Double>](),b = [SIMD2<Double>]()
        for i in 0..<5 {for j in 0..<5 {
            let p = SIMD2(w*(0.1+0.2*Double(i)),t*(0.1+0.2*Double(j))),q = back*simd_double3(p.x,p.y,1)
            guard abs(q.z)>1e-6 else {return nil}
            a.append(SIMD2(p.x-w/2,t/2-p.y));b.append(SIMD2(q.x/q.z-w/2,t/2-q.y/q.z))
        }}
        let n = Double(a.count),ma = a.reduce(SIMD2(0,0),+)/n,mb = b.reduce(SIMD2(0,0),+)/n
        var c = 0.0,s = 0.0,v = 0.0
        for (p,q) in zip(a,b) {let p = p-ma,q = q-mb;c += p.x*q.x+p.y*q.y;s += p.x*q.y-p.y*q.x;v += p.x*p.x+p.y*p.y}
        let k = (c*c+s*s).squareRoot()/v,r = atan2(s,c)
        // The middle of the grid is the middle of the picture, so its shift is the shift of the picture.
        let d = Step(x:mb.x/w,y:mb.y/w,turn:r,size:log(max(1e-6,k)))
        guard d.x.isFinite,d.y.isFinite,abs(d.x)<0.2,abs(d.y)<0.2,abs(r)<0.15,abs(d.size)<0.1 else {return nil}
        return d
    }
    // Vision follows movements of up to 12 pixels. After a larger one the picture is moved by what was found and looked at again.
    static func between(_ a:CVPixelBuffer,_ b:CVPixelBuffer)->Step? {
        let w = Double(CVPixelBufferGetWidth(b)),h = Double(CVPixelBufferGetHeight(b)),frame = CGRect(x:0,y:0,width:w,height:h),raw:[CIImageOption:Any] = [.colorSpace:NSNull()]
        let handler = VNImageRequestHandler(cvPixelBuffer:a,options:[:]),image = CIImage(cvPixelBuffer:b,options:raw)
        var moved = SIMD2<Double>(0,0),best:Step?
        for _ in 0..<8 {
            let r = moved == SIMD2(0,0) ? VNHomographicImageRegistrationRequest(targetedCVPixelBuffer:b):
                VNHomographicImageRegistrationRequest(targetedCIImage:image.clampedToExtent().transformed(by:CGAffineTransform(translationX:moved.x,y:moved.y)).cropped(to:frame))
            guard (try? handler.perform([r])) != nil,let o = r.results?.first else {return best}
            var shift = matrix_identity_float3x3;shift.columns.2 = SIMD3(Float(moved.x),Float(moved.y),1)
            guard let rest = step(o.warpTransform,w,h),let all = step(o.warpTransform*shift,w,h) else {return best}
            best = all
            if max(abs(rest.x),abs(rest.y))*w<8 {return all}
            // Whole pixels, so moving blurs nothing.
            moved = SIMD2((-all.x*w).rounded(),(all.y*w).rounded())
        }
        return best
    }
    static func measure(_ m:Media,from:Double,to:Double,progress:@escaping (Double)->Void) async throws->Shake {
        guard let track = m.video else {throw Failure.message(tr("Brak obrazu."))}
        let k = min(1,640/max(m.size.width,m.size.height)),w = max(64,Int(m.size.width*k/2)*2),h = max(64,Int(m.size.height*k/2)*2)
        let reader = try AVAssetReader(asset:m.asset)
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferWidthKey as String:w,kCVPixelBufferHeightKey as String:h])
        output.alwaysCopiesSampleData = false
        reader.timeRange = CMTimeRange(start:time(max(m.range.start.seconds,from-0.1)),end:time(min(m.range.end.seconds,to+0.1)));reader.add(output)
        guard reader.startReading() else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu."))}
        // Hands shake slower than 12 times a second, so 24 to 33 pictures a second are enough.
        let gap = 0.03
        var s = Shake(from:from,to:to,tall:Double(m.size.height/m.size.width),times:[],x:[],y:[],turn:[],size:[]),last:CVPixelBuffer?,sum = Step(),count = 0
        while let b = output.copyNextSampleBuffer() {
            if Task.isCancelled {reader.cancelReading();throw CancellationError()}
            guard let image = CMSampleBufferGetImageBuffer(b) else {continue}
            let t = CMSampleBufferGetPresentationTimeStamp(b).seconds
            if let before = s.times.last,t-before<gap {continue}
            if let last {
                let d = autoreleasepool {between(last,image)}
                // A frame that cannot be compared, as at a cut, moves nothing.
                if let d {sum.x += d.x;sum.y += d.y;sum.turn += d.turn;sum.size += d.size}
            }
            s.times.append(t);s.x.append(sum.x);s.y.append(sum.y);s.turn.append(sum.turn);s.size.append(sum.size)
            last = image;count += 1
            if count%10==0 {progress(min(0.99,max(0,(t-from)/max(0.1,to-from))))}
        }
        guard reader.status == .completed else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu do końca."))}
        guard s.valid else {throw Failure.message(tr("Za mało klatek, żeby zmierzyć drgania."))}
        return s
    }
}
// The opposite movement for one clip. The picture is enlarged just enough to keep its edges out of sight.
final class Steady {
    private let clip:Clip,times:[Double],moves:[Shake.Step]
    let zoom:Double
    // Longest enlargement and how slow a movement has to be to count as intended.
    static func limits(_ strength:Double)->(zoom:Double,width:Double) {(1.06+0.24*strength,0.15+1.25*strength)}
    // Enlargement that hides the edges after a movement.
    static func needed(_ m:Shake.Step,_ tall:Double)->Double {
        let s = exp(m.size),c = cos(m.turn),n = sin(m.turn),bx = abs(c*m.x+n*m.y),by = abs(c*m.y-n*m.x)
        let ax = (abs(c)+abs(n)*tall)/2,ay = (abs(c)*tall+abs(n))/2,rx = s/2-bx,ry = s*tall/2-by
        return rx<=0 || ry<=0 ? .infinity:max(1,ax/rx,ay/ry)
    }
    init(_ s:Shake,_ c:Clip) {
        clip = c;times = s.times
        let (most,slow) = Steady.limits(min(1,max(0,c.steady))),width = slow*min(4,max(0.25,(c.speed+c.speedEnd)/2)),n = s.times.count,t = s.times
        func smooth(_ v:[Double])->[Double] {
            (0..<n).map{i in
                var sum = 0.0,all = 0.0
                func add(_ x:Double,_ d:Double) {let k = exp(-d*d/(2*width*width));sum += x*k;all += k}
                var j = i;while j>=0,t[i]-t[j]<3*width {add(v[j],t[i]-t[j]);j -= 1}
                j = i+1;while j<n,t[j]-t[i]<3*width {add(v[j],t[j]-t[i]);j += 1}
                // Beyond both ends the movement goes on as it was.
                j = 1;while j<n,t[i]+t[j]-2*t[0]<3*width {add(2*v[0]-v[j],t[i]+t[j]-2*t[0]);j += 1}
                j = n-2;while j>=0,2*t[n-1]-t[j]-t[i]<3*width {add(2*v[n-1]-v[j],2*t[n-1]-t[j]-t[i]);j -= 1}
                return sum/all
            }
        }
        let a = smooth(s.x),b = smooth(s.y),r = smooth(s.turn),z = smooth(s.size)
        var all = (0..<n).map{Shake.Step(x:a[$0]-s.x[$0],y:b[$0]-s.y[$0],turn:r[$0]-s.turn[$0],size:z[$0]-s.size[$0])}
        func part(_ m:Shake.Step,_ k:Double)->Shake.Step {Shake.Step(x:m.x*k,y:m.y*k,turn:m.turn*k,size:m.size*k)}
        // Where the picture moved more than there is to spare, it is held less. The change comes slowly, so it is not seen as a jerk.
        let free = all.map{m->Double in
            guard Steady.needed(m,s.tall)>most else {return 1}
            var low = 0.0,high = 1.0
            for _ in 0..<14 {let k = (low+high)/2;if Steady.needed(part(m,k),s.tall)>most {high = k} else {low = k}}
            return low
        }
        if free.contains(where:{$0<1}) {
            func around(_ v:[Double],_ f:(ArraySlice<Double>)->Double)->[Double] {
                var a = 0,b = 0
                return (0..<n).map{i in while t[i]-t[a]>0.4 {a += 1};while b+1<n,t[b+1]-t[i]<=0.4 {b += 1};return f(v[a...b])}
            }
            let held = around(around(free){$0.min()!}){$0.reduce(0,+)/Double($0.count)}
            all = all.indices.map{part(all[$0],held[$0])}
        }
        moves = all
        // Only the part that is shown decides about the enlargement.
        let mine = all.indices.filter{t[$0]>=c.start-0.05 && t[$0]<=c.end+0.05}
        zoom = min(most*1.02,(mine.map{Steady.needed(all[$0],s.tall)}.max() ?? 1)*1.002)
    }
    func move(_ part:Double)->Shake.Step {
        let t = clip.source(at:min(1,max(0,part))*clip.length)
        var low = 0,high = times.count-1
        if t<=times[0] {return moves[0]};if t>=times[high] {return moves[high]}
        while high-low>1 {let m = (low+high)/2;if times[m]<=t {low = m} else {high = m}}
        let k = (t-times[low])/(times[high]-times[low]),a = moves[low],b = moves[high]
        return Shake.Step(x:a.x+(b.x-a.x)*k,y:a.y+(b.y-a.y)*k,turn:a.turn+(b.turn-a.turn)*k,size:a.size+(b.size-a.size)*k)
    }
    // For the recorded picture of a given size, from its top left corner.
    func warp(_ part:Double,_ size:CGSize)->CGAffineTransform {
        let m = move(part),k = exp(m.size)*zoom,w = Double(size.width),c = cos(m.turn)*k,s = sin(m.turn)*k
        return CGAffineTransform(translationX:-size.width/2,y:-size.height/2)
            .concatenating(CGAffineTransform(a:c,b:s,c:-s,d:c,tx:m.x*w*zoom,ty:m.y*w*zoom))
            .concatenating(CGAffineTransform(translationX:size.width/2,y:size.height/2))
    }
}
