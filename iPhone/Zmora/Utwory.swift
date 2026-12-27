import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

// Where music comes from, and the songs this project has already had. However many there are, the sheet stays the same and only the list scrolls.
struct SongsView:View {
    enum Source {case files,photos,record}
    struct Song:Identifiable {let id:UUID,path:String,title:String,facts:String,added:Date,used:Bool}
    @ObservedObject var m:Montage
    let from:(Source)->Void,take:(String)->Void
    var none:(()->Void)?
    var bank:((Bank.Sound)->Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var player:AVPlayer?
    @State private var heard:String?
    @State private var leaving:Song?
    @Binding private var open:Bool
    @State private var group = Bank.Group.whoosh
    @State private var mine:Bool?
    @State private var tunes:[Tunes.Tune] = []
    @State private var naming:Tunes.Tune?
    @State private var name = ""
    @State private var losing:Tunes.Tune?
    @State private var problem:String?
    @State private var saving = Set<String>()
    @State private var parcel:URL?
    @State private var sending = false
    @State private var fetching = false
    @State private var work:String?
    @State private var told:String?
    init(m:Montage,open:Binding<Bool> = .constant(false),from:@escaping (Source)->Void,take:@escaping (String)->Void,none:(()->Void)? = nil,bank:((Bank.Sound)->Void)? = nil) {
        self.m = m;self.from = from;self.take = take;self.none = none;self.bank = bank;_open = open
    }
    private var songs:[Song] {
        m.project.music.compactMap{c in
            guard let a = try? FileManager.default.attributesOfItem(atPath:c.path) else {return nil}
            let d = a[.creationDate] as? Date ?? .distantPast,used = m.project.layers.contains{$0.clip.path==c.path}
            let day = Calendar.current.isDateInToday(d) ? "dzisiaj":Calendar.current.isDateInYesterday(d) ? "wczoraj":d.formatted(.dateTime.day().month(.wide).locale(Locale(identifier:"pl_PL")))
            return Song(id:c.id,path:c.path,title:Picked.title(c.path),facts:Say.short(c.end-c.start)+", "+day+" "+d.formatted(.dateTime.hour().minute().locale(Locale(identifier:"pl_PL")))+(used ? ", na osi":""),added:d,used:used)
        }.sorted{$0.added>$1.added}
    }
    static func tall(_ n:Int)->Double {min(500,(n==0 ? 206:226)+Double(n)*66)}
    var body:some View {
        let all = songs,own = mine ?? all.isEmpty,count = own ? tunes.count:all.count
        VStack(spacing:0) {
            if open {shelf} else {
            HStack {Text("Muzyka").font(.headline);Spacer();if let none {Button("Bez muzyki",action:none).font(.subheadline.weight(.semibold)).foregroundStyle(Shade.copper).frame(minHeight:44)};Sign("xmark","Zamknij") {dismiss()}}.padding(.leading,16).padding(.trailing,6).padding(.top,10)
            HStack(spacing:8) {
                tile("Pliki","folder") {from(.files)}
                tile("Z filmu","film") {from(.photos)}
                tile("Nagraj","record.circle") {from(.record)}
                if bank != nil {tile("Dźwięki","waveform") {quiet();open = true}}
            }.padding(.horizontal,16).padding(.top,4).padding(.bottom,14)
                Choice(all:[(false,"W tym projekcie"),(true,"Moje utwory")],now:own) {quiet();mine = $0}.padding(.horizontal,16).padding(.bottom,10)
                if own {whole.padding(.horizontal,16).padding(.bottom,10)}
                ScrollView {LazyVStack(spacing:8) {if own {ForEach(tunes) {row($0)}} else {ForEach(all) {row($0)}}}.padding(.horizontal,16).padding(.bottom,16)}.scrollBounceBehavior(.basedOnSize)
            }
        }
        .foregroundStyle(Shade.ink).presentationDetents(open ? [.height(500),.large]:count>4 ? [.height(SongsView.tall(count)),.large]:[.height(SongsView.tall(count)+(own ? 54:0))]).presentationBackground(Shade.ground)
        .ask("Usunąć ten utwór z projektu?",note:leaving.map{$0.title+", "+$0.facts},on:Binding(get:{leaving != nil},set:{if !$0 {leaving = nil}})) {
            guard let s = leaving else {return []}
            return [Answer(name:"Usuń utwór") {m.stock {try? $0.removeSource(s.path)}}]
        }
        .task {tunes = await Tunes.all()}
        .ask("Usunąć z moich utworów?",note:losing.map{$0.name+". W filmach, w których już jest, zostaje."},on:Binding(get:{losing != nil},set:{if !$0 {losing = nil}})) {
            guard let t = losing else {return []}
            return [Answer(name:"Usuń utwór") {run {try Tunes.delete(t)}}]
        }
        .alert("Nazwa utworu",isPresented:Binding(get:{naming != nil},set:{if !$0 {naming = nil}})) {
            TextField("Nazwa",text:$name);Button("Zapisz") {if let t = naming {run {try Tunes.rename(t,name)}}};Button("Anuluj",role:.cancel) {}
        }
        .problem($problem)
        .fileMover(isPresented:$sending,file:parcel) {r in
            if case .failure(let e) = r,(e as? CocoaError)?.code != .userCancelled {problem = e.localizedDescription} else if case .success = r {say("Biblioteka zapisana")}
        }
        .background {
            Color.clear.fileImporter(isPresented:$fetching,allowedContentTypes:[.folder,.audio],allowsMultipleSelection:true) {r in
                switch r {case .success(let u):bring(u);case .failure(let e):problem = e.localizedDescription}
            }
        }
        .interactiveDismissDisabled(work != nil)
        .onDisappear {quiet()}
        .onReceive(NotificationCenter.default.publisher(for:AVPlayerItem.didPlayToEndTimeNotification)) {n in if n.object as? AVPlayerItem === player?.currentItem {quiet()}}
    }
    // The whole collection at once, through the Files app, so also iCloud Drive.
    @ViewBuilder private var whole:some View {
        if let t = work ?? told {
            HStack(spacing:10) {if work != nil {ProgressView().controlSize(.small)};Text(t).font(.subheadline).monospacedDigit()}.frame(maxWidth:.infinity,minHeight:44)
        } else {
            HStack(spacing:8) {
                action("Zapisz wszystko","square.and.arrow.up") {pack()}.disabled(tunes.isEmpty).opacity(tunes.isEmpty ? 0.4:1)
                action("Wczytaj","square.and.arrow.down") {quiet();fetching = true}
            }
        }
    }
    private func action(_ n:String,_ icon:String,_ act:@escaping ()->Void)->some View {
        Button(action:act) {HStack(spacing:6) {Image(systemName:icon).foregroundStyle(Shade.copper);Text(n)}.font(.subheadline.weight(.semibold)).frame(maxWidth:.infinity,minHeight:44).background(Shade.card,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())}.buttonStyle(.plain)
    }
    private func say(_ t:String) {told = t;Task {try? await Task.sleep(for:.seconds(4));if told==t {told = nil}}}
    private func pack() {
        quiet();work = "Zbieram utwory"
        Task {do {parcel = try await Tunes.pack();sending = true} catch {problem = error.localizedDescription};work = nil}
    }
    private func bring(_ u:[URL]) {
        work = "Wczytuję";Awake.keep("utwory",true)
        Task {
            do {
                let r = try await Tunes.bring(u) {n,all in Task {@MainActor in if work != nil {work = "Wczytuję \(n) z \(all)"}}}
                tunes = await Tunes.all()
                let parts = [r.new>0 ? "dodane \(r.new)":nil,r.known>0 ? "już były \(r.known)":nil,r.bad>0 ? "nieudane \(r.bad)":nil].compactMap{$0}
                say(parts.isEmpty ? "Nie ma tu utworów":parts.joined(separator:", ").prefix(1).uppercased()+parts.joined(separator:", ").dropFirst())
            } catch {problem = error.localizedDescription}
            work = nil;Awake.keep("utwory",false)
        }
    }
    // Any song of the project, also the sound of a film.
    private func keep(_ s:Song) {
        guard !saving.contains(s.path) else {return}
        saving.insert(s.path)
        Task {
            do {try await Tunes.keep(URL(fileURLWithPath:s.path),s.added,name:Picked.recorded(s.path) ? nil:s.title);tunes = await Tunes.all();quiet();mine = true} catch {problem = error.localizedDescription}
            saving.remove(s.path)
        }
    }
    private var shelf:some View {
        VStack(spacing:0) {
            HStack(spacing:0) {Sign("chevron.left","Wróć") {quiet();open = false};Text("Dźwięki").font(.headline);Spacer();Sign("xmark","Zamknij") {dismiss()}}.padding(.horizontal,6).padding(.top,6)
            Choice(all:Bank.Group.allCases.map{($0,$0.title)},now:group) {quiet();group = $0}.padding(.horizontal,16).padding(.vertical,8)
            ScrollView {
                LazyVStack(spacing:8) {
                    ForEach(Bank.all.filter{$0.group==group}) {s in
                        let path = Bank.source(s.word)?.path ?? ""
                        HStack(spacing:0) {
                            Button {listen(path)} label:{Image(systemName:heard==path ? "pause.fill":"play.fill").font(.system(size:16)).foregroundStyle(Shade.sound).frame(width:52,height:52).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(heard==path ? "Zatrzymaj":"Posłuchaj: \(s.name)")
                            Button {quiet();bank?(s)} label:{
                                HStack {Text(s.name).font(.body.weight(.semibold)).lineLimit(1);Spacer();Text(Say.exact(s.length)).font(.footnote.monospacedDigit()).foregroundStyle(Shade.faint);Image(systemName:"plus").foregroundStyle(Shade.copper).frame(width:44)}
                                    .frame(maxWidth:.infinity,minHeight:52).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityLabel("Dodaj: \(s.name)")
                        }.background(Shade.card,in:RoundedRectangle(cornerRadius:12))
                    }
                }.padding(.horizontal,16).padding(.bottom,16)
            }
        }
    }
    private func tile(_ name:String,_ icon:String,_ act:@escaping ()->Void)->some View {
        Button(action:act) {
            VStack(spacing:8) {Image(systemName:icon).font(.system(size:22)).foregroundStyle(Shade.copper).frame(height:26);Text(name).font(.subheadline.weight(.semibold))}
                .frame(maxWidth:.infinity,minHeight:84).background(Shade.key,in:RoundedRectangle(cornerRadius:12)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func row(_ s:Song)->some View {
        HStack(spacing:0) {
            Button {listen(s.path)} label:{Image(systemName:heard==s.path ? "pause.fill":"play.fill").font(.system(size:16)).foregroundStyle(Shade.sound).frame(width:52,height:58).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(heard==s.path ? "Zatrzymaj":"Posłuchaj")
            Button {take(s.path)} label:{
                VStack(alignment:.leading,spacing:2) {Text(s.title).font(.body.weight(.semibold)).lineLimit(1);Text(s.facts).font(.footnote.monospacedDigit()).foregroundStyle(Shade.faint).lineLimit(1)}
                    .frame(maxWidth:.infinity,minHeight:58,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("Dodaj na oś")
            Button {keep(s)} label:{Group {if saving.contains(s.path) {ProgressView().controlSize(.small)} else {Image(systemName:"star").font(.system(size:17)).foregroundStyle(Shade.copper)}}.frame(width:44,height:58).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel("Zapisz w moich utworach")
            Menu {
                ShareLink(item:URL(fileURLWithPath:s.path)) {Label("Udostępnij",systemImage:"square.and.arrow.up")}
                Button {keep(s)} label:{Label("Zapisz w moich utworach",systemImage:"star")}
                if !s.used {Button(role:.destructive) {quiet();leaving = s} label:{Label("Usuń z projektu",systemImage:"trash")}}
            } label:{dots}.accessibilityLabel("Opcje utworu \(s.title)")
        }.background(Shade.card,in:RoundedRectangle(cornerRadius:12))
    }
    private func row(_ t:Tunes.Tune)->some View {
        HStack(spacing:0) {
            Button {listen(t.url.path)} label:{Image(systemName:heard==t.url.path ? "pause.fill":"play.fill").font(.system(size:16)).foregroundStyle(Shade.sound).frame(width:52,height:58).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(heard==t.url.path ? "Zatrzymaj":"Posłuchaj")
            Button {quiet();Task {do {take(try await Tunes.lend(t).path)} catch {problem = error.localizedDescription}}} label:{
                VStack(alignment:.leading,spacing:2) {Text(t.name).font(.body.weight(.semibold)).lineLimit(1);Text(Say.short(t.length)).font(.footnote.monospacedDigit()).foregroundStyle(Shade.faint)}
                    .frame(maxWidth:.infinity,minHeight:58,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("Dodaj na oś")
            Menu {
                Button {name = t.name;naming = t} label:{Label("Zmień nazwę",systemImage:"pencil")}
                ShareLink(item:t.url) {Label("Udostępnij",systemImage:"square.and.arrow.up")}
                Button(role:.destructive) {quiet();losing = t} label:{Label("Usuń",systemImage:"trash")}
            } label:{dots}.accessibilityLabel("Opcje utworu \(t.name)")
        }.background(Shade.card,in:RoundedRectangle(cornerRadius:12))
    }
    private var dots:some View {Image(systemName:"ellipsis").font(.system(size:18,weight:.medium)).foregroundStyle(Shade.ink).frame(width:48,height:58).contentShape(Rectangle())}
    private func run(_ f:() throws->Void) {do {try f()} catch {problem = error.localizedDescription};Task {tunes = await Tunes.all()}}
    private func listen(_ p:String) {
        if heard==p {quiet();return}
        quiet();let x = AVPlayer(url:URL(fileURLWithPath:p));player = x;heard = p;x.play()
    }
    private func quiet() {player?.pause();player = nil;heard = nil}
}

// A question on our dark ground. The glass of the system one cannot be read over a bright film.
struct Answer {let name:String;var main = true;let act:()->Void}
private struct AskSheet:ViewModifier {
    let title:String,note:String?;@Binding var on:Bool;let answers:()->[Answer]
    @State private var tall = 220.0
    @State private var next:(()->Void)?
    func body(content:Self.Content)->some View {
        content.sheet(isPresented:$on,onDismiss:{let f = next;next = nil;f?()}) {
            VStack(spacing:10) {
                Text(title).font(.headline).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                if let note {Text(note).font(.subheadline).foregroundStyle(Shade.faint).multilineTextAlignment(.center)}
                Spacer(minLength:0).frame(height:4)
                ForEach(Array(answers().enumerated()),id:\.offset) {_,a in Button(a.name) {next = a.act;on = false}.buttonStyle(Key(main:a.main))}
                Button("Anuluj") {on = false}.font(.body.weight(.semibold)).foregroundStyle(Shade.copper).frame(maxWidth:.infinity,minHeight:44)
            }.padding(.horizontal,16).padding(.top,24).padding(.bottom,4).foregroundStyle(Shade.ink)
            .onGeometryChange(for:Double.self) {$0.size.height} action:{tall = $0}
            .presentationDetents([.height(tall)]).presentationBackground(Shade.ground)
        }
    }
}
extension View {
    func ask(_ title:String,note:String? = nil,on:Binding<Bool>,_ answers:@escaping ()->[Answer])->some View {modifier(AskSheet(title:title,note:note,on:on,answers:answers))}
}
