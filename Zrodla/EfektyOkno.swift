import SwiftUI

extension Studio {
    // Seconds from the start of the chosen clip, or nothing when the playhead is elsewhere.
    var hereInTarget:Double? {
        guard let c=target else {return nil}
        let at:Double
        if let l=chosen {at=project.origin(l)} else {guard project.clips.indices.contains(index) else {return nil};at=project.offset(index)}
        let t=position-at
        return t>=0 && t<c.length ? t:nil
    }
    // Beats in the chosen clip: tapped ones and the metronome first, then those found in the music.
    var beatsInTarget:[Double] {
        guard let c=target else {return []}
        let at=chosen.map{project.origin($0)} ?? project.offset(index),own=project.rhythm.map{$0.t}
        return Trick.calmed((own.isEmpty ? project.marks(beats):own).map{$0-at}.filter{$0>=0 && $0<c.length})
    }
    func trick(_ t:Trick) {change{$0.setTrick(t)}}
    func untrick(_ k:Trick.Kind?) {change{c in c.tricks.removeAll{k==nil || $0.kind==k}}}
    // The picture follows the knob, history gets one step.
    func liveTrick(_ t:Trick) {
        var p=project
        if let i=p.layers.firstIndex(where:{$0.id==layer}) {p.layers[i].clip.setTrick(t)} else if p.clips.indices.contains(index) {p.clips[index].setTrick(t)}
        show(p)
    }
    func tricksEverywhere(_ all:[Trick]) {
        // Moments belong to one recording, so other clips get the effect without them.
        let plain=all.map{t->Trick in var t=t;t.hits=[];return t},mine=target?.id
        attempt{p in
            for i in p.clips.indices where p.clips[i].id != mine {p.clips[i].tricks=plain}
            for i in p.layers.indices where p.layers[i].kind == .video && p.layers[i].clip.id != mine {p.layers[i].clip.tricks=plain}
        }
    }
}
struct TrickPanel:View {
    @ObservedObject var s:Studio
    let clip:Clip
    var body:some View {
        Sections {
            Block(line:false) {
                HStack {
                    Heading(tr("Efekty ujęcia"));Spacer()
                    if !clip.tricks.isEmpty {
                        Menu("⋯") {
                            Button(tr("Te same efekty wszędzie")){s.tricksEverywhere(clip.tricks)}
                            Button(tr("Usuń wszystkie efekty")){s.untrick(nil)}
                        }.menuStyle(.borderlessButton).frame(width:34).accessibilityLabel(tr("Więcej"))
                    }
                }
                Text(clip.name).font(.small).foregroundColor(.faint).lineLimit(1).truncationMode(.middle)
                if clip.tricks.isEmpty {Text(tr("Kliknij efekt, aby go dodać. Możesz też napisać do AI, np. „dodaj śnieg za osobą”.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
                ForEach(clip.tricks,id:\.kind){TrickCard(s:s,clip:clip,trick:$0)}
            }
            ForEach(Trick.Group.allCases,id:\.self){g in
                Block {
                    Heading(g.title)
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:112),spacing:4)],spacing:4) {
                        ForEach(Trick.Kind.allCases.filter{$0.group==g},id:\.self){k in
                            let on=clip.trick(k) != nil
                            Button{if on {s.untrick(k)} else {s.trick(Trick(k))}} label:{Text(k.title).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth:.infinity)}
                                .buttonStyle(KeyStyle(tone:on ? .copper:.plain)).controlSize(.small).disabled(!s.ready || (!on && clip.tricks.count>=Trick.most)).accessibilityAddTraits(on ? .isSelected:[])
                        }
                    }
                    if g == .person {Text(tr("Działa, gdy w kadrze widać człowieka. Znajduje go Twój Mac, bez internetu.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
                }
            }
            if clip.tricks.count>=Trick.most {Text(tr("Jedno ujęcie ma najwyżej \(Trick.most) efektów.")).font(.small).foregroundColor(.warn)}
        }
    }
}
private struct TrickCard:View {
    @ObservedObject var s:Studio
    let clip:Clip
    let trick:Trick
    private func with(_ f:(inout Trick)->Void)->Trick {var t=trick;f(&t);return t}
    private func side(_ v:Double)->String {abs(v)<0.005 ? "0":Blur.percent(abs(v))+(v<0 ? " ←":" →")}
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text(trick.kind.title);Spacer()
                Button{s.untrick(trick.kind)} label:{Image(systemName:"xmark").font(.system(size:10,weight:.semibold)).frame(width:20,height:20).contentShape(Rectangle())}.buttonStyle(.plain).foregroundColor(.faint)
                    .help(tr("Usuń efekt")).accessibilityLabel(tr("Usuń efekt")+" "+trick.kind.title)
            }
            Knobs {
                Dial(title:tr("Siła"),value:trick.power,range:0.05...1,standard:trick.kind.usual,scale:100,format:Blur.percent,live:{v in s.liveTrick(with{$0.power=v})}){v in s.trick(with{$0.power=v})}
                if trick.kind.sided {Dial(title:trick.kind == .rays ? tr("Skąd światło"):tr("Wiatr"),value:trick.side,range:-1...1,scale:100,format:side,live:{v in s.liveTrick(with{$0.side=v})}){v in s.trick(with{$0.side=v})}}
            }
            if trick.kind.airy {
                Toggle(tr("Za osobą"),isOn:Binding(get:{trick.behind},set:{v in s.trick(with{$0.behind=v})})).font(.small).help(tr("Człowiek w kadrze zasłania efekt. Kilka płatków zostaje przed nim."))
            }
            if trick.kind.timed {
                let inside=clip.hits(trick).count
                Text(trick.hits.isEmpty ? (trick.kind.short ? tr("Raz, na początku ujęcia"):tr("Przez całe ujęcie")):tr("W wybranych chwilach: \(inside)")).font(.small).foregroundColor(.faint)
                HStack(spacing:4) {
                    Button(tr("Dodaj tutaj")){
                        guard let t=s.hereInTarget else {return}
                        s.trick(with{$0.hits=clip.pinned(clip.hits(trick)+[t])})
                    }.disabled(s.hereInTarget==nil || trick.hits.count>=Trick.mostHits).help(tr("Efekt zdarzy się tam, gdzie stoi głowica"))
                    Button(tr("W rytm")){
                        let b=s.beatsInTarget
                        if b.isEmpty {s.showBeats(true);s.note=tr("Nie ma jeszcze uderzeń w tym ujęciu. Zmora mierzy rytm muzyki, spróbuj za chwilę. Możesz też wystukać rytm.")} else {s.trick(with{$0.hits=clip.pinned(b)})}
                    }.help(tr("Efekt zdarzy się na uderzeniach muzyki, najwyżej trzy razy na sekundę"))
                    if !trick.hits.isEmpty {Button(tr("Wyczyść")){s.trick(with{$0.hits=[]})}}
                }.controlSize(.small)
            }
            if trick.kind == .strobe {Text(tr("Najwyżej trzy błyski na sekundę. Szybsze mogą wywołać atak u osób z padaczką światłoczułą.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
        }.frame(maxWidth:.infinity,alignment:.leading).plate()
    }
}
