import Foundation
import AVFoundation
import CoreImage

// A forest-like pattern without repetition.
struct Wood {
    static func hash(_ x:Int,_ y:Int)->Double {var n = UInt32(truncatingIfNeeded:x&*374761393&+y&*668265263);n = (n^(n>>13))&*1274126177;return Double((n^(n>>16))&0xffff)/65535}
    static func soft(_ x:Double,_ y:Double)->Double {
        let i = Int(floor(x)),j = Int(floor(y)),u:Double = x-Double(i),v:Double = y-Double(j),a:Double = u*u*(3-2*u),b:Double = v*v*(3-2*v)
        let p:Double = hash(i,j)*(1-a)+hash(i+1,j)*a,q:Double = hash(i,j+1)*(1-a)+hash(i+1,j+1)*a
        return p*(1-b)+q*b
    }
    static func at(_ x:Double,_ y:Double)->Double {let a:Double = 0.55*soft(x/22,y/22),b:Double = 0.45*soft(x/8,y/8);return 0.1+0.8*(a+b)}
}
// Luma of a small file or of one frame of a montage.
func picture(_ m:Movie,_ t:Double,_ w:Int = 480,_ h:Int = 270) throws->[Double] {
    let g = AVAssetImageGenerator(asset:m.asset);g.videoComposition = m.video;g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
    let i = CIImage(cgImage:try g.copyCGImage(at:time(t),actualTime:nil),options:[.colorSpace:NSNull()]);var p = [UInt8](repeating:0,count:w*h*4)
    Renderer.software.render(i.transformed(by:CGAffineTransform(scaleX:Double(w)/i.extent.width,y:Double(h)/i.extent.height)),toBitmap:&p,rowBytes:w*4,bounds:CGRect(x:0,y:0,width:w,height:h),format:.RGBA8,colorSpace:nil)
    return (0..<w*h).map{Double(p[$0*4+1])/255}
}
func apart(_ a:[Double],_ b:[Double])->Double {var s = 0.0;for (x,y) in zip(a,b) {s += (x-y)*(x-y)};return 10*log10(1/max(1e-9,s/Double(a.count)))}
@MainActor func testSmooth(_ dir:URL) async throws {
    check(Between.shared.ready,"programy karty graficznej")
    // 30 frames a second, the picture runs 9 pixels a frame. The same film with 60 real frames is the truth.
    func film(_ name:String,_ fps:Int) async throws->Clip {
        let u = dir.appendingPathComponent(name),w = try AVAssetWriter(outputURL:u,fileType:.mov)
        let v = AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:640,AVVideoHeightKey:360,AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:20_000_000],
            AVVideoColorPropertiesKey:[AVVideoColorPrimariesKey:AVVideoColorPrimaries_ITU_R_709_2,AVVideoTransferFunctionKey:AVVideoTransferFunction_ITU_R_709_2,AVVideoYCbCrMatrixKey:AVVideoYCbCrMatrix_ITU_R_709_2]])
        let feed = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:v,sourcePixelBufferAttributes:nil);v.mediaTimeScale = 60000;w.add(v);w.startWriting();w.startSession(atSourceTime:.zero)
        for i in 0..<fps*3/2 {
            var made:CVPixelBuffer?;CVPixelBufferCreate(nil,640,360,kCVPixelFormatType_32BGRA,[kCVPixelBufferIOSurfacePropertiesKey:[:]] as CFDictionary,&made);let b = made!
            CVPixelBufferLockBaseAddress(b,[]);let p = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to:UInt8.self),row = CVPixelBufferGetBytesPerRow(b),t = Double(i)/Double(fps)
            for y in 0..<360 {for x in 0..<640 {
                // The second half is another place, so there is a cut inside the recording.
                let far:Double = t<0.99 ? 0:5000,g = UInt8(255*Wood.at(Double(x)+270*t+far,Double(y)+60*t)),o = y*row+x*4;p[o] = g;p[o+1] = g;p[o+2] = g;p[o+3] = 255
            }}
            CVPixelBufferUnlockBaseAddress(b,[]);while !v.isReadyForMoreMediaData {try await Task.sleep(nanoseconds:1_000_000)}
            feed.append(b,withPresentationTime:CMTime(value:Int64(i*60000/fps),timescale:60000))
        }
        v.markAsFinished();w.endSession(atSourceTime:time(1.5));await w.finishWriting();return try await Movie.probe(u)
    }
    let c = try await film("las30.mov",30),truth = try await film("las60.mov",60),store = SmoothStore(folder:dir.appendingPathComponent("plynne"))
    var p = Project(clips:[c]);p.clips[0].start = 0.2;p.clips[0].end = 1.3;p.clips[0].speed = 0.5;p.clips[0].speedEnd = 0.5
    func rubbish()->Bool {((try? FileManager.default.contentsOfDirectory(atPath:store.folder.path)) ?? []).contains{$0.hasPrefix("niepelne")}}
    check(await p.smoothNeeds().isEmpty,"bez włączenia nic");p.clips[0].smooth = true
    let needs = await p.smoothNeeds();check(needs.count==1 && needs[0].times==2,"potrzeba \(needs)")
    check(await fails{_ = try await Movie.make(p,fine:true,smooth:store)},"eksport bez przeliczenia")
    let plain = try await Movie.make(p,smooth:store);var last = 0.0
    let u = try await SmoothMaker.make(needs[0],in:store,progress:{last = max(last,$0)}),again = try await SmoothMaker.make(needs[0],in:store)
    check(u==again && last==1 && !rubbish(),"jeden plik")
    let soft = try await Movie.make(p,fine:true,smooth:store)
    var t2 = p;t2.clips[0].path = truth.path;t2.clips[0].smooth = false;let real = try await Movie.make(t2)
    var worst = 99.0,repeated = 0.0,n = 0.0
    // Every second frame of the slowed film is a made one.
    for k in stride(from:5,to:41,by:4) {
        let t = Double(k)/30+0.001,r = try picture(real,t),a = apart(try picture(soft,t),r),b = apart(try picture(plain,t),r)
        worst = min(worst,a);repeated += b;n += 1
    }
    check(worst>28 && worst>repeated/n+8,"dorobione klatki \(worst) dB, powtórzone \(repeated/n) dB")
    print("OK • dorobione klatki: najgorsza \(String(format:"%.1f",worst)) dB od prawdy, powtórzone \(String(format:"%.1f",repeated/n)) dB")
    // Across a cut in the recording there is one of the two places, not a mixture.
    let edge = (0.99-0.2)*2;for k in -2...2 {
        let t = edge+Double(k)/30,x = try picture(soft,t),a = try picture(real,t-0.09),b = try picture(real,t+0.09)
        _ = a;_ = b;let spread = x.map{abs($0-0.5)}.reduce(0,+)/Double(x.count),still = try picture(real,0.3).map{abs($0-0.5)}.reduce(0,+)/Double(x.count)
        check(spread>still*0.8,"mieszanka na cięciu \(k): \(spread) \(still)")
    }
    // Trims inside, a split and a gentler speed use the same file. A longer one does not.
    var q = p;try q.cut(0,0.8,.split);q.clips[1].speed = 0.7;q.clips[1].speedEnd = 1;for x in await q.smoothNeeds() {check(store.find(x) != nil,"podział i nowa prędkość")}
    q.clips[0].speed = 0.25;let more = await q.smoothNeeds();check(more.contains{$0.times==4 && store.find($0)==nil},"wolniejsze potrzebuje więcej klatek")
    var fast = p;fast.clips[0].speed = 1;fast.clips[0].speedEnd = 1;check(await fast.smoothNeeds().isEmpty,"zwykła prędkość");fast.fps = 60;check(await fast.smoothNeeds().first?.times==2,"30 w filmie 60")
    // Speed that changes, dissolve, sound length.
    q = p;q.clips[0].speedEnd = 1.5;try q.cut(0,0.7,.split);q.clips[1].join = Join(kind:.dissolve,length:0.3)
    for x in await q.smoothNeeds() {_ = try await SmoothMaker.make(x,in:store)}
    let o = dir.appendingPathComponent("zwolnione.mov");try await Movie.make(q,fine:true,smooth:store).export(o,protecting:[c.path]);let back = try await Movie.probe(o);check(same(back.length,q.length,0.04),"długość \(back.length) \(q.length)")
    print("OK • cięcie w nagraniu bez mieszania, podział i przycięcie bez liczenia od nowa, zmienna prędkość, przenikanie, eksport")
    // HDR recordings stay HDR.
    let h = dir.appendingPathComponent("hlg.mov");try await Lab.film(h,times:Lab.even(30,2000,60000),end:time(1),size:(640,360),hdr:true,color:{_ in (0.6,0.45,0.58)})
    var hp = Project(clips:[try await Movie.probe(h)]);hp.clips[0].speed = 0.5;hp.clips[0].speedEnd = 0.5;hp.clips[0].smooth = true
    let hu = try await SmoothMaker.make(await hp.smoothNeeds()[0],in:store),hm = try await Media.read(hu);check(hm.hdr && hm.ten,"HDR w płynnym zwolnieniu")
    check(try await greys(hu).allSatisfy{abs($0.v-0.6)<0.01},"jasność HDR");let x = try Lab.look(try await Movie.make(hp),0.8),y = try Lab.look(try await Movie.make(hp,smooth:store),0.8)
    check(abs(x.0-y.0)<0.015 && abs(x.1-y.1)<0.015 && abs(x.2-y.2)<0.015,"barwa \(x) \(y)")
    // Breaking leaves nothing behind, a full disk is told in time.
    var slow = p;slow.clips[0].speed = 0.12;slow.clips[0].speedEnd = 0.12;let big = await slow.smoothNeeds()[0],task = Task{try await SmoothMaker.make(big,in:store)}
    try await Task.sleep(nanoseconds:150_000_000);task.cancel();check(await fails{_ = try await task.value},"przerwanie");check(!rubbish() && store.find(big)==nil,"resztki")
    check(await fails{_ = try await SmoothMaker.make(big,in:store,free:{_ in 1000})},"brak miejsca")
    let file = dir.appendingPathComponent("s.lumora");try p.save(file);check(try Project.open(file).clips[0].smooth && Project.open(file).version==10 && !p.calm.clips[0].smooth,"zapis")
    print("OK • HDR zostaje HDR, przerwanie, brak miejsca, zapis")
}
