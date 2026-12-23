import Foundation
import AVFoundation
import Vision

@MainActor private final class Desk:AssistantHost {
    var project:Project,shared=Set<String>(),got:Proposal?,framesAllowed=false
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    init(_ p:Project){project=p}
    func reach() throws->Reach {Reach(project,nil,shared:shared)}
    func receive(_ p:Proposal) throws {got=p}
    func log(_ t:String){}
}
@MainActor func testChoice(_ dir:URL) async throws {
    // One film: a second each of crisp, blurred, shaking and dark picture.
    let w=640,h=360,big=w+64
    var seed:UInt64=7
    func dice()->Double {seed=seed &* 6364136223846793005 &+ 1442695040888963407;return Double(seed>>40)/Double(1<<24)}
    var tiles=[Double](repeating:0,count:big*h)
    let cells=(0..<(big/8+1)*(h/8+1)).map{_ in 0.25+0.5*dice()}
    for y in 0..<h {for x in 0..<big {tiles[y*big+x]=cells[y/8*(big/8+1)+x/8]}}
    var soft=tiles
    for _ in 0..<3 {
        var a=soft
        for y in 0..<h {for x in 0..<big {var s=0.0;for d in -4...4 {s+=soft[y*big+min(big-1,max(0,x+d))]};a[y*big+x]=s/9}}
        for y in 0..<h {for x in 0..<big {var s=0.0;for d in -4...4 {s+=a[min(h-1,max(0,y+d))*big+x]};soft[y*big+x]=s/9}}
    }
    let jump=(0..<120).map{_ in Int(dice()*24)}
    var frame=0
    let mixed=dir.appendingPathComponent("tajna-nazwa.mov"),pan=dir.appendingPathComponent("panorama.mov"),tall=dir.appendingPathComponent("obrocony.mov"),hidden=dir.appendingPathComponent("niezaznaczony.mov")
    try await Lab.film(mixed,times:Lab.even(120,2000,60000),end:time(4),size:(w,h),hz:{$0<2 ? 440:0},color:{i in frame=i;return (0,0,0)},pixel:{x,y in
        let v=frame<30 ? tiles[y*big+x+12]:(frame<60 ? soft[y*big+x+12]:(frame<90 ? tiles[y*big+x+jump[frame]]:tiles[y*big+x+12]*0.12));return (v,v,v)})
    try await Lab.film(pan,times:Lab.even(60,2000,60000),end:time(2),size:(w,h),color:{i in frame=i;return (0,0,0)},pixel:{x,y in let v=tiles[y*big+x+frame];return (v,v,v)})
    // Stored on its side: the bright object is at the top of the upright picture.
    try await Lab.film(tall,times:Lab.even(30,2000,60000),end:time(1),size:(w,h),transform:CGAffineTransform(a:0,b:1,c:-1,d:0,tx:360,ty:0),color:{_ in (0,0,0)},pixel:{x,y in hypot(Double(x-120),Double(y-180))<50 ? (0.95,0.75,0.1):(0.35,0.37,0.38)})
    try await Lab.film(hidden,times:Lab.even(30,2000,60000),end:time(1),color:{_ in (0.5,0.5,0.5)})
    let all=try await Survey.read(Movie.probe(mixed));check(all.count==4,"cztery fragmenty")
    let t=all.map{String(format:"%.0f ostrość %.2f drgania %.2f jasność %.2f dźwięk %.0f",$0.score,$0.sharp,$0.shake,$0.light,$0.sound)}
    check(all[0].sharp>all[1].sharp*2.5 && all[2].shake>1 && all[0].shake<0.2 && all[3].light<0.15 && all[0].light>0.35,"pomiary \(t)")
    check(all[0].score>85 && all[1...3].allSatisfy{$0.score<all[0].score-15},"ocena \(t)")
    check(all[0].sound > -20 && all[3].sound < -50,"dźwięk \(t)")
    let moving=try await Survey.read(Movie.probe(pan))
    // One pixel a frame, thirty frames a second.
    check(moving.allSatisfy{$0.shake<0.3 && same($0.pan,100*30/Double(w),1)},"równy ruch kamery to nie drgania \(moving)")
    let side=try await Survey.read(Movie.probe(tall));let mid=side[0].middle ?? .zero
    check(mid.y<0.35 && abs(mid.x-0.5)<0.2,"środek w obróconym filmie \(mid)")
    // Words come only from the fixed list, are known to the system and need enough certainty.
    let known=Set(try VNClassifyImageRequest().supportedIdentifiers()),odd=Content.words.map{$0.0}.filter{!known.contains($0)}
    check(odd.isEmpty && Set(Content.words.map{$0.1}).count==Content.words.count,"nieznane słowa \(odd)")
    check(Content.pick(["bicycle":0.88,"grass":0.99,"road":0.24,"adult":0.9,"car":0.01])==["trawa","rower"] && Content.pick([:]).isEmpty,"wybór słów")
    let turns=Content.changes([(0,["las","droga"]),(1,["droga","las"]),(2,["rower"]),(3,["rower"]),(4,[])])
    check(turns.map{$0.0}==[0,2,4] && turns[1].1==["rower"],"zmiany treści \(turns)")
    check(all.allSatisfy{t in t.words.allSatisfy{w in Content.words.contains{$0.1==w}}},"słowa spoza listy \(all.map{$0.words})")
    print("OK • przegląd: ostrość, drgania, panorama, jasność, dźwięk, obrócony film")
    print("Fragmenty: "+t.joined(separator:" | "))

    var p=Project();for u in [mixed,pan,tall,hidden] {p.addSource(try await Movie.probe(u))}
    let desk=Desk(p),s=Assistant(host:desk)
    var replies=""
    func ask(_ n:String,_ d:[String:Any]=[:],version:Bool=true) async throws->[String:Any] {
        let r=await s.call(n,version ? d.merging(["wersja":try desk.reach().revision]){a,_ in a}:d),t=((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""
        replies+=t
        if r["isError"] as? Bool==true {throw Failure.message(t)}
        return (try? JSONSerialization.jsonObject(with:Data(t.utf8)) as? [String:Any]) ?? r
    }
    check(await fails{_=try await ask("odczytaj_biblioteke",version:false)},"nic nie zaznaczono")
    let before=try desk.reach().revision
    desk.shared=[mixed.path,pan.path,tall.path]
    check(try desk.reach().revision != before,"zaznaczenie zmienia wersję")
    var r=try await ask("odczytaj_biblioteke",version:false)
    let films=r["filmy"] as! [[String:Any]]
    check(films.map{$0["film"] as! String}==["F1","F2","F3"] && films[2]["wymiary"] as! [Int]==[360,640] && films[0]["dzwiek"] as! Bool,"lista filmów \(films)")
    r=try await ask("zmierz_filmy")
    check((r["w_toku"] as! [String]).isEmpty && (r["filmy"] as! [[String:Any]]).count==3 && ((r["filmy"] as! [[String:Any]])[0]["fragmenty"] as! [[Any]]).allSatisfy{$0.count==(r["kolumny"] as! [String]).count},"pomiar filmów")
    check(await fails{_=try await ask("zmierz_filmy",["filmy":["F4"]])},"film niezaznaczony")
    check(await fails{_=try await ask("pokaz_klatki_filmu",["film":"F1","czasy":[1]])},"klatki bez zgody")
    desk.framesAllowed=true
    let shots=await s.call("pokaz_klatki_filmu",["wersja":try desk.reach().revision,"film":"F1","czasy":[0.5,3.9]])
    check((shots["content"] as! [[String:Any]]).filter{$0["type"] as! String=="image"}.count==2,"klatki filmu")
    check(await fails{_=try await ask("pokaz_klatki_filmu",["film":"F4","czasy":[0.5]])},"klatki filmu niezaznaczonego")
    check(await fails{_=try await ask("pokaz_klatki_filmu",["film":"F1","czasy":[9]])},"klatki poza zgodą")

    // A phone draft from an empty timeline.
    let draft:[[String:Any]]=[["typ":"dodaj","film":"F2","od":0,"do":1.5],["typ":"format","format":"9:16"],["typ":"dodaj","film":"F1","od":0,"do":1,"kadr":["srodek_x":0.2]],["typ":"dodaj","film":"F3","od":0,"do":1]]
    r=try await ask("zaproponuj_zmiany",["tytul":"Szkic","uzasadnienie":"Ostre i spokojne","zmiany":draft])
    let q=desk.got!
    check(desk.project==p && q.base==p && q.result.format == .tall && q.result.clips.map{$0.path}==[pan.path,mixed.path,tall.path] && same(q.result.length,3.5),"szkic czeka na zgodę")
    let seen=q.result.clips[1].framing(.tall).seen(CGSize(width:w,height:h),Format.tall.size)
    check(same(seen.midX,0.2,0.005) && q.result.clips[0].framing(.tall)==Framing(),"kadr na wskazanym miejscu \(seen)")
    check(q.lines==["Format 16:9 → 9:16","Film F2 • dodanie 00:00.000–00:01.500 (1.5 s)","Film F1 • dodanie 00:00.000–00:01.000 (1.0 s)","Film F3 • dodanie 00:00.000–00:01.000 (1.0 s)"] && q.shown[2].hasPrefix("tajna-nazwa.mov • dodanie"),"opis \(q.lines) \(q.shown)")
    let movie=try await Movie.make(q.result);check(movie.video.renderSize==Format.tall.size,"podgląd szkicu")
    // On the montage: the assistant sees the frame and moves it, adding goes to the end.
    desk.project=q.result
    r=try await ask("odczytaj_montaz",version:false)
    let part=((r["elementy"] as! [[String:Any]])[1]["kadr"] as! [String:Any])["widoczna_czesc"] as! [String:Any]
    check(r["format"] as! String=="9:16" && same((part["szerokosc"] as! NSNumber).doubleValue,0.316,0.002),"odczyt kadru \(part)")
    _=try await ask("zaproponuj_zmiany",["tytul":"Kadr","uzasadnienie":"","zmiany":[["typ":"kadr","element":"1","kadr":["srodek_x":0.8,"powiekszenie":1.5]],["typ":"dodaj","film":"F1","od":2,"do":3]]])
    check(desk.got!.lines==["Ujęcie 1 • nowy kadr 9:16","Film F1 • dodanie 00:02.000–00:03.000 (1.0 s)"] && desk.got!.result.clips.count==4 && desk.got!.result.clips[0].framing(.tall).zoom==1.5 && desk.got!.result.clips[0].framing(.wide)==Framing(),"kadr na osi \(desk.got!.lines)")
    for wrong in [["typ":"dodaj","film":"F4","od":0,"do":1],["typ":"dodaj","film":"F1","od":3,"do":5],["typ":"dodaj","film":"F1","od":1,"do":1.1],["typ":"dodaj","element":"1","od":0,"do":1],["typ":"format","format":"3:2"],["typ":"format"],["typ":"kadr","element":"1","kadr":["srodek_x":2]],["typ":"kadr","element":"1","kadr":[String:Any]()],["typ":"kolor","korekcja":["ekspozycja":1]]] as [[String:Any]] {
        check(await fails{_=try await ask("zaproponuj_zmiany",["tytul":"x","uzasadnienie":"","zmiany":[wrong]])},"przyjęto \(wrong)")
    }
    check(!["tajna","panorama","obrocony","niezaznaczony",".mov",dir.path].contains{replies.contains($0)},"nazwa pliku w odpowiedzi")
    print("OK • asystent widzi tylko zaznaczone filmy, bez nazw, i składa szkic na telefon")
}
