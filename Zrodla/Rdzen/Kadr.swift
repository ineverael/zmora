import Foundation
import AVFoundation
import Vision

// Shape of the finished film.
enum Format:String,Codable,CaseIterable {
    case wide = "16:9",tall = "9:16",portrait = "4:5",square = "1:1"
    var size:CGSize {
        switch self {
        case .wide:return CGSize(width:1920,height:1080)
        case .tall:return CGSize(width:1080,height:1920)
        case .portrait:return CGSize(width:1080,height:1350)
        case .square:return CGSize(width:1080,height:1080)
        }
    }
    var title:String {
        switch self {
        case .wide:return tr("16:9 • poziomo")
        case .tall:return tr("9:16 • telefon")
        case .portrait:return tr("4:5 • post")
        case .square:return tr("1:1 • kwadrat")
        }
    }
}
// How one clip sits in one format. Every format remembers its own, so the wide and the phone version live in one project.
struct Framing:Codable,Hashable {
    enum Fit:String,Codable {case auto,fill,whole}
    var fit = Fit.auto      // auto: whole picture in a wide film, filled frame in the others
    var zoom = 1.0          // 1...4
    var x = 0.5             // which part shows when the picture is larger than the frame: 0 left or top, 1 right or bottom
    var y = 0.5
    var valid:Bool {(1...4).contains(zoom) && (0...1).contains(x) && (0...1).contains(y)}
    func fills(_ frame:CGSize)->Bool {fit == .fill || (fit == .auto && frame.width<=frame.height*1.2)}
    // Place of the whole picture against the frame, from the top left corner.
    func place(_ picture:CGSize,_ frame:CGSize)->CGRect {
        let a:Double = frame.width/picture.width,b:Double = frame.height/picture.height
        let k:Double = (fills(frame) ? max(a,b) : min(a,b))*zoom
        let w:Double = picture.width*k,h:Double = picture.height*k
        func start(_ long:Double,_ room:Double,_ part:Double)->Double {long>room+0.01 ? (room-long)*part : (room-long)/2}
        return CGRect(x:start(w,frame.width,x),y:start(h,frame.height,y),width:w,height:h)
    }
    // The part of the picture that stays visible, in parts of the picture.
    func seen(_ picture:CGSize,_ frame:CGSize)->CGRect {
        let r = place(picture,frame),v = r.intersection(CGRect(origin:.zero,size:frame))
        return CGRect(x:(v.minX-r.minX)/r.width,y:(v.minY-r.minY)/r.height,width:v.width/r.width,height:v.height/r.height)
    }
    // The same size, moved so that a point of the picture comes as near the middle as it can.
    func centred(_ p:CGPoint,_ picture:CGSize,_ frame:CGSize)->Framing {
        let r = place(picture,frame)
        func part(_ c:Double,_ long:Double,_ room:Double)->Double {long>room+0.01 ? min(1,max(0,(c*long-room/2)/(long-room))) : 0.5}
        var f = self
        f.x = part(p.x,r.width,frame.width);f.y = part(p.y,r.height,frame.height);return f
    }
}
extension Media {
    var upright:CGSize {let r = CGRect(origin:.zero,size:size).applying(transform);return CGSize(width:abs(r.width),height:abs(r.height))}
}
// A frame that moves over the time of its clip, for example a slow approach. The fit stays, because it cannot change smoothly.
extension Framing {
    static func standard(_ key:String)->Framing {key.contains("|") ? Framing(fit:.fill):Framing()}
    static func mix(_ a:Framing,_ b:Framing,_ k:Double)->Framing {
        let k = min(1,max(0,k))
        // Equal steps of size look even only when each one multiplies.
        return Framing(fit:a.fit,zoom:min(4,max(1,a.zoom*pow(b.zoom/a.zoom,k))),x:a.x+(b.x-a.x)*k,y:a.y+(b.y-a.y)*k)
    }
}
extension Clip {
    func framing(_ key:String,at part:Double)->Framing {
        let a = frames[key] ?? Framing.standard(key)
        return ends[key].map{Framing.mix(a,$0,part)} ?? a
    }
    func framingEnd(_ s:Slot)->Framing? {ends[s.key]}
    mutating func setFramingEnd(_ v:Framing?,_ s:Slot) {ends[s.key] = v}
}
// Finds people, or else what draws the eye. Everything happens on this computer.
enum Focus {
    struct Found {let middle:CGPoint;let people:Int}
    static func find(_ image:CGImage)->Found? {find(VNImageRequestHandler(cgImage:image,options:[:]))}
    static func find(_ h:VNImageRequestHandler)->Found? {
        let people = VNDetectHumanRectanglesRequest(),faces = VNDetectFaceRectanglesRequest(),eye = VNGenerateAttentionBasedSaliencyImageRequest()
        people.upperBodyOnly = true
        try? h.perform([people,faces])
        let bodies = (people.results ?? []).filter{$0.confidence>0.5}.map{$0.boundingBox},heads = (faces.results ?? []).filter{$0.confidence>0.5}.map{$0.boundingBox}
        let found = bodies.isEmpty ? heads:bodies
        if !found.isEmpty {return Found(middle:middle(found),people:max(bodies.count,heads.count))}
        try? h.perform([eye])
        return (eye.results?.first?.pixelBuffer).flatMap(peak).map{Found(middle:$0,people:0)}
    }
    // In a photo the face comes first: the middle of a whole figure can leave the head outside the frame.
    static func photo(_ image:CGImage)->Found? {
        let h = VNImageRequestHandler(cgImage:image,options:[:]),faces = VNDetectFaceRectanglesRequest();try? h.perform([faces])
        let all = (faces.results ?? []).filter{$0.confidence>0.5}.map{$0.boundingBox},most = all.map{$0.width*$0.height}.max() ?? 0
        // Strangers far behind do not move the frame.
        let near = all.filter{$0.width*$0.height>=most*0.15};guard let first = near.first else {return find(h)}
        let r = near.dropFirst().reduce(first){$0.union($1)};return Found(middle:CGPoint(x:r.midX,y:1-r.midY),people:near.count)
    }
    // Middle of the hottest part of the attention map. Its rows run from the top.
    private static func peak(_ b:CVPixelBuffer)->CGPoint? {
        CVPixelBufferLockBaseAddress(b,.readOnly);defer {CVPixelBufferUnlockBaseAddress(b,.readOnly)}
        guard CVPixelBufferGetPixelFormatType(b)==kCVPixelFormatType_OneComponent32Float,let base = CVPixelBufferGetBaseAddress(b) else {return nil}
        let w = CVPixelBufferGetWidth(b),h = CVPixelBufferGetHeight(b),row = CVPixelBufferGetBytesPerRow(b)
        func at(_ x:Int,_ y:Int)->Double {Double((base+y*row).assumingMemoryBound(to:Float.self)[x])}
        var top = 0.0
        for y in 0..<h {for x in 0..<w {top = max(top,at(x,y))}}
        guard top>0.2 else {return nil}
        var sx = 0.0,sy = 0.0,sum = 0.0
        for y in 0..<h {for x in 0..<w {
            let v = at(x,y)
            if v>top*0.7 {sx += (Double(x)+0.5)*v;sy += (Double(y)+0.5)*v;sum += v}
        }}
        return CGPoint(x:sx/sum/Double(w),y:sy/sum/Double(h))
    }
    // Larger things weigh more. Vision measures from the bottom.
    private static func middle(_ all:[CGRect])->CGPoint {
        var x = 0.0,y = 0.0,sum = 0.0
        for r in all {let k:Double = r.width*r.height;x += r.midX*k;y += r.midY*k;sum += k}
        return CGPoint(x:x/max(sum,1e-9),y:1-y/max(sum,1e-9))
    }
    static func middle(of c:Clip) async throws->CGPoint? {
        let m = try await MediaCache.shared.get(c.path)
        let g = AVAssetImageGenerator(asset:m.asset)
        g.appliesPreferredTrackTransform = true;g.maximumSize = CGSize(width:640,height:640)
        g.requestedTimeToleranceBefore = time(0.1);g.requestedTimeToleranceAfter = time(0.1)
        var all:[Found] = []
        for k in 0..<5 {
            try Task.checkCancellation()
            let t = c.start+c.span*(Double(k)+0.5)/5
            if let i = try? g.copyCGImage(at:time(t),actualTime:nil),let f = find(i) {all.append(f)}
        }
        // Frames with people decide, when there are any.
        let best = all.contains{$0.people>0} ? all.filter{$0.people>0}:all
        guard !best.isEmpty else {return nil}
        func mid(_ v:[Double])->Double {let s = v.sorted();return s[s.count/2]}
        return CGPoint(x:mid(best.map{$0.middle.x}),y:mid(best.map{$0.middle.y}))
    }
}
