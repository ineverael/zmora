import CryptoKit
import Foundation
import AVFoundation
import CoreImage
import CoreML

// FoundShelf places against exactly known ones. The limits are a little below what was measured, so a step back is noticed.
func testFoundQuality() {
    func run(_ s:DrawnScene,_ n:Int,sky:Bool)->(Marks,lost:Bool) {
        var f:[[Float]] = [],g:[[Float]] = [],look = SkyFinder(),thing:ObjectFinder?
        for i in 0..<n {
            let t = Double(i)/30,p = s.plate(t,i),q = p.half
            if sky {let m = look.next(q);f.append(SkyFinder.fine(p,m,q.w,q.h))}
            else {
                if i==0 {thing = ObjectFinder(q,s.touches);check(thing != nil,"kliknięcie: "+s.name)} else {_ = thing!.next(q)}
                f.append(Rim.fine(p,thing!.mask,q.w,q.h,reach:4))
            }
            g.append(s.truth(t))
        }
        return (Marks(f,g),thing?.lost ?? false)
    }
    // Agreement, distance of the edge and its jumping.
    let skies = [(0.995,0.4,0.4),(0.995,0.4,0.45),(0.96,1.0,1.1),(0.99,0.5,0.6),(0.90,4.6,2.4),(0.99,0.4,0.5),(0.99,0.7,0.9)]
    for (s,l) in zip(DrawnScenes.skies,skies) {let (m,_) = run(s,10,sky:true);print("niebo • \(s.name): \(m.line)");check(m.iou>l.0 && m.edge<l.1 && m.jump<l.2,"niebo: \(s.name)")}
    let none = run(DrawnScenes.bare[0],4,sky:true).0;check(none.empty==4,"las bez nieba")
    // Known and told: a bright plain wall looks the same as a white sky.
    let wall = run(DrawnScenes.bare[1],2,sky:true).0;print("niebo • \(DrawnScenes.bare[1].name): "+(wall.empty==2 ? "puste, dobrze":"bierze ścianę za niebo (znane ograniczenie)"))
    let things = [(0.99,0.3,0.4),(0.78,7.0,2.8),(0.98,0.4,0.5),(0.78,5.5,1.6),(0.96,0.5,0.8),(0.94,1.5,1.4),(0.74,7.0,3.0)]
    for (s,l) in zip(DrawnScenes.things,things) {let (m,lost) = run(s,s.name.contains("słupem") ? 45:12,sky:false);print("obiekt • \(s.name): \(m.line)");check(m.iou>l.0 && m.edge<l.1 && m.jump<l.2 && !lost,"obiekt: \(s.name)")}
    check(run(DrawnScenes.gone,42,sky:false).lost,"obiekt poza kadrem ma być zgubiony")
    // The same numbers every time.
    let a = run(DrawnScenes.things[0],3,sky:false).0,b = run(DrawnScenes.things[0],3,sky:false).0;check(a.iou==b.iou && a.jump==b.jump,"powtarzalność")
    let p = DrawnScenes.things[0].plate(0,0).half;check(ObjectFinder(p,[]) == nil && ObjectFinder(p,[.init(x:0.5,y:0.5,inside:false)]) == nil,"bez kliknięcia w obiekt")
    // A click outside takes a part away.
    var two = Plate(w:320,h:180);for i in 0..<320*180 {let x = i%320,y = i/320;if y>60,y<120,x>60,x<260 {two.l[i] = x<160 ? 0.7:0.62;two.a[i] = 0.2} else {two.l[i] = 0.3}}
    let whole = ObjectFinder(two,[.init(x:0.3,y:0.5),.init(x:0.7,y:0.5)])!.mask,left = ObjectFinder(two,[.init(x:0.3,y:0.5),.init(x:0.7,y:0.5,inside:false)])!.mask
    func at(_ m:[Float],_ x:Int)->Float {m[90*320+x]};check(at(whole,100)>0.9 && at(whole,220)>0.9 && at(left,100)>0.9 && at(left,220)<0.1,"kliknięcie odejmujące")
    print("OK • jakość masek nieba i obiektu na scenach z dokładnie znaną maską")
}
// Distance known from the drawing, in a scale that is different in every frame, as models give it.
private final class FakeDepth:DepthModel,@unchecked Sendable {
    var n = 0
    static func real(_ x:Int,_ y:Int,_ k:Int)->Float {let near:Float = hypot(Float(x-40-k),Float(y-50))<18 ? 0.5:0;return Float(y)/90*0.5+near}
    func look(_ image:CIImage,_ size:CGSize) throws->(near:[Float],w:Int,h:Int) {
        n += 1;var r = Dice(UInt64(n));let k = Float(3+4*r.next()),c = Float(r.next()*5);return ((0..<160*90).map{FakeDepth.real($0%160,$0/160,0)*k+c+Float(r.next()-0.5)*0.01*k},160,90)
    }
}
private struct TinyModel {
    // Just enough of the file format of Core ML to make a model of one step for a test.
    var d = Data()
    mutating func number(_ f:Int,_ v:UInt64) {raw(UInt64(f<<3));raw(v)}
    mutating func raw(_ x:UInt64) {var v = x;while v>127 {d.append(UInt8(v&127|128));v >>= 7};d.append(UInt8(v))}
    mutating func part(_ f:Int,_ x:Data) {raw(UInt64(f<<3|2));raw(UInt64(x.count));d.append(x)}
    static func make(_ f:(inout TinyModel)->Void)->Data {var w = TinyModel();f(&w);return w.d}
    static func text(_ s:String)->Data {Data(s.utf8)}
    // Takes a picture and gives its red plane, half as bright.
    static func model(_ w:Int,_ h:Int)->Data {
        let image = make{$0.part(1,text("image"));$0.part(3,make{$0.part(4,make{$0.number(1,UInt64(w));$0.number(2,UInt64(h));$0.number(3,20)})})}
        let out = make{$0.part(1,text("depth"));$0.part(3,make{$0.part(5,make{$0.part(1,make{$0.raw(1);$0.raw(UInt64(h));$0.raw(UInt64(w))});$0.number(2,65568)})})}
        let weights = make{x in x.part(1,make{for v:Float in [0.5,0,0] {var b = v.bitPattern.littleEndian;$0.d.append(Data(bytes:&b,count:4))}})}
        let layer = make{$0.part(1,text("one"));$0.part(2,text("image"));$0.part(3,text("depth"));$0.part(100,make{
            $0.number(1,1);$0.number(2,3);$0.number(10,1);$0.part(20,make{$0.raw(1);$0.raw(1)});$0.part(30,make{$0.raw(1);$0.raw(1)});$0.part(50,Data());$0.part(90,weights)})}
        return make{$0.number(1,1);$0.part(2,make{$0.part(1,image);$0.part(10,out)});$0.part(500,make{$0.part(1,layer)})}
    }
}
private final class Height:@unchecked Sendable {private let l = NSLock();private var a = 0.0;func up(_ x:Double) {l.lock();a = max(a,x);l.unlock()};var top:Double {l.lock();defer {l.unlock()};return a}}
func testFound(_ dir:URL) async throws {
    let s = DrawnScenes.things[0],film = dir.appendingPathComponent("pilka.mov"),fps = 10,w = DrawnScene.w,h = DrawnScene.h
    func shoot(_ s:DrawnScene,_ u:URL,_ n:Int) async throws {
        var p:[UInt8] = []
        try await Lab.film(u,times:Lab.even(n,Int64(6000/fps),6000),end:time(Double(n)/Double(fps)),size:(w,h),color:{i in p = s.picture(Double(i)/Double(fps),i);return (0,0,0)},pixel:{x,y in let i = (y*w+x)*4;return (Double(p[i])/255,Double(p[i+1])/255,Double(p[i+2])/255)})
    }
    try await shoot(s,film,42)
    let store = FoundStore(folder:dir.appendingPathComponent("P")),path = film.path;FoundShelf.shared.forget()
    func read(_ i:CIImage?,_ cpu:Bool = false)->[Float] {
        guard let i else {return []};let a = Int(i.extent.width),b = Int(i.extent.height);var p = [UInt8](repeating:0,count:a*b*4)
        (cpu ? Renderer.software:Renderer.gpu).render(i,toBitmap:&p,rowBytes:a*4,bounds:i.extent,format:.RGBA8,colorSpace:nil);return (0..<a*b).map{Float(p[$0*4])/255}
    }
    func good(_ q:Quest,_ t:Double,_ s:DrawnScene)->Double {
        let m = read(FoundShelf.shared.mask(q,path,t+0.01));return m.count==w*h ? Marks([m],[s.truth(t)]).iou:0
    }
    // Clicked in the middle of the film: the ball is there where it was drawn.
    let at = 1.2,c = [ObjectFinder.Touch(x:(290+at*150)/960,y:(280+40*sin(at*3))/540)],q = Quest.object(at,c)
    check(q.valid && !Quest(kind:.object).valid && !Quest(kind:.sky,clicks:q.clicks).valid && !Quest.object(-1,c).valid,"poprawność wskazania")
    let again = try JSONDecoder().decode(Quest.self,from:JSONEncoder().encode(q));check(again==q,"zapis wskazania")
    let one = try FoundMaker.look(CIImage(contentsOf:film) ?? CIImage(bitmapData:Data(s.picture(at,3)),bytesPerRow:w*4,size:CGSize(width:w,height:h),format:.RGBA8,colorSpace:nil),CGSize(width:w,height:h),q)
    check(Marks([read(one)],[s.truth(at)]).iou>0.97,"jedna klatka i wskazanie")
    check(FoundShelf.shared.mask(q,path,at)==nil,"jeszcze nic")
    check(try await FoundMaker.first(q,path,at,30),"klatka spod głowicy");check(good(q,at,s)>0.97,"klatka spod głowicy najpierw")
    let need = FoundStore.needs(q,path,0,4.2,rate:30);check(need.map{$0.from}==[0,2,4],"kolejność od kliknięcia \(need.map{$0.from})")
    let late = Quest.object(3,c);check(FoundStore.needs(late,path,0,4.2,rate:30).map{$0.from}==[2,4,0] && FoundStore.needs(late,path,0.5,1.5,rate:30).map{$0.from}==[2,0] && FoundStore.needs(q,path,3.9,4.2,rate:30).map{$0.from}==[0,2,4],"droga od kliknięcia do ujęcia")
    // Stopped halfway it leaves nothing behind.
    let seen = Height(),work = Task {try await FoundMaker.make(need[0],in:store){seen.up($0)}};while seen.top==0 {try await Task.sleep(nanoseconds:5_000_000)};work.cancel()
    check(await fails{try await work.value},"przerwanie");check(((try? FileManager.default.contentsOfDirectory(atPath:store.folder.path)) ?? []).isEmpty,"resztki po przerwaniu")
    check(await fails{try await FoundMaker.make(need[1],in:store)},"kawałek bez poprzedniego")
    check(await fails{try await FoundMaker.make(need[0],in:store,free:{_ in 1000})},"pełny dysk")
    let began = Date();try await FoundMaker.run(need,in:store){seen.up($0)};let took = Date().timeIntervalSince(began)
    check(store.missing(need).isEmpty && seen.top==1,"wszystkie kawałki i postęp")
    FoundShelf.shared.forget();check(FoundShelf.shared.mask(q,path,at)==nil,"zapomniane");FoundShelf.shared.load(need,store)
    var all:[Double] = [];for i in 0..<42 {all.append(good(q,Double(i)/Double(fps),s))}
    check(all.min()!>0.96,"cały film w obie strony \(all.map{Int($0*100)})");check(FoundShelf.shared.lost(need)==nil,"obiekt zgubiony bez powodu")
    // A later correction leaves the first part as it is.
    var fixed = q;let t2 = 2.9;fixed.clicks.append(.init(t:t2,touches:[.init(x:(290+t2*150)/960,y:(280+40*sin(t2*3))/540)]))
    let next = FoundStore.needs(fixed,path,0,4.2,rate:30);check(store.missing(next).map{$0.from}==[2,4],"poprawka liczy tylko dalszą część")
    try await FoundMaker.run(next,in:store);check(good(fixed,2.8,s)>0.96 && good(fixed,2.9,s)>0.96 && good(fixed,4.1,s)>0.96,"po poprawce")
    check(store.old(path,keeping:next).count==2 && store.old(path,keeping:next+need).isEmpty,"niepotrzebne pliki")
    // The sky, in pieces that must agree with each other, and an object that leaves the picture.
    let land = dir.appendingPathComponent("gory.mov");try await shoot(DrawnScenes.skies[0],land,24)
    let sky = FoundStore.needs(.sky,land.path,0,2.4,rate:30);try await FoundMaker.run(sky,in:store)
    let edge = [1.9,2.0].map{t in Marks([read(FoundShelf.shared.mask(.sky,land.path,t+0.01))],[DrawnScenes.skies[0].truth(t)])};check(edge.allSatisfy{$0.iou>0.99 && $0.edge<0.8},"niebo na styku kawałków")
    let away = dir.appendingPathComponent("wyjazd.mov");try await shoot(DrawnScenes.gone,away,18);let g = Quest.object(0,DrawnScenes.gone.touches),gn = FoundStore.needs(g,away.path,0,1.8,rate:30)
    try await FoundMaker.run(gn,in:store);let lost = FoundShelf.shared.lost(gn);check(lost != nil && abs(lost!-1.2)<0.35,"chwila zgubienia \(lost ?? -1)")
    // Depth: needs a model, and every frame in one scale.
    let deep = FoundStore.needs(.depth,land.path,0,2.4,rate:30);check(await fails{try await FoundMaker.run(deep,in:store)},"głębia bez modelu")
    try await FoundMaker.run(deep,in:store,depth:FakeDepth())
    func spot(_ t:Double,_ x:Int,_ y:Int)->Float {let m = read(FoundShelf.shared.mask(.depth,land.path,t));return m.count==w*h ? m[y*w+x]:-1}
    let far = (0..<24).map{spot(Double($0)/10+0.01,800,60)},near = (0..<24).map{spot(Double($0)/10+0.01,240,300)}
    let pulse = max(far.max()!-far.min()!,near.max()!-near.min()!);check(near.min()!-far.max()!>0.5 && pulse<0.04,"głębia w jednej skali \(pulse)")
    var plain = 0.0;do {let f = FakeDepth();var v:[Float] = [];for _ in 0..<24 {let r = try f.look(CIImage.empty(),.zero).near;v.append((r[50*160+40]-r.min()!)/8)};plain = Double(v.max()!-v.min()!)}
    // Core ML itself, with a model made here: the picture goes in the right way up and comes back whole.
    let raw = dir.appendingPathComponent("proba.mlmodel");try TinyModel.model(32,18).write(to:raw);let made = try await MLModel.compileModel(at:raw);defer {try? FileManager.default.removeItem(at:made)}
    let two = CIImage(color:CIColor(red:1,green:0,blue:0)).cropped(to:CGRect(x:0,y:90,width:160,height:90)).composited(over:CIImage(color:.black).cropped(to:CGRect(x:0,y:0,width:320,height:180)))
    let r = try PictureModel(made,units:.cpuOnly).look(two,CGSize(width:320,height:180));check(r.w==32 && r.h==18 && r.near[2*32+3]>100 && r.near[2*32+28]<1 && r.near[15*32+3]<1,"model Core ML: kierunek obrazu \(r.near[2*32+3])")
    check(PictureModel.half(0x3C00)==1 && PictureModel.half(0xC000) == -2 && PictureModel.half(0x3555)>0.333 && PictureModel.half(0x3555)<0.3334 && PictureModel.half(1)>0,"liczby połówkowe")
    // The model is fetched, checked, marked for the older system and only then used. Nothing here touches the internet.
    let spec = Data([8,8])+Data("..CoreML7..CoreML7..".utf8),paper = Data("{}".utf8)
    func hash(_ d:Data)->String {SHA256.hash(data:d).map{String(format:"%02x",$0)}.joined()}
    let pack = DepthPackage(folder:dir.appendingPathComponent("Model"),parts:[.init(name:"Manifest.json",bytes:2,sha256:hash(paper),git:nil),.init(name:DepthPackage.spec,bytes:Int64(spec.count),sha256:hash(spec),git:nil)],base:URL(string:"https://example.invalid/m/")!)
    func rest()->[String] {((try? FileManager.default.contentsOfDirectory(atPath:pack.folder.path)) ?? []).sorted()}
    check(try pack.model()==nil && !pack.ready,"model przed pobraniem")
    check(await fails{try await pack.get({u,_ in u.lastPathComponent=="Manifest.json" ? paper:spec+[1]},prepare:{_ in raw})} && !pack.ready && rest().isEmpty,"zły plik modelu odrzucony")
    check(await fails{try await pack.get({_,_ in throw URLError(.notConnectedToInternet)},prepare:{_ in raw})} && rest().isEmpty,"model bez internetu")
    var marked = Data()
    try await pack.get({u,_ in u.lastPathComponent=="Manifest.json" ? paper:spec},prepare:{marked = try Data(contentsOf:$0.appendingPathComponent(DepthPackage.spec));return try await MLModel.compileModel(at:raw)})
    check(marked==Data([8,7])+Data("..CoreML6..CoreML6..".utf8) && pack.ready && rest()==["Glebia.mlmodelc"],"model oznaczony dla macOS 13 \(rest())")
    check(DepthPackage.older(Data([8,9])+Data("CoreML7".utf8))==Data([8,9])+Data("CoreML7".utf8),"inna wersja modelu bez zmian")
    // A graphics card that counts wrongly is left out, and the check is not repeated.
    struct Bent:DepthModel {let by:Float;func look(_ i:CIImage,_ s:CGSize) throws->(near:[Float],w:Int,h:Int) {((0..<100).map{Float($0)/99+($0==50 ? by:0)},10,10)}}
    for (off,good) in [(Float(0.3),false),(0.001,true)] {
        try? FileManager.default.removeItem(at:pack.folder.appendingPathComponent("karta.txt"));var used:[MLComputeUnits] = []
        func open(_ u:URL,_ k:MLComputeUnits)->DepthModel {used.append(k);return Bent(by:k == .cpuOnly ? 0:off)}
        let a = try pack.model(open) as? Bent;check(a?.by==(good ? off:0) && used.count==2,"wybór karty lub procesora \(off)")
        used = [];let b = try pack.model(open) as? Bent;check(b?.by==(good ? off:0) && used==[good ? .all:.cpuOnly],"zapamiętany wybór \(off)")
    }
    try? FileManager.default.removeItem(at:pack.folder.appendingPathComponent("karta.txt"))
    let ours = try pack.model()?.look(two,CGSize(width:320,height:180));check(ours?.w==32 && ours?.near.count==32*18,"pobrany model liczy")
    check(DepthPackage.small.allSatisfy{$0.sha256?.count==64 || $0.git?.count==40} && DepthPackage.small.map(\.bytes).max()!<100_000_000 && DepthPackage.source.scheme=="https","opis modelu")
    // The chosen part of the distance is the same on the graphics card, on the processor and in numbers.
    let ramp = FoundShelf.picture(Data((0..<256).map{UInt8($0)}),256,1)!
    for b in [DepthBand(from:0.3,to:0.6,soft:0.3),DepthBand(from:0,to:0.4,soft:0.1),DepthBand(from:0.7,to:1,soft:1)] {
        for cpu in [false,true] {let v = read(b.image(ramp,cpu:cpu),cpu);check(v.count==256 && (0..<256).allSatisfy{abs(Double(v[$0])-b.weight(Double($0)/255))<0.012},"zakres głębi \(b) \(cpu)")}
    }
    // One picture made into a film.
    check(FoundStore.needs(.sky,path,0,5,rate:1).count==1,"zdjęcie to jeden kawałek")
    // Tidying up knows its own files and nothing else.
    try Data([1]).write(to:store.folder.appendingPathComponent("obiekt-moje.maski"))
    let f = store.files(of:[path]);check(f.used.count==5 && f.loose.count==sky.count+deep.count+gn.count && !(f.used+f.loose).contains{$0.lastPathComponent=="obiekt-moje.maski"},"lista plików \(f.used.count) \(f.loose.count)")
    let size = f.used.reduce(0){$0+((try? Data(contentsOf:$1).count) ?? 0)}
    print(String(format:"OK • wskazane miejsca: jedna klatka, całe ujęcie w obie strony, przerwanie, poprawka, zgubienie, głębia w jednej skali (skok %.3f zamiast %.2f), pliki. 42 klatki: %.1f s, najsłabsza zgodność %.1f%%, %.0f KB",pulse,plain,took,all.min()!*100,Double(size)/1000))
}
