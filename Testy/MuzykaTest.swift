import Foundation
import AVFoundation

@MainActor private final class Booth:AssistantHost {
    var project:Project,range:Range<Double>?,framesAllowed=false,got:Proposal?,store:Sounds?,shared=Set<String>()
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    var sounds:Sounds? {store}
    init(_ p:Project,_ s:Sounds?){project=p;store=s}
    func reach() throws->Reach {Reach(project,range,shared:shared)}
    func receive(_ p:Proposal) throws {got=p}
    func log(_ t:String){}
    var revision:String {Reach(project,range,shared:shared).revision}
}
// Copies ready files instead of the internet.
private struct Shelf:SoundSource {
    let files:[String:URL]
    func find(_ words:String,_ permit:Permit) async throws->Results {Results(sounds:[])}
    func fetch(_ r:Recording,to url:URL,_ permit:Permit) async throws {try Data(contentsOf:files[r.id]!).write(to:url)}
}
private func text(_ r:[String:Any])->String {((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""}
private func json(_ r:[String:Any])->[String:Any] {(try? JSONSerialization.jsonObject(with:Data(text(r).utf8))) as? [String:Any] ?? [:]}
private func write(_ url:URL,_ seconds:Double,_ f:(Double)->Double) throws {
    let file=try AVAudioFile(forWriting:url,settings:Lab.pcm),b=AVAudioPCMBuffer(pcmFormat:AVAudioFormat(standardFormatWithSampleRate:44100,channels:1)!,frameCapacity:AVAudioFrameCount(seconds*44100))!
    b.frameLength=b.frameCapacity
    for i in 0..<Int(b.frameLength) {b.floatChannelData![0][i]=Float(f(Double(i)/44100))}
    try file.write(from:b)
}
// Moments of taps: tops of the loudness in 2 ms steps.
private func taps(_ s:[Double],_ a:Double,_ b:Double,apart:Double=0.045)->[Double] {
    let n=88,first=Int(a*44100)/n,last=min(s.count,Int(b*44100))/n
    let e=(first..<last).map{k->Double in s[k*n..<min(s.count,(k+1)*n)].reduce(0){$0+$1*$1}}
    let top=(e.max() ?? 0)*0.06,w=Int(apart*44100)/n
    return e.indices.filter{i in e[i]>top && !e[max(0,i-w)...min(e.count-1,i+w)].enumerated().contains{o in let k=o.offset+max(0,i-w);return o.element>e[i] || (o.element==e[i] && k<i)}}.map{(Double(first+$0)+0.5)*Double(n)/44100}
}
@MainActor func testMusic(_ dir:URL) async throws {
    let film=dir.appendingPathComponent("ujecia.mov"),song=dir.appendingPathComponent("utwor.wav"),click=dir.appendingPathComponent("stuk.wav"),tone=dir.appendingPathComponent("ton.wav"),brief=dir.appendingPathComponent("krotki.wav")
    try await Lab.film(film,times:Lab.even(600,2000,60000),end:time(20),size:(160,90),hz:{_ in 0},color:{_ in (0.4,0.5,0.6)})
    // Taps in the middle of every tenth of a second, so none lies on an edge.
    func tap(_ t:Double)->Double {let x=t.truncatingRemainder(dividingBy:0.1)-0.05;return x<0 ? 0:0.6*sin(2 * .pi*2000*x)*exp(-x*300)}
    try write(click,20,tap);try write(brief,1.5,tap)
    try write(tone,20){0.4*sin(2 * .pi*400*$0)}
    // 120 beats a minute with an accent on every fourth.
    try write(song,30){t in let k=Int(t/0.5),x=t-Double(k)*0.5;return (k%4==0 ? 0.9:0.5)*sin(2 * .pi*(k%4==0 ? 70:180)*x)*exp(-x*18)+0.05*sin(2 * .pi*330*t)}
    func sound(_ id:String,_ s:Double)->Recording {Recording(id:id,title:id,author:"jan",license:"cc0",seconds:s,address:"https://cdn.freesound.org/previews/1/"+id+".wav",page:"https://freesound.org/s/"+id)}
    let store=Sounds(folder:dir.appendingPathComponent("Nagrania"),source:Shelf(files:["stuk":click,"ton":tone,"krotki":brief]))
    store.permit.on=true;_=try store.label([sound("stuk",20),sound("ton",20),sound("krotki",1.5)])
    let clip=try await Movie.probe(film),tune=try await Movie.probeSound(song)
    try await testSpeeds(dir,clip,store,tune)
    try await testShelf(dir,clip,tune)
    try testMarks(clip,tune,try await Beats.whole(tune))
}
@MainActor private func asker(_ w:Booth)->([[String:Any]]) async->[String:Any] {
    let a=Assistant(host:w)
    return {list in w.got=nil;return await a.call("zaproponuj_zmiany",["wersja":w.revision,"tytul":"x","uzasadnienie":"y","zmiany":list])}
}
@MainActor private func testSpeeds(_ dir:URL,_ clip:Clip,_ store:Sounds,_ tune:Clip) async throws {
    // The bicycle montage: 1x, down to 0.55, slow, up again, and one more clip.
    var p=Project();p.addSource(clip)
    for (a,b,u,v) in [(0.0,1.5,1.0,1.0),(1.5,3.0,1.466,0.55),(3.0,3.9,0.55,0.55),(3.9,5.2,0.55,1.109),(6.0,8.0,1.0,1.0)] {
        try p.appendExcerpt(clip,from:a,to:b);p.clips[p.clips.count-1].speed=u;p.clips[p.clips.count-1].speedEnd=v
    }
    let w=Booth(p,store),ask=asker(w)
    func add(_ more:[String:Any])->[String:Any] {["typ":"dodaj_dzwiek","nagranie":"S1","glosnosc":1,"narastanie":0,"zanikanie":0].merging(more){$1}}
    func take(_ list:[[String:Any]],line:Int = #line) async->Project {
        let r=await ask(list);check(w.got != nil,"odmowa "+text(r),line:line);return w.got?.result ?? p
    }
    func refused(_ what:String,_ list:[[String:Any]],_ words:String,line:Int = #line) async {
        let r=await ask(list);check(w.got==nil && r["isError"] as? Bool==true && text(r).contains(words),"nie odmówiono: "+what+" "+text(r),line:line)
    }
    // 1. Constant slow motion.
    var x=await take([add(["element":"3","tempo":"obraz"])])
    var l=x.layers[0]
    let from=p.offset(2),slow=p.clips[2].length
    check(same(l.clip.length,slow) && same(l.clip.speed,0.55) && same(l.clip.speedEnd,0.55) && same(l.clip.end,0.9),"dźwięk 0,55× \(l.clip)")
    check(w.got!.lines[0].hasSuffix(", 100%, prędkość 0,55× jak obraz"),"opis \(w.got!.lines)")
    var heard=try await Lab.hear(try await Movie.make(x)),got=taps(heard,from,from+slow)
    check(got.count==9 && zip(got,got.dropFirst()).allSatisfy{same($1-$0,0.1/0.55,0.012)} && Lab.level(heard,from+slow+0.04,from+slow+0.3)<40,"stuknięcia 0,55×: \(got.map{$0-from})")
    // 2. Changing speed.
    x=await take([add(["element":"4","tempo":"obraz"])]);l=x.layers[0]
    let four=p.offset(3)
    heard=try await Lab.hear(try await Movie.make(x));got=taps(heard,four,four+p.clips[3].length)
    let want=(0..<13).map{four+l.clip.moment(of:Double($0)*0.1+0.05)}
    check(got.count==want.count && zip(got,want).allSatisfy{same($0,$1,0.03)} && got[1]-got[0]>got[got.count-1]-got[got.count-2]+0.04,"zmienne tempo \(got.map{$0-four}) \(want.map{$0-four})")
    // 3. Only the middle of that clip.
    x=await take([add(["element":"4","tempo":"obraz","od":0.4,"do":1.2])]);l=x.layers[0]
    let c=p.clips[3]
    check(same(l.at,0.4) && same(l.clip.length,0.8) && same(l.clip.speed,c.rate(at:0.4)) && same(l.clip.speedEnd,c.rate(at:1.2)) && same(l.clip.span,c.source(at:1.2)-c.source(at:0.4)),"środek ujęcia \(l)")
    // 4. One recording under four clips.
    x=await take([add(["elementy":["1","2","3","4"],"tempo":"obraz","narastanie":0.2,"zanikanie":0.3])])
    check(x.layers.count==4 && zip(x.layers,x.layers.dropFirst()).allSatisfy{same($0.clip.end,$1.clip.start,0.000001) && same($0.clip.speedEnd,$1.clip.speed,0.6)} && x.layers.map{$0.anchor}==p.clips.prefix(4).map{$0.id},"cztery części \(x.layers.map{($0.clip.start,$0.clip.end)})")
    check(x.layers.map{$0.clip.fadeIn}==[0.2,0,0,0] && x.layers.map{$0.clip.fadeOut}==[0,0,0,0.3] && w.got!.lines[0].hasPrefix("Ujęcia 1–4 • dźwięk"),"zanikania \(w.got!.lines)")
    x=await take([add(["elementy":["1","2","3","4"],"tempo":"obraz"])])
    heard=try await Lab.hear(try await Movie.make(x));got=taps(heard,0,p.offset(4))
    let all=x.layers.enumerated().flatMap{i,l->[Double] in stride(from:0.05,to:20,by:0.1).filter{$0>=l.clip.start && $0<l.clip.end}.map{p.offset(i)+l.clip.moment(of:$0)}}
    check(got.count==all.count && zip(got,all).allSatisfy{same($0,$1,0.03)},"cztery ujęcia: \(got.count) z \(all.count) \(got) \(all)")
    print("OK • dźwięk z prędkością obrazu: 0,55×, zmienna, środek ujęcia, cztery ujęcia bez przerwy")
    // No click where the parts meet: a pure tone keeps its shape.
    x=await take([add(["elementy":["1","2","3","4"],"tempo":"obraz","nagranie":"S2"])])
    heard=try await Lab.hear(try await Movie.make(x))
    func rough(_ a:Double,_ b:Double)->Double {var m=0.0;for i in Int(a*44100)..<Int(b*44100) {m=max(m,abs(heard[i-1]-2*heard[i]+heard[i+1]))};return m}
    let plain=rough(0.3,1.2),joins=(1...3).map{rough(p.offset($0)-0.02,p.offset($0)+0.02)}
    if trace {print("gładkość",plain,joins)}
    check(joins.allSatisfy{$0<plain*4},"trzask na styku \(plain) \(joins)")
    // 5. No tempo means exactly what it meant before.
    x=await take([add(["element":"3"])]);l=x.layers[0]
    check(l.clip.speed==1 && l.clip.speedEnd==1 && same(l.clip.span,slow) && !w.got!.lines[0].contains("prędkość"),"bez tempa \(l.clip)")
    var y=x;try y.setSpeed(2,1.1,1.1);check(y.layers[0].clip.speed==1,"wiatr zmienił tempo")
    // 6. Speed of a sound that is already there.
    w.project=x
    y=await take([["typ":"predkosc","element":"D1","tempo":"obraz"]]);l=y.layers[0]
    check(same(l.clip.speed,0.55) && same(l.clip.length,slow) && l.at==0 && same(l.clip.start,x.layers[0].clip.start),"D jak obraz \(l.clip)")
    w.project=y
    y=await take([["typ":"predkosc","element":"D1","start":1,"koniec":1]]);l=y.layers[0]
    check(same(l.clip.length,slow) && same(l.clip.span,slow),"wydłużenie z zapasu \(l.clip)")
    var tight=w.project;tight.layers[0].limit=tight.layers[0].clip.end;w.project=tight
    y=await take([["typ":"predkosc","element":"D1","start":1,"koniec":1]])
    check(same(y.layers[0].clip.length,0.9) && w.got!.lines[0].contains("wcześniej"),"brak zapasu \(w.got!.lines)")
    // A changing speed under a changing clip never leaves it.
    w.project=await { w.project=p;return await take([add(["element":"2","od":0.3])]) }()
    y=await take([["typ":"predkosc","element":"D1","tempo":"obraz"]]);l=y.layers[0]
    let two=p.clips[1]
    check(same(l.at+l.clip.length,two.length,0.001) && same(l.clip.speed,two.rate(at:0.3)) && same(l.clip.speedEnd,0.55,0.001) && same(l.clip.span,two.end-two.source(at:0.3),0.001),"D pod zmienną prędkością \(l)")
    print("OK • brak trzasków, dawne zachowanie bez tempa, prędkość dźwięku na osi")
    // 7. Refusals.
    w.project=p
    await refused("za krótkie",[add(["elementy":["1","2","3"],"nagranie":"S3","tempo":"obraz"])],"przy tej prędkości")
    await refused("dwa sposoby",[add(["element":"3","tempo":"obraz","start":1,"koniec":1])],"nie oba")
    await refused("niesąsiednie",[add(["elementy":["1","3"]])],"jedno po drugim")
    await refused("odwrotna kolejność",[add(["elementy":["2","1"]])],"jedno po drugim")
    await refused("zanikanie dłuższe niż ostatnie ujęcie",[add(["elementy":["1","2"],"zanikanie":4])],"w ostatnim")
    await refused("z prędkością ujęcia",[add(["elementy":["1","2"]]),["typ":"predkosc","element":"2","odcinki":[["od":0,"do":1,"start":2,"koniec":2]]]],"niejednoznaczne")
    var m=p;m.addMusicSource(tune);try m.addMusic(tune,at:0);_=try m.detachSound(0);w.project=m
    await refused("muzyka jak obraz",[["typ":"predkosc","element":"D1","tempo":"obraz"]],"Muzyka nie należy")
    await refused("odcinki",[["typ":"predkosc","element":"D1","odcinki":[["od":0,"do":1,"start":2,"koniec":2]]]],"nie dzieli")
    await refused("odłączony",[["typ":"predkosc","element":"D2","start":2,"koniec":2]],"rozjechałby")
    await refused("usunięcie muzyki",[["typ":"usun_dzwiek","element":"D1"]],"usuwa użytkownik")
    await refused("usunięcie dźwięku ujęcia",[["typ":"usun_dzwiek","element":"D2"]],"usuwa użytkownik")
    y=await take([["typ":"predkosc","element":"D1","start":0.5,"koniec":0.5]]);check(same(y.layers[0].clip.speed,0.5) && same(y.layers[0].clip.span,30),"prędkość muzyki")
    // 8 and 9. Replacing in one proposal, reading, saving.
    w.project=m;w.project=await take([add(["element":"3"])])
    let read=json(await Assistant(host:w).call("odczytaj_montaz",[:]))["elementy"] as! [[String:Any]]
    let kinds=read.compactMap{e in (e["rodzaj_dzwieku"] as? String).map{(e["element"] as! String)+$0+((e["pod_ujeciem"] as? String) ?? "")}}
    check(kinds==["D1muzyka","D2z_ujecia1","D3otoczenie3"],"odczyt \(kinds)")
    y=await take([["typ":"usun_dzwiek","element":"D3"],add(["element":"3","nagranie":"S2","tempo":"obraz"])])
    check(y.layers.count==3 && y.layers[2].clip.path.hasSuffix("ton.wav") && w.got!.base==w.project,"zamiana dźwięku \(w.got!.lines)")
    await refused("usuwany i zmieniany",[["typ":"usun_dzwiek","element":"D3"],["typ":"dzwiek","element":"D3","glosnosc":0.5]],"usuwany i zmieniany")
    let url=dir.appendingPathComponent("tempo.lumora");try y.save(url);let back=try Project.open(url)
    check(back.layers==y.layers && back.clips==y.clips && back.music==y.music && back.version==9,"zapis i otwarcie")
    print("OK • odmowy, zamiana dźwięku jedną propozycją, odczyt, zapis")
}
@MainActor private func testShelf(_ dir:URL,_ clip:Clip,_ tune:Clip) async throws {
    // Music first: no clips on the timeline yet.
    var p=Project(name:"Rower");p.addSource(clip);p.addMusicSource(tune);p.addMusicSource(tune)
    check(p.music.count==1 && p.library.count==1 && p.paths.count==2,"muzyka w bibliotece")
    let w=Booth(p,nil),a=Assistant(host:w),ask=asker(w)
    check(text(await a.call("odczytaj_biblioteke",[:])).contains("Muzyka do przejrzenia"),"brak zgody na muzykę")
    w.shared=[tune.path];let none=await a.call("zmierz_rytm",["wersja":w.revision,"utwor":"M7"]);check(none["isError"] as? Bool==true,"nieznany utwór")
    w.shared=[tune.path,clip.path]
    let read=await a.call("odczytaj_biblioteke",[:]);let list=json(read)["muzyka"] as? [[String:Any]]
    check(list?.count==1 && list?[0]["utwor"] as? String=="M1" && list?[0]["do_s"] as? Double==30 && !text(read).contains("utwor.wav"),"odczyt muzyki "+text(read))
    let rhythm=json(await a.call("zmierz_rytm",["wersja":w.revision,"utwor":"M1"])),beats=rhythm["uderzenia_s"] as? [Double] ?? []
    check(same(rhythm["tempo"] as? Double ?? 0,120,2) && beats.count>50,"rytm utworu \(rhythm)")
    let part=json(await a.call("zmierz_rytm",["wersja":w.revision,"utwor":"M1","od":10,"do":20]))["uderzenia_s"] as? [Double] ?? []
    check(part.count>15 && part.allSatisfy{$0>=10 && $0<20},"rytm odcinka \(part)")
    let loud=json(await a.call("zmierz_dzwiek",["wersja":w.revision,"utwory":["M1"]]))["pomiary"] as? [[String:Any]]
    check(loud?.first?["element"] as? String=="M1" && loud?.first?["szczyt_db"] != nil,"głośność utworu")
    var r=await ask([["typ":"dodaj_muzyke","utwor":"M1"]]);check(w.got==nil && text(r).contains("Najpierw dodaj ujęcia"),"muzyka bez ujęć "+text(r))
    // Clips and the whole track in one proposal, although the film is shorter.
    r=await ask([["typ":"dodaj","film":"F1","od":0,"do":2],["typ":"dodaj","film":"F1","od":5,"do":7],["typ":"dodaj_muzyke","utwor":"M1","od":4]])
    guard let q=w.got else {check(false,"odmowa "+text(r));return}
    let l=q.result.layers[0]
    check(q.result.clips.count==2 && l.clip.start==4 && l.clip.end==30 && l.limit==30 && l.at==0 && l.anchor==nil && same(l.clip.fadeOut,1),"muzyka w całości \(l)")
    check(q.lines.last=="Muzyka M1 • od 00:04 utworu, na osi od 00:00, 100%" && q.shown.last!.hasPrefix("Muzyka „utwor.wav” • od"),"opis \(q.lines) \(q.shown)")
    let sound=try await Lab.hear(try await Movie.make(q.result))
    check(same(Double(sound.count)/44100,4,0.05) && Lab.level(sound,0.02,0.1)>500,"słychać muzykę")
    w.project=q.result
    r=await ask([["typ":"dodaj_muzyke","utwor":"M1","zastap":"D1","glosnosc":0.5]])
    check(w.got?.result.layers.count==1 && w.got?.result.layers[0].clip.volume==0.5 && w.got?.result.layers[0].clip.start==0,"zamiana muzyki "+text(r))
    // By hand: an empty timeline takes the music, another part keeps its place, a used file cannot leave the library.
    var e=p;let id=try e.addMusic(tune,at:3);check(e.layers[0].at==0 && e.layers[0].clip.span==30 && e.length==0,"muzyka na pustej osi")
    try e.appendExcerpt(clip,from:0,to:4);try e.slip(id,to:12)
    check(e.layers[0].clip.start==12 && e.layers[0].clip.end==30 && e.layers[0].at==0 && e.visible(e.layers[0])!.1.length==4,"inny fragment")
    check(await fails{var x=e;try x.removeSource(tune.path)} && e.sort(e.layers[0]) == .muzyka,"usunięto używaną muzykę")
    var u=p;try u.removeSource(tune.path);try u.removeSource(clip.path);check(u.music.isEmpty && u.library.isEmpty && FileManager.default.fileExists(atPath:tune.path),"usunięcie z biblioteki")
    // Name and music in the file. Older files open without them.
    let url=dir.appendingPathComponent("muzyka.lumora");try e.save(url);let back=try Project.open(url)
    check(back.name=="Rower" && back.music==e.music && back.version==9 && back.layers==e.layers,"zapis nazwy i muzyki")
    var old=try JSONSerialization.jsonObject(with:Data(contentsOf:url)) as! [String:Any];old["music"]=nil;old["name"]=nil;old["version"]=3
    try JSONSerialization.data(withJSONObject:old).write(to:url);let before=try Project.open(url)
    check(before.name==nil && before.music.isEmpty && before.stamped.version<9,"starszy plik")
    let moved=dir.appendingPathComponent("inne.wav");try FileManager.default.copyItem(atPath:tune.path,toPath:moved.path)
    var z=e;try z.relink(tune.path,to:try await Movie.probeSound(moved));check(z.music[0].path==moved.path && z.layers[0].clip.path==moved.path && z.music[0].id==e.music[0].id,"wskazanie przeniesionej muzyki")
    check(e.sameCuts({var n=e;n.name="Inna";return n}()),"zmiana nazwy przebudowuje montaż")
    print("OK • muzyka w bibliotece, pusta oś, rytm całego utworu, ujęcia i muzyka razem, nazwa projektu")
}
@MainActor private func testMarks(_ clip:Clip,_ tune:Clip,_ f:Beats.Found) throws {
    check(f.reason==nil,"brak rytmu \(f.reason ?? "")")
    var p=Project();p.addSource(clip);p.addMusicSource(tune);try p.appendExcerpt(clip,from:0,to:10)
    let id=try p.addMusic(tune,at:2);try p.slip(id,to:5)
    let m=p.marks([tune.path:f])
    check(m.count>12 && m.allSatisfy{$0>=2 && $0<=10} && m.allSatisfy{t in f.beats.contains{same($0,t-2+5,0.001)}},"kreski na osi \(m)")
    let own=Project.marks(p.visible(p.layers[0])!.1,f)
    check(own.contains{$0.strong} && own.contains{!$0.strong} && own.count==m.count && p.marks([:]).isEmpty,"początki taktów")
    // Twice as fast music has its beats twice as dense.
    _=try p.setTempo(id,.ramp(2,2));let fast=p.marks([tune.path:f])
    check(same((fast[5]-fast[4])*2,m[5]-m[4],0.03),"kreski przy innej prędkości")
    print("OK • kreski uderzeń: miejsce, takty, inny fragment i prędkość")
}
