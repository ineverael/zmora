import SwiftUI
import AVFoundation
import Speech

// Speaking to the assistant instead of typing. The phone turns the voice into text, and the text waits for the user to send it.
@MainActor final class Dictation:ObservableObject {
    @Published private(set) var on = false
    @Published private(set) var loud = 0.0
    @Published var problem:String?
    @Published private(set) var denied = false
    private var engine = AVAudioEngine()
    private var ear:SFSpeechRecognizer?,request:SFSpeechAudioBufferRecognitionRequest?,task:SFSpeechRecognitionTask?
    private var write:(String)->Void = {_ in},before = "",heard = "",turn = 0,asking = false,tapped = false,local = false,watches:[NSObjectProtocol] = []
    private let pipe = SoundPipe()
    static func joined(_ a:String,_ b:String)->String {a.isEmpty || b.isEmpty || a.last!.isWhitespace ? a+b:a+" "+b}
    func toggle(_ text:String,write:@escaping (String)->Void) {
        if on || asking {stop();return}
        asking = true;problem = nil;denied = false;turn += 1;let mine = turn
        Task {
            guard await Dictation.allowed() else {return fail(mine,tr("Brak zgody na rozpoznawanie mowy."),true)}
            guard await AVAudioApplication.requestRecordPermission() else {return fail(mine,tr("Brak zgody na mikrofon."),true)}
            guard mine==turn else {return}
            self.write = write;before = text
            do {try start()} catch {fail(turn,(error as? Failure)?.localizedDescription ?? tr("Nie udało się włączyć mikrofonu."))}
        }
    }
    nonisolated static func allowed() async->Bool {await withCheckedContinuation {c in SFSpeechRecognizer.requestAuthorization {c.resume(returning:$0 == .authorized)}}}
    private func fail(_ mine:Int,_ t:String,_ no:Bool = false) {guard mine==turn else {return};stop();problem = t;denied = no}
    private func start() throws {
        guard let e = SFSpeechRecognizer(locale:Language.now.speech),e.isAvailable else {throw Failure.message(tr("iPhone nie rozpoznaje teraz mowy. Sprawdź internet i spróbuj ponownie."))}
        ear = e;local = e.supportsOnDeviceRecognition
        let s = AVAudioSession.sharedInstance();try s.setCategory(.playAndRecord,mode:.measurement,options:[.duckOthers,.defaultToSpeaker,.allowBluetoothHFP]);try s.setActive(true)
        engine = AVAudioEngine()      // the old one remembers the sound settings from before
        let input = engine.inputNode,f = input.outputFormat(forBus:0)
        guard f.sampleRate>0,f.channelCount>0 else {throw Failure.message(tr("Nie znaleziono mikrofonu."))}
        listen();pipe.level = {[weak self] v in Task {@MainActor [weak self] in if self?.on==true {self?.loud = v}}}
        Dictation.tap(input,f,pipe);tapped = true
        engine.prepare();try engine.start()
        for (n,o) in [(Notification.Name.AVAudioEngineConfigurationChange,engine as AnyObject?),(AVAudioSession.interruptionNotification,nil)] {
            watches.append(NotificationCenter.default.addObserver(forName:n,object:o,queue:.main) {[weak self] _ in Task {@MainActor [weak self] in self?.stop()}})
        }
        on = true;asking = false
    }
    nonisolated private static func tap(_ n:AVAudioInputNode,_ f:AVAudioFormat,_ pipe:SoundPipe) {n.installTap(onBus:0,bufferSize:2048,format:f) {b,_ in pipe.add(b)}}
    // Apple ends one request after about a minute, or after a longer silence. A new one then takes over from the text so far.
    private func listen() {
        turn += 1;let mine = turn,r = SFSpeechAudioBufferRecognitionRequest()
        r.shouldReportPartialResults = true;r.addsPunctuation = true;r.taskHint = .dictation;r.requiresOnDeviceRecognition = local
        r.contextualStrings = Language.now == .english ? ["Zmora","overlay","LUT","vignette","timeline","clip","My sounds"]:["Zmora","przebitka","LUT","winieta","na osi","ujęcie","Moje dźwięki"]
        request = r;pipe.set(r);let began = Date()
        task = ear?.recognitionTask(with:r) {[weak self] result,error in
            let said = result?.bestTranscription.formattedString,last = result?.isFinal ?? false,broken = error != nil
            Task {@MainActor [weak self] in
                guard let self,mine==self.turn,self.on || self.asking else {return}
                if let said,!said.isEmpty {self.write(Dictation.joined(self.before,said));if last {self.before = Dictation.joined(self.before,said)} else {self.heard = said}}
                guard last || broken else {return}
                if broken,!last,!self.heard.isEmpty {self.before = Dictation.joined(self.before,self.heard)}
                self.heard = ""
                if broken,Date().timeIntervalSince(began)<1.5 {self.fail(mine,tr("Rozpoznawanie mowy się przerwało. Spróbuj ponownie."))} else {self.listen()}
            }
        }
    }
    func stop() {
        let was = on || tapped
        turn += 1;asking = false;on = false;heard = "";loud = 0
        watches.forEach(NotificationCenter.default.removeObserver);watches = []
        if engine.isRunning {engine.stop()};if tapped {engine.inputNode.removeTap(onBus:0);tapped = false}
        pipe.set(nil);request?.endAudio();task?.cancel();request = nil;task = nil;ear = nil
        // The film plays again as before, also with the switch on the side set to silent. The mode has to be named:
        // without it the phone stays in the measuring mode of the microphone, and everything plays much quieter.
        if was {let s = AVAudioSession.sharedInstance();try? s.setActive(false,options:.notifyOthersOnDeactivation);try? s.setCategory(.playback,mode:.default,options:[])}
    }
}
// The sound thread reads the present request through this box.
final class SoundPipe:@unchecked Sendable {
    private let lock = NSLock();private var r:SFSpeechAudioBufferRecognitionRequest?
    var level:(@Sendable (Double)->Void)?
    func set(_ x:SFSpeechAudioBufferRecognitionRequest?) {lock.lock();r = x;lock.unlock()}
    func add(_ b:AVAudioPCMBuffer) {
        lock.lock();let x = r;lock.unlock();x?.append(b)
        guard let d = b.floatChannelData?[0],b.frameLength>0 else {return}
        var top:Float = 0;for i in stride(from:0,to:Int(b.frameLength),by:4) {top = max(top,abs(d[i]))}
        level?(min(1,Double(top)*3))
    }
}
struct MicButton:View {
    @ObservedObject var d:Dictation
    @ObservedObject var c:Chat
    let began:()->Void
    var body:some View {
        Button {if !d.on {began()};d.toggle(c.draft) {c.draft = $0}} label:{
            Image(systemName:d.on ? "mic.fill":"mic").font(.system(size:19,weight:.medium)).foregroundStyle(d.on ? Shade.on:Shade.copper).frame(width:44,height:44)
                .background {if d.on {Circle().fill(Shade.copper).padding(3);Circle().stroke(Shade.copper.opacity(0.5),lineWidth:3).scaleEffect(1+d.loud*0.25).animation(.easeOut(duration:0.12),value:d.loud)}}.contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(c.busy).opacity(c.busy ? 0.35:1).accessibilityLabel(d.on ? tr("Zakończ mówienie"):tr("Mów zamiast pisać"))
        .onChange(of:c.busy) {if $1 {d.stop()}}.onDisappear {d.stop()}
    }
}
