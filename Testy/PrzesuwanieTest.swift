import Foundation
import AVFoundation

// Another part of the recording in the same place, a cut that moves, speed curves, sharpening and a fragment of the film.
func testSlide(_ dir:URL) async throws {
    let u=dir.appendingPathComponent("licznik.mov"),frames=300
    // Brightness tells which second is seen.
    try await Lab.film(u,times:Lab.even(frames,2000,60000),end:time(10),hz:{_ in 440},color:{i in let v=0.1+0.8*Double(i)/300;return (v,v,v)})
    let film=try await Movie.probe(u)
    func second(_ m:Movie,_ t:Double) throws->Double {(try Lab.look(m,t).0-0.1)/0.8*10}
    var p=Project();p.addSource(film);try p.appendExcerpt(film,from:2,to:4);try p.appendExcerpt(film,from:5,to:7)
    p.titles=[Title(text:"a",pin:Pin(clip:p.clips[0].id,src:3))];let sound=try p.detachSound(0),plain=p

    // 1. Slip: the place and the length stay, the content moves.
    try p.slide(p.clips[0].id,by:1.5)
    check(same(p.clips[0].start,3.5) && same(p.clips[0].end,5.5) && same(p.length,plain.length) && same(p.moment(p.titles[0].pin)!,1) && same(p.layers.first{$0.id==sound}!.clip.start,3.5),"przesunięcie zawartości")
    let slid=try second(try await Movie.make(p),1);check(abs(slid-4.5)<0.15,"obraz po przesunięciu \(slid)")
    try p.slide(p.clips[0].id,by:99);check(same(p.clips[0].end,film.end),"koniec nagrania");try p.slide(p.clips[0].id,by:-99);check(same(p.clips[0].start,film.start) && same(p.clips[0].length,2),"początek nagrania")
    let over=try p.addOverlay(film,from:1,to:2,at:0.5);try p.slide(over,by:3);check(same(p.layers.first{$0.id==over}!.clip.start,4) && same(p.origin(p.layers.first{$0.id==over}!),0.5),"zawartość przebitki")

    // The blade cuts the very piece it was put on, a clip that is not chosen and a layer too. The film keeps its length.
    do {
        var q=plain;try q.slice(q.clips[1].id,layer:false,2.5);check(q.clips.count==3 && same(q.length,4) && same(q.clips[1].length,0.5) && same(q.clips[2].start,5.5) && q.clips[1].id==plain.clips[1].id,"żyletka na ujęciu")
        try q.slice(sound,layer:true,0.8);let two=q.layers.filter{$0.kind == .audio};check(two.count==2 && same(two[0].clip.length,0.8) && same(q.origin(two[1]),0.8) && q.clips.count==3,"żyletka na dźwięku")
        let was=q;check(await fails{var n=was;try n.slice(was.clips[0].id,layer:false,0.02)},"żyletka przy brzegu");check(await fails{var n=was;try n.slice(was.clips[0].id,layer:false,3.5)},"żyletka poza ujęciem")
    }
    // The scale of the timeline: a single clip shrinks to a square, the slider goes there and back.
    for (n,w) in [(1,1300.0),(3,1300),(26,1300),(0,500)] {
        let z=Zoom.least(n,62,w);check(z<=0.25 && Zoom.at(0,z)==z && same(Zoom.at(1,z),20) && Zoom.at(Zoom.place(1,z),z)==1,"skala osi \(n) \(w)")
        for k in stride(from:z*1.01,to:20,by:0.37) where abs(Zoom.place(k,z)-Zoom.place(1,z))>0.021 {check(same(Zoom.at(Zoom.place(k,z),z),k,0.001),"suwak osi \(k)")}
    }
    check(same(Zoom.least(1,62,1300)*1300,62),"jedno ujęcie jako kwadracik")

    // 2. Roll: the film stays as long as it was.
    p=plain;try p.roll(1,by:0.8);check(same(p.clips[0].end,4.8) && same(p.clips[1].start,5.8) && same(p.length,4),"przesunięcie cięcia")
    try p.roll(1,by:-1.2);check(same(p.clips[0].end,3.6) && same(p.clips[1].start,4.6) && same(p.length,4),"w drugą stronę")
    try p.roll(1,by:99);check(p.clips[1].length>=0.099 && same(p.length,4,0.002),"granica \(p.clips[1].length)")
    p=plain;p.clips[0].steadyPace(1,3);p.clips[1].steadyPace(2,0.5);let long=p.length;for d in [0.3,-0.5,0.2] {try p.roll(1,by:d);check(same(p.length,long,0.02),"cięcie przy zmiennej prędkości \(p.length) \(long)")}

    // 3. Trimming to the playhead, of a layer too.
    p=plain;let l=try p.addOverlay(film,from:0,to:2,at:0.5);try p.cutLayer(l,1,.first);var x=p.layers.first{$0.id==l}!;check(same(x.clip.start,0.5) && same(p.origin(x),1),"przycięcie początku")
    try p.cutLayer(l,2,.last);x=p.layers.first{$0.id==l}!;check(same(x.clip.length,1),"przycięcie końca");try p.cutLayer(l,1.5,.split);check(p.layers.filter{$0.kind == .video}.map{$0.clip.length}.allSatisfy{same($0,0.5)} && p.layers.filter{$0.kind == .video}.count==2,"podział przebitki")
    check(await fails{var q=p;try q.cutLayer(l,3.9,.split)},"poza klipem")
    print("OK • zawartość ujęcia, miejsce cięcia, przycinanie do głowicy")

    // 4. Speed curves: time and source agree, picture and sound follow.
    for r in Pace.ready {
        var c=film;c.start=1;c.end=9;c.setPace(r.pace);check(r.pace.valid && c.knotsValid && Pace.word(c)==r.word,"gotowa krzywa \(r.word)")
        var t=0.0;while t<c.length {check(same(c.moment(of:c.source(at:t)),t,0.002),"czas \(t)");t+=0.05};check(same(c.source(at:c.length),9,0.001),"koniec")
        let a=c.part(1,c.length-0.5);for k in 0...20 {let t=a.length*Double(k)/20;check(same(a.source(at:t),c.source(at:1+t),0.02),"część krzywej \(r.word) \(t) \(a.source(at:t)) \(c.source(at:1+t))")}
    }
    p=Project();p.addSource(film);try p.appendExcerpt(film,from:1,to:9);let own=try p.detachSound(0);try p.setPace(0,Pace.ready[0].pace)
    check(p.clips[0].knots==p.layers.first{$0.id==own}!.clip.knots && !p.clips[0].knots.isEmpty,"dźwięk razem z krzywą")
    let m=try await Movie.make(p);for t in stride(from:0.2,to:p.length-0.2,by:0.35) {let v=try second(m,t),w=p.clips[0].source(at:t);check(abs(v-w)<0.22,"krzywa w obrazie \(t): \(v) \(w)")}
    check(same(m.asset.duration.seconds,p.length,0.03) ,"długość krzywej");let tone=Lab.level(try await Lab.hear(m),0.5,1);check(tone>100,"dźwięk krzywej")
    p.clips[0].knots[0].speed=99;check(await fails{try p.validate()},"zła krzywa")
    try p.setSpeed(0,1,1);check(!p.clips[0].curved && p.layers.allSatisfy{$0.clip.knots.isEmpty} && p.stamped.version<16,"stara wersja pliku bez nowości")
    print("OK • krzywa prędkości: gotowe kształty, czas, obraz, dźwięk")

    // 5. Only a fragment is exported, with whole frames and its own loudness.
    p=plain;let whole=try await Movie.make(p),out=dir.appendingPathComponent("czesc.mp4");try await whole.export(out,protecting:[u.path],part:1.0..<2.5)
    let back=try await Movie.probe(out);check(same(back.length,1.5,0.04),"długość fragmentu \(back.length)")
    let piece=try await Movie.make(Project(clips:[back]));let first=try second(piece,0.05),last=try second(piece,1.4);check(abs(first-3.05)<0.25 && abs(last-5.4)<0.25,"obraz fragmentu \(first) \(last)")
    let heard=Lab.level(try await Lab.hear(piece),0.2,1.3);check(heard>100,"dźwięk fragmentu \(heard)");check(await fails{try await whole.export(out,protecting:[],part:1..<1.01)},"za krótki fragment")

    // 6. Sharpening raises an edge and leaves flat places.
    let e=dir.appendingPathComponent("krawedz.mov");try await Lab.film(e,times:Lab.even(10,2000,60000),end:time(10.0/30),size:(640,360),color:{_ in (0,0,0)},pixel:{x,_ in let v=x<320 ? 0.3:0.7;return (v,v,v)})
    var s=Project(clips:[try await Movie.probe(e)]);let soft=try await Movie.make(s);let a=[try Lab.look(soft,0.1,x:0.4985).0,try Lab.look(soft,0.1,x:0.5015).0,try Lab.look(soft,0.1,x:0.2).0]
    s.clips[0].grade.sharp=1;soft.grades.set(s);let b=[try Lab.look(soft,0.1,x:0.4985).0,try Lab.look(soft,0.1,x:0.5015).0,try Lab.look(soft,0.1,x:0.2).0]
    check(b[0]<a[0]-0.004 && b[1]>a[1]+0.004 && same(a[2],b[2],0.01) && s.clips[0].grade != Grade(),"wyostrzenie \(a) \(b)");s.clips[0].grade.sharp=2;check(await fails{try s.validate()},"za duże wyostrzenie")
    print("OK • eksport fragmentu i wyostrzenie")
}
// A song made as long as the film.
func testRefit(_ dir:URL) async throws {
    // 120 a minute, sections of 16 beats with different chords: A B A B C B A.
    let step=0.5,order=[0,1,0,1,2,1,0],n=order.count*16,long=Double(n)*step+0.5;var t=Tune(long)
    for i in 0..<n {
        let x=0.25+Double(i)*step,s=order[i/16];if i%4==0 {t.kick(x)} else if i%2==0 {t.snare(x)};t.hat(x,0.3)
        let f=[220.0,330,494][s]*[1,1.25,1.5,1.25][i%4];t.add(x,0.45){z in 0.2*sin(2 * .pi*f*z)*exp(-z*3)+0.05*sin(2 * .pi*f*4*z)}
    }
    let u=dir.appendingPathComponent("piosenka.wav");try t.write(u);let c=try await Rhythm.shared.curves(u.path),f=Beats.find(c,from:0,to:long)
    check(f.reason==nil && abs(f.tempo-120)<1,"tempo utworu");let clock0=Date()
    for want in [20.0,33.3,45,80] {
        let r=try Refit.plan(c,f,from:0,to:long,long:want)
        check(abs(r.length-want)<step*2+0.05 && r.pieces.first!.from==0 && same(r.pieces.last!.to,long) && r.pieces.first!.to>4 && r.pieces.last!.to-r.pieces.last!.from>3.5,"długość \(want): \(r.length) \(r.pieces)")
        for (a,b) in zip(r.pieces,r.pieces.dropFirst()) {
            let i=(a.to-0.25)/step,j=(b.from-0.25)/step;check(abs(i-i.rounded())<0.09 && abs(j-j.rounded())<0.09 && (Int(i.rounded())-Int(j.rounded()))%4==0,"cięcie na uderzeniu w tym samym miejscu taktu \(i) \(j)")
        }
        check(r.rough<0.75 && r.pieces.count<=6,"podobne miejsca \(want): \(r.rough) \(r.pieces.count)")
    }
    check(-clock0.timeIntervalSinceNow<20,"czas liczenia");check(try Refit.plan(c,f,from:0,to:long,long:long).pieces.count==1,"już pasuje")
    check(await fails{_=try Refit.plan(c,f,from:0,to:long,long:4)},"za krótko");check(await fails{_=try Refit.plan(c,Beats.Found.none("cisza"),from:0,to:long,long:20)},"odmowy")

    let v=dir.appendingPathComponent("film.mov");try await Lab.film(v,times:Lab.even(100,20000,60000),end:time(100.0/3),size:(160,90),color:{_ in (0.4,0.4,0.4)})
    let film=try await Movie.probe(v),song=try await Movie.probeSound(u);var p=Project();p.addSource(film);try p.appendExcerpt(film,from:0,to:30);p.music=[song]
    let id=try p.addMusic(song,at:2);p.layers[0].clip.volume=0.6;p.layers[0].duck=0.5;p.layers[0].clip.fadeOut=1
    let ask=try p.refitting(id);check(ask.path==u.path && same(ask.from,0) && same(ask.to,long,0.05) && same(ask.long,28),"czego potrzeba \(ask)")
    try p.refit(id,try await Refit.plan(ask.path,from:ask.from,to:ask.to,long:ask.long))
    let all=p.tune(id);check(all.count>1 && all.count==p.layers.count && all.allSatisfy{$0.clip.volume==0.6 && $0.duck==0.5} && all.last!.clip.fadeOut>=0.99,"kawałki na osi")
    let end=all.last!.at+all.last!.clip.length;check(abs(end-30)<step*2+0.05 && end<=30.02,"koniec z filmem \(end)")
    // No gap and no jump in loudness at the joints.
    let s=try await Lab.hear(try await Movie.make(p));for l in all.dropFirst() {let q=l.at+Refit.blend/2;check(Lab.level(s,q-0.4,q+0.1)>200,"przerwa w muzyce \(q)")}
    p.clips[0].end=20;let again=try p.refitting(id);check(same(again.long,18) && same(again.from,0) && same(again.to,long,0.05),"jeszcze raz");try p.refit(id,try await Refit.plan(again.path,from:again.from,to:again.to,long:again.long))
    let last=p.tune(id).last!;check(abs(last.at+last.clip.length-20)<step*2+0.05 && p.layers.count==p.tune(id).count,"krótszy film")
    print("OK • muzyka na długość filmu: krócej, dłużej, na uderzeniach, początek i koniec zostają")
}
