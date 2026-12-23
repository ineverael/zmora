import Foundation
import AVFoundation
import simd

private func near(_ c:RGB,_ w:RGB)->Bool {max(abs(c.0-w.0),abs(c.1-w.1),abs(c.2-w.2))<0.05}
func testFrames(_ dir:URL) async throws {
    let hd=CGSize(width:1920,height:1080),up=CGSize(width:1080,height:1920),phone=Format.tall.size
    var f=Framing()
    check(f.place(hd,Format.wide.size)==CGRect(x:0,y:0,width:1920,height:1080),"16:9 bez zmian")
    check(same(f.place(up,Format.wide.size).height,1080) && same(f.place(up,Format.wide.size).minX,656.25,0.01),"pion w 16:9 z pasami")
    var r=f.place(hd,phone);check(same(r.height,1920,0.01) && same(r.midX,540,0.01) && r.width>3400,"poziom wypełnia telefon")
    f.x=0;check(same(f.place(hd,phone).minX,0),"lewy brzeg");f.x=1;check(same(f.place(hd,phone).maxX,1080,0.01),"prawy brzeg")
    f=Framing(fit:.whole);r=f.place(hd,phone);check(same(r.width,1080,0.01) && same(r.midY,960,0.01),"cały obraz na telefonie")
    let s=Framing().seen(hd,phone);check(same(s.width,0.3164,0.001) && same(s.midX,0.5) && same(s.height,1),"widoczna część \(s)")
    let c=Framing().centred(CGPoint(x:0.7,y:0.5),hd,phone).seen(hd,phone);check(same(c.midX,0.7,0.001),"środek na obiekcie \(c)")
    check(Framing().centred(CGPoint(x:0.01,y:0.5),hd,phone).x==0 && !Framing(zoom:0.5).valid && !Framing(x:.nan).valid,"granice kadru")

    // Three colours side by side, so the visible part is known.
    let film=dir.appendingPathComponent("pasy.mov"),tall=dir.appendingPathComponent("pion.mov")
    let red:RGB=(0.8,0.15,0.15),green:RGB=(0.15,0.6,0.15),blue:RGB=(0.15,0.2,0.8),black:RGB=(0,0,0)
    try await Lab.film(film,times:Lab.even(60,2000,60000),end:time(2),size:(640,360),hz:{_ in 440},color:{_ in black},pixel:{x,_ in x<213 ? red:(x<427 ? green:blue)})
    try await Lab.film(tall,times:Lab.even(60,2000,60000),end:time(2),size:(180,320),color:{_ in black},pixel:{_,y in y<160 ? red:blue})
    let a=try await Movie.probe(film),b=try await Movie.probe(tall)
    var p=Project();p.addSource(a);p.addSource(b);try p.appendExcerpt(a,from:0,to:2);try p.appendExcerpt(b,from:0,to:2)
    let wide=p
    p.format = .tall
    check(!p.sameCuts(wide),"zmiana formatu buduje podgląd od nowa")
    var g=p;g.clips[0].setFraming(Framing(x:0),.tall);check(g.sameCuts(p),"kadrowanie na żywo")
    let m=try await Movie.make(p,preview:true),n=try await Movie.make(p,preview:true,cpu:true)
    try check(m.video.renderSize==phone && near(try Lab.look(m,0.5,x:0.1,y:0.1),green) && near(try Lab.look(m,0.5,x:0.9,y:0.9),green),"środek poziomego filmu")
    try check(near(try Lab.look(m,2.5,x:0.5,y:0.05),red) && near(try Lab.look(m,2.5,x:0.02,y:0.95),blue),"pionowy film bez pasów")
    m.grades.set(g);n.grades.set(g)
    for x in [m,n] {try check(near(try Lab.look(x,0.5,x:0.1),red) && near(try Lab.look(x,0.5,x:0.6),red),"lewa część bez przebudowy")}
    g.clips[0].setFraming(Framing(x:1),.tall);m.grades.set(g);try check(near(try Lab.look(m,0.5,x:0.5),blue),"prawa część")
    g.clips[0].setFraming(Framing(fit:.whole),.tall);m.grades.set(g)
    try check(near(try Lab.look(m,0.5,y:0.1),black) && near(try Lab.look(m,0.5,x:0.1),red) && near(try Lab.look(m,0.5,x:0.9),blue),"cały obraz z pasami")
    g.clips[0].setFraming(Framing(zoom:3,x:0.5,y:0.5),.tall);m.grades.set(g);try check(near(try Lab.look(m,0.5,x:0.02),green) && near(try Lab.look(m,0.5,x:0.98),green),"powiększenie")
    // A mask stays on its place of the picture, not of the frame.
    var spot=Mask.fresh(.oval);spot.x=0.1;spot.width=0.1;spot.height=0.3;spot.soft=0.1;spot.grade.saturation = -1
    g.clips[0].grade.masks=[spot];g.clips[0].setFraming(Framing(x:0),.tall);m.grades.set(g)
    let grey=try Lab.look(m,0.5,x:0.1/0.3164,y:0.5);try check(abs(grey.0-grey.2)<0.02 && near(try Lab.look(m,0.5,x:0.9,y:0.5),red),"maska idzie za obrazem \(grey)")
    print("OK • kadr: wypełnienie, cały obraz, przesunięcie, powiększenie, maska na swoim miejscu")

    // Both versions of one montage.
    g.clips[0].grade=Grade();g.clips[0].setFraming(Framing(x:0),.tall)
    let phoneFile=dir.appendingPathComponent("telefon.mov"),wideFile=dir.appendingPathComponent("poziom.mov")
    try await Movie.make(g).export(phoneFile,protecting:Array(g.paths))
    var back=g;back.format = .wide;try await Movie.make(back).export(wideFile,protecting:Array(g.paths))
    let x=try await MediaCache.shared.get(phoneFile.path),y=try await MediaCache.shared.get(wideFile.path)
    check(x.upright==phone && y.upright==Format.wide.size && same(x.range.duration.seconds,4,0.05) && x.audio != nil,"wymiary eksportu \(x.upright) \(y.upright)")
    try check(near(try Lab.look(AVURLAsset(url:phoneFile),0.5,x:0.5),red) && near(try Lab.look(AVURLAsset(url:wideFile),0.5,x:0.5),green) && near(try Lab.look(AVURLAsset(url:wideFile),0.5,x:0.95),blue),"obraz obu wersji")
    for q in [Format.square,.portrait] {
        var k=g;k.format=q;let v=try await Movie.make(k);try check(v.video.renderSize==q.size && near(try Lab.look(v,0.5,x:0.5),green),"format \(q)")
    }
    let file=dir.appendingPathComponent("kadr.lumora");try g.save(file)
    let read=try Project.open(file);check(read==g.stamped && read.version==6 && read.format == .tall && read.clips[0].framing(.tall).x==0,"zapis formatu")
    var plain=wide;plain.version=2;try plain.save(file)
    let text=String(decoding:try Data(contentsOf:file),as:UTF8.self);check(try Project.open(file).version==2 && text.contains("\"format\""),"16:9 zostaje w starym formacie pliku")
    let old=text.replacingOccurrences(of:"\"format\":\"16:9\",",with:"").replacingOccurrences(of:",\"format\":\"16:9\"",with:"").replacingOccurrences(of:"\"format\":\"16:9\"",with:"").replacingOccurrences(of:"\"frames\":{},",with:"").replacingOccurrences(of:",\"frames\":{}",with:"")
    check(!old.contains("format") && !old.contains("frames"),"stary zapis");try Data(old.utf8).write(to:file);check(try Project.open(file)==plain.stamped,"projekt z 0.7.2")
    var cut=g;try cut.cut(0,1,.split);check(cut.clips[1].framing(.tall).x==0,"podział zachowuje kadr")
    var bad=g;bad.clips[0].frames["3:2"]=Framing();check(await fails{try bad.validate()},"nieznany format")
    print("OK • dwie wersje z jednego montażu, eksport 1080×1920, zapis, starsze projekty")

    // A bright object on a dull background, far from the middle.
    let ball=dir.appendingPathComponent("obiekt.mov")
    try await Lab.film(ball,times:Lab.even(30,2000,60000),end:time(1),size:(640,360),color:{_ in black},pixel:{x,y in hypot(Double(x-500),Double(y-180))<55 ? (0.95,0.75,0.1):(0.35,0.37,0.38)})
    let o=try await Movie.probe(ball)
    guard let mid=try await Focus.middle(of:o) else {check(false,"brak obiektu");return}
    let part=Framing().centred(mid,CGSize(width:640,height:360),phone).seen(CGSize(width:640,height:360),phone)
    check(part.minX<0.7 && part.maxX>0.86,"kadr na obiekcie \(mid) \(part)")
    print("OK • samoczynny kadr na obiekt")
}
