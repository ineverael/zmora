import Foundation
import AVFoundation
import CoreImage

// A library that exists only in numbers: composing needs no files.
private struct Pantry {
    var p = Project(),takes:[String:[Take]] = [:],fps:[String:Double] = [:],sizes:[String:CGSize] = [:],beats = Beats.Found()
    init(films:[Double],photos:Int = 0,song:Double? = nil,bpm:Double = 120) {
        for (n,l) in films.enumerated() {
            let path = "/f/film\(n).mov";p.addSource(Clip(path:path,start:0,end:l));fps[path] = n%2==0 ? 60:30;sizes[path] = CGSize(width:3840,height:2160)
            takes[path] = (0..<max(1,Int(l.rounded(.up)))).map{i in var t = Take();t.from = Double(i);t.to = min(l,Double(i+1));t.sharp = 0.4+0.5*Cook.chance(n,i,1);t.motion = Cook.chance(n,i,2)*0.2;t.light = 0.5;t.score = 100*Cook.chance(n,i,3);t.people = i%3==0 ? 1:0;t.middle = CGPoint(x:0.3+0.4*Cook.chance(n,i,4),y:0.5);return t}
        }
        for n in 0..<photos {let path = "/f/foto\(n).zdjecie-0000000\(n%10).mov";p.addSource(Clip(path:path,start:0,end:Still.span));sizes[path] = CGSize(width:3000,height:4000)}
        if let song {
            p.addMusicSource(Clip(path:"/f/utwor.m4a",start:0,end:song));let g = Array(stride(from:0.25,to:song,by:60/bpm))
            beats.beats = g;beats.bars = g.enumerated().filter{$0.offset%4==0}.map{$0.element};beats.tempo = bpm;beats.sure = 1;beats.barSure = 1;beats.entries = [(beats.bars[beats.bars.count/3],1),(beats.bars[beats.bars.count/2],3)]
        }
    }
    func cook(_ x:Preset,_ f:(inout Recipe)->Void = {_ in},parts:[String:[(Double,Double)]] = [:],lost:Set<String> = [])->Cook {
        var r = Recipe();r.preset = x.id;r.song = p.music.first?.path;f(&r);let s = r.song==nil ? nil:p.music.first
        return Cook(base:p,preset:x,recipe:r,takes:takes,fps:fps,sizes:sizes,song:s,found:s==nil ? nil:beats,parts:parts,lost:lost)
    }
}
private func built(_ id:String)->Preset {Preset.built.first{$0.id==id}!}
private func ends(_ p:Project)->[Double] {(0...p.clips.count).map{p.offset($0)}}
private func reason(_ f:() throws->Any)->String? {do {_ = try f();return nil} catch {return error.localizedDescription}}

func testPresets(_ dir:URL) async throws {
    Seen.folder = dir.appendingPathComponent("Obejrzane")
    check(Set(Preset.built.map{$0.id}).count==20 && Preset.built.allSatisfy{$0.valid} && Set(Vibe.all.map{$0.id}).count==Vibe.all.count && Preset.built.allSatisfy{$0.look==nil || Vibe.find($0.look) != nil},"lista presetów")
    check(Vibe.all.filter{$0.id != "bez"}.allSatisfy{$0.worn != nil},"wyglądy")
    // 1. Every preset with every choice.
    let long = [41.0,33,75,28,120,64,52],full = Pantry(films:long,song:95),mute = Pantry(films:long);var made = 0
    for x in Preset.built {for (k,s) in [full,mute].enumerated() {for tempo in 0...2 {for secs in [15.0,30,60,0] {
        let d = try s.cook(x) {$0.tempo = tempo;$0.seconds = secs;$0.words = "Tatry\n2026"}.make(),p = d.project,what = "\(x.id) \(k) \(tempo) \(secs)"
        try p.validate();made += 1
        check(!p.clips.isEmpty && p.clips.allSatisfy{$0.length>=0.3},"krótkie ujęcie: \(what) \(p.clips.map{$0.length}.min() ?? 0)")
        let want = min(secs>0 ? secs:(k==0 ? 95:30),k==0 ? 95-d.from:600)   // the music may begin shortly before its entry
        check(p.length<=want+0.35 && (k==1 || p.length<=95.001) && (d.short || p.length>=want-(x.pairs ? 60:9)),"długość: \(what) \(p.length)")
        check(p.library==s.p.library && p.music==s.p.music && p.fps==s.p.fps && p.format==s.p.format && p.name==s.p.name,"reszta projektu: \(what)")
        // No place of a recording is shown twice.
        if !x.pairs {let stops = Set(d.holds.map{$0.clip}),c = p.clips.filter{!$0.still && !stops.contains($0.id)}.sorted{($0.path,$0.start)<($1.path,$1.start)};check(zip(c,c.dropFirst()).allSatisfy{$0.path != $1.path || $1.start>=$0.end-0.03},"powtórzone miejsce: \(what)")}
        check((p.layers.first{$0.kind == .audio} != nil)==(k==0),"muzyka: \(what)")
    }}}}
    print("OK • presety: \(made) filmów, każdy poprawny")
    // A length typed by hand.
    for (t,v) in [("90",90.0),(" 1:30 ",90),("0:45",45),("10:00",600),("2",5),("99:00",600),("0",5)] as [(String,Double)] {check(Recipe.length(t)==v,"wpisana długość \(t) \(Recipe.length(t) ?? -1)")}
    for t in ["","1:","1:5",":30","1:75","-5","1:30:00","abc","1,5","12345"] {check(Recipe.length(t)==nil,"zła długość \(t)")}
    let tale = Pantry(films:Array(repeating:240.0,count:7),song:700)
    for x in Preset.built where !x.pairs {for (secs,tempo) in [(7.0,1),(83,1),(137,2),(600,1),(600,2)] {
        let began = Date(),d = try tale.cook(x) {$0.seconds = secs;$0.tempo = tempo}.make();try d.project.validate()
        if trace {print(x.id,secs,tempo,d.project.clips.count,d.project.length,Date().timeIntervalSince(began))}
        check(d.project.length<=secs+0.35 && (d.short || d.project.length>=secs-9),"własna długość: \(x.id) \(secs) \(d.project.length)")
    }}
    print("OK • własna długość, od 5 s do 10 min")
    // 2. The same again, and other places with the same cuts.
    for x in Preset.built where !x.pairs && x.stills != true {
        let a = try full.cook(x).make().project,b = try full.cook(x).make().project,c = try full.cook(x) {$0.seed = 1}.make().project
        func bare(_ p:Project)->[[Double]] {p.clips.map{[$0.start,$0.end,$0.speed,$0.speedEnd]}}
        check(bare(a)==bare(b) && a.clips.map{$0.path}==b.clips.map{$0.path},"powtarzalność \(x.id)")
        check(zip(ends(a),ends(c)).allSatisfy{abs($0-$1)<0.002} && a.clips.count==c.clips.count && bare(a) != bare(c),"inne ujęcia \(x.id)")
    }
    // 3. Cuts fall on beats.
    for id in ["fpv","drop","sport","rolka","podroz","zwiastun","retro","noc"] {for tempo in 0...2 {
        let d = try full.cook(built(id)) {$0.tempo = tempo}.make(),off = ends(d.project).dropFirst().dropLast().map{t in d.beats.map{abs($0.t-t)}.min() ?? 9}.max() ?? 0
        check(off<=0.03,"cięcia na uderzeniach \(id) \(tempo): \(off)")
        let l = d.project.layers.first{$0.kind == .audio}!;check(abs(l.at)<0.001 && abs(l.clip.start-d.from)<0.001 && full.beats.beats.contains{abs($0-d.from)<0.001},"początek muzyki \(id)")
    }}
    // Tapped rhythm wins over the measured one.
    var tapped = full;tapped.p.taps = stride(from:0.4,to:94,by:0.6).enumerated().map{Tap(t:$0.element,strong:$0.offset%4==0,path:"/f/utwor.m4a")}
    let own = try tapped.cook(built("rolka")).make(),away = ends(own.project).dropFirst().dropLast().map{t in tapped.p.taps.map{abs($0.t-own.from-t)}.min()!}.max()!
    check(away<0.03 && own.project.taps==tapped.p.taps,"wystukany rytm \(away)")
    // 4. The entry of the music, also when moved.
    let one = try full.cook(built("drop")).make();check(one.drop != nil && ends(one.project).contains{abs($0-one.drop!)<0.001},"wejście w Drop \(String(describing:one.drop))")
    for t in [6.0,9.25,13.4] {
        let d = try full.cook(built("drop")) {$0.begin = one.from;$0.drop = one.from+t}.make()
        check(abs(d.drop!-t)<0.26 && ends(d.project).contains{abs($0-d.drop!)<0.001} && abs(d.from-one.from)<0.001,"przesunięte wejście \(t) \(d.drop!)")
        let still = try mute.cook(built("drop")) {$0.drop = t}.make();check(ends(still.project).contains{abs($0-t)<0.001},"wejście bez muzyki \(t)")
    }
    print("OK • presety: te same dane dają ten sam film, inne ujęcia, cięcia na uderzeniach, wystukany rytm, znacznik w Drop")
    // 5. Too little of everything.
    for x in Preset.built {
        check(reason{try Pantry(films:[]).cook(x).make()}==tr("Najpierw dodaj filmy albo zdjęcia do biblioteki."),"pusta biblioteka \(x.id)")
        check(reason{try full.cook(x,lost:Set(full.p.library.map{$0.path})).make()}==tr("Brakuje plików wszystkich filmów i zdjęć z biblioteki. Podłącz dysk."),"brak plików \(x.id)")
        for films in [[0.2],[0.5,0.4],[1.3],[3],[9,0.3,2]] as [[Double]] {
            do {let d = try Pantry(films:films,song:95).cook(x) {$0.seconds = 60}.make();try d.project.validate();check(d.short && d.project.length<=films.reduce(0,+)*4,"mało materiału \(x.id) \(films) \(d.project.length)")}
            catch {check((error as? Failure) != nil && error.localizedDescription.count>10,"komunikat \(x.id) \(films) \(error)")}
        }
        if !x.pairs {let d = try full.cook(x,lost:["/f/film0.mov","/f/film4.mov"]).make();check(d.project.library.count==7 && !d.project.clips.contains{["/f/film0.mov","/f/film4.mov"].contains($0.path)},"pominięty plik \(x.id)")}
    }
    check(reason{try Pantry(films:[40,40],song:0.8).cook(built("fpv")).make()} != nil,"za krótka muzyka")
    // 6. Parts chosen in the library.
    for x in Preset.built where !x.pairs {
        let d = try full.cook(x,parts:["/f/film4.mov":[(30,50)],"/f/film2.mov":[(5,12),(40,44)],"/f/film0.mov":[(-3,900)]]).make()
        for c in d.project.clips where !d.holds.contains(where:{$0.clip==c.id}) {
            if c.path=="/f/film4.mov" {check(c.start>=29.999 && c.end<=50.001,"poza zaznaczeniem \(x.id) \(c.start)–\(c.end)")}
            if c.path=="/f/film2.mov" {check((c.start>=4.999 && c.end<=12.001) || (c.start>=39.999 && c.end<=44.001),"poza zaznaczeniem \(x.id) \(c.start)–\(c.end)")}
            if c.path=="/f/film0.mov" {check(c.start>=0 && c.end<=41,"poza filmem \(x.id)")}
        }
    }
    print("OK • presety: mało materiału, brakujące pliki, zaznaczenie w bibliotece")
    try testShelf(dir,full)
    try await testPair(dir)
    try testMixing(long)
    try await testStop(dir)
}
// 10–12. Photos alone, films alone and both.
private func testMixing(_ long:[Double]) throws {
    // A group ends with its last photo, and the next clip must not begin with it.
    func same(_ a:Clip,_ b:Clip)->Bool {a.still && b.still && (a.show?.photo(a.end-0.001) ?? a.path)==(b.show?.photo(b.start) ?? b.path)}
    for x in Preset.built where !x.pairs {
        for (films,photos) in [([],2),([],3),([],9),(long,2),(long,12),([8.0],4)] as [([Double],Int)] {for song in [95.0,nil] {for shape in Format.allCases {
            var s = Pantry(films:films,photos:photos,song:song);s.p.format = shape;var share:[Double] = [];let what = "\(x.id) \(films.count) \(photos) \(song ?? 0) \(shape)"
            for want in 0...2 {
                let d = try s.cook(x) {$0.photos = want}.make(),p = d.project,stops = Set(d.holds.map{$0.clip});try p.validate()
                let seen = p.clips.filter{!stops.contains($0.id)};share.append(Double(seen.filter{$0.still}.count)/Double(max(1,seen.count)))
                check(zip(seen,seen.dropFirst()).allSatisfy{!same($0,$1)},"to samo zdjęcie obok siebie: \(what) \(want) \(p.clips.map{$0.name})")
                for c in p.clips+p.layers.filter({$0.kind == .video}).map({$0.clip}) where c.still {check(c.start>=Still.middle-0.001 && c.end<Still.middle+130 && c.speed==1,"fragment zdjęcia \(what)")}
                // Before a photo comes back, all others were shown.
                if films.isEmpty,x.shots.allSatisfy({$0.wall==nil}) {let k = seen.flatMap{c->[String] in c.show.map{g in g.moments.filter{$0<c.end-0.001}.map{g.photo($0)}} ?? {let l = p.layers.filter{$0.anchor==c.id && $0.pane != nil}.map{$0.clip.path};return l.isEmpty ? [c.path]:l}()}.prefix(photos);check(Set(k).count==k.count,"powtórka przed czasem \(what)")}
                // 12. Panes with white lines, each photo moving on its own, all ending with their clip.
                for c in p.clips {
                    let l = p.layers.filter{$0.anchor==c.id && $0.pane != nil};guard !l.isEmpty else {continue}
                    if x.panes != nil {
                        // Many films at once: white lines, all as long as their clip, one recording never twice when there are enough of them.
                        let n = films.count+photos;check((2...3).contains(l.count) && l.allSatisfy{$0.pane!.white && $0.pane!.gap>0 && abs($0.clip.length-c.length)<0.001 && abs($0.at)<0.001} && (n<l.count || Set(l.map{$0.clip.path}).count==l.count),"pola \(what) \(l.map{($0.clip.name,$0.clip.length,$0.at)}) \(c.length)");continue
                    }
                    check((2...3).contains(l.count) && Set(l.map{$0.clip.path}).count==l.count && l.allSatisfy{$0.pane!.white && $0.pane!.gap>0 && abs($0.clip.length-c.length)<0.001 && abs($0.at)<0.001 && $0.clip.framingEnd(Slot(format:shape,pane:$0.pane)) != nil && $0.clip.framingEnd(Slot(format:shape,pane:$0.pane)) != $0.clip.framing(Slot(format:shape,pane:$0.pane))},"album \(what)")
                }
            }
            // With fields every film takes its turn, so the window has no choice between films and photos.
            if x.panes != nil {continue}
            if films.count==1 {check(share.allSatisfy{$0>0},"zdjęcia przy krótkim filmie \(what) \(share)")}
            if films.count>1 {check(share[0]<=share[1]+0.001 && share[1]<=share[2]+0.001 && share[2]>0,"udział zdjęć \(what) \(share)")}
            if films.count>1,photos==12 {check(share[0]<share[2]-0.1 && share[0]>0,"udział zdjęć rośnie \(what) \(share)")}
        }}}
    }
    let a = try Pantry(films:[],photos:9).cook(built("album")) {$0.way = .single}.make().project,n = Set(a.clips.map{c in a.layers.filter{$0.anchor==c.id && $0.pane != nil}.count});check(n==[0,2,3],"album na zmianę \(n)")
    let groups = try Pantry(films:[],photos:9).cook(built("album")).make().project.clips;check(groups.contains{$0.show != nil} && Set(groups.compactMap{$0.show?.kind}).count>1,"album mieszany")
    // The person stays inside the frame, wherever the photo goes.
    for size in [CGSize(width:3000,height:4000),CGSize(width:4000,height:3000)] {for f in Format.allCases {for m in [CGPoint(x:0.5,y:0.3),CGPoint(x:0.25,y:0.6)] {for d in Drift.allCases {
        let s = Still.Sight(size:size,middle:m),(u,v) = d.frames(Drift.power(4),s,f.size)
        for q in [u,v ?? u] {check(q.valid && q.seen(size,f.size).insetBy(dx:-0.001,dy:-0.001).contains(m),"osoba poza kadrem \(d) \(f) \(m) \(q)")}
        var c = Clip(path:"/a.zdjecie-00000000.mov",start:300,end:304);let slot = Slot(format:f,pane:nil);c.drift(d,0.2,s,slot)
        if d == .none || d == .closer || d == .away {check(c.drifting(slot).0==d,"odczyt ruchu \(d) \(c.drifting(slot))")}
    }}}}
    print("OK • zdjęcia same i z filmami, bez powtórek obok siebie, Album, osoba w kadrze")
}
// 13 and 16. The film stops: the picture before and the one that stands are the same.
private func testStop(_ dir:URL) async throws {
    let u = dir.appendingPathComponent("ruch.mov"),h = dir.appendingPathComponent("hlg.mov"),stills = dir.appendingPathComponent("Obrazy")
    try await Lab.film(u,times:Lab.even(1200,1000,60000),end:time(20),size:(640,360),hz:{_ in 440},color:{i in let k = Double(i)/1200;return (0.2+0.5*k,0.6-0.3*k,0.3)})
    try await Lab.film(h,times:Lab.even(1200,1000,60000),end:time(20),size:(640,360),hdr:true,color:{i in (0.35+0.3*Double(i)/1200,0.45,0.55)})
    for (n,film) in [u,h].enumerated() {
        var p = Project();p.addSource(try await Movie.probe(film));var r = Recipe();r.preset = "stopklatka";r.seconds = 15
        let d = try await Cook.gather(p,r,built("stopklatka"),[:]).serve(stills),q = d.project,m = try await Movie.make(q);try q.validate()
        let at = q.clips.indices.dropFirst().filter{i in n==0 ? q.clips[i].still:q.clips[i].speed<0.11};check(at.count>=2 && (n==0)==(!d.holds.isEmpty),"zatrzymania \(n) \(at.count)")
        for i in at {
            let t = q.offset(i),len = q.clips[i].length,a = try Lab.look(m,t-0.02),b = try Lab.look(m,t+len*0.7),c = try Lab.look(m,t+0.03),e = try Lab.look(m,t+len-0.05)
            func far(_ x:RGB,_ y:RGB)->Double {max(abs(x.0-y.0),abs(x.1-y.1),abs(x.2-y.2))}
            check(far(a,b)<0.03 && far(b,e)<0.02,"kolor po zatrzymaniu \(n) \(i): \(a) \(b) \(e)");check(c.0+c.1+c.2>b.0+b.1+b.2+0.15,"błysk na początku \(n) \(c) \(b)")
            check(q.clips[i].framing(q.format)==(q.clips[i-1].framingEnd(Slot(format:q.format,pane:nil)) ?? q.clips[i-1].framing(q.format)),"kadr zatrzymania")
        }
        guard n==0 else {continue}
        // Saved, opened, packed and tidied up.
        let file = dir.appendingPathComponent("stop.lumora");try JSONEncoder().encode(q).write(to:file);let back = try Project.open(file);check(back.missing.isEmpty && back.clips.map{$0.path}==q.clips.map{$0.path},"ponowne otwarcie")
        let box = dir.appendingPathComponent("PaczkaStop");try await q.pack(box);let open = try Project.open(box.appendingPathComponent("PaczkaStop.lumora"));check(open.missing.isEmpty && open.clips.filter{$0.still}.count==at.count,"spakowane klatki")
        let store = Storage(app:dir,proxies:dir.appendingPathComponent("px"),photos:dir.appendingPathComponent("ph")),used = store.read(current:q,found:[]),free = store.read(current:p,found:[])
        check(used.pieces([],media:true,loose:true,size:store.size).filter{$0.kind == .still}.isEmpty && !free.pieces([],media:true,loose:true,size:store.size).filter{$0.kind == .still}.isEmpty,"klatki w sprzątaniu")
    }
    print("OK • Stop-klatka: ten sam kolor i kadr, także HDR, błysk, zapis, pakowanie, sprzątanie")
}
// 9. Presets of the user.
private func testShelf(_ dir:URL,_ s:Pantry) throws {
    let folder = dir.appendingPathComponent("Presety")
    var shelf = PresetShelf(folder);check(shelf.own.isEmpty && shelf.all.count==20,"pusta półka")
    let d = try s.cook(built("sport")).make(),mine = Preset(d.project,"Mój rower",Set(Preset.Keep.allCases),beats:d.beats.map{$0.t})
    check(mine.valid && mine.own && mine.shots.count==d.project.clips.count && mine.shots.contains{!$0.knots.isEmpty} && mine.shots.allSatisfy{$0.beats>0 && $0.worn?.style.id==d.project.clips[0].worn?.style.id},"zapamiętane ujęcia")
    try shelf.save(mine);let again = PresetShelf(folder);check(again.own==[mine] && again.all.count==21,"odczyt")
    // The same length in beats gives the same cuts.
    let e = try s.cook(mine).make();check(zip(ends(d.project),ends(e.project)).allSatisfy{abs($0-$1)<0.01} && e.project.clips[0].worn==d.project.clips[0].worn,"własny preset układa tak samo")
    let few = Preset(d.project,"Tylko kolor",[.colour],beats:[]);check(few.shots.allSatisfy{$0.speed==1 && $0.tricks.isEmpty && $0.join==nil && $0.beats==0 && $0.worn != nil} && few.captions.isEmpty,"wybrane rzeczy")
    // Broken and foreign files are left alone.
    for (n,t) in ["{","[]","{\"id\":\"u-x\"}",""].enumerated() {try Data(t.utf8).write(to:folder.appendingPathComponent("zly\(n).json"))}
    var odd = mine;odd.id = "../ucieczka";try JSONEncoder().encode(odd).write(to:folder.appendingPathComponent("zly8.json"));odd.id = "u-duze";odd.shots[0].secs = 1e12;try JSONEncoder().encode(odd).write(to:folder.appendingPathComponent("zly9.json"))
    check(PresetShelf(folder).own==[mine],"uszkodzone pliki")
    // A file written by the phone.
    let phone = #"{"id":"u-0f3c","name":"Z telefonu","own":true,"taste":"best","words":"none","inOrder":false,"bars":false,"pairs":false,"voice":0,"lead":[],"captions":[],"shots":[{"beats":2,"secs":1,"speed":1,"speedEnd":1,"knots":[],"blend":0,"rush":0,"rushEnd":0,"zoom":1,"zoomEnd":1.1,"tricks":[]}]}"#
    try Data(phone.utf8).write(to:folder.appendingPathComponent("u-0f3c.json"))
    var both = PresetShelf(folder);check(Set(both.own.map{$0.name})==["Mój rower","Z telefonu"],"plik z telefonu \(both.own.map{$0.name})")
    try s.cook(both.own.first{$0.name=="Z telefonu"}!).make().project.validate()
    try both.delete(mine.id);check(both.own.count==1 && !PresetShelf(folder).own.contains{$0.id==mine.id},"usunięcie")
    check(reason{try both.save(built("fpv"))} != nil,"gotowego presetu nie da się podmienić")
    // What was seen once is kept, also when the folder disappears.
    let u = dir.appendingPathComponent("widziany.mov");try Data([1,2,3]).write(to:u);var t = Take();t.to = 1;t.score = 77;t.people = 2;t.middle = CGPoint(x:0.25,y:0.75)
    check(Seen.get(u.path)==nil,"nieobejrzany");Seen.put(u.path,[t]);check(Seen.get(u.path)?.first?.score==77 && Seen.get(u.path)?.first?.middle==t.middle,"obejrzany")
    try FileManager.default.removeItem(at:Seen.folder);check(Seen.get(u.path)==nil,"bez folderu");Seen.put(u.path,[t]);check(Seen.get(u.path)?.count==1,"nowy folder")
    try Data([1,2,3,4,5]).write(to:u);check(Seen.get(u.path)==nil,"zmieniony plik")
    print("OK • własne presety: zapis, odczyt, użycie, usunięcie, uszkodzone pliki, plik z telefonu, pamięć obejrzanych")
}
// White of a caption: its middle as a part of the frame, inside a part of the picture.
private func white(_ m:Movie,_ t:Double,_ part:CGRect) throws->(n:Int,x:Double,y:Double) {
    let g = AVAssetImageGenerator(asset:m.asset);g.videoComposition = m.video;g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
    let i = try g.copyCGImage(at:time(t),actualTime:nil),w = i.width,h = i.height;var d = [UInt8](repeating:0,count:w*h*4)
    CGContext(data:&d,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i,in:CGRect(x:0,y:0,width:w,height:h))
    var n = 0,sx = 0.0,sy = 0.0
    for y in Int(part.minY*Double(h))..<Int(part.maxY*Double(h)) {for x in Int(part.minX*Double(w))..<Int(part.maxX*Double(w)) where d[(y*w+x)*4]>225 && d[(y*w+x)*4+1]>225 && d[(y*w+x)*4+2]>225 {n += 1;sx += Double(x);sy += Double(y)}}
    return (n,n==0 ? 0:sx/Double(n)/Double(w),n==0 ? 0:sy/Double(n)/Double(h))
}
// 7 and 8. Two pictures at once, with captions in their own places. Real files from here on.
private func testPair(_ dir:URL) async throws {
    let u = dir.appendingPathComponent("przed.mov"),v = dir.appendingPathComponent("po.mov")
    try await Lab.film(u,times:Lab.even(240,2000,60000),end:time(8),color:{_ in (0.6,0.1,0.1)});try await Lab.film(v,times:Lab.even(240,2000,60000),end:time(8),color:{_ in (0.1,0.1,0.6)})
    var p = Project();for x in [u,v] {p.addSource(try await Movie.probe(x))}
    for f in Format.allCases {
        p.format = f;var r = Recipe();r.preset = "przedpo";r.seconds = 15
        let c = await Cook.gather(p,r,built("przedpo"),[:]),d = try await c.serve(dir),q = d.project,tall = f == .tall
        check(q.layers.filter{$0.pane != nil}.count==2 && d.short && abs(q.length-8)<0.1 && q.titles.map{$0.text}==[tr("Przed"),tr("Po")],"dwa pola \(f) \(q.layers.count) \(q.length)")
        let m = try await Movie.make(q),a = try Lab.look(m,2,x:tall ? 0.5:0.25,y:tall ? 0.3:0.5),b = try Lab.look(m,2,x:tall ? 0.5:0.75,y:tall ? 0.8:0.5),line = try Lab.look(m,2)
        check(a.0>0.4 && a.2<0.3 && b.2>0.4 && b.0<0.3 && line.0>0.85 && line.1>0.85,"pola i linia \(f) \(a) \(b) \(line)")
        for (n,t) in q.titles.enumerated() {
            let x = t.spotX!,y = t.spotY!,s = try white(m,2,CGRect(x:max(0,x-0.2),y:max(0,y-0.05),width:0.4,height:0.1))
            check(s.n>150 && abs(s.x-x)<0.03 && abs(s.y-y)<0.02,"napis \(n) \(f): \(s) zamiast \(x) \(y)")
        }
    }
    // Titles without a place of their own stay exactly as they were.
    var o = Project();o.addSource(p.library[0]);try o.appendExcerpt(p.library[0],from:0,to:4);o.titles = [Title(text:"Góry",pin:o.pin(0)!,length:3,place:.top)]
    let raw = String(decoding:try JSONEncoder().encode(o),as:UTF8.self);check(!raw.contains("spotX") && !raw.contains("\"font\""),"stary zapis")
    check(try JSONDecoder().decode(Project.self,from:Data(raw.utf8))==o,"stary odczyt")
    var n = o;n.titles[0].spotX = 0.3;n.titles[0].spotY = 0.6;n.titles[0].font = "Georgia-Bold";try n.validate()
    check(try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(n))==n,"nowe pola");n.titles[0].spotX = 1.5;check(!n.titles[0].valid,"miejsce poza kadrem")
    // Locked tracks refuse a new film.
    var l = o;l.main.locked = true;var r = Recipe();r.preset = "fpv";let d = try await Cook.gather(l,r,built("fpv"),[:]).serve(dir);check(d.project.breaks(l) && !d.project.breaks(o),"zablokowana ścieżka")
    print("OK • Przed i po w trzech formatach, napisy w swoich miejscach, stare napisy bez zmian, blokada ścieżki")
}
