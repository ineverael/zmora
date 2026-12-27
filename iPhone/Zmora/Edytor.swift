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
    @State private var proxies = false
    private var thumb:Bool {kind != .plain}        // the menu lies on the film, or in the old row at the bottom
    private var round:Bool {kind == .wheel}
    @AppStorage("menuLeft") private var left = false
    // What the menu at the edge sets by itself needs no panel. While writing, the panel is only a bar over the keyboard.
    private var aside:Bool {thumb && !m.typing && m.panel?.scaled==true}
    private var over:Bool {(glass || thumb) && m.panel != nil && !m.typing && !aside}
    // Such a panel is sometimes taller than the timeline with its tools. The rest is taken from the film.
    private var lift:Double {over ? max(0,risen-Strip.tall(m.project)-(thumb ? 0:72)+Tools.lower):0}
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
            } bank:{s in next = {m.addSound(s)};asking = false}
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
                HStack {Text("Ustawienia filmu").font(.headline);Spacer();Button("Gotowe") {shape = false}.fontWeight(.semibold).foregroundStyle(Shade.copper).frame(minHeight:44)}
                ShapePicker(format:Binding(get:{m.project.format},set:{f in m.reshape(f)}),fps:Binding(get:{m.project.fps},set:{r in m.change {$0.fps = r}}))
                Spacer(minLength:0)
            }.padding(16).foregroundStyle(Shade.ink).presentationDetents([.height(320)]).presentationBackground(Shade.ground).presentationBackgroundInteraction(.enabled)
        }
        .sheet(isPresented:$menus,onDismiss:{wheel.shut()}) {MenuSettings {menus = false}}
        .sheet(isPresented:$proxies) {LightSettings {proxies = false}}
        .onChange(of:kind) {if menus {sample()}}
        .sheet(isPresented:$catching) {CatchView {u in Task {await m.addSong(u,replacing:swapping,guide:true)}}}
        .fullScreenCover(isPresented:$helping) {HelpView()}
        .fullScreenCover(isPresented:$sending) {SendView(project:m.project)}
    }
    private var screen:some View {
        VStack(spacing:0) {
            if !thumb {HStack(spacing:4) {
                Sign("chevron.left","Wróć do projektów",leave)
                Text(m.project.name ?? "").font(.headline).lineLimit(1).frame(maxWidth:.infinity)
                Button("Eksport") {m.pause();sending = true}.buttonStyle(Key(main:true,height:38)).frame(width:88).disabled(empty || m.loading != nil)
            }.padding(.leading,4).padding(.trailing,12).frame(height:52)}
            ZStack {
                StageView(stage:m.stage)
                if empty,m.loading==nil {
                    VStack(spacing:16) {
                        Text("Oś jest pusta").font(.headline)
                        Button("Otwórz bibliotekę") {library()}.buttonStyle(Key(main:true)).frame(width:220)
                    }.padding(24)
                } else if !empty,!round,!m.playing,m.loading==nil,m.panel==nil {
                    Image(systemName:"play.fill").font(.system(size:22)).foregroundStyle(.white).frame(width:60,height:60).background(.black.opacity(0.5),in:Circle()).allowsHitTesting(false).accessibilityHidden(true)
                }
                if let l = m.loading {Fetching(m:m,l:l)}
                if let w = m.working {
                    HStack(spacing:10) {ProgressView().controlSize(.small);Text(w.name+", "+percent(w.part)).font(.footnote).monospacedDigit()}
                        .padding(.horizontal,14).padding(.vertical,9).background(.black.opacity(0.7),in:Capsule()).frame(maxHeight:.infinity,alignment:.top).padding(.top,12).allowsHitTesting(false)
                } else if !m.playing,m.loading==nil,talk==nil {LightPill().frame(maxHeight:.infinity,alignment:.top).padding(.top,12)}
            }.frame(maxWidth:.infinity,maxHeight:.infinity).background(.black).contentShape(Rectangle()).onTapGesture {if m.typing {m.writing = nil} else if !empty {m.toggle()}}
            // The wheel opens where the thumb is. Held, it takes the way of the thumb.
            .highPriorityGesture(DragGesture(minimumDistance:0).updating($held) {_,x,_ in x = true}.onChanged {d in wheel.touch(d,can:talk==nil && !m.typing && m.loading==nil && m.panel==nil && !menus) {m.pause();led = true}}.onEnded {d in led = false;if wheel.lift() {touched(d.location)}},isEnabled:round && !m.typing && (m.panel != .frame || led) && !over)
            .onChange(of:held) {_,on in if !on {Task {try? await Task.sleep(for:.milliseconds(80));if !held {led = false;wheel.lost()}}}}
            .overlay {if m.panel == .frame {FrameTouch(m:m)} else if m.panel == .follow || m.panel == .erase {MarkTouch(m:m,r:m.rubber,head:m.head)} else if !m.playing,m.loading==nil,m.panel==nil || m.panel == .title {TitleTouch(m:m,head:m.head)}}
            .overlay(alignment:.bottomTrailing) {if !thumb,talk==nil,!m.typing,!empty,m.loading==nil,m.panel != .frame,m.panel != .follow,m.panel != .erase {TalkButton(h:m.helper,c:m.helper.chat,open:speak).padding(12)}}
            // A film that is not tall would lie under the menu, so it moves aside.
            .padding(left ? .leading:.trailing,kind == .side && m.project.format != .tall ? 52:0).background(.black)
            .overlay {if thumb {ThumbMenu(m:m,h:m.helper,c:m.helper.chat,quiet:talk != nil || m.typing || m.loading != nil || (over && round),acts:acts,kind:kind,wheel:wheel).allowsHitTesting(!menus)}}
            .overlay(alignment:.topLeading) {
                if thumb,talk==nil,!m.typing {Button(action:leave) {Image(systemName:"chevron.left").font(.system(size:17,weight:.semibold)).frame(width:36,height:36).background(.black.opacity(0.5),in:Circle()).frame(width:48,height:48).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel("Wróć do projektów")}
            }
            .overlay(alignment:.bottomLeading) {if talk==nil,!m.typing,!m.playing,m.loading==nil,m.panel==nil,m.chosen==nil {WheelAside(wheel:wheel) {PresetBar(m:m,open:preset) {m.pause();saving = true}}.padding(.leading,left && thumb ? 62:10).padding(.bottom,4)}}
            .overlay {TrialStage(x:trial)}
            .zIndex(round ? 1:0)
            Transport(m:m,head:m.head).overlay {TrialShade(x:trial)}
            if !over,!aside,let p = m.panel {PanelView(m:m,panel:p) {swapping = true;asking = true}}
            else {
                StripView(m:m).frame(height:Strip.tall(m.project)).padding(.bottom,thumb ? -Tools.lower:0)
                if !thumb {Tools(m:m,head:m.head,add:library,preset:preset,save:{m.pause();saving = true},shape:{m.pause();shape = true},music:ask,words:{m.pause();words = true},settings:{m.pause();menus = true},proxy:{m.pause();proxies = true},help:{m.pause();helping = true}).disabled(m.loading != nil).padding(.bottom,-Tools.lower).opacity(talk==nil && !over ? 1:0).accessibilityHidden(talk != nil || over).allowsHitTesting(!over)}
                if lift>0 {Color.clear.frame(height:lift)}
            }
        }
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
    private func sample() {if round {m.choose(nil);wheel.show(CGPoint(x:260,y:170))} else {wheel.shut()}}
    private func ask(_ swap:Bool) {m.pause();swapping = swap;asking = true}
    private func speak() {m.pause();if m.panel != nil {m.closePanel()};withAnimation(.easeOut(duration:0.22)) {talk = .small}}
}
struct Fetching:View {
    let m:Montage,l:Montage.Loading
    var body:some View {
        VStack(spacing:12) {
            Text(l.of>1 ? "Dodaję \(l.film) z \(l.of)":"Dodaję").font(.headline).monospacedDigit()
            ProgressView(value:min(1,max(0,(Double(l.film-1)+l.part)/Double(l.of)))).frame(width:200)
            Text("Pliki z iCloud najpierw się pobierają.").font(.footnote).foregroundStyle(Shade.faint)
            Button("Przerwij") {m.stopLoading()}.foregroundStyle(Shade.copper).frame(minWidth:88,minHeight:44)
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
        }.frame(height:48).disabled(m.loading != nil)
    }
}
private struct Tools:View {
    @ObservedObject var m:Montage
    @ObservedObject var head:Playhead
    // The row goes down into the empty place above the line of the iPhone, but does not touch it.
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
                Rectangle().fill(Shade.line).frame(width:1,height:44)
                if kind == .title {tool("Edytuj","textformat") {m.open(.title)}.frame(maxWidth:.infinity)}
                if kind == .bars {tool("Ustawienia","slider.horizontal.3") {m.open(.bars)}.frame(maxWidth:.infinity)}
                if kind == .sound || kind == .over {
                    let ok = m.layerCuttable(head.t)
                    ScrollView(.horizontal) {
                        HStack(spacing:0) {
                            if kind == .sound {tool("Ustawienia","slider.horizontal.3") {m.open(.music)};tool("Rytm","metronome") {m.open(.beat)}}
                            tool("Podziel","scissors") {m.cutLayer(.split)}.disabled(!ok)
                            tool("Usuń","trash") {m.remove()}
                            tool("Początek tutaj","arrow.right.to.line") {m.cutLayer(.first)}.disabled(!ok)
                            tool("Koniec tutaj","arrow.left.to.line") {m.cutLayer(.last)}.disabled(!ok)
                            if kind == .sound {tool("Zmień","arrow.triangle.2.circlepath") {music(true)}}
                        }.padding(.horizontal,4)
                    }.scrollIndicators(.hidden)
                } else {tool("Usuń","trash") {m.remove()}.frame(maxWidth:.infinity)}
            } else if let i = m.pick {
                Sign("chevron.down","Zamknij narzędzia ujęcia") {m.choose(nil)}.foregroundStyle(Shade.copper).padding(.horizontal,4)
                Rectangle().fill(Shade.line).frame(width:1,height:44)
                ScrollView(.horizontal) {
                    HStack(spacing:0) {
                        tool("Podziel","scissors") {m.cut(.split)}.disabled(!can)
                        tool("Usuń","trash") {m.remove()}
                        if m.project.clips[i].show==nil {tool("Kadr","crop") {m.open(.frame)}}
                        tool("Kolor","camera.filters") {m.open(.colour)}
                        tool("Efekty","sparkles") {m.open(.effects)}
                        if !m.project.clips[i].still {tool("Dźwięk","speaker.wave.2") {m.open(.sound)}}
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
        }.frame(height:72)
    }
    private func tool(_ name:String,_ icon:String,_ act:@escaping ()->Void)->some View {Button(action:act) {Tool(name:name,icon:icon)}.buttonStyle(.plain)}
}
// Apart from the row: an open menu that is drawn again with every percent of the work loses the touch.
private struct More:View,Equatable {
    let m:Montage,empty:Bool,preset:()->Void,save:()->Void,words:()->Void,shape:()->Void,settings:()->Void,proxy:()->Void,help:()->Void
    nonisolated static func ==(a:More,b:More)->Bool {a.empty==b.empty}
    var body:some View {
        Menu {
            Button(action:preset) {Label("Preset",systemImage:"movieclapper")}
            Button(action:save) {Label("Zapisz jako preset",systemImage:"star")}.disabled(empty)
            Button {m.open(.colour)} label:{Label("Kolor",systemImage:"camera.filters")}.disabled(empty)
            Button {m.choose(nil);m.open(.beat)} label:{Label("Cięcia do rytmu",systemImage:"metronome")}.disabled(empty)
            Button {m.addBars()} label:{Label("Pasy kinowe",systemImage:"rectangle.compress.vertical")}.disabled(empty)
            Button(action:words) {Label("Napisy z pliku SRT",systemImage:"captions.bubble")}.disabled(empty)
            Button(action:shape) {Label("Format i klatki",systemImage:"rectangle.portrait.on.rectangle.portrait")}
            Button(action:settings) {Label("Menu",systemImage:"slider.horizontal.3")}
            Button(action:proxy) {Label("Proxy",systemImage:"hare")}
            Button(action:help) {Label("Instrukcja",systemImage:"questionmark.circle")}
        } label:{Tool(name:"Więcej",icon:"ellipsis.circle")}.menuOrder(.fixed).foregroundStyle(Shade.ink)
    }
}
private struct Tool:View {
    let name:String,icon:String
    @Environment(\.isEnabled) private var on
    var body:some View {
        VStack(spacing:6) {Image(systemName:icon).font(.system(size:20)).frame(height:24);Text(name).font(.caption)}
            .padding(.horizontal,10).frame(minWidth:66,minHeight:60).contentShape(Rectangle()).opacity(on ? 1:0.35)
    }
}
