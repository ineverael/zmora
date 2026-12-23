import Foundation
import AVFoundation
import CryptoKit

@MainActor private final class Bench:AssistantHost {
    var project:Project,framesAllowed = false,filtersOnCPU = false,got:Proposal?,made:SmoothStore?,brush:Painter?
    var painter:Painter? {brush}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    init(_ p:Project,_ s:SmoothStore) {project = p;made = s}
    func reach() throws->Reach {Reach(project,nil)}
    func receive(_ p:Proposal) throws {got = p}
    func log(_ t:String) {}
}
private struct Grey:Painter {let side = 64;func paint(_ p:[Float],_ h:[Float]) async throws->[Float] {[Float](repeating:0.5,count:p.count)}}
private func words(_ r:[String:Any])->String {(r["content"] as? [[String:Any]] ?? []).compactMap{$0["text"] as? String}.joined(separator:" ")}
private func told(_ r:[String:Any])->[String:Any] {((r["content"] as? [[String:Any]])?.first?["text"] as? String).flatMap{try? JSONSerialization.jsonObject(with:Data($0.utf8))} as? [String:Any] ?? [:]}
private func wrong(_ r:[String:Any])->Bool {r["isError"] as? Bool==true}
private func texture(_ x:Double,_ y:Double)->(Double,Double,Double) {let g = Wood.at(x+900,y+900);return (g,0.45+0.15*Wood.soft((x+900)/40,(y+900)/40),0.42)}

@MainActor func testEraseAssistant(_ dir:URL) async throws {
    // Lost and pointed at again: one way, in the numbers of the first.
    let t = (0..<60).map{Double($0)/30};func x(_ t:Double)->Double {0.3+0.1*t}
    var e = Erase(x:x(0.5),y:0.5,width:0.1,height:0.1);let cut = t.filter{$0<1}
    e.trail = Trail(from:0.5,width:0.1,height:0.1,times:cut,xs:cut.map{x($0)},ys:cut.map{_ in 0.5},sizes:cut.map{_ in 1},lost:1)
    let rest = t.filter{$0>=0.8};func more(_ from:Double)->Trail {Trail(from:from,width:0.2,height:0.2,times:rest.filter{$0>from-0.35},xs:rest.filter{$0>from-0.35}.map{x($0)+0.02},ys:rest.filter{$0>from-0.35}.map{_ in 0.52},sizes:rest.filter{$0>from-0.35}.map{_ in 1},lost:nil)}
    var whole = e;try whole.rejoin(more(1.2),CGRect(x:x(1.2)-0.05,y:0.45,width:0.1,height:0.1));let way = whole.trail!
    check(way.lost==nil && way.valid && zip(way.times,way.times.dropFirst()).allSatisfy{$0<$1} && way.times.allSatisfy{abs(way.at($0).x-x($0))<0.003 && abs(way.at($0).size-1)<0.02},"droga po wskazaniu \(way.times.map{way.at($0).x-x($0)}.max() ?? 9)")
    var far = e;check((try? far.rejoin(more(1.8),CGRect(x:0.4,y:0.45,width:0.1,height:0.1)))==nil && far==e,"zbyt duża przerwa")
    // The assistant tries, sees numbers, proposes, takes back.
    var s = Scene(back:{t,x,y in texture(x+90*t,y)});s.thing = {_,x,y in hypot(x-320,y-180)<24};let u = dir.appendingPathComponent("a.mov");_ = try await s.film(u)
    var p = Project();p.addSource(try await Movie.probe(u));try p.appendExcerpt(p.library[0],from:0.2,to:2.2)
    let store = SmoothStore(folder:dir.appendingPathComponent("plynne")),h = Bench(p,store),a = Assistant(host:h);EraseShelf.shared.folder = dir.appendingPathComponent("proby")
    let names = Assistant.tools.compactMap{$0["name"] as? String};check(names.filter{$0=="sprawdz_usuniecie"}.count==1,"narzędzie")
    func version() async->String {told(await a.call("odczytaj_montaz",[:]))["wersja"] as? String ?? ""}
    let v = await version();var ask:[String:Any] = ["wersja":v,"element":"1","czas":1.0,"x":0.5,"y":0.5,"szerokosc":0.09,"wysokosc":0.16,"ksztalt":"owal"]
    for (k,x) in [("x",2.0 as Any),("szerokosc",0.001),("sposob","magia"),("ksztalt","serce"),("element","9"),("slad","T99"),("klatki",true),("sposob","dorysuj")] {var b = ask;b[k] = x;let r = await a.call("sprawdz_usuniecie",b);check(wrong(r),"zła wartość \(k)")}
    let need = await a.call("sprawdz_usuniecie",ask.merging(["sposob":"dorysuj"]){$1});check(words(need).contains("modelu AI"),"brak modelu nazwany")
    func trial(_ q:[String:Any]) async->[String:Any] {for _ in 0..<4 {let r = await a.call("sprawdz_usuniecie",q);if wrong(r) || told(r)["w_toku"] as? Bool==false {return r}};return [:]}
    let first = await trial(ask),d = told(first);check(d["dobry_wynik"] as? Bool==true && d["sposob"] as? String=="tlo" && d["proba"] as? String != nil && h.got==nil && h.project==p,"próba \(words(first))")
    check((first["content"] as? [[String:Any]])?.count==1,"bez zgody bez klatek")
    let again = Date();_ = await trial(ask);check(Date().timeIntervalSince(again)<0.5,"ta sama próba nie liczy się drugi raz")
    h.framesAllowed = true;let seen = await trial(ask.merging(["klatki":true]){$1});check((seen["content"] as? [[String:Any]])?.filter{$0["type"] as? String=="image"}.count==2,"klatki przed i po")
    func propose(_ c:[[String:Any]]) async->[String:Any] {h.got = nil;return await a.call("zaproponuj_zmiany",["wersja":await version(),"tytul":"t","uzasadnienie":"u","zmiany":c])}
    let label = d["proba"] as! String
    check(wrong(await propose([["typ":"usun_obiekt","element":"1","proba":"W99"]])),"odmowa próby");check(wrong(await propose([["typ":"usun_obiekt","element":"1"]])),"odmowa bez próby");check(wrong(await propose([["typ":"cofnij_usuniecie","element":"1","numer":1]])),"odmowa cofnięcia")
    let ok = await propose([["typ":"usun_obiekt","element":"1","proba":label]]);check(!wrong(ok) && h.got != nil && h.project==p,"propozycja \(words(ok))")
    let after = h.got!.result;check(after.clips[0].erased.count==1 && after.clips[0].erased[0].trail != nil,"po zastosowaniu")
    h.project = after;var list = told(await a.call("odczytaj_montaz",[:]))["elementy"] as? [[String:Any]] ?? [];var gone = list.first?["usuniete_obiekty"] as? [[String:Any]] ?? [];check(gone.first?["stan"] as? String=="jeszcze nie policzone" && gone.first?["sposob"] as? String=="tlo","odczyt \(gone)")
    let clean = EraseStore(folder:store.folder);for n in clean.missing(await after.eraseNeeds()) {_ = try await EraseMaker.make(n,in:clean)}
    list = told(await a.call("odczytaj_montaz",[:]))["elementy"] as? [[String:Any]] ?? [];gone = list.first?["usuniete_obiekty"] as? [[String:Any]] ?? [];check(gone.first?["stan"] as? String=="gotowe","stan \(gone)")
    check(wrong(await propose([["typ":"usun_obiekt","element":"1","proba":label]])),"ta sama próba dwa razy")
    let back = await propose([["typ":"cofnij_usuniecie","element":"1","numer":1]]);check(!wrong(back) && h.got!.result.clips[0].erased.isEmpty,"przywrócenie \(words(back))")
    print("OK • asystent: próba, klatki tylko za zgodą, propozycja, odczyt, przywrócenie, ponowne wskazanie")
    // The model: exact files only, nothing left after a failure, and drawing with a stand-in.
    func part(_ n:String,_ t:String)->(PaintModel.Part,Data) {let d = Data(t.utf8);return (PaintModel.Part(name:n,bytes:Int64(d.count),sha256:SHA256.hash(data:d).map{String(format:"%02x",$0)}.joined(),git:nil),d)}
    let (one,a1) = part("Manifest.json","{}"),(two,a2) = part("Data/w.bin","wagi");let m = PaintModel(folder:dir.appendingPathComponent("Modele"),parts:[one,two],base:URL(string:"https://example.invalid/m/")!)
    func left()->[String] {(try? FileManager.default.contentsOfDirectory(atPath:m.folder.path)) ?? []}
    let whatever:(URL) async throws->URL = {u in let o = u.deletingLastPathComponent().appendingPathComponent("gotowy-tmp");try FileManager.default.copyItem(at:u,to:o);return o}
    var asked:[String] = [];func refused(_ f:() async throws->Void) async->String {do {try await f();return ""} catch {return error.localizedDescription}}
    check(try m.painter()==nil && !m.ready,"nie ma modelu")
    let bad = await refused{try await m.get({u,_ in u.lastPathComponent=="w.bin" ? Data("zlo!".utf8):a1},prepare:whatever)};check(bad.contains("sumę kontrolną") && left().isEmpty && !m.ready,"zła suma \(bad) \(left())")
    let off = await refused{try await m.get({_,_ in throw URLError(.notConnectedToInternet)},prepare:whatever)};check(off.contains("internet") && left().isEmpty,"bez internetu")
    try await m.get({u,_ in asked.append(u.absoluteString);return u.lastPathComponent=="w.bin" ? a2:a1},prepare:whatever);check(m.ready && left()==["LaMa.mlmodelc"] && asked==["https://example.invalid/m/Manifest.json","https://example.invalid/m/Data/w.bin"],"model gotowy \(left()) \(asked)")
    asked=[];try await m.get({_,_ in asked.append("!");return a1},prepare:whatever);check(asked.isEmpty,"drugi raz bez pobierania")
    check((try? m.painter()) == nil,"zły model nie działa po cichu")
    // The same rule as git for the small file.
    let g = Data("test content\n".utf8);check(PaintModel.right(g,.init(name:"",bytes:Int64(g.count),sha256:nil,git:"d670460b4b4aece5915caf5c68d12f560a9fe3e4")) && !PaintModel.right(g,.init(name:"",bytes:Int64(g.count),sha256:nil,git:nil)),"suma git")
    h.project = p;h.brush = Grey();ask["wersja"] = await version();let drawn = await trial(ask.merging(["sposob":"dorysuj"]){$1});check(told(drawn)["sposob"] as? String=="dorysuj" && (told(drawn)["opis"] as? String)?.isEmpty==false,"dorysowanie zastępczym modelem \(words(drawn))")
    var q = p;q.clips[0].erased = [Erase(x:0.5,y:0.5,width:0.09,height:0.16,way:.drawn)];let wants = clean.missing(await q.eraseNeeds());let none = await refused{_ = try await EraseMaker.make(wants[0],in:clean)};check(none.contains("model"),"brak modelu przy liczeniu: \(none)");_ = try await EraseMaker.make(wants[0],in:clean,painter:Grey());check(clean.missing(await q.eraseNeeds()).isEmpty,"dorysowane")
    print("OK • model: suma kontrolna, brak internetu, jedno pobranie, dorysowanie zastępczym modelem")
}
