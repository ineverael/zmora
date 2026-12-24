import Foundation
import AVFoundation
import CoreImage
import simd

private struct Bitmap {
    let w:Int,h:Int;var v:[Float]
    // From the top left corner, in parts of the picture.
    func at(_ x:Double,_ y:Double)->SIMD3<Double> {let i = (min(h-1,Int(y*Double(h)))*w+min(w-1,Int(x*Double(w))))*4;return SIMD3(Double(v[i]),Double(v[i+1]),Double(v[i+2]))}
    func far(_ o:Bitmap)->Double {zip(v,o.v).reduce(0){max($0,Double(abs($1.0-$1.1)))}}
    func mean(_ o:Bitmap)->Double {zip(v,o.v).reduce(0){$0+Double(abs($1.0-$1.1))}/Double(v.count)}
}
private func render(_ i:CIImage,_ size:CGSize,cpu:Bool = false)->Bitmap {
    let w = Int(size.width),h = Int(size.height);var v = [Float](repeating:0,count:w*h*4)
    (cpu ? Renderer.software:Renderer.gpu).render(i,toBitmap:&v,rowBytes:w*16,bounds:CGRect(origin:.zero,size:size),format:.RGBAf,colorSpace:nil)
    return Bitmap(w:w,h:h,v:v)
}
private func flat(_ v:Double,_ r:CGRect)->CIImage {CIImage(color:CIColor(red:v,green:v,blue:v)).cropped(to:r)}
private func frame(_ m:Movie,_ t:Double) throws->Bitmap {
    let g = AVAssetImageGenerator(asset:m.asset);g.videoComposition = m.video;g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
    return render(CIImage(cgImage:try g.copyCGImage(at:time(t),actualTime:nil),options:[.colorSpace:NSNull()]).transformed(by:CGAffineTransform(scaleX:0.25,y:0.25)),CGSize(width:480,height:270))
}
@MainActor func testStyles(_ dir:URL) async throws {
    let built = Styles.built
    check(built.map{$0.id}==["mroczny","filmowy","zachod","reklama","mgla","czarnobialy"] && built.allSatisfy{$0.valid},"style na start: \(built.map{$0.id})")
    // Colours: strength, highlights that come back, the look moved to a style.
    let tones:[SIMD3<Double>] = (0..<216).map{(i:Int)->SIMD3<Double> in let r:Double = Double(i%6)/5,g:Double = Double(i/6%6)/5,b:Double = Double(i/36)/5;return SIMD3<Double>(r,g,b)}
    var even = Grade();even.exposure = 0.3;even.temperature = 0.1;even.tint = -0.05
    for s in built {
        let base = Grader(even),full = Grader(even,dye:Worn(style:s).dye),half = Grader(even,dye:Worn(style:s,strength:0.5).dye)
        for c in tones {let a = base(c),b = full(c),m = half(c);check(simd_reduce_max(abs(m-(a+b)/2))<1e-9,"siła 0,5 stylu "+s.id)}
        check(tones.contains{simd_reduce_max(abs(base($0)-full($0)))>0.03},"styl \(s.id) nic nie zmienia");check(Worn(style:s,strength:0).dye==nil,"siła 0")
        // The same settings as a correction and as a style.
        var whole = s.grade;whole.exposure = 0.3;whole.temperature = 0.1;whole.tint = -0.05;if s.grey {whole.saturation = -1}
        var c = Clip(path:"/a.mov",start:0,end:2);c.grade = whole;try c.moveLook("Mój");check(c.grade==even && c.worn!.strength==1 && c.worn!.style.grade.exposure==0,"wyrównanie zostaje")
        for route in [Route.plain,.hlg,.white,.scene] {
            let one = Grader(whole.plain,route),two = Grader(c.grade.plain,route,dye:c.worn!.dye)
            for x in tones {check(simd_reduce_max(abs(one(x)-two(x)))<1.0/255,"wygląd przeniesiony do stylu \(s.id) \(route)")}
        }
    }
    var over = Grade();over.exposure = 1;var dark = Grade();dark.exposure = -0.35*3
    let back = Grader(over,dye:Dye(grade:dark,grey:false,strength:1)),x = back(SIMD3(repeating:0.8)).x,y = back(SIMD3(repeating:0.95)).x;check(x<0.82 && y>x+0.1,"jasne niebo wraca: \(x) \(y)")
    let grey = Grader(Grade(),dye:Worn(style:built[5]).dye);for c in tones {let g = grey(c);check(g.max()-g.min()<1e-9,"szarość")};let leaf = SIMD3(0.35,0.75,0.2),rose = SIMD3(0.75,0.35,0.5);check(grey(leaf).x<Grader(Grade(),dye:Dye(grade:{var g = built[5].grade;g.bands = [];return g}(),grey:true,strength:1))(leaf).x-0.02 && grey(rose).x>0.1,"liście ciemniejsze")
    print("OK • kolor stylu: siła, środek, światła wracają, przeniesienie bez zmiany obrazu")

    // In a montage: nothing changes without a style, corrections stay, masks and time work under it.
    let u = dir.appendingPathComponent("a.mov"),v = dir.appendingPathComponent("b.mov")
    for (u,k) in [(u,0.0),(v,0.2)] {try await Lab.film(u,times:Lab.even(60,2000,60000),end:time(2),size:(480,270),color:{_ in (0,0,0)},pixel:{x,y in let a = Double(x)/480,b = Double(y)/270;return (0.1+0.7*a,0.2+k+0.4*b,0.6-0.4*a)})}
    let a = try await Movie.probe(u),b = try await Movie.probe(v);var p = Project(clips:[a,b]);p.clips[0].grade = even;p.clips[1].grade.contrast = 0.2
    let clean = try JSONEncoder().encode(p.stamped);check(!String(decoding:clean,as:UTF8.self).contains("worn") && p.stamped.version<11,"zapis bez stylu")
    let m0 = try frame(try await Movie.make(p),0.5);var q = p;q.wear(Worn(style:built[0],strength:0));check(try frame(try await Movie.make(q),0.5).far(m0)==0,"siła 0 to ten sam obraz")
    q.wear(Worn(style:built[0]));check(q.clips.map{$0.grade}==p.clips.map{$0.grade} && q.stamped.version==12 && q.sameCuts(p),"korekcja nietknięta, wersja 12");let m1 = try frame(try await Movie.make(q),0.5);check(m1.far(m0)>0.1,"styl widać")
    check(try frame(try await Movie.make(q),0.5).far(m1)==0,"ta sama klatka dwa razy");let soft = try frame(try await Movie.make(q,cpu:true),0.5);check(soft.mean(m1)<0.02,"Metal i CPU \(soft.mean(m1))")
    // A mask with a correction that changes nothing gives the same picture, so the style works once.
    var mk = Mask.fresh(.oval);mk.grade.exposure = 0.0001;var r = q;for i in r.clips.indices {r.clips[i].grade.masks = [mk];r.clips[i].worn!.style.grade.grain = 0;q.clips[i].worn!.style.grade.grain = 0}
    let plain = try frame(try await Movie.make(q),0.5);check(try frame(try await Movie.make(r),0.5).far(plain)<0.012,"styl raz pod maską")
    r = q;r.clips[0].gradeEnd = r.clips[0].grade;r.clips[0].gradeEnd!.exposure = -1;let e0 = try frame(try await Movie.make(r),0.02),e1 = try frame(try await Movie.make(r),1.95);let start = try frame(try await Movie.make(q),0.02);check(e0.far(start)<0.02 && e1.at(0.8,0.5).x<e0.at(0.8,0.5).x-0.1,"kolor w czasie pod stylem \(e0.far(start)) \(start.far(plain)) \(e0.at(0.8,0.5)) \(e1.at(0.8,0.5))")
    r = q;r.clips[0].grade.vignette = -0.3;let light = try frame(try await Movie.make(r),0.5);check(light.at(0.01,0.02).z>plain.at(0.01,0.02).z+0.1,"własna winieta wygrywa \(light.at(0.01,0.02)) \(plain.at(0.01,0.02))")
    r = p;r.clips[0].grade.profile = .appleLog;r.clips[0].worn = Worn(style:built[1]);r.clips[0].grade.masks = [mk];_=try frame(try await Movie.make(r),0.5);let l0 = r.clips[0].grade
    let once = Grader(l0.closing.plain,dye:r.clips[0].worn!.dye),twoStep = once(Grader(l0.opening)(SIMD3(repeating:0.5))),oneStep = Grader(l0.plain,dye:r.clips[0].worn!.dye)(SIMD3(repeating:0.5));check(simd_reduce_max(abs(twoStep-oneStep))<0.004,"LOG z maską i stylem \(twoStep) \(oneStep)")
    print("OK • styl w montażu: korekcja, maski, czas, winieta, LOG, Metal i CPU")

    // Keeping: cuts, copies, another film, versions of colour, history, files.
    q.clips[1].worn = Worn(style:built[2],strength:0.7);var n = q;try n.cut(0,0.8,.split);check(n.clips[0].worn==q.clips[0].worn && n.clips[1].worn==q.clips[0].worn,"podział");let piece = n.copy([n.clips[0].id]);let fresh = try n.paste(piece,at:n.length);check(n.clips.first{fresh.contains($0.id)}?.worn==q.clips[0].worn,"wklejenie")
    _=try n.replace(0,with:b,from:0);check(n.clips[0].path==b.path && n.clips[0].worn==q.clips[0].worn,"podmiana filmu")
    var c = q.clips[0];try c.keepLook("Mroczna");c.worn = nil;try c.keepLook("Czysta");check(c.version==1,"wersja bez stylu");c.wear(0);check(c.version==0 && c.worn==q.clips[0].worn,"wersja ze stylem");q.clips[0] = c
    let old = #"{"name":"Stara","from":"#+String(decoding:try JSONEncoder().encode(even),as:UTF8.self)+"}";check(try JSONDecoder().decode(SavedLook.self,from:Data(old.utf8)).worn==nil,"stary zapis wersji koloru")
    var after = q;after.wear(Worn(style:built[4]));let kept = Project.remembering("Mgła",[],q,after);check(kept.past[0].tinted.count==2,"historia widzi styl");var undone = kept;check(undone.uncolour(kept.past[0])==2 && undone.clips.map{$0.worn}==q.clips.map{$0.worn},"kolor sprzed zmiany ze stylem")
    let file = dir.appendingPathComponent("p.lumora");try kept.save(file);let read = try Project.open(file);for k in read.clips.indices {let x:Clip = read.clips[k],y:Clip = kept.clips[k];check(x.grade==y.grade,"korekcja z pliku \(k)");check(x.worn==y.worn,"styl z pliku \(k)");check(x.looks==y.looks,"wersje z pliku \(k)");check(x==y,"ujęcie z pliku \(k)")};check(read.clips==kept.clips && read.past[0].was.clips.map{$0.worn}==kept.past[0].was.clips.map{$0.worn},"zapis i odczyt")
    let raw = String(decoding:try Data(contentsOf:file),as:UTF8.self).replacingOccurrences(of:"\"version\":12",with:"\"version\":99");try Data(raw.utf8).write(to:dir.appendingPathComponent("n.lumora"));check((try? Project.open(dir.appendingPathComponent("n.lumora")))==nil,"nowszy format")
    let box = dir.appendingPathComponent("Style");var shelf = StyleShelf(box);let own = try p.clips[1].styled("Górski");try shelf.save(own);try Data("{".utf8).write(to:box.appendingPathComponent("zepsuty.json"));shelf = StyleShelf(box)
    check(shelf.own==[own] && shelf.broken==["zepsuty.json"] && shelf.label(own)=="U1" && shelf.find("u1")==own && shelf.find("Mroczny")?.id=="mroczny" && shelf.find("Górski")==nil,"własne style");var renamed = own;renamed.name = "Zimowy";try shelf.save(renamed);check(StyleShelf(box).own.map{$0.name}==["Zimowy"],"zmiana nazwy")
    q.clips[0].worn = Worn(style:own);let had = q.clips[0].worn;try shelf.delete(own.id);check(StyleShelf(box).own.isEmpty && q.clips[0].worn==had,"usunięty styl nie zmienia filmu");check(await fails{_=try a.styled("Pusty")},"samo wyrównanie to nie styl")
    var lutted = q;lutted.clips[0].worn!.style.grade.lut = "/luty/x-12345678.cube";check(lutted.luts.contains("/luty/x-12345678.cube"),"LUT stylu jest używany");lutted.repath{$0.replacingOccurrences(of:"/luty/",with:"/nowe/")};check(lutted.luts.contains("/nowe/x-12345678.cube"),"przepięty LUT")
    print("OK • styl przy cięciu, kopiowaniu, wersjach koloru, historii i w plikach")

    // Effects, each on its own.
    let size = CGSize(width:480,height:270),all = CGRect(origin:.zero,size:size),dot = flat(1,CGRect(x:235,y:130,width:10,height:10)).composited(over:flat(0.15,all))
    func on(_ i:CIImage,_ t:Double = 1,_ size:CGSize = size,seen:CGRect? = nil,white:Double = 1,cpu:Bool = false,_ f:(inout Effects)->Void)->Bitmap {var e = Effects();f(&e);return render(e.draw(i,seen ?? CGRect(origin:.zero,size:size),t,white:white),size,cpu:cpu)}
    let bare = render(dot,size),glow = on(dot){$0.glow = 1};check(glow.at(0.515,0.5).x>bare.at(0.515,0.5).x+0.02 && abs(glow.at(0.05,0.05).x-0.15)<0.003 && on(flat(0.3,all)){$0.glow = 1}.far(render(flat(0.3,all),size))<0.004,"poświata tylko przy jasnym")
    let ring = on(dot){$0.halation = 1},edge = ring.at(0.515,0.5);check(edge.x>edge.y+0.02 && edge.y>=edge.z-0.002 && abs(ring.at(0.6,0.5).x-0.15)<0.004,"czerwona obwódka \(edge)")
    let bars = CIFilter(name:"CIStripesGenerator",parameters:["inputWidth":3.0,"inputSharpness":1.0,"inputColor0":CIColor(red:0.2,green:0.2,blue:0.2),"inputColor1":CIColor(red:0.8,green:0.8,blue:0.8)])!.outputImage!.cropped(to:all),apart = on(bars){$0.fringe = 1},was = render(bars,size)
    var middle = 0.0,rim = 0.0;for k in 0..<24 {middle = max(middle,simd_reduce_max(abs(apart.at(0.475+Double(k)/480,0.5)-was.at(0.475+Double(k)/480,0.5))));rim = max(rim,simd_reduce_max(abs(apart.at(Double(k)/480,0.5)-was.at(Double(k)/480,0.5))))};check(middle<0.05 && rim>0.2,"rozjechane kolory: środek \(middle), brzeg \(rim)")
    var warmest = 0.0,centre = 0.0,jump = 0.0,last:Bitmap?
    for k in 0..<60 {let b = on(flat(0.3,all),Double(k)/10){$0.leak = 1};for y in 0..<5 {for x in [0.02,0.98] {let c = b.at(x,0.1+0.2*Double(y));warmest = max(warmest,c.x-c.z)}};centre = max(centre,b.at(0.5,0.5).x-0.3);if let last {jump = max(jump,b.far(last))};last = b};check(warmest>0.15 && centre<0.03 && jump<0.25,"przebłyski: brzeg \(warmest), środek \(centre), skok \(jump)")
    var specks = 0,still = true;for k in 0..<24 {let t = Double(k)/12+0.01,one = on(flat(0.4,all),t){$0.dust = 1};if one.far(render(flat(0.4,all),size))>0.05 {specks += 1};still = still && on(flat(0.4,all),t+0.02){$0.dust = 1}.mean(one)<0.002};check(specks>10 && still,"kurz w \(specks) z 24 układów")
    let tape = on(bars,2){$0.tape = 1};check(tape.mean(was)>0.01 && abs(tape.v.reduce(0,+)-was.v.reduce(0,+))/was.v.reduce(0,+)<0.12,"kaseta czytelna")
    // Black bars stay black, white in HDR stays white, sizes follow the picture.
    func every(_ e:inout Effects) {for x in Effects.all {e[keyPath:x.key] = 1}}
    let inside = CGRect(x:165,y:0,width:150,height:270),small = flat(1,CGRect(x:200,y:100,width:80,height:80)).composited(over:flat(0.4,inside)).composited(over:flat(0,all)),barred = on(small,seen:inside,every);for y in [0.02,0.5,0.98] {for x in [0.0,0.33,0.67,0.99] {check(simd_reduce_max(barred.at(x,y))<0.001,"czarne pasy \(x) \(y)")}}
    let hdr = on(flat(0.75,all),white:0.75){$0.glow = 1;$0.halation = 1;$0.leak = 1};check(Double(hdr.v.enumerated().filter{$0.offset%4 != 3}.map{$0.element}.max()!)<0.753,"biel w HDR nie świeci mocniej")
    for (name,f) in [("światło",{(e:inout Effects) in e.glow = 1;e.halation = 1;e.leak = 1}),("kolory",{(e:inout Effects) in e.fringe = 1}),("kurz",{(e:inout Effects) in e.dust = 1})] {
        let big = CGSize(width:960,height:540),i = CIImage(cvPixelBuffer:try ramp(960,540),options:[.colorSpace:NSNull()]),k = CGAffineTransform(scaleX:0.5,y:0.5)
        var e = Effects();f(&e);let one = render(e.draw(i,CGRect(origin:.zero,size:big),1,white:1).transformed(by:k),size),two = render(e.draw(i.transformed(by:k).cropped(to:all),all,1,white:1),size);check(one.mean(two)<0.006,"\(name) w dwóch wielkościach \(one.mean(two))")
        let soft = render(e.draw(i.transformed(by:k).cropped(to:all),all,1,white:1),size,cpu:true);check(soft.mean(two)<0.01,"\(name) na CPU \(soft.mean(two))")
    }
    // All of them through a finished file, over a split screen too.
    var film = p;film.wear(Worn(style:{var s = built[1];every(&s.effects);return s}()));let ready = dir.appendingPathComponent("gotowy.mov");try await Movie.make(film,fine:true).export(ready,protecting:Array(film.paths),as:Delivery(.film));let seen = try frame(try await Movie.make(film),0.5)
    let g = AVAssetImageGenerator(asset:AVURLAsset(url:ready));g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero;let done = render(CIImage(cgImage:try g.copyCGImage(at:time(0.5),actualTime:nil),options:[.colorSpace:NSNull()]).transformed(by:CGAffineTransform(scaleX:0.25,y:0.25)),size);check(done.mean(try frame(try await Movie.make(film),0.5))<0.03 && seen.w==480,"podgląd i eksport zgodne")
    print("OK • efekty: poświata, obwódka, kolory, przebłyski, kurz, kaseta, pasy, HDR, wielkości")
}
private func ramp(_ w:Int,_ h:Int) throws->CVPixelBuffer {
    var made:CVPixelBuffer?;CVPixelBufferCreate(nil,w,h,kCVPixelFormatType_32BGRA,[kCVPixelBufferIOSurfacePropertiesKey:[:]] as CFDictionary,&made)
    guard let b = made else {throw Failure.message("Bufor")}
    CVPixelBufferLockBaseAddress(b,[]);let p = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to:UInt8.self),row = CVPixelBufferGetBytesPerRow(b)
    for y in 0..<h {for x in 0..<w {let o = y*row+x*4,a = Double(x)/Double(w),c = Double(y)/Double(h),s = 0.5+0.5*sin(a*20)*cos(c*14);p[o] = UInt8(255*s*0.7);p[o+1] = UInt8(255*s);p[o+2] = UInt8(255*(0.3+0.7*s));p[o+3] = 255}}
    CVPixelBufferUnlockBaseAddress(b,[]);return b
}
