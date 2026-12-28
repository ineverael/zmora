import Foundation
import AVFoundation
import CoreImage
import AppKit
import simd

private func far(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->Double {let d = simd_abs(a-b);return max(d.x,d.y,d.z)}
private func v(_ c:RGB)->SIMD3<Double> {SIMD3(c.0,c.1,c.2)}
private func t3(_ c:SIMD3<Double>)->RGB {(c.x,c.y,c.z)}
@MainActor private final class Desk:AssistantHost {
    var project:Project,got:Proposal?,allowed = false
    var framesAllowed:Bool {allowed}
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    init(_ p:Project){project = p}
    func reach() throws->Reach {Reach(project,nil)}
    func receive(_ p:Proposal) throws {got = p}
    func log(_ t:String){}
}
private final class Drop:@unchecked Sendable {private let l = NSLock();private var a:[SIMD3<Double>]?;func set(_ x:[SIMD3<Double>]) {l.lock();a = x;l.unlock()};var got:[SIMD3<Double>]? {l.lock();defer {l.unlock()};return a}}
private final class Mark:@unchecked Sendable {private let l = NSLock();private var a = 0.0;func up(_ x:Double) {l.lock();a = max(a,x);l.unlock()};var top:Double {l.lock();defer {l.unlock()};return a}}

// Places found by colour, places made of a few shapes, tiles and their order.
@MainActor func testTiles(_ dir:URL) async throws {
    // Ranges of a colour.
    let sky = SIMD3(0.40,0.58,0.80),leaf = SIMD3(0.24,0.42,0.16),skin = SIMD3(0.78,0.58,0.46),grey = SIMD3(0.5,0.5,0.5)
    let blue = Tone(around:[SIMD3<Double>](repeating:sky,count:20))
    check(blue.valid && blue.weight(sky)>0.98 && blue.weight(leaf)<0.01 && blue.weight(skin)<0.01 && blue.weight(grey)<0.01,"barwa nieba \(blue)")
    var any = blue;any.width = 360;any.dull = 0;any.vivid = 1;any.dark = 0;any.bright = 1;check([sky,leaf,skin,grey].allSatisfy{any.weight($0)>0.98},"każda barwa")
    var red = Tone();red.hue = 5;red.width = 40;red.dull = 0.2;red.dark = 0;red.bright = 1;red.vivid = 1
    check(red.weight(SIMD3(0.8,0.2,0.24))>0.9 && red.weight(SIMD3(0.8,0.25,0.2))>0.9 && red.weight(sky)<0.01,"zakres przez zero")
    let ramp = (0...200).map{blue.weight(simd_mix(leaf,sky,SIMD3(repeating:Double($0)/200)))};check(zip(ramp,ramp.dropFirst()).allSatisfy{abs($0-$1)<0.15},"barwa bez skoków")

    // Four fields and a film of each kind.
    func scene(_ x:Double,_ y:Double)->SIMD3<Double> {y<0.5 ? (x<0.5 ? sky:skin):(x<0.5 ? leaf:grey)}
    let film = dir.appendingPathComponent("pola.mov"),tall = dir.appendingPathComponent("pion.mov")
    try await Lab.film(film,times:Lab.even(60,2000,60000),end:time(2),size:(640,360),color:{_ in (0,0,0)},pixel:{x,y in t3(scene(Double(x)/640,Double(y)/360))})
    try await Lab.film(tall,times:Lab.even(60,2000,60000),end:time(2),size:(180,320),color:{_ in (0,0,0)},pixel:{x,y in t3(scene(Double(x)/180,Double(y)/320))})
    let a = try await Movie.probe(film),b = try await Movie.probe(tall)
    var p = Project();p.addSource(a);p.addSource(b);try p.appendExcerpt(a,from:0,to:2);try p.appendExcerpt(b,from:0,to:2);let plain = p
    let none = try await Movie.make(plain),spots = [(0.2,0.2),(0.8,0.2),(0.2,0.8),(0.8,0.8),(0.35,0.3),(0.42,0.44),(0.65,0.62)]
    let boxes = [Probe.picture(try await MediaCache.shared.get(a.path)),Probe.picture(try await MediaCache.shared.get(b.path))]
    func at(_ m:Movie,_ k:Int,_ q:(Double,Double)) throws->SIMD3<Double> {v(try Lab.look(m,k==0 ? 0.5:2.5,x:boxes[k].minX+q.0*boxes[k].width,y:boxes[k].minY+q.1*boxes[k].height))}
    func place(_ areas:[Area],_ f:(inout Grade)->Void)->Mask {var m = Mask(areas[0]);m.more = Array(areas.dropFirst());f(&m.grade);return m}
    var found = Area.fresh(.colour);found.tone = blue;found.blur = nil
    var oval = Area.fresh(.oval);oval.x = 0.4;oval.y = 0.3;oval.width = 0.5;oval.height = 0.4;oval.soft = 0.5
    var up = Area.fresh(.gradient);up.y = 0.5;up.soft = 0.4
    func join(_ x:Area,_ j:Area.Join)->Area {var n = x;n.join = j;return n}
    func turned(_ x:Area)->Area {var n = x;n.invert.toggle();return n}
    // The rule, in the true order of a new project: whole picture, then places.
    func want(_ g:Grade,_ raw:SIMD3<Double>,_ k:Int,_ q:(Double,Double))->SIMD3<Double> {
        let s = g.seen,size = CGSize(width:boxes[k].width*1920,height:boxes[k].height*1080)
        func places(_ c:SIMD3<Double>)->SIMD3<Double> {
            s.masks.reduce(c){c,m in let w = m.share(m.areas.map{a in let w = a.tone?.weight(raw) ?? a.weight(q.0,q.1,size);return a.tone != nil && a.invert ? 1-w:w});return c*(1-w)+Grader(m.grade)(c)*w}
        }
        return g.late ? places(Grader(s.body)(raw)):Grader(s.body)(places(raw))
    }
    var joined:[[Area]] = [[found],[turned(found)],[found,join(oval,.common)],[found,join(oval,.subtract)],[oval,join(found,.add)],[found,join(up,.common),join(oval,.subtract)]]
    joined.append([oval,join(turned(up),.common)])
    for (n,areas) in joined.enumerated() {
        // Each joining goes both ways and in both orders, without every pair of the two.
        for outside in [false,true] {
            for late in [(n%2==0) != outside] {
                var g = Grade();g.exposure = 0.2;g.contrast = 0.1;g.temperature = 0.1
                var m = place(areas){$0.exposure = -0.7;$0.saturation = -0.3};m.outside = outside
                if late {g.add(m)} else {g.masks = [m]}
                check(g.valid && g.late==late,"dane \(n)");var q = plain;q.clips[0].grade = g;q.clips[1].grade = g;try q.validate()
                for (name,movie) in [("Metal",try await Movie.make(q,preview:true)),("CPU",try await Movie.make(q,preview:true,cpu:true))] {
                    for k in 0...1 {for s in spots {
                        let raw = try at(none,k,s),goal = want(g,raw,k,s),got = try at(movie,k,s)
                        check(far(got,goal)<0.03,"\(name), łączenie \(n), odwrócone \(outside), po barwach \(late), film \(k), \(s): \(got) zamiast \(goal)")
                    }}
                }
            }
        }
    }
    print("OK • barwa, dodaj, odejmij, część wspólna i odwrócenie: zgodne ze wzorem na Metal i CPU, w poziomie i pionie")

    // The place looks at the picture before correction: whatever the tiles do, it stays where it was.
    var g = Grade();g.temperature = 0.8;g.saturation = -0.9;g.add(place([found]){$0.exposure = -1.5});p.clips[0].grade = g
    let warm = try await Movie.make(p,preview:true);for s in spots {let raw = try at(none,0,s);check(far(try at(warm,0,s),want(g,raw,0,s))<0.03,"barwa sprzed korekcji \(s)")}
    // Pipette: the same colours, before correction.
    func pick(_ m:Movie,_ id:UUID,_ x:Double,_ y:Double,_ t:Double) async throws->[SIMD3<Double>] {
        let d = Drop();m.grades.ask(GradeTable.Pipette(clip:id,x:x,y:y){d.set($0)});_ = try Lab.look(m,t);check(d.got != nil,"pipeta bez odpowiedzi");return d.got ?? []
    }
    for (x,y,c) in [(0.2,0.2,sky),(0.8,0.2,skin),(0.2,0.8,leaf)] {
        let all = try await pick(warm,p.clips[0].id,x,y,0.5);check(all.count>=20 && all.allSatisfy{far($0,c)<0.04},"pipeta \(x) \(y): \(all.first ?? grey)")
        let t = Tone(around:all);check(t.valid && t.weight(c)>0.95 && [sky,skin,leaf].filter{far($0,c)>0.1}.allSatisfy{t.weight($0)<0.05},"zakres z pipety \(t)")
    }
    let side = try await pick(warm,p.clips[1].id,0.2,0.2,2.5);check(side.allSatisfy{far($0,sky)<0.05},"pipeta w pionie");warm.grades.ask(nil)
    print("OK • barwa liczona sprzed korekcji, pipeta w poziomie i pionie")

    // A burnt sky comes back also when the place works after the whole picture.
    var strong = Grade();strong.exposure = 0.7;p.clips[0].grade = strong;warm.grades.set(p);let burnt = try at(warm,0,(0.2,0.2))
    strong.add(place([up]){$0.exposure = -0.7});p.clips[0].grade = strong;warm.grades.set(p);let kept = try at(warm,0,(0.2,0.1)),same0 = try at(none,0,(0.2,0.1))
    check(burnt.z>0.98 && far(kept,same0)<0.03,"odzyskane niebo \(burnt) \(kept) \(same0)")
    // A tile that is off does nothing, and keeps its numbers.
    var full = Grade();full.temperature = 0.4;full.exposure = 0.5;full.saturation = -0.5;full.vignette = 0.6;full.add(place([found]){$0.exposure = -1})
    for t in Tile.allCases where t != .source {
        var x = full;x.turn(t,false);p.clips[0].grade = x;warm.grades.set(p);let off = try at(warm,0,(0.2,0.2));p.clips[0].grade = x.without(t);p.clips[0].grade.off = nil;warm.grades.set(p)
        check(try far(off,at(warm,0,(0.2,0.2)))<0.004 && x.valid && x.without(t) != x,"wyłączony \(t)");x.turn(t,true);check(x==full,"włączony z powrotem \(t)")
    }
    var hidden = full;hidden.masks[0].off = true;p.clips[0].grade = hidden;warm.grades.set(p);let blind = try at(warm,0,(0.2,0.2));var bare = full;bare.drop(0);check(bare.order==nil,"kolejność znika z ostatnim miejscem");p.clips[0].grade = bare;warm.grades.set(p)
    check(try far(blind,at(warm,0,(0.2,0.2)))<0.004,"wyłączone miejsce")
    // The row says what is really done.
    check(full.row==[.tile(.source),.tile(.white),.tile(.light),.tile(.colours),.place(0),.tile(.look)],"nowa kolejność")
    var older = full;older.order = nil;check(older.row==[.tile(.source),.place(0),.tile(.white),.tile(.light),.tile(.colours),.tile(.look)],"stara kolejność");older.profile = .appleLog
    check(older.row==[.tile(.source),.tile(.white),.place(0),.tile(.light),.tile(.colours),.tile(.look)],"stara kolejność z profilem")
    // Spotlight: colour inside, grey outside. An export never has it.
    p.clips[0].grade = full;warm.grades.set(p);warm.grades.spotlight = GradeTable.Spotlight(clip:p.clips[0].id,place:0)
    let inside = try at(warm,0,(0.2,0.2)),out = try at(warm,0,(0.2,0.8));check(inside.max()-inside.min()>0.08 && out.max()-out.min()<0.02 && out.max()<0.3,"wybrane miejsce \(inside) \(out)");warm.grades.spotlight = nil
    let file = dir.appendingPathComponent("kafelki.mov");p.clips[1].grade = full;try await Movie.make(p).export(file,protecting:Array(p.paths));let sent = AVURLAsset(url:file),fine = try await Movie.make(p,preview:true)
    for k in 0...1 {for s in spots {
        let e = v(try Lab.look(sent,k==0 ? 0.5:2.5,x:boxes[k].minX+s.0*boxes[k].width,y:boxes[k].minY+s.1*boxes[k].height));check(try far(e,at(fine,k,s))<0.04,"eksport \(k) \(s)")
    }}
    print("OK • kafelki: prawdziwa kolejność, wyłączniki, odzyskane niebo, pokazane miejsce, eksport jak podgląd")

    // Colour that changes in time: the place moves and its numbers go evenly from one end to the other.
    var from = Grade(),to = Grade();var one = place([found,join(oval,.common)]){$0.exposure = -1.4};from.add(one);one.more[0].x = 0.3;one.grade.exposure = 0;to = from;to.masks = [one]
    p = plain;p.clips[0].grade = from;p.clips[0].gradeEnd = to;try p.validate();let moving = try await Movie.make(p,preview:true)
    let l = try [0.03,1.0,1.95].map{t in simd_dot(v(try Lab.look(moving,t,x:0.35,y:0.3)),Grader.luma)};check(l[0]<l[1]-0.05 && l[1]<l[2]-0.05,"zmiana w czasie \(l)")
    var wrong = p;wrong.clips[0].gradeEnd!.masks[0].first.tone!.hue += 30;check((try? wrong.validate())==nil,"inna barwa na końcu")
    // An oval follows its object, the colour stays with the picture.
    p = plain;p.clips[0].trail = Trail(from:0,width:0.2,height:0.2,times:[0,2],xs:[0.2,0.4],ys:[0.25,0.25],sizes:[1,1])
    var tied = oval;tied.x = 0.2;tied.y = 0.25;tied.width = 0.12;tied.height = 0.3;tied.soft = 0.1;tied.follow = true
    var walk = Grade();walk.add(place([found,join(tied,.common)]){$0.exposure = -2});p.clips[0].grade = walk;try p.validate();let going = try await Movie.make(p,preview:true)
    func dark(_ t:Double,_ x:Double) throws->Bool {simd_dot(v(try Lab.look(going,t,x:x,y:0.25)),Grader.luma)<0.35}
    check(try dark(0.05,0.2) && !dark(0.05,0.4) && dark(1.95,0.4) && !dark(1.95,0.2),"owal za obiektem w miejscu z barwą")
    // Split screen: the sky changes only in the field of its own clip.
    p = plain;p.format = .tall;_ = try p.split([a,a],.rows2,over:0);p.layers[0].clip.grade.add(place([found]){$0.exposure = -2});try p.validate()
    let half = try await Movie.make(p,preview:true),whole = try await Movie.make({var q = p;q.layers[0].clip.grade = Grade();return q}(),preview:true)
    var changed = [0,0],still = [0,0],others = true
    for y in stride(from:0.05,to:1,by:0.15) {for x in stride(from:0.12,to:1,by:0.25) {
        let was = v(try Lab.look(whole,0.5,x:x,y:y)),now = v(try Lab.look(half,0.5,x:x,y:y));let h = y<0.5 ? 0:1;if far(was,sky)<0.05 {if far(was,now)>0.15 {changed[h] += 1} else {still[h] += 1}} else if far(was,now)>0.03 {others = false}
    }}
    check(others && changed.max()!>1 && changed.min()==0 && still[changed[0]>0 ? 0:1]==0 && still.max()!>1,"podział ekranu \(changed) \(still) \(others)")
    print("OK • miejsca: kolor zmienny w czasie, śledzenie, podział ekranu")

    // LOG and HDR: the place and the pipette see the ordinary picture made from the recording.
    p = plain;p.clips[0].grade.profile = .appleLog;let logged = try await Movie.make(p,preview:true),seen = try await pick(logged,p.clips[0].id,0.2,0.2,0.5),shown = try at(logged,0,(0.2,0.2))
    check(!seen.isEmpty && seen.allSatisfy{far($0,shown)<0.04} && far(shown,sky)>0.05,"pipeta w LOG \(seen.first ?? grey) \(shown)")
    var logSky = found;logSky.tone = Tone(around:seen);p.clips[0].grade.add(place([logSky]){$0.saturation = -1});try p.validate()
    for cpu in [false,true] {
        let m = try await Movie.make(p,preview:true,cpu:cpu),x = try at(m,0,(0.2,0.2)),y = try at(m,0,(0.8,0.2)),y0 = try at(logged,0,(0.8,0.2))
        check(x.max()-x.min()<0.04 && far(y,y0)<0.03,"barwa w LOG, procesor \(cpu): \(x) \(y) \(y0)")
    }
    let hlg = dir.appendingPathComponent("hdr.mov");try await Lab.film(hlg,times:Lab.even(30,1000,30000),end:time(1),size:(640,360),hdr:true,color:{_ in (0.5,0.62,0.42)})
    let h = try await Movie.probe(hlg);var hp = Project();hp.addSource(h);try hp.appendExcerpt(h,from:0,to:1);hp.addSource(a);try hp.appendExcerpt(a,from:0,to:1)
    for cpu in [false,true] {
        // Inside HDR numbers mean something else, but the found colour is as the user sees it.
        let m = try await Movie.make(hp,preview:true,cpu:cpu,hdr:true),c = try await pick(m,hp.clips[1].id,0.2,0.2,1.5);check(!c.isEmpty && c.allSatisfy{far($0,sky)<0.06},"pipeta zwykłego filmu w HDR \(c.first ?? grey)")
        let e = try await pick(m,hp.clips[0].id,0.5,0.5,0.5);check(!e.isEmpty,"pipeta HDR");let t = Tone(around:e)
        var q = hp,z = Area.fresh(.colour);z.tone = t;q.clips[0].grade.add(place([z]){$0.exposure = -2});z.tone = Tone(around:c);q.clips[1].grade.add(place([z]){$0.exposure = -2});try q.validate()
        let n = try await Movie.make(q,preview:true,cpu:cpu,hdr:true)
        func level(_ m:Movie,_ t:Double,_ x:Double,_ y:Double) throws->Double {simd_dot(v(try Lab.look(m,t,x:x,y:y)),Grader.luma)}
        check(try level(n,0.5,0.5,0.5)<level(m,0.5,0.5,0.5)*0.75,"barwa w HDR, procesor \(cpu)");check(try level(n,1.5,0.2,0.2)<level(m,1.5,0.2,0.2)*0.75 && abs(level(n,1.5,0.8,0.8)-level(m,1.5,0.8,0.8))<0.02,"zwykły film w HDR, procesor \(cpu)")
    }
    print("OK • barwa w LOG i HDR, na Metal i CPU")

    // Files. A new number only for a project that uses something new.
    var old = plain,m0 = Mask.fresh(.oval);m0.grade.exposure = 0.3;old.clips[0].grade.masks = [m0]
    check(old.stamped.version==5,"stare maski zostają przy 5: \(old.stamped.version)")
    let text = String(decoding:try JSONEncoder().encode(old.clips[0].grade),as:UTF8.self);check(!["more","order","\"off\"","outside","tone","blur","join","name"].contains(where:text.contains),"stary zapis masek \(text)")
    let news:[(String,(inout Grade)->Void)] = [("kolejność",{$0.masks = [];$0.add(m0)}),("wyłączony kafelek",{$0.turn(.light,false)}),("wyłączone miejsce",{$0.masks[0].off = true}),("nazwa",{$0.masks[0].name = "Niebo"}),
        ("barwa",{$0.masks[0].first = found}),("kształty",{$0.masks[0].more = [join(up,.common)]}),("odwrócona całość",{$0.masks[0].outside = true}),("pięć miejsc",{$0.masks = [Mask](repeating:m0,count:5)})]
    let saved = dir.appendingPathComponent("kafelki.lumora")
    for (name,f) in news {
        var q = old;f(&q.clips[0].grade);try q.save(saved);let r = try Project.open(saved);check(r.version==19 && r==q.stamped && r.clips[0].grade==q.clips[0].grade,"zapis: \(name), format \(r.version)")
        q.clips[0].grade = old.clips[0].grade;check(q.stamped.version==5,"powrót do 5 po \(name)")
    }
    var bad = Grade();bad.masks = [Mask](repeating:m0,count:Mask.most+1);check(!bad.valid,"za dużo miejsc")
    bad.masks = [Mask](repeating:place([oval,join(oval,.add),join(oval,.add)]){_ in},count:5);check(!bad.valid,"za dużo kształtów");bad.masks = [place([Area](repeating:oval,count:5)){_ in}];check(!bad.valid,"pięć kształtów w miejscu")
    var broken = found;broken.tone = nil;bad.masks = [Mask(broken)];check(!bad.valid,"barwa bez zakresu");bad.masks = [Mask(join(oval,.add))];check(!bad.valid,"pierwszy kształt bez łączenia")
    print("OK • format 19 tylko dla nowych rzeczy, stare maski zapisane jak dawniej, błędne dane")
    try await assistantTiles(plain,found,sky)

    // Full HD on this computer.
    var pixels:CVPixelBuffer?;CVPixelBufferCreate(nil,1920,1080,kCVPixelFormatType_32BGRA,[kCVPixelBufferIOSurfacePropertiesKey:[:],kCVPixelBufferMetalCompatibilityKey:true] as CFDictionary,&pixels)
    let area = CGRect(x:0,y:0,width:1920,height:1080);var times:[String] = [],worst = 0.0
    for (name,n,shapes) in [("4 barwy",4,1),("6 barw",6,1),("6 miejsc po 2 kształty",6,2)] {
        var g = Grade();g.exposure = 0.2;for k in 0..<n {var c = Area.fresh(.colour);c.tone!.hue = Double(k)*50;g.add(place(shapes==1 ? [c]:[c,join(oval,.common)]){$0.exposure = 0.1*Double(k+1)})}
        p = plain;p.clips[0].grade = g;try p.validate();let step = try await Movie.make(p).video.instructions[0] as! Step;var start = Date()
        for i in 0..<34 {if i==4 {start = Date()};autoreleasepool{Renderer.gpu.render(Renderer.compose(pixels,step,area),to:pixels!,bounds:area,colorSpace:nil)}}
        let ms = Date().timeIntervalSince(start)*1000/30;times.append(name+String(format:" %.1f ms",ms));worst = max(worst,ms)
    }
    print("Klatka 1080p, Metal: "+times.joined(separator:", ")+".");// Other programs may take a part of the card, so this only catches something really wrong.
    check(worst<80,"miejsca za wolne")
}
@MainActor private func assistantTiles(_ plain:Project,_ found:Area,_ sky:SIMD3<Double>) async throws {
    let desk = Desk(plain),s = Assistant(host:desk)
    func call(_ n:String,_ d:[String:Any]) async throws->[[String:Any]] {
        let r = try await s.call(n,n=="odczytaj_montaz" ? d:d.merging(["wersja":Reach(desk.project,nil).revision]){$1}),c = r["content"] as? [[String:Any]] ?? []
        if r["isError"] as? Bool==true {throw Failure.message(c.first?["text"] as? String ?? "")};return c
    }
    func ask(_ n:String,_ d:[String:Any]) async throws->[String:Any] {try JSONSerialization.jsonObject(with:Data((try await call(n,d)[0]["text"] as! String).utf8)) as! [String:Any]}
    func offer(_ g:[String:Any]) async throws->[String] {_ = try await ask("zaproponuj_zmiany",["tytul":"Test","uzasadnienie":"Test","zmiany":[["typ":"kolor","element":"1","korekcja":g]]]);return desk.got!.lines}
    func n(_ x:Any?)->Double {(x as? NSNumber)?.doubleValue ?? .nan}
    let t = found.tone!
    let niebo:[String:Any] = ["typ":"barwa","nazwa":"Niebo","barwa":["odcien":t.hue.rounded(),"zakres":60,"nasycenie":[0.15,1],"jasnosc":[0.2,1],"miekkosc":0.3],"rozmycie":0.1,"korekcja":["ekspozycja":-0.5],"ksztalty":[["typ":"gradient","y":0.5,"miekkosc":0.2,"laczenie":"wspolna"]]]
    // The trial measures inside and outside of the place, and its share.
    let r = try await ask("zmierz_obraz",["elementy":["1"],"korekcja":["maski":[niebo]]]),place = ((r["pomiary"] as! [[String:Any]])[0]["miejsca"] as! [[String:Any]])[0]
    let inside = place["w_srodku"] as! [String:Any],outside = place["poza"] as! [String:Any]
    check(place["nazwa"] as? String=="Niebo" && same(n(place["udzial"]),0.25,0.05) && place["skacze"] as? Bool==false && n(inside["b"])>n(inside["r"])+0.1 && n(outside["b"])<n(outside["r"]),"pomiar miejsca \(place)")
    check(n(inside["b"])<sky.z-0.05 && desk.project==plain,"próba bez zmiany montażu")
    var lines = try await offer(["maski":[niebo]])
    check(lines==["Ujęcie 1 • nowe miejsce „Niebo”: barwa + gradient i ekspozycja +0.00 → -0.50"],"nowe miejsce \(lines)")
    let made = desk.got!.result;check(made.clips[0].grade.late && made.clips[0].grade.masks[0].areas.count==2 && made.stamped.version==19,"miejsce asystenta po barwach")
    // Reading and sending back changes nothing.
    desk.project = made;desk.project.clips[0].grade.turn(.look,false);desk.project.clips[0].grade.vignette = 0.4;try desk.project.validate();let mine = desk.project.clips[0].grade
    func read() async throws->[String:Any] {((try await ask("odczytaj_montaz",[:]))["elementy"] as! [[String:Any]])[0]["korekcja"] as! [String:Any]}
    let known = try await read();check(known["wylaczone"] as? [String]==["wyglad"],"wyłączone kafelki widoczne")
    lines = try await offer(["kontrast":0.2,"maski":known["maski"]!]);check(lines==["Ujęcie 1 • Światło: kontrast +0.00 → +0.20"] && desk.got!.result.clips[0].grade.masks==mine.masks && desk.got!.result.clips[0].grade.off==[.look],"kafelki użytkownika \(lines)")
    lines = try await offer(["winieta":0.6]);check(lines.count==1 && lines[0].contains("Wygląd: winieta") && lines[0].contains("kafelek jest wyłączony"),"zmiana w wyłączonym kafelku \(lines)")
    lines = try await offer(["wylaczone":[String]()]);check(lines==["Ujęcie 1 • włączony kafelek Wygląd"],"włączenie \(lines)")
    var off = (known["maski"] as! [[String:Any]])[0];off["wlaczone"] = false;lines = try await offer(["maski":[off]]);check(lines==["Ujęcie 1 • miejsce „Niebo”: wyłączone"],"wyłączone miejsce \(lines)")
    Language.now = .english;let en = lines.map(English.line);Language.now = .polish;check(en==["Clip 1 • place “Niebo”: turned off"],"po angielsku \(en)")
    lines = try await offer(["maski":[[String:Any]]()]);check(lines==["Ujęcie 1 • usunięte miejsce „Niebo”"],"usunięte miejsce \(lines)")
    // Masks of an older project stay before the correction, and the assistant is told so.
    var old = plain,m = Mask.fresh(.gradient);m.grade.exposure = -0.3;old.clips[0].grade.masks = [m];desk.project = old
    let head = ((try await ask("odczytaj_montaz",[:]))["elementy"] as! [[String:Any]])[0];check(head["miejsca_przed_korekcja"] as? Bool==true || (head["korekcja"] as? [String:Any])?["miejsca_przed_korekcja"] as? Bool==true,"stara kolejność podana")
    _ = try await offer(["maski":(try await read()["maski"] as! [[String:Any]])+[niebo]]);check(!desk.got!.result.clips[0].grade.late && desk.got!.result.clips[0].grade.masks[0]==m,"stara kolejność zostaje")
    for wrong in [["typ":"barwa","korekcja":["ekspozycja":1]],["typ":"barwa","barwa":["odcien":400],"korekcja":["ekspozycja":1]],["typ":"barwa","barwa":["odcien":40,"jasnosc":[0.8,0.2]],"korekcja":["ekspozycja":1]],["typ":"osoba","x":0.5,"korekcja":["ekspozycja":1]],
        ["typ":"owal","rozmycie":0.2,"korekcja":["ekspozycja":1]],["typ":"owal","korekcja":["ekspozycja":1],"ksztalty":[["typ":"owal"]]],["typ":"owal","korekcja":["wylaczone":["biel"]]]] as [[String:Any]] {
        check(await fails{_ = try await offer(["maski":[wrong]])},"przyjęto \(wrong)")
    }
    check(await fails{_ = try await offer(["wylaczone":["niebo"]])},"nieznany kafelek")
    // A picture of the mask only with the user's consent.
    desk.project = made;check(await fails{_ = try await call("pokaz_klatki",["element":"1","liczba":1,"maska":1])},"klatka maski bez zgody")
    desk.allowed = true;let shown = try await call("pokaz_klatki",["element":"1","liczba":1,"maska":1]);check(shown.contains{$0["type"] as? String=="image"},"klatka maski za zgodą")
    check(await fails{_ = try await call("pokaz_klatki",["element":"1","liczba":1,"maska":2])},"nie ma takiej maski")
    print("OK • asystent: te same kafelki, pomiar w miejscu i poza nim, opis po polsku, klatka maski tylko za zgodą")
}
// People found ahead, kept in files, and never waited for by the preview.
@MainActor func testSilhouettes(_ dir:URL) async throws {
    let w = 640,h = 360
    let c = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    for x in 0..<32 {for y in 0..<18 {c.setFillColor(CGColor(red:(x+y)%2==0 ? 0.35:0.55,green:0.5,blue:0.35,alpha:1));c.fill(CGRect(x:x*20,y:y*20,width:20,height:20))}}
    NSGraphicsContext.current = NSGraphicsContext(cgContext:c,flipped:false);("🧍🏻‍♂️" as NSString).draw(at:NSPoint(x:10,y:0),withAttributes:[.font:NSFont.systemFont(ofSize:280)]);NSGraphicsContext.current = nil
    let who = c.makeImage()!,raw = who.dataProvider!.data! as Data,row = who.bytesPerRow,film = dir.appendingPathComponent("osoba.mov")
    // In the second half the figure stands on the right.
    try await Lab.film(film,times:Lab.even(24,1000,8000),end:time(3),size:(w,h),color:{_ in (0,0,0)},pixel:{x,y in let i = y*row+x*4;return (Double(raw[i])/255,Double(raw[i+1])/255,Double(raw[i+2])/255)})
    let a = try await Movie.probe(film);var p = Project();p.addSource(a);try p.appendExcerpt(a,from:0,to:3);let plain = try await Movie.make(p)
    let folder = dir.appendingPathComponent("P"),smooth = SmoothStore(folder:folder),prep = PrepStore(folder:folder);Silhouettes.shared.forget()
    var m = Mask.fresh(.person);m.grade.exposure = -2.5;m.name = "Osoba";p.clips[0].grade.add(m);try p.validate();check(p.stamped.version==19 && p.clips[0].seeksPerson && !p.seeking.isEmpty,"miejsce z osobą")
    func light(_ m:Movie,_ x:Double,_ y:Double = 0.5,_ t:Double = 0.5) throws->Double {simd_dot(v(try Lab.look(m,t,x:x,y:y)),Grader.luma)}
    func dimmed(_ m:Movie,_ t:Double = 0.5) throws->Bool {try light(m,0.25,0.5,t)<light(plain,0.25,0.5,t)*0.7 && abs(light(m,0.7,0.5,t)-light(plain,0.7,0.5,t))<0.02}
    // Nothing found yet: the preview goes on without the place, at once.
    let early = try await Movie.make(p,preview:true,smooth:smooth),start = Date();check(try abs(light(early,0.25)-light(plain,0.25))<0.01,"podgląd bez gotowej maski");check(Date().timeIntervalSince(start)<2,"podgląd czeka na maskę")
    let need = prep.missing(await p.preps()).filter{$0.kind == .person};check(need.count==2 && need[0].to-need[0].from==2,"dwa kawałki \(need)")
    check(await fails{_ = try await Movie.make(p,fine:true,smooth:smooth)},"eksport bez masek")
    // The frame on the screen comes first.
    try await SilhouetteMaker.first(a.path,0.5,SilhouetteMaker.rate(p.clips[0],p.fps));check(try dimmed(early),"klatka spod głowicy najpierw")
    // Stopped halfway it leaves nothing behind.
    let seen = Mark(),piece = need[0],work = Task {try await prep.make(piece){seen.up($0)}};while seen.top==0 {try await Task.sleep(nanoseconds:5_000_000)};work.cancel()
    check(await fails{try await work.value},"przerwanie");check(prep.find(piece)==nil && ((try? FileManager.default.contentsOfDirectory(atPath:folder.path)) ?? []).isEmpty,"resztki po przerwaniu")
    let began = Date();for n in need {try await prep.make(n){seen.up($0)}};let took = Date().timeIntervalSince(began)
    check(prep.missing(await p.preps()).isEmpty && seen.top>0.5,"wszystkie kawałki i postęp")
    Silhouettes.shared.forget();check(Silhouettes.shared.mask(a.path,0.5)==nil,"zapomniane")
    for (name,movie) in [("podgląd",try await Movie.make(p,preview:true,smooth:smooth)),("procesor",try await Movie.make(p,preview:true,cpu:true,smooth:smooth)),("film",try await Movie.make(p,fine:true,smooth:smooth))] {
        for t in [0.03,0.5,1.97,2.03,2.9] {check(try dimmed(movie,t),"osoba, \(name), \(t)")}
    }
    let file = dir.appendingPathComponent("z osoba.mov");try await Movie.make(p,fine:true,smooth:smooth).export(file,protecting:Array(p.paths));let sent = AVURLAsset(url:file)
    check(simd_dot(v(try Lab.look(sent,2.5,x:0.25,y:0.5)),Grader.luma)<(try light(plain,0.25))*0.75,"osoba w eksporcie")
    // Trimming, speed and other clips of the same film use what is already found.
    var cut = p;cut.clips[0].start = 0.7;check(prep.missing(await cut.preps()).isEmpty,"przycięcie bez nowej pracy");var slow = p;slow.clips[0].speed = 0.25;slow.clips[0].speedEnd = 0.25;check(!prep.missing(await slow.preps()).isEmpty,"zwolnienie chce gęstszych masek")
    var off = p;off.clips[0].grade.masks[0].off = true;check(await off.preps().isEmpty,"wyłączone miejsce nie szuka osoby")
    // Everything but the person, and a person inside a drawn shape.
    var back = p;back.clips[0].grade.masks[0].first.invert = true;let rest = try await Movie.make(back,preview:true,smooth:smooth);let br = try [light(rest,0.7),light(plain,0.7),light(rest,0.25),light(plain,0.25)];check(br[0]<br[1]*0.7 && br[2]>br[3]*0.85,"tło bez osoby \(br)")
    var low = p,g = Area.fresh(.gradient);g.y = 0.5;g.soft = 0.05;g.join = .common;low.clips[0].grade.masks[0].more = [g];let upper = try await Movie.make(low,preview:true,smooth:smooth)
    check(try light(upper,0.25,0.35)<light(plain,0.25,0.35)*0.8 && abs(light(upper,0.25,0.65)-light(plain,0.25,0.65))<0.03,"część wspólna z gradientem")
    // Seen and removable in the list of files.
    let store = Storage(app:dir.appendingPathComponent("app"),proxies:folder,photos:dir.appendingPathComponent("zdjecia")),list = store.read(current:p,found:[])
    let kept = list.media.filter{$0.kind == .people};check(kept.count==2 && kept.allSatisfy{$0.bytes>0 && list.users[$0.url.path]?.contains("otwarty")==true},"maski osób na liście plików")
    print(String(format:"OK • osoba: podgląd nie czeka, klatka spod głowicy najpierw, przerwanie, eksport, pliki. Szukanie 24 klatek: %.1f s, %.0f KB",took,Double(kept.reduce(0){$0+$1.bytes})/1000))
}
