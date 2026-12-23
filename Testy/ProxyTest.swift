import Foundation
import AVFoundation

func testProxy(_ dir:URL) async throws {
    let store = ProxyStore(folder:dir.appendingPathComponent("Proxy"))
    let src = dir.appendingPathComponent("duzy.mov"),other = dir.appendingPathComponent("inny.mov")
    // Uneven frames, colour changes every half second, sound only in the original.
    let times = (0..<90).map {(i:Int)->CMTime in CMTime(value:Int64(i)*2000+(i%3==1 ? 500 : 0),timescale:60000)}
    let colors = [red,green,blue]
    try await Lab.film(src,times:times,end:time(3),size:(1920,1080),hz:{_ in 700},color:{colors[$0/15%3]})
    try await Lab.film(other,times:Lab.even(30,2000,60000),end:time(1),size:(1280,720),color:{_ in green})
    let c = try await Movie.probe(src)
    var p = Project();p.addSource(c);p.addSource(try await Movie.probe(other))
    try p.appendExcerpt(c,from:1.6,to:2.4);try p.appendExcerpt(c,from:0.1,to:0.9)
    let out = dir.appendingPathComponent("a.mov")
    try await Movie.make(p,proxies:store.map(p.paths),preview:true).export(out,protecting:Array(p.paths))
    check(ProxyMaker.started.value==0 && !FileManager.default.fileExists(atPath:store.folder.path),"proxy bez zgody")

    let begin = Date()
    let made = try await ProxyMaker.make(src.path,ProxyKind(),in:store)
    let again = try await ProxyMaker.make(src.path,ProxyKind(),in:store)
    check(made==again && ProxyMaker.started.value==1 && store.map(p.paths)==[src.path:made],"tylko wskazane źródło")
    print("Proxy 3 s 1080p w \(String(format:"%.2f",Date().timeIntervalSince(begin))) s")
    let m = try await Media.read(made)
    check(m.size==CGSize(width:960,height:540) && m.audio==nil,"rozmiar \(m.size)")

    // Same frame at the same time, also across cuts. The original supplies the sound.
    let full = try await Movie.make(p,preview:true),light = try await Movie.make(p,proxies:store.map(p.paths),preview:true)
    for i in 0..<24 {
        let t = Double(i)/15+0.01
        let a = try Lab.look(full,t),b = try Lab.look(light,t)
        check(abs(a.0-b.0)<0.05 && abs(a.1-b.1)<0.05 && abs(a.2-b.2)<0.05,"klatka \(t): \(a) \(b)")
    }
    let sound = try await Lab.hear(light)
    check(same(Lab.pitch(sound,0.2,1.2),700,15),"dźwięk z oryginału")
    let used = light.asset.tracks(withMediaType:.video)[0].segments.compactMap{$0.sourceURL?.lastPathComponent}
    let sent = try await Movie.make(p).asset.tracks(withMediaType:.video)[0].segments.compactMap{$0.sourceURL?.lastPathComponent}
    check(Set(used)==[made.lastPathComponent] && Set(sent)==["duzy.mov"],"eksport z oryginału \(used) \(sent)")
    print("OK • proxy tylko na żądanie, te same klatki po cięciach, dźwięk i eksport z oryginału")

    let h264 = try await ProxyMaker.make(src.path,ProxyKind(height:720,codec:.h264),in:store)
    check(try await Media.read(h264).size==CGSize(width:1280,height:720),"H.264 720p")
    // HDR keeps its tags, so preview conversion matches the original.
    let hlg = dir.appendingPathComponent("hlg.mov")
    try await Lab.film(hlg,times:Lab.even(30,2000,60000),end:time(1),size:(1920,1080),hdr:true,color:{_ in (0.6,0.45,0.6)})
    let hp = try await ProxyMaker.make(hlg.path,ProxyKind(height:540,codec:.h264),in:store)
    let one = Project(clips:[try await Movie.probe(hlg)])
    let ha = try Lab.look(try await Movie.make(one),0.5),hb = try Lab.look(try await Movie.make(one,proxies:[hlg.path:hp]),0.5)
    let isHDR = try await Media.read(hp).hdr
    check(isHDR && abs(ha.0-hb.0)<0.03 && abs(ha.1-hb.1)<0.03 && abs(ha.2-hb.2)<0.03,"HDR proxy \(ha) \(hb)")
    // Upright phone video.
    let tall = dir.appendingPathComponent("pion.mov")
    try await Lab.film(tall,times:Lab.even(15,2000,60000),end:time(0.5),size:(1920,1080),transform:CGAffineTransform(a:0,b:1,c:-1,d:0,tx:1080,ty:0),color:{_ in red},pixel:{x,_ in x<960 ? red : blue})
    let tp = try await ProxyMaker.make(tall.path,ProxyKind(),in:store)
    let tm = try await Movie.make(Project(clips:[try await Movie.probe(tall)]),proxies:[tall.path:tp])
    check(try Lab.look(tm,0.2,y:0.25).0>0.6 && Lab.look(tm,0.2,y:0.75).2>0.6,"pion z proxy")
    print("OK • H.264 720p, HDR i pion w proxy")

    // Pause holds, cancel leaves nothing behind, low space refuses.
    let gate = Gate();gate.paused = true
    let slow = Task {try await ProxyMaker.make(other.path,ProxyKind(),in:store,gate:gate)}
    try await Task.sleep(nanoseconds:500_000_000)
    check(store.find(other.path)==nil,"pauza")
    slow.cancel()
    check(await fails{_ = try await slow.value},"anulowanie")
    let left = try FileManager.default.contentsOfDirectory(atPath:store.folder.path).filter{$0.hasPrefix("niepelne")}
    check(left.isEmpty && store.find(other.path)==nil,"pozostałości \(left)")
    check(await fails{_ = try await ProxyMaker.make(other.path,ProxyKind(),in:store,free:{_ in 1000})},"brak miejsca")
    // A changed source drops its proxy and does not start a new one.
    let n = ProxyMaker.started.value
    try FileManager.default.removeItem(at:src)
    try await Lab.film(src,times:Lab.even(90,2000,60000),end:time(3),size:(640,360),color:{_ in blue})
    check(store.find(src.path)==nil && ProxyMaker.started.value==n,"stare proxy")
    print("OK • pauza, anulowanie, brak miejsca, zmiana źródła")
}
