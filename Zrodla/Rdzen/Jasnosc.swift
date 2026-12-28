import Foundation
import AVFoundation

// Brightness of every frame in a grid of places, as numbers of the recording. What they mean in light is worked out later, so another profile needs no new measurement.
struct Even:Codable,Equatable {
    static let across = 10,down = 6
    var from:Double
    var to:Double
    var times:[Double]
    var hdr:Bool            // was it recorded in HLG?
    var cells:Data          // 16 bits for a place, frame after frame, 0...1 as 0...65535
    var valid:Bool {times.count>1 && cells.count==times.count*Even.across*Even.down*2 && zip(times,times.dropFirst()).allSatisfy{$0<$1}}
    static func measure(_ m:Media,from:Double,to:Double,progress:@escaping (Double)->Void) async throws->Even {
        guard let track = m.video else {throw Failure.message(tr("Brak obrazu."))}
        let wide = try await m.hdr
        let k = min(1,320/max(m.size.width,m.size.height)),w = max(64,Int(m.size.width*k/2)*2),h = max(64,Int(m.size.height*k/2)*2)
        let reader = try AVAssetReader(asset:m.asset)
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,kCVPixelBufferWidthKey as String:w,kCVPixelBufferHeightKey as String:h])
        output.alwaysCopiesSampleData = false
        reader.timeRange = CMTimeRange(start:time(max(m.range.start.seconds,from-0.1)),end:time(min(m.range.end.seconds,to+0.1)));reader.add(output)
        guard reader.startReading() else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu."))}
        var times:[Double] = [],all:[UInt16] = []
        while let b = output.copyNextSampleBuffer() {
            if Task.isCancelled {reader.cancelReading();throw CancellationError()}
            guard let image = CMSampleBufferGetImageBuffer(b) else {continue}
            let t = CMSampleBufferGetPresentationTimeStamp(b).seconds
            if let last = times.last,t<=last {continue}
            all += grid(image);times.append(t)
            if times.count%10==0 {progress(min(0.99,max(0,(t-from)/max(0.1,to-from))))}
        }
        guard reader.status == .completed else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu do końca."))}
        let e = Even(from:from,to:to,times:times,hdr:wide,cells:all.withUnsafeBufferPointer{Data(buffer:$0)})
        guard e.valid else {throw Failure.message(tr("Za mało klatek, żeby zmierzyć jasność."))}
        return e
    }
    private static func grid(_ b:CVPixelBuffer)->[UInt16] {
        CVPixelBufferLockBaseAddress(b,.readOnly);defer {CVPixelBufferUnlockBaseAddress(b,.readOnly)}
        let w = CVPixelBufferGetWidthOfPlane(b,0),h = CVPixelBufferGetHeightOfPlane(b,0),row = CVPixelBufferGetBytesPerRowOfPlane(b,0)
        guard let p = CVPixelBufferGetBaseAddressOfPlane(b,0)?.assumingMemoryBound(to:UInt8.self) else {return [UInt16](repeating:0,count:across*down)}
        var out:[UInt16] = []
        for j in 0..<down {for i in 0..<across {
            var sum = 0;let xs = i*w/across..<(i+1)*w/across,ys = j*h/down..<(j+1)*h/down
            for y in ys {let line = p+y*row;for x in xs {sum += Int(line[x])}}
            let v = (Double(sum)/Double(xs.count*ys.count)-16)/219;out.append(UInt16(min(1,max(0,v))*65535))
        }}
        return out
    }
    // A sudden change made by the camera: when it begins and ends, and by how many stops.
    struct Jump:Equatable {let from:Double,to:Double,stops:Double}
    // How bright one clip has to be made at every moment of its recording. Slow changes of light stay as they were.
    final class Track:@unchecked Sendable {
        let clip:Clip,jumps:[Jump]
        let times:[Double],level:[Double],change:[Double]   // brightness of the recording and what is added to it, in stops
        static let fast = 0.25,least = 0.1,longest = 2.5,most = 2.2,limit = 1.5
        init(_ e:Even,_ c:Clip) {
            clip = c;times = e.times
            let n = e.times.count,m = Even.across*Even.down,t = e.times
            let table = c.grade.seen.inputLut.flatMap{try? Luts.shared.load($0)},profile = c.grade.seen.profile
            // Light for every number a place may have, in 1024 steps.
            let light:[Double] = (0...1024).map{i in
                let v = Double(i)/1024
                let l = profile.map{$0.decode(v)} ?? (table.map{pow(max(0,simdLuma($0(SIMD3(repeating:v)))),2.4)} ?? (e.hdr ? Light.light(v):pow(v,2.4)))
                return log2(max(1e-5,l))
            }
            let raw = e.cells.withUnsafeBytes{Array($0.bindMemory(to:UInt16.self))}
            func at(_ i:Int,_ k:Int)->Double {let x = Double(raw[i*m+k])/65535*1024,j = min(1023,Int(x));return light[j]+(light[j+1]-light[j])*(x-Double(j))}
            // Black and burnt places say nothing about the camera.
            func good(_ i:Int,_ k:Int)->Bool {let v = raw[i*m+k];return v>3900 && v<60300}
            func middle(_ v:[Double])->Double {let s = v.sorted();return s.isEmpty ? 0:(s[(s.count-1)/2]+s[s.count/2])/2}
            var step = [Double](repeating:0,count:n),sum = step
            for i in 1..<n {
                let d = (0..<m).filter{good(i,$0) && good(i-1,$0)}.map{at(i,$0)-at(i-1,$0)}
                step[i] = d.count>=m/5 ? middle(d):0;sum[i] = sum[i-1]+step[i]
            }
            // What goes on steadily around, like dusk or a view passing by, is not a jump and stays. Worked out four times a second.
            var calmRate = [Double](repeating:0,count:n),p0 = 0,p1 = 0,mark = -1.0,rate = 0.0
            for i in 1..<n {
                if t[i]-mark>=0.25 {
                    mark = t[i];while t[i]-t[p0]>2.5 {p0 += 1};while p1+1<n,t[p1+1]-t[i]<=2.5 {p1 += 1}
                    rate = middle((max(1,p0)...max(1,p1)).map{step[$0]/(t[$0]-t[$0-1])})
                }
                calmRate[i] = rate
            }
            for i in 1..<n {step[i] -= calmRate[i]*(t[i]-t[i-1]);sum[i] = sum[i-1]+step[i]}
            level = (0..<n).map{i in middle((0..<m).map{at(i,$0)})}
            // Where brightness changes faster than light does in nature.
            var quick = [Bool](repeating:false,count:n),a = 0,b = 0
            for i in 0..<n {
                while t[i]-t[a]>0.125 {a += 1};while b+1<n,t[b+1]-t[i]<=0.125 {b += 1}
                quick[i] = b>a && abs(sum[b]-sum[a])>=Track.fast*0.25
            }
            var found:[Jump] = [],fix = [Double](repeating:0,count:n),i = 1
            while i<n {
                guard quick[i] else {i += 1;continue}
                var j = i;while j+1<n,quick[j+1] {j += 1}
                let total = sum[j]-sum[i-1]
                // The camera changes the whole frame alike. A lamp, a shadow or a cut changes only a part of it.
                // When the view moves, a place shows something else afterwards, so then all the brightnesses of the frame are compared, from the darkest to the brightest.
                func alike(_ a:[Int],_ b:[Int],_ share:Double)->Bool {
                    let d = zip(a,b).filter{good(i-1,$0) && good(j,$1)}.map{at(j,$1)-at(i-1,$0)};guard d.count>=m/5 else {return false}
                    let mid = middle(d),apart = d.map{abs($0-mid)}.sorted()[(d.count-1)*4/5]
                    return abs(mid-total)<=0.25+0.3*abs(total) && apart<=max(0.05,abs(total)*share)
                }
                func order(_ i:Int)->[Int] {(0..<m).sorted{raw[i*m+$0]<raw[i*m+$1]}}
                if abs(total)>=Track.least,abs(total)<=Track.most,t[j]-t[i-1]<=Track.longest,alike(Array(0..<m),Array(0..<m),0.35) || alike(order(i-1),order(j),0.2) {
                    for k in i...j {fix[k] = -step[k]};found.append(Jump(from:t[i-1],to:t[j],stops:total))
                }
                i = j+1
            }
            jumps = found
            var all = [Double](repeating:0,count:n);for i in 1..<n {all[i] = all[i-1]+fix[i]}
            // As much of the film as possible keeps its brightness.
            let calm = found.isEmpty ? 0:middle(all);change = all.map{min(Track.limit,max(-Track.limit,$0-calm))}
        }
        private func change(_ t:Double)->Double {
            var a = 0,b = times.count-1
            while a<b {let m = (a+b+1)/2;if times[m]<=t+0.002 {a = m} else {b = m-1}}
            // A frame made between two others lies between them in brightness too.
            guard clip.smooth,a+1<times.count,t>times[a] else {return change[a]}
            return change[a]+(change[a+1]-change[a])*(t-times[a])/(times[a+1]-times[a])
        }
        // How many times more light a moment of the recording gets.
        func gain(_ t:Double)->Double {jumps.isEmpty ? 1:exp2(change(t))}
        func kind(_ s:Step.Picture.Source,hdr:Bool)->Lamp.Kind {hdr ? .hlg:(clip.grade.seen.profile != nil ? .log:.screen)}
        // Only what lies in the clip.
        var mine:[Jump] {jumps.filter{$0.to>clip.start && $0.from<clip.end}}
    }
}
private func simdLuma(_ c:SIMD3<Double>)->Double {c.x*0.2126+c.y*0.7152+c.z*0.0722}
extension Clip {
    // Only a film can jump in brightness, and only while its light is corrected at all.
    var levels:Bool {even && !still && show==nil && grade.works(.light)}
}
