import SwiftUI
import AVFoundation
import Combine

// The assistant's hands in the open montage. It only proposes. The user decides.
@MainActor final class Helper:ObservableObject,AssistantHost {
    private weak var m:Montage?
    let chat:Chat,memory = Habits()
    private var watch:AnyCancellable?,spare = UIBackgroundTaskIdentifier.invalid
    @Published private(set) var proposal:Proposal?
    @Published private(set) var wanted = Set<Change.Part>()
    @Published private(set) var chosen:Proposal?
    @Published private(set) var unfit:String?
    private(set) var skipped:[Change.Part] = []
    private(set) var proposalState:(id:UUID,state:Proposal.State)?
    // Pictures leave the phone only after a clear yes.
    @Published var framesAllowed = UserDefaults.standard.bool(forKey:"assistantFrames") {didSet {UserDefaults.standard.set(framesAllowed,forKey:"assistantFrames");asked = true}}
    @Published var asked = UserDefaults.standard.bool(forKey:"assistantFramesAsked") {didSet {UserDefaults.standard.set(asked,forKey:"assistantFramesAsked")}}
    var habits:Habits? {memory}
    // The note lies in the project. A change of it is not a change of the film, so a waiting proposal stays good.
    @Published private(set) var noteOffer:NextOffer?
    var note:Next? {m?.project.next}
    private var film:Project? {m.map{var p = $0.project;p.next = nil;return p}}
    func suggest(note raw:String) throws {
        let t = Next.clean(raw)
        guard t != (note?.text ?? "") else {throw Failure.message(t.isEmpty ? "Notatki i tak nie ma.":"Taka notatka już jest w projekcie.")}
        noteOffer = NextOffer(text:t)
    }
    func write(note raw:String) {objectWillChange.send();m?.remember(Next(raw))}
    // Nothing means that the user does not want it.
    func settle(_ o:NextOffer,_ text:String?) {
        guard noteOffer==o else {return}
        noteOffer = nil
        if let text {write(note:text);chat.tell(tr("Użytkownik zapisał notatkę „Co dalej”."))} else {chat.tell(tr("Użytkownik nie chce tej notatki „Co dalej”."))}
    }
    // Whether there is anything to come back to.
    var past:Bool {m.map{!$0.project.past.isEmpty || $0.project.next != nil} ?? false}
    // Only the searched words leave the phone, and only after the user's yes.
    let sounds:Sounds? = Sounds(folder:Shelf.films)
    @Published var searching = UserDefaults.standard.bool(forKey:"assistantSounds") {didSet {UserDefaults.standard.set(searching,forKey:"assistantSounds");sounds?.permit.on = searching}}
    var made:SmoothStore? {Montage.workshop}
    var filtersOnCPU:Bool {false}
    init(_ m:Montage) {
        self.m = m
        // The phone has no program of a subscription, only a key.
        let s = UserDefaults.standard
        if !Talker.keyed.contains(where:{$0.rawValue==s.string(forKey:"chatTalker")}) {s.set(Talker.claude.rawValue,forKey:"chatTalker")}
        chat = Helper.talker()
        sounds?.permit.on = searching;chat.host = self;chat.look()
        chat.aside = {[weak self] in self?.aim.told}
        m.changed = {[weak self] in self?.projectChanged()}
        watch = chat.$busy.removeDuplicates().sink {[weak self] on in self?.working(on)}
    }
    static func talker()->Chat {
        #if DEBUG
        if ProcessInfo.processInfo.environment["ZMORA_PROBA"] != nil {return Pretend.chat()}
        #endif
        return Chat()
    }
    // A dark screen puts the app to sleep and breaks the answer. A short trip to another app gets about half a minute.
    private func working(_ on:Bool) {
        Awake.keep("asystent",on)
        if on,spare == .invalid {spare = UIApplication.shared.beginBackgroundTask(withName:"Asystent") {[weak self] in MainActor.assumeIsolated {self?.rest()}}} else if !on {rest()}
    }
    private func rest() {if spare != .invalid {UIApplication.shared.endBackgroundTask(spare);spare = .invalid}}
    func reach() throws->Reach {
        guard let m,let film else {throw Failure.message(tr("Zmora się zamyka."))}
        guard !m.project.clips.isEmpty else {throw Failure.message(tr("Oś montażu jest pusta. Użytkownik musi najpierw dodać filmy."))}
        guard m.set else {throw Failure.message(tr("Zmora właśnie przygotowuje montaż. Spróbuj za kilka sekund."))}
        // Everything in the project was picked by the user, so all of it may be measured.
        return Reach(film,nil,shared:Set((m.project.library+m.project.music).map{$0.path}).subtracting(m.project.missing))
    }
    func receive(_ p:Proposal) throws {
        guard film==p.base else {throw Failure.message(tr("Montaż się zmienił. Odczytaj go ponownie."))}
        proposal = p;proposalState = (p.id,.czeka);pick(Set(p.parts))
    }
    func log(_ text:String) {}
    private func own() async->[Tunes.Tune] {await Tunes.all(Tunes.noises).sorted{$0.added<$1.added}}
    func ownSounds() async->[Double] {await own().map{$0.length}}
    func lend(_ name:String) async throws->(Clip,guide:Bool) {
        func plain(_ s:String)->String {s.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:nil).replacingOccurrences(of:"ł",with:"l")}
        let all = await own(),want = plain(name)
        var hit = all.first{plain($0.name)==want}
        if hit==nil,want.first=="x",let k = Int(want.dropFirst()),all.indices.contains(k-1) {hit = all[k-1]}
        if hit==nil {let some = all.filter{plain($0.name).contains(want)};if some.count==1 {hit = some[0]}}
        guard let hit else {throw Failure.message(tr("Nie ma jednego takiego dźwięku w „Moje dźwięki”. Zapytaj użytkownika o dokładną nazwę."))}
        let u = try await Tunes.lend(hit);return (try await Movie.probeSound(u),Picked.recorded(u.path))
    }
    func speech() async throws->[Said] {guard let m else {return []};return try await m.voice.film(m.project)}
    func recognise(_ which:[Int]) async throws->[[Hearing.Guess]] {
        let all = await own();var out:[[Hearing.Guess]] = [],bad = 0
        for k in which {
            try Task.checkCancellation()
            do {out.append(all.indices.contains(k) ? try await Hearing.listen(all[k].url):[])} catch {out.append([]);bad += 1}
        }
        // One broken file is only a sound without a hint, all of them mean that the phone cannot listen.
        guard bad<which.count else {throw Failure.message(tr("Telefon nie może teraz rozpoznać dźwięków."))}
        return out
    }
    // Names from before the last change, by the new place of each file.
    private var before:[(now:URL,name:String)] = []
    func name(_ new:[(Int,String)]) async throws {
        let all = await own();var done:[(URL,String)] = []
        defer {if !done.isEmpty {before = done.map{(now:$0.0,name:$0.1)}}}
        for (k,n) in new where all.indices.contains(k) {done.append((try Tunes.rename(all[k],n),all[k].name))}
        m?.tell(tr("Zmienione nazwy dźwięków: \(done.count)"))
    }
    func unname() async throws->Int {
        let all = await own(),old = before.compactMap{b in all.first{$0.url.lastPathComponent==b.now.lastPathComponent}.map{($0,b.name)}}
        guard !old.isEmpty else {throw Failure.message(tr("Nie ma zmiany nazw do cofnięcia."))}
        for (t,n) in old {try Tunes.rename(t,n)};before = []
        m?.tell(tr("Przywrócone nazwy dźwięków: \(old.count)"));return old.count
    }
    func keep(_ all:[Snippet]) async throws {
        for (n,s) in all.enumerated() {try await Tunes.keep(piece:s.path,s.from,s.to,speed:s.speed,name:s.name ?? String((Bank.at(s.path)?.name ?? Picked.title(s.path)).prefix(32))+(all.count>1 ? " \(n+1)":""),own:!Picked.recorded(s.path))}
        m?.tell(tr("Zapisane w „Moje dźwięki”: \(all.count)"))
    }
    // What the user has in hand now, so that "this" and "here" mean something.
    var aim:(short:String?,told:String?) {
        guard let m,!m.project.clips.isEmpty else {return (nil,nil)}
        let p = m.project,names = p.numbers,at = String(format:"Kreska stoi na %.2f s osi",m.head.t)+(p.index(at:m.head.t).map{", w ujęciu \($0+1)"} ?? "")+"."+(p.tapped.isEmpty ? "":" Użytkownik wystukał rytm, uderzeń: \(p.tapped.count). Są w polu rytm w odczytaj_montaz.")
        guard let id = m.chosen else {return (nil,at+" Nic nie jest zaznaczone.")}
        let what:(String,String)
        if let i = p.clips.firstIndex(where:{$0.id==id}) {what = (tr("ujęcie \(i+1)"),"ujęcie \(i+1)")}
        else if let i = p.titles.firstIndex(where:{$0.id==id}) {what = (tr("napis „\(p.titles[i].line)”"),"napis N\(i+1)")}
        else if p.bars.contains(where:{$0.id==id}) {what = (tr("pasy kinowe"),"pasy kinowe")}
        else if let b = p.trickBar(id) {let e = "efekt „\(Language.now == .english ? b.kind.word:b.kind.title)”";what = (tr("efekt „\(b.kind.title)”"),e+" na ujęciach \(b.clips.lowerBound+1)–\(b.clips.upperBound)")}
        else if let l = p.layers.first(where:{$0.id==id}) {what = l.kind == .audio ? (tr("muzyka"),"dźwięk "+(names[id] ?? "")):(tr("pole podziału"),"element "+(names[id] ?? ""))}
        else {return (nil,at)}
        return (tr("Zaznaczone: ")+what.0,"Użytkownik ma teraz zaznaczone: "+what.1+". "+at+" Słowa „to”, „ten” i „tutaj” zwykle dotyczą zaznaczenia.")
    }
    func pick(_ some:Set<Change.Part>) {
        wanted = some;unfit = nil;chosen = nil
        if let p = proposal {do {chosen = try p.taking(some)} catch {unfit = error.localizedDescription}}
    }
    private func projectChanged() {
        guard let p = proposal,film != p.base else {return}
        proposal = nil;proposalState = (p.id,.niewazna)
    }
    func decide(_ yes:Bool) {
        guard let whole = proposal,let m else {return}
        if yes {
            guard let p = chosen,film==p.base else {return}
            skipped = whole.parts.filter{!wanted.contains($0)}
            proposal = nil;proposalState = (p.id,.przyjeta);m.accept(p)
            chat.tell(tr("Użytkownik zastosował propozycję „\(p.title)”.")+(skipped.isEmpty ? "":tr(" Bez: ")+skipped.map{$0.title.lowercased()}.joined(separator:"; ")+"."))
        } else {proposal = nil;proposalState = (whole.id,.odrzucona);chat.tell(tr("Użytkownik odrzucił propozycję „\(whole.title)”."))}
    }
    func keep(_ o:Habits.Offer,_ yes:Bool) {
        chat.tell(memory.decide(o.id,yes).map{tr("Użytkownik zapamiętał zasadę „\($0)”.")} ?? tr("Użytkownik nie chce zapamiętać tej zasady."))
    }
}
extension Talker {var short:String {self == .openai ? "OpenAI":"Claude"}}

struct OfferCard:View {
    let o:Habits.Offer,done:(Bool)->Void
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text(tr("Zapamiętać na następne filmy?")).font(.headline)
            Text(verbatim:"„"+o.text+"”").font(.subheadline)
            HStack(spacing:8) {Button(tr("Nie")) {done(false)}.buttonStyle(Key(height:40));Button(tr("Zapamiętaj")) {done(true)}.buttonStyle(Key(height:40))}
        }.padding(14).background(Shade.card,in:RoundedRectangle(cornerRadius:14))
    }
}
// The user may correct the words before agreeing.
struct NoteCard:View {
    let o:NextOffer,done:(String?)->Void
    @State private var text:String
    init(_ o:NextOffer,_ done:@escaping (String?)->Void) {self.o = o;self.done = done;_text = State(initialValue:o.text)}
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text(o.text.isEmpty ? tr("Usunąć notatkę „Co dalej”?"):tr("Zapisać w projekcie, co dalej?")).font(.headline)
            if !o.text.isEmpty {TextField(tr("Co zostało do zrobienia"),text:$text,axis:.vertical).font(.subheadline).lineLimit(1...6).padding(10).background(Shade.key,in:RoundedRectangle(cornerRadius:10))}
            HStack(spacing:8) {
                Button(tr("Nie")) {done(nil)}.buttonStyle(Key(height:40))
                Button(o.text.isEmpty ? tr("Usuń"):tr("Zapisz")) {done(text)}.buttonStyle(Key(height:40)).disabled(!o.text.isEmpty && Next.clean(text).isEmpty)
            }
        }.padding(14).background(Shade.card,in:RoundedRectangle(cornerRadius:14))
    }
}
// The key goes from the user's hand straight to the keychain of the phone.
struct KeyForm:View {
    @ObservedObject var c:Chat
    @State private var key = ""
    @State private var problem:String?
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(tr("Asystent potrzebuje Twojego klucza API")).font(.title3.bold())
            Text(tr("Płacisz firmie \(c.talker.maker) za to, co zużyjesz. Zwykły abonament Claude albo ChatGPT nie obejmuje klucza API. Na stronie firmy ustaw sobie limit wydatków.")).font(.subheadline).foregroundStyle(Shade.faint)
            Choice(all:Talker.keyed.map{($0,$0.short)},now:c.talker) {c.choose($0);key = ""}
            SecureField(tr("Wklej klucz"),text:$key).textInputAutocapitalization(.never).autocorrectionDisabled().padding(14).background(Shade.card,in:RoundedRectangle(cornerRadius:12))
            Button(tr("Zapisz klucz")) {do {try c.setKey(key);key = ""} catch {problem = error.localizedDescription}}.buttonStyle(Key(main:true)).disabled(key.isEmpty)
            Link(destination:c.talker.console) {Label(tr("Skąd wziąć klucz"),systemImage:"arrow.up.right.square").frame(minHeight:44)}.foregroundStyle(Shade.copper)
            Text(tr("Klucz leży tylko w pęku kluczy tego iPhone'a.")).font(.footnote).foregroundStyle(Shade.faint)
        }.problem($problem)
    }
}
struct TalkSettings:View {
    @ObservedObject var h:Helper
    @ObservedObject var c:Chat
    @ObservedObject var memory:Habits
    @State private var forgetting = false
    @State private var note = ""
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(spacing:0) {
            HStack {Text(tr("Ustawienia asystenta")).font(.headline);Spacer();Button(tr("Gotowe")) {dismiss()}.fontWeight(.semibold).foregroundStyle(Shade.copper).frame(minHeight:44)}.padding(.horizontal,16).padding(.top,10)
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    head("Kto odpowiada")
                    Choice(all:Talker.keyed.map{($0,$0.short)},now:c.talker) {c.choose($0)}
                    ForEach(c.models(c.talker),id:\.id) {x in
                        Button {c.choose(c.talker,x.id)} label:{HStack {Text(trName(x.title)).font(.subheadline);Spacer();if x.id==c.model {Image(systemName:"checkmark").foregroundStyle(Shade.copper)}}.frame(minHeight:44).contentShape(Rectangle())}.buttonStyle(.plain)
                    }
                    Text(tr("Zmiana modelu zaczyna nową rozmowę.")).font(.footnote).foregroundStyle(Shade.faint)
                    head("Zgody")
                    Switch(name:"Pozwól oglądać klatki",hint:"Pojedyncze obrazy z filmu trafią do firmy, która prowadzi asystenta.",on:h.framesAllowed) {h.framesAllowed = $0}
                    Switch(name:"Pozwól szukać dźwięków w internecie",hint:"Do katalogu Openverse trafią tylko szukane słowa. Pobierane są nagrania na licencji CC0.",on:h.searching) {h.searching = $0}
                    head("Co dalej w tym projekcie")
                    TextField(tr("Np. dodać napisy na końcu"),text:$note,axis:.vertical).lineLimit(2...6).padding(12).background(Shade.card,in:RoundedRectangle(cornerRadius:12))
                    Text(tr("AI czyta tę notatkę, gdy wracasz do projektu.")).font(.footnote).foregroundStyle(Shade.faint)
                    head("O Twoich filmach")
                    TextField(tr("Np. nagrywam górskie zjazdy na rowerze"),text:$c.about,axis:.vertical).lineLimit(2...5).padding(12).background(Shade.card,in:RoundedRectangle(cornerRadius:12))
                    if !memory.all.isEmpty {
                        head("Zapamiętane zasady")
                        ForEach(memory.all) {x in HStack {Text(verbatim:x.text).font(.subheadline);Spacer();Sign("trash","Usuń zasadę") {memory.remove(x.id)}}}
                    }
                    head("Rozmowa")
                    if c.tokens>0 {Text(tr("Zużyte tokeny w tej rozmowie: \(c.tokens)")).font(.footnote.monospacedDigit()).foregroundStyle(Shade.faint)}
                    Button(tr("Zacznij nową rozmowę")) {c.fresh();dismiss()}.buttonStyle(Key(height:40)).disabled(c.lines.isEmpty)
                    Button(tr("Usuń klucz z telefonu")) {forgetting = true}.buttonStyle(Key(height:40)).disabled(!c.hasKey)
                }.padding(16)
            }.scrollDismissesKeyboard(.interactively)
        }.foregroundStyle(Shade.ink)
        .onAppear {note = h.note?.text ?? ""}.onDisappear {h.write(note:note)}
        .ask("Usunąć klucz z tego iPhone'a?",on:$forgetting) {[Answer(name:"Usuń klucz") {c.forgetKey();dismiss()}]}
    }
    private func head(_ t:String)->some View {Text(trName(t)).font(.subheadline.weight(.semibold)).foregroundStyle(Shade.faint).padding(.top,8)}
}

#if DEBUG
// Answers without the internet, only for checking the screens in the simulator.
private final class Pretend:URLProtocol,@unchecked Sendable {
    private struct Box:KeyBox {
        func has(_ t:Talker)->Bool {t == .claude};func read(_ t:Talker)->String? {"sk-ant-proba-bez-internetu"};func write(_ t:Talker,_ key:String?) throws {}
    }
    @MainActor static func chat()->Chat {let c = URLSessionConfiguration.ephemeral;c.protocolClasses = [Pretend.self];return Chat(keys:Box(),wires:Wires(c))}
    override class func canInit(with r:URLRequest)->Bool {true}
    override class func canonicalRequest(for r:URLRequest)->URLRequest {r}
    override func stopLoading() {}
    override func startLoading() {
        var d = Data();if let s = request.httpBodyStream {s.open();var b = [UInt8](repeating:0,count:65536);while true {let n = s.read(&b,maxLength:b.count);if n<=0 {break};d.append(contentsOf:b[0..<n])}} else {d = request.httpBody ?? Data()}
        let all = (((try? JSONSerialization.jsonObject(with:d)) as? [String:Any])?["messages"] as? [[String:Any]]) ?? [],last = all.last?["content"] as? [[String:Any]]
        let said = ((last?.first?["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""
        var e:[[String:Any]] = [["type":"message_start","message":["usage":["input_tokens":1200]]]],why = "tool_use"
        func tool(_ n:String,_ a:[String:Any]) {
            e.append(["type":"content_block_start","index":0,"content_block":["type":"tool_use","id":"t\(all.count)","name":n]])
            e.append(["type":"content_block_delta","index":0,"delta":["type":"input_json_delta","partial_json":String(decoding:try! JSONSerialization.data(withJSONObject:a),as:UTF8.self)]])
        }
        func say(_ t:String) {
            why = "end_turn";e.append(["type":"content_block_start","index":0,"content_block":["type":"text","text":""]])
            e.append(["type":"content_block_delta","index":0,"delta":["type":"text_delta","text":t]])
        }
        let words = (all.last{$0["content"] is String}?["content"] as? String) ?? ""
        let picking = (all.last{$0["content"] is String}?["content"] as? String)?.contains("Przejrzyj bibliotekę")==true
        if last==nil {tool(picking ? "odczytaj_biblioteke":"odczytaj_montaz",[:])}
        else if words.contains("skończyliśmy") || words.contains("left off") {if said.contains("zmiany_ai") {say("Historia: "+said.prefix(600))} else {tool("odczytaj_historie",[:])}}
        else if words.contains("na dziś") {if said.contains("czeka na zgodę") {say("Notatka czeka na Twoją zgodę.")} else {tool("zaproponuj_notatke",["tekst":words.contains("wszystko") ? "":"Napisy na końcu\nŚciszyć wiatr w ujęciu 2"])}}
        else if words.contains("nazwy cofnij"),!said.contains("zmieniono") {tool("nazwij_dzwieki",["cofnij":true])}
        else if words.contains("rozpoznaj"),!said.contains("zmieniono") {
            if !said.contains("podobne_do") {tool("rozpoznaj_dzwieki",[:])}
            else {tool("nazwij_dzwieki",["nazwy":said.components(separatedBy:"\"nagranie\"").dropFirst().count>0 ? (1...said.components(separatedBy:"\"nagranie\"").count-1).map{["nagranie":"X\($0)","nazwa":"Próbny dźwięk"]}:[]])}
        }
        else if picking,let r = said.range(of:"\"wersja\" ?: ?\"[^\"]+\"",options:.regularExpression) {
            let v = said[r].split(separator:"\"").last.map(String.init) ?? "",films = max(1,said.components(separatedBy:"\"film\"").count-1)
            if !said.contains("\"kolumny\"") {tool("zmierz_filmy",["wersja":v])}
            else {tool("zaproponuj_zmiany",["wersja":v,"tytul":"Najlepsze momenty","uzasadnienie":"Wybrałem ostre i spokojne miejsca, po jednym z każdego nagrania.","zmiany":(1...min(4,films)).map{["typ":"dodaj","film":"F\($0)","od":0.3,"do":1.1] as [String:Any]}])}
        }
        else if let r = said.range(of:"\"wersja\" ?: ?\"[^\"]+\"",options:.regularExpression) {
            let v = said[r].split(separator:"\"").last.map(String.init) ?? ""
            let asks = (all.last{$0["content"] is String}?["content"] as? String) ?? "",shot = asks.contains("D1") ? "D1":"1"
            if asks.contains("zapisz") {
                if let k = said.range(of:"\"kawalki\"") {
                    let nums = said[k.upperBound...].matches(of:/"(od|do)" ?: ?([0-9.]+)/).map{(String($0.output.1),Double($0.output.2) ?? 0)}
                    let from = nums.filter{$0.0=="od"}.map{$0.1},to = nums.filter{$0.0=="do"}.map{$0.1},list = zip(from,to).map{["od":$0,"do":$1]}
                    if asks.contains("potnij") {tool("zaproponuj_zmiany",["wersja":v,"tytul":"Pocięty dźwięk","uzasadnienie":"Każdy dźwięk leży osobno.","zmiany":[["typ":"potnij_dzwiek","element":shot,"kawalki":list]]])}
                    else {tool("zapisz_dzwieki",["wersja":v,"element":shot,"kawalki":list])}
                } else {tool("znajdz_dzwieki",["wersja":v,"element":shot])}
            } else if asks.contains("mowy") {tool(said.contains("\"mowa\"") ? "zaproponuj_zmiany":"odczytaj_mowe",said.contains("\"mowa\"") ? ["wersja":v,"tytul":"Napisy z mowy","uzasadnienie":"Słowa wchodzą razem z głosem.","zmiany":[["typ":"napisy_z_mowy","wazne":["aplikacja"]]]]:["wersja":v])
            } else if asks.contains("moj") {tool("zaproponuj_zmiany",["wersja":v,"tytul":"Mój dźwięk","uzasadnienie":"Dodaję Twój dźwięk.","zmiany":[["typ":"moj_dzwiek","nagranie":"X1","chwile":[1]]]])}
            else if asks.contains("animacj") {
                tool("zaproponuj_zmiany",["wersja":v,"tytul":"Napisy z animacją","uzasadnienie":"Tytuł wjeżdża słowo po słowie.","zmiany":[["typ":"napis","element":"1","tekst":"JAZDA W DÓŁ PO GÓRACH","od":0,"do":2.4,"czcionka":"impact","animacja":"slowa","miejsce_x":0.5,"miejsce_y":0.3,"styl":"duzy"],["typ":"dzwiek_z_bazy","nagranie":"swist","chwile":[1,3.4]],["typ":"dodaj_dzwiek","nagranie":"piasta","element":"2","tempo":"obraz"]]])
            } else {tool("zaproponuj_zmiany",["wersja":v,"tytul":tr("Szybszy początek",en:"Faster start"),"uzasadnienie":tr("Skracam pierwsze ujęcie i przyspieszam trzecie. Drugie dostaje cieplejszy kolor.",en:"I shorten the first clip and speed up the third. The second one gets a warmer color."),"zmiany":[
                ["typ":"usun_fragment","element":"1","od":0.05,"do":0.15],["typ":"predkosc","element":"3","odcinki":[["od":0.2,"do":0.6,"start":2,"koniec":2]]],["typ":"kolor","element":"2","korekcja":["temperatura":0.3,"ekspozycja":0.2]]]])}
        } else {
            why = "end_turn";e.append(["type":"content_block_start","index":0,"content_block":["type":"text","text":""]])
            e.append(["type":"content_block_delta","index":0,"delta":["type":"text_delta","text":said.isEmpty ? "Gotowe.":"Propozycja czeka na Twoją decyzję. Odpowiedź Zmory: "+said.prefix(160)]])
        }
        e += [["type":"content_block_stop","index":0],["type":"message_delta","delta":["stop_reason":why],"usage":["output_tokens":90]],["type":"message_stop"]]
        let body = e.map{"data: "+String(decoding:try! JSONSerialization.data(withJSONObject:$0),as:UTF8.self)+"\n\n"}.joined()
        client?.urlProtocol(self,didReceive:HTTPURLResponse(url:request.url!,statusCode:200,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:Data(body.utf8));client?.urlProtocolDidFinishLoading(self)
    }
}
#endif
