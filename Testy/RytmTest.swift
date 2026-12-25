import Foundation
import AVFoundation
// Music made in code, with known beats.
struct Tune {
    static let hz = 44100.0
    var s:[Float]
    private var seed:UInt64 = 11
    init(_ long:Double) {s=[Float](repeating:0,count:Int(long*Tune.hz))}
    mutating func dice()->Double {seed=seed &* 6364136223846793005 &+ 1442695040888963407;return Double(seed>>33)/Double(1<<31)*2-1}
    mutating func add(_ t:Double,_ long:Double,_ f:(Double)->Double) {
        let a=Int(t*Tune.hz);for i in 0..<Int(long*Tune.hz) where a+i>=0 && a+i<s.count {s[a+i]+=Float(f(Double(i)/Tune.hz))}
    }
    mutating func click(_ t:Double,_ v:Double=0.7) {add(t,0.03){v*sin(2 * .pi*1500*$0)*exp(-$0*150)}}
    mutating func kick(_ t:Double,_ v:Double=0.9) {add(t,0.25){x in v*sin(2 * .pi*(50*x+4*(1-exp(-x*30))))*exp(-x*14)}}
    mutating func snare(_ t:Double,_ v:Double=0.6) {var r=[Double]();for _ in 0..<8000 {r.append(dice())};add(t,0.18){x in v*(0.7*r[min(7999,Int(x*Tune.hz))]+0.3*sin(2 * .pi*190*x))*exp(-x*22)}}
    mutating func hat(_ t:Double,_ v:Double=0.12) {var r=[Double](),old=0.0;for _ in 0..<2300 {let d=dice();r.append(d-old);old=d};add(t,0.05){x in v*r[min(2299,Int(x*Tune.hz))]*exp(-x*80)}}
    mutating func chord(_ a:Double,_ b:Double,_ v:Double=0.12) {add(a,b-a){x in v*(sin(2 * .pi*220*x)+sin(2 * .pi*277.2*x)+sin(2 * .pi*329.6*x)+0.5*sin(2 * .pi*880*x)+0.4*sin(2 * .pi*1760*x))}}
    mutating func noise(_ v:Double) {for i in s.indices {s[i]+=Float(v*dice())}}
    // Hard, fast compression: level stays almost flat.
    mutating func squash() {
        var e=0.05
        for i in s.indices {let x=Double(s[i]);e=max(abs(x),e*0.9994);s[i]=Float(tanh(x/max(0.03,e)*1.5)*0.85)}
    }
}
extension Tune {
    func write(_ url:URL) throws {
        var d=Data();func put<T:FixedWidthInteger>(_ v:T) {withUnsafeBytes(of:v.littleEndian){d.append(contentsOf:$0)}}
        let n=UInt32(s.count*2),hz=UInt32(Tune.hz)
        d.append(contentsOf:Array("RIFF".utf8));put(36+n);d.append(contentsOf:Array("WAVEfmt ".utf8));put(UInt32(16));put(UInt16(1));put(UInt16(1));put(hz);put(hz*2);put(UInt16(2));put(UInt16(16))
        d.append(contentsOf:Array("data".utf8));put(n)
        s.map{Int16(max(-1,min(1,$0))*32000)}.withUnsafeBytes{d.append(contentsOf:$0)}
        try d.write(to:url)
    }
}
private func grid(_ bpm:Double,_ first:Double,_ long:Double)->[Double] {stride(from:first,to:long-0.1,by:60/bpm).map{$0}}
private func drums(_ g:[Double],_ long:Double)->Tune {
    var t=Tune(long);t.chord(0,long)
    for (i,x) in g.enumerated() {if i%2==0 {t.kick(x)} else {t.snare(x)}}
    t.squash();return t
}
@MainActor private final class Desk:AssistantHost {
    var project:Project,range:Range<Double>?,framesAllowed=false,filtersOnCPU=false,notes:[String]=[],later:(()->Void)?
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    init(_ p:Project){project=p}
    func reach() throws->Reach {let r=Reach(project,range);later?();later=nil;return r}
    func receive(_ p:Proposal) throws {}
    func log(_ t:String){notes.append(t)}
}
private func memory()->Double {
    var i=task_vm_info_data_t(),n=mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size/4)
    _=withUnsafeMutablePointer(to:&i){$0.withMemoryRebound(to:integer_t.self,capacity:Int(n)){task_info(mach_task_self_,task_flavor_t(TASK_VM_INFO),$0,&n)}}
    return Double(i.phys_footprint)/1_048_576
}
@MainActor func testRhythm(_ dir:URL) async throws {
    var number=0
    func curves(_ t:Tune) async throws->(Beats.Curves,URL) {
        number+=1;let u=dir.appendingPathComponent("muzyka\(number).wav");try t.write(u);return (try await Rhythm.shared.curves(u.path),u)
    }
    // Every wanted beat is found, nothing is added, and there is no constant shift.
    func right(_ what:String,_ t:Tune,_ want:[Double],tempo:Double?,limit:Double=0.03) async throws->Beats.Found {
        let f=Beats.find(try await curves(t).0,from:0,to:Double(t.s.count)/Tune.hz)
        guard f.reason==nil else {check(false,"\(what): \(f.reason!)");return f}
        let e=want.map{w in f.beats.map{$0-w}.min{abs($0)<abs($1)}!},shift=e.sorted()[e.count/2]
        check(e.allSatisfy{abs($0)<limit} && abs(shift)<0.008 && f.beats.count==want.count,"\(what): błąd \(e.map{abs($0)}.max()!) przesunięcie \(shift) uderzeń \(f.beats.count) z \(want.count)")
        if let tempo {check(abs(f.tempo-tempo)<0.5,"\(what): tempo \(f.tempo)")}
        return f
    }
    for b in [85.0,120,170] {
        let g=grid(b,0.17,30);var t=Tune(30);for x in g {t.click(x)}
        _=try await right("kliknięcia \(b)",t,g,tempo:b)
        let f=try await right("perkusja \(b)",drums(g,30),g,tempo:b)
        check(b==85 || f.other.map{abs($0-b/2)<1}==true,"drugie tempo \(f.other ?? 0)")
    }
    print("OK • rytm: kliknięcia i mocno skompresowana perkusja przy 85, 120 i 170")
    // Bars, also when the music begins in the middle of one.
    for first in 0..<4 {
        let g=grid(100,0.3,32);var t=Tune(32);t.chord(0,32)
        for (i,x) in g.enumerated() {t.kick(x,i%4==first ? 1:0.4);t.snare(x,0.2)}
        let f=try await right("akcent \(first)",t,g,tempo:100)
        check(abs(f.bars[0]-g[first])<0.03 && f.barSure>0.2 && zip(f.bars,f.bars.dropFirst()).allSatisfy{abs($1-$0-2.4)<0.05},"początek taktu \(first): \(f.bars.prefix(2)) \(f.barSure)")
    }
    var x=0.2,g:[Double]=[];while x<39.8 {g.append(x);x+=60/(100+6*x/40)}
    var t=Tune(40);for x in g {t.click(x)}
    _=try await right("tempo rosnące",t,g,tempo:nil,limit:0.04);_=try await right("perkusja rosnąca",drums(g,40),g,tempo:nil,limit:0.04)
    g=grid(120,0.25,32);t=Tune(32)
    for (i,x) in g.enumerated() {t.hat(x,0.3);if x>8 {if i%2==0 {t.kick(x)} else {t.snare(x)}}};t.chord(16.25,32,0.2)
    let f=try await right("wejścia",t,g,tempo:120)
    check(f.entries.count==2 && abs(f.entries[0].0-8.25)<0.03 && abs(f.entries[1].0-16.25)<0.03,"mocne wejścia \(f.entries)")
    print("OK • rytm: początek taktu, rosnące tempo, mocne wejścia")
    // No rhythm is said plainly.
    var none:[(String,Tune)]=[("cisza",Tune(30))]
    t=Tune(30);t.noise(0.3);none.append(("szum",t))
    for s in 0..<5 {t=Tune(30);for _ in 0..<s*7 {_=t.dice()};var y=0.4;while y<29 {t.click(y);y+=0.65+0.45*t.dice()};none.append(("nierówne \(s)",t))}
    for (what,t) in none {let f=Beats.find(try await curves(t).0,from:0,to:30);check(f.reason != nil && f.beats.isEmpty,"zmyślony rytm: \(what) \(f.tempo) \(f.sure)")}

    // On the timeline: moved, with a cut beginning and slowed down.
    let film=dir.appendingPathComponent("obraz.mov"),music=dir.appendingPathComponent("tajna-muzyka.wav")
    try await Lab.film(film,times:Lab.even(60,20000,60000),end:time(20),size:(160,90),color:{_ in (0.4,0.4,0.4)})
    g=grid(110,0.4,30);t=Tune(30);for x in g {t.click(x,0.8)};try t.write(music)
    let a=try await Movie.probe(film)
    var p=Project();p.addSource(a);try p.appendExcerpt(a,from:0,to:20)
    let id=try p.addMusic(try await Movie.probeSound(music),at:2.4),k=p.layers.firstIndex{$0.id==id}!
    p.layers[k].clip.start=1.3;p.layers[k].clip.speed=0.8;p.layers[k].clip.speedEnd=0.8
    let desk=Desk(p),s=Assistant(host:desk)
    func ask(_ element:String="D1",version:String?=nil) async->(String,[String:Any]) {
        let r=await s.call("zmierz_rytm",["wersja":version ?? Reach(desk.project,desk.range).revision,"element":element]),t=((r["content"] as! [[String:Any]])[0]["text"] as! String)
        return (t,(try? JSONSerialization.jsonObject(with:Data(t.utf8))) as? [String:Any] ?? [:])
    }
    func beats(_ d:[String:Any])->[Double] {(d["uderzenia_s"] as? [NSNumber] ?? []).map{$0.doubleValue}}
    let (words,d)=await ask(),want=g.filter{$0>1.3}.map{2.4+($0-1.3)/0.8}.filter{$0<20}
    check(beats(d).count==want.count && zip(beats(d),want).allSatisfy{abs($0-$1)<0.03} && abs((d["tempo"] as! NSNumber).doubleValue-88)<0.5,"czasy na osi "+words)
    check(!words.contains("tajna") && !words.contains(dir.path) && desk.notes.last=="Zmierzono rytm: D1","nazwa pliku lub brak wpisu")
    let out=dir.appendingPathComponent("wynik.mov");try await Movie.make(p).export(out,protecting:Array(p.paths))
    // Heard in the exported file: the moment each click has grown to half.
    let m=try await MediaCache.shared.get(out.path),reader=try AVAssetReader(asset:m.asset)
    let o=AVAssetReaderTrackOutput(track:m.audio!,outputSettings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:44100,AVNumberOfChannelsKey:1,AVLinearPCMBitDepthKey:32,AVLinearPCMIsFloatKey:true,AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false])
    reader.add(o);reader.startReading()
    var wave=[Float](repeating:0,count:44100*21)
    while let b=o.copyNextSampleBuffer() {
        guard let q=CMSampleBufferGetDataBuffer(b) else {continue}
        let n=CMBlockBufferGetDataLength(q)/4,at=Int(CMSampleBufferGetPresentationTimeStamp(b).seconds*44100);var part=[Float](repeating:0,count:n)
        CMBlockBufferCopyDataBytes(q,atOffset:0,dataLength:n*4,destination:&part)
        for (j,v) in part.enumerated() where at+j>=0 && at+j<wave.count {wave[at+j]=v}
    }
    let heard=beats(d).filter{$0>2.6 && $0<19.8}.map{b->Double in
        let from=Int((b-0.12)*44100),loud=stride(from:0,to:10584,by:88).map{j in wave[from+j..<from+j+88].reduce(Float(0)){max($0,abs($1))}},top=loud.max()!
        return b-0.12+Double(loud.firstIndex{$0>top*0.5}!)*88/44100-b
    }
    let worst=heard.map{abs($0)}.max()!
    check(heard.count>20 && worst<0.03,"uderzenia w eksporcie \(heard)")
    print("OK • rytm na osi: przesunięta, przycięta i zwolniona muzyka, eksport zgodny do "+String(format:"%.0f ms",worst*1000))

    // A narrower range shows nothing from outside, not even through the tempo.
    desk.range=6..<13
    let inside=await ask().1
    check(beats(inside).count==want.filter{(6..<13).contains($0)}.count && beats(inside).allSatisfy{(6..<13).contains($0)},"uderzenia spoza zakresu \(beats(inside))")
    let changed=dir.appendingPathComponent("inna.wav"),low=p.layers[k].clip.source(at:3.6),high=p.layers[k].clip.source(at:10.6)
    var other=t;for i in other.s.indices where Double(i)/Tune.hz<low || Double(i)/Tune.hz>high {other.s[i]=0}
    for x in grid(171,0.1,30) where x<low-0.1 || x>high+0.05 {other.click(x,0.9)}
    try other.write(changed)
    var twin=p;twin.layers[k].clip.path=changed.path;desk.project=twin
    let same=await ask().1
    check(beats(same)==beats(inside) && NSDictionary(dictionary:same).isEqual(to:inside.merging(["wersja":same["wersja"]!]){$1}),"wynik zależy od dźwięku spoza zakresu \(same) \(inside)")
    desk.project=p;desk.range=nil
    // Refusals.
    check(await ask(version:"stara").0.contains("się zmienił"),"stara wersja")
    desk.later={desk.project.clips[0].volume=0.5}
    check(await ask().0.contains("się zmienił"),"zmiana montażu w trakcie")
    desk.project=p
    check(await ask("D7").0.contains("Nie ma elementu"),"nieznany element");check(await ask("1").1["dzwiek"] as? String=="brak","film bez dźwięku")
    desk.project.clips[0].muted=true;check(await ask("1").1["dzwiek"] as? String=="wyciszony","wyciszony")
    t=Tune(20);t.noise(0.2);try t.write(changed);desk.project=p;desk.project.layers[k].clip=try await Movie.probeSound(changed)
    let quiet=await ask().1;check(quiet["rytm"] as? String=="nie wykryto" && quiet["powod"] is String && quiet["uderzenia_s"]==nil,"szum na osi \(quiet)")
    print("OK • rytm: zakres bez przecieku, odmowy, „nie wykryto”")

    // Four minutes: time and memory. More than 600 beats ask for a narrower range.
    g=grid(170,0.2,240);t=Tune(240);for (i,x) in g.enumerated() {if i%2==0 {t.kick(x)} else {t.snare(x)}}
    let long=dir.appendingPathComponent("dluga.wav");try t.write(long);t=Tune(0)
    let before=memory(),begin=Date();let c=try await Rhythm.shared.curves(long.path),read=Date().timeIntervalSince(begin)
    let all=Beats.find(c,from:0,to:240),spent=Date().timeIntervalSince(begin)
    check(all.beats.count==g.count && spent<8,"4 minuty: \(all.beats.count) z \(g.count), \(spent) s")
    print(String(format:"4 minuty dźwięku: %.2f s, w tym odczyt %.2f s, pamięć +%.0f MB.",spent,read,memory()-before))
    var big=Project();big.addSource(a);for _ in 0..<12 {try big.appendExcerpt(a,from:0,to:20)}
    try big.addMusic(try await Movie.probeSound(long),at:0);desk.project=big
    check(await ask().0.contains("najwyżej 600"),"za dużo uderzeń");desk.range=0..<60;check(beats(await ask().1).count>160,"węższy zakres długiej muzyki")
    print("OK • rytm: 4 minuty, limit uderzeń")
}

// A song from a phone, heard by a microphone in a room: no bass, noise, quiet, and it starts after a while.
func testListening(_ dir:URL) async throws {
    func room(_ bpm:Double,_ first:Double,_ song:Double?,_ long:Double = 26)->(Tune,[Double]) {
        let g=grid(bpm,first,long);var t=Tune(long)
        if let song {t.chord(song,long,0.1)} else {t.chord(0,long,0.1)}
        for (i,x) in g.enumerated() {if i%2==0 {t.kick(x)} else {t.snare(x)};t.hat(x);if i%4==0 {t.click(x,0.4)}}
        // A phone speaker loses what lies low.
        var low:Float=0;for i in t.s.indices {low+=(t.s[i]-low)*0.06;t.s[i]=(t.s[i]-low)*0.12}
        t.noise(0.004);return (t,g)
    }
    let u=dir.appendingPathComponent("telefon.wav")
    for (bpm,first,song) in [(96.0,3.2,3.2),(128,2.5,2.5),(140,0.3,nil as Double?)] {
        let (t,g)=room(bpm,first,song);try t.write(u);let h=try await Heard.read(u)
        check(abs(h.bpm-bpm)<0.5,"tempo \(h.bpm) zamiast \(bpm)")
        let off=g.map{w in h.beats.map{abs($0.t-w)}.min()!}.sorted();check(off[off.count*9/10]<0.035,"uderzenia \(bpm): \(off)")
        check(song==nil ? h.began==nil:abs((h.began ?? 99)-song!)<0.06,"początek \(String(describing:h.began)) zamiast \(String(describing:song))")
        // The film is longer than the recording: the beat goes on, and keeps its place.
        var p=Project();let v=dir.appendingPathComponent("film.mov")
        if !FileManager.default.fileExists(atPath:v.path) {try await Lab.film(v,times:Lab.even(120,5000,10000),end:time(60),color:{_ in (0.3,0.4,0.5)})}
        let c=try await Movie.probe(v);p.addSource(c);try p.appendExcerpt(c,from:0,to:60);p.metro=Metro();p.taps=[Tap(t:5),Tap(t:1,strong:true,path:"/muzyka.wav")]
        let n=p.hear(h,at:2);try p.validate();let mine=p.taps.filter{$0.path==nil}
        check(n==mine.count && p.metro==nil && p.taps.contains{$0.path != nil} && !mine.contains{$0.t<1.999 || $0.t>=60},"na osi \(n)")
        check(abs(mine[0].t-2)<0.06 && mine.last!.t>60-2*h.step,"od głowicy do końca \(mine[0].t) \(mine.last!.t)")
        let gaps=zip(mine,mine.dropFirst()).map{$1.t-$0.t};check(gaps.allSatisfy{abs($0-60/bpm)<0.05},"równo \(gaps.max()!)")
        check(p.rhythm.count==n,"kreski");let tail=mine.suffix(16).filter{$0.strong}.count;check((3...8).contains(tail),"mocne \(tail)")
    }
    // Cuts to what was heard: nobody asks an assistant, and every cut falls on a beat.
    do {
        let c=try await Movie.probe(dir.appendingPathComponent("film.mov"));var p=Project();p.addSource(c);try p.appendExcerpt(c,from:0,to:40)
        p.hear(Heard(beats:(0..<40).map{Project.Mark(t:1+Double($0)*0.5,strong:$0%4==0)},step:0.5,bar:4,began:1,sure:1),at:0)
        let beats=p.pulse();check(p.cutPace(beats) == .even && Project().pulse().isEmpty,"tempo dla jednego ujęcia")
        func edges(_ q:Project)->[Double] {q.clips.indices.map{q.offset($0+1)}}
        func onBeat(_ q:Project,_ strong:Bool)->Bool {edges(q).allSatisfy{e in beats.contains{abs($0.t-e)<0.051 && ($0.strong || !strong)}}}
        var counts:[Int]=[]
        for pace in [CutPace.calm,.even,.quick] {
            let r=try Proposal.rhythm(p,beats,pace);try r.result.validate();counts.append(r.result.clips.count)
            check(onBeat(r.result,pace != .quick),"\(pace) poza uderzeniem: \(edges(r.result))")
            check(r.base==p && r.result.length>20 && r.result.length<25 && same(r.result.clips[0].start,0) && same(r.result.clips.last!.end,40,0.01),"\(pace) długość \(r.result.length)")
            check(zip(r.result.clips,r.result.clips.dropFirst()).allSatisfy{$1.start-$0.end>0.25},"za mały przeskok")
            check(r.result.taps==p.taps,"rytm po cięciach")
        }
        check(counts[0]<counts[1] && counts[1]<counts[2],"gęstość \(counts)")
        // A montage of short clips keeps every clip, and only their ends move.
        var m=Project();m.addSource(c);for (a,b) in [(0.0,2.3),(5.0,8.1),(10,11.7),(20,24.6),(30,30.3)] {try m.appendExcerpt(c,from:a,to:b)}
        m.taps=p.taps;let e=try Proposal.rhythm(m,m.pulse(),.ends)
        check(m.cutPace(m.pulse()) == .ends && e.result.clips.count==5 && zip(e.result.clips,m.clips).allSatisfy{$0.id==$1.id && same($0.start,$1.start) && $0.end<=$1.end+0.001},"montaż \(e.result.clips.map{$0.length})")
        check(edges(e.result).dropLast().allSatisfy{x in beats.contains{abs($0.t-x)<0.051}},"końce ujęć \(edges(e.result))")
        check(await fails{_=try Proposal.rhythm(e.result,m.pulse(),.ends)},"drugi raz to samo")
        // Under an overlay nothing goes.
        var o=m;try o.addOverlay(c,from:40,to:41.5,at:4);let kept=try Proposal.rhythm(o,o.pulse(),.ends);check(same(kept.result.clips[1].length,3.1),"ujęcie pod przebitką")
        check(await fails{_=try Proposal.rhythm(m,[],.even)},"brak rytmu przyjęty");check(await fails{_=try Proposal.rhythm(Project(),beats,.even)},"pusta oś przyjęta")
        var even=m;even.taps=(0..<30).map{Tap(t:Double($0)*0.4)};check(even.pulse().filter{$0.strong}.count==8,"takty bez mocnych uderzeń")
        print("OK • propozycja cięć do nagranej muzyki: \(counts) ujęć, każde na uderzeniu")
    }
    var hush=Tune(12);hush.noise(0.0005);try hush.write(u);check(await fails{_=try await Heard.read(u)},"cisza przyjęta")
    var talk=Tune(12);talk.noise(0.2);try talk.write(u);check(await fails{_=try await Heard.read(u)},"szum przyjęty")
    let (t,_)=room(120,0.5,0.5,5);try t.write(u);check(await fails{_=try await Heard.read(u)},"za krótkie przyjęte")
    var empty=Project();check(empty.hear(Heard(beats:[.init(t:1,strong:true),.init(t:1.5,strong:false)],step:0.5,bar:4,began:nil,sure:1),at:0)==2 && empty.taps.map{$0.t}==[0,0.5],"pusta oś")
    print("OK • rytm z mikrofonu: cichy telefon z szumem, początek utworu, dalszy ciąg do końca filmu, odmowy")
}
