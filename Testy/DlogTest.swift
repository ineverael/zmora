import Foundation
import AVFoundation
import simd

// Steps side by side in ten bits, tagged as an ordinary film, as cameras of DJI do.
private func steps(_ u:URL,_ all:[SIMD3<Double>],hlg:Bool = false,eight:Bool = false) async throws->Clip {
    let w = try AVAssetWriter(outputURL:u,fileType:.mov),v = AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:eight ? AVVideoCodecType.h264:AVVideoCodecType.proRes422HQ,AVVideoWidthKey:640,AVVideoHeightKey:360])
    let feed = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:v,sourcePixelBufferAttributes:nil);w.add(v);w.startWriting();w.startSession(atSourceTime:.zero)
    for f in 0..<15 {
        var made:CVPixelBuffer?;CVPixelBufferCreate(nil,640,360,kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange,[kCVPixelBufferIOSurfacePropertiesKey:[:]] as CFDictionary,&made);let b = made!
        for (k,x) in [(kCVImageBufferColorPrimariesKey,hlg ? kCVImageBufferColorPrimaries_ITU_R_2020:kCVImageBufferColorPrimaries_ITU_R_709_2),(kCVImageBufferYCbCrMatrixKey,hlg ? kCVImageBufferYCbCrMatrix_ITU_R_2020:kCVImageBufferYCbCrMatrix_ITU_R_709_2),
                      (kCVImageBufferTransferFunctionKey,hlg ? kCVImageBufferTransferFunction_ITU_R_2100_HLG:kCVImageBufferTransferFunction_ITU_R_709_2)] {CVBufferSetAttachment(b,k,x,.shouldPropagate)}
        CVPixelBufferLockBaseAddress(b,[])
        let Y = CVPixelBufferGetBaseAddressOfPlane(b,0)!.assumingMemoryBound(to:UInt16.self),r = CVPixelBufferGetBytesPerRowOfPlane(b,0)/2
        let C = CVPixelBufferGetBaseAddressOfPlane(b,1)!.assumingMemoryBound(to:UInt16.self),q = CVPixelBufferGetBytesPerRowOfPlane(b,1)/2,kr = hlg ? 0.2627:0.2126,kb = hlg ? 0.0593:0.0722
        for y in 0..<360 {for x in 0..<640 {
            let c = all[x*all.count/640],l:Double = kr*c.x+(1-kr-kb)*c.y+kb*c.z
            Y[y*r+x] = UInt16((64+876*l).rounded())<<6
            if x%2==0 {let cb:Double = (c.z-l)/(2-2*kb),cr:Double = (c.x-l)/(2-2*kr);C[y*q+x] = UInt16((512+896*cb).rounded())<<6;C[y*q+x+1] = UInt16((512+896*cr).rounded())<<6}
        }}
        CVPixelBufferUnlockBaseAddress(b,[]);while !v.isReadyForMoreMediaData {try await Task.sleep(nanoseconds:1_000_000)}
        feed.append(b,withPresentationTime:CMTime(value:Int64(f),timescale:30))
    }
    v.markAsFinished();await w.finishWriting();guard w.status == .completed else {throw w.error ?? Failure.message("Writer")}
    return try await Movie.probe(u)
}
private func numbers(_ u:URL,_ n:Int) async throws->[SIMD3<Double>] {
    let m = try await Media.read(u),r = try AVAssetReader(asset:m.asset),o = AVAssetReaderTrackOutput(track:m.video!,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange])
    r.add(o);r.startReading();guard let s = o.copyNextSampleBuffer(),let b = CMSampleBufferGetImageBuffer(s) else {throw Failure.message("Brak klatki")}
    CVPixelBufferLockBaseAddress(b,.readOnly);defer {CVPixelBufferUnlockBaseAddress(b,.readOnly)}
    let w = CVPixelBufferGetWidth(b),h = CVPixelBufferGetHeight(b),Y = CVPixelBufferGetBaseAddressOfPlane(b,0)!.assumingMemoryBound(to:UInt16.self),a = CVPixelBufferGetBytesPerRowOfPlane(b,0)/2
    let C = CVPixelBufferGetBaseAddressOfPlane(b,1)!.assumingMemoryBound(to:UInt16.self),q = CVPixelBufferGetBytesPerRowOfPlane(b,1)/2,kr = m.hdr ? 0.2627:0.2126,kb = m.hdr ? 0.0593:0.0722
    return (0..<n).map{k in
        let x = (2*k+1)*w/(2*n)/2*2,y = (Double(Y[h/2*a+x]>>6)-64)/876,cb = (Double(C[h/4*q+x]>>6)-512)/896,cr = (Double(C[h/4*q+x+1]>>6)-512)/896
        let R:Double = y+2*(1-kr)*cr,B:Double = y+2*(1-kb)*cb,G:Double = (y-kr*R-kb*B)/(1-kr-kb);return SIMD3(R,G,B)
    }
}
// Adds the atom to the description of the picture in a finished file, byte by byte, the way a phone leaves it.
private func stamped(_ from:URL,_ to:URL,_ word:Data) throws {
    var d = try Data(contentsOf:from);func size(_ p:Int)->Int {d[p..<p+4].reduce(0){$0<<8|Int($1)}}
    func name(_ p:Int)->String {String(decoding:d[p+4..<p+8],as:UTF8.self)}
    // Boxes that hold the description, from the outside in. The film of the test ends with them, so nothing else moves.
    var path:[Int] = [],from = 0,end = d.count
    for want in ["moov","trak","mdia","minf","stbl","stsd"] {
        var p = from;while p<end,name(p) != want {let n = size(p);guard n>=8 else {throw Failure.message("Budowa pliku: "+want)};p += n}
        guard p<end else {throw Failure.message("Brak "+want)};path.append(p);from = p+8;end = p+size(p)
    }
    guard path[0]+size(path[0])==d.count else {throw Failure.message("moov nie na końcu")}
    let entry = path.last!+16,extra = 8+word.count;path.append(entry)
    let at = entry+86,box = Data(withUnsafeBytes(of:UInt32(extra).bigEndian){Array($0)})+Data("logs".utf8)+word
    for p in path {let n = UInt32(size(p)+extra).bigEndian;d.replaceSubrange(p..<p+4,with:withUnsafeBytes(of:n){Array($0)})}
    d.insert(contentsOf:box,at:at);try d.write(to:to)
}
private func far(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->Double {simd_reduce_max(abs(a-b))}
private func table(_ u:URL,_ f:(SIMD3<Double>)->SIMD3<Double>) throws {
    var t = "LUT_3D_SIZE 33\n"
    for b in 0..<33 {for g in 0..<33 {for r in 0..<33 {let v = f(SIMD3(Double(r),Double(g),Double(b))/32);t += "\(v.x) \(v.y) \(v.z)\n"}}}
    try Data(t.utf8).write(to:u)
}
@MainActor private final class Desk:AssistantHost {
    var project:Project,range:Range<Double>?,framesAllowed = false,filtersOnCPU = false,got:Proposal?,luts:LutShelf
    var proposalState:(id:UUID,state:Proposal.State)? {got.map{($0.id,project==$0.base ? .czeka:.niewazna)}}
    init(_ p:Project,_ l:LutShelf){project = p;luts = l}
    func reach() throws->Reach {Reach(project,range)}
    func receive(_ p:Proposal) throws {got = p}
    func log(_ t:String){}
}
@MainActor func testDlog(_ dir:URL) async throws {
    let p = Profile.dLog
    for (code,light) in [(95.0,0.0),(408,0.18),(586,0.9)] {check(same(p.decode(code/1023),light,0.003),"kod \(code): \(p.decode(code/1023))")}
    for v in [0.0,0.002,0.0078,0.00781,0.18,0.9,12,40] {check(same(p.decode(p.encode(v)),v,max(2e-4,v*1e-4)),"tam i z powrotem \(v): \(p.decode(p.encode(v)))")};check(abs(p.decode(0.14)-p.decode(0.140001))<3e-4,"próg krzywej")
    let m = Light.toNarrow*p.toWide,paper = [SIMD3(1.6746,-0.5797,-0.0949),SIMD3(-0.0981,1.3340,-0.2359),SIMD3(-0.0410,-0.2430,1.2840)]
    for (r,row) in paper.enumerated() {for c in 0..<3 {check(same(m[c][r],row[c],0.001),"D-Gamut → Rec.709 [\(r)][\(c)] \(m[c][r])")}};check(far(p.toWide*SIMD3(repeating:0.5),SIMD3(repeating:0.5))<1e-9,"szarość")
    for x in stride(from:0.0,through:1,by:0.01) {for q in [Profile.appleLog,.appleLog2] {check(q.decode(x)==Profile.decode(x) && q.encode(x)==Profile.encode(x),"Apple Log bez zmian")}}
    print("OK • D-Log: kody z dokumentu DJI, macierz, Apple Log bez zmian")

    let scene = [0.0,0.02,0.18,0.45,0.9,4,12,40],film = try await steps(dir.appendingPathComponent("dlog.mov"),scene.map{SIMD3(repeating:p.encode($0))})
    let info = try await MediaCache.shared.get(film.path);check(info.ten && !info.hdr && !info.log,"zwykły opis 10-bitowego pliku")
    var sdr = Delivery(.own);sdr.codec = .hevc;sdr.quality = .top;var hdr = sdr;hdr.hdr = true
    func out(_ x:Project,_ name:String,_ d:Delivery) async throws->[SIMD3<Double>] {let u = dir.appendingPathComponent(name);try await Movie.make(x,fine:true,hdr:d.bright).export(u,protecting:Array(x.paths),as:d);return try await numbers(u,scene.count)}
    var g = Project(clips:[film]);g.clips[0].grade.profile = p
    for (a,v) in zip(try await out(g,"sdr.mov",sdr),scene) {check(far(a,SIMD3(repeating:Light.screen(v)))<0.025,"D-Log \(v): \(a) zamiast \(Light.screen(v))")}
    let bright = try await out(g,"hdr.mov",hdr);for (a,v) in zip(bright,scene) {check(far(a,SIMD3(repeating:Light.glow(v)))<0.03,"D-Log w HDR \(v): \(a) zamiast \(Light.glow(v))")};check(bright[6].x>0.95,"światła D-Log w HDR nieobcięte")
    let live = try Lab.look(try await Movie.make(g),0.2,x:2.5/8);check(abs(live.0-0.42)<0.02,"podgląd \(live)")
    let flat = Grader({var x = Grade();x.profile = p;return x}()),low = Grader({var x = Grade();x.profile = p;x.exposure = -2;return x}()),a = SIMD3(repeating:p.encode(12)),b = SIMD3(repeating:p.encode(40))
    check(flat(b).x-flat(a).x<0.01 && low(b).x-low(a).x>0.05,"ekspozycja -2 przywraca światła: \(low(a).x) \(low(b).x)")
    print("OK • film D-Log: SDR, HDR, podgląd, eksport, powrót świateł")

    // The maker's table: a known, steep change, so another order would give another picture.
    let shelfDir = dir.appendingPathComponent("LUT");try FileManager.default.createDirectory(at:shelfDir,withIntermediateDirectories:true);let raw = dir.appendingPathComponent("maker.cube"),raw2 = dir.appendingPathComponent("look.cube")
    func open(_ c:SIMD3<Double>)->SIMD3<Double> {simd_clamp((c-0.1)*1.6,SIMD3(repeating:0),SIMD3(repeating:1))}
    try table(raw,open);try table(raw2){SIMD3($0.x,$0.y*0.9,$0.z*0.8)};let maker = try Luts.keep(raw,in:shelfDir),look = try Luts.keep(raw2,in:shelfDir)
    var e = Grade();e.inputLut = maker;check(far(Grader(e)(SIMD3(repeating:0.4)),SIMD3(repeating:0.48))<1e-3,"tabela");e.exposure = 0.5;let after = min(1,0.48*pow(2,0.5/2.4)),before = open(SIMD3(repeating:0.4*pow(2,0.5/2.4))).x
    check(same(Grader(e)(SIMD3(repeating:0.4)).x,after,1e-3) && abs(after-before)>0.02,"tabela przed ekspozycją");e.lut = look;let both = Grader(e)(SIMD3(repeating:0.4));check(same(both.z/both.x,0.8,1e-3),"zwykły LUT na końcu")
    let grey = try await steps(dir.appendingPathComponent("m.mov"),(0..<8).map{SIMD3(repeating:0.15+0.07*Double($0))});var t = Project(clips:[grey]);t.clips[0].grade.inputLut = maker
    let plain = try await out(t,"tabela.mov",sdr);for (k,v) in plain.enumerated() {check(abs(v.x-open(SIMD3(repeating:0.15+0.07*Double(k))).x)<0.015,"tabela w filmie \(v)")}
    let wide = try await out(t,"tabelahdr.mov",hdr);for (k,v) in wide.enumerated() {let o = open(SIMD3(repeating:0.15+0.07*Double(k))).x;check(abs(v.x-Light.hlg(o*o*Light.paper))<0.02,"tabela w HDR \(v)")}
    var mask = Mask.fresh(.oval);mask.x = 0;mask.y = 0;mask.width = 0.1;mask.height = 0.1;mask.grade.exposure = 1;t.clips[0].grade.exposure = 0.4;t.clips[0].grade.contrast = 0.2;let one = try await out(t,"bez.mov",sdr);t.clips[0].grade.masks = [mask]
    for (a,b) in zip(one,try await out(t,"z.mov",sdr)) {check(far(a,b)<0.02,"tabela z maską \(a) \(b)")}
    t.clips[0].grade.masks = [];t.clips[0].gradeEnd = t.clips[0].grade;t.clips[0].gradeEnd!.exposure = -1;try t.validate();let mv = try await Movie.make(t),s0 = try Lab.look(mv,0.02,x:4.5/8),s1 = try Lab.look(mv,0.46,x:4.5/8);check(abs(s0.0-one[4].x)<0.03 && s1.0<s0.0-0.1,"tabela i kolor w czasie \(s0) \(s1)")
    var other = t;other.clips[0].gradeEnd!.inputLut = nil;check((try? other.validate())==nil,"tabela wspólna dla obu końców");var two = Grade();two.inputLut = maker;two.profile = p;check(!two.valid,"profil i tabela się wykluczają");var bad = Mask.fresh(.oval);bad.grade.inputLut = maker;check(!bad.valid,"tabela w masce")
    check(t.luts.contains(maker),"używana tabela zostaje");var lost = t;lost.clips[0].grade.inputLut = "/nie/ma-12345678.cube";lost.clips[0].gradeEnd = nil
    do {_ = try await Movie.make(lost);check(false,"brak tabeli przeszedł")} catch {check(error.localizedDescription.contains("ma-12345678.cube"),"komunikat o tabeli: "+error.localizedDescription)}
    print("OK • tabela od producenta: kolejność, HDR, maska, czas, LUT, brak pliku")

    // The hint, and one choice for a whole film.
    let vivid:[SIMD3<Double>] = [SIMD3(repeating:0.01),SIMD3(0.8,0.2,0.1),SIMD3(0.1,0.5,0.2),SIMD3(0.2,0.3,0.8),SIMD3(repeating:0.5),SIMD3(repeating:0.97)]
    let normal = try await steps(dir.appendingPathComponent("zwykly.mov"),vivid),glow = try await steps(dir.appendingPathComponent("hlg.mov"),(0..<6).map{SIMD3(repeating:0.2+0.08*Double($0))},hlg:true),small = try await steps(dir.appendingPathComponent("osiem.mov"),(0..<6).map{SIMD3(repeating:0.2+0.08*Double($0))},eight:true)
    let g1 = await Flat.looks(grey.path),g2 = await Flat.looks(normal.path),g3 = await Flat.looks(glow.path),g4 = await Flat.looks(small.path);check(g1 && !g2 && !g3 && !g4,"wygląda na LOG \(g1) \(g2) \(g3) \(g4)")
    var many = Project(clips:[grey,{var c = grey;c.id = UUID();c.grade.contrast = 0.3;return c}(),normal]);check(many.read(e){$0.path==grey.path}==2 && many.clips[1].grade.contrast==0.3 && many.clips[1].grade.inputLut==maker && many.clips[1].grade.exposure==0 && many.clips[2].grade==Grade(),"profil dla całego filmu")
    // The kind written in the file by Apple.
    let atoms = kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms as String,word = Data("com.apple.rec2020.apple-log".utf8)
    for good in [word as Any,[word] as Any,(word+Data([0])) as Any] {let k = Media.kind([atoms:["logs":good]]);check(k.stated && k.profile == .appleLog,"rodzaj z pliku")}
    for odd in [Data(),Data("com.apple.rec2020.apple-log-9".utf8),Data(repeating:0xFF,count:100_000),word+Data(repeating:0,count:5000)] as [Any]+["tekst",7,[Data]()] {let k = Media.kind([atoms:["logs":odd]]);check(k.stated && k.profile==nil,"nieznany rodzaj \(k)")}
    let none = Media.kind([atoms:["hvcC":word]]),empty = Media.kind([:]),usual = try await Media.read(URL(fileURLWithPath:normal.path)),lit = try await Media.read(URL(fileURLWithPath:glow.path));check(!none.stated && !empty.stated && !usual.stated && !usual.log && !lit.stated && !lit.log,"bez zapisu o LOG")
    // A finished file with the atom, as a phone writes it.
    let phone = dir.appendingPathComponent("telefon.mov");try stamped(URL(fileURLWithPath:grey.path),phone,word);let seen = try await Media.read(phone);check(seen.stated && seen.log && seen.recorded == .appleLog,"plik z zapisem o Apple Log \(seen.stated) \(seen.log)")
    let caller = Desk(Project(clips:[try await Movie.probe(phone)]),LutShelf()),answer = String(describing:await Assistant(host:caller).call("odczytaj_montaz",[:]));check(answer.contains("log_w_pliku") && answer.contains("apple_log") && !answer.contains("rec2020"),"rodzaj dla asystenta")
    // Files.
    check(g.stamped.version==13 && many.stamped.version==13,"wersja 13");let u = dir.appendingPathComponent("p.lumora");try many.save(u);check(try Project.open(u).clips==many.clips,"zapis i odczyt");var apple = g;apple.clips[0].grade.profile = .appleLog;check(apple.stamped.version==10,"Apple Log ma starą wersję \(apple.stamped.version)")
    let text = String(decoding:try Data(contentsOf:u),as:UTF8.self).replacingOccurrences(of:"\"version\":13",with:"\"version\":99");try Data(text.utf8).write(to:dir.appendingPathComponent("n.lumora"));check((try? Project.open(dir.appendingPathComponent("n.lumora")))==nil,"nowszy format")
    // Assistant.
    var order:[String] = [];let shelf = LutShelf(folder:shelfDir,used:[],known:&order),label = shelf.label(maker)!
    let r1 = try GradeText.read(["profil":"d_log"],over:e,luts:shelf);check(r1.profile==p && r1.inputLut==nil,"profil czyści tabelę");let r2 = try GradeText.read(["lut_wejsciowy":label],over:r1,luts:shelf);check(r2.profile==nil && r2.inputLut.map(LutShelf.tag)==LutShelf.tag(maker),"tabela czyści profil")
    for x in [["profil":"d_log_m"],["lut_wejsciowy":"L99"],["profil":"d_log","lut_wejsciowy":label],["maski":[["typ":"owal","korekcja":["lut_wejsciowy":label]]]]] as [[String:Any]] {check((try? GradeText.read(x,over:Grade(),luts:shelf))==nil,"odmowa \(x)")}
    check(try GradeText.read(["lut_wejsciowy":"brak"],over:r2,luts:shelf).inputLut==nil,"bez tabeli")
    let desk = Desk(many,shelf),told = await Assistant(host:desk).call("odczytaj_montaz",[:]),said = String(describing:told);check(said.contains("wyglada_na_log") && said.contains("lut_wejsciowy") && said.contains("bity") && !said.contains("maker"),"montaż dla asystenta bez nazw plików")
    print("OK • podpowiedź LOG, cały film, zapis, asystent")
}
