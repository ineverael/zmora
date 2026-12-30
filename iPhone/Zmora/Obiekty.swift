import SwiftUI
import AVFoundation

// Why a finger draws on the preview.
enum Pointing:Equatable {case follow,erase,again(UUID)}

extension Montage {
    // The line inside a shot, 0...1 of its length.
    func part(of c:Clip)->Double {
        let a = project.clips.firstIndex{$0.id==c.id}.map{project.offset($0)} ?? 0
        return c.length>0 ? min(1,max(0,(head.t-a)/c.length)):0
    }
    // Where the whole picture of a shot lies, in parts of the film's frame.
    func place(of c:Clip)->CGRect? {
        let t = time(head.t),size = project.format.size
        guard let all = movie?.video.instructions as? [Step],let step = all.last(where:{$0.timeRange.start<=t}),let shown = step.pictures.last(where:{$0.clip==c.id}) else {return nil}
        let slot = project.slot(c.id),up = CGRect(origin:.zero,size:shown.size).applying(shown.transform)
        let moving = c.frameFollows ? movie?.grades.framing(c.id,part(of:c),CGSize(width:abs(up.width),height:abs(up.height)),slot.size):nil
        let r = Renderer.place(shown,CGRect(origin:.zero,size:slot.size),moving ?? c.framing(slot.key,at:part(of:c))).offsetBy(dx:slot.rect.minX,dy:slot.rect.minY)
        return CGRect(x:r.minX/size.width,y:r.minY/size.height,width:r.width/size.width,height:r.height/size.height)
    }
    fileprivate func source(_ c:Clip)->Double {min(c.end-0.02,max(c.start,c.source(at:part(of:c)*c.length)))}

    // MARK: following
    func follow(_ box:CGRect) {
        guard let i = pick,searching==nil else {return}
        let c = project.clips[i],at = source(c),here = c.drift(part(of:c)*c.length)
        pointing = nil;searched(0)
        hunt = Task {
            defer {searched(nil)}
            do {
                let m = try await MediaCache.shared.get(c.path),low = max(m.range.start.seconds,c.start-0.5),high = min(m.range.end.seconds,c.end+0.5)
                let work = Task.detached(priority:.userInitiated) {[weak self] in try await Tracker.follow(c.path,in:low...high,from:at,box:box) {x in Task {@MainActor [weak self] in if let self,let s = self.searching {self.searched(max(s,x))}}}}
                let t = try await withTaskCancellationHandler {try await work.value} onCancel:{work.cancel()}
                guard let k = project.clips.firstIndex(where:{$0.id==c.id && $0.path==c.path}) else {return}
                change {p in
                    if p.clips[k].spotFollows {p.clips[k].rushX = min(1,max(0,p.clips[k].rushX+here.x));p.clips[k].rushY = min(1,max(0,p.clips[k].rushY+here.y))}
                    func hold(_ g:inout Grade) {for n in g.masks.indices where g.masks[n].follow==true {g.masks[n] = Follow.back(g.masks[n],(-here.x,-here.y,1/here.size));g.masks[n].follow = true}}
                    if p.clips[k].trail != nil {hold(&p.clips[k].grade);if p.clips[k].gradeEnd != nil {hold(&p.clips[k].gradeEnd!)}}
                    p.clips[k].trail = t;p.clips[k].frameFollows = true;p.clips[k].ends = [:]
                }
            } catch {if !(error is CancellationError),!Task.isCancelled {problem = error.localizedDescription}}
        }
    }
    func followPerson() {
        guard let i = pick,searching==nil else {return}
        let c = project.clips[i],at = source(c);searched(0)
        hunt = Task {
            let b = try? await Tracker.person(c.path,at:at);searched(nil)
            guard !Task.isCancelled,chosen==c.id else {return}
            if let b {follow(b)} else {problem = tr("Nie widać tu osoby. Przesuń kreskę albo zaznacz obiekt palcem.")}
        }
    }
    // The user has drawn around something.
    func drew(_ box:CGRect) {
        guard let i = pick,let p = pointing else {return}
        let c = project.clips[i]
        switch p {
        case .follow:follow(box)
        case .erase:
            pointing = nil;rubber.at = source(c);rubber.clip = c.id
            rubber.draft = Erase(x:box.midX,y:box.midY,width:min(1,max(0.005,box.width)),height:min(1,max(0.005,box.height)),round:rubber.draft?.round ?? true)
        case .again(let id):
            pointing = nil;guard var e = c.erased.first(where:{$0.id==id}) else {return}
            let at = source(c),low = max(0,e.known.upperBound-0.06)
            guard at>low else {problem = tr("Ustaw kreskę po chwili, w której obiekt się zgubił, i zaznacz go tam.");return}
            rubber.run("Śledzę obiekt",self) {[self] tell in
                try e.rejoin(try await trail(c,box,at,from:low,tell),box)
                change {p in if let k = p.clips.firstIndex(where:{$0.id==c.id}),let n = p.clips[k].erased.firstIndex(where:{$0.id==id}) {p.clips[k].erased[n] = e}}
            }
        }
    }
    fileprivate func trail(_ c:Clip,_ b:CGRect,_ at:Double,from low:Double? = nil,_ tell:@escaping @Sendable (Double)->Void) async throws->Trail {
        let m = try await MediaCache.shared.get(c.path),a = low ?? max(m.range.start.seconds,c.start-EraseMaker.spare),z = min(m.range.end.seconds,c.end+EraseMaker.spare)
        let work = Task.detached(priority:.userInitiated) {try await Tracker.follow(c.path,in:a...z,from:at,box:Erase.wide(b),progress:tell)}
        return try await withTaskCancellationHandler {try await work.value} onCancel:{work.cancel()}
    }

    // MARK: removing
    func tryErase(_ way:Erase.Way? = nil) {
        guard let i = pick,var e = rubber.draft,project.clips[i].id==rubber.clip else {return}
        let c = project.clips[i],moving = rubber.moving,at = rubber.at,folder = Rubber.folder
        if let t = rubber.trial {e.trail = t.erase.trail;try? FileManager.default.removeItem(at:t.file);rubber.trial = nil}
        if !moving {e.trail = nil}
        if let way {e.way = way};e.fromX = 0;e.fromY = 0
        rubber.run("Śledzę obiekt",self) {[self] tell in
            var from = 0.0
            if moving,e.trail==nil {
                e.trail = try await trail(c,CGRect(x:e.x-e.width/2,y:e.y-e.height/2,width:e.width,height:e.height),at) {tell($0*0.4)}
                rubber.draft?.trail = e.trail;from = 0.4
            }
            rubber.stage = tr("Robię próbę");let all = c.erased+[e],start = from
            let work = Task.detached(priority:.userInitiated) {try await EraseMaker.trial(c.path,c.start,c.end,all,all.count-1,at:at,choose:way==nil,into:folder) {tell(start+(1-start)*$0)}}
            let t = try await withTaskCancellationHandler {try await work.value} onCancel:{work.cancel()}
            guard chosen==c.id,!Task.isCancelled else {try? FileManager.default.removeItem(at:t.file);return}
            rubber.draft = t.erase;rubber.trial = t
        }
    }
    func acceptErase() {
        guard let t = rubber.trial,let i = pick,project.clips[i].id==rubber.clip else {return}
        let e = t.erase;rubber.clear();edit(resume:false) {$0.erased.append(e)}
    }
    func erased(_ id:UUID,_ f:(inout Erase)->Void) {edit {c in if let k = c.erased.firstIndex(where:{$0.id==id}) {f(&c.erased[k])}}}
}
// Work on one object that is to disappear: drawn, tried, and then kept or not.
@MainActor final class Rubber:ObservableObject {
    @Published var draft:Erase?
    @Published var moving = true
    @Published var part:Double?
    @Published var stage = ""
    @Published var trial:EraseMaker.Trial?
    var clip:UUID?,at = 0.0
    private var task:Task<Void,Never>?,turn = 0
    nonisolated static let folder = URL.temporaryDirectory.appendingPathComponent("Proby")
    func stop() {task?.cancel();task = nil;part = nil}
    func clear() {
        guard draft != nil || part != nil || trial != nil else {return}
        stop();if let t = trial {try? FileManager.default.removeItem(at:t.file)};trial = nil;draft = nil;clip = nil;moving = true
    }
    func run(_ name:String,_ m:Montage,_ work:@escaping (@escaping @Sendable (Double)->Void) async throws->Void) {
        stop();turn += 1;let mine = turn;stage = name;part = 0
        task = Task {[weak m] in
            do {try await work {x in Task {@MainActor [weak self] in if let self,self.turn==mine,let p = self.part {self.part = max(p,min(1,x))}}}}
            catch {if !(error is CancellationError),!Task.isCancelled {m?.problem = error.localizedDescription}}
            if turn==mine {part = nil}
        }
    }
}

// Lies over the preview while something is being pointed at, or while its place is shown.
struct MarkTouch:View {
    @ObservedObject var m:Montage
    @ObservedObject var r:Rubber
    @ObservedObject var head:Playhead
    @State private var drawn:CGRect?
    var body:some View {
        if !m.playing,m.set,let i = m.pick,let place = m.place(of:m.project.clips[i]) {
            let c = m.project.clips[i]
            GeometryReader {g in
                let size = m.project.format.size,k = min(g.size.width/size.width,g.size.height/size.height),fw = k*size.width,fh = k*size.height
                let film = CGRect(x:(g.size.width-fw)/2,y:(g.size.height-fh)/2,width:fw,height:fh)
                let whole = CGRect(x:film.minX+place.minX*fw,y:film.minY+place.minY*fh,width:place.width*fw,height:place.height*fh)
                if m.pointing != nil {
                    ZStack {
                        Color.black.opacity(0.3)
                        if let b = drawn {ring(m.pointing == .follow ? false:r.draft?.round ?? true).frame(width:b.width,height:b.height).position(x:b.midX,y:b.midY)}
                        else {Text(tr("Obrysuj obiekt palcem")).font(.headline).padding(.horizontal,16).padding(.vertical,10).background(Shade.veil(0.7),in:Capsule())}
                    }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:2).onChanged {drawn = box($0.startLocation,$0.location,film)}.onEnded {d in
                        let b = box(d.startLocation,d.location,film);drawn = nil
                        let p = CGRect(x:(b.minX-whole.minX)/whole.width,y:(b.minY-whole.minY)/whole.height,width:b.width/whole.width,height:b.height/whole.height).intersection(CGRect(x:0,y:0,width:1,height:1))
                        if p.isNull || p.width<0.015 || p.height<0.015 {m.problem = tr("Zaznaczenie jest za małe. Przeciągnij palcem przez cały obiekt.");return}
                        m.drew(p)
                    }).accessibilityLabel(tr("Zaznacz obiekt"))
                } else if m.panel == .erase,let e = r.draft,r.clip==c.id {
                    ring(e.round).frame(width:max(4,e.width*whole.width),height:max(4,e.height*whole.height)).position(x:whole.minX+e.x*whole.width,y:whole.minY+e.y*whole.height).allowsHitTesting(false)
                } else if m.panel == .follow,let t = c.trail {
                    let p = t.at(c.source(at:m.part(of:c)*c.length))
                    Rectangle().stroke(Shade.copper,style:StrokeStyle(lineWidth:2,dash:[6,4])).frame(width:max(4,t.width*p.size*whole.width),height:max(4,t.height*p.size*whole.height)).position(x:whole.minX+p.x*whole.width,y:whole.minY+p.y*whole.height).allowsHitTesting(false)
                }
            }.clipped()
        }
    }
    private func box(_ a:CGPoint,_ b:CGPoint,_ film:CGRect)->CGRect {let r = CGRect(x:min(a.x,b.x),y:min(a.y,b.y),width:abs(a.x-b.x),height:abs(a.y-b.y)).intersection(film);return r.isNull ? .zero:r}
    @ViewBuilder private func ring(_ round:Bool)->some View {
        if round {Ellipse().fill(Shade.copper.opacity(0.22)).overlay(Ellipse().stroke(Shade.copper,lineWidth:2))}
        else {Rectangle().fill(Shade.copper.opacity(0.22)).overlay(Rectangle().stroke(Shade.copper,lineWidth:2))}
    }
}
// The panel covers the timeline, so the moment is found here.
struct Moment:View {
    @ObservedObject var m:Montage
    @ObservedObject var head:Playhead
    let clip:Clip
    var body:some View {
        if let s = m.project.piece(clip.id) {
            let last = max(0.001,s.to-s.from-1/Double(m.project.fps)),now = min(max(0,head.t-s.from),last)
            HStack(spacing:12) {
                Text(tr("Chwila")).font(.subheadline).frame(width:92,alignment:.leading)
                Slider(value:Binding(get:{now},set:{m.pause();m.scrub(s.from+$0,exact:true)}),in:0...last) {if !$0 {m.go(head.t)}}.tint(Shade.copper).accessibilityLabel(tr("Chwila"))
                Text(seconds(now)).font(.subheadline.monospacedDigit()).foregroundStyle(Shade.faint).frame(width:52,alignment:.trailing)
            }.frame(height:38)
        }
    }
}
struct FollowPanel:View {
    @ObservedObject var m:Montage
    let clip:Clip
    @State private var picture = CGSize.zero
    // Something of the picture has to lie outside the frame, or it has nowhere to move.
    private var room:Bool {
        guard picture.width>0 else {return true}
        let f = m.project.format.size,r = clip.framing(m.project.format).place(picture,f)
        return r.width>f.width*1.01 || r.height>f.height*1.01
    }
    var body:some View {
        if let x = m.searching {
            Text(tr("Śledzę obiekt, ")+percent(x)).font(.subheadline.monospacedDigit());ProgressView(value:x)
            Text(tr("Zostań w Zmorze do końca.")).font(.footnote).foregroundStyle(Shade.faint)
            Button(tr("Przerwij")) {m.hunt?.cancel()}.buttonStyle(Key(height:32))
        } else if m.pointing != nil {
            Text(tr("Obrysuj obiekt na podglądzie, ciasno wokół niego.")).font(.subheadline)
            Button(tr("Anuluj")) {m.pointing = nil}.buttonStyle(Key(height:32))
        } else {
            Moment(m:m,head:m.head,clip:clip)
            HStack(spacing:8) {
                Button(tr("Na osobę")) {m.followPerson()}.buttonStyle(Key(height:32))
                Button(tr("Zaznacz palcem")) {m.pointing = .follow}.buttonStyle(Key(height:32))
            }.disabled(!m.set)
            if let t = clip.trail {
                Switch(name:"Kadr jedzie za obiektem",hint:nil,on:clip.frameFollows) {on in m.edit {$0.frameFollows = on;if on {$0.ends = [:]}}}
                if clip.frameFollows,!room {
                    Text(tr("Obraz nie ma zapasu, więc kadr nie może się ruszyć.")).font(.footnote).foregroundStyle(Shade.copper)
                    Button(tr("Powiększ kadr")) {let f = m.project.format;m.edit {var n = $0.framing(f);n.fit = .fill;n.zoom = max(1.3,n.zoom);$0.setFraming(n,f)}}.buttonStyle(Key(height:32))
                }
                if let l = t.lost,l<clip.end-0.1 {Text(tr("Obiekt widać do ")+seconds(clip.moment(of:max(clip.start,l)))+tr(" ujęcia. Dalej kadr stoi.")).font(.footnote).foregroundStyle(Shade.copper)}
                Button(tr("Usuń śledzenie")) {m.edit {$0.stopTracking()}}.buttonStyle(Key(height:32))
            }
        }
        Color.clear.frame(height:0).task(id:clip.path) {picture = (try? await MediaCache.shared.get(clip.path).upright) ?? .zero}
    }
}
struct ErasePanel:View {
    @ObservedObject var m:Montage
    @ObservedObject var r:Rubber
    let clip:Clip
    var body:some View {
        Group {
            if let x = r.part {
                Text(trName(r.stage)+", "+percent(x)).font(.subheadline.monospacedDigit());ProgressView(value:x)
                Text(tr("Zostań w Zmorze do końca.")).font(.footnote).foregroundStyle(Shade.faint)
                Button(tr("Przerwij")) {r.stop()}.buttonStyle(Key(height:32))
            } else if m.pointing != nil {
                Text(tr("Obrysuj obiekt na podglądzie razem z jego cieniem.")).font(.subheadline)
                Button(tr("Anuluj")) {m.pointing = nil}.buttonStyle(Key(height:32))
            } else if let e = r.draft {
                Choice(all:[(true,"Owal"),(false,"Prostokąt")],now:e.round) {r.draft?.round = $0}
                Choice(all:[(true,"Rusza się"),(false,"Stoi w miejscu")],now:r.moving) {r.moving = $0;r.draft?.trail = nil}
                Button(tr("Pokaż próbę")) {m.tryErase()}.buttonStyle(Key(main:true,height:32)).disabled(!m.set)
                HStack(spacing:8) {
                    Button(tr("Obrysuj od nowa")) {m.pointing = .erase}.buttonStyle(Key(height:32))
                    Button(tr("Anuluj")) {r.clear()}.buttonStyle(Key(height:32))
                }
            } else {
                Moment(m:m,head:m.head,clip:clip)
                Button(clip.erased.isEmpty ? tr("Zaznacz obiekt"):tr("Zaznacz następny")) {m.pointing = .erase}.buttonStyle(Key(main:clip.erased.isEmpty,height:38)).disabled(!m.set || clip.erased.count>=Erase.most)
                ForEach(Array(clip.erased.enumerated()),id:\.element.id) {n,e in
                    VStack(alignment:.leading,spacing:8) {
                        HStack {
                            Text(tr("Usunięty obiekt \(n+1)")).font(.subheadline.weight(.semibold));Spacer()
                            Button(tr("Przywróć")) {m.edit {$0.erased.removeAll{$0.id==e.id}}}.foregroundStyle(Shade.copper).frame(minWidth:76,minHeight:44)
                        }
                        Choice(all:[(Erase.Way.past,"Tło"),(.patch,"Łatka")],now:e.way) {w in m.erased(e.id) {$0.way = w;$0.fromX = 0;$0.fromY = 0}}
                        Dial(name:"Brzeg",value:e.soft,range:0...1,usual:0.15,text:percent) {v in m.erased(e.id) {$0.soft = v}}
                        Dial(name:"Zapas",value:e.grow,range:0...1,usual:0.1,text:percent) {v in m.erased(e.id) {$0.grow = v}}
                        if let l = Project.lost(e,clip) {
                            Text(tr("Obiekt widać do ")+seconds(clip.moment(of:max(clip.start,l)))+tr(" ujęcia. Dalej zostaje w obrazie.")).font(.footnote).foregroundStyle(Shade.copper)
                            Button(tr("Wskaż ponownie")) {m.pointing = .again(e.id)}.buttonStyle(Key(height:32))
                        }
                    }.padding(12).background(Shade.card,in:RoundedRectangle(cornerRadius:12))
                }
            }
        }
        .fullScreenCover(isPresented:Binding(get:{r.trial != nil},set:{_ in})) {if let t = r.trial {TrialView(m:m,r:r,t:t)}}
    }
}
// Two seconds with the object and without it.
private struct TrialView:View {
    @ObservedObject var m:Montage
    @ObservedObject var r:Rubber
    let t:EraseMaker.Trial
    @State private var after = true
    @State private var movies:[Movie] = []
    @State private var stage = Stage()
    @State private var beat:Task<Void,Never>?
    @State private var problem:String?
    var body:some View {
        VStack(spacing:12) {
            ZStack {Text(tr("Próba")).font(.headline);HStack {Sign("xmark","Wróć") {close()};Spacer()}}.frame(height:52)
            ZStack {Around();StageView(stage:stage);if movies.isEmpty {ProgressView()}}
            VStack(alignment:.leading,spacing:12) {
                Choice(all:[(false,"Przed"),(true,"Po")],now:after) {v in after = v;Task {await show()}}
                Text(t.verdict.text.replacingOccurrences(of:"przyciąć ujęcie, zmienić kadr albo przykryć je przebitką",with:"przyciąć ujęcie albo zmienić kadr")).font(.subheadline).foregroundStyle(t.verdict.good ? Shade.ink:Shade.copper).fixedSize(horizontal:false,vertical:true)
                if t.lost != nil {Text(tr("Dalej obiekt się gubi. Potem wskażesz go jeszcze raz.")).font(.footnote).foregroundStyle(Shade.copper)}
                HStack(spacing:8) {
                    Button(t.erase.way == .past ? tr("Spróbuj łatki"):tr("Spróbuj tła")) {stage.pause();m.tryErase(t.erase.way == .past ? .patch:.past)}.buttonStyle(Key())
                    Button(tr("Usuń obiekt")) {stage.pause();m.acceptErase()}.buttonStyle(Key(main:true))
                }
            }.padding(.horizontal,16).padding(.bottom,12)
        }
        .foregroundStyle(Shade.ink).background(Shade.ground.ignoresSafeArea()).problem($problem)
        .task(id:t.file) {
            do {
                guard let i = m.pick else {return}
                var c = m.project.clips[i];let end = try await Media.read(t.file).range.end.seconds
                c.start = t.from;c.end = min(t.to,end);c.steadyPace(1,1);c.spots = [:];c.smooth = false;c.steady = 0;c.wind = 0;c.erased = [];c.join = nil;c.fadeIn = 0;c.fadeOut = 0;c.muted = true
                var a = Project();a.format = m.project.format;a.fps = m.project.fps;var b = a;a.clips = [c];c.path = t.file.path;b.clips = [c]
                movies = [try await Movie.make(a,preview:true),try await Movie.make(b,preview:true)];await show()
            } catch {if !(error is CancellationError) {problem = error.localizedDescription}}
        }
        // It plays over and over, because a still picture hides most faults.
        .onAppear {beat = Task {while !Task.isCancelled {try? await Task.sleep(for:.milliseconds(120));if !movies.isEmpty,stage.still {stage.seek(0,exact:true);stage.play()}}}}
        .onDisappear {beat?.cancel();stage.pause();stage.clear()}
    }
    private func show() async {
        guard movies.count==2 else {return}
        let at = stage.seconds;stage.pause();try? await stage.put(movies[after ? 1:0].item()) {at};stage.play()
    }
    private func close() {stage.pause();try? FileManager.default.removeItem(at:t.file);r.trial = nil}
}
