import SwiftUI
import Combine
import PhotosUI
import AVFoundation
import UniformTypeIdentifiers

extension Cook {
    // Everything a film needs, as far as it is known now. What has not been looked through yet is simply missing.
    static func gather(_ base:Project,_ r:Recipe,_ preset:Preset,_ beats:[String:Beats.Found]) async->Cook {
        var takes:[String:[Take]] = [:],fps:[String:Double] = [:],sizes:[String:CGSize] = [:]
        for f in base.library {
            if f.still {if let t = await Still.look(f.path) {takes[f.path] = [t]}} else if let t = Seen.get(f.path) {takes[f.path] = t}
            if let m = try? await MediaCache.shared.get(f.path) {fps[f.path] = m.fps;sizes[f.path] = m.upright}
        }
        return Cook(base:base,preset:preset,recipe:r,takes:takes,fps:fps,sizes:sizes,song:r.song.flatMap{p in base.music.first{$0.path==p}},found:r.song.flatMap{beats[$0]})
    }
}
extension Montage {
    func hear(_ path:String) {
        guard beats[path]==nil,!beating.contains(path) else {return}
        beating.insert(path)
        Task {
            do {let c = try await Movie.probeSound(URL(fileURLWithPath:path));beats[path] = try await Task.detached(priority:.userInitiated) {try await Beats.whole(c)}.value}
            catch {beats[path] = .none(error.localizedDescription)}
            beating.remove(path)
        }
    }
    // The recipe of the film on the timeline, as long as it still begins the way the preset made it.
    var recipe:Recipe? {project.clips.first.flatMap{cooked[$0.id]}}
    func serve(_ d:Cook.Dish,_ r:Recipe) {
        guard let id = d.project.clips.first?.id else {return}
        cooked[id] = r;chosen = nil;panel = nil
        change(at:0) {$0 = d.project}
        browsing = false
        if d.short {problem = tr("Materiału wystarczyło na ")+Say.short(d.project.length)+"."}
    }
    // The same cuts with other places of the films.
    func others() {
        guard var r = recipe,!recooking,let preset = PresetShelf().all.first(where:{$0.id==r.preset}) else {return}
        r.seed += 1;recooking = true;pause()
        let base = project,known = beats
        Task {
            defer {recooking = false}
            do {let c = await Cook.gather(base,r,preset,known);let d = try await c.serve();if project==base {serve(d,r)}}
            catch {problem = error.localizedDescription}
        }
    }
}

// Tries presets on the user's films before anything goes to the timeline.
@MainActor final class Chef:ObservableObject {
    let m:Montage,stage = Stage()
    @Published var recipe:Recipe {didSet {if recipe != oldValue {cook()}}}
    @Published var format:Format {didSet {if format != oldValue {cook()}}}
    @Published private(set) var dish:Cook.Dish?
    @Published private(set) var trouble:String?
    @Published private(set) var t = 0.0
    @Published private(set) var playing = false
    @Published private(set) var seen = 0        // films already looked through
    @Published private(set) var laying = false
    @Published private(set) var shots:[String:UIImage] = [:]
    @Published private(set) var shelf = PresetShelf()
    @Published private(set) var moves:[Way:[UIImage]] = [:]    // what every way does with these photos
    @Published var quiet = false {didSet {stage.player?.isMuted = quiet}}
    private var work:Task<Void,Never>?,look:Task<Void,Never>?,end:Task<Void,Never>?,link:CADisplayLink?,wants = true,lighter:AnyCancellable?
    init(_ m:Montage) {
        self.m = m;format = m.project.format
        var r = m.recipe ?? Recipe()
        if m.recipe==nil {r.song = m.project.layers.first{m.project.sort($0) == .muzyka}?.clip.path ?? m.project.music.last?.path}
        if let s = r.song,!m.project.music.contains(where:{$0.path==s}) || !FileManager.default.fileExists(atPath:s) {r.song = nil}
        if m.recipe==nil,m.project.library.filter({$0.still}).count*2>m.project.library.count {r.preset = "pokaz"}
        recipe = r;fit()
    }
    var films:[Clip] {m.project.library}
    var mixed:Bool {films.contains{$0.still} && films.contains{!$0.still}}
    // Those for photos come first when there are mostly photos.
    var built:[Preset] {films.filter{$0.still}.count*2>films.count ? Preset.built.filter{$0.stills==true}+Preset.built.filter{$0.stills != true}:Preset.built}
    var photos:Int {films.filter{$0.still}.count}
    // Groups need at least two photos, and not in presets that fill the screen in their own way.
    var ways:Bool {photos>1 && !preset.pairs && preset.panes==nil}
    var parted:Bool {preset.pairs || preset.panes != nil}
    var way:Way {recipe.way ?? preset.way}
    var preset:Preset {shelf.all.first{$0.id==recipe.preset} ?? Preset.built[0]}
    var song:Clip? {recipe.song.flatMap{p in m.project.music.first{$0.path==p}}}
    var hearing:Bool {recipe.song.map(m.beating.contains) ?? false}
    var lengths:[(Double,String)] {
        let s = song?.length;return [15,30,60].filter{s==nil || $0<s!-0.5}.map{($0,"\(Int($0)) s")}+(s==nil ? []:[(0,tr("Cały utwór"))])
    }
    // A film is never longer than its music.
    private func fit() {if let s = song {if recipe.seconds>=s.length-0.5 {recipe.seconds = 0}} else if recipe.seconds==0 {recipe.seconds = 30}}
    // Any whole second between these can be the length.
    var room:ClosedRange<Double>? {let most = min(300,floor(song?.length ?? 300));return most>=6 ? 5...most:nil}
    var lasting:String {lengths.first{$0.0==recipe.seconds}?.1 ?? Span.text(recipe.seconds)}
    func start() {
        if let s = recipe.song {m.hear(s)}
        cook();paint()
        lighter = Lite.shared.$made.dropFirst().sink {[weak self] _ in Task {@MainActor in self?.lighten()}}
        let list = films
        look = Task {[weak self] in
            for f in list {
                if f.still {_ = await Still.look(f.path)}
                else if Seen.get(f.path)==nil {
                    // Looking through a light copy takes a small part of the time.
                    let copy = await Lite.shared.copy(f.path);if Task.isCancelled {return}
                    var r = await Survey.shared.ask(f,copy:copy)
                    while r==nil {try? await Task.sleep(for:.milliseconds(250));if Task.isCancelled {return};r = await Survey.shared.ask(f,copy:copy)}
                    if case .success(let all)? = r {Seen.put(f.path,all)}
                }
                guard let self,!Task.isCancelled else {return}
                seen += 1
            }
            self?.cook()
        }
    }
    func close() {moving?.cancel();PhotoStore.shared.forget();lighter = nil;work?.cancel();look?.cancel();end?.cancel();link?.invalidate();link = nil;stage.clear();Awake.keep("preset",false)}
    func use(_ song:String?) {
        wants = true;var r = recipe;r.song = song;r.begin = nil;r.drop = nil;recipe = r;fit()
        if let song {m.hear(song)}
    }
    func set(_ f:(inout Recipe)->Void) {var r = recipe;f(&r);if r.preset != recipe.preset || r.seconds != recipe.seconds {r.drop = nil;r.begin = nil};recipe = r}
    // What the music comes in with, moved by a finger on the tape.
    func drop(at x:Double) {guard let d = dish else {return};set{$0.begin = d.from;$0.drop = d.from+max(1,min(d.project.length-1,x))}}
    func delete(_ p:Preset) {shelf.delete(p.id);shots[p.id] = nil;if recipe.preset==p.id {set{$0.preset = Preset.built[0].id}}}

    private var base:Project {var p = m.project;p.format = format;return p}
    func cook() {
        work?.cancel();relay?.cancel()
        let base = base,r = recipe,p = preset,known = m.beats
        work = Task {[weak self] in
            // Quick taps from card to card do not build a film for each.
            try? await Task.sleep(for:.milliseconds(120));guard !Task.isCancelled else {return}
            do {
                let c = await Cook.gather(base,r,p,known);let d = try await c.serve()
                try Task.checkCancellation()
                let movie = try await Movie.make(d.project,proxies:Lite.map(d.project),preview:true);try Task.checkCancellation()
                guard let self else {return}
                try await stage.put(movie.item()) {0}
                try Task.checkCancellation()
                stage.player?.isMuted = quiet
                t = 0;dish = d;trouble = nil
                if wants {play()} else {rest()}
            } catch is CancellationError {} catch {guard !Task.isCancelled,let self else {return};rest();stage.clear();dish = nil;trouble = error.localizedDescription}
        }
    }
    // The same film read from lighter files, from the same moment.
    private func lighten() {
        guard let d = dish else {return}
        relay?.cancel()
        relay = Task {[weak self] in
            guard let movie = try? await Movie.make(d.project,proxies:Lite.map(d.project),preview:true),let self,!Task.isCancelled,dish?.project==d.project else {return}
            guard (try? await stage.put(movie.item()) {[weak self] in self?.t ?? 0}) != nil,!Task.isCancelled else {return}
            stage.player?.isMuted = quiet
            if playing {stage.play()}
        }
    }
    private var turning = false
    private var relay:Task<Void,Never>?
    func toggle() {wants = !playing;playing ? rest():play()}
    func halt() {wants = false;rest()}
    func rest() {playing = false;stage.pause();link?.invalidate();link = nil}
    private func play() {
        guard dish != nil else {return}
        stage.play();playing = true;link?.invalidate()
        let l = CADisplayLink(target:Beat{[weak self] in self?.tick()},selector:#selector(Beat.go));l.add(to:.main,forMode:.common);link = l
    }
    private func tick() {
        guard let d = dish,!turning else {return}
        t = min(d.project.length,stage.seconds)
        guard stage.still else {return}
        guard d.project.length-t<0.12,let p = stage.player else {rest();return}
        // Over and over. Playing starts only when the player is really back at the beginning.
        turning = true
        Task {await p.seek(to:.zero,toleranceBefore:.zero,toleranceAfter:.zero);turning = false;if playing {stage.play()}}
    }
    func scrub(_ x:Double) {guard let d = dish else {return};rest();t = max(0,min(d.project.length-0.04,x));stage.seek(t,exact:false)}
    // Waits for all films and for the rhythm, then the film goes to the timeline.
    func lay(_ done:@escaping ()->Void) {
        guard !laying else {return}
        laying = true;halt();Awake.keep("preset",true)
        end = Task {
            while seen<films.count || hearing {try? await Task.sleep(for:.milliseconds(120));if Task.isCancelled {return}}
            do {
                let r = recipe,c = await Cook.gather(base,r,preset,m.beats)
                let d = try await c.serve()
                guard !Task.isCancelled else {return}
                stop();m.serve(d,r);done()
            } catch {stop();trouble = error.localizedDescription}
        }
    }
    func stop() {end?.cancel();end = nil;laying = false;Awake.keep("preset",false)}

    // MARK: pictures on the cards
    private func paint() {
        let films = Array(films.prefix(6)),jobs = shelf.all.map{($0.id,Vibe.find($0.look)?.worn ?? $0.worn)}+Vibe.all.map{("v-"+$0.id,$0.worn)}
        Task.detached(priority:.utility) {[weak self] in
            var stills:[CGImage] = []
            for f in films {
                let g = AVAssetImageGenerator(asset:AVURLAsset(url:URL(fileURLWithPath:f.path)));g.maximumSize = CGSize(width:220,height:220);g.appliesPreferredTrackTransform = true
                if let i = try? await g.image(at:time(f.still ? Still.middle:f.start+f.length*0.45)).image {stills.append(i)}
            }
            guard !stills.isEmpty else {return}
            for (n,j) in jobs.enumerated() {
                // All looks on one picture, so they can be compared.
                guard let i = StyleShots.draw(j.0.hasPrefix("v-") ? stills[0]:stills[n%stills.count],Grade(),j.1?.style) else {continue}
                guard let self else {return}
                await self.got(j.0,i)
            }
        }
    }
    private func got(_ id:String,_ i:CGImage) {shots[id] = UIImage(cgImage:i)}
    // Two seconds of every way, drawn small from the user's photos.
    private var moving:Task<Void,Never>?
    func move() {
        let list = films.filter{$0.still}.prefix(9).map{$0.path};guard moving==nil,list.count>1 else {return}
        moving = Task.detached(priority:.utility) {[weak self] in
            let size = CGSize(width:168,height:192),frame = CGRect(origin:.zero,size:size),steps = 20
            var all:[Show.Photo] = []
            for p in list {let m = await Still.look(p)?.middle ?? CGPoint(x:0.5,y:0.45);all.append(Show.Photo(path:p,x:min(1,max(0,m.x)),y:min(1,max(0,m.y))))}
            func one(_ k:Show.Kind,_ cuts:[Double],_ t:Double)->UIImage? {
                let i = ShowArt(show:Show(kind:k,photos:all,cuts:cuts),frame:size,white:1,hdr:false,cpu:false).draw(t)
                return Renderer.gpu.createCGImage(i,from:frame,format:.BGRA8,colorSpace:CGColorSpace(name:CGColorSpace.itur_709)).map{UIImage(cgImage:$0)}
            }
            var made:[Way:[UIImage]] = [:]
            for k in Show.Kind.allCases {
                let gap:Double = switch k {case .burst:0.12;case .nest,.strip:0.8;case .prints:0.4;case .stack,.grid:0.24}
                let cuts = Array(stride(from:0.0,to:2.3,by:gap));guard !Task.isCancelled else {return}
                let row = autoreleasepool {(0..<steps).compactMap{one(k,cuts,Double($0)*0.12)}};made[Way(rawValue:k.rawValue)!] = row
                await self?.moved(Way(rawValue:k.rawValue)!,row)
            }
            guard !Task.isCancelled else {return}
            // Hard hits: every photo comes a little too large and settles.
            func plain(_ n:Int,_ zoom:Double)->UIImage? {
                guard let i = PhotoStore.shared.get(all[n%all.count].path,240) else {return nil}
                let s = max(size.width/i.extent.width,size.height/i.extent.height)*zoom,p = all[n%all.count],a = size.width/s,b = size.height/s
                let x = min(i.extent.width-a/2,max(a/2,p.x*i.extent.width)),y = min(i.extent.height-b/2,max(b/2,(1-p.y)*i.extent.height))
                let o = i.clampedToExtent().transformed(by:CGAffineTransform(a:s,b:0,c:0,d:s,tx:size.width/2-x*s,ty:size.height/2-y*s)).cropped(to:frame)
                return Renderer.gpu.createCGImage(o,from:frame,format:.BGRA8,colorSpace:CGColorSpace(name:CGColorSpace.itur_709)).map{UIImage(cgImage:$0)}
            }
            await self?.moved(.punch,(0..<steps).compactMap{plain($0/4,[1.45,1.18,1.05,1][$0%4])})
            await self?.moved(.single,(0..<steps).compactMap{plain($0/10,1+0.02*Double($0%10))})
            await self?.moved(.mix,[Way.stack,.grid,.prints,.nest].flatMap{Array((made[$0] ?? []).dropFirst(4).prefix(9))})
        }
    }
    private func moved(_ w:Way,_ all:[UIImage]) {if !all.isEmpty {moves[w] = all}}
}

struct PresetView:View {
    private enum Part {case length,music,look,words,photos,line,extras}
    @ObservedObject var m:Montage
    let close:()->Void
    @StateObject private var c:Chef
    @State private var part:Part?
    @State private var asking = false
    @State private var next:(()->Void)?
    @State private var file = false
    @State private var film = false
    @State private var item:PhotosPickerItem?
    @State private var catching = false
    @State private var leaving = false
    @AppStorage("proxy") private var proxy = true
    @AppStorage("filmGround") private var around = FilmGround.auto
    @FocusState private var writing:Bool
    @Environment(\.scenePhase) private var phase
    init(m:Montage,close:@escaping ()->Void) {self.m = m;self.close = close;_c = StateObject(wrappedValue:Chef(m))}
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:0) {
                Sign("chevron.left","Wróć") {close()}
                Text(tr("Preset")).font(.headline).frame(maxWidth:.infinity).padding(.leading,52).accessibilityAddTraits(.isHeader)
                Sign(c.quiet ? "speaker.slash.fill":"speaker.wave.2.fill",c.quiet ? "Włącz dźwięk":"Wycisz") {c.quiet.toggle()}
                Button {let all:[Format] = [.tall,.wide,.square];c.format = all[((all.firstIndex(of:c.format) ?? -1)+1)%3]} label:{Text(c.format.rawValue).font(.subheadline.weight(.semibold).monospacedDigit()).frame(width:52,height:32).background(Shade.key,in:RoundedRectangle(cornerRadius:8)).frame(minHeight:44)}.buttonStyle(.plain).accessibilityLabel(tr("Format ")+c.format.rawValue)
            }.padding(.leading,4).padding(.trailing,12).frame(height:46).disabled(c.laying)
            ZStack {
                StageView(stage:c.stage)
                if let t = c.trouble {Text(t).font(.subheadline).multilineTextAlignment(.center).padding(24)}
                else if c.dish==nil {ProgressView()}
                else if !c.playing,!c.laying {Image(systemName:"play.fill").font(.system(size:18)).foregroundStyle(Shade.ink).frame(width:46,height:46).background(Shade.veil(0.5),in:Circle()).allowsHitTesting(false)}
                if c.laying {
                    VStack(spacing:12) {
                        Text(c.seen<c.films.count ? tr("Szukam najlepszych miejsc \(c.seen+1) z \(c.films.count)"):c.hearing ? tr("Szukam rytmu"):tr("Układam film")).font(.headline).monospacedDigit()
                        ProgressView(value:Double(min(c.seen,c.films.count)),total:Double(max(1,c.films.count))).frame(width:200)
                        Button(tr("Przerwij")) {c.stop()}.foregroundStyle(Shade.copper).frame(minWidth:88,minHeight:44)
                    }.padding(20).background(Shade.card,in:RoundedRectangle(cornerRadius:14))
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity).background(around.color).overlay(alignment:.top) {LightPill().padding(.top,10)}.contentShape(Rectangle())
            .onTapGesture {if writing {writing = false} else if !c.laying {c.toggle()}}
            .accessibilityElement(children:.contain)
            Tape2(c:c).frame(height:46).padding(.horizontal,16).padding(.vertical,8).disabled(c.laying)
            Group {
                switch part {
                case .length:
                    VStack(spacing:8) {
                        Choice(all:c.lengths,now:c.recipe.seconds) {s in c.set{$0.seconds = s}}
                        if let r = c.room {Span(value:c.recipe.seconds>0 ? c.recipe.seconds:r.upperBound,range:r) {s in c.set{$0.seconds = s}}}
                        Choice(all:[(0,"Spokojniej"),(1,"Zwykłe"),(2,"Szybciej")],now:c.recipe.tempo) {s in c.set{$0.tempo = s}}
                    }.padding(.horizontal,16)
                case .photos where c.ways:
                    ScrollViewReader {bar in
                        row {ForEach(Way.allCases,id:\.self) {w in WayCard(name:w.title,all:c.moves[w] ?? [],on:w==c.way) {c.set{$0.way = w==c.preset.way ? nil:w}}.id(w)}}
                            .onAppear {c.move();bar.scrollTo(c.way,anchor:.center)}
                    }
                case .line where c.parted:Choice(all:Pane.Line.allCases.map{($0,$0.title)},now:c.recipe.line) {s in c.set{$0.line = s}}.padding(.horizontal,16)
                case .extras:
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:c.mixed ? 3:2),spacing:6) {
                        Flag("Ruch napisów",c.recipe.moving) {v in c.set{$0.moving = v}}
                        Flag("Dźwięki",c.recipe.sounds) {v in c.set{$0.sounds = v}}
                        Flag("Rozmycie",c.recipe.blur) {v in c.set{$0.blur = v}}
                        Flag("Proxy",proxy) {v in Lite.shared.turn(v)}
                        if c.mixed,!c.preset.pairs,c.preset.panes==nil {
                            let n = c.recipe.photos
                            Button {c.set{$0.photos = (n+1)%3}} label:{
                                HStack(spacing:6) {Image(systemName:"photo.on.rectangle").font(.system(size:15)).foregroundStyle(Shade.copper);Text([tr("Mniej zdjęć"),tr("Ile zdjęć"),tr("Więcej zdjęć")][n]).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)}
                                    .padding(.horizontal,8).frame(maxWidth:.infinity,minHeight:38).background(n==1 ? Shade.card:Shade.glow,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityLabel([tr("Mniej zdjęć"),tr("Zwykła liczba zdjęć"),tr("Więcej zdjęć")][n])
                        }
                    }.padding(.horizontal,16)
                case .look:row {ForEach(Vibe.all) {v in card("v-"+v.id,v.name,on:v.id==(c.recipe.look ?? c.preset.look ?? (c.preset.own ? "":"bez"))) {c.set{$0.look = v.id==c.preset.look ? nil:v.id}}}}
                case .words:
                    TextField("",text:Binding(get:{c.recipe.words},set:{w in c.set{$0.words = w}}),prompt:Text(c.preset.words == .trailer ? tr("Każda linia to osobna plansza"):tr("Tekst na ekranie")).foregroundStyle(Shade.faint),axis:.vertical)
                        .lineLimit(1...3).focused($writing).padding(12).background(Shade.card,in:RoundedRectangle(cornerRadius:12)).padding(.horizontal,16)
                default:
                    ScrollViewReader {bar in
                        row {
                            if !c.shelf.own.isEmpty {
                                ForEach(c.shelf.own.reversed()) {p in
                                    card(p.id,p.name,on:p.id==c.preset.id,star:true) {choose(p)}.overlay(alignment:.topLeading) {
                                        if p.id==c.preset.id {Button {leaving = true} label:{Image(systemName:"trash").font(.system(size:13)).frame(width:28,height:28).background(Shade.veil(0.65),in:Circle()).frame(width:44,height:44,alignment:.topLeading).contentShape(Rectangle())}.buttonStyle(.plain).padding(4).accessibilityLabel(tr("Usuń preset"))}
                                    }
                                }
                                Rectangle().fill(Shade.line).frame(width:1,height:72)
                            }
                            ForEach(c.built) {p in card(p.id,p.name,on:p.id==c.preset.id) {choose(p)}}
                        }.onAppear {bar.scrollTo(c.preset.id,anchor:.center)}
                    }
                }
            }.frame(height:102).disabled(c.laying)
            // The way back to the presets stays in its place, only the settings beside it scroll.
            HStack(spacing:6) {
            chip("movieclapper","Presety",nil).padding(.leading,16)
            ScrollView(.horizontal) {
                HStack(spacing:6) {
                    if c.ways {chip("photo.on.rectangle",c.way == .mix ? "Zdjęcia":c.way.title,.photos)}
                    if c.parted {chip("rectangle.split.1x2",c.recipe.line.title,.line)}
                    chip("clock",c.lasting,.length)
                    chip("music.note",c.hearing ? "Szukam rytmu":c.recipe.song.map(Picked.title) ?? tr("Muzyka"),.music)
                    chip("camera.filters",Vibe.find(c.recipe.look ?? c.preset.look)?.name ?? "Wygląd",.look)
                    chip("slider.horizontal.3","Dodatki",.extras)
                    if c.preset.words != .none {chip("textformat",c.recipe.words.isEmpty ? "Napis":String(c.recipe.words.prefix(14)),.words)}
                }.padding(.trailing,16)
            }.scrollIndicators(.hidden)
            }.frame(height:46).disabled(c.laying)
            Button(tr("Ułóż film")) {writing = false;c.lay(close)}.buttonStyle(Key(main:true)).disabled(c.dish==nil || c.laying || m.loading != nil).padding(.horizontal,16).padding(.top,4).padding(.bottom,8)
        }
        .foregroundStyle(Shade.ink).background(Shade.ground.ignoresSafeArea())
        .overlay {if let l = m.loading {Fetching(m:m,l:l)}}
        .onAppear {m.pause();c.start()}
        .onDisappear {c.close()}
        .onChange(of:phase) {_,p in if p != .active {c.halt()}}
        .onChange(of:c.recipe.song.flatMap{m.beats[$0]?.beats.count}) {c.cook()}
        .sheet(isPresented:$asking,onDismiss:{let f = next;next = nil;f?()}) {
            SongsView(m:m,from:{w in
                next = {switch w {case .files:file = true;case .photos:film = true;case .record:catching = true}};asking = false
            },take:{p in next = {if m.project.music.contains(where:{$0.path==p}) {c.use(p)} else {Task {await add(URL(fileURLWithPath:p))}}};asking = false},none:c.recipe.song==nil ? nil:{next = {c.use(nil)};asking = false})
        }
        .background {
            Color.clear.fileImporter(isPresented:$file,allowedContentTypes:[.audio]) {r in
                switch r {case .success(let u):Task {if let to = await m.copied(u) {await add(to)}};case .failure(let e):m.problem = e.localizedDescription}
            }
        }
        .background {Color.clear.photosPicker(isPresented:$film,selection:$item,matching:.videos,preferredItemEncoding:.current)}
        .onChange(of:item) {_,i in if let i {item = nil;m.sound(i) {u in await add(u)}}}
        .sheet(isPresented:$catching) {CatchView(done:"Użyj") {u in Task {await add(u)}}}
        .ask(tr("Usunąć preset „\(trName(c.preset.name))”?"),on:$leaving) {[Answer(name:"Usuń preset") {if c.preset.own {c.delete(c.preset)}}]}
        .problem($m.problem)
    }
    private func add(_ u:URL) async {
        do {let s = try await Movie.probeSound(u);m.stock {$0.addMusicSource(s)};c.use(s.path)} catch {m.problem = error.localizedDescription}
    }
    private func choose(_ p:Preset) {c.set{$0.preset = p.id}}
    private func row(@ViewBuilder _ all:()->some View)->some View {
        ScrollView(.horizontal) {HStack(spacing:8) {all()}.padding(.horizontal,16)}.scrollIndicators(.hidden)
    }
    private func card(_ id:String,_ name:String,on:Bool,star:Bool = false,_ act:@escaping ()->Void)->some View {
        Button(action:act) {
            Shade.key.overlay {if let i = c.shots[id] {Image(uiImage:i).resizable().scaledToFill()}}.frame(width:84,height:96)
                .overlay(alignment:.bottom) {
                    HStack(spacing:3) {if star {Image(systemName:"star.fill").font(.system(size:9)).foregroundStyle(Shade.gold)};Text(trName(name)).lineLimit(1).minimumScaleFactor(0.7)}
                        .font(.caption.weight(.semibold)).foregroundStyle(.white).padding(.horizontal,5).padding(.bottom,6).padding(.top,18).frame(maxWidth:.infinity).background(LinearGradient(colors:[.clear,.black.opacity(0.8)],startPoint:.top,endPoint:.bottom))
                }
                .clipShape(RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).strokeBorder(on ? Shade.copper:.clear,lineWidth:2.5)).contentShape(Rectangle())
        }.buttonStyle(.plain).id(id).accessibilityLabel(trName(name)).accessibilityAddTraits(on ? .isSelected:[])
    }
    private func chip(_ icon:String,_ name:String,_ p:Part?)->some View {
        let on = part==p
        return Button {
            writing = false
            if p == .music {part = nil;c.rest();asking = true} else {part = on ? nil:p}
        } label:{
            HStack(spacing:6) {Image(systemName:icon).foregroundStyle(Shade.copper);Text(trName(name)).lineLimit(1).frame(maxWidth:130).fixedSize()}.font(.subheadline.weight(.semibold))
                .padding(.horizontal,12).frame(height:32).background(on ? Shade.glow:Shade.card,in:RoundedRectangle(cornerRadius:10)).overlay(RoundedRectangle(cornerRadius:10).stroke(on ? Shade.copper:.clear,lineWidth:1.5)).frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
    }
}
// The user's own length: the slider finds it roughly, the buttons to a second.
private struct Span:View {
    let value:Double,range:ClosedRange<Double>,done:(Double)->Void
    @State private var held:Double?
    @State private var late:Task<Void,Never>?
    static func text(_ s:Double)->String {let n = Int(s.rounded());return n<60 ? "\(n) s":String(format:"%d:%02d",n/60,n%60)}
    private var now:Double {min(range.upperBound,max(range.lowerBound,held ?? value))}
    // Short films get more of the slider, because there a second matters.
    private var long:Double {range.upperBound-range.lowerBound}
    // The film is laid again only when the finger rests.
    private func put(_ s:Double,_ wait:Int) {
        held = min(range.upperBound,max(range.lowerBound,s.rounded()));late?.cancel()
        late = Task {try? await Task.sleep(for:.milliseconds(wait));if !Task.isCancelled,let h = held {done(h);held = nil}}
    }
    var body:some View {
        HStack(spacing:4) {
            step("minus","Krócej",-1)
            Slider(value:Binding(get:{((now-range.lowerBound)/long).squareRoot()},set:{put(range.lowerBound+$0*$0*long,300)}),in:0...1).accessibilityLabel(tr("Długość")).accessibilityValue(Self.text(now))
            step("plus","Dłużej",1)
            Text(Self.text(now)).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Shade.gold).frame(width:48,alignment:.trailing)
        }.frame(height:44)
    }
    private func step(_ icon:String,_ name:String,_ by:Double)->some View {
        Button {put(now+by,450)} label:{Image(systemName:icon).font(.system(size:15,weight:.semibold)).foregroundStyle(Shade.copper).frame(width:44,height:44).contentShape(Rectangle())}.buttonStyle(.plain).buttonRepeatBehavior(.enabled).accessibilityLabel(trName(name))
    }
}
// One way with photos, moving all the time.
private struct WayCard:View {
    let name:String,all:[UIImage],on:Bool,act:()->Void
    @Environment(\.accessibilityReduceMotion) private var calm
    var body:some View {
        Button(action:act) {
            Shade.key.overlay {
                if calm {picture(all.last)} else if !all.isEmpty {TimelineView(.periodic(from:.now,by:0.12)) {x in picture(all[Int(x.date.timeIntervalSinceReferenceDate/0.12)%all.count])}}
            }.frame(width:84,height:96)
                .overlay(alignment:.bottom) {
                    Text(trName(name)).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7).font(.caption.weight(.semibold)).foregroundStyle(.white).padding(.horizontal,5).padding(.bottom,6).padding(.top,18).frame(maxWidth:.infinity)
                        .background(LinearGradient(colors:[.clear,.black.opacity(0.8)],startPoint:.top,endPoint:.bottom))
                }
                .clipShape(RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).strokeBorder(on ? Shade.copper:.clear,lineWidth:2.5)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(trName(name)).accessibilityAddTraits(on ? .isSelected:[])
    }
    @ViewBuilder private func picture(_ i:UIImage?)->some View {if let i {Image(uiImage:i).resizable().scaledToFill()}}
}
// Shots as blocks, the beats over them, and the place where the music comes in.
private struct Tape2:View {
    @ObservedObject var c:Chef
    @State private var held:Double?
    @State private var flag:Bool?
    private static let tones:[Color] = [Shade.copper,Shade.sound,Shade.gold,Color(red:0.55,green:0.78,blue:0.55),Color(red:0.75,green:0.6,blue:0.9),Color(red:0.9,green:0.55,blue:0.6)]
    var body:some View {
        GeometryReader {g in
            let w = g.size.width,long = max(0.1,c.dish?.project.length ?? 1),drop = c.dish?.drop.map{held ?? $0}
            Canvas {x,s in
                guard let d = c.dish else {return}
                let p = d.project,order = Dictionary(p.library.enumerated().map{($1.path,$0)},uniquingKeysWith:{a,_ in a});var a = 0.0
                for clip in p.clips {
                    let b = a+clip.length,r = CGRect(x:a/long*w+0.5,y:12,width:max(1,(b-a)/long*w-1),height:s.height-12)
                    x.fill(Path(roundedRect:r,cornerRadius:3),with:.color(Self.tones[(order[clip.path] ?? 0)%Self.tones.count].opacity(0.75)))
                    // Every photo of a group has its own piece.
                    if let g = clip.show {
                        for (n,u) in g.moments.enumerated() where u-clip.start<clip.length {
                            let q = (a+u-clip.start)/long*w;x.fill(Path(CGRect(x:q+0.5,y:12,width:max(0.5,b/long*w-q-1),height:s.height-12)),with:.color(Self.tones[(n+(order[clip.path] ?? 0))%Self.tones.count]))
                        }
                        x.fill(Path(CGRect(x:a/long*w,y:12,width:1.5,height:s.height-12)),with:.color(Shade.ground))
                    }
                    a = b
                }
                for b in d.beats {x.fill(Path(CGRect(x:b.t/long*w,y:b.strong ? 1:4,width:1,height:b.strong ? 9:6)),with:.color(Shade.sound.opacity(b.strong ? 1:0.5)))}
                if let drop {
                    let q = drop/long*w
                    x.fill(Path(CGRect(x:q-1,y:0,width:2,height:s.height)),with:.color(.white))
                    x.fill(Path(ellipseIn:CGRect(x:q-6,y:0,width:12,height:12)),with:.color(.white))
                }
                x.fill(Path(roundedRect:CGRect(x:min(w-3,c.t/long*w),y:9,width:3,height:s.height-9),cornerRadius:1.5),with:.color(Shade.head))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged {d in
                let t = max(0,min(long,d.location.x/w*long))
                if flag==nil {flag = drop.map{abs($0/long*w-d.startLocation.x)<22} ?? false}
                if flag==true {held = max(1,min(long-1,t))} else {c.scrub(t)}
            }.onEnded {_ in if flag==true,let h = held {c.drop(at:h)};held = nil;flag = nil})
        }
        .accessibilityElement().accessibilityLabel(tr("Podgląd cięć")).accessibilityValue(Say.exact(c.t)+(c.dish.map{", "+Say.count($0.project.clips.count,"ujęcie","ujęcia","ujęć")} ?? ""))
    }
}

// What can be done with a film just made from a preset.
struct PresetBar:View {
    @ObservedObject var m:Montage
    let open:()->Void,save:()->Void
    var body:some View {
        if let r = m.recipe {
            HStack(spacing:6) {
                Button(action:open) {pill {Image(systemName:"movieclapper");Text(PresetShelf().all.first{$0.id==r.preset}?.name ?? tr("Preset")).lineLimit(1)}}.accessibilityLabel(tr("Zmień preset"))
                Button {m.others()} label:{pill {if m.recooking {ProgressView().controlSize(.mini)} else {Image(systemName:"shuffle")};Text(tr("Inne ujęcia")).lineLimit(1)}}.disabled(m.recooking)
                Button(action:save) {pill {Image(systemName:"star")}}.accessibilityLabel(tr("Zapisz jako preset"))
            }.buttonStyle(.plain).foregroundStyle(Shade.ink)
        }
    }
    private func pill(@ViewBuilder _ x:()->some View)->some View {HStack(spacing:6) {x()}.font(.footnote.weight(.semibold)).padding(.horizontal,12).frame(height:36).background(Shade.veil(0.6),in:Capsule()).frame(minHeight:44).contentShape(Rectangle())}
}
struct PresetSave:View {
    @ObservedObject var m:Montage
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var keep = Set(Preset.Keep.allCases)
    @FocusState private var on:Bool
    private var tidy:String {name.trimmingCharacters(in:.whitespacesAndNewlines)}
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {Text(tr("Zapisz jako preset")).font(.headline);Spacer();Sign("xmark","Zamknij") {dismiss()}}
            TextField("",text:$name,prompt:Text(tr("Nazwa")).foregroundStyle(Shade.faint)).focused($on).submitLabel(.done).padding(14).background(Shade.card,in:RoundedRectangle(cornerRadius:12))
            LazyVGrid(columns:[GridItem(.flexible(),spacing:8),GridItem(.flexible())],spacing:8) {
                ForEach(Preset.Keep.allCases,id:\.self) {k in Flag(k.rawValue,keep.contains(k)) {v in if v {keep.insert(k)} else {keep.remove(k)}}}
            }
            Spacer(minLength:0)
            Button(tr("Zapisz")) {
                do {try PresetShelf.save(Preset(m.project,String(tidy.prefix(30)),keep,beats:m.pulse.map{$0.t}));dismiss()} catch {m.problem = error.localizedDescription}
            }.buttonStyle(Key(main:true)).disabled(tidy.isEmpty || keep.isEmpty)
        }.padding(16).foregroundStyle(Shade.ink).presentationDetents([.height(370)]).presentationBackground(Shade.ground)
    }
}
