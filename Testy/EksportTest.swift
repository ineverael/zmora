import Foundation
import AVFoundation
import CoreImage

private struct Read {
    let codec:String,profile:Int,size:CGSize,tags:[String],bits:Double,length:Double,sound:AudioStreamBasicDescription?
    init(_ u:URL) async throws {
        let m = try await Media.read(u),f = try await m.video!.load(.formatDescriptions)[0],e = CMFormatDescriptionGetExtensions(f) as! [String:Any]
        let k = CMFormatDescriptionGetMediaSubType(f);codec = String(bytes:[UInt8(k>>24&255),UInt8(k>>16&255),UInt8(k>>8&255),UInt8(k&255)],encoding:.ascii)!
        let atoms = e["SampleDescriptionExtensionAtoms"] as! [String:Any],d = (atoms["avcC"] ?? atoms["hvcC"]) as! Data
        profile = Int(d[d.startIndex+1])&(codec=="avc1" ? 255:31)
        size = m.size;tags = ["ColorPrimaries","TransferFunction","YCbCrMatrix"].map{e["CVImageBuffer"+$0] as? String ?? "-"}
        bits = Double(try await m.video!.load(.estimatedDataRate));length = m.asset.duration.seconds
        sound = try await m.audio?.load(.formatDescriptions).first.flatMap{CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee}
    }
}
private func stats(_ v:[Double])->(mean:Double,spread:Double) {
    let n = Double(v.count),mean:Double = v.reduce(0,+)/n
    var sum = 0.0;for x in v {let d:Double = x-mean;sum += d*d}
    return (mean,(sum/n).squareRoot())
}
// Luma of one decoded frame, all bits kept.
private func luma(_ u:URL,_ t:Double,ten:Bool) async throws->[[Int]] {
    let m = try await Media.read(u),r = try AVAssetReader(asset:m.asset)
    let o = AVAssetReaderTrackOutput(track:m.video!,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:ten ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange:kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
    r.timeRange = CMTimeRange(start:time(t),duration:time(0.05));r.add(o);r.startReading()
    guard let s = o.copyNextSampleBuffer(),let b = CMSampleBufferGetImageBuffer(s) else {throw Failure.message("Brak klatki")}
    CVPixelBufferLockBaseAddress(b,.readOnly);defer {CVPixelBufferUnlockBaseAddress(b,.readOnly)}
    let p = CVPixelBufferGetBaseAddressOfPlane(b,0)!,row = CVPixelBufferGetBytesPerRowOfPlane(b,0),w = CVPixelBufferGetWidth(b)
    return (0..<CVPixelBufferGetHeight(b)).map{y in
        let q = p+y*row
        return ten ? (0..<w).map{Int(q.assumingMemoryBound(to:UInt16.self)[$0]>>6)}:(0..<w).map{Int(q.assumingMemoryBound(to:UInt8.self)[$0])}
    }
}
@MainActor func testExport(_ dir:URL) async throws {
    // Settings.
    for f in Format.allCases {
        let i = Delivery(.instagram);check(i.size(f)==f.size && i.rate(f)==18_000_000 && i.ending=="mp4" && i.codec == .h264,"Instagram \(f)")
        check(Delivery(.film).rate(f)>=8_000_000 && min(Delivery(.four).size(f).width,Delivery(.four).size(f).height)==2160,"wielkości \(f)")
    }
    check(Delivery(.four).rate(.wide)>=35_000_000 && Delivery(.film).text(.wide)=="1920 × 1080  •  30 kl./s  •  H.264  •  ok. 20 Mb/s  •  SDR","opis \(Delivery(.film).text(.wide))")
    var tenOnly = Delivery(.own);tenOnly.deep = true;check(!tenOnly.ten,"10 bitów tylko w HEVC")
    let back = try JSONDecoder().decode(Delivery.self,from:JSONEncoder().encode(Delivery(.four)));check(back==Delivery(.four),"zapamiętanie")
    try await testFiles(dir);try await testSafety(dir)
}
@MainActor private func testFiles(_ dir:URL) async throws {
    // Colour, a moving sound and grain, so there is something to encode.
    let u = dir.appendingPathComponent("material.mov"),grey = (0.5,0.5,0.5)
    try await Lab.film(u,times:Lab.even(60,2000,60000),end:time(2),size:(1920,1080),hz:{$0<1 ? 500:1500},color:{_ in grey},pixel:{x,y in x<960 ? (0.6,0.3,0.2):grey})
    var p = Project();p.addSource(try await Movie.probe(u));try p.appendExcerpt(p.library[0],from:0,to:1.5);p.clips[0].grade.grain = 0.5
    let m = try await Movie.make(p),seen = try Lab.look(m,1,x:0.25)
    var hevc = Delivery(.own);hevc.codec = .hevc
    var ten = hevc;ten.deep = true
    var spread:[Double] = []
    for (name,d,codec,profile) in [("film.mov",Delivery(.film),"avc1",100),("rolka.mp4",Delivery(.instagram),"avc1",100),("hevc.mov",hevc,"hvc1",1),("dziesiec.mov",ten,"hvc1",2),("cztery.mov",Delivery(.four),"hvc1",1)] {
        let o = dir.appendingPathComponent(name),began = Date();var last = 0.0
        try await m.export(o,protecting:Array(p.paths),as:d,progress:{last = max(last,$0)})
        let took = Date().timeIntervalSince(began),r = try await Read(o)
        check(r.codec==codec && r.profile==profile && r.size==d.size(.wide),"\(name): \(r.codec) \(r.profile) \(r.size)")
        check(r.tags==Array(repeating:"ITU_R_709_2",count:3) && same(r.length,1.5,0.04) && last==1,"\(name): \(r.tags) \(r.length) \(last)")
        check(r.sound?.mSampleRate==48000 && r.sound?.mChannelsPerFrame==2 && r.sound?.mFormatID==kAudioFormatMPEG4AAC,"\(name): dźwięk")
        check(r.bits<d.rate(.wide)*1.5,"\(name): \(r.bits)")
        // The same picture as in the preview. Grain is averaged away by comparing whole areas.
        let y = try await luma(o,1,ten:d.ten),k = d.ten ? 4.0:1,area = y[(y.count/2)..<(y.count/2+100)].flatMap{$0[($0.count/8)..<($0.count/8+100)]}.map{Double($0)/k}
        let (mean,wide) = stats(area),want = 16+219*0.35656
        check(abs(mean-want)<2.5,"\(name): jasność \(mean) zamiast \(want), podgląd \(seen)")
        spread.append(wide/219)
        // Sound is where it was.
        let q = try await Movie.make(Project(clips:[try await Movie.probe(o)])),s = try await Lab.hear(q)
        check(same(Lab.pitch(s,0.2,0.9),500,15) && same(Lab.pitch(s,1.05,1.4),1500,40),"\(name): dźwięk \(Lab.pitch(s,0.2,0.9)) \(Lab.pitch(s,1.05,1.4))")
        print("OK • \(name): \(d.text(.wide)), zapis \(String(format:"%.1f",took)) s za 1,5 s filmu, \(Int(r.bits/1_000_000)) Mb/s, "+(d.hardware(.wide) ? "koder sprzętowy":"koder programowy"))
    }
    // How much of the preview's grain is left.
    let i = AVAssetImageGenerator(asset:m.asset);i.videoComposition = m.video;i.requestedTimeToleranceBefore = .zero;i.requestedTimeToleranceAfter = .zero
    let live = CIImage(cgImage:try i.copyCGImage(at:time(1),actualTime:nil),options:[.colorSpace:NSNull()]);var px = [UInt8](repeating:0,count:40000)
    Renderer.gpu.render(live,toBitmap:&px,rowBytes:400,bounds:CGRect(x:240,y:440,width:100,height:100),format:.RGBA8,colorSpace:nil)
    var l:[Double] = []
    for k in 0..<10000 {let r:Double = 0.2126*Double(px[k*4]),g:Double = 0.7152*Double(px[k*4+1]),b:Double = 0.0722*Double(px[k*4+2]);l.append(r+g+b)}
    let full = stats(l).spread/255
    print("Ziarno w pliku względem podglądu:",spread.map{String(format:"%.0f%%",$0/full*100)})
    check(spread[0]>full*0.6,"ziarno \(spread) z \(full)")
    // 10 bits have finer steps than 8: a vignette over flat grey.
    var g = p;g.clips[0].grade = Grade();g.clips[0].grade.vignette = 0.5
    let shade = try await Movie.make(g);var steps:[Int] = []
    for d in [hevc,ten] {
        let o = dir.appendingPathComponent("winieta\(d.ten).mov");try await shade.export(o,protecting:[],as:d)
        steps.append(Set(try await luma(o,0.5,ten:d.ten)[540][1100..<1900]).count)
    }
    check(steps[1]>steps[0]*2,"stopnie jasności \(steps)")
    print("OK • 10 bitów: \(steps[1]) stopni jasności zamiast \(steps[0])")
    // 4K keeps the proportions of the split line.
    var s = Project();s.addSource(p.library[0]);try s.appendExcerpt(p.library[0],from:0,to:0.4);try s.split([(p.library[0],0,0.4),(p.library[0],0,0.4)],.rows2,over:0);s.setLine(s.layers[0].id,8,true)
    let o = dir.appendingPathComponent("linia.mov");try await (try await Movie.make(s)).export(o,protecting:[],as:Delivery(.four))
    let column = try await luma(o,0.2,ten:false).map{$0[3000]},white = column.indices.filter{column[$0]>200}
    check(white.count>=14 && white.count<=18 && abs(white[white.count/2]-1080)<=3,"linia w 4K \(white)")
    print("OK • 4K: linia podziału ma dwa razy więcej pikseli")
}
@MainActor private func testSafety(_ dir:URL) async throws {
    let files = FileManager.default,u = dir.appendingPathComponent("dlugi.mov"),o = dir.appendingPathComponent("cel.mov")
    try await Lab.film(u,times:Lab.even(180,2000,60000),end:time(6),hz:{_ in 440},color:{_ in (0.4,0.5,0.6)})
    var p = Project();p.addSource(try await Movie.probe(u));try p.appendExcerpt(p.library[0],from:0,to:6)
    let m = try await Movie.make(p)
    // A break keeps the previous file and leaves nothing new.
    try Data("poprzedni".utf8).write(to:o)
    for target in [o,dir.appendingPathComponent("nowy.mov")] {
        var job:Task<Void,Error>?
        let box = Gate()
        job = Task {try await m.export(target,protecting:[u.path],as:Delivery(.four),progress:{if $0>0.05 {box.paused = true}})}
        while !box.paused {try await Task.sleep(nanoseconds:5_000_000)}
        job!.cancel()
        do {try await job!.value;check(false,"przerwanie")} catch {check(error is CancellationError,"przerwanie: \(error)")}
    }
    check(try String(contentsOf:o)=="poprzedni" && !files.fileExists(atPath:dir.appendingPathComponent("nowy.mov").path),"po przerwaniu")
    check(await fails{try await m.export(o,protecting:[u.path],free:{_ in 1_000_000})},"brak miejsca");check(try String(contentsOf:o)=="poprzedni","brak miejsca psuje plik")
    check(await fails{try await m.export(dir.appendingPathComponent("a.avi"),protecting:[])},"złe rozszerzenie")
    let own = dir.appendingPathComponent("dlugi.mp4");try files.createSymbolicLink(at:own,withDestinationURL:u);check(await fails{try await m.export(own,protecting:[u.path])},"oryginał przez dowiązanie")
    // Photos: a refusal leaves the file and says why.
    let good = await Delivery.hand(o,{_ in}),bad = await Delivery.hand(o,{_ in throw Failure.message("Brak zgody.")}),none = await Delivery.hand(o,nil)
    check(good.problem==nil && good.note.contains("Zdjęć") && bad.problem?.contains("Brak zgody.")==true && files.fileExists(atPath:o.path) && none.note=="Wyeksportowano cel.mov","Zdjęcia")
    // A film without any sound.
    p.clips[0].muted = true;try await (try await Movie.make(p)).export(o,protecting:[]);check(try await Media.read(o).audio==nil,"bez dźwięku")
    print("OK • przerwanie i brak miejsca zachowują poprzedni plik, oryginał chroniony, odmowa Zdjęć zostawia film")
}
