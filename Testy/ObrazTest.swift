import Foundation
import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

private func picture(_ u:URL,_ w:Int,_ h:Int,type:UTType = .png,turn:Int = 1,space:CFString = CGColorSpace.sRGB,_ colour:(Int,Int)->RGB) throws {
    let c = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpace(name:space)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
    let p = c.data!.assumingMemoryBound(to:UInt8.self)
    for y in 0..<h {for x in 0..<w {let q = colour(x,y),o = (y*w+x)*4;p[o] = UInt8(q.0*255);p[o+1] = UInt8(q.1*255);p[o+2] = UInt8(q.2*255);p[o+3] = 255}}
    guard let d = CGImageDestinationCreateWithURL(u as CFURL,type.identifier as CFString,1,nil) else {throw Failure.message("Obraz")}
    CGImageDestinationAddImage(d,c.makeImage()!,[kCGImagePropertyOrientation:turn] as CFDictionary)
    guard CGImageDestinationFinalize(d) else {throw Failure.message("Obraz")}
}
// Colour as the system would show it, in sRGB.
private func seen(_ m:Movie,_ t:Double,_ x:Double = 0.5,_ y:Double = 0.5) throws->RGB {
    let g = AVAssetImageGenerator(asset:m.asset);g.videoComposition = m.video;g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
    let i = try g.copyCGImage(at:time(t),actualTime:nil);var p = [UInt8](repeating:0,count:4)
    let c = CGContext(data:&p,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .none;c.draw(i,in:CGRect(x:-x*Double(i.width),y:-(1-y)*Double(i.height),width:Double(i.width),height:Double(i.height)))
    return (Double(p[0])/255,Double(p[1])/255,Double(p[2])/255)
}
private func near(_ a:RGB,_ b:RGB,_ e:Double = 0.02)->Bool {abs(a.0-b.0)<e && abs(a.1-b.1)<e && abs(a.2-b.2)<e}

@MainActor func testStill(_ dir:URL) async throws {
    let files = FileManager.default,home = dir.appendingPathComponent("Obrazy"),photo = dir.appendingPathComponent("Góry 1.png")
    let left:RGB = (0.2,0.5,0.8),right:RGB = (0.8,0.45,0.2)
    try picture(photo,1920,1080){x,_ in x<960 ? left:right}
    let before = try Data(contentsOf:photo),u = try await Still.make(photo,in:home)
    check(Still.made(u.path) && Still.name(u.lastPathComponent)=="Góry 1" && Clip(path:u.path,start:0,end:1).name=="Góry 1" && !Still.made(photo.path),"nazwa \(u.lastPathComponent)")
    let again = try await Still.make(photo,in:home),known = try files.contentsOfDirectory(atPath:home.path);check(again==u && known.count==1,"to samo zdjęcie raz \(known)")
    let packed = "Góry 1.zdjecie-0a1b2c3d-2.mov";check(Still.made("/x/"+packed) && Still.name(packed)=="Góry 1" && !Still.made("/x/zdjecie.mov") && !Still.made("/x/a.zdjecie-xyz.mov"),"nazwy po spakowaniu")
    let c = try await Movie.probe(u),m = try await Media.read(u);check(same(c.end-c.start,Still.span,0.01) && m.fps==0 && m.audio==nil && !m.hdr && m.tagged,"film ze zdjęcia \(c.end) \(m.fps)")
    check(Still.range(c)==(300,304) && Still.range(Clip(path:"/a.mov",start:1,end:9))==(1,9),"domyślny fragment")

    // On the timeline between films, with a slow approach.
    let film = dir.appendingPathComponent("film.mov");try await Lab.film(film,times:Lab.even(60,2000,60000),end:time(2),size:(640,360),hz:{_ in 440},color:{_ in (0.1,0.6,0.1)})
    var p = Project();p.addSource(try await Movie.probe(film));p.addSource(c)
    try p.appendExcerpt(p.library[0],from:0,to:1);try p.appendExcerpt(c,from:300,to:304);try p.appendExcerpt(p.library[0],from:1,to:2)
    p.clips[1].setFraming(Framing(zoom:1,x:0),Slot(format:.wide));p.clips[1].setFramingEnd(Framing(zoom:3,x:0),Slot(format:.wide));p.clips[1].join = Join(kind:.dissolve,length:0.4)
    let movie = try await Movie.make(p)
    for t in [1.3,2.5,4.7] {let a = try seen(movie,t,0.05);check(near(a,left),"kolor zdjęcia w \(t): \(a)")}
    let start = try seen(movie,1.25,0.7),end = try seen(movie,4.95,0.7);check(near(start,right,0.03) && near(end,left,0.03),"najazd \(start) \(end)")
    let o = dir.appendingPathComponent("gotowy.mov");try await movie.export(o,protecting:[u.path]);let q = try await Movie.make(Project(clips:[try await Movie.probe(o)]))
    check(same(q.asset.duration.seconds,6,0.04),"długość \(q.asset.duration.seconds)")
    // The edge between the colours moves in the file from frame to frame, not in jumps.
    var places:[Double] = [];for t in stride(from:1.5,through:4.5,by:0.25) {places.append(try stride(from:0.3,through:1,by:0.01).first{try seen(q,t,$0).0>0.5} ?? 1.01)}
    check(places.first!<0.62 && places.last!>0.99 && zip(places,places.dropFirst()).allSatisfy{$1>$0 || $1>0.99},"ruch w pliku \(places)")
    print("OK • zdjęcie jako ujęcie: barwy, przenikanie, płynny najazd w gotowym pliku")

    // Length, both edges, two pieces.
    let id = p.clips[1].id;try p.showStill(id,for:10);check(same(p.clips[1].length,10) && same(p.length,12),"dłużej");try p.showStill(id,for:3);check(same(p.clips[1].length,3),"krócej")
    try p.trim(1,.start,by:-5);check(same(p.clips[1].length,8) && p.clips[1].start==295,"początek w lewo");try p.cut(1,p.offset(1)+2,.split);check(p.clips.count==4 && p.clips[2].still,"podział")
    let over = try p.addOverlay(c,from:300,to:301,at:0.1);if let l = p.layers.first(where:{$0.id==over}) {try p.showStill(l.clip.id,for:0.5)};check(same(p.layers[0].clip.length,0.5),"przebitka ze zdjęcia");_ = try await Movie.make(p)
    var slow = p;slow.clips[1].speed = 0.5;slow.clips[1].speedEnd = 0.5;slow.clips[1].steady = 0;let jerky = await slow.jerky();check(jerky.isEmpty,"zdjęcie nie szarpie")
    let checkup = try await Checkup.run(p,try await Movie.make(p)).flaws(p,even:true);check(!checkup.contains{$0.kind == .black},"kontrola \(checkup)")

    // Photos do not decide about the settings while there are films.
    let tall = dir.appendingPathComponent("pion.jpg");try picture(tall,1600,1200,type:.jpeg,turn:6){x,_ in x<800 ? left:right}
    let t = try await Still.make(tall,in:home),size = try await Media.read(t).size;check(size==CGSize(width:1200,height:1600),"obrót aparatu \(size)")
    let upright = try await Movie.make({var x = Project(clips:[Clip(path:t.path,start:300,end:301)]);x.format = .tall;return x}());let top = try seen(upright,0.5,0.5,0.2),low = try seen(upright,0.5,0.5,0.8);check(near(top,left,0.03) && near(low,right,0.03),"góra zdjęcia \(top) \(low)")
    var s = Project();s.addSource(try await Movie.probe(t));let alone = await s.suiting();s.addSource(p.library[0]);let mixed = await s.suiting();check(alone?.format == .tall && alone?.four==false && alone?.fps==30 && mixed?.format == .wide,"ustawienia z filmów \(String(describing:alone))")
    // Wide colours of a phone land where the system puts them.
    let vivid = dir.appendingPathComponent("p3.png");try picture(vivid,400,400,space:CGColorSpace.displayP3){_,_ in (0.6,0.5,0.4)}
    let v = try await Movie.make(Project(clips:[Clip(path:try await Still.make(vivid,in:home).path,start:300,end:301)])),got = try seen(v,0.5);check(got.0>0.605 && got.0<0.65 && abs(got.2-0.39)<0.03,"Display P3 \(got)")
    check(Still.size(8064,6048)==CGSize(width:3424,height:2568) && Still.size(12000,2000)==CGSize(width:4096,height:682) && Still.size(1001,667)==CGSize(width:1000,height:666),"wielkości \(Still.size(8064,6048)) \(Still.size(12000,2000))")
    let big = dir.appendingPathComponent("duze.jpg");try picture(big,4032,3024,type:.jpeg){x,y in (Double(x)/4032,Double(y)/3024,0.5)}
    let began = Date(),large = try await Media.read(try await Still.make(big,in:home));check(large.size==Still.size(4032,3024),"12 megapikseli");print("Zdjęcie 12 Mpx przygotowane w \(String(format:"%.1f",Date().timeIntervalSince(began))) s")

    // Wrong files, no room, and nothing half made.
    let text = dir.appendingPathComponent("nie.jpg");try Data("to nie zdjęcie".utf8).write(to:text);check(await fails{_ = try await Still.make(text,in:home)},"zły plik")
    let tiny = dir.appendingPathComponent("male.png");try picture(tiny,20,20){_,_ in left};check(await fails{_ = try await Still.make(tiny,in:home)},"za małe")
    let more = dir.appendingPathComponent("inne.png");try picture(more,300,300){_,_ in right};check(await fails{_ = try await Still.make(more,in:home,free:{_ in 1000})},"brak miejsca")
    let left2 = try files.contentsOfDirectory(atPath:home.path),after = try Data(contentsOf:photo);check(left2.allSatisfy(Still.made) && after==before,"bez resztek, oryginał bez zmian \(left2)")
    check(Still.photo(URL(fileURLWithPath:"/a.HEIC")) && Still.photo(URL(fileURLWithPath:"/a.jpg")) && !Still.photo(URL(fileURLWithPath:"/a.mov")) && !Still.photo(URL(fileURLWithPath:"/a.pdf")),"rodzaje plików")
    print("OK • długość, podział, przebitka, obrót, Display P3, złe pliki, oryginał bez zmian")

    // Tidying up knows whose photo it is; a packed project takes it along.
    let app = dir.appendingPathComponent("app"),own = app.appendingPathComponent(Storage.stills);try files.createDirectory(at:own,withIntermediateDirectories:true)
    let used = own.appendingPathComponent(u.lastPathComponent),free = own.appendingPathComponent(t.lastPathComponent);try files.copyItem(at:u,to:used);try files.copyItem(at:t,to:free);try Data("x".utf8).write(to:own.appendingPathComponent("moje.txt"))
    let store = Storage(app:app,proxies:dir.appendingPathComponent("proxy"),photos:dir.appendingPathComponent("photos")),now = Project(clips:[Clip(path:used.path,start:300,end:304)])
    let state = store.read(current:now,found:[]),mine = state.media.filter{$0.kind == .still};check(mine.count==2 && !state.media.contains{$0.url.lastPathComponent=="moje.txt"},"zdjęcia w sprzątaniu \(state.media)")
    let away = state.pieces([],media:true,loose:true,size:store.size);check(away.map{$0.url.lastPathComponent}==[free.lastPathComponent],"tylko nieużywane \(away.map{$0.url.lastPathComponent})")
    let box = dir.appendingPathComponent("Paczka");try await p.pack(box);let open = try Project.open(box.appendingPathComponent("Paczka.lumora"));check(open.missing.isEmpty && open.clips.filter{$0.still}.count==2,"spakowany projekt")
    print("OK • sprzątanie i pakowanie projektu ze zdjęciem")
}
