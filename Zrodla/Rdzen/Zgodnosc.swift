import Foundation
import AVFoundation
import VideoToolbox

// Brings a frame to the colours of the film: Rec.709, or HLG in Rec.2020. A log recording says nothing about its curve, so its numbers stay.
// macOS 27 can put new tags on a frame without converting its colours, so there Zmora asks for frames as recorded and converts them itself.
final class Conform {
    // The kernel tells the real system, also to a program built with older tools. 26 is macOS 27.
    static var on:Bool = {
        var n = 0;sysctlbyname("kern.osrelease",nil,&n,nil,0);var t = [CChar](repeating:0,count:max(1,n));sysctlbyname("kern.osrelease",&t,&n,nil,0)
        return needed(String(cString:t))
    }()
    static func needed(_ kernel:String)->Bool {(Int(kernel.split(separator:".").first ?? "") ?? 0)>=26}
    static let formats:[OSType] = [kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,kCVPixelFormatType_422YpCbCr8,
        kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,kCVPixelFormatType_420YpCbCr10BiPlanarFullRange,kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange,
        kCVPixelFormatType_422YpCbCr16BiPlanarVideoRange,kCVPixelFormatType_32BGRA,kCVPixelFormatType_64RGBAHalf]
    private var session:VTPixelTransferSession?,pool:CVPixelBufferPool?,made = (0,0,OSType(0)),refused = Set<OSType>()
    func frame(_ b:CVPixelBuffer,hdr:Bool,deep:Bool)->CVPixelBuffer {
        guard CVBufferCopyAttachment(b,kCVImageBufferTransferFunctionKey,nil) != nil else {return b}
        let curve = hdr ? kCVImageBufferTransferFunction_ITU_R_2100_HLG:kCVImageBufferTransferFunction_ITU_R_709_2,wide = hdr ? kCVImageBufferColorPrimaries_ITU_R_2020:kCVImageBufferColorPrimaries_ITU_R_709_2
        if session==nil {VTPixelTransferSessionCreate(allocator:nil,pixelTransferSessionOut:&session)}
        // Not every device converts into every format.
        for f in deep ? [kCVPixelFormatType_64RGBAHalf,kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange,kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange]:[kCVPixelFormatType_32BGRA] where !refused.contains(f) {
            if let out = convert(b,f,curve,wide,hdr ? kCVImageBufferYCbCrMatrix_ITU_R_2020:kCVImageBufferYCbCrMatrix_ITU_R_709_2) {return out}
            refused.insert(f)
        }
        // Colours that are a little off are better than a missing picture.
        refused = [];return b
    }
    private func convert(_ b:CVPixelBuffer,_ f:OSType,_ curve:CFString,_ wide:CFString,_ matrix:CFString)->CVPixelBuffer? {
        let w = CVPixelBufferGetWidth(b),h = CVPixelBufferGetHeight(b)
        if pool==nil || made != (w,h,f) {
            pool = nil;CVPixelBufferPoolCreate(nil,nil,[kCVPixelBufferPixelFormatTypeKey:f,kCVPixelBufferWidthKey:w,kCVPixelBufferHeightKey:h,kCVPixelBufferMetalCompatibilityKey:true,kCVPixelBufferIOSurfacePropertiesKey:[:] as [String:Any]] as CFDictionary,&pool);made = (w,h,f)
        }
        guard let session,let pool else {return nil}
        var out:CVPixelBuffer?;CVPixelBufferPoolCreatePixelBuffer(nil,pool,&out);guard let out else {return nil}
        // Tags on the new frame are not enough, the session has to be told.
        for (k,t,v) in [(kCVImageBufferTransferFunctionKey,kVTPixelTransferPropertyKey_DestinationTransferFunction,curve),(kCVImageBufferColorPrimariesKey,kVTPixelTransferPropertyKey_DestinationColorPrimaries,wide),(kCVImageBufferYCbCrMatrixKey,kVTPixelTransferPropertyKey_DestinationYCbCrMatrix,matrix)] {
            CVBufferSetAttachment(out,k,v,.shouldPropagate)
            guard VTSessionSetProperty(session,key:t,value:v)==noErr else {return nil}
        }
        return VTPixelTransferSessionTransferImage(session,from:b,to:out)==noErr ? out:nil
    }
}
