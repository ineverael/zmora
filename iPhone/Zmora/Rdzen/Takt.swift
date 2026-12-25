import Foundation
import AVFoundation

// A beat tapped by the user. With a path it is a moment of that sound's file, without one a moment of the film.
struct Tap:Codable,Equatable {
    static let most = 4000
    var t:Double
    var strong = false
    var path:String?
}
// Steady tempo, when there is no music file at all.
struct Metro:Codable,Equatable {
    var bpm = 120.0
    var from = 0.0          // the first strong beat
    var bar = 4
    var click = true        // heard in the preview, never in the finished film
    var valid:Bool {(40...240).contains(bpm) && from.isFinite && (0...3600).contains(from) && (1...12).contains(bar)}
    func beats(_ length:Double)->[Project.Mark] {
        let step = 60/bpm,first = Int((from/step).rounded(.down))
        return (0..<min(20000,max(0,Int(length/step)+2))).compactMap{k in
            let i = k-first,t = from+Double(i)*step
            return t>=(-0.0001) && t<length ? Project.Mark(t:max(0,t),strong:((i%bar)+bar)%bar==0):nil
        }
    }
    // A sound file with the clicks. The same settings give the same file.
    func sound(_ length:Double) throws->URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("ZmoraMetronom-\(Int((bpm*100).rounded()))-\(Int((from*1000).rounded()))-\(bar)-\(Int((length*1000).rounded())).caf")
        if FileManager.default.fileExists(atPath:u.path) {return u}
        let work = u.deletingLastPathComponent().appendingPathComponent(UUID().uuidString+".caf"),rate = 22050.0,format = AVAudioFormat(standardFormatWithSampleRate:rate,channels:1)!
        defer {try? FileManager.default.removeItem(at:work)}
        var file:AVAudioFile? = try AVAudioFile(forWriting:work,settings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:rate,AVNumberOfChannelsKey:1,AVLinearPCMBitDepthKey:16,
            AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false],commonFormat:.pcmFormatFloat32,interleaved:false)
        let all = beats(length),chunk = Int(rate*10),total = Int((length*rate).rounded(.up))
        for a in stride(from:0,to:total,by:chunk) {
            let n = min(chunk,total-a),b = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(n))!;b.frameLength = AVAudioFrameCount(n)
            let d = b.floatChannelData![0];for i in 0..<n {d[i] = 0}
            for m in all where m.t*rate<Double(a+n) && (m.t+0.05)*rate>Double(a) {
                let s = Int((m.t*rate).rounded()),hz = m.strong ? 1760.0:1175.0
                for i in max(s,a)..<max(max(s,a),min(s+Int(rate*0.05),a+n)) {
                    let x = Double(i-s)/rate;d[i-a] += Float((m.strong ? 0.5:0.3)*exp(-x*90)*sin(2 * .pi*hz*x))
                }
            }
            try file!.write(from:b)
        }
        file = nil
        if !FileManager.default.fileExists(atPath:u.path) {try FileManager.default.moveItem(at:work,to:u)}
        return u
    }
}
extension Tap {
    // Even beats nearest to the tapped ones. Nothing when they follow no steady tempo.
    static func even(_ all:[Tap])->(taps:[Tap],bpm:Double)? {
        let s = all.sorted{$0.t<$1.t}
        guard s.count>=4 else {return nil}
        let gaps = zip(s,s.dropFirst()).map{$1.t-$0.t}.sorted()
        var step = gaps[gaps.count/2]
        guard step>0.15 else {return nil}
        var from = s[0].t,places:[Int] = []
        for _ in 0..<4 {
            // Counted from the beat before, so a small error of the tempo does not add up.
            places = [0];for (a,b) in zip(s,s.dropFirst()) {places.append(places.last!+max(0,Int(((b.t-a.t)/step).rounded())))}
            let n = Double(s.count),mx = places.reduce(0.0){$0+Double($1)}/n,my = s.reduce(0){$0+$1.t}/n
            var up = 0.0,down = 0.0
            for (p,t) in zip(places,s) {up += (Double(p)-mx)*(t.t-my);down += (Double(p)-mx)*(Double(p)-mx)}
            guard down>0 else {return nil}
            step = up/down;from = my-step*mx
        }
        // Most taps have to be one beat apart, or any chance rhythm would fit some very quick tempo.
        guard step>0.15,gaps.filter({abs($0-step)<0.25*step}).count*2>gaps.count else {return nil}
        let off = zip(places,s).map{abs(from+Double($0)*step-$1.t)}.sorted()
        guard off[off.count/2]<0.25*step else {return nil}
        var out:[Tap] = []
        for (p,t) in zip(places,s) {
            var n = t;n.t = max(0,from+Double(p)*step)
            if let last = out.last,abs(last.t-n.t)<0.001 {out[out.count-1].strong = last.strong || n.strong} else {out.append(n)}
        }
        return (out,60/step)
    }
}
extension Project {
    // The sound that is tapped to: music lying under a moment, or the first one.
    func song(_ t:Double? = nil)->Layer? {
        let all = layers.filter{$0.kind == .audio && sort($0) == .muzyka}
        if let t,let l = all.first(where:{l in visible(l).map{t>=$0.0 && t<$0.0+$0.1.length} ?? false}) {return l}
        return all.min{origin($0)<origin($1)}
    }
    // Tapped beats at their places on the timeline.
    var tapped:[Mark] {
        var out:[Mark] = taps.filter{$0.path==nil && $0.t<length}.map{Mark(t:$0.t,strong:$0.strong)}
        for l in layers where l.kind == .audio {
            let mine = taps.filter{$0.path==l.clip.path};guard !mine.isEmpty,let (at,c) = visible(l) else {continue}
            out += mine.filter{$0.t>=c.start && $0.t<c.end}.map{Mark(t:at+c.moment(of:$0.t),strong:$0.strong)}
        }
        return out.sorted{$0.t<$1.t}
    }
    // Tapped beats and the steady tempo, for drawing and for cuts that jump to them.
    var rhythm:[Mark] {(tapped+(metro?.beats(length) ?? [])).sorted{$0.t<$1.t}}
    mutating func tap(_ t:Double,strong:Bool) {
        var new = Tap(t:max(0,t),strong:strong)
        if let l = song(t),let (at,c) = visible(l),t>=at,t<at+c.length {new.path = l.clip.path;new.t = c.source(at:t-at)}
        // Two taps closer than any music are one.
        if let i = taps.firstIndex(where:{$0.path==new.path && abs($0.t-new.t)<0.09}) {taps[i].strong = taps[i].strong || strong;return}
        guard taps.count<Tap.most else {return}
        taps.append(new);taps.sort{$0.t<$1.t}
    }
    // Aligns each sound's taps on its own. Says the tempo, or nothing when they were too uneven.
    mutating func evenTaps()->Double? {
        var bpm:Double?,out:[Tap] = []
        for (_,all) in Dictionary(grouping:taps,by:{$0.path ?? ""}) {
            if let e = Tap.even(all) {out += e.taps;bpm = e.bpm} else {out += all}
        }
        if bpm != nil {taps = out.sorted{$0.t<$1.t}}
        return bpm
    }
    // Which second of the song has to be set in Instagram, so that it fits the film.
    var songStart:Double? {
        guard let l = layers.filter({$0.guide}).min(by:{origin($0)<origin($1)}),let (at,c) = visible(l),at<0.05 else {return nil}
        return c.start
    }
}
