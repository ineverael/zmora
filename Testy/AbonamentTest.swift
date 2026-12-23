import Foundation
import AVFoundation

// Stands in for the program of the maker. A small script that writes down what it was given and says prepared words.
private struct Puppet {
    let dir:URL;var path:String {dir.appendingPathComponent("program").path}
    init(_ d:URL) throws {
        dir = d;try FileManager.default.createDirectory(at:d,withIntermediateDirectories:true)
        try #"""
        #!/bin/sh
        D='\#(d.path)'
        case "$*" in
        "auth status"|"login status") cat "$D/stan"; exit `cat "$D/kod"`;;
        "features list") printf 'shell_tool   stable   true\napps    stable   true\n'; exit 0;;
        "app-server") . "$D/modele"; exit 0;;
        "auth login --claudeai"|"login") . "$D/logowanie"; exit $?;;
        "auth logout"|"logout") echo '{"loggedIn":false}' > "$D/stan"; echo 1 > "$D/kod"; exit 0;;
        esac
        printf '%s\0' "$@" > "$D/argumenty"; env > "$D/srodowisko"; pwd > "$D/miejsce"; ls -A > "$D/zawartosc"; cat > "$D/wejscie"
        . "$D/bieg"
        """#.write(toFile:path,atomically:true,encoding:.utf8)
        try FileManager.default.setAttributes([.posixPermissions:0o755],ofItemAtPath:path)
        try state(#"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty","subscriptionType":"pro"}"#,0)
    }
    func put(_ n:String,_ t:String) throws {try t.write(to:dir.appendingPathComponent(n),atomically:true,encoding:.utf8)}
    func get(_ n:String)->String {(try? String(contentsOf:dir.appendingPathComponent(n),encoding:.utf8)) ?? ""}
    func state(_ t:String,_ code:Int) throws {try put("stan",t);try put("kod","\(code)")}
    func run(_ shell:String) throws {try put("bieg",shell)}
    func say(_ l:[String],then:String = "") throws {try put("slowa",l.joined(separator:"\n")+"\n");try run("cat '\(dir.path)/slowa'\n"+then)}
    var args:[String] {self.get("argumenty").split(separator:"\0",omittingEmptySubsequences:false).dropLast().map(String.init)}
}
private func json(_ d:[String:Any])->String {String(decoding:try! JSONSerialization.data(withJSONObject:d),as:UTF8.self)}
private let hello = #"{"type":"system","subtype":"init","session_id":"SESJA","model":"claude-sonnet-5-6","apiKeySource":"none","tools":[],"mcp_servers":[{"name":"lumora","status":"connected"}]}"#
private func event(_ e:[String:Any])->String {json(["type":"stream_event","parent_tool_use_id":NSNull(),"event":e])}
private func start(_ b:[String:Any])->String {event(["type":"content_block_start","index":0,"content_block":b])}
private func bit(_ t:String)->String {event(["type":"content_block_delta","index":0,"delta":["type":"text_delta","text":t]])}
private func end(_ more:[String:Any] = [:])->String {json(["type":"result","subtype":"success","is_error":false,"result":"","usage":["input_tokens":30,"cache_read_input_tokens":10,"output_tokens":2]].merging(more){$1})}
private func alive(_ t:String)->Bool {guard let p = pid_t(t.trimmingCharacters(in:.whitespacesAndNewlines)) else {return false};return kill(p,0)==0}
private final class NoKeys:KeyBox,@unchecked Sendable {
    func has(_ t:Talker)->Bool {false}
    func read(_ t:Talker)->String? {nil}
    func write(_ t:Talker,_ key:String?) throws {}
}
@MainActor private final class Table:AssistantHost {
    var project:Project,framesAllowed = false,filtersOnCPU = false,got:Proposal?
    var proposalState:(id:UUID,state:Proposal.State)? {got.map{($0.id,.czeka)}}
    init(_ p:Project) {project = p}
    func reach() throws->Reach {Reach(project,nil)}
    func receive(_ p:Proposal) throws {got = p}
    func log(_ t:String) {}
}
@MainActor func testPlan(_ dir:URL) async throws {
    let suite = "ZmoraAbonament-"+UUID().uuidString,store = UserDefaults(suiteName:suite)!;defer {store.removePersistentDomain(forName:suite)}
    let p = try Puppet(dir.appendingPathComponent("claude program")),x = try Puppet(dir.appendingPathComponent("codex program"))
    try x.state("Logged in using ChatGPT\n",0);try x.put("modele","exit 1")
    var doors:[Bool] = []
    func make()->Chat {
        let c = Chat(keys:NoKeys(),store:store);c.places = [.claude:[p.path],.codex:[x.path]]
        c.folder = dir.appendingPathComponent("Czat");c.papers = dir.appendingPathComponent("Polaczenie");c.door = {doors.append($0)};return c
    }
    func rest(_ c:Chat,_ most:Double = 15) async {let t = Date();while c.busy,Date().timeIntervalSince(t)<most {try? await Task.sleep(nanoseconds:10_000_000)};check(!c.busy,"czat stoi")}
    func ask(_ c:Chat,_ t:String) async {c.draft = t;c.send();await rest(c)}
    func wait(_ t:String,_ f:()->Bool) async {let s = Date();while !f(),Date().timeIntervalSince(s)<10 {try? await Task.sleep(nanoseconds:20_000_000)};check(f(),t)}

    // States.
    let c = make();check(!c.ready,"przed sprawdzeniem");var s = await c.check(.claude);check(s == .ready("Pro") && c.ready,"gotowy \(s)")
    for (t,k,w) in [(#"{"loggedIn":false}"#,1,Plan.Standing.out),(#"{"loggedIn":true,"authMethod":"api_key"}"#,0,.paid),(#"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"bedrock"}"#,0,.paid)] {try p.state(t,k);s = await c.check(.claude);check(s==w && !c.ready,"stan \(t): \(s)")}
    try p.state("Coś poszło źle https://claude.ai/login?code=TAJNE jan@example.com",2);s = await c.check(.claude)
    if case .broken(let t) = s {check(!t.contains("TAJNE") && !t.contains("jan@") && t.contains("Coś"),"ukryte adresy \(t)")} else {check(false,"zły stan \(s)")}
    c.places = [.claude:["/nie/ma"],.codex:[]];s = await c.check(.claude);check(s == .missing,"brak programu");c.places = [.claude:[p.path],.codex:[x.path]]
    check(Plan.codex.read(1,"","Not logged in\n") == .out && Plan.codex.read(0,"Logged in using an API key - sk-***","") == .paid && Plan.codex.read(0,"","Logged in using ChatGPT") == .ready(""),"stany Codex")
    check(Plan.claude.find(own:dir.path,extra:[p.path])==p.path && Plan.claude.find(own:x.path,extra:[p.path])==x.path,"folder to nie program, wskazany ma pierwszeństwo")
    let home = dir.appendingPathComponent("dom");try FileManager.default.createDirectory(at:home.appendingPathComponent(".local/bin"),withIntermediateDirectories:true);try FileManager.default.copyItem(atPath:p.path,toPath:home.path+"/.local/bin/claude")
    check(Plan.claude.find(home:home.path)==home.path+"/.local/bin/claude","szukanie bez PATH")
    try p.state(#"{"loggedIn":true,"authMethod":"claude.ai","subscriptionType":"pro"}"#,0);_ = await c.check(.claude)
    print("OK • abonament: stany konta, szukanie programu, bez adresów i tajemnic")

    // The environment has no paid keys.
    let env = Plan.surroundings(["ANTHROPIC_API_KEY":"a","ANTHROPIC_AUTH_TOKEN":"b","CLAUDE_CODE_OAUTH_TOKEN":"c","OPENAI_API_KEY":"d","CODEX_API_KEY":"e","ANTHROPIC_BASE_URL":"f","CLAUDECODE":"1","HOME":"/x","CODEX_HOME":"/y","CLAUDE_CONFIG_DIR":"/z"])
    check(!["a","b","c","d","e","f"].contains{env.values.contains($0)} && env["CLAUDECODE"]==nil && env["HOME"]=="/x" && env["CODEX_HOME"]=="/y" && env["CLAUDE_CONFIG_DIR"]=="/z" && env["PATH"]!.contains("/usr/bin"),"środowisko")

    // A question: text in pieces, a letter cut in half, tools, unknown and broken lines, a flood of errors.
    c.about = "Ciemny styl"
    let q = "- \"Zrób\" 'cieplej' $(whoami)\n--model opus"
    try p.put("a",[hello,json(["type":"cos_nowego","x":1]),"{zepsute",start(["type":"text","text":""]),bit("Spraw"),bit("dzam. ")].joined(separator:"\n")+"\n")
    try p.put("b",[start(["type":"tool_use","name":"mcp__lumora__odczytaj_montaz"]),start(["type":"tool_use","name":"mcp__lumora__zmierz_obraz"]),
                   json(["type":"rate_limit_event","rate_limit_info":["status":"allowed","unifiedWindows":["five_hour":["utilization":0.65,"resetsAt":1798027800],"seven_day":["utilization":0.2,"resetsAt":1798527800]]]]),
                   start(["type":"text","text":""]),bit("Gotowe."),end()].joined(separator:"\n"))
    try p.run(#"yes 'bardzo dlugi blad' | head -c 3000000 >&2; cat "$D/a"; printf '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"\304'; sleep 0.2; printf '\205"}}}\n'; cat "$D/b""#)
    await ask(c,q)
    check(c.lines.map{$0.who}==[.user,.ai,.work,.work,.ai] && c.lines[1].text=="Sprawdzam. ą" && c.lines[4].text=="Gotowe.","rozmowa \(c.lines.map{$0.text})")
    check(c.actual=="claude-sonnet-5-6" && c.tokens==42 && c.limit.hasPrefix("Limit: 65%, odnowi się o ") && doors==[true,false],"model, tokeny, limit \(c.limit) \(doors)")
    check(p.get("wejscie")==q,"pytanie przez wejście");let a = p.args
    let words = c.papers.appendingPathComponent("zasady-claude.txt").path,links = c.papers.appendingPathComponent("narzedzia.json").path
    check(a==["-p","--output-format","stream-json","--verbose","--include-partial-messages","--tools","","--strict-mcp-config","--mcp-config",links,"--allowedTools","mcp__lumora__*","--permission-mode","dontAsk","--setting-sources","","--disable-slash-commands","--append-system-prompt-file",words,"--model","sonnet","--effort","low","--session-id",a.last!] && UUID(uuidString:a.last!) != nil,"argumenty \(a)")
    check(p.get("miejsce").hasSuffix("/Czat\n") && p.get("zawartosc").isEmpty,"pusty folder roboczy");check(!p.get("srodowisko").contains("ANTHROPIC_") && !p.get("srodowisko").contains("OPENAI_API_KEY"),"środowisko programu")
    let rules = try String(contentsOfFile:words,encoding:.utf8);check(rules.hasPrefix(Chat.guidance) && rules.hasSuffix("Ciemny styl"),"upodobania w zasadach")
    let servers = (try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:links))) as! [String:Any])["mcpServers"] as! [String:Any];check(Array(servers.keys)==["lumora"],"tylko Zmora")
    c.tell("Użytkownik zastosował propozycję.");c.careful = true;try p.say([hello,start(["type":"text","text":"Tak"]),end()]);await ask(c,"Dalej")
    check(p.args.suffix(4)==["--effort","high","--resume","SESJA"] && p.get("wejscie").hasPrefix("[Wiadomość od Zmory: Użytkownik zastosował propozycję.]\n"),"ciąg dalszy \(p.args.suffix(4))")
    print("OK • abonament Claude: argumenty, kawałki tekstu, narzędzia, limit, ciąg dalszy")

    // The conversation survives Zmora, and its loss is told.
    let d = make();_ = await d.check(.claude);check(d.session=="SESJA" && d.careful && d.about=="Ciemny styl","pamięta rozmowę i wybór")
    try p.put("dobre",[hello.replacingOccurrences(of:"SESJA",with:"NOWA"),start(["type":"text","text":"Jestem"]),end()].joined(separator:"\n")+"\n")
    try p.run(#"case "$*" in *--resume*) echo 'No conversation found with session ID: SESJA' >&2; exit 1;; esac; cat "$D/dobre""#)
    await ask(d,"Pamiętasz?");check(d.session=="NOWA" && d.lines.map{$0.who}==[.user,.work,.ai],"nowa po utracie \(d.lines.map{$0.text})")
    d.fresh();check(d.session==nil && make().session==nil,"nowa rozmowa zapomina")

    // Failures give the question back, and the tools close again.
    doors = [];let cases:[(String,[String],String,String)] = [
        ("wygasłe",[hello,end(["is_error":true,"result":"Not logged in · Please run /login"])],"","Logowanie wygasło"),
        ("limit",[hello,json(["type":"rate_limit_event","rate_limit_info":["utilization":1.0,"resetsAt":1798027800]]),end(["is_error":true,"result":"You've hit your session limit"])],"","Limit abonamentu Claude jest wyczerpany. Limit: 100%, odnowi się o "),
        ("model",[hello,end(["is_error":true,"result":"There's an issue with the selected model"])],"","Wybierz w menu Sonnet"),
        ("nagły koniec",[hello,bit("Zaczy")],"echo 'awaria sk-ant-abcdef' >&2; exit 3","awaria …"),("cisza",[],"exit 0","Kod 0"),
        ("bez narzędzi",[hello.replacingOccurrences(of:"connected",with:"failed")],"sleep 30","nie połączył się z narzędziami"),
        ("klucz",[hello.replacingOccurrences(of:"\"none\"",with:"\"ANTHROPIC_API_KEY\"")],"sleep 30","kluczem API")]
    for (n,l,then,want) in cases {
        _ = await c.check(.claude);c.fresh();try p.say(l,then:then);await ask(c,"Pytanie");check(c.lines.last!.who == .trouble && c.lines.last!.text.contains(want) && c.draft=="Pytanie","\(n): \(c.lines.map{$0.text})")
        if n=="wygasłe" {check(c.standing[.claude] == .out && !c.ready,"stan po wygaśnięciu")};if n=="klucz" {check(c.standing[.claude] == .paid,"stan po kluczu")}
    }
    check(doors==cases.flatMap{_ in [true,false]},"połączenie wraca po każdym błędzie")
    c.door = {if $0 {throw Failure.message("Zajęte połączenie.")}};await ask(c,"Pytanie");check(c.lines.last!.text=="Zajęte połączenie.","błąd połączenia");c.door = {doors.append($0)}
    print("OK • abonament: utracona rozmowa, wygasłe logowanie, limit, awarie, klucz zamiast abonamentu")

    // Stopping leaves nothing behind: thinking, a tool's child, and a program that will not listen.
    _ = await c.check(.claude);c.fresh()
    for (n,trap) in [("grzeczny",""),("uparty","trap '' INT; ")] {
        try p.put("kid","");try p.say([hello,start(["type":"tool_use","name":"mcp__lumora__zmierz_obraz"])],then:trap+#"echo $$ > "$D/ja"; sleep 60 & echo $! > "$D/kid"; wait"#)
        c.draft = "Długo";c.send();await wait("ruszył"){!p.get("kid").isEmpty};check(alive(p.get("ja")) && alive(p.get("kid")),"działa")
        let t = Date();c.stop();await rest(c);check(c.lines.last!.text=="Zatrzymano." && c.draft=="Długo" && Date().timeIntervalSince(t)<8,"zatrzymanie \(n)")
        await wait("zostały procesy: \(n)"){!alive(p.get("ja")) && !alive(p.get("kid"))}
    }
    try p.put("kid","");try p.run(#"sleep 60 & echo $! > "$D/kid"; echo $$ > "$D/ja"; wait"#);c.draft = "Koniec";c.send();await wait("ruszył"){!p.get("ja").isEmpty && alive(p.get("ja")) && alive(p.get("kid"))};Errand.stopAll();await rest(c);await wait("zamknięcie Zmory"){!alive(p.get("ja")) && !alive(p.get("kid"))}
    // A new conversation begun during an answer does not take the old one back.
    try p.say([],then:#"echo $$ > "$D/ja"; sleep 1; cat "$D/dobre""#);c.fresh();c.draft = "Stare";c.send();try await Task.sleep(nanoseconds:200_000_000);c.fresh();await rest(c);check(c.session==nil && c.lines.isEmpty,"stara rozmowa nie wraca")
    c.patience = 0.5;try p.say([hello],then:"sleep 3; cat '\(p.dir.path)/dobre'");c.draft = "Cicho";c.send();await wait("pyta o czekanie"){c.quiet};c.goOn();check(!c.quiet && c.busy,"czeka dalej");await rest(c);check(c.lines.last!.text=="Jestem" && !c.quiet,"doczekał się");c.patience = 180
    print("OK • abonament: zatrzymanie bez pozostałych procesów, zamknięcie Zmory, długa cisza")

    // Real tools through the socket: a proposal, applying it, and hidden frames.
    let u = dir.appendingPathComponent("a.mov");try await Lab.film(u,times:Lab.even(60,1000,30000),end:time(2),color:{_ in (0.3,0.4,0.5)})
    let table = Table(Project(clips:[try await Movie.probe(u)])),helper = Assistant(host:table),socket = "/tmp/lumora-\(UUID().uuidString.prefix(8)).sock";var server:Server?
    c.host = table;c.door = {on in if on {server = try Server(path:socket){await Server.answer($0,helper)}} else {server?.stop();server = nil}}
    func tool(_ n:String,_ f:[String:Any])->String {"printf '%s\\n' '\(json(["narzedzie":n,"pola":f]))' | nc -w 2 -U \(socket) > \"$D/wynik\"\n"}
    let one = Reach(table.project,nil).revision
    c.fresh();try p.say([hello,start(["type":"tool_use","name":"mcp__lumora__zaproponuj_zmiany"])],then:tool("zaproponuj_zmiany",["wersja":one,"tytul":"Cieplej","uzasadnienie":"Prośba","zmiany":[["typ":"kolor","element":"1","korekcja":["temperatura":0.3]]]])+"cat \"$D/dobre\"")
    await ask(c,"Cieplej");check(table.got?.title=="Cieplej" && table.project.clips[0].grade==Grade() && !FileManager.default.fileExists(atPath:socket),"propozycja przez program \(p.get("wynik").prefix(300))")
    table.project = table.got!.result;c.tell("Użytkownik zastosował propozycję „Cieplej”.");let two = Reach(table.project,nil).revision;check(one != two,"nowa wersja")
    try p.say([hello],then:tool("odczytaj_montaz",[:])+"cat \"$D/dobre\"");await ask(c,"I co?");check(p.get("wynik").contains(two) && p.get("wejscie").contains("zastosował"),"następne pytanie zna nowy stan")
    try p.say([hello],then:tool("pokaz_klatki",["wersja":two,"element":"1","liczba":1])+"cat \"$D/dobre\"");await ask(c,"Pokaż");check(!p.get("wynik").contains("image/jpeg") && p.get("wynik").contains("isError"),"bez zgody nie ma klatek \(p.get("wynik").prefix(200))")
    print("OK • abonament: narzędzia przez połączenie, propozycja, Zastosuj, klatki tylko za zgodą")

    // Codex.
    c.door = {doors.append($0)};try x.put("modele",#"read a; read b; read c; echo '{"id":1,"result":{}}'; echo '{"id":2,"result":{"data":[{"id":"gpt-a","displayName":"GPT A","isDefault":true},{"id":"gpt-b","displayName":"GPT B"},{"id":"tajny","hidden":true}]}}'; sleep 30"#)
    c.choose(.codexPlan);check(c.lines.isEmpty && c.model.isEmpty && c.session==nil && !c.careful,"wybór osobno dla konta");_ = await c.check(.codex)
    check(c.ready && c.models(.codexPlan).map{$0.id}==["","gpt-a","gpt-b"] && c.models(.codexPlan)[1].title=="GPT A, domyślny","modele \(c.models(.codexPlan))")
    try x.say([json(["type":"thread.started","thread_id":"WATEK"]),json(["type":"turn.started"]),json(["type":"error","message":"Reconnecting... 1/5"]),json(["type":"item.started","item":["type":"mcp_tool_call","server":"lumora","tool":"odczytaj_montaz"]]),
               json(["type":"item.completed","item":["type":"mcp_tool_call","tool":"odczytaj_montaz"]]),json(["type":"item.completed","item":["type":"agent_message","text":"Widzę las."]]),json(["type":"turn.completed","usage":["input_tokens":20,"cached_input_tokens":5,"output_tokens":3]])])
    await ask(c,q);check(c.lines.map{$0.who}==[.user,.work,.ai] && c.lines[2].text=="Widzę las." && c.tokens==23 && x.get("wejscie")==q,"Codex \(c.lines.map{$0.text})")
    let b = x.args;check(Array(b.prefix(5))==["exec","--json","-s","read-only","--no-subagents"] && b.last=="-" && !b.contains("-m") && !b.contains(q),"argumenty Codex")
    for w in ["--ignore-user-config","--ignore-rules","--skip-git-repo-check","shell_tool","apps","approval_policy=\"never\"","mcp_servers.lumora.command=\"\(Wire.launcher)\"","mcp_servers.lumora.required=true","mcp_servers.lumora.tool_timeout_sec=600"] {check(b.contains(w),"brak \(w)")}
    check(!b.contains("browser_use") && b.contains{$0.hasPrefix("developer_instructions=\"") && !$0.contains("\n")},"tylko znane funkcje, zasady w jednym wierszu")
    // Every present model of ChatGPT reaches tools only through scripts. Turned off, it answers but never sees the montage.
    check(!Voice.unneeded.contains("code_mode_host") && b.contains{$0.contains("tools.mcp__lumora__")},"narzędzia Zmory dostępne ze skryptów")
    check(Voice.read(.codex,Data(#"{"type":"item.completed","item":{"id":"i","type":"error","message":"Code Mode is unavailable because code-mode host is disabled."}}"#.utf8))==[.noTools] && Voice.read(.codex,Data(#"{"type":"item.completed","item":{"id":"i","type":"error","message":"inne"}}"#.utf8)).isEmpty,"brak narzędzi widać w czacie")
    c.careful = true;await ask(c,"Dalej");check(Array(x.args.prefix(6))==["exec","resume","WATEK","--json","-c","sandbox_mode=\"read-only\""] && !x.args.contains("--no-subagents") && x.args.contains("high"),"ciąg dalszy Codex")
    c.choose(.codexPlan,"gpt-b");try x.say([json(["type":"thread.started","thread_id":"W2"]),json(["type":"turn.failed","error":["message":"You've hit your usage limit."]])]);await ask(c,"Limit");let m = x.args.firstIndex(of:"-m");check(m != nil && x.args[m!+1]=="gpt-b" && c.lines.last!.text.contains("Limit abonamentu ChatGPT"),"limit Codex \(c.lines.last!.text)")
    try x.put("modele","exit 1");let again = make();_ = await again.check(.codex);check(again.talker == .codexPlan && again.model=="gpt-b" && again.models(.codexPlan).map{$0.id}==[""],"pamięta konto, pusta lista");again.choose(.claudePlan);check(again.model=="sonnet","Claude ma swój model")
    print("OK • abonament Codex: argumenty, zdarzenia, modele, ciąg dalszy, limit")

    // The first connection.
    let g = make();g.choose(.claudePlan);g.places = [.claude:[dir.path+"/jeszcze/claude"],.codex:[x.path]];let j = Joining(.claude,g)
    await j.refresh();check(j.step == .program,"czysty Mac");try p.state(#"{"loggedIn":false}"#,1)
    g.places = [.claude:[p.path],.codex:[x.path]];await j.refresh();check(j.step == .account && j.problem==nil,"zainstalowany sam się zalicza")
    try p.put("logowanie","echo $$ > \"$D/ja\"; sleep 60");j.login();await wait("logowanie ruszyło"){j.signing && !p.get("ja").isEmpty && alive(p.get("ja"))};j.cancel();await wait("anulowane"){!j.signing};check(j.step == .account && j.problem==nil,"anulowanie bez błędu \(j.problem ?? "")");await wait("proces logowania"){!alive(p.get("ja"))}
    j.patience = 0.3;j.login();await wait("za długo"){!j.signing};check(j.problem?.contains("Spróbuj ponownie")==true,"za długo \(j.problem ?? "")");j.patience = 300
    try p.put("logowanie","echo 'blad https://claude.ai/oauth?code=TAJNE'; exit 1");j.login();await wait("nieudane"){!j.signing};check(j.problem != nil && !j.details.contains("TAJNE") && j.details.contains("blad"),"szczegóły \(j.details)")
    try p.put("logowanie",#"read k; if [ "$k" = 'KOD-123' ]; then echo '{"loggedIn":true,"authMethod":"api_key"}' > "$D/stan"; echo 0 > "$D/kod"; fi"#);j.login();await wait("czeka na kod"){j.signing};j.give("  KOD-123 ");await wait("kod przyjęty"){!j.signing};check(j.step == .account && j.problem?.contains("wybierz konto Claude")==true,"konto na klucz")
    check(!store.dictionaryRepresentation().values.contains{"\($0)".contains("KOD-123")},"kod nigdzie nie zostaje")
    try p.state(#"{"loggedIn":true,"authMethod":"claude.ai","subscriptionType":"max"}"#,0);await j.refresh();check(j.step == .test && j.problem==nil && j.standing == .ready("Max"),"zalogowany")
    try p.say([hello,start(["type":"text","text":"Działa."]),end()]);g.trial();await rest(g);check(j.step == .done,"próba")
    await j.logout();check(j.step == .account && g.lines.isEmpty && !g.ready,"wylogowany");let k = Joining(.codex,g);await k.refresh();check(k.step == .test,"Codex w aplikacji zalicza się sam")
    print("OK • abonament: pierwsze połączenie krok po kroku, kod, anulowanie, wylogowanie")
}
