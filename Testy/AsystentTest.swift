import Foundation
import AVFoundation
import ImageIO

@MainActor private final class Window:AssistantHost {
    var project:Project,range:Range<Double>?,framesAllowed=false,filtersOnCPU=false,got:Proposal?,notes:[String]=[]
    var proposalState:(id:UUID,state:Proposal.State)? {got.map{($0.id,project==$0.base ? .czeka:.niewazna)}}
    init(_ p:Project){project=p}
    func reach() throws->Reach {Reach(project,range)}
    func receive(_ p:Proposal) throws {got=p}
    func log(_ t:String){notes.append(t)}
}
private func text(_ r:[String:Any])->String {((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""}
private func json(_ r:[String:Any])->[String:Any] {(try? JSONSerialization.jsonObject(with:Data(text(r).utf8))) as? [String:Any] ?? [:]}
private func d(_ x:Any?)->Double {(x as? NSNumber)?.doubleValue ?? .nan}
// Both sides are always asked.
private func both(_ a:Bool,_ b:Bool)->Bool {a && b}
private func bad(_ r:[String:Any])->Bool {r["isError"] as? Bool==true}

@MainActor func testAssistant(_ dir:URL) async throws {
    // Green and loud parts are rejected takes. Red and silent parts are used.
    let film=dir.appendingPathComponent("tajna-nazwa.mov"),other=dir.appendingPathComponent("drugi.mov")
    func used(_ t:Double)->Bool {(2..<4).contains(t) || (6..<8).contains(t)}
    try await Lab.film(film,times:Lab.even(300,2000,60000),end:time(10),hz:{used($0) ? 0:1000},color:{used(Double($0)/30) ? (0.8,0.1,0.1):(0.1,0.8,0.1)})
    try await Lab.film(other,times:Lab.even(180,2000,60000),end:time(6),hz:{_ in 500},color:{_ in (0.3,0.4,0.6)})
    let a=try await Movie.probe(film),b=try await Movie.probe(other)
    var p=Project();p.addSource(a);p.addSource(b)
    try p.appendExcerpt(a,from:2,to:4);try p.appendExcerpt(a,from:6,to:8);try p.appendExcerpt(b,from:1,to:5)
    let w=Window(p),s=Assistant(host:w)
    func call(_ n:String,_ d:[String:Any]=[:]) async->[String:Any] {
        var d=d;if n != "odczytaj_montaz" && n != "stan_propozycji" && d["wersja"]==nil {d["wersja"]=Reach(w.project,w.range).revision}
        return await s.call(n,d)
    }
    func items(_ r:[String:Any],_ k:String="pomiary")->[[String:Any]] {json(r)[k] as? [[String:Any]] ?? []}
    var r=await call("odczytaj_montaz")
    check(items(r,"elementy").count==3,"trzy elementy")
    check(!text(r).contains("tajna") && !text(r).contains(".mov") && !text(r).contains(dir.path) && !text(r).contains(p.clips[0].id.uuidString),"brak nazw i ścieżek")

    // Rejected takes never reach a measurement.
    r=await call("zmierz_obraz",["probki":9])
    var m=items(r)
    check(m.count==3 && m[0...1].allSatisfy{(d($0["g"]))<0.2 && (d($0["r"]))>0.7 && $0["klatek"] as! Int==9},"obraz bez odrzutów \(m)")
    r=await call("zmierz_dzwiek");m=items(r)
    check(d(m[0]["szczyt_db"]) <= -45 && d(m[1]["szczyt_db"]) <= -45 && d(m[2]["szczyt_db"]) > -14,"dźwięk bez odrzutów \(m)")
    check((m[0]["cisza_ponizej_minus_45_db_s"] as! [[Double]]).count==1 && (m[2]["cisza_ponizej_minus_45_db_s"] as! [[Double]]).isEmpty,"cisza")
    // Uneven cuts in the middle of a frame and of a 20 ms piece, with changed speed.
    var odd=p;odd.clips[0].start=2.007;odd.clips[0].end=3.993;odd.clips[1].start=6.013;odd.clips[1].end=7.991;odd.clips[1].speed=0.5;odd.clips[1].speedEnd=1.7
    w.project=odd
    m=items(await call("zmierz_obraz",["probki":9]));check(m[0...1].allSatisfy{(d($0["g"]))<0.2},"obraz przy nierównych cięciach \(m)")
    m=items(await call("zmierz_dzwiek"));check(m[0...1].allSatisfy{d($0["szczyt_db"]) <= -45},"dźwięk przy nierównych cięciach \(m)")
    w.project=p
    print("OK • asystent nie widzi odrzutów, nazw ani ścieżek")

    // Range through a cut.
    w.range=1..<3
    r=await call("odczytaj_montaz");m=items(r,"elementy")
    check(m.count==2 && m[0]["dozwolone_od_do_s"] as! [Double]==[1,2] && m[1]["dozwolone_od_do_s"] as! [Double]==[0,1] && m[0]["caly_w_zakresie"] as! Bool==false,"zakres przez cięcie")
    func propose(_ list:[[String:Any]],_ extra:[String:Any]=[:]) async->[String:Any] {await call("zaproponuj_zmiany",["tytul":"Próba","uzasadnienie":"Test","zmiany":list].merging(extra){$1})}
    w.got=nil
    for (what,list) in [("poza zakresem",[["typ":"kolor","element":"3","korekcja":["kontrast":0.1]]]),("częściowy kolor",[["typ":"kolor","element":"1","korekcja":["kontrast":0.1]]]),
        ("częściowy dźwięk",[["typ":"dzwiek","element":"2","glosnosc":0.5]]),("cięcie poza zakresem",[["typ":"usun_fragment","element":"1","od":0.5,"do":1.5]]),("początek poza zakresem",[["typ":"usun_fragment","element":"1","od":0.02,"do":0.5]])] as [(String,[[String:Any]])] {
        check(bad(await propose(list)) && w.got==nil,what)
    }
    r=await propose([["typ":"usun_fragment","element":"1","od":1.5,"do":2]])
    check(!bad(r) && same(w.got!.result.length,7.5) && same(w.got!.result.clips[0].end,3.5),"skrócenie w zakresie "+text(r))
    w.range=nil;w.got=nil

    // Wrong input is refused, nothing waits for the user.
    for (what,list) in [("całe ujęcie",[["typ":"usun_fragment","element":"1","od":0,"do":2]]),("nakładanie",[["typ":"usun_fragment","element":"3","od":1,"do":2],["typ":"usun_fragment","element":"3","od":1.5,"do":3]]),
        ("poza ujęciem",[["typ":"usun_fragment","element":"1","od":1,"do":9]]),("nieznany typ",[["typ":"eksport","element":"1"]]),("nieznane pole",[["typ":"kolor","element":"1","korekcja":["lut":"/x"]]]),
        ("zła liczba",[["typ":"kolor","element":"1","korekcja":["kontrast":5]]]),("prawda zamiast liczby",[["typ":"kolor","element":"1","korekcja":["kontrast":true]]]),
        ("bez zmian",[["typ":"kolor","element":"1","korekcja":["kontrast":0]]]),("pusta",[])] as [(String,[[String:Any]])] {
        check(bad(await propose(list)) && w.got==nil,what)
    }
    check(both(bad(await propose([["typ":"dzwiek","element":"1","glosnosc":0.5]],["wersja":"stara"])),bad(await call("zmierz_obraz",["wersja":"stara"]))),"stara wersja")
    check(both(bad(await call("eksportuj")),bad(await call("zmierz_obraz",["sciezka":"/etc"]))),"nieznane narzędzie i pole")
    var veiled=p;try veiled.addOverlay(b,from:0,to:1,at:0.5);w.project=veiled
    check(both(bad(await propose([["typ":"usun_fragment","element":"1","od":1,"do":1.8]])),!bad(await propose([["typ":"usun_fragment","element":"1","od":1.6,"do":2]]))),"fragment pod przebitką")
    m=items(await call("zmierz_obraz",["elementy":["1","P1"],"probki":5]))
    check(d(m[0]["r"])>0.7 && (d(m[1]["b"]))>0.5,"przebitka i ujęcie mierzone osobno")
    w.project=p
    print("OK • zakres przez cięcie, odmowy, przebitki")
    try await testWhole(p,b)

    // Trial, proposal and result agree. The montage stays as it was until the user decides.
    r=await call("zmierz_obraz",["elementy":["3"],"odniesienie":"1","korekcja":["ekspozycja":0.5,"temperatura":0.4]])
    m=items(r);let trial=d(m[0]["r"])
    check(w.project==p && json(r)["proba"] as! Bool && m[0]["roznica_do_odniesienia"] != nil && m[1]["element"] as! String=="1","próba bez zmian")
    let plain=items(await call("zmierz_obraz",["elementy":["3"]]))[0]["r"] as! Double
    check(trial>plain+0.05,"próba widoczna w pomiarze")
    r=await propose([["typ":"kolor","element":"3","korekcja":["ekspozycja":0.5,"temperatura":0.4]],["typ":"dzwiek","element":"3","glosnosc":0.5,"zanikanie":1],
        ["typ":"usun_fragment","element":"3","od":1,"do":1.5],["typ":"usun_fragment","element":"3","od":3,"do":4],["typ":"usun_fragment","element":"2","od":0,"do":0.4]],["tytul":"Tytuł\n\u{202E}x"])
    let q=w.got!
    check(!bad(r) && w.project==p && q.base==p && q.title=="Tytułx" && q.lines.count==5,"propozycja czeka "+text(r)+"\(q.lines)")
    check(q.result.clips.count==4 && same(q.result.length,8-0.4-0.5-1) && same(q.result.clips[1].start,6.4) && same(q.result.clips[2].end,2) && same(q.result.clips[3].start,2.5) && same(q.result.clips[3].end,4),"cięcia propozycji")
    check(q.result.clips[2...3].allSatisfy{$0.grade.exposure==0.5 && $0.volume==0.5} && q.result.clips[3].fadeOut==1 && q.result.library.map{$0.path}==p.library.map{$0.path},"kolor i dźwięk po podziale")
    check(json(await call("stan_propozycji"))["stan"] as! String=="czeka","stan")
    w.project=q.result
    check(json(await call("stan_propozycji"))["stan"] as! String=="niewazna","stan po zmianie montażu")
    check(same(items(await call("zmierz_obraz",["elementy":["3"]]))[0]["r"] as! Double,trial,0.01),"wynik jak w próbie")
    w.project=p

    // Pictures only with consent.
    check(bad(await call("pokaz_klatki",["element":"1"])),"klatki bez zgody")
    w.framesAllowed=true
    r=await call("pokaz_klatki",["element":"1","liczba":4])
    let shots=(r["content"] as! [[String:Any]]).filter{$0["type"] as? String=="image"}
    check(shots.count==4,"cztery klatki")
    for x in shots {
        let d=Data(base64Encoded:x["data"] as! String)!,i=CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(d as CFData,nil)!,0,nil)!
        let l=Look(i,picture:CGRect(x:0,y:0,width:1,height:1))!
        check(i.width<=640 && l.r>0.7 && l.g<0.2,"klatka tylko z użytego fragmentu")
    }
    print("OK • próba, propozycja, wynik zgodny z próbą, klatki tylko za zgodą")

    // MCP and the local connection.
    func ask(_ d:[String:Any],_ call:(String,[String:Any])->[String:Any]={_,_ in [:]})->[String:Any]? {
        Bridge.answer(Server.pack(d),version:"t",call:call).flatMap{(try? JSONSerialization.jsonObject(with:$0)) as? [String:Any]}
    }
    let hello=ask(["jsonrpc":"2.0","id":1,"method":"initialize","params":["protocolVersion":"2025-03-26"]])!["result"] as! [String:Any]
    check(hello["protocolVersion"] as! String=="2025-03-26" && ask(["jsonrpc":"2.0","method":"notifications/initialized"])==nil,"powitanie")
    check(((ask(["jsonrpc":"2.0","id":"a","method":"tools/list"])!["result"] as! [String:Any])["tools"] as! [[String:Any]]).map{$0["name"] as! String}==["odczytaj_montaz","opis_dzialu","zmierz_obraz","sledz_obiekt","sprawdz_usuniecie","odczytaj_biblioteke","zmierz_filmy","pokaz_klatki_filmu","zmierz_dzwiek","zmierz_rytm","odczytaj_dzwieki","szukaj_dzwieku","pokaz_klatki","zaproponuj_zmiany","odczytaj_luty","odczytaj_style","stan_propozycji","zaproponuj_zasade","zaproponuj_notatke"],"lista narzędzi, bez zatwierdzania i eksportu")
    check(ask(["jsonrpc":"2.0","id":2,"method":"tools/call","params":["name":"usun_plik"]])!["error"] != nil && ask(["jsonrpc":"2.0","id":2,"method":"inne"])!["error"] != nil,"nieznane metody")
    let path=NSTemporaryDirectory()+"lum\(getpid()).sock"
    check(bad(Bridge.forward("odczytaj_montaz",[:],to:path)),"zamknięta Zmora")
    let server=try Server(path:path){await Server.answer($0,s)}
    var info=stat();stat(path,&info)
    check(info.st_mode & 0o777==0o600,"połączenie tylko dla właściciela")
    check(await fails{_=try Server(path:path){$0}},"druga Zmora")
    let back=await Task.detached{Server.pack(Bridge.forward("odczytaj_montaz",[:],to:path))}.value
    check(String(decoding:back,as:UTF8.self).contains("wersja"),"odpowiedź przez połączenie")
    server.stop();check(bad(Bridge.forward("odczytaj_montaz",[:],to:path)) && !FileManager.default.fileExists(atPath:path),"wyłączenie")
    print("OK • MCP, połączenie lokalne, wyłączenie")
}

// Speed, chosen frames and the course of movement, on a flight as long as the user's: 47.047 s at 29.97 frames.
// Whole clips and overlays that go, with what belongs to them. Asked for as the assistant asks.
@MainActor private func testWhole(_ p:Project,_ b:Clip) async throws {
    let w=Window(p),s=Assistant(host:w),ids=p.clips.map{$0.id}
    func drop(_ l:String)->[String:Any] {["typ":"usun_ujecie","element":l]}
    func propose(_ list:[[String:Any]]) async->[String:Any] {
        w.got=nil;return await s.call("zaproponuj_zmiany",["tytul":"Próba","uzasadnienie":"Test","zmiany":list,"wersja":Reach(w.project,w.range).revision])
    }
    func take(_ list:[[String:Any]]) async->Proposal {let r=await propose(list);check(!bad(r) && w.got != nil,"przyjęte "+text(r));return w.got!}
    func refused(_ what:String,_ list:[[String:Any]],_ words:String) async {let r=await propose(list);check(bad(r) && w.got==nil && text(r).contains(words),what+" "+text(r))}
    var q=await take([drop("2")])
    check(q.result.clips.map{$0.id}==[ids[0],ids[2]] && same(q.result.length,p.length-2) && q.lines==["Ujęcie 2 • usunięcie całego ujęcia (2.0 s)"] && w.project==p && q.result.library.map{$0.path}==p.library.map{$0.path},"całe ujęcie znika, reszta i biblioteka zostają \(q.lines)")
    check(q.parts==[.cuts] && same(q.result.firstChange(since:p),2) && p.differences(to:q.result).map{$0.text}==["Usunięte ujęcie"],"część, miejsce podglądu i oś")
    // Several at once, in any order, beside cuts and colour of other clips. The numbers are those from before.
    q=await take([drop("3"),["typ":"usun_fragment","element":"2","od":0,"do":0.5],drop("1"),["typ":"kolor","element":"2","korekcja":["kontrast":0.2]]])
    check(q.result.clips.map{$0.id}==[ids[1]] && same(q.result.length,1.5) && q.result.clips[0].grade.contrast==0.2 && same(q.result.clips[0].start,6.5),"kilka naraz z cięciem i kolorem")
    q=await take([drop("1"),["typ":"zamien","element":"2","z":"3"]]);check(q.result.clips.map{$0.id}==[ids[2],ids[1]],"usunięcie z zamianą")
    // What belongs to the clip goes with it and is named. The user's overlay and music stay.
    var full=p;full.music=[b]
    full.titles=[Title(text:"Las",pin:Pin(clip:ids[0],src:2.5)),Title(text:"Szczyt",pin:Pin(clip:ids[1],src:6.5))]
    try full.addBars(at:2.2,length:1);_=try full.detachSound(1);_=try full.addMusic(b,at:0);try full.addOverlay(b,from:0,to:1,at:2.5)
    let song=full.layers.first{$0.kind == .audio && $0.anchor==nil}!,over=full.layers.first{$0.kind == .video}!;w.project=full
    q=await take([drop("2")])
    check(q.result.titles.map{$0.text}==["Las"] && q.result.bars.isEmpty && Set(q.result.layers.map{$0.id})==[song.id,over.id] && same(q.result.origin(q.result.layers.first{$0.id==over.id}!),2.5),"co znika, a co zostaje \(q.lines)")
    check(q.lines[0].contains("Razem z nim: napis N2, pasy B1, dźwięk D") && q.lines.contains("Przebitka P1 • zostaje w swoim miejscu na osi") && q.lines.contains("Muzyka zostaje w swoim miejscu na osi"),"wszystko powiedziane \(q.lines)")
    q=await take([drop("P1")]);check(q.result.clips==full.clips && !q.result.layers.contains{$0.id==over.id} && q.result.layers.count==full.layers.count-1 && q.lines==["Przebitka P1 • usunięcie całej przebitki (1.0 s)"],"sama przebitka \(q.lines)")
    q=await take([drop("P1"),["typ":"usun_fragment","element":"2","od":0.4,"do":1]]);check(q.result.clips.count==4 && same(q.result.length,full.length-0.6),"cięcie pod usuwaną przebitką")
    q=await take([drop("2"),drop("3")]);check(q.lines.contains("Przebitka P1 • wypadnie za koniec filmu"),"przebitka za końcem \(q.lines)")
    // An empty timeline is said aloud, and a new film can take the place of everything.
    q=await take([drop("1"),drop("2"),drop("3")]);check(q.result.clips.isEmpty && q.lines.contains("Oś będzie pusta"),"pusta oś \(q.lines)")
    w.project=p
    // Refused, with the way out.
    await refused("usuwane i zmieniane",[drop("2"),["typ":"kolor","element":"2","korekcja":["kontrast":0.2]]],"usuwany i zmieniany")
    await refused("usuwane i cięte",[["typ":"usun_fragment","element":"2","od":0,"do":0.5],drop("2")],"usuwany i zmieniany")
    await refused("usuwane i zamieniane",[["typ":"zamien","element":"1","z":"2"],drop("2")],"usuwany i zmieniany")
    await refused("napis w usuwanym",[drop("2"),["typ":"napis","element":"2","tekst":"Las","od":0,"do":1]],"usuwany i zmieniany")
    await refused("dwa razy",[drop("2"),drop("2")],"dwa razy");await refused("nie ma takiego",[drop("9")],"Nie ma elementu");await refused("zbędne pola",[["typ":"usun_ujecie","element":"2","od":0,"do":1]],"ma pola")
    w.project=full;await refused("muzyka",[drop("D1")],"usun_muzyke");w.project=p
    w.range=0..<3;await refused("częściowo w zakresie",[drop("2")],"wystaje poza wybrany zakres");q=await take([drop("1")]);check(q.result.clips.count==2,"całe w zakresie");w.range=nil
    print("OK • usuwanie całych ujęć i przebitek, z tym, co do nich należy")
}
@MainActor func testSpeed(_ dir:URL) async throws {
    let film=dir.appendingPathComponent("lot.mov"),short=dir.appendingPathComponent("krotki.mov"),music=dir.appendingPathComponent("muzyka.mov"),rate=30000.0/1001
    // Red tells the second, green the moment within it. Nothing moves from 6 to 13 s.
    func red(_ t:Double)->Double {0.1+0.8*((6..<13).contains(t) ? 6:t.rounded(.down))/47}
    func green(_ t:Double)->Double {(6..<13).contains(t) ? 0.5:0.15+0.7*(t-t.rounded(.down))}
    try await Lab.film(film,times:(0..<1410).map{CMTime(value:Int64($0*1001),timescale:30000)},end:CMTime(value:1410*1001,timescale:30000),size:(160,90),hz:{_ in 440},
        color:{i in let t=Double(i)/rate;return (red(t),green(t),0.3)})
    try await Lab.film(short,times:Lab.even(120,2000,60000),end:time(4),hz:{_ in 330},color:{_ in (0.4,0.5,0.6)})
    try await Lab.film(music,times:Lab.even(120,2000,60000),end:time(4),hz:{_ in 220},color:{_ in (0,0,0)})
    let a=try await Movie.probe(film),b=try await Movie.probe(short)
    var p=Project();p.addSource(a);p.addSource(b);try p.appendExcerpt(a,from:0,to:a.end)
    check(same(p.length,47.047,0.001),"długość lotu \(p.length)")
    p.clips[0].fadeIn=1;p.clips[0].fadeOut=2
    var spot=Mask.fresh(.gradient);spot.grade.exposure=0.2;p.clips[0].grade.masks=[spot];p.clips[0].setFraming(Framing(x:0.3),.tall)
    let w=Window(p),s=Assistant(host:w)
    func call(_ n:String,_ d:[String:Any]) async->[String:Any] {await s.call(n,d.merging(["wersja":Reach(w.project,w.range).revision]){a,_ in a})}
    func propose(_ list:[[String:Any]]) async->[String:Any] {w.got=nil;return await call("zaproponuj_zmiany",["tytul":"Tempo","uzasadnienie":"x","zmiany":list])}
    func part(_ a:Double,_ b:Double,_ x:Double,_ y:Double)->[String:Any] {["od":a,"do":b,"start":x,"koniec":y]}
    func speed(_ l:String,_ parts:[String:Any]...)->[String:Any] {["typ":"predkosc","element":l,"odcinki":parts]}
    let whole:[[String:Any]]=[["typ":"usun_fragment","element":"1","od":34,"do":39],speed("1",part(0,6,2,1),part(13,18,1,0.6),part(18,26,0.6,2.5),part(26,34,2.5,1),part(39,47.047,1.5,0.7)),
        ["typ":"kolor","element":"1","korekcja":["ekspozycja":0.5]]]

    // 1 and 3: one proposal for everything, colour, mask and frame in every part.
    var r=await propose(whole)
    guard let q=w.got else {check(false,"odmowa "+text(r));return}
    let c=q.result.clips
    check(w.project==p && q.base==p && c.count==6 && same(q.result.length,34.30,0.01),"tempo lotu \(c.count) \(q.result.length)")
    check(c[1].speed==1 && c[1].speedEnd==1 && same(c[1].start,6) && same(c[1].end,13) && same(c[5].start,39) && same(c[5].end,a.end),"odcinek 6–13 bez zmian")
    check(c.allSatisfy{$0.grade.exposure==0.5 && $0.grade.masks==[spot] && $0.framing(.tall)==Framing(x:0.3)},"kolor, maska i kadr we wszystkich częściach")
    check(c.map{$0.fadeIn}==[1,0,0,0,0,0] && c.map{$0.fadeOut}==[0,0,0,0,0,2],"narastanie i zanikanie tylko raz")
    check(q.lines.contains("Ujęcie 1 • prędkość 00:13.000–00:18.000: 1× → 0,6×") && q.lines.contains("Ujęcie 1 • usunięcie 00:34.000–00:39.000 (5.0 s)") && q.lines.contains("Zwolnienie może nie być płynne") && same(d(json(r)["dlugosc_po_s"]),34.3,0.01),"opis \(q.lines)")
    // 2: the same speed on both sides, and material that runs on without a gap or a repeat.
    check([(2,3,0.6),(3,4,2.5)].allSatisfy{(x,y,v:Double) in c[x].speedEnd==v && c[y].speed==v},"prędkość na stykach")
    check([(0,1),(1,2),(2,3),(3,4)].allSatisfy{same(c[$0.0].end,c[$0.1].start,1e-9)},"materiał na stykach")
    let movie=try await Movie.make(q.result)
    var last=0.0,out=0.0,jumps:[Double]=[]
    for t in movie.asset.tracks(withMediaType:.video) {for x in t.segments where !x.isEmpty {
        let from=x.timeMapping.source,to=x.timeMapping.target
        check(same(to.start.seconds,out,0.0001),"dziura w obrazie")
        if abs(from.start.seconds-last)>0.0001 {jumps.append(last);jumps.append(from.start.seconds)}
        last=from.end.seconds;out=to.end.seconds
    }}
    check(jumps.count==2 && same(jumps[0],34) && same(jumps[1],39) && same(last,a.end,0.001) && same(out,q.result.length,0.001),"ciągłość materiału \(jumps) \(last) \(out)")
    // Ramps whose speeds already hold do not cut the clip, slightly inexact edges join.
    r=await propose([speed("1",part(5,10,1,1))]);check(bad(r) && w.got==nil,"prędkość bez zmian")
    r=await propose([speed("1",part(0.02,10,2,2),part(10.03,47.02,1.5,1.5))])
    check(w.got?.result.clips.count==2 && same(w.got!.result.length,10.0/2+37.047/1.5,0.001) && w.got!.lines==["Ujęcie 1 • prędkość 00:00.000–00:10.000: 2×","Ujęcie 1 • prędkość 00:10.000–00:47.047: 1,5×"],"krótkie resztki "+text(r)+"\(w.got?.lines ?? [])")
    // A removed beginning and an end next to speeds.
    r=await propose([["typ":"usun_fragment","element":"1","od":0,"do":5],speed("1",part(5,10,2,2),part(30,40,3,3)),["typ":"usun_fragment","element":"1","od":40,"do":47.047]])
    let e=w.got?.result.clips ?? []
    check(e.count==3 && same(e[0].start,5) && e[0].speed==2 && e[0].fadeIn==1 && same(e[2].end,40) && e[2].speed==3 && e[2].fadeOut==2 && same(w.got!.result.length,2.5+20+10.0/3),"cięcia przy prędkości "+text(r)+"\(e.count)")
    r=await propose([["typ":"usun_fragment","element":"1","od":0,"do":20],speed("1",part(20,47.047,2,2))]);check(!bad(r) && w.got!.result.clips.count==1,"sam początek usunięty")
    print("OK • prędkość: 47,047 s → "+String(format:"%.2f",q.result.length)+" s, 6 części, kolor, maska i kadr wszędzie")

    // 4: detached sound stays with the picture. Music is only mentioned.
    var loud=p;try loud.detachSound(0);try loud.addMusic(try await Movie.probeSound(music),at:3);w.project=loud
    r=await propose([["typ":"usun_fragment","element":"1","od":34,"do":39],speed("1",part(0,6,2,1),part(13,18,1,0.6),part(18,26,0.6,2.5),part(26,34,2.5,1),part(39,47.047,1.5,0.7))])
    guard let z=w.got?.result else {check(false,"odmowa z dźwiękiem "+text(r));return}
    let voice=z.layers.filter{$0.clip.path==film.path};var worst=0.0,heard=0.0
    for l in voice {
        guard let k=z.clips.firstIndex(where:{$0.id==l.anchor}) else {check(false,"dźwięk bez ujęcia");return}
        heard+=l.clip.length
        for n in 0...50 {
            let u=l.clip.length*Double(n)/50,t=z.origin(l)+u-z.offset(k)
            if t<=z.clips[k].length {worst=max(worst,abs(l.clip.source(at:u)-z.clips[k].source(at:t)))}
        }
    }
    check(voice.count==6 && worst<1/rate && same(heard,z.length,0.01),"dźwięk z obrazem \(voice.count) \(worst) \(heard)")
    check(voice.filter{$0.clip.fadeIn>0}.count==1 && voice.filter{$0.clip.fadeOut>0}.count==1 && w.got!.lines.contains("Muzyka zostaje w swoim miejscu na osi") && z.layers.contains{$0.anchor==nil && $0.at==3},"narastanie dźwięku i muzyka")
    _=try await Movie.make(z)
    print("OK • odłączony dźwięk zgodny z obrazem, największa różnica "+String(format:"%.4f s",worst))

    // 5: refusals leave everything as it was.
    func refused(_ what:String,_ list:[[String:Any]],_ words:String) async {
        let before=w.project,r=await propose(list)
        check(bad(r) && w.got==nil && w.project==before && text(r).contains(words),"nie odmówiono: \(what) "+text(r))
    }
    w.project=p
    await refused("nakładanie",[speed("1",part(0,6,2,1),part(5,8,1,2))],"nachodzą na siebie")
    await refused("nakładanie z usuwanym",[speed("1",part(30,36,2,1)),["typ":"usun_fragment","element":"1","od":34,"do":39]],"nachodzi na usuwany")
    await refused("krótki",[speed("1",part(3,3.05,2,2))],"co najmniej 0,1 s")
    await refused("poza ujęciem",[speed("1",part(40,48,2,2))],"musi leżeć między")
    await refused("odwrotnie",[speed("1",part(8,4,2,2))],"musi leżeć między")
    await refused("za szybko",[speed("1",part(0,6,9,1))],"od 0.1 do 8")
    await refused("za wolno",[speed("1",part(0,6,1,0.05))],"od 0.1 do 8")
    await refused("brak pola",[["typ":"predkosc","element":"1","odcinki":[["od":0,"do":5,"start":2]]]],"ma pola")
    await refused("pusta lista",[["typ":"predkosc","element":"1","odcinki":[Any]()]],"od 1 do 50")
    await refused("wszystko usunięte",[["typ":"usun_fragment","element":"1","od":0,"do":47.047]],"usuwa typ usun_ujecie")
    w.range=0..<20;await refused("częściowy zakres",[speed("1",part(0,6,2,1))],"wystaje poza wybrany zakres");w.range=nil
    w.project=loud;await refused("dźwięk",[speed("D1",part(0,6,2,1))],"z głównej ścieżki")
    var veiled=p;try veiled.addOverlay(b,from:0,to:2,at:20);w.project=veiled
    await refused("pod przebitką",[speed("1",part(0,6,2,1))],"leży przebitka");await refused("przebitka",[speed("P1",part(0,1,2,1))],"z głównej ścieżki")
    print("OK • odmowy zmiany prędkości, projekt bez zmian")

    // 6: exactly the chosen moments.
    func shots(_ r:[String:Any])->[(Double,Double)] {
        (r["content"] as? [[String:Any]] ?? []).filter{$0["type"] as? String=="image"}.map{x in
            let d=Data(base64Encoded:x["data"] as! String)!,i=CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(d as CFData,nil)!,0,nil)!
            let l=Look(i,picture:CGRect(x:0,y:0,width:1,height:1))!;return (l.r,l.g)
        }
    }
    var clean=p;clean.clips[0].grade=Grade();w.project=clean
    check(bad(await call("pokaz_klatki",["element":"1","czasy":[3]])),"czasy bez zgody")
    w.framesAllowed=true
    let asked=[0.5,20.25,33.7,46.9];let seen=shots(await call("pokaz_klatki",["element":"1","czasy":asked]))
    check(seen.count==4 && zip(asked,seen).allSatisfy{t,x in abs(x.0-red(t))<0.012 && abs(x.1-green(t))<0.04},"klatki ze wskazanych chwil \(seen)")
    for wrong in [["czasy":[3],"liczba":2],["czasy":[48]],["czasy":[-1]],["czasy":[1,2,3,4,5]],["czasy":[Any]()],["czasy":[true]],["czasy":"3"]] as [[String:Any]] {
        check(bad(await call("pokaz_klatki",wrong.merging(["element":"1"]){a,_ in a})),"przyjęto \(wrong)")
    }
    w.range=10..<20
    check(both(bad(await call("pokaz_klatki",["element":"1","czasy":[12,20.5]])),bad(await call("pokaz_klatki",["element":"1","czasy":[9.9]]))),"czas poza zakresem")
    check(shots(await call("pokaz_klatki",["element":"1","czasy":[10.5,19.5]])).count==2,"czas w zakresie")
    w.range=nil;w.project=veiled
    check(both(bad(await call("pokaz_klatki",["element":"1","czasy":[21]])),shots(await call("pokaz_klatki",["element":"1","czasy":[19.5,22.5]])).count==2),"czas pod przebitką")
    w.framesAllowed=false

    // 7: course of movement, only numbers and only from the range.
    func course(_ more:[String:Any]=[:]) async->[[String:Any]] {json(await call("zmierz_obraz",more.merging(["elementy":["1"],"przebieg":true]){a,_ in a}))["przebieg"] as? [[String:Any]] ?? []}
    w.project=clean
    let all=await course(),gaps=zip(all,all.dropFirst()).map{d($1["t"])-d($0["t"])}
    check(all.count==60 && gaps.allSatisfy{same($0,47.047/60,0.002)} && all.allSatisfy{$0.count==3},"60 równych punktów \(all.count)")
    let calm=all.filter{(6.05..<12.7).contains(d($0["t"]))},busy=all.filter{d($0["t"])<5.7 || d($0["t"])>13.05}
    check(calm.count>6 && calm.allSatisfy{d($0["ruch"])<0.004} && busy.allSatisfy{d($0["ruch"])>0.03},"spokojny fragment \(calm.map{d($0["ruch"])}.max() ?? 9) \(busy.map{d($0["ruch"])}.min() ?? 0)")
    w.range=6.2..<12.8
    let inside=await course()
    check(!inside.isEmpty && inside.allSatisfy{(6.2..<12.8).contains(d($0["t"])) && d($0["ruch"])<0.004},"pomiar spoza zakresu \(inside)")
    w.range=nil;w.project=veiled
    check((await course()).allSatisfy{!(20..<22).contains(d($0["t"]))},"pomiar pod przebitką")
    w.project=clean
    check(both(bad(await call("zmierz_obraz",["przebieg":true])),bad(await call("zmierz_obraz",["elementy":["1"],"przebieg":true,"siatka":true]))),"przebieg z innymi polami")
    let info=(json(await s.call("odczytaj_montaz",[:]))["elementy"] as! [[String:Any]])[0]
    check(same(d(info["kl_na_s"]),29.97,0.02),"klatki na sekundę \(info)")
    print("OK • klatki ze wskazanych chwil, przebieg ruchu, klatki na sekundę")

    // The bridge follows the open Zmora: its own list when closed, the new one after an update.
    let path=NSTemporaryDirectory()+"lst\(getpid()).sock",input=Pipe(),output=Pipe()
    let old=Assistant.tools.filter{$0["name"] as? String != "zmierz_filmy"}
    let ends=(input.fileHandleForReading.fileDescriptor,output.fileHandleForWriting.fileDescriptor)
    Thread.detachNewThread{Bridge.serve(from:ends.0,to:ends.1,version:"t",socket:path,own:old)}
    let reader=output.fileHandleForReading.fileDescriptor,rest=Box()
    func send(_ v:[String:Any]) {_=Wire.send(input.fileHandleForWriting.fileDescriptor,Server.pack(v))}
    func line() async->[String:Any] {
        let l=await Task.detached{()->Data in var b=rest.data;let l=Wire.line(reader,&b);rest.data=b;return l ?? Data()}.value
        return (try? JSONSerialization.jsonObject(with:l)) as? [String:Any] ?? [:]
    }
    func names(_ v:[String:Any])->Int {((v["result"] as? [String:Any])?["tools"] as? [Any])?.count ?? 0}
    send(["jsonrpc":"2.0","id":1,"method":"tools/list"]);check(names(await line())==old.count,"lista przy zamkniętej Zmorze")
    let server=try Server(path:path){await Server.answer($0,s)}
    send(["jsonrpc":"2.0","id":2,"method":"tools/call","params":["name":"odczytaj_montaz"]])
    let answer=await line(),news=await line()
    check(answer["id"] as? Int==2 && news["method"] as? String=="notifications/tools/list_changed","zawiadomienie o nowej liście \(news)")
    send(["jsonrpc":"2.0","id":3,"method":"tools/list"]);check(names(await line())==Assistant.tools.count,"lista z otwartej Zmory")
    send(["jsonrpc":"2.0","id":4,"method":"tools/call","params":["name":"stan_propozycji"]]);send(["jsonrpc":"2.0","id":5,"method":"ping"])
    let four=await line(),five=await line();check(four["id"] as? Int==4 && five["id"] as? Int==5,"zawiadomienie tylko raz")
    server.stop();try input.fileHandleForWriting.close()
    print("OK • lista narzędzi z otwartej Zmory, zawiadomienie po zmianie")
}
