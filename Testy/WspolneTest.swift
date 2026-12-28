import Foundation
import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

// What the Mac shares with the phone: groups of photos, moving titles, the sound bank, the user's own songs.
private func plate(_ u:URL,_ c:RGB) throws {
    let g = CGContext(data:nil,width:640,height:360,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
    g.setFillColor(CGColor(srgbRed:c.0,green:c.1,blue:c.2,alpha:1));g.fill(CGRect(x:0,y:0,width:640,height:360))
    guard let d = CGImageDestinationCreateWithURL(u as CFURL,UTType.png.identifier as CFString,1,nil) else {throw Failure.message("Obraz")}
    CGImageDestinationAddImage(d,g.makeImage()!,nil);guard CGImageDestinationFinalize(d) else {throw Failure.message("Obraz")}
}
private func ring(_ u:URL,_ seconds:Double,_ f:(Double)->Double) throws {
    let file = try AVAudioFile(forWriting:u,settings:Lab.pcm),b = AVAudioPCMBuffer(pcmFormat:AVAudioFormat(standardFormatWithSampleRate:44100,channels:1)!,frameCapacity:AVAudioFrameCount(seconds*44100))!
    b.frameLength = b.frameCapacity;for i in 0..<Int(b.frameLength) {b.floatChannelData![0][i] = Float(f(Double(i)/44100))}
    try file.write(from:b)
}
private func again(_ p:Project) throws->Project {try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(p))}
private func grid(_ m:Movie,_ t:Double) throws->[Double] {
    var out:[Double] = [];for y in stride(from:0.1,to:1,by:0.2) {for x in stride(from:0.1,to:1,by:0.1) {let c = try Lab.look(m,t,x:x,y:y);out += [c.0,c.1,c.2]}};return out
}
private func gap(_ a:[Double],_ b:[Double])->Double {var s = 0.0;for (x,y) in zip(a,b) {s += abs(x-y)};return s/Double(a.count)}

@MainActor func testShared(_ dir:URL) async throws {
    let files = FileManager.default,home = dir.appendingPathComponent("Obrazy")
    Bank.home = URL(fileURLWithPath:files.currentDirectoryPath).appendingPathComponent("Baza");Bank.folder = dir.appendingPathComponent("Dzwieki")
    let film = dir.appendingPathComponent("film.mov");try await Lab.film(film,times:Lab.even(180,2000,60000),end:time(6),size:(640,360),hz:{_ in 0},color:{_ in (0.1,0.6,0.1)})
    let red:RGB = (0.8,0.1,0.1),blue:RGB = (0.1,0.1,0.8),white:RGB = (0.9,0.9,0.9)
    var stills:[Clip] = []
    for (n,c) in [red,blue,white].enumerated() {let u = dir.appendingPathComponent("foto\(n).png");try plate(u,c);stills.append(try await Movie.probe(try await Still.make(u,in:home)))}
    var p = Project();p.addSource(try await Movie.probe(film));for s in stills {p.addSource(s)}
    try p.appendExcerpt(p.library[0],from:0,to:1);try p.appendExcerpt(stills[0],from:300,to:303);try p.appendExcerpt(stills[1],from:300,to:301)
    p.clips[1].show = Show(kind:.burst,photos:stills.map{Show.Photo(path:$0.path)},cuts:[300,301,302]);try p.validate()

    // 1. A group of photos.
    let m = try await Movie.make(p),half = try await Movie.make(p,cpu:true)
    for (t,c) in [(1.6,red),(2.6,blue),(3.6,white)] {for x in [m,half] {
        let got = try Lab.look(x,t),want = [c.0,c.1,c.2],top = want.firstIndex(of:want.max()!)!,three = [got.0,got.1,got.2]
        check(c.0==0.9 ? three.min()!>0.7:(three.firstIndex(of:three.max()!)! == top && three.max()!-three.min()!>0.4),"grupa w \(t): \(got)")
    }}
    let first = try grid(m,2.4);for k in Show.Kind.allCases {
        var q = p;q.clips[1].show?.kind = k;try q.validate();let i = try grid(try await Movie.make(q),2.4),j = try grid(try await Movie.make(q,cpu:true),2.4)
        check(k == .burst || gap(i,first)>0.01,"sposób \(k) wygląda jak seria");check(gap(i,j)<0.02,"Metal i procesor: \(k) \(gap(i,j))")
    }
    check(try again(p)==p,"grupa po zapisie");check(p.stillCount==1,"ruch tylko dla pojedynczych: \(p.stillCount)")
    var cut = p;try cut.cut(1,1.05,.split);let parts = cut.clips.filter{$0.show != nil};check(parts.count==2 && parts.allSatisfy{$0.show==p.clips[1].show},"grupa po cięciu")
    check(try gap(grid(m,2.7),grid(try await Movie.make(cut),2.7))<0.003,"cięcie zmienia grupę")
    var far = p;try far.relink(stills[2].path,to:Clip(path:"/nowe/foto2.zdjecie-0a1b2c3d.mov",start:0,end:600));check(far.clips[1].show?.photos[2].path=="/nowe/foto2.zdjecie-0a1b2c3d.mov" && far.clips[1].path==stills[0].path,"wskazane zdjęcie z grupy")
    p.repath{$0.replacingOccurrences(of:"/Obrazy/",with:"/Inne/")};check(p.clips[1].show!.photos.allSatisfy{$0.path.contains("/Inne/")},"przeniesiona grupa");p.repath{$0.replacingOccurrences(of:"/Inne/",with:"/Obrazy/")}
    print("OK • grupa zdjęć: sześć sposobów, cięcie, zapis, brakujący plik")

    // 2. Titles that move.
    var words = Project(clips:[p.clips[0]]);words.clips[0].end = 6
    _ = try words.addTitle("ZMORA RUSZA",at:1,length:3);words.titles[0].size = 2;words.titles[0].soft = false;words.titles[0].place = .middle
    let calm = try await Movie.make(words),early = try grid(calm,1.1),late = try grid(calm,2.8)
    for k in Title.Move.allCases {
        var q = words;q.titles[0].move = k;check(try again(q)==q,"zapis ruchu \(k)");let x = try await Movie.make(q)
        check(try gap(grid(x,1.1),early)>0.002,"napis \(k) stoi");check(try gap(grid(x,2.8),late)<0.002,"napis \(k) nie dochodzi na miejsce")
    }
    print("OK • ruch napisów: sześć sposobów")

    // 3. Parts set aside on the phone.
    var q = words;q.picks = [Pick(film:p.library[0].id,start:1,end:2.5,ai:true)];check(try again(q).picks==q.picks && again(words).picks.isEmpty,"odłożone fragmenty")

    // 4. Real recordings.
    for s in Bank.all {let u = Bank.source(s.word)!,d = try await AVURLAsset(url:u).load(.duration).seconds;check(d>s.length-0.03 && d<s.length+0.15,"długość \(s.word) \(d) \(s.length)")}
    try words.addSound(Bank.find("uderzenie")!,at:3);let hit = words.layers[0]
    check(same(words.offset(0)+hit.at+Bank.find("uderzenie")!.peak,3,0.001) && hit.clip.path.hasPrefix(Bank.folder.path),"najmocniejszy moment \(hit.at)")
    let heard = try await Lab.hear(try await Movie.make(words));check(Lab.level(heard,2.95,3.2)>300 && Lab.level(heard,1,2.5)<30,"dźwięk z bazy \(Lab.level(heard,2.95,3.2))")
    let old = hit.clip.path,strange = "/var/mobile/Zmora/baza-uderzenie.m4a";words.repath{$0==old ? strange:$0};check(words.layers[0].clip.path==strange && words.sounded().layers[0].clip.path==old,"dźwięk z innego urządzenia")
    print("OK • baza dźwięków: \(Bank.all.count) nagrań")

    // 5. The user's own songs.
    let shelf = Tunes(folder:dir.appendingPathComponent("Utwory"),loans:dir.appendingPathComponent("Muzyka")),raw = dir.appendingPathComponent("a.wav"),foreign = dir.appendingPathComponent("b.wav")
    try ring(raw,12){t in let x = t.truncatingRemainder(dividingBy:0.5);return 0.7*sin(2 * .pi*90*x)*exp(-x*18)};try ring(foreign,4){0.2*sin(2 * .pi*300*$0)}
    let mine = try await shelf.keep(raw,name:"Lato/w górach. "),taken = try await shelf.keep(foreign,name:"Radio",recorded:true)
    let marked = await Tunes.free(mine),alien = await Tunes.free(taken);check(marked && !alien && mine.lastPathComponent.hasPrefix("Lato w górach") && mine.lastPathComponent.hasSuffix(" BPM.m4a"),"zapisany utwór \(mine.lastPathComponent)")
    var list = await shelf.all();check(list.count==2 && !files.fileExists(atPath:shelf.loans.path),"lista \(list)")
    let song = list.first{$0.url.lastPathComponent==mine.lastPathComponent}!,radio = list.first{$0.name.hasPrefix("Radio")}!
    let a = try await shelf.lend(song),b = try await shelf.lend(song),c = try await shelf.lend(radio)
    check(a==b && !Tunes.recorded(a.path) && Tunes.recorded(c.path) && Tunes.title(a.path)==song.name && Tunes.title(c.path)==radio.name,"kopie dla projektu \(a.lastPathComponent) \(c.lastPathComponent)")
    check(a.lastPathComponent.range(of:"^"+Tunes.pattern+"$",options:.regularExpression) != nil,"nazwa kopii");let sure = await Tunes.free(a);check(sure,"znacznik w kopii")
    let out = try shelf.pack(into:dir.appendingPathComponent("Paczka")),more = try shelf.pack(into:out.folder);check(out.new==2 && more.new==0 && more.folder==out.folder,"zapis całości \(out) \(more)")
    check(try files.contentsOfDirectory(atPath:out.folder.appendingPathComponent(Tunes.sounds).path).count==Bank.all.count,"dźwięki w paczce")
    let other = Tunes(folder:dir.appendingPathComponent("Utwory2"),loans:shelf.loans),got = try await other.bring([out.folder]),twice = try await other.bring([out.folder])
    check(got==(2,0,0) && twice==(0,2,0),"wczytanie \(got) \(twice)");list = await other.all();for t in list {let own = await Tunes.free(t.url);check(own==t.name.hasPrefix("Lato"),"znacznik po wczytaniu \(t.name)")}
    try shelf.rename(song,"Zima");list = await shelf.all();check(list.contains{$0.name=="Zima"} && files.fileExists(atPath:a.path),"zmiana nazwy")
    print("OK • moje utwory: zapis, kopie, paczka, wczytanie bez powtórzeń")

    // 5a. A recording straight from the system: other forms of sound, a hole and silence around the song.
    func piece(_ rate:Double,_ at:Double,_ long:Double,_ whole:Bool,_ f:(Double)->Double) throws->CMSampleBuffer {
        let n = Int(rate*long),form = AVAudioFormat(commonFormat:whole ? .pcmFormatInt16:.pcmFormatFloat32,sampleRate:rate,channels:2,interleaved:whole)!,b = AVAudioPCMBuffer(pcmFormat:form,frameCapacity:AVAudioFrameCount(n))!;b.frameLength = AVAudioFrameCount(n)
        for i in 0..<n {let v = f(at+Double(i)/rate);for c in 0..<2 {if whole {b.int16ChannelData![0][i*2+c] = Int16(v*32767)} else {b.floatChannelData![c][i] = Float(v)}}}
        var t = CMSampleTimingInfo(duration:CMTime(value:1,timescale:CMTimeScale(rate)),presentationTimeStamp:CMTime(seconds:at+500,preferredTimescale:480000),decodeTimeStamp:.invalid),out:CMSampleBuffer?
        check(CMSampleBufferCreate(allocator:nil,dataBuffer:nil,dataReady:false,makeDataReadyCallback:nil,refcon:nil,formatDescription:form.formatDescription,sampleCount:n,sampleTimingEntryCount:1,sampleTimingArray:&t,sampleSizeEntryCount:0,sampleSizeArray:nil,sampleBufferOut:&out)==noErr,"próbka")
        check(CMSampleBufferSetDataBufferFromAudioBufferList(out!,blockBufferAllocator:nil,blockBufferMemoryAllocator:nil,flags:0,bufferList:b.audioBufferList)==noErr,"dane próbki");return out!
    }
    for (rate,whole) in [(48000.0,false),(44100,true)] {
        let u = dir.appendingPathComponent("mac\(Int(rate)).caf"),tape = try Tape(u)
        // Two seconds of silence, eight of the song with a hole of 0.2 s, a second of silence.
        for k in 0..<110 where k != 60 && k != 61 {tape.add(try piece(rate,Double(k)/10,0.1,whole){t in t<2 || t>=10 ? 0:{let x = (t-2).truncatingRemainder(dividingBy:0.5);return 0.7*sin(2 * .pi*90*x)*exp(-x*18)+0.05*sin(2 * .pi*440*t)}()})}
        check(abs(tape.seconds-11)<0.05 && tape.peak>0.3 && tape.level()>0.3 && tape.level()==0 && !tape.full,"taśma \(rate) \(tape.seconds) \(tape.peak)");tape.close();tape.add(try piece(rate,11,0.1,whole){_ in 0.5});check(abs(tape.seconds-11)<0.05,"po zamknięciu")
        let got = try await shelf.catched(u,Date(timeIntervalSince1970:1_798_000_000)),d = try await AVURLAsset(url:got).load(.duration).seconds,own = await Tunes.free(got)
        check(abs(d-8)<0.12 && !own && got.lastPathComponent.hasPrefix("Nagranie ") && got.lastPathComponent.contains(" BPM"),"nagranie z Maca \(rate) \(d) \(got.lastPathComponent)")
        let there = await shelf.all(),copy = try await shelf.lend(there.first{$0.url.lastPathComponent==got.lastPathComponent}!)
        var film = Project(clips:[p.clips[0]]);film.clips[0].end = 4;let sound = try await Movie.probeSound(copy);film.addMusicSource(sound);try film.addMusic(sound,at:0);check(film.layers[0].guide,"nagranie tylko do montażu")
    }
    let still = dir.appendingPathComponent("cisza.caf"),none = try Tape(still);for k in 0..<20 {none.add(try piece(48000,Double(k)/10,0.1,false){_ in 0})};none.close()
    let before = await shelf.all().count;do {_ = try await shelf.catched(still);check(false,"cisza zapisana")} catch {};let after = await shelf.all().count;check(before==after,"cisza w utworach")
    print("OK • nagranie z Maca: dwie postaci dźwięku, dziura, ucięta cisza, tylko do montażu")

    // 6. Music that is only for editing goes to the file when the user wants it.
    var tune = Project(clips:[p.clips[0]]);tune.clips[0].end = 4;let s = try await Movie.probeSound(foreign);tune.addMusicSource(s);_ = try tune.addMusic(s,at:0);tune.layers[0].guide = true
    let quiet = try await Lab.hear(try await Movie.make(tune)),loud = try await Lab.hear(try await Movie.make(tune.tuned));check(Lab.level(quiet,1,2)<5 && Lab.level(loud,1,2)>1000 && tune.layers[0].guide,"muzyka z montażu")
    print("OK • muzyka z montażu")

    // 7. A recipe with photos, sounds and without blur.
    var base = Project();for s in stills {base.addSource(s)}
    for (n,c) in [red,blue,white,red,blue].enumerated() {let u = dir.appendingPathComponent("wiecej\(n).png");try plate(u,(c.0*0.8,c.1*0.8,c.2));base.addSource(try await Movie.probe(try await Still.make(u,in:home)))}
    let preset = Preset.built.first{$0.id=="fpv"}!
    for w in Way.allCases {
        var r = Recipe();r.preset = preset.id;r.way = w;r.seconds = 15;r.sounds = true;r.blur = false;let d = try await Cook.gather(base,r,preset,[:]).make().project;try d.validate()
        let groups = d.clips.compactMap{$0.show};check(w == .single || w == .punch ? groups.isEmpty:!groups.isEmpty,"układ \(w): \(groups.count) grup")
        check(w == .mix || groups.allSatisfy{$0.kind==w.kind},"inny układ niż \(w)");check(d.clips.allSatisfy{$0.blend==0 && $0.rush==0} && d.layers.contains{Bank.at($0.clip.path) != nil},"dodatki presetu \(w)")
    }
    print("OK • układy zdjęć w presetach: \(Way.allCases.count)")
}
