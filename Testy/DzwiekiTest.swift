import Foundation
import AVFoundation

@MainActor private final class Room:AssistantHost {
    var project:Project,range:Range<Double>?,framesAllowed=false,got:Proposal?,notes:[String]=[],list:[Sounds.Found]=[],store:Sounds?
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    var sounds:Sounds? {store}
    init(_ p:Project,_ s:Sounds?){project=p;store=s}
    func reach() throws->Reach {Reach(project,range)}
    func receive(_ p:Proposal) throws {guard project==p.base else {throw Failure.message("Montaż się zmienił.")};got=p}
    func log(_ t:String){notes.append(t)}
    func found(_ l:[Sounds.Found],for words:String){list=l}
}
// Stands in for the internet below the real source, so addresses, redirects and limits are really checked.
private final class Net:URLProtocol {
    struct Reply {var code=200,head:[String:String]=[:],data=Data(),to:URL?,pieces=1,during:(()->Void)?}
    private static let lock=NSLock()
    private static var asked:[URLRequest]=[],answer:(URL)->Reply={_ in Reply()}
    static func set(_ f:@escaping (URL)->Reply) {lock.lock();answer=f;asked=[];lock.unlock()}
    static var seen:[URLRequest] {lock.lock();defer{lock.unlock()};return asked}
    static func setup()->URLSessionConfiguration {let c=URLSessionConfiguration.ephemeral;c.protocolClasses=[Net.self];return c}
    override class func canInit(with r:URLRequest)->Bool {true}
    override class func canonicalRequest(for r:URLRequest)->URLRequest {r}
    override func stopLoading() {}
    override func startLoading() {
        Net.lock.lock();Net.asked.append(request);let f=Net.answer;Net.lock.unlock()
        let u=request.url!,r=f(u),h=HTTPURLResponse(url:u,statusCode:r.code,httpVersion:"HTTP/1.1",headerFields:r.head)!
        if let to=r.to {client?.urlProtocol(self,wasRedirectedTo:URLRequest(url:to),redirectResponse:h);client?.urlProtocolDidFinishLoading(self);return}
        client?.urlProtocol(self,didReceive:h,cacheStoragePolicy:.notAllowed)
        let n=max(1,r.data.count/r.pieces+1)
        for k in stride(from:0,to:r.data.count,by:n) {
            client?.urlProtocol(self,didLoad:r.data[k..<min(r.data.count,k+n)])
            if k==0 {r.during?()}
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}
private func text(_ r:[String:Any])->String {((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""}
private func json(_ r:[String:Any])->[String:Any] {(try? JSONSerialization.jsonObject(with:Data(text(r).utf8))) as? [String:Any] ?? [:]}
private func bad(_ r:[String:Any])->Bool {r["isError"] as? Bool==true}
private func wave(_ url:URL,_ seconds:Double,_ hz:Double) throws->Data {
    let f=AVAudioFormat(standardFormatWithSampleRate:44100,channels:1)!
    do {
        let file=try AVAudioFile(forWriting:url,settings:Lab.pcm),b=AVAudioPCMBuffer(pcmFormat:f,frameCapacity:AVAudioFrameCount(seconds*44100))!
        b.frameLength=b.frameCapacity
        for i in 0..<Int(b.frameLength) {b.floatChannelData![0][i]=Float(0.5*sin(2*Double.pi*hz*Double(i)/44100))}
        try file.write(from:b)
    }
    return try Data(contentsOf:url)
}

@MainActor func testSounds(_ dir:URL) async throws {
    let film=dir.appendingPathComponent("film.mov"),song=dir.appendingPathComponent("muzyka.mov"),folder=dir.appendingPathComponent("Dzwieki")
    try await Lab.film(film,times:Lab.even(720,1000,60000),end:time(12),size:(160,90),hz:{_ in 0},color:{_ in (0.4,0.5,0.6)})
    try await Lab.film(song,times:Lab.even(360,2000,60000),end:time(12),size:(160,90),hz:{_ in 220},color:{_ in (0,0,0)})
    let wind=try wave(dir.appendingPathComponent("wiatr.wav"),12,1500),brief=try wave(dir.appendingPathComponent("krotki.wav"),1.5,1500)
    let cdn="https://cdn.freesound.org/previews/1/"
    func sound(_ id:String,_ title:String,_ seconds:Double,license:String="cc0",url:String?=nil)->[String:Any] {
        ["id":id,"title":title,"duration":Int(seconds*1000),"license":license,"creator":"jan\u{202E}\nkowal","url":url ?? cdn+id+".wav","foreign_landing_url":"https://freesound.org/s/"+id,"filesize":1000]
    }
    let forest=[sound("a1","wind in\nthe trees",12),sound("a2","short wind",1.5),sound("b1","not free",12,license:"by"),sound("b2","elsewhere",12,url:"https://example.com/x.wav"),
        sound("b3","plain http",12,url:"http://cdn.freesound.org/x.wav"),sound("../b4","path",12),sound("a3","redirected",12),sound("a4","huge",12),sound("a5","web page",12),sound("a6","missing",12),sound("a7","liar",12),sound("a8","moved",12),sound("a9","withdrawn",12)]
    var during:(()->Void)?
    func internet(_ u:URL)->Net.Reply {
        if u.host=="api.openverse.org" {
            let q=URLComponents(url:u,resolvingAgainstBaseURL:false)!.queryItems!.first{$0.name=="q"}!.value!
            if q=="too many" {return Net.Reply(code:429)}
            if q=="broken" {return Net.Reply(data:Data("<html>".utf8))}
            let all=q=="rain" ? [sound("r1","rain",20),forest[0]]:(q=="nothing" ? []:forest)
            return Net.Reply(head:["x-ratelimit-available-anon_search":"4"],data:try! JSONSerialization.data(withJSONObject:["results":all]))
        }
        switch u.lastPathComponent {
        case "a2.wav","a7.wav":return Net.Reply(data:brief)
        case "a3.wav":return Net.Reply(code:302,to:URL(string:"https://example.com/evil.wav"))
        case "a4.wav":return Net.Reply(data:Data(repeating:1,count:3_000_000),pieces:6)
        case "a5.wav":return Net.Reply(data:Data("<html>nie ma</html>".utf8))
        case "a6.wav":return Net.Reply(code:404)
        case "a8.wav":return Net.Reply(code:302,to:URL(string:cdn+"a1.wav"))
        case "a9.wav":return Net.Reply(data:wind,pieces:4,during:during)
        default:return Net.Reply(data:wind,pieces:3,during:during)
        }
    }
    let source=Openverse(setup:Net.setup,biggest:2_000_000),store=Sounds(folder:folder,source:source)
    let clip=try await Movie.probe(film)
    var p=Project();p.addSource(clip)
    try p.appendExcerpt(clip,from:0,to:2);try p.appendExcerpt(clip,from:2,to:8);try p.appendExcerpt(clip,from:8,to:11)
    try p.addMusic(try await Movie.probeSound(song),at:0);p.layers[0].clip.volume=0
    let w=Room(p,store),s=Assistant(host:w)
    func call(_ n:String,_ d:[String:Any]) async->[String:Any] {await s.call(n,d.merging(["wersja":Reach(w.project,w.range).revision]){a,_ in a})}
    func propose(_ list:[[String:Any]]) async->[String:Any] {w.got=nil;return await call("zaproponuj_zmiany",["tytul":"Wiatr","uzasadnienie":"x","zmiany":list])}
    func add(_ n:String,_ e:String="2",_ more:[String:Any]=[:])->[String:Any] {["typ":"dodaj_dzwiek","nagranie":n,"element":e].merging(more){$1}}
    func refused(_ what:String,_ r:[String:Any],_ words:String) {check(bad(r) && w.got==nil && w.project==p && text(r).contains(words),"nie odmówiono: \(what) "+text(r))}
    Net.set(internet)

    // Without consent nothing leaves the computer.
    refused("brak zgody",await call("szukaj_dzwieku",["haslo":"wind in trees"]),"Brak zgody na internet")
    refused("brak zgody na dodanie",await propose([add("S1")]),"Brak zgody na internet")
    check(await fails{_=try await store.search("wind")} && Net.seen.isEmpty && !FileManager.default.fileExists(atPath:folder.path),"ruch bez zgody")
    store.permit.on=true
    for wrong in ["","   ","wind; rm","wind/../x","https://x",String(repeating:"a",count:61),"wind\nrain"] {refused("hasło "+wrong,await call("szukaj_dzwieku",["haslo":wrong]),"haslo")}
    check(Net.seen.isEmpty,"wysłano błędne hasło")

    // Search: only the words go out, only free sounds from the known place come back.
    var r=await call("szukaj_dzwieku",["haslo":" Wind  in trees "])
    var found=json(r)["nagrania"] as? [[String:Any]] ?? []
    check(found.map{$0["nagranie"] as! String}==(1...9).map{"S\($0)"} && found[0]["tytul"] as! String=="wind in the trees" && found[0]["autor"] as! String=="jan kowal" && found[0]["dlugosc_s"] as! Double==12,"wyniki "+text(r))
    // The random revision may hold these two signs by chance.
    let told=text(r).replacingOccurrences(of:json(r)["wersja"] as! String,with:"")
    check(!text(r).contains("http") && !told.contains("a1") && !text(r).contains(dir.path) && !["not free","elsewhere","plain http","path"].contains{text(r).contains($0)},"adres lub obca licencja w wyniku "+text(r))
    check(json(r)["pozostalo_wyszukiwan_dzis"] as? Int==4 && w.list.count==9 && w.notes.contains("Wysłano hasło do Openverse: „wind in trees”"),"dziennik \(w.notes)")
    let q=Net.seen[0]
    check(Net.seen.count==1 && q.url!.absoluteString=="https://api.openverse.org/v1/audio/?q=wind%20in%20trees&source=freesound&license=cc0&page_size=20" && q.value(forHTTPHeaderField:"User-Agent")=="Zmora" && q.value(forHTTPHeaderField:"Accept-Language")=="en" && q.value(forHTTPHeaderField:"Cookie")==nil,"zapytanie \(q) \(q.allHTTPHeaderFields ?? [:])")
    // The same words come from the disk. Labels keep their meaning, also after a restart.
    r=await call("szukaj_dzwieku",["haslo":"wind in trees","min_sekund":5]);found=json(r)["nagrania"] as! [[String:Any]]
    check(Net.seen.count==1 && json(r)["z_pamieci"] as! Bool && !found.contains{$0["nagranie"] as! String=="S2"},"powtórzone hasło")
    w.store=Sounds(folder:folder,source:source);w.store!.permit.on=true
    r=await call("szukaj_dzwieku",["haslo":"rain"]);found=json(r)["nagrania"] as! [[String:Any]]
    let old=try w.store!.recording("s2")
    check(found.map{$0["nagranie"] as! String}==["S10","S1"] && old.title=="short wind","oznaczenia po ponownym otwarciu "+text(r))
    w.store=store;store.permit.on=true
    refused("limit",await call("szukaj_dzwieku",["haslo":"too many"]),"10 na dobę")
    refused("nieczytelna odpowiedź",await call("szukaj_dzwieku",["haslo":"broken"]),"nieczytelną")
    let none=json(await call("szukaj_dzwieku",["haslo":"nothing"]))["nagrania"] as? [Any]
    check(store.saved("too many")==nil && store.saved("broken")==nil && none?.isEmpty==true,"puste wyniki")
    print("OK • zgoda, hasło, tylko CC0, pamięć haseł, stałe oznaczenia, limit")

    // Wrong requests download nothing.
    Net.set(internet)
    let before=Net.seen.count
    refused("za krótkie",await propose([add("S2")]),"ma 2.0 s, a potrzeba 6.0 s")
    refused("za krótkie od miejsca",await propose([add("S1","2",["poczatek_nagrania":8])]),"od 8.0 s nagrania")
    refused("nieznane",await propose([add("S77")]),"Nie ma nagrania")
    refused("zła nazwa",await propose([add("/etc")]),"Nie ma nagrania")
    refused("nieznane pole",await propose([add("S1","2",["adres":"x"])]),"ma pola")
    refused("poza ujęciem",await propose([add("S1","2",["od":1,"do":7])]),"musi leżeć")
    refused("odwrotnie",await propose([add("S1","2",["od":3,"do":1])]),"musi leżeć")
    refused("dźwięk do dźwięku",await propose([add("S1","D1")]),"głównej ścieżki")
    refused("z cięciem",await propose([["typ":"usun_fragment","element":"2","od":1,"do":2],add("S1")]),"niejednoznaczne")
    refused("z prędkością",await propose([add("S1"),["typ":"predkosc","element":"2","odcinki":[["od":0,"do":6,"start":2,"koniec":2]]]]),"niejednoznaczne")
    refused("za głośno",await propose([add("S1","2",["glosnosc":3])]),"glosnosc")
    refused("długie zanikanie",await propose([add("S1","2",["zanikanie":7])]),"zanikanie")
    w.range=1..<4;refused("poza zakresem",await propose([add("S1","2",["od":1,"do":5])]),"musi leżeć");w.range=nil
    check(Net.seen.count==before,"pobrano mimo odmowy")
    // Bad files never stay.
    refused("obce przekierowanie",await propose([add("S3")]),"niedozwolony adres")
    check(!Net.seen.contains{$0.url!.host=="example.com"},"połączenie z obcym adresem")
    refused("za duży",await propose([add("S4")]),"za duży")
    refused("strona zamiast dźwięku",await propose([add("S5")]),"nie jest dźwiękiem")
    refused("brak pliku",await propose([add("S6")]),"404")
    refused("krótsze niż w opisie",await propose([add("S7")]),"ma 1.5 s, a potrzeba 6.0 s")
    during={store.permit.on=false}
    refused("zgoda wycofana",await propose([add("S9")]),"Brak zgody na internet");store.permit.on=true
    let changed={var x=p;x.clips[0].volume=0.5;return x}()
    during={DispatchQueue.main.sync{w.project=changed}}
    r=await propose([add("S1")])
    check(bad(r) && w.got==nil && text(r).contains("się zmienił") && w.project==changed,"zmiana montażu w trakcie pobierania "+text(r))
    w.project=p;during=nil
    // A slow transfer goes on in the background. Asking again does not start another one.
    r=await call("szukaj_dzwieku",["haslo":"rain"]);let asked=Net.seen.count
    store.patience=0.2;during={Thread.sleep(forTimeInterval:1.2)}
    r=await propose([add("S10")])
    check(!bad(r) && w.got==nil && json(r)["w_toku"] as? [String]==["S10"],"wolne pobieranie "+text(r))
    r=await propose([add("S10")]);check(w.got==nil && !bad(r),"ponowienie w trakcie")
    store.patience=20;r=await propose([add("S10")])
    check(w.got != nil && Net.seen.count==asked+1,"propozycja po pobraniu "+text(r));w.got=nil;during=nil
    let kept=try FileManager.default.contentsOfDirectory(atPath:folder.path).filter{!$0.hasPrefix("Hasla")}.sorted()
    check(kept==["a1.json","a1.wav","a7.json","a7.wav","r1.json","r1.wav"],"pliki \(kept)")
    let note=try JSONSerialization.jsonObject(with:Data(contentsOf:folder.appendingPathComponent("a1.json"))) as! [String:String]
    check(note==["tytul":"wind in the trees","autor":"jan kowal","licencja":"CC0","strona":"https://freesound.org/s/a1"],"opis pliku \(note)")
    print("OK • odmowy, obcy adres, za duży plik, nie dźwięk, wycofana zgoda, zmiana w trakcie")

    // Wind under the second clip. The file is already here, so nothing is downloaded again.
    Net.set(internet)
    r=await propose([add("S1","2",["od":1,"do":5,"poczatek_nagrania":3,"glosnosc":0.4,"narastanie":1,"zanikanie":1.5])])
    guard let first=w.got else {check(false,"odmowa "+text(r));return}
    check(Net.seen.isEmpty && w.project==p && first.lines==["Ujęcie 2 • dźwięk „wind in the trees” (jan kowal, CC0), 00:01–00:05, od 00:03 nagrania, 40%"],"opis \(first.lines)")
    let l=first.result.layers.last!
    check(l.kind == .audio && l.anchor==p.clips[1].id && l.at==1 && same(l.clip.start,3) && same(l.clip.end,7) && same(l.limit,12) && l.clip.fadeIn==1 && l.clip.fadeOut==1.5,"warstwa \(l)")
    let h=try await Lab.hear(try await Movie.make(first.result)),full=0.5*32768/2.0.squareRoot()
    check(Lab.level(h,0,2.95)<30 && Lab.level(h,7.05,10.9)<30 && same(Lab.level(h,4.2,5.3)/full,0.4,0.03) && same(Lab.pitch(h,4.2,5.3),1500,20) && same(Lab.level(h,3.45,3.55)/full,0.2,0.04) && same(Lab.level(h,6.2,6.3)/full,0.2,0.04),"słyszalny wiatr")
    // Defaults: the whole clip, quietly, with fades that shorten under a short clip.
    r=await propose([add("S8"),add("S1","3",["od":0,"do":1.5])])
    guard let q2=w.got else {check(false,"odmowa "+text(r));return}
    let a=q2.result.layers[1],b=q2.result.layers[2]
    check(a.at==0 && same(a.clip.length,6) && a.clip.volume==0.3 && a.clip.fadeIn==1 && a.clip.fadeOut==1 && same(b.clip.fadeIn,0.5) && same(b.clip.fadeOut,0.5),"wartości domyślne \(a) \(b)")
    print("OK • wiatr pod ujęciem 2: czas, głośność, zanikanie, dźwięk w wyniku")

    // One undo brings back the same project, moving the clip takes the sound along, music stays.
    let e=first.result
    check(first.base==p && e.clips==p.clips && e.layers.first==p.layers.first,"cofnięcie")
    var m=e;m.move(1,to:0);check(same(m.origin(m.layers[1]),1) && m.layers[0]==p.layers[0],"przesunięcie ujęcia")
    // The sound never runs into the next clip.
    var o=p;o.clips[1].fadeIn=0
    do {r=await propose([add("S1")]);o=w.got!.result}
    func inside(_ x:Project,_ what:String,_ count:Int,_ heard:Double) throws {
        try x.validate()
        let all=x.layers.filter{$0.clip.path != song.path}
        check(all.count==count && same(all.reduce(0){$0+$1.clip.length},heard,0.002),what+": części \(all.count), długość \(all.map{$0.clip.length})")
        for y in all {
            guard let k=x.clips.firstIndex(where:{$0.id==y.anchor}) else {check(false,what+": bez ujęcia");return}
            check(y.at>=0 && y.at+y.clip.length<=x.clips[k].length+0.001 && y.clip.speed==1,what+": wchodzi na następne \(y.at+y.clip.length) \(x.clips[k].length)")
        }
        check(x.layers.first==p.layers.first,what+": muzyka zmieniona")
    }
    var x=o;try x.cut(1,5,.last);try inside(x,"koniec",1,3);check(x.layers[1].clip.fadeOut==1,"zanikanie po skróceniu")
    x=o;try x.cut(1,5,.first);try inside(x,"początek",1,3)
    x=o;try x.cut(1,5,.split);try inside(x,"podział",2,6);check(x.layers.dropFirst().map{$0.clip.fadeIn}==[1,0] && x.layers.dropFirst().map{$0.clip.fadeOut}==[0,1],"zanikanie po podziale")
    let halves=x;x.clips.swapAt(1,3);try inside(x,"przestawiona połowa",2,6)
    x=halves;try x.setSpeed(1,2,2);try inside(x,"prędkość połowy",2,4.5)
    x=o;try x.setSpeed(1,2,2);try inside(x,"przyspieszenie",1,3);try x.setSpeed(1,1,1);try inside(x,"powrót do zwykłej prędkości",1,6)
    x=o;try x.setSpeed(1,0.6,0.6);try inside(x,"zwolnienie",1,10);try x.setSpeed(1,0.25,0.25);try inside(x,"zwolnienie dłuższe niż nagranie",1,12)
    x=o;try x.setSpeed(1,1,3);try inside(x,"płynne przyspieszenie",1,3)
    x=o;try x.trim(1,.end,by:-2);try inside(x,"krawędź końca",1,4)
    x=o;try x.trim(1,.start,by:2);try inside(x,"krawędź początku",1,4)
    x=o;x.removeClip(1);try inside(x,"usunięcie ujęcia",0,0)
    // Sound that begins later than the cut goes away with that part. A partial one moves with the picture.
    x=e;try x.cut(1,2.5,.last);try inside(x,"dźwięk za cięciem",0,0)
    x=e;try x.setSpeed(1,2,2);try inside(x,"dźwięk w środku",1,2.5);check(same(x.layers[1].at,0.5),"początek przy tej samej chwili obrazu")
    // Pulled over the edge by the user, it stays as the user left it.
    x=o;try x.moveLayer(x.layers[1].id,to:4);let pulled=x.layers[1];try x.cut(1,7,.last);check(x.layers[1]==pulled,"dźwięk przeciągnięty przez użytkownika")
    // The assistant's cuts keep the fade of the beginning.
    w.project=o
    r=await propose([["typ":"usun_fragment","element":"2","od":0,"do":1],["typ":"usun_fragment","element":"2","od":2,"do":3]])
    guard let cut=w.got?.result else {check(false,"odmowa cięcia "+text(r));return}
    try inside(cut,"cięcia asystenta",2,4)
    r=await propose([["typ":"predkosc","element":"2","odcinki":[["od":2,"do":4,"start":2,"koniec":2]]]])
    guard let faster=w.got?.result else {check(false,"odmowa prędkości "+text(r));return}
    try inside(faster,"prędkość od asystenta",3,5)
    _=try await Movie.make(faster);w.project=p
    print("OK • jedno cofnięcie, przesunięcie, skrócenie, podział, prędkość, muzyka bez zmian")

    // Saved and opened again, in the same format as other sounds.
    let url=dir.appendingPathComponent("wiatr.lumora");try o.save(url)
    let back=try Project.open(url)
    check(back.clips==o.clips && back.layers==o.layers && back.version==3 && back.missing.isEmpty,"zapis i otwarcie")
    let again=try await Lab.hear(try await Movie.make(back));check(same(Lab.level(again,4,6)/full,0.3,0.03) && Lab.level(again,8.05,10.9)<30,"dźwięk po otwarciu")
    print("OK • zapis i ponowne otwarcie projektu z wiatrem")
}
