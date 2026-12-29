import Foundation
import AVFoundation
import CoreImage
import simd

private func light(_ m:Movie,_ x:Double,_ y:Double,_ t:Double) throws->Double {let c = try Lab.look(m,t,x:x,y:y);return simd_dot(SIMD3(c.0,c.1,c.2),Grader.luma)}
// Near at the bottom, far at the top, in a scale of its own in every frame.
private final class Slope:DepthModel,@unchecked Sendable {
    var n:Float = 0
    func look(_ image:CIImage,_ size:CGSize) throws->(near:[Float],w:Int,h:Int) {n += 1;let k = 1+n.truncatingRemainder(dividingBy:3);return ((0..<96*54).map{Float($0/96)*k+n},96,54)}
}
extension DrawnScene {
    // As a film. turned: recorded with the phone upright.
    func film(_ u:URL,_ n:Int,fps:Int = 10,turned:Bool = false) async throws {
        var p:[UInt8] = [];let w = DrawnScene.w,h = DrawnScene.h
        try await Lab.film(u,times:Lab.even(n,Int64(6000/fps),6000),end:time(Double(n)/Double(fps)),size:(w,h),transform:turned ? CGAffineTransform(a:0,b:1,c:-1,d:0,tx:CGFloat(h),ty:0):.identity,color:{i in p = picture(Double(i)/Double(fps),i);return (0,0,0)},pixel:{x,y in let i = (y*w+x)*4;return (Double(p[i])/255,Double(p[i+1])/255,Double(p[i+2])/255)})
    }
}
// Objects, sky and distance as shapes of places: drawing, files, other clips, export.
@MainActor func testSought(_ dir:URL) async throws {
    let ball = DrawnScenes.things[0],film = dir.appendingPathComponent("pilka.mov"),n = 24;try await ball.film(film,n)
    let a = try await Movie.probe(film);var base = Project();base.addSource(a);try base.appendExcerpt(a,from:0,to:2.4);let plain = try await Movie.make(base)
    let folder = dir.appendingPathComponent("P"),store = FoundStore(folder:folder),smooth = SmoothStore(folder:folder);FoundShelf.shared.forget();DepthShelf.shared.keep(nil);DepthShelf.shared.folder = nil
    func at(_ t:Double)->(Double,Double) {((290+t*150)/960,(280+40*sin(t*3))/540)}
    // A place around an object nobody clicked does nothing and stops nothing.
    var m = Mask.fresh(.object);m.grade.exposure = -2.5;var p = base;p.clips[0].grade.add(m);try p.validate()
    check(p.stamped.version==24 && p.clips[0].quests.isEmpty && p.foundNeeds().isEmpty,"obiekt przed kliknięciem");check(base.stamped.version<24,"zwykły projekt bez nowego numeru")
    let waiting = try await Movie.make(p,fine:true,smooth:smooth);check(try abs(light(waiting,at(0.5).0,at(0.5).1,0.5)-light(plain,at(0.5).0,at(0.5).1,0.5))<0.01,"nic przed kliknięciem")
    let t0 = 1.2,q = Quest.object(t0,[.init(x:at(t0).0,y:at(t0).1)]);let was = p.seeking;p.clips[0].grade.masks[0].clicks = q.clicks;try p.validate()
    check(p.clips[0].quests==[q] && p.seeking != was,"kliknięcie do policzenia")
    let file = dir.appendingPathComponent("obiekt.lumora");try p.save(file);let back = try Project.open(file);check(back.version==24 && back.clips==p.clips,"zapis kliknięć")
    var bad = p;bad.clips[0].grade.masks[0].clicks = [];check(await fails{try bad.validate()},"pusta lista kliknięć")
    bad = p;bad.clips[0].grade.masks[0].first.band = DepthBand();check(await fails{try bad.validate()},"zakres głębi przy obiekcie")
    // The preview goes on at once, an export refuses.
    let early = try await Movie.make(p,preview:true,smooth:smooth);check(try abs(light(early,at(0.5).0,at(0.5).1,0.5)-light(plain,at(0.5).0,at(0.5).1,0.5))<0.01,"podgląd bez maski")
    check(await fails{_ = try await Movie.make(p,fine:true,smooth:smooth)},"eksport bez masek")
    try await FoundMaker.run(p.foundNeeds(),in:store);FoundShelf.shared.forget()
    for (name,movie) in [("podgląd",try await Movie.make(p,preview:true,smooth:smooth)),("procesor",try await Movie.make(p,preview:true,cpu:true,smooth:smooth)),("film",try await Movie.make(p,fine:true,smooth:smooth))] {
        for t in [0.05,0.75,1.25,2.25] {
            let r = Double(Int(t*10))/10,(x,y) = at(r),i = try light(movie,x,y,t),i0 = try light(plain,x,y,t),o = try light(movie,x+0.12,y,t),o0 = try light(plain,x+0.12,y,t)
            check(i<i0*0.6 && abs(o-o0)<0.02,"obiekt, \(name), \(t): \(i) z \(i0), obok \(o) z \(o0)")
        }
    }
    let sent = dir.appendingPathComponent("wynik.mov");try await Movie.make(p,fine:true,smooth:smooth).export(sent,protecting:Array(p.paths));let done = try Lab.look(AVURLAsset(url:sent),0.75,x:at(0.7).0,y:at(0.7).1)
    check(done.0<0.55,"obiekt w eksporcie \(done)")
    // The same colour at both ends of a changing one, and points in time.
    var c = p.clips[0];c.gradeEnd = c.grade;c.gradeEnd!.masks[0].grade.exposure = 0;check(c.gradeEnd!.matches(c.grade),"oba końce");var g = c.grade;g.masks[0].clicks = nil;check(!c.gradeEnd!.matches(g) && c.gradeEnd!.following(g,was:c.grade).masks[0].clicks==nil,"drugi koniec bierze kliknięcia")
    // Clicks belong to one recording.
    let land = dir.appendingPathComponent("gory.mov");try await DrawnScenes.skies[0].film(land,16);let b = try await Movie.probe(land)
    var same = p.clips[0];same.start = 1;same.id = UUID();var twin = same;twin.grade = Grade();twin.take(p.clips[0]);check(twin.quests==[q],"kopia koloru w tym samym filmie")
    var other = b;other.take(p.clips[0]);check(other.grade.masks.count==1 && other.grade.masks[0].clicks==nil,"kopia koloru na inny film bez kliknięć")
    var swapped = p;swapped.addSource(b);_ = try swapped.replace(0,with:b,from:0);check(swapped.clips[0].quests.isEmpty && swapped.clips[0].grade.masks.count==1,"podmiana filmu bez kliknięć")
    // The sky, less an oval, on a recording made with the phone upright.
    let tall = dir.appendingPathComponent("pion.mov");try await DrawnScenes.skies[0].film(tall,8,turned:true);let up = try await Movie.probe(tall)
    var s = Project();s.addSource(up);try s.appendExcerpt(up,from:0,to:0.8);s.format = .tall;let bare = try await Movie.make(s)
    var w = Mask.fresh(.sky);w.grade.exposure = -2;s.clips[0].grade.add(w);try s.validate();check(s.stamped.version==24,"numer z niebem")
    // The recorded sky lies on the right of the upright picture. This one has its sky at the top only when it stands as recorded, so nothing certain is asked of the finder here.
    try await FoundMaker.run(s.foundNeeds(),in:store);_ = try await Movie.make(s,fine:true,smooth:smooth);_ = bare
    var l = Project();l.addSource(b);try l.appendExcerpt(b,from:0,to:1.6);let clear = try await Movie.make(l);w.first.blur = 0
    var hole = Area.fresh(.oval);hole.x = 0.25;hole.y = 0.15;hole.width = 0.2;hole.height = 0.2;hole.soft = 0.05;hole.join = .subtract;w.more = [hole];l.clips[0].grade.add(w)
    try await FoundMaker.run(l.foundNeeds(),in:store)
    for cpu in [false,true] {
        let k = try await Movie.make(l,preview:true,cpu:cpu,smooth:smooth)
        func gain(_ x:Double,_ y:Double) throws->Double {try light(k,x,y,0.55)/light(clear,x,y,0.55)}
        let v = try [gain(0.7,0.15),gain(0.25,0.15),gain(0.5,0.92)];check(v[0]<0.7 && abs(v[1]-1)<0.03 && abs(v[2]-1)<0.03,"niebo bez owalu, procesor \(cpu): \(v)")
    }
    // A steadied picture: what is clicked on the screen is found in the recording, and back.
    var shaken = l.clips[0];shaken.steady = 0.6;let k = Shake(from:0,to:1.6,tall:0.5625,times:(0..<17).map{Double($0)/10},x:(0..<17).map{0.01*sin(Double($0))},y:(0..<17).map{0.008*cos(Double($0)*1.3)},turn:(0..<17).map{0.004*sin(Double($0)*0.7)},size:[Double](repeating:0,count:17))
    PrepShelf.shared.keep(Prep(kind:.shake,path:shaken.path,from:0,to:1.6),try JSONEncoder().encode(k));var t = Project();t.addSource(b);t.clips = [shaken];let table = GradeTable();table.set(t)
    let size = CGSize(width:960,height:540)
    for q in [CGPoint(x:0.2,y:0.3),CGPoint(x:0.8,y:0.6)] {
        let there = table.calmed(shaken.id,q,at:0.8,part:0.5,size,.identity,back:false),here = table.calmed(shaken.id,there,at:0.8,part:0.5,size,.identity,back:true)
        check(hypot(there.x-q.x,there.y-q.y)>0.005 && hypot(here.x-q.x,here.y-q.y)<0.0001,"punkt w ustabilizowanym obrazie \(q) \(there) \(here)")
    }
    // Distance: refused without the model, then near things alone.
    var d = Mask.fresh(.depth);d.first.band = DepthBand(from:0.6,to:1,soft:0.1);d.grade.exposure = -2;var e = l;e.clips[0].grade = Grade();e.clips[0].grade.add(d);try e.validate()
    check(e.foundNeeds().allSatisfy{$0.quest == .depth} && !DepthShelf.shared.ready,"głębia bez modelu");check(await fails{_ = try await Movie.make(e,fine:true,smooth:smooth)},"eksport bez głębi")
    DepthShelf.shared.keep(Slope());check(DepthShelf.shared.ready,"model głębi");try await FoundMaker.run(e.foundNeeds(),in:store,depth:try DepthShelf.shared.model())
    let deep = try await Movie.make(e,fine:true,smooth:smooth);let low = try light(deep,0.5,0.9,0.75)/light(clear,0.5,0.9,0.75),high = try light(deep,0.5,0.1,0.75)/light(clear,0.5,0.1,0.75)
    check(low<0.65 && abs(high-1)<0.03,"głębia: blisko \(low), daleko \(high)")
    // Another range needs no new work.
    var far = e;far.clips[0].grade.masks[0].band = DepthBand(from:0,to:0.4,soft:0.1);check(store.missing(far.foundNeeds()).isEmpty && far.seeking==e.seeking,"inny zakres bez liczenia")
    let turned = try await Movie.make(far,preview:true,smooth:smooth);check(try light(turned,0.5,0.1,0.75)<light(clear,0.5,0.1,0.75)*0.7,"głębia: daleko")
    // A measured frame may look for the sky by itself.
    FoundShelf.shared.forget();let single = try await Movie.make(l,smooth:nil);check(try light(single,0.7,0.15,0.55)<light(clear,0.7,0.15,0.55)*0.75,"niebo w jednej klatce")
    DepthShelf.shared.keep(nil)
    // Seen and removable in the list of files.
    let list = Storage(app:dir.appendingPathComponent("app"),proxies:folder,photos:dir.appendingPathComponent("zdjecia")).read(current:p,found:[]),kept = list.media.filter{$0.kind == .found}
    check(kept.count>4 && kept.filter{$0.url.lastPathComponent.hasPrefix("obiekt-")}.allSatisfy{list.users[$0.url.path]?.contains("otwarty")==true},"maski na liście plików \(kept.count)")
    print("OK • obiekt, niebo i głębia: miejsca, punkty w czasie, inne filmy, stabilizacja, eksport, pliki")
}
