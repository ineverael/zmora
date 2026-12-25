import Foundation
import AVFoundation

@MainActor func testStorage(_ dir:URL) async throws {
    let files = FileManager.default,app = dir.appendingPathComponent("app"),proxies = dir.appendingPathComponent("proxy"),photos = dir.appendingPathComponent("zdjecia"),docs = dir.appendingPathComponent("dokumenty"),bin = dir.appendingPathComponent("kosz")
    for u in [app.appendingPathComponent("Dzwieki"),app.appendingPathComponent("Kopie"),proxies,photos,docs,bin] {try files.createDirectory(at:u,withIntermediateDirectories:true)}
    let store = Storage(app:app,proxies:proxies,photos:photos)
    check(Storage.home("Proxy",in:docs).lastPathComponent=="Zmora Proxy","nowy folder");let former = docs.appendingPathComponent("Lumora Proxy");try files.createDirectory(at:former,withIntermediateDirectories:true)
    check(Storage.home("Proxy",in:docs).lastPathComponent=="Lumora Proxy" && Storage.home("Zdjęcia",in:docs).lastPathComponent=="Zmora Zdjęcia","folder sprzed zmiany nazwy");try files.removeItem(at:former)
    func put(_ u:URL,_ n:Int = 1000)->String {files.createFile(atPath:u.path,contents:Data(count:n));return Storage.real(u.path)}
    let a = put(photos.appendingPathComponent("lot-0a1b2c3d.mov"),5000),b = put(photos.appendingPathComponent("lot-11112222.mov"),7000),shared = put(photos.appendingPathComponent("wspolny-33334444.mov")),nobody = put(photos.appendingPathComponent("stary-55556666.mov"),300)
    let users = put(photos.appendingPathComponent("moj film.mov")),original = put(docs.appendingPathComponent("oryginal.mov")),here = put(photos.appendingPathComponent("teraz-77778888.mov"))
    let sound = app.appendingPathComponent("Dzwieki/"+UUID().uuidString.lowercased()+".mp3"),wind = put(sound);let about = put(sound.deletingPathExtension().appendingPathExtension("json"))
    func film(_ name:String?,_ paths:[String],_ music:[String] = [])->Project {
        var p = Project();p.sources = paths.map{Clip(path:$0,start:0,end:2)};p.clips = paths.map{Clip(path:$0,start:0,end:1)};p.music = music.map{Clip(path:$0,start:0,end:2)};p.name = name;return p
    }
    let one = film("Jeden",[a,shared,original],[wind]),two = film("Dwa",[b,shared]),now = film("Teraz",[here])
    let fileOne = docs.appendingPathComponent("Jeden.lumora"),fileTwo = docs.appendingPathComponent("Dwa.lumora")
    try one.save(fileOne);try two.save(fileTwo);try store.remember(fileTwo,two)
    let backups = Backups(folder:app.appendingPathComponent("Kopie"));let t0 = Date(timeIntervalSinceNow:-5000)
    for (k,p) in [one,two,film(nil,[a])].enumerated() {try backups.store(p,force:true,now:t0.addingTimeInterval(Double(k)*200))}
    let pa = ProxyStore(folder:proxies).url(a,ProxyKind())!,old = proxies.appendingPathComponent("proxy-"+String(repeating:"a",count:24)+".mov"),young = proxies.appendingPathComponent("niepelne-"+UUID().uuidString+".mov"),broken = proxies.appendingPathComponent("niepelne-"+UUID().uuidString+".mov")
    for u in [pa,old,young,broken] {_ = put(u)};try files.setAttributes([.modificationDate:Date(timeIntervalSinceNow:-200000)],ofItemAtPath:broken.path)
    var s = store.read(current:now,found:[fileOne])
    func names(_ c:Set<String>,_ m:Bool = true,_ l:Bool = false)->Set<String> {Set(s.pieces(c,media:m,loose:l,size:store.size).map{$0.url.lastPathComponent})}
    let idOne = s.items.first{$0.name=="Jeden"}!.id,idTwo = s.items.first{$0.name=="Dwa"}!.id,unnamed = s.items.first{$0.kind == .copies}!.id
    check(s.items.count==4 && s.items[0].kind == .open && s.items.first{$0.id==idOne}!.copies.count==1,"lista \(s.items.map{($0.name,$0.kind)})")
    // A film of another project, of the open montage and the user's own are never offered.
    check(names([idOne]).subtracting(backups.list().map{$0.url.lastPathComponent})==Set(["Jeden.lumora",sound.lastPathComponent,URL(fileURLWithPath:about).lastPathComponent]),"tylko własne \(names([idOne]))")
    check(names([idOne,unnamed]).isSuperset(of:["lot-0a1b2c3d.mov",pa.lastPathComponent]) && !names([idOne,unnamed]).contains("wspolny-33334444.mov"),"plik kopii bez nazwy")
    check(names([idOne,idTwo,unnamed]).contains("wspolny-33334444.mov"),"wspólny po usunięciu obu")
    let every = names(Set(s.items.map{$0.id}),true,true)
    check(!every.contains("moj film.mov") && !every.contains("oryginal.mov") && !every.contains("teraz-77778888.mov") && !every.contains(young.lastPathComponent),"cudze pliki \(every)")
    check(names([],false,true)==["stary-55556666.mov",old.lastPathComponent,broken.lastPathComponent],"niczyje \(names([],false,true))")
    check(names([idOne],false).allSatisfy{$0.hasSuffix(".lumora")},"bez mediów")
    print("OK • sprzątanie: własne pliki projektu, wspólne i cudze chronione, pliki niczyje")
    // Made frames belong to the projects of their film.
    let soft = SmoothStore(folder:proxies),mine = soft.url(.init(path:a,from:0,to:1,times:2))!,theirs = soft.url(.init(path:here,from:0.5,to:1,times:4))!,lone = proxies.appendingPathComponent("plynne-"+String(repeating:"b",count:24)+"-0-1000.mov")
    for u in [mine,theirs,lone] {_ = put(u)};s = store.read(current:now,found:[fileOne])
    let freed = names(Set(s.items.map{$0.id}),true,true);check(freed.contains(mine.lastPathComponent) && freed.contains(lone.lastPathComponent) && !freed.contains(theirs.lastPathComponent) && !names([],true,true).contains(mine.lastPathComponent),"dorobione klatki \(freed)")
    for u in [mine,theirs,lone] {try files.removeItem(at:u)}
    // So do steadied clips drawn for the preview.
    let calmer = CalmStore(folder:proxies),tail = "-"+String(repeating:"c",count:24)+".mov"
    let drawn = proxies.appendingPathComponent(calmer.mark(a)!+tail),kept = proxies.appendingPathComponent(calmer.mark(here)!+tail),stray = proxies.appendingPathComponent("spokojne-"+String(repeating:"d",count:24)+tail)
    for u in [drawn,kept,stray] {_ = put(u)};s = store.read(current:now,found:[fileOne])
    let calm = names(Set(s.items.map{$0.id}),true,true);check(calm.isSuperset(of:[drawn.lastPathComponent,stray.lastPathComponent]) && !calm.contains(kept.lastPathComponent) && !names([],true,true).contains(drawn.lastPathComponent),"wyrenderowane ujęcia \(calm)")
    for u in [drawn,kept,stray] {try files.removeItem(at:u)}
    // A saved project the app only remembers. Its disk is gone: files stay protected.
    let far = "/Volumes/Nieistniejacy-\(UUID().uuidString)/Daleki.lumora";try store.remember(URL(fileURLWithPath:far),film("Daleki",[nobody]))
    s = store.read(current:now,found:[]);check(s.items.contains{$0.kind == .away && $0.name=="Daleki"} && !names([],true,true).contains("stary-55556666.mov") && s.items.contains{$0.id==idTwo},"odłączony dysk")
    // Changed between the list and the click: the file is left alone.
    let list = s.pieces([idTwo],media:true,loose:false,size:store.size);check(list.contains{$0.url.path==b},"film projektu Dwa")
    let r = store.remove(list,[idTwo],media:true,loose:false,current:film("Teraz",[here,b]),found:[]){try files.moveItem(at:$0,to:bin.appendingPathComponent($0.lastPathComponent))}
    check(r.failed.count==1 && files.fileExists(atPath:b) && !files.fileExists(atPath:fileTwo.path) && files.fileExists(atPath:bin.appendingPathComponent("Dwa.lumora").path),"ponowne sprawdzenie \(r)")
    check(!store.known().contains{$0.name=="Dwa"} && store.known().contains{$0.name=="Daleki"} && [shared,users,original,a].allSatisfy(files.fileExists(atPath:)),"po usunięciu")
    // A damaged project stops everything but projects.
    let bad = docs.appendingPathComponent("Zepsuty.lumora");_ = put(bad)
    s = store.read(current:now,found:[bad]);check(s.unreadable==["Zepsuty.lumora"] && names([unnamed],true,true).allSatisfy{$0.hasSuffix(".lumora")},"uszkodzony projekt")
    let source = dir.appendingPathComponent("puste");check(Storage(app:source,proxies:source,photos:source).read(current:Project(),found:[]).items.count==1,"puste miejsce")
    print("OK • odłączony dysk, zmiana przed usunięciem, uszkodzony projekt, Kosz")
    try await testPack(dir)
}
@MainActor private func testPack(_ dir:URL) async throws {
    let files = FileManager.default,x = dir.appendingPathComponent("x"),y = dir.appendingPathComponent("y");for u in [x,y] {try files.createDirectory(at:u,withIntermediateDirectories:true)}
    // Two films of the same name from two cards, music and a LUT.
    let f1 = x.appendingPathComponent("DJI_0001.mov"),f2 = y.appendingPathComponent("DJI_0001.mov"),lut = x.appendingPathComponent("ciepły.cube")
    try await Lab.film(f1,times:Lab.even(30,2000,60000),end:time(1),hz:{_ in 440},color:{_ in red});try await Lab.film(f2,times:Lab.even(30,2000,60000),end:time(1),color:{_ in blue})
    try ("LUT_3D_SIZE 2\n"+[0,1].flatMap{b in [0,1].flatMap{g in [0,1].map{r in "\(r) \(g) \(b)"}}}.joined(separator:"\n")).write(to:lut,atomically:true,encoding:.utf8)
    var p = Project();for u in [f1,f2] {let c = try await Movie.probe(u);p.addSource(c);try p.appendExcerpt(c,from:0,to:1)}
    p.clips[1].grade.lut = lut.path;try p.addMusicSource(try await Movie.probeSound(f1));p.name = "Lot"
    let target = dir.appendingPathComponent("Lot na drugi Mac"),lost = await fails{try await p.pack(target,free:{_ in 1000})};check(lost && !files.fileExists(atPath:target.path),"brak miejsca")
    var steps:[Int] = [];try await p.pack(target){n,_ in steps.append(n)}
    let media = try files.contentsOfDirectory(atPath:target.appendingPathComponent("Media").path).sorted();check(media==["DJI_0001-2.mov","DJI_0001.mov","ciepły.cube"].sorted() && steps.last==3,"zawartość \(media)")
    check(await fails{try await p.pack(target)},"istniejący folder")
    // Another Mac: another folder, no originals.
    let moved = dir.appendingPathComponent("inny/Mac");try files.createDirectory(at:moved.deletingLastPathComponent(),withIntermediateDirectories:true);try files.moveItem(at:target,to:moved);try files.removeItem(at:x);try files.removeItem(at:y)
    let u = moved.appendingPathComponent("Lot na drugi Mac.lumora"),q = try Project.open(u).near(u)
    check(q.missing.isEmpty && q.paths.union(q.luts).allSatisfy{$0.hasPrefix(moved.path)} && q.clips.map{$0.id}==p.clips.map{$0.id},"ścieżki \(q.paths)")
    let m = try await Movie.make(q),one = try Lab.look(m,0.5),two = try Lab.look(m,1.5);check(one.0>0.6 && two.2>0.6,"obraz po przeniesieniu")
    check(try files.contentsOfDirectory(atPath:dir.path).allSatisfy{!$0.hasPrefix("niepelne")},"resztki")
    print("OK • projekt z filmami, muzyką i LUT działa w innym miejscu bez oryginałów")
}
