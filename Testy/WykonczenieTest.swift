import Foundation
import AVFoundation
import CoreImage
import simd

private func v(_ c:RGB)->SIMD3<Double> {SIMD3(c.0,c.1,c.2)}
private func far(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->Double {simd_abs(a-b).max()}
// Average and spread of a small square, and its raw values.
private func patch(_ m:Movie?,_ a:AVAsset,_ t:Double,_ x:Double=0.5,_ y:Double=0.5,side n:Int=80) throws->(mean:Double,spread:Double,raw:[Double]) {
    let g=AVAssetImageGenerator(asset:a);g.videoComposition=m?.video;g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
    let i=try g.copyCGImage(at:time(t),actualTime:nil)
    let c=i.cropping(to:CGRect(x:Int(x*Double(i.width))-n/2,y:Int(y*Double(i.height))-n/2,width:n,height:n))!
    var p=[UInt8](repeating:0,count:n*n*4)
    let ctx=CGContext(data:&p,width:n,height:n,bitsPerComponent:8,bytesPerRow:n*4,space:i.colorSpace!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(c,in:CGRect(x:0,y:0,width:n,height:n))
    let raw=(0..<n*n).map{Double(p[4*$0+1])/255},mean=raw.reduce(0,+)/Double(raw.count)
    return (mean,(raw.reduce(0){$0+($1-mean)*($1-mean)}/Double(raw.count)).squareRoot(),raw)
}
@MainActor private final class Desk:AssistantHost {
    var project:Project,got:Proposal?,luts=LutShelf()
    init(_ p:Project){project=p}
    var framesAllowed:Bool {true}
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    func reach() throws->Reach {Reach(project,nil)}
    func receive(_ p:Proposal) throws {got=p}
    func log(_ text:String) {}
}
@MainActor func testFinish(_ dir:URL) async throws {
    let c=try testBlend();try await testKept(c,dir)
    let q=try await testVignette(dir);try await testGrain(q,dir);try await testChange(q,dir);try await testLuts(q,dir)
}
// Not optimised: the optimiser needs minutes for test code this long, and nothing here measures its own speed.
@MainActor @_optimize(none) private func testBlend() throws->Clip {
    // Blending of two looks.
    var a=Grade(),b=Grade()
    a.exposure = -1;b.exposure=1;b.saturation = -0.6;b.lift=Wheel(x:0.4,y:-0.2,level:0.3);a.master=[Dot(x:0,y:0),Dot(x:0.3,y:0.2),Dot(x:1,y:1)];b.red=[Dot(x:0,y:0.1),Dot(x:0.6,y:0.7),Dot(x:1,y:0.9)]
    b.bands=Bands.set([],5){$0.light = -0.5}
    var one=Mask.fresh(.oval);one.angle=170;one.grade.exposure=1;var two=one;two.x=0.9;two.angle = -170;two.grade.exposure=0
    a.masks=[one];b.masks=[two]
    check(Grade.mix(a,b,0)==a && Grade.mix(a,b,1)==b,"krańce")
    let half=Grade.mix(a,b,0.5)
    check(same(half.exposure,0) && same(half.saturation,-0.3) && same(half.lift.x,0.2) && same(half.bands[5].light,-0.25) && half.valid,"połowa")
    check(same(half.masks[0].x,(one.x+0.9)/2) && abs(half.masks[0].angle)>179 && same(half.masks[0].grade.exposure,0.5),"maska w połowie, krótszy obrót \(half.masks[0].angle)")
    for t in stride(from:0.1,to:1,by:0.2) {
        let m=Grade.mix(a,b,t)
        for k in 0...20 {
            let x=Double(k)/20
            check(abs(Curve(m.master)(x)-(Curve(a.master)(x)*(1-t)+x*t))<0.02 && abs(Curve(m.red)(x)-(x*(1-t)+Curve(b.red)(x)*t))<0.02,"krzywa \(t) \(x)")
        }
    }
    // A cut keeps the look on both sides, also after more cuts.
    var c=Clip(path:"/x",start:0,end:8);c.speed=1;c.speedEnd=3;c.grade=a;c.gradeEnd=b
    let l=c.part(0.7,3.1),again=l.part(0.5,1.9)
    for t in [0.0,0.4,1.1,1.4] {
        let p=again.look(at:t),q=c.look(at:1.2+t)
        check(Grade.numbers.allSatisfy{abs(p[keyPath:$0]-q[keyPath:$0])<1e-9} && abs(p.masks[0].x-q.masks[0].x)<1e-9,"podział \(t)")
        for k in 0...10 {check(abs(Curve(p.master)(Double(k)/10)-Curve(q.master)(Double(k)/10))<0.01,"krzywa po podziale")}
    }
    // Changes made at one end that belong to the whole clip.
    var three=a;three.masks=[Mask.fresh(.gradient),one]
    var less=three;less.masks.remove(at:0);check(three.following(less,was:three).masks==[one],"usunięta pierwsza maska")
    var more=a;more.masks.append(Mask.fresh(.gradient));let f=b.following(more,was:a);check(f.matches(more) && f.masks[0]==two,"dodana maska")
    var flip=a;flip.masks[0].invert.toggle();check(b.following(flip,was:a).matches(flip),"odwrócona maska")
    print("OK • kolor w czasie: środek, krzywe, maski, podział, oba końce")
    return c
}
@MainActor @_optimize(none) private func testKept(_ c:Clip,_ dir:URL) async throws {
    let a=c.grade,b=c.gradeEnd!

    // File.
    var p=Project();p.clips=[c]
    let file=dir.appendingPathComponent("kolor.lumora");try p.save(file)
    let text=String(decoding:try Data(contentsOf:file),as:UTF8.self),back=try Project.open(file)
    check(back.clips[0].grade==a && back.clips[0].gradeEnd==b && back.version==8,"zapis \(back.version)")
    for key in ["\"vignette\"","\"grain\"","\"gradeEnd\""] {check(text.contains(key),"pole \(key)")}
    // Projects from before.
    func strip(_ x:Any)->Any {
        if let d=x as? [String:Any] {return d.filter{!["vignette","vignetteSize","grain","grainSize","gradeEnd"].contains($0.key)}.mapValues(strip)}
        return (x as? [Any])?.map(strip) ?? x
    }
    var old=strip(try JSONSerialization.jsonObject(with:Data(text.utf8))) as! [String:Any];old["version"]=7
    let before=dir.appendingPathComponent("stary.lumora");try JSONSerialization.data(withJSONObject:old).write(to:before)
    let was=try Project.open(before);check(was.clips[0].grade==a && was.clips[0].gradeEnd==nil,"stary projekt")
    var plain=Project();plain.clips=[Clip(path:"/x",start:0,end:2)];try plain.save(file);check(try Project.open(file).version<8,"zwykły projekt bez nowej wersji")
    var wrong=p;wrong.clips[0].gradeEnd!.masks=[];check(await fails{try wrong.validate()},"różne maski")
    wrong=p;wrong.clips[0].grade.vignette=2;check(await fails{try wrong.validate()},"winieta poza zakresem")
    wrong=p;wrong.clips[0].grade.masks[0].grade.grain=0.4;check(await fails{try wrong.validate()},"ziarno w masce")
    p.clips[0].grade.grain=0.5;p.clips[0].grade.vignette=0.3;check(p.calm.clips[0].grade.grain==0 && p.calm.clips[0].grade.vignette==0.3,"pomiary bez ziarna")
    print("OK • zapis, wersja 8, stare projekty, złe dane")
}
@MainActor @_optimize(none) private func testVignette(_ dir:URL) async throws->Project {

    // Vignette and grain in the picture.
    let flat=dir.appendingPathComponent("szary.mov"),tall=dir.appendingPathComponent("pion.mov"),grey=(0.5,0.5,0.5)
    try await Lab.film(flat,times:Lab.even(60,2000,60000),end:time(2),size:(1920,1080),color:{_ in grey})
    try await Lab.film(tall,times:Lab.even(30,2000,60000),end:time(1),size:(1080,1920),color:{_ in grey})
    var q=Project();for u in [flat,tall] {let s=try await Movie.probe(u);q.addSource(s);try q.appendExcerpt(s,from:0,to:s.end)}
    let base=try await Movie.make(q);let raw=v(try Lab.look(base,0.5)).y
    for amount in [0.8,-0.8] {
        q.clips[0].grade.vignette=amount;q.clips[1].grade.vignette=amount
        let gpu=try await Movie.make(q,preview:true,cpu:false),cpu=try await Movie.make(q,cpu:true),polish=Polish(q.clips[0].grade)
        for (x,y) in [(0.5,0.5),(0.2,0.5),(0.5,0.05),(0.03,0.03),(0.97,0.97),(0.8,0.2)] {
            let want=min(1,raw*polish.factor(x,y)),g=try Lab.look(gpu,0.5,x:x,y:y).1,k=try Lab.look(cpu,0.5,x:x,y:y).1
            check(abs(g-want)<0.012 && abs(k-want)<0.012,"winieta \(amount) \(x) \(y): \(want) \(g) \(k)")
        }
        // The upright film: its own edges, and bars that stay black.
        let w=0.31640625,left=(1-w)/2,edge=try Lab.look(gpu,2.5,x:left+w*0.03,y:0.03).1,bar=try Lab.look(gpu,2.5,x:left-0.03,y:0.03).1,mid=try Lab.look(gpu,2.5).1
        check(abs(edge-min(1,raw*polish.factor(0.03,0.03)))<0.015 && bar<0.01 && abs(mid-raw)<0.01,"winieta w pionie \(edge) \(bar) \(mid)")
        gpu.grades.compare = .original;check(abs(try Lab.look(gpu,0.5,x:0.03,y:0.03).1-raw)<0.01,"przed, bez winiety")
        gpu.grades.compare = .split;check(try abs(Lab.look(gpu,0.5,x:0.03,y:0.03).1-raw)<0.01 && abs(Lab.look(gpu,0.5,x:0.97,y:0.03).1-raw)>0.05,"pół na pół")
    }
    print("OK • winieta: wzór i obraz na obu silnikach, pion, czarne pasy, porównanie")
    return q
}
@MainActor @_optimize(none) private func testGrain(_ given:Project,_ dir:URL) async throws {
    var q=given;let base=try await Movie.make(q.with(plain:true))

    q.clips[0].grade=Grade();q.clips[1].grade=Grade();q.clips[0].grade.grain=0.6;q.clips[1].grade.grain=0.6
    let gpu=try await Movie.make(q),cpu=try await Movie.make(q,cpu:true),out=dir.appendingPathComponent("ziarno.mov")
    try await gpu.export(out,protecting:[])
    let n0=try patch(gpu,gpu.asset,0.5),n1=try patch(gpu,gpu.asset,0.5+1.0/30),n2=try patch(cpu,cpu.asset,0.5),clean=try patch(base,base.asset,0.5),sent=try patch(nil,AVURLAsset(url:out),0.5)
    func like(_ a:[Double],_ b:[Double])->Double {
        let ma=a.reduce(0,+)/Double(a.count),mb=b.reduce(0,+)/Double(b.count)
        var ab=0.0,aa=0.0,bb=0.0;for i in a.indices {let x=a[i]-ma,y=b[i]-mb;ab+=x*y;aa+=x*x;bb+=y*y}
        return ab/(aa*bb).squareRoot()
    }
    check(clean.spread<0.004 && n0.spread>0.03 && n0.spread<0.12 && abs(n0.mean-clean.mean)<0.01,"ziarno \(n0.spread) \(n0.mean) \(clean.mean)")
    check(like(n0.raw,try patch(gpu,gpu.asset,0.5).raw)>0.999 && abs(like(n0.raw,n1.raw))<0.2,"ta sama klatka ma to samo ziarno, następna inne")
    check(like(n0.raw,n2.raw)>0.98 && abs(sent.mean-n0.mean)<0.012,"procesor i eksport \(like(n0.raw,n2.raw)) \(like(n0.raw,sent.raw))")
    // Compression weakens grain, but it has to be the grain of the same frame and still visible.
    let near=try [-1.0,1].map{like(try patch(gpu,gpu.asset,0.5+$0/30).raw,sent.raw)},own=like(n0.raw,sent.raw)
    check(own>0.3 && own>near[0]+0.05 && own>near[1]+0.05 && sent.spread>n0.spread*0.35,"eksport tej samej klatki \(own) \(near) \(sent.spread) z \(n0.spread)")
    let bar=try patch(gpu,gpu.asset,2.5,0.15,0.5);check(bar.spread<0.002 && bar.mean<0.01,"czarne pasy bez ziarna")
    print("OK • ziarno: siła \(String(format:"%.3f",n0.spread)), stała jasność, procesor, w eksporcie \(String(format:"%.0f%%",sent.spread/n0.spread*100)) siły z podglądu, czarne pasy")
}
@MainActor @_optimize(none) private func testChange(_ q:Project,_ dir:URL) async throws {
    // Colour changing over time in the picture. Every frame against the exact formula.
    var r=Project();r.addSource(q.library[0]);try r.appendExcerpt(q.library[0],from:0,to:2)
    var from=Grade(),to=Grade();from.exposure = -1.5;from.temperature = -0.6;to.exposure=0.8;to.temperature=0.6;to.contrast=0.4
    r.clips[0].grade=from;r.clips[0].gradeEnd=to
    let film=try await Movie.make(r),slow=try await Movie.make(r,cpu:true),moved=dir.appendingPathComponent("czas.mov");try await film.export(moved,protecting:[])
    let source=v(try Lab.look(try await Movie.make(q.with(plain:true)),0.5));var worst=0.0,last = -1.0
    for k in stride(from:0,to:60,by:7) {
        let t=Double(k)/30,want=Grader(Grade.mix(from,to,t/2))(source),g=v(try Lab.look(film,t)),h=v(try Lab.look(slow,t)),e=v(try Lab.look(AVURLAsset(url:moved),t))
        worst=max(worst,far(g,want),far(h,want));check(far(g,want)<0.012 && far(h,want)<0.012 && far(e,g)<0.025,"kolor w \(t): \(want) \(g) \(h) \(e)")
        check(g.y>last,"równa zmiana");last=g.y
    }
    var cut=r;try cut.cut(0,0.9,.split);check(cut.clips.count==2 && cut.clips.allSatisfy{$0.gradeEnd != nil},"podział")
    let parts=try await Movie.make(cut);for t in [0.5,0.87,0.9,0.94,1.5] {check(far(v(try Lab.look(parts,t)),v(try Lab.look(film,t)))<0.012,"podział bez skoku \(t)")}
    // Live change without a new montage.
    var swap=r;swap.clips[0].gradeEnd=from;check(swap.sameCuts(r),"bez przebudowy");film.grades.set(swap)
    check(far(v(try Lab.look(film,1.9)),Grader(from)(source))<0.012,"zmiana na żywo");film.grades.set(r)
    // Speed while colour changes.
    let table=GradeTable();table.set(r);let id=r.clips[0].id;_=table.look(id,0);var longest=0.0
    for k in 0..<60 {
        let began=CFAbsoluteTimeGetCurrent();_=table.look(id,Double(k)/60);longest=max(longest,CFAbsoluteTimeGetCurrent()-began)
        try await Task.sleep(nanoseconds:33_000_000)
    }
    print(String(format:"OK • zmiana koloru w ujęciu: błąd %.3f, podział bez skoku, eksport, na żywo, najdłuższe przygotowanie klatki %.0f ms",worst,longest*1000))
}
@MainActor @_optimize(none) private func testLuts(_ q:Project,_ dir:URL) async throws {

    // LUTs under labels, and the assistant.
    let folder=dir.appendingPathComponent("LUT");var paths:[String]=[]
    func swatch(_ name:String,_ f:(Double,Double,Double)->(Double,Double,Double)) throws {
        var t="LUT_3D_SIZE 9\n";for b in 0..<9 {for g in 0..<9 {for r in 0..<9 {let o=f(Double(r)/8,Double(g)/8,Double(b)/8);t+="\(o.0) \(o.1) \(o.2)\n"}}}
        let u=dir.appendingPathComponent(name+".cube");try Data(t.utf8).write(to:u);paths.append(try Luts.keep(u,in:folder))
    }
    try swatch("Tajna nazwa"){(min(1,$0*1.1),$1,$2*0.8)}
    var known:[String]=[];let shelf1=LutShelf(folder:folder,used:[],known:&known);check(shelf1.items.map{$0.label}==["L1"] && shelf1.items[0].title=="Tajna nazwa","półka")
    try swatch("Aaa"){let y=0.2126*$0+0.7152*$1+0.0722*$2;return (y,y,y)}
    let shelf=LutShelf(folder:folder,used:paths,known:&known);check(shelf.items.map{$0.label}==["L1","L2"] && LutShelf.tag(shelf.items[0].path)==LutShelf.tag(paths[0]),"oznaczenia bez zmian po nowym pliku")
    let warm=Dictionary(uniqueKeysWithValues:try Luts.shared.load(paths[0]).effect),mono=Dictionary(uniqueKeysWithValues:try Luts.shared.load(paths[1]).effect)
    check(warm["cieplo_srednich"]!>0.1 && same(mono["nasycenie"]!,-1,0.001) && same(mono["jasnosc"]!,0,0.001),"opis LUT \(warm) \(mono)")
    var s=Project();s.addSource(q.library[0]);for k in [0.0,1] {try s.appendExcerpt(q.library[0],from:k,to:k+1)}
    let desk=Desk(s),helper=Assistant(host:desk);desk.luts=shelf
    func call(_ n:String,_ d:[String:Any]) async->[String:Any] {await helper.call(n,["odczytaj_luty","odczytaj_montaz"].contains(n) ? d:d.merging(["wersja":Reach(desk.project,nil).revision]){x,_ in x})}
    func body(_ x:[String:Any])->String {((x["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""}
    func bad(_ x:[String:Any])->Bool {x["isError"] as? Bool==true}
    func propose(_ d:[String:Any]) async->[String:Any] {desk.got=nil;return await call("zaproponuj_zmiany",["tytul":"Kolor","uzasadnienie":"x","zmiany":[d.merging(["typ":"kolor","element":"1"]){x,_ in x}]])}
    let list=body(await call("odczytaj_luty",[:]));check(list.contains("L2") && !list.contains("Tajna") && !list.contains("cube") && !list.contains("/"),"lista bez nazw \(list)")
    var reply=await propose(["korekcja":["lut":"L1","sila_lut":0.5,"winieta":0.3,"ziarno":0.2],"korekcja_koniec":["ekspozycja":0.6,"sila_lut":0.8]])
    guard let made=desk.got?.result.clips[0] else {check(false,"propozycja \(body(reply))");return}
    check(LutShelf.tag(made.grade.lut!)==LutShelf.tag(paths[0]) && made.grade.lutAmount==0.5 && made.gradeEnd!.lutAmount==0.8 && made.gradeEnd!.exposure==0.6 && made.gradeEnd!.vignette==0.3,"oba końce")
    let lines=desk.got!.lines.joined(separator:" ");check(lines.contains("Tajna nazwa") && lines.contains("winieta") && lines.contains("na końcu"),"opis dla użytkownika: "+lines)
    desk.project=desk.got!.result
    let read=body(await call("odczytaj_montaz",[:]));check(read.contains("korekcja_koniec") && read.contains("\"L1\"") && !read.contains("Tajna"),"odczyt bez nazwy: "+read)
    // One setting for a clip that changes: both ends get it, the change stays.
    reply=await propose(["korekcja":["kontrast":0.2]]);let kept=desk.got!.result.clips[0]
    check(kept.grade.contrast==0.2 && kept.gradeEnd!.contrast==0.2 && kept.gradeEnd!.exposure==0.6,"całe ujęcie")
    reply=await propose(["korekcja_koniec":["ekspozycja":0,"sila_lut":0.5]]);check(desk.got!.result.clips[0].gradeEnd==nil,"wyłączona zmiana \(body(reply))")
    reply=await propose(["korekcja":["lut":"brak"]]);check(desk.got!.result.clips[0].grade.lut==nil && desk.got!.result.clips[0].gradeEnd!.lut==nil,"bez LUT")
    for d in [["korekcja":["lut":"L9"]],["korekcja":["lut":paths[0]]],["korekcja_koniec":["lut":"L2"]],["korekcja":["ziarno":3]],["korekcja":["maski":[["typ":"owal","korekcja":["winieta":0.4]]]]],["korekcja_koniec":["maski":[["typ":"owal","korekcja":["kontrast":0.4]]]]]] as [[String:Any]] {check(bad(await propose(d)),"przyjęto \(d)")}
    let trial=body(await call("zmierz_obraz",["elementy":["2"],"probki":5,"przebieg":false,"korekcja":["ekspozycja":-1],"korekcja_koniec":["ekspozycja":1]]))
    check(!trial.isEmpty,"próba")
    print("OK • LUT pod oznaczeniami bez nazw, asystent: oba końce, winieta, ziarno, odmowy")
}
private extension Project {
    func with(plain:Bool)->Project {var p=self;for i in p.clips.indices {p.clips[i].grade=Grade();p.clips[i].gradeEnd=nil};return p}
}
