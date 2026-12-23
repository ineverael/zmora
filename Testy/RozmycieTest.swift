import Foundation
import AVFoundation
import CoreImage

@MainActor private final class Desk:AssistantHost {
    var project:Project,range:Range<Double>?,got:Proposal?,framesAllowed=true
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    init(_ p:Project){project=p}
    func reach() throws->Reach {Reach(project,range)}
    func receive(_ p:Proposal) throws {got=p}
    func log(_ t:String){}
}
// A whole finished frame, green channel from the top.
private struct Shot {
    let w:Int,h:Int,p:[UInt8]
    init(_ m:Movie,_ t:Double) throws {
        let g=AVAssetImageGenerator(asset:m.asset);g.videoComposition=m.video
        g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
        self.init(try g.copyCGImage(at:time(t),actualTime:nil))
    }
    init(_ i:CGImage) {
        w=i.width;h=i.height
        var a=[UInt8](repeating:0,count:i.width*i.height*4)
        let c=CGContext(data:&a,width:i.width,height:i.height,bitsPerComponent:8,bytesPerRow:i.width*4,space:i.colorSpace ?? CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.interpolationQuality = .none;c.draw(i,in:CGRect(x:0,y:0,width:i.width,height:i.height));p=a
    }
    func at(_ x:Int,_ y:Int,_ c:Int=1)->Double {Double(p[(y*w+x)*4+c])/255}
    // Spread of brightness around a point, high where fine detail is sharp.
    func detail(_ u:Double,_ v:Double)->Double {
        let x=Int(u*Double(w)),y=Int(v*Double(h)),r=40
        var s=0.0,q=0.0,n=0.0
        for j in max(0,y-r)..<min(h,y+r) {for i in max(0,x-r)..<min(w,x+r) {let k=at(i,j);s+=k;q+=k*k;n+=1}}
        return max(0,q/n-s*s/n/n).squareRoot()
    }
    static func worst(_ a:Shot,_ b:Shot)->Int {zip(a.p,b.p).reduce(0){max($0,abs(Int($1.0)-Int($1.1)))}}
}
@MainActor func testBlur(_ dir:URL) async throws {
    let red:RGB=(0.8,0.1,0.1),green:RGB=(0.1,0.7,0.1),black:RGB=(0,0,0),grey:RGB=(0.5,0.5,0.5)
    let bar=dir.appendingPathComponent("pasek.mov"),pair=dir.appendingPathComponent("dwa.mov"),fine=dir.appendingPathComponent("krata.mov"),side=dir.appendingPathComponent("bok.mov"),plain=dir.appendingPathComponent("gladki.mov")
    var frame=0
    // A white bar 40 pixels wide goes 2 pixels right in every one of 60 frames a second.
    try await Lab.film(bar,times:Lab.even(270,1000,60000),end:time(4.5),size:(640,96),color:{i in frame=i;return black},pixel:{x,_ in x>=20+2*frame && x<60+2*frame ? (1,1,1):black})
    // Red is used, green around it must never show.
    try await Lab.film(pair,times:Lab.even(360,1000,60000),end:time(6),size:(160,90),color:{i in (60..<300).contains(i) ? red:green})
    let cells:(Int,Int)->RGB={x,y in (x/8+y/8)%2==0 ? (0.8,0.8,0.8):(0.2,0.2,0.2)}
    try await Lab.film(fine,times:Lab.even(120,1000,60000),end:time(2),size:(640,360),color:{_ in black},pixel:cells)
    try await Lab.film(side,times:Lab.even(30,2000,60000),end:time(1),size:(640,360),transform:CGAffineTransform(a:0,b:1,c:-1,d:0,tx:360,ty:0),color:{_ in black},pixel:cells)
    try await Lab.film(plain,times:Lab.even(60,2000,60000),end:time(2),size:(480,360),color:{_ in grey})
    func one(_ u:URL,_ a:Double,_ b:Double,_ v:Double=1,_ f:(inout Clip)->Void={_ in}) async throws->Project {
        let c=try await Movie.probe(u);var p=Project();p.addSource(c);try p.appendExcerpt(c,from:a,to:b)
        p.clips[0].speed=v;p.clips[0].speedEnd=v;f(&p.clips[0]);return p
    }
    func tracks(_ m:Movie)->Int {m.asset.tracks(withMediaType:.video).count}

    // 1: without blur nothing changes: one track and the picture drawn exactly as before 0.7.6.
    var p=try await one(fine,0,2)
    var m=try await Movie.make(p)
    let step=m.video.instructions[0] as! Step,full=CGRect(x:0,y:0,width:1920,height:1080)
    var raw:CVPixelBuffer?;CVPixelBufferCreate(nil,640,360,kCVPixelFormatType_32BGRA,[kCVPixelBufferIOSurfacePropertiesKey:[:],kCVPixelBufferMetalCompatibilityKey:true] as CFDictionary,&raw)
    CVPixelBufferLockBaseAddress(raw!,[])
    let bytes=CVPixelBufferGetBaseAddress(raw!)!.assumingMemoryBound(to:UInt8.self),row=CVPixelBufferGetBytesPerRow(raw!)
    for y in 0..<360 {for x in 0..<640 {for c in 0..<4 {bytes[y*row+x*4+c]=c==3 ? 255:UInt8((x*7+y*13+c*50)%256)}}}
    CVPixelBufferUnlockBaseAddress(raw!,[])
    func paint(_ i:CIImage)->[UInt8] {
        var a=[UInt8](repeating:0,count:1920*1080*4);Renderer.gpu.render(i,toBitmap:&a,rowBytes:1920*4,bounds:full,format:.BGRA8,colorSpace:nil);return a
    }
    let old=CIImage(cvPixelBuffer:raw!,options:[.colorSpace:NSNull()]).clampedToExtent().transformed(by:CGAffineTransform(scaleX:3,y:3)).cropped(to:full).composited(over:CIImage(color:CIColor(red:0,green:0,blue:0)).cropped(to:full))
    check(paint(Renderer.compose([raw!],step,full,at:1))==paint(old) && tracks(m)==1 && step.requiredSourceTrackIDs!.count==1,"obraz bez efektów")
    p.clips[0].blend=0.5
    let slow=try await Movie.make(p);check(tracks(slow)==1,"smuga bez ruchu nie dodaje ścieżek")
    check(try Shot(slow,1).p==Shot(m,1).p,"jedna próbka")
    check(Clip.samples(0.5,speed:4,fps:60)==4 && Clip.samples(1,speed:8,fps:60)==8 && Clip.samples(0.5,speed:2,fps:59.94)==2 && Clip.samples(1,speed:1,fps:30)==1,"liczba próbek")
    print("OK • bez efektów obraz identyczny, jedna ścieżka")

    // 2: the bar grows by the way it goes while the shutter is open.
    func width(_ s:Shot)->Double {Double((0..<s.w).filter{s.at($0,s.h/2)>0.1}.count)/3}
    func light(_ s:Shot)->Double {(0..<s.w).reduce(0){$0+pow(s.at($1,s.h/2),Blend.gamma)}/3}
    var found:[Double]=[]
    for (b,want) in [(0.0,40.0),(0.5,46),(1,54)] {
        let q=try await one(bar,0,4.5,4){$0.blend=b},film=try await Movie.make(q,fine:true),s=try Shot(film,0.5)
        found.append(width(s))
        check(tracks(film)==max(1,Int(b*8)) && abs(width(s)-want)<1.5,"szerokość paska przy \(b): \(width(s)), ma być \(want)")
        // Light is only spread, none is lost.
        check(abs(light(s)-40)<1.5,"światło paska przy \(b): \(light(s))")
    }
    let live=try await Movie.make(one(bar,0,4.5,4){$0.blend=1},preview:true);check(tracks(live)==4,"podgląd ma najwyżej 4 próbki")
    let still=try await one(fine,0,2,2),smooth=try await one(fine,0,2,2){$0.blend=1}
    let calm=try await Shot(Movie.make(still),0.5),mixed=try await Shot(Movie.make(smooth,fine:true),0.5)
    check(Shot.worst(calm,mixed)<=4,"nieruchomy obraz \(Shot.worst(calm,mixed))")
    print("OK • smuga: pasek 40 px ma "+found.map{String(format:"%.1f",$0)}.joined(separator:" / ")+" px, nieruchomy obraz bez zmian")

    // 3: every frame of ramps, ends and cuts comes from its own clip only.
    var q=try await one(pair,1,5,2){$0.speedEnd=6;$0.blend=1}
    let source=q.library[0]
    try q.appendExcerpt(source,from:5.01,to:5.99);q.clips[1].speed=3;q.clips[1].speedEnd=3;q.clips[1].blend=0.7
    try q.appendExcerpt(source,from:1.003,to:4.98);q.clips[2].speed=5;q.clips[2].speedEnd=1.3;q.clips[2].blend=1
    try q.addOverlay(source,from:1,to:3,at:0.4);q.layers[0].clip.speed=4;q.layers[0].clip.speedEnd=4;q.layers[0].clip.blend=1
    let film=try await Movie.make(q,fine:true)
    var seen=0
    for k in 0..<Int(q.length*30) {
        let t=Double(k)/30,c=try Lab.look(film,t)
        let over=q.visible(q.layers[0]).map{t>=$0.0 && t<$0.0+$0.1.length}!
        let want=over || t<q.offset(1)-0.0001 || t>=q.offset(2)-0.0001 ? red:green
        check(abs(c.0-want.0)<0.06 && abs(c.1-want.1)<0.06,"klatka \(k), \(t) s: \(c), ma być \(want)");seen+=1
    }
    for t in [q.offset(1)-0.002,q.length-0.002] {let c=try Lab.look(film,t);check(c.0>0.7 && c.1<0.2,"ostatnia klatka \(t) \(c)")}
    print("OK • smuga przy zmiennej prędkości: \(seen) klatek bez czerni i bez obrazu z sąsiedniego ujęcia")

    // 4: a sharp point, soft edges, clean bars.
    func pressed(_ p:Project,_ k:Double,_ x:Double=0.5,_ y:Double=0.5)->Project {var n=p;n.clips[0].rush=k;n.clips[0].rushEnd=k;n.clips[0].rushX=x;n.clips[0].rushY=y;return n}
    p=try await one(fine,0,2);m=try await Movie.make(p,preview:true)
    let sharp=try Shot(m,0.5)
    check(pressed(p,0.8).sameCuts(p),"pęd na żywo")
    m.grades.set(pressed(p,0.8));var s=try Shot(m,0.5)
    check(s.detail(0.5,0.5)>sharp.detail(0.5,0.5)*0.95 && s.detail(0.05,0.1)<sharp.detail(0.05,0.1)*0.5,"środek ostry, brzeg rozmyty \(s.detail(0.5,0.5)) \(s.detail(0.05,0.1)) \(sharp.detail(0.05,0.1))")
    m.grades.set(pressed(p,0.8,0.1,0.2));s=try Shot(m,0.5)
    check(s.detail(0.1,0.2)>sharp.detail(0.1,0.2)*0.95 && s.detail(0.9,0.8)<sharp.detail(0.9,0.8)*0.5,"przesunięty środek")
    // Both halves keep the zoom blur, only the grade differs.
    var graded=pressed(p,0.8,0.1,0.2);graded.clips[0].grade.exposure = -0.5;m.grades.set(graded)
    m.grades.compare = .original;check(try Shot.worst(Shot(m,0.5),s)<=1,"porównanie koloru zostawia pęd")
    m.grades.compare = .split;let cut=try Shot(m,0.5);check(cut.detail(0.9,0.8)<sharp.detail(0.9,0.8)*0.5 && cut.at(960,500)<0.02 && cut.at(900,500)>0.1 && cut.detail(0.1,0.2)>sharp.detail(0.1,0.2)*0.95,"porównanie na pół")
    m.grades.compare = .graded
    // Bars stay black, an even picture stays even up to its edges.
    let flat=try await one(plain,0,2),box=try await Shot(Movie.make(pressed(flat,1,0.2,0.9)),0.5),bare=try await Shot(Movie.make(flat),0.5)
    check(Shot.worst(box,bare)<=2 && box.at(238,500)==0 && box.at(242,2)>0.45,"pasy i brzegi \(Shot.worst(box,bare))")
    // A film stored on its side, then the tall format with the point outside the visible part.
    let lying=try await one(side,0,1),bent=try await Shot(Movie.make(pressed(lying,0.8,0.5,0.1)),0.5),straight=try await Shot(Movie.make(lying),0.5)
    check(bent.detail(0.5,0.1)>straight.detail(0.5,0.1)*0.95 && bent.detail(0.5,0.9)<straight.detail(0.5,0.9)*0.6,"środek po obrocie")
    var tall=pressed(p,0.8,0.5,0.15);tall.format = .tall;var none=p;none.format = .tall
    let up=try await Shot(Movie.make(tall),0.5),flatUp=try await Shot(Movie.make(none),0.5)
    check(up.w==1080 && up.detail(0.5,0.15)>flatUp.detail(0.5,0.15)*0.95 && up.detail(0.5,0.9)<flatUp.detail(0.5,0.9)*0.6,"środek w 9:16")
    // The same place of the picture in both formats is blurred alike. The tall frame shows it 1.78 times larger.
    var far=pressed(p,0.6,0.1,0.5);let wideShot=try await Shot(Movie.make(far),0.5);far.format = .tall;let tallShot=try await Shot(Movie.make(far),0.5)
    let a=wideShot.detail(0.6,0.5)/sharp.detail(0.6,0.5),b=tallShot.detail(0.5+0.1/0.3164,0.5)/flatUp.detail(0.5+0.1/0.3164,0.5)
    check(abs(a-b)<0.12 && a<0.9,"zgodność formatów \(a) \(b)")
    print("OK • pęd: ostry środek, rozmyte brzegi, czarne pasy, obrócony film, 9:16, środek poza kadrem")

    // 5: a split or a trim in the middle of a growing blur changes nothing.
    var grow=try await one(fine,0,2,1.5){$0.speedEnd=0.5;$0.rush=0.1;$0.rushEnd=0.9;$0.rushX=0.3}
    let whole=try await Movie.make(grow),at=grow.length*0.55;var halves=grow;try halves.cut(0,at,.split)
    check(same(halves.clips[0].rushEnd,halves.clips[1].rush) && same(halves.clips[0].rushEnd,0.1+0.8*0.55) && halves.clips[1].rushEnd==0.9 && halves.clips[1].rushX==0.3,"siła na cięciu")
    let two=try await Movie.make(halves)
    for t in [0.1,at-0.03,at+0.03,grow.length-0.05] {let k=(t*30).rounded()/30;check(try Shot.worst(Shot(whole,k),Shot(two,k))<=6,"skok pędu przy \(k)")}
    var trimmed=grow;try trimmed.cut(0,0.5,.first);check(same(trimmed.clips[0].rush,grow.clips[0].rushing(at:0.5)) && trimmed.clips[0].rushEnd==0.9,"skrócenie")
    print("OK • podział i skrócenie bez skoku pędu")

    // 6: saving.
    let file=dir.appendingPathComponent("r.lumora")
    try grow.save(file);check(try Project.open(file)==grow.stamped && Project.open(file).version==7,"zapis efektów")
    let fresh=try await one(fine,0,2);try fresh.save(file)
    var text=String(decoding:try Data(contentsOf:file),as:UTF8.self);check(try Project.open(file).version==2,"bez efektu stary format")
    for k in ["blend","rush","rushEnd","rushX","rushY"] {text=text.replacingOccurrences(of:"\"\(k)\":[0-9.]+,?",with:"",options:.regularExpression)}
    text=text.replacingOccurrences(of:",}",with:"}")
    check(!text.contains("rush") && !text.contains("blend"),"stary zapis");try Data(text.utf8).write(to:file);check(try Project.open(file)==fresh.stamped,"projekt z 0.7.3")
    for bad in [{$0.blend=1.1},{$0.rush = -0.1},{$0.rushX = .nan},{$0.rushEnd=2},{$0.rushY=3}] as [(inout Clip)->Void] {var x=grow;bad(&x.clips[0]);check(await fails{try x.validate()},"błędne dane")}
    var other=grow;other.clips[0].blend=0.3;check(!other.sameCuts(grow),"smuga buduje film od nowa")
    var quiet=try await one(bar,0,4,1){$0.blend=0.5};quiet.clips[0].muted=false;try quiet.detachSound(0);check(!quiet.layers[0].clip.blurred,"dźwięk bez rozmycia")
    print("OK • zapis, starszy projekt, błędne dane")

    // 7: both renderers agree.
    func close(_ p:Project,_ t:Double) async throws->Int {try await Shot.worst(Shot(Movie.make(p,fine:true),t),Shot(Movie.make(p,fine:true,cpu:true),t))}
    let ride=try await one(bar,0,4.5,4){$0.blend=1;$0.rush=0.7;$0.rushEnd=0.7},d1=try await close(ride,0.5),d2=try await close(pressed(p,0.7),0.5)
    check(d1<=6 && d2<=6,"Metal i CPU różnią się o \(d1) i \(d2)")
    print("OK • Metal i CPU różnią się najwyżej o \(max(d1,d2)) z 255")

    // The assistant.
    grow=try await one(bar,0,4.4);let desk=Desk(grow),helper=Assistant(host:desk)
    func call(_ n:String,_ d:[String:Any]=[:]) async throws->[String:Any] {
        let r=await helper.call(n,n=="odczytaj_montaz" ? d:d.merging(["wersja":try desk.reach().revision]){a,_ in a}),t=((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""
        if r["isError"] as? Bool==true {throw Failure.message(t)}
        return (try? JSONSerialization.jsonObject(with:Data(t.utf8)) as? [String:Any]) ?? r
    }
    func propose(_ list:[[String:Any]]) async throws->Proposal {desk.got=nil;_=try await call("zaproponuj_zmiany",["tytul":"Pęd","uzasadnienie":"x","zmiany":list]);return desk.got!}
    func part(_ a:Double,_ b:Double,_ v:Double,_ more:[String:Any]=[:])->[String:Any] {more.merging(["od":a,"do":b,"start":v,"koniec":v]){x,_ in x}}
    var r=try await propose([["typ":"predkosc","element":"1","odcinki":[part(0,2,3,["smuga":0.6,"ped_start":0.2,"ped_koniec":0.5]),part(2,4.4,1)]]])
    var c=r.result.clips
    check(desk.project==grow && r.base==grow && c.count==2 && c[0].speed==3 && c[0].blend==0.6 && c[0].rush==0.2 && c[0].rushEnd==0.5 && !c[1].blurred,"zjazd ze smugą \(c)")
    check(r.lines==["Ujęcie 1 • prędkość 00:00.000–00:02.000: 3×, smuga 60%, pęd 20% → 50%"],"opis \(r.lines)")
    // Blur alone, at a speed that already holds.
    desk.project=r.result
    r=try await propose([["typ":"predkosc","element":"2","odcinki":[part(1,2,1,["smuga":0.3,"ped_koniec":0.4])]]]);c=r.result.clips
    check(c.count==4 && c[2].blend==0.3 && c[2].rush==0 && c[2].rushEnd==0.4 && !c[3].blurred && c[2].speed==1,"samo rozmycie odcinka")
    check(r.lines==["Ujęcie 2 • 00:01.000–00:02.000: smuga 30%, pęd 0% → 40%",Blur.faint],"opis rozmycia \(r.lines)")
    r=try await propose([["typ":"rozmycie","element":"1","smuga":0.5,"srodek_y":0.45]]);c=r.result.clips
    check(c.count==2 && c[0].blend==0.5 && c[0].rush==0.2 && c[0].rushEnd==0.5 && c[0].rushX==0.5 && c[0].rushY==0.45 && r.lines==["Ujęcie 1 • smuga 50%, środek pędu 50% od lewej, 45% od góry"],"pominięte pola zostają \(r.lines)")
    r=try await propose([["typ":"rozmycie","element":"2","smuga":0.5],["typ":"predkosc","element":"2","odcinki":[part(0,1.2,4)]]])
    check(r.result.clips.count==3 && r.result.clips[1...2].allSatisfy{$0.blend==0.5} && !r.lines.contains(Blur.faint),"rozmycie i prędkość razem \(r.lines)")
    let twice:[String:Any]=["typ":"rozmycie","element":"1","smuga":0.1]
    for wrong in [[twice,twice],[twice,["typ":"predkosc","element":"1","odcinki":[part(0,0.5,2,["smuga":0.5])]]],[["typ":"rozmycie","element":"1"]],[["typ":"rozmycie","element":"1","smuga":2]],[["typ":"rozmycie","element":"1","smuga":true]],[["typ":"rozmycie","element":"1","moc":1]],
        [["typ":"rozmycie","element":"1","smuga":0.6]],[["typ":"predkosc","element":"1","odcinki":[part(0,0.5,2,["srodek_x":0.5])]]]] as [[[String:Any]]] {
        check(await fails{_=try await propose(wrong)},"przyjęto \(wrong)")
    }
    // An overlay stays in place when only blur changes under it.
    var veiled=desk.project;try veiled.addOverlay(veiled.library[0],from:0,to:0.5,at:1);desk.project=veiled
    r=try await propose([["typ":"rozmycie","element":"P1","ped_start":0.3,"ped_koniec":0.3],["typ":"predkosc","element":"2","odcinki":[part(0,2.4,1,["smuga":0.2])]]])
    check(r.result.layers[0].clip.rush==0.3 && r.result.clips[1].blend==0.2,"przebitka i ujęcie pod nią")
    check(await fails{_=try await propose([["typ":"predkosc","element":"2","odcinki":[part(0,2.4,2,["smuga":0.2])]]])},"prędkość pod przebitką")
    let item=(try await call("odczytaj_montaz")["elementy"] as! [[String:Any]])[0]["rozmycie"] as! [String:Double]
    check(item==["smuga":0.6,"ped_start":0.2,"ped_koniec":0.5,"srodek_x":0.5,"srodek_y":0.5],"odczyt rozmycia \(item)")
    // Movement is measured without blur.
    desk.project=try await one(bar,0,4.4,2);var fuzzy=desk.project;fuzzy.clips[0].blend=1;fuzzy.clips[0].rush=1;fuzzy.clips[0].rushEnd=1
    let before=try await call("zmierz_obraz",["elementy":["1"],"przebieg":true])["przebieg"] as! NSArray
    desk.project=fuzzy;let after=try await call("zmierz_obraz",["elementy":["1"],"przebieg":true])["przebieg"] as! NSArray
    check(before==after && before.count>5,"przebieg bez rozmycia")
    // Near the end of the range an open shutter would show the forbidden rest.
    desk.range=0..<1
    check(await fails{_=try await call("pokaz_klatki",["element":"1","czasy":[29.0/30]])},"klatka sięga poza zakres")
    _=try await call("pokaz_klatki",["element":"1","czasy":[0.9]]);desk.range=nil
    print("OK • asystent: smuga i pęd na odcinkach, całe ujęcie, odmowy, pomiar bez rozmycia")
}
