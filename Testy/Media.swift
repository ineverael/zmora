import Foundation
import AVFoundation

let red:RGB = (0.8,0.1,0.1),green:RGB = (0.1,0.7,0.1),blue:RGB = (0.1,0.1,0.8)

func testMedia(_ dir:URL) async throws {
    // Every rate: red second, then blue second.
    let rates:[(String,[CMTime])] = [
        ("25",Lab.even(50,2400,60000)),("30",Lab.even(60,2000,60000)),("60",Lab.even(120,1000,60000)),("29,97",Lab.even(60,2002,60000)),
        // Phone footage: uneven frame lengths.
        ("VFR",(0..<60).map{(i:Int)->CMTime in
            let shift:[Int64] = [0,400,-300]
            return CMTime(value:Int64(i)*2000+shift[i%3],timescale:60000)
        })]
    for (name,times) in rates {
        let u = dir.appendingPathComponent("fps"+name+".mov")
        try await Lab.film(u,times:times,end:time(2.002),color:{times[$0].seconds<0.995 ? red : blue})
        let c = try await Movie.probe(u)
        var p = Project();p.addSource(c)
        try p.appendExcerpt(c,from:1.2,to:1.8);try p.appendExcerpt(c,from:0.2,to:0.8)
        let m = try await Movie.make(p)
        let a = try Lab.look(m,0.3),b = try Lab.look(m,0.9),edge = try Lab.look(m,0.601)
        check(a.2>0.6 && a.0<0.3 && b.0>0.6 && b.2<0.3 && edge.0>0.6,name+" \(a) \(b)")
        let out = dir.appendingPathComponent("out"+name+".mov")
        try await m.export(out,protecting:[])
        check(same(try await Movie.probe(out).length,1.2,0.034),name+" długość")
    }
    print("OK • 25, 30, 60, 29,97 kl./s i zmienna liczba klatek, pliki bez dźwięku")

    // Portrait: stored sideways, top of the upright picture is red.
    let tall = dir.appendingPathComponent("pion.mov")
    try await Lab.film(tall,times:Lab.even(30,2000,60000),end:time(1),transform:CGAffineTransform(a:0,b:1,c:-1,d:0,tx:180,ty:0),
                       color:{_ in red},pixel:{x,_ in x<160 ? red : blue})
    let upright = try await Movie.make(Project(clips:[try await Movie.probe(tall)]))
    let up = try Lab.look(upright,0.5,y:0.25),low = try Lab.look(upright,0.5,y:0.75),bar = try Lab.look(upright,0.5,x:0.1)
    let system = try Lab.look(AVURLAsset(url:tall),0.5,y:0.25)
    check(up.0>0.6 && low.2>0.6 && bar.0+bar.1+bar.2<0.05 && system.0>0.6,"pion \(up) \(low) \(bar) \(system)")
    print("OK • pionowe wideo, orientacja i pasy")

    // Colour must survive the picture path unchanged.
    let flat = dir.appendingPathComponent("wzorzec.mov")
    try await Lab.film(flat,times:Lab.even(30,2000,60000),end:time(1),size:(1920,1080),color:{_ in (0.5,0.25,0.75)})
    let direct = try Lab.look(AVURLAsset(url:flat),0.5)
    let through = try Lab.look(try await Movie.make(Project(clips:[try await Movie.probe(flat)])),0.5)
    check(abs(direct.0-through.0)<0.02 && abs(direct.1-through.1)<0.02 && abs(direct.2-through.2)<0.02,"barwa \(direct) \(through)")

    // HLG: grey 38%, white 75%, saturated red.
    let hlg = dir.appendingPathComponent("hdr.mov")
    try await Lab.film(hlg,times:Lab.even(90,2000,60000),end:time(3),size:(640,360),hdr:true,
                       color:{$0<30 ? (0.38,0.5,0.5) : ($0<60 ? (0.75,0.5,0.5) : (0.3,0.4,0.8))})
    let h = try await MediaCache.shared.get(hlg.path)
    check(h.hdr,"materiał testowy nie jest HDR")
    let hm = try await Movie.make(Project(clips:[try await Movie.probe(hlg)]))
    let sdr = dir.appendingPathComponent("sdr.mov")
    try await hm.export(sdr,protecting:[hlg.path])
    let s = try await MediaCache.shared.get(sdr.path)
    let d = CMFormatDescriptionGetExtensions(try await s.video!.load(.formatDescriptions)[0]) as! [String:Any]
    check(!s.hdr && d["CVImageBufferTransferFunction"] as? String=="ITU_R_709_2" && d["CVImageBufferColorPrimaries"] as? String=="ITU_R_709_2"
        && d["CVImageBufferYCbCrMatrix"] as? String=="ITU_R_709_2","znaczniki \(d)")
    let g = try Lab.look(s.asset,0.5),w = try Lab.look(s.asset,1.5),r = try Lab.look(s.asset,2.5)
    print("HDR→SDR, szary/biały/czerwony:",g,w,r)
    // Reference: the system's own SDR export of the same file.
    let reference = dir.appendingPathComponent("system.mov")
    let session = AVAssetExportSession(asset:h.asset,presetName:AVAssetExportPreset1920x1080)!
    session.outputURL = reference;session.outputFileType = .mov
    await session.export()
    check(session.status == .completed,"eksport systemowy")
    for (t,mine) in [(0.5,g),(1.5,w),(2.5,r)] {
        let apple = try Lab.look(AVURLAsset(url:reference),t)
        check(abs(apple.0-mine.0)<0.03 && abs(apple.1-mine.1)<0.03 && abs(apple.2-mine.2)<0.03,"inaczej niż system \(apple) \(mine)")
    }
    check(abs(g.0-g.1)<0.03 && abs(g.1-g.2)<0.03 && abs(w.0-w.2)<0.03 && g.0>0.2 && w.0>g.0+0.2 && r.0>r.1+0.2 && r.0>r.2+0.2,"mapowanie HDR")
    let live = try Lab.look(hm,1.5)
    check(abs(live.0-w.0)<0.04,"podgląd i eksport HDR \(live) \(w)")
    print("OK • HDR HLG do Rec.709, znaczniki barw, podgląd zgodny z eksportem")

    // Cutting must not open files again.
    let cache = MediaCache()
    let c = try await Movie.probe(dir.appendingPathComponent("fps30.mov"))
    var p = Project(clips:[c])
    _ = try await Movie.make(p,media:cache)
    for i in 0..<12 {try p.cut(i,Double(i+1)*0.1,.split);_ = try await Movie.make(p,media:cache)}
    let opened = await cache.opened
    check(p.clips.count==13 && opened==1,"otwarto \(opened) razy")

    // Disk disappears: the montage survives, then the file is found elsewhere.
    let file = dir.appendingPathComponent("m.lumora")
    try p.save(file)
    let away = dir.appendingPathComponent("inny-dysk.mov")
    try FileManager.default.moveItem(atPath:c.path,toPath:away.path)
    var q = try Project.open(file)
    check(q==p && q.missing==[c.path],"brakujący plik")
    check(await fails{_ = try await Movie.make(q,media:cache)},"montaż bez pliku")
    try FileManager.default.moveItem(atPath:away.path,toPath:c.path)
    _ = try await Movie.make(q,media:cache)
    try FileManager.default.moveItem(atPath:c.path,toPath:away.path)
    try q.relink(c.path,to:try await Movie.probe(away))
    _ = try await Movie.make(q,media:cache)
    check(q.missing.isEmpty && q.clips.map{$0.start}==p.clips.map{$0.start} && q.clips.map{$0.id}==p.clips.map{$0.id},"wskazanie pliku")
    var short = q
    let other = try await Movie.probe(tall)
    check(await fails{try short.relink(away.path,to:other)},"krótszy film przyjęty")
    // A replaced file is noticed.
    let before = await cache.opened
    try FileManager.default.removeItem(at:away)
    try await Lab.film(away,times:Lab.even(60,2000,60000),end:time(2.002),color:{_ in green})
    let fresh = try Lab.look(try await Movie.make(q,media:cache),0.5)
    let after = await cache.opened
    check(after==before+1 && fresh.1>0.5,"podmieniony plik")
    print("OK • jedno otwarcie pliku przy 12 cięciach, odłączony dysk, wskazanie i podmiana pliku")

    let b = Backups(folder:dir.appendingPathComponent("Kopie"),keep:3,spacing:120)
    let start = Date(timeIntervalSince1970:1_800_000_000)
    check(try b.store(q,now:start) && !b.store(p,now:start+10) && b.store(p,force:true,now:start+20),"kopie: odstęp")
    check(try !b.store(p,force:true,now:start+30),"kopia bez zmian")
    let foreign = b.folder.appendingPathComponent("moj-film.lumora")
    try p.save(foreign)
    for i in 1...5 {q.clips[0].muted.toggle();try b.store(q,now:start+Double(i)*200)}
    check(b.list().count==3 && FileManager.default.fileExists(atPath:foreign.path),"kopie: limit")
    check(try Project.open(b.list()[0].url)==q,"kopie: odczyt")
    // Projects written by 0.1 stay readable.
    let old = #"{"version":2,"clips":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","path":"/a.mov","start":1,"end":2.5,"muted":true}],"sources":[]}"#
    let v2 = dir.appendingPathComponent("stary.lumora")
    try Data(old.utf8).write(to:v2)
    let read = try Project.open(v2)
    check(read.clips[0].muted && read.length==1.5 && read.layers.isEmpty && read.stamped.version==2,"projekt 0.1")
    print("OK • kopie robocze, odzyskiwanie, projekty z 0.1")
}
