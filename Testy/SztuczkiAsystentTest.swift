import Foundation

@MainActor private final class Desk:AssistantHost {
    var project:Project,range:Range<Double>?,shared:Set<String> = [],framesAllowed = true,filtersOnCPU = false,got:Proposal?
    var proposalState:(id:UUID,state:Proposal.State)? {got.map{($0.id,.czeka)}}
    init(_ p:Project) {project = p}
    func reach() throws->Reach {Reach(project,range,shared:shared)}
    func receive(_ p:Proposal) throws {got = p}
    func log(_ t:String) {}
}
// Effects, titles behind a person and moving transitions, as the assistant uses them.
@MainActor func testTricksByAssistant(_ dir:URL) async throws {
    let u = dir.appendingPathComponent("a.mov")
    try await Lab.film(u,times:Lab.even(300,1000,30000),end:time(10),hz:{_ in 440},color:{_ in (0.3,0.4,0.5)})
    let a = try await Movie.probe(u);var p = Project();p.addSource(a)
    try p.appendExcerpt(a,from:1,to:4);try p.appendExcerpt(a,from:5,to:8);_ = try p.addOverlay(a,from:6,to:7,at:0.5);_ = try p.detachSound(1)
    let desk = Desk(p),helper = Assistant(host:desk)
    func text(_ r:[String:Any])->String {((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""}
    func call(_ n:String,_ d:[String:Any] = [:]) async->[String:Any] {var d = d;if n != "odczytaj_montaz" {d["wersja"] = try! desk.reach().revision};return await helper.call(n,d)}
    func propose(_ list:[String:Any]...) async->String? {desk.got = nil;let r = await call("zaproponuj_zmiany",["tytul":"Próba","uzasadnienie":"Test","zmiany":list]);return r["isError"] as? Bool==true ? text(r):nil}
    func result()->Project {desk.got?.result ?? Project()}

    var no = await propose(["typ":"efekt","elementy":["1","P1"],"nazwa_efektu":"snieg","sila":0.7,"strona":-0.5,"za_osoba":true]);var n = result()
    check(no==nil && n.clips[0].trick(.snow)==Trick(.snow,0.7,side:-0.5,behind:true) && n.layers.first{$0.kind == .video}?.clip.trick(.snow)?.behind==true && n.clips[1].tricks.isEmpty && desk.got!.lines.count==1,"śnieg \(no ?? "") \(desk.got?.lines ?? [])")
    check(p.differences(to:n).filter{$0.text.contains("efekty")}.count==2 && desk.got!.parts==[.effects],"znak na osi i część")
    Language.now = .english;let en = English.line(desk.got!.lines[0]);Language.now = .polish;check(en.contains("snow 70%") && en.contains("behind the person") && en.contains("to the left"),"po angielsku \(en)")
    // Moments are told in the time of the clip before the cut made in the same proposal.
    no = await propose(["typ":"efekt","element":"2","nazwa_efektu":"blysk","chwile_s":[0.5,2]],["typ":"usun_fragment","element":"2","od":1,"do":1.5]);n = result()
    let hits = n.clips.enumerated().flatMap{i,c in c.trick(.flash).map{c.hits($0).map{(($0+n.offset(i))*100).rounded()}} ?? []}
    check(no==nil && hits==[350,450],"chwile przy cięciu \(no ?? "") \(hits)")
    desk.project = result();let seen = text(await call("odczytaj_montaz"));check(seen.contains("efekty_ujecia") && seen.contains("chwile_s") && seen.contains("blysk"),"odczyt")
    no = await propose(["typ":"efekt","element":"2","nazwa_efektu":"blysk","sila":0.9]);check(no==nil && result().clips[1].trick(.flash)?.hits.count==2 && result().clips[1].trick(.flash)?.power==0.9,"sama siła")
    no = await propose(["typ":"usun_efekt","element":"2"]);check(no==nil && result().clips[1].tricks.isEmpty,"usunięcie \(no ?? "")");desk.project = p
    no = await propose(["typ":"napis","element":"1","tekst":"GÓRY","od":0,"do":2,"styl":"duzy","miejsce":"srodek","za_osoba":true],["typ":"przejscie","element":"2","rodzaj":"przerzut","dlugosc":0.4])
    n = result();check(no==nil && n.titles.first?.behind==true && n.clips[1].join?.kind == .whip && desk.got!.lines.joined().contains("za osobą"),"napis i przejście \(no ?? "")")
    let wrong:[([String:Any],String)] = [
        (["typ":"efekt","element":"1","nazwa_efektu":"zima"],"nazwa_efektu"),(["typ":"efekt","element":"1"],"nazwa_efektu"),(["typ":"efekt","nazwa_efektu":"snieg"],"element"),
        (["typ":"efekt","element":"1","nazwa_efektu":"snieg","chwile_s":[1]],"chwile_s"),(["typ":"efekt","element":"1","nazwa_efektu":"blysk","chwile_s":[9]],"poza"),
        (["typ":"efekt","element":"1","nazwa_efektu":"blysk","chwile_s":[0.1,0.2]],"0,34"),(["typ":"efekt","elementy":["1","2"],"nazwa_efektu":"blysk","chwile_s":[1]],"jednym"),
        (["typ":"efekt","element":"1","nazwa_efektu":"blysk","za_osoba":true],"za_osoba"),(["typ":"efekt","element":"1","nazwa_efektu":"glitch","strona":1],"strona"),(["typ":"efekt","element":"D1","nazwa_efektu":"snieg"],"dźwięk"),
        (["typ":"efekt","element":"1","nazwa_efektu":"snieg","sila":0],"sila"),(["typ":"przejscie","element":"2","rodzaj":"fala"],"przerzut")]
    for (c,w) in wrong {let e = await propose(c);check(e?.contains(w)==true && desk.got==nil,"odmowa \(w): \(e ?? "przyjęte")")}
    p.clips[0].tricks = Trick.Kind.allCases.prefix(Trick.most).map{Trick($0)};desk.project = p
    no = await propose(["typ":"efekt","element":"1","nazwa_efektu":"lustro"]);check(no?.contains("Najpierw")==true,"za dużo efektów")
    print("OK • asystent: efekty, chwile, napis za osobą, nowe przejścia, odmowy")
}
