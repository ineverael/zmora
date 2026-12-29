import Foundation
import AVFoundation

@MainActor private final class Desk:AssistantHost {
    var project:Project,got:Proposal?,store:SmoothStore?,consent = true
    var framesAllowed:Bool {consent}
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    var made:SmoothStore? {store}
    init(_ p:Project){project = p}
    func reach() throws->Reach {Reach(project,nil)}
    func receive(_ p:Proposal) throws {got = p}
    func log(_ t:String){}
}
// The newest colour tools as the assistant reads and proposes them: found places, curves of hue, another sky.
@MainActor func testColourTalk(_ dir:URL) async throws {
    let film = dir.appendingPathComponent("niebo-ai.mov");try await DrawnScenes.skies[1].film(film,40);let s0 = try await Movie.probe(film)
    var p = Project();p.addSource(s0);try p.appendExcerpt(s0,from:0.1,to:1.1);let folder = dir.appendingPathComponent("AI")
    let desk = Desk(p);desk.store = SmoothStore(folder:folder);let s = Assistant(host:desk);FoundShelf.shared.forget()
    func ask(_ n:String,_ d:[String:Any] = [:]) async throws->[String:Any] {
        let r = try await s.call(n,n=="odczytaj_montaz" ? d:d.merging(["wersja":Reach(desk.project,nil).revision]){$1}),t = (r["content"] as? [[String:Any]])?.first?["text"] as? String ?? ""
        if r["isError"] as? Bool==true {throw Failure.message(t)};return try JSONSerialization.jsonObject(with:Data(t.utf8)) as! [String:Any]
    }
    func offer(_ c:[String:Any]) async throws->[String] {_ = try await ask("zaproponuj_zmiany",["tytul":"Test","uzasadnienie":"Test","zmiany":[c["elementy"]==nil ? c.merging(["element":"1"]){a,_ in a}:c]]);return desk.got!.lines}
    func refused(_ c:[String:Any]) async->String? {do {_ = try await offer(c);return nil} catch {return error.localizedDescription}}
    func first() async throws->[String:Any] {((try await ask("odczytaj_montaz"))["elementy"] as! [[String:Any]])[0]}
    func colour(_ g:[String:Any])->[String:Any] {["typ":"kolor","korekcja":g]}
    // Curves of hue.
    var lines = try await offer(colour(["krzywe_barw":["odcien_nasycenie":[[170,0],[210,0.4],[250,0]]]]))
    var made = desk.got!.result.clips[0].grade;check(made.hues?[.vivid].count==3 && abs(made.hues![.vivid][1].x-210.0/360)<1e-9 && abs(made.hues![.vivid][1].y-0.7)<1e-9 && lines[0].contains("krzywa barw"),"krzywa z propozycji \(lines)")
    desk.project.clips[0].grade = made;let told = (try await first())["korekcja"] as! [String:Any],curve = (told["krzywe_barw"] as? [String:Any])?["odcien_nasycenie"] as? [[Double]];check(curve?[1]==[210,0.4],"krzywa w odczycie \(told)")
    _ = try await offer(colour(["kontrast":0.1]));check(desk.got!.result.clips[0].grade.hues==made.hues,"krzywe użytkownika zostają")
    lines = try await offer(colour(["krzywe_barw":["odcien_nasycenie":[[Double]]()]]));check(desk.got!.result.clips[0].grade.hues==nil && lines[0].contains("usunięta"),"usunięta krzywa \(lines)")
    for bad in [["odcien_x":[[1,0]]],["odcien_odcien":[[400,0]]],["jasnosc_nasycenie":[[0.5,0.1]]],["odcien_jasnosc":[[1,2]]]] as [[String:[[Double]]]] {check(await refused(colour(["krzywe_barw":bad])) != nil,"zła krzywa \(bad)")}
    desk.project = p
    // Found places, before anything was looked for.
    let sky:[String:Any] = ["typ":"niebo","nazwa":"Niebo","korekcja":["ekspozycja":-0.4]],thing:[String:Any] = ["typ":"obiekt","nazwa":"Dom","klikniecia":[["t":0.5,"punkty":[["x":0.4,"y":0.7],["x":0.1,"y":0.2,"odejmij":true]]]],"korekcja":["nasycenie":0.2]]
    lines = try await offer(colour(["maski":[sky,thing]]));made = desk.got!.result.clips[0].grade;let clicks = made.masks[1].first.clicks!
    check(made.masks[0].first.kind == .sky && clicks.count==1 && abs(clicks[0].t-0.6)<1e-9 && clicks[0].touches.map{$0.inside}==[true,false],"miejsca w propozycji \(lines) \(clicks)")
    let look = ((try await ask("zmierz_obraz",["elementy":["1"],"probki":2,"korekcja":["maski":[sky]]]))["pomiary"] as! [[String:Any]])[0];check(look["bez_ksztaltu"] as? [Int]==[1] && look["miejsca"]==nil,"pomiar mówi, że nieba jeszcze nie ma")
    do {_ = try await ask("pokaz_klatki",["element":"1","maska":1,"korekcja":["maski":[sky]]]);check(false,"klatka bez kształtu")} catch {check(error.localizedDescription.contains("jeszcze nie znalazła"),"klatka: \(error.localizedDescription)")}
    // What was written goes back unchanged, also when only the colour of the place changes. Clicks between frames keep their exact moment.
    desk.project.clips[0].grade = made;desk.project.clips[0].grade.masks[1].first.clicks![0].t = 0.6123456;let exact = desk.project.clips[0].grade.masks[1].first.clicks
    var read = try await first();check(read["bez_ksztaltu"] as? [Int]==[1,2],"miejsca czekają \(read["bez_ksztaltu"] ?? "")");var list = (read["korekcja"] as! [String:Any])["maski"] as! [[String:Any]]
    list[1]["korekcja"] = ["nasycenie":0.5];_ = try await offer(colour(["maski":list]));check(desk.got!.result.clips[0].grade.masks[1].first.clicks==exact && desk.got!.result.clips[0].grade.masks[0]==desk.project.clips[0].grade.masks[0],"kliknięcia co do ułamka")
    list[1]["klikniecia"] = nil;_ = try await offer(colour(["maski":list]));check(desk.got!.result.clips[0].grade.masks[1].first.clicks==exact,"pominięte kliknięcia zostają")
    var lone = thing;lone["klikniecia"] = nil;desk.project = p;check(await refused(colour(["maski":[lone]]))?.contains("klikniecia")==true,"obiekt bez kliknięć")
    lone["klikniecia"] = [["t":9,"punkty":[["x":0.4,"y":0.7]]]];check(await refused(colour(["maski":[lone]])) != nil,"kliknięcie poza ujęciem");lone["klikniecia"] = [["t":0.5,"punkty":[["x":0.4,"y":0.7,"odejmij":true]]]];check(await refused(colour(["maski":[lone]])) != nil,"samo odejmowanie")
    // Distance needs the model, but what the user already has may stay.
    let deep:[String:Any] = ["typ":"glebia","glebia":["od":0.5,"do":1,"miekkosc":0.2],"korekcja":["ekspozycja":-0.2]]
    if !DepthShelf.shared.ready {check(await refused(colour(["maski":[deep]]))?.contains("modelu")==true,"głębia bez modelu");check((try await ask("odczytaj_montaz"))["model_glebi"] as? Bool==false,"brak modelu w odczycie")}
    var a = Area.fresh(.depth);a.band = DepthBand(from:0.1,to:0.3,soft:0.1);var m = Mask(a);m.grade.exposure = 0.3;desk.project.clips[0].grade.masks = [m];read = try await first();list = (read["korekcja"] as! [String:Any])["maski"] as! [[String:Any]]
    check((list[0]["glebia"] as? [String:Double])==["od":0.1,"do":0.3,"miekkosc":0.1],"głębia w odczycie");_ = try await offer(colour(["maski":[deep]]));check(desk.got!.result.clips[0].grade.masks[0].first.band==DepthBand(from:0.5,to:1,soft:0.2),"zakres głębi")
    // Another sky.
    desk.project = p;lines = try await offer(["typ":"podmien_niebo","niebo":"zachod","swiatlo_na_ziemi":0.5]);var n = desk.got!.result.clips[0]
    check(n.sky?.kind == .sunset && n.sky?.match==0.5 && n.sky?.at==n.start && n.grade==p.clips[0].grade && lines==["Ujęcie 1 • nowe niebo: zachód słońca, światło na ziemi 0,50"],"niebo w propozycji \(lines)")
    desk.project.clips[0] = n;read = try await first();check((read["nowe_niebo"] as? [String:Any])?["niebo"] as? String=="zachod" && (read["nowe_niebo"] as? [String:Any])?["gotowe"] as? Bool==false,"niebo w odczycie \(read["nowe_niebo"] ?? "")")
    lines = try await offer(["typ":"podmien_niebo","elementy":["1"],"za_kamera":false,"w_pionie":0.2]);let next = desk.got!.result.clips[0].sky!;check(next.still && next.y==0.2 && next.kind == .sunset && next.match==0.5,"reszta ustawień nieba zostaje \(lines)")
    lines = try await offer(["typ":"podmien_niebo","niebo":"brak"]);check(desk.got!.result.clips[0].sky==nil,"nagrane niebo \(lines)")
    desk.project = p;for bad in [["wielkosc_nieba":2],["niebo":"zielone"],["niebo":"brak","odbij":true],["niebo":"czyste","jasnosc_nieba":5],[:],["niebo":"czyste","film":"F1"]] as [[String:Any]] {check(await refused(bad.merging(["typ":"podmien_niebo"]){a,_ in a}) != nil,"złe niebo \(bad)")}
    // Ready masks are measured, and the certainty of the movement is told.
    desk.project.clips[0] = n;desk.project.clips[0].grade.masks = [Mask(Area.fresh(.sky))];desk.project.clips[0].grade.masks[0].grade.exposure = -0.3
    let prep = PrepStore(folder:folder);for need in await desk.project.preps() {try await prep.make(need)};prep.load(await desk.project.preps())
    read = try await first();let about = read["nowe_niebo"] as? [String:Any];check(read["bez_ksztaltu"]==nil && about?["gotowe"] as? Bool==true && (about?["ruch_pewny"] as? Double ?? 0)>0.9,"gotowe niebo \(about ?? [:])")
    let place = (((try await ask("zmierz_obraz",["elementy":["1"],"probki":2]))["pomiary"] as! [[String:Any]])[0]["miejsca"] as? [[String:Any]])?[0];check((place?["udzial"] as? Double ?? 0)>0.2 && place?["typ"] as? String != nil,"zmierzone niebo \(place ?? [:])")
    desk.consent = false;do {_ = try await ask("pokaz_klatki",["element":"1"]);check(false,"klatki bez zgody")} catch {}
    // The words the assistant reads about it.
    for w in ["podmien_niebo","krzywe_barw","bez_ksztaltu","model_glebi"] {check(Assistant.guidance.contains(w),"opis: \(w)")}
    n.sky = nil
    print("OK • asystent: krzywe barw, obiekt, niebo, głębia i nowe niebo")
}
