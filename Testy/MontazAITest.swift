import Foundation
import AVFoundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

@MainActor private final class Room:AssistantHost {
    var project:Project,range:Range<Double>?,shared = Set<String>(),framesAllowed = false,filtersOnCPU = true,got:Proposal?,kitchen:Kitchen?,delivery:Delivery? = Delivery()
    var proposalState:(id:UUID,state:Proposal.State)? {got.map{($0.id,.czeka)}}
    init(_ p:Project) {project = p}
    func reach() throws->Reach {Reach(project,range,shared:shared)}
    func receive(_ p:Proposal) throws {got = p}
    func log(_ t:String) {}
}
private func text(_ r:[String:Any])->String {((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""}
private func json(_ r:[String:Any])->[String:Any] {(try? JSONSerialization.jsonObject(with:Data(text(r).utf8))) as? [String:Any] ?? [:]}
private func bad(_ r:[String:Any])->Bool {r["isError"] as? Bool==true}
// Presets, groups of photos, subtitles, any order, music that goes, settings of the export.
@MainActor func testLayoutAI(_ dir:URL) async throws {
    let old = Seen.folder;Seen.folder = dir.appendingPathComponent("Obejrzane");defer {Seen.folder = old}
    Bank.home = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Baza");Bank.folder = dir.appendingPathComponent("Dzwieki")
    let film = dir.appendingPathComponent("rower.mov"),other = dir.appendingPathComponent("prywatny.mov"),song = dir.appendingPathComponent("piosenka.mov")
    try await Lab.film(film,times:Lab.even(300,2000,60000),end:time(10),hz:{_ in 440},color:{i in (0.2+0.6*Double(i%30)/30,0.4,0.3)})
    try await Lab.film(other,times:Lab.even(180,2000,60000),end:time(6),hz:{_ in 500},color:{_ in (0.3,0.4,0.6)})
    try await Lab.film(song,times:Lab.even(360,2000,60000),end:time(12),hz:{_ in 220},color:{_ in (0,0,0)})
    var photos:[Clip] = []
    for n in 0..<3 {
        let c = CGContext(data:nil,width:320,height:240,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(CGColor(red:0.2+0.25*Double(n),green:0.5,blue:0.3,alpha:1));c.fill(CGRect(x:0,y:0,width:320,height:240))
        let u = dir.appendingPathComponent("foto\(n).png"),to = CGImageDestinationCreateWithURL(u as CFURL,UTType.png.identifier as CFString,1,nil)!
        CGImageDestinationAddImage(to,c.makeImage()!,nil);CGImageDestinationFinalize(to)
        photos.append(try await Movie.probe(try await Still.make(u,in:dir.appendingPathComponent("Zdjecia"))))
    }
    let a = try await Movie.probe(film),b = try await Movie.probe(other),m = try await Movie.probe(song)
    var p = Project();for c in [a,b]+photos {p.addSource(c)};p.addMusicSource(m)
    try p.appendExcerpt(a,from:1,to:3);try p.appendExcerpt(a,from:4,to:6);try p.appendExcerpt(a,from:7,to:9);p.clips[1].join = Join(kind:.dissolve,length:0.5)
    p.titles = [Title(text:"Las",pin:Pin(clip:p.clips[2].id,src:7.5))]
    let ids = p.clips.map{$0.id},w = Room(p),s = Assistant(host:w)
    func propose(_ list:[[String:Any]]) async->[String:Any] {w.got = nil;return await s.call("zaproponuj_zmiany",["tytul":"Próba","uzasadnienie":"Test","zmiany":list,"wersja":Reach(w.project,w.range,shared:w.shared).revision])}
    func take(_ list:[[String:Any]],line:Int = #line) async->Proposal {let r = await propose(list);check(!bad(r) && w.got != nil,"przyjęte "+text(r),line:line);check(w.project==w.got!.base,"montaż bez zmian",line:line);return w.got!}
    func refused(_ what:String,_ list:[[String:Any]],_ words:String,line:Int = #line) async {let r = await propose(list);check(bad(r) && w.got==nil && text(r).contains(words),what+": "+text(r),line:line)}

    // Any order. A title goes with its clip, a transition stays at its cut.
    var q = await take([["typ":"kolejnosc","elementy":["3","1","2"]]])
    check(q.result.clips.map{$0.id}==[ids[2],ids[0],ids[1]] && q.result.clips.map{$0.join != nil}==[false,true,false] && q.result.titles==p.titles && q.result.length==p.length,"kolejność");check(q.parts==[.cuts] && q.lines==["Nowa kolejność ujęć • 3, 1, 2"],"wiersz \(q.lines)")
    q = await take([["typ":"kolejnosc","elementy":["3","2"]]]);check(q.result.clips.map{$0.id}==[ids[0],ids[2],ids[1]],"część ujęć")
    await refused("ta sama kolejność",[["typ":"kolejnosc","elementy":["1","2","3"]]],"już obowiązują");await refused("dwa razy",[["typ":"kolejnosc","elementy":["1","1"]]],"dwa razy");await refused("jedno",[["typ":"kolejnosc","elementy":["1"]]],"co najmniej dwa")
    await refused("cięte i układane",[["typ":"kolejnosc","elementy":["2","1"]],["typ":"usun_fragment","element":"1","od":0,"do":0.5]],"osobno")
    // Cuts without removing, edges, a copy.
    q = await take([["typ":"potnij","element":"1","chwile_s":[0.5,1.5]]]);check(q.result.clips.count==5 && q.result.clips.prefix(3).map{($0.end-$0.start)}.elementsEqual([0.5,1,0.5]){same($0,$1)} && same(q.result.length,p.length) && q.result.clips[0].id==ids[0],"podział")
    await refused("cięcie na brzegu",[["typ":"potnij","element":"1","chwile_s":[1.99]]],"0,05 s")
    q = await take([["typ":"brzegi","element":"2","poczatek_o_s":0.5,"koniec_o_s":-0.25]]);check(same(q.result.clips[1].start,3.5) && same(q.result.clips[1].end,5.75),"brzegi \(q.result.clips[1])");check(q.lines==["Ujęcie 2 • początek dłuższy o 0,50 s nagrania, koniec krótszy o 0,25 s nagrania"],"\(q.lines)")
    q = await take([["typ":"brzegi","element":"3","koniec_o_s":5]]);check(same(q.result.clips[2].end,a.end,0.05) && q.lines[0].contains("dłuższy o 1,00"),"zapas nagrania \(q.lines)")
    q = await take([["typ":"powiel","element":"1"]]);check(q.result.clips.count==4 && q.result.clips[1].start==1 && q.result.clips[1].id != ids[0] && q.result.clips[2].id==ids[1],"kopia")
    // Music and detached sound.
    var full = p;let tune = try full.addMusic(m,at:0);_ = try full.detachSound(1);try full.addSound(Bank.all[0],at:3,volume:0.5);full.marks = [Marker(name:"Skok",pin:Pin(clip:ids[0],src:1.5))];w.project = full
    let names = full.numbers,music = names[tune]!,own = names[full.layers.first{full.sort($0) == .z_ujecia}!.id]!
    q = await take([["typ":"usun_muzyke","element":music]]);check(!q.result.layers.contains{$0.id==tune} && q.result.layers.count==full.layers.count-1 && q.result.music==full.music && q.parts==[.sound],"muzyka schodzi z osi, plik zostaje")
    q = await take([["typ":"usun_muzyke","element":own]]);check(!q.result.layers.contains{q.result.sort($0) == .z_ujecia} && q.lines[0].contains("bez dźwięku"),"odłączony dźwięk")
    await refused("ujęcie",[["typ":"usun_muzyke","element":"1"]],"nie muzyka");if let l = full.layers.first(where:{full.sort($0) == .otoczenie}) {await refused("otoczenie",[["typ":"usun_muzyke","element":names[l.id]!]],"usun_dzwiek")}
    q = await take([["typ":"odlacz_dzwiek","element":"1"]]);check(q.result.clips[0].muted && q.result.layers.count==full.layers.count+1,"odłączenie");await refused("już odłączony",[["typ":"odlacz_dzwiek","element":"2"]],"nie ma dźwięku")
    q = await take([["typ":"usun_znacznik","nazwa":"skok"]]);check(q.result.marks.isEmpty,"znacznik");await refused("brak znacznika",[["typ":"usun_znacznik","nazwa":"inny"]],"Nie ma znacznika")
    full.layers[full.layers.firstIndex{$0.id==tune}!].locked = true;w.project = full;await refused("zablokowana muzyka",[["typ":"usun_muzyke","element":music]],"zablokowanej");w.project = p
    // Subtitles, also over clips added by the same proposal.
    let srt = "1\n00:00:00,500 --> 00:00:01,800\nPoranek\n\n2\n00:00:02,000 --> 00:00:03,500\n<i>W lesie</i>\n\n3\n00:09:00,000 --> 00:09:02,000\nZa daleko\n"
    q = await take([["typ":"napisy_srt","srt":srt]]);check(q.result.titles.map{$0.text}==["Las","Poranek","W lesie"] && q.lines==["Napisy SRT • dodane: 2, pominięte za końcem filmu albo za krótkie: 1"] && q.parts==[.text],"SRT \(q.lines)")
    w.shared = [film.path];q = await take([["typ":"napisy_srt","srt":"1\n00:00:07,000 --> 00:00:08,500\nNowe\n"],["typ":"dodaj","film":"F1","od":0,"do":3]]);check(q.result.titles.last?.text=="Nowe" && q.result.titles.last?.pin.clip==q.result.clips.last?.id,"napis nad nowym ujęciem");w.shared = []
    await refused("nie SRT",[["typ":"napisy_srt","srt":"Ala ma kota"]],"nie zawiera napisów");w.range = 0..<3;await refused("poza zakresem",[["typ":"napisy_srt","srt":"1\n00:00:04,000 --> 00:00:05,000\nX\n"]],"zakresie");w.range = nil
    q = await take([["typ":"napis","element":"1","tekst":"Dom","od":0,"do":1.5,"lagodnie":false]]);check(q.result.titles.last?.soft==false,"łagodne pojawianie")
    print("OK • AI: kolejność, podział, brzegi, kopia, muzyka z osi, znacznik, SRT")

    // Photos together. Only photos, only the marked ones.
    w.shared = Set(photos.map{$0.path}+[film.path]);let films = Reach(p,nil,shared:w.shared).films,f = films.filter{$0.clip.still}.map{$0.label},v = films.first{!$0.clip.still}!.label
    q = await take([["typ":"grupa_zdjec","filmy":f,"uklad_zdjec":"grid","co_s":0.5,"dlugosc_s":2,"po":"1"]])
    let g = q.result.clips[1];check(g.show?.kind == .grid && g.show?.photos.map{$0.path}==photos.map{$0.path} && g.show?.valid==true && same(g.length,2) && g.show!.cuts.count==4 && q.result.clips.count==4 && q.result.clips[2].id==ids[1],"grupa zdjęć \(q.lines)")
    check(!q.lines.joined().contains("foto") && q.parts==[.shots],"wiersz bez nazw plików")
    w.project = q.result;let read = json(await s.call("odczytaj_montaz",[:])),item = (read["elementy"] as! [[String:Any]])[1];check((item["grupa_zdjec"] as? [String:Any])?["uklad"] as? String=="grid","AI widzi grupę")
    q = await take([["typ":"grupa_zdjec","element":"2","uklad_zdjec":"stack"]]);check(q.result.clips[1].show?.kind == .stack && q.result.clips[1].show?.photos.count==3,"inny układ");w.project = p
    q = await take([["typ":"grupa_zdjec","filmy":f,"uklad_zdjec":"burst","po":"poczatek"]]);check(q.result.clips[0].show?.kind == .burst,"na początku")
    await refused("film w grupie",[["typ":"grupa_zdjec","filmy":[f[0],v],"uklad_zdjec":"grid"]],"to film");await refused("zwykłe ujęcie",[["typ":"grupa_zdjec","element":"1","uklad_zdjec":"grid"]],"nie grupa");await refused("nieznany układ",[["typ":"grupa_zdjec","filmy":f,"uklad_zdjec":"mix"]],"uklad_zdjec")

    // A whole film by a preset, from the marked films alone. The library, the format and the file stay.
    await refused("brak presetów",[["typ":"uloz_presetem","preset":"fpv"]],"nie ma presetów")
    var mine = Preset.built[3];mine.id = "moj";mine.name = "Tajna Zosia";mine.own = true;w.kitchen = Kitchen(own:[mine],stills:dir.appendingPathComponent("Klatki"))
    w.shared = [film.path,song.path];w.project = full;w.project.layers = w.project.layers.filter{!$0.locked}
    q = await take([["typ":"uloz_presetem","preset":"fpv","utwor":"M1","dlugosc_s":8,"tempo_ciec":"szybkie","wyglad":"noc"]])
    check(!q.result.clips.isEmpty && q.result.clips.allSatisfy{$0.path==film.path} && q.result.library.map{$0.path}==p.library.map{$0.path} && q.result.layers.contains{$0.clip.path==song.path} && q.result.length<8.7 && q.parts==[.shots],"preset \(q.lines)")
    check(q.lines[0].hasPrefix("Cały film od nowa • preset fpv") && q.shown[0].contains("„FPV”") && q.shown.contains{$0.contains("piosenka")} && !q.lines.joined().contains("piosenka"),"nazwy tylko dla użytkownika \(q.shown)")
    q = await take([["typ":"uloz_presetem","preset":"U1","filmy":["F1"],"dlugosc_s":6]]);check(q.shown[0].contains("Tajna Zosia") && !q.lines.joined().contains("Zosia"),"własny preset pod oznaczeniem");let told = json(await s.call("odczytaj_montaz",[:]));check(told["wlasne_presety"] as? String=="U1–U1","AI wie o własnych presetach")
    await refused("preset z czymś jeszcze",[["typ":"uloz_presetem","preset":"fpv"],["typ":"powiel","element":"1"]],"jedyną zmianą");await refused("nieznany",[["typ":"uloz_presetem","preset":"zosia"]],"Nie ma takiego presetu");await refused("niezaznaczony film",[["typ":"uloz_presetem","preset":"fpv","filmy":["F2"]]],"nie jest zaznaczony")
    w.range = 0..<2;await refused("zakres",[["typ":"uloz_presetem","preset":"fpv"]],"Cała oś");w.range = nil;await refused("cały utwór bez utworu",[["typ":"uloz_presetem","preset":"fpv","dlugosc_s":0]],"utwor")
    w.project = Project();for c in [a,b] {w.project.addSource(c)};q = await take([["typ":"uloz_presetem","preset":"kino"]]);check(!q.result.clips.isEmpty,"na pustej osi")

    // Settings of the export are only prepared. The montage does not change.
    w.project = p;q = await take([["typ":"ustawienia_eksportu","gotowe":"instagram"]]);check(q.delivery?.preset == .instagram && q.result==p && q.parts==[.export] && q.lines[0].contains("Instagram"),"eksport na Instagram")
    q = await take([["typ":"ustawienia_eksportu","gotowe":"wlasne","w_4k":true,"kodek":"hevc","jakosc":"najwyzsza","hdr":true,"rowna_glosnosc":false],["typ":"format","format":"9:16"]]);let d = q.delivery!
    check(d.preset == .own && d.large && d.codec == .hevc && d.quality == .top && d.bright && !d.even && q.result.format == .tall && Set(q.parts)==[.export,.frame],"własne ustawienia \(d)")
    let part = try q.taking([.frame]);check(part.delivery==nil && part.result.format == .tall,"bez ustawień eksportu")
    await refused("HDR w H.264",[["typ":"ustawienia_eksportu","kodek":"h264","hdr":true]],"hevc");await refused("to samo",[["typ":"ustawienia_eksportu","gotowe":"film_1080p"]],"już obowiązują");await refused("sprzeczne",[["typ":"ustawienia_eksportu","gotowe":"instagram","w_4k":true]],"wlasne")
    check((json(await s.call("odczytaj_montaz",[:]))["ustawienia_eksportu"] as? [String:Any])?["gotowe"] as? String=="film_1080p","AI zna ustawienia");w.delivery = nil;await refused("bez okna",[["typ":"ustawienia_eksportu","gotowe":"instagram"]],"nie ma ustawień")
    // The export window opens with the size of the montage, but never overwrites what the user accepted.
    var four = Delivery(.four);four.even = true;let usual = four.opened(four:false,kept:nil);check(usual.preset == .film && usual.even && usual.opened(four:true,kept:nil).preset == .four,"okno idzie za wielkością montażu")
    check(four.opened(four:false,kept:false).opened(four:false,kept:false)==four && four.opened(four:false,kept:true).preset == .film && Delivery(.instagram).opened(four:true,kept:nil)==Delivery(.instagram),"przyjęte ustawienia zostają także za drugim razem")
    print("OK • AI: grupy zdjęć, presety, ustawienia eksportu")
}
