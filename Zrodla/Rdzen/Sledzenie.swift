import Foundation
import AVFoundation
import Vision

// The way of one object through a recording. Times are seconds of the recording, so cuts and speed change nothing.
struct Trail:Codable,Equatable {
    var from:Double             // the moment at which the object was pointed at
    var width:Double            // its size then, in parts of the upright picture
    var height:Double
    var times:[Double]
    var xs:[Double]             // the middle, from the top left corner
    var ys:[Double]
    var sizes:[Double]          // 1 at the start
    var lost:Double?            // first moment from which the object was no longer seen
    static let most = 20000
    var valid:Bool {
        !times.isEmpty && times.count<=Trail.most && [xs.count,ys.count,sizes.count].allSatisfy{$0==times.count} && from.isFinite && (0...2).contains(width) && (0...2).contains(height)
            && zip(times,times.dropFirst()).allSatisfy{$0<$1} && (times+xs+ys).allSatisfy{$0.isFinite && abs($0)<360000} && sizes.allSatisfy{(0.05...20).contains($0)}
    }
    func at(_ t:Double)->(x:Double,y:Double,size:Double) {
        var low = 0,high = times.count-1
        if t<=times[0] {return (xs[0],ys[0],sizes[0])};if t>=times[high] {return (xs[high],ys[high],sizes[high])}
        while high-low>1 {let m = (low+high)/2;if times[m]<=t {low = m} else {high = m}}
        let k = (t-times[low])/(times[high]-times[low])
        func mid(_ v:[Double])->Double {v[low]+(v[high]-v[low])*k}
        return (mid(xs),mid(ys),mid(sizes))
    }
    // Calmer movement: a frame that shook with every step of the object would be hard to watch.
    func calm(_ width:Double)->Trail {
        var n = self
        for i in times.indices {
            var x = 0.0,y = 0.0,s = 0.0,all = 0.0,j = i
            func add(_ j:Int) {let d = (times[j]-times[i])/width,k = exp(-d*d/2);x += xs[j]*k;y += ys[j]*k;s += sizes[j]*k;all += k}
            while j>=0,times[i]-times[j]<3*width {add(j);j -= 1}
            j = i+1;while j<times.count,times[j]-times[i]<3*width {add(j);j += 1}
            // Beyond both ends the movement goes on as it was, or the average would lag behind there.
            func beyond(_ e:Int,_ j:Int) {
                let d = (2*times[e]-times[j]-times[i])/width,k = exp(-d*d/2)
                x += (2*xs[e]-xs[j])*k;y += (2*ys[e]-ys[j])*k;s += sizes[e]*k;all += k
            }
            j = 1;while j<times.count,times[i]+times[j]-2*times[0]<3*width {beyond(0,j);j += 1}
            let z = times.count-1
            j = z-1;while j>=0,2*times[z]-times[j]-times[i]<3*width {beyond(z,j);j -= 1}
            n.xs[i] = x/all;n.ys[i] = y/all;n.sizes[i] = s/all
        }
        return n
    }
}
// A track that belongs to shapes of places, next to the one of the whole clip.
struct OwnTrail:Codable,Equatable,Identifiable {
    static let most = 24
    var id = UUID()
    var trail:Trail
}
typealias Moved = (x:Double,y:Double,size:Double)
extension Trail {
    // The object is seen from one moment of the recording to another. Beyond them everything stands where it was last seen.
    func gone(_ c:Clip)->(before:Double?,after:Double?) {
        (times[0]>c.start+0.15 ? min(c.end,times[0]):nil,lost.flatMap{$0<c.end-0.1 ? max(c.start,$0):nil})
    }
    // Which way a correction at a moment goes: on to the end, or back to the beginning when it is made before the object was pointed at.
    func ahead(_ t:Double)->Bool {t>=from-0.001}
    // The object put right at a moment: moved by `by` and larger `by.size` times. The change goes on from there, and what came just before leads to it.
    // Time in which nothing was seen is filled with an even movement to the new place.
    func fixed(at t:Double,_ by:Moved)->Trail {
        let ahead = ahead(t),here = at(t),end = times.count-1,lead = 0.5
        // Where the lead begins: at the last place known for sure.
        let known:Double = ahead ? min(t,lost ?? times[end],times[end]):max(t,times[0]),gap = abs(known-t)>0.05
        let first:Double = gap ? known:(ahead ? max(from,t-lead):min(from,t+lead))
        var n = self;n.times = [];n.xs = [];n.ys = [];n.sizes = []
        func put(_ s:Double,_ p:Moved,_ k:Double) {
            n.times.append(s);n.xs.append(p.x+by.x*k);n.ys.append(p.y+by.y*k);n.sizes.append(min(20,max(0.05,p.size*pow(by.size,k))))
        }
        var done = false
        for i in times.indices {
            let s = times[i],p:Moved = (xs[i],ys[i],sizes[i])
            if s>=t-0.001,!done {put(t,here,1);done = true}
            if abs(s-t)<=0.001 {continue}
            let past = ahead ? s<t:s>t          // on the side that was right
            if past {
                if ahead ? s<=first:s>=first {put(s,p,0)} else if !gap {put(s,p,(s-first)/(t-first))}
            } else if !(ahead && lost != nil && s>lost!) {put(s,p,1)}
        }
        if !done {put(t,here,1)}
        if ahead,let l = lost {n.lost = max(l,t)}
        return n
    }
    // The same way, but from a moment on it is taken from a newer track that begins there.
    func joined(at t:Double,_ new:Trail)->Trail {
        let ahead = ahead(t),here = at(t),start = new.at(t);var n = self
        let mine = times.indices.filter{ahead ? times[$0]<t-0.001:times[$0]>t+0.001},theirs = new.times.indices.filter{ahead ? new.times[$0]>t+0.001:new.times[$0]<t-0.001}
        var all:[(t:Double,p:Moved)] = mine.map{(times[$0],(xs[$0],ys[$0],sizes[$0]))}+[(t,here)]
        for i in theirs {
            let x:Double = here.x+new.xs[i]-start.x,y:Double = here.y+new.ys[i]-start.y,k:Double = here.size*new.sizes[i]/start.size
            all.append((new.times[i],(x,y,min(20,max(0.05,k)))))
        }
        all.sort{$0.t<$1.t}
        if all.count>Trail.most {all = stride(from:0,to:all.count,by:2).map{all[$0]}}
        n.times = all.map{$0.t};n.xs = all.map{$0.p.x};n.ys = all.map{$0.p.y};n.sizes = all.map{$0.p.size};if ahead {n.lost = new.lost}
        return n
    }
}
extension Clip {
    func way(_ id:UUID?)->Trail? {id.flatMap{i in trails?.first{$0.id==i}?.trail}}
    // Movement of a shape at a moment of the clip: with the object of the clip, on a track of its own, or none.
    func drift(_ t:Double,of a:Area)->Moved {
        let part = length>0 ? t/length:0
        if a.follow==true {return drift(t)}
        return way(a.track).flatMap{Follow(self,$0)}?.shift(part) ?? (0,0,1)
    }
    // Shapes change in all points of colour at once.
    mutating func eachArea(_ f:(inout Area)->Void) {
        eachGrade{g in for i in g.masks.indices {g.masks[i].areas = g.masks[i].areas.map{var a = $0;f(&a);return a}}}
    }
    mutating func area(_ i:Int,_ k:Int,_ f:(inout Area)->Void) {
        eachGrade{g in guard g.masks.indices.contains(i),g.masks[i].areas.indices.contains(k) else {return};var a = g.masks[i].areas;f(&a[k]);g.masks[i].areas = a}
    }
    // What a shape goes with from now on. d: its movement at the moment at which it should stay where it is seen.
    enum Tie:Equatable {case none,shared,own(Trail)}
    mutating func tie(_ i:Int,_ k:Int,_ to:Tie,at t:Double) {
        guard grade.masks.indices.contains(i),grade.masks[i].areas.indices.contains(k) else {return}
        let old = grade.masks[i].areas[k],was = drift(t,of:old);var id:UUID?
        if case .own(let trail) = to {let w = OwnTrail(trail:trail);trails = (trails ?? [])+[w];id = w.id}
        var new = old;new.follow = to == .shared ? true:nil;new.track = id
        let now = drift(t,of:new)
        area(i,k){$0 = Follow.back(Follow.on($0,was),now);$0.follow = new.follow;$0.track = id}
        tidyWays()
    }
    // The object of a shape was somewhere else than its track says. by: how far, at a moment of the clip. new: a track that begins at that moment.
    mutating func mend(_ i:Int,_ k:Int,at t:Double,by:Moved,_ new:Trail? = nil) {
        guard grade.masks.indices.contains(i),grade.masks[i].areas.indices.contains(k) else {return}
        let a = grade.masks[i].areas[k]
        // The object of the clip belongs to others too, so this shape gets a copy.
        if a.follow==true,let trail {tie(i,k,.own(trail),at:t)}
        guard let id = grade.masks[i].areas[k].track,let n = trails?.firstIndex(where:{$0.id==id}) else {return}
        let s = source(at:t);var w = trails![n].trail
        // Where the object was pointed at there is nothing to correct in the track. The shape itself moves.
        if abs(s-w.from)<0.05 {area(i,k){$0 = Follow.on($0,by)}} else {w = w.fixed(at:s,by)}
        if let new {w = w.joined(at:s,new)}
        trails![n].trail = w
    }
    // Tracks that no shape uses are thrown away. A shape whose track is gone stands still.
    mutating func tidyWays(keeping:Set<UUID> = []) {
        guard trails != nil || grades.contains(where:{$0.masks.contains{$0.areas.contains{$0.track != nil}}}) else {return}
        let known = Set((trails ?? []).map{$0.id})
        eachArea{if let t = $0.track,!known.contains(t) {$0.track = nil}}
        let used = Set((grades+looks.flatMap{$0.tint.looks}).flatMap{$0.masks.flatMap{$0.areas.compactMap{$0.track}}})
        let left = (trails ?? []).filter{used.contains($0.id) || keeping.contains($0.id)};trails = left.isEmpty ? nil:left
    }
    // Colour of another clip. Tracks belong to a recording, so they come along only when it is the same one.
    mutating func take(_ from:Clip) {
        tint = from.tint(for:self)
        if from.path==path {let mine = Set((trails ?? []).map{$0.id});let new = (from.trails ?? []).filter{!mine.contains($0.id)};if !new.isEmpty {trails = (trails ?? [])+new}} else {forgetClicks()}
        tidyWays()
    }
    var waysValid:Bool {trails.map{!$0.isEmpty && $0.count<=OwnTrail.most && Set($0.map{$0.id}).count==$0.count && $0.allSatisfy{$0.trail.valid}} ?? true}
}
extension Project {
    // The history may still need a track that the montage has dropped.
    mutating func tidyWays() {
        let kept = Set(past.flatMap{$0.was.clips+$0.was.layers.map{$0.clip}}.flatMap{$0.grades}.flatMap{$0.masks.flatMap{$0.areas.compactMap{$0.track}}})
        for i in clips.indices {clips[i].tidyWays(keeping:kept)}
        for i in layers.indices {layers[i].clip.tidyWays(keeping:kept)}
    }
}
extension Clip {
    // Movement of the tracked object at a moment of the clip, also before anything goes with it.
    func drift(_ t:Double)->(x:Double,y:Double,size:Double) {
        var c = self;c.spotFollows = true
        return Follow(c)?.shift(length>0 ? t/length:0) ?? (0,0,1)
    }
    var maskFollows:Bool {grades.contains{$0.masks.contains{$0.areas.contains{$0.follow==true}}}}
    // Both ends together, because they must agree. Ovals and drawn shapes only: a gradient belongs to the place, not to an object.
    mutating func masksFollow(_ on:Bool) {
        func set(_ g:inout Grade) {for i in g.masks.indices {g.masks[i].areas = g.masks[i].areas.map{var a = $0;if a.sized,a.track==nil {a.follow = on ? true:nil};return a}}}
        eachGrade(set)
    }
    mutating func stopTracking() {
        trail = nil;frameFollows = false;spotFollows = false
        func set(_ g:inout Grade) {for i in g.masks.indices {g.masks[i].areas = g.masks[i].areas.map{var a = $0;a.follow = nil;return a}}}
        eachGrade(set)
    }
}
// A clip together with its trail, ready for drawing.
struct Follow {
    private let clip:Clip,near:Trail,wide:Trail,origin:(x:Double,y:Double,size:Double)
    var frame:Bool {clip.frameFollows}
    var rush:Bool {clip.spotFollows}
    init?(_ c:Clip) {
        guard let t = c.trail,!t.times.isEmpty else {return nil}
        let used = c.frameFollows || c.spotFollows || c.maskFollows
        guard used else {return nil}
        self.init(c,t)
    }
    init?(_ c:Clip,_ t:Trail) {
        guard !t.times.isEmpty else {return nil}
        // With a gyroscope the place of the object is calmed after the shaking is gone. Before that the calmed place would be a wrong one.
        clip = c;near = t.calm(c.glides ? 0.015:0.06);wide = c.frameFollows && !c.glides ? t.calm(0.35):t;origin = near.at(t.from)
    }
    private func moment(_ part:Double)->Double {clip.source(at:min(1,max(0,part))*clip.length)}
    // How far the object is from where it was pointed at.
    func shift(_ part:Double)->(x:Double,y:Double,size:Double) {
        let p = near.at(moment(part));return (p.x-origin.x,p.y-origin.y,min(4,max(0.25,p.size/origin.size)))
    }
    // The mask as it is drawn at a moment, and the stored one for a mask placed by hand at that moment.
    static func on(_ m:Area,_ d:(x:Double,y:Double,size:Double))->Area {var n = m;n.x += d.x;n.y += d.y;if m.sized {n.width = m.width*d.size;n.height = m.height*d.size};return n}
    static func back(_ m:Area,_ d:(x:Double,y:Double,size:Double))->Area {
        var n = m;let r = m.room;n.x = min(r.upperBound,max(r.lowerBound,m.x-d.x));n.y = min(r.upperBound,max(r.lowerBound,m.y-d.y));guard m.sized else {return n};n.width = min(2,max(0.05,m.width/d.size));n.height = min(2,max(0.05,m.height/d.size));return n
    }
    func seen(_ t:Double)->CGPoint {let p = wide.at(t);return CGPoint(x:p.x,y:p.y)}
    func aim(_ part:Double)->CGPoint {let p = wide.at(moment(part));return CGPoint(x:p.x,y:p.y)}
}
enum Tracker {
    // box: parts of the upright picture from its top left corner. Everything happens on this computer.
    static func follow(_ path:String,in span:ClosedRange<Double>,from start:Double,box:CGRect,progress:@escaping (Double)->Void = {_ in}) async throws->Trail {
        let m = try await MediaCache.shared.get(path)
        guard let track = m.video else {throw Failure.message(tr("Ten plik nie ma obrazu."))}
        let whole = CGRect(x:0,y:0,width:1,height:1),b = box.intersection(whole)
        guard b.width>=0.01,b.height>=0.01,span.contains(start) else {throw Failure.message(tr("Zaznacz obiekt w widocznej części kadru."))}
        let low = max(m.range.start.seconds,span.lowerBound),high = min(m.range.end.seconds,span.upperBound)
        guard high-low<=600 else {throw Failure.message(tr("Śledzenie działa w ujęciach do 10 minut nagrania."))}
        typealias Point = (t:Double,box:CGRect)
        var done = 0.0
        func tell(_ s:Double) {done += s;progress(min(1,done/max(0.001,high-low)))}
        let ahead = try await run(track,m,start,high,b,forward:true,tell),behind = try await run(track,m,low,start,b,forward:false,tell)
        let all = (behind.points.reversed()+[(start,b)]+ahead.points).sorted{$0.t<$1.t}
        func short(_ v:Double)->Double {(v*10000).rounded()/10000}
        var t = Trail(from:start,width:short(b.width),height:short(b.height),times:[],xs:[],ys:[],sizes:[])
        for p in all where p.t-(t.times.last ?? -1)>0.03 || p.t==start {
            if p.t==start,let l = t.times.last,start-l<0.001 {t.times.removeLast();t.xs.removeLast();t.ys.removeLast();t.sizes.removeLast()}
            t.times.append(p.t);t.xs.append(short(p.box.midX));t.ys.append(short(p.box.midY))
            t.sizes.append(short(min(20,max(0.05,(p.box.width*p.box.height/(b.width*b.height)).squareRoot()))))
        }
        t.lost = ahead.lost;return t
    }
    private static func run(_ track:AVAssetTrack,_ m:Media,_ from:Double,_ to:Double,_ box:CGRect,forward:Bool,_ tell:(Double)->Void) async throws->(points:[(t:Double,box:CGRect)],lost:Double?) {
        guard to-from>0.01 else {return ([],nil)}
        let k = min(1,640/max(m.size.width,m.size.height)),w = max(16,Int(m.size.width*k/2)*2),h = max(16,Int(m.size.height*k/2)*2)
        let turn = orientation(m.transform),skip = max(1,Int((m.fps/30).rounded()))
        // Vision measures from the bottom.
        func flip(_ r:CGRect)->CGRect {CGRect(x:r.minX,y:1-r.maxY,width:r.width,height:r.height)}
        let handler = VNSequenceRequestHandler()
        var seen = VNDetectedObjectObservation(boundingBox:flip(box)),points:[(t:Double,box:CGRect)] = [],weak = 0,number = 0
        // Backwards in pieces, because films are read only forwards.
        let piece = forward ? to-from:1.5
        var a = forward ? from:max(from,to-piece),b = to
        while b-a>0.005 {
            try Task.checkCancellation()
            let reader = try AVAssetReader(asset:m.asset)
            let out = AVAssetReaderTrackOutput(track:track,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,kCVPixelBufferWidthKey as String:w,kCVPixelBufferHeightKey as String:h])
            out.alwaysCopiesSampleData = false
            reader.timeRange = CMTimeRange(start:time(a),end:time(b));reader.add(out)
            guard reader.startReading() else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu."))}
            var held:[(Double,CVPixelBuffer)] = [],last = a
            // One look at a frame. False when the object is gone.
            func look(_ t:Double,_ image:CVPixelBuffer) throws->Bool {
                let q = VNTrackObjectRequest(detectedObjectObservation:seen);q.trackingLevel = .accurate
                try? handler.perform([q],on:image,orientation:turn)
                guard let r = q.results?.first as? VNDetectedObjectObservation else {weak += 1;return weak<8}
                weak = r.confidence<0.3 ? weak+1:0
                guard weak<8 else {return false}
                seen = r
                if weak==0 {points.append((t,flip(r.boundingBox)))}
                return true
            }
            func lost(_ t:Double)->(points:[(t:Double,box:CGRect)],lost:Double?) {reader.cancelReading();return (points,forward ? points.last?.t ?? from:nil)}
            while let s = out.copyNextSampleBuffer() {
                try Task.checkCancellation()
                guard let image = CMSampleBufferGetImageBuffer(s) else {continue}
                let t = CMSampleBufferGetPresentationTimeStamp(s).seconds
                guard t>=a-0.0005,t<b-0.0005 else {continue}
                number += 1
                guard number%skip==0 else {continue}
                if forward {
                    guard try autoreleasepool(invoking:{try look(t,image)}) else {return lost(t)}
                    if t-last>0.2 {tell(t-last);last = t}
                } else {held.append((t,image))}
            }
            guard reader.status == .completed else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu do końca."))}
            for (t,image) in held.reversed() {guard try autoreleasepool(invoking:{try look(t,image)}) else {return lost(t)}}
            if forward {break}
            tell(b-a);b = a;a = max(from,b-piece)
        }
        return (points,nil)
    }
    private static func orientation(_ t:CGAffineTransform)->CGImagePropertyOrientation {
        if t.b>0.5 {return .right};if t.b < -0.5 {return .left};return t.a < -0.5 ? .down:.up
    }
    // The largest person at a moment, for the button and for the assistant.
    static func person(_ path:String,at t:Double) async throws->CGRect? {
        let m = try await MediaCache.shared.get(path),g = AVAssetImageGenerator(asset:m.asset)
        g.appliesPreferredTrackTransform = true;g.maximumSize = CGSize(width:960,height:960);g.requestedTimeToleranceBefore = time(0.02);g.requestedTimeToleranceAfter = time(0.02)
        let image = try await g.image(at:time(min(t,m.range.end.seconds-0.05))).image,q = VNDetectHumanRectanglesRequest();q.upperBodyOnly = false
        try VNImageRequestHandler(cgImage:image,options:[:]).perform([q])
        let boxes:[CGRect] = (q.results ?? []).filter{$0.confidence>0.4}.map{$0.boundingBox}
        guard let b = boxes.max(by:{(x:CGRect,y:CGRect)->Bool in x.width*x.height<y.width*y.height}) else {return nil}
        return CGRect(x:b.minX,y:1-b.maxY,width:b.width,height:b.height)
    }
}
// Tracks made for the assistant. They wait here until a proposal uses them.
@MainActor final class TrailShelf {
    static let shared = TrailShelf()
    struct Key:Hashable {let path:String;let low:Double;let high:Double;let at:Double;let box:[Double]}
    private var work:[(key:Key,task:Task<Trail,Error>)] = []
    private var done:[Key:Result<Trail,Error>] = [:]
    private var again = Set<Key>()
    func label(_ k:Key)->String {"T\((work.firstIndex{$0.key==k} ?? 0)+1)"}
    func trail(_ label:String)->(key:Key,trail:Trail)? {
        guard label.uppercased().hasPrefix("T"),let n = Int(label.dropFirst()),work.indices.contains(n-1),case .success(let t)? = done[work[n-1].key] else {return nil}
        return (work[n-1].key,t)
    }
    // Nothing until the work is finished. A failed one may be tried again.
    func ask(_ k:Key)->Result<Trail,Error>? {
        if let r = done[k] {if case .failure = r {done[k] = nil;again.insert(k)};return r}
        if again.remove(k) != nil || !work.contains(where:{$0.key==k}) {
            let box = CGRect(x:k.box[0]-k.box[2]/2,y:k.box[1]-k.box[3]/2,width:k.box[2],height:k.box[3])
            let task = Task.detached(priority:.userInitiated){try await Tracker.follow(k.path,in:k.low...k.high,from:k.at,box:box)}
            if let i = work.firstIndex(where:{$0.key==k}) {work[i].task = task} else {work.append((k,task))}
            Task {done[k] = await task.result}
        }
        return nil
    }
}
