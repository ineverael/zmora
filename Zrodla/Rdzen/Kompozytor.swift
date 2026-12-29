import Foundation
import AVFoundation
import CoreImage
import IOSurface

final class Step:NSObject,AVVideoCompositionInstructionProtocol {
    struct Picture {
        let track:CMPersistentTrackID
        let later:[CMPersistentTrackID]     // more samples of the same clip for motion blur
        let clip:UUID
        let size:CGSize
        let transform:CGAffineTransform
        let start:Double                    // the whole clip on the timeline, for changes over its time
        let length:Double
        var pane:Pane?
        var under:[Picture] = []            // the clip that goes away in a dissolve
        var turn:Turn?
        enum Source {case sdr,hdr,raw}      // raw: numbers of a log recording, untouched by the system
        var source = Source.sdr
        var ghosts:[CMPersistentTrackID] = []   // earlier frames for the echo, the newest first
        var near:[CMPersistentTrackID] = []     // the recorded frame before and the one after, for taking noise out
        var calm = false                    // steadied already, in a file of its own
        var dense = 1                       // pictures made out of every recorded one
        struct Turn {let kind:Join.Kind;let start:Double;let length:Double}
        var all:[CMPersistentTrackID] {tracks+ghosts+near+under.flatMap{$0.tracks+$0.ghosts+$0.near}}
        var tracks:[CMPersistentTrackID] {[track]+later}
    }
    let timeRange:CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let requiredSourceTrackIDs:[NSValue]?
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    let pictures:[Picture]              // from the bottom
    var picture:Picture {pictures[pictures.count-1]}
    let grades:GradeTable
    let preview:Bool
    let cpu:Bool
    var white:Double {grades.hdr ? Light.white:1}
    init(_ range:CMTimeRange,_ p:[Picture],_ g:GradeTable,preview:Bool,cpu:Bool) {
        timeRange = range;pictures = p;grades = g;self.preview = preview;self.cpu = cpu
        requiredSourceTrackIDs = p.flatMap{$0.all}.map{NSNumber(value:$0)}
    }
}
// One picture path for preview, scopes and export.
class Renderer:NSObject,AVVideoCompositing {
    // Values stay in Rec.709 code space. Core Image must not convert them.
    private static let raw:[CIContextOption:Any] = [.workingColorSpace:NSNull(),.outputColorSpace:NSNull(),.cacheIntermediates:false]
    static let gpu = CIContext(options:raw)
    static let software = CIContext(options:raw.merging([.useSoftwareRenderer:true]){$1})
    private let queue = DispatchQueue(label:"Zmora.obraz",qos:.userInteractive)
    private let lock = NSLock()
    private var generation = 0
    var deep:Bool {false}
    // Frames come as recorded, and only the ones that are drawn get their colours converted.
    var native:Bool {Conform.on}
    private var kind:[String:Any] {[kCVPixelBufferPixelFormatTypeKey as String:deep ? kCVPixelFormatType_64RGBAHalf:kCVPixelFormatType_32BGRA,
        kCVPixelBufferMetalCompatibilityKey as String:true]}
    var sourcePixelBufferAttributes:[String:Any]? {native ? [kCVPixelBufferPixelFormatTypeKey as String:Conform.formats,kCVPixelBufferMetalCompatibilityKey as String:true]:(rich ? [kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_64RGBAHalf,kCVPixelBufferMetalCompatibilityKey as String:true]:kind)}
    var supportsWideColorSourceFrames:Bool {Conform.on}
    var supportsHDRSourceFrames:Bool {Conform.on}
    var canConformColorOfSourceFrames:Bool {Conform.on}
    private let conform = Conform(),fine = Conform()
    // Clips counted exactly need frames whose numbers are not cut at white, also in the preview.
    var rich:Bool {deep}
    var requiredPixelBufferAttributesForRenderContext:[String:Any] {kind}
    func renderContextChanged(_ c:AVVideoCompositionRenderContext) {}
    func cancelAllPendingVideoCompositionRequests() {lock.lock();generation += 1;lock.unlock()}
    // Frames in the colours of the film. The ones of a clip counted exactly keep their real numbers.
    private func converted(_ request:AVAsynchronousVideoCompositionRequest,_ step:Step)->[CMPersistentTrackID:CVPixelBuffer] {
        var exact = Set<CMPersistentTrackID>(),all = Set<CMPersistentTrackID>(),out:[CMPersistentTrackID:CVPixelBuffer] = [:]
        for p in step.pictures {
            all.formUnion(p.all)
            for q in [p]+p.under where step.grades.exact(q.clip) {exact.formUnion(q.tracks);exact.formUnion(q.ghosts);exact.formUnion(q.near)}
        }
        for id in all {
            guard let b = request.sourceFrame(byTrackID:id) else {continue}
            let real = rich || exact.contains(id);out[id] = (real ? fine:conform).frame(b,hdr:step.grades.hdr,deep:real)
        }
        return out
    }
    func startRequest(_ request:AVAsynchronousVideoCompositionRequest) {
        lock.lock();let mine = generation;lock.unlock()
        queue.async {
            self.lock.lock();let stale = mine != self.generation;self.lock.unlock()
            if stale {request.finishCancelledRequest();return}
            autoreleasepool {
                guard let step = request.videoCompositionInstruction as? Step,let out = request.renderContext.newPixelBuffer() else {
                    request.finish(with:Failure.message(tr("Nie można przygotować klatki.")));return
                }
                let frame = CGRect(origin:.zero,size:request.renderContext.size),now = request.compositionTime.seconds
                var ready:[CMPersistentTrackID:CVPixelBuffer] = [:]
                if self.native {ready = self.converted(request,step)}
                // The moment is written on the frame that is drawn, so after its colours have been converted.
                func pick(_ id:CMPersistentTrackID)->CVPixelBuffer? {let b = request.sourceFrame(byTrackID:id);return Reel.mark(self.native ? ready[id]:b,step.grades.reel?.source(id,now,shown:b.flatMap(Reel.shown)))}
                if let s = step.grades.coming(now) {ShowArt(show:s,frame:frame.size,white:step.white,hdr:step.grades.hdr,cpu:step.cpu).warm()}
                let image = Renderer.compose(step,frame,at:now,pick)
                if step.cpu {
                    // The write lock tells a separate graphics card that memory has changed.
                    CVPixelBufferLockBaseAddress(out,[])
                    Renderer.software.render(image,toBitmap:CVPixelBufferGetBaseAddress(out)!,rowBytes:CVPixelBufferGetBytesPerRow(out),
                                             bounds:frame,format:self.deep ? .RGBAh:.BGRA8,colorSpace:nil)
                    CVPixelBufferUnlockBaseAddress(out,[])
                } else {Renderer.gpu.render(image,to:out,bounds:frame,colorSpace:nil)}
                // Black bars are not a part of the picture's colours.
                if step.preview {Scopes.shared.offer(step.grades.bars(request.compositionTime.seconds).isEmpty ? image:Renderer.compose(step,frame,at:now,bars:false,pick),frame)}
                request.finish(withComposedVideoFrame:out)
            }
        }
    }
    // Frames of one clip for one finished frame.
    struct Feed {
        var now:[CVPixelBuffer],ghosts:[CVPixelBuffer] = [],near:(CVPixelBuffer?,CVPixelBuffer?) = (nil,nil)
        init(_ all:[CVPixelBuffer]) {now = all}
        init(_ p:Step.Picture,_ source:(CMPersistentTrackID)->CVPixelBuffer?) {now = p.tracks.compactMap(source);ghosts = p.ghosts.compactMap(source)
            guard p.near.count==2,let b = source(p.track) else {return}
            // When decoding is late, or time stands still, a neighbour may be the very same frame. It would only look like less noise.
            func other(_ id:CMPersistentTrackID)->CVPixelBuffer? {source(id).flatMap{n in if let x = Reel.moment(n),let y = Reel.moment(b),abs(x-y)<0.002 {return nil};return n}}
            near = (other(p.near[0]),other(p.near[1]))
        }
        // Tells one decoded frame from another, also when its memory is used again.
        var stamp:Int {
            var h = Hasher()
            for b in now.prefix(1) {if let s = CVPixelBufferGetIOSurface(b)?.takeUnretainedValue() {h.combine(IOSurfaceGetID(s));h.combine(IOSurfaceGetSeed(s))} else {h.combine(UnsafeRawPointer(Unmanaged.passUnretained(b).toOpaque()))}}
            return h.finalize()
        }
    }
    // Drawn at once. The processor's renderer loses a third of an enlarged picture when a few soft shapes meet in one work.
    private static func settled(_ i:CIImage)->CIImage {
        let r = i.extent.integral,w = Int(r.width),h = Int(r.height);guard w>0,h>0,!r.isInfinite else {return i}
        var d = Data(count:w*h*8)
        d.withUnsafeMutableBytes{software.render(i,toBitmap:$0.baseAddress!,rowBytes:w*8,bounds:r,format:.RGBAh,colorSpace:nil)}
        return CIImage(bitmapData:d,bytesPerRow:w*8,size:r.size,format:.RGBAh,colorSpace:nil).transformed(by:CGAffineTransform(translationX:r.minX,y:r.minY))
    }
    // Where the upright picture lies in the frame, from the top left corner.
    static func place(_ p:Step.Picture,_ frame:CGRect,_ f:Framing)->CGRect {
        let r = CGRect(origin:.zero,size:p.size).applying(p.transform)
        return f.place(CGSize(width:abs(r.width),height:abs(r.height)),frame.size)
    }
    // Every pane is a small film of its own, so blur, vignette and masks cannot leave it.
    static func compose(_ step:Step,_ frame:CGRect,at t:Double,bars:Bool = true,_ source:(CMPersistentTrackID)->CVPixelBuffer?)->CIImage {
        var out:CIImage?
        for p in step.pictures {
            let buffers = Feed(p,source)
            guard var pane = p.pane else {
                if p.turn != nil {out = turned(solid(buffers,p,step,frame,at:t),p,step,frame,at:t,source)}
                else if step.grades.spot(p.clip)==nil {out = draw(buffers,p,step,frame,at:t)}
                else {out = put(buffers,p,step,frame,at:t).composited(over:out ?? CIImage(color:CIColor(red:0,green:0,blue:0)).cropped(to:frame))}
                continue
            }
            // The film may be rendered smaller or larger than 1080. The line keeps its share.
            pane.gap *= min(frame.width,frame.height)/1080
            let r = pane.rect(frame.size),f = pane.full(frame.size)
            func low(_ r:CGRect)->CGRect {CGRect(x:r.minX,y:frame.height-r.maxY,width:r.width,height:r.height)}
            let picture = put(buffers,p,step,CGRect(origin:.zero,size:r.size),at:t).transformed(by:CGAffineTransform(translationX:r.minX,y:frame.height-r.maxY))
            let below = out ?? CIImage(color:CIColor(red:0,green:0,blue:0)).cropped(to:frame)
            let c = pane.white ? step.white:0
            out = picture.composited(over:pane.gap>0 ? CIImage(color:CIColor(red:c,green:c,blue:c)).cropped(to:low(f)).composited(over:below):below)
        }
        var done = out ?? CIImage(color:CIColor(red:0,green:0,blue:0)).cropped(to:frame)
        if bars {done = Renderer.bars(done,step.grades.cover(t,frame.height),frame)}
        let scene = done,titles = step.grades.titles(t)
        var front:CIImage?
        if titles.contains(where:{$0.title.behind}) {
            var h = Hasher();h.combine(step.grades.revision);h.combine(bars);for p in step.pictures {h.combine(Feed(p,source).stamp)}
            front = People.shared.mask(scene,frame,clip:nil,at:t,fine:!step.preview,cpu:step.cpu,part:1,stamp:h.finalize())
        }
        for x in titles.filter({$0.title.behind})+titles.filter({!$0.title.behind}) {if let i = TitleArt.shared.image(x.title,frame.size,clear:bars ? x.clear:0,first:x.letters(t)) {
            let k = step.white,art = k==1 ? i:i.applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:k,y:0,z:0,w:0),"inputGVector":CIVector(x:0,y:k,z:0,w:0),"inputBVector":CIVector(x:0,y:0,z:k,w:0)])
            let on = TitleArt.fade(x.moved(art,t,frame.size),x.strength(t)).composited(over:done).cropped(to:frame)
            if x.title.behind,let front {done = done.applyingFilter("CIBlendWithRedMask",parameters:["inputBackgroundImage":on,"inputMaskImage":front]).cropped(to:frame)} else {done = on}
        }}
        return done
    }
    private static func turned(_ image:CIImage,_ p:Step.Picture,_ step:Step,_ frame:CGRect,at t:Double,_ source:(CMPersistentTrackID)->CVPixelBuffer?)->CIImage {
        guard let turn = p.turn else {return image}
        let k = min(1,max(0,(t-turn.start)/turn.length))
        func mix(_ a:CIImage,_ b:CIImage,_ k:Double)->CIImage {a.applyingFilter("CIDissolveTransition",parameters:["inputTargetImage":b,"inputTime":k]).cropped(to:frame)}
        if turn.kind.crosses {
            guard let old = p.under.first else {return image}
            if turn.kind != .dissolve {return TrickArt.pass(turn.kind,solid(Feed(old,source),old,step,frame,at:t),image,k,frame,step.white,seed:Int((turn.start*10).rounded()))}
            return mix(solid(Feed(old,source),old,step,frame,at:t),image,k)
        }
        let c = turn.kind == .white ? step.white:0
        return mix(image,CIImage(color:CIColor(red:c,green:c,blue:c)).cropped(to:frame),1-abs(2*k-1))
    }
    // The picture where the user put it, with nothing around it. Made at its final size, so an enlarged one stays as sharp as its recording.
    private static func put(_ buffers:Feed,_ p:Step.Picture,_ step:Step,_ frame:CGRect,at t:Double)->CIImage {
        guard let s = step.grades.spot(p.clip) else {return draw(buffers,p,step,frame,at:t)}
        let big = CGRect(x:0,y:0,width:frame.width*s.scale,height:frame.height*s.scale)
        // Core Image measures from the bottom and turns the other way.
        let move = CGAffineTransform(translationX:-big.midX,y:-big.midY).concatenating(CGAffineTransform(scaleX:s.mirror ? -1:1,y:1))
            .concatenating(CGAffineTransform(rotationAngle:-s.turn*Double.pi/180)).concatenating(CGAffineTransform(translationX:frame.midX+s.x*frame.width,y:frame.midY-s.y*frame.height))
        let i = draw(buffers,p,step,big,at:t,clear:true).transformed(by:move)
        return (s.opacity<1 ? i.applyingFilter("CIColorMatrix",parameters:["inputAVector":CIVector(x:0,y:0,z:0,w:s.opacity)]):i).cropped(to:frame)
    }
    private static func solid(_ buffers:Feed,_ p:Step.Picture,_ step:Step,_ frame:CGRect,at t:Double)->CIImage {
        put(buffers,p,step,frame,at:t).composited(over:CIImage(color:CIColor(red:0,green:0,blue:0)).cropped(to:frame))
    }
    static func compose(_ buffer:CVPixelBuffer?,_ step:Step,_ frame:CGRect)->CIImage {compose(buffer.map{[$0]} ?? [],step,frame,at:step.picture.start)}
    // One buffer for every sample of motion blur, all of the same size.
    static func compose(_ buffers:[CVPixelBuffer],_ step:Step,_ frame:CGRect,at t:Double)->CIImage {draw(Feed(buffers),step.picture,step,frame,at:t)}
    private static func draw(_ buffers:Feed,_ p:Step.Picture,_ step:Step,_ frame:CGRect,at t:Double,clear:Bool = false)->CIImage {
        let black = CIImage(color:CIColor(red:0,green:0,blue:0)).cropped(to:frame)
        let part = (t-p.start)/p.length,glide = step.grades.glide(p.clip)
        // With a gyroscope every frame is put right first, for the moment in which it was recorded. All the rest sees a calm recording.
        func moment(_ b:CVPixelBuffer?,_ g:Glide)->Double {g.shown(b.flatMap(Reel.moment) ?? g.clip.source(at:min(1,max(0,part))*g.clip.length),dense:p.dense)}
        let compare = step.preview ? step.grades.compare : .graded,power = compare == .original ? Quiet.Power():step.grades.quiet(p.clip,part)
        // Noise goes first, from the frame as it was recorded.
        func calm(_ b:CVPixelBuffer,_ power:Quiet.Power,_ near:(CVPixelBuffer?,CVPixelBuffer?) = (nil,nil))->CIImage {
            let i = power.none ? CIImage(cvPixelBuffer:b,options:[.colorSpace:NSNull()]):Quiet.frame(b,near,power,size:p.size,preview:step.preview,cpu:step.cpu);if p.calm {return i};return glide.map{$0.draw(i,moment(b,$0),cpu:step.cpu)} ?? i
        }
        // A group of photos is drawn from the photos themselves and goes on like any other picture.
        let group = step.grades.show(p.clip,t-p.start).map{s,at in ShowArt(show:s,frame:frame.size,white:step.white,hdr:step.grades.hdr,cpu:step.cpu).draw(at)}
        let sources = buffers.now.enumerated().map{calm($1,power,$0==0 ? buffers.near:(nil,nil))}
        guard let source = sources.first else {return clear ? CIImage.empty():black}
        let e = source.extent
        let rect = CGRect(origin:.zero,size:p.size).applying(p.transform)
        let still = step.grades.steady(p.clip,part,p.size)
        // The same movement for the upright picture, from its top left corner.
        let upright = p.transform.concatenating(CGAffineTransform(translationX:-rect.minX,y:-rect.minY)),swing = glide.flatMap{step.grades.swing($0,p.clip,moment(buffers.now.first,$0),upright,p.size)},warp = (still ?? swing?.warp).map{upright.inverted().concatenating($0).concatenating(upright)}
        let rush = step.grades.rush(p.clip,part,warp:warp,CGSize(width:abs(rect.width),height:abs(rect.height)))
        let shown = group != nil ? CGRect(origin:.zero,size:frame.size):place(p,frame,step.grades.framing(p.clip,part,CGSize(width:abs(rect.width),height:abs(rect.height)),frame.size,warp:warp,spot:swing?.spot)),factor = shown.width/rect.width
        // Track transforms use a top-left origin, Core Image a bottom-left one.
        let fit = CGAffineTransform(scaleX:p.size.width/e.width,y:p.size.height/e.height)
            .concatenating(CGAffineTransform(a:1,b:0,c:0,d:-1,tx:0,ty:p.size.height))
            .concatenating(still ?? .identity)
            .concatenating(p.transform)
            .concatenating(CGAffineTransform(a:factor,b:0,c:0,d:factor,tx:shown.midX-factor*rect.midX,ty:shown.midY-factor*rect.midY))
            .concatenating(CGAffineTransform(a:1,b:0,c:0,d:-1,tx:0,ty:frame.height))
        // A steadied picture sticks out of its place. What sticks out is cut off, as if it had never been recorded.
        let whole = group != nil ? CGRect(origin:.zero,size:frame.size):still==nil ? CGRect(x:0,y:0,width:e.width,height:e.height).applying(fit):CGRect(x:shown.minX,y:frame.height-shown.maxY,width:shown.width,height:shown.height)
        let edge = whole.integral.intersection(rush.map{$0.reach(shown,frame)} ?? frame)
        func laid(_ i:CIImage)->CIImage {(fit.isIdentity ? i:i.clampedToExtent().transformed(by:fit)).cropped(to:edge)}
        var placed = group ?? Blend.mean(sources.map(laid))
        let tricks = compare == .graded ? step.grades.tricks(p.clip,t-p.start):[]
        if let echo = tricks.first(where:{$0.kind == .echo}),!buffers.ghosts.isEmpty {
            // Older frames lie deeper and show through the newer ones.
            let old = buffers.ghosts.reversed().map{laid(calm($0,power))}
            placed = TrickArt.mix(old.dropFirst().reduce(old[0]){TrickArt.mix($0,$1,0.55)},placed,1-0.62*echo.power).cropped(to:edge)
        }
        func finish(_ i:CIImage)->CIImage {rush.map{$0.draw(i,shown,frame)} ?? i}
        var image = finish(placed)
        let look = compare == .original ? GradeTable.Look():step.grades.look(p.clip,part,p.source)
        if step.preview,let q = step.grades.asked(p.clip) {
            // The middle of the picked place lies on a whole pixel.
            let at = CGPoint(x:(shown.minX+q.x*shown.width).rounded(.down),y:(frame.height-shown.minY-q.y*shown.height).rounded(.down)),n = 7
            var v = [Float](repeating:0,count:n*n*4)
            (step.cpu ? Renderer.software:Renderer.gpu).render(placed,toBitmap:&v,rowBytes:n*16,bounds:CGRect(x:at.x-3,y:at.y-3,width:CGFloat(n),height:CGFloat(n)),format:.RGBAf,colorSpace:nil)
            let all = stride(from:0,to:v.count,by:4).filter{v[$0+3]>0.5}.map{SIMD3(Double(v[$0]),Double(v[$0+1]),Double(v[$0+2]))}
            // The light goes first, so whoever asks has both when it is done.
            q.light?(step.grades.lights(p.clip,p.source,all));q.done(step.grades.eyes(p.clip,p.source,all))
        }
        // In a preview cut in half the left side is the recording, with its noise.
        func halves(_ right:CIImage)->CIImage {
            // The quiet picture may be smaller than the recording.
            func rough(_ i:CIImage)->CIImage {laid(i.extent.size==e.size ? i:i.clampedToExtent().transformed(by:CGAffineTransform(scaleX:e.width/i.extent.width,y:e.height/i.extent.height)).cropped(to:e))}
            let left = CGRect(x:0,y:0,width:frame.midX-1,height:frame.height),was = power.none || group != nil ? placed:Blend.mean(buffers.now.map{calm($0,Quiet.Power())}.map(rough))
            return finish(was).cropped(to:left).composited(over:right.cropped(to:CGRect(x:frame.midX+1,y:0,width:frame.width,height:frame.height)))
        }
        if look.empty,!power.none,compare == .split {image = halves(image)}
        if !look.empty {
            func one(_ i:CIImage,_ cube:Data?)->CIImage {cube.map{i.applyingFilter("CIColorCube",parameters:["inputCubeDimension":Grader.size,"inputCubeData":$0])} ?? i}
            // With exact brightness a cube takes and gives real numbers.
            func exact(_ i:CIImage,_ p:GradeTable.Paint)->CIImage {
                func one(_ s:CIImage?)->CIImage {s.map{Open.paint(i,$0,cpu:step.cpu)} ?? i}
                if p.second==nil && p.part==0 {return one(p.sheets.0)}
                return one(p.sheets.0).applyingFilter("CIDissolveTransition",parameters:["inputTargetImage":one(p.sheets.1),"inputTime":p.part])
            }
            func colour(_ i:CIImage,_ p:GradeTable.Paint)->CIImage {
                look.exact ? exact(i,p):p.second==nil && p.part==0 ? one(i,p.first):one(i,p.first).applyingFilter("CIDissolveTransition",parameters:["inputTargetImage":one(i,p.second),"inputTime":p.part])
            }
            func polished(_ i:CIImage)->CIImage {
                let seen = shown.intersection(CGRect(origin:.zero,size:frame.size))
                let r = CGRect(x:seen.minX,y:frame.height-seen.maxY,width:seen.width,height:seen.height),e = look.effects.empty ? i:look.effects.draw(i,r,t,white:step.white)
                return look.polish.empty ? e:look.polish.draw(e,r,t)
            }
            func turned(_ i:CIImage)->CIImage {
                let s = CIVector(x:1,y:-1,z:0,w:0);return i.applyingFilter("CIColorPolynomial",parameters:["inputRedCoefficients":s,"inputGreenCoefficients":s,"inputBlueCoefficients":s])
            }
            // What is found ahead is kept. The mask goes the same way as its frame, so it stays on its thing in a steadied picture.
            func laidMask(_ mask:(Clip,Double)->CIImage?)->CIImage? {
                if group==nil,let face = step.grades.face(p.clip) {
                    let all = buffers.now.compactMap{b->CIImage? in
                        let at = Reel.moment(b) ?? face.source(at:min(1,max(0,part))*face.length)
                        guard let m = mask(face,at) else {return nil}
                        let up = upright.concatenating(CGAffineTransform(a:1,b:0,c:0,d:-1,tx:0,ty:abs(rect.height)))        // from the recorded picture to the upright one, both as Core Image measures
                        let down = CGAffineTransform(a:p.size.width/e.width,b:0,c:0,d:-p.size.height/e.height,tx:0,ty:p.size.height).concatenating(up).inverted()
                        let i = m.clampedToExtent().transformed(by:CGAffineTransform(scaleX:abs(rect.width)/m.extent.width,y:abs(rect.height)/m.extent.height).concatenating(down)).cropped(to:e)
                        return laid(glide.map{$0.draw(i,moment(b,$0),cpu:step.cpu)} ?? i)
                    }
                    if all.count==buffers.now.count {return Blend.mean(all)}
                }
                return nil
            }
            func person()->CIImage? {
                if let m = laidMask({Silhouettes.shared.mask($0.path,$1)}) {return m}
                // The preview never waits for it. A single measured frame may.
                guard !step.preview else {return nil}
                let seen = CGRect(x:shown.minX,y:frame.height-shown.maxY,width:shown.width,height:shown.height).intersection(CGRect(origin:.zero,size:frame.size))
                return People.shared.mask(placed,seen,clip:p.clip,at:t,fine:false,cpu:step.cpu,part:2,stamp:buffers.stamp)
            }
            func found(_ q:Quest)->CIImage? {
                if let m = laidMask({FoundShelf.shared.mask(q,$0.path,$1)}) {return m}
                guard !step.preview,group==nil,let face = step.grades.face(p.clip) else {return nil}
                // An object is known only in the frame in which it was clicked.
                var q = q;let at = buffers.now.first.flatMap(Reel.moment) ?? face.source(at:min(1,max(0,part))*face.length)
                if q.kind == .object {guard let c = q.clicks.first(where:{abs($0.t-at)<0.045}) else {return nil};q.clicks = [c]}
                let r = CGRect(x:shown.minX,y:frame.height-shown.maxY,width:shown.width,height:shown.height)
                let i = placed.clampedToExtent().cropped(to:r).transformed(by:CGAffineTransform(translationX:-r.minX,y:-r.minY))
                return (try? FoundMaker.look(i,r.size,q,depth:q.kind == .depth ? DepthShelf.shared.model():nil))?.transformed(by:CGAffineTransform(translationX:r.minX,y:r.minY)).cropped(to:edge)
            }
            func shape(_ a:Area,_ tone:Data?)->CIImage? {
                if a.drawn {
                    // A shape on an object goes with it. Others keep their place on the screen.
                    guard a.moving,let warp else {return a.image(shown,frame)}
                    let down = CGAffineTransform(a:factor,b:0,c:0,d:-factor,tx:shown.minX,ty:frame.height-shown.minY)
                    return a.image(shown,frame).transformed(by:down.inverted().concatenating(warp).concatenating(down))
                }
                func raw()->CIImage? {
                    switch a.kind {
                    case .colour:return one(placed,tone)
                    case .person:return person()
                    case .depth:return found(.depth).flatMap{a.band?.image($0,cpu:step.cpu)}
                    default:return a.quest.flatMap(found)
                    }
                }
                guard var i = raw() else {return nil}
                if let b = a.blur,b>0 {i = i.clampedToExtent().applyingGaussianBlur(sigma:b*0.03*min(shown.width,shown.height)).cropped(to:edge)}
                return a.invert ? turned(i):i
            }
            func mask(_ x:GradeTable.Place)->CIImage? {
                var k = -1
                let m = x.mask.image{a in k += 1;return shape(a,x.tones[k])}?.cropped(to:edge)
                return step.cpu && look.free ? m.map(Renderer.settled):m
            }
            func scaled(_ i:CIImage,_ k:Double)->CIImage {i.applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:k,y:0,z:0,w:0),"inputGVector":CIVector(x:0,y:k,z:0,w:0),"inputBVector":CIVector(x:0,y:0,z:k,w:0)])}
            // White balance first, then the camera's jumps of brightness and the haze. The picture comes out folded, so nothing bright is lost.
            func clean(_ i:CIImage)->CIImage {
                let hdr = step.grades.hdr
                return clear(look.head.empty ? (hdr ? i:scaled(i,Grader.Fold.white)):colour(i,look.head))
            }
            func clear(_ i:CIImage)->CIImage {
                let hdr = step.grades.hdr;var c = i
                if let k = step.grades.even(p.clip) {c = Lamp.draw(c,k.gain(buffers.now.first.flatMap(Reel.moment) ?? k.clip.source(at:min(1,max(0,part))*k.clip.length)),k.kind(p.source,hdr:hdr),open:look.exact,cpu:step.cpu)}
                let all = CGRect(x:shown.minX,y:frame.height-shown.maxY,width:shown.width,height:shown.height).intersection(CGRect(origin:.zero,size:frame.size))
                return Clearing.draw(c.cropped(to:edge),look.haze,all,white:hdr ? Light.white:(look.exact ? 1:Grader.Fold.white),open:look.exact,cpu:step.cpu)
            }
            // The row as the user put it. Every place and the haze work on what the steps before them made.
            func row()->CIImage {
                let flat = step.grades.hdr || look.exact;var g = placed,begun = false
                func enter() {if !begun,!flat {g = scaled(g,Grader.Fold.white)};begun = true}
                for act in look.acts {
                    switch act {
                    case .paint(let p,let last):
                        // A cube folds the picture and opens it again by itself.
                        if !p.empty {g = colour(g,p);begun = true} else if !last {enter()} else if begun,!flat {g = scaled(g,1/Grader.Fold.white).applyingFilter("CIColorClamp")}
                    case .clean:enter();g = clear(g)
                    case .place(let x):enter();if let m = mask(x) {g = colour(g,x.paint).applyingFilter("CIBlendWithRedMask",parameters:["inputBackgroundImage":g,"inputMaskImage":m])}
                    }
                }
                return look.exact ? g.applyingFilter("CIColorClamp"):g
            }
            var graded:CIImage
            if !look.acts.isEmpty {graded = row()} else {
            let ready = look.clean && !look.early,start = ready ? clean(placed):placed
            graded = look.base.empty ? (look.wide && !ready && !look.early ? scaled(start,Grader.Fold.white):start):colour(start,look.base)
            for x in look.masks {
                guard let m = mask(x) else {continue}
                graded = colour(graded,x.paint).applyingFilter("CIBlendWithRedMask",parameters:["inputBackgroundImage":graded,"inputMaskImage":m])
            }
            if look.early {graded = clean(graded)}
            graded = look.whole.empty && look.wide ? scaled(graded,1/Grader.Fold.white).applyingFilter("CIColorClamp"):colour(graded,look.whole)
            }
            // Without the mask, or without the file of the picture, the recorded sky stays.
            if let s = look.sky,group==nil,let m = found(.sky) {
                let up = CGSize(width:abs(rect.width),height:abs(rect.height)),hdr = step.grades.hdr
                if let fresh = laidMask({c,at in SkyArt.laid(s.new,up,PrepShelf.shared.drift(c)?.move(s.new.at,at,up) ?? .identity,hdr:hdr,cpu:step.cpu)}) {
                    let sky = s.paint.empty ? fresh:colour(fresh,s.paint).cropped(to:edge)
                    graded = SkyArt.join(graded.cropped(to:edge),step.cpu ? Renderer.settled(sky):sky,step.cpu ? Renderer.settled(m):m,s.new,side:min(shown.width,shown.height),edge:edge,cpu:step.cpu)
                }
            }
            graded = polished(finish(graded))
            if let x = look.shown {
                // The place under the spotlight stays as it is, the rest goes grey and dark.
                let m = mask(x) ?? CIImage(color:CIColor(red:0,green:0,blue:0)).cropped(to:edge),v = CIVector(x:0.2126*0.4,y:0.7152*0.4,z:0.0722*0.4,w:0)
                graded = look.plain ? m:graded.applyingFilter("CIBlendWithRedMask",parameters:["inputBackgroundImage":graded.applyingFilter("CIColorMatrix",parameters:["inputRVector":v,"inputGVector":v,"inputBVector":v]),"inputMaskImage":m])
            }
            if compare == .split {
                image = halves(graded)
            } else {image = graded}
        }
        if !tricks.isEmpty {
            let seen = CGRect(x:shown.minX,y:frame.height-shown.maxY,width:shown.width,height:shown.height).intersection(CGRect(origin:.zero,size:frame.size)),plain = placed
            var h = Hasher();for v in [fit.a,fit.b,fit.c,fit.d,fit.tx,fit.ty] {h.combine(v)};h.combine(buffers.stamp);if let g = glide {h.combine("\(g.clip.steady) \(String(describing:g.clip.gyro))")}
            let stamp = h.finalize()
            image = TrickArt.draw(image,tricks,TrickArt.Scene(seen:seen,t:t,white:step.white,cpu:step.cpu){People.shared.mask(plain,seen,clip:p.clip,at:t,fine:!step.preview,cpu:step.cpu,stamp:stamp)})
        }
        return clear ? image.cropped(to:whole.integral.intersection(frame)):image.cropped(to:frame).composited(over:black)
    }
}
// For watching live. Turning every frame of a fast 4K recording into red, green and blue takes the system longer than decoding it, and most of them are never shown.
class LiveRenderer:Renderer {override var native:Bool {true}}
// A preview in which some frames cannot be converted here, and a clip is counted exactly.
final class RichRenderer:Renderer {override var rich:Bool {true}}
// The same picture with half floats, so 10-bit films keep their fine steps. Only for export.
final class DeepRenderer:Renderer {override var deep:Bool {true}}
struct ScopeData:Equatable {
    static let bins = 128, columns = 160, rows = 100
    var histogram = [[Float]](repeating:[Float](repeating:0,count:bins),count:3)
    var wave = [Float](repeating:0,count:columns*rows)   // row 0 is black level
    var picture:Chart.Picture?                           // a chart that is ready to be shown, in place of the two above
    init(_ p:Chart.Picture?) {picture = p}
    // Tightly packed RGBA rows.
    init(_ pixels:[UInt8],width:Int,height:Int) {
        guard width>0,height>0 else {return}
        for y in 0..<height {for x in 0..<width {
            let i = (y*width+x)*4
            for c in 0..<3 {histogram[c][Int(pixels[i+c])*ScopeData.bins/256] += 1}
            let luma = 0.2126*Float(pixels[i])+0.7152*Float(pixels[i+1])+0.0722*Float(pixels[i+2])
            let row = min(ScopeData.rows-1,Int((luma/255*Float(ScopeData.rows-1)).rounded()))
            wave[row*ScopeData.columns+x*ScopeData.columns/width] += 1
        }}
        let top = max(1,histogram.map{$0.dropFirst().dropLast().max() ?? 0}.max() ?? 1)
        for c in 0..<3 {histogram[c] = histogram[c].map{min(1,$0/top)}}
        let tall = Float(height)*Float(width)/Float(ScopeData.columns)
        wave = wave.map{min(1,$0/tall*8)}
    }
}
// Scopes read the finished preview frame, a few times a second and only while visible.
final class Scopes:@unchecked Sendable {
    static let shared = Scopes()
    private let lock = NSLock()
    private var last = Date.distantPast
    private var handler:((ScopeData)->Void)?
    private var owner:ObjectIdentifier?
    private var kind = 0
    // Which chart is on screen: the histogram and the waveform, 2 a parade, 3 a vectorscope. Only that one is worked out.
    var chart:Int {get {lock.lock();defer{lock.unlock()};return kind} set {lock.lock();kind = newValue;last = .distantPast;lock.unlock()}}
    func listen(_ who:AnyObject,_ h:@escaping (ScopeData)->Void) {
        lock.lock();owner = ObjectIdentifier(who);handler = h;last = .distantPast;lock.unlock()
    }
    // A closing panel must not silence the one that replaced it.
    func leave(_ who:AnyObject) {
        lock.lock();if owner==ObjectIdentifier(who) {owner = nil;handler = nil};lock.unlock()
    }
    var active:Bool {lock.lock();defer{lock.unlock()};return handler != nil}
    func offer(_ image:CIImage,_ frame:CGRect) {
        lock.lock()
        guard let handler,Date().timeIntervalSince(last)>0.08 else {lock.unlock();return}
        last = Date();let kind = kind;lock.unlock()
        handler(Scopes.measure(image,frame,chart:kind))
    }
    static func measure(_ image:CIImage,_ frame:CGRect,context:CIContext = Renderer.gpu,chart:Int = 0)->ScopeData {
        let w = 320, h = 180
        var pixels = [UInt8](repeating:0,count:w*h*4)
        let small = image.transformed(by:CGAffineTransform(scaleX:Double(w)/frame.width,y:Double(h)/frame.height))
        context.render(small,toBitmap:&pixels,rowBytes:w*4,bounds:CGRect(x:0,y:0,width:w,height:h),format:.RGBA8,colorSpace:nil)
        if chart>1 {return ScopeData(Chart.draw(chart,pixels,width:w,height:h))}
        return ScopeData(pixels,width:w,height:h)
    }
}
