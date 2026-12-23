import Foundation

// What the user likes in every film, in short sentences. Kept only on this Mac and only after the user agrees.
struct Habit:Codable,Equatable,Identifiable {
    var id = UUID()
    var text:String
    var on = true
}
@MainActor final class Habits:ObservableObject {
    struct Offer:Equatable,Identifiable {let id = UUID();let text:String;let why:String}
    nonisolated static let most = 20,length = 160
    private static let key = "assistantHabits"
    @Published private(set) var all:[Habit]
    // One at a time, so nothing changes under the user's finger.
    @Published private(set) var offer:Offer?
    private var refused = Set<String>()
    private let store:UserDefaults
    init(store:UserDefaults = .standard) {
        self.store = store
        let read = store.data(forKey:Habits.key).flatMap{try? JSONDecoder().decode([Habit].self,from:$0)} ?? []
        all = Array(read.compactMap{h in Habits.clean(h.text).map{Habit(id:h.id,text:$0,on:h.on)}}.prefix(Habits.most))
    }
    nonisolated static func clean(_ raw:String)->String? {
        let t = raw.split(whereSeparator:{$0.isWhitespace || $0.isNewline}).joined(separator:" "),c = Proposal.text(t,length)
        return c.count<3 ? nil:c
    }
    private func same(_ a:String,_ b:String)->Bool {a.compare(b,options:[.caseInsensitive,.diacriticInsensitive]) == .orderedSame}
    // What the assistant reads.
    var told:[String] {all.filter{$0.on}.map{$0.text}}
    func suggest(_ raw:String,why:String) throws->Offer {
        guard raw.count<=Habits.length,let t = Habits.clean(raw) else {throw Failure.message(tr("Zasada to jedno krótkie zdanie, od 3 do \(Habits.length) znaków."))}
        guard offer==nil else {throw Failure.message(tr("Poprzednia zasada czeka jeszcze na decyzję użytkownika."))}
        guard !all.contains(where:{same($0.text,t)}) else {throw Failure.message(tr("Ta zasada jest już na liście użytkownika."))}
        guard !refused.contains(t.lowercased()) else {throw Failure.message(tr("Użytkownik nie chce zapamiętać tej zasady. Nie proponuj jej ponownie."))}
        guard all.count<Habits.most else {throw Failure.message(tr("Lista zasad jest pełna. Użytkownik musi najpierw coś usunąć."))}
        let o = Offer(text:t,why:Proposal.text(why,200));offer = o;return o
    }
    // The user may correct the words before agreeing. Returns what was kept.
    @discardableResult func decide(_ id:UUID,_ yes:Bool,text:String? = nil)->String? {
        guard let o = offer,o.id==id else {return nil}
        if !yes {refused.insert(o.text.lowercased());offer = nil;return nil}
        guard let t = add(text ?? o.text) else {return nil}
        offer = nil;return t
    }
    @discardableResult func add(_ raw:String)->String? {
        guard all.count<Habits.most,let t = Habits.clean(raw) else {return nil}
        if !all.contains(where:{same($0.text,t)}) {all.append(Habit(text:t));keep()}
        return t
    }
    func edit(_ id:UUID,_ raw:String) {
        guard let i = all.firstIndex(where:{$0.id==id}),let t = Habits.clean(raw),t != all[i].text else {return}
        all[i].text = t;keep()
    }
    func use(_ id:UUID,_ on:Bool) {if let i = all.firstIndex(where:{$0.id==id}) {all[i].on = on;keep()}}
    func remove(_ id:UUID) {all.removeAll{$0.id==id};keep()}
    private func keep() {
        if all.isEmpty {store.removeObject(forKey:Habits.key)} else if let d = try? JSONEncoder().encode(all) {store.set(d,forKey:Habits.key)}
    }
}
