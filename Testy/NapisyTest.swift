import Foundation
import AVFoundation
import CoreImage

@MainActor private final class Desk:AssistantHost {
    var project:Project,range:Range<Double>?,framesAllowed=true,got:Proposal?
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    init(_ p:Project){project=p}
    func reach() throws->Reach {Reach(project,range)}
    func receive(_ p:Proposal) throws {got=p}
    func log(_ t:String){}
}
private func near(_ a:RGB,_ b:RGB,_ e:Double=0.03)->Bool {abs(a.0-b.0)<e && abs(a.1-b.1)<e && abs(a.2-b.2)<e}
private func text(_ r:[String:Any])->String {((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""}
private let deep:RGB=(0.1,0.2,0.3),warm:RGB=(0.7,0.4,0.2)
// Bright pixels of a finished frame: how many, and their edges from the top left corner in parts of the frame.
private func bright(_ m:Movie,_ t:Double)throws->(n:Int,box:CGRect) {
    let g=AVAssetImageGenerator(asset:m.asset);g.videoComposition=m.video;g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
    let i=try g.copyCGImage(at:time(t),actualTime:nil),w=i.width,h=i.height;var d=[UInt8](repeating:0,count:w*h*4)
    CGContext(data:&d,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:i.colorSpace!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i,in:CGRect(x:0,y:0,width:w,height:h))
    var n=0,a=w,b=0,c=h,e=0
    for y in 0..<h {for x in 0..<w where d[(y*w+x)*4]>235 && d[(y*w+x)*4+1]>200 {n+=1;a=min(a,x);b=max(b,x);c=min(c,y);e=max(e,y)}}
    return (n,n==0 ? .zero:CGRect(x:Double(a)/Double(w),y:Double(c)/Double(h),width:Double(b-a)/Double(w),height:Double(e-c)/Double(h)))
}
@MainActor func testTitles(_ dir:URL) async throws {
    let u=dir.appendingPathComponent("a.mov"),v=dir.appendingPathComponent("b.mov")
    try await Lab.film(u,times:Lab.even(180,2000,60000),end:time(6),hz:{_ in 500},color:{_ in deep});try await Lab.film(v,times:Lab.even(180,2000,60000),end:time(6),hz:{_ in 2000},color:{_ in warm})
    var p=Project();for x in [u,v] {p.addSource(try await Movie.probe(x))}
    try p.appendExcerpt(p.library[0],from:1,to:4);try p.appendExcerpt(p.library[1],from:1,to:4)
    try await testLook(p);try await testPins(dir,p);try await testJoins(p);try await testTitleProposals(p)
}
@MainActor private func testLook(_ base:Project) async throws {
    var p=base
    p.titles=[Title(text:"Zażółć gęślą jaźń",pin:p.pin(0.5)!,length:2)]
    let m=try await Movie.make(p),before=try bright(m,0.4),on=try bright(m,1.5),after=try bright(m,2.6)
    check(before.n==0 && after.n==0 && on.n>2000 && abs(on.box.midX-0.5)<0.01 && on.box.maxY<0.93 && on.box.minY>0.8,"napis \(before.n) \(on) \(after.n)")
    check(try bright(m,0.5).n<on.n && near(try Lab.look(m,1.5,x:0.5,y:0.3),try Lab.look(m,0.2,x:0.5,y:0.3)),"narastanie i obraz obok")
    // Every place, look and format stays inside the frame. Long words and many lines shrink.
    for f in Format.allCases {for l in Title.Look.allCases {for a in Title.Place.allCases {for (s,z) in [("Krótki",2.0),("Konstantynopolitańczykowianeczka nad jeziorem 🚵",2),(String(repeating:"Bardzo długi napis o jeździe przez las. ",count:7),1)] {
        let (_,r,_)=TitleArt.layout(Title(text:s,pin:Pin(clip:UUID(),src:0),look:l,place:a,size:z),f.size)
        check(CGRect(origin:.zero,size:f.size).insetBy(dx:f.size.width*0.05,dy:f.size.height*0.05).contains(r),"napis poza kadrem \(f) \(l) \(a) \(r)")
    }}}}
    // Changing a title needs no new montage, only the table.
    var q=p;q.titles[0].place = .top;q.titles[0].look = .box;check(q.sameCuts(p),"napis nie przebudowuje montażu");m.grades.set(q)
    let top=try bright(m,1.5),edge=try Lab.look(m,1.5,x:top.box.minX-0.006,y:top.box.midY);check(top.box.maxY<0.2 && edge.0<0.06,"góra i tło \(top) \(edge)")
    // Preview, processor and 4K export agree.
    let cpu=try bright(try await Movie.make(p,cpu:true),1.5);check(abs(cpu.n-on.n)<on.n/20,"procesor \(cpu.n) \(on.n)")
    p.format = .tall;let phone=try bright(try await Movie.make(p),1.5);check(phone.box.maxY<0.81 && phone.box.width<0.82,"telefon \(phone)")
    // The exported file has the title too, also in ten bits.
    p.format = .wide;p.clips[1].join=Join(kind:.dissolve,length:1);let out=FileManager.default.temporaryDirectory.appendingPathComponent("napis-\(UUID()).mov");defer {try? FileManager.default.removeItem(at:out)}
    var d=Delivery(.own);d.codec = .hevc;d.deep = true;try await (try await Movie.make(p)).export(out,protecting:[],as:d)
    var e=Project();let film=try await Movie.probe(out);e.addSource(film);try e.appendExcerpt(film,from:0,to:film.end);let seen=try bright(try await Movie.make(e),1.5)
    check(abs(seen.n-on.n)<on.n/10 && abs(seen.box.midY-on.box.midY)<0.01,"napis w pliku \(seen) \(on)")
    print("OK • napisy: miejsca, style, polskie znaki i długie słowa w kadrze, zmiana bez przebudowy, obie karty")
}
@MainActor private func testPins(_ dir:URL,_ base:Project) async throws {
    var p=base
    p.titles=[Title(text:"A",pin:p.pin(2)!,length:2),Title(text:"B",pin:p.pin(4)!,length:1)];p.marks=[Marker(name:"skok",pin:p.pin(2.5)!)]
    func at(_ x:Project)->[Double?] {x.titles.map{x.shown($0)?.from}+x.marks.map{x.moment($0.pin)}}
    func one(_ a:Double?,_ b:Double?)->Bool {
        guard let a,let b else {return a==nil && b==nil}
        return abs(a-b)<0.002
    }
    func like(_ a:[Double?],_ b:[Double?])->Bool {a.count==b.count && zip(a,b).allSatisfy{one($0.0,$0.1)}}
    check(like(at(p),[2,4,2.5]),"początek \(at(p))")
    var x=p;try x.cut(0,1,.split);check(like(at(x),[2,4,2.5]) && x.titles[0].pin.clip==x.clips[1].id,"podział \(at(x))")
    x.removeClip(1);check(x.titles.count==1 && x.marks.isEmpty && like(at(x),[2]),"usunięcie zabiera swoje \(at(x))")
    x=p;try x.cut(0,1,.first);check(like(at(x),[1,3,1.5]),"początek ucięty \(at(x))")
    x=p;try x.cut(0,2.2,.last);check(like(at(x),[2,3.2,nil]),"koniec ucięty \(at(x))")
    x=p;try x.cut(0,2.5,.first);check(like(at(x),[0,1.5,0]) && same(x.shown(x.titles[0])!.to,1.5,0.002),"napis ucięty od początku \(at(x))")
    x=p;try x.setSpeed(0,2,2);check(like(at(x),[1,2.5,1.25]),"prędkość \(at(x))");x=p;try x.setSpeed(0,1,2);check(abs(at(x)[2]!-x.clips[0].moment(of:x.clips[0].start+2.5))<0.002,"rampa")
    x=p;x.move(1,to:0);check(like(at(x),[5,1,5.5]),"przestawienie \(at(x))")
    // Edits by hand.
    x=p;x.moveTitle(p.titles[0].id,to:3.5);check(like(at(x),[3.5,4,2.5]) && x.titles[0].pin.clip==x.clips[1].id && x.titles[0].length==2,"przesunięcie napisu")
    x=p;x.trimTitle(p.titles[0].id,.start,to:2.6);check(same(x.shown(x.titles[0])!.from,2.6,0.002) && same(x.shown(x.titles[0])!.to,4,0.002),"początek napisu");x.trimTitle(p.titles[0].id,.end,to:3);check(same(x.titles[0].length,0.4,0.002),"koniec napisu")
    x.trimTitle(p.titles[0].id,.end,to:0);check(same(x.titles[0].length,0.2,0.002),"najkrótszy napis");let late=try x.addTitle("Koniec",at:6);check(same(x.shown(x.titles.first{$0.id==late}!)!.from,5.8,0.002),"napis na końcu")
    x=p;x.toggleMark(1);check(x.marks.count==2 && x.marks[1].name=="Znacznik 2","znacznik");x.toggleMark(1.01);check(x.marks==p.marks,"znacznik włącz i wyłącz")
    x=base;check(x.addSubtitles([(1,2,"a"),(5.5,9,"b"),(20,21,"c")])==1 && x.titles.count==2 && same(x.shown(x.titles[1])!.to,6),"napisy z pliku na osi")
    // Saving and older versions.
    p.clips[1].join=Join();let f=dir.appendingPathComponent("n.lumora");try p.save(f);let back=try Project.open(f)
    check(back.version==9 && back.titles==p.titles && back.marks==p.marks && back.clips==p.clips,"zapis")
    var bad=p;bad.titles[0].length=0;check(await fails{try bad.validate()},"zły napis");bad=p;bad.clips[1].join!.length=9;check(await fails{try bad.validate()},"złe przejście")
    check(base.stamped.version<9 && !p.sameCuts(base),"wersja")
    // SRT.
    let srt="\u{feff}1\r\n00:00:01,500 --> 00:00:02,000\r\n<i>Zażółć</i>\r\ngęślą\r\n\r\n2\r\n00:01:00.000 --> 00:01:02.250 X1:0\r\n{\\an8}Drugi\r\n\r\nśmieci\r\n3\r\n00:00:05,000 --> 00:00:04,000\r\nzły"
    let all=Subtitles.read(srt);check(all.count==2 && all[0].text=="Zażółć\ngęślą" && all[0].from==1.5 && all[1].to==62.25 && all[1].text=="Drugi","SRT \(all)")
    let old=dir.appendingPathComponent("stare.srt");try "1\n00:00:01,000 --> 00:00:02,000\nŻółw\n".data(using:.windowsCP1250)!.write(to:old);check(try Subtitles.open(old)[0].text=="Żółw","stare kodowanie")
    check(await fails{_=try Subtitles.open(u8(dir))},"pusty plik")
    print("OK • napisy i znaczniki idą za obrazem przy cięciu, prędkości i przestawianiu, zapis, SRT")
}
private func u8(_ d:URL)->URL {let f=d.appendingPathComponent("pusty.srt");try? Data("nic".utf8).write(to:f);return f}
@MainActor private func testJoins(_ base:Project) async throws {
    var p=base;let plain=try await Movie.make(p),a=try Lab.look(plain,1),b=try Lab.look(plain,5)
    p.clips[1].join=Join(kind:.dissolve,length:1)
    let m=try await Movie.make(p);check(same(m.asset.duration.seconds,6,0.001),"długość bez zmian")
    func mix(_ k:Double)->RGB {(a.0*(1-k)+b.0*k,a.1*(1-k)+b.1*k,a.2*(1-k)+b.2*k)}
    for (t,k) in [(2.4,0.0),(2.75,0.25),(3.0,0.5),(3.25,0.75),(3.6,1)] {check(near(try Lab.look(m,t),mix(k)),"przenikanie \(t): \(try Lab.look(m,t)) zamiast \(mix(k))")}
    // Only the transition decodes two pictures.
    let steps=m.video.instructions as! [Step];check(steps.map{$0.requiredSourceTrackIDs!.count}==[1,2,1],"dekodowanie \(steps.map{$0.requiredSourceTrackIDs!.count})")
    // Sound crosses over without a hole and without a jump.
    let s=try await Lab.hear(m),one=Lab.level(s,1,2),other=Lab.level(s,4,5),mid=Lab.level(s,2.95,3.05);check(mid>one*0.8 && mid<one*1.25 && same(one,other,one*0.1),"dźwięk w przejściu \(one) \(mid) \(other)")
    check(same(Lab.pitch(s,2.0,2.4),500,20) && same(Lab.pitch(s,3.6,4.0),2000,40),"dźwięk po bokach")
    // Clips used whole have no spare material: the edge frame stands, nothing turns black.
    var q=Project();for x in p.library {q.addSource(x);try q.appendExcerpt(x,from:x.start,to:x.end)};q.clips[1].join=Join(kind:.dissolve,length:1)
    let whole=try await Movie.make(q);for (t,k) in [(5.75,0.25),(6.25,0.75)] {check(near(try Lab.look(whole,t),mix(k)),"bez zapasu \(t) \(try Lab.look(whole,t))")}
    // Through black and white.
    for (kind,c) in [(Join.Kind.black,0.0),(.white,1.0)] {
        p.clips[1].join=Join(kind:kind,length:1);let x=try await Movie.make(p)
        func half(_ v:RGB)->RGB {((v.0+c)/2,(v.1+c)/2,(v.2+c)/2)}
        let expected:[(Double,RGB,Double)]=[(3,(c,c,c),0.06),(2.75,half(a),0.03),(3.25,half(b),0.03),(3.6,b,0.03)]
        for (t,v,e) in expected {let seen=try Lab.look(x,t);check(near(seen,v,e),"przez \(kind) \(t): \(seen) zamiast \(v)")}
    }
    let dip=try await Lab.hear(try await Movie.make(p));check(Lab.level(dip,2.98,3.02)<one*0.15,"cisza w środku")
    // Short clips, ramps and both sides at once. A panel over the transition covers it.
    q=p;q.clips[0].speedEnd=2;try q.appendExcerpt(q.library[0],from:0,to:0.3);q.clips[1].join=Join(kind:.dissolve,length:3);q.clips[2].join=Join(kind:.dissolve,length:3)
    check(q.joint(1)!.length==min(q.clips[0].length,q.clips[1].length) && same(q.joint(2)!.length,0.3),"skrócone przejścia");let r=try await Movie.make(q)
    for t in stride(from:0.05,to:r.asset.duration.seconds-0.05,by:0.2) {let c=try Lab.look(r,t);check(c.0>0.05 && c.2>0.1,"czarna klatka \(t) \(c)")}
    q=p;q.clips[1].join=Join(kind:.dissolve,length:1);try q.addOverlay(q.library[0],from:0,to:1,at:2.6);check(near(try Lab.look(try await Movie.make(q),3),a),"przebitka nad przejściem")
    check(near(try Lab.look(try await Movie.make(q.calm),2.7),a) && q.calm.clips[1].join==nil,"pomiary bez przejść")
    var cut=p;try cut.cut(1,4,.split);check(cut.clips[1].join != nil && cut.clips[2].join==nil,"podział zostawia przejście");cut=p;try cut.cut(1,4,.first);check(cut.clips[1].join != nil,"ucięty początek");cut=p;try cut.trim(1,.start,by:0.5);check(cut.clips[1].join != nil,"krawędź")
    let gpu=try Lab.look(m,2.8),soft=try Lab.look(try await Movie.make({var n=p;n.clips[1].join=Join(kind:.dissolve,length:1);return n}(),cpu:true),2.8);check(near(gpu,soft,0.012),"procesor \(gpu) \(soft)")
    print("OK • przejścia: obraz i dźwięk, brak zapasu, czerń i biel, krótkie ujęcia, stała długość filmu")
}
@MainActor private func testTitleProposals(_ base:Project) async throws {
    let w=Desk(base),a=Assistant(host:w)
    func ask(_ l:[[String:Any]]) async->[String:Any] {w.got=nil;return await a.call("zaproponuj_zmiany",["wersja":Reach(w.project,w.range).revision,"tytul":"x","uzasadnienie":"y","zmiany":l])}
    var r=await ask([["typ":"napis","element":"1","tekst":"Kielce, maj","od":0.5,"do":2.5,"miejsce":"gora","styl":"duzy","kolor_napisu":"zloty"],["typ":"przejscie","element":"2","rodzaj":"przenikanie","dlugosc":0.6],["typ":"znacznik","element":"2","od":1,"nazwa":"skok"]])
    guard let q=w.got else {check(false,"odmowa "+text(r));return}
    let t=q.result.titles[0];check(t.text=="Kielce, maj" && t.gold && t.look == .big && t.place == .top && same(q.result.shown(t)!.from,0.5) && same(t.length,2) && q.result.clips[1].join==Join(kind:.dissolve,length:0.6) && same(q.result.moment(q.result.marks[0].pin)!,4),"propozycja \(t)")
    check(q.lines==["Ujęcie 1 • napis „Kielce, maj”, 00:00.500–00:02.500","Ujęcie 2 • przejście: przenikanie 0,6 s","Ujęcie 2 • znacznik „skok” w 00:01"],"opis \(q.lines)")
    w.project=q.result
    let read=(try JSONSerialization.jsonObject(with:Data(text(await a.call("odczytaj_montaz",[:])).utf8))) as! [String:Any]
    let n=(read["napisy"] as? [[String:Any]])?.first,z=(read["znaczniki"] as? [[String:Any]])?.first,e=(read["elementy"] as! [[String:Any]])[1]
    check(n?["napis"] as? String=="N1" && n?["tekst"] as? String=="Kielce, maj" && n?["do_s"] as? Double==2.5 && z?["na_osi_s"] as? Double==4 && (e["przejscie"] as? [String:Any])?["rodzaj"] as? String=="przenikanie","odczyt \(read)")
    r=await ask([["typ":"napis","napis":"N1","tekst":"Kielce"],["typ":"przejscie","element":"2","rodzaj":"brak"]])
    check(w.got?.result.titles[0].text=="Kielce" && w.got?.result.titles[0].look == .big && w.got?.result.clips[1].join==nil,"zmiana napisu "+text(r))
    r=await ask([["typ":"usun_napis","napis":"N1"]]);check(w.got?.result.titles.isEmpty==true,"usunięcie "+text(r))
    // One clip's frames never show the neighbour, material behind the cut or a title. The finished picture does, when both clips are in the range.
    w.project=base;w.project.clips[1].join=Join(kind:.dissolve,length:1);w.project.titles=[Title(text:"Tajne",pin:w.project.pin(2)!,length:3)]
    func frame(_ more:[String:Any]) async throws->(RGB,Int) {
        let r=await a.call("pokaz_klatki",["wersja":Reach(w.project,w.range).revision,"element":"1","czasy":[2.8]].merging(more){$1}),all=r["content"] as! [[String:Any]]
        guard all.count>1,let raw=Data(base64Encoded:all[1]["data"] as? String ?? ""),let i=CGImageSourceCreateWithData(raw as CFData,nil).flatMap({CGImageSourceCreateImageAtIndex($0,0,nil)}) else {check(false,"brak klatki "+text(r));return ((0,0,0),0)}
        let W=i.width,H=i.height;var d=[UInt8](repeating:0,count:W*H*4)
        CGContext(data:&d,width:W,height:H,bitsPerComponent:8,bytesPerRow:W*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i,in:CGRect(x:0,y:0,width:W,height:H))
        let k=(H/4*W+W/2)*4,white=stride(from:0,to:d.count,by:4).filter{d[$0]>220 && d[$0+1]>200}.count
        return ((Double(d[k])/255,Double(d[k+1])/255,Double(d[k+2])/255),white)
    }
    let alone=try await frame([:]),full=try await frame(["zlozona":true]);w.range=0..<3;let edge=try await frame(["zlozona":true]);w.range=nil
    check(alone.0.0<0.2 && alone.1==0 && full.0.0>0.22 && full.1>50 && edge.0.0<0.2 && edge.1>50,"klatki asystenta \(alone) \(full) \(edge)")
    // A cut in the same proposal carries the title with its picture.
    w.project=base;r=await ask([["typ":"napis","element":"1","tekst":"Tu","od":2,"do":2.8],["typ":"usun_fragment","element":"1","od":0.5,"do":1.5]]);check(w.got.map{same($0.result.shown($0.result.titles[0])!.from,1,0.002)}==true,"cięcie i napis "+text(r))
    func refused(_ l:[String:Any],_ s:String) async {let r=await ask([l]);check(w.got==nil && text(r).contains(s),"nie odmówiono "+text(r))}
    await refused(["typ":"przejscie","element":"1","rodzaj":"czern"],"pierwsze")
    await refused(["typ":"napis","element":"1","tekst":"x","od":2.9,"do":9],"musi leżeć");await refused(["typ":"napis","element":"1","tekst":"  ","od":0,"do":1],"tekst")
    await refused(["typ":"usun_napis","napis":"N4"],"Nie ma napisu");await refused(["typ":"przejscie","element":"2","rodzaj":"gwiazdki"],"rodzaj")
    w.range=0..<1;await refused(["typ":"przejscie","element":"2","rodzaj":"czern"],"zakresie")
    print("OK • napisy, przejścia i znaczniki od asystenta, odczyt, odmowy")
}
