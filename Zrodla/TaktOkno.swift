import SwiftUI
import AVFoundation

// Tapping the rhythm with keys. Nothing changes in the montage until it ends, and then it is one step of history.
@MainActor final class Tapping:ObservableObject {
    enum Way {case film,song(Clip),clock}
    @Published private(set) var count=3                // seconds to the start, zero when running
    @Published private(set) var taps:[Tap]=[]
    @Published private(set) var flash:Bool?            // strength of the last beat, for a moment
    let way:Way
    private weak var s:Studio?
    private var keys:Any?,work:Task<Void,Never>?,fade:Task<Void,Never>?
    private var ear:AVPlayer?,began=0.0
    init(_ s:Studio) {
        self.s=s
        if s.ready {way = .film}
        else if let c=s.project.song()?.clip ?? s.project.music.first,FileManager.default.fileExists(atPath:c.path) {way = .song(c)}
        else {way = .clock}
        // The moment comes with the key, so a busy window does not shift the beat.
        keys=NSEvent.addLocalMonitorForEvents(matching:.keyDown){[weak self] e in
            guard let self,e.modifierFlags.intersection([.command,.control,.option]).isEmpty else {return e}
            let late=ProcessInfo.processInfo.systemUptime-e.timestamp
            switch (e.charactersIgnoringModifiers ?? "").lowercased() {
            case "j","k":if !e.isARepeat {let strong=e.charactersIgnoringModifiers?.lowercased()=="k";MainActor.assume{self.beat(strong,late:late)}};return nil
            case " ","\u{1b}":MainActor.assume{self.s?.endTapping()};return nil
            default:return e
            }
        }
        work=Task {
            for n in [3,2,1] {count=n;try? await Task.sleep(nanoseconds:700_000_000);if Task.isCancelled {return}}
            count=0;began=ProcessInfo.processInfo.systemUptime
            switch way {
            case .film:s.toggle();if !s.playing {s.endTapping()}
            case .song(let c):
                let p=AVPlayer(url:URL(fileURLWithPath:c.path));ear=p;await p.seek(to:time(c.start),toleranceBefore:.zero,toleranceAfter:.zero);p.play()
            case .clock:break
            }
        }
    }
    var now:Double? {
        guard count==0,let s else {return nil}
        switch way {
        case .film:return s.playing ? s.player.currentTime().seconds:nil
        case .song:return ear.flatMap{$0.timeControlStatus == .playing ? $0.currentTime().seconds:nil}
        case .clock:return ProcessInfo.processInfo.systemUptime-began
        }
    }
    func beat(_ strong:Bool,late:Double=0) {
        guard let t=now,t.isFinite else {return}
        if let last=taps.last,abs(last.t-(t-late))<0.09 {return}
        if case .song(let c)=way {taps.append(Tap(t:max(0,t-late),strong:strong,path:c.path))} else {taps.append(Tap(t:max(0,t-late),strong:strong))}
        flash=strong;fade?.cancel()
        fade=Task {try? await Task.sleep(nanoseconds:120_000_000);if !Task.isCancelled {flash=nil}}
    }
    func stop() {work?.cancel();fade?.cancel();ear?.pause();ear=nil;if let keys {NSEvent.removeMonitor(keys)};keys=nil}
}
extension MainActor {
    // Key events come on the main thread. macOS 13 has no assumeIsolated of its own.
    static func assume(_ f:@MainActor ()->Void) {
        dispatchPrecondition(condition:.onQueue(.main))
        withoutActuallyEscaping(f){g in unsafeBitCast(g,to:(()->Void).self)()}
    }
}
extension Studio {
    func beginTapping() {
        guard !busy,tapping==nil else {return}
        sourceViewer.dismiss();pause()
        if ready,position>=project.length-0.5 {seek(0)}
        beatsOn=true;tapping=Tapping(self)
    }
    func endTapping() {
        guard let t=tapping else {return}
        tapping=nil;t.stop();pause()
        guard !t.taps.isEmpty else {note=tr("Nie wystukano żadnego uderzenia.");return}
        var p=project
        for x in t.taps {
            if x.path==nil {p.tap(x.t,strong:x.strong)}
            else if p.taps.count<Tap.most,!p.taps.contains(where:{$0.path==x.path && abs($0.t-x.t)<0.09}) {p.taps.append(x)}
        }
        p.taps.sort{$0.t<$1.t}
        update(p,at:index,seek:position)
        note=tr("Wystukano uderzeń: \(t.taps.count). Krawędzie ujęć przyciągają się do nich.")
    }
    func evenTaps() {
        var p=project
        guard let bpm=p.evenTaps() else {note=tr("Stukanie jest zbyt nierówne, żeby znaleźć tempo.");return}
        update(p,at:index,seek:position);note=String(format:tr("Wyrównano do tempa %.1f uderzeń na minutę."),bpm).replacingOccurrences(of:".",with:comma,options:[],range:nil)
    }
    func metronome(_ m:Metro?) {attempt{$0.metro=m};if m != nil {beatsOn=true}}
}
struct TapOverlay:View {
    @ObservedObject var s:Studio
    @ObservedObject var t:Tapping
    var body:some View {
        ZStack {
            Color.black.opacity(t.count>0 ? 0.45:0)
            VStack(spacing:12) {
                Spacer()
                if t.count>0 {Text(String(t.count)).font(.system(size:96,weight:.bold)).foregroundColor(.head)}
                else {
                    Circle().fill(t.flash==nil ? Color.white.opacity(0.18):(t.flash! ? Color.copper:Color.head)).frame(width:t.flash==true ? 58:40,height:t.flash==true ? 58:40).frame(height:60)
                }
                Spacer()
                Text(t.count>0 ? tr("Zaraz zacznie grać. Stukaj w rytm."):tr("J  uderzenie     K  mocne uderzenie     Spacja  koniec     •     \(t.taps.count)"))
                    .font(.system(size:13,weight:.medium).monospacedDigit()).padding(.horizontal,14).padding(.vertical,8).background(Capsule().fill(Color.black.opacity(0.72))).padding(.bottom,14)
            }
        }.allowsHitTesting(false).accessibilityElement(children:.combine)
    }
}
struct RhythmPanel:View {
    @ObservedObject var s:Studio
    private var m:Metro {s.project.metro ?? Metro()}
    private func set(_ f:(inout Metro)->Void) {var n=m;f(&n);s.metronome(n)}
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Heading(tr("Rytm"))
            Text(tr("Nie masz pliku z muzyką, bo dodasz ją w Instagramie? Puść utwór na telefonie i wystukaj jego rytm. Cięcia dopasujesz do stuknięć.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:6) {
                Button(tr("Stukaj rytm")){s.showingRhythm=false;s.beginTapping()}.buttonStyle(KeyStyle(tone:.copper)).disabled(s.busy)
                Button(tr("Wyrównaj do tempa")){s.evenTaps()}.disabled(s.project.taps.count<4)
                Button(tr("Usuń")){s.attempt{$0.taps=[]}}.disabled(s.project.taps.isEmpty)
            }
            Text(s.project.taps.isEmpty ? tr("J to uderzenie, K to mocne uderzenie, na przykład początek taktu."):tr("Wystukane uderzenia: \(s.project.taps.count), w tym mocne: \(s.project.taps.filter{$0.strong}.count)")).font(.small).foregroundColor(.faint)
            Rule()
            ListenTools(s:s)
            Rule()
            Toggle(tr("Metronom"),isOn:Binding(get:{s.project.metro != nil},set:{s.metronome($0 ? Metro(from:s.position):nil)})).help(tr("Równe tempo od miejsca głowicy. Klikanie słychać tylko w podglądzie."))
            if s.project.metro != nil {
                Knobs {
                    Dial(title:tr("Tempo"),value:m.bpm,range:40...240,standard:120,format:{String(format:"%.1f",$0)}){v in set{$0.bpm=(v*10).rounded()/10}}
                    Dial(title:tr("Takt"),value:Double(m.bar),range:1...12,standard:4,format:{"\(Int($0.rounded()))"}){v in set{$0.bar=Int(v.rounded())}}
                }
                HStack(spacing:6) {
                    Button(tr("Zacznij od głowicy")){set{$0.from=s.position}}.disabled(abs(m.from-s.position)<0.001)
                    Toggle(tr("Klikanie"),isOn:Binding(get:{m.click},set:{v in set{$0.click=v}})).font(.small)
                }
            }
            if let t=s.project.songStart {
                Rule()
                Text(tr("W Instagramie ustaw początek utworu na \(MusicTools.minutes(t)).")).foregroundColor(.copper).fixedSize(horizontal:false,vertical:true)
            }
        }.controlSize(.small).padding(16).frame(width:350).background(Color.ground).studioLook()
    }
}
