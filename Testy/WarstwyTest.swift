import Foundation
import AVFoundation
import CoreImage

private func near(_ c:RGB,_ w:RGB,_ e:Double=0.05)->Bool {max(abs(c.0-w.0),abs(c.1-w.1),abs(c.2-w.2))<e}
private let rust:RGB=(0.75,0.15,0.15),leaf:RGB=(0.15,0.6,0.15),sea:RGB=(0.15,0.2,0.75),grey:RGB=(0.5,0.5,0.5)
// Pictures over one another, their place, rows of the timeline, locks and switches.
func testLayers(_ dir:URL) async throws {
    var films:[Clip]=[]
    for (k,c) in [grey,rust,leaf,sea].enumerated() {
        let u=dir.appendingPathComponent("warstwa\(k).mov")
        // The left half is a little lighter, so mirroring and turning can be seen.
        try await Lab.film(u,times:Lab.even(40,6000,60000),end:time(4),size:(320,180),hz:{_ in 440},color:{_ in c},pixel:k==1 ? {x,y in x<160 ? rust:(0.95,0.8,0.15)}:nil)
        films.append(try await Movie.probe(u))
    }
    var p=Project();for f in films {p.addSource(f)}
    try p.appendExcerpt(films[0],from:0,to:2);try p.appendExcerpt(films[0],from:2,to:4)
    let plain=p,one=try p.addOverlay(films[1],from:0,to:2,at:0),two=try p.addOverlay(films[2],from:0,to:2,at:0)
    let slot=Slot(format:.wide)
    func clip(_ id:UUID,_ q:Project)->Int {q.layers.firstIndex{$0.id==id}!}
    func at(_ m:Movie,_ x:Double,_ y:Double,_ t:Double=1)->RGB {(try? Lab.look(m,t,x:x,y:y)) ?? (-1,-1,-1)}

    // 1. A placed picture shows what lies below it, two of them over the main clip.
    p.layers[clip(two,p)].clip.setPlacing(Placing(x:-0.25,y:-0.25,scale:0.5),slot)
    p.layers[clip(one,p)].clip.setPlacing(Placing(x:0.25,y:0.25,scale:0.5),slot)
    var m=try await Movie.make(p)
    check(near(at(m,0.25,0.25),leaf) && near(at(m,0.55,0.75),rust) && near(at(m,0.75,0.25),grey) && near(at(m,0.25,0.75),grey),"trzy filmy naraz")
    check(near(at(m,0.498,0.498),leaf) && near(at(m,0.502,0.502),rust,0.08),"krawędzie")
    let plan=(m.video.instructions as! [Step])[0].pictures.count;check(plan==3,"obrazy \(plan)")
    // Without placing the top one covers all, and nothing below is decoded.
    var q=p;q.layers[clip(two,q)].clip.spots=[:];m=try await Movie.make(q);check((m.video.instructions as! [Step])[0].pictures.count==1 && near(at(m,0.9,0.9),leaf),"cały kadr zasłania")
    check(!q.sameCuts(p),"odsłonięcie buduje film od nowa")
    var r=p;r.layers[0].clip.spots["16:9"]!.x=0.1;check(r.sameCuts(p) && r != p,"samo przesunięcie nie buduje")

    // 2. Turn, mirror and see-through.
    q=plain;_=try q.addOverlay(films[1],from:0,to:2,at:0);q.layers[0].clip.setPlacing(Placing(scale:0.5,turn:90),slot)
    m=try await Movie.make(q)
    // Clockwise: the left side goes up.
    check(near(at(m,0.5,0.2),rust) && near(at(m,0.5,0.8),(0.95,0.8,0.15)) && near(at(m,0.3,0.5),grey),"obrót \(at(m,0.5,0.2)) \(at(m,0.5,0.8))")
    q.layers[0].clip.setPlacing(Placing(scale:0.5,mirror:true),slot);m.grades.set(q);check(near(at(m,0.65,0.5),rust) && near(at(m,0.35,0.5),(0.95,0.8,0.15)),"odbicie")
    q.layers[0].clip.setPlacing(Placing(opacity:0.5),slot);m.grades.set(q);let half=at(m,0.2,0.5);check(near(half,(0.625,0.325,0.325),0.03),"przezroczystość \(half)")
    q.layers[0].clip.setPlacing(Placing(x:0.5,scale:2),slot);m.grades.set(q);check(near(at(m,0.9,0.5),rust) && near(at(m,0.02,0.5),rust),"powiększenie")
    m.grades.flat=q.layers[0].clip.id;check(near(at(m,0.9,0.5),(0.95,0.8,0.15)) && near(at(m,0.1,0.5),rust),"narzędzia widzą nagranie w całości");m.grades.flat=nil
    let c=Placing(x:0.1,y:-0.2,scale:0.5,turn:90).point(0,0.5,CGSize(width:1920,height:1080));check(same(c.x,1920*0.6,0.01) && same(c.y,1080*0.3-480,0.01),"punkt \(c)")
    for k in Placing.Corner.allCases {let s=Placing.corner(k,slot.size),a=s.point(0,0,slot.size),b=s.point(1,1,slot.size);check(a.x>10 && a.y>10 && b.x<1910 && b.y<1070 && s.valid,"róg \(k)")}
    check(Placing.settled(88)==90 && Placing.settled(181)==180 && Placing.settled(-361)==0 && Placing.settled(45)==45,"kąt prosty")

    // 3. The main clip too, over black, also inside a transition. Metal and the processor agree.
    q=plain;q.clips[0].setPlacing(Placing(scale:0.5),slot);q.clips[1].join=Join(kind:.dissolve,length:1);m=try await Movie.make(q)
    check(near(at(m,0.1,0.1),(0,0,0)) && near(at(m,0.5,0.5),grey) && near(at(m,0.1,0.1,2),(0.25,0.25,0.25),0.06),"ujęcie główne \(at(m,0.1,0.1,2))")
    q=p;q.layers[0].clip.spots["16:9"]!.turn=20;q.layers[1].clip.spots["16:9"]!.opacity=0.6
    let a=try await Movie.make(q),b=try await Movie.make(q,cpu:true)
    for (x,y) in [(0.25,0.25),(0.75,0.75),(0.6,0.62),(0.9,0.1)] {check(near(at(a,x,y),at(b,x,y),0.03),"Metal i procesor \(x) \(y)")}
    // In a pane it stays inside.
    q=plain;try q.split([(films[1],0,4),(films[2],0,4)],.columns2,over:0);let left=q.layers[0].clip.id;q.layers[0].clip.setPlacing(Placing(x:0.5,scale:0.5),q.slot(left));m=try await Movie.make(q)
    check(near(at(m,0.1,0.5),grey) && near(at(m,0.45,0.5),rust) && near(at(m,0.51,0.5),leaf),"pole podziału")
    print("OK • filmy jeden nad drugim, wielkość, obrót, odbicie, przezroczystość, przenikanie, Metal i procesor")

}
func testRows(_ dir:URL) async throws {
    var films:[Clip]=[]
    for (k,c) in [grey,rust,leaf,sea].enumerated() {
        let u=dir.appendingPathComponent("warstwa\(k).mov")
        // The left half is a little lighter, so mirroring and turning can be seen.
        try await Lab.film(u,times:Lab.even(40,6000,60000),end:time(4),size:(320,180),hz:{_ in 440},color:{_ in c},pixel:k==1 ? {x,y in x<160 ? rust:(0.95,0.8,0.15)}:nil)
        films.append(try await Movie.probe(u))
    }
    var p=Project();for f in films {p.addSource(f)}
    try p.appendExcerpt(films[0],from:0,to:2);try p.appendExcerpt(films[0],from:2,to:4)
    let plain=p,one=try p.addOverlay(films[1],from:0,to:2,at:0),two=try p.addOverlay(films[2],from:0,to:2,at:0)
    let slot=Slot(format:.wide)
    func clip(_ id:UUID,_ q:Project)->Int {q.layers.firstIndex{$0.id==id}!}
    func at(_ m:Movie,_ x:Double,_ y:Double,_ t:Double=1)->RGB {(try? Lab.look(m,t,x:x,y:y)) ?? (-1,-1,-1)}

    p.layers[clip(two,p)].clip.setPlacing(Placing(x:-0.25,y:-0.25,scale:0.5),slot)
    p.layers[clip(one,p)].clip.setPlacing(Placing(x:0.25,y:0.25,scale:0.5),slot)
    var m=try await Movie.make(p),q=p
    // 4. Rows: what covers lies higher, changing rows changes the picture.
    check(p.rows(.video)==[one:0,two:1],"wiersze")
    q=p;q.layers[0].clip.spots=[:];q.layers[1].clip.spots=[:];try q.shift(one,up:true);check(q.rows(.video)==[one:1,two:0] && q.layers.map{$0.id}==[two,one] ,"wyżej");m=try await Movie.make(q);check(near(at(m,0.2,0.5),rust),"wyższy zasłania")
    try q.shift(one,up:false);check(q.rows(.video)==[one:0,two:1],"niżej");try q.shift(one,up:false);check(q.rows(.video)==[one:0,two:1],"najniżej")
    let three=try q.addOverlay(films[3],from:0,to:1,at:2.5);check(q.rows(.video)[three]==0,"wolne miejsce w wierszu")
    try q.place(three,row:1);check(q.rows(.video)==[one:0,two:1,three:1],"wspólny wiersz");try q.place(three,row:5);check(q.rows(.video)[three]==2,"nowy wiersz na górze")
    try q.place(three,row:0,between:true);check(q.rows(.video)==[three:0,one:1,two:2],"nowy wiersz pod spodem \(q.rows(.video).values)")
    // Dragged over another one in the same row: the later covers and lies higher.
    q=p;q.pinRows();try q.moveLayer(two,to:2.5);try q.place(two,row:0);try q.moveLayer(two,to:1);check(q.rows(.video)==[one:0,two:1],"zderzenie")

    // 5. From the main track up and back.
    q=plain;q.titles=[Title(text:"Tekst",pin:Pin(clip:q.clips[1].id,src:3))];let sound=try q.detachSound(1),up=try q.lift(1,to:0.5)
    check(q.clips.count==1 && q.layers.first{$0.id==up}!.kind == .video && same(q.origin(q.layers.first{$0.id==up}!),0.5) && same(q.origin(q.layers.first{$0.id==sound}!),0.5) && q.titles.count==1 && same(q.moment(q.titles[0].pin)!,1.5,0.01),"na przebitkę \(q.titles.count)")
    let last=q;check(await fails{var x=last;_=try x.lift(0,to:0)},"ostatnie ujęcie zostaje")
    let back=try q.lower(up,at:1);check(q.clips.count==2 && q.clips[1].id==back && q.clips[1].path==plain.clips[1].path && same(q.clips[1].start,2) && same(q.length,4),"z powrotem")
    var w=plain;let muted=try w.addOverlay(films[1],from:0,to:1,at:0);_=try w.lower(muted,at:0);check(!w.clips[0].muted && same(w.length,5),"dźwięk ujęcia głównego")

    // 6. Hidden rows: neither seen nor heard, in the preview and in the film.
    q=p;q.set(.off,true,.video,row:1);check(q.layers.filter{$0.off}.map{$0.id}==[two],"oko wiersza");m=try await Movie.make(q);check(near(at(m,0.25,0.25),grey) && near(at(m,0.55,0.75),rust),"wyłączona przebitka")
    q.main.hidden=true;m=try await Movie.make(q);check(near(at(m,0.25,0.25),(0,0,0)) && near(at(m,0.55,0.75),rust) && near(at(m,0.5,0.5,3),(0,0,0)) && same(m.asset.duration.seconds,4,0.02),"wyłączony obraz główny")
    let out=dir.appendingPathComponent("ukryte.mov");try await m.export(out,protecting:[]);let made=try await Movie.make(Project(clips:[try await Movie.probe(out)]));check(near(at(made,0.25,0.25),(0,0,0),0.03) && near(at(made,0.6,0.75),rust,0.06),"eksport bez ukrytych")
    q=plain;let song=try q.addMusic(films[3],at:0);var loud=Lab.level(try await Lab.hear(try await Movie.make(q)),0.5,1.5)
    q.set(.off,true,.audio,row:0);let less=Lab.level(try await Lab.hear(try await Movie.make(q)),0.5,1.5);q.main.silent=true;check(q.layers.first{$0.id==song}!.off && less<loud*0.8 && less>100,"wyłączona muzyka \(loud) \(less)")
    check(try await Movie.make(q).asset.loadTracks(withMediaType:.audio).isEmpty,"wyciszona główna ścieżka");q.set(.off,false,.audio,row:0);loud=Lab.level(try await Lab.hear(try await Movie.make(q)),0.5,1.5);check(loud>100,"sama muzyka")

    // 7. Locks: an edit that touches a locked thing is noticed, others pass.
    q=p;q.set(.locked,true,.video,row:0);check(q.locked(one) && !q.locked(two),"kłódka wiersza")
    w=q;try w.moveLayer(two,to:1);check(!w.breaks(q),"inny wiersz");w=q;try w.moveLayer(one,to:1);check(w.breaks(q),"przesunięcie");w=q;w.layers.removeAll{$0.id==one};check(w.breaks(q),"usunięcie")
    w=q;w.layers[clip(one,w)].clip.grade.exposure=1;check(w.breaks(q),"kolor");w=q;w.set(.locked,false,.video,row:0);check(!w.breaks(q) && !w.locked(one),"odblokowanie")
    w=q;w.move(0,to:1);check(!w.breaks(q),"jedzie ze swoim ujęciem");try w.place(two,row:0);check(!w.breaks(q) && w.rows(.video)[one] != w.rows(.video)[two],"nic nie wchodzi do zablokowanego wiersza")
    w=q;_=try w.addOverlay(films[3],from:0,to:1,at:2.5);check(w.rows(.video)[w.layers.last!.id] != w.rows(.video)[one],"nowa przebitka obok zablokowanej")
    w=plain;w.main.locked=true;q=w;try q.addOverlay(films[1],from:0,to:1,at:0);check(!q.breaks(w),"przebitka nad zablokowaną");try q.cut(0,1,.split);check(q.breaks(w),"cięcie zablokowanej")

    // 8. The file.
    q=p;q.main.silent=true;q.set(.locked,true,.audio,row:0);q.set(.locked,true,.video,row:1);check(q.stamped.version==16 && plain.stamped.version<16,"wersja");let f=dir.appendingPathComponent("w.lumora");try q.save(f);var o=try Project.open(f);o.version=q.version;check(o==q,"zapis i odczyt")
    q.layers[0].clip.spots["16:9"]!.scale=9;check(await fails{try q.validate()},"zły rozmiar")
    // Measured as recorded, wherever it lies.
    let reach=Reach(p,nil),seen=try await Probe.look(reach.items,reach,trial:[],samples:1,cpu:false);check(seen.filter{$0.item.kind == .przebitka}.count==2 && seen.allSatisfy{$0.look != nil} && abs(seen.first{$0.item.id==p.layers[clip(two,p)].clip.id}!.look!.g-0.6)<0.05 && abs(seen[0].look!.r-0.5)<0.05,"pomiar \(seen.map{$0.look?.r ?? -1})")
    print("OK • wiersze, z głównej ścieżki i z powrotem, oko, kłódka, plik i pomiary")
}
