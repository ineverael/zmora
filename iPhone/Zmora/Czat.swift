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
        guard let m else {throw Failure.message("Zmora się zamyka.")}
        guard !m.project.clips.isEmpty else {throw Failure.message("Oś montażu jest pusta. Użytkownik musi najpierw dodać filmy.")}
        guard m.set else {throw Failure.message("Zmora właśnie przygotowuje montaż. Spróbuj za kilka sekund.")}
        // Everything in the project was picked by the user, so all of it may be measured.
        return Reach(m.project,nil,shared:Set((m.project.library+m.project.music).map{$0.path}).subtracting(m.project.missing))
    }
    func receive(_ p:Proposal) throws {
        guard m?.project==p.base else {throw Failure.message("Montaż się zmienił. Odczytaj go ponownie.")}
        proposal = p;proposalState = (p.id,.czeka);pick(Set(p.parts))
    }
    func log(_ text:String) {}
    // What the user has in hand now, so that "this" and "here" mean something.
    var aim:(short:String?,told:String?) {
        guard let m,!m.project.clips.isEmpty else {return (nil,nil)}
        let p = m.project,names = p.numbers,at = String(format:"Kreska stoi na %.2f s osi",m.head.t)+(p.index(at:m.head.t).map{", w ujęciu \($0+1)"} ?? "")+"."+(p.tapped.isEmpty ? "":" Użytkownik wystukał rytm, uderzeń: \(p.tapped.count). Są w polu rytm w odczytaj_montaz.")
        guard let id = m.chosen else {return (nil,at+" Nic nie jest zaznaczone.")}
        let what:(String,String)
        if let i = p.clips.firstIndex(where:{$0.id==id}) {what = ("ujęcie \(i+1)","ujęcie \(i+1)")}
        else if let i = p.titles.firstIndex(where:{$0.id==id}) {what = ("napis „\(p.titles[i].line)”","napis N\(i+1)")}
        else if p.bars.contains(where:{$0.id==id}) {what = ("pasy kinowe","pasy kinowe")}
        else if let l = p.layers.first(where:{$0.id==id}) {what = l.kind == .audio ? ("muzyka","dźwięk "+(names[id] ?? "")):("pole podziału","element "+(names[id] ?? ""))}
        else {return (nil,at)}
        return ("Zaznaczone: "+what.0,"Użytkownik ma teraz zaznaczone: "+what.1+". "+at+" Słowa „to”, „ten” i „tutaj” zwykle dotyczą zaznaczenia.")
    }
    func pick(_ some:Set<Change.Part>) {
        wanted = some;unfit = nil;chosen = nil
        if let p = proposal {do {chosen = try p.taking(some)} catch {unfit = error.localizedDescription}}
    }
    private func projectChanged() {
        guard let p = proposal,m?.project != p.base else {return}
        proposal = nil;proposalState = (p.id,.niewazna)
    }
    func decide(_ yes:Bool) {
        guard let whole = proposal,let m else {return}
        if yes {
            guard let p = chosen,m.project==p.base else {return}
            skipped = whole.parts.filter{!wanted.contains($0)}
            proposal = nil;proposalState = (p.id,.przyjeta);m.accept(p)
            chat.tell("Użytkownik zastosował propozycję „\(p.title)”."+(skipped.isEmpty ? "":" Bez: "+skipped.map{$0.title.lowercased()}.joined(separator:"; ")+"."))
        } else {proposal = nil;proposalState = (whole.id,.odrzucona);chat.tell("Użytkownik odrzucił propozycję „\(whole.title)”.")}
    }
    func keep(_ o:Habits.Offer,_ yes:Bool) {
        chat.tell(memory.decide(o.id,yes).map{"Użytkownik zapamiętał zasadę „\($0)”."} ?? "Użytkownik nie chce zapamiętać tej zasady.")
    }
}
extension Talker {var short:String {self == .openai ? "OpenAI":"Claude"}}

struct OfferCard:View {
    let o:Habits.Offer,done:(Bool)->Void
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Zapamiętać na następne filmy?").font(.headline)
            Text(verbatim:"„"+o.text+"”").font(.subheadline)
            HStack(spacing:8) {Button("Nie") {done(false)}.buttonStyle(Key(height:44));Button("Zapamiętaj") {done(true)}.buttonStyle(Key(height:44))}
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
            Text("Asystent potrzebuje Twojego klucza API").font(.title3.bold())
            Text("Płacisz firmie \(c.talker.maker) za to, co zużyjesz. Zwykły abonament Claude albo ChatGPT nie obejmuje klucza API. Na stronie firmy ustaw sobie limit wydatków.").font(.subheadline).foregroundStyle(Shade.faint)
            Choice(all:Talker.keyed.map{($0,$0.short)},now:c.talker) {c.choose($0);key = ""}
            SecureField("Wklej klucz",text:$key).textInputAutocapitalization(.never).autocorrectionDisabled().padding(14).background(Shade.card,in:RoundedRectangle(cornerRadius:12))
            Button("Zapisz klucz") {do {try c.setKey(key);key = ""} catch {problem = error.localizedDescription}}.buttonStyle(Key(main:true)).disabled(key.isEmpty)
            Link(destination:c.talker.console) {Label("Skąd wziąć klucz",systemImage:"arrow.up.right.square").frame(minHeight:44)}.foregroundStyle(Shade.copper)
            Text("Klucz leży tylko w pęku kluczy tego iPhone'a.").font(.footnote).foregroundStyle(Shade.faint)
        }.problem($problem)
    }
}
struct TalkSettings:View {
    @ObservedObject var h:Helper
    @ObservedObject var c:Chat
    @ObservedObject var memory:Habits
    @State private var forgetting = false
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(spacing:0) {
            HStack {Text("Ustawienia asystenta").font(.headline);Spacer();Button("Gotowe") {dismiss()}.fontWeight(.semibold).foregroundStyle(Shade.copper).frame(minHeight:44)}.padding(.horizontal,16).padding(.top,10)
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    head("Kto odpowiada")
                    Choice(all:Talker.keyed.map{($0,$0.short)},now:c.talker) {c.choose($0)}
                    ForEach(c.models(c.talker),id:\.id) {x in
                        Button {c.choose(c.talker,x.id)} label:{HStack {Text(x.title).font(.subheadline);Spacer();if x.id==c.model {Image(systemName:"checkmark").foregroundStyle(Shade.copper)}}.frame(minHeight:44).contentShape(Rectangle())}.buttonStyle(.plain)
                    }
                    Text("Zmiana modelu zaczyna nową rozmowę.").font(.footnote).foregroundStyle(Shade.faint)
                    head("Zgody")
                    Switch(name:"Pozwól oglądać klatki",hint:"Pojedyncze obrazy z filmu trafią do firmy, która prowadzi asystenta.",on:h.framesAllowed) {h.framesAllowed = $0}
                    Switch(name:"Pozwól szukać dźwięków w internecie",hint:"Do katalogu Openverse trafią tylko szukane słowa. Pobierane są nagrania na licencji CC0.",on:h.searching) {h.searching = $0}
                    head("O Twoich filmach")
                    TextField("Np. nagrywam górskie zjazdy na rowerze",text:$c.about,axis:.vertical).lineLimit(2...5).padding(12).background(Shade.card,in:RoundedRectangle(cornerRadius:12))
                    if !memory.all.isEmpty {
                        head("Zapamiętane zasady")
                        ForEach(memory.all) {x in HStack {Text(verbatim:x.text).font(.subheadline);Spacer();Sign("trash","Usuń zasadę") {memory.remove(x.id)}}}
                    }
                    head("Rozmowa")
                    if c.tokens>0 {Text("Zużyte tokeny w tej rozmowie: \(c.tokens)").font(.footnote.monospacedDigit()).foregroundStyle(Shade.faint)}
                    Button("Zacznij nową rozmowę") {c.fresh();dismiss()}.buttonStyle(Key(height:44)).disabled(c.lines.isEmpty)
                    Button("Usuń klucz z telefonu") {forgetting = true}.buttonStyle(Key(height:44)).disabled(!c.hasKey)
                }.padding(16)
            }.scrollDismissesKeyboard(.interactively)
        }.foregroundStyle(Shade.ink)
        .ask("Usunąć klucz z tego iPhone'a?",on:$forgetting) {[Answer(name:"Usuń klucz") {c.forgetKey();dismiss()}]}
    }
    private func head(_ t:String)->some View {Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(Shade.faint).padding(.top,8)}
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
        let picking = (all.last{$0["content"] is String}?["content"] as? String)?.contains("Przejrzyj bibliotekę")==true
        if last==nil {tool(picking ? "odczytaj_biblioteke":"odczytaj_montaz",[:])}
        else if picking,let r = said.range(of:"\"wersja\" ?: ?\"[^\"]+\"",options:.regularExpression) {
            let v = said[r].split(separator:"\"").last.map(String.init) ?? "",films = max(1,said.components(separatedBy:"\"film\"").count-1)
            if !said.contains("\"kolumny\"") {tool("zmierz_filmy",["wersja":v])}
            else {tool("zaproponuj_zmiany",["wersja":v,"tytul":"Najlepsze momenty","uzasadnienie":"Wybrałem ostre i spokojne miejsca, po jednym z każdego nagrania.","zmiany":(1...min(4,films)).map{["typ":"dodaj","film":"F\($0)","od":0.3,"do":1.1] as [String:Any]}])}
        }
        else if let r = said.range(of:"\"wersja\" ?: ?\"[^\"]+\"",options:.regularExpression) {
            let v = said[r].split(separator:"\"").last.map(String.init) ?? ""
            if (all.last{$0["content"] is String}?["content"] as? String)?.contains("animacj")==true {
                tool("zaproponuj_zmiany",["wersja":v,"tytul":"Napisy z animacją","uzasadnienie":"Tytuł wjeżdża słowo po słowie.","zmiany":[["typ":"napis","element":"1","tekst":"JAZDA W DÓŁ PO GÓRACH","od":0,"do":2.4,"czcionka":"impact","animacja":"slowa","miejsce_x":0.5,"miejsce_y":0.3,"styl":"duzy"],["typ":"dzwiek_z_bazy","nagranie":"swist","chwile":[1,3.4]],["typ":"dodaj_dzwiek","nagranie":"piasta","element":"2","tempo":"obraz"]]])
            } else {tool("zaproponuj_zmiany",["wersja":v,"tytul":"Szybszy początek","uzasadnienie":"Pierwsze ujęcie jest długie, więc wycinam środek i przyspieszam trzecie. Drugie dostaje cieplejszy kolor.","zmiany":[
                ["typ":"usun_fragment","element":"1","od":0.3,"do":0.8],["typ":"predkosc","element":"3","odcinki":[["od":0.2,"do":0.9,"start":2,"koniec":2]]],["typ":"kolor","element":"2","korekcja":["temperatura":0.3,"ekspozycja":0.2]]]])}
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
