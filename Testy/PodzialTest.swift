import Foundation
import AVFoundation
import CoreImage

@MainActor private final class Wall:AssistantHost {
    var project:Project,range:Range<Double>?,framesAllowed=true,got:Proposal?,shared=Set<String>()
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    init(_ p:Project){project=p}
    func reach() throws->Reach {Reach(project,range,shared:shared)}
    func receive(_ p:Proposal) throws {got=p}
    func log(_ t:String){}
}
private func text(_ r:[String:Any])->String {((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""}
private func near(_ c:RGB,_ w:RGB,_ e:Double=0.05)->Bool {max(abs(c.0-w.0),abs(c.1-w.1),abs(c.2-w.2))<e}
private let rust:RGB=(0.75,0.15,0.15),leaf:RGB=(0.15,0.6,0.15),sea:RGB=(0.15,0.2,0.75),grey:RGB=(0.5,0.5,0.5),white:RGB=(1,1,1)
// The whole finished frame as numbers.
private struct Shot {
    let w:Int,h:Int,p:[UInt8]
    init(_ m:Movie,_ t:Double) throws {
        let g=AVAssetImageGenerator(asset:m.asset);g.videoComposition=m.video;g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
        let i=try g.copyCGImage(at:time(t),actualTime:nil)
        w=i.width;h=i.height
        var d=[UInt8](repeating:0,count:w*h*4)
        let c=CGContext(data:&d,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:i.colorSpace ?? CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(i,in:CGRect(x:0,y:0,width:w,height:h));p=d
    }
    func at(_ x:Int,_ y:Int)->RGB {let k=(y*w+x)*4;return (Double(p[k])/255,Double(p[k+1])/255,Double(p[k+2])/255)}
    func far(_ o:Shot)->Double {zip(p,o.p).reduce(0.0){max($0,abs(Double($1.0)-Double($1.1)))}}
}
@MainActor func testSplit(_ dir:URL) async throws {
    // A plain colour with a white spot at a known place, in films of the usual shape.
    var films:[Clip]=[]
    for (k,c) in [grey,rust,leaf,sea].enumerated() {
        let u=dir.appendingPathComponent("pole\(k).mov")
        try await Lab.film(u,times:Lab.even(120,2000,60000),end:time(4),size:(640,360),hz:{_ in 440},color:{_ in c},pixel:{x,y in abs(x-480)<12 && abs(y-180)<12 ? white:c})
        films.append(try await Movie.probe(u))
    }
    var p=Project();for f in films {p.addSource(f)}
    try p.appendExcerpt(films[0],from:0,to:3);try p.appendExcerpt(films[0],from:0,to:1);p.format = .tall
    try await testPanes(p,films);try await testPaneEdits(dir,p,films);try await testPaneProposals(p,films)
}
@MainActor private func testPanes(_ base:Project,_ films:[Clip]) async throws {
    // 1. Edges to the pixel, no gaps, in every format and layout.
    for f in Format.allCases {for l in Pane.Layout.allCases {for gap in [0.0,4,7,20] {
        let r=(0..<l.count).map{Pane(layout:l,index:$0,gap:gap).rect(f.size)},all=(0..<l.count).map{Pane(layout:l,index:$0,gap:gap).full(f.size)}
        let line=(gap/2).rounded()*2
        for (a,b) in zip(r,r.dropFirst()) {check(same(l.rows ? b.minY-a.maxY:b.minX-a.maxX,line),"linia \(f) \(l) \(gap)")}
        check(all.reduce(0){$0+$1.width*$1.height}==f.size.width*f.size.height && r.allSatisfy{[$0.minX,$0.minY,$0.width,$0.height].allSatisfy{$0.truncatingRemainder(dividingBy:2)==0}},"pola \(f) \(l) \(r)")
    }}}
    // 2. Panes that enter one after another.
    var p=base
    for k in 0..<3 {p.layers.append(Layer(kind:.video,clip:Clip(path:films[k+1].path,start:0,end:3-Double(k)*0.5,muted:true),anchor:p.clips[0].id,at:Double(k)*0.5,limit:4,pane:Pane(layout:.rows3,index:k)))}
    try p.validate()
    let m=try await Movie.make(p),s=try Shot(m,2)
    for (y,c) in [(0,rust),(320,rust),(639,rust),(640,leaf),(1279,leaf),(1280,sea),(1919,sea)] {for x in [2,1077] {check(near(s.at(x,y),c),"kolor \(x),\(y): \(s.at(x,y))")}}
    let early=try Shot(m,0.2),mid=try Shot(m,0.7),edge=(try Shot(m,0.5-1.0/30),try Shot(m,0.5))
    check(near(early.at(100,300),rust) && near(early.at(100,900),grey) && near(mid.at(100,900),leaf) && near(mid.at(100,1600),grey),"kolejne wejścia")
    check(near(edge.0.at(100,900),grey) && near(edge.1.at(100,900),leaf),"wejście co do klatki")
    check(near(try Shot(m,3.5).at(100,300),grey),"podział kończy się z ujęciem")
    // 8. Nothing hidden is decoded.
    let steps=m.video.instructions as! [Step]
    check(steps.map{$0.pictures.count}==[2,3,3,1] && steps[2].requiredSourceTrackIDs!.count==3,"dekodowane obrazy \(steps.map{$0.pictures.count})")
    // 3. A point of the picture in the middle of its pane. Extreme places never show what lies below.
    let slot=Slot(format:.tall,pane:Pane(layout:.rows3,index:1)),size=CGSize(width:640,height:360)
    var q=p;q.layers[1].clip.setFraming(Framing(fit:.fill,zoom:2).centred(CGPoint(x:0.75,y:0.5),size,slot.size),slot)
    m.grades.set(q);var x=try Shot(m,2);check(near(x.at(540,960),white,0.1),"znacznik w środku pola \(x.at(540,960))")
    for (a,b) in [(0.0,0.0),(1,1)] {
        q.layers[1].clip.setFraming(Framing(fit:.fill,zoom:1.5,x:a,y:b),slot);m.grades.set(q);x=try Shot(m,2)
        check([(1,641),(1078,641),(1,1278),(1078,1278)].allSatisfy{near(x.at($0.0,$0.1),leaf)},"brzegi pola")
    }
    // 4. Speed and colour of one pane stay in it.
    q=p;q.layers[1].clip.grade.saturation = -1;q.layers[1].clip.speed=0.5;q.layers[1].clip.speedEnd=0.9;q.layers[1].clip.end=q.layers[1].clip.start+2.5*0.7
    let c=try await Movie.make(q);x=try Shot(c,2)
    check(near(x.at(540,639),rust) && near(x.at(540,1280),sea) && abs(x.at(540,700).0-x.at(540,700).1)<0.03,"kolor przecieka")
    // 5. Blur and vignette stay inside.
    q=p;q.layers[1].clip.rush=1;q.layers[1].clip.rushEnd=1;q.layers[1].clip.blend=1;q.layers[1].clip.grade.vignette=1;q.layers[1].clip.grade.grain=0.3
    let b=try await Movie.make(q);x=try Shot(b,2)
    var clean=true
    for y in 0..<1920 where y<640 || y>=1280 {
        for k in stride(from:0,to:1080,by:37) {let i=(y*1080+k)*4;for c in 0..<3 where x.p[i+c] != s.p[i+c] {clean=false}}
    }
    check(clean && x.at(3,643).1<0.35 && x.at(400,960).1>0.45,"rozmycie lub winieta poza polem \(x.at(3,643))")
    print("OK • pola co do piksela, wejścia, kadr, kolor, rozmycie i winieta tylko w swoim polu")
    // 6. A whole overlay above and below, two layers in one pane.
    let whole=Layer(kind:.video,clip:Clip(path:films[0].path,start:0,end:3,muted:true),anchor:p.clips[0].id,at:0,limit:4)
    q=p;q.layers.append(whole);check(near(try Shot(try await Movie.make(q),2).at(100,300),grey),"przebitka nad podziałem")
    q=p;q.layers.insert(whole,at:0);let under=try await Movie.make(q);check(near(try Shot(under,2).at(100,300),rust) && (under.video.instructions as! [Step]).allSatisfy{$0.pictures.count<=3},"przebitka pod podziałem")
    q=p;var twice=q.layers[0];twice.id=UUID();twice.clip=Clip(path:films[3].path,start:0,end:3,muted:true);q.layers.append(twice)
    x=try Shot(try await Movie.make(q),2);check(near(x.at(100,300),sea) && near(x.at(100,900),leaf),"nowsza warstwa w polu")
    // The line and its colour.
    q=p;q.setLine(q.layers[0].id,8,true);check(q.layers.allSatisfy{$0.pane!.gap==8 && $0.pane!.white},"linia wspólna")
    x=try Shot(try await Movie.make(q),2);check(near(x.at(500,640),white,0.02) && near(x.at(500,643),white,0.02) && near(x.at(500,630),rust) && near(x.at(500,650),leaf),"biała linia \(x.at(500,640))")
    // 11. Both ways of drawing.
    q.layers[2].clip.grade.exposure=0.4;q.layers[0].clip.grade.vignette=0.4
    let d=try Shot(try await Movie.make(q),2).far(try Shot(try await Movie.make(q,cpu:true),2));check(d<=4,"Metal i CPU różnią się o \(d)")
    // Columns.
    q=base;q.format = .wide
    for k in 0..<2 {q.layers.append(Layer(kind:.video,clip:Clip(path:films[k+1].path,start:0,end:3,muted:true),anchor:q.clips[0].id,at:0,limit:4,pane:Pane(layout:.columns2,index:k)))}
    x=try Shot(try await Movie.make(q),1);check(near(x.at(959,5),rust) && near(x.at(960,1070),leaf),"kolumny")
    print("OK • przebitki i podział, linia, kolumny, Metal i CPU")
}
@MainActor private func testPaneEdits(_ dir:URL,_ base:Project,_ films:[Clip]) async throws {
    var p=base
    try p.split(films[1...3].map{($0,0,4)},.rows3,over:0)
    check(p.layers.count==3 && p.layers.allSatisfy{same($0.clip.length,3) && $0.clip.muted && $0.anchor==p.clips[0].id},"podział z okna")
    check(await fails{var x=p;try x.split(films[1...3].map{($0,0,4)},.rows3,over:0)},"drugi podział nad ujęciem");check(await fails{var x=base;try x.split(films[1...2].map{($0,0,4)},.rows3,over:0)},"zły podział")
    // 7. Framings of formats and layouts do not disturb one another.
    let id=p.layers[1].clip.id;var tall=Framing(fit:.fill,zoom:1.4,x:0.2);tall.y=0.7
    p.layers[1].clip.setFraming(tall,p.slot(id));let kept=p
    p.format = .wide;check(p.layers[1].clip.framing(p.slot(id))==Framing(fit:.fill),"kadr w 16:9");p.layers[1].clip.setFraming(Framing(fit:.whole),p.slot(id))
    p.format = .tall;check(p.layers[1].clip.framing(p.slot(id))==tall,"powrót do 9:16")
    try p.setPane(p.layers[1].id,nil);check(p.layers[1].clip.framing(p.slot(id))==Framing(),"kadr na cały ekran")
    // Edits of the clip below. Panes never run into the next clip.
    func inside(_ x:Project,_ what:String,_ count:Int) throws {
        try x.validate();check(x.layers.count==count,"\(what): warstw \(x.layers.count)")
        for l in x.layers {let c=x.clips.first{$0.id==l.anchor};check(c != nil && l.at>=0 && l.at+l.clip.length<=c!.length+0.002,what+": pole wychodzi")}
    }
    var x=kept;try x.cut(0,1,.split);try inside(x,"podział ujęcia",6)
    x=kept;try x.cut(0,1,.last);try inside(x,"skrócenie",3);x=kept;try x.cut(0,1,.first);try inside(x,"początek",3);check(same(x.layers[0].clip.start,1),"obraz pola")
    x=kept;try x.setSpeed(0,2,2);try inside(x,"przyspieszenie",3);x=kept;try x.trim(0,.end,by:-1);try inside(x,"krawędź",3)
    x=kept;x.removeClip(0);check(x.layers.isEmpty,"usunięcie ujęcia")
    x=kept;_=try x.setTempo(x.layers[0].id,.ramp(0.5,0.5));try inside(x,"wolniejsze pole",3);check(same(x.layers[0].clip.length,3) && same(x.layers[0].clip.span,1.5),"prędkość pola \(x.layers[0].clip)")
    // 9. Saving. An older format refuses, a project without panes is written as before.
    let url=dir.appendingPathComponent("podzial.lumora");try kept.save(url);let back=try Project.open(url)
    check(back.layers==kept.layers && back.version==9,"zapis podziału")
    var bad=kept;bad.layers[0].pane!.index=3;check(await fails{try bad.validate()},"zły numer pola")
    bad=kept;bad.layers[0].clip.frames["9:16|rows9"]=Framing();check(await fails{try bad.validate()},"zły układ w kadrze")
    let plain=String(decoding:try JSONEncoder().encode(base.stamped),as:UTF8.self);check(base.stamped.version==6 && !plain.contains("pane"),"projekt bez podziału")
    print("OK • kadry osobno dla formatu i układu, cięcia i prędkość ujęcia pod podziałem, zapis")
}
@MainActor private func testPaneProposals(_ base:Project,_ films:[Clip]) async throws {
    let w=Wall(base),a=Assistant(host:w);w.shared=Set(films.map{$0.path})
    func call(_ n:String,_ d:[String:Any]) async->[String:Any] {await a.call(n,d.merging(["wersja":Reach(w.project,w.range,shared:w.shared).revision]){x,_ in x})}
    func ask(_ l:[[String:Any]]) async->[String:Any] {w.got=nil;return await call("zaproponuj_zmiany",["tytul":"x","uzasadnienie":"y","zmiany":l])}
    let panes:[[String:Any]]=[["film":"F2","od":0.5,"kadr":["tryb":"wypelnij","powiekszenie":2,"srodek_x":0.75,"srodek_y":0.5]],["film":"F3","od":0,"wejscie":0.51,"korekcja":["nasycenie":-1]],["film":"F4","od":0,"wejscie":1,"predkosc":1.5]]
    func split(_ more:[String:Any]=[:])->[String:Any] {["typ":"podzial","element":"1","uklad":"3_rzedy","linia":4,"pola":panes].merging(more){$1}}
    var r=await ask([split()])
    guard let q=w.got else {check(false,"odmowa "+text(r));return}
    check(q.base==base && q.result.layers.count==3 && q.result.clips==base.clips && q.lines==["Ujęcie 1 • podział na 3 rzędy: F2 od 00:00, F3 od 00:00.510 z korekcją, F4 od 00:01 z prędkością 1,5×"],"opis \(q.lines)")
    check(q.shown[0].contains("„pole1.mov” od 00:00, „pole2.mov” od"),"nazwy dla użytkownika \(q.shown)")
    let l=q.result.layers;check(l.allSatisfy{same($0.at+$0.clip.length,3) && $0.clip.muted && $0.pane!.gap==4} && same(l[2].clip.span,3) && l[0].clip.start==0.5,"pola \(l.map{($0.at,$0.clip.span)})")
    let s=try Shot(try await Movie.make(q.result),2);check(near(s.at(540,319),white,0.1) && abs(s.at(100,900).0-s.at(100,900).1)<0.03 && near(s.at(100,1600),sea),"obraz propozycji \(s.at(540,319))")
    // Reading, frames and numbers of a pane.
    w.project=q.result
    let answer=text(await a.call("odczytaj_montaz",[:])),raw=(try JSONSerialization.jsonObject(with:Data(answer.utf8))) as? [String:Any] ?? [:]
    let one=(raw["elementy"] as? [[String:Any]])?.first{$0["element"] as? String=="P2"}
    check(one?["uklad"] as? String=="3_rzedy" && one?["pole"] as? Int==2 && one?["pod_ujeciem"] as? String=="1","odczyt \(one ?? [:])")
    r=await call("zmierz_obraz",["elementy":["P3"]]);check(text(r).contains("\"b\":0.7"),"pomiar pola "+text(r))
    r=await call("pokaz_klatki",["element":"1","czasy":[2.0]]);check(r["isError"] as? Bool==true,"zasłonięte ujęcie bez zlozona")
    r=await call("pokaz_klatki",["element":"1","czasy":[2.0],"zlozona":true]);check((r["content"] as? [[String:Any]])?.count==2,"złożona klatka "+text(r))
    r=await call("pokaz_klatki",["element":"P1","czasy":[1.0]])
    let d=((r["content"] as? [[String:Any]])?.last?["data"] as? String).flatMap{Data(base64Encoded:$0)}.flatMap{CIImage(data:$0)}
    check(d != nil && d!.extent.width>d!.extent.height*1.6,"klatka samego pola \(d?.extent ?? .zero)")
    // 10. Changes of panes, replacing, refusals.
    r=await ask([["typ":"predkosc","element":"P1","start":0.5,"koniec":0.5],["typ":"kadr","element":"P2","kadr":["tryb":"calosc"]],["typ":"kolor","element":"P3","korekcja":["nasycenie":-1]]])
    check(w.got?.result.layers[0].clip.speed==0.5 && w.got?.result.layers[1].clip.framing(q.result.slot(l[1].clip.id)).fit == .whole && w.got?.result.layers[2].clip.grade.saturation == -1,"zmiany pól "+text(r))
    r=await ask([["typ":"usun_podzial","element":"1"],split(["uklad":"2_rzedy","pola":Array(panes.prefix(2)),"linia":0])])
    check(w.got?.result.layers.count==2 && w.got?.result.layers.allSatisfy{$0.pane?.layout == .rows2}==true,"zamiana podziału "+text(r))
    func refused(_ what:String,_ list:[[String:Any]],_ words:String) async {let r=await ask(list);check(w.got==nil && text(r).contains(words),"nie odmówiono: \(what) "+text(r))}
    await refused("drugi podział",[split()],"jest już podział")
    await refused("odcinki pola",[["typ":"predkosc","element":"P1","odcinki":[["od":0,"do":1,"start":2,"koniec":2]]]],"nie dzieli")
    w.project=base
    await refused("liczba pól",[split(["uklad":"2_rzedy"])],"ma 2 pola")
    await refused("nieznany układ",[split(["uklad":"5_rzedow"])],"ma pola")
    await refused("za krótki film",[split(["pola":[["film":"F2","od":3],panes[1],panes[2]]])],"brakuje 2.00 s")
    await refused("razem z cięciem",[split(),["typ":"usun_fragment","element":"1","od":0,"do":1]],"cięcie")
    await refused("wejście za końcem",[split(["do":1.1])],"co najmniej 0,2")
    await refused("bez podziału",[["typ":"usun_podzial","element":"2"]],"nie ma podziału")
    w.shared=[films[1].path];await refused("niezaznaczony film",[split()],"nie jest zaznaczony");w.shared=Set(films.map{$0.path})
    var over=base;try over.addOverlay(films[1],from:0,to:1,at:0.5);w.project=over
    await refused("pełna przebitka",[split()],"cały kadr")
    w.project=base;w.range=1..<2;await refused("poza zakresem",[split()],"musi leżeć");w.range=nil
    print("OK • podział od asystenta, złożona klatka, zmiany pól, zamiana, odmowy")
}
