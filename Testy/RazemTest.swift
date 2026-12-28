import Foundation
import AVFoundation
import CoreGraphics
import simd

private func far(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->Double {simd_abs(a-b).max()}
private func v(_ c:RGB)->SIMD3<Double> {SIMD3(c.0,c.1,c.2)}

// Haze, points of colour and evened brightness together with groups and matching.
@MainActor func testTogether(_ dir:URL) async throws {
    func scene(_ x:Double,_ y:Double)->SIMD3<Double> {
        if y<0.3 {return SIMD3(0.45,0.60,0.78)*(0.85+0.3*x)}
        if x<0.3 {return SIMD3(0.26,0.40,0.18)*(0.6+y*0.7)};return SIMD3(repeating:0.12+0.62*x*(1.2-y*0.5))
    }
    func film(_ name:String,_ f:@escaping (SIMD3<Double>)->SIMD3<Double>) async throws->Clip {
        let u = dir.appendingPathComponent(name+".mov")
        try await Lab.film(u,times:Lab.even(60,2000,60000),end:time(2),size:(640,360),color:{_ in (0,0,0)},pixel:{x,y in let c = simd_clamp(f(scene(Double(x)/640,Double(y)/360)),SIMD3(repeating:0),SIMD3(repeating:1));return (c.x,c.y,c.z)})
        return try await Movie.probe(u)
    }
    var dark = Grade();dark.exposure = -0.7;dark.temperature = 0.2
    let all = [try await film("razem-wzor",{$0}),try await film("razem-ciemny",{Grader(dark)($0)})]
    var p = Project();for c in all {p.addSource(c);try p.appendExcerpt(c,from:0,to:2)}
    let spots = [(0.2,0.7),(0.5,0.6),(0.8,0.5),(0.6,0.15)]
    var warm = Grade();warm.temperature = 0.25;warm.exposure = -0.3;warm.saturation = -0.2
    var oval = Area.fresh(.oval);oval.x = 0.8;oval.y = 0.5;oval.width = 0.3;oval.height = 0.3;var place = Mask(oval);place.grade.exposure = 0.5

    // The group lies over the finished colour of a clip, also one without haze, with haze and places in both orders.
    for (name,haze,places) in [("zamglenie",0.5,0),("zamglenie i miejsce",0.5,1),("zamglenie i starsza kolejność",0.5,2),("samo miejsce",0,1)] {
        var a = p;a.clips[0].grade.haze = haze;a.clips[0].grade.exposure = 0.2;a.clips[0].grade.temperature = -0.1
        if places==1 {a.clips[0].grade.add(place)} else if places==2 {a.clips[0].grade.masks = [place]}
        var b = a;_ = try b.group([b.clips[0].id],"Las",warm);try b.validate()
        for cpu in [false,true] {
            let alone = try await Movie.make(a,preview:true,cpu:cpu),both = try await Movie.make(b,preview:true,cpu:cpu)
            for s in spots {let base = v(try Lab.look(alone,1,x:s.0,y:s.1)),got = v(try Lab.look(both,1,x:s.0,y:s.1)),want = Grader(warm)(base);check(far(got,want)<0.03 && far(got,base)>0.02,"\(name), CPU \(cpu), \(s): \(got) zamiast \(want)")}
        }
    }
    // Next to no haze changes next to nothing: every setting works once, whatever the recording is and wherever the places are.
    let table = dir.appendingPathComponent("razem.cube");var text = "LUT_3D_SIZE 17\n"
    for b in 0..<17 {for y in 0..<17 {for r in 0..<17 {text += "\(pow(Double(r)/16,0.9)) \(pow(Double(y)/16,0.9)) \(pow(Double(b)/16,0.9))\n"}}};try Data(text.utf8).write(to:table)
    for (name,profile,lut,places) in [("zwykłe",nil,false,0),("z miejscem",nil,false,1),("starsza kolejność",nil,false,2),("LOG",Profile.appleLog,false,0),("LOG z miejscem",.appleLog,false,1),("tabela",nil,true,0),("tabela z miejscem",nil,true,1)] as [(String,Profile?,Bool,Int)] {
        var a = p;var g = Grade();g.exposure = profile==nil ? 0.5:-0.5;g.temperature = 0.15;g.tint = -0.1;g.contrast = 0.1;g.saturation = -0.2;g.profile = profile;if lut {g.inputLut = table.path}
        if places==1 {g.add(place)} else if places==2 {g.masks = [place]}
        a.clips[0].grade = g;var b = a;b.clips[0].grade.haze = 0.001;try b.validate()
        for cpu in [false,true] {
            let x = try await Movie.make(a,preview:true,cpu:cpu),y = try await Movie.make(b,preview:true,cpu:cpu)
            for s in spots {let was = v(try Lab.look(x,1,x:s.0,y:s.1)),now = v(try Lab.look(y,1,x:s.0,y:s.1));check(far(was,now)<0.02,"ślad zamglenia, \(name), CPU \(cpu), \(s): \(was) → \(now)")}
        }
    }
    // Points of colour under a group.
    var moving = p;moving.clips[0].grade.exposure = -0.5;let k = try moving.clips[0].addShade(1);var g = moving.clips[0].shade(k);g.exposure = 0.4;g.haze = 0.4;moving.clips[0].tint = moving.clips[0].toned(k,g)
    var team = moving;_ = try team.group([team.clips[0].id],"Las",warm);try team.validate()
    let one = try await Movie.make(moving,preview:true),two = try await Movie.make(team,preview:true)
    for t in [0.05,0.5,1.0,1.5] {for s in spots {let want = Grader(warm)(v(try Lab.look(one,t,x:s.0,y:s.1))),got = v(try Lab.look(two,t,x:s.0,y:s.1));check(far(got,want)<0.035,"punkty i grupa \(t) \(s): \(got) zamiast \(want)")}}

    // The format: 20 for the one, 21 for a group with or without the other. Older numbers still open.
    check(moving.stamped.version==20 && team.stamped.version==21 && p.stamped.version<19,"formaty \(moving.stamped.version) \(team.stamped.version)")
    let file = dir.appendingPathComponent("razem.lumora");team.clips[1].even = true;try team.save(file);let back = try Project.open(file)
    check(back.version==21 && back.teams==team.teams && back.clips==team.clips,"zapis obu rzeczy naraz")
    // A group has no haze of its own: it would do nothing there.
    var wrong = team;wrong.teams[0].grade.haze = 0.3;check((try? wrong.validate())==nil,"zamglenie w grupie");check(g.sharable.haze==0,"grupa z ujęcia")
    for raw in [["zamglenie":0.4]] as [[String:Any]] {check((try? Extra.shared(raw,over:Grade()))==nil,"zamglenie grupy od asystenta")}
    // An empty clip put in place of another one takes neither.
    let id = team.clips[0].id;check(team.members(team.teams[0].id)==[id],"członkowie")

    // Matching turns every point alike, and leaves their places, their differences and haze.
    var m = p;let n = try m.clips[1].addShade(0.8);var h = m.clips[1].shade(n);h.exposure = 0.3;h.haze = 0.2;m.clips[1].tint = m.clips[1].toned(n,h);_ = try m.clips[1].addShade(1.4);try m.validate()
    let r = Reach(m,nil),found = try await Match.run(try r.item("1"),[try r.item("2")],r,cpu:false)
    guard case .done = found[0].outcome else {check(false,"dopasowanie z punktami: \(found[0].outcome)");return}
    let was = m.clips[1];m.take(found);try m.validate();let now = m.clips[1]
    check(now.middle.map{$0.at}==was.middle.map{$0.at} && now.stops.count==4,"punkty zostają na miejscu")
    let turned = zip(was.stops,now.stops).map{$1.grade.exposure-$0.grade.exposure};check(turned.allSatisfy{abs($0-turned[0])<0.011} && turned[0]>0.3,"ta sama zmiana w każdym punkcie \(turned)")
    check(zip(was.stops,now.stops).allSatisfy{a,b in var x = b.grade;for k in Match.knobs {x[keyPath:k.key] = a.grade[keyPath:k.key]};return x==a.grade},"reszta punktów bez zmian")
    // Matched and evened in one proposal: the measured picture would be another one.
    let matched = Change.more(.shared(.matched("1",found)))
    check((try? Extra.clash([matched,.more(.even("2",true))]))==nil && (try? Extra.clash([matched,.more(.even("1",true))])) != nil,"dopasowanie i wyrównanie jasności naraz")
    print("OK • razem: grupa nad zamgleniem, miejscami i punktami, formaty 20 i 21, dopasowanie z punktami")
}
