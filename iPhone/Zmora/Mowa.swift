import SwiftUI
import AVFoundation
import Speech

// Speech turned into titles: what is said in the film, or what the user says while the film plays.

// The sound thread gives its pieces here. Seconds are counted from the first of them.
final class EarPipe:@unchecked Sendable {
    private let lock = NSLock();private var r:SFSpeechAudioBufferRecognitionRequest?,past = 0.0,first:Double?,kept:[AVAudioPCMBuffer] = [],before = 0.0,ended = false
    var level:(@Sendable (Double)->Void)?
    // Returns how much sound went by before this request. again: the new one gets everything the last one got, because that one failed.
    func set(_ x:SFSpeechAudioBufferRecognitionRequest?,again:Bool = false)->Double {
        lock.lock();defer {lock.unlock()}
        if again {for b in kept {x?.append(b)};if ended {x?.endAudio()}} else {kept = [];before = past}
        r = x;return before
    }
    func end() {lock.lock();ended = true;r?.endAudio();lock.unlock()}
    var began:Double? {lock.lock();defer {lock.unlock()};return first}
    var seconds:Double {lock.lock();defer {lock.unlock()};return past}
    func add(_ b:AVAudioPCMBuffer,at host:Double) {
        lock.lock();if first==nil {first = host};past += Double(b.frameLength)/b.format.sampleRate;r?.append(b);if past-before<70 {kept.append(b)};lock.unlock()
        guard let level,let d = b.floatChannelData?[0],b.frameLength>0 else {return}
        var top:Float = 0;for i in stride(from:0,to:Int(b.frameLength),by:4) {top = max(top,abs(d[i]))}
        level(min(1,Double(top)*3))
    }
}
// Listens and remembers when every word was said. Apple ends a request after a longer time or a silence, then a new one takes over.
@MainActor final class Ear {
    let pipe = EarPipe()
    private(set) var done:[Said] = [],live:[Said] = []
    private let ear:SFSpeechRecognizer
    private var request:SFSpeechAudioBufferRecognitionRequest?,task:SFSpeechRecognitionTask?,base = 0.0,turn = 0,running = false,over = false,failures = 0
    // Some phones say they know Polish by themselves and then do not. Then Apple helps through the internet, as the permission says.
    private static var alone = true
    private(set) var failure:Error?
    var changed:(()->Void)?
    init() throws {
        guard let e = SFSpeechRecognizer(locale:Language.now.speech),e.isAvailable else {throw Failure.message(tr("iPhone nie rozpoznaje teraz mowy. Sprawdź internet i spróbuj ponownie."))}
        ear = e
    }
    func start() {running = true;listen()}
    private func listen(again:Bool = false) {
        turn += 1;let mine = turn,r = SFSpeechAudioBufferRecognitionRequest()
        r.shouldReportPartialResults = true;r.addsPunctuation = true;r.taskHint = .dictation;let local = Ear.alone && ear.supportsOnDeviceRecognition;r.requiresOnDeviceRecognition = local
        request = r;base = pipe.set(r,again:again);let began = Date()
        task = ear.recognitionTask(with:r) {[weak self] result,error in
            let all = result?.bestTranscription.segments.map{Said(text:$0.substring,from:$0.timestamp,to:$0.timestamp+$0.duration)} ?? []
            // With this the phone closes a sentence and begins to count the words anew.
            let whole = result?.speechRecognitionMetadata != nil,last = result?.isFinal ?? false
            Task {@MainActor [weak self] in
                guard let self,mine==self.turn else {return}
                self.take(all,closed:whole || last)
                guard last || error != nil else {return}
                let empty = self.live.isEmpty && !self.done.contains{$0.from>=self.base}
                self.commit(self.live)
                if let error,!last,empty,local,(error as NSError).code != 1110 {Ear.alone = false;return self.listen(again:true)}
                if let error,!last {
                    self.failures = Date().timeIntervalSince(began)<1.5 ? self.failures+1:0
                    // Silence is not a fault.
                    if (error as NSError).code != 1110 {self.failure = error}
                }
                if self.running,self.failures<3 {self.listen()} else {self.over = true}
            }
        }
    }
    private func take(_ all:[Said],closed:Bool) {
        let all = all.flatMap{Ear.parted($0)};guard !all.isEmpty else {return}
        let n = all.map{Said(text:$0.text,from:$0.from+base,to:$0.to+base)}
        // The phone sometimes drops what it heard and starts again after a pause. What it had is kept.
        if live.count>3,n.count<live.count/2,n[0].text.lowercased() != live[0].text.lowercased() {commit(live)}
        if closed {live = n;commit(n)} else {live = n}
        changed?()
    }
    private static func parted(_ s:Said)->[Said] {
        let w = s.text.split(separator:" ").map(String.init);guard w.count>1 else {return w.isEmpty ? []:[s]}
        let k = (s.to-s.from)/Double(w.count);return w.indices.map{Said(text:w[$0],from:s.from+k*Double($0),to:s.from+k*Double($0+1))}
    }
    private func commit(_ all:[Said]) {
        guard !all.isEmpty else {return}
        live = [];var all = all;let start = max(base,done.last?.to ?? 0)
        // Without times of their own the words share the time that went by.
        if all.allSatisfy({$0.from-base<0.001}) {
            let letters = Double(all.reduce(0){$0+$1.text.count+1}),long = min(max(0.3,pipe.seconds-start),letters*0.085);var at = max(start,pipe.seconds-long)
            for i in all.indices {let d = long*Double(all[i].text.count+1)/letters;all[i].from = at;all[i].to = at+d*0.9;at += d}
        }
        done.removeAll{$0.from>=all[0].from-0.01};done += all
    }
    // The rest of the words comes a moment after the sound ends.
    func finish(within s:Double) async->[Said] {
        running = false;pipe.end()
        for _ in 0..<Int(s*20) where !over && !Task.isCancelled {try? await Task.sleep(for:.milliseconds(50))}
        commit(live);turn += 1;_ = pipe.set(nil);task?.cancel();task = nil;request = nil
        return done
    }
    func drop() {running = false;turn += 1;_ = pipe.set(nil);task?.cancel();task = nil;request = nil}
}
@MainActor final class Listener:ObservableObject {
    enum State:Equatable {case none,film(Double),live,ending}
    @Published private(set) var state = State.none
    @Published private(set) var line = ""
    @Published private(set) var loud = 0.0
    @Published private(set) var silent = false      // the film makes no sound, or the microphone would hear it
    @Published private(set) var rolling = false     // the film really moves, so words have a place
    @Published var denied = false
    private var work:Task<Void,Never>?,ear:Ear?,engine:AVAudioEngine?,tapped = false,clock:Timer?,pairs:[(host:Double,film:Double)] = [],from = 0.0,watches:[NSObjectProtocol] = []
    private var known:(key:[String],words:[Said])?
    var busy:Bool {state != .none}
    static var trouble:Failure {.message(tr("iPhone nie rozpoznał mowy. Sprawdź internet i spróbuj ponownie."))}

    // MARK: speech in the film
    // Every shot with sound, and sounds that are not music, one short piece after another.
    func film(_ p:Project,_ tell:((Double)->Void)? = nil) async throws->[Said] {
        struct Bit {let c:Clip,at:Double,a:Double,b:Double}
        let key = Listener.key(p);if let known,known.key==key {return known.words}
        guard await Dictation.allowed() else {denied = true;throw Failure.message(tr("Brak zgody na rozpoznawanie mowy. Włączysz ją w Ustawieniach iPhone'a."))}
        var bits:[Bit] = []
        for (at,c) in Listener.sources(p) {
            guard (try? await MediaCache.shared.get(c.path))?.audio != nil,let peaks = try? await Waves.shared.peaks(c.path) else {continue}
            for (a,b) in Listener.cuts(peaks,Double(Waves.rate),c.start,c.end) {bits.append(Bit(c:c,at:at,a:a,b:b))}
        }
        guard !bits.isEmpty else {throw Failure.message(tr("W filmie nie ma dźwięku, w którym można szukać mowy."))}
        var out:[Said] = [];let all = bits.reduce(0){$0+$1.b-$1.a};var past = 0.0,wrong:Error?,good = false
        for x in bits {
            try Task.checkCancellation()
            let e = try Ear();e.start()
            let read = Task.detached {try await Listener.read(x.c.path,x.a,x.b,e.pipe)}
            try await withTaskCancellationHandler {try await read.value} onCancel:{read.cancel()}
            let words = await e.finish(within:20+(x.b-x.a))
            if e.failure != nil,words.isEmpty {wrong = Listener.trouble} else {good = true}
            for w in words {
                let a = x.a+w.from,b = min(x.c.end,x.a+w.to);guard a<x.c.end-0.02 else {continue}
                out.append(Said(text:w.text,from:x.at+x.c.moment(of:a),to:x.at+x.c.moment(of:max(a,b))))
            }
            past += x.b-x.a;tell?(past/all)
        }
        try Task.checkCancellation()
        if !good,let wrong {throw wrong}
        out.sort{$0.from<$1.from};known = (key,out);return out
    }
    private static func sources(_ p:Project)->[(Double,Clip)] {
        p.clips.enumerated().compactMap{i,c in c.muted || c.still || c.volume<0.02 ? nil:(p.offset(i),c)}
            + p.layers.compactMap{l in l.kind == .audio && !l.clip.muted && !l.guide && l.clip.volume>0.02 && p.sort(l) != .muzyka ? p.visible(l):nil}
    }
    private static func key(_ p:Project)->[String] {sources(p).map{"\($0.0) \($0.1.path) \($0.1.start) \($0.1.end) \($0.1.speed) \($0.1.speedEnd)"}}
    // Pieces of up to 25 s that end in a quiet place, so no word is cut. Silence is left out.
    nonisolated static func cuts(_ peaks:[Float],_ rate:Double,_ from:Double,_ to:Double)->[(Double,Double)] {
        var out:[(Double,Double)] = [],a = from
        while to-a>0.3 {
            var b = to
            if to-a>25 {
                let low = max(0,min(peaks.count-1,Int((a+12)*rate))),high = max(low,min(peaks.count-1,Int((a+25)*rate)))
                func around(_ i:Int)->Float {peaks[max(0,i-6)...min(peaks.count-1,i+6)].max() ?? 0}
                b = Double((low...high).min{around($0)<around($1)} ?? high)/rate
            }
            let i = max(0,min(peaks.count,Int(a*rate))),j = max(i,min(peaks.count,Int(b*rate)))
            if (peaks[i..<j].max() ?? 0)>0.006 {out.append((a,b))}
            a = b
        }
        return out
    }
    nonisolated static func read(_ path:String,_ a:Double,_ b:Double,_ pipe:EarPipe,slow:Bool = false) async throws {
        let asset = AVURLAsset(url:URL(fileURLWithPath:path));guard let t = try await asset.loadTracks(withMediaType:.audio).first else {return}
        let r = try AVAssetReader(asset:asset),rate = 16000.0
        r.timeRange = CMTimeRange(start:CMTime(seconds:a,preferredTimescale:48000),end:CMTime(seconds:b,preferredTimescale:48000))
        let o = AVAssetReaderTrackOutput(track:t,outputSettings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:rate,AVNumberOfChannelsKey:1,AVLinearPCMBitDepthKey:32,AVLinearPCMIsFloatKey:true,AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false])
        r.add(o);guard r.startReading() else {throw r.error ?? Failure.message(tr("Nie można odczytać dźwięku."))}
        let f = AVAudioFormat(commonFormat:.pcmFormatFloat32,sampleRate:rate,channels:1,interleaved:false)!
        while let s = o.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let d = CMSampleBufferGetDataBuffer(s) else {continue}
            let n = CMBlockBufferGetDataLength(d)/4;guard n>0,let p = AVAudioPCMBuffer(pcmFormat:f,frameCapacity:AVAudioFrameCount(n)) else {continue}
            p.frameLength = AVAudioFrameCount(n);CMBlockBufferCopyDataBytes(d,atOffset:0,dataLength:n*4,destination:p.floatChannelData![0])
            pipe.add(p,at:CACurrentMediaTime())
            if slow {try await Task.sleep(for:.seconds(Double(n)/rate))}
        }
        if r.status == .failed {throw r.error ?? Failure.message(tr("Nie można odczytać dźwięku."))}
    }
    func write(_ m:Montage) {
        guard !busy else {return}
        state = .film(0);Awake.keep("mowa",true)
        work = Task {
            do {
                let p = m.project,w = try await film(p) {[weak self] v in if case .film = self?.state {self?.state = .film(v)}}
                // The film may have been changed while the phone listened.
                guard Listener.key(p)==Listener.key(m.project) else {throw Failure.message(tr("Film się zmienił w trakcie słuchania. Spróbuj ponownie."))}
                m.said(w,over:0...m.length)
            } catch {if !Task.isCancelled {m.problem = error.localizedDescription}}
            state = .none;Awake.keep("mowa",false)
        }
    }
    func stop() {if case .film = state {work?.cancel()} else if state == .live {ear?.drop();quiet();state = .none}}

    // MARK: speaking while the film plays
    func speak(_ m:Montage) {
        guard !busy else {return}
        state = .ending;line = "";pairs = [];rolling = false;denied = false
        work = Task {
            do {
                guard await Dictation.allowed() else {denied = true;throw Failure.message(tr("Brak zgody na rozpoznawanie mowy. Włączysz ją w Ustawieniach iPhone'a."))}
                #if DEBUG
                let fake = ProcessInfo.processInfo.environment["ZMORA_MOWA"]
                #else
                let fake:String? = nil
                #endif
                if fake==nil {guard await AVAudioApplication.requestRecordPermission() else {denied = true;throw Failure.message(tr("Brak zgody na mikrofon. Włączysz ją w Ustawieniach iPhone'a."))}}
                let e = try Ear();ear = e
                e.changed = {[weak self,weak e] in guard let self,let e else {return};self.line = (e.done+e.live).suffix(8).map{$0.text}.joined(separator:" ")}
                e.pipe.level = {[weak self] v in Task {@MainActor [weak self] in if self?.state == .live {self?.loud = v}}}
                e.start()
                if let fake {Task.detached {try? await Listener.read(fake,0,600,e.pipe,slow:true)}} else {try listen(e.pipe)}
                // The film starts when the microphone really hears.
                for _ in 0..<200 where e.pipe.began==nil {try await Task.sleep(for:.milliseconds(10))}
                guard e.pipe.began != nil else {throw Failure.message(tr("Mikrofon nie odpowiada. Spróbuj ponownie."))}
                if m.head.t>=m.length-0.3 {m.go(0)}
                from = m.head.t;silent = !Listener.phones || fake != nil;m.stage.muted = silent;state = .live;m.play()
                clock = Timer.scheduledTimer(withTimeInterval:0.1,repeats:true) {[weak self,weak m] _ in MainActor.assumeIsolated {if let self,let m {self.tick(m)}}}
            } catch {ear?.drop();quiet();m.stage.muted = false;state = .none;m.problem = error.localizedDescription}
        }
    }
    private func tick(_ m:Montage) {
        guard state == .live else {return}
        if m.playing {if !m.stage.still {pairs.append((CACurrentMediaTime(),m.stage.seconds));if !rolling,m.stage.seconds>from+0.02 {rolling = true}}} else {finish(m)}
    }
    // The film stopped, by itself or by hand.
    func finish(_ m:Montage) {
        guard state == .live,let e = ear else {return}
        state = .ending;m.pause();m.stage.muted = false;let to = max(from+0.1,pairs.last?.film ?? from)
        clock?.invalidate();clock = nil
        work = Task {
            hush();let words = await e.finish(within:4);quiet()
            let zero = e.pipe.began ?? 0,all = words.compactMap{w in place(zero+w.from).map{a in Said(text:w.text,from:a,to:max(a+0.05,place(zero+w.to) ?? a+w.to-w.from))}}
            state = .none
            if all.isEmpty {m.problem = (e.failure==nil ? Failure.message(tr("Nie usłyszałem żadnych słów.")):Listener.trouble).localizedDescription} else {m.said(all,over:from...to)}
        }
    }
    // Where the film was at that moment of the real clock.
    private func place(_ host:Double)->Double? {
        guard let a = pairs.first,let z = pairs.last else {return nil}
        if host<=a.host {let v = a.film-(a.host-host);return v>=from-3 ? max(from,v):nil}
        if host>=z.host {return host<z.host+0.5 ? z.film:nil}
        guard let k = pairs.firstIndex(where:{$0.host>=host}) else {return z.film}
        let x = pairs[k-1],y = pairs[k];return x.film+(y.film-x.film)*(host-x.host)/max(0.0001,y.host-x.host)
    }
    private static var phones:Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains{[.headphones,.bluetoothA2DP,.bluetoothLE,.usbAudio].contains($0.portType)}
    }
    private func listen(_ pipe:EarPipe) throws {
        // The sound of the film goes to the headphones in full quality, and the microphone is the one in the phone.
        let s = AVAudioSession.sharedInstance();try s.setCategory(.playAndRecord,mode:.default,options:[.defaultToSpeaker,.allowBluetoothA2DP]);try s.setActive(true)
        let g = AVAudioEngine(),input = g.inputNode,f = input.outputFormat(forBus:0)
        guard f.sampleRate>0,f.channelCount>0 else {throw Failure.message(tr("Nie znaleziono mikrofonu."))}
        engine = g;Listener.tap(input,f,pipe);tapped = true;g.prepare();try g.start()
        watches.append(NotificationCenter.default.addObserver(forName:AVAudioSession.interruptionNotification,object:nil,queue:.main) {[weak self] _ in Task {@MainActor [weak self] in self?.pairs.isEmpty==false ? self?.halt?():()}})
    }
    var halt:(()->Void)?
    nonisolated private static func tap(_ n:AVAudioInputNode,_ f:AVAudioFormat,_ pipe:EarPipe) {
        n.installTap(onBus:0,bufferSize:2048,format:f) {b,t in pipe.add(b,at:t.isHostTimeValid ? AVAudioTime.seconds(forHostTime:t.hostTime):CACurrentMediaTime())}
    }
    private func hush() {
        watches.forEach(NotificationCenter.default.removeObserver);watches = []
        if let g = engine {if g.isRunning {g.stop()};if tapped {g.inputNode.removeTap(onBus:0);tapped = false}}
    }
    private func quiet() {
        hush();clock?.invalidate();clock = nil;ear = nil;loud = 0
        // The mode has to be named, or the phone keeps playing quietly.
        if engine != nil {engine = nil;let s = AVAudioSession.sharedInstance();try? s.setActive(false,options:.notifyOthersOnDeactivation);try? s.setCategory(.playback,mode:.default,options:[])}
    }
}
extension Montage {
    // Titles from words, all of them one step back.
    func said(_ w:[Said],over r:ClosedRange<Double>) {
        // Later ones look like the ones made before.
        let like = project.titles.last{$0.times != nil};var n = 0
        change(at:min(r.lowerBound,length)) {p in n = try p.addSpoken(w,over:r,like:like).count}
        if n>0 {listing = true}
    }
    func speechToTitles() {choose(nil);voice.write(self)}
    func dictate() {choose(nil);voice.halt = {[weak self] in guard let self else {return};self.voice.finish(self)};voice.speak(self)}
}
// What the phone hears now. It lies over the film.
struct VoiceBar:View {
    let m:Montage
    @ObservedObject var v:Listener
    var body:some View {
        VStack {
            Spacer()
            switch v.state {
            case .none:EmptyView()
            case .film(let part):
                HStack(spacing:12) {ProgressView().controlSize(.small);Text(tr("Słucham filmu, ")+percent(part)).monospacedDigit();Button(tr("Przerwij")) {v.stop()}.foregroundStyle(Shade.copper).frame(minHeight:44)}
                    .font(.subheadline.weight(.semibold)).padding(.horizontal,16).background(Shade.veil(0.8),in:Capsule())
            case .live:
                VStack(spacing:6) {
                    Text(v.line.isEmpty ? (v.rolling ? tr("Mów teraz"):tr("Chwila, film rusza")):v.line).font(.headline).foregroundStyle(v.line.isEmpty ? Shade.faint:Shade.ink).lineLimit(2).truncationMode(.head).multilineTextAlignment(.center).frame(maxWidth:.infinity,minHeight:44)
                    HStack(spacing:10) {
                        Image(systemName:"mic.fill").foregroundStyle(Shade.on).frame(width:36,height:36).background(Shade.fire,in:Circle()).scaleEffect(1+v.loud*0.25).animation(.easeOut(duration:0.12),value:v.loud)
                        if v.silent {Label(tr("Film bez dźwięku"),systemImage:"speaker.slash").font(.footnote).foregroundStyle(Shade.faint)}
                        Spacer(minLength:0)
                        Button(tr("Gotowe")) {v.finish(m)}.buttonStyle(Key(main:true,height:40)).frame(width:120)
                    }
                }.padding(12).background(Shade.veil(0.82),in:RoundedRectangle(cornerRadius:16)).padding(.horizontal,10)
            case .ending:HStack(spacing:10) {ProgressView().controlSize(.small);Text(tr("Chwila…"))}.font(.subheadline.weight(.semibold)).padding(.horizontal,16).frame(height:44).background(Shade.veil(0.8),in:Capsule())
            }
        }.padding(.bottom,10)
    }
}
// MARK: all titles as a list
struct TitleList:View {
    @ObservedObject var m:Montage
    @Environment(\.dismiss) private var dismiss
    @State private var open:UUID?
    @State private var moved = 0.0
    @FocusState private var writing:UUID?
    private var all:[(Title,Double)] {m.project.titles.compactMap{t in m.project.shown(t).map{(t,$0.from)}}.sorted{$0.1<$1.1}}
    var body:some View {
        VStack(spacing:0) {
            HStack {Text(tr("Napisy")).font(.headline);Spacer();Button(tr("Gotowe")) {writing = nil;dismiss()}.fontWeight(.semibold).foregroundStyle(Shade.copper).frame(minWidth:44,minHeight:44)}.padding(.horizontal,16).padding(.top,10)
            if m.project.titles.contains(where:{$0.times != nil}) {
                HStack(spacing:8) {
                    Text(tr("Przesuń mowę")).font(.subheadline.weight(.semibold));Spacer()
                    step("minus","Wcześniej",-0.1)
                    Text((moved>0.01 ? "+":"")+Say.number(moved,1)+" s").font(.subheadline.monospacedDigit()).frame(width:62)
                    step("plus","Później",0.1)
                }.padding(.horizontal,16).padding(.bottom,6)
            }
            ScrollView {
                LazyVStack(spacing:8) {ForEach(all,id:\.0.id) {t,at in row(t,at)}}.padding(.horizontal,16).padding(.vertical,6)
            }.scrollDismissesKeyboard(.interactively)
        }
        .foregroundStyle(Shade.ink).presentationDetents([.medium,.large]).presentationBackground(Shade.ground).presentationBackgroundInteraction(.enabled(upThrough:.medium))
        .problem($m.problem)
    }
    private func step(_ icon:String,_ n:String,_ d:Double)->some View {
        Button {writing = nil;let t = m.head.t;m.change(at:t) {$0.shiftSpoken(d)};moved += d} label:{Image(systemName:icon).font(.system(size:15,weight:.bold)).frame(width:44,height:40).background(Shade.card,in:RoundedRectangle(cornerRadius:10)).frame(height:44).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(trName(n))
    }
    private func row(_ t:Title,_ at:Double)->some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:4) {
                Button {writing = nil;m.go(at+min(0.6,t.length/2));open = t.id} label:{Text(Say.exact(at)).font(.footnote.monospacedDigit()).foregroundStyle(Shade.copper).frame(minWidth:52,minHeight:44).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(tr("Pokaż na filmie, ")+Say.exact(at))
                Line(text:t.text) {s in m.editTitle(t.id) {$0.write(s)}}.focused($writing,equals:t.id)
                Button {m.change {$0.titles.removeAll{$0.id==t.id}}} label:{Image(systemName:"trash").foregroundStyle(Shade.faint).frame(width:44,height:44).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(tr("Usuń napis ")+t.line)
            }
            if open==t.id || writing==t.id,t.words.count>0 {Stresses(m:m,title:t)}
        }.padding(.horizontal,8).padding(.vertical,2).background(Shade.card,in:RoundedRectangle(cornerRadius:12))
        .onChange(of:writing) {_,w in if w==t.id {open = t.id;m.go(at+min(0.6,t.length/2))}}
    }
    // Written when the field is left, so one title is one step back.
    private struct Line:View {
        let text:String,done:(String)->Void
        @State private var now = ""
        @FocusState private var on:Bool
        var body:some View {
            TextField(tr("Napis"),text:$now,axis:.vertical).font(.body.weight(.medium)).focused($on).submitLabel(.done).frame(minHeight:44)
                .onAppear {now = text}.onChange(of:text) {now = text}
                .onChange(of:now) {_,n in if n.contains("\n") {now = n.replacingOccurrences(of:"\n",with:" ").trimmingCharacters(in:.whitespaces);on = false} else if n.count>Title.most {now = String(n.prefix(Title.most))}}
                .onChange(of:on) {if !on {save()}}.onDisappear(perform:save)
        }
        private func save() {let n = now.trimmingCharacters(in:.whitespacesAndNewlines);if n.isEmpty {now = text} else if n != text {done(n)}}
    }
}
// Words of a title. A touched one gets the other colour.
struct Stresses:View {
    @ObservedObject var m:Montage
    let title:Title
    var body:some View {
        ScrollView(.horizontal) {
            HStack(spacing:6) {
                ForEach(Array(title.words.enumerated()),id:\.offset) {k,w in
                    let on = title.strong?.contains(k)==true
                    Button {m.editTitle(title.id) {$0.stress(k)}} label:{Text(w).font(.subheadline.weight(.semibold)).foregroundStyle(on ? title.second.paint:Shade.ink).lineLimit(1).padding(.horizontal,12).frame(height:32).background(on ? Shade.glow:Shade.key,in:RoundedRectangle(cornerRadius:10)).overlay(RoundedRectangle(cornerRadius:10).stroke(on ? Shade.copper:.clear,lineWidth:1.5)).contentShape(Rectangle())}
                        .buttonStyle(.plain).accessibilityLabel(tr("Ważne słowo: ")+w).accessibilityAddTraits(on ? .isSelected:[])
                }
            }.padding(.vertical,2)
        }.scrollIndicators(.hidden)
    }
}
