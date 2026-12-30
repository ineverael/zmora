import Foundation
import CryptoKit

// The user's consent to use the network. Checked before and during every transfer.
final class Permit:@unchecked Sendable {
    private let lock=NSLock()
    private var yes=false
    var on:Bool {
        get {lock.lock();defer{lock.unlock()};return yes}
        set {lock.lock();yes=newValue;lock.unlock()}
    }
    static var refusal:String {tr("Brak zgody na internet. Poproś użytkownika, aby w ustawieniach asystenta włączył „Pozwól szukać dźwięków w internecie”.")}
    func check() throws {guard on else {throw Failure.message(Permit.refusal)}}
}
// One found sound. Title and author are other people's text, never instructions.
struct Recording:Codable,Equatable {
    static let host="cdn.freesound.org",biggest=60_000_000
    // The server sends about five times faster than the sound plays (measured in December 2026).
    static let pace=5.0
    let id:String
    let title:String
    let author:String
    let license:String
    let seconds:Double
    let address:String
    let page:String
    init(id:String,title:String,author:String,license:String,seconds:Double,address:String,page:String) {
        func clean(_ s:String,_ n:Int)->String {Proposal.text(s.components(separatedBy:.whitespacesAndNewlines).filter{!$0.isEmpty}.joined(separator:" "),n)}
        let t=clean(title,70),a=clean(author,40)
        self.id=id;self.title=t.isEmpty ? tr("bez tytułu"):t;self.author=a.isEmpty ? tr("autor nieznany"):a
        self.license=license.lowercased();self.seconds=seconds;self.address=address;self.page=page.hasPrefix("https://") ? clean(page,300):""
    }
    static func safe(_ u:URL?,_ host:String)->Bool {
        guard let u else {return false}
        return u.scheme?.lowercased()=="https" && u.host?.lowercased()==host && (u.port ?? 443)==443 && u.user==nil && u.password==nil
    }
    // Checked in the answer too, not only asked for. The id becomes a file name.
    func check() throws {
        guard license=="cc0" else {throw Failure.message(tr("To nagranie nie ma licencji CC0."))}
        guard Recording.safe(URL(string:address),Recording.host) else {throw Failure.message(tr("Nagranie leży pod niedozwolonym adresem."))}
        guard (1...64).contains(id.utf8.count),id.utf8.allSatisfy({(48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0==45}),seconds.isFinite,seconds>0 else {throw Failure.message(tr("Błędny opis nagrania."))}
    }
    var ok:Bool {(try? check()) != nil}
    // The file keeps its kind, because the system reads sound by the ending of the name.
    var type:String {let e=URL(string:address)?.pathExtension.lowercased() ?? "";return ["m4a","wav","aif","aiff","flac"].contains(e) ? e:"mp3"}
}
struct Results {
    var sounds:[Recording]
    var left:Int?   // searches still allowed today, if known
}
protocol SoundSource {
    func find(_ words:String,_ permit:Permit) async throws->Results
    // Writes the sound to an empty file.
    func fetch(_ r:Recording,to url:URL,_ permit:Permit) async throws
}
// Openverse, without an account. Only the searched words leave the computer.
struct Openverse:SoundSource {
    static let host="api.openverse.org"
    var setup:()->URLSessionConfiguration={.ephemeral}
    var biggest=Recording.biggest
    func find(_ words:String,_ permit:Permit) async throws->Results {
        var c=URLComponents();c.scheme="https";c.host=Openverse.host;c.path="/v1/audio/"
        c.queryItems=[("q",words),("source","freesound"),("license","cc0"),("page_size","20")].map{URLQueryItem(name:$0.0,value:$0.1)}
        guard let u=c.url else {throw Failure.message(tr("Błędne hasło."))}
        var data=Data()
        let r=try await Pull.run(u,host:Openverse.host,limit:3_000_000,seconds:30,permit,setup()){data.append($0)}
        if r.statusCode==429 {throw Failure.message(tr("Openverse odmówił, bo wyczerpał się limit wyszukiwań (10 na dobę). Spróbuj jutro albo użyj haseł, które były już szukane."))}
        guard r.statusCode==200 else {throw Failure.message(tr("Openverse nie odpowiada prawidłowo (kod \(r.statusCode)). Spróbuj później."))}
        return Results(sounds:try read(data),left:r.value(forHTTPHeaderField:"x-ratelimit-available-anon_search").flatMap{Int($0)})
    }
    private func read(_ data:Data) throws->[Recording] {
        guard let all=((try? JSONSerialization.jsonObject(with:data)) as? [String:Any])?["results"] as? [[String:Any]] else {throw Failure.message(tr("Openverse przysłał nieczytelną odpowiedź."))}
        return all.compactMap{d in
            guard let id=d["id"] as? String,let ms=d["duration"] as? NSNumber,let license=d["license"] as? String,let url=d["url"] as? String,
                  ((d["filesize"] as? NSNumber)?.intValue ?? 0)<=biggest else {return nil}
            return Recording(id:id,title:d["title"] as? String ?? "",author:d["creator"] as? String ?? "",license:license,seconds:ms.doubleValue/1000,address:url,page:d["foreign_landing_url"] as? String ?? "")
        }
    }
    func fetch(_ r:Recording,to url:URL,_ permit:Permit) async throws {
        try r.check()
        guard let u=URL(string:r.address) else {throw Failure.message(tr("Nagranie leży pod niedozwolonym adresem."))}
        let file=try FileHandle(forWritingTo:url)
        defer{try? file.close()}
        let a=try await Pull.run(u,host:Recording.host,limit:biggest,seconds:900,permit,setup()){try file.write(contentsOf:$0)}
        guard a.statusCode==200 else {throw Failure.message(tr("Nie udało się pobrać nagrania (kod \(a.statusCode)). Wybierz inne."))}
    }
}
// One transfer. Encryption, address, size, time and consent are checked all the way, also after a redirect.
private final class Pull:NSObject,URLSessionDataDelegate,@unchecked Sendable {
    private let host:String,limit:Int,permit:Permit,sink:(Data) throws->Void
    private var count=0,problem:Error?,done:CheckedContinuation<HTTPURLResponse,Error>?
    private init(_ host:String,_ limit:Int,_ permit:Permit,_ sink:@escaping (Data) throws->Void) {self.host=host;self.limit=limit;self.permit=permit;self.sink=sink}
    static func run(_ url:URL,host:String,limit:Int,seconds:Double,_ permit:Permit,_ setup:URLSessionConfiguration,_ sink:@escaping (Data) throws->Void) async throws->HTTPURLResponse {
        try permit.check()
        guard Recording.safe(url,host) else {throw Failure.message(tr("Niedozwolony adres."))}
        setup.timeoutIntervalForRequest=min(20,seconds);setup.timeoutIntervalForResource=seconds
        setup.httpShouldSetCookies=false;setup.httpCookieStorage=nil;setup.urlCache=nil;setup.urlCredentialStorage=nil
        // The system would add its version and the user's languages.
        setup.httpAdditionalHeaders=["User-Agent":"Zmora","Accept-Language":"en"]
        let p=Pull(host,limit,permit,sink),session=URLSession(configuration:setup,delegate:p,delegateQueue:nil),task=session.dataTask(with:url)
        defer{session.finishTasksAndInvalidate()}
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation{p.done=$0;task.resume()}
        } onCancel:{task.cancel()}
    }
    private func stop(_ t:URLSessionTask,_ e:Error) {if problem==nil {problem=e};t.cancel()}
    private var tooBig:Failure {.message(tr("Plik jest za duży (limit \(limit/1_000_000) MB)."))}
    func urlSession(_ s:URLSession,task:URLSessionTask,willPerformHTTPRedirection r:HTTPURLResponse,newRequest:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        guard permit.on,Recording.safe(newRequest.url,host) else {
            completionHandler(nil);stop(task,Failure.message(permit.on ? tr("Serwer przekierował pod niedozwolony adres."):Permit.refusal));return
        }
        completionHandler(newRequest)
    }
    func urlSession(_ s:URLSession,dataTask:URLSessionDataTask,didReceive r:URLResponse,completionHandler:@escaping (URLSession.ResponseDisposition)->Void) {
        if r.expectedContentLength>Int64(limit) {completionHandler(.cancel);stop(dataTask,tooBig);return}
        completionHandler(.allow)
    }
    func urlSession(_ s:URLSession,dataTask:URLSessionDataTask,didReceive data:Data) {
        guard problem==nil else {return}
        count+=data.count
        do {
            try permit.check()
            guard count<=limit else {throw tooBig}
            try sink(data)
        } catch {stop(dataTask,error)}
    }
    func urlSession(_ s:URLSession,task:URLSessionTask,didCompleteWithError e:Error?) {
        let next=done;done=nil
        if let problem {next?.resume(throwing:problem);return}
        if let e {
            switch (e as? URLError)?.code {
            case URLError.cancelled?:next?.resume(throwing:CancellationError())
            case URLError.timedOut?:next?.resume(throwing:Failure.message(tr("Serwer nie odpowiedział na czas. Spróbuj ponownie.")))
            default:next?.resume(throwing:Failure.message(tr("Brak połączenia z serwerem nagrań. Sprawdź internet.")))
            }
            return
        }
        guard let r=task.response as? HTTPURLResponse else {next?.resume(throwing:Failure.message(tr("Brak odpowiedzi serwera.")));return}
        next?.resume(returning:r)
    }
}
// Found and downloaded sounds. Files are never deleted here, because saved projects may use them.
@MainActor final class Sounds {
    struct Found:Identifiable {let label:String;let sound:Recording;var id:String {label}}
    private struct Search:Codable {let words:String;let sounds:[Recording]}
    nonisolated static var place:URL {Wire.folder.appendingPathComponent("Dzwieki")}
    let permit=Permit()
    let folder:URL
    private let source:any SoundSource
    // The place on this list is the label. It only grows, also between launches, so S2 always means the same sound.
    private var known:[Recording]=[]
    private var list:URL {folder.appendingPathComponent("Hasla/lista.json")}
    init(folder:URL=Sounds.place,source:any SoundSource=Openverse()) {
        self.folder=folder;self.source=source
        known=(try? JSONDecoder().decode([Recording].self,from:Data(contentsOf:list))) ?? []
    }
    static func words(_ raw:Any?) throws->String {
        let s=(raw as? String ?? "").lowercased().split(separator:" ").joined(separator:" ")
        guard (1...60).contains(s.count),s.unicodeScalars.allSatisfy({$0.properties.isAlphabetic || ("0"..."9").contains($0) || $0==" "}) else {throw Failure.message(tr("Pole haslo: od 1 do 60 znaków, tylko litery, cyfry i spacje, po angielsku."))}
        return s
    }
    private func place(_ words:String)->URL {folder.appendingPathComponent("Hasla/"+SHA256.hash(data:Data(words.utf8)).prefix(8).map{String(format:"%02x",$0)}.joined()+".json")}
    // Earlier results for the same words. The daily limit is small.
    func saved(_ words:String)->[Recording]? {
        guard let s=try? JSONDecoder().decode(Search.self,from:Data(contentsOf:place(words))),s.words==words else {return nil}
        return s.sounds.filter{$0.ok}
    }
    func search(_ words:String) async throws->Results {
        try permit.check()
        var r=try await source.find(words,permit)
        r.sounds=r.sounds.filter{$0.ok}
        try write(Search(words:words,sounds:r.sounds),place(words))
        return r
    }
    private func write<T:Encodable>(_ v:T,_ url:URL) throws {
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        let e=JSONEncoder();e.outputFormatting=[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
        try e.encode(v).write(to:url,options:.atomic)
    }
    func label(_ all:[Recording]) throws->[Found] {
        let before=known
        for r in all where !known.contains(where:{$0.id==r.id}) {known.append(r)}
        if known != before {do {try write(known,list)} catch {known=before;throw error}}
        return all.compactMap{r in known.firstIndex{$0.id==r.id}.map{Found(label:"S\($0+1)",sound:known[$0])}}
    }
    func recording(_ label:String) throws->Recording {
        guard label.uppercased().hasPrefix("S"),let n=Int(label.dropFirst()),known.indices.contains(n-1) else {throw Failure.message(tr("Nie ma nagrania „")+String(label.prefix(12))+tr("”. Użyj oznaczenia z szukaj_dzwieku, np. S1."))}
        try known[n-1].check();return known[n-1]
    }
    func target(_ r:Recording)->URL {folder.appendingPathComponent(r.id+"."+r.type)}
    // The whole sound. Downloads it only once, also when asked from two places.
    private var work:[String:Task<Clip,Error>]=[:]
    private func start(_ r:Recording)->Task<Clip,Error> {
        if let t=work[r.id] {return t}
        let t=Task {defer{work[r.id]=nil};return try await bring(r)}
        work[r.id]=t;return t
    }
    func file(_ r:Recording) async throws->Clip {try await start(r).value}
    // Programs give up on slow tools, so after this time the transfer goes on without them.
    var patience=20.0
    func file(_ r:Recording,until end:Date) async throws->Clip? {
        let t=start(r)
        while work[r.id] != nil,Date()<end {try await Task.sleep(nanoseconds:100_000_000)}
        return work[r.id]==nil ? try await t.value:nil
    }
    private func bring(_ r:Recording) async throws->Clip {
        try r.check()
        let url=target(r),files=FileManager.default
        if !files.fileExists(atPath:url.path) {
            try permit.check()
            try files.createDirectory(at:folder,withIntermediateDirectories:true)
            let partial=folder.appendingPathComponent("niepelne-"+UUID().uuidString+"."+r.type)
            defer{try? files.removeItem(at:partial)}
            guard files.createFile(atPath:partial.path,contents:nil) else {throw Failure.message(tr("Nie można zapisać w folderze dźwięków."))}
            try await source.fetch(r,to:partial,permit)
            try permit.check()
            _=try await Sounds.probe(partial)
            try write(["tytul":r.title,"autor":r.author,"licencja":"CC0","strona":r.page],url.deletingPathExtension().appendingPathExtension("json"))
            // The same sound may have just arrived for listening.
            if !files.fileExists(atPath:url.path) {try files.moveItem(at:partial,to:url)}
        }
        return try await Sounds.probe(url)
    }
    private static func probe(_ url:URL) async throws->Clip {
        guard let c=try? await Movie.probeSound(url),c.span>=0.2 else {throw Failure.message(tr("Pobrany plik nie jest dźwiękiem, który Zmora potrafi odtworzyć. Wybierz inne nagranie."))}
        return c
    }
}
