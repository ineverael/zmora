import SwiftUI

// A project with all its films as one file, for the Mac. Inside is the same folder that the Mac makes with „Spakuj z filmami”.
@MainActor final class Packer:ObservableObject {
    enum State {case choice,running(String,Double),done(URL,Int64)}
    @Published private(set) var state = State.choice
    @Published var problem:String?
    private var job:Task<Void,Never>?
    nonisolated static let folder = URL.temporaryDirectory.appendingPathComponent("Paczka")
    func start(_ p:Project,_ name:String) {
        guard case .choice = state else {return}
        state = .running("Zbieram filmy",0)
        job = Task {
            Awake.keep("paczka",true);defer {Awake.keep("paczka",false)}
            do {
                let work = Task.detached(priority:.userInitiated) {[weak self] ()->(URL,Int64) in
                    let files = FileManager.default,plain = name.components(separatedBy:CharacterSet(charactersIn:"/\\:?%*|\"<>\n")).joined(separator:" ").trimmingCharacters(in:CharacterSet(charactersIn:" ."))
                    try? files.removeItem(at:Packer.folder);try files.createDirectory(at:Packer.folder,withIntermediateDirectories:true)
                    let to = Packer.folder.appendingPathComponent(plain.isEmpty ? "Zmora":plain)
                    try await p.pack(to) {n,all in Task {@MainActor [weak self] in self?.told(tr("Zbieram filmy"),all>0 ? Double(n)/Double(all)*0.3:0)}}
                    try Task.checkCancellation()
                    await self?.told(tr("Pakuję"),0.3)
                    let out = Packer.folder.appendingPathComponent(to.lastPathComponent+".zip");var bad:NSError?,worse:Error?
                    // The system makes a zip of a folder when it is read for sending.
                    NSFileCoordinator().coordinate(readingItemAt:to,options:.forUploading,error:&bad) {u in do {try files.moveItem(at:u,to:out)} catch {worse = error}}
                    if let e = bad ?? worse {throw e}
                    try? files.removeItem(at:to);try Task.checkCancellation()
                    return (out,Int64((try? out.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0))
                }
                let r = try await withTaskCancellationHandler {try await work.value} onCancel:{work.cancel()}
                state = .done(r.0,r.1)
            } catch {clean();state = .choice;if !Task.isCancelled,!(error is CancellationError) {problem = error.localizedDescription}}
        }
    }
    private func told(_ t:String,_ v:Double) {if case .running(_,let was) = state {state = .running(t,max(was,v))}}
    func stop() {job?.cancel()}
    func clean() {try? FileManager.default.removeItem(at:Packer.folder)}
}
struct PackView:View {
    let project:Shelf.Entry
    @StateObject private var s = Packer()
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(spacing:0) {
            ZStack {
                Text(tr("Na Maca")).font(.headline)
                if case .running = s.state {} else {HStack {Sign("xmark","Zamknij") {dismiss()};Spacer()}}
            }.padding(.horizontal,8).frame(height:52)
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    Text(project.name).font(.title2.bold())
                    step(1,"Zmora zbierze projekt i jego filmy w jeden plik.")
                    step(2,"Wyślij go na Maca przez AirDrop albo zapisz w iCloud.")
                    step(3,"Na Macu kliknij plik dwa razy. Powstanie folder. Otwórz w Zmorze plik .lumora z tego folderu.")
                    Text(tr("Folder zostaw w całości, bo są w nim filmy.")).font(.footnote).foregroundStyle(Shade.faint)
                }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
            }
            Divider().overlay(Shade.line)
            VStack(spacing:10) {
                switch s.state {
                case .choice:
                    Button(tr("Przygotuj plik, ok. ")+Say.size(project.project?.packSize() ?? 0)) {if let p = project.project {s.start(p,project.name)}}.buttonStyle(Key(main:true))
                case .running(let t,let v):
                    Text(trName(t)).font(.subheadline)
                    if t=="Pakuję" {ProgressView()} else {ProgressView(value:v)}
                    Text(tr("Zostaw Zmorę na ekranie do końca.")).font(.footnote).foregroundStyle(Shade.faint)
                    Button(tr("Przerwij")) {s.stop()}.buttonStyle(Key())
                case .done(let u,let size):
                    Text(tr("Plik gotowy, ")+Say.size(size)).font(.subheadline)
                    ShareLink(item:u) {Label(tr("Wyślij"),systemImage:"square.and.arrow.up")}.buttonStyle(Key(main:true))
                }
            }.padding(.horizontal,16).padding(.vertical,12)
        }
        .foregroundStyle(Shade.ink).background(Shade.ground.ignoresSafeArea()).problem($s.problem).onDisappear {s.stop();s.clean()}
    }
    private func step(_ n:Int,_ t:String)->some View {
        HStack(alignment:.top,spacing:12) {
            Text("\(n)").font(.subheadline.bold()).frame(width:28,height:28).background(Shade.glow,in:Circle()).overlay(Circle().stroke(Shade.copper))
            Text(trName(t)).font(.body).fixedSize(horizontal:false,vertical:true).padding(.top,3)
        }
    }
}
// A folder made on the Mac, or by another phone, becomes a project here. Its films are copied.
@MainActor final class Unpacker:ObservableObject {
    @Published private(set) var part:Double?
    private var job:Task<Void,Never>?
    func stop() {job?.cancel()}
    func open(_ u:URL,_ shelf:Shelf) {
        guard part==nil else {return}
        part = 0
        job = Task {
            do {
                let work = Task.detached(priority:.userInitiated) {[weak self] in try Unpacker.bring(u) {v in Task {@MainActor [weak self] in if let self,self.part != nil {self.part = max(self.part!,v)}}}}
                var p = try await withTaskCancellationHandler {try await work.value} onCancel:{work.cancel()}
                p.name = shelf.free(name:String((p.name ?? tr("Projekt z Maca")).prefix(40)))
                try p.save(Shelf.projects.appendingPathComponent(UUID().uuidString+".lumora"));shelf.read()
            } catch {if !(error is CancellationError) {shelf.problemed(error)}}
            part = nil
        }
    }
    nonisolated static func bring(_ u:URL,_ tell:@escaping @Sendable (Double)->Void) throws->Project {
        let files = FileManager.default,open = u.startAccessingSecurityScopedResource();defer {if open {u.stopAccessingSecurityScopedResource()}}
        var out:Result<Project,Error> = .failure(CancellationError()),bad:NSError?
        // Waits until everything from iCloud is here.
        NSFileCoordinator().coordinate(readingItemAt:u,options:[],error:&bad) {u in
            out = Result {
                func projects(_ x:URL)->[URL] {((try? files.contentsOfDirectory(at:x,includingPropertiesForKeys:[.isDirectoryKey],options:.skipsHiddenFiles)) ?? [])}
                let here = projects(u),deeper = here.flatMap{$0.hasDirectoryPath ? projects($0):[]}
                let found = (here.contains{$0.pathExtension=="lumora"} ? here:deeper).filter{$0.pathExtension=="lumora"}
                guard let file = found.first else {throw Failure.message(tr("W tym folderze nie ma projektu Zmory. Na Macu wybierz „Spakuj z filmami…” i wskaż tutaj cały gotowy folder."))}
                guard found.count==1 else {throw Failure.message(tr("W tym folderze jest kilka projektów. Wskaż folder jednego z nich."))}
                var p = try Project.open(file);let media = file.deletingLastPathComponent().appendingPathComponent(Project.mediaFolder)
                let all = p.paths.union(p.luts).sorted();var names:[String:String] = [:],made:[URL] = []
                func at(_ s:String)->URL {media.appendingPathComponent(URL(fileURLWithPath:s).lastPathComponent)}
                if let lost = all.first(where:{!files.fileExists(atPath:at($0).path)}) {throw Failure.message(tr("W folderze brakuje pliku „")+URL(fileURLWithPath:lost).lastPathComponent+tr("”. Na Macu wybierz „Spakuj z filmami…” i przenieś cały folder."))}
                let need = all.reduce(Int64(0)){$0+Int64((try? at($1).resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0)}
                if let free = ProxyStore.free(Shelf.films),free<need+500_000_000 {throw Failure.message(tr("Za mało miejsca. Potrzeba około ")+Say.size(need+500_000_000)+".")}
                do {
                    try files.createDirectory(at:Shelf.films,withIntermediateDirectories:true)
                    for (n,s) in all.enumerated() {
                        try Task.checkCancellation();tell(Double(n)/Double(max(1,all.count)))
                        let to = Shelf.films.appendingPathComponent(Picked.name(at(s)));made.append(to);try files.copyItem(at:at(s),to:to);names[s] = to.path
                    }
                    try Task.checkCancellation()
                } catch {for x in made {try? files.removeItem(at:x)};throw error}
                p.repath {names[$0] ?? $0};p.home = nil;return p
            }
        }
        if let bad {throw bad}
        return try out.get()
    }
}
