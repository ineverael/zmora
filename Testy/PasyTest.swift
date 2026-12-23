import Foundation
import AVFoundation
import CoreImage

@MainActor private final class Desk:AssistantHost {
    var project:Project,range:Range<Double>?,framesAllowed = true,got:Proposal?
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    init(_ p:Project) {project = p}
    func reach() throws->Reach {Reach(project,range)}
    func receive(_ p:Proposal) throws {got = p}
    func log(_ t:String) {}
}
private func words(_ r:[String:Any])->String {((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""}
// One column of a finished frame, from the top, in parts of white.
private func column(_ m:Movie,_ t:Double,_ x:Double = 0.5)throws->[Double] {
    let g = AVAssetImageGenerator(asset:m.asset);g.videoComposition = m.video;g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
    let i = try g.copyCGImage(at:time(t),actualTime:nil),w = i.width,h = i.height;var d = [UInt8](repeating:0,count:4*h)
    let c = CGContext(data:&d,width:1,height:h,bitsPerComponent:8,bytesPerRow:4,space:i.colorSpace!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .none;c.draw(i,in:CGRect(x:-(x*Double(w)).rounded(),y:0,width:Double(w),height:Double(h)));return (0..<h).map{Double(d[$0*4+1])/255}
}
// Covered pixels at the top and at the bottom, the edge counted in parts.
private func cover(_ c:[Double])->(top:Double,bottom:Double) {
    let half = c.count/2,white = c[half];return (c[..<half].reduce(0){$0+max(0,1-$1/white)},c[half...].reduce(0){$0+max(0,1-$1/white)})
}
@MainActor func testBars(_ dir:URL) async throws {
    let u = dir.appendingPathComponent("a.mov"),v = dir.appendingPathComponent("b.mov")
    async let one:Void = Lab.film(u,times:Lab.even(180,2000,60000),end:time(6),color:{_ in (0.9,0.9,0.9)});async let two:Void = Lab.film(v,times:Lab.even(180,2000,60000),end:time(6),color:{_ in (0.5,0.6,0.7)});_ = try await (one,two)
    var p = Project();for x in [u,v] {p.addSource(try await Movie.probe(x))}
    try p.appendExcerpt(p.library[0],from:1,to:4);try p.appendExcerpt(p.library[0],from:1,to:4)
    try await testShape(p);try await testOver(p,dir);try testEdits(p,dir);try await testBarProposals(p)
}
@MainActor private func testShape(_ base:Project) async throws {
    var p = base;try p.addBars(at:0.5,length:4)
    let m = try await Movie.make(p),H = (Bars.cinema(.wide)*1080).rounded();check(abs(Bars.cinema(.wide)-0.128)<0.0005 && H==138,"wysokość kinowa \(Bars.cinema(.wide)) \(H)")
    let full = try column(m,2.5);check(full.count==1080 && full[0..<137].allSatisfy{$0==0} && full[943...].allSatisfy{$0==0} && full[139..<941].allSatisfy{abs($0-full[540])<0.01} && full[540]>0.8,"pełne pasy z ostrą krawędzią \(cover(full))")
    let plain = try await Movie.make(base);check(try column(m,0.4)==column(plain,0.4) && column(m,4.6)==column(plain,4.6),"poza odcinkiem nic się nie zmienia")
    var last = 0.0;for k in 0...20 {let c = cover(try column(m,0.5+0.7*Double(k)/20));check(abs(c.top-c.bottom)<0.05 && c.top>=last-0.02,"równe i rosnące \(k) \(c) \(last)");last = c.top}
    check(abs(last-H)<0.5,"zamknięte \(last)");let half = cover(try column(m,0.5+0.35)).top,out = cover(try column(m,4.5-0.35)).top;check(abs(half-H/2)<3.5 && abs(out-H/2)<3.5,"połowa drogi \(half) \(out)")
    // Slow movement goes by parts of a pixel.
    var slow = base;try slow.addBars(at:0,length:6);slow.bars[0].slideIn = 3;m.grades.set(slow);var steps:[Double] = [];for k in 0..<8 {steps.append(cover(try column(m,Double(k+2)/30)).top)}
    let moves = zip(steps,steps.dropFirst()).map{$1-$0};check(moves.allSatisfy{$0>0.02 && $0<0.9} && steps.contains{abs($0-$0.rounded())>0.1},"ułamki piksela \(steps)")
    // Own height, other formats, no slides, slides longer than the whole.
    var q = p;q.bars[0].height = 0.2;check(q.sameCuts(p),"pasy nie przebudowują montażu");m.grades.set(q);check(try abs(cover(column(m,2.5)).top-216)<0.5,"własna wysokość")
    q.bars[0].slideIn = 0;q.bars[0].slideOut = 0;m.grades.set(q);let first = cover(try column(m,0.5)).top,end = cover(try column(m,4.45)).top;check(abs(first-216)<0.5 && abs(end-216)<0.5,"nagłe pojawienie")
    let short = ShownBars(Bars(pin:Pin(clip:UUID(),src:0),length:1,slideIn:3,slideOut:1),(0,1),.wide);check(same(short.slideIn,0.75) && same(short.slideOut,0.25) && short.reach(0.75)==1 && short.reach(1.01)==0,"skrócone proporcjonalnie")
    for f in Format.allCases where f != .wide {var x = p;x.format = f;let h = f.size.height,c = try column(try await Movie.make(x),2.5);check(c.count==Int(h) && abs(cover(c).top-(h*0.1).rounded())<0.6,"format \(f) \(cover(c))")}
    // Preview, processor and both sizes of the file. Black stays zero, also in HDR.
    let cpu = try column(try await Movie.make(p,cpu:true),0.9),gpu = try column(try await Movie.make(p),0.9);check(zip(cpu,gpu).allSatisfy{abs($0-$1)<0.012},"karta i procesor")
    for (hdr,four) in [(false,false),(false,true),(true,false)] {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("pasy-\(UUID()).mov");defer {try? FileManager.default.removeItem(at:out)}
        var x = p;x.four = four;var d = Delivery(.own);d.codec = .hevc;d.deep = true;if four {d.large = true};d.hdr = hdr
        try await (try await Movie.make(x,hdr:d.bright)).export(out,protecting:[],as:d)
        let g = AVAssetImageGenerator(asset:AVURLAsset(url:out));g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero;let i = try g.copyCGImage(at:time(2.5),actualTime:nil)
        let k = Double(i.height)/1080,a = try Lab.look(AVURLAsset(url:out),2.5,y:(H-6)/1080),b = try Lab.look(AVURLAsset(url:out),2.5,y:(H+6)/1080),z = try Lab.look(AVURLAsset(url:out),2.5,y:0.01)
        check(i.height==(four ? 2160:1080) && a.0<0.02 && z.0<0.012 && b.0>0.5,"plik hdr \(hdr) 4K \(four) \(k): \(a) \(b) \(z)")
    }
    // Colours are measured without bars.
    let rect = CGRect(x:0,y:0,width:1920,height:1080);func scope(_ x:Project,_ bars:Bool) async throws->ScopeData {
        let m = try await Movie.make(x,preview:true),step = (m.video.instructions as! [Step])[0],id = step.pictures[0].tracks[0];var pixels:CVPixelBuffer?
        CVPixelBufferCreate(nil,320,180,kCVPixelFormatType_32BGRA,nil,&pixels);CVPixelBufferLockBaseAddress(pixels!,[]);memset(CVPixelBufferGetBaseAddress(pixels!)!,180,CVPixelBufferGetDataSize(pixels!));CVPixelBufferUnlockBaseAddress(pixels!,[])
        return Scopes.measure(Renderer.compose(step,rect,at:2.5,bars:bars){$0==id ? pixels:nil},rect)
    }
    let clear = String(describing:try await scope(base,true)),without = String(describing:try await scope(p,false)),with = String(describing:try await scope(p,true));check(clear==without && clear != with,"histogram bez pasów")
    print("OK • pasy: wysokość, ruch o ułamki piksela, formaty, karta, procesor, plik 1080p, 4K i HDR, pomiar koloru")
}
@MainActor private func testOver(_ base:Project,_ dir:URL) async throws {
    // On top of an overlay, a split screen, a transition, vignette and grain, below a title.
    var p = base;p.clips[1].join = Join(kind:.white,length:1);p.clips[0].grade.vignette = 0.8;p.clips[0].grade.grain = 0.8
    let film = p.library[1];p.layers.append(Layer(kind:.video,clip:Clip(path:film.path,start:0,end:1,muted:true),anchor:p.clips[0].id,at:0.5,limit:film.end))
    for k in 0..<2 {p.layers.append(Layer(kind:.video,clip:Clip(path:film.path,start:0,end:1,muted:true),anchor:p.clips[1].id,at:1,limit:film.end,pane:Pane(layout:Pane.Layout.allCases.first{$0.count==2}!,index:k,gap:0,white:true)))}
    try p.addBars(at:0,length:6);p.bars[0].slideIn = 0;p.bars[0].slideOut = 0;let m = try await Movie.make(p)
    for t in [0.2,1,3,4.5,5.9] {let c = try column(m,t,0.3);check(c[0..<137].allSatisfy{$0==0} && c[943...].allSatisfy{$0==0} && c[139]>0.05,"nad wszystkim \(t) \(c[136...140])")}
    // Titles stand clear of the bars and do not move with them.
    let size = Format.wide.size,H = Bars.cinema(.wide)
    for l in Title.Look.allCases {for a in [Title.Place.top,.bottom] {for (text,z) in [("Dół",1.0),(String(repeating:"Długi napis o jeździe. ",count:8),2)] {for h in [H,0.3] {
        let t = Title(text:text,pin:Pin(clip:UUID(),src:0),look:l,place:a,size:z),(_,r,points) = TitleArt.layout(t,size,clear:h),pad = l == .box ? points*0.28:0,low = r.minY-pad,high = size.height-r.maxY-pad
        check(min(low,high)>=size.height*(h+0.03)-1.5,"odstęp od pasa \(l) \(a) \(h) \(low) \(high)")
    }}}}
    for f in Format.allCases {for a in Title.Place.allCases {let t = Title(text:"Ala",pin:Pin(clip:UUID(),src:0),place:a),x = TitleArt.layout(t,f.size).1;check(f == .wide || f.size.height<f.size.width*1.5 || TitleArt.layout(t,f.size,clear:0.1).1==x,"telefon bez zmian")}}
    var q = base;q.titles = [Title(text:"NAPIS",pin:q.pin(0)!,length:2.5,soft:false),Title(text:"NAPIS",pin:q.pin(4)!,length:1.5,soft:false)];let bare = try await Movie.make(q);try q.addBars(at:1,length:2)
    let table = GradeTable();table.set(q);check(table.titles(0.1)[0].clear==H && table.titles(2.4)[0].clear==H && table.titles(5)[0].clear==0,"stałe miejsce przez cały napis")
    let with = try await Movie.make(q);check(try column(with,5)==column(bare,5),"bez pasów stoi jak dawniej")
    // The words are drawn over the bars even when a bar covers their usual place.
    var r = base;r.titles = [Title(text:"█████████",pin:r.pin(0)!,length:3,place:.middle,size:2,soft:false)];try r.addBars(at:0,length:3);r.bars[0].height = 0.3;let seen = try column(try await Movie.make(r),1.5);check(seen[540]>0.9,"napis na wierzchu")
    print("OK • pasy: nad przebitką, podziałem, przejściem, winietą i ziarnem, pod napisem, napisy odsunięte")
}
@MainActor private func testEdits(_ base:Project,_ dir:URL) throws {
    var p = base;let id = try p.addBars(at:2,length:3);func at(_ x:Project)->[Double] {x.bars.map{x.shown($0)?.from ?? -1}};func near(_ a:[Double],_ b:[Double])->Bool {a.count==b.count && zip(a,b).allSatisfy{abs($0-$1)<0.002}}
    check(near(at(p),[2]) && fails{var x = p;try x.addBars(at:3)},"dodanie i miejsce zajęte")
    var x = p;try x.cut(0,1,.split);check(near(at(x),[2]) && x.bars[0].pin.clip==x.clips[1].id,"podział");x.removeClip(1);check(x.bars.isEmpty,"usunięcie zabiera swoje")
    x = p;try x.cut(0,1,.first);check(near(at(x),[1]),"przycięcie");x = p;try x.cut(0,2.5,.first);check(near(at(x),[0]) && abs(x.shown(x.bars[0])!.to-2.5)<0.002,"ucięte od początku");x = p;try x.setSpeed(0,2,2);check(near(at(x),[1]),"prędkość")
    x = p;x.move(1,to:0);check(near(at(x),[5]),"przestawienie");x = p;try x.replace(0,with:p.library[1],from:0.5);check(near(at(x),[2]),"zamiana filmu \(at(x))");x = p;x.remove([id]);check(x.bars.isEmpty,"usunięcie wielu")
    // By hand: neighbours stop it.
    x = base;let a = try x.addBars(at:0.5,length:1),b = try x.addBars(at:3,length:1);x.moveBars(a,to:2.7);check(near(at(x),[2,3]),"sąsiad zatrzymuje \(at(x))");x.trimBars(b,.start,to:1);check(near(at(x),[2,3]),"brzeg zatrzymuje się na sąsiedzie");x.trimBars(b,.end,to:9);check(abs(x.shown(x.bars[1])!.to-6)<0.002,"koniec filmu");x.trimBars(b,.start,to:5.9);check(near([x.bars[1].length],[0.3]),"najkrótsze \(x.bars[1].length)")
    x.moveBars(a,to:-3);check(near(at(x)[0...0].map{$0},[0]),"początek filmu");let c = try x.addBars(at:4.9,length:4);check(near([x.bars.first{$0.id==c}!.length],[0.8]) && !x.barsMeet,"nowe kończą się przed sąsiadem")
    // They may still meet when a clip goes away. The higher one holds.
    var y = base;try y.addBars(at:0,length:2.9);try y.addBars(at:3.1,length:2);y.bars[1].height = 0.2;try y.cut(0,2,.last);y.bars[0].length = 2.9;check(y.barsMeet && (try? y.validate()) != nil,"spotkanie po cięciu");let table = GradeTable();table.set(y);check(table.cover(2.85,1080)==216,"większa wysokość \(table.cover(2.85,1080))")
    // Closed exactly over an overlay.
    let film = base.library[1];for (start,long) in [(1.0,1.5),(0.0,1.0),(0.3,1.0),(5.0,1.0)] {
        var z = base;let l = try z.addLayer(film,start,long);try z.addBars(over:start,min(z.length,start+long));let v = z.veil(z.bars[0])!
        check(v.reach(start)==1 && v.reach(start+0.02)==1 && v.reach(min(6,start+long)-0.034)==1 && abs(v.shut.from-start)<0.002 && l,"pełne na pierwszej klatce \(start) \(v)");if start<0.7 {check(abs(v.from)<0.002 && abs(v.slideIn-start)<0.002,"krótsze wsuwanie")}
    }
    // File.
    p.bars[0].height = 0.15;check(p.stamped.version==14 && base.stamped.version<14,"wersja \(p.stamped.version) \(base.stamped.version)");let u = dir.appendingPathComponent("p.lumora");try p.save(u);check(try Project.open(u).bars==p.bars,"zapis i odczyt")
    var raw = try JSONSerialization.jsonObject(with:Data(contentsOf:u)) as! [String:Any];raw["bars"] = nil;raw["version"] = 9;try JSONSerialization.data(withJSONObject:raw).write(to:u);check(try Project.open(u).bars.isEmpty,"stary plik")
    for f in [{(b:inout Bars) in b.length = 0.1},{$0.height = 0.5},{$0.height = 0.01},{$0.slideIn = -1},{$0.slideOut = 4},{$0.pin.src = .nan}] as [(inout Bars)->Void] {var z = p;f(&z.bars[0]);check((try? z.validate())==nil,"złe dane")}
    print("OK • pasy: podział, przycięcie, prędkość, przestawienie, zamiana, sąsiedzi, zamknięcie na przebitce, zapis")
}
private func fails(_ f:() throws->Void)->Bool {do {try f();return false} catch {return true}}
private extension Project {
    mutating func addLayer(_ film:Clip,_ at:Double,_ long:Double) throws->Bool {let (a,t) = hook(at);layers.append(Layer(kind:.video,clip:Clip(path:film.path,start:0,end:long,muted:true),anchor:a,at:t,limit:film.end));try validate();return true}
}
@MainActor private func testBarProposals(_ base:Project) async throws {
    var p = base;_ = try p.addLayer(base.library[1],1.5,1);let desk = Desk(p),a = Assistant(host:desk)
    func propose(_ all:[[String:Any]]) async->String {desk.got = nil;return words(await a.call("zaproponuj_zmiany",["wersja":Reach(desk.project,desk.range).revision,"tytul":"Pasy","uzasadnienie":"Kino","zmiany":all]))}
    var said = await propose([["typ":"pasy","przebitka":"P1"],["typ":"pasy","element":"2","od":1,"do":2.5,"wysokosc":0.2,"wsuwanie":0.3]]);guard let g = desk.got else {check(false,"propozycja \(said)");return}
    let v = g.result.bars.compactMap{g.result.veil($0)};check(v.count==2 && abs(v[0].shut.from-1.5)<0.002 && abs(v[0].shut.to-2.5)<0.002 && abs(v[1].from-4)<0.002 && v[1].share==0.2 && v[1].slideIn==0.3 && desk.project.bars.isEmpty,"nowe pasy \(v) \(g.lines)")
    check(g.lines.contains{$0.contains("Przebitka P1 • pasy kinowe")},"opis \(g.lines)");desk.project = g.result
    said = words(await a.call("odczytaj_montaz",[:]));let told = (try JSONSerialization.jsonObject(with:Data(said.utf8)) as! [String:Any])["pasy"] as! [[String:Any]];check(told.count==2 && told[0]["pasy"] as? String=="B1" && told[0]["zamkniete_od_s"] as? Double==1.5 && told[1]["wysokosc"] as? Double==0.2 && told[1]["pod_ujeciem"] as? String=="2","odczyt \(told)")
    _ = await propose([["typ":"pasy","pasy":"B2","wysokosc":"kinowe","wysuwanie":0]]);check(desk.got?.result.bars[1].height==nil && desk.got?.result.bars[1].slideOut==0 && desk.got?.result.bars[1].length==desk.project.bars[1].length,"zmiana")
    _ = await propose([["typ":"pasy","element":"1","od":0.5,"do":2.9],["typ":"usun_pasy","pasy":"B1"]]);check(desk.got?.result.bars.count==2 && desk.got?.lines.contains("Pasy B1 • usunięcie")==true,"usunięcie robi miejsce")
    // Together with a cut before them the closing still falls on the overlay's picture.
    _ = await propose([["typ":"usun_fragment","element":"2","od":0,"do":0.5]]);check(desk.got.map{x in abs(x.result.veil(x.result.bars[1])!.from-3.5)<0.003}==true,"cięcie przesuwa pasy")
    let bad:[[String:Any]] = [["typ":"pasy"],["typ":"pasy","element":"1","przebitka":"P1"],["typ":"pasy","przebitka":"P9"],["typ":"pasy","element":"1","od":1,"do":1.1],["typ":"pasy","element":"2","od":0,"do":9],["typ":"pasy","element":"2","od":1.2,"do":2],["typ":"pasy","przebitka":"P1"],
        ["typ":"pasy","pasy":"B1","wysokosc":0.5],["typ":"pasy","pasy":"B1","wsuwanie":-1],["typ":"pasy","pasy":"B7","wsuwanie":1],["typ":"usun_pasy","pasy":"B7"],["typ":"usun_pasy"],["typ":"pasy","element":"P1"],["typ":"pasy","pasy":"B1","od":1],["typ":"pasy","pasy":"B1","kolor":"bialy"]]
    for x in bad {let r = await propose([x]);check(desk.got==nil,"odmowa \(x): \(r)")}
    desk.range = 3.3..<6;let part = words(await a.call("odczytaj_montaz",[:]));check(part.contains("\"B2\"") && !part.contains("\"B1\""),"tylko zakres");_ = await propose([["typ":"usun_pasy","pasy":"B1"]]);check(desk.got==nil,"poza zakresem");desk.range = nil
    // Frames: alone without bars, the finished picture with them. Measurements do not see them.
    func shot(_ joined:Bool) async throws->[Double] {
        let r = await a.call("pokaz_klatki",["wersja":Reach(desk.project,nil).revision,"element":"1","czasy":[1.2]].merging(joined ? ["zlozona":true]:[:]){$1}),c = r["content"] as! [[String:Any]],d = Data(base64Encoded:c.first{$0["type"] as? String=="image"}!["data"] as! String)!
        let i = CIImage(data:d)!;var b = [UInt8](repeating:0,count:4*Int(i.extent.height));CIContext().render(i,toBitmap:&b,rowBytes:4,bounds:CGRect(x:i.extent.midX,y:0,width:1,height:i.extent.height),format:.RGBA8,colorSpace:nil);return stride(from:1,to:b.count,by:4).map{Double(b[$0])/255}
    }
    let alone = try await shot(false),joined = try await shot(true);check(alone.first!>0.6 && joined.first!<0.05 && joined[joined.count/2]>0.6,"klatki \(alone.first!) \(joined.first!)")
    let one = words(await a.call("zmierz_obraz",["wersja":Reach(desk.project,nil).revision])),two = desk.project;desk.project.bars = [];let none = words(await a.call("zmierz_obraz",["wersja":Reach(desk.project,nil).revision]))
    func bare(_ s:String)->String {s.replacingOccurrences(of:"\"wersja\":\"[0-9a-f]+\"",with:"",options:.regularExpression)};check(bare(one)==bare(none) && one.contains("wersja") && !two.bars.isEmpty,"pomiar bez pasów")
    print("OK • pasy w propozycji: dodanie, zmiana, usunięcie, odmowy, zakres, klatki i pomiary")
}
