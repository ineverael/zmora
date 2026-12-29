import SwiftUI

@MainActor final class StorageModel:ObservableObject {
    @Published var state:Storage.State?
    @Published var chosen=Set<String>()
    @Published var media=true
    @Published var loose=false
    @Published var result:String?
    private var found:[URL]=[]
    let store:Storage
    init(_ s:Storage) {store=s}
    // Project files anywhere on this Mac, as Spotlight knows them.
    static func search() async->[URL] {
        let q=NSMetadataQuery();q.predicate=NSPredicate(format:"%K LIKE[c] '*.lumora'",NSMetadataItemFSNameKey);q.searchScopes=[NSMetadataQueryLocalComputerScope]
        q.start();defer {q.stop()}
        for _ in 0..<60 where q.isGathering || !q.isStarted {try? await Task.sleep(nanoseconds:100_000_000)}
        q.disableUpdates()
        return (0..<q.resultCount).compactMap{(q.result(at:$0) as? NSMetadataItem)?.value(forAttribute:NSMetadataItemPathKey) as? String}.map{URL(fileURLWithPath:$0)}
    }
    func load(_ p:Project,_ given:[URL]?=nil) async {
        if let given {found=given} else {found=await StorageModel.search()}
        let store=store,found=found
        state=await Task.detached{store.read(current:p,found:found)}.value
        chosen.formIntersection(Set(state?.items.map{$0.id} ?? []))
    }
    var pieces:[Storage.Piece] {state?.pieces(chosen,media:media,loose:loose,size:store.size) ?? []}
    var spare:[Storage.Piece] {state?.pieces([],media:false,loose:true,size:store.size) ?? []}
    func remove(_ p:Project) async {
        let r=store.remove(pieces,chosen,media:media,loose:loose,current:p,found:found){try FileManager.default.trashItem(at:$0,resultingItemURL:nil)}
        result=tr("Przeniesiono do Kosza: \(r.done), ")+StorageSheet.size(r.bytes)+tr(". Miejsce wróci po opróżnieniu Kosza.")+(r.failed.isEmpty ? "":tr("\nPominięto: ")+r.failed.prefix(3).joined(separator:"; "))
        chosen=[];loose=false
        await load(p,found.filter{FileManager.default.fileExists(atPath:$0.path)})
    }
}
struct StorageSheet:View {
    @ObservedObject var s:Studio
    @ObservedObject var m:StorageModel
    @State private var asking=false
    static func size(_ n:Int64)->String {ByteCountFormatter.string(fromByteCount:n,countStyle:.file)}
    // Everything in a folder.
    static func weight(_ u:URL)->Int64 {
        let all=FileManager.default.enumerator(at:u,includingPropertiesForKeys:[.fileSizeKey])
        return (all?.compactMap{($0 as? URL).flatMap{try? $0.resourceValues(forKeys:[.fileSizeKey]).fileSize}} ?? []).reduce(0){$0+Int64($1)}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(tr("Projekty i miejsce na dysku")).font(.title2.bold())
            Text(tr("Zaznacz projekty do usunięcia. Oryginalnych filmów i biblioteki Zdjęć Zmora nie rusza. Wszystko trafia do Kosza.")).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
            if let t=m.state {
                ScrollView {
                    LazyVStack(spacing:4) {ForEach(t.items){row($0,t)}}
                }.frame(height:250).plate(6)
                if !t.unreadable.isEmpty {
                    Label(tr("Nie da się odczytać: ")+t.unreadable.prefix(3).joined(separator:", ")+tr(". Dopóki te pliki są na dysku, Zmora nie usuwa filmów, dźwięków ani proxy."),systemImage:"exclamationmark.triangle").font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)
                } else {
                    Toggle(tr("Usuń też filmy, dźwięki i proxy, których nie używa inny projekt"),isOn:$m.media)
                    let spare=m.spare
                    Toggle(tr("Usuń pliki, których nie używa żaden projekt  •  ")+StorageSheet.size(spare.reduce(0){$0+$1.bytes}),isOn:$m.loose).disabled(spare.isEmpty)
                }
                let all=m.pieces
                VStack(alignment:.leading,spacing:4) {
                    if all.isEmpty {Text(tr("Nic nie jest wybrane.")).foregroundColor(.faint)}
                    ForEach(Storage.Piece.Kind.allCases,id:\.self){k in
                        let part=all.filter{$0.kind==k}
                        if !part.isEmpty {
                            HStack {Text(trName(k.rawValue)+": \(part.count)");Spacer();Text(StorageSheet.size(part.reduce(0){$0+$1.bytes})).monospacedDigit()}
                                .help(part.prefix(25).map{$0.url.lastPathComponent}.joined(separator:"\n")+(part.count>25 ? "\n…":""))
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).plate()
                if s.eraser.ready || s.paintModel.ready {
                    HStack {Text(tr("Model AI do dorysowania: ")+StorageSheet.size(s.paintModel.size));Spacer();Button(tr("Przenieś model do Kosza")){s.dropModel();m.objectWillChange.send()}.controlSize(.small)}.plate()
                }
                if s.depths.ready || s.depthPackage.ready {
                    HStack {Text(tr("Model AI głębi: ")+StorageSheet.size(StorageSheet.weight(s.depthPackage.folder)));Spacer();Button(tr("Przenieś model do Kosza")){s.dropDepth();m.objectWillChange.send()}.controlSize(.small)}.plate()
                }
                if let r=m.result {Text(r).font(.small).foregroundColor(.copper).fixedSize(horizontal:false,vertical:true)}
                HStack {
                    Spacer()
                    Button(tr("Zamknij")){s.showingStorage=false}.keyboardShortcut(.cancelAction)
                    Button(tr("Przenieś do Kosza…")){asking=true}.buttonStyle(KeyStyle(tone:.copper)).disabled(all.isEmpty)
                }.confirmationDialog(tr("Przenieść do Kosza \(all.count) plików, razem ")+StorageSheet.size(all.reduce(0){$0+$1.bytes})+"?",isPresented:$asking) {
                    Button(tr("Przenieś do Kosza"),role:.destructive){Task {await m.remove(s.project)}}
                    Button(tr("Anuluj"),role:.cancel){}
                } message:{Text(tr("Pliki odzyskasz z Kosza, dopóki go nie opróżnisz."))}
            } else {
                HStack {ProgressView().controlSize(.small);Text(tr("Szukam projektów…"))}.frame(maxWidth:.infinity).frame(height:200)
                HStack {Spacer();Button(tr("Zamknij")){s.showingStorage=false}.keyboardShortcut(.cancelAction)}
            }
        }.padding(22).frame(width:640).background(Color.ground).studioLook()
        .task {if m.state==nil {await m.load(s.project)}}
    }
    private func row(_ i:Storage.Item,_ t:Storage.State)->some View {
        let fixed=i.kind == .open || i.kind == .away,on=m.chosen.contains(i.id)
        let media=t.media.filter{t.users[$0.url.path]?.contains(i.id)==true}.reduce(Int64(0)){$0+$1.bytes},own=i.own.reduce(Int64(0)){$0+m.store.size($1)}
        let about:String={
            switch i.kind {
            case .open:return tr("otwarty teraz")
            case .away:return tr("na odłączonym dysku")
            case .copies:return tr("kopie robocze: \(i.copies.count)")
            case .saved:return (i.file?.deletingLastPathComponent().lastPathComponent ?? "")+(i.copies.isEmpty ? "":tr("  •  kopie robocze: \(i.copies.count)"))
            }
        }()
        return Button{if on {m.chosen.remove(i.id)} else {m.chosen.insert(i.id)}} label:{
            HStack(spacing:10) {
                Image(systemName:fixed ? "lock":(on ? "checkmark.square.fill":"square")).foregroundColor(on ? .copper:.faint)
                VStack(alignment:.leading,spacing:2) {
                    Text(i.name.isEmpty ? Studio.unnamed:i.name).lineLimit(1).truncationMode(.middle)
                    Text(about+(i.date.map{"  •  "+$0.formatted(date:.abbreviated,time:.shortened)} ?? "")).font(.small).foregroundColor(.faint).lineLimit(1)
                }
                Spacer()
                VStack(alignment:.trailing,spacing:2) {
                    Text(StorageSheet.size(own+media)).monospacedDigit()
                    if media>0 {Text(tr("w tym filmy i dźwięki")).font(.small).foregroundColor(.faint)}
                }
            }.padding(8).contentShape(Rectangle()).background(RoundedRectangle(cornerRadius:5).fill(on ? Color.copper.opacity(0.16):Color.white.opacity(0.04)))
        }.buttonStyle(.plain).disabled(fixed).help(i.file?.path ?? "").accessibilityAddTraits(on ? .isSelected:[])
    }
}
extension Studio {
    func openStorage() {
        guard !busy else {return}
        pause();sourceViewer.dismiss()
        storageModel=StorageModel(storage);showingStorage=true
    }
    func pack() {
        guard !busy,!project.paths.isEmpty else {return}
        pause();sourceViewer.dismiss()
        let panel=NSSavePanel();panel.nameFieldStringValue=title;panel.prompt=tr("Spakuj");panel.nameFieldLabel=tr("Folder:")
        panel.message=tr("Powstanie folder z projektem i kopiami wszystkich filmów, muzyki i LUT, razem około ")+StorageSheet.size(project.packSize())+tr(". Cały folder przenieś na drugiego Maca.")
        panel.begin {status in
            guard status == .OK,let u=panel.url,!self.busy else {return}
            self.pack(to:u)
        }
    }
    func pack(to u:URL) {
        let p=project;busy=true
        Task {
            defer {busy=false}
            do {
                try await Task.detached{try await p.pack(u){n,all in Task {@MainActor in if self.busy {self.note=tr("Kopiuję plik \(min(n+1,all)) z \(all)")}}}}.value
                try? storage.remember(u.appendingPathComponent(u.lastPathComponent+".lumora"),try Project.open(u.appendingPathComponent(u.lastPathComponent+".lumora")))
                note=tr("Spakowano projekt do folderu ")+u.lastPathComponent
            } catch {alert=error.localizedDescription;note=tr("Nie spakowano projektu.")}
        }
    }
}
