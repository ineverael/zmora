import Foundation
import AVFoundation
import CoreGraphics
import simd

@MainActor private final class Desk:AssistantHost {
    var project:Project,got:Proposal?
    var framesAllowed:Bool {false}
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    init(_ p:Project){project = p}
    func reach() throws->Reach {Reach(project,nil)}
    func receive(_ p:Proposal) throws {got = p}
    func log(_ t:String){}
}
private func light(_ c:SIMD3<Double>)->Double {0.2126*c.x+0.7152*c.y+0.0722*c.z}
private struct Shot {
    let w:Int,h:Int,p:[UInt8]
    init(_ a:AVAsset,_ v:AVVideoComposition?,_ t:Double) throws {
        let g = AVAssetImageGenerator(asset:a);g.videoComposition = v;g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
        let i = try g.copyCGImage(at:time(t),actualTime:nil);w = i.width;h = i.height;var all = [UInt8](repeating:0,count:i.width*i.height*4)
        CGContext(data:&all,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:i.colorSpace ?? CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!.draw(i,in:CGRect(x:0,y:0,width:w,height:h))
        p = all
    }
    init(_ m:Movie,_ t:Double) throws {try self.init(m.asset,m.video,t)}
    func at(_ x:Int,_ y:Int)->SIMD3<Double> {let o = (y*w+x)*4;return SIMD3(Double(p[o]),Double(p[o+1]),Double(p[o+2]))/255}
    // Distance from another picture inside a part of the frame: of brightness and of colour.
    func far(_ o:Shot,_ x:ClosedRange<Double> = 0.03...0.97,_ y:ClosedRange<Double> = 0.03...0.97)->(y:Double,c:Double) {
        var a = 0.0,b = 0.0,n = 0.0
        for j in Int(y.lowerBound*Double(h))..<Int(y.upperBound*Double(h)) {for i in Int(x.lowerBound*Double(w))..<Int(x.upperBound*Double(w)) {
            let d = at(i,j)-o.at(i,j),l = light(d);a += l*l;b += ((d.x-l)*(d.x-l)+(d.z-l)*(d.z-l))/2;n += 1
        }}
        return ((a/n).squareRoot(),(b/n).squareRoot())
    }
}
private func dice(_ x:Int,_ y:Int,_ s:Int)->Double {
    var h = UInt64(bitPattern:Int64(x &* 374761393 &+ y &* 668265263 &+ s &* 2147483647))
    h = (h^(h>>33))&*0xff51afd7ed558ccd;h = (h^(h>>33))&*0xc4ceb9fe1a85ec53;h ^= h>>33;return Double(h>>11)/Double(1<<53)
}
private func bell(_ x:Int,_ y:Int,_ s:Int)->Double {let a:Double = max(1e-12,dice(x,y,s)),b:Double = 2*Double.pi*dice(x,y,s+7919);return (-2*log(a)).squareRoot()*cos(b)}
// Sky on the left, coloured tiles with sharp dark bars on the right.
private func scene(_ x:Double,_ y:Double)->SIMD3<Double> {
    if x<320 {return SIMD3(0.30,0.42,0.58)*(0.7+0.3*y/360)}
    let i = Int(floor(x/64)),j = Int(floor(y/60)),t:Double = dice(i,j,9),u:Double = dice(i,j,10)
    let part:Double = x/16-floor(x/16),b:Double = abs(part*2-1),row:Double = y-floor(y/60)*60
    let dark = row<30 && b>0.5,k:Double = dark ? 0.7:1,red:Double = 0.2+0.4*t,green:Double = 0.25+0.3*u,blue:Double = 0.55-0.35*t
    return SIMD3<Double>(red*k,green*k,blue*k)
}
// A recording that keeps its noise: every frame almost as it was made.
private func film(_ url:URL,_ frames:Int,noise:Double,_ colour:Double,size:(Int,Int) = (640,360),scale k:Double = 1,_ f:@escaping (Int,Double,Double)->SIMD3<Double>) async throws {
    let w = try AVAssetWriter(outputURL:url,fileType:.mov)
    let v = AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:AVVideoCodecType.proRes422HQ,AVVideoWidthKey:size.0,AVVideoHeightKey:size.1,
        AVVideoColorPropertiesKey:[AVVideoColorPrimariesKey:AVVideoColorPrimaries_ITU_R_709_2,AVVideoTransferFunctionKey:AVVideoTransferFunction_ITU_R_709_2,AVVideoYCbCrMatrixKey:AVVideoYCbCrMatrix_ITU_R_709_2]])
    v.mediaTimeScale = 60000
    let feed = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:v,sourcePixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,kCVPixelBufferWidthKey as String:size.0,kCVPixelBufferHeightKey as String:size.1])
    w.add(v);guard w.startWriting() else {throw w.error ?? Failure.message("Writer")};w.startSession(atSourceTime:.zero)
    for n in 0..<frames {
        var made:CVPixelBuffer?;CVPixelBufferCreate(nil,size.0,size.1,kCVPixelFormatType_32BGRA,[kCVPixelBufferIOSurfacePropertiesKey:[:]] as CFDictionary,&made)
        let b = made!;CVPixelBufferLockBaseAddress(b,[]);let row = CVPixelBufferGetBytesPerRow(b),p = UInt(bitPattern:CVPixelBufferGetBaseAddress(b)!)
        DispatchQueue.concurrentPerform(iterations:size.1){y in
            let q = UnsafeMutablePointer<UInt8>(bitPattern:p)!+y*row
            for x in 0..<size.0 {
                var c = f(n,(Double(x)+0.5)/k,(Double(y)+0.5)/k)
                if noise>0 {c += SIMD3(repeating:bell(x,y,n*31+1)*noise)}
                if colour>0 {let r = bell(x/3,y/3,n*31+2)*colour,z = bell(x/3,y/3,n*31+3)*colour,g:Double = -(0.2126*r+0.0722*z)/0.7152;c += SIMD3(r,g,z)}
                c = simd_clamp(c,SIMD3(repeating:0),SIMD3(repeating:1))*255
                q[x*4] = UInt8(c.z.rounded());q[x*4+1] = UInt8(c.y.rounded());q[x*4+2] = UInt8(c.x.rounded());q[x*4+3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(b,[])
        while !v.isReadyForMoreMediaData {try await Task.sleep(nanoseconds:2_000_000)}
        guard feed.append(b,withPresentationTime:CMTime(value:Int64(n)*2000,timescale:60000)) else {throw w.error ?? Failure.message("Klatka")}
    }
    v.markAsFinished();w.endSession(atSourceTime:CMTime(value:Int64(frames)*2000,timescale:60000));await w.finishWriting()
    guard w.status == .completed else {throw w.error ?? Failure.message("Writer")}
}
private func quiet(_ g:inout Grade,_ a:Double,_ b:Double) {g.quiet = a;g.quietColour = b}

// Noise taken out of a recording: what is written, and what is seen.
@MainActor func testNoise(_ dir:URL) async throws {
    check(Quiet.broken.isEmpty,"filtry odszumiania: \(Quiet.broken)")
    try written()
    let noisy = dir.appendingPathComponent("szum.mov"),clean = dir.appendingPathComponent("czysty.mov"),other = dir.appendingPathComponent("inny.mov")
    let ride:(Int,Double,Double)->SIMD3<Double> = {n,x,y in n<30 ? scene(x,y):scene(x+Double(n-30)*5.3,y+Double(n-30)*1.7)}
    try await film(noisy,60,noise:0.03,0.022,ride);try await film(clean,60,noise:0,0,ride)
    try await film(other,60,noise:0.03,0.022){n,x,y in SIMD3(0.75,0.35,0.3)*(0.6+0.4*x/640)}
    let a = try await Movie.probe(noisy),b = try await Movie.probe(clean),c = try await Movie.probe(other)
    try await seen(dir,a,b,c)
    try await kinds(dir,a,b)
    try await measured(a,b)
    try await talks(a)
}
private func written() throws {
    var g = Grade();quiet(&g,0.4,0.6);check(g.valid && g.noisy && g.holds(.source) && Tile.of(\.quiet) == .source,"kafelek Nagranie")
    check(g.without(.source)==Grade() && g.plain==Grade(),"zerowanie kafelka");quiet(&g,0,0);let bare = String(decoding:try JSONEncoder().encode(g),as:UTF8.self);check(g==Grade() && !bare.contains("clean"),"zero nie zapisuje się")
    g.quiet = 1.2;check(!g.valid,"za mocno");g.quiet = -0.1;check(!g.valid,"ujemne")
    // Only for the whole picture of one clip.
    var m = Mask(Area.fresh(.oval));quiet(&m.grade,0.3,0);check(!m.valid,"odszumianie w miejscu")
    var p = Project(clips:[Clip(path:"/a",start:0,end:4),Clip(path:"/b",start:0,end:4)]);var warm = Grade();warm.temperature = 0.2;let old = p.stamped.version
    let id = try p.group([p.clips[0].id],"Las",warm);_ = id;check(p.stamped.version==21,"grupa zostaje przy 21");var wrong = p;quiet(&wrong.teams[0].grade,0,0.3);check((try? wrong.validate())==nil,"odszumianie w grupie")
    var full = warm;quiet(&full,0.5,0.5);check(!full.sharable.noisy && !full.looking.noisy && full.level.noisy,"grupa i styl z ujęcia bez odszumiania")
    check((try? Extra.shared(["szum_jasnosci":0.4],over:Grade()))==nil && (try? Extra.shared(["szum_barwy":0.4],over:Grade()))==nil,"odszumianie grupy od asystenta")
    // Format 22 only for this.
    var q = p;quiet(&q.clips[1].grade,0,0.2);try q.validate();check(q.stamped.version==22 && old<19,"format \(q.stamped.version)")
    let back = try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(q.stamped));check(back==q.stamped && back.clips[1].grade.quietColour==0.2,"zapis i odczyt")
    var kept = p;try kept.clips[0].keepLook("Cicha");kept.clips[0].looks[0].from.quiet = 0.3;check(kept.stamped.version==22,"w wersji koloru")
    var past = p;past.past = [Past(date:Date(),title:"Test",lines:["x"],was:q,tinted:[])];check(past.stamped.version==22,"w historii")
    // Turning it on or off reads other frames, so the film is built anew. A stronger one is not.
    var r = q;r.clips[1].grade.quietColour = 0.9;check(!q.sameCuts(p) && r.sameCuts(q),"kiedy budować od nowa");r.clips[1].grade.turn(.source,false);check(!r.sameCuts(q) && r.sameCuts(p) && !r.clips[1].quieted,"wyłączony kafelek")
    // Changes over time go evenly, and a cut clip keeps them.
    var t = Clip(path:"/a",start:0,end:4);quiet(&t.grade,0.2,0);t.gradeEnd = Grade();quiet(&t.gradeEnd!,0.6,0.4);check(same(t.look(at:2).quiet,0.4) && same(t.look(at:2).quietColour,0.2) && same(t.part(1,3).grade.quiet,0.3),"zmiana w czasie")
    let table = GradeTable();table.set(Project(clips:[t]));let half = table.quiet(t.id,0.5);check(same(half.light,0.4) && same(half.colour,0.2) && table.quiet(UUID(),0.5).none,"siła w chwili \(half)")
    print("OK • odszumianie: zapis, format 22, tylko cały kadr, zmiana w czasie, kiedy budować od nowa")
}
@MainActor @_optimize(none) private func seen(_ dir:URL,_ a:Clip,_ b:Clip,_ c:Clip) async throws {
    let still = 0.5,moving = 1.5
    func one(_ c:Clip,_ x:Double,_ y:Double)->Project {var p = Project(clips:[c]);quiet(&p.clips[0].grade,x,y);return p}
    for cpu in [false,true] {
        let was = try await Movie.make(one(a,0,0),cpu:cpu),now = try await Movie.make(one(a,0.52,0.44),cpu:cpu),want = try await Movie.make(one(b,0,0),cpu:cpu)
        for (name,t) in [("bez ruchu",still),("w ruchu",moving)] {
            let w = try Shot(want,t),x = try Shot(was,t),y = try Shot(now,t),sky0 = x.far(w,0.03...0.2,0.1...0.9),sky = y.far(w,0.03...0.2,0.1...0.9),bars0 = x.far(w,0.6...0.95),bars = y.far(w,0.6...0.95)
            print(String(format:"odszumianie %@, CPU %d: niebo %.4f → %.4f, barwa %.4f → %.4f, wzór %.4f → %.4f, barwa %.4f → %.4f",name,cpu ? 1:0,sky0.y,sky.y,sky0.c,sky.c,bars0.y,bars.y,bars0.c,bars.c))
            check(sky.y<sky0.y*0.25 && sky.c<sky0.c*0.4,"szum na niebie \(name) \(cpu)");check(bars.y<bars0.y*0.6 && bars.c<bars0.c*0.7,"szum na wzorze \(name) \(cpu)")
        }
    }
    // Each strength works on its own.
    let w = try Shot(try await Movie.make(one(b,0,0)),still),x = try Shot(try await Movie.make(one(a,0,0)),still).far(w,0.03...0.2,0.1...0.9)
    let l = try Shot(try await Movie.make(one(a,0.52,0)),still).far(w,0.03...0.2,0.1...0.9),k = try Shot(try await Movie.make(one(a,0,0.44)),still).far(w,0.03...0.2,0.1...0.9)
    check(l.y<x.y*0.3 && l.c>x.c*0.85 && k.c<x.c*0.5 && k.y>x.y*0.85,"osobno jasność i barwa \(x) \(l) \(k)")
    // Neighbours are read, also from beyond the clip, and they help.
    var p = one(a,0.52,0.44);p.clips[0].start = 0.5;p.clips[0].end = 0.9;let m = try await Movie.make(p);guard let s = m.video.instructions.first as? Step else {check(false,"krok");return}
    check(s.picture.near.count==2 && s.requiredSourceTrackIDs?.count==3,"dwie sąsiednie klatki");let plain = try await Movie.make(one(a,0,0));check((plain.video.instructions.first as! Step).requiredSourceTrackIDs?.count==1,"bez odszumiania jedna ścieżka")
    let reel = Reel(m.asset);for (id,d) in zip(s.picture.near,[-1.0/30,1.0/30]) {check(same(reel.source(id,0.2) ?? 0,0.7+d,0.001),"sąsiad \(d): \(reel.source(id,0.2) ?? 0)")}
    let first = try Shot(m,0),edge = first.far(try Shot(try await Movie.make(one(b,0,0)),0.5),0.03...0.2,0.1...0.9);check(edge.y<0.006,"pierwsza klatka ujęcia \(edge)")
    // The very first and the last recorded frame have one neighbour.
    let whole = try await Movie.make(one(a,0.52,0.44)),plainly = try await Movie.make(one(b,0,0));for t in [0,59.0/30] {let e = try Shot(whole,t).far(Shot(plainly,t),0.03...0.2,0.1...0.9);check(e.y<0.008,"brzeg nagrania \(t) \(e)")}
    // Two different clips side by side: nothing of one is seen in the other.
    var two = Project(clips:[a,c]);two.clips[0].end = 1;for i in 0...1 {quiet(&two.clips[i].grade,0.52,0.44)}
    let cut = try await Movie.make(two),left = try await Movie.make(Project(clips:[two.clips[0]])),right = try await Movie.make(Project(clips:[two.clips[1]]))
    for (t,o,u) in [(29.0/30,left,29.0/30),(1,right,0)] {let e = try Shot(cut,t).far(Shot(o,u));check(e.y<0.0015 && e.c<0.0015,"na cięciu \(t): \(e)")}
    // Speed, a dissolve, motion blur, an echo and a split screen work with it.
    let changes:[(String,(inout Project)->Void)] = [("wolniej",{$0.clips[0].speed = 0.4;$0.clips[0].speedEnd = 0.4}),("szybciej",{$0.clips[0].speed = 2;$0.clips[0].speedEnd = 3}),("smuga",{$0.clips[0].speed = 2;$0.clips[0].speedEnd = 2;$0.clips[0].blend = 0.5}),
        ("echo",{$0.clips[0].tricks = [Trick(.echo,0.5)]}),("przenikanie",{q in var n = q.clips[0];n.id = UUID();q.clips[0].end = 1.2;n.start = 0.6;n.join = Join(kind:.dissolve,length:0.4);q.clips.append(n)}),
        ("podział",{q in var l = Layer(kind:.video,clip:q.clips[0],at:0);l.clip.id = UUID();l.pane = Pane(layout:.columns2,index:0);q.layers = [l]})]
    for (name,f) in changes {
        var q = Project(clips:[a]),z = Project(clips:[b]);f(&q);f(&z);let raw = try await Movie.make(q);for i in q.clips.indices {quiet(&q.clips[i].grade,0.52,0.44)};for i in q.layers.indices {quiet(&q.layers[i].clip.grade,0.52,0.44)}
        try q.validate();let done = try await Movie.make(q),want = try await Movie.make(z)
        for t in [0.3,min(1.15,q.length-0.1)] {let w = try Shot(want,t),e0 = try Shot(raw,t).far(w),e = try Shot(done,t).far(w);check(e.y<e0.y*0.72 && e.c<e0.c*0.8,"\(name) \(t): \(e0) → \(e)")}
    }
    print("OK • odszumianie: w ruchu i bez, Metal i CPU, brzegi, cięcia, prędkość, smuga, echo, przenikanie, podział ekranu")
}
@MainActor @_optimize(none) private func kinds(_ dir:URL,_ a:Clip,_ b:Clip) async throws {
    // Log and HDR: noise goes before the profile, so it does not come back stronger.
    for (name,profile,hdr) in [("LOG",Profile.appleLog,false),("LOG w HDR",.appleLog,true),("HDR",nil,true)] as [(String,Profile?,Bool)] {
        for cpu in [false,true] {
            var q = Project(clips:[a]),z = Project(clips:[b]);q.clips[0].grade.profile = profile;z.clips[0].grade.profile = profile;if profile != nil {q.clips[0].grade.exposure = -1;z.clips[0].grade.exposure = -1}
            let raw = try await Movie.make(q,cpu:cpu,hdr:hdr);quiet(&q.clips[0].grade,0.52,0.44);let done = try await Movie.make(q,cpu:cpu,hdr:hdr),w = try Shot(try await Movie.make(z,cpu:cpu,hdr:hdr),1.5),e0 = try Shot(raw,1.5).far(w),e = try Shot(done,1.5).far(w)
            check(e.y<e0.y*0.6 && e.c<e0.c*0.75,"\(name), CPU \(cpu): \(e0) → \(e)")
        }
    }
    // The preview, with its comparisons.
    var p = Project(clips:[a]);let plain = try Shot(try await Movie.make(p,preview:true),1.5);quiet(&p.clips[0].grade,0.52,0.44)
    let live = try await Movie.make(p,preview:true),shown = try Shot(live,1.5),film = try Shot(try await Movie.make(p),1.5),raw0 = plain.far(try Shot(try await Movie.make(Project(clips:[a])),1.5));print("podgląd od eksportu: bez odszumiania \(raw0), z nim \(shown.far(film))")
    // Both read colours of a recording a little differently, with or without noise taken out.
    check(shown.far(film).y<raw0.y+0.001 && shown.far(film).c<raw0.c+0.001,"podgląd jak eksport")
    live.grades.compare = .original;check(try Shot(live,1.5).far(plain).y<0.001,"przed");live.grades.compare = .split;let half = try Shot(live,1.5)
    check(half.far(plain,0.03...0.49).y<0.001 && half.far(shown,0.51...0.97).y<0.001,"pół na pół \(half.far(plain,0.03...0.49)) \(half.far(shown,0.51...0.97))");live.grades.compare = .graded
    p.clips[0].grade.exposure = 0.3;live.grades.set(p);let lit = try Shot(live,1.5);live.grades.compare = .split;let mixed = try Shot(live,1.5);check(mixed.far(plain,0.03...0.49).y<0.001 && mixed.far(lit,0.51...0.97).y<0.001,"pół na pół z korekcją")
    // A 4K recording: the preview works on a smaller picture and still looks like the film.
    let big = dir.appendingPathComponent("duzy.mov");try await film4(big);let c = try await Movie.probe(big);var q = Project(clips:[c]);let raw = try Shot(try await Movie.make(q),0.1);quiet(&q.clips[0].grade,0.52,0.44)
    let x = try Shot(try await Movie.make(q,preview:true),0.1),y = try Shot(try await Movie.make(q),0.1),z = x.far(y),r = raw.far(y);print(String(format:"4K: podgląd od eksportu %.4f %.4f, bez odszumiania %.4f %.4f",z.y,z.c,r.y,r.c));check(z.y<r.y*0.5 && z.c<r.c*0.6,"podgląd 4K \(z) \(r)")
    // Out of the program and back.
    p.clips[0].grade.exposure = 0;let out = dir.appendingPathComponent("cichy.mov");try await Movie.make(p).export(out,protecting:Array(p.paths));let sent = try Shot(AVURLAsset(url:out),nil,1.5);check(sent.far(film,0.03...0.2,0.1...0.9).y<0.008,"eksport \(sent.far(film,0.03...0.2,0.1...0.9))")
    print("OK • odszumianie: LOG, HDR, porównania, nagranie 4K i eksport")
}
private func film4(_ u:URL) async throws {try await film(u,8,noise:0.03,0.022,size:(3840,2160),scale:6){_,x,y in scene(x,y)}}
@MainActor private func measured(_ a:Clip,_ b:Clip) async throws {
    guard let n = try await Quiet.measure(a.path,[0.4,1,1.6],cpu:false),let z = try await Quiet.measure(b.path,[0.4,1.6],cpu:false) else {check(false,"brak pomiaru");return}
    print(String(format:"pomiar szumu: %.4f %.4f → siła %.2f %.2f, czysty %.4f %.4f",n.light,n.colour,n.power.light,n.power.colour,z.light,z.colour))
    check(abs(n.light-0.03)<0.008 && abs(n.colour-0.022)<0.009,"zmierzony szum \(n)");check(z.power.none,"czysty film \(z)")
    print("OK • odszumianie: pomiar szumu")
}
@MainActor @_optimize(none) private func talks(_ a:Clip) async throws {
    let desk = Desk(Project(clips:[a])),s = Assistant(host:desk)
    func ask(_ n:String,_ d:[String:Any]) async throws->[String:Any] {
        let r = try await s.call(n,n=="odczytaj_montaz" ? d:d.merging(["wersja":Reach(desk.project,nil).revision]){$1}),t = (r["content"] as? [[String:Any]])?.first?["text"] as? String ?? ""
        if r["isError"] as? Bool==true {throw Failure.message(t)};return try JSONSerialization.jsonObject(with:Data(t.utf8)) as! [String:Any]
    }
    func offer(_ c:[String:Any]) async throws->[String] {_ = try await ask("zaproponuj_zmiany",["tytul":"Test","uzasadnienie":"Test","zmiany":[["element":"1","typ":"kolor","korekcja":c] as [String:Any]]]);return desk.got!.lines}
    let found = ((try await ask("zmierz_obraz",["elementy":["1"],"probki":1]))["pomiary"] as! [[String:Any]])[0]["szum"] as? [String:Any];check((found?["szum_jasnosci"] as? Double ?? 0)>0.3 && (found?["szum_barwy"] as? Double ?? 0)>0.2,"szum w pomiarze \(found ?? [:])")
    let lines = try await offer(["szum_jasnosci":0.4,"szum_barwy":0.5]);check(lines==["Ujęcie 1 • Nagranie: odszumianie jasności 0% → 40% i odszumianie barwy 0% → 50%"],"propozycja \(lines)")
    let made = desk.got!.result.clips[0];check(made.grade.quiet==0.4 && made.grade.quietColour==0.5,"skutek propozycji");desk.project.clips[0] = made
    let read = ((try await ask("odczytaj_montaz",[:]))["elementy"] as! [[String:Any]])[0]["korekcja"] as? [String:Any];check(read?["szum_jasnosci"] as? Double==0.4 && read?["szum_barwy"] as? Double==0.5,"odczyt")
    // An older request, which does not know it, leaves it alone.
    _ = try await offer(["kontrast":0.2]);check(desk.got!.result.clips[0].grade.quiet==0.4,"zostaje");let off = try await offer(["szum_jasnosci":0,"szum_barwy":0]);check(desk.got!.result.clips[0].grade==Grade(),"wyłączenie \(off)")
    let bad:[[String:Any]] = [["szum_jasnosci":2],["szum_barwy":-1],["maski":[["typ":"owal","korekcja":["szum_barwy":0.5]]]]];for b in bad {let refused = await fails{_ = try await offer(b)};check(refused,"odrzucone \(b)")}
    print("OK • asystent: odszumianie w pomiarze, propozycji i odczycie")
}
