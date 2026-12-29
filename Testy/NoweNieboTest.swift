import Foundation
import AVFoundation
import CoreImage
import simd

private func v(_ c:RGB)->SIMD3<Double> {SIMD3(c.0,c.1,c.2)}
private func far(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->Double {(abs(a-b)).max()}
// Another sky: how the camera is followed, the drawn skies and a picture, edges, light, files, moving a project.
@MainActor func testNewSky(_ dir:URL) async throws {
    // Movement alone, without any film: clouds and a skyline that shift and turn by known amounts.
    func scene(_ m:SkyPath.Pose,_ w:Int,_ h:Int,clouds:Bool,land:Bool = true)->([Float],[Float]) {
        var l = [Float](repeating:0,count:w*h),s = l;let back = m.back
        func wave(_ x:Double,_ y:Double)->Double {sin(x*61+3*sin(y*23))*sin(y*53+2*sin(x*19))*0.5+sin(x*131+y*97)*0.25}
        for y in 0..<h {for x in 0..<w {
            let p = back(SIMD2((Double(x)-Double(w)/2)/Double(w),(Double(y)-Double(h)/2)/Double(w))),edge = 0.02+0.03*sin(p.x*17)+0.015*sin(p.x*53)
            // Smooth between points, as a lens draws it.
            let sky = min(1,max(0,(edge-p.y)*Double(w)*0.7+0.5)),up = 0.7+(clouds ? 0.05*wave(p.x*0.6,p.y*0.6):0),low = land ? 0.25+0.12*wave(p.x,p.y):0.25
            s[y*w+x] = Float(sky);l[y*w+x] = Float(up*sky+low*(1-sky))
        }}
        return (l,s)
    }
    for (clouds,land) in [(true,true),(false,true),(true,false)] {
        var eye = SkyEye(480,270),worst = 0.0,bent = 0.0,least = 1.0
        for n in 0..<40 {
            let t = Double(n)/30,m = SkyPath.Pose(x:0.12*t+0.004*sin(t*17),y:0.02*t+0.003*cos(t*13)-0.003,turn:0.05*sin(t*2)),(l,s) = scene(m,480,270,clouds:clouds,land:land),(p,sure) = eye.next(l,s)
            worst = max(worst,hypot(p.x-m.x,p.y-m.y));bent = max(bent,abs(p.turn-m.turn));least = min(least,sure)
        }
        print(String(format:"Ruch nieba, chmury %@, ziemia %@: błąd %.2f pkt z 1920, obrót %.3f°, pewność %.2f",clouds ? "tak":"nie",land ? "tak":"nie",worst*1920,bent*180 / .pi,least))
        check(worst*1920<1.5 && bent*180 / .pi<0.15 && least>0.5,"ruch nieba")
    }
    // A camera on a tripod moves nothing, and an even wall is not certain.
    var calm = SkyEye(480,270);let one = scene(SkyPath.Pose(),480,270,clouds:true);var noise = Dice(5),still = 0.0
    for _ in 0..<25 {let p = calm.next(one.0.map{$0+Float(noise.next()-0.5)*0.02},one.1).0;still = max(still,hypot(p.x,p.y))};check(still*1920<0.6,"statyw \(still*1920)")
    var blank = SkyEye(480,270);let flat = [Float](repeating:0.6,count:480*270),half = (0..<480*270).map{Float($0<480*100 ? 1:0)};_ = blank.next(flat,half);check(blank.next(flat,half).1<0.5,"gładki obraz jest niepewny")
    let a = SkyPath.Pose(x:0.1,y:-0.03,turn:0.4),b = SkyPath.Pose(x:-0.2,y:0.05,turn:-0.1),q = a.then(b)(SIMD2(0.3,0.1)),r = b(a(SIMD2(0.3,0.1))),z = a.then(a.back);check(simd_distance(q,r)<1e-12 && abs(z.x)+abs(z.y)+abs(z.turn)<1e-12,"składanie ruchów")
    // A film: everything far moves with the clouds.
    let s = DrawnScenes.skies[1],film = dir.appendingPathComponent("chmury.mov");try await s.film(film,24);func pan(_ t:Double)->Double {t*46+3*sin(t*9)}
    let clip = try await Movie.probe(film),folder = dir.appendingPathComponent("PN"),smooth = SmoothStore(folder:folder),prep = PrepStore(folder:folder);FoundShelf.shared.forget()
    var p = Project();p.addSource(clip);try p.appendExcerpt(clip,from:0.3,to:2.1);let plain = try await Movie.make(p);check(p.stamped.version<24 && p.foundNeeds().isEmpty && p.clips[0].skyNeed(30)==nil,"bez nowego nieba nic nowego")
    // Bars of colour, so its movement can be seen.
    let picture = dir.appendingPathComponent("pasy.png"),w = 1920,h = 1080;var px = [UInt8](repeating:255,count:w*h*4);for y in 0..<h {for x in 0..<w {let on = (x/120)%2==0;px[(y*w+x)*4] = on ? 200:60;px[(y*w+x)*4+1] = 90;px[(y*w+x)*4+2] = on ? 60:200}}
    let cg = CGContext(data:&px,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpace(name:CGColorSpace.itur_709)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    let to = CGImageDestinationCreateWithURL(picture as CFURL,"public.png" as CFString,1,nil)!;CGImageDestinationAddImage(to,cg,nil);CGImageDestinationFinalize(to);let photo = try await Still.make(picture,in:dir.appendingPathComponent("Zdjecia"))
    var n = NewSky(path:photo.path);n.match = 0;n.at = p.clips[0].start;p.clips[0].sky = n;try p.validate()
    check(p.stamped.version==24 && p.paths.contains(photo.path) && p.used.contains(photo.path) && p.clips[0].quests==[.sky] && p.seeking.count==2,"niebo w projekcie")
    let need = p.clips[0].skyNeed(30)!;check(need.from==0 && need.to==4 && need.level==30,"zakres pomiaru \(need)")
    check(await fails{_ = try await Movie.make(p,fine:true,smooth:smooth)},"eksport przed policzeniem")
    let early = try await Movie.make(p,preview:true,smooth:smooth);check(try far(v(Lab.look(early,0.5,y:0.2)),v(Lab.look(plain,0.5,y:0.2)))<0.01,"podgląd ze starym niebem")
    let all = await p.preps();check(all==[need],"praca do wykonania \(all)");try await prep.make(need);check(prep.find(need) != nil && FoundStore(folder:folder).missing(p.foundNeeds()).isEmpty,"pomiar i maski");prep.load(all)
    let path = PrepShelf.shared.drift(p.clips[0])!;var off = 0.0;for k in 3...21 {let t = Double(k)/10+0.01,m = path.move(0.3,t,CGSize(width:960,height:540));off = max(off,abs(m.tx+m.ty*0+(pan(Double(k)/10)-pan(0.3))))}
    check(off<2 && path.trust(0.3,2.1)>0.9,"niebo idzie za kamerą \(off), pewność \(path.trust(0.3,2.1))")
    // The bars: where they stand in the finished picture.
    func edges(_ m:Movie,_ t:Double) throws->Double {
        // From red to blue between 0.2 and 0.45 of the width.
        var last = 1.0;for i in 0...160 {let x = 0.28+Double(i)/160*0.14,c = try Lab.look(m,t,x:x,y:0.15);let d = c.0-c.2;if i>0,last>0,d<=0 {return x};last = d}
        return -1
    }
    let made = try await Movie.make(p,fine:true,smooth:smooth),proc = try await Movie.make(p,preview:true,cpu:true,smooth:smooth)
    let e0 = try edges(made,0.05),e1 = try edges(made,0.55),e2 = try edges(proc,0.55);let went = (pan(0.8)-pan(0.3))/960,bar = 0.125
    func apart(_ a:Double,_ b:Double)->Double {let d = abs(a-b).truncatingRemainder(dividingBy:bar);return min(d,bar-d)}
    check(e0>0 && e1>0 && apart(e0-went,e1)<0.004 && abs(e1-e2)<0.004,"pasy idą z obrazem \(e0) \(e1) \(e2), kamera \(went)")
    for (x,y) in [(0.3,0.9),(0.7,0.85)] {check(try far(v(Lab.look(made,0.5,x:x,y:y)),v(Lab.look(plain,0.5,x:x,y:y)))<0.012,"ziemia bez zmian")}
    var fixed = p;fixed.clips[0].sky!.still = true;check(fixed.clips[0].skyNeed(30)==nil && fixed.seeking != p.seeking,"niebo bez ruchu");let stand = try await Movie.make(fixed,fine:true,smooth:smooth);check(try apart(edges(stand,0.05),edges(stand,0.55))<0.002,"nieruchome niebo")
    // A cut leaves the sky in one piece.
    var cut = p;try cut.cut(0,0.9,.split);check(cut.clips.count==2 && cut.clips[1].sky==n,"niebo po cięciu");let both = try await Movie.make(cut,fine:true,smooth:smooth);for t in [0.95,1.35] {check(try abs(edges(both,t)-edges(made,t))<0.002 && far(v(Lab.look(both,t,x:0.6,y:0.1)),v(Lab.look(made,t,x:0.6,y:0.1)))<0.03,"bez skoku na cięciu")}
    // Drawn skies: seen, different, never empty at the sides, and an export like the preview.
    for k in NewSky.Kind.allCases {
        var d = p;d.clips[0].sky = NewSky(kind:k,at:0.3);let m = try await Movie.make(d,fine:true,smooth:smooth),top = v(try Lab.look(m,0.5,x:0.5,y:0.03)),want = SkyArt.colour(k,0,0.97);check(k == .clear ? far(top,want)<0.05:top.min()>0.1,"niebo \(k.title) \(top) \(want)")
        for x in [0.01,0.99] {check(try v(Lab.look(m,0.5,x:x,y:0.1)).min()>0.1,"brzeg nieba \(k.title)")}
        if k == .sunset {
            let ground = v(try Lab.look(m,0.5,x:0.3,y:0.9)),was = v(try Lab.look(plain,0.5,x:0.3,y:0.9));check(ground.x/ground.z>was.x/was.z*1.05,"ciepłe światło na ziemi \(was) \(ground)")
            let out = dir.appendingPathComponent("niebo-wynik.mov");try await m.export(out,protecting:Array(d.paths));check(try far(v(Lab.look(AVURLAsset(url:out),0.5,x:0.5,y:0.2)),v(Lab.look(m,0.5,x:0.5,y:0.2)))<0.03,"eksport nieba")
        }
    }
    // Moved, smaller, turned over and brighter: it always covers the whole sky.
    var odd = p;odd.clips[0].sky!.size = 0.5;odd.clips[0].sky!.x = 0.7;odd.clips[0].sky!.y = -0.6;odd.clips[0].sky!.flip = true;odd.clips[0].sky!.light = 0.5;odd.clips[0].sky!.soft = 0.4;try odd.validate();let covered = try await Movie.make(odd,fine:true,smooth:smooth)
    for x in stride(from:0.02,to:1,by:0.07) {let c = v(try Lab.look(covered,1.2,x:x,y:0.12));check(max(c.x,c.z)>0.55 && c.y>0.3 && c.y<0.55,"niebo bez dziur \(x) \(c)")}
    // The LUT and the style reach it, the correction of the clip does not.
    var tinted = p;tinted.clips[0].grade.exposure = -2;let dark = try await Movie.make(tinted,fine:true,smooth:smooth);check(try far(v(Lab.look(dark,0.5,x:0.5,y:0.15)),v(Lab.look(made,0.5,x:0.5,y:0.15)))<0.02 && Lab.look(dark,0.5,x:0.3,y:0.9).1<Lab.look(made,0.5,x:0.3,y:0.9).1*0.6,"korekcja ujęcia nie rusza nieba")
    tinted.clips[0].grade = Grade();tinted.clips[0].worn = Worn(style:Style(id:"szary",name:"Szary",grade:Grade(),grey:true));let grey = try await Movie.make(tinted,fine:true,smooth:smooth),g = v(try Lab.look(grey,0.5,x:0.5,y:0.15));check(g.max()-g.min()<0.02,"styl obejmuje niebo \(g)")
    // Upright recordings, HDR, and exact brightness.
    var tall = Project();let up = dir.appendingPathComponent("chmury-pion.mov");try await s.film(up,6,turned:true);let c = try await Movie.probe(up);tall.addSource(c);try tall.appendExcerpt(c,from:0,to:0.6);tall.format = .tall;tall.clips[0].sky = NewSky(kind:.clear);try await prep.make(tall.clips[0].skyNeed(30)!);_ = try await Movie.make(tall,fine:true,smooth:smooth)
    var bright = p;bright.clips[0].sky = NewSky(kind:.clear,at:0.3);bright.clips[0].grade.exact = true;let exact = try await Movie.make(bright,fine:true,smooth:smooth),x0 = v(try Lab.look(exact,0.5,y:0.03));check(far(x0,SkyArt.colour(.clear,0,0.97))<0.05,"dokładne jasności \(x0)")
    // Copies, another film, saving, packing.
    var other = clip;other.take(p.clips[0]);check(other.sky==nil,"kopia koloru nie bierze nieba");let file = dir.appendingPathComponent("niebo.lumora");try p.save(file);check(try Project.open(file).clips==p.clips,"zapis nieba")
    let box = dir.appendingPathComponent("Paczka");try await p.pack(box);let packed = try Project.open(box.appendingPathComponent("Paczka.lumora"));check(packed.clips[0].sky!.path!.hasPrefix(box.path) && packed.missing.isEmpty && packed.paths.count==2,"spakowany projekt \(packed.paths)")
    let away = dir.appendingPathComponent("Przeniesiona");try FileManager.default.moveItem(at:box,to:away);let there = away.appendingPathComponent("Paczka.lumora");check(try Project.open(there).near(there).missing.isEmpty,"przeniesiony projekt")
    check(Storage.uses(file)?.paths.contains(where:{$0.hasSuffix(photo.lastPathComponent)}) ?? false,"obraz nieba w spisie plików")
    var bad = p;bad.clips[0].sky!.size = 9;check(await fails{try bad.validate()},"błędne niebo");check(!String(decoding:try JSONEncoder().encode(clip),as:UTF8.self).contains("sky"),"zapis bez nieba jak dawniej")
    var lost = p;lost.clips[0].sky!.path = "/nie/ma.zdjecie-00000000.mov";let none = try await Movie.make(lost,preview:true,smooth:smooth);check(try far(v(Lab.look(none,0.5,y:0.2)),v(Lab.look(plain,0.5,y:0.2)))<0.01,"zgubiony obraz zostawia stare niebo")
    check(prep.marks(film.path).contains{$0.hasPrefix("ruchnieba-")},"plik ruchu w porządkach")
    print("OK • nowe niebo: ruch kamery, wbudowane i własne, brzegi, cięcia, styl, zapis, pakowanie")
}
