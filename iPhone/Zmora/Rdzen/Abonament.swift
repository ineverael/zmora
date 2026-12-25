import Foundation

// The chat on the user's own subscription. Zmora starts the official program of the maker, already installed and signed in on this Mac.
// It never reads, copies or stores sign-in files, tokens or passwords.
enum Plan:String,CaseIterable {
    case claude,codex
    var program:String {rawValue}
    var maker:String {self == .claude ? "Anthropic":"OpenAI"}
    var account:String {self == .claude ? "Claude":"ChatGPT"}
    var help:URL {URL(string:self == .claude ? "https://code.claude.com/docs/en/setup":"https://developers.openai.com/codex")!}
    static let install = "curl -fsSL https://claude.ai/install.sh | bash"
    static let inside = "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"
    // An app opened from Finder does not know the terminal's paths.
    func find(own:String? = nil,home:String = NSHomeDirectory(),extra:[String]? = nil)->String? {
        let usual = [home+"/.local/bin/","/opt/homebrew/bin/","/usr/local/bin/"].map{$0+program}+(self == .codex ? [Plan.inside]:[])
        return ((own.map{[$0]} ?? [])+(extra ?? usual)).first{var d:ObjCBool = false;return FileManager.default.fileExists(atPath:$0,isDirectory:&d) && !d.boolValue && FileManager.default.isExecutableFile(atPath:$0)}
    }
    enum Standing:Equatable {case missing,out,paid,ready(String),broken(String)}
    func standing(_ path:String?) async->Standing {
        guard let path else {return .missing}
        let r = await Errand.quick(path,self == .claude ? ["auth","status"]:["login","status"],seconds:20)
        return read(r.code,r.out,r.err)
    }
    func read(_ code:Int32,_ out:String,_ err:String)->Standing {
        if self == .claude {
            guard let d = (try? JSONSerialization.jsonObject(with:Data(out.utf8))) as? [String:Any],let on = d["loggedIn"] as? Bool else {return .broken(Plan.hide(err.isEmpty ? out:err))}
            guard on else {return .out}
            guard d["authMethod"] as? String=="claude.ai",(d["apiProvider"] as? String ?? "firstParty")=="firstParty" else {return .paid}
            return .ready((d["subscriptionType"] as? String ?? "").capitalized)
        }
        let t = (out+err).lowercased()
        if t.contains("not logged in") {return .out}
        if t.contains("api key") {return .paid}
        if t.contains("chatgpt") {return .ready("")}
        return .broken(Plan.hide(err.isEmpty ? out:err))
    }
    // What a program says may be shown to the user, but without addresses and secrets.
    static func hide(_ t:String)->String {
        var s = t.replacingOccurrences(of:"\u{1B}\\[[0-9;?]*[A-Za-z]",with:"",options:.regularExpression)
        for p in ["https?://\\S+","sk-[A-Za-z0-9_-]+","[A-Za-z0-9_\\-.]{40,}","\\S+@\\S+"] {s = s.replacingOccurrences(of:p,with:"…",options:.regularExpression)}
        return String(s.trimmingCharacters(in:.whitespacesAndNewlines).suffix(600))
    }
    // Otherwise the program would quietly use a paid key instead of the subscription.
    static func surroundings(_ all:[String:String] = ProcessInfo.processInfo.environment)->[String:String] {
        var e = all.filter{k,_ in !["ANTHROPIC_","CLAUDE_CODE_","OPENAI_","CODEX_"].contains{k.hasPrefix($0)} && k != "CLAUDECODE" && !k.hasPrefix("AWS_BEARER") || k=="CODEX_HOME"}
        let base = "/usr/bin:/bin:/usr/sbin:/sbin";e["PATH"] = e["PATH"].map{$0+":"+base} ?? base
        e["MCP_TOOL_TIMEOUT"] = "600000";e["MAX_MCP_OUTPUT_TOKENS"] = "100000";e["ENABLE_TOOL_SEARCH"] = "false"
        e["CLAUDE_CODE_DISABLE_AUTO_MEMORY"] = "1";e["CLAUDE_CODE_DISABLE_CLAUDE_MDS"] = "1";e["DISABLE_AUTOUPDATER"] = "1"
        return e
    }
}
#if os(macOS)
// One run of a program. Its output is read line by line, its error output is always emptied, so it never stands still.
final class Errand:@unchecked Sendable {
    private static let gate = NSLock();private static var all:[ObjectIdentifier:Errand] = [:]
    private let process = Process(),lock = NSLock();private var tail = Data(),over = false,waiting:[CheckedContinuation<Int32,Never>] = [],stopping = false,inlet:Int32
    let lines:AsyncStream<Data>
    var pid:pid_t {process.processIdentifier}
    var said:String {lock.lock();defer{lock.unlock()};return String(decoding:tail,as:UTF8.self)}
    var running:Bool {lock.lock();defer{lock.unlock()};return !over}
    // keep leaves the input open for later, for example for a sign-in code.
    init(_ path:String,_ args:[String],folder:URL,environment:[String:String] = Plan.surroundings(),input:Data = Data(),keep:Bool = false) throws {
        let i = Pipe(),o = Pipe(),e = Pipe();var out:AsyncStream<Data>.Continuation!
        lines = AsyncStream(bufferingPolicy:.unbounded){out = $0}
        process.executableURL = URL(fileURLWithPath:path);process.arguments = args;process.environment = environment;process.currentDirectoryURL = folder
        process.standardInput = i;process.standardOutput = o;process.standardError = e
        inlet = dup(i.fileHandleForWriting.fileDescriptor);_ = fcntl(inlet,F_SETNOSIGPIPE,1);_ = fcntl(inlet,F_SETFD,FD_CLOEXEC)
        process.terminationHandler = {[weak self] p in self?.finish(p.terminationStatus)}
        do {try process.run()} catch {close(inlet);out.finish();throw Failure.message(tr("Nie można uruchomić programu \((path as NSString).lastPathComponent). \(error.localizedDescription)"))}
        try? i.fileHandleForWriting.close()
        Errand.gate.lock();Errand.all[ObjectIdentifier(self)] = self;Errand.gate.unlock()
        let stream = out!
        Thread.detachNewThread{[self] in read(o.fileHandleForReading.fileDescriptor){d,rest in
            var from = rest.startIndex
            while let n = d[from...].firstIndex(of:10) {if n>from {stream.yield(Data(d[from..<n]))};from = n+1}
            return from
        };_ = o;stream.finish()}
        Thread.detachNewThread{[self] in read(e.fileHandleForReading.fileDescriptor){d,_ in lock.lock();tail = Data((tail+d).suffix(8000));lock.unlock();return d.endIndex};_ = e}
        if !input.isEmpty || !keep {let fd = inlet;Thread.detachNewThread{[self] in if !input.isEmpty {_ = Errand.write(fd,input)};if !keep {shut()}}}
    }
    // Whole pieces until the end. A child that outlives the program cannot keep us waiting.
    private func read(_ fd:Int32,_ take:(Data,Data)->Data.Index) {
        var d = Data(),b = [UInt8](repeating:0,count:65536),idle = 0
        while true {
            var p = pollfd(fd:fd,events:Int16(POLLIN),revents:0);let n = poll(&p,1,200)
            if n<0,errno==EINTR {continue}
            if n==0 {if !running {idle += 1;if idle>5 {break}};continue}
            let k = Darwin.read(fd,&b,b.count);if k<0,errno==EINTR {continue};guard k>0 else {break}
            idle = 0;d.append(contentsOf:b[0..<k]);let end = take(d,d);d = Data(d[end...])
            if d.count>64_000_000 {d = Data()}
        }
        if !d.isEmpty {d.append(10);_ = take(d,d)}
    }
    private static func write(_ fd:Int32,_ d:Data)->Bool {
        d.withUnsafeBytes{p in var n = 0;while n<p.count {let k = Darwin.write(fd,p.baseAddress!+n,p.count-n);if k<=0 {if k<0,errno==EINTR {continue};return false};n += k};return true}
    }
    func send(_ t:String) {lock.lock();let fd = inlet;lock.unlock();if fd>=0 {_ = Errand.write(fd,Data(t.utf8))}}
    private func shut() {lock.lock();if inlet>=0 {close(inlet);inlet = -1};lock.unlock()}
    private func finish(_ code:Int32) {
        shut();lock.lock();over = true;let w = waiting;waiting = [];lock.unlock();w.forEach{$0.resume(returning:code)}
        Errand.gate.lock();Errand.all[ObjectIdentifier(self)] = nil;Errand.gate.unlock()
    }
    func code() async->Int32 {
        await withCheckedContinuation{c in lock.lock();if over {lock.unlock();c.resume(returning:process.terminationStatus)} else {waiting.append(c);lock.unlock()}}
    }
    static func family(_ p:pid_t)->[pid_t] {
        var b = [pid_t](repeating:0,count:256);let n = Int(proc_listchildpids(p,&b,Int32(b.count*MemoryLayout<pid_t>.size)))
        guard n>0 else {return []};let own = b.prefix(min(n,b.count)).filter{$0>0};return own+own.flatMap(family)
    }
    // First politely, then firmly, together with everything it started.
    func stop() {
        lock.lock();let go = !over && !stopping;stopping = true;lock.unlock();guard go else {return}
        let me = pid;var kin = Errand.family(me);kill(me,SIGINT)
        DispatchQueue.global().asyncAfter(deadline:.now()+3){[self] in
            if running {kin += Errand.family(me);kill(me,SIGTERM)}
            let left = Set(kin).filter{kill($0,0)==0};left.forEach{kill($0,SIGTERM)}
            DispatchQueue.global().asyncAfter(deadline:.now()+2){[self] in if running {kill(me,SIGKILL)};left.filter{kill($0,0)==0}.forEach{kill($0,SIGKILL)}}
        }
    }
    // Zmora is closing.
    static func stopAll() {gate.lock();let a = Array(all.values);gate.unlock();for e in a where e.running {let k = family(e.pid);kill(e.pid,SIGTERM);k.forEach{kill($0,SIGTERM)}}}
    // Apart from the caller, so closing a window half way does not look like a broken program.
    static func quick(_ path:String,_ args:[String],seconds:Double,input:Data = Data(),folder:URL = FileManager.default.temporaryDirectory) async->(code:Int32,out:String,err:String) {
        await Task.detached {
            guard let e = try? Errand(path,args,folder:folder,input:input) else {return (-1,"","")}
            let clock = Task {try await Task.sleep(nanoseconds:UInt64(seconds*1e9));e.stop()}
            var d = Data();for await l in e.lines {d.append(l);d.append(10)}
            let c = await e.code();clock.cancel();return (c,String(decoding:d,as:UTF8.self),e.said)
        }.value
    }
}
#else
// An iPhone cannot start other programs, so the chat on a subscription is not available there. Only an API key works.
final class Errand:@unchecked Sendable {
    let lines = AsyncStream<Data>{$0.finish()}
    var said:String {""}
    var running:Bool {false}
    init(_ path:String,_ args:[String],folder:URL,environment:[String:String] = [:],input:Data = Data(),keep:Bool = false) throws {
        throw Failure.message(tr("Nie można uruchomić programu \((path as NSString).lastPathComponent). \("iOS")"))
    }
    func send(_ t:String) {}
    func code() async->Int32 {-1}
    func stop() {}
    static func stopAll() {}
    static func quick(_ path:String,_ args:[String],seconds:Double,input:Data = Data(),folder:URL = FileManager.default.temporaryDirectory) async->(code:Int32,out:String,err:String) {(-1,"","")}
}
#endif
// Words of both programs in one shape.
enum Voice {
    enum Event:Equatable {
        case begin(session:String,model:String),paid,noTools
        case text(String,fresh:Bool),work(String),limit(String),spent(Int),done,failed(String)
    }
    struct Order {
        var plan:Plan,program:String,model:String,careful:Bool,session:String?,first:Bool   // first: the session is new
        var question:String,rules:URL,links:URL,features:Set<String> = []
        // Each part is a separate argument, no shell. The question goes through the input, so it can never become an option.
        var arguments:[String] {
            if plan == .claude {
                return ["-p","--output-format","stream-json","--verbose","--include-partial-messages","--tools","","--strict-mcp-config","--mcp-config",links.path,
                        "--allowedTools","mcp__lumora__*","--permission-mode","dontAsk","--setting-sources","","--disable-slash-commands",
                        "--append-system-prompt-file",rules.path,"--model",model,"--effort",careful ? "high":"low",first ? "--session-id":"--resume",session ?? ""]
            }
            func quoted(_ s:String)->String {
                let j = (try? JSONSerialization.data(withJSONObject:[s],options:.withoutEscapingSlashes)).map{String(decoding:$0,as:UTF8.self)} ?? "[\"\"]"
                return String(j.dropFirst().dropLast()).replacingOccurrences(of:"\u{7F}",with:"")
            }
            let words = ((try? String(contentsOf:rules,encoding:.utf8)) ?? "")+Voice.scripts
            var a = first || session==nil ? ["exec","--json","-s","read-only","--no-subagents"]:["exec","resume",session!,"--json","-c","sandbox_mode=\"read-only\""]
            a += ["--ignore-user-config","--ignore-rules","--skip-git-repo-check","--web-search","disabled","--effort",careful ? "high":"low"]
            a += Voice.unneeded.filter(features.contains).flatMap{["--disable",$0]}
            for c in ["approval_policy=\"never\"","mcp_servers.lumora.command="+quoted(links.path),"mcp_servers.lumora.required=true","mcp_servers.lumora.default_tools_approval_mode=\"approve\"",
                      "mcp_servers.lumora.tool_timeout_sec=600","developer_instructions="+quoted(words)] {a += ["-c",c]}
            if !model.isEmpty {a += ["-m",model]}
            return a+["-"]
        }
    }
    // Models of ChatGPT call every tool, also Zmora's, from short scripts. That is why code_mode_host has to stay on: it runs them, without files and network.
    static let scripts = "\n\nNarzędzia Zmory wywołujesz w exec jako tools.mcp__lumora__NAZWA({...}), np. await tools.mcp__lumora__odczytaj_montaz({}). Są tam zawsze, nawet gdy brakuje ich w opisie exec: pełną listę daje ALL_TOOLS. Klatki pokaż sobie przez image(...) na elementach content typu image. Innych narzędzi nie używaj."
    // Everything of Codex that montage does not need. Only names the user's version knows are passed on.
    static let unneeded = ["shell_tool","unified_exec","view_image","image_generation","apps","plugins","remote_plugin","browser_use","browser_use_external","browser_use_full_cdp_access","in_app_browser",
                           "computer_use","hooks","goals","multi_agent","tool_suggest","skill_mcp_dependency_install","workspace_dependencies","shell_snapshot","sleep_tool"]
    static func features(_ list:String)->Set<String> {Set(list.split(separator:"\n").compactMap{$0.split(separator:" ").first.map(String.init)})}
    static func read(_ p:Plan,_ line:Data)->[Event] {
        guard let d = (try? JSONSerialization.jsonObject(with:line)) as? [String:Any] else {return []}
        return p == .claude ? claude(d):codex(d)
    }
    private static func tool(_ n:String)->String {n.components(separatedBy:"__").last ?? n}
    private static func claude(_ d:[String:Any])->[Event] {
        switch d["type"] as? String {
        case "system":
            guard d["subtype"] as? String=="init" else {return []}
            var out = [Event.begin(session:d["session_id"] as? String ?? "",model:d["model"] as? String ?? "")]
            if let k = d["apiKeySource"] as? String,k != "none" {out.append(.paid)}
            if let s = d["mcp_servers"] as? [[String:Any]],!s.contains(where:{$0["name"] as? String=="lumora" && $0["status"] as? String != "failed"}) {out.append(.noTools)}
            return out
        case "stream_event":
            guard d["parent_tool_use_id"] is NSNull || d["parent_tool_use_id"]==nil,let e = d["event"] as? [String:Any] else {return []}
            if e["type"] as? String=="content_block_start",let b = e["content_block"] as? [String:Any] {
                if b["type"] as? String=="text" {return [.text(b["text"] as? String ?? "",fresh:true)]}
                if b["type"] as? String=="tool_use" {return [.work(tool(b["name"] as? String ?? ""))]}
            }
            if e["type"] as? String=="content_block_delta",let x = e["delta"] as? [String:Any],x["type"] as? String=="text_delta",let t = x["text"] as? String {return [.text(t,fresh:false)]}
            return []
        case "rate_limit_event":
            guard let i = d["rate_limit_info"] as? [String:Any],let t = limit(i) else {return []}
            return [.limit(t)]
        case "result":
            var out:[Event] = []
            if let u = d["usage"] as? [String:Any] {out.append(.spent(["input_tokens","cache_read_input_tokens","cache_creation_input_tokens","output_tokens"].reduce(0){$0+(u[$1] as? Int ?? 0)}))}
            // An expired sign-in or a used up limit can still call itself a success.
            if d["is_error"] as? Bool==true || (d["subtype"] as? String ?? "success") != "success" {
                out.append(.failed(([d["result"] as? String]+(d["errors"] as? [String] ?? []).map{Optional($0)}).compactMap{$0}.joined(separator:" ")))
            } else {out.append(.done)}
            return out
        default:return []
        }
    }
    static func limit(_ i:[String:Any],zone:TimeZone = .current)->String? {
        let w = i["unifiedWindows"] as? [String:[String:Any]] ?? [:],one = w["five_hour"] ?? w.values.max{($0["utilization"] as? Double ?? 0)<($1["utilization"] as? Double ?? 0)} ?? i
        guard let u = one["utilization"] as? Double,u.isFinite,u>=0 else {return nil}
        var t = tr("Limit: \(Int((min(u,1)*100).rounded()))%")
        if let s = one["resetsAt"] as? Double,s>1_000_000_000,s<100_000_000_000 {let f = DateFormatter();f.locale = Locale(identifier:"pl_PL");f.timeZone = zone;f.dateFormat = "H:mm";t += tr(", odnowi się o ")+f.string(from:Date(timeIntervalSince1970:s))}
        return t
    }
    private static func codex(_ d:[String:Any])->[Event] {
        let i = d["item"] as? [String:Any]
        switch d["type"] as? String {
        case "thread.started":return [.begin(session:d["thread_id"] as? String ?? "",model:"")]
        case "item.started":return i?["type"] as? String=="mcp_tool_call" ? [.work(tool(i?["tool"] as? String ?? ""))]:[]
        case "item.completed":
            if i?["type"] as? String=="error",(i?["message"] as? String ?? "").lowercased().contains("code mode is unavailable") {return [.noTools]}
            return i?["type"] as? String=="agent_message" ? [.text(i?["text"] as? String ?? "",fresh:true)]:[]
        case "turn.completed":
            let u = d["usage"] as? [String:Any] ?? [:];return [.spent(["input_tokens","output_tokens"].reduce(0){$0+(u[$1] as? Int ?? 0)}),.done]
        case "turn.failed":return [.failed((d["error"] as? [String:Any])?["message"] as? String ?? "")]
        // Codex also reports a broken line this way and then goes on by itself.
        case "error":let m = d["message"] as? String ?? "";return m.lowercased().contains("reconnecting") ? []:[.failed(m)]
        default:return []
        }
    }
    enum Trouble:Error {case gone,out,other(String)}
    static func trouble(_ p:Plan,_ raw:String,limit:String)->Trouble {
        let t = raw.lowercased();func has(_ all:String...)->Bool {all.contains{t.contains($0)}}
        if has("no conversation found","no rollout found","thread not found","session not found") {return .gone}
        if has("not logged in","please run /login","oauth token","invalid authentication","401 unauthorized","refresh token","sign in again") {return .out}
        if has("hit your","limit reached","usage limit","rate limit","out of extra usage") {return .other(tr("Limit abonamentu \(p.account) jest wyczerpany. ")+(limit.isEmpty ? Plan.hide(raw):limit+"."))}
        if has("selected model","model is not","model_not_found","not supported when using codex with a chatgpt") {return .other(tr("Twój plan nie obejmuje tego modelu. Wybierz w menu ")+(p == .claude ? "Sonnet.":tr("„Domyślny”.")))}
        if has("prompt is too long","context window") {return .other(tr("Rozmowa jest za długa. Zacznij nową."))}
        return .other(tr("Program \(p.account) przerwał odpowiedź. ")+Plan.hide(raw))
    }
    // The models this account may use. Nil when the program does not say.
    static func models(_ program:String,folder:URL) async->[(id:String,title:String)]? {
        guard let e = try? Errand(program,["app-server"],folder:folder,keep:true) else {return nil}
        let clock = Task {try await Task.sleep(nanoseconds:15_000_000_000);e.stop()};defer {clock.cancel();e.stop()}
        for m in [#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"lumora","version":"1"}}}"#,#"{"jsonrpc":"2.0","method":"initialized"}"#,#"{"jsonrpc":"2.0","id":2,"method":"model/list","params":{}}"#] {e.send(m+"\n")}
        for await l in e.lines {
            guard let d = (try? JSONSerialization.jsonObject(with:l)) as? [String:Any],d["id"] as? Int==2 else {continue}
            return listed(d)
        }
        return nil
    }
    static func listed(_ d:[String:Any])->[(id:String,title:String)]? {
        guard let all = (d["result"] as? [String:Any])?["data"] as? [[String:Any]] else {return nil}
        let m = all.filter{$0["hidden"] as? Bool != true}.compactMap{x in (x["id"] as? String).map{(id:$0,title:(x["displayName"] as? String ?? $0)+(x["isDefault"] as? Bool==true ? tr(", domyślny"):""))}}
        return m.isEmpty ? nil:m
    }
}
