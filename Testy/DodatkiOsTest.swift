import Foundation

@MainActor private final class Desk:AssistantHost {
    var project:Project,range:Range<Double>?,shared:Set<String> = [],framesAllowed = true,filtersOnCPU = false,got:Proposal?
    var proposalState:(id:UUID,state:Proposal.State)? {got.map{($0.id,.czeka)}}
    init(_ p:Project) {project = p}
    func reach() throws->Reach {Reach(project,range,shared:shared)}
    func receive(_ p:Proposal) throws {got = p}
    func log(_ t:String) {}
}
// Tracks, places in the frame, curves and the exported part, as the assistant uses them.
@MainActor func testTracksByAssistant(_ dir:URL) async throws {
    let u = dir.appendingPathComponent("a.mov"),v = dir.appendingPathComponent("b.mov")
    async let one:Void = Lab.film(u,times:Lab.even(300,1000,30000),end:time(10),hz:{_ in 440},color:{_ in (0.3,0.4,0.5)})
    async let two:Void = Lab.film(v,times:Lab.even(300,1000,30000),end:time(10),hz:{_ in 440},color:{_ in (0.5,0.4,0.3)})
    _ = try await (one,two)
    let a = try await Movie.probe(u),b = try await Movie.probe(v);var p = Project();p.addSource(a);p.addSource(b)
    try p.appendExcerpt(a,from:1,to:4);try p.appendExcerpt(b,from:2,to:5);try p.appendExcerpt(a,from:5,to:8)
    _ = try p.addOverlay(b,from:6,to:7,at:0.5)
    let desk = Desk(p),helper = Assistant(host:desk),slot = Slot(format:p.format,pane:nil)
    func text(_ r:[String:Any])->String {((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""}
    func call(_ n:String,_ d:[String:Any] = [:]) async->[String:Any] {var d = d;if n != "odczytaj_montaz" {d["wersja"] = try! desk.reach().revision};return await helper.call(n,d)}
    func propose(_ list:[String:Any]...) async->String? {desk.got = nil;let r = await call("zaproponuj_zmiany",["tytul":"Próba","uzasadnienie":"Test","zmiany":list]);return r["isError"] as? Bool==true ? text(r):nil}
    func result()->Project {desk.got?.result ?? Project()}

    var no = await propose(["typ":"transformacja","element":"P1","rog":"prawy_dolny","skala":0.4,"krycie":0.8],["typ":"transformacja","element":"1","obrot":10,"poziomo":0.2,"odbicie":true])
    let small = result().layers.first?.clip.placing(slot) ?? Placing(),turned = result().clips.first?.placing(slot) ?? Placing()
    check(no==nil && small.scale==0.4 && small.x>0.2 && small.y>0.2 && small.opacity==0.8 && turned.turn==10 && turned.x==0.2 && turned.mirror && desk.got!.lines.count==2,"transformacja \(no ?? "") \(small)")
    check(p.differences(to:result()).filter{$0.text.contains("transformacja")}.count==2,"znak na osi")
    desk.project = result();no = await propose(["typ":"transformacja","element":"P1","wlacz":false]);check(no==nil && result().layers[0].clip.covers(slot),"wyzerowanie \(no ?? "")")
    let seen = text(await call("odczytaj_montaz"));check(seen.contains("transformacja") && seen.contains("glowna_sciezka") && seen.contains("zapas_nagrania_s") && seen.contains("\"sciezka\""),"odczyt")
    desk.project = p

    no = await propose(["typ":"sciezka","element":"2","na_sciezke":2,"start_na_osi":1]);var n = result()
    check(no==nil && n.clips.count==2 && n.layers.count==2 && n.rows(.video)[n.layers.first{$0.clip.id==p.clips[1].id}!.id]==1 && abs(n.length-6)<0.01,"ujęcie wyżej \(no ?? "")")
    check(p.differences(to:n).contains{$0.kind == .changed && $0.text=="Zmiana: ścieżka"} && !p.differences(to:n).contains{$0.kind == .removed},"przeniesienie to nie usunięcie")
    no = await propose(["typ":"sciezka","element":"P1","na_sciezke":0]);n = result();check(no==nil && n.clips.count==4 && n.layers.isEmpty,"na główną \(no ?? "")")
    no = await propose(["typ":"wlacz_sciezke","element":"P1","wlacz":false],["typ":"wlacz_sciezke","element":"1","wlacz":false,"czesc":"dzwiek"]);n = result();check(no==nil && n.layers[0].off && n.main.silent && !n.main.hidden,"wyłączanie \(no ?? "")")
    no = await propose(["typ":"zablokuj_sciezke","element":"1"]);check(no==nil && result().main.locked,"blokada \(no ?? "")")
    print("OK • asystent: transformacja, ścieżki, włączanie i blokada")

    no = await propose(["typ":"krzywa","element":"1","krzywa":"bohater"],["typ":"krzywa","element":"P1","krzywa":[["t":0,"predkosc":1],["t":0.5,"predkosc":0.5],["t":1,"predkosc":2]]])
    n = result();check(no==nil && Pace.word(n.clips[0])=="bohater" && n.layers[0].clip.inner.count==1 && n.layers[0].clip.speedEnd==2,"krzywe \(no ?? "")")
    no = await propose(["typ":"przesun_zawartosc","element":"2","o_s":1.5],["typ":"przesun_zawartosc","element":"P1","o_s":-1]);n = result()
    check(no==nil && abs(n.clips[1].start-3.5)<0.001 && abs(n.length-p.length)<0.001 && abs(n.layers[0].clip.start-5)<0.001,"zawartość \(no ?? "")")
    no = await propose(["typ":"przesun_ciecie","element":"2","o_s":0.5]);n = result();check(no==nil && abs(n.offset(1)-3.5)<0.001 && abs(n.length-p.length)<0.001,"cięcie \(no ?? "")")
    no = await propose(["typ":"fragment_eksportu","od":1,"do":4]);check(no==nil && result().part==1..<4,"fragment \(no ?? "")")
    desk.project = result();no = await propose(["typ":"fragment_eksportu","wlacz":false]);check(no==nil && result().chosen==nil,"cały film \(no ?? "")");desk.project = p
    no = await propose(["typ":"kolor","element":"1","korekcja":["wyostrzenie":0.3]]);check(no==nil && result().clips[0].grade.sharp==0.3 && desk.got!.lines.joined().contains("wyostrzenie"),"wyostrzenie \(no ?? "")")
    print("OK • asystent: krzywa, zawartość, cięcie, fragment, wyostrzenie")

    let bad:[[String:Any]] = [["typ":"transformacja","element":"P1"],["typ":"transformacja","element":"P1","rog":"srodek"],["typ":"transformacja","element":"P1","skala":9],["typ":"transformacja","element":"P1","rog":"lewy_dolny","poziomo":0.1],
        ["typ":"sciezka","element":"1"],["typ":"sciezka","element":"1","na_sciezke":0],["typ":"wlacz_sciezke","element":"1","wlacz":false],["typ":"wlacz_sciezke","element":"P1"],["typ":"krzywa","element":"1","krzywa":"zygzak"],
        ["typ":"krzywa","element":"1","krzywa":[["t":0.2,"predkosc":1],["t":1,"predkosc":1]]],["typ":"przesun_zawartosc","element":"1","o_s":60],["typ":"przesun_ciecie","element":"1","o_s":0.2],["typ":"przesun_ciecie","element":"P1","o_s":0.2],
        ["typ":"fragment_eksportu","od":3,"do":3],["typ":"dopasuj_muzyke","element":"1"],["typ":"dopasuj_muzyke","element":"D9"],["typ":"transformacja","element":"P1","skala":0.5,"inne":1]]
    for x in bad {no = await propose(x);check(no != nil && desk.got==nil,"odmowa \(x)")}
    no = await propose(["typ":"usun_fragment","element":"1","od":0,"do":1],["typ":"krzywa","element":"1","krzywa":"skok"]);check(no != nil,"krzywa razem z cięciem")
    // A locked track holds against the assistant, everything else still works.
    desk.project.main.locked = true
    no = await propose(["typ":"kolor","element":"1","korekcja":["kontrast":0.3]]);check(no?.contains("zablokowanej")==true,"blokada koloru \(no ?? "")")
    no = await propose(["typ":"usun_ujecie","element":"2"]);check(no != nil,"blokada usuwania");no = await propose(["typ":"przesun_ciecie","element":"2","o_s":0.2]);check(no != nil,"blokada cięcia")
    no = await propose(["typ":"transformacja","element":"P1","skala":0.5]);check(no==nil,"inna ścieżka działa \(no ?? "")")
    desk.project = p;desk.range = 0..<1;no = await propose(["typ":"transformacja","element":"1","skala":0.5]);check(no != nil,"poza zakresem")
    print("OK • asystent: odmowy, zablokowana ścieżka, zakres")
}
