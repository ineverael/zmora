import SwiftUI
import UniformTypeIdentifiers

@MainActor final class ScopesModel:ObservableObject {
    @Published var data:ScopeData?
    func start(_ s:Studio,_ kind:Int){
        Scopes.shared.chart=kind
        Scopes.shared.listen(self){[weak self] d in DispatchQueue.main.async{self?.data=d}}
        s.redraw()
    }
    func show(_ s:Studio,_ kind:Int){data=nil;Scopes.shared.chart=kind;s.redraw()}
    func stop(){Scopes.shared.leave(self)}
}
struct ScopesView:View {
    let s:Studio
    @StateObject private var m=ScopesModel()
    @AppStorage("scopeKind") private var kind=0
    var body:some View {
        VStack(alignment:.leading,spacing:4) {
            Segments($kind,[(0,"Histogram"),(1,tr("Przebieg")),(2,tr("Parada")),(3,tr("Wektory"))]).controlSize(.small)
            if kind>1 {ChartView(kind:kind,image:m.data?.picture?.image)} else {Canvas {ctx,size in
                for v in [0.0,0.25,0.5,0.75,1.0] {
                    var line=Path()
                    if kind==1 {line.move(to:CGPoint(x:0,y:size.height*(1-v)));line.addLine(to:CGPoint(x:size.width,y:size.height*(1-v)))}
                    else {line.move(to:CGPoint(x:size.width*v,y:0));line.addLine(to:CGPoint(x:size.width*v,y:size.height))}
                    ctx.stroke(line,with:.color(.white.opacity(0.12)),lineWidth:0.5)
                }
                guard let d=m.data else {return}
                if kind==0 {
                    ctx.blendMode = .plusLighter
                    for (i,c) in [Color.red,.green,.blue].enumerated() {
                        var p=Path();p.move(to:CGPoint(x:0,y:size.height))
                        for (k,v) in d.histogram[i].enumerated() {p.addLine(to:CGPoint(x:size.width*Double(k)/Double(ScopeData.bins-1),y:size.height*(1-Double(v).squareRoot())))}
                        p.addLine(to:CGPoint(x:size.width,y:size.height));p.closeSubpath()
                        ctx.fill(p,with:.color(c.opacity(0.4)))
                        ctx.stroke(p,with:.color(c.opacity(0.8)),lineWidth:1)
                    }
                } else {
                    let w=size.width/Double(ScopeData.columns),h=size.height/Double(ScopeData.rows)
                    // Three brightness steps keep drawing cheap.
                    for (low,high,o) in [(0.02,0.2,0.3),(0.2,0.6,0.6),(0.6,2.0,1.0)] {
                        var p=Path()
                        for r in 0..<ScopeData.rows {for c in 0..<ScopeData.columns {
                            let v=Double(d.wave[r*ScopeData.columns+c])
                            if v>=low && v<high {p.addRect(CGRect(x:Double(c)*w,y:size.height-Double(r+1)*h,width:w,height:h))}
                        }}
                        ctx.fill(p,with:.color(Color.steelLight.opacity(o)))
                    }
                }
            }.frame(height:96).background(Color.black).clipShape(RoundedRectangle(cornerRadius:4)).overlay(RoundedRectangle(cornerRadius:4).stroke(Color.line,lineWidth:1))}
        }.onChange(of:kind){m.show(s,$0)}.onAppear{m.start(s,kind)}.onDisappear{m.stop()}
    }
}
struct WheelView:View {
    let title:String
    let wheel:Wheel
    let live:(Wheel)->Void
    let commit:(Wheel)->Void
    private let size=70.0
    var body:some View {
        VStack(spacing:4) {
            Text(title).font(.small)
            ZStack {
                Circle().fill(AngularGradient(colors:[.red,.magenta,.blue,.cyan,.green,.yellow,.red],center:.center)).opacity(0.5)
                Circle().fill(RadialGradient(colors:[Color(white:0.25),.clear],center:.center,startRadius:0,endRadius:size/2))
                Circle().stroke(Color.black,lineWidth:2)
                Circle().fill(Color.white).frame(width:8).offset(x:wheel.x*size/2,y:-wheel.y*size/2)
            }.frame(width:size,height:size).contentShape(Circle())
            .gesture(DragGesture(minimumDistance:1).onChanged{live(point($0.location))}.onEnded{commit(point($0.location))})
            .onTapGesture(count:2){var w=wheel;w.x=0;w.y=0;commit(w)}
            Fader(value:Binding(get:{wheel.level},set:{var w=wheel;w.level=$0;live(w)}),range:-1...1,centre:true){commit(wheel)}.frame(width:size)
            Text(String(format:"%+.2f",wheel.level)).font(.small.monospacedDigit()).foregroundColor(wheel.level==0 ? .faint:.copper)
        }.help(tr("Przeciągnij, aby zabarwić. Suwak zmienia jasność. Dwuklik zeruje barwę."))
    }
    private func point(_ p:CGPoint)->Wheel {
        var x=(p.x-size/2)/(size/2),y=(size/2-p.y)/(size/2)
        let r=(x*x+y*y).squareRoot()
        if r>1 {x/=r;y/=r}
        var w=wheel;w.x=x;w.y=y;return w
    }
}
extension Color {static let magenta=Color(red:1,green:0,blue:1)}
struct CurveView:View {
    let points:[Dot]
    let color:Color
    var kind:HueCurves.Kind?=nil       // a curve by hue, brightness or saturation, flat in the middle
    let live:([Dot])->Void
    let commit:([Dot])->Void
    @State private var held:Int?
    private var full:[Dot] {!points.isEmpty ? points:(kind.map{HueCurves.rest($0)} ?? [Dot(x:0,y:0),Dot(x:1,y:1)])}
    private var shades:[Color] {
        switch kind {
        case .hue,.vivid,.light:return (0...12).map{Color(hue:Double($0)/12,saturation:0.75,brightness:0.8)}
        case .byLight:return [.black,Color(white:0.85)]
        case .byVivid:return [Color(white:0.5),Color(hue:0.06,saturation:0.9,brightness:0.85)]
        case nil:return []
        }
    }
    var body:some View {
        GeometryReader {g in
            let w=g.size.width,h=g.size.height
            ZStack {
                if kind != nil {LinearGradient(colors:shades,startPoint:.leading,endPoint:.trailing).opacity(0.3);VStack(spacing:0){Spacer(minLength:0);LinearGradient(colors:shades,startPoint:.leading,endPoint:.trailing).frame(height:5)}}
                Canvas {ctx,size in
                    for v in [0.25,0.5,0.75] {
                        var l=Path()
                        l.move(to:CGPoint(x:size.width*v,y:0));l.addLine(to:CGPoint(x:size.width*v,y:size.height))
                        l.move(to:CGPoint(x:0,y:size.height*v));l.addLine(to:CGPoint(x:size.width,y:size.height*v))
                        ctx.stroke(l,with:.color(.white.opacity(0.12)),lineWidth:0.5)
                    }
                    let c=kind.map{HueCurves.line(full,$0)} ?? Curve(full);var p=Path()
                    for i in 0...80 {
                        let x=Double(i)/80,q=CGPoint(x:x*size.width,y:(1-c(x))*size.height)
                        if i==0 {p.move(to:q)} else {p.addLine(to:q)}
                    }
                    var soft=ctx;soft.addFilter(.shadow(color:color.opacity(0.8),radius:4))
                    soft.stroke(p,with:.color(color),lineWidth:1.5)
                    for d in full {
                        let q=CGPoint(x:d.x*Double(size.width)-4,y:(1-d.y)*Double(size.height)-4)
                        ctx.fill(Path(ellipseIn:CGRect(origin:q,size:CGSize(width:8,height:8))),with:.color(.white))
                    }
                }
            }.background(Color.black).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged{d in live(moved(d,w,h))}.onEnded{d in let p=moved(d,w,h);held=nil;commit(p)})
        }.frame(height:130)
    }
    // Press on empty space adds a point. Dragging a middle point out of the box removes it.
    private func moved(_ d:DragGesture.Value,_ w:Double,_ h:Double)->[Dot] {
        var p=full
        let x=min(1,max(0,d.location.x/w)),y=min(1,max(0,1-d.location.y/h))
        if held==nil {
            let sx=d.startLocation.x/w,sy=1-d.startLocation.y/h
            if let i=p.indices.min(by:{hypot(p[$0].x-sx,p[$0].y-sy)<hypot(p[$1].x-sx,p[$1].y-sy)}),hypot(p[i].x-sx,p[i].y-sy)<0.09 {held=i}
            else if p.count<16 {
                let i=p.firstIndex{$0.x>sx} ?? p.count
                if let kind {let n=HueCurves.adding(sx,sy,to:p,kind);p=n.0;held=n.1}
                else {p.insert(Dot(x:min(1,max(0,sx)),y:min(1,max(0,sy))),at:i);held=i}
            }
        }
        guard let i=held,p.indices.contains(i) else {return p}
        let ends=kind?.round != true && (i==0 || i==p.count-1)
        if !ends,d.location.y < -25 || d.location.y>h+25 {p.remove(at:i);held = -1;return p}
        p[i]=Dot(x:min(i+1<p.count ? p[i+1].x-0.01:1,max(i>0 ? p[i-1].x+0.01:0,x)),y:y)
        return p
    }
}
struct ColorPanel:View {
    @ObservedObject var s:Studio
    let clip:Clip
    @State private var log=false
    @State private var ten=false
    @State private var file:(stated:Bool,profile:Profile?)=(false,nil)     // what the recording says about itself
    @State private var openProfile=false
    @State private var channel=0
    @AppStorage("hueCurve") private var curve=HueCurves.Kind.vivid
    @AppStorage("colourFamily") private var family=5
    // The tools below change one grade: of the whole picture or of the chosen place.
    private var all:Grade {s.draft ?? s.side(clip)}
    private var m:Int? {s.activeMask.flatMap{s.side(clip).masks.indices.contains($0) ? $0:nil}}
    private var team:Team? {s.openTeam}
    private var saved:Grade {team?.grade ?? m.map{s.side(clip).masks[$0].grade} ?? s.side(clip)}
    private var g:Grade {team.map{s.teamDraft ?? $0.grade} ?? m.map{all.masks[$0].grade} ?? all}
    private func put(_ n:Grade)->Grade {guard let m else {return n};var o=all;o.masks[m].grade=n;return o}
    private func live(_ n:Grade){if team != nil {s.liveTeam(n)} else {s.live(put(n))}}
    private func commit(_ n:Grade){if let team {s.changeTeam(team.id){$0.grade=n}} else {s.grade(put(n))}}
    private var blank:Grade {var n=Grade();if m==nil,team==nil {let a=s.side(clip);n.masks=a.masks;n.order=a.order;n.flow=a.flow;n.exact=a.exact};return n}
    private let channels:[WritableKeyPath<Grade,[Dot]>]=[\.master,\.red,\.green,\.blue]
    private func dial(_ title:String,_ key:WritableKeyPath<Grade,Double>,_ range:ClosedRange<Double> = -1...1)->some View {
        Dial(title:title,value:saved[keyPath:key],range:range,format:{String(format:"%+.2f",$0)},live:{var n=g;n[keyPath:key]=$0;live(n)}){var n=g;n[keyPath:key]=$0;commit(n)}
    }
    private func wheel(_ title:String,_ key:WritableKeyPath<Grade,Wheel>)->some View {
        WheelView(title:title,wheel:g[keyPath:key],live:{var n=g;n[keyPath:key]=$0;live(n)}){var n=g;n[keyPath:key]=$0;commit(n)}
    }
    private func band(_ title:String,_ key:WritableKeyPath<Band,Double>)->some View {
        let i=min(7,max(0,family))
        func put(_ v:Double)->Grade {var n=g;n.bands=Bands.set(n.bands,i){$0[keyPath:key]=v};return n}
        return Dial(title:title,value:saved.bands.isEmpty ? 0:saved.bands[i][keyPath:key],range:-1...1,format:{String(format:"%+.2f",$0)},live:{live(put($0))}){commit(put($0))}
    }
    @ViewBuilder private var families:some View {
        let i=min(7,max(0,family))
        HStack {
            Heading(tr("Wybrane barwy"));Spacer()
            Button(tr("Zeruj")){var n=g;n.bands=Bands.set(n.bands,i){$0=Band()};commit(n)}.controlSize(.small).disabled(saved.bands.isEmpty || saved.bands[i]==Band())
        }
        HStack(spacing:0) {
            ForEach(0..<8,id:\.self){k in
                let changed = !g.bands.isEmpty && g.bands[k] != Band()
                Button{family=k} label:{
                    VStack(spacing:4) {
                        Circle().fill(Color(hue:Bands.centres[k]/360,saturation:0.72,brightness:0.85)).frame(width:20,height:20)
                            .overlay(Circle().stroke(k==i ? Color.ink:Color.black,lineWidth:k==i ? 2:1))
                        Circle().fill(changed ? Color.copper:Color.clear).frame(width:4,height:4)
                    }.frame(maxWidth:36).contentShape(Rectangle())
                }.buttonStyle(.plain).help(trName(Bands.names[k])).accessibilityLabel(trName(Bands.names[k])+(changed ? tr(", zmieniony"):"")).accessibilityAddTraits(k==i ? .isSelected:[])
            }
        }
        Text(trName(Bands.names[i])).font(.small).foregroundColor(.faint)
        Knobs {band(tr("Odcień"),\.hue);band(tr("Nasycenie"),\.saturation);band(tr("Jasność"),\.light)}.id(i)
    }
    private func percent(_ title:String,_ key:WritableKeyPath<Grade,Double>,_ range:ClosedRange<Double>,_ standard:Double)->some View {
        Dial(title:title,value:saved[keyPath:key],range:range,standard:standard,scale:100,format:Blur.percent,live:{var n=g;n[keyPath:key]=$0;live(n)}){var n=g;n[keyPath:key]=$0;commit(n)}
    }
    var body:some View {
        Sections {
            Block(line:false) {
                Text(clip.name).lineLimit(1).truncationMode(.middle)
                ScopesView(s:s)
                Segments($s.compare,[(GradeTable.Compare.graded,tr("Po")),(.original,tr("Przed")),(.split,tr("Pół na pół"))]).controlSize(.small).help(tr("Porównanie działa tylko w podglądzie. Eksport zawsze zawiera korekcję."))
                HStack(spacing:4) {
                    Button(tr("Kopiuj")){s.copied=clip}.disabled(team != nil).help(tr("Kopiuje całą korekcję ujęcia razem z miejscami i zmianą w czasie"))
                    Button(tr("Wklej")){if let c=s.copied {s.paste(c)}}.disabled(s.copied==nil || team != nil)
                    Button(tr("Wszędzie")){s.gradeAll(clip)}.disabled(team != nil).help(tr("Ustaw tę korekcję razem z miejscami we wszystkich ujęciach i przebitkach"))
                    Button(tr("Zeruj")){commit(blank)}.disabled(saved==blank).help(tr("Zeruje cały kadr albo korekcję wybranego miejsca. Miejsca zostają."))
                }.controlSize(.small)
            }
            Block {MatchTools(s:s,clip:clip)}
            if team==nil {Block {ColourPoints(s:s,clip:clip)}}
            Block {TileList(s:s,clip:clip)}
            if let m {
                Block {PlaceTools(s:s,clip:clip,i:m)}
                Block {whites;lights}.id("a"+side)
                colours
            } else if let team {
                Block {TeamTools(s:s,team:team)}
                switch s.teamTile {
                case .white:Block {title(.white);whites}.id("w"+side)
                case .light:Block {title(.light);lights}.id("a"+side)
                default:colours
                }
            } else {
                switch s.tile {
                case .source:Block {title(.source);profile};Block {brights};if clip.show==nil {Block {noise}.id("n"+side)}
                case .white:Block {title(.white);whites;picker}.id("w"+side)
                case .light:Block {title(.light);lights}.id("a"+side);Block {EvenTools(s:s,clip:clip)}
                case .colours:colours
                case .look:Block {title(.look);StyleTools(s:s,clip:clip)};Block {lut};Block {finish}
                }
                Block {SkyTools(s:s,clip:clip)}
            }
            Block {LookTools(s:s,clip:clip)}
            Block {
                HStack {Heading(tr("Filtry"));Segments($s.cpu,[(false,"Metal"),(true,"CPU")]).controlSize(.small)}
                Text(s.cpu ? tr("Filtry liczy procesor. Wybierz to przy błędach karty graficznej."):tr("Filtry liczy ")+s.device+".").font(.small).foregroundColor(.faint)
            }
        }.task(id:clip.path){openProfile=false;log=await Flat.looks(clip.path);let m=try? await MediaCache.shared.get(clip.path);ten=m?.ten ?? false;file=(m?.stated ?? false,m?.recorded)}.onChange(of:clip.id){_ in s.stop=0}.onAppear{s.mask=nil;s.onTeam=false;s.show(stop:0,stay:true);s.refreshLuts()}.onDisappear{s.mask=nil;s.reveal=false;s.picking=nil}
    }
    // Another mask or end shows other values, so no dial keeps an unfinished one.
    private var side:String {"\(m ?? -1) \(s.stop) \(team?.id.uuidString ?? "")"}
    private func title(_ t:Tile)->some View {
        HStack {
            Heading(trName(t.title));Spacer()
            Button(tr("Zeruj")){commit(saved.without(t))}.controlSize(.small).disabled(!saved.holds(t)).help(tr("Zeruje tylko ten kafelek"))
        }
    }
    private var whites:some View {
        Knobs {dial(tr("Temperatura"),\.temperature);dial(tr("Odcień"),\.tint)}
    }
    @ViewBuilder private var picker:some View {
        if s.picking == .white {
            HStack {Text(tr("Kliknij na podglądzie coś, co było szare lub białe.")).font(.small).foregroundColor(.copper).fixedSize(horizontal:false,vertical:true);Spacer();Button(tr("Anuluj")){s.picking=nil}.controlSize(.small)}
        } else {
            Button{s.pickWhite()} label:{Label(tr("Pipeta bieli"),systemImage:"eyedropper")}.controlSize(.small).disabled(!s.ready || !s.canPick(clip))
                .help(tr("Kliknij na podglądzie coś szarego lub białego, np. asfalt, chmurę albo beton. Zmora sama ustawi temperaturę i odcień."))
        }
    }
    @ViewBuilder private var brights:some View {
        Toggle(tr("Dokładne jasności"),isOn:Binding(get:{clip.grade.exact==true},set:{s.exact($0)})).font(.system(size:12)).disabled(!s.ready)
            .help(tr("Między kafelkami nie giną miejsca jaśniejsze od bieli i ciemniejsze od czerni"))
        Text(tr("Następny kafelek może odzyskać jasne niebo, które poprzedni za mocno rozjaśnił. Nie wróci to, czego kamera nie zapisała.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
    }
    @ViewBuilder private var noise:some View {
        HStack {
            Heading(tr("Odszumianie"));Spacer()
            Button(s.noising ? tr("Mierzę szum…"):tr("Dobierz")){s.fitNoise(clip)}.controlSize(.small).disabled(s.noising || !s.ready || clip.still).help(tr("Mierzy szum w trzech miejscach ujęcia i ustawia oba pokrętła"))
        }
        Knobs {
            percent(tr("Szum jasności"),\.quiet,0...1,0).help(tr("Usuwa ziarno. Zbyt duża wartość zabiera drobne szczegóły."))
            percent(tr("Plamy koloru"),\.quietColour,0...1,0).help(tr("Usuwa kolorowe plamki, najczęściej z cieni. Szczegóły zostają."))
        }
        Text(tr("Działa na nagranie przed całą korekcją i patrzy też na klatkę przed i po. Nagrania większe niż 1920 punktów podgląd odszumia po zmniejszeniu, a eksport w pełnym rozmiarze.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
    }
    private var lights:some View {
        Knobs {
            dial(tr("Ekspozycja"),\.exposure,-4...4)
            dial(tr("Kontrast"),\.contrast)
            dial(tr("Światła"),\.highlights)
            dial(tr("Cienie"),\.shadows)
            if m==nil,team==nil {percent(tr("Zamglenie"),\.haze,0...1,0).help(tr("Oczyszcza daleki plan z mgiełki. Działa na cały kadr."))}
        }
    }
    @ViewBuilder private var colours:some View {
        Block {
            if m==nil {title(.colours)}
            Knobs {dial(tr("Nasycenie"),\.saturation)}
        }.id("s"+side)
        Block {
            Heading(tr("Koła barw"))
            Knobs(least:78,most:104) {wheel(tr("Cienie"),\.lift);wheel(tr("Średnie"),\.gamma);wheel(tr("Światła"),\.gain)}
        }.id("b"+side)
        Block {families}.id("c"+side)
        Block {
            Heading(tr("Krzywe"))
            HStack {
                Segments($channel,[(0,"RGB"),(1,"R"),(2,"G"),(3,"B")]).controlSize(.small)
                Button(tr("Zeruj")){var n=g;n[keyPath:channels[channel]]=[];commit(n)}.controlSize(.small)
            }
            CurveView(points:g[keyPath:channels[channel]],color:[Color.white,.red,.green,.blue][channel],
                      live:{var n=g;n[keyPath:channels[channel]]=$0;live(n)}){var n=g;n[keyPath:channels[channel]]=$0;commit(n)}.id(channel)
            Text(tr("Kliknij, aby dodać punkt. Wyciągnij go poza ramkę, aby usunąć.")).font(.small).foregroundColor(.faint)
        }.id("d"+side)
        Block {hueCurves}.id("h"+side)
    }
    @ViewBuilder private var hueCurves:some View {
        let picking=s.picking == .curve(curve)
        HStack {
            Heading(tr("Krzywe barw"));Spacer()
            Button(tr("Zeruj")){var n=g;n.setHue(curve,[]);commit(n)}.controlSize(.small).disabled(saved.hueCurve(curve).isEmpty)
        }
        HStack {
            Menu(trName(curve.title)) {ForEach(HueCurves.Kind.allCases,id:\.self){k in Button(trName(k.title)+(g.hueCurve(k).isEmpty ? "":"  •")){if case .curve=s.picking {s.picking=nil};curve=k}}}
                .menuStyle(.borderlessButton).fixedSize().help(tr("Co wybiera kolor i co się w nim zmienia. Kropka oznacza krzywą, która już działa."))
            Spacer()
            Button{if picking {s.picking=nil} else {s.pause();s.picking = .curve(curve)}} label:{Label(picking ? tr("Anuluj"):tr("Pipeta"),systemImage:"eyedropper")}.controlSize(.small).disabled(!s.ready || !s.canPick(clip))
                .help(tr("Kliknij kolor na podglądzie. Na krzywej pojawi się jego punkt."))
        }
        CurveView(points:g.hueCurve(curve),color:.white,kind:curve,live:{var n=g;n.setHue(curve,$0);live(n)}){var n=g;n.setHue(curve,$0);commit(n)}.id(curve)
        Text(picking ? tr("Kliknij kolor na podglądzie."):hueHint).font(.small).foregroundColor(picking ? .copper:.faint).fixedSize(horizontal:false,vertical:true)
    }
    private var hueHint:String {
        switch curve {
        case .hue:return tr("W górę i w dół zmienia odcień, do 90° w każdą stronę. Szarości zostają.")
        case .vivid:return tr("W górę wzmacnia wybrany kolor, na samym dole robi z niego szarość.")
        case .light:return tr("W górę rozjaśnia wybrany kolor, w dół przyciemnia. Szarości zostają.")
        case .byLight:return tr("Od lewej cienie, po prawej światła. W górę więcej koloru, w dół mniej.")
        case .byVivid:return tr("Od lewej kolory blade, po prawej mocne. W górę więcej koloru, w dół mniej.")
        }
    }
    private var recording:String {saved.profile?.title ?? saved.inputLut.map{tr("Tabela ")+Luts.title($0)} ?? tr("brak")}
    private func set(_ p:Profile?,_ table:String?) {var n=saved;n.profile=p;n.inputLut=table;commit(n)}
    private var profileMenu:some View {
                Menu(recording) {
                    Button(tr("Brak")){set(nil,nil)}
                    ForEach(Profile.allCases,id:\.self){p in Button(p.title+(p==saved.profile ? "  ✓":"")){set(p,nil)}}
                    Divider()
                    ForEach(s.luts.items){i in Button(tr("Tabela ")+i.label+"  "+i.title+(i.path==saved.inputLut ? "  ✓":"")){
                        do {_=try Luts.shared.load(i.path);set(nil,i.path)} catch {s.alert=error.localizedDescription}
                    }}
                    Button(tr("Tabela od producenta…")){s.pickLut(maker:true)}
                }.menuStyle(.borderlessButton).font(.small).fixedSize().help(tr("Zamienia nagranie LOG na zwykły obraz, przed całą resztą korekcji"))
    }
    @ViewBuilder private var profile:some View {
        let on=saved.log,open=log || on || openProfile
        HStack {
            Button{openProfile.toggle()} label:{HStack(spacing:5){if !(log || on) {Image(systemName:open ? "chevron.down":"chevron.right").font(.system(size:9,weight:.semibold)).foregroundColor(.faint)};Heading(tr("Profil nagrania"))}.contentShape(Rectangle())}.buttonStyle(.plain).disabled(log || on)
            Spacer()
            if open {profileMenu
            } else if log {Text(tr("Wygląda na LOG")).font(.small).foregroundColor(.warn)}
        }.controlSize(.small)
        if open {
            Text(hint).font(.small).foregroundColor((!on && log) || wrong ? .warn:.faint).fixedSize(horizontal:false,vertical:true)
            if let p=file.profile,p != saved.profile {Button(tr("Użyj \(p.title)")){set(p,nil)}.controlSize(.small)}
            if on {
                HStack(spacing:4) {
                    Button(tr("Cały ten film")){s.readAlike(clip,picked:false)}.help(tr("Ten sam profil we wszystkich ujęciach z tego filmu. Korekcja zostaje."))
                    if s.chosenIds.count>1 {Button(tr("Zaznaczone")){s.readAlike(clip,picked:true)}.help(tr("Ten sam profil w zaznaczonych ujęciach. Korekcja zostaje."))}
                }.controlSize(.small)
            }
        }
    }
    // Another profile than the one written in the file.
    private var wrong:Bool {file.profile.map{p in saved.log && saved.profile != p} ?? false}
    private var hint:String {
        if let p=file.profile {
            if wrong {return tr("W pliku zapisano: \(p.title). Wybrany jest inny profil, więc kolory mogą być fałszywe.")}
            if !saved.log {return tr("W pliku zapisano: \(p.title).")}
        } else if file.stated,!saved.log {return tr("To nagranie LOG, ale Zmora nie zna tego rodzaju. Sprawdź w aplikacji, którą nagrywasz, czy był Apple Log 2.")}
        if saved.inputLut != nil {return tr("Tabela daje zwykły obraz. Ekspozycja nie odzyska świateł, które tabela obcięła.")}
        if saved.profile != nil {return tr("Ekspozycja i temperatura działają teraz na świetle, jak w aparacie.")}
        let how=tr("iPhone: sprawdź w aplikacji, którą nagrywasz, czy był Apple Log czy Apple Log 2. Dron z D-Log M: tabela od DJI dla tego modelu. D-Log bez M ma własny profil.")
        return (log ? tr("Wygląda na LOG, czyli szare nagranie do obróbki. "):(ten ? "":tr("To film 8-bitowy, więc raczej nie LOG. ")))+how
    }
    @ViewBuilder private var lut:some View {
        let label=saved.lut.flatMap{s.luts.label($0)}
        HStack {
            Heading("LUT")
            Menu(saved.lut.map{(label.map{$0+"  "} ?? "")+Luts.title($0)} ?? tr("brak")) {
                Button(tr("Brak")){var n=saved;n.lut=nil;n.lutAmount=1;commit(n)}
                ForEach(s.luts.items){i in
                    Button(i.label+"  "+i.title+(i.label==label ? "  ✓":"")){
                        do {_=try Luts.shared.load(i.path);var n=saved;if n.lut==nil {n.lutAmount=1};n.lut=i.path;commit(n)} catch {s.alert=error.localizedDescription}
                    }
                }
            }.menuStyle(.borderlessButton).font(.small).help(tr("Wczytane tabele kolorów. Asystent zna je po oznaczeniach L1, L2…, bez nazw."))
            Button(tr("Wczytaj .cube…")){s.pickLut()}
        }.controlSize(.small)
        if saved.lut != nil {Knobs {percent(tr("Siła LUT"),\.lutAmount,0...1,1)}.id(side)}
    }
    @ViewBuilder private var finish:some View {
        Heading(tr("Ostrość, winieta i ziarno"))
        Knobs {
            percent(tr("Wyostrzenie"),\.sharp,0...1,0)
            percent(tr("Winieta"),\.vignette,-1...1,0)
            percent(tr("Jasny środek"),\.vignetteSize,0...1,0.5).disabled(saved.vignette==0)
            percent(tr("Ziarno"),\.grain,0...1,0)
            percent(tr("Wielk. ziarna"),\.grainSize,0...1,0.3).disabled(saved.grain==0)
        }.id(side)
    }
}
