import Foundation
import AVFoundation
import CoreImage
import simd

private let patches:[RGB] = [(0.05,0.05,0.05),(0.2,0.2,0.2),(0.4,0.4,0.4),(0.6,0.6,0.6),(0.8,0.8,0.8),(0.95,0.95,0.95),
    (0.7,0.2,0.2),(0.2,0.6,0.2),(0.2,0.2,0.7),(0.7,0.7,0.2),(0.2,0.6,0.7),(0.75,0.55,0.45)]
private func v(_ c:RGB)->SIMD3<Double> {SIMD3(c.0,c.1,c.2)}
private func far(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->Double {let d = simd_abs(a-b);return max(d.x,d.y,d.z)}
func testColor(_ dir:URL) async throws {
    // The maths of every tool, on its own.
    func g(_ f:(inout Grade)->Void)->Grader {var x = Grade();f(&x);return Grader(x)}
    let grey = SIMD3(repeating:0.4),skin = SIMD3(0.75,0.55,0.45)
    check(far(Grader(Grade())(skin),skin)<1e-9,"neutralna korekcja")
    check(same(pow(g{$0.exposure=1}(grey).x,2.4),2*pow(0.4,2.4),1e-6),"ekspozycja o 1 EV")
    let warm = g{$0.temperature=0.5}(grey),magenta = g{$0.tint=0.5}(grey)
    check(warm.x>0.4 && warm.z<0.4 && magenta.y<0.4,"balans bieli")
    let c = g{$0.contrast=0.5};check(c(SIMD3(repeating:0.7)).x>0.7 && c(SIMD3(repeating:0.2)).x<0.2 && same(c(SIMD3(repeating:0.435)).x,0.435),"kontrast")
    let sh = g{$0.shadows=1},hi = g{$0.highlights = -1}
    check(sh(SIMD3(repeating:0.15)).x>0.2 && same(sh(SIMD3(repeating:0.95)).x,0.95,0.001) && hi(SIMD3(repeating:0.9)).x<0.75 && same(hi(SIMD3(repeating:0.3)).x,0.3,0.001),"cienie i światła")
    let grays = g{$0.saturation = -1}(skin);check(same(grays.x,grays.y) && same(grays.x,simd_dot(skin,Grader.luma)),"nasycenie")
    check(g{$0.lift.level=0.5}(SIMD3(repeating:0)).x>0.1 && same(g{$0.lift.level=0.5}(SIMD3(repeating:1)).x,1) && g{$0.gain.level = -0.5}(SIMD3(repeating:1)).x<0.8
        && g{$0.gamma.level=0.5}(grey).x>0.45 && same(g{$0.gamma.level=0.5}(SIMD3(repeating:1)).x,1),"koła: jasność")
    let tinted = g{$0.gain.x=0.5}(grey);check(tinted.x>tinted.y && tinted.y==tinted.z,"koło: czerwień w prawo")
    // No tool may reverse tones.
    for x in [-1.0,1] {for f in [{(q:inout Grade) in q.shadows=x},{q in q.highlights=x},{q in q.contrast=x},{q in q.shadows=x;q.highlights = -x}] {
        let t = g(f);var last = -1.0
        for i in 0...200 {let y = t(SIMD3(repeating:Double(i)/200)).x;check(y>=last-1e-9,"odwrócone tony \(x) \(i)");last = y}
    }}
    let curve = Curve([Dot(x:0,y:0),Dot(x:0.25,y:0.15),Dot(x:0.75,y:0.9),Dot(x:1,y:1)])
    check(same(curve(0.25),0.15,0.001) && same(curve(0.75),0.9,0.001) && (0..<1000).allSatisfy{curve(Double($0)/1000)<=curve(Double($0+1)/1000)+1e-9},"krzywa")
    print("OK • ekspozycja, balans, kontrast, światła, cienie, nasycenie, koła, krzywe")

    // LUT: red and blue swapped, uneven size.
    let n = 17
    var text = "TITLE \"zamiana\"\n# komentarz\nLUT_3D_SIZE \(n)\nDOMAIN_MIN 0 0 0\nDOMAIN_MAX 1 1 1\n"
    for b in 0..<n {for gr in 0..<n {for r in 0..<n {text += "\(Double(b)/16) \(Double(gr)/16) \(Double(r)/16)\n"}}}
    let cube = dir.appendingPathComponent("zamiana.cube");try Data(text.utf8).write(to:cube)
    let folder = dir.appendingPathComponent("LUT")
    let kept = try Luts.keep(cube,in:folder),twice = try Luts.keep(cube,in:folder)
    try FileManager.default.removeItem(at:cube)
    check(kept==twice && Luts.title(kept)=="zamiana","kopia LUT \(kept)")
    let swap = g{$0.lut=kept},half = g{$0.lut=kept;$0.lutAmount=0.5}
    check(far(swap(skin),SIMD3(0.45,0.55,0.75))<0.001 && same(half(skin).x,0.6,0.001),"LUT")
    for bad in ["LUT_1D_SIZE 2\n0 0 0\n1 1 1","LUT_3D_SIZE 2\n0 0 0","śmieci"] {check(await fails{_ = try Lut(bad)},"zły LUT przyjęty")}
    print("OK • LUT .cube, siła, własna kopia, uszkodzone pliki")

    // Chart of 12 patches through the real picture path.
    let chart = dir.appendingPathComponent("plansza.mov")
    try await Lab.film(chart,times:Lab.even(30,2000,60000),end:time(1),size:(1920,1080),color:{_ in red},pixel:{x,y in patches[y/540*6+x/320]})
    let clip = try await Movie.probe(chart)
    var p = Project();p.addSource(clip);try p.appendExcerpt(clip,from:0,to:1)
    func sample(_ f:(Double,Double)throws->RGB)throws->[SIMD3<Double>] {
        try (0..<12).map{v(try f((Double($0%6)+0.5)/6,(Double($0/6)+0.5)/2))}
    }
    let plain = try await Movie.make(p)
    let source = try sample{try Lab.look(plain,0.5,x:$0,y:$1)}
    for (a,b) in zip(source,patches) {check(far(a,v(b))<0.02,"plansza bez korekcji \(a) \(b)")}
    var look = Grade();look.exposure=0.4;look.temperature=0.3;look.contrast=0.2;look.highlights = -0.4;look.shadows=0.3;look.saturation=0.25
    look.lift=Wheel(x:-0.1,y:0.1,level:0.05);look.gain=Wheel(x:0.15,y:0,level:0.05);look.master=[Dot(x:0,y:0.02),Dot(x:0.5,y:0.55),Dot(x:1,y:0.98)]
    look.lut=kept;look.lutAmount=0.2
    p.clips[0].grade = look
    let grader = Grader(look)
    let gpuMovie = try await Movie.make(p,preview:true),cpuMovie = try await Movie.make(p,preview:true,cpu:true)
    let gpu = try sample{try Lab.look(gpuMovie,0.5,x:$0,y:$1)},cpu = try sample{try Lab.look(cpuMovie,0.5,x:$0,y:$1)}
    let out = dir.appendingPathComponent("kolor.mov")
    try await Movie.make(p).export(out,protecting:[chart.path])
    let sent = try sample{try Lab.look(AVURLAsset(url:out),0.5,x:$0,y:$1)}
    let proxy = try await ProxyMaker.make(chart.path,ProxyKind(),in:ProxyStore(folder:dir.appendingPathComponent("P")))
    let light = try await Movie.make(p,proxies:[chart.path:proxy],preview:true)
    let small = try sample{try Lab.look(light,0.5,x:$0,y:$1)}
    var worst = [0.0,0,0,0]
    for i in 0..<12 {
        for (k,d) in [far(gpu[i],grader(source[i])),far(gpu[i],cpu[i]),far(gpu[i],sent[i]),far(gpu[i],small[i])].enumerated() {worst[k] = max(worst[k],d)}
    }
    print("Największe różnice (z 255): wzór \(Int(worst[0]*255)), CPU–Metal \(Int(worst[1]*255)), podgląd–eksport \(Int(worst[2]*255)), oryginał–proxy \(Int(worst[3]*255))")
    check(worst[0]<0.012 && worst[1]<0.012 && worst[2]<0.025 && worst[3]<0.04,"plansza \(worst)")
    print("OK • plansza Rec.709: Metal, CPU, podgląd, eksport i proxy zgodne")

    // Compare modes belong to the preview only; grades change without rebuilding.
    gpuMovie.grades.compare = .split
    let left = v(try Lab.look(gpuMovie,0.5,x:0.25,y:0.25)),right = v(try Lab.look(gpuMovie,0.5,x:0.75,y:0.25))
    check(far(left,source[1])<0.012 && far(right,grader(source[4]))<0.012,"pół na pół")
    gpuMovie.grades.compare = .original
    check(far(v(try Lab.look(gpuMovie,0.5,x:0.25,y:0.25)),source[1])<0.012,"przed")
    gpuMovie.grades.compare = .graded
    p.clips[0].grade = Grade();gpuMovie.grades.set(p)
    check(far(v(try Lab.look(gpuMovie,0.5,x:0.25,y:0.25)),source[1])<0.012,"zmiana na żywo")
    p.clips[0].grade.lut = "/nie/ma.cube"
    check(await fails{_ = try await Movie.make(p)},"eksport bez pliku LUT")
    p.clips[0].grade = look
    let file = dir.appendingPathComponent("k.lumora");try p.save(file)
    let read = try Project.open(file);check(read==p.stamped && read.version==3,"zapis korekcji")

    // Scopes on known pictures.
    let frame = CGRect(x:0,y:0,width:1920,height:1080)
    let half2 = CIImage(color:CIColor(red:1,green:1,blue:1)).cropped(to:CGRect(x:0,y:0,width:960,height:1080)).composited(over:CIImage(color:CIColor(red:0,green:0,blue:0)).cropped(to:frame))
    let d = Scopes.measure(half2,frame),cols = ScopeData.columns
    check(d.histogram[0][0]>0.9 && d.histogram[0][127]>0.9 && d.wave[99*cols+20]>0.9 && d.wave[20]==0 && d.wave[cols-20]>0.9,"wskaźniki")
    print("OK • porównanie przed/po, zmiana na żywo, zapis, histogram i przebieg")

    // Speed of one full HD frame, including the cube of a new grade.
    var pixels:CVPixelBuffer?
    CVPixelBufferCreate(nil,1920,1080,kCVPixelFormatType_32BGRA,[kCVPixelBufferIOSurfacePropertiesKey:[:],kCVPixelBufferMetalCompatibilityKey:true] as CFDictionary,&pixels)
    let begin = Date();_ = grader.cube();let bake = Date().timeIntervalSince(begin)*1000
    p.clips[0].grade = look
    func speed(_ cpu:Bool) async throws->Double {
        let m = try await Movie.make(p,cpu:cpu),step = m.video.instructions[0] as! Step
        let context = cpu ? Renderer.software : Renderer.gpu
        var start = Date()
        for i in 0..<34 {
            if i==4 {start = Date()}
            autoreleasepool{context.render(Renderer.compose(pixels,step,frame),to:pixels!,bounds:frame,colorSpace:nil)}
        }
        return Date().timeIntervalSince(start)*1000/30
    }
    let fast = try await speed(false),slow = try await speed(true)
    var info = task_vm_info_data_t(),count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size/MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to:&info){$0.withMemoryRebound(to:integer_t.self,capacity:Int(count)){task_info(mach_task_self_,task_flavor_t(TASK_VM_INFO),$0,&count)}}
    print(String(format:"Klatka 1080p z korekcją: Metal %.1f ms, CPU %.1f ms. Nowa korekcja %.0f ms. Pamięć testu %.0f MB.",fast,slow,bake,Double(info.phys_footprint)/1_048_576))
    check(fast<33,"za wolno na 30 kl./s")
}
