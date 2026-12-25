import Foundation
import AVFoundation
import CoreImage

// What the camera's gyroscope wrote, kept in memory. A changed recording gets a new place.
final class GyroShelf:@unchecked Sendable {
    static let shared = GyroShelf()
    enum State:Equatable {case none,held,ready,broken(String)}      // no data; steadied by the camera; fit for use; unreadable
    private struct Part {let from:Double,to:Double,motion:Motion}
    private let lock = NSLock()
    private var states:[String:State] = [:],parts:[String:[Part]] = [:],mends:[String:[Mend]] = [:],ready:[String:Glide] = [:],order:[String] = []
    private func key(_ path:String)->String {path+"|"+(MediaCache.stamp(path) ?? "")}
    func state(_ path:String)->State? {let k = key(path);lock.lock();defer {lock.unlock()};return states[k]}
    func motion(_ path:String,_ from:Double,_ to:Double)->Motion? {let k = key(path);lock.lock();defer {lock.unlock()};return parts[k]?.first{$0.from<=from+0.003 && $0.to>=to-0.003}?.motion}
    // Reads as much as a clip needs and a minute around it, so trimming does not start the work again.
    @discardableResult func load(_ path:String,_ from:Double,_ to:Double)->State {
        let k = key(path);if let s = state(path),s != .ready || motion(path,from,to) != nil {return s}
        let a = from-60,b = to+60;var s = State.none,m:Motion?
        do {m = try Motion.read(path,from:a,to:b);if let m {s = m.held ? .held:.ready}} catch {s = .broken(error.localizedDescription)}
        lock.lock();defer {lock.unlock()}
        states[k] = s;if s == .ready,let m {parts[k,default:[]].append(Part(from:a,to:b,motion:m));if parts[k]!.count>4 {parts[k]!.removeFirst()}}
        return s
    }
    func keep(_ path:String,_ m:Mend) {
        let k = key(path);lock.lock();defer {lock.unlock()}
        if m.valid,!(mends[k] ?? []).contains(where:{$0.from==m.from && $0.to==m.to}) {mends[k,default:[]].append(m)}
    }
    func mend(_ path:String,_ from:Double,_ to:Double)->Mend? {let k = key(path);lock.lock();defer {lock.unlock()};return mends[k]?.first{$0.from<=from+0.003 && $0.to>=to-0.003}}
    func glide(_ c:Clip,beyond:(Double,Double) = (0,0))->Glide? {
        guard c.steady>0,let g = c.gyro else {return nil}
        let s = Glide.span(c,beyond),name = "\(key(c.path))|\(s)|\(c.speed)|\(c.speedEnd)|\(c.knots)|\(c.steady)|\(g)"
        lock.lock();let known = ready[name];lock.unlock()
        if let known {return known}
        guard var m = motion(c.path,s.lowerBound,s.upperBound) else {return nil}
        if g.repair>0 {guard let x = mend(c.path,c.start,c.end) else {return nil};m = x.on(m,g.repair)}
        let new = Glide(m,c,g,beyond:beyond)
        lock.lock();ready[name] = new;order.append(name);if order.count>60 {ready[order.removeFirst()] = nil};lock.unlock()
        return new
    }
}
extension Clip {
    // Steadied by the gyroscope, not by what is measured in the picture. Never by both: one of them would undo the other.
    var glides:Bool {steady>0 && gyro != nil}
}
extension Project {
    func gliding(_ media:MediaCache = .shared)->[Prep] {
        let shown = clips.map{($0,beyond($0))}+layers.filter{$0.kind == .video}.map{($0.clip,(0,0))}
        return shown.filter{$0.0.glides}.flatMap{c,b->[Prep] in
            let s = Glide.span(c,b),turns = Prep(kind:.turns,path:c.path,from:s.lowerBound,to:s.upperBound)
            return c.gyro!.repair>0 ? [turns,Prep(kind:.mend,path:c.path,from:c.start,to:c.end)]:[turns]
        }
    }
    var gyroscopic:Bool {
        func on(_ p:Project)->Bool {(p.clips+p.layers.map{$0.clip}).contains{$0.gyro != nil}}
        return on(self) || past.contains{on($0.was)}
    }
}
// Which moment of its recording every track shows. The system picks a frame by it, and a gyroscope needs to know which one.
struct Reel {
    private let maps:[CMPersistentTrackID:[CMTimeMapping]]
    init(_ a:AVComposition) {maps = Dictionary(a.tracks(withMediaType:.video).map{($0.trackID,$0.segments.filter{!$0.isEmpty}.map{$0.timeMapping})}){x,_ in x}}
    func source(_ id:CMPersistentTrackID,_ t:Double)->Double? {
        guard let all = maps[id],!all.isEmpty else {return nil}
        var low = 0,high = all.count
        while high-low>1 {let k = (low+high)/2;if all[k].target.start.seconds<=t+1e-7 {low = k} else {high = k}}
        let m = all[low],long = m.target.duration.seconds;guard long>0 else {return m.source.start.seconds}
        return m.source.start.seconds+min(1,max(0,(t-m.target.start.seconds)/long))*m.source.duration.seconds
    }
    // When decoding cannot keep up, the system hands over an older frame. It says from when on the timeline each frame is, and a gyroscope must follow the frame, not the clock.
    func source(_ id:CMPersistentTrackID,_ t:Double,shown:Double?)->Double? {
        guard let now = source(id,t),let shown,shown<=t+0.001,let real = source(id,shown) else {return source(id,t)}
        // A frame from before a cut would come from somewhere else in the recording.
        return real<=now && now-real<3 ? real+0.0004:now
    }
    static func shown(_ b:CVPixelBuffer)->Double? {
        guard let d = CVBufferCopyAttachment(b,kCVBufferMovieTimeKey,nil) as? [String:Any],let v = (d[kCVBufferTimeValueKey as String] as? NSNumber)?.doubleValue,let s = (d[kCVBufferTimeScaleKey as String] as? NSNumber)?.doubleValue,s>0 else {return nil}
        return v/s
    }
    // A decoded frame carries its moment with it to the place where it is drawn.
    private static let tag = "ZmoraMoment" as CFString
    static func mark(_ b:CVPixelBuffer?,_ t:Double?)->CVPixelBuffer? {if let b,let t {CVBufferSetAttachment(b,tag,t as CFNumber,.shouldNotPropagate)};return b}
    static func moment(_ b:CVPixelBuffer)->Double? {CVBufferCopyAttachment(b,tag,nil) as? Double}
}
extension GradeTable {
    // For a clip that follows an object: the movement of the recorded picture around it, and its calm place in the steadied upright picture.
    func swing(_ g:Glide,_ id:UUID,_ t:Double,_ upright:CGAffineTransform,_ size:CGSize)->(warp:CGAffineTransform,spot:CGPoint)? {
        guard let f = follow(id) else {return nil}
        let whole = CGRect(origin:.zero,size:size).applying(upright),k = g.motion.lens.width/size.width,big = CGAffineTransform(scaleX:k,y:k),back = upright.inverted()
        func at(_ t:Double)->(CGAffineTransform,CGPoint) {
            let a = f.seen(t),p = CGPoint(x:a.x*whole.width,y:a.y*whole.height).applying(back)
            return (big.concatenating(g.move(t,at:p.applying(big))).concatenating(big.inverted()),p)
        }
        let warp = at(t).0;var x = 0.0,y = 0.0,n = 0.0
        for i in f.frame ? -8...8:0...0 {
            let s = t+Double(i)*0.1;guard i==0 || (s>=g.clip.start && s<=g.clip.end) else {continue}
            let (m,p) = at(g.shown(s)),q = p.applying(m).applying(upright),w = exp(-pow(Double(i)*0.1/0.35,2)/2)
            x += q.x*w;y += q.y*w;n += w
        }
        return (warp,CGPoint(x:x/n/whole.width,y:y/n/whole.height))
    }
}
