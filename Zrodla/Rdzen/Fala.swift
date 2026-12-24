import Foundation
import AVFoundation

// Loudness overview of a whole file: 50 peaks a second for left and right, 0...1.
actor Waves {
    static let shared = Waves()
    static let rate = 50
    private var items:[String:Task<[SIMD2<Float>],Error>] = [:]
    func peaks(_ path:String) async throws->[Float] {try await stereo(path).map{max($0.x,$0.y)}}
    func stereo(_ path:String) async throws->[SIMD2<Float>] {
        guard let stamp = MediaCache.stamp(path) else {return []}
        let key = path+"|"+stamp
        if let t = items[key] {return try await t.value}
        let t = Task.detached(priority:.utility) {try await Waves.read(path)}
        items[key] = t
        do {return try await t.value} catch {items[key] = nil;throw error}
    }
    private static func read(_ path:String) async throws->[SIMD2<Float>] {
        let m = try await MediaCache.shared.get(path)
        guard let track = m.audio else {return []}
        let reader = try AVAssetReader(asset:m.asset),hz = 48000
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:hz,AVNumberOfChannelsKey:2,
            AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false])
        reader.add(output)
        guard reader.startReading() else {throw reader.error ?? Failure.message(tr("Nie można odczytać dźwięku."))}
        var peaks = [SIMD2<Float>](repeating:.zero,count:Int(m.audioRange.end.seconds*Double(rate))+1)
        while let b = output.copyNextSampleBuffer() {
            guard let d = CMSampleBufferGetDataBuffer(b) else {continue}
            let n = CMBlockBufferGetDataLength(d)/2
            var s = [Int16](repeating:0,count:n)
            CMBlockBufferCopyDataBytes(d,atOffset:0,dataLength:n*2,destination:&s)
            let from = CMSampleBufferGetPresentationTimeStamp(b).seconds
            for i in 0..<n/2 {
                let k = Int((from+Double(i)/Double(hz))*Double(rate))
                if peaks.indices.contains(k) {
                    peaks[k].x = max(peaks[k].x,Float(abs(Int(s[2*i])))/32768)
                    peaks[k].y = max(peaks[k].y,Float(abs(Int(s[2*i+1])))/32768)
                }
            }
        }
        guard reader.status == .completed else {throw reader.error ?? Failure.message(tr("Nie można odczytać dźwięku."))}
        return peaks
    }
}
// Peak level of the montage at a moment, from file peaks and clip settings.
// Sounds playing together are added, so the meter may show more than the real mix, never less.
enum Meter {
    static func gain(_ c:Clip,_ x:Double,_ window:Double)->Double {
        var i = c.fadeIn,o = c.fadeOut,g = c.volume
        if i+o>c.length {let k = c.length/(i+o);i *= k;o *= k}
        if i>0.001 {g *= min(1,(x+window)/i)}
        if o>0.001 {g *= min(1,(c.length-x)/o)}
        return g
    }
    static func level(_ p:Project,_ t:Double,_ peaks:[String:[SIMD2<Float>]],window:Double = 0.05)->SIMD2<Double> {
        var sum = SIMD2<Double>.zero
        func add(_ c:Clip,_ start:Double) {
            let x = t-start
            guard !c.muted,x>=0,x<c.length,let list = peaks[c.path],!list.isEmpty else {return}
            let a = Int(c.source(at:x)*Double(Waves.rate)),b = Int(c.source(at:min(c.length,x+window))*Double(Waves.rate))
            guard list.indices.contains(a) else {return}
            var top = SIMD2<Float>.zero
            for v in list[a...min(list.count-1,max(a,b))] {top = pointwiseMax(top,v)}
            sum += SIMD2(Double(top.x),Double(top.y))*gain(c,x,window)
        }
        let p = p.sounding
        if let i = p.index(at:t),p.clips.indices.contains(i) {add(p.clips[i],p.offset(i))}
        for l in p.layers {if let (at,c) = p.visible(l) {add(c,at)}}
        return sum
    }
}
