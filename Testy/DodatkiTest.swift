import Foundation
import AVFoundation

@MainActor private final class Desk:AssistantHost {
    var project:Project,range:Range<Double>?,shared:Set<String> = [],framesAllowed = true,filtersOnCPU = false,got:Proposal?,styles:StyleShelf
    var proposalState:(id:UUID,state:Proposal.State)? {got.map{($0.id,.czeka)}}
    init(_ p:Project,_ s:StyleShelf) {project = p;styles = s}
    func reach() throws->Reach {Reach(project,range,shared:shared)}
    func receive(_ p:Proposal) throws {got = p}
    func log(_ t:String) {}
}
// The newer things of the assistant: styles, stabilisation, wind, swapping, versions of colour, metronome.
@MainActor func testExtras(_ dir:URL) async throws {
    let u = dir.appendingPathComponent("a.mov"),v = dir.appendingPathComponent("b.mov"),w = dir.appendingPathComponent("c.mov");defer {try? FileManager.default.removeItem(at:w)}
    try await Lab.film(u,times:Lab.even(180,1000,30000),end:time(6),hz:{_ in 440},color:{_ in (0.3,0.4,0.5)});try await Lab.film(v,times:Lab.even(180,1000,30000),end:time(6),hz:{_ in 440},color:{_ in (0.5,0.4,0.3)})
    try FileManager.default.copyItem(at:v,to:w)
    let a = try await Movie.probe(u),b = try await Movie.probe(v);var p = Project();p.addSource(a);p.addSource(b)
    try p.appendExcerpt(a,from:0,to:2);try p.appendExcerpt(b,from:1,to:3);try p.appendExcerpt(a,from:3,to:5);p.clips[1].grade.exposure = 0.2
    var song = b;song.path = w.path;p.music = [song];try p.addMusic(song,at:0)
    var shelf = StyleShelf(dir.appendingPathComponent("Style"));var look = p.clips[0];look.grade.contrast = 0.3;try shelf.save(try look.styled("Sekretny"))
    shelf = StyleShelf(dir.appendingPathComponent("Style"));let desk = Desk(p,shelf);desk.shared = [u.path,v.path];let helper = Assistant(host:desk)
    func text(_ r:[String:Any])->String {((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""}
    func call(_ n:String,_ d:[String:Any] = [:]) async->[String:Any] {var d = d;if n != "odczytaj_montaz" && n != "odczytaj_style" {d["wersja"] = try! desk.reach().revision};return await helper.call(n,d)}
    func propose(_ list:[String:Any]...) async->String? {desk.got = nil;let r = await call("zaproponuj_zmiany",["tytul":"Próba","uzasadnienie":"Test","zmiany":list]);return r["isError"] as? Bool==true ? text(r):nil}

    let list = text(await call("odczytaj_style"));check(list.contains("mroczny") && list.contains("U1") && !list.contains("Sekretny"),"style bez nazw użytkownika")
    var no = await propose(["typ":"styl","caly_film":true,"styl":"mroczny","sila":0.8,"efekty":["poswiata":0.2]]);check(no==nil && desk.got!.result.clips.allSatisfy{$0.worn?.style.id=="mroczny" && $0.worn?.strength==0.8 && $0.worn?.style.effects.glow==0.2},"styl całego filmu \(no ?? "")")
    check(desk.got!.result.clips.map{$0.grade}==p.clips.map{$0.grade} && desk.got!.lines.count==1,"korekcja zostaje, jeden wiersz")
    no = await propose(["typ":"styl","elementy":["1"],"styl":"U1"]);check(no==nil && desk.got!.result.clips[0].worn?.style==shelf.own[0] && desk.got!.result.clips[1].worn==nil && desk.got!.shown.joined().contains("„Sekretny”") && !desk.got!.lines.joined().contains("Sekretny"),"własny styl \(no ?? "")")
    for bad in [["typ":"styl","caly_film":true,"elementy":["1"],"styl":"mroczny"],["typ":"styl","caly_film":true,"styl":"U9"],["typ":"styl","caly_film":true,"sila":0.5],["typ":"styl","caly_film":true,"styl":"brak","sila":1],["typ":"styl","elementy":["1","1"],"styl":"mroczny"],["typ":"styl","elementy":["1"],"styl":"mroczny","efekty":["dym":1]],["typ":"styl","elementy":["1"],"styl":"mroczny","sila":2],["typ":"styl","elementy":["D1"],"styl":"mroczny"]] as [[String:Any]] {no = await propose(bad);check(no != nil && desk.got==nil,"odmowa stylu \(bad)")}
    let base = text(await call("zmierz_obraz",["elementy":["1"]])),tried = text(await call("zmierz_obraz",["elementy":["1"],"styl":"mroczny"]));check(base != tried && !tried.isEmpty && desk.project==p,"próba stylu w pomiarze \(base) \(tried)")
    no = await propose(["typ":"zapisz_styl","element":"2","nazwa":"Nowy"]);check(no != nil,"ujęcie bez wyglądu")
    desk.project.clips[1].grade.contrast = 0.2;no = await propose(["typ":"zapisz_styl","element":"2","nazwa":"Nowy"]);check(no==nil && desk.got!.keeps.map{$0.name}==["Nowy"] && shelf.own.count==1,"styl czeka na zgodę \(no ?? "")");desk.project = p
    print("OK • asystent i style: lista, cały film, własny styl, próba, odmowy, zapis za zgodą")

    no = await propose(["typ":"stabilizacja","element":"1","sila":0.6],["typ":"wiatr","element":"1","sila":0.5],["typ":"sciszanie","element":"D1","sila":0.7],["typ":"tylko_do_montazu","element":"D1"])
    check(no==nil && desk.got!.result.clips[0].steady==0.6 && desk.got!.result.clips[0].wind==0.5 && desk.got!.result.layers[0].duck==0.7 && desk.got!.result.layers[0].guide==true && desk.got!.lines.count==4,"obraz i dźwięk \(no ?? "")")
    no = await propose(["typ":"zamien","element":"1","z":"3"]);check(no==nil && desk.got!.result.clips.map{$0.id}==[p.clips[2].id,p.clips[1].id,p.clips[0].id],"zamiana \(no ?? "")")
    no = await propose(["typ":"podmien","element":"1","film":"F2","od":2.0]);let r = desk.got?.result.clips[0];check(no==nil && r?.path==b.path && r?.start==2 && abs((r?.length ?? 0)-2)<0.02 && desk.got!.result.sameCuts(p)==false,"podmiana \(no ?? "")");check(desk.got!.shown.joined().contains("b") && !desk.got!.lines.joined().contains("b.mov"),"nazwa filmu tylko dla użytkownika")
    no = await propose(["typ":"zapisz_wersje","element":"2","nazwa":"Przed"],["typ":"kolor","element":"2","korekcja":["temperatura":0.3]]);check(no==nil && desk.got!.result.clips[1].looks.first?.from.temperature==0 && desk.got!.result.clips[1].grade.temperature==0.3,"wersja przed zmianą \(no ?? "") \(desk.got?.result.clips[1].looks.first?.from.temperature ?? -9)")
    desk.project = desk.got!.result;no = await propose(["typ":"wersja_koloru","element":"2","numer":1]);check(no==nil && desk.got!.result.clips[1].grade.temperature==0,"powrót do wersji \(no ?? "")");desk.project = p
    no = await propose(["typ":"metronom","tempo_bpm":100,"pierwszy_s":0.5,"takt":4]);check(no==nil && desk.got!.result.metro==Metro(bpm:100,from:0.5,bar:4),"metronom \(no ?? "")");desk.project = desk.got!.result
    let seen = text(await call("odczytaj_montaz"));check(seen.contains("rytm") && seen.contains("0.5"),"rytm w montażu");desk.project = p
    no = await propose(["typ":"kadr","element":"1","kadr_koniec":["powiekszenie":1.1]]);check(no==nil && desk.got!.result.clips[0].framingEnd(Slot(format:p.format,pane:nil))?.zoom==1.1,"ruch kadru \(no ?? "")")
    for bad in [["typ":"stabilizacja","element":"D1","sila":0.5],["typ":"stabilizacja","element":"1"],["typ":"wiatr","element":"1","sila":-1],["typ":"sciszanie","element":"1","sila":0.5],["typ":"zamien","element":"1","z":"1"],["typ":"podmien","element":"1","film":"F7","od":0],["typ":"podmien","element":"1","film":"F1","od":100],["typ":"wersja_koloru","element":"1","numer":1],["typ":"metronom","tempo_bpm":5],["typ":"wiatr","element":"1","sila":0.5,"klucz":"x"]] as [[String:Any]] {no = await propose(bad);check(no != nil && desk.got==nil,"odmowa \(bad)")}
    desk.range = 0..<1;no = await propose(["typ":"stabilizacja","element":"1","sila":0.5]);check(no != nil,"poza zakresem");no = await propose(["typ":"zamien","element":"1","z":"3"]);check(no != nil,"zamiana poza zakresem")
    print("OK • asystent: stabilizacja, wiatr, ściszanie, zamiana, podmiana, wersje koloru, metronom, ruch kadru, odmowy")
}
