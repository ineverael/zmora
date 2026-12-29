import Foundation

@MainActor private final class Desk:AssistantHost {
    var project = Project(),framesAllowed = false,filtersOnCPU = false,proposalState:(id:UUID,state:Proposal.State)?,notes:[String] = []
    func reach() throws->Reach {throw Failure.message("Oś montażu jest pusta.")}
    func receive(_ p:Proposal) throws {}
    func log(_ t:String) {notes.append(t)}
}
// The assistant has to know everything it can do: one topic and one description for each type of change.
@MainActor func testSkills(_ dir:URL) async throws {
    let said = Assistant.guidance
    check(said.count<4000,"instrukcja mieści się w limicie: \(said.count)")
    for t in Topic.allCases {check(said.contains(t.rawValue),"instrukcja wymienia dział \(t.rawValue)");check(!t.title.isEmpty && !t.about.isEmpty && !t.rules.isEmpty && t.rules.allSatisfy{$0.count>20},"dział \(t.rawValue)")}
    for w in ["Zastosuj","wersja","zgod","od początku danego ujęcia","bez prośby","opis_dzialu","zasady_uzytkownika"] {check(said.contains(w),"instrukcja: \(w)")}
    // Types: the list given to the assistant, the catalogue and the code agree.
    let tools = Assistant.tools,names = tools.compactMap{$0["name"] as? String}
    func fields(_ n:String)->[String:Any] {((tools.first{$0["name"] as? String==n}!["inputSchema"] as! [String:Any])["properties"] as! [String:Any])}
    let change = (fields("zaproponuj_zmiany")["zmiany"] as! [String:Any])["items"] as! [String:Any],props = change["properties"] as! [String:Any],kind = props["typ"] as! [String:Any],types = kind["enum"] as! [String]
    check(types==Skills.types && Set(types).count==types.count,"każdy typ raz")
    check(Skills.all.allSatisfy{$0.text.count>5},"opisy typów");check(Set(Extra.types).isSubset(of:types),"nowsze typy w spisie \(Set(Extra.types).subtracting(types))")
    for t in types {check((kind["description"] as! String).contains(t+": "),"opis pola typ: \(t)")}
    for t in Topic.allCases {check(Skills.all.contains{$0.topic==t},"dział z typami \(t.rawValue)")}
    for t in ["transformacja","sciezka","wlacz_sciezke","zablokuj_sciezke","krzywa","przesun_zawartosc","przesun_ciecie","fragment_eksportu","dopasuj_muzyke"] {check(types.contains(t),"ścieżki: \(t)")}
    check(Skills.all.first{$0.type=="efekt"}!.text.contains("padaczką"),"ostrzeżenie o błyskach przy samym typie")
    // Every tool has a short description and a title in the conversation.
    for t in tools {let n = t["name"] as! String,d = t["description"] as! String;check(d.count<4000 && d.count>20,"opis narzędzia \(n): \(d.count)");check(Chat.title(n) != "Pracuję","tytuł narzędzia \(n)")}
    check(Set(names).count==names.count,"narzędzia bez powtórek")
    // The tool answers also with an empty timeline and with Zmora closed.
    let desk = Desk(),s = Assistant(host:desk)
    func text(_ r:[String:Any])->String {((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""}
    func bad(_ r:[String:Any])->Bool {r["isError"] as? Bool==true}
    var seen = Set<String>()
    for t in Topic.allCases {
        let r = await s.call("opis_dzialu",["dzial":t.rawValue]),d = try JSONSerialization.jsonObject(with:Data(text(r).utf8)) as! [String:Any],mine = d["typy_zmian"] as! [String:String]
        check(!bad(r) && (d["zasady"] as! [String])==t.rules && seen.isDisjoint(with:mine.keys),"dział \(t.rawValue)");seen.formUnion(mine.keys)
        check(text(Bridge.forward("opis_dzialu",["dzial":t.rawValue],to:NSTemporaryDirectory()+"nie-ma-\(getpid()).sock"))==text(r),"zamknięta Zmora: \(t.rawValue)")
    }
    check(seen==Set(types),"działy obejmują wszystkie typy")
    let none = await s.call("opis_dzialu",["dzial":"pogoda"]),empty = await s.call("opis_dzialu",[:]);check(bad(none) && bad(empty) && text(none).contains("kolor"),"nieznany dział")
    check(bad(Bridge.forward("odczytaj_montaz",[:],to:NSTemporaryDirectory()+"nie-ma-\(getpid()).sock")),"reszta narzędzi chce otwartej Zmory")
    check(desk.notes.count>=Topic.allCases.count,"ostatnie działania")
    print("OK • spis możliwości: \(types.count) typów, \(Topic.allCases.count) działów, instrukcja \(said.count) znaków")
}
