import SwiftUI

// Fetching and removing the model that tells distance.
@MainActor final class DepthDesk:ObservableObject {
    @Published var getting:Double?
    @Published var ready=false
    var fetch:Task<Void,Never>?
}
extension Studio {
    var depthPackage:DepthPackage {DepthPackage(folder:storage.app.appendingPathComponent("Modele/Glebia"))}
    func readyDepth() {DepthShelf.shared.folder=depthPackage.folder;if depths.ready != depthPackage.ready {depths.ready=depthPackage.ready}}
    // Only ever called by the user's click.
    func getDepth() {
        guard depths.getting==nil else {return}
        depths.getting=0;let m=depthPackage
        depths.fetch=Task {
            do {let work=Task.detached{try await m.get(progress:{x in Task {@MainActor in if self.depths.getting != nil {self.depths.getting=x}}})}
                try await withTaskCancellationHandler{try await work.value} onCancel:{work.cancel()};note=tr("Model AI jest gotowy.")}
            catch is CancellationError {note=tr("Przerwano pobieranie modelu.")} catch {alert=error.localizedDescription}
            depths.getting=nil;readyDepth();if depths.ready {makeSmooth(again:true)}
        }
    }
    func dropDepth() {
        guard depths.getting==nil else {return}
        do {if depthPackage.ready {try FileManager.default.trashItem(at:depthPackage.folder,resultingItemURL:nil)}} catch {alert=error.localizedDescription}
        DepthShelf.shared.keep(nil);readyDepth()
    }
    // The start of a clip on the timeline.
    func origin(of c:Clip)->Double {project.clips.firstIndex{$0.id==c.id}.map{project.offset($0)} ?? project.layers.first{$0.clip.id==c.id}.map{project.origin($0)} ?? 0}
    // The recorded moment of the frame on the screen.
    func moment(_ c:Clip)->Double {
        let f=Double(project.fps),t=((position*f+0.01).rounded(.down)/f-origin(of:c))
        return min(c.end-0.01,max(c.start,c.source(at:min(c.length,max(0,t)))))
    }
    // From the picture on the screen to the recorded one, which may shake, and back.
    func recorded(_ c:Clip,_ p:CGPoint,back:Bool)->CGPoint {
        guard let m=movie,let step=(m.video.instructions as? [Step])?.last(where:{$0.timeRange.start<=time(position)}),let q=step.pictures.last(where:{$0.clip==c.id}) else {return p}
        return m.grades.calmed(c.id,p,at:moment(c),part:part(of:c),q.size,q.transform,back:back)
    }
    // Pieces of clicks at the frame on the screen.
    func clicksNow(_ c:Clip,_ a:Area)->Quest.Click? {let t=moment(c),near=0.5/Double(project.fps);return (a.clicks ?? []).min{abs($0.t-t)<abs($1.t-t)}.flatMap{abs($0.t-t)<near ? $0:nil}}
    // A click on the preview: a new point, or a point taken away. Places are parts of the recorded picture.
    func touch(_ i:Int,_ k:Int,_ p:CGPoint,inside:Bool,taking:Int?) {
        guard let c=target else {return}
        var g=side(c);guard g.masks.indices.contains(i),g.masks[i].areas.indices.contains(k),g.masks[i].areas[k].kind == .object else {return}
        var all=g.masks[i].areas[k].clicks ?? [];let here=clicksNow(c,g.masks[i].areas[k]),at=here.flatMap{h in all.firstIndex{$0.t==h.t}}
        if let taking {
            guard let at,all[at].touches.indices.contains(taking) else {return}
            all[at].touches.remove(at:taking);if !all[at].touches.contains(where:{$0.inside}) {all.remove(at:at)}
        } else {
            let new=ObjectFinder.Touch(x:min(1,max(0,p.x)),y:min(1,max(0,p.y)),inside:inside)
            if let at {
                guard all[at].touches.count<Quest.touches else {note=tr("W jednej klatce może być najwyżej \(Quest.touches) kliknięć.");return}
                all[at].touches.append(new)
            } else {
                guard inside else {note=tr("Najpierw kliknij w tej klatce sam obiekt, potem to, co trzeba odjąć.");return}
                guard all.count<Quest.clicks else {note=tr("Obiekt można kliknąć najwyżej w \(Quest.clicks) klatkach.");return}
                all.append(Quest.Click(t:moment(c),touches:[new]));all.sort{$0.t<$1.t}
            }
        }
        g.masks[i].areas[k].clicks=all.isEmpty ? nil:all;smoothProblem=nil;grade(g)
    }
}
// Settings of a shape found in every frame.
struct FoundTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    let area:Area
    let set:((inout Area)->Void)->Void
    @State private var lost:Double?
    private func hint(_ t:String)->Text {Text(t).font(.small).foregroundColor(.faint)}
    private var state:String {"\(area.quest?.hashValue ?? 0) \(clip.start) \(clip.end) \(s.smoothing==nil)"}
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            if clip.show != nil {hint(tr("W grupie zdjęć tego miejsca nie da się znaleźć. Użyj owalu albo barwy.")).foregroundColor(.warn)}
            else {
                switch area.kind {
                case .object:object
                case .sky:hint(tr("Zmora szuka nieba w każdej klatce. Sprawdź wynik włączając „Pokaż wybrane miejsce”: gładka, jasna ściana albo śnieg mogą zostać wzięte za niebo. Wtedy odejmij je owalem."))
                case .depth:DepthTools(s:s,d:s.depths,area:area,set:set)
                default:EmptyView()
                }
                if let q=area.quest {
                    WorkLine(s:s,stage:q.kind.stage)
                    if q.kind != .depth || s.depths.ready {hint(tr("Praca trwa w tle, a wynik zostaje na dysku. Do tego czasu podgląd pokazuje miejsce tylko w gotowych klatkach, a eksport poczeka na resztę."))}
                }
            }
        }.fixedSize(horizontal:false,vertical:true)
    }
    @ViewBuilder private var object:some View {
        let all=area.clicks ?? [],here=s.clicksNow(clip,area)
        if !s.canPick(clip) {hint(tr("Kliknięcia działają, gdy ujęcie jest na podglądzie i nie jest obrócone ani odbite w kadrze.")).foregroundColor(.warn)}
        Segments($s.taking,[(false,tr("＋ Obiekt")),(true,tr("− Odejmij"))]).controlSize(.small)
            .help(tr("Co robi kliknięcie na podglądzie. Z klawiszem ⌥ działa na odwrót."))
        hint(all.isEmpty ? tr("Zatrzymaj film tam, gdzie obiekt dobrze widać, i kliknij go na podglądzie."):tr("Wielobarwny obiekt kliknij w każdym kolorze. Kliknij punkt, aby go usunąć.")).foregroundColor(all.isEmpty ? .copper:.faint)
        if !all.isEmpty {
            HStack(spacing:8) {
                hint(tr("Kliknięte klatki: \(all.count)"));Spacer()
                Menu(tr("Przejdź do kliknięcia")) {
                    ForEach(Array(all.enumerated()),id:\.offset){_,x in Button(clock(clip.moment(of:min(clip.end,max(clip.start,x.t))))+(x.t<clip.start || x.t>clip.end ? tr("  poza ujęciem"):"")){go(x.t)}}
                }.menuStyle(.borderlessButton).font(.small).fixedSize()
                Button(tr("Wyczyść")){set{$0.clicks=nil}}.controlSize(.small).help(tr("Usuwa wszystkie kliknięcia tego obiektu"))
            }
            if let l=lost {
                Text(tr("Obiekt zgubiony od ")+clock(clip.moment(of:max(clip.start,l)))+tr(" ujęcia. Przejdź tam i kliknij go jeszcze raz, gdy znów go widać.")).font(.small).foregroundColor(.warn)
                Button(tr("Pokaż to miejsce")){go(l)}.controlSize(.small)
            } else if here==nil {hint(tr("Gdy maska ucieka, zatrzymaj film w tym miejscu i kliknij obiekt ponownie. Zmora poprawi wszystko, co jest dalej."))}
        }
        Color.clear.frame(height:0).task(id:state) {
            guard let q=area.quest else {lost=nil;return}
            let c=clip,f=s.project.fps
            let l=await Task.detached{FoundShelf.shared.lost(FoundStore.needs(q,c,f))}.value
            if !Task.isCancelled {lost=l.flatMap{$0<c.end-0.05 ? $0:nil}}
        }
    }
    private func go(_ t:Double) {s.pause();s.seek(s.origin(of:clip)+clip.moment(of:min(clip.end-0.02,max(clip.start,t)))+0.001)}
}
struct DepthTools:View {
    @ObservedObject var s:Studio
    @ObservedObject var d:DepthDesk
    let area:Area
    let set:((inout Area)->Void)->Void
    private static var parts:[(DepthBand,String)] {[(DepthBand(from:0,to:0.35),tr("Daleko")),(DepthBand(from:0.35,to:0.65),tr("Środek")),(DepthBand(from:0.65,to:1),tr("Blisko"))]}
    private func dial(_ title:String,_ key:WritableKeyPath<DepthBand,Double>,_ standard:Double)->some View {
        func change(_ v:Double)->(inout Area)->Void {{a in
            guard var b=a.band else {return}
            b[keyPath:key]=v;if key == \.from {b.to=max(b.to,v)};if key == \.to {b.from=min(b.from,v)};a.band=b
        }}
        return Dial(title:title,value:(area.band ?? DepthBand())[keyPath:key],range:0...1,standard:standard,scale:100,format:{Blur.percent($0)}){v in set(change(v))}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:4) {ForEach(Self.parts,id:\.1){b,name in Button(name){set{var n=b;n.soft=$0.band?.soft ?? n.soft;$0.band=n}}.controlSize(.small)}}
            Knobs {dial(tr("Najdalej"),\.from,0);dial(tr("Najbliżej"),\.to,0.4);dial(tr("Miękkość"),\.soft,0.15)}
            Text(tr("0% to najdalsze miejsce kadru, 100% najbliższe. Odległość ocenia model AI, więc w lustrach, szybach i wodzie bywa zła.")).font(.small).foregroundColor(.faint)
            if !d.ready {DepthLoad(s:s,d:d)}
        }.fixedSize(horizontal:false,vertical:true).onAppear{s.readyDepth()}
    }
}
struct DepthLoad:View {
    @ObservedObject var s:Studio
    @ObservedObject var d:DepthDesk
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            Text(tr("Głębia wymaga modelu AI")).font(.system(size:12,weight:.semibold))
            Text(tr("Model \(DepthPackage.title), ")+StorageSheet.size(s.depthPackage.bytes)+tr(", licencja \(DepthPackage.license), autorzy: ")+trName(DepthPackage.author)+tr(". Pobiera się z huggingface.co dopiero po kliknięciu. Potem działa na tym Macu bez internetu, a filmy nigdzie nie wychodzą.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
            if let x=d.getting {HStack {ProgressView(value:x).tint(.copper);Text("\(Int(x*100))%").font(.small).monospacedDigit();Button(tr("Przerwij")){d.fetch?.cancel()}.controlSize(.small)}}
            else {VStack(alignment:.leading,spacing:6) {Button(tr("Pobierz model")){s.getDepth()};Link(tr("Strona modelu"),destination:URL(string:DepthPackage.page)!).font(.small)}.controlSize(.small)}
        }.frame(maxWidth:.infinity,alignment:.leading).plate()
    }
}
// Clicks on the thing itself, drawn where it is seen now.
struct ClickOverlay:View {
    @ObservedObject var s:Studio
    var body:some View {
        if s.ready,!s.playing,!s.pointing,s.picking==nil,s.sketching==nil,let i=s.activeMask,let c=s.target,let place=s.place(of:c) {
            let g=s.side(c)
            if g.masks.indices.contains(i),case let k=g.masks[i].areas.indices.contains(s.shape) ? s.shape:0,g.masks[i].areas[k].kind == .object {
                GeometryReader {room in
                    let r=MaskOverlay.picture(s,place,room.size),dots=(s.clicksNow(c,g.masks[i].areas[k])?.touches ?? []).map{t->(CGPoint,Bool) in
                        let p=s.recorded(c,CGPoint(x:t.x,y:t.y),back:false);return (CGPoint(x:r.minX+p.x*r.width,y:r.minY+p.y*r.height),t.inside)
                    }
                    Canvas {ctx,_ in
                        for (p,inside) in dots {
                            MaskOverlay.dot(ctx,p,round:true,tone:inside ? .copper:.white,7)
                            var line=Path();line.move(to:CGPoint(x:p.x-3.5,y:p.y));line.addLine(to:CGPoint(x:p.x+3.5,y:p.y))
                            if inside {line.move(to:CGPoint(x:p.x,y:p.y-3.5));line.addLine(to:CGPoint(x:p.x,y:p.y+3.5))}
                            ctx.stroke(line,with:.color(.black),lineWidth:1.5)
                        }
                    }.contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded{t in
                        let p=t.location,near=dots.indices.min{hypot(dots[$0].0.x-p.x,dots[$0].0.y-p.y)<hypot(dots[$1].0.x-p.x,dots[$1].0.y-p.y)}
                        if let near,hypot(dots[near].0.x-p.x,dots[near].0.y-p.y)<10 {s.touch(i,k,.zero,inside:true,taking:near);return}
                        let x=(p.x-r.minX)/r.width,y=(p.y-r.minY)/r.height
                        guard (0...1).contains(x),(0...1).contains(y) else {s.note=tr("Tu nie ma obrazu. Kliknij w innym miejscu.");return}
                        s.touch(i,k,s.recorded(c,CGPoint(x:x,y:y),back:true),inside:s.taking==NSEvent.modifierFlags.contains(.option),taking:nil)
                    }).accessibilityLabel(tr("Kliknij obiekt na podglądzie"))
                }.clipped()
            }
        }
    }
}
