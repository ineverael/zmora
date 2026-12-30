import Foundation
import SwiftUI

// All projects of the phone. Every one is a separate .lumora file, the same as on the Mac.
@MainActor final class Shelf:ObservableObject {
    struct Entry:Identifiable {
        let url:URL,project:Project?,date:Date
        var id:URL {url}
        var name:String {project?.name ?? tr("Projekt bez nazwy")}
    }
    @Published private(set) var all:[Entry] = []
    @Published private(set) var gone:Entry?
    @Published var problem:String?
    private var hiding:Task<Void,Never>?
    nonisolated static let projects = URL.documentsDirectory.appendingPathComponent("Projekty")
    nonisolated static let films = URL.documentsDirectory.appendingPathComponent("Filmy")
    nonisolated static let bin = URL.temporaryDirectory.appendingPathComponent("Kosz")

    init() {
        let f = FileManager.default
        Bank.folder = Shelf.films
        for u in [Shelf.projects,Shelf.films] {try? f.createDirectory(at:u,withIntermediateDirectories:true)}
        // What was deleted last time can no longer be brought back.
        try? f.removeItem(at:Shelf.bin);try? f.createDirectory(at:Shelf.bin,withIntermediateDirectories:true)
        let lost = Shelf.lost(),start = Date()
        Task.detached(priority:.background) {
            for u in lost {try? FileManager.default.removeItem(at:u)}
            if let films = Shelf.files(Shelf.films) {
                Lite.sweep(films,since:start)
                // The same for prepared pieces whose film is gone.
                let keep = Set(Shelf.made(films).map{$0.lastPathComponent})
                for u in Shelf.files(Montage.workshop.folder) ?? [] where !keep.contains(u.lastPathComponent) && ((try? u.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .now)<start {try? FileManager.default.removeItem(at:u)}
            }
            // Smooth slow motion that nobody needed for a month, and pieces left after a break.
            for u in Shelf.files(Montage.workshop.folder) ?? [] where u.lastPathComponent.hasPrefix("niepelne-") || ((try? u.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .now)<Date.now.addingTimeInterval(-30*86400) {try? FileManager.default.removeItem(at:u)}
        }
        read()
    }
    private nonisolated static func files(_ u:URL)->[URL]? {try? FileManager.default.contentsOfDirectory(at:u,includingPropertiesForKeys:[.contentModificationDateKey],options:.skipsHiddenFiles)}
    // Copies of films that no project mentions. The names are looked for in the bare text, so a project that cannot be opened keeps its films too.
    nonisolated static func lost()->[URL] {
        guard let films = files(films),!films.isEmpty,let list = files(projects) else {return []}
        var text = Data()
        for u in list {guard let d = try? Data(contentsOf:u) else {return []};text.append(d)}
        // The words already looked for on the internet stay, because the daily limit is small.
        return films.filter{$0.lastPathComponent != "Hasla" && text.range(of:Data($0.lastPathComponent.utf8))==nil}
    }
    func read() {
        all = (Shelf.files(Shelf.projects) ?? []).filter{$0.pathExtension=="lumora"}.map {u in
            Entry(url:u,project:try? Shelf.load(u),date:(try? u.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        }.sorted{$0.date>$1.date}
    }
    // The address of the app's folder changes with every installation, and a project keeps full paths.
    nonisolated static func load(_ u:URL) throws->Project {
        var p = try Project.open(u)
        p.repath {old in old.range(of:"/Documents/Filmy/",options:.backwards).map{films.appendingPathComponent(String(old[$0.upperBound...])).path} ?? old}
        return p
    }
    func open(_ e:Entry) throws->Project {try Shelf.load(e.url)}
    func make(_ name:String,_ format:Format,_ fps:Int) throws->Entry {
        var p = Project();p.name = tidy(name) ?? free(tr("Nowy film"));p.format = format;p.fps = fps;p.sources = [];p.version = 2
        return try add(p)
    }
    private func add(_ p:Project) throws->Entry {
        let u = Shelf.projects.appendingPathComponent(UUID().uuidString+".lumora")
        try p.save(u);read()
        return Entry(url:u,project:p,date:Date())
    }
    func rename(_ e:Entry,_ name:String) {
        guard let n = tidy(name) else {return}
        run {var p = try open(e);p.name = n;try p.save(e.url)}
    }
    func copy(_ e:Entry) {run {var p = try open(e);p.name = free(e.name+tr(" – kopia"));_ = try add(p)}}
    func remove(_ e:Entry) {
        run {
            try FileManager.default.moveItem(at:e.url,to:Shelf.bin.appendingPathComponent(e.url.lastPathComponent))
            gone = e;hiding?.cancel()
            hiding = Task {try? await Task.sleep(for:.seconds(7));if !Task.isCancelled {gone = nil;bury()}}
        }
    }
    var editing = false {didSet {if !editing {bury()}}}
    // Projects that can no longer be brought back take their films, light copies and prepared pieces with them, unless another project has them.
    // Never while a project is open: what it is just adding may not be saved yet.
    private func bury() {
        let dead = (Shelf.files(Shelf.bin) ?? []).filter{$0.lastPathComponent != gone?.url.lastPathComponent}
        guard !editing,!dead.isEmpty else {return}
        Task.detached(priority:.utility) {
            var text = Data();for u in dead {if let d = try? Data(contentsOf:u) {text.append(d)}}
            let films = Shelf.lost().filter{text.range(of:Data($0.lastPathComponent.utf8)) != nil},pieces = Shelf.made(films)
            Lite.drop(films)
            for u in pieces+films+dead {try? FileManager.default.removeItem(at:u)}
        }
    }
    // Slow motion, steadied movement, cleaned sound and pictures without objects, made from these films. Found by the beginnings of their names.
    nonisolated private static func made(_ films:[URL])->[URL] {
        let s = Montage.workshop,a = PrepStore(folder:s.folder),b = EraseStore(folder:s.folder),all = files(s.folder) ?? []
        // The names were made from paths written the way projects write them.
        let paths = films.map{Shelf.films.appendingPathComponent($0.lastPathComponent).path}
        func begin(_ m:Set<String>)->[URL] {all.filter{m.contains(PrepStore.mark($0.lastPathComponent))}}
        let first = begin(Set(paths.flatMap{s.marks($0)+a.marks($0)+(b.mark($0).map{[$0]} ?? [])}))
        // A film without its objects may have been slowed down further.
        return first+begin(Set(first.filter{$0.lastPathComponent.hasPrefix("usuniete-")}.flatMap{s.marks(s.folder.appendingPathComponent($0.lastPathComponent).path)}))
    }
    func bringBack() {
        guard let e = gone else {return}
        hiding?.cancel();gone = nil
        run {try FileManager.default.moveItem(at:Shelf.bin.appendingPathComponent(e.url.lastPathComponent),to:e.url)}
    }
    func problemed(_ e:Error) {problem = e.localizedDescription}
    func free(name s:String)->String {free(s)}
    private func run(_ f:() throws->Void) {do {try f()} catch {problem = error.localizedDescription};read()}
    private func tidy(_ s:String)->String? {let t = String(s.trimmingCharacters(in:.whitespacesAndNewlines).prefix(40));return t.isEmpty ? nil:t}
    private func free(_ s:String)->String {
        let used = Set(all.map{$0.name});guard used.contains(s) else {return s}
        return (2...).lazy.map{"\(s) \($0)"}.first{!used.contains($0)}!
    }
}
struct ShelfView:View {
    @ObservedObject var shelf:Shelf
    @Binding var language:Language
    let open:(Shelf.Entry,Bool)->Void
    @State private var making = false
    @State private var naming:Shelf.Entry?
    @State private var name = ""
    @State private var sending:Shelf.Entry?
    @State private var finding = false
    @State private var telling = false
    @State private var helping = false
    @StateObject private var got = Unpacker()
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                Image("Znak").resizable().frame(width:32,height:32).clipShape(RoundedRectangle(cornerRadius:7)).accessibilityHidden(true)
                Text(tr("ZMORA")).font(.subheadline.weight(.semibold)).tracking(3)
                Spacer()
                LanguageButton(now:$language)
                Sign("questionmark.circle","Instrukcja obsługi") {helping = true}.foregroundStyle(Shade.copper)
                Button {telling = true} label:{Label(tr("Z Maca"),systemImage:"square.and.arrow.down").font(.subheadline.weight(.semibold)).frame(minHeight:44)}.foregroundStyle(Shade.copper).accessibilityLabel(tr("Wczytaj projekt z Maca"))
            }.padding(.horizontal,18).frame(height:52)
            ScrollView {
                VStack(alignment:.leading,spacing:8) {
                    Text(tr("Projekty")).font(.title.bold()).padding(.leading,4).accessibilityAddTraits(.isHeader)
                    if shelf.all.isEmpty {
                        VStack(spacing:10) {
                            Image(systemName:"film.stack").font(.system(size:38)).foregroundStyle(Shade.copper)
                            Text(tr("Nie masz jeszcze projektów")).font(.headline)
                            Text(tr("Dotknij „Nowy projekt” i wybierz filmy ze Zdjęć. Projekt z komputera wczytasz przyciskiem „Z Maca”.")).font(.subheadline).foregroundStyle(Shade.faint).multilineTextAlignment(.center)
                        }.frame(maxWidth:.infinity).padding(.vertical,90)
                    }
                    ForEach(shelf.all) {row($0)}
                }.padding(.horizontal,16).padding(.bottom,20)
            }
            Divider().overlay(Shade.line)
            Button {making = true} label:{Label(tr("Nowy projekt"),systemImage:"plus")}.buttonStyle(Key(main:true)).padding(.horizontal,16).padding(.vertical,12)
        }
        .overlay(alignment:.bottom) {
            if shelf.gone != nil {
                HStack {Text(tr("Projekt usunięty"));Spacer();Button(tr("Cofnij")) {shelf.bringBack()}.fontWeight(.semibold).foregroundStyle(Shade.copper).frame(minHeight:44)}
                    .padding(.horizontal,16).padding(.vertical,4).background(Shade.key,in:RoundedRectangle(cornerRadius:12)).padding(.horizontal,16).padding(.bottom,88).transition(.move(edge:.bottom).combined(with:.opacity))
            }
        }.animation(.easeOut(duration:0.2),value:shelf.gone?.url)
        .overlay {if let x = got.part {
            VStack(spacing:12) {
                Text(tr("Wczytuję projekt")).font(.headline)
                ProgressView(value:x).frame(width:200)
                Text(tr("Pliki z iCloud najpierw się pobierają.")).font(.footnote).foregroundStyle(Shade.faint)
                Button(tr("Przerwij")) {got.stop()}.foregroundStyle(Shade.copper).frame(minWidth:88,minHeight:44)
            }.padding(20).background(Shade.card,in:RoundedRectangle(cornerRadius:14)).frame(maxWidth:.infinity,maxHeight:.infinity).background(.black.opacity(0.35))
        }}
        .fileImporter(isPresented:$finding,allowedContentTypes:[.folder]) {r in
            switch r {case .success(let u):got.open(u,shelf);case .failure(let e):shelf.problemed(e)}
        }
        .alert(tr("Projekt z Maca"),isPresented:$telling) {
            Button(tr("Anuluj"),role:.cancel) {}
            Button(tr("Wybierz folder")) {finding = true}
        } message:{Text(tr("Na Macu wybierz „Spakuj z filmami…” i prześlij folder przez AirDrop albo iCloud. Tutaj wejdź do tego folderu i dotknij „Otwórz”."))}
        .fullScreenCover(isPresented:$helping) {HelpView()}
        .fullScreenCover(item:$sending) {PackView(project:$0)}
        .fullScreenCover(isPresented:$making) {NewView {n,f,k in
            do {let e = try shelf.make(n,f,k);making = false;open(e,true)} catch {making = false;shelf.problem = error.localizedDescription}
        }}
        .alert(tr("Nazwa projektu"),isPresented:Binding(get:{naming != nil},set:{if !$0 {naming = nil}})) {
            TextField(tr("Nazwa"),text:$name)
            Button(tr("Anuluj"),role:.cancel) {}
            Button(tr("Zapisz")) {if let e = naming {shelf.rename(e,name)}}
        }
        .problem($shelf.problem)
    }
    private func row(_ e:Shelf.Entry)->some View {
        HStack(spacing:0) {
            Button {open(e,false)} label:{
                HStack(spacing:14) {
                    Cover(project:e.project)
                    VStack(alignment:.leading,spacing:3) {
                        Text(e.name).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                        Text(e.project.map{"\($0.format.rawValue), \(Say.short($0.length))"} ?? tr("Nie można odczytać")).font(.subheadline).foregroundStyle(Shade.faint)
                        Text(day(e.date)).font(.subheadline).foregroundStyle(Shade.faint)
                    }
                    Spacer(minLength:0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(e.project==nil)
            Menu {
                Button {name = e.name;naming = e} label:{Label(tr("Zmień nazwę"),systemImage:"pencil")}.disabled(e.project==nil)
                Button {shelf.copy(e)} label:{Label(tr("Powiel"),systemImage:"plus.square.on.square")}.disabled(e.project==nil)
                Button {sending = e} label:{Label(tr("Przenieś na Maca"),systemImage:"laptopcomputer.and.arrow.down")}.disabled(e.project==nil)
                Button(role:.destructive) {shelf.remove(e)} label:{Label(tr("Usuń projekt"),systemImage:"trash")}
            } label:{Image(systemName:"ellipsis").font(.system(size:19,weight:.medium)).frame(width:44,height:60).contentShape(Rectangle())}.foregroundStyle(Shade.ink).accessibilityLabel(tr("Opcje projektu \(e.name)"))
        }.padding(8).background(Shade.card,in:RoundedRectangle(cornerRadius:14)).shadow(color:.black.opacity(0.05),radius:5,y:2)
    }
    private func day(_ d:Date)->String {
        let c = Calendar.current
        if c.isDateInToday(d) {return tr("dzisiaj")};if c.isDateInYesterday(d) {return tr("wczoraj")}
        let same = c.isDate(d,equalTo:Date(),toGranularity:.year),s = Date.FormatStyle(locale:Language.now.dates).day().month(.wide)
        return d.formatted(same ? s:s.year())
    }
}
// The first picture of a montage in its own format.
struct Cover:View {
    let project:Project?
    @State private var image:UIImage?
    var body:some View {
        let s = project?.format.size ?? CGSize(width:1,height:1),k = 62/max(s.width,s.height)
        ZStack {
            Shade.key
            if let image {Image(uiImage:image).resizable().scaledToFill().frame(width:s.width*k,height:s.height*k).clipped()}
            else {Image(systemName:"film").foregroundStyle(Shade.faint)}
        }.frame(width:62,height:62).clipShape(RoundedRectangle(cornerRadius:10)).accessibilityHidden(true)
        .task(id:project?.clips.first) {
            guard let c = project?.clips.first else {image = nil;return}
            image = await Thumbs.shared.still(c.path,c.start+min(0.5,c.span/2))
        }
    }
}
struct NewView:View {
    let make:(String,Format,Int)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var format = Format.tall
    @State private var fps = 30
    var body:some View {
        VStack(spacing:0) {
            ZStack {
                Text(tr("Nowy projekt")).font(.headline)
                HStack {Sign("xmark","Zamknij") {dismiss()};Spacer()}
            }.padding(.horizontal,8).frame(height:52)
            ScrollView {
                VStack(alignment:.leading,spacing:8) {
                    Text(tr("Nazwa")).font(.subheadline).foregroundStyle(Shade.faint)
                    TextField(tr("Nowy film"),text:$name).submitLabel(.done).padding(.horizontal,14).frame(height:50).background(Shade.card,in:RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(Shade.line))
                    ShapePicker(format:$format,fps:$fps).padding(.top,10)
                    Text(tr("Format i klatki możesz potem zmienić.")).font(.footnote).foregroundStyle(Shade.faint).padding(.top,6)
                }.padding(16)
            }.scrollDismissesKeyboard(.interactively)
            Divider().overlay(Shade.line)
            Button(tr("Utwórz i wybierz filmy")) {make(name,format,fps)}.buttonStyle(Key(main:true)).padding(.horizontal,16).padding(.vertical,12)
        }.foregroundStyle(Shade.ink).background(Shade.ground.ignoresSafeArea())
    }
}
struct ShapePicker:View {
    @Binding var format:Format
    @Binding var fps:Int
    private let kinds:[(Format,String)] = [(.tall,"Rolka 9:16"),(.square,"Kwadrat 1:1"),(.wide,"Poziomo 16:9")]
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Text(tr("Format")).font(.subheadline).foregroundStyle(Shade.faint)
            HStack(spacing:8) {
                ForEach(kinds,id:\.1) {f,n in
                    let on = f==format,k = 44/max(f.size.width,f.size.height)*(f == .wide ? 1.3:1)
                    Button {format = f} label:{
                        VStack(spacing:8) {
                            RoundedRectangle(cornerRadius:3).stroke(lineWidth:2).frame(width:f.size.width*k,height:f.size.height*k).frame(height:46)
                            Text(trName(n)).font(.footnote).lineLimit(1).minimumScaleFactor(0.8)
                        }.frame(maxWidth:.infinity).padding(.vertical,12).background(on ? Shade.glow:Shade.card,in:RoundedRectangle(cornerRadius:12))
                        .overlay(RoundedRectangle(cornerRadius:12).stroke(on ? Shade.copper:.clear,lineWidth:2)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
                }
            }
            Text(tr("Klatki na sekundę")).font(.subheadline).foregroundStyle(Shade.faint).padding(.top,8)
            HStack(spacing:8) {
                ForEach(Project.rates,id:\.self) {r in
                    let on = r==fps
                    Button {fps = r} label:{Text("\(r)").fontWeight(.semibold).frame(maxWidth:.infinity,minHeight:46).background(on ? Shade.glow:Shade.card,in:RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(on ? Shade.copper:.clear,lineWidth:2)).contentShape(Rectangle())}
                        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
                }
            }
        }
    }
}
