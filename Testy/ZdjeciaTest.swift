import Foundation

private final class Cloud:PhotoFetch,@unchecked Sendable {
    var asked:[String] = [],offline = Set<String>(),slow = false
    func fetch(_ id:String,to url:URL,progress:@escaping (Double)->Void) async throws {
        asked.append(id)
        let f = try FileHandle(forWritingTo:url);defer {try? f.close()}
        try f.write(contentsOf:Data(repeating:1,count:500));progress(0.5)
        if offline.contains(id) {throw URLError(.notConnectedToInternet)}
        if slow {try await Task.sleep(nanoseconds:5_000_000_000)}
        try f.write(contentsOf:Data(id.utf8));progress(1)
    }
}
func testPhotos(_ dir:URL) async throws {
    let copies = PhotoCopies(folder:dir.appendingPathComponent("Zdjęcia")),cloud = Cloud()
    let all = (1...5).map{PhotoItem(id:"A\($0)/L0/001",name:"IMG_0001.MOV",date:nil,length:1)}
    let picked = Array(all[1...3])
    cloud.offline = [all[2].id]
    var last:[String:PhotoCopies.State] = [:]
    let got = await copies.copy(picked,cloud){last[$0]=$1}
    func names()throws->[String] {try FileManager.default.contentsOfDirectory(atPath:copies.folder.path)}
    check(cloud.asked==picked.map{$0.id} && got.count==2 && Set(got).count==2,"tylko wybrane, bez sieci reszta działa")
    if case .failed = last[all[2].id] {} else {check(false,"brak błędu sieci")}
    check(try names().count==2 && !names().contains{$0.hasPrefix("niepelne")},"niepełne pliki")
    // Trying again fetches only what is missing.
    cloud.offline = [];cloud.asked = []
    let again = await copies.copy(picked,cloud){last[$0]=$1}
    check(cloud.asked==[all[2].id] && again.count==3 && again==picked.map(copies.target),"wznowienie")
    cloud.slow = true
    let t = Task {await copies.copy([all[4],all[0]],cloud){_,_ in}}
    try await Task.sleep(nanoseconds:200_000_000);t.cancel()
    let cut = await t.value
    check(cut.isEmpty && !cloud.asked.contains(all[0].id),"przerwanie")
    check(try names().count==3,"pozostałości po przerwaniu")
    let odd = copies.target(PhotoItem(id:"x",name:"../../zły/plik.mov",date:nil,length:1))
    check(odd.deletingLastPathComponent().standardizedFileURL==copies.folder.standardizedFileURL,"nazwa poza folderem")
    // Progress the user sees: silence of iCloud is told apart from work.
    let zero=Date(timeIntervalSince1970:1000)
    func at(_ s:Double)->Date {zero.addingTimeInterval(s)}
    var t1=Transfer(total:4,now:zero)
    t1.note("a",.working(0),now:at(1))
    check(t1.unknown && t1.overall==0 && t1.waiting(at(10))==nil && t1.waiting(at(21))==20 && t1.line(at(65))=="Plik 1 z 4  •  trwa 1:05","cisza iCloud \(t1.line(at(65)))")
    t1.wrote("a",5_000_000,now:at(22));check(t1.waiting(at(30))==nil && t1.line(at(30)).contains("zapisano 5 MB"),"zapis na dysk")
    t1.note("a",.working(0.5),now:at(40));t1.note("a",.working(0.3),now:at(60))
    check(!t1.unknown && t1.fraction==0.5 && t1.overall==0.125 && t1.waiting(at(56))==16,"procent nie maleje")
    t1.note("a",.done(copies.folder),now:at(61));t1.note("a",.working(0.9),now:at(62))
    check(t1.finished==1 && t1.current==nil && t1.overall==0.25,"spóźniony postęp")
    t1.note("b",.failed("x"),now:at(63));t1.note("c",.done(copies.folder),now:at(64));t1.note("d",.done(copies.folder),now:at(65))
    check(t1.over && t1.overall==1 && t1.waiting(at(999))==nil && t1.line()=="Skopiowano 3 z 4, nieudane: 1","koniec \(t1.line())")
    var live=Transfer(total:3);cloud.slow=false;cloud.offline=[all[4].id]
    _=await copies.copy([all[1],all[4],all[0]],cloud){live.note($0,$1)}
    check(live.over && live.finished==2 && live.failed==1,"postęp prawdziwego kopiowania \(live)")
    // The photo and the film of one Live Photo do not take each other's place.
    let calm=copies.target(PhotoItem(id:"L/L0/001",name:"IMG_7.HEIC",date:nil,length:0,live:true)),alive=copies.target(PhotoItem(id:"L/L0/001",name:"IMG_7.MOV",date:nil,length:0,live:true))
    cloud.offline=[];cloud.asked=[];let one=await copies.copy([PhotoItem(id:"L/L0/001",name:"IMG_7.HEIC",date:nil,length:0,live:true)],cloud){_,_ in},two=await copies.copy([PhotoItem(id:"L/L0/001",name:"IMG_7.MOV",date:nil,length:0,live:true)],cloud){_,_ in}
    check(one==[calm] && two==[alive] && calm != alive && cloud.asked.count==2 && Still.photo(calm) && !Still.photo(alive),"Live Photo \(one) \(two)")
    print("OK • Zdjęcia: tylko wybrane, brak sieci, wznowienie, przerwanie, bez niepełnych plików")
}
