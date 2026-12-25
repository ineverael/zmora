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
    @State private var talk:TalkForm?
    @State private var trial = Trial()
    @State private var songFile = false
    @State private var songFilm = false
    @State private var swapping = false     // the new song takes the place of the chosen one
    @State private var asking = false
    @State private var film:PhotosPickerItem?
    @State private var words = false
    @State private var helping = false
    @State private var risen = 0.0          // height of a panel that lies over the timeline
    @AppStorage("panelsClear") private var glass = false
    @AppStorage("menuThumb") private var thumb = true      // the menu at the edge of the film, or the old row at the bottom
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
            if m.browsing {LibraryView(m:m,add:{picking = true},leave:leave).transition(.move(edge:.bottom))} else {montage}
        }
        .background(Shade.ground.ignoresSafeArea()).animation(.easeOut(duration:0.22),value:m.browsing)
        .photosPicker(isPresented:$picking,selection:$items,maxSelectionCount:50,selectionBehavior:.ordered,matching:.videos,preferredItemEncoding:.current)
        .onChange(of:items) {_,i in if !i.isEmpty {m.add(i);items = []}}
        .onChange(of:phase) {_,p in if p != .active {m.pause();trial.pause()};if p == .background {m.away = true} else if p == .active {m.away = false}}
        .onAppear {trial.trouble = {m.problem = $0};if m.fresh,m.project.library.isEmpty {Task {try? await Task.sleep(for:.milliseconds(350));picking = true}}}
        .problem($m.problem)
    }
    private func library() {m.pause();if m.panel != nil {m.closePanel()};talk = nil;m.browsing = true}
    private var montage:some View {
        ZStack(alignment:.bottom) {
            // The keyboard of the talk does not squeeze the film.
            screen.ignoresSafeArea(talk==nil && !over ? []:.keyboard,edges:.bottom)
            if talk != nil {TalkOver(m:m,h:m.helper,c:m.helper.chat,trial:trial,form:$talk).padding(.top,talk == .large ? 56:0).transition(.move(edge:.bottom)).zIndex(1)}
            if over,let p = m.panel {PanelView(m:m,panel:p,over:true) {swapping = true;asking = true}.onGeometryChange(for:Double.self) {$0.size.height} action:{risen = $0}.transition(.move(edge:.bottom)).zIndex(1)}
        }
        .confirmationDialog("Muzyka",isPresented:$asking,titleVisibility:.hidden) {
            Button("Z aplikacji Pliki") {songFile = true}
            Button("Dźwięk z filmu w Zdjęciach") {songFilm = true}
            ForEach(m.project.music.filter{FileManager.default.fileExists(atPath:$0.path)}) {c in Button("Jeszcze raz: "+Picked.title(c.path)) {Task {await m.addSong(URL(fileURLWithPath:c.path),replacing:swapping)}}}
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
                ShapePicker(format:Binding(get:{m.project.format},set:{f in m.change {$0.format = f}}),fps:Binding(get:{m.project.fps},set:{r in m.change {$0.fps = r}}))
                Spacer(minLength:0)
            }.padding(16).foregroundStyle(Shade.ink).presentationDetents([.height(320)]).presentationBackground(Shade.ground).presentationBackgroundInteraction(.enabled)
        }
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
                } else if !empty,!m.playing,m.loading==nil,m.panel==nil {
                    Image(systemName:"play.fill").font(.system(size:22)).foregroundStyle(.white).frame(width:60,height:60).background(.black.opacity(0.5),in:Circle()).allowsHitTesting(false).accessibilityHidden(true)
                }
                if let l = m.loading {Fetching(m:m,l:l)}
                if let w = m.working {
                    HStack(spacing:10) {ProgressView().controlSize(.small);Text(w.name+", "+percent(w.part)).font(.footnote).monospacedDigit()}
                        .padding(.horizontal,14).padding(.vertical,9).background(.black.opacity(0.7),in:Capsule()).frame(maxHeight:.infinity,alignment:.top).padding(.top,12).allowsHitTesting(false)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity).background(.black).contentShape(Rectangle()).onTapGesture {if m.typing {m.writing = nil} else if !empty {m.toggle()}}
            .overlay {if m.panel == .frame {FrameTouch(m:m)} else if m.panel == .follow || m.panel == .erase {MarkTouch(m:m,r:m.rubber,head:m.head)} else if !m.playing,m.loading==nil,m.panel==nil || m.panel == .title {TitleTouch(m:m,head:m.head)}}
            .overlay(alignment:.bottomTrailing) {if !thumb,talk==nil,!m.typing,!empty,m.loading==nil,m.panel != .frame,m.panel != .follow,m.panel != .erase {TalkButton(h:m.helper,c:m.helper.chat,open:speak).padding(12)}}
            // A film that is not tall would lie under the menu, so it moves aside.
            .padding(left ? .leading:.trailing,thumb && m.project.format != .tall ? 52:0).background(.black)
            .overlay {if thumb {ThumbMenu(m:m,h:m.helper,c:m.helper.chat,quiet:talk != nil || m.typing || m.loading != nil,ai:speak,export:{m.pause();sending = true},library:library,shape:{m.pause();shape = true},music:ask,words:{m.pause();words = true},help:{m.pause();helping = true})}}
            .overlay(alignment:.topLeading) {
                if thumb,talk==nil,!m.typing {Button(action:leave) {Image(systemName:"chevron.left").font(.system(size:17,weight:.semibold)).frame(width:36,height:36).background(.black.opacity(0.5),in:Circle()).frame(width:48,height:48).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel("Wróć do projektów")}
            }
            .overlay {TrialStage(x:trial)}
            Transport(m:m,head:m.head).overlay {TrialShade(x:trial)}
            if !over,!aside,let p = m.panel {PanelView(m:m,panel:p) {swapping = true;asking = true}}
            else {
                StripView(m:m).frame(height:Strip.tall(m.project)).padding(.bottom,thumb ? -Tools.lower:0)
                if !thumb {Tools(m:m,head:m.head,add:library,shape:{m.pause();shape = true},music:ask,words:{m.pause();words = true},help:{m.pause();helping = true}).disabled(m.loading != nil).padding(.bottom,-Tools.lower).opacity(talk==nil && !over ? 1:0).accessibilityHidden(talk != nil || over).allowsHitTesting(!over)}
                if lift>0 {Color.clear.frame(height:lift)}
            }
        }
    }
    private func ask(_ swap:Bool) {m.pause();swapping = swap;asking = true}
    private func speak() {m.pause();if m.panel != nil {m.closePanel()};withAnimation(.easeOut(duration:0.22)) {talk = .small}}
}
struct Fetching:View {
    let m:Montage,l:Montage.Loading
    var body:some View {
        VStack(spacing:12) {
            Text(l.of>1 ? "Dodaję film \(l.film) z \(l.of)":"Dodaję film").font(.headline).monospacedDigit()
            ProgressView(value:min(1,max(0,(Double(l.film-1)+l.part)/Double(l.of)))).frame(width:200)
            Text("Filmy z iCloud najpierw się pobierają.").font(.footnote).foregroundStyle(Shade.faint)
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
    let add:()->Void,shape:()->Void,music:(Bool)->Void,words:()->Void,help:()->Void
    var body:some View {
        let can = m.cuttable(head.t) != nil
        HStack(spacing:0) {
            if let id = m.chosen,m.pick==nil {
                let kind = m.project.sort(id:id)
                Sign("chevron.down","Zamknij narzędzia") {m.choose(nil)}.foregroundStyle(Shade.copper).padding(.horizontal,4)
                Rectangle().fill(Shade.line).frame(width:1,height:44)
                if kind == .title {tool("Edytuj","textformat") {m.open(.title)}.frame(maxWidth:.infinity)}
                if kind == .bars {tool("Ustawienia","slider.horizontal.3") {m.open(.bars)}.frame(maxWidth:.infinity)}
                if kind == .sound {
                    tool("Ustawienia","slider.horizontal.3") {m.open(.music)}.frame(maxWidth:.infinity)
                    tool("Rytm","metronome") {m.open(.beat)}.frame(maxWidth:.infinity)
                    tool("Zmień","arrow.triangle.2.circlepath") {music(true)}.frame(maxWidth:.infinity)
                }
                tool("Usuń","trash") {m.remove()}.frame(maxWidth:.infinity)
            } else if let i = m.pick {
                Sign("chevron.down","Zamknij narzędzia ujęcia") {m.choose(nil)}.foregroundStyle(Shade.copper).padding(.horizontal,4)
                Rectangle().fill(Shade.line).frame(width:1,height:44)
                ScrollView(.horizontal) {
                    HStack(spacing:0) {
                        tool("Podziel","scissors") {m.cut(.split)}.disabled(!can)
                        tool("Usuń","trash") {m.remove()}
                        tool("Kadr","crop") {m.open(.frame)}
                        tool("Kolor","camera.filters") {m.open(.colour)}
                        tool("Efekty","sparkles") {m.open(.effects)}
                        tool("Dźwięk","speaker.wave.2") {m.open(.sound)}
                        tool("Prędkość","gauge.with.needle") {m.open(.speed)}
                        tool("Rozmycie","wind") {m.open(.blur)}
                        tool("Przejście","square.on.square.dashed") {m.open(.join)}
                        tool("Stabilizacja","camera.metering.center.weighted") {m.open(.steady)}
                        tool("Podział ekranu","rectangle.split.1x2") {m.open(.split)}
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
                    More(m:m,empty:m.project.clips.isEmpty,words:words,shape:shape,help:help).equatable().frame(maxWidth:.infinity)
                }
            }
        }.frame(height:72)
    }
    private func tool(_ name:String,_ icon:String,_ act:@escaping ()->Void)->some View {Button(action:act) {Tool(name:name,icon:icon)}.buttonStyle(.plain)}
}
// Apart from the row: an open menu that is drawn again with every percent of the work loses the touch.
private struct More:View,Equatable {
    @AppStorage("panelsClear") private var glass = false
    @AppStorage("menuThumb") private var thumb = true
    let m:Montage,empty:Bool,words:()->Void,shape:()->Void,help:()->Void
    nonisolated static func ==(a:More,b:More)->Bool {a.empty==b.empty}
    var body:some View {
        Menu {
            Button {m.open(.colour)} label:{Label("Kolor",systemImage:"camera.filters")}.disabled(empty)
            Button {m.choose(nil);m.open(.beat)} label:{Label("Cięcia do rytmu",systemImage:"metronome")}.disabled(empty)
            Button {m.addBars()} label:{Label("Pasy kinowe",systemImage:"rectangle.compress.vertical")}.disabled(empty)
            Button(action:words) {Label("Napisy z pliku SRT",systemImage:"captions.bubble")}.disabled(empty)
            Button(action:shape) {Label("Format i klatki",systemImage:"rectangle.portrait.on.rectangle.portrait")}
            Toggle(isOn:$glass) {Label("Przezroczyste menu",systemImage:"circle.lefthalf.filled")}
            Button {thumb = true} label:{Label("Menu pod kciukiem",systemImage:"hand.point.right")}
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
