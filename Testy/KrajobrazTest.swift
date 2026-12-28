import Foundation
import AVFoundation
import CoreImage
import simd

private func v(_ c:RGB)->SIMD3<Double> {SIMD3(c.0,c.1,c.2)}
private func t3(_ c:SIMD3<Double>)->RGB {(min(1,max(0,c.x)),min(1,max(0,c.y)),min(1,max(0,c.z)))}
private func far(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->Double {simd_abs(a-b).max()}
private func light(_ c:SIMD3<Double>)->Double {simd_dot(c,Grader.luma)}
private final class Drop:@unchecked Sendable {
    private let l = NSLock();private var a:[SIMD3<Double>] = [],b:[SIMD3<Double>] = []
    func light(_ x:[SIMD3<Double>]) {l.lock();a = x;l.unlock()}
    func seen(_ x:[SIMD3<Double>]) {l.lock();b = x;l.unlock()}
    var both:([SIMD3<Double>],[SIMD3<Double>]) {l.lock();defer {l.unlock()};return (a,b)}
}
@MainActor private final class Desk:AssistantHost {
    var project:Project,got:Proposal?,store:SmoothStore?
    var framesAllowed:Bool {true}
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    var made:SmoothStore? {store}
    init(_ p:Project){project = p}
    func reach() throws->Reach {Reach(project,nil)}
    func receive(_ p:Proposal) throws {got = p}
    func log(_ t:String){}
}
// The whole frame as numbers, to look for halos and flicker.
private struct Shot {
    let w:Int,h:Int,p:[UInt8]
    init(_ m:Movie,_ t:Double) throws {
        let g = AVAssetImageGenerator(asset:m.asset);g.videoComposition = m.video;g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
        let i = try g.copyCGImage(at:time(t),actualTime:nil);w = i.width;h = i.height
        var all = [UInt8](repeating:0,count:w*h*4)
        CGContext(data:&all,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:i.colorSpace ?? CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i,in:CGRect(x:0,y:0,width:w,height:h))
        p = all
    }
    func at(_ x:Double,_ y:Double)->SIMD3<Double> {let o = (min(h-1,Int(y*Double(h)))*w+min(w-1,Int(x*Double(w))))*4;return SIMD3(Double(p[o]),Double(p[o+1]),Double(p[o+2]))/255}
    // Average of a small square, so noise and compression do not decide.
    func mean(_ x:Double,_ y:Double,_ r:Int = 3)->SIMD3<Double> {
        var s = SIMD3<Double>.zero;for j in -r...r {for i in -r...r {s += at(x+Double(i)/Double(w),y+Double(j)/Double(h))}};return s/Double((2*r+1)*(2*r+1))
    }
}
@MainActor func testScenery(_ dir:URL) async throws {
    try points(dir)
    try await moving(dir)
    try await jumps(dir)
    try await balance(dir)
    try await talks(dir)
}
@MainActor @_optimize(none) private func points(_ dir:URL) throws {
    var c = Clip(path:"/x",start:2,end:10),a = Grade(),b = Grade();a.exposure = -1;b.exposure = 1
    c.grade = a;c.gradeEnd = b
    check(c.stops.count==2 && c.shadesValid,"dwa końce")
    // A new point changes nothing in the picture.
    let was = stride(from:0.0,through:8,by:0.25).map{c.look(at:$0).exposure};var n = try c.addShade(3)
    check(n==1 && c.stops.count==3 && zip(stride(from:0.0,through:8,by:0.25),was).allSatisfy{abs(c.look(at:$0).exposure-$1)<1e-6},"nowy punkt nic nie zmienia")
    var g = c.shade(1);g.exposure = 0.8;c.tint = c.toned(1,g)
    check(same(c.look(at:3).exposure,0.8) && same(c.look(at:1.5).exposure,-0.1) && same(c.look(at:5.5).exposure,0.9) && same(c.look(at:0).exposure,-1) && same(c.look(at:8).exposure,1),"przejście między punktami")
    n = try c.addShade(6);check(n==2 && c.stops.count==4,"drugi punkt")
    for t in [6.05,0.02,7.99,-1] {var x = c;check((try? x.addShade(t))==nil,"zły punkt \(t)")}
    // Moved between its neighbours only.
    var m = c;m.moveShade(1,to:4);check(same(m.stops[1].part*8,4,0.001),"przesunięty");m.moveShade(1,to:9);check(m.stops[1].part<m.stops[2].part && m.shadesValid,"nie mija sąsiada")
    m.moveShade(1,to:-3);check(m.stops[1].part*8>0.09 && m.shadesValid,"nie wychodzi przed początek");let kept = m;m.moveShade(0,to:4);m.moveShade(3,to:4);m.moveShade(9,to:4);check(m==kept,"końców nie da się przesunąć")
    m.dropShade(1);m.dropShade(1);check(m.shades==nil && m.stops.count==2,"usunięte");m.dropShade(0);check(m.gradeEnd != nil,"koniec zostaje")
    // The first point in a clip of one colour.
    var plain = Clip(path:"/x",start:0,end:4);plain.grade.contrast = 0.3;n = try plain.addShade(1);check(n==1 && plain.gradeEnd==plain.grade && plain.shadesValid,"punkt bez zmiany w czasie")
    // Splitting, trimming and speed keep the look of every moment.
    c.speed = 1;c.speedEnd = 3;let l = c.length
    for (from,to) in [(0.0,l),(0.4,l-0.7),(1.1,2.0)] {
        let p = c.part(from,to);check(p.shadesValid,"część \(from)")
        for k in 0...10 {let t = (to-from)*Double(k)/10;check(abs(p.look(at:min(p.length,t)).exposure-c.look(at:min(l,from+t)).exposure)<0.002,"podział z prędkością \(from) \(t): \(p.look(at:t).exposure) \(c.look(at:from+t).exposure)")}
    }
    // Another clip gets the points in the same parts of its time.
    var other = Clip(path:"/y",start:50,end:54);other.tint = c.tint(for:other)
    check(other.shadesValid && zip(other.stops,c.stops).allSatisfy{abs($0.part-$1.part)<0.002 && $0.grade==$1.grade},"kopiowanie na inne ujęcie")
    // What belongs to the whole clip changes in every point.
    var logged = c.shade(1);logged.profile = .appleLog;c.tint = c.toned(1,logged);check(c.grades.allSatisfy{$0.profile == .appleLog} && c.shadesValid,"wspólny profil")
    // Mistakes in a file.
    var bad = c;bad.shades = c.shades!.reversed();check(!bad.shadesValid,"zła kolejność");bad = c;bad.gradeEnd = nil;check(!bad.shadesValid,"punkty bez końca")
    bad = c;bad.shades![0].grade.profile = nil;check(!bad.shadesValid,"inny profil w punkcie");bad = c;bad.shades![0].at = .nan;check(!bad.shadesValid,"chwila bez liczby")
    bad = c;bad.shades = (0..<13).map{Shade(at:2.2+Double($0)*0.5,grade:c.grade)};check(!bad.shadesValid,"za dużo punktów")
    g = Grade();g.haze = 1.2;check(!g.valid,"za mocne zamglenie");g.haze = 0;let bare = String(decoding:try JSONEncoder().encode(g),as:UTF8.self);check(g==Grade() && !bare.contains("clearing"),"zero nie zapisuje się")
    print("OK • punkty koloru: dodanie, przesunięcie, usunięcie, podział, prędkość, kopiowanie, błędne dane")
}
@MainActor @_optimize(none) private func moving(_ dir:URL) async throws {
    let film = dir.appendingPathComponent("szary.mov");try await Lab.film(film,times:Lab.even(120,2000,60000),end:time(4),size:(640,360),color:{_ in (0.45,0.45,0.45)})
    let s = try await Movie.probe(film);var p = Project();p.addSource(s);try p.appendExcerpt(s,from:0,to:4);let plain = p
    // Formats: a new number only for what is new.
    var two = plain;two.clips[0].grade.exposure = -0.5;two.clips[0].gradeEnd = Grade();let old = two.stamped.version;check(old<19,"dwa końce zostają przy \(old)")
    let file = dir.appendingPathComponent("krajobraz.lumora")
    let news:[(String,(inout Clip) throws->Void)] = [("punkt",{_ = try $0.addShade(1)}),("zamglenie",{$0.grade.haze = 0.4}),("jasność",{$0.even = true})]
    for (name,f) in news {
        var q = two;try f(&q.clips[0]);try q.validate();try q.save(file);let r = try Project.open(file);check(r.version==20 && r==q.stamped,"zapis \(name): \(r.version)")
        var older = r;older.version = 19;let data = try JSONEncoder().encode(older);check(data.count>0,"dane")
    }
    var tiled = two;tiled.clips[0].grade.turn(.light,false);tiled.clips[0].gradeEnd!.turn(.light,false);check(tiled.stamped.version==19,"moduł 1 zostaje przy 19")
    let text = String(decoding:try JSONEncoder().encode(two.stamped),as:UTF8.self);check(!["shades","evened","clearing"].contains(where:text.contains),"stary zapis")
    // In the picture: every point is reached, and between them colour goes evenly, on Metal and on the processor, in the preview and in the film.
    p.clips[0].grade.exposure = -1;p.clips[0].gradeEnd = Grade();p.clips[0].gradeEnd!.exposure = -1;let n = try p.clips[0].addShade(2);var g = p.clips[0].shade(n);g.exposure = 0.5;p.clips[0].tint = p.clips[0].toned(n,g);try p.validate()
    let none = v(try Lab.look(try await Movie.make(plain,preview:true),1))
    let out = dir.appendingPathComponent("punkty.mov");try await Movie.make(p).export(out,protecting:Array(p.paths));let sent = AVURLAsset(url:out)
    for cpu in [false,true] {
        let m = try await Movie.make(p,preview:true,cpu:cpu)
        for (t,e) in [(0.02,-1.0),(1.0,-0.25),(2.0,0.5),(3.0,-0.25),(3.95,-1.0)] {
            var one = Grade();one.exposure = e;let want = Grader(one)(none),got = v(try Lab.look(m,t));check(far(got,want)<0.03,"punkt w obrazie \(cpu) \(t): \(got) \(want)")
            if !cpu {check(try far(v(Lab.look(sent,t)),want)<0.04,"punkt w eksporcie \(t)")}
        }
        let steps = try stride(from:0.1,to:1.95,by:0.05).map{light(v(try Lab.look(m,$0)))};check(zip(steps,steps.dropFirst()).allSatisfy{$1>=$0-0.004 && $1-$0<0.05},"równe przejście \(steps)")
    }
    print("OK • format 20 tylko dla nowych rzeczy, punkty w podglądzie i eksporcie, Metal i CPU")
}
// A view from the air: rows of hills, each paler than the one before it, under an even sky.
private enum View {
    static let air = SIMD3(0.80,0.84,0.88)
    static func part(_ y:Double)->Double {y<0.25 ? 0:(y<0.4 ? 0.35:(y<0.6 ? 0.6:(y<0.8 ? 0.85:1)))}
    static func ground(_ x:Int,_ y:Int)->SIMD3<Double> {((x/12+y/12)%2==0) ? SIMD3(0.16,0.24,0.10):SIMD3(0.42,0.46,0.30)}
    static func pixel(_ x:Int,_ y:Int)->SIMD3<Double> {let t = part((Double(y)+0.5)/360);return ground(x,y)*t+air*(1-t)}
}
@MainActor @_optimize(none) func testHaze(_ dir:URL) async throws {
    let film = dir.appendingPathComponent("gory.mov");var frame = 0
    // The view goes slowly sideways, as from a drone.
    try await Lab.film(film,times:Lab.even(60,2000,60000),end:time(2),size:(640,360),color:{i in frame = i;return (0,0,0)},pixel:{x,y in t3(View.pixel(x+frame,y))})
    let s = try await Movie.probe(film);var p = Project();p.addSource(s);try p.appendExcerpt(s,from:0,to:2);let plain = p,none = try Shot(try await Movie.make(plain),0.5)
    func contrast(_ s:Shot,_ y:Double)->Double {let r = stride(from:0.1,to:0.9,by:0.004).map{light(s.at($0,y))}.sorted();return r[r.count*9/10]-r[r.count/10]}
    func colour(_ s:Shot,_ y:Double)->Double {let r = stride(from:0.1,to:0.9,by:0.004).map{x in let c = s.at(x,y);return c.max()-c.min()};return r.reduce(0,+)/Double(r.count)}
    // How the far hills would look without any veil.
    let clear = (0..<200).map{View.ground($0*3,119)}.map{$0.max()-$0.min()}.reduce(0,+)/200;var last = contrast(none,0.33)
    for h in [0.3,0.6,1.0] {
        p.clips[0].grade.haze = h;try p.validate();let shots = [try Shot(try await Movie.make(p),0.5),try Shot(try await Movie.make(p,preview:true,cpu:true),0.5)]
        let a = shots[0],far1 = contrast(a,0.33),near = contrast(a,0.9);print(String(format:"zamglenie %.1f: daleko %.3f → %.3f, blisko %.3f → %.3f, barwa %.3f → %.3f, niebo %.3f → %.3f",h,contrast(none,0.33),far1,contrast(none,0.9),near,colour(none,0.33),colour(a,0.33),light(none.mean(0.5,0.1)),light(a.mean(0.5,0.1))))
        check(far1>last+0.01,"daleki plan \(h): \(last) → \(far1)");last = far1
        check(abs(near-contrast(none,0.9))<0.08,"bliski plan \(h): \(near)");check(colour(a,0.33)<clear+0.03,"bez przesadnych kolorów \(h)")
        for (x,y) in [(0.2,0.1),(0.5,0.33),(0.5,0.5),(0.7,0.7),(0.3,0.9)] {check(far(a.mean(x,y),shots[1].mean(x,y))<0.02,"Metal i CPU \(h) \(x) \(y): \(a.mean(x,y)) \(shots[1].mean(x,y))")}
        // No halo: the even sky stays even up to the hills.
        let sky = stride(from:0.03,to:0.235,by:0.01).map{light(a.mean(0.5,$0))};check(sky.max()!-sky.min()!<0.05,"aureola \(h): \(sky)")
    }
    // The same place goes by without flicker: the change from frame to frame is no larger than in the recording.
    p.clips[0].grade.haze = 0.8;let m = try await Movie.make(p),raw = try await Movie.make(plain);var worst = 0.0,prior:[SIMD3<Double>]?,before:[SIMD3<Double>]?
    for k in 10..<22 {
        let a = try Shot(m,Double(k)/30+0.001),b = try Shot(raw,Double(k)/30+0.001),spots = [(0.2,0.1),(0.5,0.33),(0.5,0.5),(0.8,0.7)],now = spots.map{a.mean($0.0,$0.1,14)},then = spots.map{b.mean($0.0,$0.1,14)}
        if let prior,let before {for i in spots.indices {worst = max(worst,abs(light(now[i]-prior[i]))-2*abs(light(then[i]-before[i])))}}
        prior = now;before = then
    }
    check(worst<0.012,"migotanie \(worst)")
    // Split screen: only the field of its own clip, seen as if it were alone.
    p = plain;p.format = .tall;_ = try p.split([s,s],.rows2,over:0);p.layers[0].clip.grade.haze = 0.8;try p.validate();let half = try Shot(try await Movie.make(p,preview:true),0.5);p.layers[0].clip.grade.haze = 0;let whole = try Shot(try await Movie.make(p,preview:true),0.5)
    let d = [0,1].map{k in (0..<24).map{i in far(half.mean(0.1+0.034*Double(i),(Double(k)+0.33)/2),whole.mean(0.1+0.034*Double(i),(Double(k)+0.33)/2))}.max()!};check(d.max()!>0.04 && d.min()!<0.012,"podział ekranu \(d)")
    // Works with places in both orders, a profile and HDR.
    var g = Grade();g.haze = 0.7;var oval = Mask.fresh(.oval);oval.y = 0.88;oval.width = 0.3;oval.height = 0.15;oval.grade.exposure = -0.8;var early = g;early.masks = [oval];g.add(oval)
    var log = Grade();log.haze = 0.7;log.profile = .appleLog
    for (name,x) in [("nowa kolejność",g),("stara kolejność",early),("LOG",log)] {
        p = plain;p.clips[0].grade = x;try p.validate();var bare = p;bare.clips[0].grade.haze = 0
        for hdr in [false,true] {
            let a = try Shot(try await Movie.make(p,preview:true,hdr:hdr),0.5),b = try Shot(try await Movie.make(p,preview:true,cpu:true,hdr:hdr),0.5),c = try Shot(try await Movie.make(bare,preview:true,hdr:hdr),0.5)
            check(contrast(a,0.33)>contrast(c,0.33)+0.005,"zamglenie: \(name), HDR \(hdr): \(contrast(c,0.33)) \(contrast(a,0.33))")
            for (q,r) in [(0.2,0.1),(0.5,0.33),(0.5,0.5),(0.3,0.9)] {check(far(a.mean(q,r),b.mean(q,r))<0.03,"zamglenie Metal i CPU: \(name), HDR \(hdr) \(q) \(r): \(a.mean(q,r)) \(b.mean(q,r))")}
        }
    }
    print("OK • zamglenie: dalej mocniej niż blisko, bez aureoli i migotania, podział ekranu, miejsca, LOG, HDR, Metal i CPU")
}
@MainActor @_optimize(none) private func jumps(_ dir:URL) async throws {
    let store = PrepStore(folder:dir.appendingPathComponent("przygotowane"));try FileManager.default.createDirectory(at:store.folder,withIntermediateDirectories:true)
    // stops: how the camera sees each frame. lamp: only a part of the picture.
    func film(_ name:String,_ stops:@escaping (Double)->Double,part:Double = 1,shift:Bool = false) async throws->Clip {
        let u = dir.appendingPathComponent(name+".mov");var now = 0
        try await Lab.film(u,times:Lab.even(150,2000,60000),end:time(5),size:(160,90),color:{i in now = i;return (0,0,0)},pixel:{x,y in
            let moved = shift ? x+now:x,k = (moved/20+y/15)%4,step:[Double] = [0,1,2,1],base = 0.12+0.08*step[k],gain = Double(x)<160*part ? exp2(stops(Double(now)/30)):1
            return t3(SIMD3(repeating:pow(base*gain,1/2.4)))
        })
        var c = try await Movie.probe(u);c.even = true;let need = Prep(kind:.light,path:c.path,from:c.start,to:c.end);check(store.find(need)==nil && store.missing([need])==[need],"jeszcze nie zmierzone")
        let mark = Drop();try await store.make(need){mark.light([SIMD3(repeating:$0)])};check(store.find(need) != nil && mark.both.0.first.map{$0.x>0 && $0.x<=1} ?? false,"pomiar i postęp");return c
    }
    func ramp(_ t:Double,_ a:Double,_ b:Double)->Double {min(1,max(0,(t-a)/(b-a)))}
    let quick = try await film("skok",{0.6*ramp($0,2,2.4)}),slow = try await film("zachod",{1.0*ramp($0,0.3,4.8)-1}),lamp = try await film("lampa",{0.8*ramp($0,2,2.2)},part:0.35)
    let back = try await film("tam",{0.5*ramp($0,1,1.3)-0.5*ramp($0,3,3.3)},shift:true),still = try await film("spokoj",{_ in 0},shift:true)
    func track(_ c:Clip) throws->Even.Track {guard let t = PrepShelf.shared.even(c) else {throw Failure.message("Brak pomiaru jasności")};return t}
    // A lamp over most of the frame, with the camera still and moving.
    for (n,w,moves) in [("lampa2",0.55,false),("lampa3",0.75,true)] {let c = try await film(n,{0.8*ramp($0,2,2.2)},part:w,shift:moves),k = try track(c);check(k.jumps.isEmpty,"duża lampa zostaje \(n) \(k.jumps)")}
    let dusk = try await film("zmierzch",{0.8*ramp($0,0.3,4.8)-0.8},shift:true);check(try track(dusk).jumps.isEmpty,"zachód w ruchu zostaje")
    let q = try track(quick);check(q.jumps.count==1 && abs(q.jumps[0].stops-0.6)<0.08 && q.jumps[0].from>1.7 && q.jumps[0].to<2.7,"skok \(q.jumps)")
    check(try track(slow).jumps.isEmpty,"zachód zostaje \(try track(slow).jumps)");check(try track(lamp).jumps.isEmpty,"lampa zostaje \(try track(lamp).jumps)");check(try track(still).jumps.isEmpty,"ruch to nie skok")
    let b = try track(back);check(b.jumps.count==2 && b.jumps[0].stops>0.35 && b.jumps[1].stops < -0.35,"tam i z powrotem \(b.jumps)")
    // In the picture.
    var p = Project();p.addSource(quick);try p.appendExcerpt(quick,from:0,to:5);p.clips[0].even = true;try p.validate();var off = p;off.clips[0].even = false
    func levels(_ m:Movie) throws->[Double] {try [0.5,1.5,2.2,3,4.5].map{light(try Shot(m,$0).mean(0.5,0.5,20))}}
    for cpu in [false,true] {
        let a = try levels(try await Movie.make(p,preview:true,cpu:cpu)),o = try levels(try await Movie.make(off,preview:true,cpu:cpu))
        check(o.max()!-o.min()!>0.06 && a.max()!-a.min()!<0.02,"wyrównana jasność, procesor \(cpu): \(o) \(a)")
    }
    // Switched off with its tile, kept after a cut, not touched by a copied colour.
    var x = p;x.clips[0].grade.turn(.light,false);check(!x.clips[0].levels && PrepShelf.shared.even(x.clips[0])==nil,"wyłączone Światło")
    let piece = p.clips[0].part(1,4);check(piece.even && PrepShelf.shared.even(piece)?.mine.count==1,"po podziale");x = p;x.clips[0].tint = Clip(path:"/z",start:0,end:1).tint;check(x.clips[0].even,"kopiowanie koloru nie zmienia wyrównania")
    let task = Task {let s = PrepStore(folder:dir.appendingPathComponent("inne"));try FileManager.default.createDirectory(at:s.folder,withIntermediateDirectories:true);try await s.make(Prep(kind:.light,path:quick.path,from:0,to:5))};task.cancel()
    let done = await task.result;if case .success = done {check(false,"przerwanie pomiaru")}
    print("OK • skacząca jasność: skoki wyrównane, zachód słońca, lampa i ruch zostają, przerwanie, Metal i CPU")
}
@MainActor @_optimize(none) private func balance(_ dir:URL) async throws {
    // The rule itself.
    for (r,g,b) in [(0.5,0.42,0.33),(0.3,0.36,0.44),(0.4,0.4,0.4)] {
        let l = SIMD3(r,g,b),f = try Balance.solve([l],seen:[l]);var x = Grade();x.temperature = f.temperature;x.tint = f.tint
        let seen = SIMD3(pow(r,1/2.4),pow(g,1/2.4),pow(b,1/2.4)),out = Grader(x)(seen);check(out.max()-out.min()<0.006 && f.whole,"szare po pipecie \(out) \(f)")
    }
    func trouble(_ c:SIMD3<Double>)->Balance.Trouble? {do {_ = try Balance.solve([c],seen:[c]);return nil} catch {return error as? Balance.Trouble}}
    check(trouble(SIMD3(repeating:1)) == .burnt && trouble(SIMD3(repeating:0.001)) == .dark && (try? Balance.solve([],seen:[]))==nil,"złe miejsca")
    let wild = try Balance.solve([SIMD3(0.8,0.3,0.05)],seen:[SIMD3(0.8,0.3,0.05)]);check(!wild.whole && abs(wild.temperature)<=1 && abs(wild.tint)<=1,"za mocny zafarb")
    // In a film, whatever is already set, also in LOG and HDR.
    // A log recording holds more light in the same step of its numbers, so its cast is smaller here.
    var films:[Clip] = [];for (n,cast) in [("zafarb",SIMD3(0.56,0.52,0.46)),("zafarblog",SIMD3(0.50,0.48,0.46))] {
        let u = dir.appendingPathComponent(n+".mov");try await Lab.film(u,times:Lab.even(30,1000,30000),end:time(1),size:(320,180),color:{_ in t3(cast)});films.append(try await Movie.probe(u))
    }
    for (profile,hdr) in [(nil,false),(Profile.appleLog,false),(nil,true),(.appleLog,true)] as [(Profile?,Bool)] {
        let s = films[profile==nil ? 0:1];var p = Project();p.addSource(s);try p.appendExcerpt(s,from:0,to:1)
        var g = Grade();g.profile = profile;g.exposure = 0.2;g.temperature = -0.4;g.tint = 0.3;p.clips[0].grade = g;let m = try await Movie.make(p,preview:true,hdr:hdr),d = Drop()
        m.grades.ask(GradeTable.Pipette(clip:p.clips[0].id,x:0.5,y:0.5,light:{d.light($0)}){d.seen($0)});_ = try Lab.look(m,0.5);let f = try Balance.solve(d.both.0,seen:d.both.1);check(f.whole,"zafarb w zakresie \(f)")
        g.temperature = f.temperature;g.tint = f.tint;p.clips[0].grade = g;m.grades.set(p);let out = v(try Lab.look(m,0.5));check(out.max()-out.min()<0.025,"biel: \(profile?.rawValue ?? "zwykły"), HDR \(hdr): \(out) \(f)")
    }
    print("OK • pipeta bieli: zwykły film, LOG i HDR, przepalone i ciemne miejsca")
}
@MainActor @_optimize(none) private func talks(_ dir:URL) async throws {
    let film = dir.appendingPathComponent("skok.mov"),s0 = try await Movie.probe(film);var p = Project();p.addSource(s0);try p.appendExcerpt(s0,from:0,to:5)
    let desk = Desk(p);desk.store = SmoothStore(folder:dir.appendingPathComponent("przygotowane"));let s = Assistant(host:desk)
    func ask(_ n:String,_ d:[String:Any]) async throws->[String:Any] {
        if trace {print(" pytanie",n,d.keys.sorted())}
        let r = try await s.call(n,n=="odczytaj_montaz" ? d:d.merging(["wersja":Reach(desk.project,nil).revision]){$1}),t = (r["content"] as? [[String:Any]])?.first?["text"] as? String ?? ""
        if r["isError"] as? Bool==true {throw Failure.message(t)};return try JSONSerialization.jsonObject(with:Data(t.utf8)) as! [String:Any]
    }
    func offer(_ c:[String:Any]) async throws->[String] {_ = try await ask("zaproponuj_zmiany",["tytul":"Test","uzasadnienie":"Test","zmiany":[c.merging(["element":"1"]){$1}]]);return desk.got!.lines}
    func refused(_ c:[String:Any]) async->Bool {do {_ = try await offer(c);return false} catch {return true}}
    var lines = try await offer(["typ":"kolor","korekcja":["zamglenie":0.5]]);check(lines==["Ujęcie 1 • Światło: zamglenie 0% → 50%"],"zamglenie w propozycji \(lines)")
    lines = try await offer(["typ":"wyrownaj_jasnosc","wlacz":true]);check(lines==["Ujęcie 1 • Światło: wyrównanie skaczącej jasności"] && desk.got!.result.clips[0].even,"wyrównanie w propozycji \(lines)")
    lines = try await offer(["typ":"kolor","korekcja_punkty":[["t":1.5,"korekcja":["ekspozycja":-0.4]],["t":3,"korekcja":["ekspozycja":0.2]]]])
    let made = desk.got!.result.clips[0];check(made.middle.count==2 && same(made.look(at:1.5).exposure,-0.4) && same(made.look(at:4.9).exposure,0.2) && lines[0].contains("punkt koloru w "),"punkty w propozycji \(lines)")
    // An older request without points leaves the user's points in place.
    desk.project.clips[0] = made;let read = ((try await ask("odczytaj_montaz",[:]))["elementy"] as! [[String:Any]])[0];check((read["korekcja_punkty"] as? [[String:Any]])?.count==2,"punkty w odczycie")
    _ = try await offer(["typ":"kolor","korekcja":["kontrast":0.2]]);let next = desk.got!.result.clips[0];check(next.middle.map{$0.at}==made.middle.map{$0.at} && next.grades.allSatisfy{same($0.contrast,0.2)} && same(next.look(at:1.5).exposure,-0.4),"punkty użytkownika zostają")
    lines = try await offer(["typ":"kolor","korekcja_punkty":[[String:Any]]()]);check(desk.got!.result.clips[0].middle.isEmpty,"usunięcie punktów \(lines)")
    let bad = [await refused(["typ":"kolor","korekcja_punkty":[["t":0.01,"korekcja":[:]]]]),await refused(["typ":"kolor","korekcja_punkty":[["t":9,"korekcja":[:]]]]),await refused(["typ":"kolor","korekcja_punkty":[["t":1,"korekcja":[:]],["t":1.02,"korekcja":[:]]]]),await refused(["typ":"kolor","korekcja":["zamglenie":2]]),await refused(["typ":"kolor","korekcja":["maski":[["typ":"owal","korekcja":["zamglenie":0.5]]]]])];check(bad.allSatisfy{$0},"odrzucone \(bad)")
    desk.project = p;let course = try await ask("zmierz_obraz",["elementy":["1"],"przebieg":true]);let found = course["skoki_jasnosci"] as? [[String:Any]];check(found?.count==1,"skoki w przebiegu \(found ?? [])")
    print("OK • asystent: zamglenie, punkty, wyrównanie jasności i pomiar skoków")
}
