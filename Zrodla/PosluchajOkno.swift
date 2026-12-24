import SwiftUI
import AVFoundation

// Listens to a song played on a phone or a speaker and puts its beats on the timeline.
@MainActor final class Listening:ObservableObject {
    enum State:Equatable {case idle,asking,on,measuring}
    @Published private(set) var state=State.idle
    @Published private(set) var long=0.0
    @Published private(set) var level=0.0
    @Published private(set) var problem:String?
    @Published private(set) var done:String?
    private var recorder:AVAudioRecorder?,clock:Task<Void,Never>?,work:Task<Void,Never>?
    func start(_ s:Studio) {
        guard state == .idle,!s.busy else {return}
        state = .asking;problem=nil;done=nil;s.pause()
        work=Task {
            guard await AVCaptureDevice.requestAccess(for:.audio) else {return fail(tr("Brak zgody na mikrofon. Włączysz ją w Ustawieniach systemowych → Prywatność i ochrona → Mikrofon."))}
            guard !Task.isCancelled else {return}
            let u=FileManager.default.temporaryDirectory.appendingPathComponent("ZmoraRytm-"+UUID().uuidString+".caf")
            do {
                let r=try AVAudioRecorder(url:u,settings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:44100,AVNumberOfChannelsKey:1,AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false])
                r.isMeteringEnabled=true
                recorder=r;guard r.record() else {throw Failure.message(tr("Nie znaleziono mikrofonu."))}
            } catch {return fail(error.localizedDescription)}
            state = .on;long=0
            clock=Task {[weak self,weak s] in
                while !Task.isCancelled,let self,let r=self.recorder {
                    r.updateMeters();self.level=min(1,max(0,1+Double(r.averagePower(forChannel:0))/50));self.long=r.currentTime
                    if self.long>=Heard.most {if let s {self.finish(s)};return}
                    try? await Task.sleep(nanoseconds:60_000_000)
                }
            }
        }
    }
    func finish(_ s:Studio) {
        guard state == .on,let r=recorder else {return}
        clock?.cancel();r.stop();recorder=nil;state = .measuring
        work=Task {[weak self,weak s] in
            let u=r.url;defer {try? FileManager.default.removeItem(at:u)}
            do {
                let h=try await Heard.read(u)
                guard !Task.isCancelled,let self,let s else {return}
                self.state = .idle;self.done=s.hear(h)
            } catch {if !Task.isCancelled {self?.fail(error.localizedDescription)}}
        }
    }
    private func fail(_ t:String) {cancel();problem=t}
    // Also when the panel closes: the microphone never stays on.
    func cancel() {
        clock?.cancel();work?.cancel();state = .idle;level=0
        if let r=recorder {r.stop();try? FileManager.default.removeItem(at:r.url)};recorder=nil
    }
}
extension Studio {
    func hear(_ h:Heard)->String {
        guard !busy else {return tr("Zmora jest zajęta. Spróbuj ponownie za chwilę.")}
        var p=project;let n=p.hear(h,at:ready ? position:0)
        guard n>0 else {return tr("Nie słychać równego rytmu. Przysuń telefon, pogłośnij muzykę albo wystukaj rytm.")}
        beatsOn=true;update(p,at:index,seek:position)
        let bpm=String(format:"%.1f",h.bpm).replacingOccurrences(of:".",with:comma)
        var t=tr("Tempo \(bpm), uderzeń na osi: \(n).")
        t+=" "+(h.began==nil ? tr("Pierwsze mocne uderzenie leży pod głowicą."):tr("Początek utworu leży pod głowicą."))
        if h.sure<0.5 {t+=" "+tr("Pomiar jest niepewny, sprawdź kreski ze słuchu.")}
        return t
    }
    // Puts a request into the chat. The user reads it and sends it.
    func askForCuts() {
        showingRhythm=false
        let ask=tr("Dopasuj cięcia do uderzeń zaznaczonych na osi, najważniejsze zmiany ujęć na mocnych."),c=assistant.chat
        if c.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {c.draft=ask}
        UserDefaults.standard.set(2,forKey:"inspectorTab")
    }
}
struct ListenTools:View {
    @ObservedObject var s:Studio
    @StateObject private var l=Listening()
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            switch l.state {
            case .idle:
                HStack(spacing:6) {
                    Button{l.start(s)} label:{Label(tr("Posłuchaj"),systemImage:"mic")}.disabled(s.busy)
                    if l.done != nil,s.ready {Button(tr("Poproś AI o dopasowanie")){s.askForCuts()}}
                }
                Text(tr("Ustaw głowicę tam, gdzie ma się zacząć utwór. Kliknij „Posłuchaj”, a potem puść muzykę blisko mikrofonu na 20–30 sekund. Nagranie służy tylko do zmierzenia rytmu i zaraz znika.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
            case .asking:Text(tr("Czekam na zgodę na mikrofon…")).font(.small).foregroundColor(.faint)
            case .on:
                HStack(spacing:8) {
                    Button(tr("Zakończ i zmierz")){l.finish(s)}.buttonStyle(KeyStyle(tone:.copper)).disabled(l.long<Heard.least)
                    Button(tr("Anuluj")){l.cancel()}
                    Text("\(Int(l.long)) s").font(.small.monospacedDigit()).foregroundColor(.faint)
                }
                GeometryReader{g in ZStack(alignment:.leading){Capsule().fill(Color.black);Capsule().fill(Color.copper).frame(width:max(4,g.size.width*l.level))}}.frame(height:6).accessibilityHidden(true)
                Text(l.long<Heard.least ? tr("Słucham… Puść teraz muzykę."):tr("Słucham… Im dłużej, tym pewniejszy pomiar.")).font(.small).foregroundColor(.copper)
            case .measuring:HStack(spacing:8){ProgressView().controlSize(.small);Text(tr("Mierzę rytm…")).font(.small).foregroundColor(.faint)}
            }
            if let p=l.problem {Text(p).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)}
            if let d=l.done {Text(d).font(.small).foregroundColor(.copper).fixedSize(horizontal:false,vertical:true)}
        }.onDisappear{l.cancel()}
    }
}
