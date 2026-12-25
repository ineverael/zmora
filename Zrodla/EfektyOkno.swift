import SwiftUI
import AVFoundation
import CoreImage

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
// The user's frame with every effect. The frame never leaves the program.
@MainActor final class TrickShots:ObservableObject {
    @Published private(set) var shots:[Trick.Kind:NSImage]=[:]
    @Published private(set) var film:(kind:Trick.Kind,all:[NSImage])?
    private var key="",work:Task<Void,Never>?,playing:Task<Void,Never>?,ready:TrickShot?
    func show(_ c:Clip,at t:Double) {
        let source=c.source(at:min(max(0,t),max(0,c.length-0.05)))
        let new="\(c.path) \((source*2).rounded()) \(c.grade.hashValue) \(c.worn.hashValue)"
        guard new != key else {return}
        key=new;ready=nil;film=nil;work?.cancel()
        work=Task.detached(priority:.utility){[weak self] in
            try? await Task.sleep(nanoseconds:350_000_000)
            guard !Task.isCancelled,let m=try? await MediaCache.shared.get(c.path) else {return}
            let g=AVAssetImageGenerator(asset:m.asset);g.maximumSize=CGSize(width:320,height:320);g.appliesPreferredTrackTransform=true
            // The echo needs moments that differ, so here they must be exact.
            g.requestedTimeToleranceBefore=time(0.02);g.requestedTimeToleranceAfter=time(0.02)
            func frame(_ at:Double)->CIImage? {
                guard !Task.isCancelled,let i=try? g.copyCGImage(at:time(at),actualTime:nil),let made=StyleShots.draw(i,c.grade,c.worn,t) else {return nil}
                return CIImage(cgImage:made,options:[.colorSpace:NSNull()])
            }
            guard let base=frame(source) else {return}
            let old=[0.12,0.24,0.36].map{source-$0}.filter{$0>=m.range.start.seconds}.compactMap(frame),area=base.extent
            var shot=TrickShot(base:base,old:old.filter{$0.extent==area},area:area,person:nil)
            // Looking for a person takes the longest, so those come last.
            for k in Trick.Kind.allCases.filter({$0.group != .person})+Trick.Kind.allCases.filter({$0.group == .person}) {
                if k.group == .person,shot.person==nil {shot.person=People.find(base,area,fine:true,cpu:false)}
                guard !Task.isCancelled,let made=StyleShots.picture(shot.still(k),area) else {return}
                await self?.put(k,made,new)
            }
            await self?.keep(shot,new)
        }
    }
    private func image(_ i:CGImage)->NSImage {NSImage(cgImage:i,size:NSSize(width:i.width,height:i.height))}
    private func put(_ k:Trick.Kind,_ i:CGImage,_ mine:String) {if mine==key {shots[k]=image(i)}}
    private func keep(_ s:TrickShot,_ mine:String) {if mine==key {ready=s}}
    // Under the pointer the effect moves. Its frames are made then, and only for this one.
    func play(_ k:Trick.Kind?) {
        playing?.cancel();film=nil
        guard let k,TrickShot.moves(k),let shot=ready else {return}
        let mine=key
        playing=Task.detached(priority:.userInitiated){[weak self] in
            try? await Task.sleep(nanoseconds:120_000_000)
            var all:[CGImage]=[]
            for n in 0..<TrickShot.frames {guard !Task.isCancelled,let i=StyleShots.picture(shot.moving(k,n),shot.area) else {return};all.append(i)}
            await self?.put(k,all,mine)
        }
    }
    private func put(_ k:Trick.Kind,_ all:[CGImage],_ mine:String) {if mine==key,!(playing?.isCancelled ?? true) {film=(k,all.map(image))}}
}
struct TrickPanel:View {
    @ObservedObject var s:Studio
    let clip:Clip
    @StateObject private var shots=TrickShots()
    private func tile(_ k:Trick.Kind)->some View {
        let on=clip.trick(k) != nil,off = !s.ready || (!on && clip.tricks.count>=Trick.most)
        return Button{if on {s.untrick(k)} else {s.trick(Trick(k))}} label:{
            if let f=shots.film,f.kind==k {
                TimelineView(.periodic(from:.now,by:TrickShot.pace)){x in ShotTile(image:f.all[Int(x.date.timeIntervalSinceReferenceDate/TrickShot.pace)%f.all.count],title:k.title,on:on)}
            } else {ShotTile(image:shots.shots[k],title:k.title,on:on)}
        }.buttonStyle(.plain).opacity(off ? 0.45:1).disabled(off).onHover{shots.play($0 ? k:nil)}
            .help(k.title).accessibilityLabel(k.title).accessibilityAddTraits(on ? .isSelected:[])
    }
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
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:78),spacing:6)],spacing:8) {
                        ForEach(Trick.Kind.allCases.filter{$0.group==g},id:\.self){tile($0)}
                    }
                    if g == .person {Text(tr("Działa, gdy w kadrze widać człowieka. Znajduje go Twój Mac, bez internetu.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
                }
            }
            if clip.tricks.count>=Trick.most {Text(tr("Jedno ujęcie ma najwyżej \(Trick.most) efektów.")).font(.small).foregroundColor(.warn)}
        }.task(id:"\(clip.id) \((s.position*2).rounded()) \(clip.grade.hashValue) \(clip.worn.hashValue)"){if !s.playing {shots.show(clip,at:s.part(of:clip)*clip.length)}}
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
