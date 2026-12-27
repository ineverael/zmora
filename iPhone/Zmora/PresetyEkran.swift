import SwiftUI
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
        if d.short {problem = "Materiału wystarczyło na "+Say.short(d.project.length)+"."}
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
    @Published var quiet = false {didSet {stage.player?.isMuted = quiet}}
    private var work:Task<Void,Never>?,look:Task<Void,Never>?,end:Task<Void,Never>?,link:CADisplayLink?,wants = true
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
    var preset:Preset {shelf.all.first{$0.id==recipe.preset} ?? Preset.built[0]}
    var song:Clip? {recipe.song.flatMap{p in m.project.music.first{$0.path==p}}}
    var hearing:Bool {recipe.song.map(m.beating.contains) ?? false}
    var lengths:[(Double,String)] {
        let s = song?.length;return [15,30,60].filter{s==nil || $0<s!-0.5}.map{($0,"\(Int($0)) s")}+(s==nil ? []:[(0,"Cały utwór")])
    }
    // A film is never longer than its music.
    private func fit() {if !lengths.contains(where:{$0.0==recipe.seconds}) {recipe.seconds = song==nil ? 30:0}}
    func start() {
        if let s = recipe.song {m.hear(s)}
        cook();paint()
        let list = films
        look = Task {[weak self] in
            for f in list {
                if f.still {_ = await Still.look(f.path)}
                else if Seen.get(f.path)==nil {
                    var r = await Survey.shared.ask(f)
                    while r==nil {try? await Task.sleep(for:.milliseconds(250));if Task.isCancelled {return};r = await Survey.shared.ask(f)}
                    if case .success(let all)? = r {Seen.put(f.path,all)}
                }
                guard let self,!Task.isCancelled else {return}
                seen += 1
            }
            self?.cook()
        }
    }
    func close() {work?.cancel();look?.cancel();end?.cancel();link?.invalidate();link = nil;stage.clear();Awake.keep("preset",false)}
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
        work?.cancel()
        let base = base,r = recipe,p = preset,known = m.beats
        work = Task {[weak self] in
            // Quick taps from card to card do not build a film for each.
            try? await Task.sleep(for:.milliseconds(120));guard !Task.isCancelled else {return}
            do {
                let c = await Cook.gather(base,r,p,known);let d = try await c.serve()
                try Task.checkCancellation()
                let movie = try await Movie.make(d.project,preview:true);try Task.checkCancellation()
                guard let self else {return}
                try await stage.put(movie.item()) {0}
                try Task.checkCancellation()
                stage.player?.isMuted = quiet
                t = 0;dish = d;trouble = nil
                if wants {play()} else {rest()}
            } catch is CancellationError {} catch {guard !Task.isCancelled,let self else {return};rest();stage.clear();dish = nil;trouble = error.localizedDescription}
        }
    }
    func toggle() {wants = !playing;playing ? rest():play()}
    func halt() {wants = false;rest()}
    func rest() {playing = false;stage.pause();link?.invalidate();link = nil}
    private func play() {
        guard dish != nil else {return}
        stage.play();playing = true;link?.invalidate()
        let l = CADisplayLink(target:Beat{[weak self] in self?.tick()},selector:#selector(Beat.go));l.add(to:.main,forMode:.common);link = l
    }
    private func tick() {
        guard let d = dish else {return}
        t = min(d.project.length,stage.seconds)
        if stage.still {if d.project.length-t<0.12 {stage.seek(0,exact:true);stage.play()} else {rest()}}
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
}

struct PresetView:View {
    private enum Part {case length,music,tempo,look,words,photos,extras}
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
    @FocusState private var writing:Bool
    @Environment(\.scenePhase) private var phase
    init(m:Montage,close:@escaping ()->Void) {self.m = m;self.close = close;_c = StateObject(wrappedValue:Chef(m))}
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:0) {
                Sign("chevron.left","Wróć") {close()}
                Text("Preset").font(.headline).frame(maxWidth:.infinity).padding(.leading,52).accessibilityAddTraits(.isHeader)
                Sign(c.quiet ? "speaker.slash.fill":"speaker.wave.2.fill",c.quiet ? "Włącz dźwięk":"Wycisz") {c.quiet.toggle()}
                Button {let all:[Format] = [.tall,.wide,.square];c.format = all[((all.firstIndex(of:c.format) ?? -1)+1)%3]} label:{Text(c.format.rawValue).font(.subheadline.weight(.semibold).monospacedDigit()).frame(width:52,height:32).background(Shade.key,in:RoundedRectangle(cornerRadius:8)).frame(minHeight:44)}.buttonStyle(.plain).accessibilityLabel("Format "+c.format.rawValue)
            }.padding(.leading,4).padding(.trailing,12).frame(height:52).disabled(c.laying)
            ZStack {
                StageView(stage:c.stage)
                if let t = c.trouble {Text(t).font(.subheadline).multilineTextAlignment(.center).padding(24)}
                else if c.dish==nil {ProgressView()}
                else if !c.playing,!c.laying {Image(systemName:"play.fill").font(.system(size:22)).foregroundStyle(.white).frame(width:60,height:60).background(.black.opacity(0.5),in:Circle()).allowsHitTesting(false)}
                if c.laying {
                    VStack(spacing:12) {
                        Text(c.seen<c.films.count ? "Szukam najlepszych miejsc \(c.seen+1) z \(c.films.count)":c.hearing ? "Szukam rytmu":"Układam film").font(.headline).monospacedDigit()
                        ProgressView(value:Double(min(c.seen,c.films.count)),total:Double(max(1,c.films.count))).frame(width:200)
                        Button("Przerwij") {c.stop()}.foregroundStyle(Shade.copper).frame(minWidth:88,minHeight:44)
                    }.padding(20).background(Shade.card,in:RoundedRectangle(cornerRadius:14))
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity).background(.black).contentShape(Rectangle())
            .onTapGesture {if writing {writing = false} else if !c.laying {c.toggle()}}
            .accessibilityElement(children:.contain)
            Tape2(c:c).frame(height:46).padding(.horizontal,16).padding(.vertical,8).disabled(c.laying)
            Group {
                switch part {
                case .length:Choice(all:c.lengths,now:c.recipe.seconds) {s in c.set{$0.seconds = s}}.padding(.horizontal,16)
                case .tempo:Choice(all:[(0,"Spokojniej"),(1,"Zwykłe"),(2,"Szybciej")],now:c.recipe.tempo) {s in c.set{$0.tempo = s}}.padding(.horizontal,16)
                case .photos:Choice(all:[(0,"Mniej zdjęć"),(1,"Zwykle"),(2,"Więcej zdjęć")],now:c.recipe.photos) {s in c.set{$0.photos = s}}.padding(.horizontal,16)
                case .extras:
                    HStack(spacing:6) {
                        Flag("Ruch napisów",c.recipe.moving) {v in c.set{$0.moving = v}}
                        Flag("Dźwięki",c.recipe.sounds) {v in c.set{$0.sounds = v}}
                        Flag("Rozmycie",c.recipe.blur) {v in c.set{$0.blur = v}}
                    }.padding(.horizontal,16)
                case .look:row {ForEach(Vibe.all) {v in card("v-"+v.id,v.name,on:v.id==(c.recipe.look ?? c.preset.look ?? (c.preset.own ? "":"bez"))) {c.set{$0.look = v.id==c.preset.look ? nil:v.id}}}}
                case .words:
                    TextField("",text:Binding(get:{c.recipe.words},set:{w in c.set{$0.words = w}}),prompt:Text(c.preset.words == .trailer ? "Każda linia to osobna plansza":"Tekst na ekranie").foregroundStyle(Shade.faint),axis:.vertical)
                        .lineLimit(1...3).focused($writing).padding(12).background(Shade.card,in:RoundedRectangle(cornerRadius:12)).padding(.horizontal,16)
                default:
                    ScrollViewReader {bar in
                        row {
                            if !c.shelf.own.isEmpty {
                                ForEach(c.shelf.own.reversed()) {p in
                                    card(p.id,p.name,on:p.id==c.preset.id,star:true) {choose(p)}.overlay(alignment:.topLeading) {
                                        if p.id==c.preset.id {Button {leaving = true} label:{Image(systemName:"trash").font(.system(size:13)).frame(width:28,height:28).background(.black.opacity(0.65),in:Circle()).frame(width:44,height:44,alignment:.topLeading).contentShape(Rectangle())}.buttonStyle(.plain).padding(4).accessibilityLabel("Usuń preset")}
                                    }
                                }
                                Rectangle().fill(Shade.line).frame(width:1,height:72)
                            }
                            ForEach(c.built) {p in card(p.id,p.name,on:p.id==c.preset.id) {choose(p)}}
                        }.onAppear {bar.scrollTo(c.preset.id,anchor:.center)}
                    }
                }
            }.frame(height:102).disabled(c.laying)
            ScrollView(.horizontal) {
                HStack(spacing:6) {
                    chip("clock",c.lengths.first{$0.0==c.recipe.seconds}?.1 ?? "",.length)
                    chip("music.note",c.hearing ? "Szukam rytmu":c.recipe.song.map(Picked.title) ?? "Muzyka",.music)
                    chip("metronome",["Spokojniej","Tempo","Szybciej"][c.recipe.tempo],.tempo)
                    chip("camera.filters",Vibe.find(c.recipe.look ?? c.preset.look)?.name ?? "Wygląd",.look)
                    chip("slider.horizontal.3","Dodatki",.extras)
                    if c.mixed,!c.preset.pairs {chip("photo.on.rectangle",["Mniej zdjęć","Zdjęcia","Więcej zdjęć"][c.recipe.photos],.photos)}
                    if c.preset.words != .none {chip("textformat",c.recipe.words.isEmpty ? "Napis":String(c.recipe.words.prefix(14)),.words)}
                }.padding(.horizontal,16)
            }.scrollIndicators(.hidden).frame(height:52).disabled(c.laying)
            Button("Ułóż film") {writing = false;c.lay(close)}.buttonStyle(Key(main:true)).disabled(c.dish==nil || c.laying || m.loading != nil).padding(.horizontal,16).padding(.top,4).padding(.bottom,8)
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
        .ask("Usunąć preset „"+c.preset.name+"”?",on:$leaving) {[Answer(name:"Usuń preset") {if c.preset.own {c.delete(c.preset)}}]}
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
            Color(white:0.13).overlay {if let i = c.shots[id] {Image(uiImage:i).resizable().scaledToFill()}}.frame(width:84,height:96)
                .overlay(alignment:.bottom) {
                    HStack(spacing:3) {if star {Image(systemName:"star.fill").font(.system(size:9)).foregroundStyle(Shade.gold)};Text(name).lineLimit(1).minimumScaleFactor(0.7)}
                        .font(.caption.weight(.semibold)).foregroundStyle(.white).padding(.horizontal,5).padding(.bottom,6).padding(.top,18).frame(maxWidth:.infinity).background(LinearGradient(colors:[.clear,.black.opacity(0.8)],startPoint:.top,endPoint:.bottom))
                }
                .clipShape(RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).strokeBorder(on ? Shade.copper:.clear,lineWidth:2.5)).contentShape(Rectangle())
        }.buttonStyle(.plain).id(id).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected:[])
    }
    private func chip(_ icon:String,_ name:String,_ p:Part)->some View {
        let on = part==p
        return Button {
            writing = false
            if p == .music {c.rest();asking = true} else {part = on ? nil:p}
        } label:{
            HStack(spacing:6) {Image(systemName:icon).foregroundStyle(Shade.copper);Text(name).lineLimit(1).frame(maxWidth:130).fixedSize()}.font(.subheadline.weight(.semibold))
                .padding(.horizontal,12).frame(height:38).background(on ? Shade.glow:Shade.card,in:RoundedRectangle(cornerRadius:10)).overlay(RoundedRectangle(cornerRadius:10).stroke(on ? Shade.copper:.clear,lineWidth:1.5)).frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
    }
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
                    x.fill(Path(roundedRect:r,cornerRadius:3),with:.color(Self.tones[(order[clip.path] ?? 0)%Self.tones.count].opacity(0.75)));a = b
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
        .accessibilityElement().accessibilityLabel("Podgląd cięć").accessibilityValue(Say.exact(c.t)+(c.dish.map{", "+Say.count($0.project.clips.count,"ujęcie","ujęcia","ujęć")} ?? ""))
    }
}

// What can be done with a film just made from a preset.
struct PresetBar:View {
    @ObservedObject var m:Montage
    let open:()->Void,save:()->Void
    var body:some View {
        if let r = m.recipe {
            HStack(spacing:6) {
                Button(action:open) {pill {Image(systemName:"movieclapper");Text(PresetShelf().all.first{$0.id==r.preset}?.name ?? "Preset").lineLimit(1)}}.accessibilityLabel("Zmień preset")
                Button {m.others()} label:{pill {if m.recooking {ProgressView().controlSize(.mini)} else {Image(systemName:"shuffle")};Text("Inne ujęcia").lineLimit(1)}}.disabled(m.recooking)
                Button(action:save) {pill {Image(systemName:"star")}}.accessibilityLabel("Zapisz jako preset")
            }.buttonStyle(.plain).foregroundStyle(Shade.ink)
        }
    }
    private func pill(@ViewBuilder _ x:()->some View)->some View {HStack(spacing:6) {x()}.font(.footnote.weight(.semibold)).padding(.horizontal,12).frame(height:36).background(.black.opacity(0.6),in:Capsule()).frame(minHeight:44).contentShape(Rectangle())}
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
            HStack {Text("Zapisz jako preset").font(.headline);Spacer();Sign("xmark","Zamknij") {dismiss()}}
            TextField("",text:$name,prompt:Text("Nazwa").foregroundStyle(Shade.faint)).focused($on).submitLabel(.done).padding(14).background(Shade.card,in:RoundedRectangle(cornerRadius:12))
            LazyVGrid(columns:[GridItem(.flexible(),spacing:8),GridItem(.flexible())],spacing:8) {
                ForEach(Preset.Keep.allCases,id:\.self) {k in Flag(k.rawValue,keep.contains(k)) {v in if v {keep.insert(k)} else {keep.remove(k)}}}
            }
            Spacer(minLength:0)
            Button("Zapisz") {
                do {try PresetShelf.save(Preset(m.project,String(tidy.prefix(30)),keep,beats:m.pulse.map{$0.t}));dismiss()} catch {m.problem = error.localizedDescription}
            }.buttonStyle(Key(main:true)).disabled(tidy.isEmpty || keep.isEmpty)
        }.padding(16).foregroundStyle(Shade.ink).presentationDetents([.height(370)]).presentationBackground(Shade.ground)
    }
}
