import Foundation
import AVFoundation

// Swapping, replacing, copying, history of proposals, colour versions, tapped rhythm.
@MainActor func testChanges(_ dir:URL) async throws {
    func clip(_ n:String,_ a:Double,_ b:Double)->Clip {Clip(path:"/tmp/\(n).mov",start:a,end:b)}
    var p = Project(clips:[clip("a",0,4),clip("b",2,4),clip("c",0,6)]);p.sources = [clip("a",0,10),clip("b",0,10),clip("c",0,10),clip("d",0,3)]
    let ids = p.clips.map{$0.id}
    // The middle half of a clip swaps, its edges belong to the gaps.
    check(p.heart(2)==0 && p.heart(0.5)==nil && p.heart(3.6)==nil && p.heart(5)==1 && p.heart(9,except:2)==nil && p.heart(-1)==nil && p.heart(99)==nil,"środek ujęcia")
    var s = p;s.clips[1].join = Join(kind:.black,length:0.4);s.layers = [Layer(kind:.audio,clip:clip("a",0,1),anchor:ids[0],at:0.5,limit:10)]
    s.swap(0,2)
    check(s.clips.map{$0.id}==[ids[2],ids[1],ids[0]] && s.clips[1].join != nil && same(s.origin(s.layers[0]),8.5) && same(s.length,12),"zamiana \(s.clips.map{$0.name})")
    var j = p;j.clips[1].join = Join(kind:.dissolve,length:0.4);j.swap(1,2);check(j.clips[1].join?.kind == .dissolve && j.clips[2].join==nil,"przejście zostaje na swoim miejscu")

    // Another film keeps length, speed, colour and framing.
    var r = p;r.clips[0].speed = 0.5;r.clips[0].speedEnd = 0.5;r.clips[0].grade.exposure = 0.7;r.clips[0].frames = ["9:16":Framing(zoom:2)];r.clips[0].trail = nil
    let t = Title(text:"Napis",pin:Pin(clip:ids[0],src:1));r.titles = [t]
    let long = r.clips[0].length
    check(try r.replace(0,with:r.library[2],from:3) && r.clips[0].id==ids[0] && r.clips[0].path=="/tmp/c.mov" && r.clips[0].start==3 && same(r.clips[0].length,long) && r.clips[0].grade.exposure==0.7 && r.clips[0].frames.count==1 && same(r.titles[0].pin.src,4),"podmiana")
    check(try r.replace(0,with:r.library[2],from:9) && r.clips[0].start==6 && r.clips[0].end==10,"początek cofnięty, żeby starczyło")
    check(try !r.replace(0,with:r.library[3],from:0) && same(r.clips[0].span,3),"krótszy film skraca ujęcie")
    var d = p;let sound = try d.detachSound(0);_ = try d.replace(0,with:d.library[1],from:0);check(!d.layers.contains{$0.id==sound} && !d.clips[0].muted,"dźwięk starego filmu znika")

    // Copies: order, layers over their clips, new identities.
    var c = p;_ = try c.addOverlay(c.library[1],from:0,to:1,at:7);let over = c.layers[0].id
    let some = c.copy([ids[2],ids[0]]);check(some.clips.map{$0.id}==[ids[0],ids[2]] && some.layers.count==0,"kopia bez przebitki")
    let more = c.copy([ids[0],ids[2],over]);check(more.count==3 && same(more.layers[0].at,5),"miejsce przebitki \(more.layers.map{$0.at})")
    let new = try c.paste(more,at:6);check(c.clips.count==5 && new.count==3 && c.clips[2].path=="/tmp/a.mov" && c.clips[3].path=="/tmp/c.mov" && same(c.origin(c.layers[1]),6+5) && Set(c.clips.map{$0.id}).count==5,"wklejenie \(c.origin(c.layers[1]))")
    let lone = c.copy([over]);_ = try c.paste(lone,at:1);check(c.layers.count==3 && same(c.origin(c.layers[2]),1) && c.layers[2].anchor==c.clips[0].id,"wklejona przebitka")
    c.remove(new);check(c.clips.map{$0.id}==ids && c.layers.count==2,"usunięcie wielu")
    print("OK • zamiana miejscami, podmiana filmu, kopiowanie i wklejanie wielu")

    // History: what was before, and colour alone brought back.
    var h = p;h.clips[2].grade.exposure = 0.2;h.clips[2].trail = Trail(from:0,width:0.1,height:0.1,times:[0,1],xs:[0.5,0.6],ys:[0.5,0.5],sizes:[1,1]);h.clips[2].frameFollows = true
    var after = h;after.clips[0].grade.temperature = 0.3;after.clips[2].grade.exposure = 0.9;after.clips[2].gradeEnd = after.clips[2].grade;after.clips[1].speed = 2;after.clips[1].speedEnd = 2
    var now = Project.remembering("Cieplej",["Ujęcie 1: temperatura"],h,after);let e = now.past[0]
    check(now.past.count==1 && Set(e.tinted)==[ids[0],ids[2]] && e.was.sources==nil && e.was.clips[2].trail==nil && now.before(e).clips==h.clips && now.clips==after.clips,"zapis historii")
    // Later cuts stay when the colour goes back.
    try now.cut(2,now.offset(2)+3,.split);now.clips.swapAt(0,1);let was = now
    var back = now;let n = back.uncolour(e)
    check(n==3 && back.clips.map{$0.id}==was.clips.map{$0.id} && back.clips[1].grade==Grade() && back.clips[0].speed==2 && back.clips[2].grade.exposure==0.2 && back.clips[3].grade.exposure==0.2 && back.clips[3].gradeEnd==nil && same(back.length,was.length),"kolor sprzed zmiany \(n)")
    var many = h;for _ in 0..<40 {many = Project.remembering("x",[],many,many)};check(many.past.count==Past.most && many.past.allSatisfy{$0.was.past.isEmpty},"historia nie rośnie bez końca")
    let u = dir.appendingPathComponent("h.lumora");try now.save(u);let read = try Project.open(u)
    check(read.version==11 && read.past==now.past && read.clips==now.clips,"historia po ponownym otwarciu");check(now.sameCuts({var x = now;x.past = [];return x}()),"historia nie buduje filmu od nowa")

    // Colour versions.
    var v = p.clips[0];v.grade.temperature = 0.4;try v.keepLook("Ciepła");v.grade = Grade();v.grade.contrast = 0.3;try v.keepLook("Filmowa");check(v.version==1 && v.looks.count==2,"wersje")
    v.wear(0);check(v.grade.temperature==0.4 && v.version==0 && v.looks.count==2,"przełączenie");v.grade.exposure = 1;check(v.version==nil,"zmieniony kolor");v.wear(1)
    check(v.looks.count==3 && v.looks[2].name=="Poprzednia" && v.looks[2].from.exposure==1 && v.grade.contrast==0.3,"niezapisany kolor nie ginie");v.grade.shadows = 0.1;try v.keepLook("ciepła");check(v.looks.count==3 && v.version==0,"ta sama nazwa zastępuje")
    check(await fails{try v.keepLook("  ")},"pusta nazwa");for k in 0..<9 {try v.keepLook("w\(k)")};check(await fails{try v.keepLook("za dużo")},"granica wersji")
    var w = p;w.clips[0] = v;check(w.stamped.version==11 && w.sameCuts(p),"format wersji koloru");try w.validate();w.clips[0].looks[0].name = "";check(await fails{try w.validate()},"zła wersja")
    print("OK • historia zmian AI, przywrócony sam kolor po cięciach, wersje koloru ujęcia")

    // Tapped beats belong to the song, so they go with it.
    var m = p;m.music = [clip("piosenka",0,60)];let song = try m.addMusic(m.music[0],at:0);m.layers[0].clip.start = 10
    for k in 0..<12 {m.tap(1+Double(k)*0.5+(k%2==0 ? 0.02:-0.02),strong:k%4==0)};m.tap(1.05,strong:false)
    check(m.taps.count==12 && m.taps[0].path==m.music[0].path && same(m.taps[0].t,11.02) && m.tapped.count==12 && m.tapped[0].strong && !m.tapped[1].strong,"wystukane uderzenia \(m.taps.count)")
    let bpm = m.evenTaps();check(bpm.map{same($0,120,1)}==true && zip(m.taps,m.taps.dropFirst()).allSatisfy{same($1.t-$0.t,0.5,0.005)},"wyrównanie \(bpm ?? 0)")
    m.layers[0].at = 2;check(same(m.tapped[0].t,m.taps[0].t-10+2) && m.marks([:]).count==m.tapped.count,"uderzenia idą za piosenką");m.layers[0].at = 0
    check(m.songStart==nil,"zwykła muzyka");m.layers[0].guide = true;check(m.songStart==10 && m.stamped.version==11,"początek do Instagrama");m.layers.removeAll{$0.id==song}
    m.taps = [];m.tap(3,strong:true);check(m.taps[0].path==nil && m.tapped==[Project.Mark(t:3,strong:true)],"stukanie bez pliku");m.taps.append(Tap(t:-1));check(await fails{try m.validate()},"zły czas uderzenia")
    check(Tap.even([0,0.31,1.4,1.52,2.9,3.0,4.7].map{Tap(t:$0)})==nil,"nierówne stukanie nie udaje tempa")
    let gapped = Tap.even([0,0.5,1.01,2.5,3,3.49].map{Tap(t:$0)});check(gapped.map{same($0.bpm,120,1) && $0.taps.count==6}==true,"przerwa w stukaniu")
    let metro = Metro(bpm:90,from:0.5,bar:3);let b = metro.beats(10);check(same(b[0].t,0.5) && b[0].strong && !b[1].strong && b[3].strong && same(b[1].t-b[0].t,60/90.0) && b.last!.t<10,"metronom \(b.prefix(4))")
    check(Metro(bpm:120,from:1.1).beats(4).first.map{same($0.t,0.1)}==true && !Metro(bpm:10).valid,"uderzenia przed początkiem")
    print("OK • rytm: stukanie do piosenki i bez niej, wyrównanie do tempa, metronom, sekunda dla Instagrama")

    // A preview begins at the clip the change is about.
    let film = Project(clips:[clip("a",0,4),clip("b",2,4),clip("c",0,6)]);var x = film
    check(film.firstChange(since:film)==0,"bez zmian")
    x.clips[2].grade.exposure = 0.3;check(same(x.firstChange(since:film),6),"trzecie ujęcie \(x.firstChange(since:film))")
    x.clips[1].speed = 2;x.clips[1].speedEnd = 2;check(same(x.firstChange(since:film),4),"pierwsze ze zmienionych")
    x.clips[0].grade.exposure = 0.3;check(x.firstChange(since:film)==0,"cały film od początku")
    x = film;x.format = .tall;x.clips[2].muted = true;check(x.firstChange(since:film)==0,"format to cały film")
    x = film;x.clips.remove(at:1);check(same(x.firstChange(since:film),4),"usunięte ujęcie")
    x = film;x.clips.swapAt(1,2);check(same(x.firstChange(since:film),4),"kolejność")
    x = film;x.clips.append(clip("d",0,2));check(same(x.firstChange(since:film),12),"nowe na końcu")
    x = film;x.layers = [Layer(kind:.video,clip:clip("d",0,1),anchor:film.clips[2].id,at:1,limit:3)];check(same(x.firstChange(since:film),7) && same(film.firstChange(since:x),7),"przebitka dodana i usunięta")
    x.clips[1].volume = 0.5;check(same(x.firstChange(since:film),4),"ujęcie przed przebitką")
    x = film;x.titles = [Title(text:"Napis",pin:Pin(clip:film.clips[1].id,src:3))];check(same(x.firstChange(since:film),5),"napis")
    x = film;x.clips[0].end = 3.99;x.clips[2].muted = true;var y = film;y.clips[0].end = 3.99;let edge = x.firstChange(since:y);check(edge>=5.99 && edge<5.99+1/30.0+0.0001,"pierwsza klatka ujęcia \(edge)")
    print("OK • podgląd zaczyna się od zmienionego ujęcia")

    // Settings of a new montage.
    var f = Project();f.four = true;f.suit = true;check(f.stamped.version==11 && Project().stamped.version<=2,"ustawienia projektu")
    let moving = Clip(path:"/tmp/a.mov",start:0,end:4,frames:["16:9":Framing(zoom:1)],ends:["16:9":Framing(zoom:4,x:1)])
    check(same(moving.framing("16:9",at:0.5).zoom,2) && same(moving.framing("16:9",at:0.5).x,0.75) && moving.framing("9:16",at:0.5)==Framing(),"ruch kadru")
    let halves = [moving.part(0,2),moving.part(2,4)];check(same(halves[0].framing("16:9",at:1).zoom,2) && same(halves[1].framing("16:9",at:0).zoom,2) && same(halves[1].framing("16:9",at:0.5).zoom,moving.framing("16:9",at:0.75).zoom),"ruch kadru po cięciu")
    print("OK • format 11, ustawienia nowego projektu, ruch kadru dzielony razem z ujęciem")
}
