import Foundation
import AVFoundation
import CoreMedia

// Sound of other apps, written as it comes. Every app may give it in its own form, the file always has one.
// Not safe for many threads: the owner calls it from one queue.
final class Tape {
    static let form = AVAudioFormat(standardFormatWithSampleRate:48000,channels:2)!,longest = 600.0,hush:Float = 0.003
    let url:URL
    private var file:AVAudioFile?,turn:AVAudioConverter?,next:Double?
    private var frames = 0.0,top = 0.0
    private(set) var peak = 0.0
    var seconds:Double {frames/Tape.form.sampleRate}
    var full:Bool {seconds>=Tape.longest}
    init(_ u:URL) throws {
        url = u
        file = try AVAudioFile(forWriting:u,settings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:Tape.form.sampleRate,AVNumberOfChannelsKey:2,AVLinearPCMBitDepthKey:24,AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false],commonFormat:.pcmFormatFloat32,interleaved:false)
    }
    func close() {file = nil}
    // The loudest moment since the last question.
    func level()->Double {defer {top = 0};return top}
    func add(_ b:CMSampleBuffer) {
        guard file != nil,!full,CMSampleBufferDataIsReady(b),let d = CMSampleBufferGetFormatDescription(b),let s = CMAudioFormatDescriptionGetStreamBasicDescription(d) else {return}
        let n = CMSampleBufferGetNumSamples(b);guard n>0 else {return}
        var a = s.pointee
        guard let f = AVAudioFormat(streamDescription:&a),let from = AVAudioPCMBuffer(pcmFormat:f,frameCapacity:AVAudioFrameCount(n)) else {return}
        from.frameLength = AVAudioFrameCount(n)
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(b,at:0,frameCount:Int32(n),into:from.mutableAudioBufferList)==noErr else {return}
        // A short hole is filled with silence, so the beat does not move.
        let t = CMSampleBufferGetPresentationTimeStamp(b).seconds
        if t.isFinite {
            if let e = next,t-e>0.05,t-e<3 {quiet(t-e)}
            next = t+Double(n)/f.sampleRate
        }
        if turn?.inputFormat != f {turn = AVAudioConverter(from:f,to:Tape.form)}
        guard let turn,let to = AVAudioPCMBuffer(pcmFormat:Tape.form,frameCapacity:AVAudioFrameCount(Double(n)*Tape.form.sampleRate/f.sampleRate)+1024) else {return}
        var given = false,e:NSError?
        turn.convert(to:to,error:&e) {_,s in
            if given {s.pointee = .noDataNow;return nil}
            given = true;s.pointee = .haveData;return from
        }
        if e==nil {put(to)}
    }
    private func quiet(_ s:Double) {
        let n = AVAudioFrameCount(s*Tape.form.sampleRate);guard n>0,let b = AVAudioPCMBuffer(pcmFormat:Tape.form,frameCapacity:n) else {return}
        b.frameLength = n;for c in 0..<2 {b.floatChannelData![c].update(repeating:0,count:Int(n))}
        put(b)
    }
    private func put(_ b:AVAudioPCMBuffer) {
        guard b.frameLength>0,let file,(try? file.write(from:b)) != nil else {return}
        frames += Double(b.frameLength)
        for c in 0..<2 {let p = b.floatChannelData![c];for i in stride(from:0,to:Int(b.frameLength),by:8) {top = max(top,Double(abs(p[i])))}}
        peak = max(peak,top)
    }

    // MARK: the finished recording
    // Without the silence before the song and after it.
    static func sounding(_ f:AVAudioFile)->Range<AVAudioFramePosition>? {
        let size = AVAudioFrameCount(4800);var first:AVAudioFramePosition?,last:AVAudioFramePosition = 0
        guard let b = AVAudioPCMBuffer(pcmFormat:f.processingFormat,frameCapacity:size) else {return nil}
        f.framePosition = 0
        while f.framePosition<f.length {
            let at = f.framePosition;guard (try? f.read(into:b,frameCount:size)) != nil,b.frameLength>0,let d = b.floatChannelData else {break}
            for i in 0..<Int(b.frameLength) where (0..<Int(b.format.channelCount)).contains(where:{abs(d[$0][i])>hush}) {if first==nil {first = at+AVAudioFramePosition(i)};last = at+AVAudioFramePosition(i)+1}
        }
        guard let first,Double(last-first)>f.fileFormat.sampleRate/2 else {return nil}
        return first..<last
    }
    static func trimmed(_ u:URL,_ to:URL) throws {
        let f = try AVAudioFile(forReading:u);guard let r = sounding(f) else {throw Failure.message(tr("W nagraniu jest cisza. Ta aplikacja mogła zablokować nagrywanie."))}
        let out = try AVAudioFile(forWriting:to,settings:f.fileFormat.settings,commonFormat:f.processingFormat.commonFormat,interleaved:f.processingFormat.isInterleaved)
        guard let b = AVAudioPCMBuffer(pcmFormat:f.processingFormat,frameCapacity:65536) else {throw Failure.message(tr("Nie udało się zapisać utworu."))}
        f.framePosition = r.lowerBound
        while f.framePosition<r.upperBound {try f.read(into:b,frameCount:AVAudioFrameCount(min(65536,r.upperBound-f.framePosition)));if b.frameLength==0 {break};try out.write(from:b)}
    }
}
extension Tunes {
    // The same name as on the phone, in Polish on purpose: both programs know a recording by it.
    static func dated(_ day:Date)->String {let f = DateFormatter();f.locale = Locale(identifier:"pl_PL");f.dateFormat = "d MMM HH-mm";return "Nagranie "+f.string(from:day)}
    // A recording of the Mac, without the silence around it, among the user's songs.
    func catched(_ u:URL,_ day:Date = Date()) async throws->URL {
        let clean = FileManager.default.temporaryDirectory.appendingPathComponent("ZmoraNagranie-"+UUID().uuidString+".caf");defer {try? FileManager.default.removeItem(at:clean)}
        try Tape.trimmed(u,clean)
        return try await keep(clean,name:Tunes.dated(day),recorded:true)
    }
}
