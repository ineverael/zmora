import Foundation

// What a project remembers for the assistant beside its history: the user's own note and the proposals the user did not want.
struct Memory:Codable,Equatable {
    struct Refused:Codable,Equatable {var date:Date,title:String}
    static let length = 2000,entry = 300,most = 20
    var note = ""
    var refused:[Refused] = []
    var empty:Bool {note.isEmpty && refused.isEmpty}
    var valid:Bool {note.count<=Memory.length && refused.count<=Memory.most && refused.allSatisfy{!$0.title.isEmpty && $0.title.count<=80}}
    // Lines stay lines. Nothing invisible gets in.
    static func clean(_ raw:String)->String {
        let rows = raw.replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:.newlines).map{Proposal.text($0,Memory.length)}
        return String(rows.joined(separator:"\n").trimmingCharacters(in:.whitespacesAndNewlines).prefix(Memory.length))
    }
}
extension Project {
    // The montage alone. Words about it change nothing in the film, so a waiting proposal stays good when only they change.
    var apart:Project {guard memory != nil else {return self};var p = self;p.memory = nil;return p}
    var remembers:Bool {memory?.empty==false}
    private mutating func keep(_ m:Memory) {memory = m.empty ? nil:m}
    mutating func write(note raw:String) {var m = memory ?? Memory();m.note = Memory.clean(raw);keep(m)}
    mutating func refuse(_ title:String,now:Date = Date()) {
        let t = Proposal.text(title,80);guard !t.isEmpty else {return}
        var m = memory ?? Memory();m.refused = Array((m.refused+[Memory.Refused(date:now,title:t)]).suffix(Memory.most));keep(m)
    }
    mutating func forgetRefused() {var m = memory ?? Memory();m.refused = [];keep(m)}
    // What the user did since an earlier moment, in the words of the timeline from that moment. Names of files stay here.
    func edits(since old:Project,in range:Range<Double>? = nil)->[String] {
        var out:[String] = []
        if old.format != format {out.append("Format "+old.format.rawValue+" → "+format.rawValue)}
        if old.fps != fps {out.append("Film \(old.fps) → \(fps) kl./s")}
        let names = old.numbers
        for x in old.differences(to:self) where range.map({x.from<$0.upperBound && x.to>$0.lowerBound}) ?? true {
            var who = ""
            if case .item(let id) = x.row,let n = names[id] {who = n+", "}
            out.append(x.text.replacingOccurrences(of:" do usunięcia",with:": usunięcie")+" ("+who+"na osi od "+Planned.seconds(x.from)+")")
        }
        if range==nil {let n = Set(library.map{$0.path}).subtracting(old.library.map{$0.path}).count;if n>0 {out.append("Do biblioteki doszło filmów i zdjęć: \(n)")}}
        return out
    }
}
extension Past {
    // For the assistant, in its own words with labels in place of names of files.
    func told(lines:Bool)->[String:Any] {
        var d:[String:Any] = ["tytul":title,"kiedy":date.formatted(.iso8601),"stan":Proposal.State.przyjeta.rawValue]
        if let left,!left.isEmpty {d["pominiete_przez_uzytkownika"] = left.map{Change.Part(rawValue:$0)?.title ?? $0}}
        if lines,let said {d["zmiany"] = said}
        return d
    }
}
// Between the assistant and the note of the open project. The montage last read stays only in the memory of the program.
@MainActor final class ProjectDesk:ObservableObject {
    struct Offer:Equatable,Identifiable {let id = UUID();let text:String;let why:String}
    nonisolated static let told = 10,edits = 20
    @Published private(set) var offer:Offer?
    private(set) var seen:Project?
    private var refused = Set<String>()
    // Another project has been opened.
    func leave() {seen = nil;offer = nil;refused = []}
    func saw(_ p:Project) {seen = p.apart}
    static func history(_ r:Reach)->[[String:Any]] {r.project.past.suffix(told).reversed().map{$0.told(lines:r.range==nil)}}
    // Everything the project remembers. Reading it starts counting the user's changes anew.
    func read(_ r:Reach)->[String:Any]? {
        var d:[String:Any] = [:]
        let past = ProjectDesk.history(r);if !past.isEmpty {d["przyjete_propozycje"] = past}
        if let m = r.memory {
            if !m.note.isEmpty {d["notatka_uzytkownika"] = m.note}
            if !m.refused.isEmpty {d["odrzucone_propozycje"] = m.refused.suffix(ProjectDesk.told).reversed().map{["tytul":$0.title,"kiedy":$0.date.formatted(.iso8601)]}}
        }
        if let old = seen {
            let all = r.project.edits(since:old,in:r.range)
            if !all.isEmpty {d["zmiany_uzytkownika_od_odczytu"] = Array(all.prefix(ProjectDesk.edits))+(all.count>ProjectDesk.edits ? ["i jeszcze \(all.count-ProjectDesk.edits)"]:[])}
        }
        saw(r.project);return d.isEmpty ? nil:d
    }
    func suggest(_ raw:String,why:String,note:String) throws->Offer {
        let t = Memory.clean(raw)
        guard raw.count<=Memory.entry,t.count>=3 else {throw Failure.message("Wpis do notatki ma od 3 do \(Memory.entry) znaków.")}
        guard offer==nil else {throw Failure.message("Poprzedni wpis czeka jeszcze na decyzję użytkownika.")}
        guard note.range(of:t,options:[.caseInsensitive,.diacriticInsensitive])==nil else {throw Failure.message("To jest już w notatce projektu.")}
        guard !refused.contains(t.lowercased()) else {throw Failure.message("Użytkownik nie chce tego wpisu. Nie proponuj go ponownie.")}
        guard note.count+t.count+1<=Memory.length else {throw Failure.message("Notatka projektu jest pełna. Użytkownik musi ją najpierw skrócić.")}
        let o = Offer(text:t,why:Proposal.text(why,200));offer = o;return o
    }
    // The user may correct the words first. Returns the whole new note, or nothing when it stays as it was.
    func decide(_ id:UUID,_ yes:Bool,text:String,note:String)->String? {
        guard let o = offer,o.id==id else {return nil}
        if !yes {refused.insert(o.text.lowercased());offer = nil;return nil}
        let t = Memory.clean(text),new = note.isEmpty ? t:note+"\n"+t
        guard t.count>=3,new.count<=Memory.length else {return nil}
        offer = nil;return new
    }
}
