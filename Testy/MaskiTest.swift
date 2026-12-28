import Foundation
import AVFoundation
import CoreImage
import simd

private func far(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->Double {let d=simd_abs(a-b);return max(d.x,d.y,d.z)}
private func v(_ c:RGB)->SIMD3<Double> {SIMD3(c.0,c.1,c.2)}
@MainActor private final class Desk:AssistantHost {
    var project:Project,got:Proposal?
    var framesAllowed:Bool {false}
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    init(_ p:Project){project=p}
    func reach() throws->Reach {Reach(project,nil)}
    func receive(_ p:Proposal) throws {got=p}
    func log(_ t:String){}
}
@MainActor func testMasks(_ dir:URL) async throws {
    let wide=CGSize(width:1600,height:900)
    var up=Mask.fresh(.gradient);up.y=0.5;up.soft=0.2
    check(up.first.weight(0.3,0.1,wide)==1 && up.first.weight(0.3,0.9,wide)==0 && same(up.first.weight(0.9,0.5,wide),0.5),"gradient u góry")
    var side=up;side.angle=90;side.x=0.5
    check(side.first.weight(0.9,0.5,wide)==1 && side.first.weight(0.1,0.5,wide)==0,"gradient w prawo")
    var spot=Mask.fresh(.oval);spot.width=0.4;spot.height=0.4;spot.soft=0.5
    check(spot.first.weight(0.5,0.5,wide)==1 && spot.first.weight(0.71,0.5,wide)==0 && spot.first.weight(0.69,0.5,wide)>0 && spot.first.weight(0.5,0.71,wide)==0,"owal")
    var turned=spot;turned.width=0.8;turned.height=0.2;turned.angle=90
    check(turned.first.weight(0.5,0.9,wide)>0.1 && turned.first.weight(0.7,0.5,wide)==0,"obrócony owal")
    var out=spot;out.invert=true
    check(out.first.weight(0.5,0.5,wide)==0 && same(out.first.weight(0.6,0.55,wide)+spot.first.weight(0.6,0.55,wide),1),"odwrócenie")
    // Core Image draws exactly the formula, on both renderers, also in a tall picture.
    var skew=up;skew.angle = -37;skew.x=0.3;skew.y=0.6;skew.soft=0.7
    var lean=spot;lean.angle=25;lean.x=0.4;lean.y=0.3;lean.width=0.9;lean.soft=1
    var sharp=spot;sharp.soft=0;sharp.invert=true
    let frame=CGRect(x:0,y:0,width:480,height:270)
    for shown in [frame,CGRect(x:164,y:0,width:152,height:270)] {
        for m in [up,side,spot,turned,out,skew,lean,sharp] {
            for (name,c) in [("Metal",Renderer.gpu),("CPU",Renderer.software)] {
                var p=[UInt8](repeating:0,count:480*270*4)
                c.render(m.first.image(shown,frame),toBitmap:&p,rowBytes:480*4,bounds:frame,format:.RGBA8,colorSpace:nil)
                for y in stride(from:3,to:270,by:13) {for x in stride(from:Int(shown.minX)+3,to:Int(shown.maxX),by:11) {
                    let u=(Double(x)+0.5-shown.minX)/shown.width,w=(Double(y)+0.5)/270,want=m.first.weight(u,w,shown.size)
                    // A hard edge may move by half a pixel.
                    let near=[-0.6,0.6].flatMap{(d:Double)->[Double] in [m.first.weight(u+d/Double(shown.width),w,shown.size),m.first.weight(u,w+d/270,shown.size)]}
                    let slack=max(abs(near.max()!-want),abs(near.min()!-want))+0.012
                    check(abs(Double(p[(y*480+x)*4])/255-want)<slack,"\(name) \(m.kind) \(x) \(y): \(p[(y*480+x)*4]) zamiast \(want*255)")
                }}
            }
        }
    }
    print("OK • maski: gradient, owal, obrót, odwrócenie, wzór zgodny z obrazem na Metal i CPU")

    let sky=SIMD3(0.55,0.68,0.85),wood=SIMD3(0.20,0.30,0.14)
    func scene(_ y:Double)->RGB {let c=y<0.5 ? sky:wood;return (c.x,c.y,c.z)}
    let film=dir.appendingPathComponent("kadr.mov"),tall=dir.appendingPathComponent("pion.mov")
    try await Lab.film(film,times:Lab.even(60,2000,60000),end:time(2),size:(640,360),color:{_ in (0,0,0)},pixel:{_,y in scene(Double(y)/360)})
    try await Lab.film(tall,times:Lab.even(60,2000,60000),end:time(2),size:(180,320),color:{_ in (0,0,0)},pixel:{_,y in scene(Double(y)/320)})
    let a=try await Movie.probe(film),b=try await Movie.probe(tall)
    var p=Project();p.addSource(a);p.addSource(b);try p.appendExcerpt(a,from:0,to:2);try p.appendExcerpt(b,from:0,to:2)
    let plain=p
    var dark=up;dark.soft=0.1;dark.y=0.45;dark.grade.exposure = -1.2;dark.grade.bands=Bands.set([],5){$0.saturation=0.4}
    var glow=spot;glow.x=0.3;glow.y=0.8;glow.width=0.5;glow.height=0.5;glow.grade.exposure=0.8;glow.grade.temperature=0.4
    var look=Grade();look.exposure=0.5;look.masks=[dark,glow]
    p.clips[0].grade=look;p.clips[1].grade=look
    func want(_ raw:SIMD3<Double>,_ x:Double,_ y:Double,_ s:CGSize)->SIMD3<Double> {
        var c=raw
        for m in look.masks {let w=m.first.weight(x,y,s);c=c*(1-w)+Grader(m.grade)(c)*w}
        var whole=look;whole.masks=[]
        return Grader(whole)(c)
    }
    let gpu=try await Movie.make(p,preview:true),cpu=try await Movie.make(p,preview:true,cpu:true),none=try await Movie.make(plain)
    let file=dir.appendingPathComponent("maski.mov");try await Movie.make(p).export(file,protecting:Array(p.paths))
    let store=ProxyStore(folder:dir.appendingPathComponent("P"))
    let light=try await Movie.make(p,proxies:[film.path:try await ProxyMaker.make(film.path,ProxyKind(),in:store)],preview:true)
    let sent=AVURLAsset(url:file)
    for (at,m) in [(0.5,a),(2.5,b)] {
        let media=try await MediaCache.shared.get(m.path),box=Probe.picture(media)
        for (x,y) in [(0.5,0.1),(0.2,0.3),(0.3,0.8),(0.42,0.8),(0.9,0.9),(0.5,0.44)] {
            let fx=box.minX+x*box.width,fy=box.minY+y*box.height
            let raw=v(try Lab.look(none,at,x:fx,y:fy)),goal=want(raw,x,y,CGSize(width:box.width*1920,height:box.height*1080))
            let g=v(try Lab.look(gpu,at,x:fx,y:fy)),c=v(try Lab.look(cpu,at,x:fx,y:fy)),e=v(try Lab.look(sent,at,x:fx,y:fy)),q=v(try Lab.look(light,at,x:fx,y:fy))
            check(far(g,goal)<0.02 && far(g,c)<0.012 && far(g,e)<0.03 && far(g,q)<0.04,"\(at) \(x) \(y): wzór \(goal), Metal \(g), CPU \(c), eksport \(e), proxy \(q)")
        }
    }
    // A sky made too bright by the whole picture comes back, because masks work first.
    var strong=Grade();strong.exposure=1.5
    p.clips[0].grade=strong;gpu.grades.set(p);let burnt=v(try Lab.look(gpu,0.5,x:0.5,y:0.1))
    var hold=up;hold.grade.exposure = -1.5;strong.masks=[hold];p.clips[0].grade=strong;gpu.grades.set(p)
    let kept=v(try Lab.look(gpu,0.5,x:0.5,y:0.1));check(burnt.z>0.99 && far(kept,sky)<0.03,"odzyskane niebo \(burnt) \(kept)")
    gpu.grades.compare = .original;check(far(v(try Lab.look(gpu,0.5,x:0.5,y:0.1)),sky)<0.02,"przed, bez masek");gpu.grades.compare = .graded
    print("OK • maski w poziomie i pionie: podgląd, CPU, eksport i proxy zgodne ze wzorem")

    p.clips[0].grade=look
    let saved=dir.appendingPathComponent("maski.lumora");try p.save(saved)
    let read=try Project.open(saved);check(read==p.stamped && read.version==5 && read.clips[0].grade==look,"zapis masek")
    var back=read;for i in 0...1 {back.clips[i].grade.masks=[]}
    back.clips[0].grade.exposure=1;check(back.stamped.version==3,"bez masek znów format 3");try back.save(saved)
    let old=String(decoding:try Data(contentsOf:saved),as:UTF8.self).replacingOccurrences(of:"\"masks\":[],",with:"").replacingOccurrences(of:",\"masks\":[]",with:"")
    check(!old.contains("masks"),"stary zapis");try Data(old.utf8).write(to:saved);check(try Project.open(saved)==back.stamped,"projekt z 0.7.1")
    var cut=p;try cut.cut(0,1,.split);check(cut.clips[0].grade==look && cut.clips[1].grade==look,"podział zachowuje maski")
    func bad(_ f:(inout Mask)->Void)->Bool {var m=up;f(&m);var g=Grade();g.masks=[m];return !g.valid}
    check(bad{$0.x=2} && bad{$0.x = .nan} && bad{$0.width=0} && bad{$0.grade.lut="/a.cube"} && bad{$0.grade.masks=[Mask.fresh(.oval)]} && bad{$0.grade.contrast=3},"błędne maski")
    var many=Grade();many.masks=[Mask](repeating:up,count:Mask.most+1);check(!many.valid,"za dużo masek")
    print("OK • zapis masek, starsze projekty, podział ujęcia, błędne dane")

    let desk=Desk(plain),s=Assistant(host:desk)
    func ask(_ n:String,_ d:[String:Any]) async throws->[String:Any] {
        let r=await s.call(n,d.merging(["wersja":Reach(desk.project,nil).revision]){$1}),t=((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""
        if r["isError"] as? Bool==true {throw Failure.message(t)}
        return try JSONSerialization.jsonObject(with:Data(t.utf8)) as! [String:Any]
    }
    func n(_ x:Any?)->Double {(x as? NSNumber)?.doubleValue ?? .nan}
    let zones:[[String:Any]]=[["nazwa":"niebo","x":0,"y":0,"szerokosc":1,"wysokosc":0.35],["nazwa":"las","x":0,"y":0.6,"szerokosc":1,"wysokosc":0.4]]
    func both(_ r:[String:Any])->[Double] {(((r["pomiary"] as! [[String:Any]])[0]["strefy"] as! [[String:Any]])).map{n($0["jasnosc"])}}
    let was=both(try await ask("zmierz_obraz",["elementy":["1"],"strefy":zones]))
    let one:[String:Any]=["typ":"gradient","y":0.5,"miekkosc":0.1,"korekcja":["ekspozycja":-1]]
    let now=both(try await ask("zmierz_obraz",["elementy":["1"],"strefy":zones,"korekcja":["maski":[one]]]))
    check(now[0]<was[0]-0.12 && same(now[1],was[1],0.004) && desk.project==plain,"próba maski na niebie \(was) \(now)")
    _=try await ask("zaproponuj_zmiany",["tytul":"Niebo","uzasadnienie":"Za jasne","zmiany":[["typ":"kolor","element":"1","korekcja":["maski":[one]]]]])
    check(desk.got!.lines==["Ujęcie 1 • nowe miejsce 1 (gradient): ekspozycja +0.00 → -1.00"] && desk.got!.result.clips[0].grade.masks[0].grade.exposure == -1,"propozycja maski \(desk.got!.lines)")
    // The user's masks come back exact when the assistant repeats them, and a dropped one is named.
    var mine=glow;mine.x=0.123456789;desk.project.clips[0].grade.masks=[mine,dark]
    let r=try await s.call("odczytaj_montaz",[:]),t=((r["content"] as! [[String:Any]])[0]["text"] as! String)
    let seen=((try JSONSerialization.jsonObject(with:Data(t.utf8)) as! [String:Any])["elementy"] as! [[String:Any]])[0]["korekcja"] as! [String:Any]
    let list=seen["maski"] as! [[String:Any]];check(list.count==2 && list[0]["typ"] as! String=="owal","odczyt masek \(list)")
    _=try await ask("zaproponuj_zmiany",["tytul":"Kontrast","uzasadnienie":"Test","zmiany":[["typ":"kolor","element":"1","korekcja":["kontrast":0.2,"maski":list]]]])
    check(desk.got!.result.clips[0].grade.masks==[mine,dark] && desk.got!.lines==["Ujęcie 1 • Światło: kontrast +0.00 → +0.20"],"maski użytkownika \(desk.got!.lines)")
    _=try await ask("zaproponuj_zmiany",["tytul":"Mniej","uzasadnienie":"Test","zmiany":[["typ":"kolor","element":"1","korekcja":["maski":[list[0]]]]]])
    check(desk.got!.lines==["Ujęcie 1 • usunięte miejsce 2 (gradient)"],"usunięta maska \(desk.got!.lines)")
    for wrong in [["typ":"kwadrat","korekcja":["ekspozycja":1]],["typ":"owal"],["typ":"owal","x":3,"korekcja":["ekspozycja":1]],["typ":"gradient","szerokosc":0.5,"korekcja":["ekspozycja":1]],["typ":"owal","odwroc":1,"korekcja":["ekspozycja":1]],["typ":"owal","korekcja":["maski":[one]]],["typ":"owal","korekcja":["lut":"a"]]] as [[String:Any]] {
        check(await fails{_=try await ask("zmierz_obraz",["elementy":["2"],"korekcja":["maski":[wrong]]])},"przyjęto \(wrong)")
    }
    check(await fails{_=try await ask("zmierz_obraz",["elementy":["2"],"korekcja":["maski":[[String:Any]](repeating:one,count:Mask.most+1)]])},"za dużo masek")
    print("OK • asystent mierzy i proponuje maski, nie gubi masek użytkownika")

    // Four masks and a grade in full HD.
    look.masks=[dark,glow,dark,glow];look.masks[2].grade.contrast=0.2;look.masks[3].grade.tint=0.1;p.clips[0].grade=look
    var pixels:CVPixelBuffer?
    CVPixelBufferCreate(nil,1920,1080,kCVPixelFormatType_32BGRA,[kCVPixelBufferIOSurfacePropertiesKey:[:],kCVPixelBufferMetalCompatibilityKey:true] as CFDictionary,&pixels)
    let full=CGRect(x:0,y:0,width:1920,height:1080)
    func speed(_ cpu:Bool) async throws->Double {
        let step=try await Movie.make(p,cpu:cpu).video.instructions[0] as! Step,context=cpu ? Renderer.software:Renderer.gpu
        var start=Date()
        for i in 0..<34 {
            if i==4 {start=Date()}
            autoreleasepool{context.render(Renderer.compose(pixels,step,full),to:pixels!,bounds:full,colorSpace:nil)}
        }
        return Date().timeIntervalSince(start)*1000/30
    }
    let fast=try await speed(false),slow=try await speed(true)
    print(String(format:"Klatka 1080p z 4 maskami: Metal %.1f ms, CPU %.1f ms.",fast,slow));check(fast<33,"maski za wolne na 30 kl./s")
}
