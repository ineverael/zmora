import Foundation
import AVFoundation
import CoreImage
import AppKit

private func near(_ c:RGB,_ w:RGB,_ e:Double=0.05)->Bool {max(abs(c.0-w.0),abs(c.1-w.1),abs(c.2-w.2))<e}
// A small copy of one finished frame.
private func grid(_ m:Movie,_ t:Double,_ w:Int = 64,_ h:Int = 36) throws->[Double] {
    let g = AVAssetImageGenerator(asset:m.asset);g.videoComposition = m.video;g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
    let i = try g.copyCGImage(at:time(t),actualTime:nil);var p = [UInt8](repeating:0,count:w*h*4)
    let c = CGContext(data:&p,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.interpolationQuality = .medium;c.draw(i,in:CGRect(x:0,y:0,width:w,height:h))
    return p.enumerated().filter{$0.offset%4 != 3}.map{Double($0.element)/255}
}
private func far(_ a:[Double],_ b:[Double])->Double {var sum = 0.0;for (x,y) in zip(a,b) {sum += abs(x-y)};return sum/Double(a.count)}
// The small pictures of effects: each differs from the frame, those that move do move, and nothing leaves the frame's size.
func testTrickShots() throws {
    let area = CGRect(x:0,y:0,width:160,height:90)
    func picture(_ shift:Int)->CIImage {
        var p = [UInt8](repeating:255,count:160*90*4)
        for y in 0..<90 {for x in 0..<160 {let k = (y*160+x)*4,on = ((x+shift)/11+y/7)%2==0;p[k] = UInt8(40+x);p[k+1] = on ? 190:60;p[k+2] = UInt8(60+y)}}
        return CIImage(bitmapData:Data(p),bytesPerRow:640,size:area.size,format:.RGBA8,colorSpace:nil)
    }
    let half = CIImage(color:.white).cropped(to:CGRect(x:0,y:0,width:80,height:90)).composited(over:CIImage(color:.black).cropped(to:area))
    let shot = TrickShot(base:picture(0),old:[picture(5),picture(10),picture(15)],area:area,person:half)
    func pixels(_ i:CIImage)->[Double] {var out = [UInt8](repeating:0,count:160*90*4);Renderer.gpu.render(i,toBitmap:&out,rowBytes:640,bounds:area,format:.RGBA8,colorSpace:nil);return out.map{Double($0)/255}}
    let plain = pixels(shot.base)
    for k in Trick.Kind.allCases {
        let i = shot.still(k);check(i.extent==area,"miniatura \(k.word): wymiar \(i.extent)")
        let d = far(pixels(i),plain);check(d>0.008,"miniatura \(k.word) nie różni się od klatki: \(d)")
        guard TrickShot.moves(k) else {continue}
        let all = (0..<TrickShot.frames).map{pixels(shot.moving(k,$0))};check(all.dropFirst().contains{far($0,all[0])>0.004},"\(k.word) stoi w miejscu")
        // Bright flashes in the list stay as rare as in the film.
        let light = all.map{$0.reduce(0,+)},jumps = zip(light,light.dropFirst()).filter{abs($0-$1)>0.1*light[0]}.count;if k == .strobe {check(jumps<=8,"stroboskop w liście: \(jumps) skoków")}
    }
    // At the start of a recording there are no earlier frames.
    check(TrickShot(base:shot.base,old:[],area:area,person:nil).still(.echo).extent==area,"echo bez wcześniejszych klatek")
    print("OK • miniatury efektów")
}
// Every effect and every moving transition: seen, only when it should be, the same on both renderers.
func testTricks(_ dir:URL) async throws {
    try testTrickShots()
    let u = dir.appendingPathComponent("a.mov"),v = dir.appendingPathComponent("b.mov")
    // Lighter to the right, with a bright field near the top, so movement, mirrors and rays can be seen.
    @Sendable func scene(_ blue:Double)->(Int,Int)->RGB {{x,y in y<50 && x>200 ? (0.95,0.95,0.9):((x/20+y/20)%2==0 ? (0.15+0.5*Double(x)/320,0.35,blue):(0.5,0.25+0.4*Double(y)/180,0.2))}}
    async let one:Void = Lab.film(u,times:Lab.even(120,1000,30000),end:time(4),hz:{_ in 440},color:{_ in (0,0,0)},pixel:scene(0.3))
    async let two:Void = Lab.film(v,times:Lab.even(120,1000,30000),end:time(4),hz:{_ in 440},color:{_ in (0,0,0)},pixel:scene(0.8))
    _ = try await (one,two)
    let a = try await Movie.probe(u),b = try await Movie.probe(v);var p = Project();p.addSource(a);p.addSource(b);p.fps = 30
    try p.appendExcerpt(a,from:0.5,to:3.5);try p.appendExcerpt(b,from:0.5,to:3.5)
    let plain = try await Movie.make(p),later = try grid(plain,2.5),shown = try await Movie.make(p,preview:true)
    // A strobe, a glitch and lightning are not seen at every moment.
    for k in Trick.Kind.allCases where k.group != .person && k != .echo {
        var q = p,t = Trick(k,0.8);if k.timed {t.hits = q.clips[0].pinned([1.17])};if k == .strobe {t.hits = []}
        q.clips[0].tricks = [t];try q.validate()
        let m = try await Movie.make(q),c = try await Movie.make(q,cpu:true),x = k == .push ? 1.5:1.2,now = try grid(m,x),same = try grid(plain,x)
        check(far(now,same)>0.004,"nie widać: \(k) \(far(now,same))")
        let gap = far(now,try grid(c,x));try check(gap<0.02,"Metal i procesor: \(k) \(gap)")
        if k.timed {try check(far(grid(m,1.0),grid(plain,1.0))<0.002,"za wcześnie: \(k)")}
        try check(far(grid(m,4.5),grid(plain,4.5))<0.002,"drugie ujęcie bez zmian: \(k)")
        if k.timed && k != .push {try check(far(grid(m,2.5),later)<0.004,"nie znika: \(k)")}
        // Hidden on the "before" side, and drawn the same at the same time again.
        let v = try await Movie.make(q,preview:true);check(far(try grid(v,x),try grid(shown,x))>0.004,"podgląd: \(k)")
        v.grades.compare = .original;check(far(try grid(v,x),try grid(shown,x))<0.002,"przed: \(k)")
        try check(far(grid(m,x),now)<0.001,"powtarzalne: \(k)")
    }
    print("OK • pogoda, ruch, akcenty i styl: widać je tylko w swoim ujęciu i chwili, Metal i procesor")

    // Moments stay with the picture through cuts, speed, sliding and another film in the place.
    var q = p;q.clips[0].tricks = [Trick(.flash,1,hits:q.clips[0].pinned([1,2]))]
    check(q.clips[0].hits(q.clips[0].tricks[0]).map{($0*100).rounded()}==[100,200],"chwile")
    var c = q.clips[0];c.speed = 2;c.speedEnd = 2;check(c.hits(c.tricks[0]).map{($0*100).rounded()}==[50,100],"prędkość")
    c = q.clips[0].part(1.5,3);check(c.hits(c.tricks[0]).map{($0*100).rounded()}==[50],"część")
    var r = q;try r.replace(0,with:b,from:0.2);try check(r.clips[0].hits(r.clips[0].tricks[0]).map{($0*100).rounded()}==[100,200] && r.clips[0].path==b.path,"podmiana \(r.clips[0].tricks)")
    let m = try await Movie.make(q);try check(Lab.look(m,1.02).0>0.8 && far(grid(m,1.8),grid(plain,1.8))<0.01,"dwa błyski")
    check(q.sameCuts(p) && q != p,"zwykły efekt nie buduje filmu od nowa")
    for (bad,why) in [([Trick(.snow,0)],"siła"),([Trick(.snow),Trick(.snow)],"dwa razy"),([Trick(.flash,side:1)],"strona"),([Trick(.flash,behind:true)],"za osobą"),([Trick(.snow,hits:[1])],"chwile"),([Trick(.flash,hits:[2,1])],"kolejność")] {
        var x = p;x.clips[0].tricks = bad;check(await fails{try x.validate()},"przyjęte: "+why)
    }
    check(Trick.calmed([0,0.1,0.2,0.34,0.5,0.7])==[0,0.34,0.7],"najwyżej trzy na sekundę")
    print("OK • chwile efektów idą za obrazem: cięcie, prędkość, podmiana")

    // The echo reads earlier frames.
    let w = dir.appendingPathComponent("c.mov")
    try await Lab.film(w,times:Lab.even(90,1000,30000),end:time(3),hz:{_ in 440},color:{k in k<45 ? (0.9,0.9,0.9):(0.1,0.1,0.1)})
    let d = try await Movie.probe(w);var e = Project();e.addSource(d);try e.appendExcerpt(d,from:0,to:3);let bare = try await Movie.make(e)
    var g = e;g.clips[0].tricks = [Trick(.echo,1)];check(!g.sameCuts(e),"echo buduje film od nowa")
    let trail = try await Movie.make(g),x = try Lab.look(trail,1.55).0,y = try Lab.look(bare,1.55).0
    try check(x>y+0.1 && abs(Lab.look(trail,2.5).0-0.1)<0.05 && abs(Lab.look(trail,0.02).0-0.9)<0.05,"echo \(x) \(y)")
    print("OK • echo ruchu")

    // Transitions: the old picture before, the new one after, something else between, one length.
    for k in Join.Kind.moving {
        var q = p;q.clips[1].join = Join(kind:k,length:0.6);try q.validate();try check(q.length==p.length,"długość")
        let m = try await Movie.make(q),c = try await Movie.make(q,cpu:true),mid = try grid(m,3.02)
        try check(far(grid(m,2.6),grid(plain,2.6))<0.002 && far(grid(m,3.4),grid(plain,3.4))<0.002,"poza przejściem: \(k)")
        try check(far(mid,grid(plain,2.9))>0.03 && far(mid,grid(plain,3.1))>0.03,"w środku: \(k)")
        try check(far(mid,grid(c,3.02))<0.02,"Metal i procesor: \(k) \(far(mid,grid(c,3.02)))")
    }
    print("OK • przerzut, zoom, obrót, glitch i przepalenie")

    // Kept in the project, and only there where they are used.
    let desk = try JSONEncoder().encode(p.stamped);try check(p.stamped.version<17,"wersja bez efektów")
    q.clips[1].join = Join(kind:.whip,length:0.5);_ = try q.addTitle("Las",at:1);q.titles[0].behind = true;q.clips[0].tricks.append(Trick(.snow,0.7,side:-0.5,behind:true))
    let saved = q.stamped,back = try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(saved))
    try check(saved.version==17 && back==saved,"zapis i odczyt");try back.validate()
    // Files from before 2.0 know nothing of these fields.
    var old = try JSONSerialization.jsonObject(with:desk) as! [String:Any]
    old["clips"] = (old["clips"] as! [[String:Any]]).map{var c = $0;c["tricks"] = nil;return c}
    let first = try JSONDecoder().decode(Project.self,from:JSONSerialization.data(withJSONObject:old));try check(first.clips.allSatisfy{$0.tricks.isEmpty},"stary projekt")
    var t = try JSONSerialization.jsonObject(with:JSONEncoder().encode(q.titles[0])) as! [String:Any];t["behind"] = nil
    try check(!(JSONDecoder().decode(Title.self,from:JSONSerialization.data(withJSONObject:t))).behind,"stary napis")
    print("OK • zapis, starsze projekty")
}
// A drawn figure is enough for macOS to find a person.
func testPeople(_ dir:URL) async throws {
    let w = 640,h = 360
    func still(_ person:Bool)->CGImage {
        let c = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        for x in 0..<32 {for y in 0..<18 {c.setFillColor(CGColor(red:(x+y)%2==0 ? 0.25:0.55,green:0.5,blue:0.35,alpha:1));c.fill(CGRect(x:x*20,y:y*20,width:20,height:20))}}
        if person {
            NSGraphicsContext.current = NSGraphicsContext(cgContext:c,flipped:false)
            ("🧍🏻‍♂️" as NSString).draw(at:NSPoint(x:10,y:0),withAttributes:[.font:NSFont.systemFont(ofSize:280)]);NSGraphicsContext.current = nil
        }
        return c.makeImage()!
    }
    let who = still(true),all = CGRect(x:0,y:0,width:w,height:h)
    // The figure stands on the left. Its head is up, also when the picture is drawn without the graphics card.
    for cpu in [false,true] {
        guard let m = People.find(CIImage(cgImage:who,options:[.colorSpace:NSNull()]),all,fine:false,cpu:cpu) else {check(false,"maska");return}
        var o = [UInt8](repeating:0,count:64*36*4);Renderer.gpu.render(m.transformed(by:CGAffineTransform(scaleX:0.1,y:0.1)),toBitmap:&o,rowBytes:256,bounds:CGRect(x:0,y:0,width:64,height:36),format:.RGBA8,colorSpace:nil)
        func on(_ x:Int,_ y:Int)->Bool {o[(y*64+x)*4]>127}
        check(on(16,8) && on(16,18) && on(16,29) && !on(16,1) && !on(16,35) && !on(5,18) && !on(40,18),"maska osoby, procesor \(cpu)")
        let wide = {(y:Int) in (0..<64).filter{on($0,y)}.count};check(wide(18)>wide(8),"głowa u góry")
    }
    // The same figure in a film.
    let raw = who.dataProvider!.data! as Data,row = who.bytesPerRow,u = dir.appendingPathComponent("osoba.mov")
    try await Lab.film(u,times:Lab.even(30,1000,15000),end:time(2),size:(w,h),color:{_ in (0,0,0)},pixel:{x,y in let i = y*row+x*4;return (Double(raw[i])/255,Double(raw[i+1])/255,Double(raw[i+2])/255)})
    let a = try await Movie.probe(u);var p = Project();p.addSource(a);try p.appendExcerpt(a,from:0,to:2);let plain = try grid(try await Movie.make(p),1)
    func parts(_ g:[Double])->(body:[Double],rest:[Double]) {
        func cut(_ xs:Range<Int>,_ ys:Range<Int>)->[Double] {ys.flatMap{y in xs.flatMap{x in (0..<3).map{g[(y*64+x)*3+$0]}}}}
        return (cut(14..<18,14..<22),cut(30..<60,4..<32))
    }
    func grey(_ v:[Double])->Double {stride(from:0,to:v.count,by:3).map{max(v[$0],v[$0+1],v[$0+2])-min(v[$0],v[$0+1],v[$0+2])}.max()!}
    let was = parts(plain)
    for (preview,cpu) in [(true,false),(false,false),(false,true)] {
        func shot(_ f:(inout Project) throws->Void) async throws->(body:[Double],rest:[Double]) {var q = p;try f(&q);try q.validate();return parts(try grid(try await Movie.make(q,preview:preview,cpu:cpu),1))}
        let what = "podgląd \(preview), procesor \(cpu)"
        let solo = try await shot{$0.clips[0].tricks = [Trick(.solo,1)]};check(far(solo.body,was.body)<0.02 && grey(solo.rest)<0.04 && grey(was.rest)>0.15,"kolorowa osoba, "+what)
        let soft = try await shot{$0.clips[0].tricks = [Trick(.soft,1)]};check(far(soft.body,was.body)<0.03 && far(soft.rest,was.rest)>0.03,"rozmyte tło, "+what)
        let front = try await shot{$0.clips[0].tricks = [Trick(.fog,1)]},back = try await shot{$0.clips[0].tricks = [Trick(.fog,1,behind:true)]}
        check(far(back.body,was.body)<far(front.body,was.body)*0.6 && far(back.rest,was.rest)>0.02,"mgła za osobą, "+what)
        func title(_ behind:Bool)->(inout Project) throws->Void {{p in _ = try p.addTitle("MMMMMMMMMM",at:0,length:2);p.titles[0].look = .big;p.titles[0].place = .middle;p.titles[0].size = 2;p.titles[0].behind = behind;p.titles[0].soft = false}}
        let over = try await shot(title(false)),under = try await shot(title(true))
        check(far(under.body,was.body)<0.03 && far(over.body,was.body)>0.05 && far(under.rest,over.rest)<0.01 && far(under.rest,was.rest)>0.02,"napis za osobą, "+what+" \(far(over.body,was.body)) \(far(under.body,was.body))")
    }
    // Without anybody in the picture nothing breaks.
    let empty = CIImage(cgImage:still(false),options:[.colorSpace:NSNull()]),none = People.find(empty,all,fine:false,cpu:false)
    if let none {var o = [UInt8](repeating:0,count:64*36*4);Renderer.gpu.render(none.transformed(by:CGAffineTransform(scaleX:0.1,y:0.1)),toBitmap:&o,rowBytes:256,bounds:CGRect(x:0,y:0,width:64,height:36),format:.RGBA8,colorSpace:nil);check(stride(from:0,to:o.count,by:4).filter{o[$0]>127}.count<60,"pusty kadr")}
    print("OK • osoba wycięta z tła: maska, rozmyte tło, kolorowa osoba, mgła i napis za osobą, podgląd, eksport i procesor")
}
