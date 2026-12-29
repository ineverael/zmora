import SwiftUI
import UniformTypeIdentifiers

extension Tile {
    var icon:String {["film","thermometer","sun.max","paintpalette","wand.and.stars"][Tile.allCases.firstIndex(of:self)!]}
}
extension Area.Kind {
    var icon:String {switch self {case .gradient:return "square.tophalf.filled";case .oval:return "oval";case .colour:return "eyedropper";case .person:return "person.fill";case .path:return "skew";case .object:return "cursorarrow.click";case .sky:return "cloud";case .depth:return "square.3.layers.3d"}}
    static var menu:[(Area.Kind,String,String)] {[(.colour,tr("Barwa"),tr("Miejsce o wybranym kolorze, np. niebo albo liście")),(.person,tr("Osoba"),tr("Sylwetka człowieka w każdej klatce")),(.object,tr("Obiekt"),tr("Rzecz kliknięta na podglądzie, szukana w każdej klatce")),(.sky,tr("Niebo"),tr("Niebo znalezione w każdej klatce, z dokładnym brzegiem")),(.depth,tr("Głębia"),tr("To, co jest blisko albo daleko od kamery")),(.gradient,tr("Gradient"),tr("Przejście przez kadr, np. samo niebo")),(.oval,tr("Owal"),tr("Miejsce w kadrze, np. twarz")),(.path,tr("Rysowany"),tr("Własny kształt z punktów stawianych na podglądzie"))]}
}
extension Grade {
    // A few words about what a tile does now.
    func line(_ t:Tile,_ worn:Worn?)->String {
        var w:[String]=[]
        func number(_ name:String,_ v:Double) {if abs(v)>0.004 {w.append(name+" "+String(format:"%+.2f",v))}}
        switch t {
        case .source:
            if let p=profile {w=[p.title]} else if let l=inputLut {w=[tr("Tabela ")+Luts.title(l)]} else {w=[tr("zwykły film")]}
            if noisy {w.append(tr("odszumianie")+" "+Blur.percent(quiet)+" / "+Blur.percent(quietColour))}
        case .white:number(tr("temperatura"),temperature);number(tr("odcień"),tint)
        case .light:number(tr("ekspozycja"),exposure);number(tr("kontrast"),contrast);number(tr("światła"),highlights);number(tr("cienie"),shadows);if haze>0 {w.append(tr("zamglenie")+" "+Blur.percent(haze))}
        case .colours:
            number(tr("nasycenie"),saturation)
            if [lift,gamma,gain].contains(where:{$0 != Wheel()}) {w.append(tr("koła"))}
            if bands.contains(where:{$0 != Band()}) {w.append(tr("wybrane barwy"))}
            if ![master,red,green,blue].allSatisfy({$0.isEmpty}) {w.append(tr("krzywe"))}
            if hues != nil {w.append(tr("krzywe barw"))}
        case .look:
            if let worn {w.append(tr("styl ")+trName(worn.style.name))}
            if lut != nil {w.append("LUT")}
            for (n,v) in [(tr("wyostrzenie"),sharp),(tr("winieta"),vignette),(tr("ziarno"),grain)] where v != 0 {w.append(n)}
        }
        return w.isEmpty ? tr("bez zmian"):w.joined(separator:", ")
    }
}
extension Mask {
    var icon:String {first.kind.icon}
    // On a tile a name begins with a capital letter, like the names of the other tiles.
    var label:String {name ?? title.prefix(1).uppercased()+title.dropFirst()}
    var line:String {
        let what=[Tile.white,.light,.colours].filter{grade.holds($0)}.map{grade.line($0,nil)}.joined(separator:", ")
        return (name==nil ? "":areas.map{$0.title}.joined(separator:" + ")+"  •  ")+(what.isEmpty ? tr("bez zmian"):what)
    }
}
struct TileRow:View {
    let icon:String,name:String,line:String,on:Bool,chosen:Bool
    var mark=AnyView(EmptyView())       // the handle for moving, or a lock
    let pick:()->Void,turn:(Bool)->Void
    var body:some View {
        HStack(spacing:8) {
            // Not a button: macOS never begins a drag on one, and the whole row is dragged.
            Group {
                HStack(spacing:9) {
                    Image(systemName:icon).font(.system(size:13)).foregroundColor(chosen ? .copper:.faint).frame(width:18)
                    VStack(alignment:.leading,spacing:1) {
                        Text(verbatim:name).font(.system(size:12,weight:.medium)).lineLimit(1)
                        Text(verbatim:on ? line:tr("wyłączony")).font(.small).foregroundColor(.faint).lineLimit(1).truncationMode(.tail)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.contentShape(Rectangle()).opacity(on ? 1:0.55)
            }.onTapGesture(perform:pick).accessibilityElement(children:.ignore).accessibilityLabel(name+", "+(on ? line:tr("wyłączony"))).accessibilityAddTraits(chosen ? [.isButton,.isSelected]:.isButton).accessibilityAction(.default,pick)
            mark
            Toggle(isOn:Binding(get:{on},set:turn)){EmptyView()}.help(on ? tr("Wyłącz. Ustawienia zostaną."):tr("Włącz")).accessibilityLabel(tr("Włączony: ")+name)
        }.padding(.horizontal,9).padding(.vertical,6)
        .background(RoundedRectangle(cornerRadius:6).fill(chosen ? Color.copper.opacity(0.17):Color.white.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius:6).stroke(chosen ? Color.copper.opacity(0.6):Color.clear,lineWidth:1))
    }
}
// A step that never moves, and why.
struct TileLock:View {
    @ObservedObject var s:Studio
    let why:String
    @State private var open=false
    var body:some View {
        Button{open=true} label:{Image(systemName:"lock.fill").font(.system(size:9)).foregroundColor(.faint).frame(width:14,height:22).contentShape(Rectangle())}
            .buttonStyle(.plain).help(why).accessibilityLabel(tr("Stałe miejsce. ")+why)
            .popover(isPresented:$open){Text(verbatim:why).font(.system(size:12)).fixedSize(horizontal:false,vertical:true).frame(width:240,alignment:.leading).padding(12)}
    }
}
// Dragged up or down. A click opens a menu that does the same.
struct TileHandle:View {
    @ObservedObject var s:Studio
    let clip:Clip,at:Int,last:Int
    @Binding var held:Int?
    @State private var open=false
    var body:some View {
        // A menu would open at once and take the drag away.
        Image(systemName:"line.3.horizontal").foregroundColor(.faint).frame(width:18,height:22).contentShape(Rectangle())
        .onTapGesture{if s.ready {open=true}}
        .popover(isPresented:$open) {
            VStack(alignment:.leading,spacing:8) {
                Button(tr("Przesuń wyżej")){open=false;s.moveTile(at,to:at-1)}.disabled(at==0)
                Button(tr("Przesuń niżej")){open=false;s.moveTile(at,to:at+1)}.disabled(at==last)
            }.padding(12)
        }
        .accessibilityElement(children:.ignore).accessibilityAddTraits(.isButton).accessibilityAction(.default){if s.ready {open=true}}
        .help(tr("Przeciągnij kafelek albo kliknij, żeby zmienić kolejność liczenia"))
        .accessibilityLabel(tr("Kolejność kafelka"))
    }
}
struct TileDrop:ViewModifier {
    typealias Row=_ViewModifier_Content<TileDrop>
    let s:Studio,clip:Clip,at:Int?
    @Binding var held:Int?
    @State private var over=false
    @ViewBuilder func body(content:Row)->some View {
        if let at {
            content.overlay(RoundedRectangle(cornerRadius:6).stroke(Color.copper,lineWidth:over && held != nil && held != at ? 2:0))
                .onDrag{held=at;return NSItemProvider(object:"zmora-kafelek" as NSString)}
                .onDrop(of:[.plainText],delegate:Landing(s:s,clip:clip,at:at,held:$held,over:$over))
        } else {content}
    }
}
struct Landing:DropDelegate {
    let s:Studio,clip:Clip,at:Int
    @Binding var held:Int?
    @Binding var over:Bool
    func validateDrop(info:DropInfo)->Bool {held != nil && s.ready}
    func dropEntered(info:DropInfo) {over=true}
    func dropExited(info:DropInfo) {over=false}
    func dropUpdated(info:DropInfo)->DropProposal? {DropProposal(operation:.move)}
    func performDrop(info:DropInfo)->Bool {
        over=false;defer {held=nil}
        guard let from=held,from != at,s.target?.id==clip.id else {return false}
        s.moveTile(from,to:at);return true
    }
}
// The whole colour of a clip, step by step, in the order in which it is worked out.
struct TileList:View {
    @ObservedObject var s:Studio
    let clip:Clip
    @State private var held:Int?        // the step that is being dragged
    private var all:Grade {s.draft ?? s.side(clip)}
    private func mark(_ x:Grade.Step,_ g:Grade)->AnyView {
        guard let n=g.position(x) else {
            return AnyView(TileLock(s:s,why:x == .tile(.source) ? tr("Nagranie jest zawsze pierwsze. Profil i odszumianie muszą dostać obraz prosto z pliku."):tr("Wygląd jest zawsze ostatni. Styl, LUT, winieta i ziarno działają na gotowy kolor.")))
        }
        return AnyView(TileHandle(s:s,clip:clip,at:n,last:g.moves.count-1,held:$held))
    }
    var body:some View {
        let g=s.side(clip),now=all
        VStack(alignment:.leading,spacing:5) {
            HStack {
                Heading(tr("Kafelki"));Spacer()
                Menu(tr("Dodaj miejsce")) {
                    ForEach(Area.Kind.menu,id:\.0){k,name,help in Button{s.addPlace(k)} label:{Label(name,systemImage:k.icon)}.help(help)}
                    Button{s.addSkin()} label:{Label(tr("Skóra"),systemImage:"hand.raised.fill")}.help(tr("Skóra o każdej karnacji, z podpowiedzią, czy ma naturalny odcień"))
                }.menuStyle(.borderlessButton).font(.small).fixedSize().disabled(!s.ready || g.masks.count>=Mask.most || g.shapes>=Mask.shapes)
                    .help(g.masks.count>=Mask.most ? tr("Ujęcie może mieć najwyżej \(Mask.most) miejsc."):tr("Miejsce w kadrze z własną korekcją"))
            }
            TeamBanner(s:s,clip:clip)
            let team=s.project.team(of:clip)
            ForEach(now.rows(grouped:team != nil),id:\.self){row in
                switch row {
                case .team:
                    if let team {TileRow(icon:"square.stack.3d.up",name:team.title,line:team.line,on:!team.off,chosen:s.openTeam != nil,mark:AnyView(TileLock(s:s,why:tr("Kolor grupy działa zawsze po całej korekcji ujęcia, żeby każde ujęcie grupy dostało go tak samo."))),pick:{s.mask=nil;s.onTeam=true}){on in s.changeTeam(team.id){$0.off = !on}}.help(tr("Wspólna korekcja. Włącznik działa na wszystkie ujęcia grupy."))}
                case .step(.tile(let t)):
                    TileRow(icon:t.icon,name:trName(t.title),line:t == .light && clip.even ? (now.holds(.light) ? now.line(t,clip.worn)+", ":"")+tr("równa jasność"):now.line(t,clip.worn),on:now.works(t),chosen:s.activeMask==nil && s.openTeam==nil && s.tile==t,mark:mark(.tile(t),now),pick:{s.mask=nil;s.onTeam=false;s.tile=t}){on in var o=g;o.turn(t,on);s.grade(o)}.modifier(TileDrop(s:s,clip:clip,at:now.position(.tile(t)),held:$held))
                case .step(.place(let i)):
                    if now.masks.indices.contains(i) {
                        let m=now.masks[i]
                        TileRow(icon:m.icon,name:m.label,line:m.line,on:!m.off,chosen:s.activeMask==i,mark:mark(.place(i),now),pick:{s.mask=i;s.shape=0}){on in var o=g;guard o.masks.indices.contains(i) else {return};o.masks[i].off = !on;s.grade(o)}.modifier(TileDrop(s:s,clip:clip,at:now.position(.place(i)),held:$held))
                    }
                }
            }
            if g.flow != nil {
                HStack {
                    Text(tr("Własna kolejność. Każdy kafelek dostaje obraz od kafelka nad nim.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true);Spacer()
                    Button(tr("Zwykła kolejność")){s.usualOrder()}.controlSize(.small).help(tr("Biel, Światło, Barwy, potem miejsca. Ustawienia kafelków zostają."))
                }
            }
            if !g.masks.isEmpty,!g.late {Text(tr("W tym ujęciu miejsca działają przed korekcją całego kadru, tak jak w starszych projektach. Dzięki temu obraz się nie zmienił.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
            SketchTools(s:s)
            if let what=s.picking,what != .white {
                HStack {Text(tr("Kliknij na podglądzie kolor, który ma objąć miejsce.")).font(.small).foregroundColor(.copper).fixedSize(horizontal:false,vertical:true);Spacer();Button(tr("Anuluj")){s.picking=nil}.controlSize(.small)}
            }
        }
    }
}
extension Studio {
    enum Picking:Equatable {case place,area(Int,Int),more(Int),white,curve(HueCurves.Kind)}
    // The place shown apart from the rest of the picture.
    var spot:GradeTable.Spotlight? {
        guard reveal,let i=activeMask,let c=target else {return nil}
        return GradeTable.Spotlight(clip:c.id,place:i)
    }
    // The order is the same in every point of colour, so it changes in all of them at once.
    func moveTile(_ from:Int,to:Int) {
        guard ready,let c=target else {return}
        let was=side(c),picked=activeMask.flatMap{was.position(.place($0))};draft=nil
        change{$0.eachGrade{$0.move(from,to:to)}}
        // The open place stays open, also when it is now another one in the row.
        guard let p=picked,let now=target.map({side($0)}) else {return}
        let q=p==from ? to:(from<p && p<=to ? p-1:(to<=p && p<from ? p+1:p))
        mask=now.masks.indices.first{now.position(.place($0))==q}
    }
    func usualOrder() {guard ready else {return};draft=nil;change{$0.eachGrade{$0.usualOrder()}};note=tr("Przywrócono zwykłą kolejność")}
    func exact(_ on:Bool) {guard ready else {return};draft=nil;change{$0.eachGrade{$0.exact=on ? true:nil}}}
    func addPlace(_ k:Area.Kind) {
        guard ready,let c=target else {return}
        if k == .colour,canPick(c) {pause();picking = .place;return}
        if k == .path,canPick(c) {sketch(nil);return}
        put(Area.fresh(k))
    }
    func canPick(_ c:Clip)->Bool {place(of:c) != nil}
    func put(_ a:Area) {
        guard let c=target else {return}
        if !a.drawn {smoothProblem=nil}
        var g=side(c);g.add(Mask(a));let n=g.masks.count-1;grade(g);mask=n;shape=0
    }
    // Another shape of a place that is already there.
    func addShape(_ i:Int,_ k:Area.Kind,join:Area.Join = .add) {
        guard ready,let c=target else {return}
        if k == .colour,canPick(c) {pause();picking = .more(i);return}
        if k == .path,canPick(c) {sketch(i);return}
        put(Area.fresh(k),in:i,join:join)
    }
    func put(_ a:Area,in i:Int,join:Area.Join = .add) {
        guard let c=target else {return}
        if !a.drawn {smoothProblem=nil}
        var g=side(c);guard g.masks.indices.contains(i),g.masks[i].areas.count<Area.most else {return}
        var a=a;a.join=join;g.masks[i].more.append(a);let n=g.masks[i].areas.count-1;grade(g);mask=i;shape=n
    }
    // Reads colours around a point of the picture, as it was before any correction.
    func pick(at x:Double,_ y:Double) {
        guard let c=target,let m=movie,let what=picking else {return}
        note=tr("Czytam kolor")
        if what == .white {
            var light:[SIMD3<Double>]=[]
            m.grades.ask(GradeTable.Pipette(clip:c.id,x:x,y:y,light:{light=$0}){all in let l=light;Task {@MainActor in self.whitened(l,all,c.id)}})
        } else {m.grades.ask(GradeTable.Pipette(clip:c.id,x:x,y:y){all in Task {@MainActor in self.took(all,what,c.id)}})}
        redraw()
    }
    // Looks at the recording around a few moments of the clip and sets both strengths.
    func fitNoise(_ c:Clip) {
        guard !noising else {return}
        noising=true;note=tr("Mierzę szum…")
        Task {
            defer {noising=false}
            do {
                let n=try await Quiet.measure(c.path,[0.15,0.5,0.85].map{c.source(at:c.length*$0)},cpu:cpu)
                guard let now=target,now.id==c.id else {return}
                guard let n else {note=tr("Nie udało się zmierzyć szumu.");return}
                let p=n.power;guard !p.none else {note=tr("To nagranie prawie nie ma szumu.");return}
                // The preview is made anew when noise is taken out for the first time, and would write over the note.
                replaced=now.quieted ? nil:tr("Dobrano odszumianie")
                draft=nil;change{$0.eachGrade{g in g.quiet=p.light;g.quietColour=p.colour;g.turn(.source,true)}}
                if replaced==nil {note=tr("Dobrano odszumianie")}
            } catch {alert=error.localizedDescription}
        }
    }
    func pickWhite() {guard ready,let c=target,canPick(c) else {return};pause();picking = .white}
    private func whitened(_ light:[SIMD3<Double>],_ seen:[SIMD3<Double>],_ id:UUID) {
        guard picking == .white,let c=target,c.id==id else {return}
        do {
            let f=try Balance.solve(light,seen:seen);picking=nil
            var g=side(c);g.temperature=f.temperature;g.tint=f.tint;g.turn(.white,true);grade(g)
            note=f.whole ? tr("Ustawiono biel"):tr("Zafarb jest mocniejszy niż zakres pokręteł. Resztę usuń kołami barw albo kliknij coś innego.")
        }
        // The pipette stays, so another place can be tried at once.
        catch Balance.Trouble.burnt {note=tr("To miejsce jest prześwietlone i nie ma już koloru. Kliknij coś ciemniejszego.")}
        catch Balance.Trouble.dark {note=tr("To miejsce jest za ciemne. Kliknij coś jaśniejszego.")}
        catch {note=tr("Tu nie ma obrazu. Kliknij w innym miejscu.")}
    }
    // The curves that are open now: of the whole picture, of a place or of a group.
    private func pinned(_ all:[SIMD3<Double>],_ k:HueCurves.Kind,_ c:Clip) {
        guard !all.isEmpty else {note=tr("Tu nie ma obrazu. Kliknij w innym miejscu.");return}
        let mean=all.reduce(SIMD3(repeating:0),+)/Double(all.count),g=side(c),team=openTeam
        var seen=g.reaching(mean,place:activeMask)
        if let team {seen=team.grade.reaching(Grader(g.seen.plain.without(.source))(mean))}
        guard let x=HueCurves.place(seen,k) else {note=tr("To miejsce jest szare i nie ma odcienia. Kliknij coś kolorowego.");return}
        picking=nil;var full=false
        func put(_ g:inout Grade) {var h=g.hues ?? HueCurves();full = !h.pin(k,x);g.hues=h.empty ? nil:h}
        if let team {changeTeam(team.id){put(&$0.grade)}}
        else {var n=g;if let i=activeMask,n.masks.indices.contains(i) {put(&n.masks[i].grade)} else {put(&n);n.turn(.colours,true)};grade(n)}
        note=full ? tr("Krzywa może mieć najwyżej 16 punktów."):tr("Dodano punkt. Przeciągnij go na krzywej w górę albo w dół.")
    }
    private func took(_ all:[SIMD3<Double>],_ what:Picking,_ id:UUID) {
        guard picking==what,let c=target,c.id==id else {return}
        if case .curve(let k)=what {pinned(all,k,c);return}
        picking=nil
        guard !all.isEmpty else {note=tr("Tu nie ma obrazu. Kliknij w innym miejscu.");return}
        var a=Area.fresh(.colour);a.tone=Tone(around:all);note=tr("Wybrano kolor")
        switch what {
        case .white,.curve:break
        case .place:put(a)
        case .more(let i):put(a,in:i)
        case .area(let i,let k):
            var g=side(c);guard g.masks.indices.contains(i),g.masks[i].areas.indices.contains(k),g.masks[i].areas[k].kind == .colour else {return}
            g.masks[i].areas[k].tone=a.tone;grade(g)
        }
    }
}
// A click on the preview takes a colour.
struct PipetteOverlay:View {
    @ObservedObject var s:Studio
    @State private var at:CGPoint?
    var body:some View {
        if s.ready,!s.playing,s.picking != nil,let c=s.target,let place=s.place(of:c) {
            GeometryReader {g in
                let size=s.project.format.size,k=min(g.size.width/size.width,g.size.height/size.height),fw=k*size.width,fh=k*size.height
                let r=CGRect(x:(g.size.width-fw)/2+place.minX*fw,y:(g.size.height-fh)/2+place.minY*fh,width:place.width*fw,height:place.height*fh)
                ZStack {
                    Color.white.opacity(0.001)
                    if let at {
                        Circle().stroke(Color.black,lineWidth:3).frame(width:22,height:22).position(at)
                        Circle().stroke(Color.white,lineWidth:1.5).frame(width:22,height:22).position(at)
                    }
                }.contentShape(Rectangle()).onContinuousHover{h in if case .active(let p)=h {at=p} else {at=nil}}
                .gesture(SpatialTapGesture().onEnded{t in
                    let x=(t.location.x-r.minX)/r.width,y=(t.location.y-r.minY)/r.height
                    guard (0...1).contains(x),(0...1).contains(y) else {s.note=tr("Tu nie ma obrazu. Kliknij w innym miejscu.");return}
                    s.pick(at:x,y)
                }).accessibilityLabel(tr("Wybierz kolor na podglądzie"))
            }.clipped()
        }
    }
}
