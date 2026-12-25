import AVFoundation
import CoreGraphics

// Does a recording look like a log one? Only a hint for a person, nothing is ever switched on by it.
enum Flat {
    // Deep black, bright white and colours of a few frames, as 0...1.
    struct Signs {var black = 1.0,white = 0.0,colour = 0.0
        // Fog looks alike, so this can be wrong.
        var log:Bool {black>0.055 && white<0.86 && white-black>0.08 && colour<0.2}
    }
    static func signs(_ all:[[UInt8]])->Signs {
        var s = Signs()
        for px in all {
            var y:[Double] = [],c = 0.0;y.reserveCapacity(px.count/4)
            for i in stride(from:0,to:px.count-3,by:4) {
                let r = Double(px[i])/255,g = Double(px[i+1])/255,b = Double(px[i+2])/255
                y.append(0.2126*r+0.7152*g+0.0722*b);c += max(r,g,b)-min(r,g,b)
            }
            guard !y.isEmpty else {continue}
            y.sort();s.black = min(s.black,y[y.count/100]);s.white = max(s.white,y[y.count*99/100]);s.colour = max(s.colour,c/Double(y.count))
        }
        return s
    }
    private actor Known {var all:[String:Bool] = [:];func get(_ p:String)->Bool? {all[p]};func put(_ p:String,_ v:Bool){all[p] = v}}
    private static let known = Known()
    static func looks(_ path:String,media:MediaCache = .shared) async->Bool {
        guard let m = try? await media.get(path),m.ten,!m.hdr else {return false}
        if m.log {return true}
        if let k = await known.get(path) {return k}
        let g = AVAssetImageGenerator(asset:m.asset);g.maximumSize = CGSize(width:160,height:160);g.appliesPreferredTrackTransform = true
        g.requestedTimeToleranceBefore = time(1);g.requestedTimeToleranceAfter = time(1)
        let long = m.range.duration.seconds,start = m.range.start.seconds
        let frames:[[UInt8]] = [0.15,0.5,0.85].compactMap{part in
            guard let i = try? g.copyCGImage(at:time(start+long*part),actualTime:nil) else {return nil}
            var p = [UInt8](repeating:0,count:i.width*i.height*4)
            guard let ctx = CGContext(data:&p,width:i.width,height:i.height,bitsPerComponent:8,bytesPerRow:i.width*4,space:i.colorSpace ?? CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else {return nil}
            ctx.draw(i,in:CGRect(x:0,y:0,width:i.width,height:i.height));return p
        }
        let v = !frames.isEmpty && signs(frames).log
        await known.put(path,v);return v
    }
}
extension Project {
    // What the numbers of a recording mean, on every clip of the same film or on chosen ones. Nothing else changes.
    mutating func read(_ from:Grade,_ which:(Clip)->Bool)->Int {
        var n = 0
        func one(_ c:inout Clip) {
            guard which(c),c.grade.profile != from.profile || c.grade.inputLut != from.inputLut else {return}
            c.grade.profile = from.profile;c.grade.inputLut = from.inputLut
            if c.gradeEnd != nil {c.gradeEnd!.profile = from.profile;c.gradeEnd!.inputLut = from.inputLut}
            n += 1
        }
        for i in clips.indices {one(&clips[i])}
        for i in layers.indices where layers[i].kind == .video {one(&layers[i].clip)}
        return n
    }
}
