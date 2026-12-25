import Foundation
import AVFoundation
import CoreImage
import VideoToolbox
import CryptoKit

// A clip steadied by the gyroscope, drawn once into a file of its own for the preview. Reading a finished 1080p film is light,
// while bending every 4K frame during playback is not. Export never uses these files.
struct CalmStore {
    let folder:URL
    static let height = 1080.0
    struct Need {
        let clip:Clip,beyond:(Double,Double)
        let base:String         // what is read: the recording, or its copy without objects or with more frames
        let dense:Int           // pictures in it made out of every recorded one
        let mark:String         // everything the result depends on, apart from the files
        var from:Double {Glide.span(clip,beyond).lowerBound}
        var to:Double {Glide.span(clip,beyond).upperBound}
    }
    static let pattern = "spokojne-[0-9a-f]{24}-[0-9a-f]{24}\\.mov"
    private static func short(_ s:String)->String {SHA256.hash(data:Data(s.utf8)).prefix(12).map{String(format:"%02x",$0)}.joined()}
    // Beginning of names of every file made from a recording, for tidying up.
    func mark(_ path:String)->String? {MediaCache.stamp(path).map{"spokojne-"+CalmStore.short("1|\(path)|\($0)")}}
    func url(_ n:Need)->URL? {
        guard let m = mark(n.clip.path) else {return nil}
        return folder.appendingPathComponent(m+"-"+CalmStore.short("\(n.mark)|\(n.dense)|"+(n.base==n.clip.path ? "":URL(fileURLWithPath:n.base).lastPathComponent))+".mov")
    }
    func find(_ n:Need)->URL? {url(n).flatMap{FileManager.default.fileExists(atPath:$0.path) ? $0:nil}}
    static func size(_ s:CGSize)->CGSize {
        let k = min(1,height/min(s.width,s.height));return CGSize(width:max(2,(s.width*k/2).rounded()*2),height:max(2,(s.height*k/2).rounded()*2))
    }
    private static func bits(_ s:CGSize)->Double {Double(s.width*s.height)*0.2}
    // Every change of a knob leaves a file behind. A few of the newest stay, so going back is quick.
    func tidy(_ path:String,keep:Set<String>,spare:Int = 4) {
        guard let m = mark(path) else {return}
        let all = ((try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.contentModificationDateKey])) ?? []).filter{$0.lastPathComponent.hasPrefix(m+"-") && !keep.contains($0.lastPathComponent)}
        func date(_ u:URL)->Date {(try? u.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast}
        for u in all.sorted(by:{date($0)>date($1)}).dropFirst(spare) {try? FileManager.default.removeItem(at:u)}
    }
    private static let gpu = CIContext(options:[.workingColorSpace:NSNull(),.outputColorSpace:NSNull(),.cacheIntermediates:false,.priorityRequestLow:true])
    // rest waits while somebody watches the film, and throws when the file is no longer wanted.
    @discardableResult func make(_ need:Need,free:(URL)->Int64? = ProxyStore.free,rest:() async throws->Void = {},progress:@escaping (Double)->Void = {_ in}) async throws->URL {
        if let u = find(need) {return u}
        guard let target = url(need) else {throw Failure.message(tr("Brakuje pliku źródłowego."))}
        guard let glide = GyroShelf.shared.glide(need.clip,beyond:need.beyond) else {throw Failure.message(tr("Ten plik nie ma danych z żyroskopu."))}
        let m = try await Media.read(URL(fileURLWithPath:need.base))
        guard let track = m.video else {throw Failure.message(tr("Brak obrazu."))}
        let size = CalmStore.size(m.size),w = Int(size.width),h = Int(size.height),rate = CalmStore.bits(size)*max(24,m.fps)
        if let space = free(folder),space<Int64(rate/8*(need.to-need.from))+1_000_000_000 {throw Failure.message(tr("Za mało miejsca na dysku, żeby przygotować płynny podgląd."))}
        let files = FileManager.default
        try files.createDirectory(at:folder,withIntermediateDirectories:true)
        let partial = folder.appendingPathComponent("niepelne-"+UUID().uuidString+".mov")
        defer {try? files.removeItem(at:partial)}
        let deep = m.ten,format = deep ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange:kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let look:[String:Any] = [kCVPixelBufferPixelFormatTypeKey as String:format,kCVPixelBufferMetalCompatibilityKey as String:true]
        let from = max(m.range.start.seconds,need.from-0.1),to = min(m.range.end.seconds,need.to+0.1)
        let reader = try AVAssetReader(asset:m.asset),output = AVAssetReaderTrackOutput(track:track,outputSettings:look)
        output.alwaysCopiesSampleData = false;reader.timeRange = CMTimeRange(start:time(from),end:time(to));reader.add(output)
        let writer = try AVAssetWriter(outputURL:partial,fileType:.mov)
        var settings:[String:Any] = [AVVideoCodecKey:AVVideoCodecType.hevc,AVVideoWidthKey:w,AVVideoHeightKey:h,
            AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:Int(min(100_000_000,rate)),AVVideoMaxKeyFrameIntervalKey:15,AVVideoAllowFrameReorderingKey:false,
                AVVideoProfileLevelKey:(deep ? kVTProfileLevel_HEVC_Main10_AutoLevel:kVTProfileLevel_HEVC_Main_AutoLevel) as String]]
        let marks = (try await track.load(.formatDescriptions).first).flatMap{CMFormatDescriptionGetExtensions($0) as? [String:Any]} ?? [:]
        if let p = marks[kCMFormatDescriptionExtension_ColorPrimaries as String],let t = marks[kCMFormatDescriptionExtension_TransferFunction as String],let y = marks[kCMFormatDescriptionExtension_YCbCrMatrix as String] {
            settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey:p,AVVideoTransferFunctionKey:t,AVVideoYCbCrMatrixKey:y]
        }
        // A recording that does not say what its numbers mean must stay silent, or its profile would be read wrongly.
        let plain = settings[AVVideoColorPropertiesKey]==nil
        let input = AVAssetWriterInput(mediaType:.video,outputSettings:settings);input.mediaTimeScale = try await track.load(.naturalTimeScale)
        let feed = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:look.merging([kCVPixelBufferWidthKey as String:w,kCVPixelBufferHeightKey as String:h]){a,_ in a})
        writer.add(input)
        guard reader.startReading() else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu."))}
        guard writer.startWriting() else {throw writer.error ?? Failure.message(tr("Nie można zapisać płynnego podglądu."))}
        // Times of the recording are kept, so cuts need no correction.
        writer.startSession(atSourceTime:.zero)
        func stop(_ e:Error)->Error {reader.cancelReading();writer.cancelWriting();return e}
        let frame = CGRect(origin:.zero,size:size);var count = 0
        while true {
            if Task.isCancelled {throw stop(CancellationError())}
            if count%5==0 {do {try await rest()} catch {throw stop(error)}}
            while !input.isReadyForMoreMediaData {
                if writer.status == .failed {throw stop(writer.error ?? Failure.message(tr("Nie można zapisać płynnego podglądu.")))}
                if Task.isCancelled {throw stop(CancellationError())}
                try? await Task.sleep(nanoseconds:2_000_000)
            }
            guard let sample = output.copyNextSampleBuffer() else {break}
            guard let image = CMSampleBufferGetImageBuffer(sample) else {continue}
            let t = CMSampleBufferGetPresentationTimeStamp(sample)
            guard t.seconds>=0 else {continue}
            let good = autoreleasepool{()->Bool in
                var b:CVPixelBuffer?
                guard let pool = feed.pixelBufferPool,CVPixelBufferPoolCreatePixelBuffer(nil,pool,&b)==kCVReturnSuccess,let b else {return false}
                // Both ways between brightness with colour and red, green, blue use the same numbers.
                if CVBufferCopyAttachment(image,kCVImageBufferYCbCrMatrixKey,nil)==nil {CVBufferSetAttachment(image,kCVImageBufferYCbCrMatrixKey,kCVImageBufferYCbCrMatrix_ITU_R_709_2,.shouldPropagate)}
                CVBufferPropagateAttachments(image,b)
                let calm = glide.draw(CIImage(cvPixelBuffer:image,options:[.colorSpace:NSNull()]),glide.shown(t.seconds,dense:need.dense)),e = calm.extent
                CalmStore.gpu.render(calm.clampedToExtent().transformed(by:CGAffineTransform(scaleX:size.width/e.width,y:size.height/e.height)).cropped(to:frame),to:b,bounds:frame,colorSpace:nil)
                if plain {CVBufferRemoveAllAttachments(b)}
                return feed.append(b,withPresentationTime:t)
            }
            guard good else {throw stop(writer.error ?? Failure.message(tr("Nie można zapisać płynnego podglądu.")))}
            count += 1
            if count%5==0 {progress(min(0.99,max(0,(t.seconds-from)/max(0.1,to-from))))}
            if count%300==0,let space = free(folder),space<500_000_000 {throw stop(Failure.message(tr("Za mało miejsca na dysku, żeby przygotować płynny podgląd.")))}
        }
        guard reader.status == .completed,count>0 else {throw stop(reader.error ?? Failure.message(tr("Nie można odczytać filmu do końca.")))}
        input.markAsFinished();writer.endSession(atSourceTime:time(to))
        await writer.finishWriting()
        guard writer.status == .completed else {throw writer.error ?? Failure.message(tr("Nie można zapisać płynnego podglądu."))}
        guard url(need)==target else {throw Failure.message(tr("Film zmienił się podczas przeliczania."))}
        let check = try await Media.read(partial)
        guard check.size==size,check.hdr==m.hdr,check.range.end.seconds>=min(need.to,to)-0.1 else {throw Failure.message(tr("Nie można zapisać płynnego podglądu."))}
        try Task.checkCancellation()
        if !files.fileExists(atPath:target.path) {try files.moveItem(at:partial,to:target)}
        progress(1);return target
    }
}
extension Project {
    private func whole(_ id:UUID)->Clip? {clips.first{$0.id==id} ?? layers.first{$0.clip.id==id && $0.kind == .video}?.clip}
    // What a finished file of a clip depends on. Nothing when the gyroscope does not steady it.
    func calmMark(_ id:UUID)->String? {
        guard let c = whole(id),c.glides,let g = c.gyro else {return nil}
        return "\(c.path)|\(Glide.span(c,beyond(c)))|\(c.start)|\(c.end)|\(c.speed)|\(c.speedEnd)|\(c.knots)|\(c.steady)|\(g)"
    }
    // Nothing as long as something else has to be worked out first.
    func calmNeed(_ id:UUID,_ store:SmoothStore,_ media:MediaCache = .shared) async->CalmStore.Need? {
        guard let c = whole(id),let mark = calmMark(id),GyroShelf.shared.glide(c,beyond:beyond(c)) != nil,var m = try? await media.get(c.path) else {return nil}
        var from = c,dense = 1
        if let e = eraseNeed(c,m) {
            guard let f = EraseStore(folder:store.folder).find(e),let x = try? await media.get(f.url.path) else {return nil}
            from.path = f.url.path;m = x
        }
        if let n = need(from,m) {
            guard let f = store.find(n) else {return nil}
            from.path = f.url.path;dense = f.times
        }
        return CalmStore.Need(clip:c,beyond:beyond(c),base:from.path,dense:dense,mark:mark)
    }
    func calmNeeds(_ store:SmoothStore) async->[CalmStore.Need] {
        var all:[CalmStore.Need] = []
        for id in clips.map({$0.id})+layers.filter({$0.kind == .video && !$0.off}).map({$0.clip.id}) {if let n = await calmNeed(id,store) {all.append(n)}}
        return all
    }
}
