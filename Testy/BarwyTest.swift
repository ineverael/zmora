import Foundation
import AVFoundation
import simd

private func far(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->Double {let d=simd_abs(a-b);return max(d.x,d.y,d.z)}
private func hue(_ c:SIMD3<Double>)->Double {let p=Bands.plane(c),h=atan2(p.y,p.x)*180 / .pi;return h<0 ? h+360:h}
@MainActor private final class Desk:AssistantHost {
    var project:Project,got:Proposal?
    var framesAllowed:Bool {false}
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    init(_ p:Project){project=p}
    func reach() throws->Reach {Reach(project,nil)}
    func receive(_ p:Proposal) throws {got=p}
    func log(_ t:String){}
}
@MainActor func testBands(_ dir:URL) async throws {
    let sky=SIMD3(0.45,0.62,0.82),skin=SIMD3(0.75,0.55,0.45),leaf=SIMD3(0.25,0.42,0.15),shirt=SIMD3(0.85,0.40,0.62)
    func g(_ i:Int,_ f:(inout Band)->Void)->Grader {var x=Grade();x.bands=Bands.set([],i,f);return Grader(x)}
    // One family changes, the others and all greys stay.
    let calm=g(5){$0.saturation = -0.8;$0.light = -0.5}
    check(far(calm(sky),sky)>0.1 && far(calm(skin),skin)<1e-9 && far(calm(leaf),leaf)<1e-9 && far(calm(shirt),shirt)<1e-9,"tylko niebo")
    let pink=g(7){$0.saturation = -0.8}
    check(far(pink(shirt),shirt)>0.1 && far(pink(sky),sky)<1e-9 && far(pink(skin),skin)<1e-9,"tylko róż")
    for i in 0...20 {let v=SIMD3(repeating:Double(i)/20);for k in 0..<8 {check(far(g(k){$0.hue=1;$0.saturation=1;$0.light=1}(v),v)<1e-9,"szarość bez zmian")}}
    let less=g(5){$0.saturation = -0.5}(sky),dark=g(5){$0.light = -1}(sky),turned=g(5){$0.hue=0.5}(sky)
    check(same(simd_dot(less,Grader.luma),simd_dot(sky,Grader.luma)) && simd_length(Bands.plane(less))<simd_length(Bands.plane(sky)),"nasycenie bez zmiany jasności")
    check(simd_dot(dark,Grader.luma)<simd_dot(sky,Grader.luma)*0.75 && same(hue(dark),hue(sky),0.01),"jasność bez zmiany odcienia")
    check(hue(turned)>hue(sky)+8 && same(simd_dot(turned,Grader.luma),simd_dot(sky,Grader.luma)),"odcień \(hue(sky)) \(hue(turned))")
    // No visible edges between neighbouring hues, even with opposite settings, nor near grey.
    var wild=Grade();wild.bands=(0..<8).map{Band(hue:$0%2==0 ? 0.5:-0.5,saturation:$0%2==0 ? 0.5:-0.5,light:$0%2==0 ? 0.4:-0.4)}
    let w=Grader(wild);var worst=0.0
    func wheel(_ h:Double,_ c:Double)->SIMD3<Double> {SIMD3((0..<3).map{k in 0.5+c*cos((h-Double(k)*120) * .pi/180)})}
    for i in 0..<1440 {worst=max(worst,far(w(wheel(Double(i)/4,0.2)),w(wheel(Double(i+1)/4,0.2))))}
    for h in stride(from:0.0,to:360,by:15) {for i in 0..<400 {worst=max(worst,far(w(wheel(h,Double(i)/2000)),w(wheel(h,Double(i+1)/2000))))}}
    check(worst<0.012,"skok koloru \(worst)")
    check(Bands.set(wild.bands,0){$0=Band()}.count==8 && Bands.set(Bands.set([],3){$0.hue=0.1},3){$0=Band()}.isEmpty,"zerowanie")
    print("OK • wybrane barwy: osobno niebo, skóra, liście i róż, bez zmiany szarości i bez skoków")

    // Sky above, wood below, pink square. Preview, export and formula agree.
    let film=dir.appendingPathComponent("kadr.mov"),tall=dir.appendingPathComponent("pion.mov")
    func scene(_ x:Double,_ y:Double)->RGB {let c=x>0.4 && x<0.6 && y>0.7 ? shirt:(y<0.5 ? sky:leaf);return (c.x,c.y,c.z)}
    try await Lab.film(film,times:Lab.even(60,2000,60000),end:time(2),size:(640,360),color:{_ in (0,0,0)},pixel:{x,y in scene(Double(x)/640,Double(y)/360)})
    try await Lab.film(tall,times:Lab.even(60,2000,60000),end:time(2),size:(180,320),color:{_ in (0,0,0)},pixel:{x,y in scene(Double(x)/180,Double(y)/320)})
    let a=try await Movie.probe(film),b=try await Movie.probe(tall)
    var p=Project();p.addSource(a);p.addSource(b);try p.appendExcerpt(a,from:0,to:2);try p.appendExcerpt(b,from:0,to:2)
    let plain=p
    var look=Grade();look.bands=Bands.set(Bands.set([],5){$0.saturation=0.3;$0.light = -0.6},7){$0.hue=0.4;$0.saturation = -0.5}
    p.clips[0].grade=look
    let spots=[(0.2,0.2),(0.2,0.8),(0.5,0.85)]
    let gpu=try await Movie.make(p,preview:true),cpu=try await Movie.make(p,preview:true,cpu:true),none=try await Movie.make(plain)
    let out=dir.appendingPathComponent("barwy.mov");try await Movie.make(p).export(out,protecting:Array(p.paths))
    for (x,y) in spots {
        func v(_ c:RGB)->SIMD3<Double> {SIMD3(c.0,c.1,c.2)}
        let raw=v(try Lab.look(none,0.5,x:x,y:y)),m=v(try Lab.look(gpu,0.5,x:x,y:y)),c=v(try Lab.look(cpu,0.5,x:x,y:y)),e=v(try Lab.look(AVURLAsset(url:out),0.5,x:x,y:y))
        check(far(m,Grader(look)(raw))<0.012 && far(m,c)<0.012 && far(m,e)<0.025,"wzór, Metal, CPU i eksport \(raw) \(m) \(c) \(e)")
    }
    // Saved, read, refused by older versions, and older files still open.
    let file=dir.appendingPathComponent("barwy.lumora");try p.save(file)
    let read=try Project.open(file);check(read==p.stamped && read.version==4 && read.clips[0].grade==look,"zapis barw")
    var back=read;back.clips[0].grade=Grade();back.clips[0].grade.exposure=1;check(back.stamped.version==3,"bez barw znów format 3")
    try back.save(file)
    let old=String(decoding:try Data(contentsOf:file),as:UTF8.self).replacingOccurrences(of:"\"bands\":[],",with:"").replacingOccurrences(of:",\"bands\":[]",with:"")
    check(!old.contains("bands"),"stary zapis");try Data(old.utf8).write(to:file);check(try Project.open(file)==back.stamped,"projekt z 0.7.0")
    print("OK • barwy w podglądzie, na CPU, w eksporcie i w zapisie")

    // The assistant measures places and families, then changes the sky only.
    let desk=Desk(plain),s=Assistant(host:desk)
    func ask(_ n:String,_ d:[String:Any]) async throws->[String:Any] {
        let r=await s.call(n,d.merging(["wersja":Reach(desk.project,nil).revision]){$1}),t=((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""
        if r["isError"] as? Bool==true {throw Failure.message(t)}
        return try JSONSerialization.jsonObject(with:Data(t.utf8)) as! [String:Any]
    }
    func n(_ x:Any?)->Double {(x as? NSNumber)?.doubleValue ?? .nan}
    func rows(_ d:[String:Any],_ i:Int)->[[String:Any]] {((d["pomiary"] as! [[String:Any]])[i]["strefy"] as? [[String:Any]]) ?? []}
    let zones:[[String:Any]]=[["nazwa":"niebo","x":0,"y":0,"szerokosc":1,"wysokosc":0.4],["nazwa":"las","x":0,"y":0.6,"szerokosc":0.3,"wysokosc":0.4]]
    var r=try await ask("zmierz_obraz",["siatka":true,"strefy":zones])
    for i in 0...1 {
        let z=rows(r,i);check(z.count==14 && z[0]["strefa"] as! String=="w1k1" && z[12]["strefa"] as! String=="niebo","strefy \(z.count)")
        check(same(n(z[12]["b"]),sky.z,0.03) && same(n(z[13]["g"]),leaf.y,0.03) && same(n(z[0]["b"]),sky.z,0.03) && same(n(z[11]["r"]),leaf.x,0.03),"kolory stref, także w pionie \(z[12]) \(z[13])")
        let f=(r["pomiary"] as! [[String:Any]])[i]["barwy"] as! [String:[String:Any]]
        check(same(n(f["niebieski"]!["udzial"]),0.5,0.04) && f["rozowy"] != nil && f["czerwony"]==nil,"udział barw \(f)")
    }
    let change:[String:Any]=["barwy":["niebieski":["jasnosc":-0.6]]]
    r=try await ask("zmierz_obraz",["elementy":["1"],"strefy":zones,"korekcja":change])
    let z=rows(r,0);check(n(z[0]["jasnosc"])<simd_dot(sky,Grader.luma)-0.08 && same(n(z[1]["jasnosc"]),simd_dot(leaf,Grader.luma),0.03) && desk.project==plain,"próba tylko na niebie")
    _=try await ask("zaproponuj_zmiany",["tytul":"Niebo","uzasadnienie":"Za jasne","zmiany":[["typ":"kolor","element":"1","korekcja":change]]])
    check(desk.got!.lines==["Ujęcie 1 • Barwy: niebieski: jasność +0.00 → -0.60"] && desk.got!.result.clips[0].grade.bands[5].light == -0.6,"propozycja barwy \(desk.got!.lines)")
    for wrong in [["strefy":[["x":0.8,"y":0,"szerokosc":0.5,"wysokosc":0.5]]],["strefy":[["x":0,"y":0,"szerokosc":0.01,"wysokosc":0.5]]],["siatka":3.5],["korekcja":["barwy":["bezowy":["odcien":0]]]],["korekcja":["barwy":["zielony":["odcien":2]]]]] as [[String:Any]] {
        check(await fails{_=try await ask("zmierz_obraz",wrong)},"przyjęto \(wrong)")
    }
    print("OK • asystent mierzy strefy i barwy, zmienia samo niebo")
}
