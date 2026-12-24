import Foundation
import AVFoundation
import VideoToolbox

// What the finished file is. The film is Rec.709 SDR, or HLG when the user wants HDR, at 30 or 60 frames a second.
struct Delivery:Codable,Equatable {
    enum Codec:String,Codable,CaseIterable {case h264,hevc
        var title:String {self == .h264 ? "H.264":"HEVC"}
        var type:AVVideoCodecType {self == .h264 ? .h264:.hevc}
    }
    enum Quality:String,Codable,CaseIterable {case normal,high,top
        var title:String {[tr("Zwykła"),tr("Wysoka"),tr("Najwyższa")][Quality.allCases.firstIndex(of:self)!]}
    }
    enum Preset:String,Codable,CaseIterable {case film,instagram,four,own
        var title:String {[tr("Film 1080p"),"Instagram","4K",tr("Własne")][Preset.allCases.firstIndex(of:self)!]}
        var hint:String {
            switch self {
            case .film:return tr("Do oglądania na komputerze i telefonie oraz do YouTube w 1080p.")
            case .instagram:return tr("Rolki i relacje w 9:16, posty w 4:5. Plik MP4 z H.264, który przyjmie każdy telefon.")
            case .four:return tr("Do YouTube w 4K i na telewizor.")
            case .own:return tr("Ustaw wielkość, kodek i jakość samodzielnie.")
            }
        }
    }
    var preset = Preset.film
    var large = false           // the shorter side has 2160 pixels in place of 1080
    var codec = Codec.h264
    var quality = Quality.normal
    var deep = false            // 10 bits, HEVC only
    var hdr = false             // HLG, HEVC in 10 bits only
    var even = true             // the finished sound is as loud as Instagram and YouTube play it
    init(_ p:Preset = .film) {preset = p;if p == .four {large = true;codec = .hevc}}
    var bright:Bool {hdr && codec == .hevc && preset == .own}
    var ten:Bool {codec == .hevc && (deep || bright)}
    func size(_ f:Format)->CGSize {large ? CGSize(width:f.size.width*2,height:f.size.height*2):f.size}
    // Bits a second. YouTube asks for 8 Mb/s in 1080p and 35–45 in 4K, so nothing here is below that.
    // Twice as many frames are more alike, so they need half as much more, not twice.
    func rate(_ f:Format,fps:Int = 30)->Double {
        let more = fps>30 ? 1.5:1.0
        if preset == .instagram {return fps>30 ? 24_000_000:18_000_000}
        let s = size(f),part = Double(s.width*s.height)/(large ? 8_294_400:2_073_600)
        let full:Double = codec == .h264 ? (large ? 50:20):(large ? 40:14)
        let mega:Double = min(codec == .h264 ? 200:160,max(8,full*(quality == .top ? 3:(quality == .high ? 1.8:1))*part)*more)
        return mega*1_000_000
    }
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        preset = try c.decode(Preset.self,forKey:.preset);large = try c.decode(Bool.self,forKey:.large);codec = try c.decode(Codec.self,forKey:.codec)
        quality = try c.decode(Quality.self,forKey:.quality);deep = try c.decode(Bool.self,forKey:.deep);hdr = try c.decodeIfPresent(Bool.self,forKey:.hdr) ?? false
        even = try c.decodeIfPresent(Bool.self,forKey:.even) ?? true
    }
    static let sound = 256_000.0
    func bytes(_ f:Format,_ seconds:Double,fps:Int = 30)->Int64 {Int64((rate(f,fps:fps)+Delivery.sound)*seconds/8)}
    var ending:String {preset == .instagram ? "mp4":"mov"}
    func text(_ f:Format,fps:Int = 30)->String {
        let s = size(f)
        return tr("\(Int(s.width)) × \(Int(s.height))  •  \(fps) kl./s  •  \(codec.title)")+(ten ? tr(" 10 bitów"):"")+tr("  •  ok. \(Int(rate(f,fps:fps)/1_000_000)) Mb/s  •  ")+(bright ? "HDR (HLG)":"SDR")
    }
    var profile:String {codec == .h264 ? AVVideoProfileLevelH264HighAutoLevel:(ten ? kVTProfileLevel_HEVC_Main10_AutoLevel:kVTProfileLevel_HEVC_Main_AutoLevel) as String}
    // Asks the real encoder, not a list of models. False means that the processor does the work.
    func hardware(_ f:Format)->Bool {
        let s = size(f),want = [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder:true] as CFDictionary
        var session:VTCompressionSession?
        guard VTCompressionSessionCreate(allocator:nil,width:Int32(s.width),height:Int32(s.height),codecType:codec == .h264 ? kCMVideoCodecType_H264:kCMVideoCodecType_HEVC,
            encoderSpecification:want,imageBufferAttributes:nil,compressedDataAllocator:nil,outputCallback:nil,refcon:nil,compressionSessionOut:&session)==noErr,let session else {return false}
        defer {VTCompressionSessionInvalidate(session)}
        return VTSessionSetProperty(session,key:kVTCompressionPropertyKey_ProfileLevel,value:profile as CFString)==noErr && VTCompressionSessionPrepareToEncodeFrames(session)==noErr
    }
    // Adding to Photos comes after the file is safe on the disk, so a refusal never costs the film.
    static func hand(_ url:URL,_ add:((URL) async throws->Void)?) async->(note:String,problem:String?) {
        let done = tr("Wyeksportowano ")+url.lastPathComponent
        guard let add else {return (done,nil)}
        do {try await add(url);return (done+tr(" i dodano do Zdjęć"),nil)}
        catch {return (done,tr("Film jest zapisany na dysku, ale nie trafił do Zdjęć. ")+error.localizedDescription)}
    }
}
extension Movie {
    static let reserve:Int64 = 500_000_000
    // The save panel has already confirmed replacement. Source media can never be replaced.
    // part: only this much of the montage, in its seconds.
    func export(_ url:URL,protecting originals:[String],as d:Delivery = Delivery(),part:Range<Double>? = nil,free:(URL)->Int64? = ProxyStore.free,progress:@escaping (Double)->Void = {_ in}) async throws {
        guard ["mov","mp4"].contains(url.pathExtension.lowercased()) else {throw Failure.message(tr("Wybierz nazwę pliku MOV albo MP4."))}
        guard !originals.contains(where:{Movie.sameFile($0,url.path)}) else {
            throw Failure.message(tr("To oryginalny film z projektu. Wybierz inną nazwę eksportu."))
        }
        let whole = try span(part),long = whole.duration.seconds
        let files = FileManager.default,need = d.bytes(format,long,fps:fps)+Movie.reserve
        if let space = free(url.deletingLastPathComponent()),space<need {
            throw Failure.message(tr("Za mało miejsca na dysku. Potrzeba około ")+ByteCountFormatter.string(fromByteCount:need,countStyle:.file)+tr(", wolne jest ")+ByteCountFormatter.string(fromByteCount:space,countStyle:.file)+".")
        }
        // Written aside, so a break leaves neither half a film nor a lost previous one.
        let work = try files.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:url,create:true)
        defer {try? files.removeItem(at:work)}
        let fresh = work.appendingPathComponent(url.lastPathComponent)
        try await write(fresh,d,whole,progress)
        guard hdr==d.bright else {throw Failure.message(tr("Film nie był przygotowany do tego rodzaju obrazu."))}
        let back = try await Media.read(fresh),size = d.size(format)
        guard abs(back.range.duration.seconds-long)<0.1,back.size==size,back.hdr==hdr else {throw Failure.message(tr("Zapisany plik jest niepełny. Spróbuj ponownie."))}
        try Task.checkCancellation()
        if files.fileExists(atPath:url.path) {_ = try files.replaceItemAt(url,withItemAt:fresh)} else {try files.moveItem(at:fresh,to:url)}
        progress(1)
    }
    // Whole frames, so the fragment starts and ends exactly on a picture.
    func span(_ part:Range<Double>?) throws->CMTimeRange {
        guard let part else {return CMTimeRange(start:.zero,duration:asset.duration)}
        func frame(_ t:Double)->CMTime {CMTime(value:Int64((max(0,t)*Double(fps)).rounded()),timescale:Int32(fps))}
        let r = CMTimeRange(start:frame(part.lowerBound),end:CMTimeMinimum(frame(part.upperBound),asset.duration))
        guard r.duration.seconds>=0.1 else {throw Failure.message(tr("Fragment do eksportu jest za krótki."))}
        return r
    }
    private func write(_ url:URL,_ d:Delivery,_ whole:CMTimeRange,_ progress:@escaping (Double)->Void) async throws {
        let picture = video.mutableCopy() as! AVMutableVideoComposition,size = d.size(format)
        picture.renderSize = size
        // A log recording is stretched so much that 8 bits would show steps.
        let ten = d.ten,deep = ten || grades.stretched
        if deep {picture.customVideoCompositorClass = DeepRenderer.self}
        let reader = try AVAssetReader(asset:asset),length = whole.duration
        reader.timeRange = whole
        let shown = AVAssetReaderVideoCompositionOutput(videoTracks:try await asset.loadTracks(withMediaType:.video),
            videoSettings:[kCVPixelBufferPixelFormatTypeKey as String:ten ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange:kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        shown.videoComposition = picture;shown.alwaysCopiesSampleData = false
        reader.add(shown)
        let heard = try await mixed()
        if let heard {reader.add(heard)}
        // The whole sound is heard once before, because one gain fits only a film that is known to its end.
        let evener = d.even && heard != nil ? try await loudness(whole).flatMap{Evener($0)}:nil
        let writer = try AVAssetWriter(outputURL:url,fileType:url.pathExtension.lowercased()=="mp4" ? .mp4:.mov),rate = d.rate(format,fps:fps)
        writer.shouldOptimizeForNetworkUse = true
        let v = AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:d.codec.type,AVVideoWidthKey:Int(size.width),AVVideoHeightKey:Int(size.height),
            AVVideoColorPropertiesKey:[AVVideoColorPrimariesKey:hdr ? AVVideoColorPrimaries_ITU_R_2020:AVVideoColorPrimaries_ITU_R_709_2,AVVideoTransferFunctionKey:hdr ? AVVideoTransferFunction_ITU_R_2100_HLG:AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey:hdr ? AVVideoYCbCrMatrix_ITU_R_2020:AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:Int(rate),AVVideoProfileLevelKey:d.profile,AVVideoExpectedSourceFrameRateKey:fps,AVVideoMaxKeyFrameIntervalKey:fps*2]])
        v.expectsMediaDataInRealTime = false
        writer.add(v)
        var a:AVAssetWriterInput?
        if heard != nil {
            let i = AVAssetWriterInput(mediaType:.audio,outputSettings:[AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:48000,AVNumberOfChannelsKey:2,AVEncoderBitRateKey:Int(Delivery.sound)])
            i.expectsMediaDataInRealTime = false;writer.add(i);a = i
        }
        guard reader.startReading() else {throw reader.error ?? Failure.message(tr("Nie można odczytać montażu."))}
        guard writer.startWriting() else {reader.cancelReading();throw writer.error ?? Failure.message(tr("Nie można zapisać pliku."))}
        writer.startSession(atSourceTime:whole.start)
        // Picture and sound go side by side, because the writer waits for the one that is late.
        @Sendable func pump(_ from:AVAssetReaderOutput,_ to:AVAssetWriterInput,_ even:Evener?,_ tell:((Double)->Void)?) async throws {
            var n = 0
            while true {
                try Task.checkCancellation()
                guard writer.status == .writing else {throw writer.error ?? Failure.message(tr("Nie można zapisać pliku."))}
                guard to.isReadyForMoreMediaData else {try await Task.sleep(nanoseconds:2_000_000);continue}
                guard var b = from.copyNextSampleBuffer() else {break}
                guard CMSampleBufferGetNumSamples(b)>0 else {continue}
                if let even,let x = Movie.samples(b) {var s = x.sound;even.apply(&s,at:x.frame);b = try Movie.sampled(s,like:b)}
                guard to.append(b) else {throw writer.error ?? Failure.message(tr("Nie można zapisać pliku."))}
                n += 1
                if n%10==0 {tell?(min(0.99,(CMSampleBufferGetPresentationTimeStamp(b)-whole.start).seconds/max(0.001,length.seconds)))}
            }
            to.markAsFinished()
        }
        do {
            async let one:Void = pump(shown,v,nil,progress)
            if let heard,let a {try await pump(heard,a,evener,nil)}
            try await one
            guard reader.status == .completed else {throw reader.error ?? Failure.message(tr("Nie można odczytać montażu do końca."))}
        } catch {reader.cancelReading();writer.cancelWriting();throw error}
        writer.endSession(atSourceTime:whole.end)
        await writer.finishWriting()
        guard writer.status == .completed else {throw writer.error ?? Failure.message(tr("Eksport nie został ukończony."))}
    }
}
