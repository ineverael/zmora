import Foundation
import AVFoundation

@MainActor private final class Host:AssistantHost {
    var project:Project,framesAllowed=false,filtersOnCPU=false,got:Proposal?
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    init(_ p:Project){project=p}
    func reach() throws->Reach {Reach(project,nil)}
    func receive(_ p:Proposal) throws {got=p}
    func log(_ t:String){}
}
@MainActor func testTracking(_ dir:URL) async throws {
    // A striped disc crosses a forest and grows a little.
    let u = dir.appendingPathComponent("rower.mov")
    func way(_ t:Double)->(x:Double,y:Double,r:Double) {(0.2+0.2*t,0.45+0.12*sin(t*2),0.09+0.01*t)}
    final class Count:@unchecked Sendable {var i = 0};let n = Count()
    try await Lab.film(u,times:Lab.even(90,2000,60000),end:time(3),size:(640,360),color:{n.i = $0;return red}){x,y in
        let t = Double(n.i)/30,w = way(t),dx:Double = Double(x)-w.x*640,dy:Double = Double(y)-w.y*360,r:Double = w.r*640
        if dx*dx+dy*dy<r*r {let s:Double = sin(dx/5)*cos(dy/9);return s>0 ? (0.95,0.75,0.1):(0.75,0.1,0.1)}
        let g = Wood.at(Double(x)+3000,Double(y));return (g*0.4,g*0.7,g*0.4)
    }
    let c = try await Movie.probe(u),w = way(1.5),box = CGRect(x:w.x-w.r,y:w.y-w.r*16/9,width:2*w.r,height:2*w.r*16/9);var last = 0.0
    let t = try await Tracker.follow(u.path,in:0...3,from:1.5,box:box,progress:{last = max(last,$0)})
    check(t.valid && t.times.count>50 && t.times.first!<0.15 && t.times.last!>2.8 && t.lost==nil && last>0.9,"ślad \(t.times.count) \(t.lost ?? -1) \(last)")
    var worst = 0.0;for k in 1..<29 {let s = Double(k)/10,p = t.at(s),q = way(s);worst = max(worst,abs(p.x-q.x),abs(p.y-q.y))}
    check(worst<0.03,"błąd śladu \(worst)")
    print("OK • ślad w przód i w tył, największy błąd \(String(format:"%.1f%%",worst*100)) szerokości, \(t.times.count) punktów")

    // The mask goes with the object: the place it left is as before.
    var p = Project(clips:[c]);p.clips[0].trail = t;var m = Mask.fresh(.oval);m.x = w.x;m.y = w.y;m.width = 0.2;m.height = 0.3;m.grade.exposure = -4;m.soft = 0.1;m.follow = true;p.clips[0].grade.masks = [m]
    let plain = try await Movie.make(Project(clips:[c])),masked = try await Movie.make(p)
    for s in [0.3,1.5,2.7] {
        let q = way(s),a = try Lab.look(masked,s,x:q.x,y:q.y),b = try Lab.look(masked,s,x:q.x>0.5 ? 0.1:0.9,y:0.5),was = try Lab.look(plain,s,x:q.x>0.5 ? 0.1:0.9,y:0.5)
        check(a.0<0.35 && abs(b.1-was.1)<0.02,"maska w \(s): \(a) \(b) \(was)")
    }
    // Speed and cuts: the moment of the recording decides.
    var cut = p;try cut.cut(0,1,.split);try cut.setSpeed(1,2,2);let q = way(2.6),half = try Lab.look(try await Movie.make(cut),1.8,x:q.x,y:q.y);check(half.0<0.35 && cut.clips[1].trail==t,"maska po cięciu i przyspieszeniu \(half)")
    // A tall frame keeps the object in the middle.
    var tall = Project(clips:[c]);tall.format = .tall;tall.clips[0].trail = t;tall.clips[0].frameFollows = true;let film = try await Movie.make(tall)
    for s in [0.6,1.5,2.4] {let a = try Lab.look(film,s,x:0.5,y:way(s).y);check(a.0>0.6 && a.0>a.2+0.3,"kadr w \(s): \(a)")}
    check(tall.sameCuts(Project(clips:tall.clips.map{var x = $0;x.frameFollows = false;x.trail = nil;return x},format:.tall)),"śledzenie nie buduje filmu od nowa")
    var spot = Project(clips:[c]);spot.clips[0].trail = t;spot.clips[0].rush = 0.5;spot.clips[0].rushEnd = 0.5;spot.clips[0].rushX = w.x;spot.clips[0].rushY = w.y;spot.clips[0].spotFollows = true
    let g = GradeTable();g.set(spot);let r = g.rush(c.id,2.7/3)!;check(abs(r.x-way(2.7).x)<0.03,"środek pędu \(r.x)")
    print("OK • maska, kadr 9:16 i środek pędu idą za obiektem, także po cięciu i zmianie prędkości")
    let file = dir.appendingPathComponent("t.lumora");try p.save(file);check(try Project.open(file).clips==p.clips && Project.open(file).version==10,"zapis śladu")
    var bad = p;bad.clips[0].trail!.xs.removeLast();check(await fails{try bad.validate()},"zepsuty ślad");p.clips[0].stopTracking();check(p.stamped.version==5 && !p.clips[0].maskFollows,"koniec śledzenia")
    check(await fails{_ = try await Tracker.follow(u.path,in:0...3,from:1,box:CGRect(x:1.2,y:0,width:0.1,height:0.1))},"obiekt poza kadrem")

    // The assistant: track, then tie. Slow motion and 60 frames in one proposal.
    let h = Host(tall);h.project.clips[0].stopTracking();h.project.clips[0].grade.masks = [m];h.project.clips[0].grade.masks[0].follow = nil
    let s = Assistant(host:h);func text(_ r:[String:Any])->String {((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""}
    func call(_ n:String,_ d:[String:Any]) async->[String:Any] {var d = d;d["wersja"] = Reach(h.project,nil).revision;return await s.call(n,d)}
    func json(_ r:[String:Any])->[String:Any] {(try? JSONSerialization.jsonObject(with:Data(text(r).utf8))) as? [String:Any] ?? [:]}
    let ask:[String:Any] = ["element":"1","czas":1.5,"x":w.x,"y":w.y,"szerokosc":box.width,"wysokosc":box.height]
    var a = await call("sledz_obiekt",ask);while json(a)["w_toku"] as? Bool==true {a = await call("sledz_obiekt",ask)}
    let mark = json(a)["slad"] as? String ?? "";check(mark=="T1" && (json(a)["droga"] as? [[Double]])?.count==11 && h.project.clips[0].trail==nil,"ślad dla asystenta \(text(a))")
    a = await call("zaproponuj_zmiany",["tytul":"Telefon","uzasadnienie":"Test","zmiany":[["typ":"sledzenie","element":"1","slad":mark,"kadr_sledzi":true,"maski_sledza":true],["typ":"plynnie","element":"1","wlacz":true],["typ":"klatki_filmu","kl_na_s":60],["typ":"predkosc","element":"1","odcinki":[["od":1,"do":2,"start":0.5,"koniec":0.5]]],["typ":"kolor","element":"1","korekcja":["kontrast":0.1]]] as [[String:Any]]])
    guard let got = h.got else {check(false,"propozycja \(text(a))");return}
    check(got.result.fps==60 && got.result.clips.count==3 && got.result.clips.allSatisfy{$0.smooth && $0.frameFollows && $0.maskFollows && $0.trail != nil} && h.project.fps==30,"wynik propozycji \(got.lines)")
    check(!got.lines.contains{$0.contains("może nie być płynne")},"ostrzeżenie mimo dorabiania");h.project = got.result
    let seen = json(await s.call("odczytaj_montaz",[:])),first = (seen["elementy"] as? [[String:Any]])?.first
    check(seen["kl_na_s_filmu"] as? Int==60 && (first?["sledzenie"] as? [String:Any])?["kadr"] as? Bool==true && (first?["plynnie"] as? [String:Any])?["wlaczone"] as? Bool==true,"odczyt \(seen)")
    h.got = nil;_ = await call("zaproponuj_zmiany",["tytul":"Koniec","uzasadnienie":"Test","zmiany":[["typ":"sledzenie","element":"1","slad":"brak"]]]);check(h.got?.result.clips[0].trail==nil && h.got != nil,"koniec śledzenia przez asystenta")
    for d in [["typ":"sledzenie","element":"1","slad":"T9","kadr_sledzi":true],["typ":"sledzenie","element":"1"],["typ":"klatki_filmu","kl_na_s":50],["typ":"plynnie","element":"1","wlacz":"tak"]] as [[String:Any]] {
        h.got = nil;let r = await call("zaproponuj_zmiany",["tytul":"Zła","uzasadnienie":"Test","zmiany":[d]]);check(r["isError"] as? Bool==true && h.got==nil,"przyjęto \(d)")
    }
    print("OK • asystent: ślad, kadr i maski za obiektem, płynne zwolnienie w częściach, 60 kl./s, koniec śledzenia, odmowy")
}
