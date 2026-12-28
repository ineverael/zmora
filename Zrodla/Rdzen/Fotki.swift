import Foundation
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

// Photos that move a little, and films that stop.
extension Still {
    // What matters in a photo: its size, and where the person or the main thing is.
    struct Sight {let size:CGSize,middle:CGPoint}
    @MainActor static var known:[String:Sight] = [:]
    static func look(_ path:String) async->Take? {
        if let t = Seen.get(path)?.first {return t}
        let g = AVAssetImageGenerator(asset:AVURLAsset(url:URL(fileURLWithPath:path)));g.maximumSize = CGSize(width:960,height:960)
        guard let i = try? await g.image(at:time(middle)).image else {return nil}
        let f = await Task.detached(priority:.userInitiated) {Focus.photo(i)}.value
        var t = Take();t.to = span;t.sharp = 1;t.light = 0.5;t.score = 60;t.people = f?.people ?? 0;t.middle = f?.middle
        Seen.put(path,[t]);return t
    }
    @discardableResult static func meet(_ path:String) async->Sight? {
        if let s = await known[path] {return s}
        guard let size = try? await MediaCache.shared.get(path).upright else {return nil}
        let s = Sight(size:size,middle:await look(path)?.middle ?? CGPoint(x:0.5,y:0.45));await keep(path,s);return s
    }
    // One picture of a film, made into a photo that carries on where the film stopped.
    static func freeze(_ path:String,_ t:Double,in folder:URL) async throws->String {
        let key = path+"|"+(MediaCache.stamp(path) ?? "")+"|"+String(format:"%.3f",t)
        if let old = await frozen[key],FileManager.default.fileExists(atPath:old) {return old}
        let g = AVAssetImageGenerator(asset:AVURLAsset(url:URL(fileURLWithPath:path)));g.appliesPreferredTrackTransform = true
        g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
        let i = try await g.image(at:time(t)).image,u = URL.temporaryDirectory.appendingPathComponent("Kadr-"+UUID().uuidString.prefix(8)+".png")
        guard let to = CGImageDestinationCreateWithURL(u as CFURL,UTType.png.identifier as CFString,1,nil) else {throw Failure.message(tr("Nie udało się zatrzymać filmu."))}
        CGImageDestinationAddImage(to,i,nil);guard CGImageDestinationFinalize(to) else {throw Failure.message(tr("Nie udało się zatrzymać filmu."))}
        defer {try? FileManager.default.removeItem(at:u)}
        let out = try await make(u,in:folder).path;await freeze(key,is:out);return out
    }
    @MainActor private static var frozen:[String:String] = [:]
    @MainActor private static func keep(_ path:String,_ s:Sight) {known[path] = s}
    @MainActor private static func freeze(_ key:String,is path:String) {frozen[key] = path}
}

// A slow movement over a photo.
enum Drift:String,CaseIterable {
    case none = "Bez ruchu",closer = "Zbliżenie",away = "Oddalenie",left = "W lewo",right = "W prawo",up = "W górę",down = "W dół"
    static let usual = 0.14
    // From which frame to which. The person or the main thing stays inside as long as it can.
    func frames(_ power:Double,_ s:Still.Sight,_ frame:CGSize,_ fit:Framing.Fit = .fill)->(Framing,Framing?) {
        let p = max(0.02,min(1,power))
        func at(_ zoom:Double,_ dx:Double = 0,_ dy:Double = 0)->Framing {
            let f = Framing(fit:fit,zoom:zoom),r = f.place(s.size,frame),w = min(1,frame.width/r.width),h = min(1,frame.height/r.height),d = p*0.42
            func mid(_ c:Double,_ half:Double,_ part:Double)->Double {let m = abs(part)*d*half*2,a = half+m,b = 1-half-m;return (a<b ? min(b,max(a,c)):0.5)+part*d*half*2}
            return f.centred(CGPoint(x:mid(s.middle.x,w/2,dx),y:mid(s.middle.y,h/2,dy)),s.size,frame)
        }
        switch self {
        case .none:return (at(1),nil)
        case .closer:return (at(1),at(1+p))
        case .away:return (at(1+p),at(1))
        case .left:return (at(1+p,1),at(1+p,-1))
        case .right:return (at(1+p,-1),at(1+p,1))
        case .up:return (at(1+p,0,1),at(1+p,0,-1))
        case .down:return (at(1+p,0,-1),at(1+p,0,1))
        }
    }
    // Different for every next photo. The way to the side goes where the photo has more to show.
    static func next(_ n:Int,_ s:Still.Sight,_ frame:CGSize)->Drift {
        let wide = s.size.width/s.size.height>=frame.width/frame.height;return [.closer,wide ? .right:.up,.away,wide ? .left:.down][((n%4)+4)%4]
    }
    // Longer photos have time to go further.
    static func power(_ long:Double)->Double {min(0.24,0.08+0.025*long)}
}
extension Clip {
    mutating func drift(_ d:Drift,_ power:Double,_ s:Still.Sight,_ slot:Slot,_ fit:Framing.Fit = .fill) {let (a,b) = d.frames(power,s,slot.size,fit);frames[slot.key] = a;ends[slot.key] = b}
    func drifting(_ s:Slot)->(Drift,Double) {
        guard let b = ends[s.key] else {return (.none,Drift.usual)}
        let a = framing(s),p = max(0.02,max(a.zoom,b.zoom)-1)
        if b.zoom>a.zoom+0.004 {return (.closer,p)};if b.zoom<a.zoom-0.004 {return (.away,p)}
        return (abs(b.x-a.x)>=abs(b.y-a.y) ? b.x>a.x ? .right:.left:b.y>a.y ? .down:.up,p)
    }
}
extension Project {
    // Groups move in their own way.
    var stillCount:Int {(clips+layers.map{$0.clip}).filter{$0.still && $0.show==nil}.count}
    mutating func driftAll(_ known:[String:Still.Sight]) {
        var n = 0
        func move(_ c:inout Clip,_ slot:Slot) {
            guard c.still,c.show==nil,let v = known[c.path] else {return}
            c.drift(Drift.next(n,v,slot.size),Drift.power(c.length),v,slot,c.framing(slot).fills(slot.size) ? .fill:.whole);n += 1
        }
        for i in clips.indices {move(&clips[i],Slot(format:format,pane:nil))}
        for i in layers.indices where layers[i].kind == .video {move(&layers[i].clip,Slot(format:format,pane:layers[i].pane))}
    }
}
