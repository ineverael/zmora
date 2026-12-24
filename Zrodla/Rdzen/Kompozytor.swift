import Foundation
import AVFoundation
import CoreImage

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
        struct Turn {let kind:Join.Kind;let start:Double;let length:Double}
        var all:[CMPersistentTrackID] {tracks+under.flatMap{$0.tracks}}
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
    private var kind:[String:Any] {[kCVPixelBufferPixelFormatTypeKey as String:deep ? kCVPixelFormatType_64RGBAHalf:kCVPixelFormatType_32BGRA,
        kCVPixelBufferMetalCompatibilityKey as String:true]}
    var sourcePixelBufferAttributes:[String:Any]? {kind}
    var requiredPixelBufferAttributesForRenderContext:[String:Any] {kind}
    func renderContextChanged(_ c:AVVideoCompositionRenderContext) {}
    func cancelAllPendingVideoCompositionRequests() {lock.lock();generation += 1;lock.unlock()}
    func startRequest(_ request:AVAsynchronousVideoCompositionRequest) {
        lock.lock();let mine = generation;lock.unlock()
        queue.async {
            self.lock.lock();let stale = mine != self.generation;self.lock.unlock()
            if stale {request.finishCancelledRequest();return}
            autoreleasepool {
                guard let step = request.videoCompositionInstruction as? Step,let out = request.renderContext.newPixelBuffer() else {
                    request.finish(with:Failure.message(tr("Nie można przygotować klatki.")));return
                }
                let frame = CGRect(origin:.zero,size:request.renderContext.size)
                let image = Renderer.compose(step,frame,at:request.compositionTime.seconds){request.sourceFrame(byTrackID:$0)}
                if step.cpu {
                    // The write lock tells a separate graphics card that memory has changed.
                    CVPixelBufferLockBaseAddress(out,[])
                    Renderer.software.render(image,toBitmap:CVPixelBufferGetBaseAddress(out)!,rowBytes:CVPixelBufferGetBytesPerRow(out),
                                             bounds:frame,format:self.deep ? .RGBAh:.BGRA8,colorSpace:nil)
                    CVPixelBufferUnlockBaseAddress(out,[])
                } else {Renderer.gpu.render(image,to:out,bounds:frame,colorSpace:nil)}
                // Black bars are not a part of the picture's colours.
                if step.preview {Scopes.shared.offer(step.grades.bars(request.compositionTime.seconds).isEmpty ? image:Renderer.compose(step,frame,at:request.compositionTime.seconds,bars:false){request.sourceFrame(byTrackID:$0)},frame)}
                request.finish(withComposedVideoFrame:out)
            }
        }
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
            let buffers = p.tracks.compactMap(source)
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
        for x in step.grades.titles(t) {if let i = TitleArt.shared.image(x.title,frame.size,clear:bars ? x.clear:0) {
            let k = step.white,art = k==1 ? i:i.applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:k,y:0,z:0,w:0),"inputGVector":CIVector(x:0,y:k,z:0,w:0),"inputBVector":CIVector(x:0,y:0,z:k,w:0)])
            done = TitleArt.fade(art,x.strength(t)).composited(over:done).cropped(to:frame)
        }}
        return done
    }
    private static func turned(_ image:CIImage,_ p:Step.Picture,_ step:Step,_ frame:CGRect,at t:Double,_ source:(CMPersistentTrackID)->CVPixelBuffer?)->CIImage {
        guard let turn = p.turn else {return image}
        let k = min(1,max(0,(t-turn.start)/turn.length))
        func mix(_ a:CIImage,_ b:CIImage,_ k:Double)->CIImage {a.applyingFilter("CIDissolveTransition",parameters:["inputTargetImage":b,"inputTime":k]).cropped(to:frame)}
        if turn.kind == .dissolve {
            guard let old = p.under.first else {return image}
            return mix(solid(old.tracks.compactMap(source),old,step,frame,at:t),image,k)
        }
        let c = turn.kind == .white ? step.white:0
        return mix(image,CIImage(color:CIColor(red:c,green:c,blue:c)).cropped(to:frame),1-abs(2*k-1))
    }
    // The picture where the user put it, with nothing around it. Made at its final size, so an enlarged one stays as sharp as its recording.
    private static func put(_ buffers:[CVPixelBuffer],_ p:Step.Picture,_ step:Step,_ frame:CGRect,at t:Double)->CIImage {
        guard let s = step.grades.spot(p.clip) else {return draw(buffers,p,step,frame,at:t)}
        let big = CGRect(x:0,y:0,width:frame.width*s.scale,height:frame.height*s.scale)
        // Core Image measures from the bottom and turns the other way.
        let move = CGAffineTransform(translationX:-big.midX,y:-big.midY).concatenating(CGAffineTransform(scaleX:s.mirror ? -1:1,y:1))
            .concatenating(CGAffineTransform(rotationAngle:-s.turn*Double.pi/180)).concatenating(CGAffineTransform(translationX:frame.midX+s.x*frame.width,y:frame.midY-s.y*frame.height))
        let i = draw(buffers,p,step,big,at:t,clear:true).transformed(by:move)
        return (s.opacity<1 ? i.applyingFilter("CIColorMatrix",parameters:["inputAVector":CIVector(x:0,y:0,z:0,w:s.opacity)]):i).cropped(to:frame)
    }
    private static func solid(_ buffers:[CVPixelBuffer],_ p:Step.Picture,_ step:Step,_ frame:CGRect,at t:Double)->CIImage {
        put(buffers,p,step,frame,at:t).composited(over:CIImage(color:CIColor(red:0,green:0,blue:0)).cropped(to:frame))
    }
    static func compose(_ buffer:CVPixelBuffer?,_ step:Step,_ frame:CGRect)->CIImage {compose(buffer.map{[$0]} ?? [],step,frame,at:step.picture.start)}
    // One buffer for every sample of motion blur, all of the same size.
    static func compose(_ buffers:[CVPixelBuffer],_ step:Step,_ frame:CGRect,at t:Double)->CIImage {draw(buffers,step.picture,step,frame,at:t)}
    private static func draw(_ buffers:[CVPixelBuffer],_ p:Step.Picture,_ step:Step,_ frame:CGRect,at t:Double,clear:Bool = false)->CIImage {
        let black = CIImage(color:CIColor(red:0,green:0,blue:0)).cropped(to:frame)
        let sources = buffers.map{CIImage(cvPixelBuffer:$0,options:[.colorSpace:NSNull()])}
        guard let source = sources.first else {return clear ? CIImage.empty():black}
        let e = source.extent
        let rect = CGRect(origin:.zero,size:p.size).applying(p.transform)
        let part = (t-p.start)/p.length
        let still = step.grades.steady(p.clip,part,p.size)
        // The same movement for the upright picture, from its top left corner.
        let upright = p.transform.concatenating(CGAffineTransform(translationX:-rect.minX,y:-rect.minY)),warp = still.map{upright.inverted().concatenating($0).concatenating(upright)}
        let rush = step.grades.rush(p.clip,part,warp:warp,CGSize(width:abs(rect.width),height:abs(rect.height)))
        let shown = place(p,frame,step.grades.framing(p.clip,part,CGSize(width:abs(rect.width),height:abs(rect.height)),frame.size,warp:warp)),factor = shown.width/rect.width
        // Track transforms use a top-left origin, Core Image a bottom-left one.
        let fit = CGAffineTransform(scaleX:p.size.width/e.width,y:p.size.height/e.height)
            .concatenating(CGAffineTransform(a:1,b:0,c:0,d:-1,tx:0,ty:p.size.height))
            .concatenating(still ?? .identity)
            .concatenating(p.transform)
            .concatenating(CGAffineTransform(a:factor,b:0,c:0,d:factor,tx:shown.midX-factor*rect.midX,ty:shown.midY-factor*rect.midY))
            .concatenating(CGAffineTransform(a:1,b:0,c:0,d:-1,tx:0,ty:frame.height))
        // A steadied picture sticks out of its place. What sticks out is cut off, as if it had never been recorded.
        let whole = still==nil ? CGRect(x:0,y:0,width:e.width,height:e.height).applying(fit):CGRect(x:shown.minX,y:frame.height-shown.maxY,width:shown.width,height:shown.height)
        let edge = whole.integral.intersection(rush.map{$0.reach(shown,frame)} ?? frame)
        let placed = Blend.mean(sources.map{(fit.isIdentity ? $0 : $0.clampedToExtent().transformed(by:fit)).cropped(to:edge)})
        func finish(_ i:CIImage)->CIImage {rush.map{$0.draw(i,shown,frame)} ?? i}
        let compare = step.preview ? step.grades.compare : .graded
        var image = finish(placed)
        let look = compare == .original ? GradeTable.Look():step.grades.look(p.clip,part,p.source)
        if !look.empty {
            func one(_ i:CIImage,_ cube:Data?)->CIImage {cube.map{i.applyingFilter("CIColorCube",parameters:["inputCubeDimension":Grader.size,"inputCubeData":$0])} ?? i}
            func colour(_ i:CIImage,_ p:GradeTable.Paint)->CIImage {
                p.second==nil && p.part==0 ? one(i,p.first):one(i,p.first).applyingFilter("CIDissolveTransition",parameters:["inputTargetImage":one(i,p.second),"inputTime":p.part])
            }
            func polished(_ i:CIImage)->CIImage {
                let seen = shown.intersection(CGRect(origin:.zero,size:frame.size))
                let r = CGRect(x:seen.minX,y:frame.height-seen.maxY,width:seen.width,height:seen.height),e = look.effects.empty ? i:look.effects.draw(i,r,t,white:step.white)
                return look.polish.empty ? e:look.polish.draw(e,r,t)
            }
            // A mask on an object goes with it. Others keep their place on the screen.
            func mask(_ m:Mask)->CIImage {
                guard m.follow==true,let warp else {return m.image(shown,frame)}
                let down = CGAffineTransform(a:factor,b:0,c:0,d:-factor,tx:shown.minX,ty:frame.height-shown.minY)
                return m.image(shown,frame).transformed(by:down.inverted().concatenating(warp).concatenating(down))
            }
            var graded = look.base.empty ? placed:colour(placed,look.base)
            for (m,paint) in look.masks {
                graded = colour(graded,paint).applyingFilter("CIBlendWithRedMask",parameters:["inputBackgroundImage":graded,"inputMaskImage":mask(m).cropped(to:edge)])
            }
            graded = polished(finish(colour(graded,look.whole)))
            if compare == .split {
                let left = CGRect(x:0,y:0,width:frame.midX-1,height:frame.height)
                image = finish(placed).cropped(to:left).composited(over:graded.cropped(to:CGRect(x:frame.midX+1,y:0,width:frame.width,height:frame.height)))
            } else {image = graded}
        }
        return clear ? image.cropped(to:whole.integral.intersection(frame)):image.cropped(to:frame).composited(over:black)
    }
}
// The same picture with half floats, so 10-bit films keep their fine steps. Only for export.
final class DeepRenderer:Renderer {override var deep:Bool {true}}
struct ScopeData:Equatable {
    static let bins = 128, columns = 160, rows = 100
    var histogram = [[Float]](repeating:[Float](repeating:0,count:bins),count:3)
    var wave = [Float](repeating:0,count:columns*rows)   // row 0 is black level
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
        last = Date();lock.unlock()
        handler(Scopes.measure(image,frame))
    }
    static func measure(_ image:CIImage,_ frame:CGRect,context:CIContext = Renderer.gpu)->ScopeData {
        let w = 320, h = 180
        var pixels = [UInt8](repeating:0,count:w*h*4)
        let small = image.transformed(by:CGAffineTransform(scaleX:Double(w)/frame.width,y:Double(h)/frame.height))
        context.render(small,toBitmap:&pixels,rowBytes:w*4,bounds:CGRect(x:0,y:0,width:w,height:h),format:.RGBA8,colorSpace:nil)
        return ScopeData(pixels,width:w,height:h)
    }
}
