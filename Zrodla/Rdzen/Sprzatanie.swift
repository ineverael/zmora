import Foundation

// What Zmora keeps on the disk and which montage needs it. Only files Zmora made itself are ever offered, and they go to the Trash.
struct Storage {
    var app:URL                 // recovery copies, sounds, the list of saved projects
    var proxies:URL
    var photos:URL
    var files = FileManager.default
    // A folder for films. The one made when the program was called Lumora is used further, so nothing is fetched or counted twice.
    static func home(_ name:String,in parent:URL)->URL {
        let old = parent.appendingPathComponent("Lumora "+name)
        return FileManager.default.fileExists(atPath:old.path) ? old:parent.appendingPathComponent("Zmora "+name)
    }
    struct Known:Codable,Equatable {var path:String;var name:String;var uses:[String]}
    struct Item:Identifiable,Equatable {
        enum Kind:Equatable {case saved,copies,open,away}
        let id:String
        let name:String
        let kind:Kind
        var file:URL?
        var copies:[URL] = []
        var date:Date?
        var uses = Set<String>()
        var own:[URL] {(file.map{[$0]} ?? [])+copies}
    }
    struct Piece:Identifiable,Equatable {
        enum Kind:String,CaseIterable {case project = "Projekty i kopie robocze",film = "Filmy i zdjęcia skopiowane ze Zdjęć",still = "Zdjęcia przygotowane na oś",sound = "Pobrane dźwięki",proxy = "Proxy",smooth = "Dorobione klatki zwolnień",calm = "Płynny podgląd stabilizacji",erased = "Filmy bez usuniętych obiektów",prepared = "Stabilizacja, wiatr i mowa",people = "Maski osób",found = "Maski obiektów, nieba i głębi",broken = "Niedokończone pliki"}
        let url:URL,kind:Kind,bytes:Int64
        var id:String {url.path}
    }
    struct State {
        var items:[Item] = []
        var media:[Piece] = []          // everything Zmora made apart from projects
        var users:[String:Set<String>] = [:]    // file -> items that need it
        // A project that cannot be read might need anything, so then no film, sound or proxy may go.
        var unreadable:[String] = []
        func pieces(_ chosen:Set<String>,media withMedia:Bool,loose:Bool,size:(URL)->Int64)->[Piece] {
            let going = items.filter{chosen.contains($0.id) && ($0.kind == .saved || $0.kind == .copies)},gone = Set(going.map{$0.id})
            let own = going.flatMap{$0.own}.map{Piece(url:$0,kind:.project,bytes:size($0))}
            guard unreadable.isEmpty else {return own}
            return own+media.filter{m in
                let u = users[m.url.path] ?? []
                return u.isEmpty ? loose:(withMedia && u.isSubset(of:gone))
            }
        }
    }
    private var list:URL {app.appendingPathComponent("Projekty.json")}
    static let stills = "Obrazy"
    static func real(_ p:String)->String {URL(fileURLWithPath:p).resolvingSymlinksInPath().path}
    func size(_ u:URL)->Int64 {((try? files.attributesOfItem(atPath:u.path))?[.size] as? NSNumber)?.int64Value ?? 0}
    // Every path a project names, read loosely, so projects from other versions count too.
    static func uses(_ u:URL)->(name:String?,paths:Set<String>)? {
        guard let d = try? Data(contentsOf:u),let j = try? JSONSerialization.jsonObject(with:d) as? [String:Any],j["clips"] != nil else {return nil}
        var out = Set<String>()
        func walk(_ x:Any) {
            if let d = x as? [String:Any] {for (k,v) in d {if k=="path" || k=="lut",let s = v as? String {out.insert(real(s))} else {walk(v)}}}
            else if let a = x as? [Any] {a.forEach(walk)}
        }
        walk(j);return (j["name"] as? String,out)
    }
    // Remembered on every save and opening, so a project on an unplugged disk still protects its files.
    func remember(_ u:URL,_ p:Project) throws {
        var all = known().filter{$0.path != u.path}
        all.append(Known(path:u.path,name:u.deletingPathExtension().lastPathComponent,uses:Array(p.paths).sorted()))
        try files.createDirectory(at:app,withIntermediateDirectories:true)
        try JSONEncoder().encode(all).write(to:list,options:.atomic)
    }
    func known()->[Known] {(try? JSONDecoder().decode([Known].self,from:Data(contentsOf:list))) ?? []}
    private func away(_ path:String)->Bool {
        let p = path.split(separator:"/");guard p.count>2,p[0]=="Volumes" else {return false}
        return !files.fileExists(atPath:"/Volumes/"+p[1])
    }
    private func content(_ u:URL)->[URL] {
        ((try? files.contentsOfDirectory(at:u,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey])) ?? []).filter{(try? $0.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])).map{$0.isRegularFile==true && $0.isSymbolicLink != true} ?? false}
    }
    private static func fits(_ s:String,_ pattern:String)->Bool {s.range(of:"^("+pattern+")$",options:.regularExpression) != nil}
    // `found` are project files the system knows about, `current` is the montage on screen.
    func read(current:Project,found:[URL],now:Date = Date())->State {
        var s = State()
        let last = app.appendingPathComponent("Ostatni.lumora")
        s.items.append(Item(id:"otwarty",name:current.name ?? "",kind:.open,uses:Set(current.paths.map(Storage.real)).union(Storage.uses(last)?.paths ?? [])))
        let copies = app.appendingPathComponent("Kopie"),kept = known()
        var paths = Set<String>(),saved:[Item] = []
        for u in found+kept.map({URL(fileURLWithPath:$0.path)}) {
            let path = Storage.real(u.path)
            guard u.pathExtension.lowercased()=="lumora",!path.hasPrefix(Storage.real(app.path)+"/"),!path.contains("/.Trash"),paths.insert(path).inserted else {continue}
            if files.fileExists(atPath:path) {
                guard let r = Storage.uses(u) else {s.unreadable.append(u.lastPathComponent);continue}
                saved.append(Item(id:path,name:u.deletingPathExtension().lastPathComponent,kind:.saved,file:URL(fileURLWithPath:path),date:(try? files.attributesOfItem(atPath:path))?[.modificationDate] as? Date,uses:r.paths))
            } else if away(u.path),let k = kept.first(where:{$0.path==u.path}) {
                saved.append(Item(id:path,name:k.name,kind:.away,uses:Set(k.uses.map(Storage.real))))
            }
        }
        // Recovery copies belong to the saved project of the same name, when there is exactly one.
        var loose:[String:Item] = [:]
        for c in Backups(folder:copies).list() {
            guard let r = Storage.uses(c.url) else {s.unreadable.append(tr("kopia ")+c.date.formatted(date:.abbreviated,time:.shortened));continue}
            let name = r.name ?? "",same = saved.indices.filter{saved[$0].name==name && saved[$0].kind == .saved}
            if !name.isEmpty,same.count==1 {saved[same[0]].copies.append(c.url);saved[same[0]].uses.formUnion(r.paths);continue}
            var i = loose[name] ?? Item(id:"kopie|"+name,name:name,kind:.copies,date:c.date)
            i.copies.append(c.url);i.uses.formUnion(r.paths);loose[name] = i
        }
        s.items += (saved+loose.values).sorted{($0.date ?? .distantPast)>($1.date ?? .distantPast)}
        func add(_ u:URL,_ k:Piece.Kind) {s.media.append(Piece(url:URL(fileURLWithPath:Storage.real(u.path)),kind:k,bytes:size(u)))}
        for u in content(photos) where Storage.fits(u.lastPathComponent,".+-[0-9a-f]{8}\\.[A-Za-z0-9]+") {add(u,.film)}
        let id = "[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}",sounds = content(app.appendingPathComponent("Dzwieki")),stills = content(app.appendingPathComponent(Storage.stills))
        for u in stills where Storage.fits(u.lastPathComponent,Still.pattern) {add(u,.still)}
        for u in sounds where Storage.fits(u.lastPathComponent,id+"\\.[a-z0-9]+") {add(u,.sound)}
        // So do copies of the user's own songs. The songs themselves are never touched.
        for u in content(app.appendingPathComponent("Muzyka")) where Storage.fits(u.lastPathComponent,Tunes.pattern) {add(u,.sound)}
        // A description goes together with its sound.
        for m in s.media where m.kind == .sound && m.url.pathExtension != "json" {
            let j = m.url.deletingPathExtension().appendingPathExtension("json").path
            for i in s.items where i.uses.contains(m.url.path) {s.users[j,default:[]].insert(i.id)}
        }
        // A proxy is known by its source. With a source out of reach nobody can tell whose it is.
        let store = ProxyStore(folder:proxies),all = s.items.reduce(into:Set<String>()){$0.formUnion($1.uses)}
        var owner:[String:Set<String>] = [:]
        for i in s.items {for p in i.uses {for k in ProxyKind.all {if let u = store.url(p,k) {owner[Storage.real(u.path),default:[]].insert(i.id)}}}}
        let whole = all.allSatisfy{files.fileExists(atPath:$0)}
        for u in content(proxies) where Storage.fits(u.lastPathComponent,"proxy-[0-9a-f]{24}\\.mov") {
            let o = owner[Storage.real(u.path)];if o != nil || whole {add(u,.proxy);s.users[Storage.real(u.path)] = o}
        }
        // Made frames are known by their source in the same way.
        let smooth = SmoothStore(folder:proxies);var made:[String:Set<String>] = [:]
        for i in s.items {for p in i.uses {for k in smooth.marks(p) {made[k,default:[]].insert(i.id)}}}
        // So are films without their objects, and frames made from those.
        let clean = EraseStore(folder:proxies);var bare:[String:Set<String>] = [:]
        for i in s.items {for p in i.uses {if let k = clean.mark(p) {bare[k,default:[]].insert(i.id)}}}
        for u in content(proxies) where Storage.fits(u.lastPathComponent,EraseStore.pattern) {
            let o = bare[String(u.lastPathComponent.prefix(25))];if o != nil || whole {add(u,.erased);s.users[Storage.real(u.path)] = o}
            if let o {for k in smooth.marks(proxies.appendingPathComponent(u.lastPathComponent).path) {made[k,default:[]].formUnion(o)}}
        }
        for u in content(proxies) where Storage.fits(u.lastPathComponent,"plynne-[0-9a-f]{24}-[0-9]+-[0-9]+\\.mov") {
            let o = made[String(u.lastPathComponent.prefix(31))];if o != nil || whole {add(u,.smooth);s.users[Storage.real(u.path)] = o}
        }
        // So are steadied clips drawn for the preview.
        let calm = CalmStore(folder:proxies);var still:[String:Set<String>] = [:]
        for i in s.items {for p in i.uses {if let k = calm.mark(p) {still[k,default:[]].insert(i.id)}}}
        for u in content(proxies) where Storage.fits(u.lastPathComponent,CalmStore.pattern) {
            let o = still[PrepStore.mark(u.lastPathComponent)];if o != nil || whole {add(u,.calm);s.users[Storage.real(u.path)] = o}
        }
        // So is what was measured or cleaned.
        let preps = PrepStore(folder:proxies);var worked:[String:Set<String>] = [:]
        for i in s.items {for p in i.uses {for k in preps.marks(p) {worked[k,default:[]].insert(i.id)}}}
        for u in content(proxies) where Storage.fits(u.lastPathComponent,PrepStore.pattern) {
            let o = worked[PrepStore.mark(u.lastPathComponent)];if o != nil || whole {add(u,u.pathExtension=="maski" ? .people:.prepared);s.users[Storage.real(u.path)] = o}
        }
        // So are masks of objects, sky and distance.
        var shapes:[String:Set<String>] = [:]
        for i in s.items {for p in i.uses {for k in FoundStore.marks(p) {shapes[k,default:[]].insert(i.id)}}}
        for u in content(proxies) where Storage.fits(u.lastPathComponent,FoundStore.pattern) {
            let o = shapes[PrepStore.mark(u.lastPathComponent)];if o != nil || whole {add(u,.found);s.users[Storage.real(u.path)] = o}
        }
        for u in content(proxies)+content(photos)+sounds+stills where Storage.fits(u.lastPathComponent,"niepelne-"+id+"(\\.[a-z0-9]+)?") {
            // A file still being written is young.
            if let d = (try? files.attributesOfItem(atPath:u.path))?[.modificationDate] as? Date,now.timeIntervalSince(d)>86400 {add(u,.broken)}
        }
        for i in s.items {for p in i.uses {s.users[p,default:[]].insert(i.id)}}
        return s
    }
    // Looks once more right before, because a montage may have changed since the list was drawn.
    func remove(_ wanted:[Piece],_ chosen:Set<String>,media:Bool,loose:Bool,current:Project,found:[URL],trash:(URL) throws->Void)->(done:Int,bytes:Int64,failed:[String]) {
        let fresh = Set(read(current:current,found:found).pieces(chosen,media:media,loose:loose,size:size).map{$0.url.path})
        var done = 0,bytes:Int64 = 0,failed:[String] = []
        // Asked before anything is removed: a path under /private is spelled differently once its file is gone.
        let asked = Set(wanted.map{$0.url.path}),leaving = Set(known().map{$0.path}.filter{asked.contains(Storage.real($0))})
        for p in wanted {
            guard fresh.contains(p.url.path) else {failed.append(p.url.lastPathComponent+tr(": używa go teraz inny projekt"));continue}
            do {try trash(p.url);done += 1;bytes += p.bytes} catch {failed.append(p.url.lastPathComponent+": "+error.localizedDescription)}
        }
        if done>0 {
            let left = known().filter{!leaving.contains($0.path) || files.fileExists(atPath:$0.path)}
            try? JSONEncoder().encode(left).write(to:list,options:.atomic)
        }
        return (done,bytes,failed)
    }
}
// A folder with the project and everything it needs, for another Mac.
extension Project {
    static let mediaFolder = "Media"
    mutating func repath(_ f:(String)->String) {
        func one(_ c:Clip)->Clip {var n = c;n.eachGrade{$0.inputLut = $0.inputLut.map(f);$0.lut = $0.lut.map(f)};n.path = f(c.path);if var s = c.show {for i in s.photos.indices {s.photos[i].path = f(s.photos[i].path)};n.show = s};if let p = c.sky?.path {n.sky?.path = f(p)};n.worn?.style.grade.lut = c.worn?.style.grade.lut.map(f)
            n.looks = c.looks.map{l in var x = l;x.from.inputLut = l.from.inputLut.map(f);x.to?.inputLut = l.to?.inputLut.map(f);x.from.lut = l.from.lut.map(f);x.to?.lut = l.to?.lut.map(f);x.mid = l.mid?.map{var s = $0;s.grade.inputLut = s.grade.inputLut.map(f);s.grade.lut = s.grade.lut.map(f);return s};x.worn?.style.grade.lut = l.worn?.style.grade.lut.map(f);return x};return n}
        clips = clips.map(one);sources = sources.map{$0.map(one)};music = music.map(one)
        for i in layers.indices {layers[i].clip = one(layers[i].clip)}
        for i in past.indices {past[i].was.repath(f)}
        for i in taps.indices {taps[i].path = taps[i].path.map(f)}
    }
    var luts:Set<String> {
        let all = clips+library+layers.map{$0.clip}
        return Set(all.flatMap{([$0.grade.lut,$0.grade.inputLut,$0.gradeEnd?.lut,$0.worn?.style.grade.lut]+$0.looks.flatMap{[$0.from.lut,$0.from.inputLut,$0.to?.lut,$0.worn?.style.grade.lut]}).compactMap{$0}})
    }
    // Lost files are looked for beside the project, where packing puts them.
    func near(_ u:URL)->Project {
        let folder = u.deletingLastPathComponent().appendingPathComponent(Project.mediaFolder),files = FileManager.default
        var p = self
        p.repath{old in
            guard !files.fileExists(atPath:old) else {return old}
            let new = folder.appendingPathComponent(URL(fileURLWithPath:old).lastPathComponent).path
            return files.fileExists(atPath:new) ? new:old
        }
        return p
    }
    func packSize()->Int64 {paths.union(luts).reduce(0){$0+(((try? FileManager.default.attributesOfItem(atPath:Storage.real($1)))?[.size] as? NSNumber)?.int64Value ?? 0)}}
    func pack(_ target:URL,free:(URL)->Int64? = ProxyStore.free,progress:@escaping (Int,Int)->Void = {_,_ in}) async throws {
        let files = FileManager.default,all = paths.union(luts).sorted()
        if let lost = all.first(where:{!files.fileExists(atPath:$0)}) {throw Failure.message(tr("Brakuje pliku ")+URL(fileURLWithPath:lost).lastPathComponent+tr(". Najpierw go wskaż."))}
        guard !files.fileExists(atPath:target.path) else {throw Failure.message(tr("Folder o tej nazwie już istnieje. Wybierz inną nazwę."))}
        let parent = target.deletingLastPathComponent()
        if let space = free(parent),space<packSize()+Movie.reserve {throw Failure.message(tr("Za mało miejsca. Potrzeba około ")+ByteCountFormatter.string(fromByteCount:packSize()+Movie.reserve,countStyle:.file)+".")}
        let work = parent.appendingPathComponent("niepelne-"+UUID().uuidString),media = work.appendingPathComponent(Project.mediaFolder)
        defer {try? files.removeItem(at:work)}
        try files.createDirectory(at:media,withIntermediateDirectories:true)
        var names:[String:String] = [:],taken = Set<String>()
        for (n,path) in all.enumerated() {
            try Task.checkCancellation()
            progress(n,all.count)
            let u = URL(fileURLWithPath:path);var name = u.lastPathComponent,k = 2
            while !taken.insert(name.lowercased()).inserted {name = u.deletingPathExtension().lastPathComponent+"-\(k)."+u.pathExtension;k += 1}
            try files.copyItem(at:u.resolvingSymlinksInPath(),to:media.appendingPathComponent(name))
            names[path] = target.appendingPathComponent(Project.mediaFolder).appendingPathComponent(name).path
        }
        progress(all.count,all.count)
        var p = self;p.name = target.lastPathComponent;p.home = nil;p.repath{names[$0] ?? $0}
        try p.save(work.appendingPathComponent(target.lastPathComponent+".lumora"))
        try Task.checkCancellation()
        try files.moveItem(at:work,to:target)
    }
}
