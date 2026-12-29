import SwiftUI
import AVKit
import Combine

// Starts the window, or the small MCP program when an assistant launches it.
@main enum Entry {
    // Started through a link, the program does not know its own bundle, so the link is followed first.
    static var version:String {
        let app=Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return app.flatMap{Bundle(url:$0)}?.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0"
    }
    static func main() {
        let a=CommandLine.arguments
        if a.dropFirst().contains("--mcp") || (a.first as NSString?)?.lastPathComponent=="lumora-mcp" {Bridge.run(version:version)}
        else {Zmora.main()}
    }
}
@MainActor final class AssistantLink:ObservableObject,AssistantHost {
    struct Note:Identifiable {let id=UUID();let date=Date();let text:String}
    private weak var s:Studio?
    private var server:Server?
    @Published private(set) var on=false
    @Published private(set) var problem:String?
    @Published private(set) var proposal:Proposal? {didSet{if proposal?.id != oldValue?.id {pick(Set(proposal?.parts ?? []))}}}
    // The parts the user wants, and the proposal made of them alone.
    @Published private(set) var wanted=Set<Change.Part>()
    @Published private(set) var chosen:Proposal?
    @Published private(set) var unfit:String?
    @Published private(set) var marks:[Planned]=[]
    private(set) var skipped:[Change.Part]=[]
    func pick(_ some:Set<Change.Part>) {
        wanted=some;unfit=nil;chosen=nil
        if let p=proposal {do {chosen=try p.taking(some)} catch {unfit=error.localizedDescription}}
        marks=chosen.map{$0.base.differences(to:$0.result)} ?? []
    }
    @Published private(set) var notes:[Note]=[]
    // The user's switch. It stays as they left it, also after edits and after Zmora is opened again.
    @Published var framesAllowed=UserDefaults.standard.bool(forKey:"assistantFrames") {didSet{UserDefaults.standard.set(framesAllowed,forKey:"assistantFrames")}}
    // Sounds from the internet. Off until the user allows it.
    let library=Sounds()
    var sounds:Sounds? {library}
    var made:SmoothStore? {s?.smoothStore}
    var painter:Painter? {get throws {try s?.paintModel.painter()}}
    @Published private(set) var heard:(words:String,list:[Sounds.Found])=("",[])
    @Published var soundsAllowed=UserDefaults.standard.bool(forKey:"assistantSounds") {
        didSet {UserDefaults.standard.set(soundsAllowed,forKey:"assistantSounds");library.permit.on=soundsAllowed}
    }
    func found(_ list:[Sounds.Found],for words:String) {heard=(words,list)}
    // Library films the assistant may look through. Forgotten when Zmora closes.
    @Published private(set) var shared=Set<String>()
    func share(_ paths:[String],_ yes:Bool) {if yes {shared.formUnion(paths)} else {shared.subtract(paths)}}
    private func view(_ s:Studio)->Reach {Reach(s.project,s.scopeRange,shared:shared.subtracting(s.missing))}
    private(set) var proposalState:(id:UUID,state:Proposal.State)?
    var chat=Chat()
    let memory=Habits()
    var habits:Habits? {memory}
    let notebook=ProjectDesk()
    var desk:ProjectDesk? {notebook}
    var kitchen:Kitchen? {s.map{Kitchen(own:$0.presets.own,parts:$0.sourceViewer.chosenParts,beats:$0.beats,stills:$0.stills)}}
    var delivery:Delivery? {s?.delivery}
    private var watch:AnyCancellable?,watchNote:AnyCancellable?
    // Another project: what the assistant has read and offered belonged to the old one.
    func leave() {notebook.leave();proposalState=nil}
    func noted(_ yes:Bool) {
        log(yes ? tr("Dopisano do notatki projektu."):tr("Wpis nie trafił do notatki."))
        chat.tell(yes ? tr("Użytkownik dopisał to do notatki projektu."):tr("Użytkownik nie chce tego wpisu w notatce projektu."))
    }
    func kept(_ t:String?) {
        log(t.map{tr("Zapamiętano: ")+$0} ?? tr("Zasada nie została zapamiętana."))
        chat.tell(t.map{tr("Użytkownik zapamiętał zasadę „")+$0+"”."} ?? tr("Użytkownik nie chce zapamiętać tej zasady."))
    }
    private var leaving:NSObjectProtocol?
    func attach(_ s:Studio) {
        self.s=s;watch=memory.objectWillChange.sink{[weak self] in self?.objectWillChange.send()};watchNote=notebook.objectWillChange.sink{[weak self] in self?.objectWillChange.send()};chat.host=self;chat.door={[weak self] in try self?.lend($0)};library.permit.on=soundsAllowed
        if leaving==nil {leaving=NotificationCenter.default.addObserver(forName:NSApplication.willTerminateNotification,object:nil,queue:.main){_ in Errand.stopAll()}}
        if UserDefaults.standard.bool(forKey:"assistantLink") {open()}
    }
    func connect(_ want:Bool) {
        UserDefaults.standard.set(want,forKey:"assistantLink")
        problem=nil
        server?.stop();server=nil;on=false
        if want {open()} else if lent {try? serve()}
    }
    // The chat on a subscription needs the tools only while it answers. The user's own switch stays as it was.
    private var lent=false
    private func lend(_ yes:Bool) throws {
        lent=yes
        if yes {if server==nil {try serve()}} else if !on {server?.stop();server=nil}
    }
    private func open() {
        do {try serve();on=true} catch {server?.stop();server=nil;problem=error.localizedDescription}
    }
    private func serve() throws {
            try FileManager.default.createDirectory(at:Wire.folder,withIntermediateDirectories:true)
            let assistant=Assistant(host:self)
            server=try Server(path:Wire.socket){line in
                // Keeps measurements quick while Zmora is behind other windows.
                let busy=ProcessInfo.processInfo.beginActivity(options:.userInitiated,reason:"Asystent mierzy montaż")
                defer{ProcessInfo.processInfo.endActivity(busy)}
                return await Server.answer(line,assistant)
            }
            try link()
    }
    private func link() throws {
        guard let me=Bundle.main.executableURL else {return}
        let files=FileManager.default,place=URL(fileURLWithPath:Wire.launcher)
        if let old=try? files.destinationOfSymbolicLink(atPath:place.path) {
            if old==me.path {return}
            try files.removeItem(at:place)
        } else if files.fileExists(atPath:place.path) {throw Failure.message(tr("W miejscu programu połączenia leży inny plik: ")+place.path)}
        try files.createSymbolicLink(at:place,withDestinationURL:me)
    }
    func reach() throws->Reach {
        guard let s else {throw Failure.message(tr("Zmora się zamyka."))}
        let r=view(s)
        guard !s.project.clips.isEmpty || !r.films.isEmpty || !r.tunes.isEmpty else {throw Failure.message(tr("Oś montażu jest pusta. Użytkownik musi ułożyć ujęcia albo zaznaczyć filmy w zakładce AI w części „Filmy do przejrzenia” albo „Muzyka do przejrzenia”."))}
        guard !s.busy else {throw Failure.message(tr("Zmora właśnie przygotowuje montaż. Spróbuj za kilka sekund."))}
        guard s.ready || s.project.clips.isEmpty else {throw Failure.message(tr("Montaż nie jest gotowy, na przykład brakuje plików. Użytkownik zobaczy szczegóły w Zmorze."))}
        return r
    }
    var filtersOnCPU:Bool {s?.cpu ?? false}
    var luts:LutShelf {s?.refreshLuts();return s?.luts ?? LutShelf()}
    var styles:StyleShelf {s?.styles ?? StyleShelf()}
    func receive(_ p:Proposal) throws {
        guard s?.project.apart==p.base else {throw Failure.message(tr("Montaż się zmienił. Odczytaj go ponownie."))}
        proposal=p;proposalState=(p.id,.czeka)
    }
    func log(_ text:String) {notes=Array(([Note(text:text)]+notes).prefix(30))}
    func projectChanged() {
        guard let p=proposal,s?.project.apart != p.base else {return}
        proposal=nil;proposalState=(p.id,.niewazna);log(tr("Propozycja straciła ważność, bo montaż się zmienił."))
    }
    func decide(_ id:UUID,_ yes:Bool) {
        guard let p=proposal,p.id==id,let s else {return}
        if yes {
            guard !s.busy,s.project.apart==p.base,let whole=proposal,let p=chosen else {return}
            guard !p.result.breaks(p.base) else {s.alert=Project.shut;return}
            skipped=whole.parts.filter{!wanted.contains($0)}
            let left=skipped.isEmpty ? "":tr(" Bez: ")+skipped.map{$0.title.lowercased()}.joined(separator:"; ")+"."
            proposal=nil;proposalState=(id,.przyjeta)
            s.sourceViewer.dismiss();s.pause();s.keepNote();var new=Project.remembering(p,without:skipped);new.memory=s.project.memory
            s.update(new,at:s.place(in:p.result),seek:min(s.position,p.result.length));notebook.saw(s.project)
            if let d=p.delivery {s.delivery=d;s.deliveryKept=s.project.four}
            for x in p.keeps {do {try s.styles.save(x)} catch {s.alert=error.localizedDescription}}
            log(tr("Zastosowano: ")+p.title+(left.isEmpty ? "":"."+left));chat.tell(tr("Użytkownik zastosował propozycję „")+p.title+"”."+left)
        } else {proposal=nil;proposalState=(id,.odrzucona);s.remember{$0.refuse(p.title)};log(tr("Odrzucono: ")+p.title);chat.tell(tr("Użytkownik odrzucił propozycję „")+p.title+"”.")}
    }
    enum Client:String,CaseIterable {case json,claude,codex
        var title:String {[tr("Konfiguracja JSON dla Claude"),tr("Polecenie dla Claude Code"),tr("Wpis dla Codex")][Client.allCases.firstIndex(of:self)!]}
    }
    func copy(_ c:Client) {
        let path=Wire.launcher,text:String
        switch c {
        case .json:text="{\n  \"mcpServers\": {\n    \"lumora\": { \"command\": \"\(path)\" }\n  }\n}"
        case .claude:text="claude mcp add --scope user lumora -- \"\(path)\""
        case .codex:text="[mcp_servers.lumora]\ncommand = \"\(path)\""
        }
        NSPasteboard.general.clearContents();NSPasteboard.general.setString(text,forType:.string)
        log(tr("Skopiowano: ")+c.title)
    }
}
struct AssistantPanel:View {
    @ObservedObject var s:Studio
    @ObservedObject var a:AssistantLink
    @State private var looking=false
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            if let p=a.proposal {
                Heading(tr("Propozycja"))
                VStack(alignment:.leading,spacing:8) {
                    ProposalText(p:a.chosen ?? p)
                    if p.parts.count>1 {
                        Text(tr("Co przyjąć")).font(.small.weight(.semibold)).padding(.top,2)
                        ForEach(p.parts,id:\.self){k in
                            Toggle(k.title,isOn:Binding(get:{a.wanted.contains(k)},set:{a.pick($0 ? a.wanted.union([k]):a.wanted.subtracting([k]))})).font(.small)
                        }
                    }
                    if let t=a.unfit {Text(a.wanted.isEmpty ? t:tr("Tych części nie da się przyjąć osobno. ")+t).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)}
                    Button{s.pause();looking=true} label:{Text(tr("Obejrzyj przed i po…")).frame(maxWidth:280)}.disabled(a.chosen==nil)
                    HStack(spacing:6) {
                        Button{a.decide(p.id,false)} label:{Text(tr("Odrzuć")).frame(maxWidth:136)}
                        Button{a.decide(p.id,true)} label:{Text(a.chosen != nil && a.wanted.count<p.parts.count ? tr("Zastosuj część"):tr("Zastosuj")).frame(maxWidth:136)}.buttonStyle(KeyStyle(tone:.copper)).disabled(a.chosen==nil)
                    }
                }.plate()
                .sheet(isPresented:$looking){ProposalSheet(a:a,p:a.chosen ?? p,cpu:s.cpu,smooth:s.smoothStore)}
                Rule()
            }
            if let o=a.memory.offer {
                HabitOffer(h:a.memory,o:o){a.kept($0)}.id(o.id)
                Rule()
            }
            if let o=a.notebook.offer {
                NoteOffer(s:s,d:a.notebook,o:o){a.noted($0)}.id(o.id)
                Rule()
            }
            HStack {
                Heading(tr("Asystent AI"));Spacer()
                if !s.assistantOut {Button{s.detachAssistant()} label:{Image(systemName:"macwindow.on.rectangle")}.controlSize(.small).help(tr("Otwórz panel AI w osobnym oknie")).accessibilityLabel(tr("Otwórz panel AI w osobnym oknie"))}
            }
            ChatView(c:a.chat,tall:s.assistantOut).id(ObjectIdentifier(a.chat))
            Rule()
            NoteBox(s:s)
            Rule()
            HabitList(h:a.memory)
            Rule()
            Heading(tr("Zgody"))
            Toggle(tr("Pozwól wysyłać klatki"),isOn:$a.framesAllowed).help(tr("Klatki trafiają do AI, z którym rozmawiasz. Dotyczy zakresu osi i zaznaczonych filmów, także dodanych później. Zmora pamięta ten wybór, dopóki go nie wyłączysz."))
            Toggle(tr("Pozwól szukać dźwięków w internecie"),isOn:$a.soundsAllowed).help(tr("Do Openverse wychodzi tylko hasło, np. „wind in trees”. Nagrania CC0 pobierają się z cdn.freesound.org. Hasła zobaczysz w „Ostatnich działaniach”."))
            Rule()
            Heading(tr("Claude lub Codex z zewnątrz"))
            Toggle(tr("Połączenie z asystentem"),isOn:Binding(get:{a.on},set:{a.connect($0)}))
            if let t=a.problem {Text(t).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)}
            if a.on {
                Menu(tr("Kopiuj ustawienia połączenia")){ForEach(AssistantLink.Client.allCases,id:\.self){c in Button(c.title){a.copy(c)}}}
                    .menuStyle(.borderlessButton).font(.small)
            } else {hint(tr("Po włączeniu Claude lub Codex może mierzyć obraz i dźwięk oraz proponować zmiany. Decyzja zawsze należy do Ciebie."))}
            Rule()
            FilmChoice(s:s,a:a)
            if !a.heard.list.isEmpty {
                Rule()
                SoundList(s:s,a:a)
            }
            Rule()
            Heading(tr("Zakres dla AI"))
            Segments($s.scopeMode,[(0,tr("Cała oś")),(1,tr("Ujęcie")),(2,tr("Od–do"))])
            Button(tr("Sprawdź fragmenty…")){s.pause();s.showingScope=true}.disabled(s.current==nil)
            PastList(s:s)
            if !a.notes.isEmpty {
                Rule()
                Heading(tr("Ostatnie działania"))
                ForEach(a.notes.prefix(8)){n in
                    HStack(alignment:.firstTextBaseline,spacing:6) {
                        Text(n.date.formatted(date:.omitted,time:.shortened)).foregroundColor(.faint)
                        Text(verbatim:n.text).fixedSize(horizontal:false,vertical:true)
                    }.font(.small)
                }
            }
        }
    }
    private func hint(_ t:String)->some View {Text(t).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
}
struct FilmChoice:View {
    @ObservedObject var s:Studio
    @ObservedObject var a:AssistantLink
    var body:some View {
        let all=s.project.library
        Heading(tr("Filmy do przejrzenia"))
        HStack(spacing:4) {
            Button(tr("Wszystkie")){a.share(all.map{$0.path},true)}.disabled(all.allSatisfy{a.shared.contains($0.path)})
            Button(tr("Żadne")){a.share(all.map{$0.path},false)}.disabled(!all.contains{a.shared.contains($0.path)})
        }.controlSize(.small)
        if all.isEmpty {note(tr("Najpierw dodaj filmy do biblioteki."))}
        else {
            ScrollView {
                LazyVStack(alignment:.leading,spacing:6) {
                    ForEach(all){c in
                        Toggle(isOn:Binding(get:{a.shared.contains(c.path)},set:{a.share([c.path],$0)})) {
                            HStack {Text(c.name).lineLimit(1).truncationMode(.middle);Spacer(minLength:4);Text(c.still ? tr("zdjęcie"):clock(c.length)).font(.small.monospacedDigit()).foregroundColor(.faint)}
                        }.disabled(s.missing.contains(c.path))
                    }
                }.padding(.vertical,2)
            }.frame(height:min(132,Double(all.count)*22+4))
        }
        if !s.project.music.isEmpty {
            Heading(tr("Muzyka do przejrzenia")).padding(.top,4)
            ForEach(s.project.music){c in
                Toggle(isOn:Binding(get:{a.shared.contains(c.path)},set:{a.share([c.path],$0)})) {
                    HStack {Text(c.name).lineLimit(1).truncationMode(.middle);Spacer(minLength:4);Text(clock(c.length)).font(.small.monospacedDigit()).foregroundColor(.faint)}
                }.disabled(s.missing.contains(c.path))
            }
        }
    }
    private func note(_ t:String)->some View {Text(t).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
}
// Plays one found sound, only after a click. The file comes by the same guarded way as for a proposal.
@MainActor final class SoundPlayer:ObservableObject {
    @Published private(set) var label:String?
    @Published private(set) var loading=false
    @Published private(set) var problem:String?
    private var player:AVAudioPlayer?
    private var work:Task<Void,Never>?
    func toggle(_ f:Sounds.Found,_ sounds:Sounds) {
        let same=label==f.label
        stop()
        if same {return}
        label=f.label;loading=true;problem=nil
        work=Task {
            do {
                let c=try await sounds.file(f.sound)
                guard !Task.isCancelled else {return}
                let p=try AVAudioPlayer(contentsOf:URL(fileURLWithPath:c.path))
                player=p;loading=false;p.play()
            } catch {
                guard !Task.isCancelled else {return}
                problem=error.localizedDescription==Permit.refusal ? tr("Najpierw włącz „Pozwól szukać dźwięków w internecie”."):error.localizedDescription
                label=nil;loading=false
            }
        }
    }
    func stop() {work?.cancel();work=nil;player?.stop();player=nil;label=nil;loading=false}
    func tick() {if let p=player,!p.isPlaying {stop()}}
}
struct SoundList:View {
    @ObservedObject var s:Studio
    @ObservedObject var a:AssistantLink
    @StateObject private var p=SoundPlayer()
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            Heading(tr("Znalezione dźwięki"))
            Text(verbatim:"„"+a.heard.words+"”").font(.small).foregroundColor(.faint)
            ForEach(a.heard.list){f in
                HStack(spacing:6) {
                    Button{s.sourceViewer.stop();s.pause();p.toggle(f,a.library)} label:{
                        Image(systemName:p.label==f.label ? "stop.fill":"play.fill").frame(width:14)
                    }.controlSize(.small).accessibilityLabel((p.label==f.label ? tr("Zatrzymaj "):tr("Odsłuchaj "))+f.label).help(p.label==f.label ? tr("Zatrzymaj"):tr("Odsłuchaj. Pierwszy raz nagranie pobiera się z internetu, około ")+String(Int((f.sound.seconds/Recording.pace).rounded(.up)))+" s.")
                    // Written by strangers, so shown as plain text only.
                    VStack(alignment:.leading,spacing:1) {
                        Text(verbatim:f.label+"  "+f.sound.title).lineLimit(1).truncationMode(.tail)
                        Text(verbatim:f.sound.author).lineLimit(1).font(.small).foregroundColor(.faint)
                    }.help(Text(verbatim:f.sound.title+" • "+f.sound.author+" • CC0"))
                    Spacer(minLength:4)
                    if p.loading && p.label==f.label {ProgressView().controlSize(.small)}
                    else {Text(String(clock(f.sound.seconds).prefix(5))).font(.small.monospacedDigit()).foregroundColor(.faint)}
                }
            }
            if let t=p.problem {Text(verbatim:t).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)}
        }
        .onDisappear{p.stop()}
        .onChange(of:s.playing){if $0 {p.stop()}}
        .onReceive(Timer.publish(every:0.3,on:.main,in:.common).autoconnect()){_ in p.tick()}
    }
}
struct ProposalText:View {
    let p:Proposal
    var body:some View {
        // Written by the assistant, so it is shown as plain text only.
        Text(verbatim:p.title).font(.system(size:13,weight:.semibold)).fixedSize(horizontal:false,vertical:true)
        if !p.reason.isEmpty {Text(verbatim:p.reason).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
        ForEach(Array(p.shown.prefix(12).enumerated()),id:\.offset){_,l in Text(verbatim:l).font(.small).fixedSize(horizontal:false,vertical:true)}
        if p.lines.count>12 {Text(tr("oraz \(p.lines.count-12) innych. Pełna lista w podglądzie.")).font(.small).foregroundColor(.warn)}
        Text(abs(p.base.length-p.result.length)<0.001 ? tr("Długość bez zmian"):tr("Długość ")+clock(p.base.length)+" → "+clock(p.result.length)).font(.small.monospacedDigit()).foregroundColor(.copper)
    }
}
@MainActor final class ProposalPlayer:ObservableObject {
    let player=AVPlayer()
    @Published var after=true {didSet{if after != oldValue {show(position)}}}
    @Published var position=0.0
    @Published var playing=false
    @Published var problem:String?
    @Published private(set) var ready=false
    // Nothing before means the timeline was empty.
    private var movies:[Movie?]=[]
    @Published private(set) var fresh=false
    // Nothing after means that every clip goes.
    @Published private(set) var bare=false
    private var lengths=[0.0,0.0]
    var length:Double {lengths[after ? 1:0]}
    func load(_ a:Project,_ b:Project,cpu:Bool,smooth:SmoothStore) async {
        do {
            fresh=a.clips.isEmpty;bare=b.clips.isEmpty
            movies=[fresh ? nil:try await Movie.make(a,preview:true,cpu:cpu,smooth:smooth),bare ? nil:try await Movie.make(b,preview:true,cpu:cpu,smooth:smooth)]
            lengths=[a.length,b.length];ready=true
            if bare {after=false} else {show(b.firstChange(since:a))}
        } catch {problem=error.localizedDescription}
    }
    private func show(_ t:Double) {
        guard ready,let m=movies[after ? 1:0] else {return}
        pause();player.replaceCurrentItem(with:m.item());seek(t)
    }
    func seek(_ t:Double) {position=min(max(0,t),max(0,length-0.04));player.seek(to:time(position),toleranceBefore:.zero,toleranceAfter:.zero)}
    func pause() {player.pause();playing=false}
    func toggle() {
        guard ready else {return}
        if playing {pause();return}
        if position>=length-0.1 {seek(0)}
        player.play();playing=true
    }
    func tick() {
        guard playing,player.currentTime().seconds.isFinite else {return}
        position=min(length,player.currentTime().seconds)
        if player.rate==0,position>=length-0.1 {playing=false}
    }
}
struct ProposalSheet:View {
    @ObservedObject var a:AssistantLink
    let p:Proposal
    let cpu:Bool
    let smooth:SmoothStore
    @StateObject private var m=ProposalPlayer()
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            CompareView(m:m,names:(tr("Przed"),tr("Po")))
            ScrollView {
                VStack(alignment:.leading,spacing:6) {
                    Text(verbatim:p.title).font(.system(size:14,weight:.semibold))
                    Text(verbatim:p.reason).foregroundColor(.faint)
                    ForEach(Array(p.shown.enumerated()),id:\.offset){_,l in Text(verbatim:l)}
                }.font(.system(size:12)).frame(maxWidth:.infinity,alignment:.leading)
            }.frame(height:120).plate()
            HStack {
                if a.proposal?.id != p.id {Text(tr("Ta propozycja nie jest już aktualna.")).foregroundColor(.warn)}
                Spacer()
                Button(tr("Wróć")){dismiss()}.keyboardShortcut(.cancelAction)
                Group {
                    Button(tr("Odrzuć")){a.decide(p.id,false);dismiss()}
                    Button(tr("Zastosuj")){a.decide(p.id,true);dismiss()}.buttonStyle(KeyStyle(tone:.copper))
                }.disabled(a.proposal?.id != p.id)
            }
        }.padding(18).frame(width:756).background(Color.ground).studioLook()
        .task{await m.load(p.base,p.result,cpu:cpu,smooth:smooth)}
        .onDisappear{m.pause()}
    }
}
struct ProposalBadge:View {
    @ObservedObject var s:Studio
    @ObservedObject var a:AssistantLink
    @AppStorage("inspectorTab") private var tab=0
    var body:some View {
        if (a.proposal != nil || a.memory.offer != nil) && (s.assistantOut || tab != 2) {Button(a.proposal != nil ? tr("Nowa propozycja asystenta"):tr("Asystent pyta o zasadę")){if s.assistantOut {s.detachAssistant()} else {tab=2}}.buttonStyle(KeyStyle(tone:.copper)).controlSize(.small)}
    }
}
