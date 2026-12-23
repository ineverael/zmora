import Foundation
import AVFoundation

// Stereo sound for measuring, 48 kHz.
private func tone(_ hz:Double,_ seconds:Double,_ level:Double)->[Float] {
    var s = [Float](repeating:0,count:Int(seconds*48000)*2)
    for i in 0..<s.count/2 {let v = Float(level*sin(2*Double.pi*hz*Double(i)/48000));s[2*i] = v;s[2*i+1] = v}
    return s
}
private func measure(_ parts:[[Float]],piece:Int = 4096)->Loud {
    let s = Array(parts.joined()),m = LoudMeter();var at = 0
    while at<s.count {let n = min(piece*2,s.count-at);m.feed(Array(s[at..<at+n]),at:at/2);at += n}
    return m.finish()
}
private func db(_ v:Double)->Double {pow(10,v/20)}

@MainActor func testLoudness(_ dir:URL) async throws {
    // Signals of EBU Tech 3341: a 1 kHz stereo sine reads as many LUFS as its peak has dBFS.
    for v in [-23.0,-33] {let l = measure([tone(1000,20,db(v))]);check(same(l.lufs!,v,0.1),"sinus \(v): \(l.lufs!)")}
    let gate = measure([tone(1000,10,db(-36)),tone(1000,60,db(-23)),tone(1000,10,db(-36))]);check(same(gate.lufs!,-23,0.1),"bramka względna \(gate.lufs!)")
    let floor = measure([tone(1000,10,db(-72)),tone(1000,10,db(-36)),tone(1000,60,db(-23)),tone(1000,10,db(-36)),tone(1000,10,db(-72))]);check(same(floor.lufs!,-23,0.1),"bramka bezwzględna \(floor.lufs!)")
    let mixed = measure([tone(1000,20,db(-26)),tone(1000,20.1,db(-20)),tone(1000,20,db(-26))]);check(same(mixed.lufs!,-23,0.1),"zmienna \(mixed.lufs!)")
    let odd = measure([tone(1000,20,db(-23))],piece:777);check(same(odd.lufs!,-23,0.1),"inne kawałki")
    // A sine at a quarter of the rate, sampled away from its tops: they lie between the samples.
    var hidden = [Float](repeating:0,count:96000);for i in 0..<48000 {let v = Float(0.5*sin(Double.pi/2*Double(i)+Double.pi/4));hidden[2*i] = v;hidden[2*i+1] = v}
    let h = measure([hidden]);check(hidden.max()!<0.36 && same(h.peak,0.5,0.03),"szczyt między próbkami \(h.peak)")
    let none = measure([[Float](repeating:0,count:96000)]);check(none.lufs==nil && none.change==0 && Evener(none)==nil,"cisza")
    print("OK • pomiar głośności zgodny z sygnałami EBU")

    // Quiet with one bang: the gain is lifted, the bang is lowered without breaking.
    var s = tone(400,12,db(-26));for i in 240000..<240480 {let v = Float(0.9*sin(Double(i)*0.3));s[2*i] = v;s[2*i+1] = v}
    let was = measure([s]),e = Evener(was)!;var out = s;e.apply(&out,at:0);let now = measure([out])
    check(now.peak<=Loud.ceiling*1.01 && now.lufs!>was.lufs!+4 && same(now.lufs!,was.after!,2),"huk \(was.lufs!) → \(now.lufs!), szczyt \(now.peak)")
    let far = 48000*9,ratio = Double(out[far*2+20]/s[far*2+20]);check(same(20*log10(ratio),was.change,0.05),"poza hukiem jedno wzmocnienie \(ratio)")
    var twice = s;let half = 4096*5+13;var a = Array(twice[0..<half*2]),b = Array(twice[(half*2)...]);e.apply(&a,at:0);e.apply(&b,at:half);twice = a+b;check(twice==out,"kawałki dają to samo")
    check(measure([tone(400,5,db(-50))]).change==Loud.most,"granica wzmocnienia")

    // A real file: quiet comes up to the target, and the picture and the length stay.
    let film = dir.appendingPathComponent("cicho.mov");try await Lab.film(film,times:Lab.even(180,2000,60000),end:time(6),hz:{_ in 440},color:{_ in (0.4,0.5,0.6)})
    var p = Project();p.addSource(try await Movie.probe(film));try p.appendExcerpt(p.library[0],from:0,to:6)
    func written(_ p:Project,_ name:String,_ even:Bool) async throws->Loud? {
        let o = dir.appendingPathComponent(name);var d = Delivery(.film);d.even = even
        try await (try await Movie.make(p)).export(o,protecting:[film.path],as:d);check(same(try await Movie.probe(o).length,6,0.04),"długość pliku")
        return try await (try await Movie.make(Project(clips:[try await Movie.probe(o)]))).loudness()
    }
    p.clips[0].volume = 0.5
    let plain = try await written(p,"bez.mov",false)!,even = try await written(p,"rowno.mov",true)!
    check(same(plain.lufs!,20*log10(8000/32768.0*0.5)-0.65,0.2) && same(even.lufs!,Loud.target,0.4),"plik \(plain.lufs!) → \(even.lufs!)")
    p.clips[0].volume = 2;let loud = try await written(p,"glosno.mov",true)!;check(same(loud.lufs!,Loud.target,0.4),"za głośny film ciszej \(loud.lufs!)")
    p.clips[0].muted = true;let o = dir.appendingPathComponent("niemy.mov");try await (try await Movie.make(p)).export(o,protecting:[]);check(try await Media.read(o).audio==nil,"film bez dźwięku")
    let old = #"{"preset":"own","large":true,"codec":"hevc","quality":"high","deep":false}"#,d = try JSONDecoder().decode(Delivery.self,from:Data(old.utf8));check(d.even && d.large,"stare ustawienia eksportu")
    print("OK • plik ma około −14 LUFS, bez przesterowania, pojedynczy huk nie psuje całości")
}
@MainActor func testCheckup(_ dir:URL) async throws {
    let film = dir.appendingPathComponent("film.mov"),grey:RGB = (0.4,0.5,0.6),black:RGB = (0,0,0)
    // Black from the third to the fourth second.
    try await Lab.film(film,times:Lab.even(300,2000,60000),end:time(10),size:(640,360),hz:{_ in 440},color:{(90..<120).contains($0) ? black:grey})
    var p = Project();p.addSource(try await Movie.probe(film))
    func run(_ p:Project,even:Bool = true) async throws->[Flaw] {try await Checkup.run(p,try await Movie.make(p)).flaws(p,even:even)}
    try p.appendExcerpt(p.library[0],from:0,to:2);try p.appendExcerpt(p.library[0],from:5,to:8);p.clips[1].fadeOut = 0.5
    let clean = try await run(p);check(clean.isEmpty,"dobry film: \(clean.map{$0.text})")
    // One black frame left at the end of a clip.
    var q = p;q.clips[0].end = 3.02;let one = try await run(q);check(one.count==1 && one[0].kind == .black && same(one[0].at!,3.0,0.05),"czarna klatka przy cięciu \(one)")
    q.clips[0].end = 4.5;let long = try await run(q);check(long.count==1 && long[0].text.contains("od 0:03") && long[0].text.contains("do 0:0"),"czarny odcinek \(long)")
    // Black on purpose is no mistake.
    q = p;q.clips[1].join = Join(kind:.black,length:0.6);let meant = try await run(q);check(meant.isEmpty,"przejście przez czerń \(meant)")
    // Sound that stops at once, and music that stops in the middle.
    q = p;q.clips[1].fadeOut = 0;let cut = try await run(q);check(cut.map{$0.kind}==[.cut] && cut[0].text.contains("na końcu"),"urwany koniec \(cut)")
    let song = dir.appendingPathComponent("muzyka.mov");try await Lab.film(song,times:Lab.even(2,30000,60000),end:time(8),hz:{_ in 300},color:{_ in grey})
    q = p;q.music = [try await Movie.probe(song)];_ = try q.addMusic(q.music[0],at:0);q.layers[0].clip.end = 3;q.layers[0].clip.fadeOut = 0
    let stop = try await run(q);check(stop.count==1 && stop[0].text.hasPrefix("Muzyka") && same(stop[0].at!,1,0.01),"urwana muzyka \(stop)")
    q.layers[0].clip.fadeOut = 1;let faded = try await run(q);check(faded.isEmpty,"wyciszona muzyka \(faded)")
    // Together too loud, only when nothing evens it.
    q.clips[0].volume = 2;q.clips[1].volume = 2;q.layers[0].clip.volume = 2;for v in [0.2,0.3,0.4] {var l = q.layers[0];l.id = UUID();l.clip.id = UUID();l.at = v;q.layers.append(l)}
    let over = try await run(q,even:false),safe = try await run(q);check(over.contains{$0.kind == .loud} && !safe.contains{$0.kind == .loud},"przesterowanie \(over) \(safe)")
    print("OK • czarne klatki, urwany i przesterowany dźwięk, przejście przez czerń bez alarmu")

    // Sharpness against the size of the file, a lost file, a title under the buttons.
    var s = p;s.format = .tall;s.clips = [s.clips[0]]
    let small = await Checkup.quick(s,s.format.size);check(small.count==1 && small[0].kind == .small && small[0].text.contains("5,3×"),"powiększenie \(small)")
    let big = dir.appendingPathComponent("duzy.mov");try await Lab.film(big,times:Lab.even(30,2000,60000),end:time(1),size:(1920,1080),color:{_ in grey})
    var w = Project(clips:[try await Movie.probe(big)]);let sharp = await Checkup.quick(w,w.format.size),four = await Checkup.quick(w,Delivery(.four).size(.wide));check(sharp.isEmpty && four.count==1,"1080p i 4K \(sharp) \(four)")
    w.clips[0].setFramingEnd(Framing(zoom:2.5),Slot(format:.wide));let near = await Checkup.quick(w,w.format.size);check(near.first?.text.contains("2,5×")==true,"najazd \(near)")
    w = Project(clips:[try await Movie.probe(big)]);w.clips[0].grade.lut = "/nie/ma.cube";let lost = await Checkup.quick(w,w.format.size);check(lost.map{$0.kind}==[.missing] && lost[0].text.contains("ma.cube") && !lost[0].text.contains("/nie"),"brak pliku \(lost)")
    let pin = Pin(clip:s.clips[0].id,src:0.5),brief = Title(text:"Góry",pin:pin),wide = Title(text:"Bardzo długi napis, który zajmuje całą szerokość ekranu telefonu od brzegu do brzegu",pin:pin)
    check(!Checkup.covered(brief) && Checkup.covered(wide),"napis pod przyciskami");s.titles = [brief,wide]
    let titles = await Checkup.quick(s,s.format.size);check(titles.filter{$0.kind == .covered}.count==1,"jeden zasłonięty napis");s.format = .wide;let flat = await Checkup.quick(s,s.format.size);check(!flat.contains{$0.kind == .covered},"poziomy film bez przycisków")
    // A long film does not mean endless looking.
    let hour = Project(clips:(0..<100).map{_ in Clip(path:"/a.mov",start:0,end:36)});let m = Checkup.moments(hour);check(m.count<460 && m.last!<hour.length && zip(m,m.dropFirst()).allSatisfy{$0<$1},"liczba klatek \(m.count)")
    print("OK • powiększenie, brakujący plik, napis pod przyciskami Instagrama")
}
