import Foundation
import CoreImage
import Vision
import Accelerate

// Where people are in a finished picture, found on this computer by macOS. White is a person, black is the rest.
final class People:@unchecked Sendable {
    static let shared = People()
    private struct Key:Hashable {let clip:UUID?,t:Int,w:Int,h:Int,fine:Bool,cpu:Bool,part:Int,quick:Bool}
    private let lock = NSLock()
    private var made:[Key:CIImage] = [:],order:[Key] = [],last = Date.distantPast
    // `part` tells apart pictures of the same moment, such as the clip itself and the whole film.
    func mask(_ image:CIImage,_ area:CGRect,clip:UUID?,at t:Double,fine:Bool,cpu:Bool,part:Int = 0,stamp:Int = 0)->CIImage? {
        guard area.width>8,area.height>8,!area.isInfinite else {return nil}
        var h = Hasher();h.combine(part);h.combine(stamp);h.combine(Int(area.minX));h.combine(Int(area.minY))
        func key(_ quick:Bool)->Key {Key(clip:clip,t:Int((t*1000).rounded()),w:Int(area.width),h:Int(area.height),fine:fine,cpu:cpu,part:part,quick:quick)}
        let part = h.finalize()
        lock.lock()
        if let m = made[key(false)] ?? made[key(true)] {lock.unlock();return m}
        // While the film is played, a quicker and rougher search keeps up with it.
        let quick = !fine && Date().timeIntervalSince(last)<0.12
        lock.unlock()
        let k = key(quick)
        guard let m = People.find(image,area,fine:fine,cpu:cpu,quick:quick) else {return nil}
        lock.lock();defer {lock.unlock()}
        if made[k]==nil {order.append(k)};made[k] = m;last = Date()
        if order.count>6 {made[order.removeFirst()] = nil}
        return m
    }
    func forget() {lock.lock();made = [:];order = [];lock.unlock()}
    static func find(_ image:CIImage,_ area:CGRect,fine:Bool,cpu:Bool,quick:Bool = false)->CIImage? {
        // The picture is upright and cut to what is seen, so turned recordings need no care here.
        let k = min(1,(fine ? 1024:512)/max(area.width,area.height)),w = max(16,Int(area.width*k)),h = max(16,Int(area.height*k))
        var made:CVPixelBuffer?
        CVPixelBufferCreate(nil,w,h,kCVPixelFormatType_32BGRA,[kCVPixelBufferMetalCompatibilityKey:true,kCVPixelBufferIOSurfacePropertiesKey:[:] as CFDictionary] as CFDictionary,&made)
        guard let b = made else {return nil}
        let small = image.cropped(to:area).transformed(by:CGAffineTransform(translationX:-area.minX,y:-area.minY).concatenating(CGAffineTransform(scaleX:Double(w)/area.width,y:Double(h)/area.height)))
        let all = CGRect(x:0,y:0,width:w,height:h),full = small.composited(over:CIImage(color:.black).cropped(to:all))
        if cpu {
            // The processor renderer leaves such a buffer empty, so it draws into plain memory.
            CVPixelBufferLockBaseAddress(b,[]);defer {CVPixelBufferUnlockBaseAddress(b,[])}
            guard let to = CVPixelBufferGetBaseAddress(b) else {return nil}
            Renderer.software.render(full,toBitmap:to,rowBytes:CVPixelBufferGetBytesPerRow(b),bounds:all,format:.BGRA8,colorSpace:nil)
        } else {Renderer.gpu.render(full,to:b,bounds:all,colorSpace:nil)}
        let r = VNGeneratePersonSegmentationRequest();r.qualityLevel = fine ? .accurate:(quick ? .fast:.balanced);r.outputPixelFormat = kCVPixelFormatType_OneComponent8
        guard (try? VNImageRequestHandler(cvPixelBuffer:b,options:[:]).perform([r])) != nil,let out = r.results?.first?.pixelBuffer else {return nil}
        // Copied into an ordinary picture: one-channel buffers are not drawn by the processor renderer.
        CVPixelBufferLockBaseAddress(out,.readOnly);defer {CVPixelBufferUnlockBaseAddress(out,.readOnly)}
        let mw = CVPixelBufferGetWidth(out),mh = CVPixelBufferGetHeight(out),row = CVPixelBufferGetBytesPerRow(out)
        guard mw>0,mh>0,let base = CVPixelBufferGetBaseAddress(out) else {return nil}
        var p = Data(count:mw*mh*4)
        let copied = p.withUnsafeMutableBytes{(d:UnsafeMutableRawBufferPointer)->Bool in
            var one = vImage_Buffer(data:base,height:vImagePixelCount(mh),width:vImagePixelCount(mw),rowBytes:row),all = vImage_Buffer(data:d.baseAddress!,height:vImagePixelCount(mh),width:vImagePixelCount(mw),rowBytes:mw*4)
            return withUnsafePointer(to:&one){vImageConvert_Planar8toARGB8888($0,$0,$0,$0,&all,vImage_Flags(kvImageNoFlags))==kvImageNoError}
        }
        guard copied else {return nil}
        let raw = CIImage(bitmapData:p,bytesPerRow:mw*4,size:CGSize(width:mw,height:mh),format:.RGBA8,colorSpace:nil),e = raw.extent
        return raw.clampedToExtent().transformed(by:CGAffineTransform(scaleX:area.width/e.width,y:area.height/e.height).concatenating(CGAffineTransform(translationX:area.minX,y:area.minY))).cropped(to:area)
    }
}
