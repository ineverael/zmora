import SwiftUI

struct Wave:View {
    let clip:Clip
    @State private var peaks:[Float]=[]
    var body:some View {
        Canvas {ctx,size in
            guard !peaks.isEmpty,size.width>1 else {return}
            var p=Path()
            for x in stride(from:0.5,to:size.width,by:2) {
                let t=clip.length*x/size.width
                let a=Int(clip.source(at:t)*Double(Waves.rate)),b=Int(clip.source(at:min(clip.length,t+clip.length*2/size.width))*Double(Waves.rate))
                guard peaks.indices.contains(a) else {continue}
                var g=clip.volume
                if clip.fadeIn>0 {g*=min(1,t/clip.fadeIn)}
                if clip.fadeOut>0 {g*=min(1,(clip.length-t)/clip.fadeOut)}
                let v=min(1,Double(peaks[a...max(a,min(b,peaks.count-1,a+400))].max() ?? 0)*g)*size.height*0.95
                p.move(to:CGPoint(x:x,y:size.height));p.addLine(to:CGPoint(x:x,y:size.height-max(0.5,v)))
            }
            ctx.stroke(p,with:.color(Color.steelLight.opacity(clip.muted ? 0.2:0.85)),lineWidth:1)
        }.allowsHitTesting(false)
        .task(id:clip.path){peaks=(try? await Waves.shared.peaks(clip.path)) ?? []}
    }
}
struct Timeline:View {
    enum Grab:Equatable {case seek,move,start,end}
    struct Drag {var id:UUID;var layer:Bool;var grab:Grab;var from:Double;var unit:Double;var moved=false;var draft:Project?;var title=false;var bars=false;var other:UUID?}
    @ObservedObject var v:SourceViewer
    @ObservedObject var s:Studio
    @ObservedObject var a:AssistantLink
    var height=190.0
    @State private var zoom=1.0
    @State private var drag:Drag?
    @ObservedObject private var typing=Typing.shared
    @AppStorage("timelineSkimmer") private var skimmer=true
    private let ruler=20.0,low=30.0,line=22.0,belt=16.0
    // A higher timeline shows larger clips and leaves the rest to more tracks.
    private var tall:Double {62+min(68,max(0,height-190)*0.5)}
    private var shown:Project {drag?.draft ?? s.project}
    // What the waiting proposal would do. It is told in the time of the present montage, so it goes away while something is dragged.
    private var planned:[Planned] {drag?.draft==nil ? a.marks:[]}
    var body:some View {
        VStack(alignment:.leading,spacing:9){
            header
            GeometryReader {g in
                let p=shown
                // With no clips yet, music alone sets the scale. Music longer than the film leaves room for its tail.
                let length=max(p.clips.isEmpty ? p.layers.map{$0.at+$0.clip.length}.max() ?? 0:p.length,0.001)
                let tail=p.layers.contains{rest($0,p)>0.05} ? 90.0:0
                let plans=planned,now=max(s.project.clips.isEmpty ? length:max(s.project.length,0.001),plans.map{$0.to}.max() ?? 0)
                let unit=drag?.unit ?? (g.size.width-tail)*zoom/now
                let over=lanes(p,.video),under=lanes(p,.audio)
                let belts=p.bars.compactMap{b in p.veil(b).map{(id:b.id,v:$0)}},top=ruler+(belts.isEmpty ? 0:belt+3)
                let words=rows(p),head=top+Double(words.count)*(line+3)
                let news=ghosts(plans,.over),tunes=ghosts(plans,.sound)
                let mainY=head+Double(over.count)*(low+3)+Double(news.count)*(line+3),deep=mainY+tall+4+Double(under.count)*(low+3)
                ScrollView([.horizontal,.vertical]) {
                    ZStack(alignment:.topLeading){
                        Color.panel
                        marks(length,unit)
                        ForEach(Array(words.enumerated()),id:\.offset){n,list in
                            ForEach(list,id:\.title.id){t in caption(t,p,unit).offset(x:t.from*unit,y:top+Double(n)*(line+3))}
                        }
                        ForEach(belts,id:\.id){b in strip(b.id,b.v,p,unit).offset(x:b.v.from*unit,y:ruler)}
                        ForEach(Array(over.enumerated()),id:\.offset){n,list in
                            ForEach(list){l in layer(l,p,unit).offset(x:start(l,p)*unit,y:head+Double(news.count)*(line+3)+Double(over.count-1-n)*(low+3))}
                        }
                        ForEach(Array(p.clips.enumerated()),id:\.element.id){i,c in
                            block(i,c,unit).offset(x:p.offset(i)*unit,y:mainY)
                        }
                        ForEach(Array(p.clips.indices.dropFirst()),id:\.self){i in
                            if let j=p.joint(i) {passage(j,unit).offset(x:p.offset(i)*unit-max(14,j.length*unit)/2,y:mainY+tall-21)}
                        }
                        ForEach(p.marks){m in
                            if let t=p.moment(m.pin) {
                                Rectangle().fill(Color.warn.opacity(0.55)).frame(width:1,height:mainY+tall-ruler).offset(x:t*unit,y:ruler).allowsHitTesting(false)
                                MarkerFlag(s:s,marker:m,at:t).offset(x:t*unit-8)
                            }
                        }
                        ForEach(Array(under.enumerated()),id:\.offset){n,list in
                            ForEach(list){l in
                                layer(l,p,unit).offset(x:start(l,p)*unit,y:mainY+tall+4+Double(n)*(low+3))
                                if rest(l,p)>0.05 {more(rest(l,p)).offset(x:p.length*unit,y:mainY+tall+4+Double(n)*(low+3))}
                            }
                        }
                        ForEach(Array(news.enumerated()),id:\.offset){n,list in ForEach(list){m in ghost(m,unit,line).offset(x:m.from*unit,y:head+Double(n)*(line+3))}}
                        ForEach(Array(tunes.enumerated()),id:\.offset){n,list in ForEach(list){m in ghost(m,unit,line).offset(x:m.from*unit,y:deep+Double(n)*(line+3))}}
                        ForEach(plans.filter{$0.row == .clips}){m in ghost(m,unit,tall).offset(x:m.from*unit,y:mainY)}
                        if s.beatsOn {RhythmLines(all:p.rhythm,unit:unit).frame(width:max(1,p.length*unit),height:max(1,mainY+tall-ruler)).offset(y:ruler)}
                        Rectangle().fill(Color.head).frame(width:1.5).shadow(color:.copper,radius:3).offset(x:s.position*unit).allowsHitTesting(false)
                    }
                    .frame(width:max(g.size.width,max(length,now)*unit+tail),height:max(g.size.height,deep+2+Double(tunes.count)*(line+3)),alignment:.topLeading)
                    .contentShape(Rectangle()).coordinateSpace(name:"os")
                    .gesture(DragGesture(minimumDistance:0,coordinateSpace:.named("os")).onChanged{d in seek(d.location.x/unit)})
                    .onContinuousHover(coordinateSpace:.named("os")){phase in
                        guard skimmer,!v.inline,drag==nil else {return}
                        switch phase {
                        case .active(let q):s.skim(q.x/unit)
                        case .ended:s.skim(nil)
                        }
                    }
                    .dropDestination(for:String.self){paths,q in s.drop(paths,at:q.x/unit,overlay:q.y<mainY && !s.project.clips.isEmpty)}
                }
            }.frame(height:height).clipShape(RoundedRectangle(cornerRadius:6)).overlay(RoundedRectangle(cornerRadius:6).stroke(Color.line,lineWidth:1))
        }.padding(.horizontal,14).padding(.vertical,10)
    }
    private var header:some View {
        HStack {
            Heading(tr("Oś czasu")).padding(.trailing,6)
            Menu(tr("Dodaj")) {
                Button(tr("Napis   ⌘T")){s.addTitle()}.disabled(!s.ready)
                Button(tr("Napisy z pliku SRT…")){s.pickSubtitles()}.disabled(!s.ready)
                Button(tr("Pasy kinowe")){s.addBars()}.disabled(!s.ready)
                Divider()
                Button(tr("Muzyka…")){s.pickMusic()}.disabled(s.busy)
                Button(tr("Podziel ekran…")){s.openSplit()}.disabled(!s.ready || s.project.library.isEmpty)
            }.menuStyle(.borderlessButton).font(.system(size:12,weight:.medium)).frame(width:62)
            .padding(.horizontal,8).padding(.vertical,4).background(RoundedRectangle(cornerRadius:4).fill(Color.key)).overlay(RoundedRectangle(cornerRadius:4).stroke(Color.black.opacity(0.8),lineWidth:1))
            Button(tr("Rytm…")){s.showingRhythm=true}.disabled(s.busy).popover(isPresented:$s.showingRhythm,arrowEdge:.top){RhythmPanel(s:s)}
                .help(tr("Wystukaj rytm albo włącz metronom"))
            if !s.project.taps.isEmpty || s.project.metro != nil || s.project.layers.contains(where:{s.project.sort($0) == .muzyka}) {
                Toggle(tr("Uderzenia"),isOn:Binding(get:{s.beatsOn},set:{s.showBeats($0)})).font(.small).help(tr("Zmierz rytm muzyki i pokaż uderzenia. Krawędzie ujęć przyciągają się do kresek."))
                if !s.measuring.isEmpty {ProgressView().controlSize(.small)}
            }
            Toggle(tr("Podgląd pod kursorem"),isOn:$skimmer).font(.small)
            Image(systemName:"minus.magnifyingglass").foregroundColor(.faint)
            Fader(value:$zoom,range:1...20).frame(width:110).accessibilityLabel(tr("Powiększenie osi"))
            if !a.marks.isEmpty {legend}
            Spacer()
            if v.inline {
                Button(tr("Wróć do montażu")){v.dismiss()}
            } else {
                Button(tr("M   Znacznik")){s.toggleMark()}.keyboardShortcut("m",modifiers:[]).disabled(typing.on).help(tr("Dodaj lub usuń znacznik pod głowicą"))
                Button(tr("I   Ustaw początek")){s.edit(.first)}.keyboardShortcut("i",modifiers:[]).disabled(typing.on)
                Button(tr("Podziel")){s.edit(.split)}.keyboardShortcut("b")
                Button(tr("O   Ustaw koniec")){s.edit(.last)}.keyboardShortcut("o",modifiers:[]).disabled(typing.on)
            }
        }.disabled(!s.ready && !v.inline && !(s.project.clips.isEmpty && !s.busy))
        .onChange(of:s.project.layers.map{$0.clip.path}){_ in if s.beatsOn {s.showBeats(true)}}
    }
    private static func tone(_ k:Planned.Kind)->Color {k == .added ? Color(red:0.36,green:0.80,blue:0.47):(k == .removed ? Color(red:0.95,green:0.36,blue:0.32):.warn)}
    private var legend:some View {
        HStack(spacing:9) {
            Text(tr("Propozycja:")).foregroundColor(.faint)
            ForEach([Planned.Kind.added,.changed,.removed].filter{k in a.marks.contains{$0.kind==k}},id:\.self){k in
                HStack(spacing:4) {RoundedRectangle(cornerRadius:2).fill(Timeline.tone(k)).frame(width:9,height:9);Text(trName(k.rawValue))}
            }
        }.font(.small).fixedSize().help(tr("Kolory pokazują, co zmieni propozycja AI. Na razie nic nie jest zmienione."))
    }
    // New things that overlap get separate rows.
    private func ghosts(_ all:[Planned],_ row:Planned.Row)->[[Planned]] {
        var out:[[Planned]]=[]
        for m in all.filter({$0.row==row}).sorted(by:{$0.from<$1.from}) {
            if let i=out.firstIndex(where:{$0.last!.to<=m.from+0.001}) {out[i].append(m)} else {out.append([m])}
        }
        return out
    }
    private func ghost(_ m:Planned,_ unit:Double,_ high:Double)->some View {
        let w=max(4,(m.to-m.from)*unit-2),c=Timeline.tone(m.kind)
        return ZStack(alignment:.leading) {
            RoundedRectangle(cornerRadius:4).fill(c.opacity(0.16));RoundedRectangle(cornerRadius:4).strokeBorder(c,style:StrokeStyle(lineWidth:1.5,dash:[5,3]))
            if w>=70 {Text("+ "+English.line(m.text)).font(.small).lineLimit(1).foregroundColor(c).padding(.horizontal,6)}
        }.frame(width:w,height:high).help(English.line(m.text)).accessibilityElement().accessibilityLabel(tr("Propozycja: ")+English.line(m.text))
    }
    // Over something that is on the timeline: a stripe for a change, a crossed red field for what goes away.
    @ViewBuilder private func plan(_ id:UUID,_ from:Double,_ unit:Double,_ w:Double,_ high:Double)->some View {
        let mine=planned.filter{$0.row == .item(id)}
        if !mine.isEmpty {
            ZStack(alignment:.topLeading) {
                ForEach(mine){m in
                    let x=max(0,(m.from-from)*unit),long=max(3,min(w-x,(m.to-m.from)*unit)),c=Timeline.tone(m.kind)
                    Group {
                        if m.kind == .removed {
                            Canvas {ctx,size in
                                ctx.fill(Path(CGRect(origin:.zero,size:size)),with:.color(c.opacity(0.35)))
                                var p=Path();for k in stride(from:-size.height,to:size.width,by:9) {p.move(to:CGPoint(x:k,y:size.height));p.addLine(to:CGPoint(x:k+size.height,y:0))}
                                ctx.stroke(p,with:.color(c.opacity(0.9)),lineWidth:1.5)
                            }
                        } else {
                            ZStack(alignment:.bottom) {c.opacity(0.10);c.frame(height:4)}
                        }
                    }.frame(width:long,height:high).offset(x:x).accessibilityElement().accessibilityLabel(tr("Propozycja: ")+English.line(m.text))
                }
            }.frame(width:w,height:high,alignment:.topLeading).clipShape(RoundedRectangle(cornerRadius:4)).allowsHitTesting(false)
        }
    }
    private func planText(_ id:UUID)->String {let t=planned.filter{$0.row == .item(id)}.map{$0.text};return t.isEmpty ? "":tr("Propozycja AI. ")+t.joined(separator:". ")}
    // What is drawn of a layer. Without clips nothing plays yet, but the music is already there.
    private func part(_ l:Layer,_ p:Project)->(Double,Clip)? {p.visible(l) ?? (p.clips.isEmpty && l.kind == .audio ? (max(0,l.at),l.clip):nil)}
    private func start(_ l:Layer,_ p:Project)->Double {part(l,p)?.0 ?? 0}
    // Seconds of music that lie behind the end of the film.
    private func rest(_ l:Layer,_ p:Project)->Double {
        p.clips.isEmpty || l.kind != .audio || l.anchor != nil || p.visible(l)==nil ? 0:max(0,p.origin(l)+l.clip.length-p.length)
    }
    private func more(_ t:Double)->some View {
        Text("+"+String(clock(t).prefix(5))).font(.small.monospacedDigit()).foregroundColor(.faint).frame(width:84,height:low,alignment:.center)
            .background(RoundedRectangle(cornerRadius:4).fill(Color(red:0.12,green:0.16,blue:0.19).opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius:4).strokeBorder(style:StrokeStyle(lineWidth:1,dash:[3,3])).foregroundColor(.line))
            .help(tr("Utwór trwa dalej. Gdy wydłużysz montaż, zabrzmi więcej.")).accessibilityLabel(tr("Utwór trwa jeszcze ")+clock(t))
    }
    // Layers that overlap in time get separate rows.
    private func lanes(_ p:Project,_ kind:Layer.Kind)->[[Layer]] {
        var rows:[[Layer]]=[],ends:[Double]=[]
        for l in p.layers where l.kind==kind {
            guard let (a,c)=part(l,p) else {continue}
            if let i=rows.indices.first(where:{r in rows[r].allSatisfy{o in part(o,p).map{a>=$0.0+$0.1.length-0.0001 || a+c.length<=$0.0+0.0001} ?? true}}) {rows[i].append(l);ends[i]=max(ends[i],a+c.length)}
            else {rows.append([l]);ends.append(a+c.length)}
        }
        return rows
    }
    private func rows(_ p:Project)->[[ShownTitle]] {
        var out:[[ShownTitle]]=[]
        for t in p.titles.compactMap({t in p.shown(t).map{ShownTitle(from:$0.from,to:$0.to,title:t)}}).sorted(by:{$0.from<$1.from}) {
            if let i=out.firstIndex(where:{$0.last!.to<=t.from+0.001}) {out[i].append(t)} else {out.append([t])}
        }
        return out
    }
    private func caption(_ t:ShownTitle,_ p:Project,_ unit:Double)->some View {
        let w=max(3,(t.to-t.from)*unit-2),on=s.caption==t.title.id || s.picked.contains(t.title.id),number=p.titleNumbers[t.title.id] ?? ""
        return HStack(spacing:5) {
            if w>=26 {Text(number).font(.system(size:10,weight:.bold)).fixedSize().foregroundColor(on ? Color(white:0.05):.head)}
            if w>=60 {Text(t.title.line).lineLimit(1).font(.small)}
        }.padding(.horizontal,5).frame(width:w,height:line,alignment:.leading).foregroundColor(on ? Color(white:0.05):.ink)
        .background(RoundedRectangle(cornerRadius:4).fill(on ? Color.copper:Color(red:0.30,green:0.24,blue:0.20))).clipped().overlay(alignment:.topLeading){plan(t.title.id,t.from,unit,w,line)}.contentShape(Rectangle())
        .help(t.title.line).accessibilityElement().accessibilityLabel(tr("Napis ")+number+": "+t.title.line).accessibilityAddTraits(on ? [.isButton,.isSelected]:.isButton).accessibilityAction{s.chooseTitle(t.title.id)}
        .gesture(pinGrip(t.title.id,t.from,w,unit))
    }
    // Cinema bars, with slopes where they move in and out.
    private func strip(_ id:UUID,_ b:ShownBars,_ p:Project,_ unit:Double)->some View {
        let w=max(3,(b.to-b.from)*unit-2),on=s.caption==id || s.picked.contains(id),number=p.barNumbers[id] ?? "",a=min(w,b.slideIn*unit),c=max(a,w-b.slideOut*unit)
        let shape=Path{q in q.move(to:CGPoint(x:0,y:belt));q.addLine(to:CGPoint(x:a,y:0));q.addLine(to:CGPoint(x:c,y:0));q.addLine(to:CGPoint(x:w,y:belt));q.closeSubpath()}
        return ZStack(alignment:.leading) {
            shape.fill(on ? Color.copper:Color.black);shape.stroke(on ? Color.copper:Color.faint,lineWidth:1)
            if c-a>=62 {Text(number+tr("  Pasy")).font(.system(size:10,weight:.bold)).fixedSize().foregroundColor(on ? Color(white:0.05):.ink).offset(x:a+4)}
        }.frame(width:w,height:belt,alignment:.leading).overlay(alignment:.topLeading){plan(id,b.from,unit,w,belt)}.contentShape(Rectangle())
        .help(tr("Pasy kinowe ")+number).accessibilityElement().accessibilityLabel(tr("Pasy kinowe \(number), od \(clock(b.from)) do \(clock(b.to))")).accessibilityAddTraits(on ? [.isButton,.isSelected]:.isButton).accessibilityAction{s.chooseTitle(id)}
        .gesture(pinGrip(id,b.from,w,unit,bars:true))
    }
    private func passage(_ j:Join,_ unit:Double)->some View {
        let w=max(14,j.length*unit),tone:Color=j.kind == .black ? .black:(j.kind == .white ? .white:.copper)
        return ZStack {
            RoundedRectangle(cornerRadius:3).fill(tone.opacity(0.55))
            Path{p in p.move(to:.zero);p.addLine(to:CGPoint(x:w,y:20));p.move(to:CGPoint(x:0,y:20));p.addLine(to:CGPoint(x:w,y:0))}.stroke(Color.white.opacity(0.7),lineWidth:1)
            RoundedRectangle(cornerRadius:3).stroke(Color.white.opacity(0.5),lineWidth:1)
        }.frame(width:w,height:20).allowsHitTesting(false).accessibilityHidden(true)
    }
    private func marks(_ length:Double,_ unit:Double)->some View {
        let steps=[0.5,1,2,5,10,15,30,60,120,300,600,1800]
        let step=steps.first{$0*unit>=90} ?? 3600
        return ForEach(0..<min(400,Int(length/step)+1),id:\.self){i in
            Text(clock(Double(i)*step)).font(.small.monospacedDigit()).foregroundColor(.faint).offset(x:Double(i)*step*unit+3,y:3)
        }.allowsHitTesting(false)
    }
    private func block(_ i:Int,_ c:Clip,_ unit:Double)->some View {
        let w=max(2,c.length*unit-2),on=(s.layer==nil && s.caption==nil && i==s.index) || s.picked.contains(c.id)
        return ZStack(alignment:.topLeading){
            (on ? Color(red:0.35,green:0.22,blue:0.16):Color(white:0.2))
            Strip(clip:c,width:w,height:tall-18).opacity(0.75)
            Wave(clip:c).frame(width:w,height:18).offset(y:tall-18)
            title(String(i+1),c,on,w)
        }.frame(width:w,height:tall).clipShape(RoundedRectangle(cornerRadius:4))
        .overlay(RoundedRectangle(cornerRadius:4).stroke(on ? Color.copper:Color.clear,lineWidth:2))
        .overlay{if drag?.other==c.id {RoundedRectangle(cornerRadius:4).strokeBorder(Color.head,style:StrokeStyle(lineWidth:2,dash:[6,4]))}}
        .overlay(alignment:.topLeading){plan(c.id,shown.offset(i),unit,w,tall)}.help(planText(c.id))
        .overlay(alignment:.leading){handle(w)}.overlay(alignment:.trailing){handle(w)}
        .contentShape(Rectangle()).gesture(grip(c.id,false,w,unit,Double(shown.offset(i))))
        .accessibilityElement(children:.ignore).accessibilityLabel(tr("Ujęcie \(i+1): \(c.name), \(clock(c.length))")).accessibilityAddTraits(on ? [.isButton,.isSelected]:.isButton).accessibilityAction{s.choose(c.id,layer:false)}
    }
    private func layer(_ l:Layer,_ p:Project,_ unit:Double)->some View {
        let c=part(l,p)?.1 ?? l.clip,w=max(2,c.length*unit-2),on=s.layer==l.id || s.picked.contains(l.id)
        return ZStack(alignment:.topLeading){
            (on ? Color(red:0.35,green:0.22,blue:0.16):(l.kind == .video ? Color(red:0.22,green:0.27,blue:0.32):Color(red:0.12,green:0.16,blue:0.19)))
            if l.kind == .video {Strip(clip:c,width:w,height:low).opacity(0.6)} else {
                Wave(clip:c)
                if s.beatsOn,p.sort(l) == .muzyka,let f=s.beats[l.clip.path] {BeatLines(clip:c,found:f)}
            }
            title((p.numbers[l.id] ?? "")+(l.pane.map{w>=60 ? "  "+$0.mark:""} ?? ""),c,on,w)
        }.frame(width:w,height:low).clipShape(RoundedRectangle(cornerRadius:4))
        .overlay(RoundedRectangle(cornerRadius:4).stroke(on ? Color.copper:Color.clear,lineWidth:2))
        .overlay(alignment:.topLeading){plan(l.id,start(l,p),unit,w,low)}.help(planText(l.id))
        .overlay(alignment:.leading){handle(w)}.overlay(alignment:.trailing){handle(w)}
        .contentShape(Rectangle()).gesture(grip(l.id,true,w,unit,start(l,p)))
        .accessibilityElement(children:.ignore).accessibilityLabel((l.kind == .video ? tr("Przebitka "):tr("Dźwięk "))+(p.numbers[l.id] ?? "")+": \(c.name), \(clock(c.length))").accessibilityAddTraits(on ? [.isButton,.isSelected]:.isButton).accessibilityAction{s.choose(l.id,layer:true)}
    }
    // The number stays readable on short clips, where the name no longer fits. The assistant uses the same numbers.
    private func title(_ number:String,_ c:Clip,_ on:Bool,_ w:Double)->some View {
        HStack(spacing:5) {
            if w>=14 {
                Text(number).font(.system(size:w<24 ? 9:11,weight:.bold).monospacedDigit()).fixedSize().foregroundColor(on ? Color(white:0.05):.ink)
                    .padding(.horizontal,w<24 ? 2:5).padding(.vertical,1).background(RoundedRectangle(cornerRadius:3).fill(on ? Color.copper:Color.black.opacity(0.72)))
                    .help(tr("Numer elementu. Podaj go asystentowi, np. „zmień klip \(number)”."))
            }
            if w>=60 {Text(c.name+speed(c)).lineLimit(1).font(.small.weight(.medium)).shadow(color:.black,radius:2)}
        }.padding(3)
    }
    private func speed(_ c:Clip)->String {
        c.constant ? (c.speed==1 ? "":String(format:"  %.2g×",c.speed)) : String(format:"  %.2g→%.2g×",c.speed,c.speedEnd)
    }
    @ViewBuilder private func handle(_ w:Double)->some View {
        if w>24 {Capsule().fill(Color.white.opacity(0.35)).frame(width:3).padding(.vertical,8).padding(.horizontal,2).allowsHitTesting(false)}
    }
    // A click on the timeline closes a number being typed, so the keys work on the montage again.
    private func leaveField() {if typing.on {typing.leave.send()}}
    private func seek(_ t:Double) {
        leaveField()
        if v.inline {v.timeline()}
        guard s.ready else {return}
        s.pause();s.seek(t);s.index=s.project.index(at:s.position) ?? 0
    }
    private func pinGrip(_ id:UUID,_ from:Double,_ width:Double,_ unit:Double,bars:Bool=false)->some Gesture {
        DragGesture(minimumDistance:0,coordinateSpace:.named("os")).onChanged{d in
            guard s.ready || drag != nil else {return}
            if drag==nil {
                leaveField()
                if v.inline {v.timeline()}
                s.pause()
                let x=d.startLocation.x-from*unit,edge=min(8,width/4)
                drag=Drag(id:id,layer:false,grab:x<edge ? .start:(x>width-edge ? .end:.move),from:from,unit:unit,title:!bars,bars:bars)
                s.chooseTitle(id)
            }
            guard var g=drag,g.id==id,abs(d.translation.width)>3 || g.moved else {return}
            g.moved=true
            g.draft=Timeline.draft(s.project,g,Double(d.translation.width)/g.unit,pointer:d.location.x/g.unit,head:s.position,near:7/g.unit,beats:s.beatsOn ? s.project.marks(s.beats):[])
            drag=g
        }.onEnded{d in
            guard let g=drag,g.id==id else {return}
            drag=nil
            if let p=g.draft {s.update(p,at:s.index,seek:s.position)}
            else if !g.moved {s.seek(d.location.x/g.unit)}
        }
    }
    // Everything is computed from the project as it was when the drag began.
    private func grip(_ id:UUID,_ isLayer:Bool,_ width:Double,_ unit:Double,_ start:Double)->some Gesture {
        DragGesture(minimumDistance:0,coordinateSpace:.named("os")).onChanged{d in
            guard s.ready || drag != nil || (s.project.clips.isEmpty && !s.busy) else {return}
            if drag==nil {
                leaveField()
                if v.inline {v.timeline()}
                s.pause()
                let keys=NSEvent.modifierFlags
                if !keys.isDisjoint(with:[.command,.shift]) {
                    s.pickMore(id,layer:isLayer,range:keys.contains(.shift));drag=Drag(id:id,layer:isLayer,grab:.seek,from:start,unit:unit);return
                }
                let x=d.startLocation.x-start*unit,edge=min(8,width/4)
                drag=Drag(id:id,layer:isLayer,grab:x<edge ? .start:(x>width-edge ? .end:.move),from:start,unit:unit)
                s.choose(id,layer:isLayer)
            }
            guard var g=drag,g.id==id,g.grab != .seek,abs(d.translation.width)>3 || g.moved else {return}
            g.moved=true
            g.draft=Timeline.draft(s.project,g,Double(d.translation.width)/g.unit,pointer:d.location.x/g.unit,head:s.position,near:7/g.unit,beats:s.beatsOn ? s.project.marks(s.beats):[])
            g.other=isLayer || g.grab != .move ? nil:Timeline.partner(s.project,id,d.location.x/g.unit).map{s.project.clips[$0].id}
            drag=g
        }.onEnded{d in
            guard let g=drag,g.id==id else {return}
            drag=nil
            if g.grab == .seek {return}
            if let p=g.draft {s.commit(p,keeping:id)}
            else if !g.moved {s.seek(d.location.x/g.unit)}
        }
    }
    static func snap(_ t:Double,_ p:Project,_ head:Double,_ near:Double,_ beats:[Double]=[])->Double {
        catches(t,p,head,near,beats) ?? (t*Double(p.fps)).rounded()/Double(p.fps)
    }
    private static func catches(_ t:Double,_ p:Project,_ head:Double,_ near:Double,_ beats:[Double])->Double? {
        let points=beats+p.marks.compactMap{p.moment($0.pin)}+[0,head]+p.clips.indices.map{p.offset($0+1)}
        if let q=points.min(by:{abs($0-t)<abs($1-t)}),abs(q-t)<near {return q}
        return nil
    }
    // The clip that changes places with a dragged one.
    static func partner(_ p:Project,_ id:UUID,_ t:Double)->Int? {p.clips.firstIndex{$0.id==id}.flatMap{p.heart(t,except:$0)}}
    static func draft(_ p:Project,_ g:Drag,_ delta:Double,pointer:Double,head:Double,near:Double,beats:[Double]=[])->Project? {
        var n=p
        if g.title {
            guard let t=p.titles.first(where:{$0.id==g.id}),let s=p.shown(t) else {return nil}
            switch g.grab {
            case .start:n.trimTitle(g.id,.start,to:snap(s.from+delta,p,head,near,beats))
            case .end:n.trimTitle(g.id,.end,to:snap(s.to+delta,p,head,near,beats))
            default:n.moveTitle(g.id,to:snap(s.from+delta,p,head,near,beats))
            }
            return n
        }
        if g.bars {
            guard let b=p.bars.first(where:{$0.id==g.id}),let v=p.veil(b) else {return nil}
            // The moment of full closing is as important as the edge, so it holds to cuts and beats too.
            func hold(_ t:Double,_ inner:Double)->Double {catches(t,p,head,near,beats) ?? catches(t+inner,p,head,near,beats).map{$0-inner} ?? snap(t,p,head,near,beats)}
            switch g.grab {
            case .start:n.trimBars(g.id,.start,to:hold(v.from+delta,v.slideIn))
            case .end:n.trimBars(g.id,.end,to:hold(v.to+delta,-v.slideOut))
            default:n.moveBars(g.id,to:hold(v.from+delta,v.slideIn))
            }
            return n
        }
        do {
            if g.layer {
                guard let l=p.layers.first(where:{$0.id==g.id}),let (a,c)=p.visible(l) ?? (p.clips.isEmpty ? (l.at,l.clip):nil) else {return nil}
                switch g.grab {
                case .start:try n.trimLayer(g.id,.start,by:snap(a+delta,p,head,near,beats)-a)
                case .end:
                    // Music may reach beyond the film. Its far end moves only when the edge is dragged into the film.
                    let e=a+c.length,far=p.origin(l)+l.clip.length,to=snap(e+delta,p,head,near,beats)
                    if far>p.length+0.001,to>=p.length-0.001,p.length>0 {return nil}
                    try n.trimLayer(g.id,.end,by:to-(far>e+0.001 ? far:e))
                default:try n.moveLayer(g.id,to:snap(a+delta,p,head,near,beats))
                }
            } else {
                guard let i=p.clips.firstIndex(where:{$0.id==g.id}) else {return nil}
                let a=p.offset(i),e=a+p.clips[i].length
                switch g.grab {
                case .start:try n.trim(i,.start,by:snap(a+delta,p,head,near,beats)-a)
                case .end:try n.trim(i,.end,by:snap(e+delta,p,head,near,beats)-e)
                default:if let k=partner(p,g.id,pointer) {n.swap(i,k)} else {n.move(i,to:p.landing(i,pointer))}
                }
            }
            return n
        } catch {return nil}
    }
}
// Tapped beats and the metronome over the clips.
struct RhythmLines:View {
    let all:[Project.Mark]
    let unit:Double
    var body:some View {
        Canvas {ctx,size in
            var thin=Path(),thick=Path(),last = -10.0
            for m in all {
                let x=m.t*unit
                guard m.strong || x-last>=4 else {continue}
                last=x
                if m.strong {thick.move(to:CGPoint(x:x,y:0));thick.addLine(to:CGPoint(x:x,y:size.height))}
                else {thin.move(to:CGPoint(x:x,y:size.height*0.6));thin.addLine(to:CGPoint(x:x,y:size.height))}
            }
            ctx.stroke(thin,with:.color(Color.head.opacity(0.45)),lineWidth:1)
            ctx.stroke(thick,with:.color(Color.head.opacity(0.8)),lineWidth:1.5)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
