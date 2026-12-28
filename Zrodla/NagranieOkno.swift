import SwiftUI
import AppKit
import ScreenCaptureKit

// Takes the sound straight from the system, without the microphone. The system gives it together with the screen, but no picture is ever read.
private final class MacSound:NSObject,SCStreamOutput,SCStreamDelegate {
    let tape:Tape,queue=DispatchQueue(label:"zmora.nagranie")
    private var stream:SCStream?
    var ended:(@Sendable ()->Void)?
    init(_ u:URL) throws {tape=try Tape(u)}
    func start() async throws {
        let all=try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:false)
        guard let d=all.displays.first else {throw Failure.message(tr("Nie udało się zacząć nagrywania."))}
        let c=SCStreamConfiguration()
        c.capturesAudio=true;c.excludesCurrentProcessAudio=true;c.sampleRate=48000;c.channelCount=2
        c.width=16;c.height=16;c.minimumFrameInterval=CMTime(value:10,timescale:1);c.showsCursor=false
        let s=SCStream(filter:SCContentFilter(display:d,excludingWindows:[]),configuration:c,delegate:self)
        try s.addStreamOutput(self,type:.audio,sampleHandlerQueue:queue)
        try await s.startCapture();stream=s
    }
    func stop() async {try? await stream?.stopCapture();stream=nil;queue.sync{tape.close()}}
    func look()->(seconds:Double,level:Double,full:Bool) {queue.sync{(tape.seconds,tape.level(),tape.full)}}
    func stream(_ stream:SCStream,didOutputSampleBuffer b:CMSampleBuffer,of type:SCStreamOutputType) {if type == .audio {tape.add(b)}}
    func stream(_ stream:SCStream,didStopWithError error:Error) {ended?()}
}
// Music that plays in another app, kept among the user's songs.
@MainActor final class Catching:ObservableObject {
    enum State:Equatable {case idle,asking,on,keeping}
    @Published private(set) var state=State.idle
    @Published private(set) var long=0.0
    @Published private(set) var level=0.0
    @Published private(set) var problem:String?
    @Published private(set) var locked=false
    private var sound:MacSound?,clock:Task<Void,Never>?,work:Task<Void,Never>?,awake:NSObjectProtocol?
    private var done:((URL)->Void)?,shelf:Tunes?,heard=false,late:((String)->Void)?
    func start(_ t:Tunes,_ then:@escaping (URL)->Void) {
        guard state == .idle else {return}
        problem=nil;locked=false;late=nil
        // The system shows its question only once. Later the switch waits in System Settings.
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            locked=true;problem=tr("macOS wymaga zgody na nagrywanie ekranu, bo dźwięk systemu jest pod tą samą zgodą. Zmora zapisze tylko dźwięk. Włącz Zmorę w Ustawieniach systemowych, potem zamknij ją i otwórz ponownie.");return
        }
        state = .asking;shelf=t;done=then
        work=Task {
            let u=FileManager.default.temporaryDirectory.appendingPathComponent("ZmoraMac-"+UUID().uuidString+".caf")
            do {
                let m=try MacSound(u);m.ended={[weak self] in Task {@MainActor [weak self] in self?.finish()}}
                try await m.start()
                guard !Task.isCancelled else {await m.stop();try? FileManager.default.removeItem(at:u);return}
                sound=m;state = .on;long=0;level=0;heard=false
                awake=ProcessInfo.processInfo.beginActivity(options:[.userInitiated,.idleSystemSleepDisabled],reason:"Nagrywanie muzyki")
            } catch {
                try? FileManager.default.removeItem(at:u);guard !Task.isCancelled else {return}
                state = .idle;problem=error.localizedDescription;return
            }
            clock=Task {[weak self] in
                while !Task.isCancelled,let self,let m=self.sound {
                    let x=m.look();self.long=x.seconds;self.level=x.level<0.0005 ? 0:min(1,max(0,1+20*log10(x.level)/50))
                    if x.level>Double(Tape.hush) {self.heard=true}
                    if x.full {self.finish();return}
                    try? await Task.sleep(nanoseconds:100_000_000)
                }
            }
        }
    }
    // Holds itself until the song is safe, also when the window is already closed.
    func finish() {
        guard state == .on,let m=sound,let shelf else {return}
        rest();sound=nil;state = .keeping;let then=done
        Task {
            await m.stop();let u=m.tape.url;defer {try? FileManager.default.removeItem(at:u)}
            do {let to=try await Task.detached{try await shelf.catched(u)}.value;state = .idle;then?(to)}
            catch {state = .idle;problem=error.localizedDescription;late?(error.localizedDescription)}
        }
    }
    func cancel() {
        guard state == .on || state == .asking else {return}
        rest();work?.cancel();state = .idle
        if let m=sound {sound=nil;Task {await m.stop();try? FileManager.default.removeItem(at:m.tape.url)}}
    }
    // The window closes: a song already recorded is kept, silence and a question still waiting are dropped.
    func leave(_ s:Studio) {if state != .idle {late={[weak s] in s?.alert=$0}};if state == .on,heard,long>=1 {finish()} else {cancel()}}
    private func rest() {clock?.cancel();if let a=awake {ProcessInfo.processInfo.endActivity(a)};awake=nil;level=0}
}
struct CatchTools:View {
    @ObservedObject var c:Catching
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            switch c.state {
            case .idle:EmptyView()
            case .asking:Text(tr("Zaczynam nagrywanie…")).font(.small).foregroundColor(.faint)
            case .on:
                HStack(spacing:8) {
                    Image(systemName:"record.circle").foregroundColor(.warn).accessibilityHidden(true)
                    Text(brief(c.long)).font(.title3.monospacedDigit().weight(.semibold))
                    GeometryReader{g in ZStack(alignment:.leading){Capsule().fill(Color.black);Capsule().fill(Color.copper).frame(width:max(4,g.size.width*c.level))}}.frame(height:6).accessibilityHidden(true)
                    Button(tr("Zakończ i zapisz")){c.finish()}.buttonStyle(KeyStyle(tone:.copper)).disabled(c.long<1)
                    Button(tr("Anuluj")){c.cancel()}
                }
                Text(c.level>0 ? tr("Słyszę dźwięk. Nagrywa się wszystko, co gra na Macu, także powiadomienia."):tr("Na razie cisza. Puść muzykę w innej aplikacji.")).font(.small).foregroundColor(c.level>0 ? .copper:.faint)
            case .keeping:HStack(spacing:8){ProgressView().controlSize(.small);Text(tr("Zapisuję nagranie i mierzę tempo…")).font(.small).foregroundColor(.faint)}
            }
            if let p=c.problem {
                Text(p).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)
                if c.locked {Button(tr("Otwórz Ustawienia systemowe")){if let u=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {NSWorkspace.shared.open(u)}}.controlSize(.small)}
            }
        }
    }
}
