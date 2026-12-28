import SwiftUI

struct Inspector:View {
    @ObservedObject var s:Studio
    @ObservedObject var v:SourceViewer
    @ObservedObject private var typing=Typing.shared
    @AppStorage("inspectorTab") private var tab=0
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Segments($tab,[(0,tr("Ujęcie")),(3,tr("Efekty")),(1,tr("Kolor")),(2,"AI")])
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    if tab==2,s.assistantOut {
                        Text(tr("Panel AI jest w osobnym oknie.")).foregroundColor(.faint)
                        HStack {Button(tr("Pokaż okno")){s.detachAssistant()};Button(tr("Przypnij tutaj")){s.dockAssistant()}}
                    }
                    else if tab==2 {AssistantPanel(s:s,a:s.assistant)}
                    else if let clip=s.target {
                        // The embedded source hides the montage. Do not edit (or Delete) clips the user cannot see.
                        Group {
                            if let t=s.chosenTitle,tab==0 {TitleTools(s:s,title:t).id(t.id)}
                            else if let b=s.chosenBars,tab==0 {BarsTools(s:s,bars:b).id(b.id)}
                            else if s.chosenBars != nil {Text(tr("Wybrane są pasy kinowe. Zmienisz je w zakładce Ujęcie.")).foregroundColor(.faint)}
                            else if s.chosenTitle != nil {Text(tr("Wybrany jest napis. Jego kolor zmienisz w zakładce Ujęcie.")).foregroundColor(.faint)}
                            else if tab==3,s.chosen?.kind == .audio {Text(tr("Dźwięk nie ma efektów obrazu. Wybierz ujęcie albo przebitkę.")).foregroundColor(.faint)}
                            else if tab==3 {TrickPanel(s:s,clip:clip).id(clip.id)}
                            else if tab==0 {ClipTools(s:s,clip:clip,layer:s.chosen).id(clip.id)}
                            else if s.chosen?.kind == .audio {Text(tr("Dźwięk nie ma korekcji koloru. Wybierz ujęcie albo przebitkę.")).foregroundColor(.faint)}
                            else {ColorPanel(s:s,clip:clip).id(clip.id)}
                        }.disabled(v.inline)
                    } else {Text(tr("Wybierz ujęcie na osi.")).foregroundColor(.faint)}
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,8)
            }
        }.padding(14)
        // Delete works in every tab.
        .background(DeleteKey(on:!v.inline && s.target != nil && !typing.on && !s.busy){s.remove()})
    }
}
// SwiftUI's own .delete shortcut does not answer to the Backspace key, so the key is read directly.
struct DeleteKey:NSViewRepresentable {
    let on:Bool
    let act:()->Void
    final class Catcher:NSView {
        var owner:DeleteKey?
        override func hitTest(_ p:NSPoint)->NSView? {nil}
        override func performKeyEquivalent(with e:NSEvent)->Bool {
            // Backspace and forward Delete. A field being typed in keeps them.
            guard e.type == .keyDown,[51,117].contains(e.keyCode),e.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty,
                  let owner,owner.on,!((window?.firstResponder as? NSText)?.isEditable ?? false) else {return super.performKeyEquivalent(with:e)}
            // A held key removes one item, not the whole montage.
            if !e.isARepeat {owner.act()}
            return true
        }
    }
    func makeNSView(context:Context)->Catcher {let v=Catcher();v.owner=self;return v}
    func updateNSView(_ v:Catcher,context:Context) {v.owner=self}
}
struct ClipTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    let layer:Layer?
    private func seconds(_ v:Double)->String {String(format:"%.1f s",v)}
    private func times(_ v:Double)->String {String(format:"%.2f×",v)}
    var body:some View {
        Sections {tools}
    }
    @ViewBuilder private var tools:some View {
        Block(line:false) {
        Text(clip.name).lineLimit(1).truncationMode(.middle)
        if let layer {Text(layer.kind == .video ? (layer.pane.map{tr("Pole \($0.mark) podziału ekranu")} ?? tr("Przebitka")):(layer.anchor==nil ? tr("Muzyka"):tr("Dźwięk ujęcia"))).font(.small).foregroundColor(.faint)}
        VStack(alignment:.leading,spacing:4) {
            if !clip.still {
                Text(tr("Od").padding(toLength:7,withPad:" ",startingAt:0)+clock(clip.start))
                Text(tr("Do").padding(toLength:7,withPad:" ",startingAt:0)+clock(clip.end))
            }
            Text(tr("Czas").padding(toLength:7,withPad:" ",startingAt:0)+clock(clip.length)).foregroundColor(.copper)
        }.font(.system(size:12,design:.monospaced)).frame(maxWidth:260,alignment:.leading).plate()
        if layer==nil {
            HStack {
                Button("←"){s.move(-1)}.disabled(s.index==0).help(tr("Przenieś wcześniej"))
                Button("→"){s.move(1)}.disabled(s.index+1==s.project.clips.count).help(tr("Przenieś później"))
                if !clip.still {Button(tr("Odłącz dźwięk")){s.detach()}.disabled(clip.muted)}
            }
        }
        HStack {
            if !clip.still {Button(clip.muted ? tr("Włącz dźwięk"):tr("Wycisz")){s.mute()}}
            Button(tr("Usuń z osi")){s.remove()}
        }
        if let l=layer,l.kind == .video,l.pane==nil {Button(tr("Pasy na tę przebitkę")){s.addBars(over:l)}.help(tr("Czarne pasy zamkną się dokładnie na jej początku i zaczną chować na jej końcu"))}
        }
        if layer==nil,s.index>0,s.index<s.project.clips.count {Block{JoinTools(s:s,clip:clip)}}
        if let l=layer,l.kind == .video,clip.show==nil {Block{PaneTools(s:s,layer:l)}}
        if clip.still {
            Block {
                Heading(tr("Zdjęcie na osi"))
                Dial(title:tr("Czas"),value:clip.length,range:0.5...60,standard:Still.length,log:true,format:seconds){v in s.attempt{try $0.showStill(clip.id,for:v)}}
                HStack(spacing:4) {ForEach(Still.lengths,id:\.self){k in Button("\(Int(k)) s"){s.attempt{try $0.showStill(clip.id,for:k)}}.controlSize(.small)}}
                DriftTools(s:s,clip:clip)
            }
            // A group fills the whole frame by itself.
            if clip.show==nil {Block{FramingTools(s:s,clip:clip).id(s.frameEnd)};Block{PlacingTools(s:s,clip:clip,layer:layer)}}
        } else {moving}
    }
    @ViewBuilder private var moving:some View {
        if layer?.kind != .audio {Block{FramingTools(s:s,clip:clip).id(s.frameEnd)};Block{PlacingTools(s:s,clip:clip,layer:layer)};Block{SlipTools(s:s,clip:clip,id:layer?.id ?? clip.id)};Block{SteadyTools(s:s,clip:clip)};Block{TrackTools(s:s,clip:clip)};Block{EraseTools(s:s,d:s.eraser,clip:clip)}}
        Block {
        Heading(tr("Dźwięk"))
        Knobs() {
            Dial(title:tr("Głośność"),value:clip.volume,range:0...2,standard:1,scale:100,format:{"\(Int(($0*100).rounded()))%"}){v in s.change{$0.volume=v}}
            Dial(title:tr("Narastanie"),value:min(clip.fadeIn,clip.length),range:0...max(0.1,min(10,clip.length)),format:seconds){v in s.change{$0.fadeIn=v}}
            Dial(title:tr("Zanikanie"),value:min(clip.fadeOut,clip.length),range:0...max(0.1,min(10,clip.length)),format:seconds){v in s.change{$0.fadeOut=v}}
            WindTools(s:s,clip:clip)
        }.disabled(clip.muted)
        WorkLine(s:s,stage:Prep.Kind.wind.stage)
        if let l=layer,l.kind == .audio,s.project.sort(l) == .muzyka {MusicTools(s:s,layer:l)}
        }
        if let l=layer,s.project.sort(l) == .muzyka {
            Block {
                Heading(tr("Fragment utworu"))
                Dial(title:tr("Zacznij od"),value:clip.start,range:0...max(0.1,l.limit-0.5),format:{String(clock($0).prefix(5))}){v in s.slip(l.id,to:v)}
                Text(tr("Muzyka zostaje w tym samym miejscu na osi, zmienia się tylko odtwarzany fragment.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
            }
        }
        Block {
        Heading(tr("Prędkość"))
        HStack(spacing:4){
            ForEach([0.25,0.5,1,2,4],id:\.self){k in
                Button(String(format:"%g×",k)){s.speed(k,k)}.controlSize(.small)
            }
        }
        if !clip.curved {
        Knobs() {
        Dial(title:clip.constant ? tr("Stała"):tr("Na początku"),value:clip.speed,range:0.1...8,standard:1,log:true,format:times){v in s.speed(v,clip.constant ? v:clip.speedEnd)}
        if !clip.constant {
            Dial(title:tr("Na końcu"),value:clip.speedEnd,range:0.1...8,standard:1,log:true,format:times){v in s.speed(clip.speed,v)}
        }
        }
        Toggle(tr("Zmiana prędkości w ujęciu"),isOn:Binding(get:{!clip.constant},set:{$0 ? s.speed(clip.speed,min(8,clip.speed*2)):s.speed(clip.speed,clip.speed)})).font(.small)
        }
        if layer?.pane==nil {CurveTools(s:s,clip:clip,layer:layer)}
        if layer?.kind != .audio {SmoothTools(s:s,clip:clip)}
        Text(tr("Wysokość dźwięku pozostaje bez zmian.")).font(.small).foregroundColor(.faint)
        }
        if layer?.kind != .audio {Block{BlurTools(s:s,clip:clip)}}
    }
}
