import Foundation
import AVFoundation

// Stands in for the maker's server. Nothing leaves the computer.
private final class Fake:URLProtocol {
    static var answers:[(code:Int,head:[String:String],body:String,cut:Bool)] = []
    static var asked:[(url:URL,head:[String:String],body:[String:Any])] = []
    static let lock = NSLock()
    override class func canInit(with r:URLRequest)->Bool {true}
    override class func canonicalRequest(for r:URLRequest)->URLRequest {r}
    override func startLoading() {
        var d = request.httpBody ?? Data()
        if let s = request.httpBodyStream {s.open();var b = [UInt8](repeating:0,count:65536);while true {let n = s.read(&b,maxLength:b.count);if n<=0 {break};d.append(contentsOf:b[0..<n])};s.close()}
        Fake.lock.lock();Fake.asked.append((request.url!,request.allHTTPHeaderFields ?? [:],(try? JSONSerialization.jsonObject(with:d)) as? [String:Any] ?? [:]))
        let a = Fake.answers.isEmpty ? (500,[:],"{}",false):Fake.answers.removeFirst();Fake.lock.unlock()
        client?.urlProtocol(self,didReceive:HTTPURLResponse(url:request.url!,statusCode:a.0,httpVersion:"HTTP/1.1",headerFields:a.1)!,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:Data(a.2.utf8))
        if a.3 {client?.urlProtocol(self,didFailWithError:URLError(.networkConnectionLost))} else if a.2 != "WISI" {client?.urlProtocolDidFinishLoading(self)}
    }
    override func stopLoading() {}
}
private final class Chain:KeyBox,@unchecked Sendable {
    var all:[Talker:String] = [:]
    func has(_ t:Talker)->Bool {all[t] != nil}
    func read(_ t:Talker)->String? {all[t]}
    func write(_ t:Talker,_ key:String?) throws {all[t] = key}
}
@MainActor private final class Desk:AssistantHost {
    var project:Project,framesAllowed = true,filtersOnCPU = false,got:Proposal?
    var proposalState:(id:UUID,state:Proposal.State)? {got.map{($0.id,.czeka)}}
    init(_ p:Project) {project = p}
    func reach() throws->Reach {Reach(project,nil)}
    func receive(_ p:Proposal) throws {got = p}
    func log(_ t:String) {}
}
private func sse(_ all:[[String:Any]])->String {all.map{"event: \($0["type"]!)\ndata: "+String(decoding:try! JSONSerialization.data(withJSONObject:$0),as:UTF8.self)+"\n\n"}.joined()}
private func claude(_ blocks:[[String:Any]],_ why:String,json:[String]? = nil)->String {
    var e:[[String:Any]] = [["type":"message_start","message":["usage":["input_tokens":10,"cache_read_input_tokens":5]]],["type":"ping"]]
    for (i,b) in blocks.enumerated() {
        var s = b
        switch b["type"] as! String {
        case "text":s["text"] = "";e.append(["type":"content_block_start","index":i,"content_block":s]);for c in (b["text"] as! String).split(separator:" ",omittingEmptySubsequences:false) {e.append(["type":"content_block_delta","index":i,"delta":["type":"text_delta","text":String(c)+" "]])}
        case "thinking":s["signature"] = "";e.append(["type":"content_block_start","index":i,"content_block":s]);e.append(["type":"content_block_delta","index":i,"delta":["type":"signature_delta","signature":b["signature"]!]])
        default:
            s["input"] = [String:Any]();e.append(["type":"content_block_start","index":i,"content_block":s])
            let raw = json?.first ?? String(decoding:try! JSONSerialization.data(withJSONObject:b["input"]!),as:UTF8.self),m = raw.index(raw.startIndex,offsetBy:raw.count/2)
            for x in [raw[..<m],raw[m...]] {e.append(["type":"content_block_delta","index":i,"delta":["type":"input_json_delta","partial_json":String(x)]])}
        }
        e.append(["type":"content_block_stop","index":i])
    }
    return sse(e+[["type":"message_delta","delta":["stop_reason":why],"usage":["output_tokens":7]],["type":"message_stop"]])
}
@MainActor func testChat(_ dir:URL) async throws {
    let u = dir.appendingPathComponent("a.mov");try await Lab.film(u,times:Lab.even(60,1000,30000),end:time(2),color:{_ in (0.3,0.4,0.5)})
    let desk = Desk(Project(clips:[try await Movie.probe(u)])),box = Chain(),conf = URLSessionConfiguration.ephemeral;conf.protocolClasses = [Fake.self]
    var wires = Wires(conf);wires.pause = 0.05
    let suite = "ZmoraCzat-"+UUID().uuidString,store = UserDefaults(suiteName:suite)!;defer {store.removePersistentDomain(forName:suite)}
    let c = Chat(keys:box,wires:wires,store:store);c.host = desk
    func say(_ t:String) async {c.draft = t;c.send();for _ in 0..<1500 where c.busy {try? await Task.sleep(nanoseconds:10_000_000)};check(!c.busy,"czat stoi")}
    func serve(_ all:(Int,[String:String],String,Bool)...) {Fake.answers = all.map{($0.0,$0.1,$0.2,$0.3)};Fake.asked = []}

    // Keys. The subscription is the first choice, a key is a separate one.
    check(c.talker == .claudePlan && !c.ready,"abonament domyślny");c.choose(.claude)
    c.draft = "Hej";c.send();check(!c.busy && c.draft=="Hej" && c.lines.isEmpty,"bez klucza nic nie wychodzi")
    let key = "sk-ant-test-0123456789-abcdef";for bad in ["","abc","sk-0123456789012345678901","sk-ant-z polską ą literą 1234"] {check((try? c.setKey(bad))==nil,"zły klucz \(bad)")}
    try c.setKey("  "+key+"\n");check(c.hasKey && box.all[.claude]==key && !store.dictionaryRepresentation().values.contains{"\($0)".contains(key)},"klucz tylko w pęku")

    // A question, a tool, a proposal and an answer.
    let version = Reach(desk.project,nil).revision
    serve((200,[:],claude([["type":"thinking","thinking":"","signature":"PODPIS"],["type":"text","text":"Sprawdzam montaż"],["type":"tool_use","id":"t1","name":"odczytaj_montaz","input":[String:Any]()],["type":"tool_use","id":"t2","name":"pokaz_klatki","input":["wersja":version,"element":"1","liczba":1]]],"tool_use"),false),
          (529,[:],#"{"error":{"message":"overloaded"}}"#,false),
          (200,[:],claude([["type":"tool_use","id":"t3","name":"zaproponuj_zmiany","input":["wersja":version,"tytul":"Cieplej","uzasadnienie":"Prośba","zmiany":[["typ":"kolor","element":"1","korekcja":["temperatura":0.3]]]]]],"tool_use"),false),
          (200,[:],claude([["type":"text","text":"Gotowe, obejrzyj propozycję."]],"end_turn"),false))
    await say("Zrób cieplej")
    check(desk.got?.title=="Cieplej" && desk.project.clips[0].grade==Grade(),"propozycja z czatu, montaż bez zmian");check(c.lines.map{$0.who}==[.user,.ai,.work,.work,.work,.ai] && c.lines.last!.text.hasPrefix("Gotowe"),"wiersze \(c.lines.map{$0.text})");check(c.tokens==66,"tokeny \(c.tokens)")
    check(Fake.asked.count==4 && Fake.asked.allSatisfy{$0.url.absoluteString=="https://api.anthropic.com/v1/messages" && $0.head["x-api-key"]==key && $0.head["anthropic-version"]=="2026-10-21"},"adres i nagłówki")
    let first = Fake.asked[0].body,last = Fake.asked[3].body["messages"] as! [[String:Any]]
    check(first["model"] as? String=="claude-opus-5-6" && first["stream"] as? Bool==true && first["temperature"]==nil && first["tool_choice"]==nil && (first["thinking"] as? [String:String])==["type":"adaptive"] && first["fallbacks"] as? String=="default" && !"\(first)".contains(key),"pytanie")
    let tools = first["tools"] as! [[String:Any]];check(tools.count==Assistant.tools.count && tools.allSatisfy{$0["input_schema"] != nil && $0["eager_input_streaming"] as? Bool==true},"narzędzia")
    check(last.map{$0["role"] as! String}==["user","assistant","user","assistant","user"],"kolejność rozmowy")
    let kept = last[1]["content"] as! [[String:Any]];check(kept[0]["signature"] as? String=="PODPIS" && kept[0]["type"] as? String=="thinking","myśli wracają bez zmian")
    let results = last[2]["content"] as! [[String:Any]];check(results.map{$0["tool_use_id"] as! String}==["t1","t2"] && results.allSatisfy{$0["is_error"]==nil},"wyniki razem");check("\(results[1])".contains("image/jpeg") && ((results[1]["content"] as! [[String:Any]]).last!["source"] as! [String:Any])["type"] as? String=="base64","klatka")
    for k in 1..<4 {let old = Fake.asked[k-1].body["messages"] as! [Any],new = Fake.asked[k].body["messages"] as! [Any];check(NSArray(array:Array(new.prefix(old.count)))==NSArray(array:old),"historia tylko rośnie \(k)")}
    // What the user decided comes with the next question.
    c.tell("Użytkownik zastosował propozycję „Cieplej”.");serve((200,[:],claude([["type":"text","text":"Świetnie."]],"end_turn"),false));await say("I co?")
    check((((Fake.asked[0].body["messages"] as! [[String:Any]]).last!)["content"] as! String).contains("zastosował propozycję"),"wieść o decyzji");let whole = (Fake.asked[0].body["messages"] as! [Any]).count
    print("OK • czat Claude: narzędzia, klatki, propozycja, historia, ponowienie")

    // Failures leave a complete conversation and give the question back.
    desk.got = nil
    for (name,code,body,cut) in [("zły klucz",401,#"{"error":{"message":"invalid \#(key)"}}"#,false),("odmowa",200,claude([["type":"text","text":"Nie"]],"refusal"),false),("urwane",200,String(claude([["type":"text","text":"Raz dwa trzy"]],"end_turn").prefix(420)),true),("bez końca",200,sse([["type":"message_start","message":[String:Any]()]]),false),
        ("ucięte narzędzie",200,claude([["type":"tool_use","id":"x","name":"zaproponuj_zmiany","input":["wersja":version]]],"max_tokens"),false),("przekierowanie",302,"",false)] {
        serve((code,code==302 ? ["Location":"https://example.invalid/"]:[:],body,cut));await say("Pytanie")
        check(c.lines.last!.who == .trouble && c.draft=="Pytanie" && desk.got==nil && Fake.asked.count==1 && !c.lines.contains{$0.text.contains(key)},"\(name): \(c.lines.last!.text)")
    }
    serve((200,[:],claude([["type":"tool_use","id":"z","name":"odczytaj_montaz","input":[String:Any]()]],"tool_use",json:["{\"a\":\"b"]),false),(200,[:],claude([["type":"text","text":"Poprawiam."]],"end_turn"),false));await say("Dalej")
    let after = Fake.asked[1].body["messages"] as! [[String:Any]];check((Fake.asked[0].body["messages"] as! [Any]).count==whole+2 && (after.last!["content"] as! [[String:Any]])[0]["is_error"] as? Bool==true,"zły JSON wraca jako błąd, nieudane pytania znikają")
    serve((200,[:],"WISI",false));c.draft = "Długo";c.send();try await Task.sleep(nanoseconds:200_000_000);check(c.busy,"czeka");c.stop();for _ in 0..<300 where c.busy {try await Task.sleep(nanoseconds:10_000_000)};check(!c.busy && c.lines.last!.text=="Zatrzymano." && c.draft=="Długo","zatrzymanie")
    print("OK • czat: błędy, urwane odpowiedzi, zatrzymanie, brak klucza w tekstach")

    // OpenAI.
    let other = "sk-proj-0123456789012345";c.choose(.openai);check(c.lines.isEmpty && !c.hasKey && c.model=="gpt-6.3-astra","nowa rozmowa");check((try? c.setKey(key))==nil,"klucz innej firmy");try c.setKey(other)
    let think:[String:Any] = ["type":"reasoning","id":"r1","encrypted_content":"TAJNE","summary":[Any]()],call:[String:Any] = ["type":"function_call","id":"f1","call_id":"c1","name":"pokaz_klatki","arguments":"{\"wersja\":\"\(version)\",\"element\":\"1\",\"liczba\":1}"]
    let word:[String:Any] = ["type":"message","id":"m1","role":"assistant","content":[["type":"output_text","text":"Widzę las."]]]
    func done(_ items:[[String:Any]],_ status:String = "completed")->[String:Any] {["type":status=="completed" ? "response.completed":"response.incomplete","response":["status":status,"output":items,"usage":["total_tokens":20],"incomplete_details":["reason":"max_output_tokens"]] as [String:Any]]}
    serve((200,[:],sse([think,call].map{["type":"response.output_item.done","item":$0]}+[done([think,call])]),false),(200,[:],sse([["type":"response.output_text.delta","delta":"Widzę "],["type":"response.output_text.delta","delta":"las."],["type":"response.output_item.done","item":word],done([word])]),false));await say("Co widać?")
    check(c.lines.map{$0.who}==[.user,.work,.ai] && c.lines.last!.text=="Widzę las." && c.tokens==40,"odpowiedź OpenAI \(c.lines.map{$0.text})")
    let b = Fake.asked[1].body,input = b["input"] as! [[String:Any]];check(Fake.asked.allSatisfy{$0.url.absoluteString=="https://api.openai.com/v1/responses" && $0.head["Authorization"]=="Bearer "+other} && b["store"] as? Bool==false,"pytanie OpenAI")
    check(input.count==4 && input[1]["encrypted_content"] as? String=="TAJNE" && input[3]["call_id"] as? String=="c1" && "\(input[3])".contains("data:image/jpeg;base64,"),"historia OpenAI");check((b["tools"] as! [[String:Any]]).allSatisfy{$0["strict"] as? Bool==false && $0["parameters"] != nil},"narzędzia OpenAI")
    serve((200,[:],sse([["type":"response.output_item.done","item":call],done([call],"incomplete")]),false));await say("Jeszcze");check(c.lines.last!.who == .trouble && Fake.asked.count==1,"ucięta odpowiedź nie uruchamia narzędzi")
    c.forgetKey();check(box.all[.openai]==nil && box.all[.claude]==key && !c.hasKey,"usunięty klucz");let again = Chat(keys:box,wires:wires,store:store);check(again.talker == .openai,"pamięta wybór")
    print("OK • czat OpenAI: narzędzia, klatki, historia, ucięta odpowiedź")
}
