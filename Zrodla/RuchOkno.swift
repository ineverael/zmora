import SwiftUI
import AVFoundation

extension Project {
    // Something in it has to be worked out before it looks and sounds as set.
    var prepares:Bool {
        (clips+layers.map{$0.clip}).contains{$0.smooth || !$0.erased.isEmpty || $0.steady>0 || $0.seeksPerson || !$0.quests.isEmpty || $0.levels || ($0.wind>0 && !$0.muted)} || layers.contains{$0.duck>0 && !$0.clip.muted}
    }
}
// Progress of what is being worked out in the background, next to the switch that asked for it.
struct WorkLine:View {
    @ObservedObject var s:Studio
    let stage:String
    var body:some View {
        if let x=s.smoothing,s.workStage==stage {
            ProgressView(value:x.part).tint(.copper).accessibilityLabel(tr("Postęp: ")+trName(stage))
            HStack {Text(trName(stage)+"  •  \(Int(x.part*100))%").font(.small).foregroundColor(.faint).monospacedDigit();Spacer();Button(tr("Przerwij")){s.stopSmooth()}.controlSize(.small)}
        } else if let p=s.smoothProblem,s.workStage==stage {
            Text(p).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)
            Button(tr("Spróbuj ponownie")){s.makeSmooth(again:true)}.controlSize(.small)
        }
    }
}
struct SteadyTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    @State private var gyro:GyroShelf.State?
    static var levels:[(Double,String)] {[(0,tr("Brak")),(0.3,tr("Lekko")),(0.6,tr("Średnio")),(1,tr("Mocno"))]}
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Heading(tr("Stabilizacja"))
            Segments(Binding(get:{SteadyTools.levels.min{abs($0.0-clip.steady)<abs($1.0-clip.steady)}!.0},set:{v in s.smoothProblem=nil;let known=gyro == .ready;s.change{c in if known,c.steady==0,v>0,c.gyro==nil {c.gyro=Gyro()};c.steady=v}}),SteadyTools.levels).controlSize(.small).disabled(!s.ready)
                .help(tr("Wygładza drgania kamery. Im mocniej, tym większe przybliżenie obrazu. Liczy to Twój Mac, bez internetu."))
            GyroTools(s:s,clip:clip,state:gyro)
            WorkLine(s:s,stage:Prep.Kind.shake.stage)
            if clip.steady>0,s.smoothing==nil,s.smoothProblem==nil,let k=PrepShelf.shared.steady(clip) {
                Text(tr("Obraz przybliżony o \(Int(((k.zoom-1)*100).rounded()))%, żeby nie było widać brzegów.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
            }
        }.task(id:clip.path) {let p=clip.path;gyro=nil;gyro=await Task.detached{GyroShelf.shared.probe(p)}.value}
    }
}
struct WindTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    var body:some View {
        Dial(title:tr("Usuń wiatr"),value:clip.wind,range:0...1,scale:100,format:{"\(Int(($0*100).rounded()))%"}){v in s.smoothProblem=nil;s.change{$0.wind=(v*10).rounded()/10}}
            .help(tr("Ścisza szum wiatru w mikrofonie. Mowa zostaje."))
    }
}
// Music that gives way to speech, and music heard only while editing.
struct MusicTools:View {
    @ObservedObject var s:Studio
    let layer:Layer
    private func set(_ f:(inout Layer)->Void) {s.attempt{p in if let i=p.layers.firstIndex(where:{$0.id==layer.id}) {f(&p.layers[i])}}}
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Dial(title:tr("Ścisz pod mową"),value:layer.duck,range:0...1,scale:100,format:{"\(Int(($0*100).rounded()))%"}){v in s.smoothProblem=nil;set{$0.duck=v}}
                .help(tr("Muzyka cichnie, gdy ktoś mówi w ujęciu, i wraca po ostatnim słowie."))
            WorkLine(s:s,stage:Prep.Kind.speech.stage)
            Button(tr("Dopasuj do długości filmu")){s.fitSong(layer.id)}.controlSize(.small).help(tr("Wycina albo powtarza takty w środku utworu, w miejscach, które do siebie pasują. Początek i koniec zostają."))
            Toggle(tr("Tylko do montażu"),isOn:Binding(get:{layer.guide},set:{v in set{$0.guide=v}})).font(.small)
                .help(tr("Dźwięk gra w podglądzie, ale nie trafi do gotowego filmu. Dodasz go potem na przykład w Instagramie."))
            if layer.guide {Text(s.project.songStart.map{tr("Tego dźwięku nie będzie w pliku. W Instagramie ustaw początek utworu na \(MusicTools.minutes($0)).")} ?? tr("Tego dźwięku nie będzie w pliku. Utwór nie zaczyna się razem z filmem, więc przesuń go na początek osi, jeśli chcesz dodać go w Instagramie."))
                .font(.small).foregroundColor(.copper).fixedSize(horizontal:false,vertical:true)}
        }
    }
    static func minutes(_ t:Double)->String {String(format:"%d:%04.1f",Int(t)/60,t-Double(Int(t)/60*60)).replacingOccurrences(of:".",with:comma)}
}
extension Studio {
    // Framing the tools edit now: of the beginning or of the end of a clip.
    func framingNow(_ c:Clip)->Framing {(frameEnd ? c.framingEnd(slot):nil) ?? c.framing(slot)}
    func framed(_ c:Clip,_ f:Framing,_ here:Slot)->Clip {
        var n=c
        if frameEnd,c.framingEnd(here) != nil {n.setFramingEnd(f,here);if c.framing(here).fit != f.fit {var a=c.framing(here);a.fit=f.fit;n.setFraming(a,here)}}
        else {n.setFraming(f,here);if var e=c.framingEnd(here) {e.fit=f.fit;n.setFramingEnd(e,here)}}
        return n
    }
    func moveFrame(_ on:Bool) {
        let here=slot;frameEnd=false
        change{c in c.setFramingEnd(on ? c.framing(here):nil,here)}
        if on {showFrameEnd(true)}
    }
    // Stands where the edited framing is the only one in the picture.
    func showFrameEnd(_ end:Bool) {
        frameEnd=end;draftFraming=nil
        guard ready,let c=target else {return}
        pause()
        let start:Double,length:Double
        if let l=chosen {guard let v=project.visible(l) else {return};start=v.0;length=v.1.length} else {start=project.offset(index);length=c.length}
        seek(end ? start+max(0,length-1.0/Double(project.fps)):start)
    }
    // A quick approach or retreat, from one press.
    func slowZoom(_ near:Bool) {
        let here=slot;frameEnd=false
        change{c in
            var a=c.framing(here),b=a
            if near {b.zoom=min(4,a.zoom*1.15)} else {b.zoom=max(1,a.zoom);a.zoom=min(4,a.zoom*1.15)}
            c.setFraming(a,here);c.setFramingEnd(b,here)
        }
    }
}
struct FrameMoveTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    var body:some View {
        let on=clip.framingEnd(s.slot) != nil
        Toggle(tr("Ruch kadru w ujęciu"),isOn:Binding(get:{on},set:{s.moveFrame($0)})).font(.small).disabled(!s.ready || clip.frameFollows)
            .help(tr("Kadr przechodzi równo od ustawień z początku do ustawień z końca ujęcia"))
        if on {
            Segments(Binding(get:{s.frameEnd},set:{s.showFrameEnd($0)}),[(false,tr("Początek")),(true,tr("Koniec"))]).controlSize(.small)
            Text(s.frameEnd ? tr("Ustawiasz kadr na końcu ujęcia."):tr("Ustawiasz kadr na początku ujęcia.")).font(.small).foregroundColor(.faint)
        } else {
            HStack(spacing:4) {
                Button(tr("Powolny najazd")){s.slowZoom(true)}
                Button(tr("Powolny odjazd")){s.slowZoom(false)}
            }.controlSize(.small).disabled(!s.ready || clip.frameFollows)
        }
    }
}
extension Studio {
    private func drifted(_ c:Clip,_ d:Drift,_ power:Double,_ v:Still.Sight,_ here:Slot)->Clip {var c=c;c.drift(d,power,v,here,c.framing(here).fills(here.size) ? .fill:.whole);return c}
    func liveDrift(_ d:Drift,_ power:Double) {
        guard ready,let c=target,let v=Still.known[c.path] else {return}
        let here=slot;var p=project
        for i in p.clips.indices where p.clips[i].id==c.id {p.clips[i]=drifted(p.clips[i],d,power,v,here)}
        for i in p.layers.indices where p.layers[i].clip.id==c.id {p.layers[i].clip=drifted(p.layers[i].clip,d,power,v,here)}
        movie?.grades.set(p);redraw()
    }
    func drift(_ d:Drift,_ power:Double) {
        guard let c=target else {return}
        let here=slot
        Task {
            guard let v=await Still.meet(c.path) else {alert=tr("Nie można odczytać zdjęcia ")+c.name+".";return}
            // Another clip may be chosen by now.
            guard target?.id==c.id,slot==here else {return}
            frameEnd=false;change{$0=drifted($0,d,power,v,here)}
        }
    }
    // A different movement on every photo, one after another.
    func driftAll() {
        let before=project;guard !busy else {return}
        Task {
            for c in before.clips+before.layers.map({$0.clip}) where c.still {await Still.meet(c.path)}
            guard project==before else {return}
            var p=before;frameEnd=false;p.driftAll(Still.known);update(p,at:index,seek:position)
        }
    }
}
struct DriftTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    @ViewBuilder var body:some View {
        if let g=clip.show {
            VStack(alignment:.leading,spacing:6) {
                Text(tr("Grupa zdjęć: \(g.photos.count)")).font(.small).foregroundColor(.faint)
                LazyVGrid(columns:[GridItem(.adaptive(minimum:96),spacing:4)],spacing:4) {
                    ForEach(Show.Kind.allCases,id:\.self){k in
                        Button{s.change{$0.show?.kind=k}} label:{Text(trName(k.title)).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth:.infinity)}
                            .buttonStyle(KeyStyle(tone:g.kind==k ? .steel:.plain)).controlSize(.small).accessibilityAddTraits(g.kind==k ? .isSelected:[])
                    }
                }
            }.disabled(!s.ready)
        } else {single}
    }
    private var single:some View {
        let (d,p)=clip.drifting(s.slot),pick=Binding(get:{d},set:{s.drift($0,p)})
        return VStack(alignment:.leading,spacing:6) {
            Text(tr("Ruch zdjęcia")).font(.small).foregroundColor(.faint)
            Segments(pick,[Drift.none,.closer,.away].map{($0,trName($0.rawValue))}).controlSize(.small)
            Segments(pick,[Drift.left,.right,.up,.down].map{($0,trName($0.rawValue))}).controlSize(.small)
            if d != .none {Dial(title:tr("Siła ruchu"),value:min(0.6,p),range:0.02...0.6,standard:Drift.usual,scale:100,format:{"\(Int(($0*100).rounded()))%"},live:{s.liveDrift(d,$0)}){s.drift(d,$0)}}
            if s.project.stillCount>1 {Button(tr("Różny ruch na wszystkich zdjęciach")){s.driftAll()}.controlSize(.small)}
        }.disabled(!s.ready).task(id:clip.path){await Still.meet(clip.path)}
    }
}
