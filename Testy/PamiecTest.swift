import Foundation

@MainActor private final class Desk:AssistantHost {
    var project = Project(),framesAllowed = false,filtersOnCPU = false,proposalState:(id:UUID,state:Proposal.State)?,habits:Habits?,notes:[String] = []
    init(_ h:Habits?) {habits = h}
    func reach() throws->Reach {Reach(project,nil)}
    func receive(_ p:Proposal) throws {}
    func log(_ t:String) {notes.append(t)}
}
@MainActor func testHabits(_ dir:URL) async throws {
    let name = "zmora-test-"+UUID().uuidString,store = UserDefaults(suiteName:name)!;defer {store.removePersistentDomain(forName:name)}
    let h = Habits(store:store),desk = Desk(h),s = Assistant(host:desk)
    func text(_ r:[String:Any])->String {((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""}
    func bad(_ r:[String:Any])->Bool {r["isError"] as? Bool==true}
    func offer(_ t:String,_ why:String = "Trzy razy prosisz o to samo") async->[String:Any] {await s.call("zaproponuj_zasade",["zasada":t,"powod":why])}
    func rules() async->[String]? {((try? JSONSerialization.jsonObject(with:Data(text(await s.call("odczytaj_montaz",[:])).utf8))) as? [String:Any])?["zasady_uzytkownika"] as? [String]}

    // Nothing is kept, or told, before the user agrees.
    var r = await offer("Mało przejść,\n  ciemny kolor");check(!bad(r) && text(r).contains("czeka"),"propozycja \(text(r))")
    check(h.offer?.text=="Mało przejść, ciemny kolor" && h.all.isEmpty && Habits(store:store).all.isEmpty,"bez zgody nic nie zapisane")
    var told = await rules();check(told==nil,"asystent nie dostaje niezatwierdzonej")
    r = await offer("Coś innego");check(bad(r) && h.offer?.text=="Mało przejść, ciemny kolor","jedna naraz")
    h.decide(UUID(),true);check(h.all.isEmpty && h.offer != nil,"obca decyzja")
    check(h.decide(h.offer!.id,true,text:"Mało przejść i ciemny kolor")=="Mało przejść i ciemny kolor" && h.offer==nil,"zgoda z poprawką")
    told = await rules();check(told==["Mało przejść i ciemny kolor"] && Habits(store:store).all==h.all,"zapisana i podana")
    r = await offer("MAŁO przejść i ciemny kolor");check(bad(r),"powtórka")

    // Refusal is remembered, and so is every wrong shape.
    r = await offer("Zawsze kaseta");h.decide(h.offer!.id,false);check(h.all.count==1 && h.offer==nil,"odmowa");r = await offer("Zawsze kaseta");check(bad(r) && h.offer==nil,"drugi raz nie pyta")
    for t in ["","ab",String(repeating:"a",count:161)] {r = await offer(t);check(bad(r) && h.offer==nil,"zły tekst \(t.count)")}
    r = await s.call("zaproponuj_zasade",["zasada":5]);check(bad(r),"liczba");r = await s.call("zaproponuj_zasade",["zasada":"Dobra zasada","zgoda":true]);check(bad(r) && h.offer==nil,"asystent nie zgodzi się sam")

    // The user's own list.
    let id = h.all[0].id;h.use(id,false);told = await rules();check(told==nil && Habits(store:store).all[0].on==false,"wyłączona");h.use(id,true)
    h.edit(id,"Cięcia na mocne uderzenia");h.edit(id," ");check(h.told==["Cięcia na mocne uderzenia"],"poprawka");h.add("cięcia na mocne uderzenia");check(h.all.count==1,"bez powtórek")
    for i in 0..<30 {h.add("Zasada numer \(i)")};check(h.all.count==Habits.most,"granica");r = await offer("Jeszcze jedna");check(bad(r),"pełna lista")
    for x in h.all {h.remove(x.id)};check(h.told.isEmpty && Habits(store:store).all.isEmpty,"usunięte")
    store.set(Data("zepsute".utf8),forKey:"assistantHabits");check(Habits(store:store).all.isEmpty,"zepsuty zapis")
    desk.habits = nil;r = await offer("Bez listy");check(bad(r),"bez listy")
    check(Chat.title("zaproponuj_zasade") != "Pracuję" && Assistant.guidance.contains("zasady_uzytkownika"),"opis dla asystenta")
    print("OK • zapamiętany styl: tylko za zgodą, poprawki, odmowa, granice, zapis")
}
