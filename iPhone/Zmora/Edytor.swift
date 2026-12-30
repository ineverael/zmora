import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct EditorView:View {
    @ObservedObject var m:Montage
    let leave:()->Void
    @State private var picking = false
    @State private var shape = false
    @State private var sending = false
    @State private var items:[PhotosPickerItem] = []
    @State private var waiting:[PhotosPickerItem] = []     // among them are Live Photos
    @State private var living = false
    @State private var talk:TalkForm?
    @State private var trial = Trial()
    @State private var songFile = false
    @State private var songFilm = false
    @State private var swapping = false     // the new song takes the place of the chosen one
    @State private var asking = false
    @State private var banking = false      // the song window opens on short sounds
    @State private var next:(()->Void)?     // what to do when the sheet with songs is gone
    @State private var catching = false     // music from another app
    @State private var film:PhotosPickerItem?
    @State private var words = false
    @State private var helping = false
    @State private var presets = false
    @State private var saving = false
    @State private var risen = 0.0          // height of a panel that lies over the timeline
    @AppStorage("panelsClear") private var glass = false
    @AppStorage("menuKind") private var kind = MenuKind.side
    @State private var wheel = WheelHand()
    @State private var led = false      // a finger that began on the film leads the wheel
    @GestureState private var held = false
    @State private var menus = false
    @State private var toPlace = false  // the settings close, and then the button is put in its place
    @State private var placing = false
    @State private var area = 800.0     // height of the whole screen without its margins
    @State private var proxies = false
    private var thumb:Bool {kind != .plain}        // the menu lies on the film, or in the old row at the bottom
    private var round:Bool {kind.round}
    @AppStorage("menuLeft") private var left = false
    @AppStorage("wheelFull") private var full = false
    @AppStorage("wheelRemote") private var remote = false
    // What the menu at the edge sets by itself needs no panel. While writing, the panel is only a bar over the keyboard.
    private var aside:Bool {round && full && !m.typing && m.panel?.scaled==true}
    @AppStorage("filmGround") private var around = FilmGround.auto
    private var over:Bool {(glass || thumb) && m.panel != nil && !m.typing && !aside}
    // Such a panel is sometimes taller than the timeline with its tools. The rest is taken from the film.
    private var lift:Double {over ? max(0,risen-Strip.tall(m.project,m.unfolded)-(thumb ? 0:Tools.height)+Tools.lower):0}
    @Environment(\.scenePhase) private var phase
    private var empty:Bool {m.project.clips.isEmpty}
    var body:some View {
        ZStack {
            if m.browsing {LibraryView(m:m,add:{picking = true},preset:{presets = true},leave:leave).transition(.move(edge:.bottom))} else {montage}
        }
        .background(Shade.ground.ignoresSafeArea()).animation(.easeOut(duration:0.22),value:m.browsing)
        .photosPicker(isPresented:$picking,selection:$items,maxSelectionCount:100,selectionBehavior:.ordered,matching:.any(of:[.videos,.images]),preferredItemEncoding:.current)
        .onChange(of:items) {_,i in if !i.isEmpty {items = [];if i.contains(where:{$0.isLive}) {waiting = i;Task {try? await Task.sleep(for:.milliseconds(500));living = true}} else {m.add(i)}}}
        .onChange(of:phase) {_,p in if p != .active {m.pause();trial.pause()};if p == .background {m.away = true;Lite.shared.left(true)} else if p == .active {m.away = false;Lite.shared.left(false)}}
        .onAppear {trial.trouble = {m.problem = $0};if m.fresh,m.project.library.isEmpty {Task {try? await Task.sleep(for:.milliseconds(350));picking = true}}}
        .problem($m.problem)
        .ask("Live Photos: "+"\(waiting.filter{$0.isLive}.count)",note:"Jako zdjęcia są ostrzejsze. Jako filmy trwają około 3 sekund i ruszają się naprawdę.",on:$living) {
            [Answer(name:"Dodaj jako zdjęcia") {m.add(waiting);waiting = []},Answer(name:"Dodaj jako filmy",main:false) {m.add(waiting,living:true);waiting = []}]
        }
        .fullScreenCover(isPresented:$presets) {PresetView(m:m) {presets = false}}
        .sheet(isPresented:$saving) {PresetSave(m:m)}
    }
    private func preset() {m.pause();presets = true}
    private func library() {m.pause();if m.panel != nil {m.closePanel()};talk = nil;m.browsing = true}
    private var montage:some View {
        ZStack(alignment:.bottom) {
            // The keyboard of the talk does not squeeze the film.
            screen.ignoresSafeArea(talk==nil && !over ? []:.keyboard,edges:.bottom)
            if placing {placer}
            if round,remote,talk==nil,!m.typing,!m.hearing,!over,!empty,!menus,m.loading==nil {
                WheelCorner(wheel:wheel,left:left,tool:aside,busy:m.helper.chat.busy,usual:edge,placing:placing,playing:m.playing,grab:{if !wheel.open || m.panel != nil {m.pause()}}) {if m.panel != nil {m.closePanel();wheel.open = true} else {withAnimation(.easeOut(duration:0.15)) {wheel.shut()}}}
                    .transition(.opacity)
            }
            Color.clear.frame(maxHeight:.infinity).allowsHitTesting(false).onGeometryChange(for:Double.self) {$0.size.height} action:{area = $0}
            if talk != nil {TalkOver(m:m,h:m.helper,c:m.helper.chat,trial:trial,form:$talk).padding(.top,talk == .large ? 56:0).transition(.move(edge:.bottom)).zIndex(1)}
            if over,let p = m.panel {PanelView(m:m,panel:p,over:true) {swapping = true;asking = true}.onGeometryChange(for:Double.self) {$0.size.height} action:{risen = $0}.transition(.move(edge:.bottom)).zIndex(1)}
        }
        // The next window can open only after this one is gone.
        .sheet(isPresented:$asking,onDismiss:{banking = false;let f = next;next = nil;f?()}) {
            SongsView(m:m,open:$banking) {w in
                next = {switch w {case .files:songFile = true;case .photos:songFilm = true;case .record:catching = true}};asking = false
            } take:{p in
                // A recording stays only for editing, the same as when it was made.
                next = {Task {await m.addSong(URL(fileURLWithPath:p),replacing:swapping,guide:Picked.recorded(p))}};asking = false
            } bank:{s in next = {m.addSound(s)};asking = false} noise:{t in next = {Task {await m.addNoise(t)}};asking = false}
        }
        .background {
            Color.clear.fileImporter(isPresented:$songFile,allowedContentTypes:[.audio]) {r in
                switch r {case .success(let u):m.addSong(file:u,replacing:swapping);case .failure(let e):m.problem = e.localizedDescription}
            }
        }
        .background {
            Color.clear.fileImporter(isPresented:$words,allowedContentTypes:[UTType(filenameExtension:"srt") ?? .plainText,.plainText]) {r in
                switch r {case .success(let u):m.subtitles(u);case .failure(let e):m.problem = e.localizedDescription}
            }
        }
        .background {Color.clear.photosPicker(isPresented:$songFilm,selection:$film,matching:.videos,preferredItemEncoding:.current)}
        .onChange(of:film) {_,i in if let i {m.addSong(i,replacing:swapping);film = nil}}
        .sheet(isPresented:$shape) {
            VStack(alignment:.leading,spacing:16) {
                HStack {Text(tr("Ustawienia filmu")).font(.headline);Spacer();Button(tr("Gotowe")) {shape = false}.fontWeight(.semibold).foregroundStyle(Shade.copper).frame(minHeight:44)}
                ShapePicker(format:Binding(get:{m.project.format},set:{f in m.reshape(f)}),fps:Binding(get:{m.project.fps},set:{r in m.change {$0.fps = r}}))
                Spacer(minLength:0)
            }.padding(16).foregroundStyle(Shade.ink).presentationDetents([.height(320)]).presentationBackground(Shade.ground).presentationBackgroundInteraction(.enabled)
        }
        .sheet(isPresented:$menus,onDismiss:{wheel.shut();if toPlace {toPlace = false;withAnimation(.easeOut(duration:0.2)) {placing = true}}}) {MenuSettings(place:{toPlace = true;menus = false}) {menus = false}}
        .sheet(isPresented:$proxies) {LightSettings {proxies = false}}
        .onChange(of:kind) {if menus {sample()}}
        .sheet(item:$m.reel) {r in CutView(r,place:r.layer.map{id in {m.chop(id,$0)}})}
        .sheet(isPresented:$m.listing) {TitleList(m:m)}
        .sheet(isPresented:$catching) {CatchView {u in Task {await m.addSong(u,replacing:swapping,guide:true)}}}
        .fullScreenCover(isPresented:$helping) {HelpView()}
        .fullScreenCover(isPresented:$sending) {SendView(project:m.project)}
    }
    private var screen:some View {
        VStack(spacing:0) {
            if !thumb {HStack(spacing:4) {
                Sign("chevron.left","Wróć do projektów",leave)
                Text(m.project.name ?? "").font(.headline).lineLimit(1).frame(maxWidth:.infinity)
                Button(tr("Eksport")) {m.pause();sending = true}.buttonStyle(Key(main:true,height:32)).frame(width:88).disabled(empty || m.loading != nil)
            }.padding(.leading,4).padding(.trailing,12).frame(height:44)}
            ZStack {
                StageView(stage:m.stage)
                if empty,m.loading==nil {
                    VStack(spacing:16) {
                        Text(tr("Oś jest pusta")).font(.headline)
                        Button(tr("Otwórz bibliotekę")) {library()}.buttonStyle(Key(main:true)).frame(width:220)
                    }.padding(24)
                } else if !empty,!round,!m.playing,m.loading==nil,m.panel==nil,m.titled==nil {
                    Image(systemName:"play.fill").font(.system(size:18)).foregroundStyle(Shade.ink).frame(width:46,height:46).background(Shade.veil(0.5),in:Circle()).allowsHitTesting(false).accessibilityHidden(true)
                }
                if let l = m.loading {Fetching(m:m,l:l)}
                VoiceBar(m:m,v:m.voice)
                if let n = m.note {Text(n).font(.footnote.weight(.semibold)).padding(.horizontal,14).padding(.vertical,9).background(Shade.veil(0.75),in:Capsule()).frame(maxHeight:.infinity,alignment:.top).padding(.top,54).allowsHitTesting(false)}
                if let w = m.working {
                    HStack(spacing:10) {ProgressView().controlSize(.small);Text(trName(w.name)+", "+percent(w.part)).font(.footnote).monospacedDigit()}
                        .padding(.horizontal,14).padding(.vertical,9).background(Shade.veil(0.7),in:Capsule()).frame(maxHeight:.infinity,alignment:.top).padding(.top,12).allowsHitTesting(false)
                } else if !m.playing,m.loading==nil,talk==nil {LightPill().frame(maxHeight:.infinity,alignment:.top).padding(.top,12)}
            }.frame(maxWidth:.infinity,maxHeight:.infinity).background(around.color).contentShape(Rectangle()).onTapGesture {if m.typing {m.writing = nil} else if !empty {m.toggle()}}
            // The wheel opens where the thumb is. Held, it takes the way of the thumb.
            .highPriorityGesture(DragGesture(minimumDistance:0).updating($held) {_,x,_ in x = true}.onChanged {d in wheel.touch(d,can:talk==nil && !m.typing && m.loading==nil && m.panel==nil && !menus) {m.pause();led = true}}.onEnded {d in led = false;if wheel.lift() {touched(d.location)}},isEnabled:round && !m.typing && (m.panel != .frame || led) && !over)
            .onChange(of:held) {_,on in if !on {Task {try? await Task.sleep(for:.milliseconds(80));if !held {led = false;wheel.lost()}}}}
            .overlay {if m.panel == .frame {FrameTouch(m:m)} else if m.panel == .follow || m.panel == .erase {MarkTouch(m:m,r:m.rubber,head:m.head)} else if !m.playing,m.loading==nil,m.panel==nil || m.panel == .title {TitleTouch(m:m,head:m.head)}}
            .overlay(alignment:.bottomTrailing) {if !thumb,talk==nil,!m.typing,!m.hearing,!empty,m.loading==nil,m.panel != .frame,m.panel != .follow,m.panel != .erase {TalkButton(h:m.helper,c:m.helper.chat,open:speak).padding(12)}}
            // A film that is not tall would lie under the menu, so it moves aside.
            .padding(left ? .leading:.trailing,kind == .side && m.project.format != .tall ? 42:0).background(around.color)
            .overlay {if thumb {ThumbMenu(m:m,h:m.helper,c:m.helper.chat,quiet:talk != nil || m.typing || m.hearing || m.loading != nil || (over && round),acts:acts,kind:kind,wheel:wheel).allowsHitTesting(!menus)}}
            .overlay(alignment:.topLeading) {
                if thumb,talk==nil,!m.typing {Button(action:leave) {Image(systemName:"chevron.left").font(.system(size:17,weight:.semibold)).frame(width:34,height:34).background(Shade.veil(0.6),in:Circle()).frame(width:46,height:46).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(tr("Wróć do projektów"))}
            }
            .overlay(alignment:.bottomLeading) {if talk==nil,!m.typing,!m.hearing,!m.playing,m.loading==nil,m.panel==nil,m.chosen==nil {WheelAside(wheel:wheel) {PresetBar(m:m,open:preset) {m.pause();saving = true}}.padding(.leading,left && thumb ? 52:10).padding(.bottom,4)}}
            .overlay(alignment:.bottom) {if round,talk==nil,!m.typing,!m.hearing,!m.playing,m.loading==nil,m.panel==nil,m.pick != nil {WheelAside(wheel:wheel) {QuickBar(m:m,head:m.head)}.padding(.bottom,10)}}
            .overlay {TrialStage(x:trial)}
            .zIndex(round ? 1:0)
            Transport(m:m,head:m.head).overlay {TrialShade(x:trial)}
            if !over,!aside,let p = m.panel {PanelView(m:m,panel:p) {swapping = true;asking = true}}
            else {
                StripView(m:m).frame(height:Strip.tall(m.project,m.unfolded)).padding(.bottom,thumb ? -Tools.lower:0)
                if !thumb {Tools(m:m,head:m.head,add:library,preset:preset,save:{m.pause();saving = true},shape:{m.pause();shape = true},music:ask,words:{m.pause();words = true},settings:{m.pause();menus = true},proxy:{m.pause();proxies = true},help:{m.pause();helping = true}).disabled(m.loading != nil || m.hearing).padding(.bottom,-Tools.lower).opacity(talk==nil && !over ? 1:0).accessibilityHidden(talk != nil || over).allowsHitTesting(!over)}
                if lift>0 {Color.clear.frame(height:lift)}
            }
        }
    }
    // Where the film ends and the timeline begins, from the top.
    private var edge:Double {max(200,area-Strip.tall(m.project,m.unfolded)+Tools.lower-38)}
    // While the button is being placed, nothing else takes a touch.
    private var placer:some View {
        VStack(spacing:14) {
            Text(tr("Przesuń przycisk tam, gdzie masz kciuk")).font(.headline).multilineTextAlignment(.center)
            HStack(spacing:10) {
                Button(tr("Domyślne")) {let d = UserDefaults.standard;d.removeObject(forKey:"cornerSide");d.removeObject(forKey:"cornerTop")}.buttonStyle(Key(height:44))
                Button(tr("Gotowe")) {withAnimation(.easeOut(duration:0.2)) {placing = false}}.buttonStyle(Key(main:true,height:44))
            }
        }.padding(16).frame(maxWidth:320).background(Shade.card,in:RoundedRectangle(cornerRadius:16)).padding(.top,110)
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top).background(Color.black.opacity(0.35).ignoresSafeArea()).contentShape(Rectangle())
    }
    private var acts:Acts {
        Acts(ai:speak,export:{m.pause();sending = true},library:library,preset:preset,save:{m.pause();saving = true},shape:{m.pause();shape = true},music:ask,record:{m.pause();swapping = false;catching = true},sounds:{m.pause();swapping = false;banking = true;asking = true},words:{m.pause();words = true},help:{m.pause();helping = true},settings:{m.pause();menus = true;sample()},proxy:{m.pause();proxies = true})
    }
    // A touch of the film with the wheel: opens it, or puts away what is open.
    // Closed by hand, the wheel lets go of the shot too, so the next touch brings the main tools.
    private func touched(_ p:CGPoint) {
        guard m.loading==nil,talk==nil else {return}
        if m.panel != nil {m.closePanel();wheel.shut()} else if wheel.open {withAnimation(.easeOut(duration:0.15)) {wheel.shut()};m.choose(nil)} else {m.pause();wheel.show(p)}
    }
    // While its settings are open, the wheel stands above them.
    private func sample() {if round {m.choose(nil);wheel.show(CGPoint(x:260,y:108))} else {wheel.shut()}}
    private func ask(_ swap:Bool) {m.pause();swapping = swap;asking = true}
    private func speak() {m.pause();if m.panel != nil {m.closePanel()};withAnimation(.easeOut(duration:0.22)) {talk = .small}}
}
struct Fetching:View {
    let m:Montage,l:Montage.Loading
    var body:some View {
        VStack(spacing:12) {
            Text(l.of>1 ? tr("Dodaję \(l.film) z \(l.of)"):tr("Dodaję")).font(.headline).monospacedDigit()
            ProgressView(value:min(1,max(0,(Double(l.film-1)+l.part)/Double(l.of)))).frame(width:200)
            Text(tr("Pliki z iCloud najpierw się pobierają.")).font(.footnote).foregroundStyle(Shade.faint)
            Button(tr("Przerwij")) {m.stopLoading()}.foregroundStyle(Shade.copper).frame(minWidth:88,minHeight:44)
        }.padding(20).background(Shade.card,in:RoundedRectangle(cornerRadius:14))
    }
}
private struct Transport:View {
    @ObservedObject var m:Montage
    @ObservedObject var head:Playhead
    var body:some View {
        ZStack {
            HStack(spacing:0) {
                (Text(Say.exact(head.t)).foregroundStyle(Shade.copper)+Text(" / "+Say.exact(m.length)).foregroundStyle(Shade.faint)).font(.footnote.monospacedDigit())
                Spacer()
                Sign("arrow.left.and.right.square","Pokaż cały film albo wróć") {m.strip?.fit()}.disabled(m.project.clips.isEmpty)
                Sign("arrow.uturn.backward","Cofnij") {m.undo()}.disabled(m.old.isEmpty)
                Sign("arrow.uturn.forward","Ponów") {m.redo()}.disabled(m.new.isEmpty)
            }.padding(.leading,14).padding(.trailing,4)
            Sign(m.playing ? "pause.fill":"play.fill",m.playing ? "Zatrzymaj":"Odtwórz") {m.toggle()}.disabled(m.project.clips.isEmpty)
        }.frame(height:38).disabled(m.loading != nil)
    }
}
private struct Tools:View {
    @ObservedObject var m:Montage
    @ObservedObject var head:Playhead
    // The row goes down into the empty place above the line of the iPhone, but does not touch it.
    static let height = 54.0
    static var lower:Double {
        let free = UIApplication.shared.connectedScenes.compactMap{($0 as? UIWindowScene)?.keyWindow?.safeAreaInsets.bottom}.max() ?? 0
        return min(18,max(0,free-16))
    }
    let add:()->Void,preset:()->Void,save:()->Void,shape:()->Void,music:(Bool)->Void,words:()->Void,settings:()->Void,proxy:()->Void,help:()->Void
    var body:some View {
        let can = m.cuttable(head.t) != nil
        HStack(spacing:0) {
            if let id = m.chosen,m.pick==nil {
                let kind = m.project.sort(id:id)
                Sign("chevron.down","Zamknij narzędzia") {m.choose(nil)}.foregroundStyle(Shade.copper).padding(.horizontal,4)
                Rectangle().fill(Shade.line).frame(width:1,height:34)
                if kind == .title {tool("Edytuj","textformat") {m.open(.title)}.frame(maxWidth:.infinity)}
                if kind == .bars {tool("Ustawienia","slider.horizontal.3") {m.open(.bars)}.frame(maxWidth:.infinity)}
                if kind == .trick {tool("Ustawienia","slider.horizontal.3") {m.tune()}.frame(maxWidth:.infinity)}
                if kind == .sound || kind == .over {
                    let ok = m.layerCuttable(head.t)
                    ScrollView(.horizontal) {
                        HStack(spacing:0) {
                            if kind == .sound {tool("Ustawienia","slider.horizontal.3") {m.open(.music)};tool("Rytm","metronome") {m.open(.beat)}}
                            tool("Podziel","scissors") {m.cutLayer(.split)}.disabled(!ok)
                            if kind == .sound {tool("Potnij na dźwięki","waveform.badge.magnifyingglass") {m.chop()};tool("Zapisz dźwięk","star") {m.keepSound()}}
                            tool("Usuń","trash") {m.remove()}
                            tool("Początek tutaj","arrow.right.to.line") {m.cutLayer(.first)}.disabled(!ok)
                            tool("Koniec tutaj","arrow.left.to.line") {m.cutLayer(.last)}.disabled(!ok)
                            if kind == .sound {tool("Zmień","arrow.triangle.2.circlepath") {music(true)}}
                        }.padding(.horizontal,4)
                    }.scrollIndicators(.hidden)
                } else {tool("Usuń","trash") {m.remove()}.frame(maxWidth:.infinity)}
            } else if let i = m.pick {
                Sign("chevron.down","Zamknij narzędzia ujęcia") {m.choose(nil)}.foregroundStyle(Shade.copper).padding(.horizontal,4)
                Rectangle().fill(Shade.line).frame(width:1,height:34)
                ScrollView(.horizontal) {
                    HStack(spacing:0) {
                        tool("Podziel","scissors") {m.cut(.split)}.disabled(!can)
                        tool("Usuń","trash") {m.remove()}
                        if m.project.clips[i].show==nil {tool("Kadr","crop") {m.open(.frame)}}
                        tool("Kolor","camera.filters") {m.open(.colour)}
                        tool("Efekty","sparkles") {m.open(.effects)}
                        if !m.project.clips[i].still {tool("Dźwięk","speaker.wave.2") {m.open(.sound)};tool("Oddziel dźwięk","waveform.path.badge.plus") {m.detach()}.disabled(m.project.clips[i].muted)}
                        if m.project.clips[i].still {tool("Ruch","arrow.up.left.and.down.right.magnifyingglass") {m.open(.still)}} else {
                            tool("Prędkość","gauge.with.needle") {m.open(.speed)}
                            tool("Rozmycie","wind") {m.open(.blur)}
                        }
                        tool("Przejście","square.on.square.dashed") {m.open(.join)}
                        if !m.project.clips[i].still {tool("Stabilizacja","camera.metering.center.weighted") {m.open(.steady)}}
                        if m.project.clips[i].show==nil {tool("Podział ekranu","rectangle.split.1x2") {m.open(.split)}}
                        tool("Śledzenie","person.and.background.dotted") {m.open(.follow)}
                        tool("Usuń obiekt","eraser") {m.open(.erase)}
                        tool("Początek tutaj","arrow.right.to.line") {m.cut(.first)}.disabled(!can)
                        tool("Koniec tutaj","arrow.left.to.line") {m.cut(.last)}.disabled(!can)
                        tool("Powiel","plus.square.on.square") {m.double()}
                        tool("W lewo","arrow.left") {m.move(i,to:i-1)}.disabled(i==0)
                        tool("W prawo","arrow.right") {m.move(i,to:i+1)}.disabled(i==m.project.clips.count-1)
                    }.padding(.horizontal,4)
                }.scrollIndicators(.hidden)
            } else {
                HStack(spacing:0) {
                    tool("Biblioteka","film.stack",add).frame(maxWidth:.infinity)
                    tool("Podziel","scissors") {m.cut(.split)}.disabled(!can).frame(maxWidth:.infinity)
                    tool("Muzyka","music.note") {music(false)}.disabled(m.project.clips.isEmpty).frame(maxWidth:.infinity)
                    tool("Napis","textformat") {m.addTitle()}.disabled(m.project.clips.isEmpty).frame(maxWidth:.infinity)
                    More(m:m,empty:m.project.clips.isEmpty,preset:preset,save:save,words:words,shape:shape,settings:settings,proxy:proxy,help:help).equatable().frame(maxWidth:.infinity)
                }
            }
        }.frame(height:Tools.height)
    }
    private func tool(_ name:String,_ icon:String,_ act:@escaping ()->Void)->some View {Button(action:act) {Tool(name:name,icon:icon)}.buttonStyle(.plain)}
}
// With the round menu, what a shot needs most often is at hand without opening it.
private struct QuickBar:View {
    @ObservedObject var m:Montage
    @ObservedObject var head:Playhead
    var body:some View {
        let still = m.pick.map{m.project.clips[$0].still} ?? true
        HStack(spacing:0) {
            sign("scissors","Podziel") {m.cut(.split)}.disabled(m.cuttable(head.t)==nil)
            sign("camera.filters","Kolor") {m.open(.colour)}
            if !still {sign("gauge.with.needle",tr("Tempo",en:"Speed")) {m.open(.speed)};sign("speaker.wave.2","Dźwięk") {m.open(.sound)}}
            sign("trash","Usuń") {m.remove()}
        }.padding(.horizontal,4).background(Shade.veil(0.72),in:Capsule()).overlay(Capsule().stroke(Shade.edge,lineWidth:1))
    }
    private func sign(_ i:String,_ n:String,_ act:@escaping ()->Void)->some View {Button {Feel.bump();act()} label:{Glyph(icon:i)}.buttonStyle(.plain).accessibilityLabel(trName(n))}
    private struct Glyph:View {
        let icon:String
        @Environment(\.isEnabled) private var on
        var body:some View {Image(systemName:icon).font(.system(size:17,weight:.medium)).frame(width:42,height:42).contentShape(Rectangle()).opacity(on ? 1:0.35)}
    }
}
// Apart from the row: an open menu that is drawn again with every percent of the work loses the touch.
private struct More:View,Equatable {
    let m:Montage,empty:Bool,preset:()->Void,save:()->Void,words:()->Void,shape:()->Void,settings:()->Void,proxy:()->Void,help:()->Void
    nonisolated static func ==(a:More,b:More)->Bool {a.empty==b.empty}
    var body:some View {
        Menu {
            Button(action:preset) {Label(tr("Preset"),systemImage:"movieclapper")}
            Button(action:save) {Label(tr("Zapisz jako preset"),systemImage:"star")}.disabled(empty)
            Button {m.open(.colour)} label:{Label(tr("Kolor"),systemImage:"camera.filters")}.disabled(empty)
            Button {m.choose(nil);m.open(.beat)} label:{Label(tr("Cięcia do rytmu"),systemImage:"metronome")}.disabled(empty)
            Button {m.addBars()} label:{Label(tr("Pasy kinowe"),systemImage:"rectangle.compress.vertical")}.disabled(empty)
            Menu {
                Button {m.speechToTitles()} label:{Label(tr("Napisy z mowy"),systemImage:"waveform.and.person.filled")}
                Button {m.dictate()} label:{Label(tr("Dyktuj napisy"),systemImage:"mic")}
                Button {m.pause();m.listing = true} label:{Label(tr("Lista napisów"),systemImage:"list.bullet")}
                Button(action:words) {Label(tr("Napisy z pliku SRT"),systemImage:"captions.bubble")}
            } label:{Label(tr("Napisy"),systemImage:"captions.bubble")}.disabled(empty)
            Button(action:shape) {Label(tr("Format i klatki"),systemImage:"rectangle.portrait.on.rectangle.portrait")}
            Button(action:settings) {Label(tr("Menu"),systemImage:"slider.horizontal.3")}
            Button(action:proxy) {Label(tr("Proxy"),systemImage:"hare")}
            Button(action:help) {Label(tr("Instrukcja"),systemImage:"questionmark.circle")}
        } label:{Tool(name:"Więcej",icon:"ellipsis.circle")}.menuOrder(.fixed).foregroundStyle(Shade.ink)
    }
}
private struct Tool:View {
    let name:String,icon:String
    @Environment(\.isEnabled) private var on
    var body:some View {
        VStack(spacing:3) {Image(systemName:icon).font(.system(size:18)).frame(height:21);Text(trName(name)).font(.system(size:10.5,weight:.medium))}
            .padding(.horizontal,7).frame(minWidth:54,minHeight:48).contentShape(Rectangle()).opacity(on ? 1:0.35)
    }
}
