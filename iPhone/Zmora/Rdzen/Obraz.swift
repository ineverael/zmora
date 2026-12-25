import Foundation
import AVFoundation
import CoreImage
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

// A photo on the timeline. It is copied once into a film that stands still, so everything that works on films works on it too.
// The photo itself is only read.
enum Still {
    static let span = 600.0         // the most one photo can last
    static let middle = 300.0       // a clip begins here, so both of its edges can be pulled out
    static let length = 4.0
    static let lengths = [3.0,4,6,10]
    static let longest = 4096.0,pixels = 8_800_000.0
    static let pattern = ".+\\.zdjecie-[0-9a-f]{8}(-[0-9]+)?\\.mov"
    static func made(_ path:String)->Bool {(path as NSString).lastPathComponent.range(of:"^"+pattern+"$",options:.regularExpression) != nil}
    // What the user reads in place of the name of the made file.
    static func name(_ file:String)->String {file.range(of:"\\.zdjecie-[0-9a-f]{8}(-[0-9]+)?\\.mov$",options:.regularExpression).map{String(file[..<$0.lowerBound])} ?? file}
    static func photo(_ u:URL)->Bool {(UTType(filenameExtension:u.pathExtension.lowercased())).map{$0.conforms(to:.image) && !$0.conforms(to:.pdf)} ?? false}
    static func size(_ w:Double,_ h:Double)->CGSize {
        let k = min(1,longest/max(w,h),(pixels/(w*h)).squareRoot())
        return CGSize(width:max(2,(w*k/2).rounded(.down)*2),height:max(2,(h*k/2).rounded(.down)*2))
    }
    // The part of a source that goes to the timeline when nobody has chosen another.
    static func range(_ c:Clip)->(Double,Double) {made(c.path) ? (max(c.start,min(middle,c.end-length)),min(c.end,middle+length)):(c.start,c.end)}
    static func make(_ photo:URL,in folder:URL,free:(URL)->Int64? = ProxyStore.free) async throws->URL {
        let files = FileManager.default,(target,image) = try read(photo,in:folder,free:free)
        guard let image else {return target}
        let partial = folder.appendingPathComponent("niepelne-"+UUID().uuidString+".mov")
        defer {try? files.removeItem(at:partial)}
        try await write(image,to:partial)
        try Task.checkCancellation()
        if !files.fileExists(atPath:target.path) {try files.moveItem(at:partial,to:target)}
        return target
    }
    // Where the film goes, and the picture, unless the film is already there.
    // Apart from the asynchronous part on purpose: Swift 5.9 without optimisation never woke up when both were one function.
    private static func read(_ photo:URL,in folder:URL,free:(URL)->Int64?) throws->(URL,CGImage?) {
        guard let data = try? Data(contentsOf:photo,options:.mappedIfSafe) else {throw Failure.message(tr("Nie można odczytać zdjęcia ")+photo.lastPathComponent+".")}
        let tag = SHA256.hash(data:data).prefix(4).map{String(format:"%02x",$0)}.joined()
        var base = photo.deletingPathExtension().lastPathComponent.replacingOccurrences(of:":",with:"-");base = String(base.prefix(80));if base.isEmpty || base.hasPrefix(".") {base = "zdjęcie"}
        let target = folder.appendingPathComponent(base+".zdjecie-"+tag+".mov"),files = FileManager.default
        if files.fileExists(atPath:target.path) {return (target,nil)}
        guard let source = CGImageSourceCreateWithData(data as CFData,nil),let about = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w = (about[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,let h = (about[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue else {throw Failure.message(tr("Zmora nie zna tego formatu zdjęcia: ")+photo.lastPathComponent+".")}
        guard min(w,h)>=64 else {throw Failure.message(tr("To zdjęcie jest za małe: ")+photo.lastPathComponent+".")}
        let small = size(w,h)
        // Turned the way it was taken, and made smaller already while reading.
        guard let image = CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceThumbnailMaxPixelSize:Int(max(small.width,small.height).rounded(.up)),kCGImageSourceShouldCacheImmediately:true] as CFDictionary) else {throw Failure.message(tr("Nie można odczytać zdjęcia ")+photo.lastPathComponent+".")}
        if let space = free(folder),space<Movie.reserve/4 {throw Failure.message(tr("Za mało miejsca na dysku, żeby dodać zdjęcie."))}
        try files.createDirectory(at:folder,withIntermediateDirectories:true)
        return (target,image)
    }
    // Two equal frames, far apart. One frame alone would make a film shorter than a blink.
    private static func write(_ image:CGImage,to url:URL) async throws {
        let out = size(Double(image.width),Double(image.height)),w = Int(out.width),h = Int(out.height)
        var made:CVPixelBuffer?
        CVPixelBufferCreate(nil,w,h,kCVPixelFormatType_32BGRA,[kCVPixelBufferIOSurfacePropertiesKey:[:]] as CFDictionary,&made)
        guard let b = made,let space = CVImageBufferCreateColorSpaceFromAttachments([kCVImageBufferColorPrimariesKey:kCVImageBufferColorPrimaries_ITU_R_709_2,kCVImageBufferTransferFunctionKey:kCVImageBufferTransferFunction_ITU_R_709_2,kCVImageBufferYCbCrMatrixKey:kCVImageBufferYCbCrMatrix_ITU_R_709_2] as CFDictionary)?.takeRetainedValue() else {throw Failure.message(tr("Za mało pamięci na zdjęcie."))}
        let frame = CGRect(origin:.zero,size:out),i = CIImage(cgImage:image)
        let fit = i.transformed(by:CGAffineTransform(scaleX:out.width/i.extent.width,y:out.height/i.extent.height)).composited(over:CIImage(color:.black).cropped(to:frame))
        // The colours of the photo, written the way the system reads them back from films. Its curve is not the one from the standard.
        CIContext(options:[.cacheIntermediates:false]).render(fit,to:b,bounds:frame,colorSpace:space)
        let tags = [AVVideoColorPrimariesKey:AVVideoColorPrimaries_ITU_R_709_2,AVVideoTransferFunctionKey:AVVideoTransferFunction_ITU_R_709_2,AVVideoYCbCrMatrixKey:AVVideoYCbCrMatrix_ITU_R_709_2]
        let writer = try AVAssetWriter(outputURL:url,fileType:.mov)
        let input = AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:AVVideoCodecType.hevc,AVVideoWidthKey:w,AVVideoHeightKey:h,AVVideoColorPropertiesKey:tags,
            AVVideoCompressionPropertiesKey:[AVVideoQualityKey:0.95,AVVideoMaxKeyFrameIntervalKey:1]])
        input.mediaTimeScale = 600
        let feed = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:nil)
        writer.add(input)
        guard writer.startWriting() else {throw writer.error ?? Failure.message(tr("Nie można zapisać zdjęcia jako ujęcia."))}
        writer.startSession(atSourceTime:.zero)
        for t in [0,middle] {
            let limit = Date().addingTimeInterval(30)
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing,Date()<limit,!Task.isCancelled else {writer.cancelWriting();try Task.checkCancellation();throw writer.error ?? Failure.message(tr("Nie można zapisać zdjęcia jako ujęcia."))}
                try? await Task.sleep(nanoseconds:2_000_000)
            }
            guard feed.append(b,withPresentationTime:CMTime(seconds:t,preferredTimescale:600)) else {throw writer.error ?? Failure.message(tr("Nie można zapisać zdjęcia jako ujęcia."))}
        }
        input.markAsFinished();writer.endSession(atSourceTime:CMTime(seconds:span,preferredTimescale:600));await writer.finishWriting()
        guard writer.status == .completed else {throw writer.error ?? Failure.message(tr("Nie można zapisać zdjęcia jako ujęcia."))}
    }
}
extension Clip {var still:Bool {Still.made(path)}}
extension Project {
    // How long a photo stays on the screen. Later clips follow.
    mutating func showStill(_ id:UUID,for seconds:Double) throws {
        if let i = clips.firstIndex(where:{$0.id==id}) {try trim(i,.end,by:seconds-clips[i].length)}
        else if let l = layers.first(where:{$0.clip.id==id}) {try trimLayer(l.id,.end,by:seconds-l.clip.length)}
    }
}
