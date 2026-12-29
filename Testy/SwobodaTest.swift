import Foundation
import AVFoundation
import CoreImage
import simd

private func far(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->Double {let d = simd_abs(a-b);return max(d.x,d.y,d.z)}
private func v(_ c:RGB)->SIMD3<Double> {SIMD3(c.0,c.1,c.2)}

// Shapes drawn by hand, and tracks of single shapes.
@MainActor func testShapes(_ dir:URL) async throws {
    let wide = CGSize(width:1600,height:900)
    // A house: straight walls and a pointed roof.
    let house = Area.path([(0.3,0.8,false),(0.3,0.5,false),(0.5,0.2,false),(0.7,0.5,false),(0.7,0.8,false)],wide,soft:0)
    check(house.valid && house.kind == .path && same(house.x,0.5) && same(house.y,0.5) && same(house.width,0.4) && same(house.height,0.6),"pudełko kształtu \(house)")
    let inside = [(0.5,0.3),(0.32,0.78),(0.68,0.55),(0.4,0.4)],outside = [(0.32,0.3),(0.68,0.3),(0.5,0.17),(0.29,0.7),(0.5,0.83)]
    check(inside.allSatisfy{house.weight($0.0,$0.1,wide)==1} && outside.allSatisfy{house.weight($0.0,$0.1,wide)==0},"wnętrze domku")
    var out = house;out.invert = true;check(out.weight(0.5,0.3,wide)==0 && out.weight(0.32,0.3,wide)==1,"odwrócony domek")
    // Four curved points are nearly a circle.
    let ball = Area.path([(0.5,0.3,true),(0.5+0.2*9/16,0.5,true),(0.5,0.7,true),(0.5-0.2*9/16,0.5,true)],wide,soft:0),r = 180.0
    for k in 0..<24 {
        let a = Double(k)/12 * .pi,x = {(q:Double)->Double in 0.5+q*r*cos(a)/1600},y = {(q:Double)->Double in 0.5+q*r*sin(a)/900}
        check(ball.weight(x(0.95),y(0.95),wide)==1 && ball.weight(x(1.05),y(1.05),wide)==0,"koło z łuków \(k)")
    }
    var soft = house;soft.soft = 0.3;let edge = soft.weight(0.3,0.65,wide)
    check(abs(edge-0.5)<0.03 && soft.weight(0.5,0.55,wide)>0.98 && soft.weight(0.27,0.65,wide)>0.02,"miękki brzeg \(edge)")
    // The shape turns, moves and grows as a whole.
    var turned = house;turned.angle = 180;check(turned.weight(0.5,0.75,wide)==1 && turned.weight(0.5,0.25,wide)==1 && turned.weight(0.32,0.7,wide)==0,"domek do góry nogami")
    // Points: moved, added on the edge, removed. The rest of the shape stays where it was.
    let size = CGSize(width:800,height:450)
    func places(_ a:Area)->[(Double,Double)] {a.points!.map{let p = a.seen($0,size);return (p.x/800,p.y/450)}}
    func near(_ a:[(Double,Double)],_ b:[(Double,Double)])->Bool {a.count==b.count && zip(a,b).allSatisfy{abs($0.0-$1.0)<0.0005 && abs($0.1-$1.1)<0.0005}}
    for angle in [0.0,33] {
        var s = house;s.angle = angle;let was = places(s),moved = s.putting(2,at:CGPoint(x:0.9*800,y:0.1*450),size);var want = was;want[2] = (0.9,0.1)
        check(moved.valid && near(places(moved),want),"przesunięty punkt, kąt \(angle): \(places(moved)) \(want)")
        let mid = CGPoint(x:(was[3].0+was[4].0)/2*800+3,y:(was[3].1+was[4].1)/2*450+2),hit = s.side(near:mid,size)!;check(hit.side==3 && hit.far<4,"najbliższa krawędź \(hit)")
        var more = s;let j = more.addPoint(hit.side,at:hit.at,size);want = was;want.insert((hit.at.x/800,hit.at.y/450),at:4)
        check(j==4 && more.valid && near(places(more),want) && Set(more.points!.map{$0.n}).count==6,"dodany punkt");more.dropPoint(4,size);check(near(places(more),was),"usunięty punkt")
    }
    var least = Area.path([(0.2,0.2,false),(0.8,0.2,false),(0.5,0.8,false)],wide);least.dropPoint(0,size);check(least.points!.count==3,"najmniej trzy punkty")
    // Core Image draws the same as the numbers say, on both renderers, also moved, tall and cut by the edge of the frame.
    let frame = CGRect(x:0,y:0,width:480,height:270);var lean = house;lean.angle = 25;lean.x = 0.35;lean.soft = 0.15;var gone = ball;gone.x = 0;gone.soft = 0.5;gone.width = 0.7
    for shown in [frame,CGRect(x:164,y:0,width:152,height:270),CGRect(x:-240,y:-135,width:960,height:540)] {for m in [house,out,ball,soft,lean,gone,Area.fresh(.path)] {for (name,c) in [("Metal",Renderer.gpu),("CPU",Renderer.software)] {
        var p = [UInt8](repeating:0,count:480*270*4);c.render(m.image(shown,frame),toBitmap:&p,rowBytes:480*4,bounds:frame,format:.RGBA8,colorSpace:nil)
        for y in stride(from:3,to:270,by:13) {for x in stride(from:max(0,Int(shown.minX))+3,to:min(480,Int(shown.maxX)),by:11) {
            let u = (Double(x)+0.5-shown.minX)/shown.width,w = (Double(y)+0.5-shown.minY)/shown.height,want = m.weight(u,w,shown.size)
            let near = [-0.9,0.9].flatMap{(d:Double)->[Double] in [m.weight(u+d/shown.width,w,shown.size),m.weight(u,w+d/shown.height,shown.size)]},slack = max(abs(near.max()!-want),abs(near.min()!-want))+0.02
            check(abs(Double(p[(y*480+x)*4])/255-want)<slack && p[(y*480+x)*4]==p[(y*480+x)*4+2],"\(name) \(shown) \(x) \(y): \(p[(y*480+x)*4]) zamiast \(want*255)")
        }}
    }}}
    // An object that comes nearer makes no new picture in every frame, and the edge does not jump.
    var was = 0.0;for k in 0...120 {var a = soft;let z = 1+Double(k)/240;a.width *= z;a.height *= z;let now = a.weight(0.25,0.65,wide);check(k==0 || (now>=was-0.004 && now-was<0.03),"skok brzegu przy \(z): \(was) \(now)");was = now}
    print("OK • rysowany kształt: róg i łuk, miękki brzeg, obrót, punkty, wzór zgodny z obrazem na Metal i CPU")

    // In a film: preview, processor and export, joined with other shapes, moving between points of colour.
    let blue = SIMD3(0.40,0.58,0.80),film = dir.appendingPathComponent("tlo.mov");try await Lab.film(film,times:Lab.even(60,2000,60000),end:time(2),size:(640,360),color:{_ in (blue.x,blue.y,blue.z)})
    let a = try await Movie.probe(film);var p = Project();p.addSource(a);try p.appendExcerpt(a,from:0,to:2);let plain = p
    var hole = Area.fresh(.oval);hole.x = 0.5;hole.y = 0.6;hole.width = 0.12;hole.height = 0.2;hole.soft = 0.05;hole.join = .subtract
    var m = Mask(house);m.more = [hole];m.grade.exposure = -2;var g = Grade();g.exposure = 0.2;g.add(m);p.clips[0].grade = g;try p.validate()
    let gpu = try await Movie.make(p,preview:true),cpu = try await Movie.make(p,preview:true,cpu:true),none = try await Movie.make(plain,preview:true),file = dir.appendingPathComponent("dom.mov");try await Movie.make(p).export(file,protecting:Array(p.paths));let sent = AVURLAsset(url:file)
    for (x,y) in inside+outside+[(0.5,0.6)] {
        let raw = v(try Lab.look(none,0.5,x:x,y:y)),c = Grader(g.body)(raw),k = m.share(m.areas.map{$0.weight(x,y,wide)}),want = c*(1-k)+Grader(m.grade)(c)*k
        let q = [v(try Lab.look(gpu,0.5,x:x,y:y)),v(try Lab.look(cpu,0.5,x:x,y:y)),v(try Lab.look(sent,0.5,x:x,y:y))];check(q.allSatisfy{far($0,want)<0.03},"film \(x) \(y): \(q) zamiast \(want)")
    }
    // Two points of colour: the shape changes on its way, evenly, and a cut anywhere changes nothing.
    var end = g;for i in 0..<5 {end.masks[0].first = end.masks[0].first.putting(i,at:{var q = places(house)[i];q.0 = q.0*0.5+0.05;return CGPoint(x:q.0*800,y:q.1*450)}(),size)}
    p.clips[0].gradeEnd = end;try p.validate();let half = p.clips[0].look(at:1).masks[0].first
    check(half.valid && near(places(half),zip(places(house),places(end.masks[0].first)).map{(($0.0+$1.0)/2,($0.1+$1.1)/2)}),"kształt w połowie drogi")
    var cut = p;try cut.cut(0,0.7,.split);for t in [0.2,0.7,1.1,1.8] {let x = p.clips[0].look(at:t).masks[0].first,y = (t<0.7 ? cut.clips[0].look(at:t):cut.clips[1].look(at:t-0.7)).masks[0].first;check(near(places(x),places(y)),"kształt po cięciu w \(t)")}
    // A point added at one end appears between the same neighbours at the other one, and goes away from both.
    var c = p.clips[0],now = c.grade;let e = now.masks[0].first.side(near:CGPoint(x:0.3*800,y:0.65*450),size)!;_ = now.masks[0].first.addPoint(e.side,at:e.at,size);c.tint = c.toned(0,now)
    let there = places(c.gradeEnd!.masks[0].first),old = places(end.masks[0].first);check(c.gradeEnd!.matches(c.grade) && there.count==6 && near([there[0],there[2],there[3],there[4],there[5]],old) && abs(there[1].0-0.2)<0.002 && abs(there[1].1-0.65)<0.002,"nowy punkt na drugim końcu \(there)")
    now = c.gradeEnd!;now.masks[0].first.dropPoint(1,size);c.tint = c.toned(1,now);check(c.grade.matches(c.gradeEnd!) && near(places(c.grade.masks[0].first),places(house)),"punkt usunięty na obu końcach")
    now = c.grade;now.masks[0].first.points![2].round = true;c.tint = c.toned(0,now);check(c.gradeEnd!.masks[0].first.points![2].round && c.gradeEnd!.matches(c.grade),"łuk na obu końcach")
    var wrong = p;wrong.clips[0].gradeEnd!.masks[0].first.points!.removeLast();check((try? wrong.validate())==nil,"różna liczba punktów")
    print("OK • rysowany kształt w filmie: łączenie, eksport, zmiana w czasie, cięcie, punkty zgodne w całym ujęciu")

    // Files.
    let saved = dir.appendingPathComponent("ksztalt.lumora");try p.save(saved);let back = try Project.open(saved);check(back.version==23 && back.clips==p.clips,"zapis kształtu, format \(back.version)")
    var before = p;before.clips[0].grade.masks[0].first = hole;before.clips[0].grade.masks[0].first.join = nil;before.clips[0].gradeEnd = nil;check(before.stamped.version==19,"bez nowości zostaje 19: \(before.stamped.version)")
    let text = String(decoding:try JSONEncoder().encode(before.clips[0]),as:UTF8.self);check(!["points","track\"","trails"].contains(where:text.contains),"stary zapis bez nowych pól")
    for f in [{$0.points = nil},{$0.points!.removeLast(3)},{$0.points![0].x = .nan},{$0.points![1].n = 0},{$0.points = [Corner](repeating:$0.points![0],count:33)},{$0.kind = .oval},{$0.track = UUID();$0.follow = true}] as [(inout Area)->Void] {var x = house;f(&x);check(!x.valid,"błędny kształt")}
    print("OK • format 23 tylko dla nowych rzeczy, błędne kształty odrzucone")
}
@MainActor func testTracks(_ dir:URL) async throws {
    // Two striped discs go in different directions. The second one hides for a while.
    let u = dir.appendingPathComponent("dwa.mov")
    func one(_ t:Double)->(Double,Double) {(0.2+0.2*t,0.3)}
    func two(_ t:Double)->(Double,Double) {(0.8-0.18*t,0.7)}
    func hidden(_ t:Double)->Bool {t>1.2 && t<2.2}
    final class Count:@unchecked Sendable {var i = 0};let n = Count()
    try await Lab.film(u,times:Lab.even(90,2000,60000),end:time(3),size:(640,360),color:{n.i = $0;return (0,0,0)}){x,y in
        let t = Double(n.i)/30
        for (k,w) in [one(t),two(t)].enumerated() where k==0 || !hidden(t) {
            let dx:Double = Double(x)-w.0*640,dy:Double = Double(y)-w.1*360
            if dx*dx+dy*dy<44*44 {let s:Double = k==0 ? sin(dx/5)*cos(dy/9):sin(dx/9)*sin(dy/5);return s>0 ? (k==0 ? (0.95,0.75,0.1):(0.2,0.6,0.95)):(k==0 ? (0.75,0.1,0.1):(0.9,0.9,0.9))}
        }
        let q = Wood.at(Double(x)+3000,Double(y));return (q*0.4,q*0.6,q*0.4)
    }
    let c = try await Movie.probe(u);var p = Project();p.addSource(c);try p.appendExcerpt(c,from:0,to:3)
    let plain = p,none = try await Movie.make(plain,preview:true)
    func round(_ w:(Double,Double))->Area {Area.path((0..<8).map{let a = Double($0)/4 * .pi;return (w.0+50*cos(a)/640,w.1+50*sin(a)/360,true)},CGSize(width:640,height:360),soft:0.02)}
    var oval = Area.fresh(.oval);(oval.x,oval.y) = one(0.5);oval.width = 100.0/640;oval.height = 100.0/360;oval.soft = 0.05
    var m0 = Mask(oval),m1 = Mask(round(two(0.5)));m0.grade.exposure = -4;m1.grade.exposure = -4;var g = Grade();g.add(m0);g.add(m1);p.clips[0].grade = g
    let a = try await Tracker.follow(u.path,in:0...3,from:0.5,box:oval.reach(CGSize(width:640,height:360))),b = try await Tracker.follow(u.path,in:0...3,from:0.5,box:m1.first.reach(CGSize(width:640,height:360)))
    check(a.lost==nil && b.lost.map{$0>0.9 && $0<1.9} == true,"zniknięcie widać w śladzie \(a.lost ?? -1) \(b.lost ?? -1)")
    p.clips[0].tie(0,0,.own(a),at:0.5);p.clips[0].tie(1,0,.own(b),at:0.5);try p.validate()
    let areas = p.clips[0].grade.masks.map{$0.first};check(p.clips[0].trails?.count==2 && areas[0].track != areas[1].track && areas.allSatisfy{$0.moving && $0.follow==nil} && p.clips[0].trail==nil && same(areas[0].x,oval.x,0.01),"dwa ślady")
    let movie = try await Movie.make(p,preview:true)
    func dark(_ m:Movie,_ t:Double,_ w:(Double,Double)) throws->Bool {let q = v(try Lab.look(m,t,x:w.0,y:w.1)),r = v(try Lab.look(none,t,x:w.0,y:w.1));return simd_dot(q,Grader.luma)<0.55*simd_dot(r,Grader.luma)}
    for t in [0.1,0.5,1.0,1.8,2.8] {check(try dark(movie,t,one(t)),"pierwszy kształt za swoim obiektem w \(t)")}
    for t in [0.1,0.5,1.0] {check(try dark(movie,t,two(t)),"drugi kształt za swoim obiektem w \(t)")}
    check(try !dark(movie,2.8,two(2.8)) && !dark(movie,2.8,two(0.5)),"po zniknięciu stoi w ostatnim miejscu")
    // Between both: what stands there has not moved.
    check(p.clips[0].way(areas[1].track)!.gone(p.clips[0]).after != nil && p.clips[0].way(areas[0].track)!.gone(p.clips[0]).after==nil,"komunikat o zniknięciu")
    print("OK • każdy kształt idzie za swoim obiektem, zniknięcie jest zapisane")

    // Put right after the object is back: only moved, then tracked again.
    func off(_ c:Clip,_ t:Double)->Moved {let s = Follow.on(c.grade.masks[1].first,c.drift(t,of:c.grade.masks[1].first)),w = two(t);return (w.0-s.x,w.1-s.y,1)}
    var fixed = p;let by = off(p.clips[0],2.4);check(abs(by.x)>0.1,"kształt daleko od obiektu \(by)");fixed.clips[0].mend(1,0,at:2.4,by:by);var left = off(fixed.clips[0],2.4)
    check(abs(left.x)<0.012 && abs(left.y)<0.012 && fixed.clips[0].way(areas[1].track)!.valid,"poprawione miejsce \(left)");let early = off(fixed.clips[0],0.8),was = off(p.clips[0],0.8);check(abs(early.x-was.x)<0.004,"wcześniej bez zmian")
    let new = try await Tracker.follow(u.path,in:2.4...3,from:2.4,box:round(two(2.4)).reach(CGSize(width:640,height:360)));fixed = p;fixed.clips[0].mend(1,0,at:2.4,by:by,new);try fixed.validate()
    for t in [0.2,0.8,2.4,2.6,2.9] {left = off(fixed.clips[0],t);check(abs(left.x)<0.03 && abs(left.y)<0.03,"poprawiony ślad w \(t): \(left)")}
    check(fixed.clips[0].way(areas[1].track)!.gone(fixed.clips[0]).after==nil && fixed.clips[0].way(areas[0].track)==a,"obiekt już widać do końca, drugi ślad bez zmian")
    // The track went astray while the object could be seen, before and after the moment at which it was pointed at.
    let xs = (0...90).map{Double($0)/30};var way = Trail(from:1.5,width:0.1,height:0.1,times:xs,xs:xs.map{$0*0.1},ys:xs.map{_ in 0.5},sizes:xs.map{_ in 1})
    for (t,far) in [(2.5,2.9),(0.5,0.1)] {
        let f = way.fixed(at:t,(0.1,-0.05,2));check(f.valid && same(f.at(t).x,way.at(t).x+0.1) && same(f.at(far).y,0.45) && same(f.at(far).size,2) && same(f.at(1.5).x,0.15) && same(f.at(t<1.5 ? 2.9:0.1).x,way.at(t<1.5 ? 2.9:0.1).x),"poprawka w \(t)")
        check(zip(f.times.indices,f.times.indices.dropFirst()).allSatisfy{abs(f.xs[$0]-f.xs[$1])<0.02},"poprawka bez skoku w \(t)")
    }
    way.lost = 2;way.times = Array(way.times.prefix(61));way.xs = Array(way.xs.prefix(61));way.ys = Array(way.ys.prefix(61));way.sizes = Array(way.sizes.prefix(61))
    let found = way.fixed(at:2.6,(0.1,0,1));check(found.lost==2.6 && same(found.at(2).x,0.2) && same(found.at(2.3).x,0.25,0.003),"droga przez czas bez obiektu \(found.at(2.3))")
    print("OK • poprawianie śladu od wybranego miejsca, także gdy obiekt wraca po przerwie")

    // The object of the clip belongs to others: mending one shape makes a copy.
    var shared = plain;shared.clips[0].trail = a;shared.clips[0].grade.masks = [m0];shared.clips[0].grade.masks[0].first.follow = true;shared.clips[0].mend(0,0,at:2,by:(0.1,0,1));check(shared.clips[0].trail==a && shared.clips[0].trails?.count==1 && shared.clips[0].grade.masks[0].first.follow==nil,"kopia wspólnego śladu")
    // Cuts, copies, history and leaving no rubbish.
    var cut = p;try cut.cut(0,1,.split);check(cut.clips[1].trails==p.clips[0].trails && abs(cut.clips[1].drift(0,of:areas[1]).x-p.clips[0].drift(1,of:areas[1]).x)<0.002,"ślad po cięciu")
    check(p.sameCuts(plain),"ślady nie budują filmu od nowa");var other = plain;other.clips[0].take(p.clips[0]);check(other.clips[0].trails==p.clips[0].trails && other.clips[0].grade==p.clips[0].grade,"wklejony kolor ma ślady tego samego nagrania")
    let copy = dir.appendingPathComponent("inny.mov");try FileManager.default.copyItem(at:u,to:copy);var strange = try await Movie.probe(copy);strange.take(p.clips[0]);check(strange.trails==nil && strange.grade.masks.allSatisfy{!$0.first.moving} && strange.grade.masks.count==2,"w innym nagraniu kształty stoją")
    var less = p;less.clips[0].tie(1,0,.none,at:0.5);check(less.clips[0].trails?.count==1 && !less.clips[0].grade.masks[1].first.moving,"zbędny ślad znika");less.clips[0].grade.masks = [];less.tidyWays();check(less.clips[0].trails==nil && less.stamped.version<23,"bez śladów")
    var later = p;later.clips[0].grade = Grade();later.tidyWays();let e = Project.remembering("Test",["x"],p,p);check(e.past[0].was.clips[0].trails==nil && e.before(e.past[0]).clips[0].trails?.count==2,"ślady w historii zapisane raz")
    var undone = Project.remembering("Test",["x"],p,later);undone.tidyWays();check(undone.past[0].was.clips[0].trails?.count==2,"historia ma własne ślady");_ = undone.uncolour(undone.past[0]);check(undone.clips[0].trails?.count==2 && undone.clips[0].grade==p.clips[0].grade,"cofnięty kolor ma ślady")
    let file = dir.appendingPathComponent("slady.lumora");try p.save(file);let back = try Project.open(file);check(back.version==23 && back.clips==p.clips,"zapis śladów");var bad = p;bad.clips[0].trails![0].trail.xs.removeLast();check((try? bad.validate())==nil,"zepsuty ślad kształtu")
    print("OK • ślady kształtów: cięcie, wklejanie, historia, zapis")
}
