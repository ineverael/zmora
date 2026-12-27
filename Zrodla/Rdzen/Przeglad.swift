import Foundation
import AVFoundation
import Vision
import VideoToolbox

// Quality of a source film, second by second, measured on this computer.
struct Take {
    var from = 0.0,to = 0.0
    var sharp = 0.0         // 0 blurred ... 1 crisp
    var shake = 0.0         // jumps of the camera, percent of the picture width
    var pan = 0.0           // steady movement of the camera, percent of the width a second
    var motion = 0.0        // change between frames, 0...1
    var light = 0.0
    var clipped = 0.0       // part of the picture burnt white or lost in black
    var sound = -60.0       // peak, dB
    var people = 0
    var middle:CGPoint?     // where the person or main object is
    var words:[String] = []     // what the picture shows
    var score = 0.0         // 0...100, technical quality only
}
actor Survey {
    static let shared = Survey()
    private var done:[String:Result<[Take],Error>] = [:]
    private var running:[String:Task<Void,Never>] = [:]
    private var last:Task<Void,Never>?
    // Starts measuring if needed. Nothing means it is still being measured. Films go one after another.
    func ask(_ c:Clip)->Result<[Take],Error>? {
        let key = c.path+"|"+(MediaCache.stamp(c.path) ?? "")
        if let r = done[key] {return r}
        if running[key]==nil {
            let before = last
            let t = Task.detached(priority:.utility) {
                await before?.value
                let r:Result<[Take],Error>
                do {r = .success(try await Survey.read(c))} catch {r = .failure(error)}
                await self.finish(key,r)
            }
            running[key] = t;last = t
        }
        return nil
    }
    private func finish(_ key:String,_ r:Result<[Take],Error>) {
        running[key] = nil
        if done.count>300 {done.removeAll()}
        done[key] = r
        // A failed film may be tried again after the assistant has heard about it once.
        if case .failure = r {Task {try? await Task.sleep(nanoseconds:30_000_000_000);self.forget(key)}}
    }
    private func forget(_ key:String) {done[key] = nil}

    struct Frame {let w:Int;let h:Int;let p:[UInt8]}
    // Fine detail against edges: blur removes detail first. Independent of contrast.
    // Only the strongest edges count, so grain in a blurred picture does not look like detail.
    static func sharpness(_ f:Frame)->Double {
        var edge = 0.0,n = 0.0
        let w = f.w
        return f.p.withUnsafeBufferPointer {p in
            func slope(_ i:Int)->Double {let x = Double(p[i+1])-Double(p[i-1]),y = Double(p[i+w])-Double(p[i-w]);return x*x+y*y}
            for y in stride(from:1,to:f.h-1,by:2) {for x in stride(from:1,to:w-1,by:2) {edge += slope(y*w+x);n += 1}}
            // Nearly flat pictures hold nothing to judge.
            let mean = edge/max(n,1)
            guard mean>4 else {return 0}
            var fine = 0.0,strong = 0.0
            for y in stride(from:1,to:f.h-1,by:2) {for x in stride(from:1,to:w-1,by:2) {
                let i = y*w+x,e = slope(i)
                guard e>=mean*2 else {continue}
                let a = 4*Double(p[i])-Double(p[i-1])-Double(p[i+1])-Double(p[i-w])-Double(p[i+w])
                fine += a*a;strong += e
            }}
            guard strong>0 else {return 0}
            return min(1,max(0,((fine/strong).squareRoot()-0.15)/0.85))
        }
    }
    static func profiles(_ f:Frame)->([Double],[Double]) {
        var across = [Double](repeating:0,count:f.w),down = [Double](repeating:0,count:f.h)
        for y in 0..<f.h {var s = 0;for x in 0..<f.w {let v = Int(f.p[y*f.w+x]);s += v;across[x] += Double(v)};down[y] = Double(s)/Double(f.w)}
        return (across.map{$0/Double(f.h)},down)
    }
    // How far one brightness profile moved against another, in pixels.
    static func shift(_ a:[Double],_ b:[Double],most:Int = 24)->Double {
        let n = a.count
        guard n>most*3 else {return 0}
        let mean = a.reduce(0,+)/Double(n)
        guard a.reduce(0,{$0+abs($1-mean)})/Double(n)>1 else {return 0}
        var cost:[Double] = []
        for d in -most...most {
            var s = 0.0
            for i in most..<n-most {s += abs(a[i]-b[i+d])}
            cost.append(s)
        }
        let k = cost.indices.min{cost[$0]<cost[$1]}!
        guard k>0,k<cost.count-1 else {return Double(k-most)}
        let l = cost[k-1],r = cost[k+1],c = cost[k],down = l+r-2*c
        return Double(k-most)+(down>0.0001 ? (l-r)/(2*down) : 0)
    }
    static func read(_ c:Clip) async throws->[Take] {
        let m = try await MediaCache.shared.get(c.path)
        guard let track = m.video else {throw Failure.message(tr("Brak obrazu."))}
        let k = min(1,640/max(m.size.width,m.size.height)),w = max(32,Int(m.size.width*k)/2*2),h = max(32,Int(m.size.height*k)/2*2)
        let reader = try AVAssetReader(asset:m.asset)
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:m.ten ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange:kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        // Only the frames that are measured are made small. Doing it with all of them took most of the time.
        var shrink:VTPixelTransferSession?,small:CVPixelBuffer?
        VTPixelTransferSessionCreate(allocator:nil,pixelTransferSessionOut:&shrink)
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu."))}
        let long = max(1,(c.length/60).rounded(.up)),count = max(1,Int((c.length/long).rounded(.up)))
        struct Sums {var n = 0.0,sharp = 0.0,motion = 0.0,light = 0.0,clip = 0.0,moves:[SIMD2<Double>] = [],times:[Double] = [],seen = false,people = 0,middle:CGPoint?,words:[String] = []}
        var all = [Sums](repeating:Sums(),count:count)
        var old:(Frame,[Double],[Double],Double)?,next = -1.0
        let turn = Survey.orientation(m.transform)
        while let b = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let t = CMSampleBufferGetPresentationTimeStamp(b).seconds
            guard t>=next,t>=c.start,t<c.end,let whole = CMSampleBufferGetImageBuffer(b) else {continue}
            next = t+0.095
            try autoreleasepool {
                CVPixelBufferCreate(nil,w,h,kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,[kCVPixelBufferIOSurfacePropertiesKey:[:]] as CFDictionary,&small)
                guard let shrink,let image = small,VTPixelTransferSessionTransferImage(shrink,from:whole,to:image)==noErr else {throw Failure.message("Klatka")}
                CVPixelBufferLockBaseAddress(image,.readOnly)
                defer {CVPixelBufferUnlockBaseAddress(image,.readOnly)}
                guard let base = CVPixelBufferGetBaseAddressOfPlane(image,0) else {throw Failure.message("Klatka")}
                let iw = CVPixelBufferGetWidthOfPlane(image,0),ih = CVPixelBufferGetHeightOfPlane(image,0),row = CVPixelBufferGetBytesPerRowOfPlane(image,0)
                var p = [UInt8](repeating:0,count:iw*ih)
                p.withUnsafeMutableBytes {q in for y in 0..<ih {memcpy(q.baseAddress!+y*iw,base+y*row,iw)}}
                let f = Frame(w:iw,h:ih,p:p),(across,down) = profiles(f)
                let i = min(count-1,max(0,Int((t-c.start)/long)))
                all[i].n += 1;all[i].sharp += sharpness(f)
                var sum = 0,lost = 0
                for v in p {sum += Int(v);if v<=20 || v>=233 {lost += 1}}
                all[i].light += min(1,max(0,(Double(sum)/Double(p.count)-16)/219));all[i].clip += Double(lost)/Double(p.count)
                if let o = old,o.0.w==iw,o.0.h==ih {
                    var diff = 0
                    for j in stride(from:0,to:p.count,by:3) {diff += abs(Int(p[j])-Int(o.0.p[j]))}
                    all[i].motion += Double(diff)/Double(p.count/3)/255
                    all[i].moves.append(SIMD2(shift(o.1,across),shift(o.2,down))/Double(iw)*100);all[i].times.append(t-o.3)
                }
                old = (f,across,down,t)
                // People once in every part, near its middle.
                if !all[i].seen,t-c.start>=(Double(i)+0.45)*long {
                    all[i].seen = true
                    let handler = VNImageRequestHandler(cvPixelBuffer:image,orientation:turn,options:[:])
                    all[i].words = Content.find(handler)
                    if let found = Focus.find(handler) {all[i].people = found.people;all[i].middle = found.middle}
                }
            }
        }
        guard reader.status == .completed else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu."))}
        let sound = m.audio==nil ? [] : try await Waves.shared.stereo(c.path)
        var out:[Take] = []
        for (i,s) in all.enumerated() where s.n>0 {
            var t = Take()
            t.from = c.start+Double(i)*long;t.to = min(c.end,t.from+long)
            t.sharp = s.sharp/s.n;t.motion = s.motion/max(1,Double(s.moves.count));t.light = s.light/s.n;t.clipped = s.clip/s.n
            let jumps = zip(s.moves,s.moves.dropFirst()).map{a,b->Double in let d = b-a;return d.x*d.x+d.y*d.y}
            t.shake = jumps.isEmpty ? 0 : (jumps.reduce(0,+)/Double(jumps.count)).squareRoot()
            let sum = s.moves.reduce(SIMD2<Double>.zero,+),time = s.times.reduce(0,+)
            t.pan = time>0 ? (sum.x*sum.x+sum.y*sum.y).squareRoot()/time : 0
            let a = max(0,Int(t.from*50)),b = min(sound.count,Int(t.to*50))
            if a<b {t.sound = Probe.decibels(Double(sound[a..<b].reduce(Float(0)){max($0,$1.x,$1.y)}))}
            t.people = s.people;t.middle = s.middle;t.words = s.words;out.append(t)
        }
        let order = out.map{$0.sharp}.sorted(),top = max(0.15,order.isEmpty ? 0 : order[min(order.count-1,Int(Double(order.count)*0.9))])
        for i in out.indices {out[i].score = Survey.score(out[i],top)}
        return out
    }
    // Focus counts most, then a steady hand, then exposure.
    static func score(_ t:Take,_ top:Double)->Double {
        let focus = min(1,t.sharp/top)*min(1,t.sharp/0.15),steady = 1-min(1,t.shake/1.5)
        let dark = max(0,0.22-t.light)/0.22,bright = max(0,t.light-0.75)/0.25,expo = max(0,1-dark-bright-max(0,t.clipped-0.1)*1.5)
        return (100*(0.45*focus+0.3*steady+0.25*expo)).rounded()
    }
    static func orientation(_ t:CGAffineTransform)->CGImagePropertyOrientation {
        if t.b>0.5 {return .right}
        if t.b < -0.5 {return .left}
        return t.a<0 ? .down : .up
    }
}
