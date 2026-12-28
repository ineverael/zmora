import SwiftUI
import AVFoundation

// Plays a recording from the library. One at a time.
@MainActor final class Audition:ObservableObject {
    @Published private(set) var path:String?
    @Published private(set) var position=0.0
    private let player=AVPlayer()
    private var timer:Any?
    func toggle(_ c:Clip,from t:Double?=nil) {
        let same=path==c.path && t==nil
        stop()
        if same {return}
        player.replaceCurrentItem(with:AVPlayerItem(url:URL(fileURLWithPath:c.path)))
        path=c.path;position=t ?? c.start
        player.seek(to:time(position),toleranceBefore:.zero,toleranceAfter:.zero);player.play()
        timer=player.addPeriodicTimeObserver(forInterval:time(0.1),queue:.main){[weak self] t in
            Task {@MainActor [weak self] in
                guard let self,self.path != nil else {return}
                self.position=t.seconds
                if t.seconds>=c.end-0.05 {self.stop()}
            }
        }
    }
    func stop() {
        if let timer {player.removeTimeObserver(timer)}
        timer=nil;player.pause();player.replaceCurrentItem(with:nil);path=nil
    }
}
struct MusicShelf:View {
    @ObservedObject var s:Studio
    @StateObject private var ear=Audition()
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Heading(tr("Muzyka"));Spacer()
                if !s.project.music.isEmpty {Text(String(s.project.music.count)).font(.small.monospacedDigit()).foregroundColor(.faint)}
                Button{s.pause();s.sourceViewer.dismiss();ear.stop();s.showingSongs=true} label:{Image(systemName:"music.note.list")}.controlSize(.small).help(tr("Moje utwory i dźwięki")).accessibilityLabel(tr("Moje utwory i dźwięki"))
                Button{s.pickMusic(toTimeline:false)} label:{Image(systemName:"plus")}.controlSize(.small).help(tr("Dodaj muzykę do biblioteki")).accessibilityLabel(tr("Dodaj muzykę do biblioteki"))
            }
            ForEach(s.project.music){c in row(c)}
        }.padding(.horizontal,8).padding(.vertical,8)
        .onDisappear{ear.stop()}
        .onChange(of:s.playing){if $0 {ear.stop()}}
        .onChange(of:s.sourceViewer.playing){if $0 {ear.stop()}}
    }
    private func row(_ c:Clip)->some View {
        let on=ear.path==c.path
        return VStack(alignment:.leading,spacing:3) {
            HStack(spacing:6) {
                Button{s.pause();s.sourceViewer.stop();ear.toggle(c)} label:{Image(systemName:on ? "stop.fill":"play.fill").frame(width:12)}
                    .controlSize(.small).help(on ? tr("Zatrzymaj"):tr("Odsłuchaj")).accessibilityLabel((on ? tr("Zatrzymaj "):tr("Odsłuchaj "))+c.name).disabled(s.missing.contains(c.path))
                Text(Tunes.title(c.path)).font(.small).lineLimit(1).truncationMode(.middle)
                Spacer(minLength:2)
                Text(String(clock(c.length).prefix(5))).font(.small.monospacedDigit()).foregroundColor(.faint).fixedSize()
                if s.savingTunes.contains(c.path) {ProgressView().controlSize(.mini).frame(width:16)}
                else {Button{s.keepTune(c)} label:{Image(systemName:"star").font(.system(size:11)).foregroundColor(.copper).frame(width:16,height:16).contentShape(Rectangle())}.buttonStyle(.plain).disabled(s.missing.contains(c.path)).help(tr("Zapisz w moich utworach")).accessibilityLabel(tr("Zapisz w moich utworach"))}
            }
            GeometryReader {g in
                ZStack(alignment:.leading) {
                    Wave(clip:c)
                    if on {Rectangle().fill(Color.head).frame(width:1.5).offset(x:g.size.width*(ear.position-c.start)/max(0.001,c.length))}
                }.contentShape(Rectangle())
                .onTapGesture{q in s.pause();s.sourceViewer.stop();ear.toggle(c,from:c.start+c.length*Skim.fraction(q.x,width:g.size.width))}
            }.frame(height:20)
            if s.missing.contains(c.path) {
                Button{s.relink(c.path)} label:{Label(tr("Brak pliku. Wskaż…"),systemImage:"exclamationmark.triangle").font(.small)}.foregroundColor(.warn)
            }
        }.padding(5).background(RoundedRectangle(cornerRadius:6).fill(Color.white.opacity(0.045))).help(c.name+tr(". Przeciągnij na oś."))
        .draggable(c.path)
        .contextMenu {
            Button(tr("Dodaj na oś przy głowicy")){s.placeMusic(c)}
            Button(tr("Zapisz w moich utworach")){s.keepTune(c)}
            Button(tr("Usuń z biblioteki")){s.removeSource(c.path)}.disabled(s.project.used.contains(c.path))
        }
    }
}
// Marks of beats over the waveform.
struct BeatLines:View {
    let clip:Clip
    let found:Beats.Found
    var body:some View {
        let all=Project.marks(clip,found)
        Canvas {ctx,size in
            let unit=size.width/max(0.001,clip.length)
            var thin=Path(),thick=Path(),last = -10.0
            for m in all {
                let x=m.t*unit
                // Weak beats give way when there is no room.
                guard m.strong || x-last>=4 else {continue}
                last=x
                if m.strong {thick.move(to:CGPoint(x:x,y:0));thick.addLine(to:CGPoint(x:x,y:size.height))}
                else {thin.move(to:CGPoint(x:x,y:size.height*0.55));thin.addLine(to:CGPoint(x:x,y:size.height))}
            }
            ctx.stroke(thin,with:.color(Color.head.opacity(0.5)),lineWidth:1)
            ctx.stroke(thick,with:.color(Color.head.opacity(0.95)),lineWidth:2)
        }.allowsHitTesting(false)
    }
}
extension Studio {
    func pickMusic(toTimeline:Bool=true){
        sourceViewer.dismiss();pause()
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.audio,.movie];panel.prompt=tr("Dodaj muzykę");panel.allowsMultipleSelection = !toTimeline
        panel.message=toTimeline ? tr("Cały utwór trafi do biblioteki i na oś, od miejsca głowicy."):tr("Utwory trafią do biblioteki w całości.")
        panel.begin {status in
            guard status == .OK else {return}
            Task {await self.addMusic(panel.urls,toTimeline:toTimeline)}
        }
    }
    func addMusic(_ urls:[URL],toTimeline:Bool) async {
        guard !busy else {return}
        var p=project,problems:[String]=[]
        var last:Clip?
        for u in urls {
            do {let c=try await Movie.probeSound(u);p.addMusicSource(c);last=c}
            catch {problems.append(u.lastPathComponent+" — "+error.localizedDescription)}
        }
        guard !busy else {return}
        do {
            if toTimeline,let c=last {layer=try p.addMusic(c,at:position)}
            try p.validate();update(p,at:index,seek:position)
        } catch {problems.append(error.localizedDescription)}
        if !problems.isEmpty {alert=problems.joined(separator:"\n")}
    }
    func placeMusic(_ c:Clip,at t:Double?=nil) {attempt{layer=try $0.addMusic(c,at:t ?? position)}}
    func removeSource(_ path:String) {attempt{try $0.removeSource(path)}}
    func slip(_ id:UUID,to start:Double) {attempt{try $0.slip(id,to:start)}}
    // Measuring starts only here, from the user's switch.
    func showBeats(_ on:Bool) {
        beatsOn=on
        guard on else {return}
        let wanted=project.layers.filter{project.sort($0) == .muzyka}.map{$0.clip.path}
        for path in Set(wanted) where beats[path]==nil && !measuring.contains(path) {
            guard let source=project.music.first(where:{$0.path==path}) ?? project.layers.first(where:{$0.clip.path==path}).map({Clip(path:path,start:0,end:$0.limit)}) else {continue}
            measuring.insert(path)
            Task {
                do {
                    let f=try await Beats.whole(source)
                    beats[path]=f
                    if f.reason != nil {note=tr("Nie wykryto równego rytmu: ")+source.name}
                } catch {note=tr("Nie zmierzono rytmu. ")+error.localizedDescription}
                measuring.remove(path)
            }
        }
    }
}
