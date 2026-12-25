import Foundation
import AVFoundation
import Accelerate
import SoundAnalysis

// Sound of one part of a recording in even pieces of 48 kHz stereo, with silence where the recording has none.
enum Pcm {
    static let rate = 48000.0
    static func read(_ m:Media,from:Double,to:Double,progress:(Double)->Void,_ take:([Float]) throws->Void) async throws {
        guard let track = m.audio else {throw Failure.message(tr("Brak dźwięku."))}
        let reader = try AVAssetReader(asset:m.asset)
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:rate,AVNumberOfChannelsKey:2,
            AVLinearPCMBitDepthKey:32,AVLinearPCMIsFloatKey:true,AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false])
        output.alwaysCopiesSampleData = false
        reader.timeRange = CMTimeRange(start:time(from),end:time(to));reader.add(output)
        guard reader.startReading() else {throw reader.error ?? Failure.message(tr("Nie można odczytać dźwięku."))}
        let all = Int(((to-from)*rate).rounded());var done = 0,count = 0
        while done<all,let b = output.copyNextSampleBuffer() {
            if Task.isCancelled {reader.cancelReading();throw CancellationError()}
            guard let d = CMSampleBufferGetDataBuffer(b) else {continue}
            let n = CMBlockBufferGetDataLength(d)/8
            guard n>0 else {continue}
            var s = [Float](repeating:0,count:n*2);CMBlockBufferCopyDataBytes(d,atOffset:0,dataLength:n*8,destination:&s)
            let at = Int(((CMSampleBufferGetPresentationTimeStamp(b).seconds-from)*rate).rounded())
            if at>done+2 {let gap = min(all,at)-done;try take([Float](repeating:0,count:gap*2));done += gap}
            let skip = max(0,done-at),use = min(n-skip,all-done)
            guard use>0,at+n>done else {continue}
            try take(skip==0 && use==n ? s:Array(s[skip*2..<(skip+use)*2]));done += use
            count += 1;if count%20==0 {progress(min(0.99,Double(done)/Double(all)))}
        }
        guard reader.status != .failed else {throw reader.error ?? Failure.message(tr("Nie można odczytać dźwięku do końca."))}
        reader.cancelReading()
        if done<all {try take([Float](repeating:0,count:(all-done)*2))}
    }
}
// Wind on a microphone: strong, uneven, and deep. Its lowest part, where nobody speaks, says how much of it lies higher.
final class Wind {
    static let window = 2048,hop = 512
    private let forth:vDSP_DFT_Setup,back:vDSP_DFT_Setup,shape:[Float],strength:Double
    private var left = [Float](repeating:0,count:Wind.window-Wind.hop),right = [Float](repeating:0,count:Wind.window-Wind.hop)
    private var tailL = [Float](repeating:0,count:Wind.window),tailR = [Float](repeating:0,count:Wind.window)
    private var gains = [Float](repeating:1,count:Wind.window/2+1),skip = Wind.window-Wind.hop
    init(_ strength:Double) {
        self.strength = strength
        forth = vDSP_DFT_zop_CreateSetup(nil,vDSP_Length(Wind.window),.FORWARD)!;back = vDSP_DFT_zop_CreateSetup(nil,vDSP_Length(Wind.window),.INVERSE)!
        // The square root of a Hann window on both sides adds up to a constant.
        shape = (0..<Wind.window).map{Float(sin(Double.pi*Double($0)/Double(Wind.window)))}
    }
    deinit {vDSP_DFT_DestroySetup(forth);vDSP_DFT_DestroySetup(back)}
    // Left and right go through one transform as its two parts. The gains are common, so the stereo picture stays.
    func add(_ s:[Float])->[Float] {
        for i in 0..<s.count/2 {left.append(s[2*i]);right.append(s[2*i+1])}
        let n = Wind.window;var out:[Float] = [],at = 0
        var re = [Float](repeating:0,count:n),im = re,fr = re,fi = re
        while at+n<=left.count {
            for i in 0..<n {re[i] = left[at+i]*shape[i];im[i] = right[at+i]*shape[i]}
            vDSP_DFT_Execute(forth,re,im,&fr,&fi)
            weigh(fr,fi)
            for k in 0...n/2 {fr[k] *= gains[k];fi[k] *= gains[k];if k>0,k<n/2 {fr[n-k] *= gains[k];fi[n-k] *= gains[k]}}
            vDSP_DFT_Execute(back,fr,fi,&re,&im)
            let scale = 1/Float(n)/2*1
            for i in 0..<n {tailL[i] += re[i]*shape[i]*scale;tailR[i] += im[i]*shape[i]*scale}
            for i in 0..<Wind.hop {if skip>0 {skip -= 1} else {out.append(tailL[i]);out.append(tailR[i])}}
            tailL.removeFirst(Wind.hop);tailR.removeFirst(Wind.hop)
            tailL += [Float](repeating:0,count:Wind.hop);tailR += [Float](repeating:0,count:Wind.hop)
            at += Wind.hop
        }
        left.removeFirst(at);right.removeFirst(at)
        return out
    }
    private func weigh(_ r:[Float],_ i:[Float]) {
        let n = Wind.window,step = Pcm.rate/Double(n)
        func size(_ k:Int)->Double {let m = (n-k)%n;return Double((r[k]*r[k]+i[k]*i[k]+r[m]*r[m]+i[m]*i[m])/2).squareRoot()}
        // 23 to 70 Hz.
        let deep = (size(1)+size(2)+size(3))/3,floor = pow(10,-(6+20*strength)/20),cut = 70+50*strength
        for k in 0...n/2 {
            let f = Double(k)*step
            var g = 1.0
            if f<4000 {
                let near = k>0 && k<n/2 ? max(size(k),(size(k-1)+size(k+1))/2):size(k)
                let wind = deep*pow(50/max(50,f),1.25)*(0.6+0.9*strength)
                g = max(floor,1-wind/max(near,1e-9))
                let x = pow(max(1,f)/cut,4);g *= floor+(1-floor)*x/(1+x)
            }
            // A gust is stopped at once, and let go slowly.
            let was = Double(gains[k]);gains[k] = Float(g<was ? was+(g-was)*0.8:was+(g-was)*0.35)
        }
    }
    static func clean(_ m:Media,from:Double,to:Double,strength:Double,into url:URL,progress:@escaping (Double)->Void) async throws {
        let w = Wind(strength),format = AVAudioFormat(standardFormatWithSampleRate:Pcm.rate,channels:2)!
        var file:AVAudioFile? = try AVAudioFile(forWriting:url,settings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:Pcm.rate,AVNumberOfChannelsKey:2,
            AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false],commonFormat:.pcmFormatFloat32,interleaved:false)
        let all = Int(((to-from)*Pcm.rate).rounded());var written = 0
        func put(_ s:[Float]) throws {
            let n = min(s.count/2,all-written);guard n>0 else {return}
            let b = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(n))!;b.frameLength = AVAudioFrameCount(n)
            let l = b.floatChannelData![0],r = b.floatChannelData![1]
            for i in 0..<n {l[i] = max(-1,min(1,s[2*i]));r[i] = max(-1,min(1,s[2*i+1]))}
            try file!.write(from:b);written += n
        }
        try await Pcm.read(m,from:from,to:to,progress:progress){try put(w.add($0))}
        while written<all {try put(w.add([Float](repeating:0,count:Wind.window*2)))}
        file = nil
    }
}
// Where somebody speaks. The system recognises it on this computer.
struct Speech:Codable,Equatable {
    var from:Double
    var to:Double
    var spans:[[Double]]
    private final class Listener:NSObject,SNResultsObserving {
        var found:[(Double,Double,Double)] = [],problem:Error?
        func request(_ request:SNRequest,didProduce result:SNResult) {
            guard let r = result as? SNClassificationResult else {return}
            let sure = r.classification(forIdentifier:"speech")?.confidence ?? 0
            found.append((r.timeRange.start.seconds,r.timeRange.end.seconds,sure))
        }
        func request(_ request:SNRequest,didFailWithError error:Error) {problem = error}
    }
    static func measure(_ m:Media,from:Double,to:Double,progress:@escaping (Double)->Void) async throws->Speech {
        let format = AVAudioFormat(standardFormatWithSampleRate:Pcm.rate,channels:1)!,a = SNAudioStreamAnalyzer(format:format),l = Listener()
        let r = try SNClassifySoundRequest(classifierIdentifier:.version1)
        r.overlapFactor = 0.75;r.windowDuration = time(1)
        try a.add(r,withObserver:l)
        var at:AVAudioFramePosition = 0
        // Silence at the end lets the last window finish.
        func give(_ s:[Float]) {
            let n = s.count/2,b = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(n))!;b.frameLength = AVAudioFrameCount(n)
            for i in 0..<n {b.floatChannelData![0][i] = (s[2*i]+s[2*i+1])/2}
            a.analyze(b,atAudioFramePosition:at);at += AVAudioFramePosition(n)
        }
        try await Pcm.read(m,from:from,to:to,progress:progress){give($0)}
        give([Float](repeating:0,count:48000*2));a.completeAnalysis()
        if let e = l.problem {throw e}
        var spans:[[Double]] = []
        for (s,e,sure) in l.found where sure>0.45 {
            // The window is longer than a word, so its edges are not speech yet.
            let x = from+s+0.2,y = min(to,from+e-0.2)
            guard y>x else {continue}
            if let last = spans.last,x<=last[1]+0.3 {spans[spans.count-1][1] = max(last[1],y)} else {spans.append([x,y])}
        }
        return Speech(from:from,to:to,spans:spans)
    }
}
