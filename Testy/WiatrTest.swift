import Foundation
import AVFoundation

@MainActor func testWind(_ dir:URL) async throws {
    let rate = 48000.0
    func write(_ name:String,_ seconds:Double,_ f:(Int)->Double) throws->URL {
        let u = dir.appendingPathComponent(name),n = Int(seconds*rate),format = AVAudioFormat(standardFormatWithSampleRate:rate,channels:2)!
        let file = try AVAudioFile(forWriting:u,settings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:rate,AVNumberOfChannelsKey:2,AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false],commonFormat:.pcmFormatFloat32,interleaved:false)
        let b = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(n))!;b.frameLength = AVAudioFrameCount(n)
        for i in 0..<n {let v = Float(f(i));b.floatChannelData![0][i] = v;b.floatChannelData![1][i] = v*0.5}
        try file.write(from:b);return u
    }
    // Strength of one tone, and of everything deep.
    func tone(_ s:[Double],_ hz:Double)->Double {var a = 0.0,b = 0.0;for (i,v) in s.enumerated() {let x = 2 * .pi*hz*Double(i)/rate;a += v*cos(x);b += v*sin(x)};return 2*(a*a+b*b).squareRoot()/Double(s.count)}
    func deep(_ s:[Double])->Double {stride(from:22.0,through:160,by:3).map{tone(s,$0)}.reduce(0){$0+$1*$1}.squareRoot()}
    func samples(_ u:URL) async throws->[Double] {let m = try await Media.read(u);var out:[Double] = [];try await Pcm.read(m,from:0,to:m.audioRange.duration.seconds,progress:{_ in}){s in for i in 0..<s.count/2 {out.append(Double(s[2*i]))}};return out}
    // Two voices of a tone under strong gusts.
    var brown = 0.0,seed = UInt32(7);func noise()->Double {seed = seed&*1664525&+1013904223;return Double(seed>>8)/Double(1<<23)-1}
    let windy = try write("wiatr.caf",6){i in
        let t = Double(i)/rate;brown = brown*0.996+noise()*0.03
        let x:Double = 2*Double.pi*t,voice:Double = 0.08*sin(440*x)+0.06*sin(1500*x),gust:Double = brown*(0.5+0.5*sin(t*2))
        return voice+gust
    }
    let store = PrepStore(folder:dir.appendingPathComponent("prep")),need = Prep(kind:.wind,path:windy.path,from:1,to:4,level:10)
    try await store.make(need);let f = store.find(need)!;let before = try await samples(windy),after = try await samples(f.url)
    check(same(Double(after.count)/rate,f.to-f.from,0.001) && f.from<=1 && f.to>=4,"długość \(after.count)")
    let a = Array(before[Int(rate)..<Int(4*rate)]),x = Int((1-f.from)*rate),b = Array(after[x..<x+a.count])
    let less = 20*log10(deep(b)/deep(a)),one = 20*log10(tone(b,440)/tone(a,440)),two = 20*log10(tone(b,1500)/tone(a,1500))
    check(less < -14 && abs(one)<1.5 && abs(two)<1,"wiatr \(less) dB, tony \(one) \(two)")
    // Nothing is moved in time: the tone keeps its phase.
    func phase(_ s:[Double])->Double {var p = 0.0,q = 0.0;for (i,v) in s.enumerated() {let y = 2 * .pi*1500*Double(i)/rate;p += v*cos(y);q += v*sin(y)};return atan2(p,q)}
    check(abs(phase(a)-phase(b))<0.05,"przesunięcie \(phase(a)-phase(b))")
    let clean = try write("czysty.caf",3){i in let x:Double = 2*Double.pi*Double(i)/rate;let a:Double = 0.2*sin(300*x),b:Double = 0.1*sin(2500*x);return a+b}
    let n2 = Prep(kind:.wind,path:clean.path,from:0,to:3,level:5);try await store.make(n2)
    let c0 = try await samples(clean),c1 = try await samples(store.find(n2)!.url);check(abs(20*log10(tone(c1,300)/tone(c0,300)))<0.5 && c1.count==c0.count,"czysty dźwięk bez zmian")
    print("OK • szum wiatru ciszej o \(Int(-less)) dB, głos bez zmian i w tym samym miejscu")

    // Speech from the system voice: silence, words, silence.
    let said = dir.appendingPathComponent("mowa.aiff"),run = Process();run.executableURL = URL(fileURLWithPath:"/usr/bin/say");run.arguments = ["-o",said.path,"Good morning everyone, today we are going to walk along the river and look at the old bridge."];try run.run();run.waitUntilExit()
    let voice = try await samples(said);check(voice.count>Int(rate*2),"głos systemowy");let long = Double(voice.count)/rate
    let film = dir.appendingPathComponent("film.mov"),quiet = try write("z-mowa.caf",3+long+3){i in let k = i-Int(3*rate);return k>=0 && k<voice.count ? voice[k]:0}
    // Longer than its text, so that the picture covers all of it.
    try await Lab.film(film,times:Lab.even(Int((6+long)*10),6000,60000),end:time(6+long),color:{_ in (0.2,0.4,0.6)})
    let talk = Prep(kind:.speech,path:quiet.path,from:0,to:6+long);try await store.make(talk);let spans = PrepShelf.shared.talk(quiet.path,0,6+long) ?? []
    check(!spans.isEmpty && abs(spans.first!.0-3)<0.6 && abs(spans.last!.1-(3+long))<0.7,"mowa od 3 do \(3+long): \(spans)")
    // Music goes down only under the words.
    let tune = try write("muzyka.caf",6+long){i in 0.3*sin(2 * .pi*880*Double(i)/rate)}
    var p = Project(clips:[try await Movie.probe(film)]);p.music = [try await Movie.probeSound(tune)];let id = try p.addMusic(p.music[0],at:0);p.layers[0].duck = 0.8
    p.layers.append(Layer(kind:.audio,clip:try await Movie.probeSound(quiet),anchor:p.clips[0].id,at:0,limit:6+long));p.layers[1].clip.volume = 0.02
    let needs = await p.preps();check(needs.map{$0.kind}==[.speech],"potrzebna tylko mowa");let m = try await Movie.make(p,smooth:SmoothStore(folder:store.folder))
    func heard(_ m:Movie) async throws->[Double] {
        let r = try AVAssetReader(asset:m.asset),o = AVAssetReaderAudioMixOutput(audioTracks:try await m.asset.loadTracks(withMediaType:.audio),audioSettings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:48000,AVNumberOfChannelsKey:1,AVLinearPCMBitDepthKey:32,AVLinearPCMIsFloatKey:true,AVLinearPCMIsNonInterleaved:false])
        o.audioMix = m.mix;r.add(o);r.startReading();var out:[Double] = []
        while let b = o.copyNextSampleBuffer() {guard let d = CMSampleBufferGetDataBuffer(b) else {continue};let n = CMBlockBufferGetDataLength(d)/4;var s = [Float](repeating:0,count:n);CMBlockBufferCopyDataBytes(d,atOffset:0,dataLength:n*4,destination:&s);out += s.map(Double.init)}
        return out
    }
    let mix = try await heard(m);func loud(_ t:Double)->Double {tone(Array(mix[Int(t*rate)..<Int((t+0.2)*rate)]),880)}
    let free = loud(1),under = loud(3+long/2),end = loud(5.5+long);check(abs(under/free-0.2)<0.03 && abs(end/free-1)<0.02,"muzyka \(free) → \(under) → \(end)")
    p.layers[0].clip.fadeIn = 1;p.layers[0].clip.fadeOut = 1;_ = try await Movie.make(p,smooth:SmoothStore(folder:store.folder));check(id==p.layers[0].id && p.stamped.version==11,"ściszanie razem ze ściemnieniem dźwięku")
    print("OK • muzyka pod mową ciszej do \(Int((under/free*100).rounded()))%, potem wraca")

    // The guide song and the metronome play only in the preview.
    p.layers.removeAll{$0.id != id};p.layers[0].duck = 0;p.layers[0].guide = true;p.metro = Metro(bpm:60,from:0.5)
    let shown = try await Movie.make(p,preview:true),done = try await Movie.make(p)
    let there = try await shown.asset.loadTracks(withMediaType:.audio).filter{!$0.segments.isEmpty}.count,away = try await done.asset.loadTracks(withMediaType:.audio).filter{!$0.segments.isEmpty}.count
    check(there==2 && away==0,"muzyka do montażu w pliku: \(there) \(away)");let clicks = try await samples(try p.metro!.sound(5));func peak(_ a:Double,_ b:Double)->Double {clicks[Int(a*rate)..<Int(b*rate)].map{abs($0)}.max()!}
    check(peak(0.5,0.55)>0.2 && peak(1.5,1.55)>0.1 && peak(0.7,1.4)<0.01 && peak(0.5,0.55)>peak(1.5,1.55),"metronom")
    print("OK • muzyka „tylko do montażu” i metronom są w podglądzie, a nie w gotowym filmie")
}
