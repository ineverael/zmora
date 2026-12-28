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
            ctx.stroke(p,with:.color(Color.sound.opacity(clip.muted ? 0.2:0.9)),lineWidth:1)
        }.allowsHitTesting(false)
        .task(id:clip.path){peaks=(try? await Waves.shared.peaks(clip.path)) ?? []}
    }
}
struct Timeline:View {
    // slip: the content under a clip that stays. roll: the cut between two clips.
    enum Grab:Equatable {case seek,move,start,end,slip,roll}
    // Where a carried piece would land. between: a new row opens there.
    enum Landing:Equatable {case main,row(Int,between:Bool)}
    // draft is shown at once. result waits until the piece is put down, because the piece itself is in the hand.
    struct Drag {var id:UUID;var layer:Bool;var grab:Grab;var from:Double;var unit:Double;var moved=false;var draft:Project?;var title=false;var bars=false;var other:UUID?;var result:Project?;var land:Landing?;var right=false;var slice:Double?}
    // Heights of the rows, from which the place under the mouse follows.
    struct Floor {
        var over=0,under=0,mainY=0.0,tall=62.0,step=33.0
        func y(_ kind:Layer.Kind,_ r:Int)->Double {kind == .video ? mainY-Double(r+1)*step:mainY+tall+4+Double(r)*step}
        // The line where a new row would open.
        func gap(_ kind:Layer.Kind,_ r:Int)->Double {kind == .video ? mainY-3-Double(r)*step:mainY+tall+2+Double(r)*step}
        func landing(_ y:Double,_ kind:Layer.Kind)->Landing {
            if kind == .video,y>=mainY {return .main}
            let rows=kind == .video ? over:under,u=max(0,kind == .video ? (mainY-y)/step:(y-mainY-tall-4)/step),edge=u.rounded()
            if abs(u-edge)*step<6,Int(edge)<rows {return .row(Int(edge),between:true)}
            return .row(min(rows,Int(u)),between:false)
        }
    }
    typealias Tool=Tools.Tool
    @ObservedObject var v:SourceViewer
    @ObservedObject var s:Studio
    @ObservedObject var a:AssistantLink
    var height=190.0
    @State private var zoom=1.0
    @State private var drag:Drag?
    // How wide the tracks are now. The smallest zoom follows from it.
    @State private var room=1200.0
    @ObservedObject private var tools=Tools.shared
    private var tool:Tool {tools.tool}
    // Where the tracks begin in the window, and how far they are scrolled.
    @State private var origin=CGPoint.zero
    @State private var port=CGPoint.zero
    private let hand=Hand.shared
    private let rail=52.0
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
                let unit=drag?.unit ?? (g.size.width-rail-tail)*max(least,zoom)/now
                let over=lanes(p,.video),under=lanes(p,.audio)
                let belts=p.bars.compactMap{b in p.veil(b).map{(id:b.id,v:$0)}},top=ruler+(belts.isEmpty ? 0:belt+3)
                let words=rows(p),head=top+Double(words.count)*(line+3)
                let news=ghosts(plans,.over),tunes=ghosts(plans,.sound)
                let mainY=head+Double(over.count)*(low+3)+Double(news.count)*(line+3),deep=mainY+tall+4+Double(under.count)*(low+3)
                let floor=Floor(over:over.count,under:under.count,mainY:mainY,tall:tall,step:low+3)
                ScrollView([.horizontal,.vertical]) {
                    HStack(spacing:0) {
                    switches(p,floor).frame(width:rail).frame(maxHeight:.infinity,alignment:.topLeading).background(Color.ground).overlay(alignment:.trailing){Rule(vertical:true)}.offset(x:max(0,port.x-origin.x+rail)).zIndex(2)
                    ZStack(alignment:.topLeading){
                        Color.panel
                        if let r=p.part {Rectangle().fill(Color.copper).frame(width:max(2,(r.upperBound-r.lowerBound)*unit),height:3).offset(x:r.lowerBound*unit).allowsHitTesting(false).help(tr("Ten fragment trafi do eksportu"))}
                        marks(length,unit)
                        ForEach(Array(words.enumerated()),id:\.offset){n,list in
                            ForEach(list,id:\.title.id){t in caption(t,p,unit).offset(x:t.from*unit,y:top+Double(n)*(line+3))}
                        }
                        ForEach(belts,id:\.id){b in strip(b.id,b.v,p,unit).offset(x:b.v.from*unit,y:ruler)}
                        ForEach(Array(over.enumerated()),id:\.offset){n,list in
                            ForEach(list){l in layer(l,p,unit,floor).offset(x:start(l,p)*unit,y:floor.y(.video,n))}
                        }
                        ForEach(Array(p.clips.enumerated()),id:\.element.id){i,c in
                            block(i,c,unit,floor).offset(x:p.offset(i)*unit,y:mainY)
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
                                layer(l,p,unit,floor).offset(x:start(l,p)*unit,y:mainY+tall+4+Double(n)*(low+3))
                                if rest(l,p)>0.05 {more(rest(l,p)).offset(x:p.length*unit,y:mainY+tall+4+Double(n)*(low+3))}
                            }
                        }
                        ForEach(Array(news.enumerated()),id:\.offset){n,list in ForEach(list){m in ghost(m,unit,line).offset(x:m.from*unit,y:head+Double(n)*(line+3))}}
                        ForEach(Array(tunes.enumerated()),id:\.offset){n,list in ForEach(list){m in ghost(m,unit,line).offset(x:m.from*unit,y:deep+Double(n)*(line+3))}}
                        ForEach(plans.filter{$0.row == .clips}){m in ghost(m,unit,tall).offset(x:m.from*unit,y:mainY)}
                        if s.beatsOn {RhythmLines(all:p.rhythm,unit:unit).frame(width:max(1,p.length*unit),height:max(1,mainY+tall-ruler)).offset(y:ruler)}
                        landing(p,unit,floor)
                        BladeLine(unit:unit,top:ruler)
                        Rectangle().fill(Color.head).frame(width:1.5).shadow(color:.copper,radius:3).offset(x:s.position*unit).allowsHitTesting(false)
                    }
                    .frame(width:max(g.size.width-rail,max(length,now)*unit+tail),height:max(g.size.height,deep+2+Double(tunes.count)*(line+3)),alignment:.topLeading)
                    .background(GeometryReader{q in Color.clear.onAppear{origin=q.frame(in:.global).origin}.onChange(of:q.frame(in:.global).origin){origin=$0}})
                    .contentShape(Rectangle()).coordinateSpace(name:"os")
                    .gesture(DragGesture(minimumDistance:0,coordinateSpace:.named("os")).onChanged{d in seek(d.location.x/unit)})
                    .onContinuousHover(coordinateSpace:.named("os")){phase in
                        if case .active(let q)=phase,tool == .blade,s.ready,drag==nil,!v.inline,q.x/unit<p.length {tools.aim(edge(q.x/unit,unit))} else {tools.leave()}
                        guard skimmer,!v.inline,drag==nil else {return}
                        switch phase {
                        case .active(let q):s.skim(tools.edge.at ?? q.x/unit)
                        case .ended:s.skim(nil)
                        }
                    }
                    .dropDestination(for:String.self){paths,q in s.drop(paths,at:q.x/unit,overlay:q.y<mainY && !s.project.clips.isEmpty)}
                    }
                }
                .background(GeometryReader{q in Color.clear.onAppear{port=q.frame(in:.global).origin}.onChange(of:q.frame(in:.global).origin){port=$0}})
                .onAppear{room=g.size.width-rail}.onChange(of:g.size.width){room=$0-rail}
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
            Button{zoom=1} label:{Image(systemName:"arrow.left.and.right.text.vertical").foregroundColor(.faint).frame(width:20,height:20).contentShape(Rectangle())}.buttonStyle(.plain)
                .help(tr("Pokaż cały film na szerokość osi")).accessibilityLabel(tr("Pokaż cały film na szerokość osi"))
            Fader(value:Binding(get:{Zoom.place(zoom,least)},set:{zoom=Zoom.at($0,least)}),range:0...1).frame(width:110).accessibilityLabel(tr("Powiększenie osi"))
            HStack(spacing:2) {
                ForEach(Tool.allCases,id:\.self){t in
                    Button{tools.take(t)} label:{
                        if t == .blade {Blade().fill(style:FillStyle(eoFill:true)).frame(width:9,height:13).frame(width:14)}
                        else {Image(systemName:t == .plain ? "cursorarrow":(t == .slip ? "arrow.left.and.right.square":"arrow.left.and.line.vertical.and.arrow.right")).frame(width:14)}
                    }
                        .buttonStyle(KeyStyle(tone:t==tool ? .steel:.plain)).controlSize(.small).accessibilityAddTraits(t==tool ? .isSelected:[])
                        .help(Timeline.about(t)).accessibilityLabel(Timeline.about(t))
                }
            }.fixedSize()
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
    private static func about(_ t:Tool)->String {
        switch t {
        case .plain:return tr("Zwykłe narzędzie: przenosi ujęcia, a za brzeg je przycina. Klawisz A.")
        case .blade:return tr("Żyletka: kliknij ujęcie, przebitkę albo dźwięk tam, gdzie chcesz je przeciąć. Klawisz B.")
        case .slip:return tr("Zawartość: ujęcie zostaje w miejscu, przesuwa się nagranie w środku. To samo z klawiszem ⌥.")
        case .roll:return tr("Cięcie: przeciągnij brzeg między ujęciami. Jedno się wydłuży, drugie skróci. To samo z klawiszem ⌥.")
        }
    }
    // Switches of every track. They stay in place while the timeline is scrolled sideways.
    private func switches(_ p:Project,_ f:Floor)->some View {
        ZStack(alignment:.topLeading) {
            Color.clear
            ForEach([Layer.Kind.video,.audio],id:\.self){kind in
                let all=p.rows(kind)
                ForEach(0..<((all.values.max() ?? -1)+1),id:\.self){n in
                    let mine=p.layers.filter{all[$0.id]==n},shut=mine.contains{$0.locked},off=mine.contains{$0.off}
                    HStack(spacing:0) {
                        lamp(shut ? "lock.fill":"lock.open",shut,shut ? tr("Odblokuj ścieżkę"):tr("Zablokuj ścieżkę, żeby nic się na niej nie zmieniło")){s.toggle(.locked,kind,n)}
                        if kind == .video {lamp(off ? "eye.slash":"eye",off,off ? tr("Pokaż ścieżkę"):tr("Ukryj ścieżkę w podglądzie i w gotowym filmie")){s.toggle(.off,kind,n)}}
                        else {lamp(off ? "speaker.slash":"speaker.wave.2",off,off ? tr("Włącz ścieżkę dźwięku"):tr("Wyłącz ścieżkę dźwięku w podglądzie i w gotowym filmie")){s.toggle(.off,kind,n)}}
                    }.frame(width:rail,height:low).offset(y:f.y(kind,n))
                }
            }
            if !p.clips.isEmpty {
                VStack(spacing:4) {
                    HStack(spacing:0) {
                        lamp(p.main.locked ? "lock.fill":"lock.open",p.main.locked,p.main.locked ? tr("Odblokuj główną ścieżkę"):tr("Zablokuj główną ścieżkę, żeby nic się na niej nie zmieniło")){s.toggleMain(\.locked)}
                        lamp(p.main.hidden ? "eye.slash":"eye",p.main.hidden,p.main.hidden ? tr("Pokaż obraz głównej ścieżki"):tr("Ukryj obraz głównej ścieżki w podglądzie i w gotowym filmie")){s.toggleMain(\.hidden)}
                    }
                    lamp(p.main.silent ? "speaker.slash":"speaker.wave.2",p.main.silent,p.main.silent ? tr("Włącz dźwięk głównej ścieżki"):tr("Wycisz dźwięk głównej ścieżki")){s.toggleMain(\.silent)}
                }.frame(width:rail,height:f.tall).offset(y:f.mainY)
            }
        }
    }
    private func lamp(_ icon:String,_ on:Bool,_ name:String,_ act:@escaping ()->Void)->some View {
        Button(action:act) {Image(systemName:icon).font(.system(size:11,weight:on ? .bold:.regular)).foregroundColor(on ? .copper:.faint).frame(width:24,height:26).contentShape(Rectangle())}
            .buttonStyle(.plain).disabled(s.busy).help(name).accessibilityLabel(name)
    }
    // Where the piece in the hand would land.
    @ViewBuilder private func landing(_ p:Project,_ unit:Double,_ f:Floor)->some View {
        if let g=drag,g.grab == .move,let n=g.result {
            if let l=n.layers.first(where:{$0.id==g.id || $0.clip.id==g.id}) {
                let r=n.rows(l.kind)[l.id] ?? 0,count=l.kind == .video ? f.over:f.under,w=max(6,l.clip.length*unit),x=n.origin(l)*unit
                if r<count,(n.rows(l.kind).values.max() ?? 0)<count {
                    RoundedRectangle(cornerRadius:4).fill(Color.copper.opacity(0.22)).overlay(RoundedRectangle(cornerRadius:4).strokeBorder(Color.copper,style:StrokeStyle(lineWidth:2,dash:[6,4]))).frame(width:w,height:low).offset(x:x,y:f.y(l.kind,r)).allowsHitTesting(false)
                } else {Capsule().fill(Color.copper).frame(width:w,height:5).shadow(color:.copper,radius:4).offset(x:x,y:f.gap(l.kind,min(r,count))-2).allowsHitTesting(false)}
            } else if g.other==nil,let k=n.clips.firstIndex(where:{$0.id==g.id || !p.clips.map{$0.id}.contains($0.id)}) {
                let was=p.clips.firstIndex{$0.id==g.id},x=p.offset(was.map{k>$0 ? k+1:k} ?? k)*unit
                if was != k {Capsule().fill(Color.copper).frame(width:5,height:f.tall+8).shadow(color:.copper,radius:4).offset(x:x-3,y:f.mainY-4).allowsHitTesting(false)}
            }
        }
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
            .background(RoundedRectangle(cornerRadius:4).fill(Color(red:0.08,green:0.17,blue:0.25).opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius:4).strokeBorder(style:StrokeStyle(lineWidth:1,dash:[3,3])).foregroundColor(.line))
            .help(tr("Utwór trwa dalej. Gdy wydłużysz montaż, zabrzmi więcej.")).accessibilityLabel(tr("Utwór trwa jeszcze ")+clock(t))
    }
    private func lanes(_ p:Project,_ kind:Layer.Kind)->[[Layer]] {
        let all=p.rows(kind);var rows=[[Layer]](repeating:[],count:(all.values.max() ?? -1)+1)
        for l in p.layers where l.kind==kind && part(l,p) != nil {rows[all[l.id]!].append(l)}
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
            if w>=26 {Text(number).font(.system(size:10,weight:.bold)).fixedSize().foregroundColor(on ? Color(white:0.05):.gold)}
            if w>=60 {Text(t.title.line).lineLimit(1).font(.small)}
        }.padding(.horizontal,5).frame(width:w,height:line,alignment:.leading).foregroundColor(on ? Color(white:0.05):.ink)
        .background(RoundedRectangle(cornerRadius:4).fill(on ? Color.copper:Color(red:0.34,green:0.27,blue:0.12))).clipped().overlay(alignment:.topLeading){plan(t.title.id,t.from,unit,w,line)}.contentShape(Rectangle()).rims(w,tool != .blade && drag==nil)
        .help(t.title.line).accessibilityElement().accessibilityLabel(tr("Napis ")+number+": "+t.title.line).accessibilityAddTraits(on ? [.isButton,.isSelected]:.isButton).accessibilityAction{s.chooseTitle(t.title.id)}
        .gesture(pinGrip(t.title.id,t.from,w,unit))
    }
    // Cinema bars, with slopes where they move in and out.
    private func strip(_ id:UUID,_ b:ShownBars,_ p:Project,_ unit:Double)->some View {
        let w=max(3,(b.to-b.from)*unit-2),on=s.caption==id || s.picked.contains(id),number=p.barNumbers[id] ?? "",a=min(w,b.slideIn*unit),c=max(a,w-b.slideOut*unit)
        let shape=Path{q in q.move(to:CGPoint(x:0,y:belt));q.addLine(to:CGPoint(x:a,y:0));q.addLine(to:CGPoint(x:c,y:0));q.addLine(to:CGPoint(x:w,y:belt));q.closeSubpath()}
        return ZStack(alignment:.leading) {
            shape.fill(on ? Color.copper:Color.black);shape.stroke(on ? Color.copper:Color.faint,lineWidth:1)
            // Something to hold at both ends.
            if w>=20 {ForEach([2,w-5],id:\.self){x in Capsule().fill(on ? Color.white:Color.ink.opacity(0.75)).frame(width:3,height:belt-4).offset(x:x)}.accessibilityHidden(true)}
            if min(c,w-8)-max(a,8)>=62 {Text(number+tr("  Pasy")+(c-a>=112 ? "  "+String(format:"%.1f s",b.to-b.from).replacingOccurrences(of:".",with:comma):"")).font(.system(size:10,weight:.bold).monospacedDigit()).fixedSize().foregroundColor(on ? Color(white:0.05):.ink).offset(x:max(a,8)+4)}
        }.frame(width:w,height:belt,alignment:.leading).overlay(alignment:.topLeading){plan(id,b.from,unit,w,belt)}.contentShape(Rectangle()).rims(w,tool != .blade && drag==nil)
        .help(tr("Pasy kinowe ")+number+". "+tr("Przeciągnij brzeg, żeby je wydłużyć albo skrócić.")).accessibilityElement().accessibilityLabel(tr("Pasy kinowe \(number), od \(clock(b.from)) do \(clock(b.to))")).accessibilityAddTraits(on ? [.isButton,.isSelected]:.isButton).accessibilityAction{s.chooseTitle(id)}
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
    private func block(_ i:Int,_ c:Clip,_ unit:Double,_ floor:Floor)->some View {
        let w=max(2,c.length*unit-2),on=(s.layer==nil && s.caption==nil && i==s.index) || s.picked.contains(c.id)
        return ZStack(alignment:.topLeading){
            (on ? Color(red:0.35,green:0.22,blue:0.16):Color(white:0.2))
            Strip(clip:c,width:w,height:tall-18).opacity(0.75)
            Wave(clip:c).frame(width:w,height:18).offset(y:tall-18)
            title(String(i+1),c,on,w)
        }.frame(width:w,height:tall).clipShape(RoundedRectangle(cornerRadius:4))
        .overlay(RoundedRectangle(cornerRadius:4).stroke(on ? Color.copper:Color.clear,lineWidth:2))
        .overlay(alignment:.top){CalmLine(c:s.calm,id:c.id,width:w)}
        .overlay{if drag?.other==c.id {RoundedRectangle(cornerRadius:4).strokeBorder(Color.head,style:StrokeStyle(lineWidth:2,dash:[6,4]))}}
        .overlay(alignment:.topLeading){plan(c.id,shown.offset(i),unit,w,tall)}.help(planText(c.id))
        .overlay(alignment:.leading){handle(shown.main.locked ? 0:w)}.overlay(alignment:.trailing){handle(shown.main.locked ? 0:w)}
        .overlay{if shown.main.locked {shut}}
        .opacity(carried(c.id) ? 0.3:(shown.main.hidden ? 0.4:1))
        .contentShape(Rectangle()).gesture(grip(c.id,false,w,unit,Double(shown.offset(i)),floor))
        .contextMenu {
            Button(tr("Na ścieżkę wyżej")){s.choose(c.id,layer:false);s.raise()}.disabled(s.project.clips.count<2)
            Button(tr("Usuń z osi")){s.choose(c.id,layer:false);s.remove()}
        }
        .accessibilityElement(children:.ignore).accessibilityLabel(tr("Ujęcie \(i+1): \(c.name), \(clock(c.length))")).accessibilityAddTraits(on ? [.isButton,.isSelected]:.isButton).accessibilityAction{s.choose(c.id,layer:false)}
    }
    private func carried(_ id:UUID)->Bool {drag.map{$0.id==id && $0.grab == .move && $0.moved && !$0.title && !$0.bars} ?? false}
    // Stripes over what is locked.
    private var shut:some View {
        Canvas {ctx,size in
            var p=Path();for k in stride(from:-size.height,to:size.width,by:12) {p.move(to:CGPoint(x:k,y:size.height));p.addLine(to:CGPoint(x:k+size.height,y:0))}
            ctx.stroke(p,with:.color(.black.opacity(0.45)),lineWidth:3)
        }.clipShape(RoundedRectangle(cornerRadius:4)).allowsHitTesting(false).accessibilityHidden(true)
    }
    private func layer(_ l:Layer,_ p:Project,_ unit:Double,_ floor:Floor)->some View {
        let c=part(l,p)?.1 ?? l.clip,w=max(2,c.length*unit-2),on=s.layer==l.id || s.picked.contains(l.id)
        return ZStack(alignment:.topLeading){
            (on ? Color(red:0.35,green:0.22,blue:0.16):(l.kind == .video ? Color(red:0.22,green:0.27,blue:0.32):Color(red:0.08,green:0.17,blue:0.25)))
            if l.kind == .video {Strip(clip:c,width:w,height:low).opacity(0.6)} else {
                Wave(clip:c)
                if s.beatsOn,p.sort(l) == .muzyka,let f=s.beats[l.clip.path] {BeatLines(clip:c,found:f)}
            }
            title((p.numbers[l.id] ?? "")+(l.pane.map{w>=60 ? "  "+$0.mark:""} ?? ""),c,on,w)
        }.frame(width:w,height:low).clipShape(RoundedRectangle(cornerRadius:4))
        .overlay(RoundedRectangle(cornerRadius:4).stroke(on ? Color.copper:Color.clear,lineWidth:2))
        .overlay(alignment:.top){CalmLine(c:s.calm,id:l.clip.id,width:w)}
        .overlay(alignment:.topLeading){plan(l.id,start(l,p),unit,w,low)}.help(planText(l.id))
        .overlay(alignment:.leading){handle(l.locked ? 0:w)}.overlay(alignment:.trailing){handle(l.locked ? 0:w)}
        .overlay{if l.locked {shut}}
        .opacity(carried(l.id) ? 0.3:(l.off ? 0.4:1))
        .contentShape(Rectangle()).gesture(grip(l.id,true,w,unit,start(l,p),floor))
        .contextMenu {
            Button(tr("Ścieżka wyżej")){s.choose(l.id,layer:true);s.shift(true)}
            Button(tr("Ścieżka niżej")){s.choose(l.id,layer:true);s.shift(false)}
            if l.kind == .video {Button(tr("Na główną ścieżkę")){s.choose(l.id,layer:true);s.lower()}}
            Button(tr("Usuń z osi")){s.choose(l.id,layer:true);s.remove()}
        }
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
        c.curved ? String(format:"  ∿ %.2g–%.2g×",c.slowest,c.fastest):c.constant ? (c.speed==1 ? "":String(format:"  %.2g×",c.speed)) : String(format:"  %.2g→%.2g×",c.speed,c.speedEnd)
    }
    @ViewBuilder private func handle(_ w:Double)->some View {
        if w>24 {Capsule().fill(Color.white.opacity(0.35)).frame(width:3).padding(.vertical,8).padding(.horizontal,2).allowsHitTesting(false)}
    }
    // One clip can shrink to about a square.
    private var least:Double {Zoom.least(shown.clips.count,tall,room)}
    // Where the blade cuts: on a whole frame, and exactly on the playhead, a marker or a beat when it is near.
    private func edge(_ t:Double,_ unit:Double)->Double {Timeline.snap(t,s.project,s.position,5/unit,s.beatsOn ? s.project.marks(s.beats):[])}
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
                // The blade cuts films and sound. A title is only chosen by it.
                if tool == .blade {drag=Drag(id:id,layer:false,grab:.seek,from:from,unit:unit);s.chooseTitle(id);return}
                let x=d.startLocation.x-from*unit,edge=Rims.reach(width)
                drag=Drag(id:id,layer:false,grab:x<edge ? .start:(x>width-edge ? .end:.move),from:from,unit:unit,title:!bars,bars:bars)
                s.chooseTitle(id)
            }
            guard var g=drag,g.id==id,g.grab != .seek,abs(d.translation.width)>3 || g.moved else {return}
            g.moved=true
            g.draft=Timeline.draft(s.project,g,Double(d.translation.width)/g.unit,pointer:d.location.x/g.unit,head:s.position,near:7/g.unit,beats:s.beatsOn ? s.project.marks(s.beats):[])
            drag=g
        }.onEnded{d in
            guard let g=drag,g.id==id else {return}
            drag=nil
            if g.grab == .seek {return}
            if let p=g.draft {s.update(p,at:s.index,seek:s.position)}
            else if !g.moved {s.seek(d.location.x/g.unit)}
        }
    }
    // Everything is computed from the project as it was when the drag began.
    private func grip(_ id:UUID,_ isLayer:Bool,_ width:Double,_ unit:Double,_ start:Double,_ floor:Floor)->some Gesture {
        DragGesture(minimumDistance:0,coordinateSpace:.named("os")).onChanged{d in
            guard s.ready || drag != nil || (s.project.clips.isEmpty && !s.busy) else {return}
            if drag==nil {
                leaveField()
                if v.inline {v.timeline()}
                s.pause()
                let keys=NSEvent.modifierFlags
                if tool == .blade {
                    drag=Drag(id:id,layer:isLayer,grab:.seek,from:start,unit:unit,slice:edge(d.startLocation.x/unit,unit));return
                }
                if !keys.isDisjoint(with:[.command,.shift]) {
                    s.pickMore(id,layer:isLayer,range:keys.contains(.shift));drag=Drag(id:id,layer:isLayer,grab:.seek,from:start,unit:unit);return
                }
                let x=d.startLocation.x-start*unit,edge=min(8,width/4),i=isLayer ? nil:s.project.clips.firstIndex{$0.id==id}
                var grab=x<edge ? Grab.start:(x>width-edge ? .end:.move)
                let deep=tool == .slip || keys.contains(.option),cut=tool == .roll || keys.contains(.option)
                if grab == .move {if deep {grab = .slip}} else if cut,let i,grab == .start ? i>0:i+1<s.project.clips.count {grab = .roll}
                // Nothing on a locked track moves. A click still chooses it.
                if s.project.locked(id) {grab = .seek;s.note=Project.shut}
                drag=Drag(id:id,layer:isLayer,grab:grab,from:start,unit:unit,right:x>width/2)
                s.choose(id,layer:isLayer);if grab == .seek {s.seek(d.location.x/unit)}
            }
            guard var g=drag,g.id==id,g.grab != .seek,abs(d.translation.width)>3 || (g.grab == .move && abs(d.translation.height)>5) || g.moved else {return}
            if g.grab == .move {carry(&g,d,start,width,floor);drag=g;return}
            g.moved=true
            g.draft=Timeline.draft(s.project,g,Double(d.translation.width)/g.unit,pointer:d.location.x/g.unit,head:s.position,near:7/g.unit,beats:s.beatsOn ? s.project.marks(s.beats):[])
            drag=g
        }.onEnded{d in
            guard let g=drag,g.id==id else {return}
            let pane=hand.over;drag=nil;hand.leave()
            // Only now: a cut redraws the clips, and a redraw in the middle of a click would swallow its end.
            if let t=g.slice {s.slice(id,layer:isLayer,at:t);return}
            if g.grab == .seek {return}
            if let pane,g.moved {s.offer(id,to:pane)}
            else if let p=g.result ?? g.draft {s.put(p,id)}
            else if !g.moved {s.seek(d.location.x/g.unit)}
        }
    }
    // The piece goes into the hand: it follows the mouse, its old place fades and the new one is marked.
    private func carry(_ g:inout Drag,_ d:DragGesture.Value,_ start:Double,_ width:Double,_ floor:Floor) {
        let kind:Layer.Kind=g.layer ? (s.project.layers.first{$0.id==g.id}?.kind ?? .video):.video
        if !g.moved,let c=s.project.layers.first(where:{$0.id==g.id})?.clip ?? s.project.clips.first(where:{$0.id==g.id}) {
            let w=min(260,max(44,width)),h=g.layer ? 40.0:min(76,tall),number=s.project.numbers[g.layer ? g.id:c.id] ?? String((s.project.clips.firstIndex{$0.id==c.id} ?? 0)+1)
            hand.take(Hand.Held(clip:c,sound:kind == .audio,label:number,width:w,height:h,grip:min(w-10,max(10,(d.startLocation.x-start*g.unit)/max(1,width)*w))))
        }
        g.moved=true
        hand.move(CGPoint(x:origin.x+d.location.x,y:origin.y+d.location.y))
        g.land=abs(d.translation.height)>8 ? floor.landing(d.location.y,kind):nil
        // Carried below the main track, a clip gets a new track too. It opens above, because a lower film would be covered.
        if g.land == .main,!g.layer {g.land=d.location.y>floor.mainY+floor.tall+14 ? .row(floor.over,between:false):nil}
        let t=d.location.x/g.unit
        g.other=g.layer || g.land != nil || hand.over != nil ? nil:Timeline.partner(s.project,g.id,t).map{s.project.clips[$0].id}
        g.result=hand.over != nil ? nil:Timeline.draft(s.project,g,Double(d.translation.width)/g.unit,pointer:t,head:s.position,near:7/g.unit,beats:s.beatsOn ? s.project.marks(s.beats):[])
        hand.say=say(g,kind)
    }
    private func say(_ g:Drag,_ kind:Layer.Kind)->String {
        if let i=hand.over {return tr("Pole \(i+1) podziału")}
        guard let n=g.result else {return !g.layer && g.land != nil && s.project.clips.count<2 ? tr("Na głównej ścieżce musi zostać ujęcie"):""}
        if let x=g.other,let i=s.project.clips.firstIndex(where:{$0.id==x}) {return tr("Zamiana z ujęciem \(i+1)")}
        guard let l=n.layers.first(where:{$0.id==g.id || $0.clip.id==g.id}) else {return g.layer ? tr("Na główną ścieżkę"):""}
        let r=(n.rows(l.kind)[l.id] ?? 0)+1,fresh=(n.rows(l.kind).values.max() ?? 0)>(s.project.rows(l.kind).values.max() ?? -1)
        return (fresh ? tr("Nowa ścieżka"):(kind == .video ? tr("Ścieżka obrazu \(r)"):tr("Ścieżka dźwięku \(r)")))+"  •  "+String(clock(n.origin(l)).prefix(8))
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
                case .slip:try n.slide(g.id,by:-delta*c.span/c.length)
                default:
                    if g.land == .main {try n.lower(g.id,at:p.landing(-1,pointer))}
                    else {try n.moveLayer(g.id,to:snap(a+delta,p,head,near,beats));if case .row(let r,let between)=g.land {try n.place(g.id,row:r,between:between)}}
                }
            } else {
                guard let i=p.clips.firstIndex(where:{$0.id==g.id}) else {return nil}
                let a=p.offset(i),e=a+p.clips[i].length
                switch g.grab {
                case .start:try n.trim(i,.start,by:snap(a+delta,p,head,near,beats)-a)
                case .end:try n.trim(i,.end,by:snap(e+delta,p,head,near,beats)-e)
                case .slip:try n.slide(g.id,by:-delta*p.clips[i].span/p.clips[i].length)
                case .roll:let k=g.right ? i+1:i,x=p.offset(k);try n.roll(k,by:snap(x+delta,p,head,near,beats)-x)
                default:
                    if case .row(let r,let between)=g.land {
                        let id=try n.lift(i,to:snap(a+delta,p,head,near,beats),row:r);if between {try n.place(id,row:r,between:true)}
                    } else if let k=partner(p,g.id,pointer) {n.swap(i,k)} else {n.move(i,to:p.landing(i,pointer))}
                }
            }
            return n
        } catch {return nil}
    }
}
// Shows with the pointer that the ends of a title or of cinema bars can be pulled.
enum Rims {static func reach(_ w:Double)->Double {min(12,w/4)}}
extension View {
    func rims(_ w:Double,_ on:Bool)->some View {
        onContinuousHover{h in
            guard on else {return}
            if case .active(let p)=h,p.x<Rims.reach(w) || p.x>w-Rims.reach(w) {NSCursor.resizeLeftRight.set()} else {NSCursor.arrow.set()}
        }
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
