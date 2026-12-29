import Foundation
import AVFoundation
import simd

private func v(_ c:RGB)->SIMD3<Double> {SIMD3(c.0,c.1,c.2)}
private func far(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->Double {(abs(a-b)).max()}
private func pure(_ h:Double,_ s:Double = 0.6,_ top:Double = 0.7)->SIMD3<Double> {
    let x = h.truncatingRemainder(dividingBy:360)/60,i = Int(x),f = x-Double(i),p = top*(1-s),q = top*(1-s*f),t = top*(1-s*(1-f))
    return [SIMD3(top,t,p),SIMD3(q,top,p),SIMD3(p,top,t),SIMD3(p,q,top),SIMD3(t,p,top),SIMD3(top,p,q)][i]
}
private func hue(_ c:SIMD3<Double>)->Double {Tone.read(c).hue}
private func apart(_ a:Double,_ b:Double)->Double {let d = abs(a-b).truncatingRemainder(dividingBy:360);return min(d,360-d)}
// Curves by hue, brightness and saturation.
@MainActor func testHueCurves(_ dir:URL) async throws {
    typealias K = HueCurves.Kind
    func grade(_ k:K,_ p:[Dot])->Grade {var g = Grade();g.setHue(k,p);return g}
    let grey = SIMD3(repeating:0.45),blue = pure(220),red = pure(2),green = pure(120)
    // Nothing drawn, or a line in the middle, is nothing at all.
    for k in K.allCases {check(grade(k,[Dot(x:0.2,y:0.5),Dot(x:0.7,y:0.5)])==Grade(),"płaska krzywa \(k)")}
    // A point holds only its neighbourhood.
    let sky = grade(.vivid,HueCurves.adding(220/360,1,to:[],.vivid).0),s = Grader(sky)
    check(Tone.read(s(blue)).vivid>Tone.read(blue).vivid*1.3 && far(s(red),red)<0.001 && far(s(green),green)<0.001 && far(s(grey),grey)<0.0001,"nasycenie jednego odcienia \(s(blue))")
    check(abs(simd_dot(s(blue),Grader.luma)-simd_dot(blue,Grader.luma))<0.01,"jasność bez zmian")
    check(simd_length(Bands.plane(Grader(grade(.vivid,[Dot(x:220/360,y:0)]))(blue)))<0.005,"nasycenie do zera")
    let turned = Grader(grade(.hue,[Dot(x:0.5,y:0.75)]))(green);check(apart(hue(turned),120+45)<8 && far(Grader(grade(.hue,[Dot(x:0.5,y:0.75)]))(grey),grey)<0.0001,"obrót odcienia o 45° \(hue(turned))")
    let lit = Grader(grade(.light,HueCurves.adding(220/360,0.8,to:[],.light).0));check(lit(blue).z>blue.z*1.2 && far(lit(red),red)<0.001 && far(lit(grey),grey)<0.0001,"jasność odcienia")
    let dark = Grader(grade(.byLight,[Dot(x:0,y:0),Dot(x:0.3,y:0.5),Dot(x:1,y:0.5)])),deep = pure(220,0.6,0.12);check(simd_length(Bands.plane(dark(deep)))<simd_length(Bands.plane(deep))*0.6 && far(dark(pure(60)),pure(60))<0.01,"nasycenie cieni")
    let pale = Grader(grade(.byVivid,[Dot(x:0,y:0.9),Dot(x:0.4,y:0.5),Dot(x:1,y:0.5)])),faint = pure(30,0.15);check(Tone.read(pale(faint)).vivid>0.18 && far(pale(pure(30,0.8)),pure(30,0.8))<0.001,"nasycenie bladych kolorów")
    // Red lies at both ends: no step there, wherever the points are.
    for k in [K.hue,.vivid,.light] {for p in [[Dot(x:0.98,y:0.9),Dot(x:0.3,y:0.5)],[Dot(x:0.02,y:0.1),Dot(x:0.5,y:0.6),Dot(x:0.9,y:0.7)],HueCurves.adding(0.01,0.9,to:[],k).0] {
        let l = HueCurves.line(p.sorted{$0.x<$1.x},k),g = Grader(grade(k,p.sorted{$0.x<$1.x}))
        check(abs(l(0)-l(1))<0.001 && abs(l(0.004)-l(0.996))<0.08,"szew krzywej \(k) \(l(0)) \(l(1))");check(far(g(pure(359.9)),g(pure(0.1)))<0.01,"szew przy czerwieni \(k)")
    }}
    // Smooth everywhere, also where a colour passes into grey.
    var wild = Grade();for (i,k) in K.allCases.enumerated() {wild.setHue(k,k.round ? [Dot(x:0.1,y:0.9),Dot(x:0.45,y:0.15),Dot(x:0.8,y:0.7)]:[Dot(x:0,y:0.5),Dot(x:0.5,y:i==3 ? 0.8:0.3),Dot(x:1,y:0.5)])}
    let all = Grader(wild);var step = 0.0;for h in stride(from:0.0,to:360,by:15) {var was = all(pure(h,0));for n in 1...400 {let c = all(pure(h,Double(n)/400));step = max(step,far(c,was));was = c}};check(step<0.04,"gładkie przejście do szarości \(step)")
    // The pipette: a point on the line, in the place of the colour as the curves get it.
    var c = HueCurves();check(c.pin(.vivid,0.6) && c[.vivid].count==3 && c[.vivid][1].y==0.6,"pipeta na pustej krzywej");let old = c;check(c.pin(.vivid,0.605) && c==old,"ten sam kolor drugi raz")
    check(c.pin(.vivid,0.1) && c[.vivid].count==4 && abs(c[.vivid][0].y-0.5)<0.01,"pipeta na linii");check(HueCurves.place(grey,.hue)==nil && abs(HueCurves.place(blue,.light)!-220/360)<0.001 && abs(HueCurves.place(grey,.byLight)!-0.45)<0.0001,"miejsce koloru")
    var warm = Grade();warm.temperature = 1;warm.exposure = 0.5;check(far(warm.reaching(blue),Grader(warm)(blue))<0.0001,"kolor po bieli i świetle");warm.flow = [.colours,.white,.light];check(far(warm.reaching(blue),blue)<0.0001,"krzywe przed bielą")
    var spot = Mask.fresh(.oval);spot.grade.exposure = -1;var two = Grade();two.temperature = 1;two.add(spot);check(far(two.reaching(blue,place:0),Grader(spot.grade)(Grader({var g = Grade();g.temperature = 1;return g}())(blue)))<0.0001,"kolor w miejscu")
    // Colour over time.
    let a = grade(.vivid,[Dot(x:0.6,y:1)]),half = Grade.mix(Grade(),a,0.5);check(half.hueCurve(.vivid)==[Dot(x:0.6,y:0.75)] && Grade.mix(a,Grade(),1)==Grade() && Grade.mix(a,a,0.3)==a,"połowa drogi \(half.hueCurve(.vivid))")
    let many = grade(.hue,(0..<20).map{Dot(x:Double($0)/20,y:0.6)}),more = grade(.hue,(0..<20).map{Dot(x:Double($0)/20+0.02,y:0.4)});check(Grade.mix(many,more,0.4).valid && abs(HueCurves.line(Grade.mix(many,more,0.5).hueCurve(.hue),.hue)(0)-0.5)<0.03,"dużo punktów po drodze")
    // Steps of colour.
    check(a.holds(.colours) && a.without(.colours)==Grade() && !a.holds(.light),"kafelek barw");var took = Grade();took.take(.colours,a);check(took==a && a.tidy==a,"przeniesienie barw")
    var off = a;off.turn(.colours,false);check(off.seen==Grade(),"wyłączony kafelek")
    // Metal, the processor, the export, a place, a style and a group.
    let film = dir.appendingPathComponent("krzywe.mov");try await Lab.film(film,times:Lab.even(20,200,6000),end:time(20.0/30),size:(320,180),color:{_ in (0,0,0)},pixel:{x,_ in let c = x<80 ? blue:(x<160 ? red:(x<240 ? green:grey));return (c.x,c.y,c.z)})
    let clip = try await Movie.probe(film);var p = Project();p.addSource(clip);try p.appendExcerpt(clip,from:0,to:0.6);let none = try await Movie.make(p);check(p.stamped.version<24,"zwykły projekt")
    p.clips[0].grade = wild;try p.validate();let gpu = try await Movie.make(p),cpu = try await Movie.make(p,cpu:true),out = dir.appendingPathComponent("krzywe-wynik.mov");try await gpu.export(out,protecting:Array(p.paths))
    for x in [0.12,0.37,0.62,0.87] {
        let raw = v(try Lab.look(none,0.3,x:x)),m = v(try Lab.look(gpu,0.3,x:x)),q = v(try Lab.look(cpu,0.3,x:x)),e = v(try Lab.look(AVURLAsset(url:out),0.3,x:x))
        check(far(m,all(raw))<0.02 && far(m,q)<0.012 && far(m,e)<0.03,"wzór, Metal, procesor i eksport \(x): \(all(raw)) \(m) \(q) \(e)")
    }
    var o = p;o.clips[0].grade = Grade();spot.grade = sky;spot.first.width = 2;spot.first.height = 2;spot.first.soft = 0;o.clips[0].grade.add(spot);let part = try await Movie.make(o)
    check(try far(v(try Lab.look(part,0.3,x:0.12)),s(v(try Lab.look(none,0.3,x:0.12))))<0.02 && far(v(try Lab.look(part,0.3,x:0.37)),v(try Lab.look(none,0.3,x:0.37)))<0.01,"krzywe w miejscu")
    let file = dir.appendingPathComponent("krzywe.lumora");try p.save(file);let back = try Project.open(file);check(back.version==24 && back.clips==p.clips && o.stamped.version==24,"zapis krzywych barw")
    var worn = p;worn.clips[0].grade = Grade();worn.clips[0].worn = Worn(style:Style(id:"proba",name:"Próba",grade:sky));check(worn.stamped.version==24,"numer ze stylem")
    var bad = p;bad.clips[0].grade.setHue(.hue,[Dot(x:1.4,y:0.7)]);check(await fails{try bad.validate()},"punkt poza krzywą")
    let text = String(decoding:try JSONEncoder().encode(Grade()),as:UTF8.self);check(!text.contains("hues"),"zapis bez krzywych jak dawniej")
    print("OK • krzywe barw: pięć rodzajów, szew przy czerwieni, pipeta, czas, miejsca, Metal, procesor, eksport, zapis")
}
