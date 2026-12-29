import Foundation

// A private socket in the user's own folder. No network port, so web pages and other accounts cannot reach it.
enum Wire {
    static let limit=4_000_000
    // The program was called Lumora before. The folder, the launcher and the name of the connection stay, so projects and the assistant's settings keep working.
    static var folder:URL {FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Lumora")}
    static var socket:String {folder.appendingPathComponent("mcp.sock").path}
    // Same place in every version, so the assistant's settings never change.
    static var launcher:String {folder.appendingPathComponent("lumora-mcp").path}
    static func address<T>(_ path:String,_ f:(UnsafePointer<sockaddr>,socklen_t)->T) throws->T {
        var a=sockaddr_un();a.sun_family=sa_family_t(AF_UNIX)
        let bytes=Array(path.utf8CString)
        guard bytes.count<=MemoryLayout.size(ofValue:a.sun_path) else {throw Failure.message(tr("Zbyt długa ścieżka połączenia."))}
        withUnsafeMutableBytes(of:&a.sun_path){p in bytes.withUnsafeBytes{p.copyMemory(from:$0)}}
        return withUnsafePointer(to:&a){$0.withMemoryRebound(to:sockaddr.self,capacity:1){f($0,socklen_t(MemoryLayout<sockaddr_un>.size))}}
    }
    static func open(_ path:String,wait seconds:Int)->Int32? {
        let fd=Darwin.socket(AF_UNIX,SOCK_STREAM,0)
        guard fd>=0 else {return nil}
        var one:Int32=1,limit=timeval(tv_sec:seconds,tv_usec:0)
        setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&one,4)
        setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&limit,socklen_t(MemoryLayout<timeval>.size))
        guard (try? address(path){Darwin.connect(fd,$0,$1)})==0 else {close(fd);return nil}
        return fd
    }
    static func send(_ fd:Int32,_ d:Data)->Bool {
        (d+Data([10])).withUnsafeBytes{p in
            var n=0
            while n<p.count {let k=Darwin.write(fd,p.baseAddress!+n,p.count-n);if k<=0 {if k<0,errno==EINTR {continue};return false};n+=k}
            return true
        }
    }
    static func line(_ fd:Int32,_ rest:inout Data)->Data? {
        var piece=[UInt8](repeating:0,count:65536)
        while true {
            if let i=rest.firstIndex(of:10) {let l=Data(rest[rest.startIndex..<i]);rest=Data(rest[(i+1)...]);return l}
            guard rest.count<limit else {return nil}
            let k=Darwin.read(fd,&piece,piece.count)
            if k<0,errno==EINTR {continue}
            guard k>0 else {return nil}
            rest.append(contentsOf:piece[0..<k])
        }
    }
}
final class Box:@unchecked Sendable {var data=Data()}
// Runs inside the open Zmora. One request is one line.
final class Server:@unchecked Sendable {
    private var listener:Int32 = -1
    private let path:String
    private let lock=NSLock()
    private var open=Set<Int32>()
    init(path:String,answer:@escaping @Sendable (Data) async->Data) throws {
        self.path=path
        if let other=Wire.open(path,wait:1) {close(other);throw Failure.message(tr("Inna otwarta Zmora używa już połączenia z asystentem."))}
        var info=stat()
        if lstat(path,&info)==0 {
            guard info.st_mode & S_IFMT == S_IFSOCK else {throw Failure.message(tr("W miejscu połączenia leży inny plik: ")+path)}
            unlink(path)
        }
        let fd=Darwin.socket(AF_UNIX,SOCK_STREAM,0)
        let old=umask(0o177),bound=try Wire.address(path){Darwin.bind(fd,$0,$1)};umask(old)
        guard fd>=0,bound==0,chmod(path,0o600)==0,Darwin.listen(fd,4)==0 else {close(fd);throw Failure.message(tr("Nie można uruchomić połączenia z asystentem."))}
        listener=fd
        Thread.detachNewThread{[weak self] in
            while true {
                let c=accept(fd,nil,nil)
                if c<0 {if errno==EINTR {continue};return}
                var user=uid_t(),group=gid_t(),one:Int32=1
                guard getpeereid(c,&user,&group)==0,user==getuid(),let self,self.keep(c) else {close(c);continue}
                setsockopt(c,SOL_SOCKET,SO_NOSIGPIPE,&one,4)
                Thread.detachNewThread{[weak self] in
                    var rest=Data()
                    while let l=Wire.line(c,&rest) {
                        let done=DispatchSemaphore(value:0),out=Box()
                        Task.detached{out.data=await answer(l);done.signal()}
                        done.wait()
                        if !Wire.send(c,out.data) {break}
                    }
                    self?.drop(c);close(c)
                }
            }
        }
    }
    private func keep(_ c:Int32)->Bool {lock.lock();defer{lock.unlock()};guard listener>=0,open.count<8 else {return false};open.insert(c);return true}
    private func drop(_ c:Int32) {lock.lock();open.remove(c);lock.unlock()}
    func stop() {
        lock.lock();defer{lock.unlock()}
        guard listener>=0 else {return}
        unlink(path);shutdown(listener,SHUT_RDWR);close(listener);listener = -1
        for c in open {shutdown(c,SHUT_RDWR)}
    }
    deinit {stop()}
    static func answer(_ line:Data,_ assistant:Assistant) async->Data {
        guard let d=(try? JSONSerialization.jsonObject(with:line)) as? [String:Any],let name=d["narzedzie"] as? String else {return pack(Assistant.failed("Błędne zapytanie."))}
        if name==Bridge.listing {return pack(["tools":Assistant.tools])}
        return pack(await assistant.call(name,d["pola"] as? [String:Any] ?? [:]))
    }
    static func pack(_ v:[String:Any])->Data {(try? JSONSerialization.data(withJSONObject:v)) ?? Data("{}".utf8)}
}
// The small program an assistant starts. Speaks MCP on standard input and output and passes tool calls to Zmora.
enum Bridge {
    static let versions=["2025-06-18","2025-03-26","2024-11-05"]
    // A question only the bridge asks. An older Zmora refuses it, then the bridge uses its own list.
    static let listing="lista_narzedzi"
    static func remote(_ path:String)->[[String:Any]]? {
        guard let fd=Wire.open(path,wait:3) else {return nil}
        defer{close(fd)}
        var rest=Data()
        guard Wire.send(fd,Server.pack(["narzedzie":listing])),let l=Wire.line(fd,&rest),let r=(try? JSONSerialization.jsonObject(with:l)) as? [String:Any],
              let all=r["tools"] as? [[String:Any]],!all.isEmpty,all.allSatisfy({$0["name"] is String && $0["inputSchema"] is [String:Any]}) else {return nil}
        return all
    }
    static func print(_ tools:[[String:Any]])->Data {(try? JSONSerialization.data(withJSONObject:tools,options:.sortedKeys)) ?? Data()}
    static func answer(_ line:Data,version:String,tools:[[String:Any]]=Assistant.tools,call:(String,[String:Any])->[String:Any])->Data? {
        func out(_ id:Any,_ key:String,_ v:Any)->Data {Server.pack(["jsonrpc":"2.0","id":id,key:v])}
        guard let raw=try? JSONSerialization.jsonObject(with:line) else {return out(NSNull(),"error",["code":-32700,"message":"Parse error"])}
        guard let m=raw as? [String:Any],let method=m["method"] as? String else {
            return (raw as? [String:Any])?["result"] != nil ? nil:out((raw as? [String:Any])?["id"] ?? NSNull(),"error",["code":-32600,"message":"Invalid Request"])
        }
        guard let id=m["id"],!(id is NSNull) else {return nil}
        let p=m["params"] as? [String:Any] ?? [:]
        switch method {
        case "initialize":
            let asked=p["protocolVersion"] as? String ?? ""
            return out(id,"result",["protocolVersion":versions.contains(asked) ? asked:versions[0],"capabilities":["tools":["listChanged":true]],"serverInfo":["name":"lumora","version":version],"instructions":Assistant.guidance])
        case "ping":return out(id,"result",[String:Any]())
        case "tools/list":return out(id,"result",["tools":tools])
        case "tools/call":
            guard let name=p["name"] as? String,tools.contains(where:{$0["name"] as? String==name}) else {return out(id,"error",["code":-32602,"message":"Unknown tool"])}
            return out(id,"result",call(name,p["arguments"] as? [String:Any] ?? [:]))
        default:return out(id,"error",["code":-32601,"message":"Method not found"])
        }
    }
    static func forward(_ name:String,_ fields:[String:Any],to path:String)->[String:Any] {
        guard let fd=Wire.open(path,wait:180) else {
            // What Zmora can do is known here too.
            if name==Skills.tool {do {return Assistant.reply(try Skills.told(fields["dzial"]))} catch {return Assistant.failed(error.localizedDescription)}}
            return Assistant.failed("Zmora nie jest połączona. Poproś użytkownika, aby otworzył Zmorę i w zakładce AI włączył „Połączenie z asystentem”.")
        }
        defer{close(fd)}
        var rest=Data()
        guard Wire.send(fd,Server.pack(["narzedzie":name,"pola":fields])),let l=Wire.line(fd,&rest),let r=(try? JSONSerialization.jsonObject(with:l)) as? [String:Any] else {return Assistant.failed("Zmora przerwała połączenie. Spróbuj ponownie.")}
        return r
    }
    static func run(version:String) {
        signal(SIGPIPE,SIG_IGN)
        serve(from:0,to:1,version:version,socket:Wire.socket)
    }
    // Zmora may be updated while a conversation lasts, so the open one says what it can do.
    static func serve(from input:Int32,to output:Int32,version:String,socket:String,own:[[String:Any]]=Assistant.tools) {
        var rest=Data(),tools=own,told:Data?
        while let l=Wire.line(input,&rest) {
            if l.isEmpty {continue}
            let method=((try? JSONSerialization.jsonObject(with:l)) as? [String:Any])?["method"] as? String
            var news=false
            if method=="tools/list" {tools=remote(socket) ?? own;told=print(tools)}
            else if method=="tools/call",let fresh=remote(socket) {tools=fresh;news=told != nil && told != print(fresh)}
            if let r=answer(l,version:version,tools:tools,call:{forward($0,$1,to:socket)}),!Wire.send(output,r) {return}
            if news {
                told=print(tools)
                if !Wire.send(output,Server.pack(["jsonrpc":"2.0","method":"notifications/tools/list_changed"])) {return}
            }
        }
    }
}
