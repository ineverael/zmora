import Foundation
import Security

// Who answers in the chat. The user pays with a key of their own, straight to the maker.
enum Talker:String,CaseIterable {
    case claudePlan = "claude-abonament",codexPlan = "codex-abonament",claude,openai
    static let keyed = [Talker.claude,.openai]
    // On the user's subscription, through a program of the maker.
    var plan:Plan? {self == .claudePlan ? .claude:self == .codexPlan ? .codex:nil}
    var title:String {[.claudePlan:tr("Claude • abonament"),.codexPlan:tr("ChatGPT • abonament (Codex)"),.claude:"Claude",.openai:"OpenAI"][self]!}
    var maker:String {self == .claude || self == .claudePlan ? "Anthropic":"OpenAI"}
    var models:[(id:String,title:String)] {
        switch self {
        // Short names always point at the current model.
        case .claudePlan:return [("sonnet",tr("Sonnet, szybki, oszczędza limit")),("opus",tr("Opus, do trudnych zadań, szybciej zużywa limit")),("haiku",tr("Haiku, najszybszy, do prostych pytań"))]
        case .codexPlan:return [("",tr("Domyślny"))]
        case .claude:return [("claude-opus-5-6",tr("Opus 5.6, najlepszy")),("claude-sonnet-5-6",tr("Sonnet 5.6, tańszy")),("claude-haiku-5-5",tr("Haiku 5.5, najtańszy"))]
        case .openai:return [("gpt-6.3-astra",tr("GPT-6.3 Astra, najlepszy")),("gpt-6.2-sol",tr("GPT-6.2 Sol, tańszy")),("gpt-6-luna",tr("GPT-6 Luna, najtańszy"))]
        }
    }
    var address:URL {URL(string:self == .claude ? "https://api.anthropic.com/v1/messages":"https://api.openai.com/v1/responses")!}
    // Where the user makes a key.
    var console:URL {URL(string:self == .claude ? "https://platform.claude.com/settings/keys":"https://platform.openai.com/api-keys")!}
}
protocol KeyBox:Sendable {
    func has(_ t:Talker)->Bool      // without opening it, so macOS asks nothing
    func read(_ t:Talker)->String?
    func write(_ t:Talker,_ key:String?) throws
}
// Keys lie only in the macOS keychain: not in the project, settings or notes.
struct Keychain:KeyBox {
    private func query(_ t:Talker)->[String:Any] {[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"Lumora – klucz AI",kSecAttrAccount as String:t.rawValue]}
    func has(_ t:Talker)->Bool {
        var q = query(t);q[kSecReturnAttributes as String] = true;var out:CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary,&out)==errSecSuccess
    }
    func read(_ t:Talker)->String? {
        var q = query(t),out:CFTypeRef?;q[kSecReturnData as String] = true
        guard SecItemCopyMatching(q as CFDictionary,&out)==errSecSuccess,let d = out as? Data else {return nil}
        return String(decoding:d,as:UTF8.self)
    }
    func write(_ t:Talker,_ key:String?) throws {
        SecItemDelete(query(t) as CFDictionary)
        guard let key else {return}
        var q = query(t);q[kSecValueData as String] = Data(key.utf8);q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(q as CFDictionary,nil)==errSecSuccess else {throw Failure.message(tr("Pęk kluczy macOS nie przyjął klucza. Odblokuj go i spróbuj ponownie."))}
    }
    static func clean(_ raw:String,_ t:Talker) throws->String {
        let k = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard k.count>=20,k.count<=400,k.unicodeScalars.allSatisfy({$0.value>32 && $0.value<127}) else {throw Failure.message(tr("To nie wygląda na klucz API."))}
        guard k.hasPrefix("sk-"),t != .claude || k.hasPrefix("sk-ant-"),t != .openai || !k.hasPrefix("sk-ant-") else {throw Failure.message(tr("To nie jest klucz \(t.maker)."))}
        return k
    }
}
// One answer of the maker's server, already put together from pieces.
struct Reply {
    struct Call {let id:String;let name:String;let args:[String:Any]?;let raw:String}
    enum End {case done,tools,again,long,refused,full}
    var kept:[[String:Any]] = []     // goes back unchanged with the next question
    var calls:[Call] = []
    var end = End.done
    var tokens = 0
}
final class NoRedirect:NSObject,URLSessionTaskDelegate {
    // The key must not follow to another address.
    func urlSession(_ s:URLSession,task:URLSessionTask,willPerformHTTPRedirection r:HTTPURLResponse,newRequest:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {completionHandler(nil)}
}
struct Wires:Sendable {
    let session:URLSession
    var pause = 1.5          // before another try, in seconds
    init(_ c:URLSessionConfiguration = .ephemeral) {
        c.timeoutIntervalForRequest = 300;c.timeoutIntervalForResource = 1800;c.httpCookieStorage = nil;c.urlCache = nil;c.waitsForConnectivity = false
        session = URLSession(configuration:c,delegate:NoRedirect(),delegateQueue:nil)
    }
    static func tools(_ t:Talker)->[[String:Any]] {
        Assistant.tools.map{x in
            let name = x["name"]!,text = x["description"]!,schema = x["inputSchema"]!
            return t == .claude ? ["name":name,"description":text,"input_schema":schema,"eager_input_streaming":true]
                :["type":"function","name":name,"description":text,"parameters":schema,"strict":false]
        }
    }
    static func request(_ t:Talker,_ model:String,_ key:String,_ history:[[String:Any]],rules:String = Chat.guidance) throws->URLRequest {
        var r = URLRequest(url:t.address),body:[String:Any] = ["model":model,"stream":true,"tools":tools(t)]
        r.httpMethod = "POST";r.setValue("application/json",forHTTPHeaderField:"Content-Type")
        if t == .claude {
            r.setValue(key,forHTTPHeaderField:"x-api-key");r.setValue("2026-10-21",forHTTPHeaderField:"anthropic-version")
            body["max_tokens"] = 64000;body["system"] = rules;body["messages"] = history
            body["thinking"] = ["type":"adaptive"];body["output_config"] = ["effort":"medium"];body["cache_control"] = ["type":"ephemeral"]
            // A question declined by mistake goes to another model of the same maker.
            if !model.contains("haiku") {r.setValue("server-side-fallback-2026-07-01",forHTTPHeaderField:"anthropic-beta");body["fallbacks"] = "default"}
        } else {
            r.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
            body["instructions"] = rules;body["input"] = history;body["store"] = false;body["reasoning"] = ["effort":"medium"];body["max_output_tokens"] = 64000
        }
        r.httpBody = try JSONSerialization.data(withJSONObject:body);return r
    }
    // Results of tools in the maker's own shape.
    static func results(_ t:Talker,_ all:[(call:Reply.Call,result:[String:Any])])->[[String:Any]] {
        func parts(_ r:[String:Any])->[[String:Any]] {
            (r["content"] as? [[String:Any]] ?? []).compactMap{p in
                if let d = p["data"] as? String {
                    let type = p["mimeType"] as? String ?? "image/jpeg"
                    return t == .claude ? ["type":"image","source":["type":"base64","media_type":type,"data":d]]:["type":"input_image","image_url":"data:\(type);base64,"+d]
                }
                return (p["text"] as? String).map{["type":t == .claude ? "text":"input_text","text":$0]}
            }
        }
        if t == .claude {
            return [["role":"user","content":all.map{x->[String:Any] in
                var d:[String:Any] = ["type":"tool_result","tool_use_id":x.call.id,"content":parts(x.result)]
                if x.result["isError"] as? Bool==true {d["is_error"] = true}
                return d
            }]]
        }
        return all.map{["type":"function_call_output","call_id":$0.call.id,"output":parts($0.result)]}
    }
    static func object(_ raw:String)->[String:Any]? {(try? JSONSerialization.jsonObject(with:Data((raw.isEmpty ? "{}":raw).utf8))) as? [String:Any]}
    static func trouble(_ code:Int,_ t:Talker,_ said:String)->String {
        let more = said.isEmpty ? "":tr(" Odpowiedź serwera: ")+Proposal.text(said,240)
        switch code {
        case 401:return tr("\(t.maker) nie przyjmuje tego klucza. Sprawdź go albo wklej nowy.")
        case 402:return tr("Na koncie \(t.maker) brakuje środków.")+more
        case 403:return tr("Ten klucz nie ma dostępu do modelu.")+more
        case 404:return tr("Ten model nie jest dostępny dla Twojego konta. Wybierz inny.")
        case 413:return tr("Rozmowa jest za długa. Zacznij nową.")
        case 429:return tr("\(t.maker) odmawia: za dużo pytań albo wyczerpany limit konta.")+more
        case 500...:return tr("Serwer \(t.maker) ma teraz kłopot. Spróbuj za chwilę.")
        default:return tr("\(t.maker) odrzuca pytanie (\(code)).")+more
        }
    }
    func ask(_ t:Talker,_ model:String,_ key:String,_ history:[[String:Any]],rules:String = Chat.guidance,text:@escaping @MainActor (String)->Void) async throws->Reply {
        let r = try Wires.request(t,model,key,history,rules:rules)
        for turn in 0... {
            let (lines,answer) = try await session.bytes(for:r),code = (answer as? HTTPURLResponse)?.statusCode ?? 0
            if code==200 {return try await t == .claude ? Wires.claude(lines,text):Wires.openai(lines,text)}
            var d = Data();for try await b in lines {d.append(b);if d.count>20_000 {break}}
            let said = (((try? JSONSerialization.jsonObject(with:d)) as? [String:Any])?["error"] as? [String:Any])?["message"] as? String ?? ""
            guard [408,429,500,502,503,504,529].contains(code),turn<2 else {throw Failure.message(Wires.trouble(code,t,said.replacingOccurrences(of:key,with:"…")))}
            let wait = (answer as? HTTPURLResponse)?.value(forHTTPHeaderField:"retry-after").flatMap(Double.init) ?? pause*Double(turn+1)
            guard wait<=30 else {throw Failure.message(Wires.trouble(code,t,said))}
            try await Task.sleep(nanoseconds:UInt64(max(0,wait)*1e9))
        }
        throw Failure.message(tr("Brak odpowiedzi."))
    }
    private static func broken()->Failure {.message(tr("Połączenie urwało się w połowie odpowiedzi. Wyślij pytanie ponownie."))}
    private static func events(_ lines:URLSession.AsyncBytes,_ f:([String:Any]) async throws->Void) async throws {
        for try await l in lines.lines where l.hasPrefix("data:") {
            try Task.checkCancellation()
            if let e = (try? JSONSerialization.jsonObject(with:Data(l.dropFirst(5).utf8))) as? [String:Any] {try await f(e)}
        }
    }
    private static func claude(_ lines:URLSession.AsyncBytes,_ text:@escaping @MainActor (String)->Void) async throws->Reply {
        var blocks:[Int:[String:Any]] = [:],inputs:[Int:String] = [:],why:String?,ended = false,out = Reply()
        try await events(lines){e in
            let i = e["index"] as? Int ?? 0,d = e["delta"] as? [String:Any] ?? [:]
            func add(_ k:String,_ v:Any?) {guard let v = v as? String else {return};let old = blocks[i]?[k] as? String ?? "";blocks[i]?[k] = old+v}
            switch e["type"] as? String {
            case "message_start":
                if let u = (e["message"] as? [String:Any])?["usage"] as? [String:Any] {out.tokens += ["input_tokens","cache_read_input_tokens","cache_creation_input_tokens"].reduce(0){$0+(u[$1] as? Int ?? 0)}}
            case "content_block_start":
                blocks[i] = e["content_block"] as? [String:Any]
                if blocks[i]?["type"] as? String=="tool_use" {inputs[i] = ""}
                if let t = blocks[i]?["text"] as? String,!t.isEmpty {await text(t)}
            case "content_block_delta":
                switch d["type"] as? String {
                case "text_delta":add("text",d["text"]);if let t = d["text"] as? String {await text(t)}
                case "input_json_delta":inputs[i,default:""] += d["partial_json"] as? String ?? ""
                case "thinking_delta":add("thinking",d["thinking"])
                case "signature_delta":add("signature",d["signature"])
                default:break
                }
            case "message_delta":why = d["stop_reason"] as? String ?? why;out.tokens += (e["usage"] as? [String:Any])?["output_tokens"] as? Int ?? 0
            case "message_stop":ended = true
            case "error":throw Failure.message(tr("Serwer Anthropic przerwał odpowiedź. ")+Proposal.text((e["error"] as? [String:Any])?["message"] as? String ?? "",200))
            default:break
            }
        }
        guard ended,let why else {throw broken()}
        for i in blocks.keys.sorted() {
            var b = blocks[i]!
            if b["type"] as? String=="tool_use" {
                let raw = inputs[i] ?? "",args = object(raw);b["input"] = args ?? [String:Any]()
                out.calls.append(Reply.Call(id:b["id"] as? String ?? "",name:b["name"] as? String ?? "",args:args,raw:raw))
            }
            // The server refuses empty texts.
            if b["type"] as? String=="text",(b["text"] as? String ?? "").isEmpty {continue}
            out.kept.append(b)
        }
        out.kept = out.kept.isEmpty ? []:[["role":"assistant","content":out.kept]]
        switch why {
        case "tool_use":out.end = .tools
        case "pause_turn":out.end = .again
        case "max_tokens":out.end = .long
        case "refusal":out.end = .refused
        case "model_context_window_exceeded":out.end = .full
        default:out.end = .done
        }
        return out
    }
    private static func openai(_ lines:URLSession.AsyncBytes,_ text:@escaping @MainActor (String)->Void) async throws->Reply {
        var out = Reply(),items:[[String:Any]] = [],last:[String:Any]?,refused = false
        try await events(lines){e in
            switch e["type"] as? String {
            case "response.output_text.delta":if let t = e["delta"] as? String {await text(t)}
            case "response.refusal.delta":refused = true;if let t = e["delta"] as? String {await text(t)}
            case "response.output_item.done":if let i = e["item"] as? [String:Any] {items.append(i)}
            case "response.completed","response.incomplete":last = e["response"] as? [String:Any]
            case "response.failed","error":
                let why = ((e["response"] as? [String:Any])?["error"] as? [String:Any])?["message"] as? String ?? e["message"] as? String ?? ""
                throw Failure.message(tr("Serwer OpenAI przerwał odpowiedź. ")+Proposal.text(why,200))
            default:break
            }
        }
        guard let last else {throw broken()}
        out.kept = items.isEmpty ? last["output"] as? [[String:Any]] ?? []:items
        out.tokens = (last["usage"] as? [String:Any])?["total_tokens"] as? Int ?? 0
        for i in out.kept where i["type"] as? String=="function_call" {
            let raw = i["arguments"] as? String ?? "";out.calls.append(Reply.Call(id:i["call_id"] as? String ?? "",name:i["name"] as? String ?? "",args:object(raw),raw:raw))
        }
        if last["status"] as? String=="incomplete" {out.end = ((last["incomplete_details"] as? [String:Any])?["reason"] as? String)=="content_filter" ? .refused:.long}
        else if refused {out.end = .refused} else if !out.calls.isEmpty {out.end = .tools}
        return out
    }
}
// A conversation in the program. It has the same tools and the same limits as Claude or Codex connected from outside.
@MainActor final class Chat:ObservableObject {
    struct Line:Identifiable,Equatable {
        enum Who {case user,ai,work,trouble}
        let id = UUID();let who:Who;var text:String
    }
    nonisolated static let guidance = Assistant.guidance+"""
     Rozmawiasz w oknie czatu w samej Zmorze. Pisz krótko i zwykłym tekstem, bez tabel i nagłówków. Nie obiecuj zmian, których nie da się zrobić narzędziami. \
    Gdy prośba jest jasna, od razu przygotuj propozycję. Użytkownik ogląda ją przed i po w tym samym oknie i sam ją stosuje.
    """
    static let most = 40          // rounds of tools for one question
    @Published private(set) var lines:[Line] = []
    @Published private(set) var busy = false
    @Published private(set) var doing = ""
    @Published private(set) var tokens = 0
    @Published var draft = ""
    @Published private(set) var talker:Talker
    @Published private(set) var model:String
    @Published private(set) var hasKey = false
    private var history:[[String:Any]] = []
    private var news:[String] = []
    private var work:Task<Void,Never>?
    private let keys:any KeyBox,wires:Wires,store:UserDefaults
    weak var host:(any AssistantHost)?
    // The subscription.
    @Published private(set) var standing:[Plan:Plan.Standing] = [:]
    @Published private(set) var limit = ""
    @Published private(set) var keyed:Set<Talker> = []
    @Published private(set) var actual = ""        // the model that really answers
    @Published private(set) var quiet = false      // nothing has been heard for a long time
    @Published private(set) var codexModels:[(id:String,title:String)] = []
    @Published var careful:Bool {didSet{store.set(careful,forKey:"chatCareful-"+talker.rawValue)}}
    @Published var about:String {didSet{if about.count>1000 {about = String(about.prefix(1000))} else {store.set(about,forKey:"chatAbout")}}}
    private(set) var session:String?
    private var asked = false                      // the session above already exists in the program's history
    private var rules = Chat.guidance,heard = Date(),features:Set<String>?
    var door:((Bool) throws->Void)?                // opens Zmora's tools for the time of a question
    var places:[Plan:[String]]?                    // for tests
    var folder = Wire.folder.appendingPathComponent("Czat"),papers = Wire.folder.appendingPathComponent("Polaczenie")
    var patience = 180.0
    init(keys:any KeyBox = Keychain(),wires:Wires = Wires(),store:UserDefaults = .standard) {
        self.keys = keys;self.wires = wires;self.store = store
        let t = Talker(rawValue:store.string(forKey:"chatTalker") ?? "") ?? (keys.has(.claude) ? .claude:.claudePlan),m = store.string(forKey:"chatModel-"+t.rawValue)
        talker = t;model = t == .codexPlan ? m ?? "":t.models.first{$0.id==m}?.id ?? t.models[0].id
        careful = store.bool(forKey:"chatCareful-"+t.rawValue);about = store.string(forKey:"chatAbout") ?? ""
        if t.plan != nil,let id = store.string(forKey:"chatSession-"+t.rawValue) {session = id;asked = true;news = ["Zmora była zamknięta. Montaż mógł się zmienić, więc odczytaj go ponownie."]}
    }
    // Whether anything can be asked right now.
    var ready:Bool {if let p = talker.plan {if case .ready = standing[p] {return true};return false};return hasKey}
    func program(_ p:Plan)->String? {p.find(own:store.string(forKey:"chatProgram-"+p.rawValue),extra:places?[p])}
    func place(_ p:Plan,_ path:String?) {store.set(path,forKey:"chatProgram-"+p.rawValue)}
    func models(_ t:Talker)->[(id:String,title:String)] {t == .codexPlan ? t.models+codexModels:t.models}
    @discardableResult func check(_ p:Plan) async->Plan.Standing {
        let s = await p.standing(program(p));if standing[p] != s {standing[p] = s}
        if p == .codex,talker.plan == p,case .ready = s,codexModels.isEmpty,let path = program(p),let m = await Voice.models(path,folder:FileManager.default.temporaryDirectory) {codexModels = m}
        return s
    }
    func look() {keyed = Set(Talker.keyed.filter(keys.has));hasKey = keyed.contains(talker);if let p = talker.plan {Task {await check(p)}}}
    func goOn() {quiet = false;heard = Date()}
    func setKey(_ raw:String) throws {guard talker.plan==nil else {return};try keys.write(talker,try Keychain.clean(raw,talker));look()}
    func forgetKey() {stop();try? keys.write(talker,nil);look()}
    // Another model cannot go on with thoughts of the previous one, so it starts afresh.
    func choose(_ t:Talker,_ m:String? = nil) {
        let old = store.string(forKey:"chatModel-"+t.rawValue),new = m ?? (t == .codexPlan ? old ?? "":old.flatMap{m in t.models.first{$0.id==m}?.id} ?? t.models[0].id)
        guard t != talker || new != model else {return}
        fresh();talker = t;model = new;actual = "";limit = "";careful = store.bool(forKey:"chatCareful-"+t.rawValue)
        session = nil;asked = false
        store.set(t.rawValue,forKey:"chatTalker");store.set(new,forKey:"chatModel-"+t.rawValue);look()
    }
    func fresh() {stop();lines = [];history = [];news = [];tokens = 0;session = nil;asked = false;store.removeObject(forKey:"chatSession-"+talker.rawValue)}
    // What the user did meanwhile, told with the next question.
    func tell(_ t:String) {if !history.isEmpty || asked {news.append(t)}}
    func stop() {work?.cancel()}
    var aside:(()->String?)?       // what the user has chosen now, added to every question
    func send() {
        let q = draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !q.isEmpty,!busy,work==nil else {return}
        let key = talker.plan==nil ? keys.read(talker):""
        guard let key else {hasKey = false;return}
        if history.isEmpty && !asked {rules = Chat.rules(about)}
        draft = "";busy = true;doing = tr("Myślę");lines.append(Line(who:.user,text:q))
        let start = history.count,told = news;news = []
        let heard = told+[aside?()].compactMap{$0},full = heard.isEmpty ? q:"[Wiadomość od Zmory: "+heard.joined(separator:" ")+"]\n"+q
        history.append(["role":"user","content":full])
        work = Task {
            do {if let p = talker.plan {try await visit(p,q,told)} else {try await talk(key)}} catch {
                // An unanswered question goes away whole, so the next one starts from a complete conversation.
                if history.count>start {history.removeLast(history.count-start)};if !lines.isEmpty {news = told+news}
                let stopped = Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled
                if !lines.isEmpty {
                    lines.append(Line(who:.trouble,text:stopped ? tr("Zatrzymano."):((error as? URLError) != nil ? tr("Brak połączenia z \(talker.maker). Sprawdź internet."):error.localizedDescription)))
                    if draft.isEmpty {draft = q}
                }
            }
            busy = false;doing = "";quiet = false;work = nil
        }
    }
    nonisolated static func rules(_ about:String)->String {
        let a = about.trimmingCharacters(in:.whitespacesAndNewlines)
        return guidance+(Language.forAssistant.map{"\n"+$0} ?? "")+(ProjectMemory.names.map{"\n"+$0} ?? "")+(a.isEmpty ? "":"\nUżytkownik napisał o swoich filmach: "+a)
    }
    // One question through the program of the maker, which uses Zmora's tools by itself.
    private func visit(_ p:Plan,_ q:String,_ told:[String]) async throws {
        history.removeAll()
        guard let path = program(p) else {standing[p] = .missing;throw Failure.message(tr("Nie znaleziono programu \(p.program). Połącz konto ponownie."))}
        let files = FileManager.default
        try files.createDirectory(at:folder,withIntermediateDirectories:true);try files.createDirectory(at:papers,withIntermediateDirectories:true)
        let words = papers.appendingPathComponent("zasady-\(p.rawValue).txt"),links = papers.appendingPathComponent("narzedzia.json")
        if !asked || !files.fileExists(atPath:words.path) {try Data(rules.utf8).write(to:words,options:.atomic)}
        try JSONSerialization.data(withJSONObject:["mcpServers":["lumora":["type":"stdio","command":Wire.launcher]]]).write(to:links,options:.atomic)
        if p == .codex,features==nil {features = Voice.features(await Errand.quick(path,["features","list"],seconds:20).out)}
        try door?(true);defer {try? door?(false)}
        for turn in 0..<2 {
            let first = !asked;if first {session = p == .claude ? UUID().uuidString.lowercased():nil}
            let news = turn==0 ? told:[]
            let order = Voice.Order(plan:p,program:path,model:model,careful:careful,session:session,first:first,question:news.isEmpty ? q:"[Wiadomość od Zmory: "+news.joined(separator:" ")+"]\n"+q,
                                    rules:words,links:p == .claude ? links:URL(fileURLWithPath:Wire.launcher),features:features ?? [])
            do {try await listen(order);return} catch Voice.Trouble.gone where !first && turn==0 {
                session = nil;asked = false;store.removeObject(forKey:"chatSession-"+talker.rawValue)
                try Data(Chat.rules(about).utf8).write(to:words,options:.atomic)
                lines.append(Line(who:.work,text:tr("Poprzedniej rozmowy nie ma już w historii programu. Zaczynam nową")))
            } catch Voice.Trouble.out {standing[p] = .out;throw Failure.message(tr("Logowanie wygasło. Zaloguj się ponownie na konto \(p.account)."))}
            catch Voice.Trouble.other(let t) {throw Failure.message(t)}
            catch Voice.Trouble.gone {throw Failure.message(tr("Nie udało się zacząć rozmowy. Spróbuj ponownie."))}
        }
    }
    private func listen(_ o:Voice.Order) async throws {
        try Task.checkCancellation()
        let e = try Errand(o.program,o.arguments,folder:folder,input:Data(o.question.utf8))
        let watch = Task {[weak self] in while !Task.isCancelled {try await Task.sleep(nanoseconds:1_000_000_000);if let s = self,Date().timeIntervalSince(s.heard)>s.patience {s.quiet = true}}}
        defer {watch.cancel()};heard = Date()
        var id:UUID?,bad:String?,done = false,money = false,cut = false
        await withTaskCancellationHandler {
            for await l in e.lines {
                heard = Date();if quiet {quiet = false}
                for x in Voice.read(o.plan,l) where !money && !cut && !Task.isCancelled {
                    switch x {
                    case .begin(let s,let m):
                        if !s.isEmpty {session = s;asked = true;store.set(s,forKey:"chatSession-"+talker.rawValue)};if !m.isEmpty {actual = m}
                    case .paid:money = true;e.stop()
                    case .noTools:cut = true;e.stop()
                    case .text(let t,let fresh):
                        if fresh {id = nil}
                        if t.isEmpty {continue}
                        if let k = lines.lastIndex(where:{$0.id==id}) {lines[k].text += t} else {let n = Line(who:.ai,text:t);id = n.id;lines.append(n)}
                    case .work(let n):
                        id = nil;doing = Chat.title(n);if lines.last?.who != .work || lines.last?.text != doing {lines.append(Line(who:.work,text:doing))}
                    case .limit(let t):limit = t
                    case .spent(let n):tokens += n
                    case .done:done = true;doing = tr("Kończę")
                    case .failed(let t):bad = t
                    }
                }
            }
        } onCancel: {e.stop()}
        let code = await e.code()
        try Task.checkCancellation()
        if money {standing[o.plan] = .paid;throw Failure.message(tr("Program jest zalogowany kluczem API, a nie abonamentem. Zaloguj się ponownie i wybierz konto \(o.plan.account)."))}
        if cut {throw Failure.message(tr("Program \(o.plan.account) nie połączył się z narzędziami Zmory. Otwórz Zmorę ponownie i spróbuj jeszcze raz."))}
        if let bad {throw Voice.trouble(o.plan,bad.isEmpty ? e.said:bad,limit:limit)}
        guard done else {throw Voice.trouble(o.plan,e.said.isEmpty ? tr("Kod \(code)."):e.said,limit:limit)}
    }
    // A short question, to see that everything works.
    func trial() {guard !busy else {return};draft = tr("Odpowiedz jednym krótkim zdaniem, że połączenie ze Zmorą działa. Nie używaj narzędzi.");send()}
    private func talk(_ key:String) async throws {
        for _ in 0..<Chat.most {
            var id:UUID?
            let r = try await wires.ask(talker,model,key,history,rules:rules){[weak self] t in
                guard let self else {return}
                if let k = self.lines.lastIndex(where:{$0.id==id}) {self.lines[k].text += t}
                else {let l = Line(who:.ai,text:t);id = l.id;self.lines.append(l)}
            }
            try Task.checkCancellation()
            tokens += r.tokens
            switch r.end {
            case .refused:throw Failure.message(tr("Model odmówił odpowiedzi na to pytanie. Zapytaj inaczej."))
            case .long:throw Failure.message(tr("Odpowiedź była za długa i się urwała. Poproś o mniejszy krok."))
            case .full:throw Failure.message(tr("Rozmowa jest za długa. Zacznij nową."))
            case .done:history += r.kept;return
            case .again:history += r.kept;continue
            case .tools:break
            }
            guard !r.calls.isEmpty else {throw Failure.message(tr("Model wysłał niepełne polecenie. Spróbuj ponownie."))}
            history += r.kept
            var done:[(call:Reply.Call,result:[String:Any])] = []
            for c in r.calls {
                try Task.checkCancellation()
                doing = Chat.title(c.name)
                if lines.last?.who != .work || lines.last?.text != doing {lines.append(Line(who:.work,text:doing))}
                guard let host else {throw Failure.message(tr("Zmora się zamyka."))}
                let result = c.args==nil ? Assistant.failed("Pola narzędzia to nieprawidłowy JSON. Wyślij je ponownie."):await Assistant(host:host).call(c.name,c.args!)
                done.append((c,result))
            }
            try Task.checkCancellation()
            history += Wires.results(talker,done);doing = tr("Myślę")
        }
        throw Failure.message(tr("To zadanie ma za dużo kroków. Podziel je na mniejsze."))
    }
    static func title(_ tool:String)->String {
        ["odczytaj_montaz":tr("Czytam montaż"),"zmierz_obraz":tr("Mierzę obraz"),"sledz_obiekt":tr("Śledzę obiekt"),"znajdz_dzwieki":tr("Szukam dźwięków"),"zapisz_dzwieki":tr("Zapisuję dźwięki"),"rozpoznaj_dzwieki":tr("Rozpoznaję dźwięki"),"nazwij_dzwieki":tr("Zmieniam nazwy dźwięków"),"odczytaj_mowe":tr("Słucham mowy"),"odczytaj_dzwieki":tr("Czytam listę dźwięków"),"sprawdz_usuniecie":tr("Próbuję usunąć obiekt"),"odczytaj_biblioteke":tr("Czytam bibliotekę"),"zmierz_filmy":tr("Oglądam filmy"),"pokaz_klatki_filmu":tr("Patrzę na klatki filmu"),
         "zmierz_dzwiek":tr("Mierzę dźwięk"),"zmierz_rytm":tr("Szukam rytmu"),"szukaj_dzwieku":tr("Szukam dźwięku"),"pokaz_klatki":tr("Patrzę na klatki"),"zaproponuj_zmiany":tr("Przygotowuję propozycję"),"odczytaj_luty":tr("Czytam listę LUT"),
         "odczytaj_style":tr("Czytam style"),"stan_propozycji":tr("Sprawdzam propozycję"),"zaproponuj_zasade":tr("Proponuję zasadę na przyszłość"),"odczytaj_historie":tr("Czytam historię projektu"),"zaproponuj_notatke":tr("Zapisuję, co dalej")][tool] ?? tr("Pracuję")
    }
}
