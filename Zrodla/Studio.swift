import SwiftUI
import AVKit
import UniformTypeIdentifiers
import Metal

@MainActor final class Studio:ObservableObject {
    @Published var project = Project() {didSet{assistant.projectChanged()}}
    let assistant = AssistantLink()
    let eraser = EraseDesk()
    let depths = DepthDesk()
    @Published var taking=false      // a click on an object takes a part away from it
    @Published var index = 0 {didSet{if index != oldValue,!playing {frameEnd=false}}}
    @Published var position = 0.0
    @Published var playing = false
    @Published var busy = false
    @Published var ready = false
    @Published var alert:String?
    @Published var note = tr("Zaimportuj filmy, aby zacząć montaż.")
    @Published var scopeMode = 0
    @Published var rangeStart = 0.0
    @Published var rangeEnd = 0.0
    @Published var showingScope = false
    static var unnamed:String {tr("Nowy montaż")}
    var title:String {project.name ?? Studio.unnamed}
    @Published var beatsOn = false
    @Published var beats:[String:Beats.Found] = [:]
    @Published var measuring:Set<String> = []
    // Steps of the same montage take the new name too, so undo never brings the old one back.
    func rename(_ raw:String) {
        let text=Proposal.text(raw,120),old=project.name,new=text.isEmpty ? nil:text
        guard new != old else {return}
        func named(_ p:Project)->Project {var n=p;if p.name==old {n.name=new};return n}
        project.name=new;undo=undo.map(named);redo=redo.map(named);saveBackup()
    }
    // Going back may reach a project opened before. Every step knows which one it belongs to, so a note never lands in another project.
    private var page=UUID(),undoPages:[UUID]=[],redoPages:[UUID]=[]
    // What the user is writing in the note right now.
    var noteDraft:String?
    // Like the name: steps of the same montage take the new memory too, so undo never brings an old note back.
    func remember(_ f:(inout Project)->Void) {
        var p=project;f(&p);let new=p.memory
        guard new != project.memory else {return}
        for i in undo.indices where i<undoPages.count && undoPages[i]==page {undo[i].memory=new}
        for i in redo.indices where i<redoPages.count && redoPages[i]==page {redo[i].memory=new}
        project.memory=new;saveBackup()
    }
    func keepNote() {
        guard let t=noteDraft else {return}
        noteDraft=nil
        if t.count<=Memory.length {remember{$0.write(note:t)}} else {noteDraft=t}
    }
    // From here on it is another project.
    private func turnPage() {page=UUID();noteDraft=nil;deliveryKept=nil;assistant.leave()}
    @Published var undo:[Project] = []
    @Published var redo:[Project] = []
    // Selected overlay or sound. Nothing selected means the clip under index.
    @Published var layer:UUID? {didSet{if layer != nil {caption=nil};if layer != oldValue {frameEnd=false}}}
    // More than one item chosen with ⌘ or ⇧. Empty means the ordinary choice of one.
    @Published var picked:Set<UUID>=[]
    @Published var clipboard:Project.Piece?
    // Said again after the preview is ready, which writes its own note.
    var replaced:String?
    enum Setup:Int,Identifiable {case new,old;var id:Int {rawValue}}
    @Published var setup:Setup?
    // Selected title. The clip under it stays chosen, but Delete and the inspector work on the title.
    @Published var caption:UUID?
    var writing:UUID?
    var glance:Task<Void,Never>?
    func show(_ p:Project) {movie?.grades.set(p);redraw()}
    var chosen:Layer? {layer.flatMap{id in project.layers.first{$0.id==id}}}
    var target:Clip? {chosen?.clip ?? current}
    let sourceViewer = SourceViewer()
    let player = AVPlayer()
    private(set) var movie:Movie?
    private var started = false
    @Published var missing:[String] = []
    @Published var showingProxy = false
    @Published var showingPhotos = false
    @Published var showingSplit = false
    @Published var splitLayout=Pane.Layout.columns2
    @Published var splitPicks:[Int:SplitPick]=[:]
    @Published var splitBase:UUID?
    @Published var splitTakes=true
    @Published var showingExport = false
    // Films composed from presets, by their first clip. Forgotten when the program ends.
    @Published var showingPresets = false
    @Published var savingPreset = false
    @Published var recooking = false
    var cooked:[UUID:Recipe] = [:]
    // The user's own songs and the sounds of the program.
    @Published var showingSongs = false
    @Published var savingTunes:Set<String> = []
    var tunes:Tunes {let home=recovery.deletingLastPathComponent();return Tunes(folder:home.appendingPathComponent("Utwory"),loans:home.appendingPathComponent("Muzyka"))}
    @Published var showingStorage = false
    @Published var exporting:Double?
    // Export settings from a proposal were accepted when the montage was in 4K, or was not. They stay until that changes.
    var deliveryKept:Bool?
    @Published var delivery = Studio.savedDelivery() {didSet{UserDefaults.standard.set(try? JSONEncoder().encode(delivery),forKey:"delivery")}}
    @Published var exportToPhotos = UserDefaults.standard.bool(forKey:"exportToPhotos") {didSet{UserDefaults.standard.set(exportToPhotos,forKey:"exportToPhotos")}}
    @Published var exportGuide = UserDefaults.standard.bool(forKey:"exportGuide") {didSet{UserDefaults.standard.set(exportGuide,forKey:"exportGuide")}}
    var exportStarted:Date?
    var exportTask:Task<Void,Never>?
    var storageModel:StorageModel?
    var storage:Storage {
        Storage(app:recovery.deletingLastPathComponent(),proxies:proxies.folder,photos:UserDefaults.standard.string(forKey:"photosFolder").map{URL(fileURLWithPath:$0)} ?? Storage.home("Zdjęcia",in:FileManager.default.urls(for:.moviesDirectory,in:.userDomainMask)[0]))
    }
    // The place of the chosen clip on screen.
    var slot:Slot {Slot(format:project.format,pane:chosen?.pane)}
    // Colour under a moving slider, not yet in history.
    @Published var draft:Grade? {didSet{if draft==nil,teamDraft != nil {teamDraft=nil}}}
    // The clip whose colour was copied.
    @Published var copied:Clip?
    // The shared correction of a group: is it open, its colour under a moving dial, and its open tile.
    @Published var onTeam=false {didSet{if onTeam,picking == .white {picking=nil}}}
    @Published var teamDraft:Grade?
    @Published var teamTile=Tile.white
    // The clip that others are matched to, and what came of it.
    @Published var modelClip:UUID?
    @Published var matched:String?
    // Which look of a clip with changing colour the tools edit: 0 is the beginning, then its points and the end.
    @Published var stop=0
    @Published private(set) var luts=LutShelf()
    lazy var styles=StyleShelf(recovery.deletingLastPathComponent().appendingPathComponent("Style")) {willSet{objectWillChange.send()}}
    lazy var presets=PresetShelf(recovery.deletingLastPathComponent().appendingPathComponent("Presety")) {willSet{objectWillChange.send()}}
    func refreshLuts() {
        var known=UserDefaults.standard.stringArray(forKey:"lutOrder") ?? []
        let was=known,used=Set((project.clips+project.layers.map{$0.clip}).flatMap{[$0.grade.lut,$0.grade.inputLut,$0.worn?.style.grade.lut].compactMap{$0}}).sorted()
        let new=LutShelf(folder:recovery.deletingLastPathComponent().appendingPathComponent("LUT"),used:used,known:&known)
        if known != was {UserDefaults.standard.set(known,forKey:"lutOrder")}
        if new.items != luts.items {luts=new}
    }
    // Chosen mask of the target. Nothing means the whole picture.
    @Published var mask:Int? {didSet{if mask != nil,onTeam {onTeam=false};if mask != oldValue {corner=nil;mending=nil}}}
    @Published var corner:Int?      // the chosen point of a drawn shape
    @Published var sketching:Sketch? // a shape whose points are being put on the preview
    @Published var mending:Mending? // a shape being put back on its object
    @Published var shape=0 {didSet{if shape != oldValue {corner=nil;mending=nil}}}          // the shape of that place whose settings are open
    @Published var tile=Tile.light  // the open tile of the whole picture
    @Published var reveal=false     // the chosen place alone in colour
    @Published var picking:Picking? // waiting for a click on a colour
    @Published var noising=false         // noise is being measured
    var activeMask:Int? {mask.flatMap{i in (draft ?? target?.grade)?.masks.indices.contains(i) == true ? i:nil}}
    // The target's picture inside the preview, in parts of the frame. Nothing when another picture is on screen.
    func place(of c:Clip)->CGRect? {
        let t=time(position),size=project.format.size
        guard let all=movie?.video.instructions as? [Step],let step=all.last(where:{$0.timeRange.start<=t}),let shown=step.pictures.last(where:{$0.clip==c.id}) else {return nil}
        let slot=project.slot(c.id),upright=CGRect(origin:.zero,size:shown.size).applying(shown.transform)
        let moving=c.frameFollows ? movie?.grades.framing(c.id,part(of:c),CGSize(width:abs(upright.width),height:abs(upright.height)),slot.size):nil
        let r=Renderer.place(shown,CGRect(origin:.zero,size:slot.size),moving ?? draftFraming.map{framed(c,$0,slot)}.map{$0.framing(slot.key,at:part(of:c))} ?? c.framing(slot.key,at:part(of:c))).offsetBy(dx:slot.rect.minX,dy:slot.rect.minY)
        let v=movie?.grades.flat==c.id ? Placing():(draftPlacing ?? c.placing(slot))
        // On a turned picture a straight frame would lie in a wrong place.
        guard v.turn==0,!v.mirror,c.show==nil else {return nil}
        let mid=CGPoint(x:slot.rect.midX,y:slot.rect.midY),q=CGRect(x:mid.x+(r.minX-mid.x)*v.scale+v.x*slot.size.width,y:mid.y+(r.minY-mid.y)*v.scale+v.y*slot.size.height,width:r.width*v.scale,height:r.height*v.scale)
        return CGRect(x:q.minX/size.width,y:q.minY/size.height,width:q.width/size.width,height:q.height/size.height)
    }
    // Size and place under the mouse, not yet in history, and the clip that the preview shows with what lies below it.
    @Published var draftPlacing:Placing?
    var opened:UUID?
    @Published var handles = UserDefaults.standard.object(forKey:"handles") as? Bool ?? true {didSet{UserDefaults.standard.set(handles,forKey:"handles")}}
    // Framing under the mouse, not yet in history.
    @Published var draftFraming:Framing?
    func liveFraming(_ f:Framing) {
        guard let c=target,ready else {return}
        draftFraming=f
        var p=project
        for i in p.clips.indices where p.clips[i].id==c.id {p.clips[i]=framed(p.clips[i],f,Slot(format:p.format,pane:nil))}
        for i in p.layers.indices where p.layers[i].clip.id==c.id {p.layers[i].clip=framed(p.layers[i].clip,f,Slot(format:p.format,pane:p.layers[i].pane))}
        movie?.grades.set(p);redraw()
    }
    func framing(_ f:Framing) {
        draftFraming=nil
        if target.map({framingNow($0)})==f {movie?.grades.set(project);redraw();return}
        let here=slot;change{$0=framed($0,f,here)}
    }
    func format(_ f:Format) {
        guard f != project.format,!busy else {return}
        sourceViewer.dismiss();pause()
        var p=project;p.format=f;update(p,at:index,seek:position)
        if project.clips.isEmpty {note=tr("Format ")+f.title}
    }
    func rate(_ n:Int) {
        guard n != project.fps,!busy else {return}
        sourceViewer.dismiss();pause()
        var p=project;p.fps=n;update(p,at:index,seek:position)
        if project.clips.isEmpty {note=tr("\(n) kl./s")}
    }
    // Points the frame at people. One step of history for all clips together.
    func autoFrame(_ all:Bool) {
        guard !busy,ready,let one=target else {return}
        pause();busy=true
        let before=project
        Task {
            var p=before,found=0,seen=0
            @MainActor func aim(_ c:Clip) async->Clip {
                guard all || c.id==one.id else {return c}
                seen+=1;note=tr("Szukam osób i obiektów: \(seen)")
                guard let m=try? await MediaCache.shared.get(c.path),let mid=try? await Focus.middle(of:c) else {return c}
                found+=1
                let here=p.slot(c.id);var n=c;n.setFraming(c.framing(here).centred(mid,m.upright,here.size),here);return n
            }
            for i in p.clips.indices {p.clips[i]=await aim(p.clips[i])}
            for i in p.layers.indices where p.layers[i].kind == .video {p.layers[i].clip=await aim(p.layers[i].clip)}
            busy=false
            guard project==before else {return}
            if p != before {update(p,at:index,seek:position)}
            note=found==0 ? tr("Nie znaleziono osoby ani wyraźnego obiektu."):tr("Ustawiono kadr, ujęć: \(found) z \(seen)")
        }
    }
    // Zoom blur under a moving dial, not yet in history.
    func liveRush(_ f:(inout Clip)->Void) {
        guard let c=target,ready else {return}
        var p=project
        for i in p.clips.indices where p.clips[i].id==c.id {f(&p.clips[i])}
        for i in p.layers.indices where p.layers[i].clip.id==c.id {f(&p.layers[i].clip)}
        movie?.grades.set(p);redraw()
    }
    func rush(_ f:(inout Clip)->Void) {
        guard var c=target else {return}
        f(&c)
        if c==target {movie?.grades.set(project);redraw();return}
        change(f)
    }
    // Puts the sharp point on a person or the main object.
    func aimRush() {
        guard !busy,ready,let c=target else {return}
        pause();busy=true;note=tr("Szukam osoby lub obiektu")
        let before=project
        Task {
            let mid=try? await Focus.middle(of:c)
            busy=false
            guard project==before,target?.id==c.id else {return}
            guard let mid else {note=tr("Nie znaleziono osoby ani wyraźnego obiektu.");return}
            rush{$0.rushX=min(1,max(0,mid.x));$0.rushY=min(1,max(0,mid.y))}
            note=tr("Ustawiono środek pędu")
        }
    }
    @Published var compare = GradeTable.Compare.graded {didSet{movie?.grades.compare=compare;redraw()}}
    @Published var cpu = UserDefaults.standard.bool(forKey:"cpuFilters") {
        didSet {UserDefaults.standard.set(cpu,forKey:"cpuFilters");if !project.clips.isEmpty {retry()}}
    }
    let device = MTLCreateSystemDefaultDevice()?.name ?? tr("karta graficzna")
    private var redrawing = false
    @Published var useProxy = UserDefaults.standard.bool(forKey:"useProxy") {
        didSet {UserDefaults.standard.set(useProxy,forKey:"useProxy");if !project.clips.isEmpty {retry()}}
    }
    let proxies = ProxyQueue()
    private var backups:Backups {Backups(folder:recovery.deletingLastPathComponent().appendingPathComponent("Kopie"))}
    private var recovery = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Lumora/Ostatni.lumora")
    var current:Clip? {project.clips.indices.contains(index) ? project.clips[index] : nil}
    var offset:Double {project.offset(index)}
    var scopeRange:Range<Double>? {
        if scopeMode==2 {return rangeStart..<max(rangeStart,rangeEnd)}
        if scopeMode==1,let c = current {return offset..<(offset+c.length)}
        return nil
    }
    var scope:[Slice] {project.scope(scopeRange)}
    // Smooth slow motion being made in the background.
    @Published var smoothing:(part:Double,left:Int)?
    @Published var smoothProblem:String?
    let calm=CalmWork()
    var smoothTask:Task<Void,Never>?
    @Published var workStage="Dorabiam klatki"
    // Tapping the rhythm, and which end of a moving frame is edited.
    @Published var tapping:Tapping?
    @Published var showingRhythm=false
    @Published var frameEnd=false
    // Pointing at an object and following it.
    @Published var pointing=false
    @Published var tracking:Double?
    var trackTask:Task<Void,Never>?
    @Published var exportStage="Zapisuję film"
    // The AI panel in a window of its own. Zmora remembers it.
    @Published var assistantOut=UserDefaults.standard.bool(forKey:"assistantOut") {didSet{UserDefaults.standard.set(assistantOut,forKey:"assistantOut")}}
    var assistantWindow:AssistantWindow?
    func start() {
        guard !started else {return}
        started = true
        Bank.folder=Sounds.place
        assistant.attach(self)
        player.actionAtItemEnd = .pause
        proxies.finished={[weak self] in
            // A finished proxy replaces the picture only when nothing is playing.
            if let self,self.useProxy,!self.playing {self.retry()}
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didMountNotification,object:nil,queue:.main){[weak self] _ in
            Task {@MainActor [weak self] in
                try? await Task.sleep(nanoseconds:800_000_000)
                if let self,!self.missing.isEmpty {self.retry()}
            }
        }
        if FileManager.default.fileExists(atPath:recovery.path) {
            do {
                let p = try Project.open(recovery).sounded()
                rebuild(p,at:0,seek:0)
            } catch {
                alert = tr("Nie odczytano poprzedniej kopii. Zachowano ją na dysku. ")+error.localizedDescription
                recovery = recovery.deletingLastPathComponent().appendingPathComponent(UUID().uuidString+".lumora")
            }
        }
    }
    func seek(_ t:Double) {
        position = min(max(0,t),project.length)
        if ready {player.seek(to:time(position),toleranceBefore:.zero,toleranceAfter:.zero)}
    }
    func select(_ i:Int) {
        sourceViewer.timeline();pause();layer=nil;caption=nil;picked=[];corner=nil;sketching=nil;index = i;seek(offset)
    }
    func pause(){glance?.cancel();player.pause();playing=false}
    func toggle(){
        sourceViewer.stop()
        if playing,tapping != nil {endTapping();return}
        if playing {pause();return}
        guard ready else {return}
        if position >= project.length-0.01 {seek(0)}
        player.play();playing=true
    }
    func tick(){
        guard playing,player.currentTime().seconds.isFinite else {return}
        position = min(project.length,max(0,player.currentTime().seconds))
        if let i=project.clips.indices.first(where:{project.offset($0+1)>position}) {index=i}
        if player.rate<0 && position<=0.03 {pause();seek(0)}
        if player.rate==0 && position >= project.length-0.04 {if tapping != nil {endTapping()} else {pause()}}
        if player.currentItem?.status == .failed {
            pause();alert=player.currentItem?.error?.localizedDescription ?? tr("Błąd odtwarzania.")
        }
    }
    // The chosen clip in a changed montage, also when clips before it are gone.
    func place(in p:Project)->Int {
        let id = project.clips.indices.contains(index) ? project.clips[index].id:nil
        return p.clips.firstIndex{$0.id==id} ?? max(0,min(p.clips.count-1,index))
    }
    // free: another montage or its whole history, where a lock has no say.
    func update(_ p:Project,at i:Int,seek t:Double,free:Bool=false) {
        var p=p;p.tidyTeams();p.tidyWays()
        guard !busy,p != project else {return}
        if matched != nil {matched=nil}
        if !free,p.breaks(project) {draft=nil;draftFraming=nil;draftPlacing=nil;movie?.grades.set(project);redraw();alert=Project.shut;return}
        writing=nil
        undo = Array((undo+[project]).suffix(60));redo.removeAll();undoPages=Array((undoPages+[page]).suffix(60));redoPages=[]
        rebuild(p,at:i,seek:t)
    }
    func history(_ forward:Bool) {
        guard !busy else {return}
        // While a shape is drawn, a step back takes its last point.
        if !forward,let q=sketching {if q.points.isEmpty {sketching=nil} else {sketching!.points.removeLast()};return}
        writing=nil
        keepNote();let was=page
        if forward,let next = redo.popLast(){undo.append(project);undoPages.append(page);page=redoPages.popLast() ?? page;rebuild(next,at:index,seek:position)}
        else if !forward,let previous = undo.popLast(){redo.append(project);redoPages.append(page);page=undoPages.popLast() ?? page;rebuild(previous,at:index,seek:position)}
        if page != was {assistant.leave()}
    }
    func rebuild(_ p:Project,at i:Int,seek t:Double,force:Bool=false) {
        // A finished steadied file fits only its own settings.
        let sameEdit = !force && ready && p.sameCuts(project) && !(movie?.calm.contains{p.calmMark($0.key) != $0.value} ?? false)
        draft=nil;draftFraming=nil;draftPlacing=nil;pointing=false;picking=nil;sketching=nil;mending=nil;eraser.aim=nil
        if let c=caption,!p.titles.contains(where:{$0.id==c}),!p.bars.contains(where:{$0.id==c}) {caption=nil}
        if !picked.isEmpty {picked.formIntersection(p.clips.map{$0.id}+p.layers.map{$0.id}+p.titles.map{$0.id}+p.bars.map{$0.id})}
        sourceViewer.reconcile(p.library)
        if sameEdit {
            let recolor=p.clips != project.clips || p.layers != project.layers || p.titles != project.titles || p.bars != project.bars || p.teams != project.teams
            let library=p.library != project.library || p.music != project.music
            let calmer=p.steadying != project.steadying || p.seeking != project.seeking
            project=p;missing=p.missing;saveBackup()
            // Steadying needs the movement of the camera, and a place around a person needs that person found, although the cuts stay the same.
            if calmer {makeSmooth()}
            if recolor {movie?.grades.set(p);redraw()} else if library {note=tr("Biblioteka • ")+String(p.library.count)+tr(" filmów")}
            return
        }
        // The last frame stays on screen until the new montage is ready.
        pause();ready=false;movie=nil;opened=nil
        let all=p.clips+p.layers.map{$0.clip}
        if let c=eraser.clip,!all.contains(where:{$0.id==c}) {eraser.clear()}
        if eraser.hidden,all.allSatisfy({$0.erased.isEmpty}) {eraser.hidden=false}
        if let l=layer,!p.layers.contains(where:{$0.id==l}) {layer=nil}
        if p.clips.isEmpty {player.replaceCurrentItem(with:nil)}
        if scopeMode==2 {scopeMode=1}
        rangeStart=0;rangeEnd=p.length
        project=p;index=max(0,min(i,p.clips.count-1));seek(t)
        saveBackup()
        prepare(p)
    }
    func saveBackup(){
        do {
            try FileManager.default.createDirectory(at:recovery.deletingLastPathComponent(),withIntermediateDirectories:true)
            try project.save(recovery)
            try backups.store(project)
        } catch {alert=tr("Nie zapisano kopii roboczej. ")+error.localizedDescription}
    }
    func prepare(_ p:Project) {
        missing=p.missing
        let lost=missing.filter{p.used.contains($0)}
        guard lost.isEmpty else {
            player.replaceCurrentItem(with:nil)
            note=tr("Brakuje plików: ")+String(lost.count)+tr(". Montaż jest zachowany.");return
        }
        guard !p.clips.isEmpty else {note=p.layers.isEmpty ? tr("Oś jest pusta. Wybierz fragment w bibliotece."):tr("Muzyka czeka na osi. Dodaj ujęcia z biblioteki.");return}
        busy=true;note=tr("Przygotowuję podgląd…")
        var p=p
        if eraser.hidden {for i in p.clips.indices {p.clips[i].erased=[]};for i in p.layers.indices {p.layers[i].clip.erased=[]}}
        let shown=p
        let map=useProxy ? proxies.store.map(p.used) : [:]
        Task {
            defer {busy=false}
            do {
                let m = try await Movie.make(shown,proxies:map,preview:true,cpu:cpu,smooth:SmoothStore(folder:proxies.folder))
                movie=m;m.grades.compare=compare;m.grades.flat=flatClip;m.grades.spotlight=spot
                player.replaceCurrentItem(with:m.item());ready=true;seek(position)
                note=p.format.rawValue+"  •  1080p  •  "+tr("\(p.fps) kl./s")+"  •  "+(map.isEmpty ? tr("Oryginały") : (map.count==p.used.count ? tr("Proxy") : tr("Proxy \(map.count) z \(p.used.count), reszta oryginały")))
                if let r=replaced {note=r;replaced=nil}
                makeSmooth()
            } catch {player.replaceCurrentItem(with:nil);note=tr("Podgląd niedostępny");alert=error.localizedDescription}
        }
    }
    // A better version of the same preview, without stopping work.
    func show(movie m:Movie) {
        movie=m;m.grades.flat=flatClip;m.grades.spotlight=spot
        player.replaceCurrentItem(with:m.item());player.seek(to:time(position),toleranceBefore:.zero,toleranceAfter:.zero)
    }
    func edit(_ cut:Cut) {
        pause()
        var p=project
        // A chosen overlay or sound under the playhead is cut instead of the clip.
        if let l=chosen,l.pane==nil,let (a,c)=project.visible(l),position>a,position<a+c.length {
            do {try p.cutLayer(l.id,position,cut);update(p,at:index,seek:position)} catch {alert=error.localizedDescription}
            return
        }
        do {
            try p.cut(index,position,cut)
            let i = cut == .split ? index+1 : index
            update(p,at:i,seek:p.offset(i))
        } catch {alert=error.localizedDescription}
    }
    // The blade cuts what it was put on. The playhead stays where it was.
    func slice(_ id:UUID,layer isLayer:Bool,at t:Double) {
        if project.locked(id) {note=Project.shut;return}
        var p=project
        do {try p.slice(id,layer:isLayer,t)} catch {note=error.localizedDescription;return}
        choose(id,layer:isLayer);commit(p,keeping:id)
    }
    func move(_ step:Int) {
        let j=index+step
        guard project.clips.indices.contains(j) else {return}
        var p=project;p.clips.swapAt(index,j);update(p,at:j,seek:p.offset(j))
    }
    func remove() {
        // Points of a shape under work go first.
        if let q=sketching {if !q.points.isEmpty {sketching!.points.removeLast()};return}
        if corner != nil,dropCorner() {return}
        var p=project
        if picked.count>1 {
            p.remove(picked);picked=[];layer=nil;caption=nil
            let i=max(0,min(p.clips.count-1,index));update(p,at:i,seek:min(position,p.length));return
        }
        if let c=caption {
            p.titles.removeAll{$0.id==c};p.bars.removeAll{$0.id==c};caption=nil
            update(p,at:index,seek:position);return
        }
        if let l=chosen {
            p.layers.removeAll{$0.id==l.id};layer=nil
            update(p,at:index,seek:position);return
        }
        guard current != nil else {return}
        p.removeClip(index)
        let i=max(0,min(p.clips.count-1,index));update(p,at:i,seek:p.offset(i))
    }
    func change(_ f:(inout Clip)->Void) {
        var p=project
        if let i=p.layers.firstIndex(where:{$0.id==layer}) {f(&p.layers[i].clip)}
        else if p.clips.indices.contains(index) {f(&p.clips[index])}
        update(p,at:index,seek:position)
    }
    // Draws the paused frame again, at most about 20 times a second.
    func redraw() {
        guard !redrawing,!playing,let m=movie else {return}
        redrawing=true
        Task {
            try? await Task.sleep(nanoseconds:45_000_000)
            redrawing=false
            if ready,!playing,movie?.asset===m.asset {player.currentItem?.videoComposition=(m.video.mutableCopy() as! AVMutableVideoComposition)}
        }
    }
    func live(_ g:Grade) {
        guard let c=target,ready else {return}
        draft=g
        var p=project
        for i in p.clips.indices where p.clips[i].id==c.id {p.clips[i].tint=tint(c,g)}
        for i in p.layers.indices where p.layers[i].clip.id==c.id {p.layers[i].clip.tint=tint(c,g)}
        movie?.grades.set(p);redraw()
    }
    func grade(_ g:Grade) {
        draft=nil
        guard let c=target else {return}
        let t=tint(c,g)
        if c.tint==t {movie?.grades.set(project);redraw();return}
        change{$0.tint=t}
    }
    // maker: a table that turns a log recording into an ordinary picture.
    func pickLut(maker:Bool=false) {
        pause()
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[UTType(filenameExtension:"cube") ?? .data];panel.prompt=tr("Wczytaj")
        panel.begin {status in
            guard status == .OK,let u=panel.url,var g=self.target.map({self.side($0)}) else {return}
            do {
                let path=try Luts.keep(u,in:self.recovery.deletingLastPathComponent().appendingPathComponent("LUT"))
                if maker {g.inputLut=path;g.profile=nil} else {g.lut=path;g.lutAmount=1}
                self.grade(g);self.refreshLuts()
            } catch {self.alert=error.localizedDescription}
        }
    }
    func mute(){change{$0.muted.toggle()}}
    func attempt(_ f:(inout Project)throws->Void) {
        guard !busy else {return}
        var p=project
        do {try f(&p);update(p,at:index,seek:position)} catch {alert=error.localizedDescription}
    }
    func speed(_ a:Double,_ b:Double) {
        if let l=chosen,l.pane != nil {attempt{_=try $0.setTempo(l.id,.ramp(a,b))};return}
        if chosen != nil {change{$0.steadyPace(a,b)};return}
        attempt{try $0.setSpeed(index,a,b)}
    }
    func detach(){attempt{layer=try $0.detachSound(index)}}
    func choose(_ id:UUID,layer isLayer:Bool) {
        picked=[];corner=nil;sketching=nil;mending=nil
        if isLayer {layer=id} else {layer=nil;caption=nil;index=project.clips.firstIndex{$0.id==id} ?? index}
    }
    // One drag is one step of history.
    func commit(_ p:Project,keeping id:UUID) {
        let i=p.clips.firstIndex{$0.id==id} ?? index
        update(p,at:i,seek:position)
    }
    // Shows a moment without moving the playhead.
    func skim(_ t:Double?) {
        guard ready,!playing,!busy else {return}
        let x=min(max(0,t ?? position),project.length)
        guard let item=player.currentItem else {return}
        if t==nil {item.cancelPendingSeeks()}
        player.seek(to:time(x),toleranceBefore:t==nil ? .zero:time(0.05),toleranceAfter:t==nil ? .zero:time(0.05))
    }
    func drop(_ paths:[String],at t:Double,overlay:Bool)->Bool {
        guard !busy,let path=paths.first else {return false}
        if let c=project.music.first(where:{$0.path==path}) {sourceViewer.timeline();placeMusic(c,at:t);return true}
        guard let c=project.library.first(where:{$0.path==path}) else {return false}
        let (a,b)=sourceViewer.range(c)
        sourceViewer.timeline()
        if overlay {addOverlay(c,from:a,to:b,at:t);return true}
        // Dropped on the middle of a clip it takes its place, near an edge it goes between.
        if let i=project.heart(t) {replaceClip(i,with:c,from:a);return true}
        var p=project
        let n=p.landing(-1,t)
        do {try p.insert(c,from:a,to:b,at:n);layer=nil;update(p,at:n,seek:p.offset(n));return true}
        catch {alert=error.localizedDescription;return false}
    }
    func addOverlay(_ c:Clip,from a:Double,to b:Double,at t:Double) {
        attempt{layer=try $0.addOverlay(c,from:a,to:b,at:t)}
    }
    func pick(){
        sourceViewer.dismiss();pause()
        let panel = NSOpenPanel()
        panel.allowedContentTypes=[.movie,.video,.mpeg4Movie,.quickTimeMovie,.audio,.image]
        panel.allowsMultipleSelection=true;panel.prompt=tr("Dodaj do biblioteki")
        panel.begin { status in
            if status == .OK {self.add(panel.urls)}
        }
    }
    var stills:URL {recovery.deletingLastPathComponent().appendingPathComponent(Storage.stills)}
    func add(_ urls:[URL]) {
        guard !busy,!urls.isEmpty else {return}
        busy=true
        Task {
            var p=project
            var problems:[String]=[]
            for u in urls {
                note=tr("Odczytuję ")+u.lastPathComponent
                do {
                    if Still.photo(u) {p.addSource(try await Movie.probe(try await Still.make(u,in:stills)));continue}
                    // A file without a picture goes to the music.
                    if (try await MediaCache.shared.get(u.path)).video==nil {p.addMusicSource(try await Movie.probeSound(u))}
                    else {p.addSource(try await Movie.probe(u))}
                }
                catch {problems.append(u.lastPathComponent+" — "+error.localizedDescription)}
            }
            if project.library.isEmpty {p=await p.suited()}
            busy=false
            if !problems.isEmpty {alert=problems.joined(separator:"\n")}
            if p==project {note=tr("Nie dodano nowych plików.");return}
            do {try p.validate();update(p,at:index,seek:position)}
            catch {alert=error.localizedDescription}
        }
    }
    func appendSource(_ c:Clip,from a:Double,to b:Double) throws {
        guard !busy else {throw Failure.message(tr("Poczekaj na zakończenie operacji."))}
        var p=project
        try p.appendExcerpt(c,from:a,to:b)
        update(p,at:project.clips.count,seek:project.length)
    }
    func open(){
        sourceViewer.dismiss();pause()
        let panel = NSOpenPanel()
        panel.allowedContentTypes=[UTType(filenameExtension:"lumora") ?? .data]
        panel.begin { status in
            guard status == .OK,let u=panel.url,!self.busy else {return}
            do {
                var p = try Project.open(u).near(u).sounded()
                p.name=u.deletingPathExtension().lastPathComponent;p.home=u.path
                try? self.storage.remember(u,p)
                self.keepCopy()
                self.sourceViewer.dismiss()
                self.update(p,at:0,seek:0,free:true);self.turnPage()
                if !self.busy && !self.ready {self.rebuild(p,at:0,seek:0)}
            } catch {self.alert=error.localizedDescription}
        }
    }
    // Forced copy before the whole montage is replaced.
    func keepCopy(){
        keepNote()
        do {try backups.store(project,force:true)} catch {alert=tr("Nie zapisano kopii. ")+error.localizedDescription}
    }
    func newProject(_ name:String=""){newProject(ProjectSetup(name:name,suit:false))}
    func newProject(_ c:ProjectSetup){
        guard !busy else {return}
        keepCopy();sourceViewer.dismiss()
        let text=Proposal.text(c.name,120)
        beatsOn=false;picked=[]
        var p=Project(name:text.isEmpty ? nil:text)
        if c.suit {p.suit=true} else {p.format=c.format;p.fps=c.fps;p.four=c.four}
        update(p,at:0,seek:0,free:true);turnPage()
    }
    // Copies never change, so each name is read once.
    private static var names:[URL:String]=[:]
    func copies()->[(url:URL,date:Date,name:String)] {
        struct Head:Decodable {let name:String?}
        return backups.list().prefix(20).map{c in
            if Studio.names[c.url]==nil {Studio.names[c.url]=(try? Data(contentsOf:c.url)).flatMap{try? JSONDecoder().decode(Head.self,from:$0)}?.name ?? Studio.unnamed}
            return (c.url,c.date,Studio.names[c.url]!)
        }
    }
    func restore(_ url:URL){
        guard !busy else {return}
        do {
            // A copy is not the file. The next save asks where to go.
            var p=try Project.open(url).sounded();p.home=nil
            keepCopy();sourceViewer.dismiss();update(p,at:0,seek:0,free:true);turnPage()
        } catch {alert=error.localizedDescription}
    }
    func retry(){
        guard !busy else {return}
        rebuild(project,at:index,seek:position,force:true)
    }
    func relink(_ path:String){
        guard !busy else {return}
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.audiovisualContent]+(Still.made(path) ? [.image]:[])
        panel.message=(Still.made(path) ? tr("Wskaż zdjęcie "):tr("Wskaż plik "))+Still.name(URL(fileURLWithPath:path).lastPathComponent)
        panel.prompt=tr("Wskaż")
        panel.begin {status in
            guard status == .OK,let u=panel.url,!self.busy else {return}
            self.busy=true
            Task {
                var p=self.project,found=0
                do {
                    try p.relink(path,to:try await self.probe(u,like:path,in:p));found=1
                    // Other lost files usually moved together with this one.
                    for other in p.missing {
                        let near=u.deletingLastPathComponent().appendingPathComponent(URL(fileURLWithPath:other).lastPathComponent)
                        if FileManager.default.fileExists(atPath:near.path),let c=try? await self.probe(near,like:other,in:p),(try? p.relink(other,to:c)) != nil {found+=1}
                    }
                } catch {self.alert=error.localizedDescription}
                self.busy=false
                if found>0 {self.update(p,at:self.index,seek:self.position,free:true);if !self.busy {self.note=tr("Wskazano plików: ")+String(found)}}
            }
        }
    }
    private func probe(_ u:URL,like path:String,in p:Project) async throws->Clip {
        if Still.photo(u) {return try await Movie.probe(try await Still.make(u,in:stills))}
        return p.library.contains{$0.path==path} ? try await Movie.probe(u) : try await Movie.probeSound(u)
    }
}
