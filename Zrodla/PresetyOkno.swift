import SwiftUI
import AVFoundation

extension Studio {
    // The recipe of the film on the timeline, as long as it still begins the way the preset made it.
    var recipe:Recipe? {project.clips.first.flatMap{cooked[$0.id]}}
    var canCook:Bool {!busy && !project.library.isEmpty}
    func openPresets() {
        guard canCook else {return}
        pause();sourceViewer.dismiss();if tapping != nil {endTapping()}
        showingPresets=true
    }
    // The rhythm of one song, measured at once.
    func hearSong(_ path:String) {
        guard beats[path]==nil,!measuring.contains(path),let source=project.music.first(where:{$0.path==path}) else {return}
        measuring.insert(path)
        Task {
            do {beats[path]=try await Beats.whole(source)} catch {beats[path] = .none(error.localizedDescription)}
            measuring.remove(path)
        }
    }
    func cookProxies()->[String:URL] {useProxy ? proxies.store.map(Set(project.library.map{$0.path})):[:]}
    // Puts a composed film on the timeline as one step of history. Says no when a track is locked.
    func serve(_ d:Cook.Dish,_ r:Recipe) throws {
        guard !busy else {throw Failure.message(tr("Poczekaj na zakończenie operacji."))}
        guard !d.project.breaks(project) else {throw Failure.message(Project.shut)}
        guard let id=d.project.clips.first?.id else {return}
        cooked[id]=r;layer=nil;caption=nil;picked=[]
        if d.short {replaced=tr("Materiału wystarczyło na \(brief(d.project.length)).")}
        update(d.project,at:0,seek:0)
    }
    // The same cuts with other places of the films.
    func otherShots() {
        guard var r=recipe,!recooking,!busy,let preset=presets.all.first(where:{$0.id==r.preset}) else {return}
        r.seed+=1;recooking=true;pause();sourceViewer.dismiss()
        let base=project,known=beats,parts=sourceViewer.chosenParts,stills=stills
        Task {
            defer {recooking=false}
            do {
                let c=await Cook.gather(base,r,preset,known,parts:parts),d=try await c.serve(stills)
                // Somebody edited the film in the meantime.
                guard project==base else {return}
                try serve(d,r)
            } catch {alert=error.localizedDescription}
        }
    }
    func savePreset() {
        guard !project.clips.isEmpty else {return}
        pause();for l in project.layers where project.sort(l) == .muzyka && !l.off {hearSong(l.clip.path)}
        savingPreset=true
    }
}
func brief(_ s:Double)->String {String(format:"%d:%02d",Int(s.rounded())/60,Int(s.rounded())%60)}
extension Preset {var shownName:String {own ? name:trName(name)}}

// Tries presets on the user's films before anything goes to the timeline.
@MainActor final class Chef:ObservableObject {
    let s:Studio,player=AVPlayer()
    @Published var recipe:Recipe {didSet {if recipe != oldValue {cook()}}}
    @Published var format:Format {didSet {if format != oldValue {cook()}}}
    @Published private(set) var dish:Cook.Dish?
    @Published private(set) var trouble:String?
    @Published private(set) var t=0.0
    @Published private(set) var playing=false
    @Published private(set) var cooking=false
    @Published private(set) var seen=0        // films already looked through
    @Published private(set) var laying=false
    @Published private(set) var shots:[String:NSImage]=[:]
    @Published var quiet=false {didSet {player.isMuted=quiet}}
    // From the last change to the first picture, for tests.
    private(set) var took=0.0
    let films:[Clip],lost:Int
    private var work:Task<Void,Never>?,look:Task<Void,Never>?,end:Task<Void,Never>?,paints:Task<Void,Never>?,timer:Any?,loop:NSObjectProtocol?,wants=true,open=false
    init(_ s:Studio) {
        self.s=s;format=s.project.format
        let all=s.project.library;films=all.filter{FileManager.default.fileExists(atPath:$0.path)};lost=all.count-films.count
        var r=s.recipe ?? Recipe()
        if s.recipe==nil {r.song=s.project.layers.first{s.project.sort($0) == .muzyka}?.clip.path ?? s.project.music.last?.path}
        if let p=r.song,!s.project.music.contains(where:{$0.path==p}) || !FileManager.default.fileExists(atPath:p) {r.song=nil}
        recipe=r;fit()
        if s.recipe==nil,mostly {recipe.preset="pokaz"}
        if !choices.contains(where:{$0.id==recipe.preset}) {recipe.preset=Preset.built[0].id}
    }
    // Photo presets go first when the library is mostly photos.
    var choices:[Preset] {
        let photos=Preset.built.filter{$0.stills==true},rest=Preset.built.filter{$0.stills != true}
        return s.presets.own.reversed()+(mostly ? photos+rest:rest+photos)
    }
    private var mostly:Bool {films.filter{$0.still}.count*2>films.count}
    var mixed:Bool {films.contains{$0.still} && films.contains{!$0.still} && !preset.pairs && preset.panes==nil}
    // What happens with the photos. The choice of the preset is not written down.
    var ways:Bool {films.filter{$0.still}.count>1 && !preset.pairs && preset.panes==nil}
    var way:Way {recipe.way ?? preset.way}
    var preset:Preset {choices.first{$0.id==recipe.preset} ?? Preset.built[0]}
    var song:Clip? {recipe.song.flatMap{p in s.project.music.first{$0.path==p}}}
    var hearing:Bool {recipe.song.map(s.measuring.contains) ?? false}
    var lengths:[(Double,String)] {
        let l=song?.length;var all:[(Double,String)]=[15.0,30,60].filter{l==nil || $0<l!-0.5}.map{($0,"\(Int($0)) s")}
        if l != nil {all.append((0,tr("Całość")))}
        return all+[(-1,tr("Własna"))]
    }
    // A film is never longer than its music.
    private func fit() {
        if own,song.map({recipe.seconds<=$0.length}) ?? true,recipe.seconds>0 {return}
        own=false;if !lengths.contains(where:{$0.0==recipe.seconds}) {recipe.seconds=song==nil ? 30:0}
    }
    // The length typed by hand, in place of the ready ones.
    @Published var own=false
    var chosen:Double {own ? -1:recipe.seconds}
    func choose(_ v:Double) {
        if v>=0 {own=false;set{$0.seconds=v};return}
        guard !own else {return}
        own=true;if recipe.seconds<=0 {last(dish?.project.length ?? song?.length ?? 30)}
    }
    func last(_ v:Double) {let v=min(v.rounded(),song.map{$0.length.rounded(.down)} ?? v,Recipe.span.upperBound);if v != recipe.seconds {set{$0.seconds=v}}}
    func start() {
        guard !open else {return}
        open=true;player.actionAtItemEnd = .pause
        timer=player.addPeriodicTimeObserver(forInterval:time(0.05),queue:.main){[weak self] x in
            MainActor.assume {if let self,self.playing,let d=self.dish {self.t=min(d.project.length,max(0,x.seconds))}}
        }
        loop=NotificationCenter.default.addObserver(forName:.AVPlayerItemDidPlayToEndTime,object:nil,queue:.main){[weak self] n in
            let item=n.object as? AVPlayerItem
            MainActor.assume {if let self,item===self.player.currentItem,self.playing {self.player.seek(to:.zero,toleranceBefore:.zero,toleranceAfter:.zero);self.player.play()}}
        }
        if let p=recipe.song {s.hearSong(p)}
        cook();paint()
        let list=films,proxies=s.cookProxies()
        look=Task {[weak self] in
            var fresh=false
            for f in list {
                if f.still {if Seen.get(f.path)==nil,await Still.look(f.path) != nil {fresh=true}}
                else if Seen.get(f.path)==nil {
                    // Read here and not by the shared queue, so closing the window stops it.
                    let c=proxies[f.path].map{Clip(path:$0.path,start:f.start,end:f.end)} ?? f
                    let job=Task.detached(priority:.utility) {try await Survey.read(c)}
                    let got=try? await withTaskCancellationHandler {try await job.value} onCancel:{job.cancel()}
                    guard !Task.isCancelled else {return}
                    if let got {Seen.put(f.path,got);fresh=true}
                }
                guard let self,!Task.isCancelled else {return}
                self.seen+=1
            }
            if fresh {self?.cook()}
        }
    }
    func close() {
        for x in [work,look,end,paints] {x?.cancel()}
        open=false;playing=false;player.pause();player.replaceCurrentItem(with:nil)
        if let timer {player.removeTimeObserver(timer)};timer=nil
        if let loop {NotificationCenter.default.removeObserver(loop)};loop=nil
    }
    func use(_ song:String?) {
        var r=recipe;r.song=song;r.begin=nil;r.drop=nil;recipe=r;fit()
        if let song {s.hearSong(song)}
    }
    func set(_ f:(inout Recipe)->Void) {
        var r=recipe;f(&r)
        if r.preset != recipe.preset || r.seconds != recipe.seconds {r.drop=nil;r.begin=nil}
        recipe=r
    }
    // The place where the music comes in, moved on the strip.
    func drop(at x:Double) {guard let d=dish else {return};set{$0.begin=d.from;$0.drop=d.from+max(1,min(d.project.length-1,x))}}
    func delete(_ p:Preset) {
        do {try s.presets.delete(p.id);shots[p.id]=nil;if recipe.preset==p.id {set{$0.preset=Preset.built[0].id}}} catch {trouble=error.localizedDescription}
    }
    private var base:Project {var p=s.project;p.format=format;return p}
    func cook() {
        guard open else {return}
        work?.cancel();cooking=true
        let base=base,r=recipe,p=preset,known=s.beats,parts=s.sourceViewer.chosenParts,stills=s.stills,proxies=s.cookProxies(),cpu=s.cpu,smooth=s.smoothStore,began=Date()
        work=Task {[weak self] in
            // Quick clicks from card to card do not build a film for each.
            try? await Task.sleep(nanoseconds:120_000_000);guard !Task.isCancelled else {return}
            do {
                let c=await Cook.gather(base,r,p,known,parts:parts,look:false);let d=try await c.serve(stills);try Task.checkCancellation()
                let m=try await Movie.make(d.project,proxies:proxies,preview:true,cpu:cpu,smooth:smooth);try Task.checkCancellation()
                guard let self,self.open else {return}
                self.player.replaceCurrentItem(with:m.item());self.player.isMuted=self.quiet
                self.t=0;self.dish=d;self.trouble=nil;self.cooking=false;self.took=Date().timeIntervalSince(began)
                if self.wants,!self.laying {self.play()} else {self.rest()}
            } catch {
                guard !Task.isCancelled,let self else {return}
                self.rest();self.player.replaceCurrentItem(with:nil);self.dish=nil;self.cooking=false;self.trouble=error.localizedDescription
            }
        }
    }
    func toggle() {guard !laying else {return};wants = !playing;playing ? rest():play()}
    func rest() {playing=false;player.pause()}
    private func play() {
        guard let d=dish else {return}
        if t>=d.project.length-0.1 {t=0;player.seek(to:.zero,toleranceBefore:.zero,toleranceAfter:.zero)}
        player.play();playing=true
    }
    func scrub(_ x:Double) {
        guard let d=dish else {return}
        wants=false;rest();t=max(0,min(d.project.length-0.04,x));player.seek(to:time(t),toleranceBefore:time(0.05),toleranceAfter:time(0.05))
    }
    // Waits for all films and for the rhythm, then the film goes to the timeline.
    func lay(_ done:@escaping ()->Void) {
        guard !laying else {return}
        laying=true;trouble=nil;rest()
        end=Task {
            while seen<films.count || hearing || s.busy {try? await Task.sleep(nanoseconds:120_000_000);if Task.isCancelled {return}}
            do {
                let r=recipe,c=await Cook.gather(base,r,preset,s.beats,parts:s.sourceViewer.chosenParts),d=try await c.serve(s.stills)
                guard !Task.isCancelled else {return}
                try s.serve(d,r);laying=false;done()
            } catch {if !Task.isCancelled {laying=false;trouble=error.localizedDescription}}
        }
    }
    func stop() {end?.cancel();end=nil;laying=false}
    // Pictures on the cards, from the user's films.
    private func paint() {
        let films=Array(films.prefix(6)),jobs=choices.map{($0.id,Vibe.find($0.look)?.worn ?? $0.worn)}+Vibe.all.map{("v-"+$0.id,$0.worn)}
        paints=Task.detached(priority:.utility) {[weak self] in
            var stills:[CGImage]=[]
            for f in films {
                let g=AVAssetImageGenerator(asset:AVURLAsset(url:URL(fileURLWithPath:f.path)));g.maximumSize=CGSize(width:180,height:180);g.appliesPreferredTrackTransform=true
                g.requestedTimeToleranceBefore=time(1);g.requestedTimeToleranceAfter=time(1)
                if let i=try? await g.image(at:time(f.still ? Still.middle:f.start+f.length*0.45)).image {stills.append(i)}
                if Task.isCancelled {return}
            }
            guard !stills.isEmpty else {return}
            for (n,j) in jobs.enumerated() {
                // All looks on one picture, so they can be compared.
                guard !Task.isCancelled,let i=StyleShots.draw(j.0.hasPrefix("v-") ? stills[0]:stills[n%stills.count],Grade(),j.1,0) else {continue}
                await self?.got(j.0,i)
            }
        }
    }
    private func got(_ id:String,_ i:CGImage) {shots[id]=NSImage(cgImage:i,size:NSSize(width:i.width,height:i.height))}
}

struct PresetSheet:View {
    @ObservedObject var s:Studio
    @StateObject private var c:Chef
    @ObservedObject private var typing=Typing.shared
    @State private var words=""
    @State private var leaving:Preset?
    @FocusState private var writing:Bool
    @State private var long=""
    @FocusState private var timing:Bool
    @State private var tunes:[Tunes.Tune]=[]
    init(s:Studio,_ chef:Chef?=nil) {self.s=s;_c=StateObject(wrappedValue:chef ?? Chef(s))}
    private var status:String? {
        if c.laying {return c.seen<c.films.count ? tr("Szukam najlepszych miejsc \(c.seen+1) z \(c.films.count)"):c.hearing ? tr("Mierzę rytm…"):tr("Układam film")}
        if let t=c.trouble {return t}
        if c.seen<c.films.count {return c.films.contains{$0.still} ? tr("Oglądam filmy i zdjęcia \(c.seen+1) z \(c.films.count). Podgląd jeszcze się poprawi."):tr("Oglądam filmy \(c.seen+1) z \(c.films.count). Podgląd jeszcze się poprawi.")}
        if c.hearing {return tr("Mierzę rytm…")}
        if c.lost>0 {return tr("Pominięto plików, których brakuje na dysku: \(c.lost)")}
        if let d=c.dish,d.short {return tr("Materiału wystarczyło na \(brief(d.project.length)).")}
        if c.recipe.song != nil,c.dish != nil,c.dish!.beats.isEmpty {return tr("W tej muzyce nie słychać równego rytmu, więc cięcia są co kilka sekund.")}
        return nil
    }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:16) {
                left.frame(maxWidth:.infinity)
                ScrollView {right.padding(.trailing,10)}.frame(width:450)
            }.padding(16)
            Rule()
            HStack(spacing:10) {
                Button(tr("Zamknij")){s.showingPresets=false}.keyboardShortcut(.cancelAction)
                Spacer()
                if !s.project.clips.isEmpty {Text(tr("Zastąpi film na osi. Cofnij przywróci poprzedni.")).font(.small).foregroundColor(.faint)}
                if c.laying {Button(tr("Przerwij")){c.stop()}}
                Button(tr("Ułóż film")){keepWords();if c.own {keepLong()};c.lay{s.showingPresets=false}}.buttonStyle(KeyStyle(tone:.copper)).disabled(c.dish==nil || c.laying)
            }.padding(.horizontal,16).padding(.vertical,12)
        }
        .frame(width:980,height:600).background(Color.ground).studioLook()
        .onAppear{words=c.recipe.words;c.start()}
        .onDisappear{if writing || timing {Typing.shared.on=false};c.close()}
        .onChange(of:c.recipe.song.flatMap{s.beats[$0]?.beats.count}){_ in c.cook()}
        .alert(tr("Usunąć preset?"),isPresented:Binding(get:{leaving != nil},set:{if !$0 {leaving=nil}})){
            Button(tr("Usuń"),role:.destructive){if let p=leaving {c.delete(p)};leaving=nil}
            Button(tr("Anuluj"),role:.cancel){leaving=nil}
        } message:{Text(verbatim:leaving?.name ?? "")}
    }
    private var left:some View {
        VStack(spacing:8) {
            ZStack {
                Color.black
                Screen(player:c.player)
                if c.dish==nil,c.trouble==nil {ProgressView()}
                else if !c.playing,!c.laying,c.dish != nil {Image(systemName:"play.fill").font(.system(size:20)).foregroundColor(.white).frame(width:54,height:54).background(Circle().fill(Color.black.opacity(0.5)))}
                if c.laying {ProgressView(value:Double(min(c.seen,c.films.count)),total:Double(max(1,c.films.count))).frame(width:200).padding(16).background(RoundedRectangle(cornerRadius:8).fill(Color.black.opacity(0.7)))}
                // The player's own view takes clicks, so they are caught above it.
                Color.white.opacity(0.001).onTapGesture{writing=false;timing=false;c.toggle()}
            }.clipShape(RoundedRectangle(cornerRadius:6))
            CutStrip(c:c).frame(height:46).disabled(c.laying)
            HStack(spacing:10) {
                Button{c.toggle()} label:{Image(systemName:c.playing ? "pause.fill":"play.fill").frame(width:16)}.keyboardShortcut(.space,modifiers:[]).disabled(typing.on || c.laying || c.dish==nil).accessibilityLabel(c.playing ? tr("Pauza"):tr("Odtwórz"))
                Text(brief(c.t)+" / "+brief(c.dish?.project.length ?? 0)).font(.small.monospacedDigit()).foregroundColor(.copper).fixedSize()
                if c.cooking,!c.laying {ProgressView().controlSize(.small)}
                Text(status ?? "").font(.small).foregroundColor(c.trouble==nil ? .faint:.warn).lineLimit(2).frame(maxWidth:.infinity,alignment:.leading)
                Button{c.quiet.toggle()} label:{Image(systemName:c.quiet ? "speaker.slash.fill":"speaker.wave.2.fill").frame(width:18)}.help(c.quiet ? tr("Włącz dźwięk"):tr("Wycisz")).accessibilityLabel(c.quiet ? tr("Włącz dźwięk"):tr("Wycisz"))
            }.frame(height:30)
        }
    }
    private var right:some View {
        VStack(alignment:.leading,spacing:12) {
            Heading(tr("Presety"))
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:5),spacing:8) {
                ForEach(c.choices) {p in
                    let on=p.id==c.preset.id
                    Button{c.set{$0.preset=p.id}} label:{ShotTile(image:c.shots[p.id],title:(p.own ? "★ ":"")+p.shownName,on:on)}.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
                        .contextMenu{if p.own {Button(tr("Usuń…")){leaving=p}}}
                        .overlay(alignment:.topTrailing){
                            if p.own,on {Button{leaving=p} label:{Image(systemName:"trash").font(.system(size:10)).padding(5).background(Circle().fill(Color.black.opacity(0.7)))}.buttonStyle(.plain).padding(3).help(tr("Usuń preset")).accessibilityLabel(tr("Usuń preset"))}
                        }
                }
            }
            Grid(alignment:.leading,horizontalSpacing:12,verticalSpacing:8) {
                GridRow {Text(tr("Muzyka"));music}
                GridRow {Text(tr("Długość"));Segments(Binding(get:{c.chosen},set:{v in c.choose(v);if v<0 {long=brief(c.recipe.seconds);timing=true} else {timing=false}}),c.lengths)}
                if c.own {
                    GridRow {
                        Color.clear.frame(width:1,height:1)
                        HStack(spacing:10) {
                            TextField(tr("min:sek"),text:$long).textFieldStyle(.plain).multilineTextAlignment(.center).font(.system(size:12).monospacedDigit()).frame(width:56).focused($timing).plate(6).accessibilityLabel(tr("Własna długość"))
                                .onSubmit{timing=false}
                                .onChange(of:timing){on in Typing.shared.on=on;if !on {keepLong()}}
                                .onAppear{long=brief(c.recipe.seconds);timing=true}
                                .onDisappear{if timing {Typing.shared.on=false}}
                                .task(id:long){try? await Task.sleep(nanoseconds:700_000_000);if !Task.isCancelled,let v=Recipe.length(long) {c.last(v)}}
                            Text(tr("90 to sekundy, 1:30 to minuta i 30 sekund. Najwyżej 10 minut.")).font(.small).foregroundColor(.faint)
                        }
                    }
                }
                GridRow {Text(tr("Tempo"));Segments(Binding(get:{c.recipe.tempo},set:{v in c.set{$0.tempo=v}}),[(0,tr("Spokojniej")),(1,tr("Zwykłe")),(2,tr("Szybciej"))])}
                GridRow {Text(tr("Kształt"));Segments($c.format,Format.allCases.map{($0,$0.rawValue)})}
                if c.mixed {GridRow {Text(tr("Zdjęcia"));Segments(Binding(get:{c.recipe.photos},set:{v in c.set{$0.photos=v}}),[(0,tr("Mniej zdjęć")),(1,tr("Po równo")),(2,tr("Więcej zdjęć"))])}}
                if c.ways {
                    GridRow(alignment:.top) {
                        Text(tr("Układ zdjęć"))
                        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:3),spacing:4) {
                            ForEach(Way.allCases,id:\.self){w in
                                Button{c.set{$0.way=w==c.preset.way ? nil:w}} label:{Text(trName(w.title)).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth:.infinity)}
                                    .buttonStyle(KeyStyle(tone:c.way==w ? .steel:.plain)).controlSize(.small).accessibilityAddTraits(c.way==w ? .isSelected:[])
                            }
                        }
                    }
                }
                if c.preset.words != .none {
                    GridRow(alignment:.top) {
                        Text(tr("Tekst"))
                        TextField(c.preset.words == .trailer ? tr("Każda linia to osobna plansza"):tr("Tekst na ekranie"),text:$words,axis:.vertical).lineLimit(2...4).textFieldStyle(.plain).focused($writing).plate(6)
                            .onChange(of:writing){on in Typing.shared.on=on;if !on {keepWords()}}
                            .task(id:words){try? await Task.sleep(nanoseconds:600_000_000);if !Task.isCancelled {keepWords()}}
                    }
                }
                GridRow {
                    Text(tr("Dodatki"))
                    HStack(spacing:14) {
                        Toggle(tr("Ruch napisów"),isOn:Binding(get:{c.recipe.moving},set:{v in c.set{$0.moving=v}}))
                        Toggle(tr("Dźwięki na cięciach"),isOn:Binding(get:{c.recipe.sounds},set:{v in c.set{$0.sounds=v}}))
                        Toggle(tr("Rozmycie"),isOn:Binding(get:{c.recipe.blur},set:{v in c.set{$0.blur=v}}))
                    }.font(.small)
                }
            }.font(.system(size:12))
            Heading(tr("Wygląd"))
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:6),spacing:8) {
                ForEach(Vibe.all) {v in
                    let on=v.id==(c.recipe.look ?? c.preset.look ?? (c.preset.own ? "":"bez"))
                    // A saved preset brings its own look back when its chosen tile is clicked again.
                    Button{c.set{$0.look=v.id==c.preset.look || (on && c.preset.own) ? nil:v.id}} label:{ShotTile(image:c.shots["v-"+v.id],title:trName(v.name),on:on)}.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
                }
            }
        }.disabled(c.laying)
    }
    private func keepWords() {if c.recipe.words != words {c.set{$0.words=String(words.prefix(1000))}}}
    // What cannot be read goes back to the last good length.
    private func keepLong() {if let v=Recipe.length(long) {c.last(v)};long=brief(c.recipe.seconds)}
    private var music:some View {
        Menu(c.song.map{Tunes.title($0.path)} ?? tr("Bez muzyki")) {
            ForEach(s.project.music) {m in Button(Tunes.title(m.path)){c.use(m.path)}.disabled(!FileManager.default.fileExists(atPath:m.path))}
            Divider()
            if !tunes.isEmpty {Menu(tr("Moje utwory")){ForEach(tunes){t in Button(t.name){borrow(t)}}}}
            Button(tr("Z pliku…")){pick()}
            Button(tr("Bez muzyki")){c.use(nil)}
        }.frame(maxWidth:300).task{tunes=await s.tunes.all()}
    }
    private func borrow(_ t:Tunes.Tune) {c.rest();Task {do {c.use(try await s.borrow(t))} catch {s.alert=error.localizedDescription}}}
    private func pick() {
        c.rest()
        let panel=NSOpenPanel();panel.allowedContentTypes=[.audio,.movie];panel.prompt=tr("Dodaj muzykę");panel.allowsMultipleSelection=false
        panel.message=tr("Utwory trafią do biblioteki w całości.")
        panel.begin {status in
            guard status == .OK,let u=panel.url else {return}
            Task {
                await s.addMusic([u],toTimeline:false)
                if let a=s.project.music.first(where:{Movie.sameFile($0.path,u.path)}) {c.use(a.path)}
            }
        }
    }
}
// Shots as blocks, the beats over them, and the place where the music comes in.
private struct CutStrip:View {
    @ObservedObject var c:Chef
    @State private var held:Double?
    @State private var flag:Bool?
    private static let tones:[Color]=[.copper,.sound,.gold,Color(red:0.55,green:0.78,blue:0.55),Color(red:0.75,green:0.6,blue:0.9),Color(red:0.9,green:0.55,blue:0.6)]
    var body:some View {
        GeometryReader {g in
            let w=g.size.width,long=max(0.1,c.dish?.project.length ?? 1),drop=c.dish?.drop.map{held ?? $0}
            Canvas {x,size in paint(&x,size,w,long,drop)}
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged {d in
                let t=max(0,min(long,d.location.x/w*long))
                if flag==nil {flag=drop.map{abs($0/long*w-d.startLocation.x)<12} ?? false}
                if flag==true {held=max(1,min(long-1,t))} else {c.scrub(t)}
            }.onEnded {_ in if flag==true,let h=held {c.drop(at:h)};held=nil;flag=nil})
        }
        .help(c.dish?.drop==nil ? tr("Kliknij, aby zobaczyć to miejsce"):tr("Przesuń białą kreskę tam, gdzie muzyka mocno wchodzi"))
        .accessibilityElement().accessibilityLabel(tr("Podgląd cięć")).accessibilityValue(brief(c.t))
    }
    private func paint(_ x:inout GraphicsContext,_ size:CGSize,_ w:Double,_ long:Double,_ drop:Double?) {
        guard let d=c.dish else {return}
        let p=d.project,order=Dictionary(p.library.enumerated().map{($1.path,$0)},uniquingKeysWith:{a,_ in a});var a=0.0
        for clip in p.clips {
            let b=a+clip.length,r=CGRect(x:a/long*w+0.5,y:12,width:max(1,(b-a)/long*w-1),height:size.height-12)
            x.fill(Path(roundedRect:r,cornerRadius:3),with:.color(Self.tones[(order[clip.path] ?? 0)%Self.tones.count].opacity(0.75)));a=b
        }
        for b in d.beats {x.fill(Path(CGRect(x:b.t/long*w,y:b.strong ? 1:4,width:1,height:b.strong ? 9:6)),with:.color(Color.sound.opacity(b.strong ? 1:0.5)))}
        if let drop {
            let q=drop/long*w
            x.fill(Path(CGRect(x:q-1,y:0,width:2,height:size.height)),with:.color(.white))
            x.fill(Path(ellipseIn:CGRect(x:q-6,y:0,width:12,height:12)),with:.color(.white))
        }
        x.fill(Path(roundedRect:CGRect(x:min(w-3,c.t/long*w),y:9,width:3,height:size.height-9),cornerRadius:1.5),with:.color(.head))
    }
}
// What can be done with a film just made from a preset.
struct PresetBar:View {
    @ObservedObject var s:Studio
    var body:some View {
        if let r=s.recipe,!s.sourceViewer.inline {
            HStack(spacing:8) {
                Button{s.openPresets()} label:{Label(s.presets.all.first{$0.id==r.preset}?.shownName ?? tr("Preset"),systemImage:"film")}.help(tr("Otwiera presety z tymi samymi ustawieniami"))
                Button{s.otherShots()} label:{Label(tr("Inne ujęcia"),systemImage:"shuffle")}.disabled(s.recooking || !s.presets.all.contains{$0.id==r.preset}).help(tr("Te same cięcia z innymi fragmentami filmów"))
                Button{s.savePreset()} label:{Image(systemName:"star")}.help(tr("Zapisz jako preset")).accessibilityLabel(tr("Zapisz jako preset"))
                if s.recooking {ProgressView().controlSize(.small)}
                Spacer()
            }.controlSize(.small).padding(.horizontal,14).padding(.vertical,6)
            Rule()
        }
    }
}
struct PresetSave:View {
    @ObservedObject var s:Studio
    @State private var name=""
    @State private var keep=Set(Preset.Keep.allCases)
    @State private var problem:String?
    private var tidy:String {name.trimmingCharacters(in:.whitespacesAndNewlines)}
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(tr("Zapisz jako preset")).font(.title2.bold())
            TextField(tr("Nazwa"),text:$name).textFieldStyle(.roundedBorder)
            Text(tr("Co zapamiętać")).foregroundColor(.faint)
            LazyVGrid(columns:[GridItem(.flexible(),alignment:.leading),GridItem(.flexible(),alignment:.leading)],alignment:.leading,spacing:10) {
                ForEach(Preset.Keep.allCases,id:\.self) {k in Toggle(trName(k.rawValue),isOn:Binding(get:{keep.contains(k)},set:{if $0 {keep.insert(k)} else {keep.remove(k)}}))}
            }
            if !s.measuring.isEmpty {Text(tr("Mierzę rytm…")).font(.small).foregroundColor(.faint)}
            if let problem {Text(problem).font(.small).foregroundColor(.warn)}
            HStack {
                Spacer()
                Button(tr("Anuluj")){s.savingPreset=false}.keyboardShortcut(.cancelAction)
                Button(tr("Zapisz")){
                    do {
                        try s.presets.save(Preset(s.project,String(tidy.prefix(30)),keep,beats:s.project.pulse(s.beats).map{$0.t}))
                        s.savingPreset=false;s.note=tr("Zapisano preset „")+String(tidy.prefix(30))+"”"
                    } catch {problem=error.localizedDescription}
                }.buttonStyle(KeyStyle(tone:.copper)).keyboardShortcut(.defaultAction).disabled(tidy.isEmpty || keep.isEmpty || !s.measuring.isEmpty)
            }
        }.padding(22).frame(width:440).background(Color.ground).studioLook()
    }
}
