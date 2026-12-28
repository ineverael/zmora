import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension Studio {
    // A song of the user's own, or a sound of the program, on the timeline.
    func place(_ t:Tunes.Tune) async throws {
        let u=try await tunes.lend(t),c=try await Movie.probeSound(u)
        guard !busy else {throw Failure.message(tr("Poczekaj na zakończenie operacji."))}
        guard !project.clips.isEmpty else {
            var p=project;p.addMusicSource(c);try p.validate();update(p,at:index,seek:position);return
        }
        attempt{p in
            p.addMusicSource(c);layer=try p.addMusic(c,at:position)
        }
    }
    func borrow(_ t:Tunes.Tune) async throws->String {
        let c=try await Movie.probeSound(try await tunes.lend(t))
        guard !busy else {throw Failure.message(tr("Poczekaj na zakończenie operacji."))}
        if !project.music.contains(where:{$0.path==c.path}) {var p=project;p.addMusicSource(c);try p.validate();update(p,at:index,seek:position)}
        return c.path
    }
    func keepTune(_ c:Clip) {
        guard !savingTunes.contains(c.path) else {return}
        savingTunes.insert(c.path);let shelf=tunes
        Task {
            do {let u=try await shelf.keep(URL(fileURLWithPath:c.path),name:Tunes.title(c.path),recorded:Tunes.recorded(c.path));note=tr("Zapisano w moich utworach: ")+u.deletingPathExtension().lastPathComponent}
            catch {alert=error.localizedDescription}
            savingTunes.remove(c.path)
        }
    }
    // The strongest moment lands on the playhead.
    func addSound(_ b:Bank.Sound) {attempt{layer=try $0.addSound(b,at:min(position,max(0,$0.length-0.1)))}}
}
struct SongsSheet:View {
    @ObservedObject var s:Studio
    @StateObject private var ear=Audition()
    @StateObject private var tape=Catching()
    @AppStorage("songsTab") private var sounds=false
    @State private var group=Bank.Group.whoosh
    @State private var all:[Tunes.Tune]=[]
    @State private var name=""
    @State private var naming:Tunes.Tune?
    @State private var leaving:Tunes.Tune?
    @State private var work:Task<Void,Never>?
    @State private var told:String?
    @State private var bad=false
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(tr("Utwory i dźwięki")).font(.title2.bold());Spacer()
                Segments(Binding(get:{sounds},set:{ear.stop();sounds=$0;if $0 {tape.leave(s)}}),[(false,tr("Moje utwory")),(true,tr("Dźwięki"))]).frame(width:250)
            }
            if sounds {
                Segments(Binding(get:{group},set:{ear.stop();group=$0}),Bank.Group.allCases.map{($0,$0.title)},widest:150)
                ScrollView {LazyVStack(spacing:6) {ForEach(Bank.all.filter{$0.group==group}){sound($0)}}.padding(.trailing,10)}
                Text(tr("Najmocniejszy moment dźwięku trafi dokładnie na głowicę. Prawdziwe nagrania, bez opłat i bez internetu.")).font(.small).foregroundColor(.faint)
            } else {
                Text(tr("Te utwory widać w każdym projekcie. Gwiazdka przy muzyce w bibliotece zapisuje ją tutaj, także dźwięk z filmu.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
                if all.isEmpty {VStack(spacing:10) {Image(systemName:"music.note.list").font(.system(size:34)).foregroundColor(.copper);Text(tr("Nie masz jeszcze zapisanych utworów."))}.frame(maxWidth:.infinity,maxHeight:.infinity)}
                else {ScrollView {LazyVStack(spacing:6) {ForEach(all){tune($0)}}.padding(.trailing,10)}}
                CatchTools(c:tape)
                if let told {Text(told).font(.small.monospacedDigit()).foregroundColor(bad ? .warn:.copper)}
            }
            HStack(spacing:8) {
                if !sounds {
                    Button{record()} label:{Label(tr("Nagraj z Maca"),systemImage:"record.circle")}.disabled(tape.state != .idle).help(tr("Nagrywa muzykę, która gra w innej aplikacji, prosto z systemu, bez mikrofonu. Do 10 minut."))
                    Button(tr("Zapisz wszystko…")){pack()}.disabled(all.isEmpty || work != nil).help(tr("Zapisuje utwory i dźwięki Zmory w folderze „Zmora muzyka”. Wczytasz go na iPhonie i na innym Macu."))
                    Button(tr("Wczytaj…")){bring()}.disabled(work != nil).help(tr("Dodaje utwory z folderu albo z plików. Te, które już masz, pomija."))
                    if work != nil {ProgressView().controlSize(.small);Button(tr("Przerwij")){work?.cancel()}}
                }
                Spacer()
                Button(tr("Zamknij")){s.showingSongs=false}.keyboardShortcut(.cancelAction)
            }
        }.padding(22).frame(width:640,height:560).background(Color.ground).studioLook()
        .task{await read()}.onDisappear{ear.stop();tape.leave(s);work?.cancel()}
        .alert(tr("Nazwa utworu"),isPresented:Binding(get:{naming != nil},set:{if !$0 {naming=nil}})) {
            TextField(tr("Nazwa"),text:$name)
            Button(tr("Zapisz")){if let t=naming {run{try s.tunes.rename(t,name)}}}.keyboardShortcut(.defaultAction)
            Button(tr("Anuluj"),role:.cancel){}
        }
        .alert(tr("Usunąć z moich utworów?"),isPresented:Binding(get:{leaving != nil},set:{if !$0 {leaving=nil}})) {
            Button(tr("Usuń"),role:.destructive){if let t=leaving {run{try FileManager.default.trashItem(at:t.url,resultingItemURL:nil)}}}
            Button(tr("Anuluj"),role:.cancel){}
        } message:{Text((leaving?.name ?? "")+". "+tr("Plik trafi do Kosza. W filmach, w których już jest, zostaje."))}
    }
    private func line<M:View>(_ c:Clip,_ title:String,_ about:String,_ add:@escaping ()->Void,@ViewBuilder _ more:()->M)->some View {
        let on=ear.path==c.path
        return HStack(spacing:10) {
            Button{s.pause();s.sourceViewer.stop();ear.toggle(c)} label:{Image(systemName:on ? "stop.fill":"play.fill").frame(width:14)}.accessibilityLabel((on ? tr("Zatrzymaj "):tr("Odsłuchaj "))+title)
            VStack(alignment:.leading,spacing:1) {Text(title).lineLimit(1).truncationMode(.middle);if !about.isEmpty {Text(about).font(.small).foregroundColor(.faint).lineLimit(1)}}
            Spacer(minLength:4)
            Text(c.length<10 ? String(format:"%.1f s",c.length).replacingOccurrences(of:".",with:comma):brief(c.length)).font(.small.monospacedDigit()).foregroundColor(.faint)
            Button(tr("Dodaj")){ear.stop();add()}.disabled(s.busy).accessibilityLabel(tr("Dodaj")+" "+title)
            more()
        }.controlSize(.small).padding(.horizontal,10).padding(.vertical,7).background(RoundedRectangle(cornerRadius:6).fill(Color.white.opacity(0.045)))
    }
    private func sound(_ b:Bank.Sound)->some View {
        line(Clip(path:Bank.source(b.word)?.path ?? "",start:0,end:b.length),trName(b.name),trName(b.about),{s.addSound(b)}){EmptyView()}.disabled(s.project.clips.isEmpty)
    }
    private func tune(_ t:Tunes.Tune)->some View {
        line(Clip(path:t.url.path,start:0,end:t.length),t.name,"",{Task {do {try await s.place(t)} catch {told=error.localizedDescription;bad=true}}}) {
            Menu("⋯") {
                Button(tr("Zmień nazwę…")){name=t.name;naming=t}
                Button(tr("Pokaż w Finderze")){NSWorkspace.shared.activateFileViewerSelecting([t.url])}
                Button(tr("Usuń…")){ear.stop();leaving=t}
            }.menuStyle(.borderlessButton).frame(width:34).accessibilityLabel(tr("Więcej"))
        }
    }
    private func record() {
        ear.stop();s.pause();s.sourceViewer.stop();told=nil
        tape.start(s.tunes){u in
            let n=u.deletingPathExtension().lastPathComponent
            s.note=tr("Zapisano w moich utworach: ")+n;told=s.note;bad=false;Task {await read()}
        }
    }
    private func read() async {all=await s.tunes.all()}
    private func run(_ f:() throws->Void) {do {try f();told=nil} catch {told=error.localizedDescription;bad=true};Task {await read()}}
    private func pack() {
        let p=NSOpenPanel();p.canChooseDirectories=true;p.canChooseFiles=false;p.canCreateDirectories=true;p.prompt=tr("Zapisz tutaj")
        p.message=tr("Zmora utworzy tu folder „Zmora muzyka”. Plików, które już tam są, nie zmieni.")
        p.begin {r in
            guard r == .OK,let u=p.url else {return}
            let shelf=s.tunes;told=tr("Zbieram utwory");bad=false
            work=Task {
                do {let o=try await Task.detached{try shelf.pack(into:u)}.value;told=tr("Biblioteka zapisana. Nowych utworów: \(o.new)");NSWorkspace.shared.activateFileViewerSelecting([o.folder])}
                catch {told=error.localizedDescription;bad=true}
                work=nil
            }
        }
    }
    private func bring() {
        let p=NSOpenPanel();p.canChooseDirectories=true;p.canChooseFiles=true;p.allowsMultipleSelection=true;p.allowedContentTypes=[.audio,.folder];p.prompt=tr("Wczytaj")
        p.message=tr("Wskaż folder „Zmora muzyka” albo pliki z muzyką.")
        p.begin {r in
            guard r == .OK,!p.urls.isEmpty else {return}
            let shelf=s.tunes,list=p.urls;bad=false;told=tr("Wczytuję")
            work=Task {
                do {
                    let job=Task.detached{try await shelf.bring(list){n,all in Task {@MainActor in if work != nil {told=tr("Wczytuję \(n) z \(all)")}}}}
                    let o=try await withTaskCancellationHandler {try await job.value} onCancel:{job.cancel()}
                    bad=o.bad>0;work=nil
                    told=o.new+o.known+o.bad==0 ? tr("Nie ma tu utworów."):tr("Dodane: \(o.new), już były: \(o.known), nieudane: \(o.bad).")
                } catch is CancellationError {told=nil} catch {told=error.localizedDescription;bad=true}
                work=nil;await read()
            }
        }
    }
}
