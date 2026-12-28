import Foundation
import AVFoundation
import CoreGraphics
import simd

private func far(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->Double {let d = simd_abs(a-b);return max(d.x,d.y,d.z)}
private func v(_ c:RGB)->SIMD3<Double> {SIMD3(c.0,c.1,c.2)}

// Matching clips to a model, the two new charts, and skin.
@MainActor func testMatching(_ dir:URL) async throws {
    // One scene, taken by cameras that were set differently: a street with grey walls, a sky, leaves and a face.
    let sky = SIMD3(0.45,0.60,0.78),leaf = SIMD3(0.26,0.40,0.18),skin = SIMD3(0.72,0.54,0.43)
    func scene(_ x:Double,_ y:Double)->SIMD3<Double> {
        if y<0.3 {return sky*(0.85+0.3*x)};if hypot((x-0.7)*1.78,y-0.6)<0.13 {return skin}
        if x<0.3 {return leaf*(0.6+y*0.7)};return SIMD3(repeating:0.12+0.62*x*(1.2-y*0.5))
    }
    func film(_ name:String,_ f:@escaping (SIMD3<Double>)->SIMD3<Double>,_ base:@escaping (Double,Double)->SIMD3<Double>) async throws->Clip {
        let u = dir.appendingPathComponent(name+".mov")
        try await Lab.film(u,times:Lab.even(30,2000,60000),end:time(1),size:(320,180),color:{_ in (0,0,0)},pixel:{x,y in let c = simd_clamp(f(base(Double(x)/320,Double(y)/180)),SIMD3(repeating:0),SIMD3(repeating:1));return (c.x,c.y,c.z)})
        return try await Movie.probe(u)
    }
    func with(_ f:(inout Grade)->Void)->Grade {var g = Grade();f(&g);return g}
    let dark = with{$0.exposure = -0.8;$0.temperature = 0.25;$0.saturation = -0.15},cold = with{$0.temperature = -0.3;$0.tint = 0.12;$0.contrast = -0.15;$0.exposure = 0.3}
    let all = [try await film("wzor",{$0},scene),try await film("ciemny",{Grader(dark)($0)},scene),try await film("zimny",{Grader(cold)($0)},scene),
               try await film("noc",{$0},{x,y in SIMD3(0.012,0.014,0.03)*(1+x)+(hypot(x-0.5,y-0.4)<0.02 ? 0.8:0)}),
               try await film("las",{$0},{x,y in SIMD3(0.20,0.36,0.10)*(0.5+x*0.9+0.2*sin(y*30))}),try await film("zachod",{$0},{x,y in SIMD3(0.92,0.45,0.16)*(0.35+0.7*(1-y))})]
    var p = Project();for c in all {p.addSource(c);try p.appendExcerpt(c,from:0,to:1)}
    func reach(_ p:Project)->Reach {Reach(p,nil)}
    func outcome(_ l:[Match.Result],_ i:Int)->Match.Outcome {l.first{$0.label=="\(i+1)"}!.outcome}
    func run(_ p:Project,_ to:Int = 0,_ which:[Int],cpu:Bool = false) async throws->[Match.Result] {let r = reach(p);return try await Match.run(try r.item("\(to+1)"),try which.map{try r.item("\($0+1)")},r,cpu:cpu)}
    func shade(_ p:Project,_ i:Int) async throws->Match.Shade {
        let r = reach(p),x = try await Probe.look([try r.item("\(i+1)")],r,trial:[],samples:2,cpu:false)[0].look!
        var s = Match.Shade([]);s.light = x.light;s.p5 = x.p5;s.p50 = x.p50;s.p95 = x.p95;s.warm = x.r-x.b;s.green = x.g-(x.r+x.b)/2;s.colour = x.colour;return s
    }
    func gap(_ a:Match.Shade,_ b:Match.Shade)->Double {Match.Shade.parts.map{k,_ in abs(a[keyPath:k]-b[keyPath:k])}.max()!}
    let began = Date(),first = try await run(p,0,[0,1,2,3,4,5]),spent = Date().timeIntervalSince(began)
    check(first.count==5,"wzór nie jest dopasowywany do siebie");var q = p;q.take(first);try q.validate()
    let goal = try await shade(p,0)
    // Measured: 0.039 before and 0.006 after for the smaller difference. Without real matching it would not be halved.
    for i in [1,2] {
        guard case .done(let t,let only) = outcome(first,i) else {check(false,"ujęcie \(i+1): \(outcome(first,i))");return}
        let was = try await shade(p,i),now = try await shade(q,i);check(!only && gap(was,goal)>0.03 && gap(now,goal)<gap(was,goal)/2 && gap(now,goal)<0.03,"dopasowanie \(i+1): \(gap(was,goal)) → \(gap(now,goal)), \(t.from)")
        // Only the numbers of the three tiles, nothing hidden.
        var bare = t.from;for k in Match.knobs {bare[keyPath:k.key] = 0};check(bare==Grade() && t.from.valid,"same pokrętła")
    }
    guard case .no(let d) = outcome(first,3) else {check(false,"noc: \(outcome(first,3))");return};check(d == .light && q.clips[3]==p.clips[3],"noc \(d)")
    // Another scene keeps its own colours. Its light may be matched, or it is left alone with a reason.
    for i in [4,5] {
        switch outcome(first,i) {
        case .done(let t,let only):check(only && t.from.temperature==0 && t.from.tint==0 && t.from.saturation==0,"inna scena \(i+1): \(t.from)")
        case .no,.near:break
        }
    }
    let words = Match.summary(first,p.clips[0],p);check(words.contains("Dopasowano ujęcia: 2, 3") && words.contains("Bez zmian: 4"),words)
    if case .near = outcome(try await run(q,0,[1]),1) {} else {let again = try await run(q,0,[1]);var z = q;z.take(again);check(abs(z.clips[1].grade.exposure-q.clips[1].grade.exposure)<0.06,"drugie dopasowanie prawie nic nie zmienia")}

    // The user's own work stays: places, wheels, look, the group and a colour that changes over time.
    var r = p;var oval = Area.fresh(.oval);oval.x = 0.7;oval.y = 0.6;oval.width = 0.3;oval.height = 0.3;var m = Mask(oval);m.grade.exposure = 0.3;m.name = "Moje"
    r.clips[1].grade.add(m);r.clips[1].grade.gamma.x = 0.05;r.clips[1].grade.vignette = 0.3;r.clips[1].worn = Worn(style:Styles.built[0]);r.clips[1].grade.highlights = -0.2
    r.clips[2].gradeEnd = r.clips[2].grade;r.clips[2].gradeEnd!.exposure = 0.2;_ = try r.group([r.clips[1].id],"Para",with{$0.temperature = 0.1});let before = r
    let second = try await run(r,0,[1,2],cpu:true);r.take(second);try r.validate()
    guard case .done(let t,_) = outcome(second,1) else {check(false,"z miejscem: \(outcome(second,1))");return}
    var same = t.from;for k in Match.knobs {same[keyPath:k.key] = before.clips[1].grade[keyPath:k.key]}
    check(same==before.clips[1].grade && r.clips[1].worn==before.clips[1].worn && r.teams==before.teams && r.clips[1].team==before.clips[1].team,"praca użytkownika zostaje")
    var x = r,y = r;x.clips[1].worn = nil;x.clips[1].grade.vignette = 0;y = x;let now = try await shade(x,1);check(gap(now,goal)<0.06,"z miejscem i grupą \(gap(now,goal)) \(y.clips[1].grade)")
    if case .done(let t,_) = outcome(second,2) {check(abs((t.to!.exposure-t.from.exposure)-0.2)<0.011 && t.to!.matches(t.from),"zmiana w czasie zostaje \(t)")} else {check(false,"zmiana w czasie \(outcome(second,2))")}
    check(Match.summary(second,p.clips[0],r).contains("inny kafelek Wygląd"),"inny wygląd")
    // A tile that is switched off is not turned.
    var off = p;off.clips[1].grade.turn(.white,false);let third = try await run(off,0,[1]);if case .done(let t,_) = outcome(third,1) {check(t.from.temperature==0 && t.from.tint==0,"wyłączony kafelek")};check(third[0].skipped==[.white],"wzmianka o wyłączonym")
    for t in [Tile.light,.colours] {off.clips[1].grade.turn(t,false)};if case .no(.tiles) = outcome(try await run(off,0,[1]),1) {} else {check(false,"wszystkie wyłączone")}
    // Overlays too.
    var over = p;try over.addOverlay(all[1],from:0,to:0.8,at:0.1);let rr = reach(over),o = try await Match.run(try rr.item("1"),[try rr.item("P1")],rr,cpu:false);if case .done = o[0].outcome {over.take(o);check(over.layers.last!.clip.grade.exposure>0.3,"przebitka")} else {check(false,"przebitka \(o)")}

    // Charts. Every pixel of a plain picture lies in one known place.
    func plain(_ c:SIMD3<Double>)->[UInt8] {let o = [UInt8(c.x*255),UInt8(c.y*255),UInt8(c.z*255),255];return (0..<320*180).flatMap{_ in o}}
    let some = plain(SIMD3(0.8,0.5,0.2)),parade = Chart.parade(some,width:320,height:180)
    for (k,l) in [0.8,0.5,0.2].enumerated() {
        let rows = (0..<Chart.rows).filter{parade[$0*Chart.columns+k*80+40]>0};check(rows.count==1 && abs(Double(rows[0])/Double(Chart.rows-1)-l)<0.015,"parada \(k) \(rows)")
    }
    for (name,c) in Chart.marks+[("skóra",skin),("szary",SIMD3(repeating:0.5))] {
        let n = Chart.vectors(plain(c),width:320,height:180),hits = n.indices.filter{n[$0]>0},want = Chart.spot(c);check(hits.count==1,"jeden punkt")
        check(abs(Double(hits[0]%Chart.side)/160-want.x)<0.012 && abs(Double(hits[0]/Chart.side)/160-want.y)<0.012,"wektoroskop \(name) \(hits[0]%160) \(hits[0]/160) \(want)")
    }
    check(Chart.paradeImage(parade)?.width==Chart.columns && Chart.vectorImage(Chart.vectors(some,width:320,height:180))?.width==Chart.side,"obrazki")
    var noisy = [UInt8](repeating:255,count:320*180*4);for i in noisy.indices where i%4 != 3 {noisy[i] = UInt8((i*2654435761)>>13&255)}
    let clockStart = Date();for _ in 0..<50 {_ = Chart.paradeImage(Chart.parade(noisy,width:320,height:180));_ = Chart.vectorImage(Chart.vectors(noisy,width:320,height:180))}
    let chart = Date().timeIntervalSince(clockStart)*1000/50

    // Skin of ten tones, from the lightest to the darkest, and in warmer, colder, darker and brighter light. The same for each of them.
    let monk = ["f6ede4","f3e7db","f7ead0","eadaba","d7bd96","a07e56","825c43","604134","3a312a","292420"].map{h->SIMD3<Double> in let n = Int(h,radix:16)!;return SIMD3(Double(n>>16),Double(n>>8&255),Double(n&255))/255}
    // Healthy skin differs by 30 degrees, so a weak cast may go unnoticed. A strong one is mostly found and never called the opposite.
    var caught = 0
    for (k,c) in monk.enumerated() {
        check(Skin.judge(c,share:0.1).verdict == .natural,"skóra \(k+1): \(Skin.judge(c,share:0.1))")
        let w = Skin.tone.weight(c);check(w>0.6,"zakres skóry \(k+1): \(w)")
        for (g,want) in [(with{$0.tint = 1},Skin.Verdict.pink),(with{$0.tint = -1},.yellow)] {let j = Skin.judge(Grader(g)(c),share:0.1);check(j.verdict==want || j.verdict == .natural,"zabarwiona skóra \(k+1) \(want) \(j)");if j.verdict==want {caught += 1}}
    }
    for h in [0xffdbac,0xf1c27d,0xe0ac69,0xc68642,0x8d5524,0xffe0bd,0xe8beac,0xd4aa9a,0xc58c85,0xa1665e,0x735751] {let c = SIMD3(Double(h>>16),Double(h>>8&255),Double(h&255))/255;check(Skin.judge(c,share:0.1).verdict == .natural && Skin.tone.weight(c)>0.6,"zwykła skóra \(c) \(Skin.judge(c,share:0.1)) \(Skin.tone.weight(c))")}
    check(caught>=11,"mocny zafarb wykryty \(caught) z 20")
    check(Skin.judge(SIMD3(repeating:0.5),share:0.1).verdict == .pale && Skin.judge(skin,share:0).verdict == .none,"nie zgaduje")
    for c in [sky,leaf,SIMD3(repeating:0.5),SIMD3(0.8,0.1,0.1)] {check(Skin.tone.weight(c)<0.1,"to nie skóra \(c)")}
    var s = p;s.clips[0].grade.add(Skin.place);try s.validate();check(s.clips[0].grade.masks[0].skin && !s.clips[0].grade.masks[0].skinOnPerson && !m.skin && s.stamped.version==19,"miejsce skóry")
    let sr = reach(s),seen = try await Probe.look([sr.items[0]],sr,trial:[],samples:2,cpu:false)[0].places[0];check(seen.share>0.015 && seen.share<0.08 && seen.skin.verdict == .natural,"skóra w filmie \(seen.share) \(seen.skin)")
    s.clips[0].grade.tint = 1;s.clips[0].grade.temperature = -0.6;let tr2 = reach(s),bad = try await Probe.look([tr2.items[0]],tr2,trial:[],samples:2,cpu:false)[0].places[0];check(bad.skin.verdict == .pink,"zafarb \(bad.skin)")
    print(String(format:"Dopasowanie: 5 ujęć w %.1f s, praca użytkownika nietknięta. Parada i wektoroskop razem %.2f ms. Skóra: 10 karnacji, mocny zafarb wykryty %d z 20",spent,chart,caught))
    try await assistantShared(p)
}
@MainActor private final class Desk:AssistantHost {
    var project:Project,range:Range<Double>?,framesAllowed = false,got:Proposal?
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    init(_ p:Project) {project = p}
    func reach() throws->Reach {Reach(project,range)}
    func receive(_ p:Proposal) throws {got = p}
    func log(_ t:String) {}
}
// The assistant does the same with ordinary proposals.
@MainActor private func assistantShared(_ p:Project) async throws {
    let desk = Desk(p),s = Assistant(host:desk)
    func ask(_ n:String,_ d:[String:Any]) async throws->[String:Any] {
        let r = try await s.call(n,n=="odczytaj_montaz" ? d:d.merging(["wersja":Reach(desk.project,desk.range).revision]){$1}),t = (r["content"] as? [[String:Any]])?.first?["text"] as? String ?? ""
        if r["isError"] as? Bool==true {throw Failure.message(t)};return try JSONSerialization.jsonObject(with:Data(t.utf8)) as! [String:Any]
    }
    func offer(_ c:[String:Any]...) async throws->[String] {desk.got = nil;_ = try await ask("zaproponuj_zmiany",["tytul":"Test","uzasadnienie":"Test","zmiany":c]);return desk.got!.lines}
    func english(_ l:[String])->String {Language.now = .english;defer {Language.now = .polish};return l.map(English.line).joined(separator:"|")}
    let polish = CharacterSet(charactersIn:"ąćęłńóśźżĄĆĘŁŃÓŚŹŻ")
    var lines = try await offer(["typ":"dopasuj_kolor","wzor":"1","elementy":["2","3","4"]])
    check(lines.count==3 && lines[0].hasPrefix("Ujęcie 2 • dopasowanie do wzoru 1: ") && lines[2].hasPrefix("Ujęcie 4 • bez dopasowania: "),"opis dopasowania \(lines)")
    check(english(lines).rangeOfCharacter(from:polish)==nil,"dopasowanie po angielsku \(english(lines))")
    let r = desk.got!.result;check(r.clips[1].grade != p.clips[1].grade && r.clips[3]==p.clips[3] && r.teams.isEmpty && desk.project==p,"dopasowanie w propozycji")
    check(await fails{_ = try await offer(["typ":"dopasuj_kolor","wzor":"1","elementy":["1"]])},"wzór do siebie")
    check(await fails{_ = try await offer(["typ":"dopasuj_kolor","wzor":"1","elementy":["2"]],["typ":"kolor","element":"2","korekcja":["kontrast":0.1]])},"dopasowanie i korekcja naraz")
    // A new group, then a change of it, and leaving it.
    lines = try await offer(["typ":"grupa_koloru","elementy":["2","3"],"nazwa":"Las","korekcja":["temperatura":0.1]]);check(lines.count==1 && lines[0].hasPrefix("Nowa grupa koloru „Las”, ujęcia 2, 3 • ") && lines[0].contains("temperatura"),"nowa grupa \(lines)")
    check(english(lines).rangeOfCharacter(from:polish)==nil,"grupa po angielsku \(english(lines))")
    check(desk.got!.result.stamped.version==21 && desk.got!.result.clips[1].grade==p.clips[1].grade,"grupa bez zmiany kafelków")
    desk.project = desk.got!.result
    let known = try await ask("odczytaj_montaz",[:]),teams = known["grupy_koloru"] as? [[String:Any]] ?? [],items = known["elementy"] as! [[String:Any]]
    check(teams.count==1 && teams[0]["grupa"] as? String=="G1" && teams[0]["elementy"] as? [String]==["2","3"] && items[1]["grupa_koloru"] as? String=="G1" && items[0]["grupa_koloru"]==nil,"odczyt grup \(teams)")
    lines = try await offer(["typ":"grupa_koloru","grupa":"G1","korekcja":["kontrast":0.2],"nazwa":"Bór","elementy":["1"]])
    check(lines.count==1 && lines[0].hasPrefix("Grupa koloru „Las”, ujęcia 2, 3 • ") && lines[0].contains("dołącza ujęcie 1") && lines[0].contains("nowa nazwa „Bór”"),"zmiana grupy \(lines)")
    let t = desk.got!.result.teams[0];check(t.grade.contrast==0.2 && t.grade.temperature==0.1 && desk.got!.result.members(t.id).count==3,"reszta grupy zostaje")
    lines = try await offer(["typ":"grupa_koloru","grupa":"G1","wlacz":false]);check(lines==["Grupa koloru „Las”, ujęcia 2, 3 • wyłączona"],"wyłączenie \(lines)")
    lines = try await offer(["typ":"usun_z_grupy","elementy":["2"]]);check(lines==["Ujęcie 2 • poza grupą koloru „Las”"],"wyjęcie \(lines)")
    lines = try await offer(["typ":"kolor","element":"2","korekcja":["kontrast":0.1]]);check(desk.got!.result.teams==desk.project.teams,"zwykła korekcja nie rusza grupy")
    for wrong in [["typ":"grupa_koloru","grupa":"G7","nazwa":"x"],["typ":"grupa_koloru","elementy":["1"],"korekcja":["winieta":0.4]],["typ":"usun_z_grupy","elementy":["1"]],["typ":"grupa_koloru","grupa":"G1"]] as [[String:Any]] {check(await fails{_ = try await offer(wrong)},"przyjęto \(wrong)")}
    // Part of a group outside of the range: it cannot be changed from here.
    desk.range = 0..<(p.clips[0].length+p.clips[1].length);check(await fails{_ = try await offer(["typ":"grupa_koloru","grupa":"G1","korekcja":["kontrast":0.2]])},"grupa poza zakresem");desk.range = nil
    // A trial of a group, and skin.
    let before = desk.project
    func light(_ d:[String:Any]) async throws->Double {(((try await ask("zmierz_obraz",["elementy":["2"]].merging(d){$1}))["pomiary"] as! [[String:Any]])[0]["jasnosc"] as? NSNumber)?.doubleValue ?? .nan}
    let a = try await light([:]),b = try await light(["korekcja_grupy":["ekspozycja":0.8]]);check(b>a+0.05 && desk.project==before,"próba grupy \(a) → \(b)")
    let place:[String:Any] = ["typ":"barwa","nazwa":"Skóra","barwa":["odcien":24,"zakres":44,"nasycenie":[0.09,0.72],"jasnosc":[0.08,0.97]],"korekcja":["ekspozycja":0.1]]
    let m = try await ask("zmierz_obraz",["elementy":["1"],"korekcja":["maski":[place]]]),spot = ((m["pomiary"] as! [[String:Any]])[0]["miejsca"] as! [[String:Any]])[0];check(spot["skora"] is String,"skóra w pomiarze \(spot)")
    print("OK • asystent: dopasowanie, grupy, próba grupy i skóra")
}
