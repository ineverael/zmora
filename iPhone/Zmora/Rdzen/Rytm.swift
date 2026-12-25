import Foundation
import AVFoundation
import Accelerate

// Beats of music, found from changes of timbre, so loud, evenly compressed music works too. Everything stays on this computer.
enum Beats {
    static let hz = 22050.0,window = 1024,hop = 220,pad = 1536
    static let step = 220/22050.0
    static let coarse = 8
    // A window reacts a little before its middle passes the attack. Measured on clicks and on dense music.
    static let lead = 0.002
    // Curves of a whole file, about 100 values a second. The file is read piece by piece.
    struct Curves {
        var origin = 0.0            // time of the first sound sample
        var onset:[Float] = []      // how much new sound begins
        var low:[Float] = []        // the same in the bass
        var level:[Float] = []      // dB
        var bands:[[Float]] = Array(repeating:[],count:Beats.coarse)   // dB
        func opens(_ k:Int)->Double {origin+Double(k*Beats.hop-Beats.pad)/Beats.hz}
        func time(_ k:Double)->Double {origin+(k*Double(Beats.hop)-Double(Beats.pad)+Double(Beats.window)/2)/Beats.hz+Beats.lead}
    }
    final class Reader {
        private(set) var curves = Curves()
        private var rest = [Float](repeating:0,count:Beats.pad)   // silence before the file begins
        private var before:[[Float]] = []
        private let setup = vDSP_create_fftsetup(10,FFTRadix(kFFTRadix2))!
        private var hann = [Float](repeating:0,count:Beats.window)
        private let edges:[Int]
        private let deep:Int
        init() {
            vDSP_hann_window(&hann,vDSP_Length(Beats.window),Int32(vDSP_HANN_NORM))
            // Bands grow with pitch, at least one line of the spectrum each.
            var e = [2]
            for i in 1...26 {
                let f = 40*pow(9000.0/40,Double(i)/26)
                e.append(max(e.last!+1,Int((f*Double(Beats.window)/Beats.hz).rounded())))
            }
            edges = e
            deep = max(1,e.firstIndex{Double($0)*Beats.hz/Double(Beats.window)>170} ?? 4)
        }
        deinit {vDSP_destroy_fftsetup(setup)}
        func begin(_ t:Double) {curves.origin = t}
        func add(_ s:[Float]) {
            rest += s
            let half = Beats.window/2,n = edges.count-1
            var at = 0
            var x = [Float](repeating:0,count:Beats.window),re = [Float](repeating:0,count:half),im = re,power = re
            while at+Beats.window<=rest.count {
                rest.withUnsafeBufferPointer{vDSP_vmul($0.baseAddress!+at,1,hann,1,&x,1,vDSP_Length(Beats.window))}
                re.withUnsafeMutableBufferPointer {r in im.withUnsafeMutableBufferPointer {i in
                    var z = DSPSplitComplex(realp:r.baseAddress!,imagp:i.baseAddress!)
                    x.withUnsafeBytes{vDSP_ctoz($0.bindMemory(to:DSPComplex.self).baseAddress!,2,&z,1,vDSP_Length(half))}
                    vDSP_fft_zrip(setup,&z,1,10,FFTDirection(FFT_FORWARD))
                    vDSP_zvmags(&z,1,&power,1,vDSP_Length(half))
                }}
                power[0] = 0
                var now = [Float](repeating:0,count:n),wide = [Float](repeating:0,count:Beats.coarse),total:Float = 0
                let scale = 1/Float(Beats.window*Beats.window)
                for b in 0..<n {
                    var sum:Float = 0
                    for k in edges[b]..<min(half,edges[b+1]) {sum += power[k]}
                    sum *= scale;total += sum;wide[b*Beats.coarse/n] += sum
                    now[b] = log10(1+20000*sum)
                }
                var rise:Float = 0,bass:Float = 0
                if before.count==2 {
                    for b in 0..<n {let d = max(0,now[b]-before[0][b]);rise += d;if b<deep {bass += d}}
                    before.removeFirst()
                }
                before.append(now)
                curves.onset.append(rise/Float(n));curves.low.append(bass/Float(deep))
                curves.level.append(10*log10(total+1e-7))
                for i in 0..<Beats.coarse {curves.bands[i].append(10*log10(wide[i]+1e-6))}
                at += Beats.hop
            }
            rest.removeFirst(at)
        }
        func finish()->Curves {add([Float](repeating:0,count:Beats.window));return curves}
    }
    struct Found {
        var beats:[Double] = []      // file time
        var bars:[Double] = []
        var entries:[(Double,Double)] = []
        var tempo = 0.0
        var other:Double?
        var sure = 0.0
        var barSure = 0.0
        var reason:String?           // set when there is no rhythm
        static func none(_ r:String)->Found {var f = Found();f.reason = r;return f}
    }
    private static func smooth(_ v:[Float],_ s:Double)->[Float] {
        let r = max(1,Int((s*3).rounded(.up)))
        let k = (-r...r).map{Float(exp(-0.5*pow(Double($0)/s,2)))},sum = k.reduce(0,+)
        let wide = [Float](repeating:0,count:r)+v+[Float](repeating:0,count:r)
        var out = [Float](repeating:0,count:v.count)
        vDSP_conv(wide,1,k.map{$0/sum},1,&out,1,vDSP_Length(v.count),vDSP_Length(k.count));return out
    }
    // Only sound between two moments of the file is used, so nothing outside can show in the result.
    static func find(_ c:Curves,from:Double,to:Double)->Found {
        let end = Double(window)/hz,all = c.onset.count
        guard all>0 else {return .none("brak dźwięku")}
        let start = from<=c.origin+0.002 ? 0:max(0,Int(((from-c.origin)*hz+Double(pad))/Double(hop)).advanced(by:1))
        var stop = min(all,Int(((to-c.origin)*hz+Double(pad)-end*hz)/Double(hop))+1)
        while stop>start,c.opens(stop-1)+end>to+0.03 {stop -= 1}
        // The first two frames compare with frames outside.
        let a = start==0 ? 0:start+2,n = stop-a
        guard Double(n)*step>=4 else {return .none("za krótki fragment, potrzeba co najmniej 4 s")}
        let level = Array(c.level[a..<stop]),loud = level.max() ?? -70
        guard loud > -50 else {return .none("cisza")}
        // Slow changes away, then one common scale.
        let raw = smooth(Array(c.onset[a..<stop]),1.2),slow = smooth(raw,30)
        var x = zip(raw,slow).map{max(0,$0-$1)}
        let dev = (x.reduce(Float(0)){$0+$1*$1}/Float(n)).squareRoot()
        guard dev>0.0005 else {return .none("brak wyraźnych uderzeń")}
        x = x.map{min(6,$0/dev)}

        // Tempo: how well the curve repeats itself, in windows, so small drifts do not blur it.
        let least = Int(60/200/step),most = Int((60/60/step).rounded(.up)),span = min(n,Int(10/step)),far = min(most+2,span/2)
        var sum = [Double](repeating:0,count:most+3),count = 0.0
        for w in stride(from:0,through:n-span,by:max(1,span/2)) {
            var y = Array(x[w..<w+span]);let mean = y.reduce(0,+)/Float(span);y = y.map{$0-mean}
            let zero = y.reduce(Float(0)){$0+$1*$1}
            guard zero>Float(span)*0.02 else {continue}
            for l in least-2...far {
                var v:Float = 0
                y.withUnsafeBufferPointer{p in vDSP_dotpr(p.baseAddress!,1,p.baseAddress!+l,1,&v,vDSP_Length(span-l))}
                sum[l] += Double(v/zero)*Double(span)/Double(span-l)
            }
            count += 1
        }
        guard count>0 else {return .none("brak wyraźnych uderzeń")}
        let ac = sum.map{$0/count}
        func bpm(_ l:Double)->Double {60/(l*step)}
        func taste(_ l:Double)->Double {exp(-0.5*pow(log2(bpm(l)/120)/0.9,2))}
        var peaks:[(lag:Double,power:Double)] = []
        for l in least-1...far-1 where ac[l]>0.05 && ac[l]>=ac[l-1] && ac[l]>ac[l+1] {
            let down = ac[l-1]+ac[l+1]-2*ac[l],lag = Double(l)+(down<0 ? (ac[l-1]-ac[l+1])/(2*down):0)
            if (59...202).contains(bpm(lag)) {peaks.append((lag,ac[l]))}
        }
        guard var best = peaks.max(by:{$0.power*taste($0.lag)<$1.power*taste($1.lag)}) else {return .none("nierówne uderzenia")}
        func near(_ l:Double)->(lag:Double,power:Double)? {peaks.filter{abs($0.lag/l-1)<0.05}.max{$0.power<$1.power}}
        // Twice as fast when the beats between are nearly as strong.
        if let h = near(best.lag/2),h.power>best.power*0.72 {best = h}
        let other = peaks.filter{abs($0.lag/best.lag-1)>0.1}.max{$0.power*taste($0.lag)<$1.power*taste($1.lag)}

        // Beats: the chain that meets the strongest beginnings with even steps. Steps may drift.
        let period = best.lag,local = smooth(x,max(1,period/32)),near0 = Int(period/2),near1 = Int(period*2)
        let cost = (0...near1+1).map{$0<near0 ? Float(-1e6):Float(-60*pow(log(Double(max(1,$0))/period),2))}
        var score = local,back = [Int](repeating:-1,count:n)
        for t in 0..<n {
            var top = -Float.infinity,who = -1
            var d = near0;while d<=near1,t-d>=0 {let v = score[t-d]+cost[d];if v>top {top = v;who = t-d};d += 1}
            if who>=0,top>0 {score[t] += top;back[t] = who}
        }
        var t = (max(0,n-Int(period))..<n).max{score[$0]<score[$1]} ?? n-1,chain:[Int] = []
        while t>=0 {chain.append(t);t = back[t]}
        chain.reverse()
        // Beats in silence before and after the music are not beats.
        let meets = chain.map{k in local[max(0,k-3)...min(n-1,k+3)].max() ?? 0},typical = meets.sorted()[meets.count/2]
        while let k = chain.first,(local[max(0,k-3)...min(n-1,k+3)].max() ?? 0)<typical*0.3 {chain.removeFirst()}
        while let k = chain.last,(local[max(0,k-3)...min(n-1,k+3)].max() ?? 0)<typical*0.3 {chain.removeLast()}
        guard chain.count>=6 else {return .none("za mało równych uderzeń")}
        // To the nearest real beginning of a sound.
        var hit = 0,exact:[Double] = []
        for k in chain {
            let low = max(1,k-4),high = min(n-2,k+4)
            guard low<=high,let m = (low...high).max(by:{x[$0]<x[$1]}),x[m]>=max(0.4,typical*0.3) else {exact.append(Double(k));continue}
            hit += 1
            let down = Double(x[m-1]+x[m+1]-2*x[m])
            exact.append(Double(m)+(down<0 ? min(0.5,max(-0.5,Double(x[m-1]-x[m+1])/(2*down))):0))
        }
        let steps = zip(exact,exact.dropFirst()).map{$1-$0},middle = steps.sorted()[steps.count/2]
        let even = Double(steps.filter{abs($0/middle-1)<0.12}.count)/Double(steps.count)
        let share = Double(hit)/Double(chain.count)
        var f = Found()
        f.sure = min(1,max(0,best.power*1.15))*share*even
        guard best.power>=0.24,share>=0.55,even>=0.7,f.sure>=0.2 else {return .none("uderzenia są nierówne albo zbyt słabe")}
        // The mean step is exact even where single frames are not.
        let mean = (exact.last!-exact.first!)/Double(exact.count-1)
        f.tempo = bpm(mean)
        f.other = other.map{f.tempo*best.lag/$0.lag}
        var beats = exact.map{c.time($0+Double(a))}
        // A beat exactly at the cut has no silence before it to be heard against, so it is added from the step.
        if start>0,let first = beats.first {
            let guess = first-(beats[1]-first)
            if abs(guess-from)<0.05,level.prefix(8).max() ?? -70>loud-25 {beats.insert(max(from,guess),at:0);exact.insert(exact[0]-steps[0],at:0)}
        }
        // Bars of four: the bass and the accent decide.
        let bass = smooth(Array(c.low[a..<stop]),1.2)
        func power(_ v:[Float],_ k:Double)->Double {
            let m = Int(k.rounded());guard m+3>=0,m-3<n else {return 0}
            return Double(v[max(0,m-3)...min(n-1,max(0,m+3))].max() ?? 0)
        }
        let deep = exact.map{power(bass,$0)},whole = exact.map{power(raw,$0)}
        let deepMean = max(1e-6,deep.reduce(0,+)/Double(deep.count)),wholeMean = max(1e-6,whole.reduce(0,+)/Double(whole.count))
        let sums = (0..<4).map{p->Double in
            let k = Array(stride(from:p,to:exact.count,by:4));guard !k.isEmpty else {return 0}
            return k.reduce(0.0){$0+0.65*deep[$1]/deepMean+0.35*whole[$1]/wholeMean}/Double(k.count)
        }
        let order = (0..<4).sorted{sums[$0]>sums[$1]}
        f.barSure = exact.count>=8 ? min(1,max(0,(sums[order[0]]-sums[order[1]])*1.5)):0
        f.bars = stride(from:order[0],to:beats.count,by:4).map{beats[$0]}
        f.beats = beats
        // Strong entries: the sound after a beat is clearly fuller than in the bars before it.
        let marks = exact.map{min(n,max(0,Int($0.rounded())))}
        let bands = (0..<coarse).map{Array(c.bands[$0][a..<stop])}
        func sound(_ i:Int,_ j:Int)->[Double]? {
            let p = marks[max(0,i)],q = j<marks.count ? marks[j]:min(n,marks.last!+Int(middle))
            guard q-p>=8 else {return nil}
            return bands.map{b in Double(b[p..<q].reduce(0,+))/Double(q-p)}
        }
        var jumps = [Double](repeating:0,count:marks.count)
        for i in 2..<max(3,marks.count-1) where i<marks.count {
            guard let old = sound(i-8,i),let new = sound(i,i+4) else {continue}
            var rise = 0.0
            for b in 0..<coarse {rise += max(0,min(20,new[b]-old[b]))}
            jumps[i] = rise/Double(coarse)
        }
        for i in jumps.indices where jumps[i]>=2.5 && jumps[i]>=(jumps[max(0,i-4)...min(jumps.count-1,i+4)].max() ?? 0) {f.entries.append((beats[i],min(1,jumps[i]/10)))}
        if f.entries.count>40 {let floor = f.entries.map{$0.1}.sorted(by:>)[39];f.entries.removeAll{$0.1<floor}}
        return f
    }
}
// Curves of files stay in memory between questions, like the waveforms.
actor Rhythm {
    static let shared = Rhythm()
    private var items:[String:Task<Beats.Curves,Error>] = [:]
    func curves(_ path:String) async throws->Beats.Curves {
        guard let stamp = MediaCache.stamp(path) else {throw Failure.message(tr("Brakuje pliku z dźwiękiem."))}
        let key = path+"|"+stamp
        let t:Task<Beats.Curves,Error>
        if let known = items[key] {t = known}
        else {
            t = Task.detached(priority:.utility) {try await Rhythm.read(path)}
            if items.count>20 {items.removeAll()}
            items[key] = t
        }
        do {return try await withTaskCancellationHandler {try await t.value} onCancel:{t.cancel()}}
        catch {items[key] = nil;throw error}
    }
    static func read(_ path:String) async throws->Beats.Curves {
        let m = try await MediaCache.shared.get(path)
        guard let track = m.audio else {return Beats.Curves()}
        let reader = try AVAssetReader(asset:m.asset)
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:Beats.hz,AVNumberOfChannelsKey:1,
            AVLinearPCMBitDepthKey:32,AVLinearPCMIsFloatKey:true,AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else {throw reader.error ?? Failure.message(tr("Nie można odczytać dźwięku."))}
        let beats = Beats.Reader();var first = true
        while let b = output.copyNextSampleBuffer() {
            if Task.isCancelled {reader.cancelReading();throw CancellationError()}
            guard let d = CMSampleBufferGetDataBuffer(b) else {continue}
            if first {first = false;beats.begin(CMSampleBufferGetPresentationTimeStamp(b).seconds)}
            let n = CMBlockBufferGetDataLength(d)/4
            guard n>0 else {continue}
            var s = [Float](repeating:0,count:n)
            CMBlockBufferCopyDataBytes(d,atOffset:0,dataLength:n*4,destination:&s)
            autoreleasepool{beats.add(s)}
        }
        guard reader.status == .completed else {throw reader.error ?? Failure.message(tr("Nie można odczytać dźwięku."))}
        return beats.finish()
    }
}
extension Probe {
    // Beats of one item at their place on the timeline. Computed only from the sound inside the allowed part.
    static func rhythm(_ i:Reach.Item) async throws->[String:Any] {
        guard !i.clip.muted else {return ["element":i.label,"dzwiek":"wyciszony"]}
        let m = try await MediaCache.shared.get(i.clip.path)
        guard m.audio != nil else {return ["element":i.label,"dzwiek":"brak"]}
        let curves = try await Rhythm.shared.curves(i.clip.path),c = i.clip
        let f = Beats.find(curves,from:c.source(at:i.from),to:c.source(at:i.to))
        if let why = f.reason {return ["element":i.label,"rytm":"nie wykryto","powod":why]}
        func place(_ t:Double)->Double? {
            let x = c.moment(of:t)
            return x>=i.from-0.0005 && x<i.to ? Assistant.round(i.start+x):nil
        }
        let beats = f.beats.compactMap(place)
        guard beats.count<=600 else {throw Failure.message("W tym zakresie jest \(beats.count) uderzeń, najwyżej 600. "+(i.label.hasPrefix("M") ? "Podaj krótszy odcinek w polach od i do.":"Poproś użytkownika o węższy zakres od–do w zakładce AI."))}
        guard beats.count>=6 else {return ["element":i.label,"rytm":"nie wykryto","powod":"za mało równych uderzeń"]}
        // Speed of the clip changes the tempo that is heard.
        let tempo = 60*Double(beats.count-1)/(beats.last!-beats.first!)
        var d:[String:Any] = ["element":i.label,"tempo":(tempo*10).rounded()/10,"pewnosc":(f.sure*100).rounded()/100,"uderzenia_s":beats,
            "takty_s":f.bars.compactMap(place),"pewnosc_taktu":(f.barSure*100).rounded()/100,
            "mocne_wejscia":f.entries.compactMap{e in place(e.0).map{["t":$0,"sila":(e.1*100).rounded()/100]}}]
        if let o = f.other {d["tempo_inne"] = (o*tempo/f.tempo*10).rounded()/10}
        return d
    }
}
extension Beats {
    // Beats of a whole recording, for the marks on the timeline.
    static func whole(_ c:Clip) async throws->Found {
        find(try await Rhythm.shared.curves(c.path),from:c.start,to:c.end)
    }
}
extension Project {
    struct Mark:Equatable {let t:Double;let strong:Bool}
    // Beats of one sound at their place in its visible part.
    static func marks(_ c:Clip,_ f:Beats.Found)->[Mark] {
        guard f.reason==nil else {return []}
        return f.beats.compactMap{b in
            guard b>=c.start,b<c.end else {return nil}
            return Mark(t:c.moment(of:b),strong:f.bars.contains{abs($0-b)<0.02})
        }
    }
    // The same on the timeline, for everything that is measured.
    func marks(_ found:[String:Beats.Found])->[Double] {
        rhythm.map{$0.t}+layers.filter{l in sort(l) == .muzyka && !taps.contains{$0.path==l.clip.path}}.flatMap{(l:Layer)->[Double] in
            guard let f = found[l.clip.path],let (at,c) = visible(l) else {return []}
            return Project.marks(c,f).map{at+$0.t}
        }
    }
}
