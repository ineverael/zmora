import Foundation
import AVFoundation
import CoreImage
import simd

private func far(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->Double {let d = simd_abs(a-b);return max(d.x,d.y,d.z)}
// A chart of patches in half floats, so it can hold numbers above white and below black, and what a clip makes of it.
private struct Patches {
    static let wide = 12,high = 6,size = CGSize(width:960,height:480)
    let values:[SIMD3<Double>],buffer:CVPixelBuffer
    init(_ f:(Int,Int)->SIMD3<Double>) {
        var all:[SIMD3<Double>] = [];for y in 0..<Patches.high {for x in 0..<Patches.wide {all.append(f(x,y))}};values = all
        var made:CVPixelBuffer?;CVPixelBufferCreate(nil,960,480,kCVPixelFormatType_64RGBAHalf,[kCVPixelBufferIOSurfacePropertiesKey:[:],kCVPixelBufferMetalCompatibilityKey:true] as CFDictionary,&made)
        let i = CIContext(options:[.workingColorSpace:NSNull(),.outputColorSpace:NSNull(),.workingFormat:CIFormat.RGBAf]);var bits = [Float](repeating:1,count:960*480*4)
        for y in 0..<480 {for x in 0..<960 {let c = all[y/80*Patches.wide+x/80],k = (y*960+x)*4;bits[k] = Float(c.x);bits[k+1] = Float(c.y);bits[k+2] = Float(c.z)}}
        let raw = Data(bytes:bits,count:bits.count*4),image = CIImage(bitmapData:raw,bytesPerRow:960*16,size:Patches.size,format:.RGBAf,colorSpace:nil)
        i.render(image,to:made!,bounds:CGRect(origin:.zero,size:Patches.size),colorSpace:nil);buffer = made!
    }
    // The middle of every patch, as it leaves the compositor.
    @MainActor func through(_ p:Project,hdr:Bool = false,cpu:Bool = false,at t:Double = 0.5) async throws->[SIMD3<Double>] {
        let movie = try await Movie.make(p,preview:true,cpu:cpu,hdr:hdr),step = movie.video.instructions[0] as! Step,frame = CGRect(origin:.zero,size:Patches.size)
        let image = Renderer.compose(step,frame,at:t){_ in buffer};var bits = [Float](repeating:0,count:960*480*4)
        (cpu ? Renderer.software:Renderer.gpu).render(image,toBitmap:&bits,rowBytes:960*16,bounds:frame,format:.RGBAf,colorSpace:nil)
        return (0..<Patches.wide*Patches.high).map{n in let k = ((n/Patches.wide*80+40)*960+n%Patches.wide*80+40)*4;return SIMD3(Double(bits[k]),Double(bits[k+1]),Double(bits[k+2]))}
    }
    static func middle(_ n:Int)->(Double,Double) {((Double(n%wide)+0.5)/Double(wide),(Double(n/wide)+0.5)/Double(high))}
}
@MainActor private func made(_ dir:URL,hdr:Bool = false) async throws->Project {
    let u = dir.appendingPathComponent(UUID().uuidString+".mov");try await Lab.film(u,times:Lab.even(30,1000,30000),end:time(1),size:(960,480),hdr:hdr,color:{_ in (0.4,0.5,0.6)})
    let a = try await Movie.probe(u);var p = Project();p.addSource(a);try p.appendExcerpt(a,from:0,to:1);p.format = .wide;return p
}
// Each step on its own, one after another, in the order of the row.
private func byHand(_ g:Grade,_ c:SIMD3<Double>,_ n:Int)->SIMD3<Double> {
    let raw = c;var c = c,k = 0,first = true
    for m in g.moves {
        if m == .place {
            let x = g.masks[k],q = Patches.middle(n),w = x.share(x.areas.map{$0.tone?.weight(raw) ?? $0.weight(q.0,q.1,Patches.size)});k += 1
            c = c*(1-w)+Grader(x.grade,fold:[.free,.out])(c)*w
        } else {
            var one = Grade();one.take(m,g);if first {one.profile = g.profile}
            c = Grader(one,fold:[.free,.out])(c)
        }
        first = false
    }
    return simd_clamp(c,SIMD3(repeating:0),SIMD3(repeating:1))
}
// Far enough from the edge of the range, on every side.
private func firm(_ t:Tone,_ c:SIMD3<Double>)->Bool {
    let near = (0..<8).map{k in t.weight(c+SIMD3(k&1==0 ? -0.02:0.02,k&2==0 ? -0.02:0.02,k&4==0 ? -0.02:0.02))};return near.max()!<0.02 || near.min()!>0.98
}
private func soft(_ x:Int,_ y:Int)->SIMD3<Double> {
    let v = 0.2+Double(x)/11*0.28,k = Double(y);return SIMD3(v*(0.8+0.05*k),v,v*(1.2-0.08*k))
}

@MainActor func testOrder(_ dir:URL) async throws {
    // The row itself.
    var g = Grade();g.exposure = 0.4;g.contrast = 0.2;g.temperature = 0.3;g.saturation = 0.3;check(g.flow==nil && !g.reordered && g.moves==[.white,.light,.colours],"zwykły rząd")
    var oval = Area.fresh(.oval);oval.x = 0.29;oval.y = 0.5;oval.width = 0.48;oval.height = 0.8;oval.soft = 0
    var a = Mask(oval);a.name = "A";a.grade.exposure = -0.5;var b = a;b.name = "B";b.first.x = 0.71;b.grade.exposure = 0;b.grade.saturation = -0.4
    g.add(a);g.add(b);check(g.flow==nil && g.moves==[.white,.light,.colours,.place,.place],"miejsca na końcu")
    var h = g;h.move(3,to:1);check(h.flow==[.white,.place,.light,.colours,.place] && h.masks.map{$0.name}==["A","B"] && h.reordered && h.valid,"miejsce wcześniej \(h.moves)")
    h.move(4,to:0);check(h.flow==[.place,.white,.place,.light,.colours] && h.masks.map{$0.name}==["B","A"],"drugie przed pierwszym")
    check(h.row==[.tile(.source),.place(0),.tile(.white),.place(1),.tile(.light),.tile(.colours),.tile(.look)],"rząd okna \(h.row)")
    check(h.position(.place(1))==2 && h.position(.tile(.light))==3 && h.position(.tile(.look))==nil && h.position(.tile(.source))==nil,"miejsca w rzędzie")
    var same2 = g;same2.move(3,to:4);check(same2.flow==nil && same2.masks.map{$0.name}==["B","A"],"zamiana samych miejsc nie potrzebuje nowego rzędu")
    var less = h;less.drop(0);check(less.valid && less.flow==[.white,.place,.light,.colours] && less.masks[0].name=="A","usunięte miejsce");less.drop(0);check(less.flow==nil && less.valid,"bez miejsc zwykły rząd")
    var more = h;more.add(a);check(more.valid && more.flow==[.place,.white,.place,.light,.colours,.place],"nowe miejsce na końcu")
    h.usualOrder();check(h.flow==nil && h.valid && !h.reordered && h.masks.map{$0.name}==["B","A"],"zwykła kolejność")
    var old = g;old.order = nil;check(old.reordered && old.moves==[.place,.place,.white,.light,.colours],"stary projekt");old.usualOrder();check(old==g,"stary projekt po ustawieniu zwykłej kolejności")
    var bad = g;bad.flow = [.white,.light,.colours];check(!bad.valid,"brak miejsc");bad.flow = [.white,.white,.light,.colours,.place,.place];check(!bad.valid,"dwa razy biel");bad.flow = bad.usual;check(!bad.valid,"zapisany zwykły rząd")
    bad = g;bad.exact = false;check(!bad.valid,"zapisane wyłączenie")
    let film = try await made(dir);var p = film;p.clips[0].grade = g;check(p.stamped.version<23,"zwykły projekt bez nowego numeru")
    var q = g;q.move(2,to:0);p.clips[0].grade = q;check(p.stamped.version==23,"nowy numer z inną kolejnością");let back = try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(p.stamped));check(back.clips[0].grade==q,"zapis kolejności")
    p.clips[0].grade = Grade();p.clips[0].grade.exact = true;check(p.stamped.version==23,"nowy numer z dokładnymi jasnościami")
    print("OK • kolejność kafelków: przesuwanie, zapis, zwykła kolejność, stare projekty")

    // The picture is what the steps give when they are really done one after another.
    let chart = Patches(soft);var flows:[(String,Grade)] = []
    var t = g;t.move(2,to:0);flows.append(("barwy pierwsze",t));t = g;t.move(3,to:1);flows.append(("miejsce po bieli",t));t.move(0,to:3);flows.append(("biel późno",t));t = g;t.move(4,to:0);t.move(1,to:4);flows.append(("miejsca na obu końcach",t))
    t = g;t.masks = [];t.order = nil;t.bands = [];t.saturation = 0.6;t.move(2,to:1);flows.append(("same kafelki",t))
    var tone = Area.fresh(.colour);tone.tone = Tone(around:[SIMD3<Double>](repeating:soft(8,1),count:20));tone.blur = nil;t = g;var warm = Mask(tone);warm.grade.exposure = -0.6;t.masks[1] = warm;t.move(4,to:1);flows.append(("barwa",t))
    for (name,x) in flows {
        check(x.flow != nil && x.valid,"dane \(name)")
        for (cpu,exact) in [(false,false),(true,false),(false,true),(true,true)] {
            var y = x;y.exact = exact ? true:nil;p.clips[0].grade = y;let got = try await chart.through(p,cpu:cpu)
            
            // The edge of a range of colours is steeper than the cube that keeps it.
            let clear = got.indices.filter{n in y.masks.allSatisfy{$0.areas.allSatisfy{$0.tone.map{firm($0,chart.values[n])} ?? true}}};check(clear.count>30,"za mało pól \(clear.count)")
            for n in clear {let goal = byHand(y,chart.values[n],n);check(far(got[n],goal)<0.012,"\(name) cpu \(cpu) dokładne \(exact) pole \(n): \(got[n]) zamiast \(goal)")}
        }
    }
    // Two orders give two pictures.
    p.clips[0].grade = g;let usual = try await chart.through(p);t = g;t.move(3,to:0);p.clips[0].grade = t;let turned = try await chart.through(p);check(zip(usual,turned).contains{far($0,$1)>0.01},"kolejność zmienia obraz")
    print("OK • obraz liczony naprawdę w kolejności kafelków, Metal i CPU")
}

@MainActor func testExact(_ dir:URL) async throws {
    // Bent numbers come back, and every knot lies where the cube has it.
    for k in 0...63 {let v = Open.out(Double(k)/63);check(v>=(-1) && v<=6,"węzeł \(k)")};check(same(Open.out(3/63),0) && same(Open.out(53/63),1) && same(Open.out(1),6),"stałe węzły")
    let ramp = Patches{x,y in let v = -0.3+Double(y*12+x)/71*3.3;return SIMD3(v,v*0.8,v*0.6)}
    var p = try await made(dir);let plain = p
    // A sky brought down by a later tile is not flat any more.
    var up = Grade();up.exposure = 1.5;var place = Area.fresh(.oval);place.x = 0.5;place.y = 0.5;place.width = 2;place.height = 2;place.soft = 0
    var down = Mask(place);down.grade.exposure = -1.5;up.add(down)
    for cpu in [false,true] {
        up.exact = true;p.clips[0].grade = up;let got = try await ramp.through(p,cpu:cpu)
        for n in got.indices {let goal = byHand(up,ramp.values[n],n);check(far(got[n],goal)<0.012,"odzyskane \(n) cpu \(cpu): \(got[n]) zamiast \(goal)")
            // Up and down again is nothing, while it all fits in the cube.
            if ramp.values[n].max()<2 {check(far(got[n],simd_clamp(ramp.values[n],SIMD3(repeating:0),SIMD3(repeating:1)))<0.015,"tam i z powrotem \(n): \(got[n]) z \(ramp.values[n])")}
        }
    }
    // Brightness above white in the recording itself.
    var low = Grade();low.exposure = -0.5;p.clips[0].grade = low;let cut = try await ramp.through(p);low.exact = true;p.clips[0].grade = low;let kept = try await ramp.through(p)
    let hot = ramp.values.indices.filter{ramp.values[$0].x>1.02 && ramp.values[$0].x<1.12};check(hot.count>=2 && abs(cut[hot[0]].x-cut[hot.last!].x)<0.002 && kept[hot.last!].x-kept[hot[0]].x>0.01,"jasności ponad biel: \(hot.map{(cut[$0].x,kept[$0].x)})")
    // What fits between black and white looks the same with the switch on and off, in every kind of film.
    let calm = Patches(soft);var g = Grade();g.exposure = 0.2;g.contrast = 0.1;g.saturation = 0.2;g.temperature = 0.1
    var small = Area.fresh(.oval);small.x = 0.4;small.width = 0.5;small.height = 0.7;small.soft = 0.3;var m = Mask(small);m.grade.exposure = -0.3;m.grade.saturation = 0.2
    for (kind,hdr) in [("SDR",false),("LOG",false),("HDR",true)] {
        let film = hdr ? try await made(dir,hdr:true):plain
        for (name,haze,with) in [("samo",0.0,false),("miejsce",0,true),("zamglenie",0.4,true)] {
            var x = g;x.haze = haze;if kind=="LOG" {x.profile = Profile.allCases.first};if with {x.add(m)}
            for cpu in [false,true] {
                var a = film;a.clips[0].grade = x;let off = try await calm.through(a,hdr:hdr,cpu:cpu);x.exact = true;a.clips[0].grade = x;let on = try await calm.through(a,hdr:hdr,cpu:cpu);x.exact = nil
                let worst = zip(off,on).map{far($0,$1)}.max()!;check(worst<0.02,"\(kind) \(name) cpu \(cpu): włączone różni się o \(worst)")
            }
        }
    }
    print("OK • dokładne jasności: niebo do odzyskania, zwykły obraz bez zmian, SDR, LOG i HDR, Metal i CPU")
}
