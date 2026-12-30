import SwiftUI
import ReplayKit
import AVFoundation

// Music that plays in another app, kept only to fit the cuts to it.
@MainActor final class Catcher:ObservableObject {
    enum Step:Equatable {case ready,listening(Double,Bool),caught(Double),silent,failed}
    @Published private(set) var step = Step.ready
    @Published private(set) var playing = false
    @Published private(set) var taking = false
    private var player:AVAudioPlayer?,asked:Date?
    func look() {
        if Tape.running,let s = Tape.state {step = .listening(s.seconds,s.peak>0.003);return}
        asked = nil
        // The system may have ended the part in the background without a word. What it wrote is still good.
        Tape.close()
        if player != nil {if player?.isPlaying==false {playing = false};return}
        guard let d = Tape.done,FileManager.default.fileExists(atPath:d.path) else {if step != .failed {step = Tape.folder==nil ? .failed:.ready};return}
        if case .caught = step {return}
        if step == .silent {return}
        guard let f = try? AVAudioFile(forReading:d),let r = Tape.sounding(f) else {step = .silent;return}
        step = .caught(Double(r.count)/f.fileFormat.sampleRate)
    }
    func stop() {if asked==nil {asked = Date();Tape.askStop()}}
    func again() {quiet();Tape.remove(Tape.done);step = .ready}
    func quiet() {player?.stop();player = nil;playing = false}
    func toggle() {
        if playing {player?.pause();playing = false;return}
        if player==nil,let d = Tape.done {
            player = try? AVAudioPlayer(contentsOf:d)
            if let f = try? AVAudioFile(forReading:d),let r = Tape.sounding(f) {player?.currentTime = Double(r.lowerBound)/f.fileFormat.sampleRate}
        }
        playing = player?.play() ?? false
    }
    func take()async throws->URL {
        quiet();taking = true;defer {taking = false}
        let u = try await Task.detached {try Tape.trimmed()}.value
        // Also to the user's own songs. A trouble there must not take the recording away from the film.
        Task.detached {try? await Tunes.keep(u)}
        Tape.remove(Tape.done);step = .ready;return u
    }
}
extension Tape {
    // Without the silence before the song and after it.
    nonisolated static func sounding(_ f:AVAudioFile)->Range<AVAudioFramePosition>? {
        let size = AVAudioFrameCount(4410);var first:AVAudioFramePosition?,last:AVAudioFramePosition = 0
        guard let b = AVAudioPCMBuffer(pcmFormat:f.processingFormat,frameCapacity:size) else {return nil}
        f.framePosition = 0
        while f.framePosition<f.length {
            let at = f.framePosition;guard (try? f.read(into:b,frameCount:size)) != nil,b.frameLength>0,let d = b.floatChannelData else {break}
            for i in 0..<Int(b.frameLength) where (0..<Int(b.format.channelCount)).contains(where:{abs(d[$0][i])>0.003}) {if first==nil {first = at+AVAudioFramePosition(i)};last = at+AVAudioFramePosition(i)+1}
        }
        guard let first,Double(last-first)>f.fileFormat.sampleRate/2 else {return nil}
        return first..<last
    }
    nonisolated static func trimmed() throws->URL {
        guard let d = done else {throw Failure.message(tr("Nie ma nagrania."))}
        let f = try AVAudioFile(forReading:d);guard let r = sounding(f) else {throw Failure.message(tr("W nagraniu jest cisza."))}
        try FileManager.default.createDirectory(at:Shelf.films,withIntermediateDirectories:true)
        let to = Shelf.films.appendingPathComponent(Picked.name(URL(fileURLWithPath:"Nagrana muzyka.caf")))
        let out = try AVAudioFile(forWriting:to,settings:f.fileFormat.settings,commonFormat:f.processingFormat.commonFormat,interleaved:f.processingFormat.isInterleaved)
        guard let b = AVAudioPCMBuffer(pcmFormat:f.processingFormat,frameCapacity:65536) else {throw Failure.message(tr("Brakuje pamięci."))}
        f.framePosition = r.lowerBound
        while f.framePosition<r.upperBound {try f.read(into:b,frameCount:AVAudioFrameCount(min(65536,r.upperBound-f.framePosition)));if b.frameLength==0 {break};try out.write(from:b)}
        return to
    }
}
// The system starts such a recording only from its own button, so that button lies here under our look.
private struct SystemButton:UIViewRepresentable {
    func makeUIView(context:Context)->RPSystemBroadcastPickerView {
        let v = RPSystemBroadcastPickerView(frame:CGRect(x:0,y:0,width:300,height:52))
        v.preferredExtension = (Bundle.main.bundleIdentifier ?? "")+".nasluch";v.showsMicrophoneButton = false
        for case let b as UIButton in v.subviews {b.setImage(nil,for:.normal);b.frame = v.bounds;b.autoresizingMask = [.flexibleWidth,.flexibleHeight];b.accessibilityLabel = tr("Zacznij nagrywanie")}
        return v
    }
    func updateUIView(_ v:RPSystemBroadcastPickerView,context:Context) {}
}
struct CatchView:View {
    @StateObject private var c = Catcher()
    var done = tr("Dodaj na oś")
    let take:(URL)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var problem:String?
    var body:some View {
        VStack(spacing:16) {
            HStack {Text(tr("Muzyka z innej aplikacji")).font(.headline);Spacer();Sign("xmark","Zamknij") {dismiss()}}
            Spacer(minLength:0)
            switch c.step {
            case .ready:
                Text(tr("Zacznij, puść utwór w innej aplikacji i wróć tutaj.")).font(.subheadline).foregroundStyle(Shade.faint).multilineTextAlignment(.center)
                Spacer(minLength:0);start("Zacznij nagrywanie")
            case .listening(let s,let loud):
                Text(Say.short(s)).font(.system(size:44,weight:.semibold).monospacedDigit())
                HStack(spacing:8) {Image(systemName:loud ? "waveform":"waveform.slash").foregroundStyle(loud ? Shade.copper:Shade.faint);Text(loud ? tr("Słyszę muzykę"):tr("Na razie cisza"))}.font(.subheadline)
                Spacer(minLength:0);Button(tr("Zakończ")) {c.stop()}.buttonStyle(Key(main:true))
            case .caught(let s):
                HStack(spacing:14) {
                    Button {c.toggle()} label:{Image(systemName:c.playing ? "pause.fill":"play.fill").font(.system(size:22)).frame(width:60,height:60).background(Shade.key,in:Circle())}.buttonStyle(.plain).accessibilityLabel(c.playing ? tr("Zatrzymaj"):tr("Posłuchaj"))
                    Text(Say.short(s)).font(.system(size:32,weight:.semibold).monospacedDigit())
                }
                Spacer(minLength:0)
                HStack(spacing:10) {
                    Button(tr("Od nowa")) {c.again()}.buttonStyle(Key())
                    Button(done) {Task {do {let u = try await c.take();dismiss();take(u)} catch {problem = error.localizedDescription}}}.buttonStyle(Key(main:true)).disabled(c.taking)
                }
            case .silent:
                Text(tr("W nagraniu jest cisza. Ta aplikacja mogła zablokować dźwięk.")).font(.subheadline).multilineTextAlignment(.center)
                Spacer(minLength:0);Button(tr("Od nowa")) {c.again()}.buttonStyle(Key(main:true))
            case .failed:Text(tr("Ta wersja Zmory nie może nagrywać z innych aplikacji.")).font(.subheadline).multilineTextAlignment(.center);Spacer(minLength:0)
            }
        }.padding(16).foregroundStyle(Shade.ink).presentationDetents([.height(270)]).presentationBackground(Shade.ground).problem($problem)
        .task {while !Task.isCancelled {c.look();try? await Task.sleep(for:.milliseconds(400))}}
        .onDisappear {c.quiet()}
    }
    private func start(_ n:String)->some View {
        Text(n).font(.body.weight(.semibold)).foregroundStyle(Shade.on).frame(maxWidth:.infinity,minHeight:52).background(LinearGradient(colors:[Shade.fire,Shade.ember],startPoint:.top,endPoint:.bottom),in:RoundedRectangle(cornerRadius:12)).accessibilityHidden(true).overlay {SystemButton()}
    }
}
