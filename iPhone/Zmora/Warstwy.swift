import SwiftUI
import PhotosUI

// MARK: transitions
struct JoinPanel:View {
    @ObservedObject var m:Montage
    let clip:Clip
    var body:some View {
        if let i = m.pick,i>0 {
            Chips<Join.Kind?>(all:[.init(id:nil,name:"Cięcie",icon:nil,on:clip.join==nil)]+Join.Kind.allCases.map{.init(id:$0,name:$0.title,icon:nil,on:clip.join?.kind==$0)},now:.some(clip.join?.kind)) {k in
                m.join(k.map{Join(kind:$0,length:clip.join?.length ?? 0.5)})
            }
            if let j = clip.join {
                Dial(name:"Długość",value:j.length,range:0.2...3,usual:0.5,text:seconds) {v in var n = j;n.length = v;m.join(n)}
                if let real = m.project.joint(i),real.length<j.length-0.01 {Text(tr("Skrócone do ")+seconds(real.length)+tr(", bo jedno z ujęć jest krótsze.")).font(.footnote).foregroundStyle(Shade.copper)}
                HStack(spacing:8) {
                    Button(tr("Pokaż")) {m.join(j)}.buttonStyle(Key(height:32))
                    Button(tr("Tak samo wszędzie")) {m.join(j,everywhere:true)}.buttonStyle(Key(height:32)).disabled(m.project.clips.count<3)
                }
            }
        } else {
            Text(tr("Pierwsze ujęcie nie ma przejścia, bo nic przed nim nie ma.")).font(.subheadline).foregroundStyle(Shade.faint)
            if m.project.clips.count>1 {Button(tr("Przejdź do ujęcia 2")) {m.choose(m.project.clips[1].id);m.open(.join)}.buttonStyle(Key(height:32))}
        }
    }
}
// MARK: steadying
struct SteadyPanel:View {
    @ObservedObject var m:Montage
    let clip:Clip
    private let levels = [(0.0,"Brak"),(0.3,"Lekko"),(0.6,"Średnio"),(1.0,"Mocno")]
    var body:some View {
        Choice(all:levels,now:levels.min{abs($0.0-clip.steady)<abs($1.0-clip.steady)}?.0) {v in m.edit {$0.steady = v}}
        if clip.steady>0,m.working==nil,let k = PrepShelf.shared.steady(clip) {Text(tr("Obraz jest przybliżony o ")+percent(k.zoom-1)+".").font(.footnote).foregroundStyle(Shade.faint)}
        Button(tr("Na cały film")) {let v = clip.steady;m.edit(all:true) {$0.steady = v}}.buttonStyle(Key(height:32)).disabled(m.project.clips.allSatisfy{$0.steady==clip.steady})
    }
}
// MARK: titles
struct TitlePanel:View {
    @ObservedObject var m:Montage
    let title:Title
    @AppStorage("titleMotion") private var motion = false
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            if !m.typing {
                Tabs(all:[(false,"Styl"),(true,"Ruch")],now:motion) {motion = $0}
                if motion {
                    ScrollView(.horizontal) {
                        HStack(spacing:6) {
                            ForEach(Self.moves,id:\.1) {v,n in
                                let on = title.move==v
                                Button {m.move(title.id,v)} label:{Text(trName(n)).font(.subheadline.weight(.semibold)).lineLimit(1).padding(.horizontal,12).frame(height:32).background(on ? Shade.glow:Shade.card,in:RoundedRectangle(cornerRadius:10)).overlay(RoundedRectangle(cornerRadius:10).stroke(on ? Shade.copper:.clear,lineWidth:1.5)).contentShape(Rectangle())}
                                    .buttonStyle(.plain).accessibilityLabel(tr("Animacja: \(n)")).accessibilityAddTraits(on ? .isSelected:[])
                            }
                        }.padding(.vertical,1)
                    }.scrollIndicators(.hidden)
                    Dial(name:"Czas",value:min(title.length,15),range:0.2...15,usual:3,text:seconds) {v in m.editTitle(title.id) {$0.length = v}}
                    Flag("Łagodnie",title.soft) {on in m.editTitle(title.id) {$0.soft = on}}.accessibilityLabel(tr("Łagodne pojawianie i znikanie"))
                } else {
                    fonts
                    inks(title.ink,"Kolor") {i in m.editTitle(title.id) {$0.ink = i}}
                    if title.words.count>1 {Stresses(m:m,title:title)}
                    if title.strong != nil {inks(title.second,"Kolor ważnych słów") {i in m.editTitle(title.id) {$0.second = i}}}
                    Choice(all:Title.Dress.allCases.map{($0,$0.title)},now:title.dress) {v in m.editTitle(title.id) {$0.dress = v}}
                    Choice(all:Title.Person.allCases.map{($0,$0.title)},now:title.person) {v in m.editTitle(title.id) {$0.person = v}}
                    Dial(name:"Wielkość",value:title.size,range:0.5...2,usual:1,text:percent,live:{v in m.liveTitle(title.id) {$0.size = v}}) {v in m.editTitle(title.id) {$0.size = v}}
                }
                if m.project.titles.count>1 {
                    Button(tr("Taki wygląd we wszystkich napisach")) {m.dress(title)}.buttonStyle(Key(height:32))
                }
            }
        }
    }
    static let faces:[(String?,String)] = Title.fonts.map{($0.face,$0.title)}
    static var moves:[(Title.Move?,String)] {[(nil,"Stoi")]+Title.Move.allCases.map{($0,$0.title)}}
    private func inks(_ now:Title.Ink,_ name:String,_ set:@escaping (Title.Ink)->Void)->some View {
        ScrollViewReader {bar in
            ScrollView(.horizontal) {
                HStack(spacing:0) {
                    ForEach(Title.inks,id:\.word) {i in
                        let on = now==i
                        Button {set(i)} label:{
                            Circle().fill(i.paint).overlay(Circle().stroke(Shade.edge,lineWidth:1)).frame(width:24,height:24).padding(3).overlay(Circle().stroke(on ? Shade.copper:.clear,lineWidth:2.5)).frame(width:38,height:38).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(trName(name)+" \(i.title)").accessibilityAddTraits(on ? .isSelected:[]).id(i.word)
                    }
                }
            }.scrollIndicators(.hidden).onAppear {bar.scrollTo(now.word,anchor:.center)}
        }
    }
    private var fonts:some View {
        ScrollViewReader {bar in
            ScrollView(.horizontal) {
                HStack(spacing:6) {
                    ForEach(Self.faces,id:\.1) {f,n in
                        let on = title.font==f
                        Button {m.editTitle(title.id) {$0.font = f}} label:{Text(trName(n)).font(f.map{.custom($0,fixedSize:17)} ?? .system(size:16,weight:.bold)).lineLimit(1).padding(.horizontal,12).frame(height:32).background(on ? Shade.glow:Shade.card,in:RoundedRectangle(cornerRadius:10)).overlay(RoundedRectangle(cornerRadius:10).stroke(on ? Shade.copper:.clear,lineWidth:1.5)).contentShape(Rectangle())}
                            .buttonStyle(.plain).accessibilityLabel(tr("Czcionka \(trName(n))")).accessibilityAddTraits(on ? .isSelected:[]).id(n)
                    }
                }.padding(.vertical,1)
            }.scrollIndicators(.hidden).onAppear {if let n = Self.faces.first(where:{$0.0==title.font})?.1 {bar.scrollTo(n,anchor:.center)}}
        }
    }
}
extension Title.Ink {var paint:Color {Color(red:r,green:g,blue:b)}}
extension Montage {
    // Plays the title from its start, because later it already stands still.
    func move(_ id:UUID,_ v:Title.Move?) {
        editTitle(id) {$0.move = v};pause()
        if v != nil,let t = project.titles.first(where:{$0.id==id}),let s = project.shown(t) {go(s.from);play()}
    }
    // Every title gets the look of this one.
    func dress(_ t:Title) {change {p in for i in p.titles.indices {p.titles[i].wear(t)}}}
}
// The words are written on the film itself, in the place, font and size they will have.
private struct TitleWriter:View {
    @ObservedObject var m:Montage
    let title:Title,film:CGRect,size:CGSize
    @State private var text = ""
    var body:some View {
        let k = film.width/size.width
        // Written as plain big letters. The block sets them in lines when the writing is over.
        let title = {var t = self.title;if t.block {t.block = false;t.font = t.font ?? "Impact"};return t}()
        let t = {var t = title;t.text = text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? Montage.blank:text;return t}(),(_,r,points) = TitleArt.layout(t,size)
        let p = points*k,ink = title.ink.paint,under = title.ink.dark ? Color.white:.black,wide = size.width*(size.height>size.width*1.5 ? 0.8:0.84)*k
        let face = title.font.flatMap{UIFont(name:$0,size:p)} ?? .systemFont(ofSize:p,weight:.bold)
        Letters(text:$text,face:face,ink:UIColor(ink),shade:title.look != .box ? UIColor(under):nil) {if m.writing==title.id {m.writing = nil}}
            .overlay {if text.isEmpty {Text(Montage.blank).font(Font(face)).foregroundStyle(ink.opacity(0.45)).fixedSize().allowsHitTesting(false).accessibilityHidden(true)}}
            .frame(width:wide,height:r.height*k)
            .background {
                if title.look == .box {RoundedRectangle(cornerRadius:p*0.22).fill(under.opacity(title.ink.dark ? 0.8:0.62)).frame(width:r.width*k+p,height:r.height*k+p*0.56)}
                RoundedRectangle(cornerRadius:6).stroke(Shade.copper,lineWidth:1.5).frame(width:max(44,r.width*k+16),height:max(36,r.height*k+12))
            }
            .position(x:film.minX+r.midX*k,y:film.minY+film.height-r.midY*k)
            .onChange(of:text) {_,n in if n.count>Title.most {text = String(n.prefix(Title.most))}}
            .onAppear {text = Montage.blanks.contains(title.text) ? "":title.text}
            // All the words typed at once are one step back.
            .onDisappear {let n = text.trimmingCharacters(in:.whitespacesAndNewlines),id = title.id;if !n.isEmpty {m.editTitle(id) {$0.write(n)}}}
    }
}
// Letters set the way the film sets them. The field of the system keeps its old height when the preview gets smaller.
private struct Letters:UIViewRepresentable {
    @Binding var text:String
    let face:UIFont,ink:UIColor,shade:UIColor?,end:()->Void
    final class Pen:NSObject,UITextViewDelegate {
        var o:Letters
        init(_ o:Letters) {self.o = o}
        func textViewDidChange(_ v:UITextView) {if v.text.count>Title.most,v.markedTextRange==nil {v.text = String(v.text.prefix(Title.most))};o.text = v.text}
        func textViewDidEndEditing(_ v:UITextView) {o.end()}
    }
    func makeCoordinator()->Pen {Pen(self)}
    func makeUIView(context:Context)->UITextView {
        let v = UITextView();v.delegate = context.coordinator;v.backgroundColor = .clear;v.isScrollEnabled = false;v.clipsToBounds = false
        v.textContainerInset = .zero;v.textContainer.lineFragmentPadding = 0;v.tintColor = UIColor(Shade.copper);v.keyboardAppearance = .dark;v.accessibilityLabel = tr("Treść napisu")
        v.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        DispatchQueue.main.async {v.becomeFirstResponder()}
        return v
    }
    func updateUIView(_ v:UITextView,context:Context) {
        context.coordinator.o = self
        let line = NSMutableParagraphStyle();line.alignment = .center;line.lineSpacing = face.pointSize*0.12
        var look:[NSAttributedString.Key:Any] = [.font:face,.foregroundColor:ink,.paragraphStyle:line]
        if let shade {let s = NSShadow();s.shadowColor = shade.withAlphaComponent(0.85);s.shadowBlurRadius = face.pointSize*0.28;s.shadowOffset = CGSize(width:0,height:face.pointSize*0.04);look[.shadow] = s}
        // Letters that are still being put together, as with accents, are left alone.
        guard v.markedTextRange==nil else {return}
        if v.text != text || v.font != face || v.textColor != ink {let was = v.selectedRange,fresh = v.text != text;v.attributedText = NSAttributedString(string:text,attributes:look);if !fresh {v.selectedRange = was}}
        v.typingAttributes = look
    }
    func sizeThatFits(_ p:ProposedViewSize,uiView:UITextView,context:Context)->CGSize? {p.replacingUnspecifiedDimensions()}
}
// Lies over the preview: a title is taken with a finger and put anywhere.
struct TitleTouch:View {
    @ObservedObject var m:Montage
    @ObservedObject var head:Playhead
    @State private var held:(id:UUID,from:CGPoint,now:CGPoint)?
    @State private var click = 0
    var body:some View {
        GeometryReader {g in
            let size = m.project.format.size,k = min(g.size.width/size.width,g.size.height/size.height)
            let film = CGRect(x:(g.size.width-size.width*k)/2,y:(g.size.height-size.height*k)/2,width:size.width*k,height:size.height*k)
            ZStack(alignment:.topLeading) {
                Color.clear.allowsHitTesting(false)
                if let h = held {
                    // Lines in the middle, when the title stands exactly there.
                    if h.now.x==0.5 {Rectangle().fill(Shade.copper).frame(width:1,height:film.height).position(x:film.midX,y:film.midY)}
                    if h.now.y==0.5 {Rectangle().fill(Shade.copper).frame(width:film.width,height:1).position(x:film.midX,y:film.midY)}
                }
                ForEach(seen) {t in
                    let r = box(t,size),on = t.id==m.chosen
                    let w = r.width*film.width+16,h = r.height*film.height+12
                    RoundedRectangle(cornerRadius:6).stroke(Shade.copper,style:StrokeStyle(lineWidth:1.5,dash:[5,4])).opacity(on ? 1:0).frame(width:w,height:h)
                        .frame(width:max(44,w),height:max(44,h)).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance:4,coordinateSpace:.named("film")).onChanged {d in drag(t,r,d.translation,film.size)}.onEnded {_ in drop()})
                        .onTapGesture {if !on {m.choose(t.id)};m.pause();if m.panel != .title {m.panel = .title};m.writing = t.id}
                        .position(x:film.minX+r.midX*film.width,y:film.minY+r.midY*film.height)
                        .accessibilityLabel(tr("Napis na filmie: ")+t.line).accessibilityHint(tr("Stuknij, żeby pisać. Przeciągnij, żeby przesunąć"))
                }
                if let t = m.project.titles.first(where:{$0.id==m.writing}) {TitleWriter(m:m,title:t,film:film,size:size).id(t.id)}
            }.coordinateSpace(.named("film"))
        }.clipped().sensoryFeedback(.selection,trigger:click)
    }
    private var seen:[Title] {m.project.titles.filter{t in t.id != m.writing}.filter{t in held?.id==t.id || (m.project.shown(t).map{head.t>=$0.from-0.001 && head.t<$0.to} ?? false)}}
    // Where the words lie, as parts of the frame from the top left corner.
    private func box(_ t:Title,_ size:CGSize)->CGRect {
        var t = t;if let h = held,h.id==t.id {t.spotX = h.now.x;t.spotY = h.now.y}
        let r = TitleArt.layout(t,size).1
        return CGRect(x:r.minX/size.width,y:1-r.maxY/size.height,width:r.width/size.width,height:r.height/size.height)
    }
    private func drag(_ t:Title,_ r:CGRect,_ d:CGSize,_ film:CGSize) {
        if held==nil {
            m.pause();if m.chosen != t.id {m.choose(t.id)}
            let c = CGPoint(x:r.midX,y:r.midY);held = (t.id,c,c)
        }
        guard var h = held,h.id==t.id else {return}
        func put(_ v:Double,_ half:Double)->Double {let x = abs(v-0.5)<0.018 ? 0.5:v;return half>=0.5 ? 0.5:min(1-half,max(half,x))}
        let was = h.now
        h.now = CGPoint(x:put(h.from.x+d.width/film.width,r.width/2),y:put(h.from.y+d.height/film.height,r.height/2));held = h
        if (h.now.x==0.5 && was.x != 0.5) || (h.now.y==0.5 && was.y != 0.5) {click += 1}
        m.liveTitle(t.id) {TitleTouch.set(&$0,h.now)}
    }
    private func drop() {
        guard let h = held else {return}
        held = nil;m.editTitle(h.id) {TitleTouch.set(&$0,h.now)}
    }
    // The nearest of the three old places stays for programs that know only them.
    private static func set(_ t:inout Title,_ p:CGPoint) {t.spotX = p.x;t.spotY = p.y;t.place = p.y<0.34 ? .top:p.y>0.66 ? .bottom:.middle}
}
// MARK: bars
struct BarsPanel:View {
    @ObservedObject var m:Montage
    let bars:Bars
    var body:some View {
        let usual = Bars.cinema(m.project.format)
        Dial(name:"Wysokość",value:bars.share(m.project.format),range:Bars.heights,usual:usual,text:percent,live:{v in m.liveBars {$0.height = v}}) {v in m.editBars {$0.height = abs(v-usual)<0.003 ? nil:v}}
        Dial(name:"Wsuwanie",value:bars.slideIn,range:Bars.slides,usual:0.7,text:seconds) {v in m.editBars {$0.slideIn = v}}
        Dial(name:"Wysuwanie",value:bars.slideOut,range:Bars.slides,usual:0.7,text:seconds) {v in m.editBars {$0.slideOut = v}}
        HStack(spacing:8) {
            Button(tr("Pokaż")) {if let s = m.project.shown(bars) {m.go(max(0,s.from-0.3));m.play()}}.buttonStyle(Key(height:32))
            Button(tr("Na cały film")) {
                let id = bars.id,old = bars
                m.change {p in p.bars.removeAll{$0.id != id};_ = try p.addBars(over:0,p.length,like:old)}
            }.buttonStyle(Key(height:32))
        }
    }
}
// MARK: rhythm
struct BeatPanel:View {
    @ObservedObject var m:Montage
    @ObservedObject var head:Playhead
    @State private var strong = true
    @State private var said:String?
    @State private var bump = 0
    var body:some View {
        let all = m.pulse
        if let mine = m.tapping {
            Text(tr("Stukaj w rytm muzyki. Pierwsze stuknięcie to mocne uderzenie.")).font(.subheadline)
            Button {m.tapping?.append(head.t);bump += 1} label:{Text(mine.isEmpty ? tr("Stukaj tutaj"):"\(mine.count)").font(.title2.bold().monospacedDigit()).frame(maxWidth:.infinity,minHeight:110).background(Shade.glow,in:RoundedRectangle(cornerRadius:14)).overlay(RoundedRectangle(cornerRadius:14).stroke(Shade.copper,lineWidth:2))}.buttonStyle(.plain).sensoryFeedback(.impact,trigger:bump)
            Button(tr("Zapisz rytm")) {m.endTaps()}.buttonStyle(Key(main:true,height:32)).onChange(of:m.playing) {_,on in if !on {m.endTaps()}}
        } else {
            state(all)
            if !all.isEmpty {
                Choice(all:[(true,"Mocne uderzenia"),(false,"Każde uderzenie")],now:strong) {strong = $0}
                Button(tr("Dopasuj cięcia do muzyki")) {said = m.toBeat(strong:strong)}.buttonStyle(Key(main:true,height:32))
                if let said {Text(said).font(.footnote).foregroundStyle(Shade.copper)}
            }
            HStack(spacing:8) {
                Button(tr("Wystukaj sam")) {said = nil;m.pause();if head.t>m.length-2 {m.go(0)};m.tapping = [];m.play()}.buttonStyle(Key(height:32))
                if !m.project.taps.isEmpty {Button(tr("Usuń wystukane")) {m.change {$0.taps = []}}.buttonStyle(Key(height:32))}
            }
        }
        Color.clear.frame(height:0).onAppear {m.listen()}
    }
    @ViewBuilder private func state(_ all:[Project.Mark])->some View {
        let mine = m.project.tapped.count
        if mine>0 {Text(tr("Wystukany rytm: ")+Say.count(mine,"uderzenie","uderzenia","uderzeń")+(Tap.even(m.project.taps).map{tr(", \(Int($0.bpm.rounded())) na minutę")} ?? "")).font(.subheadline).foregroundStyle(Shade.gold)}
        else if m.project.song()==nil {Text(tr("Na osi nie ma muzyki. Dodaj utwór albo wystukaj rytm sam.")).font(.subheadline).foregroundStyle(Shade.faint)}
        else if !m.beating.isEmpty {HStack(spacing:10) {ProgressView().controlSize(.small);Text(tr("Szukam rytmu w muzyce")).font(.subheadline)}}
        else if all.isEmpty {Text(tr("W tym utworze nie ma równego rytmu. Wystukaj go sam.")).font(.subheadline).foregroundStyle(Shade.copper)}
        else {
            let bpm = m.project.song().flatMap{m.beats[$0.clip.path]?.tempo} ?? 0
            if bpm>0,m.project.taps.isEmpty {Text(tr("Tempo: \(Int(bpm.rounded())) na minutę")).font(.subheadline).foregroundStyle(Shade.faint)}
        }
    }
}
// MARK: split screen
extension Pane {
    // What parts the pictures.
    enum Line:String,CaseIterable {case white,black,none
        var title:String {switch self {case .white:"Białe linie";case .black:"Czarne linie";case .none:"Bez linii"}}
        var gap:Double {self == .none ? 0:8}
    }
}
struct SplitPanel:View {
    @ObservedObject var m:Montage
    let clip:Clip
    @State private var layout = Pane.Layout.rows2
    @AppStorage("splitLine") private var line = Pane.Line.none
    @State private var films:[Clip?] = [nil,nil]
    @State private var at = 0
    @State private var item:PhotosPickerItem?
    @State private var picking = false
    @State private var again:Again?
    private struct Again {let shots:Set<UUID>,run:(Set<UUID>)->Void}
    var body:some View {
        let panes = m.project.panes(over:clip)
        Group {
            if panes.isEmpty {fresh} else {ready(panes)}
        }
        .photosPicker(isPresented:$picking,selection:$item,matching:.videos,preferredItemEncoding:.current)
        .onChange(of:item) {_,i in if let i {item = nil;m.film(i) {take($0,panes)}}}
        .onAppear {if !panes.isEmpty {at = m.pane};m.pane = 0}
        .ask("Te filmy są już na osi. Usunąć je stamtąd, żeby się nie powtarzały?",on:Binding(get:{again != nil},set:{if !$0 {again = nil}})) {
            guard let a = again else {return []}
            return [Answer(name:"Usuń z osi") {a.run(a.shots)},Answer(name:"Zostaw na osi",main:false) {a.run([])}]
        }
    }
    @ViewBuilder private var fresh:some View {
        HStack(spacing:12) {
            ForEach(Pane.Layout.allCases,id:\.self) {l in
                Button {layout = l;films = (0..<l.count).map{films.indices.contains($0) ? films[$0]:nil};at = films.firstIndex{$0==nil} ?? 0} label:{
                    PaneShape(layout:l,frame:m.project.format.size,tall:52,films:[],chosen:nil,pick:nil).padding(6).background(l==layout ? Shade.glow:Shade.card,in:RoundedRectangle(cornerRadius:10)).overlay(RoundedRectangle(cornerRadius:10).stroke(l==layout ? Shade.copper:.clear,lineWidth:1.5))
                }.buttonStyle(.plain).accessibilityLabel(l.title).accessibilityAddTraits(l==layout ? .isSelected:[])
            }
        }
        HStack(alignment:.top,spacing:14) {
            PaneShape(layout:layout,frame:m.project.format.size,tall:128,films:films,chosen:at,white:line == .white) {at = $0}
            VStack(alignment:.leading,spacing:8) {
                Text(tr("Wybierz film na pole \(at+1)")).font(.subheadline)
                shelf([])
            }
        }
        Choice(all:Pane.Line.allCases.map{($0,$0.title)},now:line) {line = $0}
        Button(tr("Podziel ekran")) {
            let all = films.compactMap{$0};guard all.count==layout.count else {return}
            let l = layout,line = line,base = clip.id,long = min(clip.length,all.map{$0.span}.min()!)
            offer(all.map{($0.path,$0.start,$0.start+long,shot($0))}) {gone in
                m.change(at:nil) {p in
                    guard let i = p.clips.firstIndex(where:{$0.id==base}) else {return}
                    p.setLine(try p.split(all.map{(whole($0),$0.start,$0.end)},l,over:i),line.gap,line == .white)
                    // A shot from the timeline comes with its colours.
                    for x in p.panes(over:p.clips[i]) {if let k = p.layers.firstIndex(where:{$0.id==x.id}) {p.layers[k].clip.grade = all[x.pane!.index].grade;p.layers[k].clip.worn = all[x.pane!.index].worn}}
                    p.remove(gone)
                }
            }
        }.buttonStyle(Key(main:true,height:32)).disabled(films.contains{$0==nil} || m.loading != nil)
    }
    @ViewBuilder private func ready(_ panes:[Layer])->some View {
        let l = panes[0].pane!.layout,k = min(at,l.count-1),now = panes.first{$0.pane?.index==k}
        HStack(alignment:.top,spacing:14) {
            PaneShape(layout:l,frame:m.project.format.size,tall:128,films:(0..<l.count).map{i in panes.first{$0.pane?.index==i}?.clip},chosen:k,white:panes[0].pane!.gap>0 && panes[0].pane!.white) {at = $0}
            VStack(alignment:.leading,spacing:8) {Text(tr("Zmień film w polu \(k+1)")).font(.subheadline);shelf(panes)}
        }
        if let now {
            let slot = m.project.slot(now.clip.id),f = now.clip.framing(slot),last = max(0.1,now.limit-now.clip.span)
            Dial(name:"Zacznij od",value:now.clip.start,range:0...last,text:{Say.exact($0)}) {v in pane(now.id) {l in let long = l.clip.span;l.clip.start = v;l.clip.end = v+long}}
            frame("Powiększenie",f.zoom,1...4,1,{Say.number($0,2)+"×"},now,slot) {$0.zoom = $1}
            frame("W poziomie",f.x,0...1,0.5,percent,now,slot) {$0.x = $1}
            frame("W pionie",f.y,0...1,0.5,percent,now,slot) {$0.y = $1}
        }
        if let short = panes.map({$0.clip.length}).min(),short<clip.length-0.05 {Text(tr("Podział trwa ")+seconds(short)+tr(", bo tyle ma najkrótszy film. Potem widać samo ujęcie.")).font(.footnote).foregroundStyle(Shade.copper)}
        let p = panes[0].pane!
        let line = $line,style:Pane.Line = p.gap==0 ? .none:p.white ? .white:.black
        Choice(all:Pane.Line.allCases.map{($0,$0.title)},now:style) {v in let id = panes[0].id;line.wrappedValue = v;m.change {$0.setLine(id,v == .none ? 0:p.gap>0 ? p.gap:v.gap,v == .white)}}
        if p.gap>0 {Dial(name:"Grubość",value:p.gap,range:1...20,usual:Pane.Line.white.gap,text:{"\(Int($0.rounded()))"}) {v in let id = panes[0].id;m.change {$0.setLine(id,v.rounded(),p.white)}}}
        Button(tr("Usuń podział")) {let gone = Set(panes.map{$0.id});m.change {p in p.layers.removeAll{gone.contains($0.id)}}}.buttonStyle(Key(height:32))
    }
    private func frame(_ n:String,_ v:Double,_ r:ClosedRange<Double>,_ usual:Double,_ text:@escaping (Double)->String,_ l:Layer,_ slot:Slot,_ set:@escaping (inout Framing,Double)->Void)->some View {
        func with(_ x:Double)->Framing {var f = l.clip.framing(slot);set(&f,x);return f}
        return Dial(name:n,value:v,range:r,usual:usual,text:text,live:{x in m.live {p in if let i = p.layers.firstIndex(where:{$0.id==l.id}) {p.layers[i].clip.setFraming(with(x),slot)}}}) {x in pane(l.id) {$0.clip.setFraming(with(x),slot)}}
    }
    private func pane(_ id:UUID,_ f:(inout Layer)->Void) {m.change(resume:true) {p in if let i = p.layers.firstIndex(where:{$0.id==id}) {f(&p.layers[i])}}}
    private func shelf(_ panes:[Layer])->some View {
        ScrollView(.horizontal) {
            HStack(spacing:8) {
                Button {picking = true} label:{VStack(spacing:4) {Image(systemName:"photo.on.rectangle").font(.system(size:20));Text(tr("Zdjęcia")).font(.caption)}.frame(width:72,height:72).background(Shade.key,in:RoundedRectangle(cornerRadius:10))}.buttonStyle(.plain)
                ForEach(Array(m.project.clips.enumerated()),id:\.element.id) {n,c in
                    if c.id != clip.id {Button {take(c,panes)} label:{Peek(path:c.path,at:c.start+min(0.5,c.span/2)).frame(width:72,height:72).overlay(alignment:.bottomLeading) {Text("\(n+1)  "+seconds(c.span)).font(.caption2.monospacedDigit().bold()).padding(.horizontal,5).padding(.vertical,2).background(Shade.veil(0.7),in:RoundedRectangle(cornerRadius:4)).padding(3)}.clipShape(RoundedRectangle(cornerRadius:10))}.buttonStyle(.plain).accessibilityLabel(tr("Ujęcie \(n+1) z osi"))}
                }
                Rectangle().fill(Shade.line).frame(width:1,height:56)
                ForEach(m.project.library) {c in Button {take(c,panes)} label:{Peek(path:c.path,at:c.start+min(0.5,c.span/2)).frame(width:72,height:72).clipShape(RoundedRectangle(cornerRadius:10))}.buttonStyle(.plain).accessibilityLabel(Picked.title(c.path))}
            }
        }.scrollIndicators(.hidden)
    }
    private func shot(_ c:Clip)->UUID? {m.project.clips.contains{$0.id==c.id} ? c.id:nil}
    // The whole recording of a shot, so another part of it can be chosen later.
    private func whole(_ c:Clip)->Clip {m.project.library.first{$0.path==c.path && $0.end>=c.end-0.001} ?? c}
    private func offer(_ films:[(path:String,from:Double,to:Double,shot:UUID?)],_ run:@escaping (Set<UUID>)->Void) {
        let all = m.project.repeats(films,besides:clip.id)
        if all.isEmpty {run([])} else {again = Again(shots:all,run:run)}
    }
    private func take(_ c:Clip,_ panes:[Layer]) {
        if panes.isEmpty {films[at] = c;if let n = films.firstIndex(where:{$0==nil}) {at = n};return}
        guard let old = panes.first(where:{$0.pane?.index==at}) ?? panes.first else {return}
        let all = whole(c),long = old.clip.length
        guard all.end-c.start>=long-0.02 else {m.problem = tr("Ten film jest krótszy niż podział. Wybierz dłuższy.");return}
        offer([(c.path,c.start,c.start+long,shot(c))]) {gone in m.change {p in
            guard let i = p.layers.firstIndex(where:{$0.id==old.id}) else {return}
            p.addSource(all);p.layers[i].clip = Clip(path:c.path,start:c.start,end:min(all.end,c.start+long),muted:true);p.layers[i].clip.grade = c.grade;p.layers[i].clip.worn = c.worn;p.layers[i].limit = all.end
            p.remove(gone)
        }}
    }
}
private struct PaneShape:View {
    let layout:Pane.Layout,frame:CGSize,tall:Double,films:[Clip?],chosen:Int?;var white = false;let pick:((Int)->Void)?
    var body:some View {
        let k = tall/max(frame.width,frame.height),size = CGSize(width:frame.width*k,height:frame.height*k)
        ZStack(alignment:.topLeading) {
            ForEach(0..<layout.count,id:\.self) {i in
                let r = Pane(layout:layout,index:i).rect(size)
                ZStack {
                    Shade.key
                    if films.indices.contains(i),let c = films[i] {Peek(path:c.path,at:c.start+min(0.5,c.span/2))}
                    if pick != nil {Text("\(i+1)").font(.footnote.bold()).frame(width:22,height:22).background(Shade.veil(0.65),in:Circle())}
                }.frame(width:max(4,r.width-2),height:max(4,r.height-2)).clipped().overlay(Rectangle().stroke(i==chosen ? Shade.copper:.clear,lineWidth:2.5)).contentShape(Rectangle())
                .onTapGesture {pick?(i)}.allowsHitTesting(pick != nil).offset(x:r.minX+1,y:r.minY+1).accessibilityLabel(tr("Pole \(i+1)")).accessibilityAddTraits(.isButton)
            }
        }.frame(width:size.width,height:size.height,alignment:.topLeading).background(white ? .white:.black).clipShape(RoundedRectangle(cornerRadius:4))
    }
}
struct Peek:View {
    let path:String,at:Double
    @State private var image:UIImage?
    var body:some View {
        Shade.key.overlay {if let image {Image(uiImage:image).resizable().scaledToFill().allowsHitTesting(false)}}.clipped().contentShape(Rectangle()).task(id:path) {image = await Thumbs.shared.still(path,at)}
    }
}
