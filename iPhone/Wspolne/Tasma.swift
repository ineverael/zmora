import Foundation
import AVFoundation
import CoreMedia

// Sound of other apps, written by the part that works in the background and read by Zmora. Both see one common folder.
enum Tape {
    struct State:Codable {var seconds = 0.0,peak = 0.0,at = Date()}
    static let longest = 600.0
    static var group:String {
        var id = Bundle.main.bundleIdentifier ?? "";if id.hasSuffix(".nasluch") {id.removeLast(8)}
        return "group."+id
    }
    static var folder:URL? {FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:group)}
    static func file(_ n:String)->URL? {folder?.appendingPathComponent(n)}
    static var live:URL? {file("trwa.caf")}
    static var done:URL? {file("nagranie.caf")}
    static var state:State? {file("stan.json").flatMap{try? Data(contentsOf:$0)}.flatMap{try? JSONDecoder().decode(State.self,from:$0)}}
    // The part in the background gives a sign twice a second.
    static var running:Bool {
        guard let l = live,FileManager.default.fileExists(atPath:l.path),let s = state else {return false}
        return Date().timeIntervalSince(s.at)<4
    }
    static func remove(_ u:URL?) {if let u {try? FileManager.default.removeItem(at:u)}}
    static func askStop() {if let u = file("stop") {try? Data().write(to:u)}}
    static var asked:Bool {file("stop").map{FileManager.default.fileExists(atPath:$0.path)} ?? false}
    static func close() {
        guard let l = live,let d = done,FileManager.default.fileExists(atPath:l.path) else {return}
        remove(d);try? FileManager.default.moveItem(at:l,to:d)
    }
}
// Every app may give sound in its own form, also with bytes in the other order. The file always has one.
final class TapeWriter {
    static let form = AVAudioFormat(standardFormatWithSampleRate:44100,channels:2)!
    private var file:AVAudioFile?,turn:AVAudioConverter?,next:Double?
    private(set) var frames = 0.0,peak = 0.0
    var seconds:Double {frames/Self.form.sampleRate}
    init(_ u:URL) throws {
        file = try AVAudioFile(forWriting:u,settings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:44100,AVNumberOfChannelsKey:2,AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false],commonFormat:.pcmFormatFloat32,interleaved:false)
    }
    func close() {file = nil}
    func add(_ b:CMSampleBuffer) {
        guard file != nil,CMSampleBufferDataIsReady(b),let d = CMSampleBufferGetFormatDescription(b),let s = CMAudioFormatDescriptionGetStreamBasicDescription(d) else {return}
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
        if turn?.inputFormat != f {turn = AVAudioConverter(from:f,to:Self.form)}
        guard let turn,let to = AVAudioPCMBuffer(pcmFormat:Self.form,frameCapacity:AVAudioFrameCount(Double(n)*Self.form.sampleRate/f.sampleRate)+1024) else {return}
        var given = false,e:NSError?
        turn.convert(to:to,error:&e) {_,s in
            if given {s.pointee = .noDataNow;return nil}
            given = true;s.pointee = .haveData;return from
        }
        if e==nil {put(to)}
    }
    private func quiet(_ s:Double) {
        let n = AVAudioFrameCount(s*Self.form.sampleRate);guard n>0,let b = AVAudioPCMBuffer(pcmFormat:Self.form,frameCapacity:n) else {return}
        b.frameLength = n;for c in 0..<2 {b.floatChannelData![c].update(repeating:0,count:Int(n))}
        put(b)
    }
    private func put(_ b:AVAudioPCMBuffer) {
        guard b.frameLength>0,let file,(try? file.write(from:b)) != nil else {return}
        frames += Double(b.frameLength)
        for c in 0..<2 {let p = b.floatChannelData![c];for i in stride(from:0,to:Int(b.frameLength),by:8) {peak = max(peak,Double(abs(p[i])))}}
    }
}
