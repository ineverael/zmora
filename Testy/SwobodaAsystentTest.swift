import Foundation
import AVFoundation

@MainActor private final class Desk:AssistantHost {
    var project:Project,got:Proposal?
    var framesAllowed:Bool {false}
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    init(_ p:Project){project = p}
    func reach() throws->Reach {Reach(project,nil)}
    func receive(_ p:Proposal) throws {got = p}
    func log(_ t:String){}
}
// The assistant sets the same things as the user does: drawn shapes, tracks of shapes, the order of tiles and exact brightness.
@MainActor func testFreedomAssistant(_ dir:URL) async throws {
    // Two spots that go opposite ways.
    let u = dir.appendingPathComponent("dwa.mov")
    func one(_ t:Double)->(Double,Double) {(0.2+0.2*t,0.3)}
    func two(_ t:Double)->(Double,Double) {(0.8-0.18*t,0.7)}
    final class Count:@unchecked Sendable {var i = 0};let n = Count()
    try await Lab.film(u,times:Lab.even(90,2000,60000),end:time(3),size:(640,360),color:{n.i = $0;return (0,0,0)}){x,y in
        let t = Double(n.i)/30
        for (k,w) in [one(t),two(t)].enumerated() where k==0 || t<1.2 {
            let dx:Double = Double(x)-w.0*640,dy:Double = Double(y)-w.1*360
            if dx*dx+dy*dy<44*44 {let s:Double = k==0 ? sin(dx/5)*cos(dy/9):sin(dx/9)*sin(dy/5);return s>0 ? (k==0 ? (0.95,0.75,0.1):(0.2,0.6,0.95)):(k==0 ? (0.75,0.1,0.1):(0.9,0.9,0.9))}
        }
        let q = Wood.at(Double(x)+3000,Double(y));return (q*0.4,q*0.6,q*0.4)
    }
    let a = try await Movie.probe(u);var p = Project();p.addSource(a);try p.appendExcerpt(a,from:0,to:3)
    let desk = Desk(p),s = Assistant(host:desk)
    func ask(_ n:String,_ d:[String:Any]) async throws->[String:Any] {
        let r = try await s.call(n,n=="odczytaj_montaz" ? d:d.merging(["wersja":Reach(desk.project,nil).revision]){$1}),c = r["content"] as? [[String:Any]] ?? []
        if r["isError"] as? Bool==true {throw Failure.message(c.first?["text"] as? String ?? "błąd")}
        return try JSONSerialization.jsonObject(with:Data((c[0]["text"] as! String).utf8)) as! [String:Any]
    }
    func offer(_ all:[[String:Any]]) async throws->[String] {_ = try await ask("zaproponuj_zmiany",["tytul":"Test","uzasadnienie":"Test","zmiany":all]);return desk.got!.lines}
    func colour(_ g:[String:Any]) async throws->[String] {try await offer([["typ":"kolor","element":"1","korekcja":g]])}
    func head() async throws->[String:Any] {((try await ask("odczytaj_montaz",[:]))["elementy"] as! [[String:Any]])[0]}
    func read() async throws->[String:Any] {try await head()["korekcja"] as! [String:Any]}
    func dot(_ x:Double,_ y:Double,_ luk:Bool = false)->[String:Any] {luk ? ["x":x,"y":y,"luk":true]:["x":x,"y":y]}
    let roof:[String:Any] = ["typ":"rysowany","nazwa":"Dach","punkty":[dot(0.2,0.6),dot(0.4,0.3,true),dot(0.6,0.6),dot(0.5,0.7)],"miekkosc":0.05,"korekcja":["ekspozycja":0.4]]
    let sun:[String:Any] = ["typ":"owal","nazwa":"Słońce","x":0.7,"y":0.3,"szerokosc":0.2,"wysokosc":0.3,"korekcja":["ekspozycja":-0.5]]

    var lines = try await colour(["maski":[roof,sun]]);check(lines.contains{$0.contains("Dach") && $0.contains("rysowany")},"wiersz kształtu \(lines)")
    desk.project = desk.got!.result;var g = desk.project.clips[0].grade
    check(g.masks.count==2 && g.masks[0].first.points?.map{$0.round}==[false,true,false,false] && g.flow==nil && desk.project.stamped.version==23,"narysowany kształt \(g.masks)")
    let q = g.masks[0].first,first = q.points![0];check(same(q.x+first.x*q.width,0.2,0.001) && same(q.y+first.y*q.height,0.6,0.001),"punkt tam, gdzie podał asystent")
    var back = try await read();check(((back["maski"] as! [[String:Any]])[0]["punkty"] as! [[String:Any]])[1]["luk"] as? Bool==true && back["kolejnosc"]==nil && back["dokladne_jasnosci"]==nil,"odczyt kształtu")
    // Sent back unchanged: nothing is touched, not even by rounding.
    check(await fails{_ = try await colour(["maski":back["maski"]!])},"te same maski to żadna zmiana")
    for bad in [["typ":"rysowany","korekcja":[:]],["typ":"rysowany","punkty":[dot(0,0),dot(1,1)],"korekcja":[:]],["typ":"rysowany","punkty":[dot(0,0),dot(1,1),dot(3,0)],"korekcja":[:]],["typ":"owal","punkty":[dot(0,0),dot(1,1),dot(0,1)],"korekcja":[:]]] as [[String:Any]] {check(await fails{_ = try await colour(["maski":[bad]])},"zły kształt przyjęty \(bad)")}
    // The end of the clip with the same shape somewhere else.
    var moved = (back["maski"] as! [[String:Any]]);moved[0]["punkty"] = [dot(0.3,0.6),dot(0.5,0.3,true),dot(0.7,0.6),dot(0.6,0.7)]
    _ = try await offer([["typ":"kolor","element":"1","korekcja_koniec":["maski":moved]]]);check(desk.got!.result.clips[0].gradeEnd?.masks[0].first.points?.map{$0.n}==q.points!.map{$0.n},"kształt na końcu ujęcia")

    // The order and the exact brightness.
    lines = try await colour(["kolejnosc":["miejsce","biel","barwy","swiatlo","miejsce"],"dokladne_jasnosci":true])
    check(lines.contains{$0.contains("nowa kolejność kafelków: „Dach”, Biel, Barwy, Światło, „Słońce”")} && lines.contains{$0.contains("włączone dokładne jasności")},"wiersze kolejności \(lines)")
    desk.project = desk.got!.result;g = desk.project.clips[0].grade;check(g.flow==[.place,.white,.colours,.light,.place] && g.exact==true && g.valid,"kolejność od asystenta")
    back = try await read();check(back["kolejnosc"] as? [String]==["miejsce","biel","barwy","swiatlo","miejsce"] && back["dokladne_jasnosci"] as? Bool==true,"odczyt kolejności")
    for bad in [["biel"],["biel","swiatlo","barwy","miejsce"],["biel","biel","barwy","miejsce","miejsce"],["nagranie","biel","swiatlo","barwy","miejsce","miejsce"]] {check(await fails{_ = try await colour(["kolejnosc":bad])},"zła kolejność przyjęta \(bad)")}
    // A change of something else leaves the order alone. A place added by the assistant goes to the end.
    _ = try await colour(["kontrast":0.1]);check(desk.got!.result.clips[0].grade.flow==g.flow && desk.got!.result.clips[0].grade.exact==true,"inna zmiana nie rusza kolejności")
    var three = back["maski"] as! [[String:Any]];three.append(["typ":"gradient","nazwa":"Góra","y":0.4,"korekcja":["ekspozycja":-0.2]]);lines = try await colour(["maski":three]);check(desk.got!.result.clips[0].grade.flow==[.place,.white,.colours,.light,.place,.place] && desk.got!.result.clips[0].grade.valid,"nowe miejsce przy własnej kolejności")
    lines = try await colour(["kolejnosc":[] as [String],"dokladne_jasnosci":false]);check(desk.got!.result.clips[0].grade.flow==nil && desk.got!.result.clips[0].grade.exact==nil && lines.contains{$0.contains("zwykła kolejność kafelków")},"zwykła kolejność \(lines)")
    check(await fails{_ = try await colour(["maski":[["typ":"owal","korekcja":["kolejnosc":["biel","swiatlo","barwy"]]] as [String:Any]]])},"kolejność w masce")

    // Two tracks for two shapes.
    let c = desk.project.clips[0]
    func track(_ w:(Double,Double)) async throws->String {
        for _ in 0..<20 {let r = try await ask("sledz_obiekt",["element":"1","czas":0.5,"x":w.0,"y":w.1,"szerokosc":100.0/640,"wysokosc":100.0/360]);if let l = r["slad"] as? String {return l}};throw Failure.message("brak śladu")
    }
    let t1 = try await track(one(0.5)),t2 = try await track(two(0.5))
    lines = try await offer([["typ":"sledzenie","element":"1","slad":t1,"maska":1],["typ":"sledzenie","element":"1","slad":t2,"maska":2,"ksztalt":1]])
    check(lines.contains{$0.contains("„Dach”: idzie za własnym obiektem")} && lines.contains{$0.contains("„Słońce”") && $0.contains("Obiekt ginie w")},"wiersze śladów \(lines)")
    desk.project = desk.got!.result;let z = desk.project.clips[0];check(z.trails?.count==2 && z.trail==nil && z.drift(1.5,of:z.grade.masks[0].first).x>0.15 && z.drift(1.0,of:z.grade.masks[1].first).x<(-0.06),"dwa różne ślady")
    check(same(z.grade.masks[0].first.x,c.grade.masks[0].first.x,0.001),"kształt stoi na obiekcie w chwili zaznaczenia")
    let own = try await head()["slady_ksztaltow"] as? [[String:Any]];check(own?.count==2 && own?[0]["obiekt_ginie_s"]==nil && (own?[1]["obiekt_ginie_s"] as? Double).map{$0>0.9 && $0<1.9}==true,"odczyt śladów \(String(describing:own))")
    // A shape changed by the assistant keeps its track when it says so.
    var kept = (try await read())["maski"] as! [[String:Any]];check(kept[0]["wlasny_slad"] as? Bool==true,"znak śladu");kept[0]["miekkosc"] = 0.3
    _ = try await colour(["maski":kept]);check(desk.got!.result.clips[0].grade.masks[0].first.track==z.grade.masks[0].first.track && desk.got!.result.clips[0].trails?.count==2,"ślad zostaje")
    kept[0]["wlasny_slad"] = nil;_ = try await colour(["maski":kept]);check(desk.got!.result.clips[0].trails?.count==1,"ślad oddany")
    var strange = kept;strange.append(["typ":"owal","nazwa":"Nowe","wlasny_slad":true,"korekcja":["ekspozycja":0.1]]);check(await fails{_ = try await colour(["maski":strange])},"ślad znikąd")
    _ = try await offer([["typ":"sledzenie","element":"1","slad":"brak","maska":1]]);check(desk.got!.result.clips[0].trails?.count==1 && !desk.got!.result.clips[0].grade.masks[0].first.moving,"koniec śladu kształtu")
    for bad in [["slad":t1,"maska":7],["slad":t1,"ksztalt":1],["slad":t1,"maska":1,"ksztalt":4],["slad":t1,"maska":1,"kadr_sledzi":true],["slad":"T99","maska":1]] as [[String:Any]] {check(await fails{_ = try await offer([bad.merging(["typ":"sledzenie","element":"1"]){$1}])},"zły ślad przyjęty \(bad)")}
    // The old way still works.
    lines = try await offer([["typ":"sledzenie","element":"1","slad":t1,"maski_sledza":true,"kadr_sledzi":false,"ped_sledzi":true]]);check(desk.got!.result.clips[0].trail != nil && desk.got!.result.clips[0].spotFollows,"dawne śledzenie ujęcia")
    print("OK • asystent: rysowane kształty, ślady kształtów, kolejność i dokładne jasności")
}
