import SwiftUI
import AVFoundation
import Speech

// Speaking instead of typing. macOS turns the voice into text; Zmora only puts the text into the message, and never sends it by itself.
@MainActor final class Dictation:ObservableObject {
    @Published private(set) var on=false
    @Published private(set) var problem:String?
    @Published private(set) var local=false
    private let engine=AVAudioEngine()
    private var ear:SFSpeechRecognizer?,request:SFSpeechAudioBufferRecognitionRequest?,task:SFSpeechRecognitionTask?
    private var write:(String)->Void={_ in},before="",turn=0,asking=false,watch:NSObjectProtocol?
    static func locale(_ l:Language,system:[String]=Locale.preferredLanguages)->Locale {
        l == .polish ? Locale(identifier:"pl-PL"):Locale(identifier:system.first{$0.hasPrefix("en-")} ?? "en-US")
    }
    static func joined(_ a:String,_ b:String)->String {
        a.isEmpty || b.isEmpty || a.last!.isWhitespace ? a+b:a+" "+b
    }
    func toggle(_ text:String,write:@escaping (String)->Void) {
        if on || asking {stop();return}
        asking=true;problem=nil;turn+=1;let mine=turn
        Task {
            guard await Dictation.speechAllowed() else {return fail(mine,tr("Brak zgody na rozpoznawanie mowy. Włączysz ją w Ustawieniach systemowych → Prywatność i ochrona → Rozpoznawanie mowy."))}
            guard await AVCaptureDevice.requestAccess(for:.audio) else {return fail(mine,tr("Brak zgody na mikrofon. Włączysz ją w Ustawieniach systemowych → Prywatność i ochrona → Mikrofon."))}
            guard mine==turn else {return}
            self.write=write;before=text
            do {try start()} catch {fail(mine,error.localizedDescription)}
        }
    }
    // The answer comes on another thread, so this may not belong to the main one.
    nonisolated private static func speechAllowed() async->Bool {
        await withCheckedContinuation{c in SFSpeechRecognizer.requestAuthorization{c.resume(returning:$0 == .authorized)}}
    }
    private func fail(_ mine:Int,_ t:String) {guard mine==turn else {return};stop();problem=t}
    private func start() throws {
        guard let e=SFSpeechRecognizer(locale:Dictation.locale(Language.now)) ?? SFSpeechRecognizer(locale:Locale(identifier:Language.now == .polish ? "pl-PL":"en-US")),e.isAvailable else {throw Failure.message(tr("Ten Mac nie rozpoznaje teraz mowy w tym języku. Sprawdź internet i spróbuj ponownie."))}
        ear=e;local=e.supportsOnDeviceRecognition
        let input=engine.inputNode,f=input.outputFormat(forBus:0)
        guard f.sampleRate>0,f.channelCount>0 else {throw Failure.message(tr("Nie znaleziono mikrofonu."))}
        listen()
        Dictation.tap(input,f,pipe)
        engine.prepare();try engine.start()
        watch=NotificationCenter.default.addObserver(forName:.AVAudioEngineConfigurationChange,object:engine,queue:.main){[weak self] _ in Task {@MainActor [weak self] in self?.stop()}}
        on=true;asking=false
    }
    private let pipe=SoundPipe()
    nonisolated private static func tap(_ n:AVAudioInputNode,_ f:AVAudioFormat,_ pipe:SoundPipe) {
        n.removeTap(onBus:0);n.installTap(onBus:0,bufferSize:2048,format:f){b,_ in pipe.add(b)}
    }
    // Apple ends one request after about a minute, or after a longer silence. A new one then takes over from the text so far.
    private func listen() {
        turn+=1;let mine=turn,r=SFSpeechAudioBufferRecognitionRequest()
        r.shouldReportPartialResults=true;r.addsPunctuation=true;r.taskHint = .dictation;r.requiresOnDeviceRecognition=local
        r.contextualStrings=Language.now == .polish ? ["Zmora","przebitka","LUT","winieta","na osi"]:["Zmora","overlay","LUT","vignette","timeline"]
        request=r;pipe.set(r);let began=Date()
        task=ear?.recognitionTask(with:r){[weak self] result,error in
            let said=result?.bestTranscription.formattedString,last=result?.isFinal ?? false,broken=error != nil
            Task {@MainActor [weak self] in
                guard let self,mine==self.turn,self.on || self.asking else {return}
                if let said,!said.isEmpty {self.write(Dictation.joined(self.before,said));if last {self.before=Dictation.joined(self.before,said)} else {self.heard=said}}
                guard last || broken else {return}
                if broken,!last,!self.heard.isEmpty {self.before=Dictation.joined(self.before,self.heard)}
                self.heard=""
                if broken,Date().timeIntervalSince(began)<1.5 {self.fail(mine,tr("Rozpoznawanie mowy się przerwało. Spróbuj ponownie."))} else {self.listen()}
            }
        }
    }
    private var heard=""
    func stop() {
        turn+=1;asking=false;on=false;heard=""
        if let watch {NotificationCenter.default.removeObserver(watch)};watch=nil
        if engine.isRunning {engine.stop()};if request != nil {engine.inputNode.removeTap(onBus:0)}
        pipe.set(nil);request?.endAudio();task?.cancel();request=nil;task=nil;ear=nil
    }
}
// The sound thread reads the present request through this box.
final class SoundPipe:@unchecked Sendable {
    private let lock=NSLock();private var r:SFSpeechAudioBufferRecognitionRequest?
    func set(_ x:SFSpeechAudioBufferRecognitionRequest?) {lock.lock();r=x;lock.unlock()}
    func add(_ b:AVAudioPCMBuffer) {lock.lock();let x=r;lock.unlock();x?.append(b)}
}
struct MicButton:View {
    @ObservedObject var d:Dictation
    @ObservedObject var c:Chat
    var body:some View {
        Button{d.toggle(c.draft){c.draft=$0}} label:{Image(systemName:d.on ? "mic.fill":"mic").frame(width:16)}
            .buttonStyle(KeyStyle(tone:d.on ? .steel:.plain)).disabled(c.busy)
            .help(d.on ? tr("Zakończ mówienie"):tr("Mów zamiast pisać")).accessibilityLabel(d.on ? tr("Zakończ mówienie"):tr("Mów zamiast pisać"))
            .onChange(of:c.busy){if $0 {d.stop()}}.onDisappear{d.stop()}
    }
}
struct MicNote:View {
    @ObservedObject var d:Dictation
    var body:some View {
        if let p=d.problem {Text(p).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)}
        else if d.on {
            Text(tr("Słucham… Kliknij mikrofon, aby skończyć.")+" "+(d.local ? tr("Mowę rozpoznaje ten Mac, bez internetu."):tr("Mowę rozpoznaje Apple przez internet."))).font(.small).foregroundColor(.copper).fixedSize(horizontal:false,vertical:true)
        }
    }
}
