import Foundation
import AVFoundation

// The rhythm of a song that was played into the microphone. The recording itself never goes to the film.
struct Heard {
    static let least = 8.0,most = 90.0
    var beats:[Project.Mark]     // seconds from the start of the recording
    var step:Double              // seconds between beats
    var bar:Int                  // beats in one bar
    var began:Double?            // when the song started, nil when it was already playing
    var sure:Double
    var bpm:Double {60/step}
    static func read(_ u:URL) async throws->Heard {
        let long = try await AVURLAsset(url:u).load(.duration).seconds
        guard long>=least else {throw Failure.message(tr("Nagranie jest za krótkie. Potrzeba co najmniej \(Int(least)) sekund muzyki."))}
        let loud = try levels(u)
        guard loud.max() ?? 0>0.002 else {throw Failure.message(tr("Mikrofon prawie nic nie usłyszał. Przysuń telefon i pogłośnij muzykę."))}
        let began = onset(loud),f = Beats.find(try await Rhythm.shared.curves(u.path),from:began ?? 0,to:long)
        guard f.reason==nil,f.beats.count>=6 else {throw Failure.message(tr("Nie słychać równego rytmu. Przysuń telefon, pogłośnij muzykę albo wystukaj rytm."))}
        let gaps = zip(f.beats,f.beats.dropFirst()).map{$1-$0}.sorted(),step = gaps[gaps.count/2]
        let bars = zip(f.bars,f.bars.dropFirst()).map{Int((($1-$0)/step).rounded())}.sorted()
        return Heard(beats:f.beats.map{b in Project.Mark(t:b,strong:f.bars.contains{abs($0-b)<0.02})},step:(f.beats.last!-f.beats[0])/Double(max(1,Int(((f.beats.last!-f.beats[0])/step).rounded()))),
                     bar:bars.isEmpty ? 4:min(12,max(1,bars[bars.count/2])),began:began,sure:f.sure)
    }
    // Loudness of every 20 ms.
    private static func levels(_ u:URL) throws->[Double] {
        let f = try AVAudioFile(forReading:u),n = AVAudioFrameCount(max(1,f.processingFormat.sampleRate*0.02))
        var out:[Double] = []
        guard let b = AVAudioPCMBuffer(pcmFormat:f.processingFormat,frameCapacity:n) else {return []}
        while f.framePosition<f.length {
            try f.read(into:b,frameCount:n);guard b.frameLength>0,let d = b.floatChannelData?[0] else {break}
            var sum = 0.0;for i in 0..<Int(b.frameLength) {sum += Double(d[i]*d[i])}
            out.append((sum/Double(b.frameLength)).squareRoot())
        }
        return out
    }
    // A quiet room first, then music. Nothing when the music was there from the beginning.
    static func onset(_ v:[Double])->Double? {
        guard v.count>50 else {return nil}
        let near = 15,mean = v.indices.map{i in let p = v[i..<min(v.count,i+near)];return p.reduce(0,+)/Double(p.count)}
        let loud = mean.sorted()[mean.count*3/4],edge = loud*0.35
        guard mean[0]<edge*0.7,let i = mean.firstIndex(where:{$0>=edge}) else {return nil}
        // The exact place: the first loud piece in that window.
        let k = (i..<min(v.count,i+near)).first{v[$0]>=edge} ?? i
        return k<13 ? nil:Double(k)*0.02
    }
}
extension Project {
    // Puts the heard rhythm on the film as tapped beats. The song starts at t. When nobody heard its start, the first strong beat falls there.
    // The rhythm goes on evenly to the end of the film. Says how many beats there are.
    @discardableResult mutating func hear(_ h:Heard,at t:Double)->Int {
        guard let first = h.beats.first,h.step>0.2 else {return 0}
        let zero = h.began ?? (h.beats.first{$0.strong} ?? first).t
        var out = h.beats.map{Mark(t:t+$0.t-zero,strong:$0.strong)}
        let end = max(length,t+0.001),lastStrong = out.lastIndex{$0.strong}
        if length>0,let l = out.last {
            let since = lastStrong.map{out.count-1-$0} ?? 0
            var k = 1;while l.t+Double(k)*h.step<end,out.count<Tap.most {out.append(Mark(t:l.t+Double(k)*h.step,strong:(since+k)%h.bar==0));k += 1}
        }
        out = out.filter{$0.t>=t-0.001 && (length==0 || $0.t<length)}
        // It takes the place of the rhythm of the film. Beats of a music file stay.
        metro = nil;taps = Array((taps.filter{$0.path != nil}+out.map{Tap(t:max(0,$0.t),strong:$0.strong)}).sorted{$0.t<$1.t}.prefix(Tap.most))
        return out.count
    }
}
