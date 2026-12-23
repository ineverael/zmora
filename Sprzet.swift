import Foundation
import Metal
import VideoToolbox

func encoder(_ codec: CMVideoCodecType, _ width: Int32, _ height: Int32) -> String {
    var session: VTCompressionSession?
    let spec = [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true] as CFDictionary
    let status = VTCompressionSessionCreate(allocator: nil, width: width, height: height,
        codecType: codec, encoderSpecification: spec, imageBufferAttributes: nil,
        compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &session)
    guard status == noErr, let s = session else {return "brak potwierdzenia (create \(status))"}
    defer {VTCompressionSessionInvalidate(s)}
    let ready = VTCompressionSessionPrepareToEncodeFrames(s)
    guard ready == noErr else {return "brak potwierdzenia (prepare \(ready))"}
    var property: CFTypeRef?
    let read = withUnsafeMutablePointer(to: &property) { ptr in
        VTSessionCopyProperty(s, key: kVTCompressionPropertyKey_UsingHardwareAcceleratedVideoEncoder,
                                     allocator: nil, valueOut: ptr)
    }
    guard read == noErr, let active = property as? Bool else {return "brak odczytu (\(read))"}
    return active ? "sprzętowy" : "programowy"
}

#if arch(arm64)
print("Proces arm64")
#else
print("Proces x86_64")
#endif
print(ProcessInfo.processInfo.operatingSystemVersionString, ProcessInfo.processInfo.physicalMemory / 1073741824, "GiB RAM")
for gpu in MTLCopyAllDevices() {
    print("Metal:",gpu.name,"pamięć wspólna:",gpu.hasUnifiedMemory,"zalecany budżet MiB:", gpu.recommendedMaxWorkingSetSize / 1048576)
}
for (label, codec) in [("H.264", kCMVideoCodecType_H264), ("HEVC", kCMVideoCodecType_HEVC)] {
    print(label,"dekoder sprzętowy (ogólnie):",VTIsHardwareDecodeSupported(codec))
    for (w,h) in [(1920,1080),(3840,2160)] {
        print(label,w,h,"enkoder:",encoder(codec,Int32(w),Int32(h)))
    }
}
