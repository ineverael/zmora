import SwiftUI
import PhotosUI
import AVFoundation
import UniformTypeIdentifiers

// Photos. The engine turns each into a film that stands still, and here they come from the library, move a little and mix with films.
struct PickedPhoto:Transferable {
    let url:URL
    static var transferRepresentation:some TransferRepresentation {
        FileRepresentation(importedContentType:.image) {got in
            let to = URL.temporaryDirectory.appendingPathComponent(Picked.name(got.file));try FileManager.default.copyItem(at:got.file,to:to)
            return PickedPhoto(url:to)
        }
    }
}
extension PhotosPickerItem {
    var isPhoto:Bool {!supportedContentTypes.contains{$0.conforms(to:.movie)} && supportedContentTypes.contains{$0.conforms(to:.image) || $0.conforms(to:.livePhoto)}}
    var isLive:Bool {supportedContentTypes.contains{$0.conforms(to:.livePhoto)}}
    // The photo as a film for the timeline. The copy of the photo itself is not needed later.
    func photo() async throws->URL {
        guard let got = try await loadTransferable(type:PickedPhoto.self) else {throw Failure.message(tr("Nie udało się pobrać zdjęcia."))}
        defer {try? FileManager.default.removeItem(at:got.url)}
        try Task.checkCancellation()
        return try await Still.make(got.url,in:Shelf.films)
    }
    // The short film that a Live Photo carries.
    func living() async throws->URL? {
        guard let live = try await loadTransferable(type:PHLivePhoto.self),let film = PHAssetResource.assetResources(for:live).first(where:{$0.type == .pairedVideo}) else {return nil}
        try FileManager.default.createDirectory(at:Shelf.films,withIntermediateDirectories:true)
        let to = Shelf.films.appendingPathComponent(Picked.name(URL(fileURLWithPath:film.originalFilename)));let o = PHAssetResourceRequestOptions();o.isNetworkAccessAllowed = true
        do {try await PHAssetResourceManager.default().writeData(for:film,toFile:to,options:o)} catch {try? FileManager.default.removeItem(at:to);throw error}
        return to
    }
}

extension Still {
    // What matters in a photo: its size, and where the person or the main thing is.
    struct Sight {let size:CGSize,middle:CGPoint}
    @MainActor static var known:[String:Sight] = [:]
    static func look(_ path:String) async->Take? {
        if let t = Seen.get(path)?.first {return t}
        let g = AVAssetImageGenerator(asset:AVURLAsset(url:URL(fileURLWithPath:path)));g.maximumSize = CGSize(width:960,height:960)
        guard let i = try? await g.image(at:time(middle)).image else {return nil}
        let f = await Task.detached(priority:.userInitiated) {Focus.find(i)}.value
        var t = Take();t.to = span;t.sharp = 1;t.light = 0.5;t.score = 60;t.people = f?.people ?? 0;t.middle = f?.middle
        Seen.put(path,[t]);return t
    }
    @discardableResult static func meet(_ path:String) async->Sight? {
        if let s = await known[path] {return s}
        guard let size = try? await MediaCache.shared.get(path).upright else {return nil}
        let s = Sight(size:size,middle:await look(path)?.middle ?? CGPoint(x:0.5,y:0.45));await MainActor.run {known[path] = s};return s
    }
    // One picture of a film, made into a photo that carries on where the film stopped.
    static func freeze(_ path:String,_ t:Double) async throws->String {
        let key = path+"|"+String(format:"%.2f",t)
        if let old = await frozen[key],FileManager.default.fileExists(atPath:old) {return old}
        let g = AVAssetImageGenerator(asset:AVURLAsset(url:URL(fileURLWithPath:path)));g.appliesPreferredTrackTransform = true
        g.requestedTimeToleranceBefore = time(0.05);g.requestedTimeToleranceAfter = time(0.05)
        let i = try await g.image(at:time(t)).image,u = URL.temporaryDirectory.appendingPathComponent("Kadr-"+UUID().uuidString.prefix(8)+".png")
        guard let to = CGImageDestinationCreateWithURL(u as CFURL,UTType.png.identifier as CFString,1,nil) else {throw Failure.message(tr("Nie udało się zatrzymać filmu."))}
        CGImageDestinationAddImage(to,i,nil);guard CGImageDestinationFinalize(to) else {throw Failure.message(tr("Nie udało się zatrzymać filmu."))}
        defer {try? FileManager.default.removeItem(at:u)}
        let out = try await make(u,in:Shelf.films).path;await MainActor.run {frozen[key] = out};return out
    }
    @MainActor private static var frozen:[String:String] = [:]
}

// A slow movement over a photo.
enum Drift:String,CaseIterable {
    case none = "Bez ruchu",closer = "Bliżej",away = "Dalej",left = "W lewo",right = "W prawo",up = "W górę",down = "W dół"
    var title:String {self == .away ? tr("Dalej",en:"Farther"):trName(rawValue)}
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
    func drifting(_ f:Format)->(Drift,Double) {
        guard let b = ends[f.rawValue] else {return (.none,Drift.usual)}
        let a = framing(f),p = max(0.02,max(a.zoom,b.zoom)-1)
        if b.zoom>a.zoom+0.004 {return (.closer,p)};if b.zoom<a.zoom-0.004 {return (.away,p)}
        return (abs(b.x-a.x)>=abs(b.y-a.y) ? b.x>a.x ? .right:.left:b.y>a.y ? .down:.up,p)
    }
}
extension Montage {
    func meetPhotos() async {for c in project.library where c.still {await Still.meet(c.path)}}
    // A photo put on the timeline by hand moves a little too.
    func moving(_ c:Clip,_ n:Int,_ f:Format)->Clip {
        guard c.still,let s = Still.known[c.path] else {return c}
        var c = c;c.drift(Drift.next(n,s,f.size),Drift.power(c.length),s,Slot(format:f,pane:nil));return c
    }
    // Every shape of the film has its own frames, so in a new one the photos get their movement again.
    func reshape(_ f:Format) {
        change {p in
            p.format = f;var n = 0
            for i in p.clips.indices where p.clips[i].still {if p.clips[i].frames[f.rawValue]==nil,p.clips[i].ends[f.rawValue]==nil {p.clips[i] = moving(p.clips[i],n,f)};n += 1}
        }
    }
    func drift(_ d:Drift,_ power:Double,all:Bool = false) {
        guard let i = pick else {return}
        let f = project.format,fit:Framing.Fit = project.clips[i].framing(f).fills(f.size) ? .fill:.whole
        change(resume:true) {p in for k in p.clips.indices where k==i || (all && p.clips[k].still) {if let s = Still.known[p.clips[k].path] {p.clips[k].drift(d,power,s,Slot(format:f,pane:nil),fit)}}}
    }
    func liveDrift(_ d:Drift,_ power:Double) {
        guard let i = pick,let s = Still.known[project.clips[i].path] else {return}
        let f = project.format,fit:Framing.Fit = project.clips[i].framing(f).fills(f.size) ? .fill:.whole
        liveEdit {$0.drift(d,power,s,Slot(format:f,pane:nil),fit)}
    }
    // Different movements on all photos, one after another.
    func driftAll() {
        let f = project.format
        change(resume:true) {p in var n = 0;for i in p.clips.indices where p.clips[i].still && p.clips[i].show==nil {p.clips[i] = moving(p.clips[i],n,f);n += 1}}
    }
    func hold(_ s:Double) {guard let id = chosen else {return};change(resume:true) {try $0.showStill(id,for:s)}}
}
extension Montage {
    func group(_ k:Show.Kind) {guard let i = pick else {return};change(resume:true) {$0.clips[i].show?.kind = k}}
}
struct StillPanel:View {
    @ObservedObject var m:Montage
    let clip:Clip
    var body:some View {
        if let s = clip.show {
            Choice(all:[.stack,.burst,.grid].map{($0,$0.title)},now:s.kind) {m.group($0)}
            Choice(all:[Show.Kind.prints,.nest,.strip].map{($0,$0.title)},now:s.kind) {m.group($0)}
            Dial(name:"Czas",value:min(15,clip.length),range:0.3...15,usual:Still.length,text:seconds) {m.hold($0)}
        } else {single}
    }
    @ViewBuilder private var single:some View {
        let (d,p) = clip.drifting(m.project.format)
        Choice(all:[Drift.none,.closer,.away].map{($0,$0.title)},now:d) {x in m.drift(x,p)}
        Choice(all:[Drift.left,.right,.up,.down].map{($0,$0.title)},now:d) {x in m.drift(x,p)}
        if d != .none {Dial(name:"Siła ruchu",value:p,range:0.02...0.6,usual:Drift.usual,text:percent,live:{m.liveDrift(d,$0)}) {m.drift(d,$0)}}
        Dial(name:"Czas",value:min(15,clip.length),range:0.3...15,usual:Still.length,text:seconds) {m.hold($0)}
        Button(tr("Różny ruch na wszystkich zdjęciach")) {m.driftAll()}.buttonStyle(Key(height:32)).disabled(m.project.clips.filter{$0.still && $0.show==nil}.count<2)
    }
}
