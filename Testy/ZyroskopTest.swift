import Foundation
import AVFoundation
import CoreImage
import simd

// A drone made of numbers: every picture is worked out from a known turn of the camera, row by row, through a known lens.
struct Drone {
    static let size = (640,360),fps = 30.0,readout = 0.02,rate = 1000.0
    static let lens = Motion.Lens(f:300,k:SIMD4(0.12,0.05,-0.03,0.002),width:640,height:360)
    // To the world, whose z points down. The camera flies level and slowly turns right.
    static func body(_ t:Double,_ quick:Double = 1)->simd_quatd {
        let yaw = 0.25*t+0.02*sin(19*t)+0.006*sin(60*t)*quick,pitch = -0.1+0.025*sin(23*t+1)+0.005*sin(71*t)*quick,roll = 0.03*sin(17*t+2)
        return simd_quatd(angle:yaw,axis:SIMD3(0,0,1))*simd_quatd(angle:pitch,axis:SIMD3(0,1,0))*simd_quatd(angle:roll,axis:SIMD3(1,0,0))
    }
    static func turn(_ t:Double)->simd_quatd {body(t)*Dji.mount}
    static func world(_ d:SIMD3<Double>)->Double {Wood.at(atan2(d.y,d.x)*330+3000,asin(max(-1,min(1,d.z)))*330+1500)}
    static func ray(_ x:Double,_ y:Double,_ zoom:Double = 1)->SIMD3<Double> {
        let u = (x-lens.width/2)/(lens.f*zoom),v = (y-lens.height/2)/(lens.f*zoom),r = max(1e-9,hypot(u,v)),a = lens.angle(r,lens.limit),s = sin(a)/r
        return SIMD3(u*s,v*s,cos(a))
    }
    static func film(_ u:URL,_ n:Int) async throws {
        let rays = (0..<size.1).flatMap{y in (0..<size.0).map{x in ray(Double(x)+0.5,Double(y)+0.5)}}
        final class Now:@unchecked Sendable {var rows:[simd_double3x3] = []};let now = Now()
        try await Lab.film(u,times:Lab.even(n,2000,60000),end:time(Double(n)/fps),size:size,color:{i in
            now.rows = (0..<size.1).map{y in simd_double3x3(turn(Double(i)/fps+readout*((Double(y)+0.5)/Double(size.1)-0.5)))};return (0,0,0)
        }){x,y in let g = world(now.rows[y]*rays[y*size.0+x]);return (g,g,g)}
    }
    // Messages as the camera writes them.
    static func number(_ v:UInt64)->Data {var v = v,d = Data();while v>127 {d.append(UInt8(v&127|128));v >>= 7};d.append(UInt8(v));return d}
    static func put(_ n:Int,_ v:Int)->Data {number(UInt64(n<<3))+number(UInt64(v))}
    static func put(_ n:Int,_ d:Data)->Data {number(UInt64(n<<3|2))+number(UInt64(d.count))+d}
    static func raw(_ v:Double)->Data {withUnsafeBytes(of:Float(v).bitPattern.littleEndian){Data($0)}}
    static func put(_ n:Int,_ v:Double)->Data {number(UInt64(n<<3|5))+raw(v)}
    // One message for every picture. wrong: what the gyroscope adds of its own.
    static func messages(_ n:Int,held:Bool = false,name:String = "dvtm_test.proto",wrong:(Double)->simd_quatd = {_ in simd_quatd(ix:0,iy:0,iz:0,r:1)})->[Data] {
        let early = 0.02,step = Int(rate/fps),late = 5
        return (0..<n).map{i in
            let t = Double(i)/fps,first = i==0 ? 0:Int((t+early)*rate)-late,next = i+1<n ? Int((Double(i+1)/fps+early)*rate)-late:Int((t+early)*rate)+step+20
            var imu = put(1,1)+put(2,i)
            for j in first..<next {let s = Double(j)/rate-early,q = body(s)*wrong(s);imu += put(3,put(1,q.real)+put(2,q.imag.x)+put(3,q.imag.y)+put(4,q.imag.z))}
            imu += put(4,(t+early)*rate-Double(first))
            var d = Data()
            if i==0 {
                let k = [lens.k.x,lens.k.y,lens.k.z,lens.k.w].map{raw($0)}.reduce(Data(),+)
                d += put(1,put(1,put(1,Data(name.utf8)))+put(3,put(1,k))+put(4,put(1,Int(readout*1e9)))+put(8,put(1,lens.f))+put(9,put(1,held ? 1:0))+put(10,put(1,Int(rate))))
                d += put(2,put(3,put(1,size.0)+put(2,size.1)+put(3,fps)))
            }
            return d+put(3,put(1,put(1,i)+put(2,1_000_000+Int((t*1e6).rounded())))+put(3,put(2,imu)))
        }
    }
    static func b32(_ v:Int)->Data {withUnsafeBytes(of:UInt32(truncatingIfNeeded:v).bigEndian){Data($0)}}
    static func box(_ n:String,_ d:Data)->Data {b32(d.count+8)+Data(n.utf8)+d}
    // Puts the messages into a film as one more track. The old table of contents becomes empty space.
    static func add(_ messages:[Data],to u:URL,as out:URL) throws {
        var file = try Data(contentsOf:u),at = 0
        while Boxes.name(file,at+4) != "moov" {let n = Boxes.u32(file,at);at += n==1 ? Int(Boxes.u64(file,at+8)):n}
        let old = file.subdata(in:at+8..<at+Boxes.u32(file,at));file.replaceSubrange(at+4..<at+8,with:Data("free".utf8))
        let start = file.count+8;file += box("mdat",messages.reduce(Data(),+))
        let n = messages.count,long = n*2000,zero = b32(0),scale = Boxes.u32(Boxes.find(old,["mvhd"])!,12)
        let matrix = [65536,0,0,0,65536,0,0,0,0x40000000].map(b32).reduce(Data(),+)
        func pack(_ all:Data...)->Data {all.reduce(Data(),+)}
        let sizes = messages.map{b32($0.count)}.reduce(Data(),+),kind = box("djmd",Data(count:6)+Data([0,1]))
        let table = pack(box("stsd",pack(zero,b32(1),kind)),box("stts",pack(zero,b32(1),b32(n),b32(2000))),box("stsc",pack(zero,b32(1),b32(1),b32(n),b32(1))),
            box("stsz",pack(zero,zero,b32(n),sizes)),box("stco",pack(zero,b32(1),b32(start))))
        let place = box("dinf",box("dref",pack(zero,b32(1),box("url ",b32(1))))),info = pack(box("nmhd",zero),place,box("stbl",table))
        let clock = box("mdhd",pack(zero,zero,zero,b32(60000),b32(long),b32(0x55c40000))),hand = box("hdlr",pack(zero,zero,Data("meta".utf8),Data(count:13)))
        let head = box("tkhd",pack(b32(1),zero,zero,b32(99),zero,b32(long*scale/60000),Data(count:16),matrix,zero,zero))
        let trak = box("trak",pack(head,box("mdia",pack(clock,hand,box("minf",info)))))
        try (file+box("moov",old+trak)).write(to:out)
    }
}
// The brightness of a whole finished picture.
private func grey(_ g:AVAssetImageGenerator,_ t:Double) throws->[Double] {
    let i = try g.copyCGImage(at:time(t),actualTime:nil),w = Drone.size.0,h = Drone.size.1;var p = [UInt8](repeating:0,count:w*h*4)
    let c = CGContext(data:&p,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:i.colorSpace ?? CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high;c.draw(i,in:CGRect(x:0,y:0,width:w,height:h));return (0..<w*h).map{Double(p[$0*4+1])/255}
}
private func eye(_ m:Movie)->AVAssetImageGenerator {
    let g = AVAssetImageGenerator(asset:m.asset);g.videoComposition = m.video;g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero;return g
}
private func angle(_ a:simd_quatd,_ b:simd_quatd)->Double {2*acos(min(1,abs(simd_dot(a.vector,b.vector))))}

@MainActor func testGyro(_ dir:URL) async throws {
    let plain = dir.appendingPathComponent("lot.mov"),u = dir.appendingPathComponent("lot-dji.mov"),n = 90,shelf = GyroShelf.shared
    try await Drone.film(plain,n);let messages = Drone.messages(n);try Drone.add(messages,to:plain,as:u)
    let m = try Motion.read(u.path)!
    check(m.lens.f==300 && abs(m.lens.k.x-0.12)<1e-6 && same(m.readout,0.02) && m.frames.count==n && same(m.frames[30],1) && !m.held,"dane kamery")
    var worst = 0.0;for k in 0..<290 {let t = Double(k)/100+0.0013;worst = max(worst,angle(m.turn(t),Drone.turn(t)))}
    check(worst<0.0006,"obrót kamery, błąd \(worst)")
    for r in stride(from:0.0,through:1.3,by:0.05) {check(abs(m.lens.bend(m.lens.angle(r,m.lens.limit))-r)<1e-6,"obiektyw \(r)")}
    let bit = try Motion.read(u.path,from:1,to:2)!;check(bit.frames.count<33 && angle(bit.turn(1.5),Drone.turn(1.5))<0.0006,"fragment")
    print("OK • obrót, obiektyw i czas z pliku kamery, błąd \(String(format:"%.4f",worst*180 / .pi))°")

    // Files without the data, spoiled ones, and ones already steadied by the camera.
    check(try Motion.read(plain.path)==nil && shelf.load(plain.path,0,3) == .none,"film bez danych")
    try Data("to nie film".utf8).write(to:dir.appendingPathComponent("smiec.mov"));check((try? Motion.read(dir.appendingPathComponent("smiec.mov").path)) ?? nil == nil,"nie film")
    let whole = try Data(contentsOf:u),bad = dir.appendingPathComponent("zepsuty.mov")
    var seed:UInt64 = 7;func dice(_ n:Int)->Int {seed = seed &* 6364136223846793005 &+ 1442695040888963407;return Int(seed>>33)%n}
    let tail = messages.reduce(0){$0+$1.count}+3000
    var fine = 0;for k in 0..<150 {
        var d = whole;if k%10==0 {d = d.prefix(d.count-dice(tail))} else {for _ in 0..<(1+dice(40)) {d[d.count-1-dice(k%2==0 ? 3000:tail)] = UInt8(dice(256))}}
        try d.write(to:bad);if let m = try? Motion.read(bad.path) {check(m.valid && m.turns.allSatisfy{abs(simd_length($0.vector)-1)<1e-6},"zepsute dane przyjęte");fine += 1}
    }
    var holes = messages;for i in 10..<60 {holes[i] = Data([255,255,255])};try Drone.add(holes,to:plain,as:bad)
    check(await fails{_ = try Motion.read(bad.path)},"dziurawe dane");if case .broken? = Optional(shelf.load(bad.path,0,3)) {} else {check(false,"stan zepsutego pliku")}
    holes = messages;holes[40] = Data([255,255,255]);try Drone.add(holes,to:plain,as:bad);check(try Motion.read(bad.path)?.valid==true,"jedna zepsuta klatka")
    let own = dir.appendingPathComponent("wlasna.mov");try Drone.add(Drone.messages(n,held:true),to:plain,as:own);check(shelf.load(own.path,0,3) == .held,"stabilizacja kamery")
    print("OK • film bez danych, 150 zepsutych plików (\(fine) dało się odczytać), dziury, stabilizacja zrobiona w kamerze")

    // The finished picture against one worked out straight from the calm camera.
    let c = try await Movie.probe(u),store = PrepStore(folder:dir.appendingPathComponent("prep")),smooth = SmoothStore(folder:store.folder)
    func compare(_ p:Project,_ what:String,_ spots:[Double],cpu:Bool = false) async throws->Double {
        let film = try await Movie.make(p,fine:true,cpu:cpu,smooth:smooth),look = eye(film);var sum = 0.0
        for t in spots {
            var at = t,k = 0;while at>=p.clips[k].length {at -= p.clips[k].length;k += 1}
            let c = p.clips[k],g = shelf.glide(c)!,s = c.source(at:at),shown = (s*Drone.fps+0.002).rounded(.down)/Drone.fps,v = try grey(look,t)
            func off(_ moment:Double)->Double {
                let q = g.aim(moment);var e = 0.0,n = 0.0
                for y in stride(from:4,to:356,by:7) {for x in stride(from:4,to:636,by:7) {e += abs(v[y*640+x]-Drone.world(q.act(Drone.ray(Double(x)+0.5,Double(y)+0.5,g.zoom))));n += 1}}
                return e/n
            }
            let e = off(shown),other = min(shown>0 ? off(shown-1/Drone.fps):1,off(shown+1/Drone.fps));sum += e
            check(e<0.012 && e<other*0.3,"\(what) w \(t): \(e), sąsiednia klatka \(other)")
        }
        return sum/Double(spots.count)
    }
    var p = Project(clips:[c]);p.clips[0].steady = 0.6;p.clips[0].gyro = Gyro()
    let needs = await p.preps();check(needs.map{$0.kind}==[.turns],"żyroskop nie liczy drgań z obrazu: \(needs)")
    let spots = [0.01,0.45,0.99,1.52,2.2,2.95],a = try await compare(p,"zwykłe",spots)
    var cut = p;cut.clips[0].start = 0.4137;cut.clips[0].end = 1.3;var slow = p.clips[0];slow.id = UUID();slow.start = 1.21;slow.end = 2.1;slow.speed = 0.5;slow.speedEnd = 0.5
    var quick = p.clips[0];quick.id = UUID();quick.start = 0.1;quick.end = 2.9;quick.speed = 1.3;quick.speedEnd = 2.7;cut.clips += [slow,quick]
    let b = try await compare(cut,"cięcia i prędkość",[0.02,0.31,0.87,0.9,1.4,2.61,2.7,3.0,3.5,4.0])
    _ = try await compare(p,"bez karty graficznej",[0.45,2.2],cpu:true)
    print("OK • gotowy obraz zgodny z wyliczonym, różnica \(String(format:"%.3f",a)), po cięciach i zmianach prędkości \(String(format:"%.3f",b))")

    // The live preview converts only the frames it draws. The picture stays the same.
    func away(_ a:[Double],_ b:[Double])->Double {zip(a,b).reduce(0){$0+abs($1.0-$1.1)}/Double(a.count)}
    let finished = try await Movie.make(cut,smooth:smooth),live = try await Movie.make(cut,preview:true,smooth:smooth)
    check(finished.video.customVideoCompositorClass==Renderer.self && live.video.customVideoCompositorClass==LiveRenderer.self,"droga podglądu na żywo")
    for t in [0.02,0.87,1.4,2.61,3.5] {let d = away(try grey(eye(finished),t),try grey(eye(live),t));check(d<0.002,"podgląd na żywo różni się w \(t): \(d)")}
    // A late frame moves with its own moment. One from before a cut to another place does not count.
    let reel = Reel(live.asset),id = live.asset.tracks(withMediaType:.video)[0].trackID
    func real(_ t:Double,_ shown:Double?)->Double {reel.source(id,t,shown:shown)!}
    check(same(real(0.5,nil),0.9137) && same(real(0.5,0.3),0.7137,0.001) && same(real(0.5,0.5),0.9137,0.001) && same(real(0.5,0.7),0.9137),"spóźniona klatka")
    check(same(real(1.0,0.85),reel.source(id,1.0)!) || real(1.0,0.85)<reel.source(id,1.0)!,"klatka sprzed cięcia")
    do {
        // The system does write on a frame when it is shown.
        final class Eye:LiveRenderer {static let lock = NSLock();static var seen:[(Double,Double)] = [];override func startRequest(_ r:AVAsynchronousVideoCompositionRequest) {
            if let i = r.sourceTrackIDs.first,let b = r.sourceFrame(byTrackID:i.int32Value),let s = Reel.shown(b) {Eye.lock.lock();Eye.seen.append((r.compositionTime.seconds,s));Eye.lock.unlock()};super.startRequest(r)}}
        let v = live.video.mutableCopy() as! AVMutableVideoComposition;v.customVideoCompositorClass = Eye.self
        let g = AVAssetImageGenerator(asset:live.asset);g.videoComposition = v;g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
        for t in [0.2,0.6,1.5,2.4] {_ = try g.copyCGImage(at:time(t),actualTime:nil)}
        check(Eye.seen.count>=4 && Eye.seen.allSatisfy{$0.1<=$0.0+0.001 && $0.0-$0.1<0.08},"czas klatki: \(Eye.seen)")
    }
    // Steadied clips drawn into files: the same picture, read by the preview only, and only as long as it fits the settings.
    let calmer = CalmStore(folder:smooth.folder),wanted = await cut.calmNeeds(smooth)
    check(wanted.count==3 && live.calm.isEmpty && wanted.allSatisfy{calmer.find($0)==nil},"ujęcia do wyrenderowania \(wanted.count)")
    struct Enough:Error {}
    check(await fails{try await calmer.make(wanted[0],rest:{throw Enough()})} && calmer.find(wanted[0])==nil,"przerwane renderowanie")
    check(await fails{try await calmer.make(wanted[0],free:{_ in 1000})},"brak miejsca")
    for w in wanted {let u = try await calmer.make(w);check(u.lastPathComponent.range(of:"^"+CalmStore.pattern+"$",options:.regularExpression) != nil,"nazwa pliku \(u.lastPathComponent)")}
    let ready = try await Movie.make(cut,preview:true,smooth:smooth),export = try await Movie.make(cut,smooth:smooth);check(ready.calm.count==3 && export.calm.isEmpty,"gotowe pliki tylko w podglądzie")
    var worstCalm = 0.0
    for t in [0.02,0.31,0.87,0.9,1.4,2.61,2.7,3.0,3.5,4.0] {let d = away(try grey(eye(finished),t),try grey(eye(ready),t));worstCalm = max(worstCalm,d);check(d<0.012,"wyrenderowany podgląd różni się w \(t): \(d)")}
    var firmer = cut;firmer.clips[0].steady = 1;let changed = try await Movie.make(firmer,preview:true,smooth:smooth);check(firmer.calmMark(cut.clips[0].id) != ready.calm[cut.clips[0].id] && changed.calm.count==2,"stary plik po zmianie siły")
    var tinted = cut;tinted.clips[0].grade.exposure = 1;check(tinted.calmMark(cut.clips[0].id)==ready.calm[cut.clips[0].id],"kolor nie wymaga renderowania")
    let names = wanted.compactMap{calmer.url($0)?.lastPathComponent};calmer.tidy(u.path,keep:Set(names),spare:0);check(wanted.allSatisfy{calmer.find($0) != nil},"potrzebne pliki zostają")
    calmer.tidy(u.path,keep:[names[0]],spare:1);check(wanted.filter{calmer.find($0) != nil}.count==2,"sprzątanie starych plików")
    print("OK • podgląd na żywo i wyrenderowany zgodne z filmem, największa różnica \(String(format:"%.4f",worstCalm))")

    // Shaking, edges, and the switches of the window.
    func rough(_ f:(Double)->simd_quatd)->Double {
        let q = m.frames.map(f),s = zip(q,q.dropFirst()).map{a,b in let d = a.inverse*b;return 2*(d.real<0 ? -d.imag:d.imag)};return zip(s,s.dropFirst()).reduce(0){$0+simd_length($1.1-$1.0)}/Double(s.count)
    }
    for g in [Gyro(),Gyro(most:1.1),Gyro(straight:1),Gyro(level:1),Gyro(most:1.6,straight:0.5,level:1,rows:false)] {for s in [0.2,1.0] {
        var c = p.clips[0];c.steady = s;c.gyro = g;let x = Glide(m,c,g)
        for t in m.frames {check(x.net(t).allSatisfy{$0.x>=0 && $0.y>=0 && $0.x<=640 && $0.y<=360},"brzeg w \(t) przy \(g) \(s)")}
        check(x.zoom<=x.plain*g.most*1.08,"powiększenie \(x.zoom) przy \(g)")
        if g.most>1.25 {let k = rough{x.aim($0)}/rough{m.turn($0)};check(k<0.3,"drganie zostało: \(k) przy \(g) \(s)")}
        if g.level==1,s==1 {for t in m.frames[5..<85] {let d = x.aim(t).inverse.act(SIMD3(0,0,1));check(abs(atan2(d.x,d.y))<0.02,"horyzont w \(t): \(atan2(d.x,d.y))")}}
        if g.straight==1 {
            // A straight line in the world is straight in the picture.
            func at(_ i:Int,_ j:Int)->SIMD2<Double> {x.net(1)[j*Glide.columns+i]}
            func seen(_ i:Int,_ j:Int)->SIMD3<Double> {let q = at(i,j);return Drone.turn(1+Drone.readout*(q.y/360-0.5)).act(Drone.ray(q.x,q.y))}
            let l = simd_normalize(simd_cross(seen(0,2),seen(64,30)));check(abs(simd_dot(l,seen(32,16)))<0.002,"prosta linia")
        }
    }}
    print("OK • drganie poniżej 30%, brzegi, powiększenie, horyzont i prostowanie obiektywu")

    // Both kinds of steadying never work at once, and old projects stay as they were.
    var both = p;both.clips[0].gyro = nil;check(await both.preps().map{$0.kind}==[.shake] && shelf.glide(both.clips[0])==nil && PrepShelf.shared.steady(p.clips[0])==nil,"dwie stabilizacje naraz")
    check(both.stamped.version==11 && p.stamped.version==18 && p.sameCuts(both) && p.calm.clips[0].gyro==nil,"wersja projektu \(p.stamped.version)")
    // Turning it on, changing its source or its repair asks for new data. Its strength does not.
    var harder = p;harder.clips[0].steady = 1;var mended = p;mended.clips[0].gyro!.repair = 1;var loose = p;loose.clips[0].steady = 0
    check(harder.steadying==p.steadying && both.steadying != p.steadying && mended.steadying != p.steadying && loose.steadying.isEmpty && harder.sameCuts(p),"kiedy liczyć drgania od nowa")
    let saved = dir.appendingPathComponent("zyro.lumora");try p.save(saved);check(try Project.open(saved).clips==p.clips,"zapis projektu")
    var wrong = p;wrong.clips[0].gyro!.most = 9;check(!wrong.clips[0].gyro!.valid,"złe ustawienie")
    // A mask tied to a thing in the world stays on it when the picture is steadied.
    func spot(_ d:SIMD3<Double>,_ q:simd_quatd,_ zoom:Double)->SIMD2<Double> {
        let v = q.inverse.act(d),r = max(1e-9,hypot(v.x,v.y)),l = Drone.lens.bend(atan2(r,v.z))*300*zoom/r;return SIMD2(v.x*l+320,v.y*l+180)
    }
    let thing = Drone.turn(1).act(Drone.ray(400,150)),xs = stride(from:0.0,through:2.9,by:1.0/30).map{$0}
    let places = xs.map{t->SIMD2<Double> in var y = 180.0,q = SIMD2(0.0,0.0);for _ in 0..<4 {q = spot(thing,Drone.turn(t+Drone.readout*(y/360-0.5)),1);y = q.y};return q}
    var mask = Mask.fresh(.oval);mask.x = 400/640;mask.y = 150/360;mask.width = 0.1;mask.height = 0.16;mask.soft = 0.1;mask.grade.exposure = -4;mask.follow = true
    var tied = p;tied.clips[0].trail = Trail(from:1,width:0.1,height:0.1,times:xs,xs:places.map{$0.x/640},ys:places.map{$0.y/360},sizes:xs.map{_ in 1});tied.clips[0].grade.masks = [mask]
    let dark = eye(try await Movie.make(tied,smooth:smooth)),light = eye(try await Movie.make(p,smooth:smooth)),calm = shelf.glide(p.clips[0])!
    for t in [0.501,1.001,1.701,2.401] {
        let q = spot(thing,calm.aim(t),calm.zoom),a = try grey(dark,t),b = try grey(light,t);var x = 0.0,y = 0.0,n = 0.0
        for j in 0..<360 {for i in 0..<640 where a[j*640+i]<b[j*640+i]*0.5 {x += Double(i);y += Double(j);n += 1}}
        check(n>500 && abs(x/n-q.x)<4 && abs(y/n-q.y)<4,"maska za obiektem w \(t): \(x/n) \(y/n), obiekt \(q)")
    }
    // A frame that goes with it moves calmly, although the recording shakes.
    tied.clips[0].frameFollows = true;tied.clips[0].frames = ["16:9":Framing(zoom:1.8)];let going = eye(try await Movie.make(tied,smooth:smooth))
    var bare = tied;bare.clips[0].grade.masks[0].grade.exposure = -0.01;let clear = eye(try await Movie.make(bare,smooth:smooth))
    var way:[SIMD2<Double>] = []
    for k in 30..<54 {
        let a = try grey(going,Double(k)/30+0.001),b = try grey(clear,Double(k)/30+0.001);var x = 0.0,y = 0.0,n = 0.0
        for j in 0..<360 {for i in 0..<640 where a[j*640+i]<b[j*640+i]*0.5 {x += Double(i);y += Double(j);n += 1}}
        check(n>800,"obiekt w kadrze");way.append(SIMD2(x/n,y/n))
    }
    let hops = zip(way,way.dropFirst()).map{$1-$0},jump = zip(hops,hops.dropFirst()).map{simd_length($1-$0)}.max()!
    check(jump<5 && way.allSatisfy{abs($0.x-320)<40 && abs($0.y-180)<40},"kadr za obiektem skacze o \(jump): \(way)")
    print("OK • maska zostaje na obiekcie po stabilizacji")

    // Effects see the calm picture: earlier frames of the echo are put right too, each for its own moment.
    var firm = p;firm.clips[0].steady = 1;firm.clips[0].gyro = Gyro(most:1.6);var trail = firm;trail.clips[0].tricks = [Trick(.echo,1)]
    let x1 = eye(try await Movie.make(trail,smooth:smooth)),y1 = eye(try await Movie.make(firm,smooth:smooth));var worstEcho = 0.0
    for t in [0.92,1.52,2.12] {
        let seen = try grey(x1,t),now = try grey(y1,t);var old = try grey(y1,t-0.21)
        func mix(_ a:[Double],_ b:[Double],_ k:Double)->[Double] {(0..<a.count).map{a[$0]*(1-k)+b[$0]*k}}
        func away(_ a:[Double],_ b:[Double])->Double {var d = 0.0;for i in 0..<a.count {d += abs(a[i]-b[i])};return d/Double(a.count)}
        for late in [0.14,0.07] {old = mix(old,try grey(y1,t-late),0.55)}
        let e = away(seen,mix(old,now,0.38)),plain = away(seen,now)
        worstEcho = max(worstEcho,e);check(e<0.006 && plain>e*4,"echo po żyroskopie w \(t): \(e), samo ujęcie \(plain)")
    }
    var mixed = firm;mixed.clips[0].tricks = [Trick(.snow,0.5),Trick(.echo,1)];check(mixed.stamped.version==18,"wersja projektu z oboma");try mixed.save(saved)
    check(try Project.open(saved).clips==mixed.clips,"efekty i żyroskop w jednym projekcie");mixed.clips[0].gyro = nil;check(mixed.stamped.version==17,"same efekty")
    print("OK • efekty na obrazie z żyroskopu, echo różni się od wyliczonego o \(String(format:"%.4f",worstEcho))")

    var other = p;_ = try other.replace(0,with:try await Movie.probe(plain),from:0);var alike = p;_ = try alike.replace(0,with:c,from:0.5)
    check(other.clips[0].gyro==nil && other.clips[0].steady==0.6 && alike.clips[0].gyro==Gyro(),"podmiana na film bez danych")
    // What the assistant may set, and what it is refused.
    func ask(_ d:[String:Any],_ c:Clip) throws->Clip {var n = c;try SteadyEdit.read(d).on(&n,"1");return n}
    var idle = c;idle.steady = 0;idle.gyro = nil;var dull = try await Movie.probe(plain);dull.steady = 0;var held = try await Movie.probe(own);held.steady = 0
    check(try ask(["sila":0.6],idle).gyro==Gyro() && ask(["sila":0.6],dull).gyro==nil && ask(["sila":0.6],held).gyro==nil,"żyroskop włącza się sam, gdy jest")
    let set = try ask(["sila":0.7,"zyroskop":true,"najwieksze_powiekszenie":1.5,"prostowanie":0.5,"horyzont":1,"falowanie":false,"poprawka_zyroskopu":1],idle)
    check(set.steady==0.7 && set.gyro==Gyro(most:1.5,straight:0.5,level:1,rows:false,repair:1),"ustawienia od asystenta")
    check(try ask(["horyzont":0],set).gyro==Gyro(most:1.5,straight:0.5,level:0,rows:false,repair:1) && ask(["zyroskop":false],set).gyro==nil && ask(["sila":0],set).steady==0,"zmiana jednego pola")
    for (d,c) in [(["zyroskop":true,"sila":0.5],dull),(["zyroskop":true,"sila":0.5],held),(["horyzont":1],idle),(["najwieksze_powiekszenie":3],set),(["zyroskop":false,"horyzont":1],set),([:],set)] as [([String:Any],Clip)] {check(await fails{_ = try ask(d,c)},"przyjęte: \(d)")}
    check(SteadyEdit.text(set)=="stabilizacja 70% z żyroskopu, powiększenie do 50%, prostowanie obiektywu 50%, trzymanie poziomu 100%, poprawka żyroskopu 100%, bez usuwania falowania",SteadyEdit.text(set))
    Language.now = .english;let line = English.line(SteadyEdit.text(set));Language.now = .polish
    check(line=="stabilization 70% from the gyroscope, zoom up to 50%, lens straightening 50%, keeping level 100%, gyroscope fix 100%, no wobble removal",line)
    print("OK • asystent włącza i ustawia żyroskop, a przy filmie bez danych dostaje odmowę")
    // A film without the data: said plainly at export, shown as it is in the preview.
    var none = Project(clips:[try await Movie.probe(plain)]);none.clips[0].steady = 0.6;none.clips[0].gyro = Gyro()
    check(await fails{_ = try await Movie.make(none,fine:true,smooth:smooth)},"eksport bez danych");_ = try grey(eye(try await Movie.make(none,smooth:smooth)),1)
    for f in [plain,own] {check(await fails{try await store.make(Prep(kind:.turns,path:f.path,from:0,to:3))},"brak danych do przygotowania")}
    // Pictures made between the recorded ones have moments of their own.
    let x = shelf.glide(p.clips[0])!;check(same(x.shown(1.01),1) && same(x.shown(1.0166,dense:2),1+0.0/60) && same(x.shown(1.0168,dense:2),1+1.0/60) && same(x.shown(1.9999),59.0/30),"pokazana klatka")
    print("OK • jedna stabilizacja naraz, zapis projektu, film bez danych")

    // A gyroscope that takes the motors for movement. The picture never trembled like that.
    func error(_ t:Double)->SIMD3<Double> {SIMD3(0.006*sin(2 * .pi*21*t),0.009*sin(2 * .pi*13*t+1),0.007*sin(2 * .pi*17*t+2))}
    let ill = dir.appendingPathComponent("zly-zyroskop.mov")
    try Drone.add(Drone.messages(n,wrong:{t in let e = Dji.mount.act(error(t)),a = simd_length(e);return a>0 ? simd_quatd(angle:a,axis:e/a):simd_quatd(ix:0,iy:0,iz:0,r:1)}),to:plain,as:ill)
    let sick = try Motion.read(ill.path)!;var q = Project(clips:[try await Movie.probe(ill)]);q.clips[0].steady = 0.6;q.clips[0].gyro = Gyro(repair:1)
    let work = await q.preps();check(Set(work.map{$0.kind})==[.turns,.mend],"poprawka do policzenia")
    check(await fails{_ = try await Movie.make(q,fine:true,smooth:smooth)},"eksport bez poprawki")
    for w in work {try await store.make(w)};check(store.missing(work).isEmpty,"poprawka zapisana")
    store.load(work);let mend = shelf.mend(ill.path,0,2.9)!,healed = mend.on(sick,1)
    // What matters is trembling, so a slow drift of the difference is left out.
    func off(_ m:Motion)->Double {
        let d = (10..<270).map{k->SIMD3<Double> in let t = Double(k)/100,x = Drone.turn(t).inverse*m.turn(t);return 2*(x.real<0 ? -x.imag:x.imag)}
        return (zip(d,d.dropFirst(4)).reduce(0){$0+simd_length_squared($1.1-$1.0)}/Double(d.count-4)).squareRoot()*180 / .pi
    }
    let before = off(sick),after = off(healed);check(after<before*0.35,"poprawka żyroskopu: \(before)° → \(after)°")
    _ = try await Movie.make(q,fine:true,smooth:smooth)
    print("OK • zły żyroskop poprawiony z obrazu: błąd \(String(format:"%.2f° → %.2f°",before,after))")
    // A good one must not be spoiled by the same repair.
    let good = try await Mend.measure(try await MediaCache.shared.get(u.path),m,from:0,to:3){_ in};check(off(good.on(m,1))<0.12,"dobry żyroskop zepsuty: \(off(good.on(m,1)))°")
    print("OK • dobry żyroskop zostaje dobry, \(String(format:"%.3f°",off(good.on(m,1))))")
}
