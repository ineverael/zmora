import SwiftUI
import PhotosUI
import AVFoundation
import Combine

// The line of the timeline, kept apart so that playing refreshes only the clock and not the whole screen.
@MainActor final class Playhead:ObservableObject {@Published var t = 0.0}

@MainActor final class Montage:ObservableObject {
    enum Panel {case frame,sound,music,colour,effects,speed,blur,join,steady,split,follow,erase,title,bars,beat,still}
    struct Working:Equatable {var name:String,part:Double}
    struct Loading:Equatable {var film:Int,of:Int,part:Double}
    let url:URL,fresh:Bool,stage = Stage(),head = Playhead()
    @Published private(set) var project:Project
    @Published private(set) var playing = false {didSet {if playing != oldValue {Lite.shared.hold("gra",playing)}}}
    @Published private(set) var loading:Loading?
    @Published private(set) var old:[Project] = []
    @Published private(set) var new:[Project] = []
    @Published var chosen:UUID?
    @Published var panel:Panel?
    @Published private(set) var working:Working?
    @Published var compare = GradeTable.Compare.graded {didSet {movie?.grades.compare = compare;redraw()}}
    @Published var problem:String?
    @Published var note:String?         // said over the film for a moment
    @Published var reel:Strand?           // a sound being cut into pieces
    @Published var listing = false      // all titles as a list
    let voice = Listener()
    @Published private(set) var hearing = false     // the phone listens to the film or to the user
    weak var strip:Strip?
    private var work:Task<Void,Never>?,fetch:Task<Void,Never>?,link:CADisplayLink?,edging:Task<Void,Never>?,edge:(id:UUID,clip:Clip,want:Double,ready:Bool)?
    var changed:(()->Void)?
    var touched:(()->Void)?        // a finger moves something on the timeline
    private(set) lazy var helper = Helper(self)
    func searched(_ v:Double?) {searching = v}
    var set:Bool {!stale && movie != nil}     // the film on the screen is the montage as it is now
    var away = false {didSet {if !away,broken {broken = false;rebuild()}}}
    private var broken = false
    private(set) var movie:Movie?;private var stale = false,redrawing = false
    // The title being written on the film. The field draws it then, so the film itself leaves it out.
    @Published var writing:UUID? {didSet {if writing != oldValue,!stale,let movie {movie.grades.set(drawn(project));redraw()}}}
    var typing:Bool {writing != nil}
    @Published var browsing:Bool        // the library is on the screen instead of the timeline
    private func drawn(_ p:Project)->Project {guard let id = writing else {return p};var n = p;n.titles.removeAll{$0.id==id};return n}
    @Published var beats:[String:Beats.Found] = [:]
    @Published var beating = Set<String>()
    @Published var tapping:[Double]?    // moments tapped so far, while the user is tapping
    @Published var unfolded = false     // effects lie one by one on the timeline, although there are many
    var spotted:Trick.Kind?,cameFrom:UUID?     // the effect whose settings are opened, and its piece on the timeline
    var pane = 0        // the field of a split screen touched on the timeline
    @Published var pointing:Pointing?   // a finger is to draw around something on the preview
    @Published private(set) var searching:Double?
    var hunt:Task<Void,Never>?
    let rubber = Rubber()
    var pps = 46.0      // how close the timeline is, kept while a panel covers it
    // Things worked out once from a recording. iOS may delete them, then they are made again.
    nonisolated static let workshop = SmoothStore(folder:URL.cachesDirectory.appendingPathComponent("Przygotowane"))

    init(url:URL,project:Project,fresh:Bool) {
        self.url = url;self.project = project;self.fresh = fresh;browsing = project.clips.isEmpty
        // A project with clips but an empty list of films: the list is taken from the clips.
        if project.sources?.isEmpty == true,!project.clips.isEmpty {
            self.project.sources = nil
            // As far as the clips reach: how long the whole film is, the project does not say.
            self.project.sources = self.project.library.map {c in Clip(path:c.path,start:0,end:max(c.end,project.clips.filter{$0.path==c.path}.map{$0.end}.max() ?? c.end))}
        }
        voice.$state.map{$0 != .none}.removeDuplicates().assign(to:&$hearing)
        rebuild();Task {await meetPhotos()}
        Lite.shared.serve(self.project)
        lighter = Lite.shared.$made.dropFirst().sink {[weak self] _ in Task {@MainActor in self?.lighten()}}
    }
    private var lighter:AnyCancellable?,lit:[String:URL] = [:],late = false
    // A light copy is ready, or they were switched on or off. A film being played is not disturbed.
    private func lighten() {
        guard !project.clips.isEmpty,Lite.map(project) != lit else {late = false;return}
        if playing || edge != nil {late = true} else {late = false;rebuild()}
    }
    var length:Double {project.length}
    var pick:Int? {chosen.flatMap{id in project.clips.firstIndex{$0.id==id}}}
    var song:Int? {chosen.flatMap{id in project.layers.firstIndex{$0.id==id}}}
    // The exact end has no picture, so the last frame is shown there.
    private func shown(_ t:Double)->Double {max(0,min(t,length-1/Double(project.fps)))}
    func close() {
        voice.stop()
        endTaps();panel = nil;pause();fetch?.cancel();work?.cancel();Task {await Kitchen.shared.stop()};edging?.cancel();hunt?.cancel();rubber.clear();link?.invalidate();link = nil
        stage.clear();Thumbs.shared.forget();lighter = nil;Lite.shared.serve(nil)
    }

    // MARK: changes
    func change(at t:Double? = nil,resume:Bool = false,_ f:(inout Project) throws->Void) {
        do {
            var p = project;try f(&p);try p.validate()
            guard p != project else {return}
            let was = playing
            pause();old.append(project);if old.count>80 {old.removeFirst()};new = []
            show(p,at:t ?? head.t)
            if was,resume {play()}
        } catch {problem = error.localizedDescription}
    }
    private func show(_ p:Project,at t:Double) {
        let same = !stale && movie != nil && p.sameCuts(project) && !p.clips.isEmpty
        // The movement of the camera has to be worked out, although the cuts stay the same.
        let calmer = p.steadying != project.steadying
        project = p;head.t = max(0,min(t,p.length))
        if let id = chosen,project.piece(id)==nil {chosen = nil;panel = nil}
        defer {changed?()}
        do {try p.save(url)} catch {problem = tr("Nie udało się zapisać projektu. ")+error.localizedDescription}
        Lite.shared.serve(p)
        // Colour and frame need no new film, only the same one drawn again.
        if same,!calmer {movie?.grades.set(drawn(p));redraw()} else {rebuild()}
    }
    // Shows a change under a moving finger, before it counts.
    func live(_ f:(inout Project)->Void) {
        guard !stale,let movie else {return}
        var p = project;f(&p);movie.grades.set(drawn(p));redraw()
    }
    // What lies in the library is not a part of the film, so nothing is built again and there is nothing to undo.
    func stock(_ f:(inout Project)->Void) {
        var p = project;p.sources = p.library;p.version = max(2,p.version);f(&p)
        guard p != project else {return}
        do {try p.validate();project = p;Lite.shared.serve(p);try p.save(url)} catch {problem = tr("Nie udało się zapisać projektu. ")+error.localizedDescription}
        changed?()
    }
    // A note is not a part of the film either.
    func remember(_ n:Next?) {
        guard n?.text != project.next?.text else {return}
        var p = project;p.next = n
        do {try p.save(url);project = p} catch {problem = tr("Nie udało się zapisać projektu. ")+error.localizedDescription}
    }
    // Parts of films go to the end of the timeline, in the given order.
    func lay(_ all:[Project.Part]) {
        guard !all.isEmpty else {return}
        change(at:length) {p in
            for x in all {let n = p.clips.filter{$0.still}.count;p.clips.append(moving(Clip(path:x.path,start:x.start,end:x.end),n,p.format))}
        }
        chosen = nil;panel = nil
    }
    private func redraw() {
        guard !redrawing else {return}
        redrawing = true
        Task {
            try? await Task.sleep(for:.milliseconds(35));redrawing = false
            if !stale,let movie {stage.redraw(movie.video)}
        }
    }
    func undo() {guard let p = old.popLast() else {return};pause();new.append(project);show(project.shelved(p),at:head.t)}
    func redo() {guard let p = new.popLast() else {return};pause();old.append(project);show(project.shelved(p),at:head.t)}
    private var round = 0
    private func rebuild() {
        work?.cancel()
        guard !project.clips.isEmpty else {stage.clear();stale = false;return}
        stale = true
        let p = project
        working = nil;round += 1;let mine = round
        work = Task {[weak self] in
            do {
                try await self?.put(p)
                // Smooth slow motion and quieter music under speech take a while, so the film is shown first without them.
                let made = try await Montage.prepare(p) {n,v in Task {@MainActor [weak self] in if let self,self.round==mine,!self.stale {self.working = Working(name:n,part:v)}}}
                guard !Task.isCancelled else {return}
                if made {try await self?.put(p)}
                self?.round += 1;self?.working = nil
            } catch is CancellationError {} catch {
                guard !Task.isCancelled,let self else {return}
                round += 1;working = nil
                // Off the screen the phone takes the encoder away. The work starts again after the return.
                if away {broken = true} else {stale = false;problem = error.localizedDescription}
            }
        }
    }
    private func put(_ p:Project) async throws {
        let light = Lite.map(p),m = try await Movie.make(p,proxies:light,preview:true,smooth:Montage.workshop);try Task.checkCancellation()
        m.grades.compare = compare
        try await stage.put(m.item()) {[weak self] in self.map{$0.shown($0.head.t)} ?? 0}
        try Task.checkCancellation()
        movie = m;stale = false;lit = light
        if p != project || writing != nil {m.grades.set(drawn(project));redraw()}
    }
    // Makes everything the montage still lacks. True when there was something to make.
    nonisolated static func prepare(_ p:Project,strict:Bool = false,_ tell:@escaping @Sendable (String,Double)->Void) async throws->Bool {
        let store = workshop,prep = PrepStore(folder:store.folder),clean = EraseStore(folder:store.folder)
        typealias Job = (id:AnyHashable,name:String,make:Kitchen.Make)
        func slow() async->[Job] {store.missing(await p.smoothNeeds(erased:clean)).map{n in (n,tr("Dorabiam klatki"),{v in if !store.missing([n]).isEmpty {_ = try await SmoothMaker.make(n,in:store,progress:v)}})}}
        var jobs:[Job] = [],any = false
        for n in prep.missing(await p.preps()) {jobs.append((n,n.kind.stage,{v in try await prep.make(n,progress:v)}))}
        for n in clean.missing(await p.eraseNeeds()) {
            // The background drawn by AI needs a model that only the Mac has.
            if n.all.contains(where:{$0.way == .drawn}) {if strict {throw Failure.message(tr("W jednym ujęciu tło dorysowuje AI. To działa tylko na Macu. Zmień sposób w „Usuń obiekt”."))};continue}
            jobs.append((AnyHashable(clean.url(n)),tr("Usuwam obiekt"),{v in _ = try await EraseMaker.make(n,in:clean,progress:v)}))
        }
        jobs += await slow()
        while !jobs.isEmpty {
            any = true
            // What is already being made goes first, so the text shows its real progress.
            if let now = await Kitchen.shared.running,let i = jobs.firstIndex(where:{$0.id==now}) {jobs.insert(jobs.remove(at:i),at:0)}
            let ids = Set(jobs.map{$0.id})
            for j in jobs {try await Kitchen.shared.run(j.id,among:ids,{tell(j.name,$0)},j.make)}
            // Slow motion of a shot waits until its objects are gone.
            let next = await slow();jobs = next.filter{!ids.contains($0.id)}
        }
        return any
    }

    // MARK: tools
    // Where the line stands inside the chosen shot, or inside any when none is chosen.
    func cuttable(_ t:Double)->Int? {
        guard let i = pick ?? project.index(at:t) else {return nil}
        let a = t-project.offset(i);return a>=0.05 && project.clips[i].length-a>=0.05 ? i:nil
    }
    func cut(_ how:Cut) {
        let t = head.t;guard let i = cuttable(t) else {return}
        change(at:how == .first ? project.offset(i):t) {try $0.cut(i,t,how)}
        if how == .split,chosen != nil,project.clips.indices.contains(i+1) {chosen = project.clips[i+1].id}
    }
    // The same three cuts for music and for pictures over the film.
    func layerCuttable(_ t:Double)->Bool {
        guard let k = song,project.layers[k].pane==nil else {return false}
        let a = t-project.origin(project.layers[k]);return a>=0.05 && project.layers[k].clip.length-a>=0.05
    }
    func cutLayer(_ how:Cut) {
        let t = head.t;guard layerCuttable(t),let id = chosen,let k = song else {return}
        change {try $0.cutLayer(id,t,how)}
        // The new part lies right after the old one.
        if how == .split,project.layers.indices.contains(k+1),project.layers[k].id==id {chosen = project.layers[k+1].id}
    }
    func remove() {
        if let id = chosen,pick==nil {chosen = nil;panel = nil;change {$0.drop(id)};return}
        guard let i = pick else {return}
        let t = project.offset(i);chosen = nil
        change(at:t) {$0.removeClip(i)}
    }
    func double() {
        guard let i = pick else {return}
        var c = project.clips[i];c.id = UUID();c.join = nil
        change(at:project.offset(i+1)) {$0.clips.insert(c,at:i+1)}
        chosen = c.id
    }
    func move(_ i:Int,to n:Int) {
        guard project.clips.indices.contains(i),project.clips.indices.contains(n),n != i else {return}
        var p = project;p.move(i,to:n)
        change(at:p.offset(n)) {$0.move(i,to:n)}
        chosen = project.clips[n].id
    }
    func choose(_ id:UUID?) {
        endTaps();pause();writing = nil;chosen = id;panel = nil;cameFrom = nil;pointing = nil;rubber.clear()
        // Tools work at the line, so it goes to the shot that was touched.
        if let i = pick {
            let a = project.offset(i),b = a+project.clips[i].length
            if head.t<a || head.t>=b {go(head.t<a ? a:max(a,b-1/Double(project.fps)))}
        } else if let id,let s = project.piece(id),project.layers.allSatisfy({$0.id != id || $0.kind == .video}),head.t<s.from || head.t>=s.to {go(min(s.from+min(0.3,(s.to-s.from)/2),s.to))}
    }

    // The tool works on the chosen shot, or on the one under the line.
    func open(_ p:Panel) {
        endTaps()
        if ![.music,.title,.bars,.beat].contains(p),pick==nil {guard let i = project.index(at:head.t) else {return};chosen = project.clips[i].id}
        pause();panel = p
        // The preview has to show what is being set.
        if p != .beat,let id = chosen,let s = project.piece(id) {
            let last = max(s.from,s.to-1/Double(project.fps))
            if p == .title {let a = min(s.from+0.5,(s.from+s.to)/2);if head.t<a || head.t>s.to-0.4 {go(a)}}
            else if p != .music,p != .bars,head.t<s.from || head.t>last {go(head.t<s.from ? s.from:last)}
        }
    }
    func closePanel() {endTaps();writing = nil;panel = nil;pointing = nil;rubber.clear();if compare != .graded {compare = .graded}
        if let id = cameFrom {cameFrom = nil;if project.trickBar(id) != nil {chosen = id}}
    }
    // One change of the chosen shot, or of the whole film.
    func edit(all:Bool = false,resume:Bool = true,_ f:(inout Clip)->Void) {
        guard let i = pick else {return}
        change(resume:resume) {p in for k in p.clips.indices where all || k==i {f(&p.clips[k])};if !all {p.agreeTricks(i,project)}}
    }
    func liveEdit(_ f:(inout Clip)->Void) {guard let i = pick else {return};let was = project;live {f(&$0.clips[i]);$0.agreeTricks(i,was)}}
    func pace(_ f:(inout Project,Int) throws->Void) {
        guard let i = pick else {return}
        var p = project;guard (try? f(&p,i)) != nil else {return}
        let a = p.offset(i),b = a+p.clips[i].length-1/Double(p.fps)
        change(at:max(a,min(b,head.t)),resume:true) {try f(&$0,i)}
    }
    func editSong(_ f:(inout Layer)->Void) {guard let k = song else {return};change(resume:true) {f(&$0.layers[k])}}
    func addSong(_ url:URL,replacing:Bool,guide:Bool = false) async {
        do {
            let c = try await Movie.probeSound(url)
            var id:UUID?
            change(at:head.t) {p in
                p.addMusicSource(c)
                if replacing,let k = p.layers.firstIndex(where:{$0.id==chosen}) {
                    // A song put in place of a recording belongs to the film again.
                    if Picked.recorded(p.layers[k].clip.path) {p.layers[k].guide = false}
                    var n = p.layers[k].clip;n.path = c.path;n.start = c.start;n.end = c.end
                    p.layers[k].clip = n;p.layers[k].limit = c.end;id = p.layers[k].id
                } else {
                    let first = !p.layers.contains{$0.kind == .audio}
                    id = try p.addMusic(c,at:first ? 0:head.t)
                    if let k = p.layers.firstIndex(where:{$0.id==id}) {p.layers[k].clip.volume = 0.7;p.layers[k].clip.fadeOut = 1.5}
                }
                if guide,let k = p.layers.firstIndex(where:{$0.id==id}) {p.layers[k].guide = true}
            }
            if let id {chosen = id;panel = guide ? .beat:.music}
        } catch {problem = error.localizedDescription}
    }
    // A short sound has its strongest moment at the line, an even one begins there.
    func addSound(_ s:Bank.Sound) {
        let t = head.t;var id:UUID?
        change(at:t) {p in id = try p.addSound(s,at:t)}
        if let id {chosen = id;panel = .music}
    }
    // Sound from a film in Photos.
    func addSong(_ item:PhotosPickerItem,replacing:Bool) {sound(item) {[weak self] u in await self?.addSong(u,replacing:replacing)}}
    func sound(_ item:PhotosPickerItem,_ got:@escaping (URL) async->Void) {
        guard loading==nil else {return}
        pause();loading = Loading(film:1,of:1,part:0)
        fetch = Task {[weak self] in
            do {
                let u = try await item.film {v in Task {@MainActor [weak self] in self?.loading?.part = v}}
                self?.loading = nil;await got(u)
            } catch {self?.loading = nil;if !Task.isCancelled {self?.problem = error.localizedDescription}}
        }
    }
    // One film from Photos for a part of the screen.
    func film(_ item:PhotosPickerItem,_ got:@escaping (Clip)->Void) {
        guard loading==nil else {return}
        pause();loading = Loading(film:1,of:1,part:0)
        fetch = Task {[weak self] in
            do {
                let u = try await item.film {v in Task {@MainActor [weak self] in self?.loading?.part = v}}
                let c = try await Movie.probe(u);self?.loading = nil;got(c)
            } catch {self?.loading = nil;if !Task.isCancelled {self?.problem = error.localizedDescription}}
        }
    }
    // Sound from the Files app. It is copied, because later Zmora has no right to the original.
    func addSong(file:URL,replacing:Bool) {
        Task {if let to = await copied(file) {await addSong(to,replacing:replacing)}}
    }
    func copied(_ file:URL) async->URL? {
            do {
                return try await Task.detached {
                    let open = file.startAccessingSecurityScopedResource();defer {if open {file.stopAccessingSecurityScopedResource()}}
                    let to = Shelf.films.appendingPathComponent(Picked.name(file));try FileManager.default.copyItem(at:file,to:to);return to
                }.value
            } catch {problem = error.localizedDescription;return nil}
    }

    func accept(_ p:Proposal) {change(at:min(head.t,p.result.length)) {let note = $0.next;$0 = Project.remembering(p);$0.next = note}}

    // MARK: moving and playing
    func scrub(_ t:Double,exact:Bool) {
        let n = max(0,min(t,length));if n==head.t,!exact {return}
        head.t = n;stage.seek(shown(n),exact:exact)
    }
    func go(_ t:Double) {scrub(t,exact:true);strip?.follow(animated:true)}
    func toggle() {playing ? pause():play()}
    func play() {
        guard !project.clips.isEmpty,loading==nil,!playing else {return}
        playing = true
        Task {
            // An edit made a moment ago has to be seen first.
            for _ in 0..<500 where stale && playing {try? await Task.sleep(for:.milliseconds(10))}
            guard playing,!stale,let p = stage.player else {playing = false;return}
            if head.t>=length-0.05 {head.t = 0}
            await p.seek(to:time(shown(head.t)),toleranceBefore:.zero,toleranceAfter:.zero)
            guard playing else {return}
            stage.play()
            let l = CADisplayLink(target:Beat{[weak self] in self?.tick()},selector:#selector(Beat.go));l.add(to:.main,forMode:.common)
            link?.invalidate();link = l
        }
    }
    func pause() {
        guard playing else {return}
        playing = false;link?.invalidate();link = nil;stage.pause()
        if late {lighten()}
    }
    private func tick() {
        head.t = min(length,stage.seconds);strip?.follow(animated:false)
        // The end, a call, or headphones taken off.
        if stage.still {
            pause();if length-head.t<0.1 {head.t = length;stage.seek(shown(length),exact:true)};strip?.follow(animated:false)
        }
    }

    // MARK: dragging an edge
    // The shot alone, as long as its recording, goes to the preview, so every frame under the finger can be shown.
    func edgeBegan(_ i:Int) {
        pause();work?.cancel();edging?.cancel()
        var p = Project(clips:[project.clips[i]]);p.sources = project.library;p.format = project.format;p.fps = project.fps
        p.clips[0].join = nil
        try? p.trim(0,.start,by:-360000/20);try? p.trim(0,.end,by:360000/20)
        let c = p.clips[0];edge = (c.id,c,project.clips[i].start,false)
        edging = Task {[weak self] in
            guard let self else {return}
            guard let m = try? await Movie.make(p,proxies:Lite.map(p),preview:true),!Task.isCancelled else {return}
            try? await stage.put(m.item()) {[weak self] in self?.edgeSpot ?? 0}
            if !Task.isCancelled {edge?.ready = true;stage.seek(edgeSpot,exact:false)}
        }
    }
    private var edgeSpot:Double {edge.map{max(0,min($0.clip.moment(of:$0.want),$0.clip.length-1/Double(project.fps)))} ?? 0}
    func edgeMoved(_ c:Clip,_ e:Edge) {
        edge?.want = e == .start ? c.start:c.end-1/Double(project.fps)*c.speedEnd
        if edge?.ready==true {stage.seek(edgeSpot,exact:false)}
    }
    func edgeEnded(_ i:Int,_ e:Edge,_ delta:Double) {
        edging?.cancel();edge = nil
        let before = project
        if abs(delta)>0.0001 {
            var p = project;try? p.trim(i,e,by:delta)
            change(at:e == .start ? p.offset(i):p.offset(i+1)-1/Double(p.fps)) {try $0.trim(i,e,by:delta)}
        }
        // Nothing changed, but the preview still holds the single shot.
        if project==before {rebuild()}
    }

    // MARK: films from Photos
    func add(_ items:[PhotosPickerItem],living:Bool = false) {
        guard !items.isEmpty,loading==nil else {return}
        pause();loading = Loading(film:1,of:items.count,part:0)
        fetch = Task {[weak self] in
            guard let self else {return}
            var got:[Clip] = [],lost = 0,why = ""
            for (n,item) in items.enumerated() {
                loading = Loading(film:n+1,of:items.count,part:0)
                do {
                    let u:URL
                    if !item.isPhoto {u = try await item.film {v in Task {@MainActor [weak self] in if self?.loading?.film==n+1 {self?.loading?.part = v}}}}
                    else if living,item.isLive,let l = try? await item.living() {u = l} else {u = try await item.photo()}
                    do {let c = try await Movie.probe(u);if c.still {await Still.meet(c.path)};got.append(c)} catch {try? FileManager.default.removeItem(at:u);throw error}
                } catch {if Task.isCancelled {break};lost += 1;why = error.localizedDescription}
            }
            loading = nil
            // Whatever was stopped halfway leaves no copies behind.
            if Task.isCancelled {for c in got {try? FileManager.default.removeItem(atPath:c.path)};return}
            if !got.isEmpty {stock {p in for c in got {p.addSource(c)}};came = got[0].path}
            if lost>0 {problem = tr("Nie udało się dodać: ")+Say.count(lost,"plik","pliki","plików")+". "+why}
        }
    }
    @Published var cooked:[UUID:Recipe] = [:]    // films made from presets, by their first shot
    @Published var recooking = false
    @Published var came:String?         // the first of the films just added
    func stopLoading() {fetch?.cancel()}
}
// A display link holds its target strongly, so it holds this and not the montage.
final class Beat:NSObject {
    let f:@MainActor ()->Void
    init(_ f:@escaping @MainActor ()->Void) {self.f = f}
    @objc @MainActor func go() {f()}
}

// Makes one file at a time. Whoever needs a file that is being made waits for it, and another edit does not start it again.
private actor Kitchen {
    typealias Make = @Sendable (@escaping (Double)->Void) async throws->Void
    static let shared = Kitchen()
    private final class Job {
        let id:AnyHashable;var task:Task<Void,Never>?,part = 0.0,over = false,problem:Error?
        init(_ id:AnyHashable) {self.id = id}
    }
    private var job:Job?
    var running:AnyHashable? {job?.id}
    func run(_ id:AnyHashable,among all:Set<AnyHashable>,_ tell:@Sendable (Double)->Void,_ make:@escaping Make) async throws {
        while let j = job,j.id != id {
            if !all.contains(j.id) {j.task?.cancel()}
            tell(0);try await Task.sleep(for:.milliseconds(150))
        }
        try Task.checkCancellation()
        let j:Job
        if let now = job {j = now} else {
            j = Job(id);job = j
            j.task = Task.detached(priority:.userInitiated) {
                do {try await make {v in Task {await Kitchen.shared.heard(id,v)}};await Kitchen.shared.end(id,nil)} catch {await Kitchen.shared.end(id,error)}
            }
        }
        while !j.over {tell(j.part);try await Task.sleep(for:.milliseconds(150))}
        if let e = j.problem {throw e}
    }
    private func heard(_ id:AnyHashable,_ v:Double) {if let j = job,j.id==id {j.part = max(j.part,v)}}
    private func end(_ id:AnyHashable,_ e:Error?) {if let j = job,j.id==id {j.problem = e;j.over = true;job = nil}}
    func stop() {job?.task?.cancel()}
}
