import Foundation
import AVFoundation
import CoreImage
import simd

private func far(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->Double {let d = simd_abs(a-b);return max(d.x,d.y,d.z)}
private func v(_ c:RGB)->SIMD3<Double> {SIMD3(c.0,c.1,c.2)}

// Corrections shared by a few clips: where they are worked out, what they never touch, and what happens to them while the film is edited.
@MainActor func testTeams(_ dir:URL) async throws {
    let sky = SIMD3(0.40,0.58,0.80),leaf = SIMD3(0.24,0.42,0.16),skin = SIMD3(0.78,0.58,0.46),grey = SIMD3(0.5,0.5,0.5)
    func scene(_ x:Double,_ y:Double)->SIMD3<Double> {y<0.5 ? (x<0.5 ? sky:skin):(x<0.5 ? leaf:grey)}
    let film = dir.appendingPathComponent("grupa.mov")
    try await Lab.film(film,times:Lab.even(60,2000,60000),end:time(2),size:(640,360),color:{_ in (0,0,0)},pixel:{x,y in let c = scene(Double(x)/640,Double(y)/360);return (c.x,c.y,c.z)})
    let source = try await Movie.probe(film),spots = [(0.2,0.2),(0.8,0.2),(0.2,0.8),(0.8,0.8)]
    var base = Project();base.addSource(source);for k in 0..<3 {try base.appendExcerpt(source,from:0,to:Double(2-k%2))}
    let ids = base.clips.map{$0.id}
    var warm = Grade();warm.temperature = 0.25;warm.exposure = -0.3;warm.saturation = -0.2
    var own = Grade();own.contrast = 0.15;own.exposure = 0.25

    // Nothing of it appears in a project without groups.
    check(base.stamped.version<19 && !base.teamed && base.clips.allSatisfy{base.shared($0)==nil},"projekt bez grup")
    let bare = Grader(own),with = Grader(own,team:nil);for c in [sky,leaf,skin,grey] {check(bare(c)==with(c),"ta sama droga")}

    var p = base;let g = try p.group([ids[0],ids[2]],"Las",warm);try p.validate()
    check(p.teams.count==1 && p.members(g)==[ids[0],ids[2]] && p.team(of:p.clips[1])==nil && p.stamped.version==21 && p.label(g)=="G1","grupa")
    let file = dir.appendingPathComponent("grupa.lumora");try p.save(file);let back = try Project.open(file);check(back.teams==p.teams && back.clips==p.clips,"zapis")
    var wrong = p;wrong.teams = [];check((try? wrong.validate())==nil,"brakująca grupa");wrong = p;wrong.teams[0].grade.vignette = 0.2;check((try? wrong.validate())==nil,"winieta w grupie")
    wrong = p;wrong.teams[0].grade.add(Mask(Area.fresh(.oval)));check((try? wrong.validate())==nil,"miejsce w grupie")
    check(base.sameCuts(p),"grupa nie zmienia cięć")

    // The rule: everything of the clip, the group, then LUT and style. In the preview, on the CPU and in every order.
    let cube = dir.appendingPathComponent("odcien.cube");var text = "LUT_3D_SIZE 17\n"
    for b in 0..<17 {for y in 0..<17 {for r in 0..<17 {let c = SIMD3(Double(r),Double(y),Double(b))/16;text += "\(pow(c.x,1.2)) \(c.y*0.9) \(0.1+c.z*0.8)\n"}}};try Data(text.utf8).write(to:cube)
    var oval = Area.fresh(.oval);oval.x = 0.2;oval.y = 0.2;oval.width = 0.6;oval.height = 0.6
    func size()->CGSize {CGSize(width:1920,height:1080)}
    func want(_ c:Clip,_ team:Grade?,_ q:(Double,Double))->SIMD3<Double> {
        let s = c.grade.seen,raw = scene(q.0,q.1)
        func places(_ x:SIMD3<Double>)->SIMD3<Double> {s.masks.reduce(x){x,m in let w = m.first.weight(q.0,q.1,size());return x*(1-w)+Grader(m.grade)(x)*w}}
        let body = Grader(s.body),mid = s.late || s.masks.isEmpty ? places(body(raw)):body(places(raw))
        return Grader(s.coat,dye:c.worn?.dye,team:team)(mid)
    }
    let style = Worn(style:Styles.built[1],strength:0.6),none = try await Movie.make(base)
    for (name,late,lut,worn) in [("sama",true,false,false),("z miejscem",true,false,false),("starsza kolejność",false,false,false),("LUT i styl",true,true,true)] {
        var q = p,mine = own
        if name != "sama" {var m = Mask(oval);m.grade.exposure = -0.8;if late {mine.add(m)} else {mine.masks = [m]}}
        if lut {mine.lut = cube.path;mine.lutAmount = 0.7}
        q.clips[0].grade = mine;if worn {q.clips[0].worn = style;q.clips[0].worn!.style.effects = Effects();q.clips[0].worn!.style.grade.vignette = 0;q.clips[0].worn!.style.grade.grain = 0}
        try q.validate()
        for (how,m) in [("Metal",try await Movie.make(q,preview:true)),("CPU",try await Movie.make(q,preview:true,cpu:true))] {
            for s in spots {let got = v(try Lab.look(m,0.5,x:s.0,y:s.1)),goal = want(q.clips[0],q.shared(q.clips[0]),s);check(far(got,goal)<0.025,"\(name), \(how), \(s): \(got) zamiast \(goal)")}
            // The clip in the middle stays as it was, and the third one gets the group alone.
            for s in spots {
                check(far(v(try Lab.look(m,2.5,x:s.0,y:s.1)),v(try Lab.look(none,2.5,x:s.0,y:s.1)))<0.006,"ujęcie poza grupą")
                check(far(v(try Lab.look(m,3.5,x:s.0,y:s.1)),Grader(warm)(scene(s.0,s.1)))<0.02,"drugie w grupie")
            }
        }
    }
    // One change works in all the clips at once, without a new film.
    let live = try await Movie.make(p,preview:true);var q = p;q.teams[0].grade.exposure = 0.6;live.grades.set(q)
    for t in [0.5,3.5] {check(far(v(try Lab.look(live,t,x:0.8,y:0.8)),Grader(q.teams[0].grade)(grey))<0.02,"zmiana w całej grupie \(t)")}
    q.teams[0].off = true;live.grades.set(q);check(far(v(try Lab.look(live,0.5,x:0.8,y:0.8)),grey)<0.01 && q.shared(q.clips[0])==nil,"grupa wyłączona")
    let out = dir.appendingPathComponent("grupa-eksport.mov");try await Movie.make(p).export(out,protecting:Array(p.paths));check(far(v(try Lab.look(AVURLAsset(url:out),0.5,x:0.8,y:0.8)),Grader(warm)(grey))<0.03,"eksport")
    // Colour over time under a group, and a group over a log recording, also with places.
    var moving = p;moving.clips[0].gradeEnd = own;moving.clips[0].gradeEnd!.exposure = 1;moving.clips[0].grade = own
    let mm = try await Movie.make(moving,preview:true),half = Grade.mix(own,moving.clips[0].gradeEnd!,0.5);check(far(v(try Lab.look(mm,1,x:0.8,y:0.8)),Grader(half,team:warm)(grey))<0.02,"zmiana w czasie")
    for places in [false,true] {
        var l = p;l.clips[0].grade.profile = .appleLog;if places {var m = Mask(oval);m.grade.exposure = -0.5;l.clips[0].grade.add(m)}
        let m = try await Movie.make(l,preview:true);let goal = Grader(l.clips[0].grade.plain,team:warm)(skin);check(far(v(try Lab.look(m,0.5,x:0.8,y:0.2)),goal)<0.03,"LOG, miejsca \(places)")
    }
    for route in [Route.white,.hlg,.scene] {
        let a = Grader(Grade(),route),b = Grader(Grade(),route,team:warm),c = Grader(warm,route)
        for x in [sky,leaf,skin,grey] {check(far(b(x),c(x))<1e-6 && far(a(x),b(x))>0.01,"HDR")}
    }

    // Editing. A cut, a copy and another film stay in the group. The last clip that leaves takes the group with it.
    var e = p;try e.cut(0,1,.split);check(e.members(g).count==3 && e.clips[1].team==g,"cięcie")
    let more = try e.paste(e.copy([e.clips[0].id]),at:0);check(e.members(g).count==4 && e.teams.count==1 && more.count==1,"kopia")
    let other = dir.appendingPathComponent("inny.mov");try await Lab.film(other,times:Lab.even(60,2000,60000),end:time(2),size:(320,180),color:{_ in (0.3,0.3,0.3)})
    let second = try await Movie.probe(other);try e.replace(0,with:second,from:0);check(e.clips[0].team==g && e.clips[0].path==other.path,"podmiana")
    try e.addOverlay(source,from:0,to:1,at:1);let over = e.layers.last!.clip.id;e.join([over],g);check(e.members(g).contains(over) && e.shared(e.layers.last!.clip) != nil,"przebitka");try e.validate()
    var alien = Project();alien.addSource(second);try alien.appendExcerpt(second,from:0,to:2);_ = try alien.paste(p.copy([ids[0]]),at:0)
    check(alien.teams.map{$0.name}==["Las"] && alien.painted.filter{$0.team != nil}.count==1,"kopia do innego filmu");try alien.validate()
    var sound = p;_ = try? sound.detachSound(0);check(sound.layers.allSatisfy{$0.clip.team==nil},"dźwięk poza grupą")
    e = p;e.join([ids[0]],nil);check(e.teams.count==1,"jedno wyjęte");e.remove([ids[2]]);e.tidyTeams();check(e.teams.isEmpty,"pusta grupa");try e.validate()
    let two = try e.group([ids[0]],"las"),three = try e.group([ids[1]],"Las");check(e.teams.map{$0.name}==["las","Las 2"] && two != three,"nazwy bez powtórek")
    // Versions of colour belong to the clip. The group stays.
    e = p;try e.clips[0].keepLook("A");e.clips[0].grade = own;try e.clips[0].keepLook("B");e.clips[0].wear(0);check(e.clips[0].team==g && e.clips[0].grade==Grade(),"wersje")
    check(p.clips[0].unmovable != nil && Set(p.differences(to:q).map{$0.text})==["Zmiana: kolor grupy"],"opis zmiany \(p.differences(to:q))")
    // Colour from before an accepted proposal comes back with the group as it was.
    var was = p;was.teams[0].grade = own;var n = Project.remembering("Test",[],was,p);check(Set(n.past[0].tinted)==[ids[0],ids[2]] && n.firstChange(since:was)==0,"historia");try n.validate()
    check(n.uncolour(n.past[0])==2 && n.teams[0].grade==own && n.stamped.version==21,"przywrócony kolor grupy")
    n = Project.remembering("Test",[],base,p);check(n.uncolour(n.past[0])==2 && n.teams.isEmpty,"kolor sprzed grupy");try n.validate()
    print("Grupy koloru: kolejność, Metal, CPU, eksport, HDR, LOG, montaż i historia poprawne")
}
