import SwiftUI
import AVKit

struct Zmora:App {
    @StateObject private var s=Studio()
    // Read here so that the menus are built again in the new language.
    @AppStorage(Language.key) private var language=""
    var body:some Scene {
        Window("Zmora",id:"studio") {
            Workbench(s:s).studioLook()
        }.windowStyle(.hiddenTitleBar).defaultSize(width:1280,height:800)
        .commands {
            PasteCommands(s:s)
            CommandGroup(replacing:.appInfo) {
                Button(tr("O programie Zmora")){Tour.shared.show()}
                Button(tr("Instrukcja obsługi")){Tour.shared.show(.manual)}
            }
            CommandGroup(replacing:.help) {
                Button(tr("Instrukcja obsługi Zmory")){Tour.shared.show(.manual)}.keyboardShortcut("?")
                Button(tr("Co potrafi Zmora")){Tour.shared.show()}
            }
            CommandGroup(replacing:.newItem) {
                Button(tr("Nowy montaż…")){s.setup = .new}.keyboardShortcut("n").disabled(s.busy)
                Button(tr("Importuj filmy i zdjęcia…")){s.pick()}.keyboardShortcut("i").disabled(s.busy)
                Button(tr("Otwórz projekt…")){s.open()}.keyboardShortcut("o").disabled(s.busy)
                Button(tr("Zapisz projekt")){s.save()}.keyboardShortcut("s").disabled(s.busy)
                Button(tr("Zapisz projekt jako…")){s.saveAs()}.keyboardShortcut("s",modifiers:[.command,.shift]).disabled(s.busy)
                Button(tr("Eksportuj…")){s.showExport()}.keyboardShortcut("e").disabled(s.busy || !s.ready)
            }
            CommandMenu(tr("Montaż")) {
                Button(tr("Napis")){s.addTitle()}.keyboardShortcut("t").disabled(s.busy || !s.ready)
                Button(tr("Wczytaj napisy SRT…")){s.pickSubtitles()}.disabled(s.busy || !s.ready)
                Button(tr("Dodaj pasy kinowe")){s.addBars()}.disabled(s.busy || !s.ready)
                Button(tr("Podziel ekran…")){s.openSplit()}.disabled(s.busy || !s.ready || s.project.library.isEmpty)
                Button(tr("Muzyka…")){s.pickMusic()}.disabled(s.busy)
                Divider()
                Button(tr("Presety…")){s.openPresets()}.disabled(!s.canCook)
                Button(tr("Zapisz montaż jako preset…")){s.savePreset()}.disabled(s.busy || s.project.clips.isEmpty)
            }
            CommandGroup(replacing:.undoRedo) {
                Button(tr("Cofnij")){s.history(false)}.keyboardShortcut("z").disabled(s.busy || s.undo.isEmpty)
                Button(tr("Ponów")){s.history(true)}.keyboardShortcut("z",modifiers:[.command,.shift]).disabled(s.busy || s.redo.isEmpty)
            }
        }
        // macOS adds „Settings…” with ⌘, to the menu of the program by itself.
        Settings {SettingsPage().studioLook()}
    }
}
struct Screen:NSViewRepresentable {
    let player:AVPlayer
    func makeNSView(context:Context)->AVPlayerView {
        let v=AVPlayerView();v.controlsStyle = .none;v.player=player;return v
    }
    func updateNSView(_ v:AVPlayerView,context:Context){}
}
struct Workbench:View {
    @ObservedObject var s:Studio
    @State private var naming=false
    @State private var typed=""
    @State private var panels=Panels.read()
    var toolbar:some View {
        HStack(spacing:10) {
            Image(nsImage:NSApp.applicationIconImage).resizable().interpolation(.high).frame(width:28,height:28)
            Text("ZMORA").font(.system(size:15,weight:.semibold)).tracking(4).padding(.trailing,8)
            Button(tr("Importuj…")){s.pick()}.help(tr("Dodaje filmy, zdjęcia i muzykę z dysku"))
            Button(tr("Ze Zdjęć…")){s.pause();s.sourceViewer.dismiss();s.showingPhotos=true}
            Button(tr("Presety…")){s.openPresets()}.disabled(!s.canCook).help(tr("Układa film z Twoich nagrań i muzyki"))
            Menu(tr("Projekt")){
                Button(tr("Nowy montaż…")){s.setup = .new}
                Button(tr("Ustawienia projektu…")){s.setup = .old}
                Button(tr("Zmień nazwę…")){typed=s.project.name ?? "";naming=true}
                Button(tr("Otwórz…")){s.open()}
                Button(tr("Zapisz")){s.save()}
                Button(tr("Zapisz jako…")){s.saveAs()}
                Button(tr("Spakuj z filmami…")){s.pack()}.disabled(s.project.paths.isEmpty)
                Divider()
                Menu(tr("Przywróć kopię roboczą")) {
                    ForEach(s.copies(),id:\.url){c in
                        Button(c.name+"  •  "+c.date.formatted(date:.abbreviated,time:.standard)){s.restore(c.url)}
                    }
                }
                Divider()
                Button(tr("Projekty i miejsce na dysku…")){s.openStorage()}
            }.menuStyle(.borderlessButton).font(.system(size:12,weight:.medium)).frame(width:72)
            .padding(.horizontal,8).padding(.vertical,4).background(RoundedRectangle(cornerRadius:4).fill(Color.key)).overlay(RoundedRectangle(cornerRadius:4).stroke(Color.black.opacity(0.8),lineWidth:1))
            Text(s.title).font(.system(size:12,weight:.medium)).tracking(0.6).lineLimit(1).truncationMode(.middle).frame(maxWidth:.infinity).plate(6).contentShape(Rectangle()).onTapGesture(count:2){typed=s.project.name ?? "";naming=true}.help(tr("Nazwa projektu. Kliknij dwa razy, aby ją zmienić."))
            Button{ s.history(false) }label:{Image(systemName:"arrow.uturn.backward")}.disabled(s.undo.isEmpty).help(tr("Cofnij")).accessibilityLabel(tr("Cofnij"))
            Button{ s.history(true) }label:{Image(systemName:"arrow.uturn.forward")}.disabled(s.redo.isEmpty).help(tr("Ponów")).accessibilityLabel(tr("Ponów"))
            Button(tr("Eksportuj…")){s.showExport()}.buttonStyle(KeyStyle(tone:.copper)).disabled(!s.ready)
        }.padding(.horizontal,14).padding(.bottom,10).alert(tr("Nazwa projektu"),isPresented:$naming){
            TextField(Studio.unnamed,text:$typed)
            Button(tr("Zmień")){s.rename(typed)}.keyboardShortcut(.defaultAction)
            Button(tr("Anuluj"),role:.cancel){}
        } message:{
            Text(tr("Pod tą nazwą projekt będzie widoczny na górze okna, w kopiach roboczych i przy zapisie."))
        }
    }
    var body:some View {
        GeometryReader {g in studio(g.size)}
        .frame(minWidth:1080,minHeight:660).background(Color.ground)
        .disabled(s.busy)
        .onAppear{s.start();s.readyDepth();if s.assistantOut {s.detachAssistant()};Tour.shared.welcome()}.onDisappear{s.sourceViewer.dismiss();s.assistantWindow?.leave();s.assistantWindow=nil}
        .onReceive(Timer.publish(every:0.05,on:.main,in:.common).autoconnect()){_ in s.tick()}
        .alert("Zmora",isPresented:Binding(get:{s.alert != nil},set:{if !$0{s.alert=nil}})){
            Button("OK"){s.alert=nil}
        } message:{Text(s.alert ?? "")}
        .sheet(isPresented:$s.showingPhotos){PhotosSheet(s:s)}
        .sheet(item:$s.setup){ProjectSheet(s:s,new:$0 == .new)}
        .sheet(isPresented:$s.showingExport){ExportSheet(s:s)}
        .sheet(isPresented:$s.showingPresets){PresetSheet(s:s)}
        .sheet(isPresented:$s.savingPreset){PresetSave(s:s)}
        .sheet(isPresented:$s.showingSongs){SongsSheet(s:s)}
        .sheet(isPresented:$s.showingStorage){if let m=s.storageModel {StorageSheet(s:s,m:m)}}
        .sheet(isPresented:$s.showingProxy){ProxySheet(s:s,q:s.proxies)}
        .background(EraseHost(s:s,d:s.eraser)).background(Keys(s:s)).overlay{HeldView()}
        .onChange(of:s.flatClip){id in s.movie?.grades.flat=id;s.redraw()}
        .onChange(of:s.spot){x in s.movie?.grades.spotlight=x;s.redraw()}
        .onChange(of:s.target?.id){_ in s.picking=nil}
        .sheet(isPresented:$s.showingScope){ScopeWindow(s:s)}
    }
    private func studio(_ size:CGSize)->some View {
        let p=panels.fit(size)
        return VStack(spacing:0){
            toolbar
            Rule()
            HStack(spacing:0) {
                MediaLibrary(s:s, viewer:s.sourceViewer,panels:$panels,window:size).frame(width:p.library)
                Border(side:.library,panels:$panels,window:size)
                PreviewArea(s:s,v:s.sourceViewer).frame(maxWidth:.infinity,maxHeight:.infinity)
                Border(side:.inspector,panels:$panels,window:size)
                Inspector(s:s,v:s.sourceViewer).frame(width:p.inspector)
            }
            Border(side:.timeline,panels:$panels,window:size)
            Timeline(v:s.sourceViewer,s:s,a:s.assistant,height:p.timeline)
            Rule()
            HStack {
                if s.busy {ProgressView().controlSize(.small)}
                Text(s.note).lineLimit(1);Spacer()
                if let x=s.smoothing {Text(trName(s.workStage)+" \(Int(x.part*100))%").monospacedDigit().foregroundColor(.copper)}
                CalmStatus(c:s.calm)
                ProposalBadge(s:s,a:s.assistant)
                ProxyStatus(s:s,q:s.proxies)
                Button("Zmora "+(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "")){Tour.shared.show()}.buttonStyle(.plain).help(tr("O programie: co potrafi Zmora"))
            }.font(.small).foregroundColor(.faint).padding(.horizontal,14).padding(.vertical,8)
        }
    }
}
struct ClipList:View {
    @ObservedObject var s:Studio
    var hint=true
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {Heading(tr("Ujęcia na osi"));Spacer();Text(String(s.project.clips.count)).font(.small.monospacedDigit()).foregroundColor(.faint)}
            ScrollView {
                LazyVStack(spacing:5) {
                    ForEach(Array(s.project.clips.enumerated()),id:\.element.id){i,clip in
                        Button {s.select(i)} label:{
                            HStack {
                                Text(String(i+1)).monospacedDigit().foregroundColor(.copper)
                                VStack(alignment:.leading){
                                    Text(clip.name).lineLimit(1).truncationMode(.middle)
                                    Text(clock(clip.length)).font(.small.monospacedDigit()).foregroundColor(.faint)
                                }
                                Spacer()
                                if clip.muted {Image(systemName:"speaker.slash")}
                            }.padding(9).background(RoundedRectangle(cornerRadius:6).fill(i==s.index ? Color.copper.opacity(0.17) : Color.white.opacity(0.045)))
                        }.buttonStyle(.plain)
                    }
                }
            }
            if hint {Text(tr("Kliknij ujęcie, aby przejść do jego początku.")).font(.small).foregroundColor(.faint)}
        }.padding(12)
    }
}
struct PreviewArea:View {
    @ObservedObject var s:Studio
    @ObservedObject var v:SourceViewer
    var body:some View {
        if v.inline {SourceMonitor(v:v)}
        else {Monitor(s:s)}
    }
}
struct Monitor:View {
    @ObservedObject var s:Studio
    @ObservedObject private var typing=Typing.shared
    var body:some View {
        VStack(spacing:0){
            PresetBar(s:s)
            HStack(spacing:0) {
            ZStack {
                Color.black
                if s.ready || (s.busy && s.player.currentItem != nil) {Screen(player:s.player);FramingOverlay(s:s);PlacingOverlay(s:s);ZStack {MaskOverlay(s:s);SketchOverlay(s:s);ClickOverlay(s:s)};PipetteOverlay(s:s);TrackOverlay(s:s);EraseOverlay(s:s,d:s.eraser)}
                else if !s.busy && !s.missing.isEmpty && s.current != nil {MissingFiles(s:s)}
                else if !s.busy {
                    VStack(spacing:14) {
                        Image(systemName:"film.stack").font(.system(size:42)).foregroundColor(.copper)
                        Text(s.current == nil ? (s.project.library.isEmpty ? tr("Twój pierwszy montaż"):tr("Oś jest pusta")) : tr("Brak podglądu")).font(.title2)
                        if s.current == nil && !s.project.library.isEmpty {
                            Text(tr("Najedź na film w bibliotece, zaznacz fragment i dodaj go do osi.")).foregroundColor(.faint).multilineTextAlignment(.center).padding(.horizontal)
                        } else if s.current == nil {
                            Button(tr("Wybierz filmy z dysku…")){s.pick()}
                            Text(tr("⌘I   Importuj     •     ⌘O   Otwórz projekt")).font(.small).foregroundColor(.gray)
                        }
                    }
                }
                if s.showingSplit {SplitPanel(s:s)}
                if let t=s.tapping {TapOverlay(s:s,t:t)}
            }
                Rule(vertical:true)
                MeterView(s:s,paths:MeterModel.paths(s.project))
            }
            HStack(spacing:12) {
                Button{s.toggle()}label:{Image(systemName:s.playing ? "pause.fill":"play.fill").frame(width:18)}.keyboardShortcut(.space,modifiers:[]).disabled(typing.on).accessibilityLabel(s.playing ? tr("Pauza"):tr("Odtwórz"))
                Text(clock(s.position)).foregroundColor(.copper).fixedSize()
                Fader(value:Binding(get:{s.position},set:{s.pause();s.seek($0)}),range:0...max(0.001,s.project.length)).accessibilityLabel(tr("Głowica"))
                Text(clock(s.project.length)).fixedSize()
                RateMenu(s:s)
                FormatMenu(s:s)
            }.font(.system(size:13).monospacedDigit()).padding(.horizontal,14).padding(.vertical,9).disabled(!s.ready && !s.project.clips.isEmpty)
        }
    }
}
struct ProxyStatus:View {
    @ObservedObject var s:Studio
    @ObservedObject var q:ProxyQueue
    var body:some View {
        if let line=q.line {Button(line){s.showingProxy=true}.buttonStyle(.plain).foregroundColor(.copper)}
        Text(tr("Podgląd"))
        Segments($s.useProxy,[(false,tr("Oryginał")),(true,tr("Proxy"))]).controlSize(.small).frame(width:150).help(tr("Proxy działa tylko dla filmów, dla których je utworzono"))
        Button(tr("Utwórz proxy…")){s.pause();s.sourceViewer.dismiss();s.showingProxy=true}.controlSize(.small).disabled(s.project.library.isEmpty)
    }
}
struct MissingFiles:View {
    @ObservedObject var s:Studio
    var body:some View {
        VStack(spacing:12){
            Image(systemName:"externaldrive.badge.questionmark").font(.system(size:36)).foregroundColor(.warn)
            Text(tr("Brakuje plików")).font(.title2)
            Text(tr("Montaż jest zachowany. Podłącz dysk albo wskaż nowe miejsce pliku.")).foregroundColor(.faint)
            ScrollView {
                VStack(spacing:6){
                    ForEach(s.missing,id:\.self){p in
                        HStack {
                            Text(URL(fileURLWithPath:p).lastPathComponent).lineLimit(1).truncationMode(.middle).help(p)
                            Spacer()
                            Button(tr("Wskaż…")){s.relink(p)}
                        }
                    }
                }
            }.frame(maxWidth:420,maxHeight:150)
            Button(tr("Sprawdź ponownie")){s.retry()}
        }.padding().foregroundColor(.white)
    }
}
struct ScopeWindow:View {
    @ObservedObject var s:Studio
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(tr("Fragmenty do dopracowania")).font(.title2.bold())
            Text(tr("Czasy dotyczą oryginałów. Zakres obejmuje tylko odcinki pozostawione na osi po cięciach."))
            if s.scopeMode==2 {
                HStack {
                    Text(tr("Od  ")+clock(s.rangeStart)).monospacedDigit()
                    Fader(value:$s.rangeStart,range:0...max(0,s.rangeEnd-0.001))
                    Button(tr("Od głowicy")){s.rangeStart=min(s.position,max(0,s.rangeEnd-0.001))}
                }
                HStack {
                    Text(tr("Do  ")+clock(s.rangeEnd)).monospacedDigit()
                    Fader(value:$s.rangeEnd,range:min(s.project.length,s.rangeStart+0.001)...s.project.length)
                    Button(tr("Do głowicy")){s.rangeEnd=max(s.position,min(s.project.length,s.rangeStart+0.001))}
                }
            }
            List(s.scope){slice in
                HStack {
                    Text(s.project.clips.first(where:{$0.id==slice.id})?.name ?? "").lineLimit(1)
                    Spacer()
                    Text(clock(slice.start)+" – "+clock(slice.end)).monospacedDigit()
                }
            }.scrollContentBackground(.hidden).frame(height:230).plate(2)
            Text(tr("Łącznie ")+clock(s.scope.reduce(0){$0+$1.end-$1.start})+tr("  •  Tylko te fragmenty zobaczy asystent.")).foregroundColor(.copper)
            HStack {Spacer();Button(tr("Gotowe")){s.showingScope=false}.buttonStyle(KeyStyle(tone:.copper)).keyboardShortcut(.defaultAction)}
        }.padding(22).frame(width:600).background(Color.ground).studioLook()
    }
}
