import Foundation
import AVFoundation

// White flash with a beep at every whole second: picture and sound must meet after any edit.
private func camera(_ url:URL,_ base:RGB,_ seconds:Int) async throws {
    try await Lab.film(url,times:Lab.even(seconds*30,2000,60000),end:time(Double(seconds)),
                       hz:{t in t.truncatingRemainder(dividingBy:1)<0.1 ? 1000 : 0},
                       color:{$0%30<3 ? (0.95,0.95,0.95) : base})
}
private func flashes(_ m:Movie) async throws->[Double] {
    let r = try AVAssetReader(asset:m.asset)
    let o = AVAssetReaderVideoCompositionOutput(videoTracks:try await m.asset.loadTracks(withMediaType:.video),videoSettings:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA])
    o.videoComposition = m.video;r.add(o)
    guard r.startReading() else {throw r.error ?? Failure.message("Reader")}
    var result:[Double] = [],on = false
    while let b = o.copyNextSampleBuffer() {
        guard let i = CMSampleBufferGetImageBuffer(b) else {continue}
        CVPixelBufferLockBaseAddress(i,.readOnly)
        let p = CVPixelBufferGetBaseAddress(i)!.assumingMemoryBound(to:UInt8.self)+CVPixelBufferGetBytesPerRow(i)*540+960*4
        let white = p[0]>200 && p[1]>200 && p[2]>200
        CVPixelBufferUnlockBaseAddress(i,.readOnly)
        if white && !on {result.append(CMSampleBufferGetPresentationTimeStamp(b).seconds)}
        on = white
    }
    guard r.status == .completed else {throw r.error ?? Failure.message("Reader")}
    return result
}
private func beeps(_ s:[Double])->[Double] {
    var result:[Double] = [],on = false,quiet = 0
    for w in 0..<s.count/88 {
        let loud = s[w*88..<(w+1)*88].contains{abs($0)>2500}
        if loud && !on {result.append(Double(w*88)/44100);on = true}
        quiet = loud ? 0 : quiet+1
        if quiet>15 {on = false}
    }
    return result
}
private func meet(_ m:Movie,_ expected:[Double],_ what:String,slack:Double = 1.0/30) async throws {
    async let f = flashes(m)
    let b = beeps(try await Lab.hear(m)),seen = try await f
    check(seen.count==expected.count && b.count==expected.count,what+": błysków \(seen.count), dźwięków \(b.count), oczekiwano \(expected.count) \(seen) \(b) \(expected)")
    var worst = 0.0
    for (e,(x,y)) in zip(expected,zip(seen,b)) {
        worst = max(worst,abs(x-y))
        check(abs(x-e)<=1.0/30+0.001 && abs(y-e)<=slack+0.003 && abs(x-y)<=slack+0.003,what+" przy \(e): obraz \(x), dźwięk \(y)")
    }
    print("  "+what+": największa różnica obraz–dźwięk "+String(format:"%.0f ms",worst*1000))
}
func testEdit(_ dir:URL) async throws {
    // Pure model first.
    let ramp = Clip(path:"/r.mov",start:10,end:16,speed:1,speedEnd:2)
    check(same(ramp.length,4) && same(ramp.source(at:4),16) && same(ramp.source(at:2),12.5) && same(ramp.moment(of:12.5),2),"krzywa prędkości")
    let l = ramp.part(0,2),r = ramp.part(2,4)
    check(same(l.length,2) && same(r.length,2) && same(l.end,r.start) && same(l.speedEnd,1.5) && same(r.source(at:1),ramp.source(at:3)),"podział krzywej")
    var p = Project()
    let lib = [Clip(path:"/a.mov",start:0,end:20),Clip(path:"/b.mov",start:0,end:20)]
    lib.forEach{p.addSource($0)}
    try p.appendExcerpt(lib[0],from:5,to:10);try p.appendExcerpt(lib[1],from:0,to:4);try p.appendExcerpt(lib[0],from:12,to:15)
    let over = try p.addOverlay(lib[1],from:10,to:12,at:6)
    let music = try p.addMusic(Clip(path:"/m.wav",start:0,end:100),at:1)
    let sound = try p.detachSound(1)
    let start = p
    check(p.landing(0,8)==1 && p.landing(0,11)==2 && p.landing(2,0.5)==0,"miejsce upuszczenia")
    p.move(1,to:0)
    func at(_ id:UUID,_ q:Project)->Double {q.origin(q.layers.first{$0.id==id}!)}
    check(same(at(over,p),1) && same(at(sound,p),0) && same(at(music,p),1),"warstwy idą z ujęciem")
    p = start
    try p.trim(1,.start,by:1)
    check(same(p.clips[1].start,1) && same(p.length,11) && same(at(over,p),5) && same(p.layers.first{$0.id==sound}!.clip.start,1) && same(at(sound,p),5),"skrócenie początku")
    try p.trim(1,.start,by:-9)
    check(p.clips[1].start==0 && same(p.length,12),"wydłużenie do granicy pliku")
    try p.trim(0,.end,by:50);check(p.clips[0].end==20,"koniec źródła")
    try p.trim(0,.end,by:-100);check(p.clips[0].length>0.09 && p.clips[0].length<0.11,"najkrótsze ujęcie")
    p = start;try p.cut(1,7,.split)
    check(p.layers.count==4 && p.layers.filter{$0.clip.path=="/b.mov" && $0.kind == .audio}.map{p.origin($0)}==[5,7],"podział odłączonego dźwięku")
    p = start;p.removeClip(1)
    check(p.layers.count==2 && same(at(over,p),6),"usunięcie ujęcia")
    p = start;try p.setSpeed(1,2,2)
    check(same(p.length,10) && same(p.layers.first{$0.id==sound}!.clip.length,2) && same(at(over,p),6),"prędkość")
    let s = p.scope(5..<6)
    check(s.count==1 && same(s[0].start,0) && same(s[0].end,2),"zakres AI przy zmianie prędkości")
    try p.moveLayer(over,to:9);check(p.layers.first{$0.id==over}!.anchor==p.clips[2].id && same(at(over,p),9),"przeniesienie przebitki")
    let f = dir.appendingPathComponent("w.lumora")
    try p.save(f);let read = try Project.open(f)
    check(read.version==3 && read==p.stamped,"zapis warstw")
    print("OK • przeciąganie, krawędzie, warstwy, prędkość w modelu i zapisie")

    // A minute from three cameras.
    let files = ["k1","k2","k3"].map{dir.appendingPathComponent($0+".mov")}
    async let c1:Void = camera(files[0],(0.5,0.1,0.1),24)
    async let c2:Void = camera(files[1],(0.1,0.4,0.1),24)
    async let c3:Void = camera(files[2],(0.1,0.1,0.5),24)
    _ = try await (c1,c2,c3)
    var q = Project();var cams:[Clip] = []
    for u in files {let c = try await Movie.probe(u);cams.append(c);q.addSource(c)}
    for i in 0..<12 {let a = Double(i/3)*5+0.5;try q.appendExcerpt(cams[i%3],from:a,to:a+5)}
    check(same(q.length,60),"60 s")
    q.move(3,to:0);q.move(7,to:10)
    try q.trim(2,.end,by:-1);try q.trim(4,.start,by:-0.4)
    try q.detachSound(5);q.move(5,to:1)
    try q.setSpeed(3,2,2);try q.setSpeed(6,0.5,0.5)
    let edited = q
    func expect(_ q:Project)->[Double] {
        q.clips.enumerated().flatMap{i,c in (0...24).map(Double.init).filter{$0>=c.start && $0<c.end-0.05}.map{q.offset(i)+c.moment(of:$0)}}
    }
    try await meet(try await Movie.make(q),expect(q),"60 s z trzech kamer")
    var bend = Project();bend.addSource(cams[0]);try bend.appendExcerpt(cams[0],from:0.5,to:12.5)
    try bend.setSpeed(0,0.75,2)
    try await meet(try await Movie.make(bend),expect(bend),"zmienna prędkość")
    check(edited==q,"model bez zmian")

}
func testMix(_ dir:URL) async throws {
    // Pitch, volume, fades, overlay and music.
    let long = dir.appendingPathComponent("ton.mov"),song = dir.appendingPathComponent("muzyka.mov")
    try await Lab.film(long,times:Lab.even(180,2000,60000),end:time(6),hz:{_ in 500},color:{_ in red})
    try await Lab.film(song,times:Lab.even(300,2000,60000),end:time(10),hz:{_ in 1500},color:{_ in blue})
    let tone = try await Movie.probe(long)
    var a = Project();a.addSource(tone);try a.appendExcerpt(tone,from:0,to:6);try a.setSpeed(0,2,2)
    let fast = try await Lab.hear(try await Movie.make(a))
    check(same(Lab.pitch(fast,0.5,2.5),500,20),"wysokość tonu \(Lab.pitch(fast,0.5,2.5))")
    try a.setSpeed(0,1,1);a.clips[0].volume = 0.5;a.clips[0].fadeIn = 1;a.clips[0].fadeOut = 2
    let shaped = try await Lab.hear(try await Movie.make(a)),full = 8000/2.0.squareRoot()
    check(same(Lab.level(shaped,2,3)/full,0.5,0.03) && same(Lab.level(shaped,0.45,0.55)/full,0.25,0.04) && same(Lab.level(shaped,4.95,5.05)/full,0.25,0.04),"głośność i zanikanie")
    a.clips[0].volume = 1.5;a.clips[0].fadeIn = 0;a.clips[0].fadeOut = 0
    check(same(Lab.level(try await Lab.hear(try await Movie.make(a)),2,3)/full,1.5,0.06),"wzmocnienie")
    // Neighbours keep their own volumes: the first must not slide towards the second.
    var pair = Project();pair.addSource(tone);try pair.appendExcerpt(tone,from:0,to:2);try pair.appendExcerpt(tone,from:3,to:5);pair.clips[1].volume = 0.2
    let steps = try await Lab.hear(try await Movie.make(pair)),near = [0.2,1.0,1.8,2.2,3.0].map{Lab.level(steps,$0-0.05,$0+0.05)/full}
    check(zip(near,[1,1,1,0.2,0.2]).allSatisfy{same($0,$1,0.04)},"różna głośność sąsiednich ujęć \(near)")
    a.clips[0].muted = true
    let clipSong = try await Movie.probeSound(song)
    try a.addMusic(clipSong,at:2);try a.addOverlay(try await Movie.probe(song),from:0,to:1,at:3)
    let m = try await Movie.make(a),h = try await Lab.hear(m)
    check(same(m.asset.duration.seconds,6,0.001) && Lab.level(h,0.5,1.9)<50 && same(Lab.pitch(h,2.5,5.5),1500,20),"muzyka od 2 s do końca osi")
    let before = try Lab.look(m,2.9),during = try Lab.look(m,3.5),after = try Lab.look(m,4.1)
    check(before.0>0.6 && during.2>0.6 && after.0>0.6,"przebitka")
    let peaks = try await Waves.shared.peaks(song.path)
    check(peaks.count==501 && same(Double(peaks[200]),0.244,0.03),"fala audio")
    // The meter follows the sound that is really heard, and never shows less.
    let map = [song.path:try await Waves.shared.stereo(song.path),long.path:try await Waves.shared.stereo(long.path)]
    func real(_ s:[Double],_ t:Double)->Double {(s[Int(t*44100)..<Int((t+0.05)*44100)].map{abs($0)}.max() ?? 0)/32768}
    a.clips[0].muted = false;a.clips[0].volume = 0.5;a.clips[0].fadeIn = 1;a.clips[0].fadeOut = 2
    a.layers[0].clip.volume = 0.7
    let loud = try await Lab.hear(try await Movie.make(a))
    for t in [0.3,0.5,1.5,1.9,2.5,3.5,4.5,5.2,5.7] {
        let v = Meter.level(a,t,map),r = real(loud,t)
        check(v.x>=r-0.012 && v.x<=(t>2 ? r*1.4:r)+0.012 && same(v.x,v.y,0.001),"miernik przy \(t): \(v), dźwięk \(r)")
    }
    a.clips[0].muted = true;check(Meter.level(a,1,map) == .zero,"miernik wyciszonego")
    let out = dir.appendingPathComponent("miks.mov")
    try await m.export(out,protecting:Array(a.paths))
    let done = try await Lab.hear(try await Movie.make(Project(clips:[try await Movie.probe(out)])))
    check(Lab.level(done,0.5,1.9)<50 && same(Lab.pitch(done,2.5,5.5),1500,20),"eksport miksu")
    print("OK • wysokość dźwięku, głośność, zanikanie, muzyka, przebitka, miernik, eksport miksu")
}
