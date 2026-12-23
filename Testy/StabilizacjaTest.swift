import Foundation
import AVFoundation
import Vision

@MainActor func testSteady(_ dir:URL) async throws {
    // A forest filmed by a trembling hand that also slowly turns to the right.
    let u = dir.appendingPathComponent("drgania.mov"),size = (640,360)
    func way(_ t:Double)->(x:Double,y:Double,a:Double) {(40*t+7*sin(t*19)+4*sin(t*31+1),6*sin(t*23+2),0.012*sin(t*17))}
    final class Count:@unchecked Sendable {var i = 0};let n = Count()
    try await Lab.film(u,times:Lab.even(75,2000,60000),end:time(2.5),size:size,color:{n.i = $0;return (0,0,0)}){x,y in
        let w = way(Double(n.i)/30),dx = Double(x)-320-w.x,dy = Double(y)-180-w.y
        let g = Wood.at(dx*cos(w.a)+dy*sin(w.a)+2000,dy*cos(w.a)-dx*sin(w.a)+900);return (g,g,g)
    }
    let c = try await Movie.probe(u),store = PrepStore(folder:dir.appendingPathComponent("prep"))
    var p = Project(clips:[c]);p.clips[0].steady = 1
    let need = await p.preps();check(need.count==1 && need[0].kind == .shake && store.missing(need).count==1,"potrzebny pomiar")
    check(await fails{_ = try await Movie.make(p,fine:true,smooth:SmoothStore(folder:store.folder))},"eksport bez pomiaru")
    var last = 0.0;try await store.make(need[0],progress:{last = max(last,$0)});check(store.missing(need).isEmpty && last==1,"pomiar zapisany")
    let shake = try JSONDecoder().decode(Shake.self,from:Data(contentsOf:store.find(need[0])!.url))
    var worst = 0.0,first = way(shake.times[0])
    for (i,t) in shake.times.enumerated() {
        let w = way(t);worst = max(worst,abs(shake.x[i]*640-(w.x-first.x)),abs(shake.y[i]*640-(w.y-first.y)))
        check(abs(shake.turn[i]-(w.a-first.a))<0.004,"obrót w \(t): \(shake.turn[i]) \(w.a-first.a)")
    }
    first = way(0);check(shake.times.count>70 && worst<3,"droga kamery, błąd \(worst) punktu")
    // The finished picture: how unevenly it moves from frame to frame.
    func tremble(_ m:Movie) throws->Double {
        let g = AVAssetImageGenerator(asset:m.asset);g.videoComposition = m.video;g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero;g.maximumSize = CGSize(width:640,height:640)
        let all = try (6..<66).map{try g.copyCGImage(at:time(Double($0)/30+0.001),actualTime:nil)};var steps:[Shake.Step] = []
        for (a,b) in zip(all,all.dropFirst()) {
            let r = VNHomographicImageRegistrationRequest(targetedCGImage:b);try VNImageRequestHandler(cgImage:a,options:[:]).perform([r])
            if let o = r.results?.first,let s = Shake.step(o.warpTransform,Double(b.width),Double(b.height)) {steps.append(s)}
        }
        check(steps.count>55,"porównane klatki");return zip(steps,steps.dropFirst()).reduce(0.0){$0+hypot($1.1.x-$1.0.x,$1.1.y-$1.0.y)}/Double(steps.count-1)*640
    }
    let plain = try await Movie.make(Project(clips:[c])),still = try await Movie.make(p,fine:true,smooth:SmoothStore(folder:store.folder))
    let a = try tremble(plain),b = try tremble(still);check(b<a/4,"drganie \(a) → \(b)")
    // No black at any edge, at any moment.
    for k in 0..<24 {let t = Double(k)/10+0.01;for (x,y) in [(0.003,0.005),(0.997,0.005),(0.003,0.995),(0.997,0.995),(0.5,0.003),(0.5,0.997),(0.002,0.5),(0.998,0.5)] {let v = try Lab.look(still,t,x:x,y:y);check(v.1>0.05,"czarny brzeg w \(t) \(x) \(y): \(v)")}}
    print("OK • stabilizacja: drganie \(String(format:"%.1f → %.1f",a,b)) punktu, bez czarnych brzegów, błąd pomiaru \(String(format:"%.1f",worst))")

    // Strength decides how much picture is lost. A violent shake is held less instead of showing edges.
    var low = p.clips[0];low.steady = 0.2;let little = Steady(shake,low),full = Steady(shake,p.clips[0]);check(little.zoom<full.zoom && full.zoom<=Steady.limits(1).zoom*1.021 && little.zoom>=1,"powiększenie \(little.zoom) \(full.zoom)")
    var wild = shake;wild.x = shake.times.map{0.3*sin($0*20)};let held = Steady(wild,p.clips[0])
    for k in 0...100 {let m = held.move(Double(k)/100);check(Steady.needed(m,shake.tall)<=held.zoom+0.001,"brzeg przy dużych drganiach")}
    check(full.zoom<1.31 && p.sameCuts(Project(clips:[c])) && p.calm.clips[0].steady==0 && p.stamped.version==11,"pola stabilizacji")
    // Turned recordings and a picture that does not fill the frame.
    var tall = p;tall.format = .tall;tall.clips[0].frames = ["9:16":Framing(fit:.whole)];let film = try await Movie.make(tall,smooth:SmoothStore(folder:store.folder))
    for t in [0.3,1.1,2.1] {check(try Lab.look(film,t,x:0.5,y:0.3).1<0.01 && Lab.look(film,t,x:0.5,y:0.5).1>0.05,"obraz wystaje ze swojego miejsca")}
    var mask = p;var m = Mask.fresh(.oval);m.width = 0.2;m.height = 0.3;m.soft = 0.1;m.grade.exposure = -4;m.follow = true
    // A point of the forest marked by hand stays under its mask.
    let mid = way(1.0);let xs = stride(from:0.0,through:2.4,by:0.1).map{$0}
    mask.clips[0].trail = Trail(from:1,width:0.1,height:0.1,times:xs,xs:xs.map{0.5+(way($0).x-mid.x)/640},ys:xs.map{0.5+(way($0).y-mid.y)/360},sizes:xs.map{_ in 1});mask.clips[0].grade.masks = [m]
    let dark = try await Movie.make(mask,smooth:SmoothStore(folder:store.folder)),move = Steady(shake,p.clips[0])
    for t in [0.4,1.0,1.9] {
        let q = CGPoint(x:(0.5+(way(t).x-mid.x)/640)*640,y:(0.5+(way(t).y-mid.y)/360)*360).applying(move.warp(t/2.5,CGSize(width:640,height:360)))
        let v = try Lab.look(dark,t,x:q.x/640,y:q.y/360),w = try Lab.look(still,t,x:q.x/640,y:q.y/360);check(v.1<w.1*0.4,"maska za obiektem po stabilizacji w \(t): \(v) \(w)")
    }
    print("OK • siła, duże drgania, mniejszy obraz w kadrze, maski na obiekcie")
}
