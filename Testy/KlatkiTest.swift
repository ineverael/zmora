import Foundation
import AVFoundation

// Mean brightness 0...1 of every frame of a file, in order, with its time.
func greys(_ u:URL,ten:Bool = false) async throws->[(t:Double,v:Double)] {
    let m = try await Media.read(u),r = try AVAssetReader(asset:m.asset)
    let o = AVAssetReaderTrackOutput(track:m.video!,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange])
    r.add(o);r.startReading();var all:[(t:Double,v:Double)] = []
    while let s = o.copyNextSampleBuffer() {
        guard let b = CMSampleBufferGetImageBuffer(s) else {continue}
        CVPixelBufferLockBaseAddress(b,.readOnly);defer {CVPixelBufferUnlockBaseAddress(b,.readOnly)}
        let p = CVPixelBufferGetBaseAddressOfPlane(b,0)!.assumingMemoryBound(to:UInt16.self),row = CVPixelBufferGetBytesPerRowOfPlane(b,0)/2,w = CVPixelBufferGetWidth(b),h = CVPixelBufferGetHeight(b)
        var sum = 0.0,n = 0.0
        for y in stride(from:h/4,to:h*3/4,by:16) {for x in stride(from:w/4,to:w*3/4,by:16) {sum += Double(p[y*row+x]>>6);n += 1}}
        all.append((CMSampleBufferGetPresentationTimeStamp(s).seconds,(sum/n-64)/876))
    }
    return all
}
@MainActor func testRates(_ dir:URL) async throws {
    let u = dir.appendingPathComponent("szescdziesiat.mov")
    func grey(_ i:Int)->Double {0.15+0.1*Double(i*3%8)}
    try await Lab.film(u,times:Lab.even(120,1000,60000),end:time(2),hz:{$0<1 ? 500:1500},color:{let g = grey($0);return (g,g,g)})
    var p = Project(clips:[try await Movie.probe(u)]);p.fps = 60
    let m = try await Movie.make(p),o = dir.appendingPathComponent("o60.mov");var d = Delivery(.own);d.codec = .hevc;d.quality = .top
    try await m.export(o,protecting:[u.path],as:d)
    let all = try await greys(o)
    check(all.count==120 && same(all[1].t-all[0].t,1.0/60,0.0005),"klatek \(all.count)")
    for (i,x) in all.enumerated() {check(abs(x.v-grey(i))<0.02,"klatka \(i): \(x.v) zamiast \(grey(i))")}
    let s = try await Lab.hear(try await Movie.make(Project(clips:[try await Movie.probe(o)])));check(same(Lab.pitch(s,0.2,0.9),500,15) && same(Lab.pitch(s,1.1,1.8),1500,40),"dźwięk w 60 kl./s")
    p.fps = 30;let o3 = dir.appendingPathComponent("o30.mov");try await Movie.make(p).export(o3,protecting:[u.path])
    let half = try await greys(o3);check(half.count==60 && half.enumerated().allSatisfy{abs($1.v-grey($0*2))<0.02},"30 kl./s: \(half.count)")
    print("OK • 60 kl./s: 120 różnych klatek z 2 s, na swoich miejscach, dźwięk zgodny, w 30 kl./s co druga")

    // Everything that counts frames, together.
    var q = p;q.fps = 60;try q.cut(0,1,.split);q.clips[1].join = Join(kind:.dissolve,length:0.4);q.clips[1].speed = 2;q.clips[1].speedEnd = 2;q.clips[1].blend = 1
    q.titles = [Title(text:"Test",pin:Pin(clip:q.clips[0].id,src:0.2),length:0.5)]
    let mixed = dir.appendingPathComponent("razem.mov");try await Movie.make(q,fine:true).export(mixed,protecting:[u.path])
    let r = try await greys(mixed);check(r.count==90 && r.allSatisfy{$0.v>0.1},"przenikanie, smuga i napis w 60: \(r.count)")
    check(Clip.samples(0.5,speed:4,fps:60,out:60)==2 && Clip.samples(1,speed:1,fps:60,out:60)==1,"smuga w 60")
    print("OK • przenikanie, prędkość, smuga i napis w 60 kl./s")

    let file = dir.appendingPathComponent("f.lumora");p.fps = 60;try p.save(file);check(try Project.open(file).fps==60 && Project.open(file).version==10,"zapis 60")
    p.fps = 30;try p.save(file);var text = String(decoding:try Data(contentsOf:file),as:UTF8.self);check(try Project.open(file).version<10,"30 bez nowej wersji")
    text = text.replacingOccurrences(of:"\"fps\":30,?",with:"",options:.regularExpression).replacingOccurrences(of:",}",with:"}");try Data(text.utf8).write(to:file);check(try !text.contains("fps") && Project.open(file).fps==30,"projekt z 1.0")
    var wrong = p;wrong.fps = 50;check(await fails{try wrong.validate()},"50 kl./s");wrong.fps = 60;check(!wrong.sameCuts(p),"zmiana klatek buduje film od nowa")
    // Bit rates.
    let i = Delivery(.instagram);check(i.rate(.tall,fps:60)==24_000_000 && Delivery(.film).rate(.wide,fps:60)==30_000_000,"przepływność w 60")
    var last = 0.0;for x in Delivery.Quality.allCases {var d = Delivery(.own);d.codec = .hevc;d.large = true;d.quality = x;check(d.rate(.wide,fps:60)>last && d.rate(.wide,fps:60)<=160_000_000,"jakość \(x)");last = d.rate(.wide,fps:60)}
    let old = #"{"preset":"own","large":true,"codec":"hevc","quality":"high","deep":true}"#,kept = try JSONDecoder().decode(Delivery.self,from:Data(old.utf8));check(kept.large && !kept.hdr && kept.quality == .high,"ustawienia eksportu z 1.0")
    check(Delivery(.film).text(.wide,fps:60)=="1920 × 1080  •  60 kl./s  •  H.264  •  ok. 30 Mb/s  •  SDR","opis \(Delivery(.film).text(.wide,fps:60))")
    print("OK • zapis projektu, starsze projekty i ustawienia, poziomy jakości")
}
