import Foundation
import AVFoundation

// How loud the finished sound is for a human ear, after ITU-R BS.1770 and EBU R128. Written from the description of the standard.
struct Loud {
    static let rate = 48000,block = 64          // peaks are kept for every 64 samples, about 1.3 ms
    static let target = -14.0                   // Instagram and YouTube play films at about this level
    static let ceiling = pow(10,-1.0/20)        // room for the encoder
    static let most = 12.0                      // more would only bring up hiss
    static let press = 6.0                      // how much the highest peaks may be lowered
    var lufs:Double?                            // nothing when there is silence
    var peaks:[Float] = []                      // true peaks, also those between samples
    var over:[Double] = []                      // moments at which the mix goes past full scale, one for a second at most
    var tail = 0.0                              // level of the last 50 ms, 0...1
    var peak:Double {Double(peaks.max() ?? 0)}
    // Decibels that bring the film to the target without breaking its peaks.
    var change:Double {
        guard let lufs,lufs > -55,peak>0 else {return 0}
        return min(Loud.target-lufs,Loud.most,20*log10(Loud.ceiling/peak)+Loud.press)
    }
    var after:Double? {lufs.map{$0+change}}
    static func text(_ v:Double)->String {(v<0 ? "−":"")+String(format:"%.0f",abs(v))+" LUFS"}
}
// Fed with stereo sound from its beginning. Holes are silence.
final class LoudMeter {
    private struct Filter {
        // Two filters of the standard at 48 kHz: the head, then low sounds.
        static let one = (1.53512485958697,-2.69169618940638,1.19839281085285,-1.69065929318241,0.73248077421585)
        static let two = (1.0,-2.0,1.0,-1.99004745483398,0.99007225036621)
        var a = 0.0,b = 0.0,c = 0.0,d = 0.0
        mutating func run(_ x:Double)->Double {
            let y = Filter.one.0*x+a;a = Filter.one.1*x-Filter.one.3*y+b;b = Filter.one.2*x-Filter.one.4*y
            let z = Filter.two.0*y+c;c = Filter.two.1*y-Filter.two.3*z+d;d = Filter.two.2*y-Filter.two.4*z
            return z
        }
    }
    // Values between samples, at a quarter, a half and three quarters of the way.
    private static let taps = 12
    private static let between:[[Float]] = [0.25,0.5,0.75].map{f in
        let raw = (0..<taps).map{k->Double in
            let x = Double(k-5)-f,s = abs(x)<1e-9 ? 1:sin(.pi*x)/(.pi*x)
            return s*(0.5+0.5*cos(.pi*x/6.5))
        }
        let sum = raw.reduce(0,+);return raw.map{Float($0/sum)}
    }
    private var filters = [Filter(),Filter()],energy = 0.0,count = 0,steps:[Double] = []
    private var history = [[Float](repeating:0,count:11),[Float](repeating:0,count:11)]
    private var position = 0,out = Loud(),recent:[Float] = []
    func feed(_ s:[Float],at frame:Int) {
        if frame>position {var left = frame-position;while left>0 {let n = min(left,48000);take([Float](repeating:0,count:n*2));left -= n}}
        // Pieces never overlap, but a rounding of one sample must not move the rest.
        take(s)
    }
    private func take(_ s:[Float]) {
        let n = s.count/2;guard n>0 else {return}
        let last = (position+n-1)/Loud.block
        if out.peaks.count<=last {out.peaks.append(contentsOf:repeatElement(0,count:last+1-out.peaks.count))}
        for side in 0..<2 {
            var line = history[side];line.reserveCapacity(n+11);for i in 0..<n {line.append(s[2*i+side])}
            line.withUnsafeBufferPointer{p in out.peaks.withUnsafeMutableBufferPointer{top in
                for i in 0..<n {
                    // The value i+5 lies in the middle of the twelve taps.
                    let at = max(0,position+i-6)/Loud.block;var v = abs(p[i+5])
                    for f in LoudMeter.between {f.withUnsafeBufferPointer{t in var y:Float = 0;for k in 0..<LoudMeter.taps {y += p[i+k]*t[k]};v = max(v,abs(y))}}
                    if v>top[at] {top[at] = v}
                }
            }}
            history[side] = Array(line.suffix(11))
        }
        for i in 0..<n {
            let x = s[2*i],y = s[2*i+1]
            if abs(x)>1.001 || abs(y)>1.001 {
                let t = Double(position+i)/Double(Loud.rate);if t-(out.over.last ?? -9)>=1 {out.over.append(t)}
            }
            let a = filters[0].run(Double(x)),b = filters[1].run(Double(y));energy += a*a+b*b;count += 1
            if count==Loud.rate/10 {steps.append(energy/Double(count));energy = 0;count = 0}
        }
        recent = Array((recent+s.suffix(4800)).suffix(4800));position += n
    }
    func finish()->Loud {
        take([Float](repeating:0,count:24))         // the last samples leave the taps
        var o = out
        func level(_ v:Double)->Double {-0.691+10*log10(max(v,1e-12))}
        // Blocks of 0.4 s, a new one every 0.1 s. Silence does not count, then neither does what is far below the rest.
        let all = steps.count<4 ? []:(0...steps.count-4).map{k in steps[k..<k+4].reduce(0,+)/4}.filter{level($0) > -70}
        if !all.isEmpty {
            let gate = level(all.reduce(0,+)/Double(all.count))-10,loud = all.filter{level($0)>gate}
            if !loud.isEmpty {o.lufs = level(loud.reduce(0,+)/Double(loud.count))}
        }
        let end = recent.dropLast(24);if !end.isEmpty {o.tail = (end.reduce(0.0){$0+Double($1*$1)}/Double(end.count)).squareRoot()}
        return o
    }
}
// One gain for the whole film, and short dips under the peaks that would break.
struct Evener {
    let nodes:[Float]                   // gain at the borders of the 64-sample blocks
    let gain:Float
    init?(_ l:Loud) {
        let g = pow(10,l.change/20)
        guard l.lufs != nil,abs(l.change)>0.05 || l.peak>Loud.ceiling else {return nil}
        // Kept in decibels: down in about 5 ms, back in about 150 ms.
        let free = 20*log10(g),down = 1.6,up = 0.055
        let fits = l.peaks.map{p in p>0 ? min(free,20*log10(Loud.ceiling/Double(p))):free}
        guard !fits.isEmpty else {return nil}
        var n = [Double](repeating:free,count:fits.count+1)
        for i in fits.indices {n[i] = min(n[i],fits[i]);n[i+1] = min(n[i+1],fits[i])}
        for i in n.indices.dropLast().reversed() {n[i] = min(n[i],n[i+1]+down)}
        for i in n.indices.dropFirst() {n[i] = min(n[i],n[i-1]+up)}
        nodes = n.map{Float(pow(10,$0/20))};gain = Float(g)
    }
    func apply(_ s:inout [Float],at frame:Int) {
        for i in 0..<s.count/2 {
            let p = frame+i,k = p/Loud.block,x = Float(p%Loud.block)/Float(Loud.block)
            let g = k+1<nodes.count ? nodes[k]+(nodes[k+1]-nodes[k])*x:(nodes.last ?? gain)
            s[2*i] *= g;s[2*i+1] *= g
        }
    }
}
extension Movie {
    static let pcm:[String:Any] = [AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:Loud.rate,AVNumberOfChannelsKey:2,
        AVLinearPCMBitDepthKey:32,AVLinearPCMIsFloatKey:true,AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false]
    static func samples(_ b:CMSampleBuffer)->(sound:[Float],frame:Int)? {
        guard let d = CMSampleBufferGetDataBuffer(b) else {return nil}
        let n = CMBlockBufferGetDataLength(d)/4;var s = [Float](repeating:0,count:n)
        guard CMBlockBufferCopyDataBytes(d,atOffset:0,dataLength:n*4,destination:&s)==noErr else {return nil}
        return (s,Int((CMSampleBufferGetPresentationTimeStamp(b).seconds*Double(Loud.rate)).rounded()))
    }
    // The same buffer with other sound.
    static func sampled(_ s:[Float],like b:CMSampleBuffer) throws->CMSampleBuffer {
        var block:CMBlockBuffer?,out:CMSampleBuffer?
        guard let f = CMSampleBufferGetFormatDescription(b),
              CMBlockBufferCreateWithMemoryBlock(allocator:nil,memoryBlock:nil,blockLength:s.count*4,blockAllocator:nil,customBlockSource:nil,offsetToData:0,dataLength:s.count*4,flags:kCMBlockBufferAssureMemoryNowFlag,blockBufferOut:&block)==noErr,let block,
              CMBlockBufferReplaceDataBytes(with:s,blockBuffer:block,offsetIntoDestination:0,dataLength:s.count*4)==noErr,
              CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator:nil,dataBuffer:block,formatDescription:f,sampleCount:s.count/2,presentationTimeStamp:CMSampleBufferGetPresentationTimeStamp(b),packetDescriptions:nil,sampleBufferOut:&out)==noErr,let out
        else {throw Failure.message(tr("Nie można wyrównać głośności."))}
        return out
    }
    func mixed() async throws->AVAssetReaderAudioMixOutput? {
        let sounds = try await asset.loadTracks(withMediaType:.audio).filter{!$0.segments.isEmpty}
        guard !sounds.isEmpty else {return nil}
        let o = AVAssetReaderAudioMixOutput(audioTracks:sounds,audioSettings:Movie.pcm)
        o.audioMix = mix;o.audioTimePitchAlgorithm = .spectral;o.alwaysCopiesSampleData = false;return o
    }
    // Listens to the whole finished sound. Nothing when the film has none.
    func loudness(_ part:CMTimeRange? = nil,_ progress:((Double)->Void)? = nil) async throws->Loud? {
        guard let o = try await mixed() else {return nil}
        let reader = try AVAssetReader(asset:asset),long = max(0.001,asset.duration.seconds)
        reader.timeRange = part ?? CMTimeRange(start:.zero,duration:asset.duration);reader.add(o)
        guard reader.startReading() else {throw reader.error ?? Failure.message(tr("Nie można odczytać dźwięku."))}
        let m = LoudMeter()
        do {
            while let b = o.copyNextSampleBuffer() {
                try Task.checkCancellation()
                if let (s,at) = Movie.samples(b) {m.feed(s,at:at);progress?(min(1,Double(at)/Double(Loud.rate)/long))}
            }
        } catch {reader.cancelReading();throw error}
        guard reader.status == .completed else {throw reader.error ?? Failure.message(tr("Nie można odczytać dźwięku."))}
        return m.finish()
    }
}
