import Foundation
import AVFoundation
import CryptoKit

struct ProxyKind:Codable,Hashable {
    enum Codec:String,Codable,CaseIterable {case prores,h264}
    var height = 540
    var codec = Codec.prores
    static let all = [540,720].flatMap{h in Codec.allCases.map{ProxyKind(height:h,codec:$0)}}
    var label:String {(codec == .prores ? "ProRes Proxy":"H.264")+" \(height)p"}
    // HLG and PQ need 10 bits and their tags, so HDR sources always become ProRes.
    func suited(_ hdr:Bool)->ProxyKind {hdr ? ProxyKind(height:height,codec:.prores) : self}
    func size(_ natural:CGSize)->CGSize {
        let k = min(1,Double(height)/min(natural.width,natural.height))
        return CGSize(width:max(2,(natural.width*k/2).rounded()*2),height:max(2,(natural.height*k/2).rounded()*2))
    }
    func rate(_ natural:CGSize,_ fps:Double)->Double {
        let s = size(natural), perPixel = codec == .prores ? 0.7 : 0.25
        return s.width*s.height*max(24,fps == 0 ? 30 : fps)*perPixel
    }
    func bytes(_ m:Media)->Int64 {Int64(rate(m.size,m.fps)*m.range.duration.seconds/8*1.1)}
}
struct ProxyStore {
    let folder:URL
    // The key changes with the source file, so an outdated proxy is never used.
    func url(_ path:String,_ kind:ProxyKind)->URL? {
        guard let stamp = MediaCache.stamp(path) else {return nil}
        var name = path
        #if os(iOS)
        // The address of the app's folder changes with every installation, the film stays the same.
        if let r = name.range(of:"/Documents/",options:.backwards) {name = String(name[r.lowerBound...])}
        #endif
        let text = "1|\(name)|\(stamp)|\(kind.height)|\(kind.codec.rawValue)"
        let key = SHA256.hash(data:Data(text.utf8)).prefix(12).map{String(format:"%02x",$0)}.joined()
        return folder.appendingPathComponent("proxy-"+key+".mov")
    }
    func find(_ path:String)->URL? {
        ProxyKind.all.compactMap{url(path,$0)}.first{FileManager.default.fileExists(atPath:$0.path)}
    }
    func map(_ paths:Set<String>)->[String:URL] {
        Dictionary(uniqueKeysWithValues:paths.compactMap{p in find(p).map{(p,$0)}})
    }
    static func free(_ folder:URL)->Int64? {
        var u = folder
        while !FileManager.default.fileExists(atPath:u.path),u.path != "/" {u.deleteLastPathComponent()}
        let v = try? u.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey,.volumeAvailableCapacityKey])
        // External volumes may report zero for the first key.
        if let a = v?.volumeAvailableCapacityForImportantUsage,a>0 {return a}
        return v?.volumeAvailableCapacity.map(Int64.init)
    }
}
final class Gate:@unchecked Sendable {
    private let lock = NSLock()
    private var held = false
    var paused:Bool {
        get {lock.lock();defer{lock.unlock()};return held}
        set {lock.lock();held = newValue;lock.unlock()}
    }
}
enum ProxyMaker {
    // Counts every started encoding. Tests prove that nothing starts without the user.
    static let started = Counter()
    final class Counter:@unchecked Sendable {
        private let lock = NSLock();private var n = 0
        var value:Int {lock.lock();defer{lock.unlock()};return n}
        func add(){lock.lock();n += 1;lock.unlock()}
    }
    static let reserve:Int64 = 2_000_000_000
    static func make(_ path:String,_ wanted:ProxyKind,in store:ProxyStore,gate:Gate = Gate(),free:(URL)->Int64? = ProxyStore.free,
                     progress:@escaping (Double)->Void = {_ in}) async throws->URL {
        let media = try await Media.read(URL(fileURLWithPath:path))
        guard let track = media.video else {throw Failure.message(tr("Brak obrazu."))}
        let kind = wanted.suited(media.hdr)
        guard let target = store.url(path,kind) else {throw Failure.message(tr("Brakuje pliku źródłowego."))}
        let files = FileManager.default
        if files.fileExists(atPath:target.path) {return target}
        if let space = free(store.folder),space<kind.bytes(media)+reserve {
            throw Failure.message(tr("Za mało miejsca na proxy. Potrzeba około ")+ByteCountFormatter.string(fromByteCount:kind.bytes(media),countStyle:.file)+tr(" i 2 GB zapasu."))
        }
        started.add()
        try files.createDirectory(at:store.folder,withIntermediateDirectories:true)
        let partial = store.folder.appendingPathComponent("niepelne-"+UUID().uuidString+".mov")
        defer {try? files.removeItem(at:partial)}
        let size = kind.size(media.size)
        let reader = try AVAssetReader(asset:media.asset)
        let format = media.hdr ? kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:format,
            kCVPixelBufferWidthKey as String:Int(size.width),kCVPixelBufferHeightKey as String:Int(size.height)])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        let writer = try AVAssetWriter(outputURL:partial,fileType:.mov)
        var settings:[String:Any] = [AVVideoCodecKey:kind.codec == .prores ? AVVideoCodecType.proRes422Proxy : AVVideoCodecType.h264,
            AVVideoWidthKey:Int(size.width),AVVideoHeightKey:Int(size.height)]
        if kind.codec == .h264 {
            // Short groups of frames make scrubbing light.
            settings[AVVideoCompressionPropertiesKey] = [AVVideoAverageBitRateKey:Int(kind.rate(media.size,media.fps)),
                AVVideoMaxKeyFrameIntervalKey:15,AVVideoAllowFrameReorderingKey:false]
        }
        let input = AVAssetWriterInput(mediaType:.video,outputSettings:settings)
        input.transform = media.transform
        input.mediaTimeScale = try await track.load(.naturalTimeScale)
        writer.add(input)
        guard reader.startReading() else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu."))}
        guard writer.startWriting() else {throw writer.error ?? Failure.message(tr("Nie można zapisać proxy."))}
        // Source times are kept, including uneven frames and a late start.
        writer.startSession(atSourceTime:.zero)
        func stop(_ e:Error)->Error {reader.cancelReading();writer.cancelWriting();return e}
        var count = 0
        while true {
            if Task.isCancelled {throw stop(CancellationError())}
            if gate.paused {try? await Task.sleep(nanoseconds:100_000_000);continue}
            guard input.isReadyForMoreMediaData else {
                if writer.status == .failed {throw stop(writer.error ?? Failure.message(tr("Nie można zapisać proxy.")))}
                try? await Task.sleep(nanoseconds:2_000_000);continue
            }
            guard let sample = output.copyNextSampleBuffer() else {break}
            guard CMSampleBufferGetNumSamples(sample)>0 else {continue}
            guard input.append(sample) else {throw stop(writer.error ?? Failure.message(tr("Nie można zapisać proxy.")))}
            count += 1
            if count%15==0 {
                progress(min(1,(CMSampleBufferGetPresentationTimeStamp(sample)-media.range.start).seconds/media.range.duration.seconds))
                if count%300==0,let space = free(store.folder),space<reserve/4 {throw stop(Failure.message(tr("Kończy się miejsce na dysku. Przerwano tworzenie proxy.")))}
            }
        }
        guard reader.status == .completed else {throw stop(reader.error ?? Failure.message(tr("Nie można odczytać filmu do końca.")))}
        input.markAsFinished()
        writer.endSession(atSourceTime:media.range.end)
        await writer.finishWriting()
        guard writer.status == .completed else {throw writer.error ?? Failure.message(tr("Nie można zapisać proxy."))}
        // The source must not change while its proxy was being made.
        guard store.url(path,kind)==target else {throw Failure.message(tr("Film zmienił się podczas tworzenia proxy."))}
        let check = try await Media.read(partial)
        guard abs(check.range.duration.seconds-media.range.duration.seconds)<0.1 else {throw Failure.message(tr("Proxy ma inną długość niż oryginał."))}
        try files.moveItem(at:partial,to:target)
        progress(1)
        return target
    }
}
