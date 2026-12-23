import Foundation
import AVFoundation
import simd

// Grey or coloured steps side by side, written as they are, in ten bits. Without a curve they look like a log recording.
private func steps(_ u:URL,_ all:[SIMD3<Double>],log:Bool) async throws->Clip {
    let w = try AVAssetWriter(outputURL:u,fileType:.mov),v = AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:AVVideoCodecType.proRes422HQ,AVVideoWidthKey:640,AVVideoHeightKey:360])
    let feed = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:v,sourcePixelBufferAttributes:nil);w.add(v);w.startWriting();w.startSession(atSourceTime:.zero)
    for f in 0..<15 {
        var made:CVPixelBuffer?;CVPixelBufferCreate(nil,640,360,kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange,[kCVPixelBufferIOSurfacePropertiesKey:[:]] as CFDictionary,&made);let b = made!
        CVBufferSetAttachment(b,kCVImageBufferColorPrimariesKey,kCVImageBufferColorPrimaries_ITU_R_2020,.shouldPropagate);CVBufferSetAttachment(b,kCVImageBufferYCbCrMatrixKey,kCVImageBufferYCbCrMatrix_ITU_R_2020,.shouldPropagate)
        if !log {CVBufferSetAttachment(b,kCVImageBufferTransferFunctionKey,kCVImageBufferTransferFunction_ITU_R_2100_HLG,.shouldPropagate)}
        CVPixelBufferLockBaseAddress(b,[])
        let Y = CVPixelBufferGetBaseAddressOfPlane(b,0)!.assumingMemoryBound(to:UInt16.self),r = CVPixelBufferGetBytesPerRowOfPlane(b,0)/2,C = CVPixelBufferGetBaseAddressOfPlane(b,1)!.assumingMemoryBound(to:UInt16.self),q = CVPixelBufferGetBytesPerRowOfPlane(b,1)/2
        for y in 0..<360 {for x in 0..<640 {
            let c = all[x*all.count/640],l:Double = 0.2627*c.x+0.678*c.y+0.0593*c.z
            Y[y*r+x] = UInt16(64+876*l)<<6
            if x%2==0 {let cb:Double = (c.z-l)/1.8814,cr:Double = (c.x-l)/1.4746;C[y*q+x] = UInt16(512+896*cb)<<6;C[y*q+x+1] = UInt16(512+896*cr)<<6}
        }}
        CVPixelBufferUnlockBaseAddress(b,[]);while !v.isReadyForMoreMediaData {try await Task.sleep(nanoseconds:1_000_000)}
        feed.append(b,withPresentationTime:CMTime(value:Int64(f),timescale:30))
    }
    v.markAsFinished();await w.finishWriting();guard w.status == .completed else {throw w.error ?? Failure.message("Writer")}
    return try await Movie.probe(u)
}
// Real numbers of a finished file, R'G'B' 0...1.
private func numbers(_ u:URL,_ n:Int) async throws->[SIMD3<Double>] {
    let m = try await Media.read(u),r = try AVAssetReader(asset:m.asset),o = AVAssetReaderTrackOutput(track:m.video!,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange])
    r.add(o);r.startReading();guard let s = o.copyNextSampleBuffer(),let b = CMSampleBufferGetImageBuffer(s) else {throw Failure.message("Brak klatki")}
    CVPixelBufferLockBaseAddress(b,.readOnly);defer {CVPixelBufferUnlockBaseAddress(b,.readOnly)}
    let w = CVPixelBufferGetWidth(b),h = CVPixelBufferGetHeight(b),Y = CVPixelBufferGetBaseAddressOfPlane(b,0)!.assumingMemoryBound(to:UInt16.self),a = CVPixelBufferGetBytesPerRowOfPlane(b,0)/2,C = CVPixelBufferGetBaseAddressOfPlane(b,1)!.assumingMemoryBound(to:UInt16.self),q = CVPixelBufferGetBytesPerRowOfPlane(b,1)/2
    let kr = m.hdr ? 0.2627:0.2126,kb = m.hdr ? 0.0593:0.0722
    return (0..<n).map{k in
        let x = (2*k+1)*w/(2*n)/2*2,y = (Double(Y[h/2*a+x]>>6)-64)/876,cb = (Double(C[h/4*q+x]>>6)-512)/896,cr = (Double(C[h/4*q+x+1]>>6)-512)/896
        let R:Double = y+2*(1-kr)*cr,B:Double = y+2*(1-kb)*cb,G:Double = (y-kr*R-kb*B)/(1-kr-kb);return SIMD3(R,G,B)
    }
}
private func near(_ a:SIMD3<Double>,_ b:SIMD3<Double>,_ e:Double)->Bool {simd_reduce_max(abs(a-b))<e}
@MainActor func testHDR(_ dir:URL) async throws {
    // Published values of Apple Log and of the colours.
    check(same(Profile.decode(0.48827245852686763),0.18,1e-7) && same(Profile.encode(0.18),0.48827245852686763,1e-7) && same(Profile.decode(Profile.encode(0.004)),0.004,1e-9),"krzywa Apple Log")
    let grey = SIMD3(repeating:0.5);check(near(Profile.appleLog2.toWide*grey,grey,1e-9) && near(Light.toNarrow*grey,grey,1e-9),"szarość w macierzach")
    let r2 = Light.toNarrow*SIMD3(1.0,0,0);check(near(r2,SIMD3(1.6605,-0.1246,-0.0182),0.0005),"Rec.2020 → Rec.709 \(r2)")
    for v in [0.02,0.18,0.9,4] {check(same(Light.scene(Light.screen(v)),v,1e-6*max(1,v)) && same(Light.unglow(Light.glow(v)),v,1e-6*max(1,v)),"odwrotność \(v)")}
    print("OK • Apple Log i Apple Log 2: wartości zgodne z opublikowanymi")

    var d = Delivery(.own);d.codec = .hevc;d.hdr = true;d.quality = .top
    let colours:[SIMD3<Double>] = [SIMD3(repeating:0.1),SIMD3(repeating:0.38),SIMD3(repeating:0.75),SIMD3(repeating:0.95),SIMD3(0.7,0.3,0.25),SIMD3(0.3,0.7,0.35),SIMD3(0.25,0.3,0.7),SIMD3(0.6,0.5,0.4)]
    let h = try await steps(dir.appendingPathComponent("hlg.mov"),colours,log:false);var p = Project(clips:[h]);func out(_ p:Project,_ name:String,_ d:Delivery) async throws->[SIMD3<Double>] {
        let u = dir.appendingPathComponent(name);try await Movie.make(p,fine:true,hdr:d.bright).export(u,protecting:Array(p.paths),as:d);return try await numbers(u,colours.count)
    }
    let clean = try await out(p,"hdr.mov",d);for (a,b) in zip(clean,colours) {check(near(a,b,0.015),"HDR bez zmian: \(a) zamiast \(b)")}
    let info = CMFormatDescriptionGetExtensions(try await Media.read(dir.appendingPathComponent("hdr.mov")).video!.load(.formatDescriptions)[0]) as! [String:Any]
    check(info["CVImageBufferTransferFunction"] as? String=="ITU_R_2100_HLG" && info["CVImageBufferColorPrimaries"] as? String=="ITU_R_2020" && info["CVImageBufferYCbCrMatrix"] as? String=="ITU_R_2020" && d.text(.wide).hasSuffix("HDR (HLG)"),"znaczniki \(info)")
    // A tiny correction changes the picture only a tiny bit, also in highlights and strong colours.
    p.clips[0].grade.contrast = 0.004;let nearly = try await out(p,"prawie.mov",d);for (a,b) in zip(nearly,colours) {check(near(a,b,0.03),"mała korekcja: \(a) zamiast \(b)")}
    p.clips[0].grade = Grade();p.clips[0].grade.saturation = -1;let mono = try await out(p,"szary.mov",d);for a in mono[0..<4]+mono[7...] {check(abs(a.x-a.z)<0.03,"bez nasycenia \(a)")};check(mono[3].x>0.85,"światła \(mono[3])")
    p.clips[0].grade = Grade();p.clips[0].grade.exposure = -1;let dim = try await out(p,"ciemniej.mov",d);check(dim[1].x<0.36 && dim[2].x<0.68 && dim[3].x>dim[2].x+0.05,"ciemniej \(dim[1...3])")
    print("OK • eksport HDR: nagranie bez zmian, małe i duże korekcje, jasne miejsca zostają")

    // Ordinary film, title and lines in an HDR film: white stays ordinary white.
    let s = dir.appendingPathComponent("sdr.mov");try await Lab.film(s,times:Lab.even(15,2000,60000),end:time(0.5),size:(640,360),color:{_ in red}){x,_ in let g = Double(x*8/640)/7;return (g,g,g)}
    var q = Project(clips:[try await Movie.probe(s)]);let white = try await out(q,"bialy.mov",d);check(abs(white[7].x-0.75)<0.015 && white[0].x<0.01,"biel w HDR \(white[7])")
    q.clips[0].grade.contrast = 0.004;let same2 = try await out(q,"bialy2.mov",d);for (a,b) in zip(same2,white) {check(near(a,b,0.02),"korekcja SDR w HDR \(a) \(b)")}
    var plain = d;plain.hdr = false;check(await fails{try await Movie.make(q,hdr:true).export(dir.appendingPathComponent("x.mov"),protecting:[],as:plain)},"HDR w pliku SDR")
    var i = d;i.preset = .instagram;check(!i.bright,"Instagram bez HDR");i = d;i.codec = .h264;check(!i.bright && !i.ten,"H.264 bez HDR")
    print("OK • zwykłe filmy w HDR: biel na 75%, odmowa złego połączenia")

    // Log recording: shadows, grey, white and light above white.
    let scene = [0.02,0.09,0.18,0.45,0.9,2,5,10],l = try await steps(dir.appendingPathComponent("log.mov"),scene.map{SIMD3(repeating:Profile.encode($0))},log:true)
    let m = try await MediaCache.shared.get(l.path);check(m.log && !m.hdr && !m.tagged && m.ten,"rozpoznanie log");check(!(try await MediaCache.shared.get(s.path)).log,"zwykły film to nie log")
    var g = Project(clips:[l]);g.clips[0].grade.profile = .appleLog;var sdr = Delivery(.own);sdr.codec = .hevc;sdr.quality = .top
    let shown = try await out(g,"log709.mov",sdr);for (a,v) in zip(shown,scene) {check(near(a,SIMD3(repeating:Light.screen(v)),0.02),"Apple Log \(v): \(a.x) zamiast \(Light.screen(v))")}
    let live = try Lab.look(try await Movie.make(g),0.2,x:2.5/8);check(abs(live.0-0.42)<0.02,"podgląd log \(live)")
    let bright = try await out(g,"loghdr.mov",d);for (a,v) in zip(bright,scene) {check(near(a,SIMD3(repeating:Light.glow(v)),0.02),"log w HDR \(v): \(a.x) zamiast \(Light.glow(v))")}
    check(bright[6].x>0.85 && abs(bright[4].x-0.73)<0.03,"światła log \(bright[4]) \(bright[6])")
    // Exposure works on light: one stop is twice as much. With a mask the result is the same outside it.
    g.clips[0].grade.exposure = 1;let up = try await out(g,"log+1.mov",sdr);check(abs(up[1].x-Light.screen(0.18))<0.02 && abs(up[3].x-Light.screen(0.9))<0.02,"ekspozycja log \(up[1]) \(up[3])")
    var mask = Mask.fresh(.oval);mask.x = 0;mask.y = 0;mask.width = 0.1;mask.height = 0.1;mask.grade.exposure = 1;g.clips[0].grade.contrast = 0.2;let one = try await out(g,"bezmaski.mov",sdr);g.clips[0].grade.masks = [mask];let two = try await out(g,"zmaska.mov",sdr)
    for (a,b) in zip(one,two) {check(near(a,b,0.02),"log z maską \(a) \(b)")}
    let hm = try await out(g,"zmaskahdr.mov",d);check(hm[6].x>hm[4].x+0.05,"log z maską w HDR");check(g.stamped.version==10,"format z profilem")
    var end = g.clips[0].grade;end.profile = nil;g.clips[0].gradeEnd = end;check(await fails{try g.validate()},"różny profil na końcach")
    print("OK • Apple Log na zwykły ekran i do HDR, ekspozycja na świetle, maski, rozpoznanie nagrania")
    let back = try GradeText.read(["profil":"apple_log_2"],over:Grade());check(back.profile == .appleLog2 && GradeText.write(back)["profil"] as? String=="apple_log_2","profil u asystenta");check(await fails{_ = try GradeText.read(["profil":"slog"],over:Grade())},"obcy profil")
    print("OK • profil u asystenta")
}
