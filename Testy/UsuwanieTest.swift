import Foundation
import AVFoundation
import CoreImage

// Films drawn from a formula, so the background behind an object is known exactly.
struct Scene {
    var w = 640,h = 360,times = Lab.even(75,1000,30000),deep = false,hdr = false,log = false,transform = CGAffineTransform.identity
    var back:(Double,Double,Double)->(Double,Double,Double)     // t, x, y -> brightness, two colours, 0...1
    var thing:(Double,Double,Double)->Bool = {_,_,_ in false}
    func at(_ t:Double,_ x:Double,_ y:Double)->(Double,Double,Double) {thing(t,x,y) ? ((Int(x)/6+Int(y)/6)%2==0 ? (0.75,0.35,0.7):(0.3,0.6,0.4)):back(t,x,y)}
    static let grey = (0.5,0.5)
    func film(_ u:URL) async throws->Media {
        let a = try AVAssetWriter(outputURL:u,fileType:.mov),kind = deep ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange:kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        var set:[String:Any] = [AVVideoCodecKey:deep ? AVVideoCodecType.hevc:.h264,AVVideoWidthKey:w,AVVideoHeightKey:h,AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:w*h*110]]
        let hlg = [AVVideoColorPrimariesKey:AVVideoColorPrimaries_ITU_R_2020,AVVideoTransferFunctionKey:AVVideoTransferFunction_ITU_R_2100_HLG,AVVideoYCbCrMatrixKey:AVVideoYCbCrMatrix_ITU_R_2020]
        let sdr = [AVVideoColorPrimariesKey:AVVideoColorPrimaries_ITU_R_709_2,AVVideoTransferFunctionKey:AVVideoTransferFunction_ITU_R_709_2,AVVideoYCbCrMatrixKey:AVVideoYCbCrMatrix_ITU_R_709_2]
        if !log {set[AVVideoColorPropertiesKey] = hdr ? hlg:sdr}
        if deep {set[AVVideoCompressionPropertiesKey] = [AVVideoAverageBitRateKey:w*h*110,AVVideoProfileLevelKey:"HEVC_Main10_AutoLevel"]}
        let v = AVAssetWriterInput(mediaType:.video,outputSettings:set),feed = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:v,sourcePixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:kind,kCVPixelBufferWidthKey as String:w,kCVPixelBufferHeightKey as String:h])
        v.transform = transform;v.mediaTimeScale = times[0].timescale;a.add(v);a.startWriting();a.startSession(atSourceTime:.zero)
        for c in times {
            var made:CVPixelBuffer?;CVPixelBufferCreate(nil,w,h,kind,[kCVPixelBufferIOSurfacePropertiesKey:[:]] as CFDictionary,&made);let b = made!,t = c.seconds
            // The encoder in macOS 27 refuses HLG frames without colour tags.
            if hdr && !log {for (k,v) in [(kCVImageBufferColorPrimariesKey,kCVImageBufferColorPrimaries_ITU_R_2020),(kCVImageBufferTransferFunctionKey,kCVImageBufferTransferFunction_ITU_R_2100_HLG),(kCVImageBufferYCbCrMatrixKey,kCVImageBufferYCbCrMatrix_ITU_R_2020)] {CVBufferSetAttachment(b,k,v,.shouldPropagate)}}
            CVPixelBufferLockBaseAddress(b,[]);let (w,h,deep) = (w,h,deep)
            for p in 0..<2 {
                let base = CVPixelBufferGetBaseAddressOfPlane(b,p)!,row = CVPixelBufferGetBytesPerRowOfPlane(b,p)
                DispatchQueue.concurrentPerform(iterations:h/(p+1)){y in for x in 0..<w/(p+1) {
                    let c = p==0 ? at(t,Double(x),Double(y)):at(t,Double(2*x)+0.5,Double(2*y)+0.5)
                    func put(_ i:Int,_ v:Double) {
                        if deep {(base+y*row).assumingMemoryBound(to:UInt16.self)[i] = UInt16((min(1,max(0,v))*(p==0 ? 876:896)+64).rounded())<<6}
                        else {(base+y*row).assumingMemoryBound(to:UInt8.self)[i] = UInt8((min(1,max(0,v))*(p==0 ? 219:224)+16).rounded())}
                    }
                    if p==0 {put(x,c.0)} else {put(2*x,c.1);put(2*x+1,c.2)}
                }}
            }
            CVPixelBufferUnlockBaseAddress(b,[]);while !v.isReadyForMoreMediaData {try await Task.sleep(nanoseconds:500_000)}
            check(feed.append(b,withPresentationTime:c),"zapis sceny")
        }
        v.markAsFinished();let n = times.count;a.endSession(atSourceTime:times[n-1]+(times[n-1]-times[n-2]));await a.finishWriting();check(a.status == .completed,"scena \(String(describing:a.error))");return try await Media.read(u)
    }
}
struct Shown {let t:Double,time:CMTime,w:Int,h:Int,y:[Double],u:[Double],v:[Double]}
func frames(_ u:URL,from:Double = 0,to:Double = 1e5) async throws->[Shown] {
    let m = try await Media.read(u),r = try AVAssetReader(asset:m.asset),o = AVAssetReaderTrackOutput(track:m.video!,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange]);r.add(o);r.startReading()
    var all:[Shown] = []
    while let s = o.copyNextSampleBuffer() {
        guard let b = CMSampleBufferGetImageBuffer(s) else {continue};let c = CMSampleBufferGetPresentationTimeStamp(s);if c.seconds<from-0.001 || c.seconds>to+0.001 {continue}
        CVPixelBufferLockBaseAddress(b,.readOnly);let w = CVPixelBufferGetWidth(b),h = CVPixelBufferGetHeight(b)
        func plane(_ p:Int,_ step:Int,_ off:Int,_ w:Int,_ h:Int,_ k:Double)->[Double] {let base = CVPixelBufferGetBaseAddressOfPlane(b,p)!,row = CVPixelBufferGetBytesPerRowOfPlane(b,p);var d = [Double](repeating:0,count:w*h);for y in 0..<h {let l = (base+y*row).assumingMemoryBound(to:UInt16.self);for x in 0..<w {d[y*w+x] = (Double(l[x*step+off]>>6)-64)/k}};return d}
        all.append(Shown(t:c.seconds,time:c,w:w,h:h,y:plane(0,1,0,w,h,876),u:plane(1,2,0,w/2,h/2,896),v:plane(1,2,1,w/2,h/2,896)));CVPixelBufferUnlockBaseAddress(b,.readOnly)
    }
    check(r.status == .completed,"odczyt wyniku");return all
}
// A way of an object known from a formula.
func way(_ s:Scene,_ w:Double,_ h:Double,from:Double = 0,at f:(Double)->(Double,Double,Double))->Trail {
    let t = s.times.map{$0.seconds},p = t.map(f);return Trail(from:from,width:w,height:h,times:t,xs:p.map{$0.0},ys:p.map{$0.1},sizes:p.map{$0.2},lost:nil)
}
// Error in the place of the object, and just beside it, 0...1 (root of the mean square).
func miss(_ all:[Shown],_ s:Scene,_ place:(Double)->CGRect)->(inside:Double,worst:Double,beside:Double,colour:Double) {
    var a = 0.0,n = 0.0,b = 0.0,m = 0.0,worst = 0.0,c = 0.0,k = 0.0
    for f in all {
        let r = place(f.t),o = r.insetBy(dx:-r.width*0.8,dy:-r.height*0.8);var one = 0.0,q = 0.0
        for y in max(0,Int(o.minY))..<min(f.h,Int(o.maxY)) {for x in max(0,Int(o.minX))..<min(f.w,Int(o.maxX)) {
            let i = r.contains(CGPoint(x:Double(x),y:Double(y))),want = s.back(f.t,Double(x),Double(y)),d = f.y[y*f.w+x]-want.0
            if i {one += d*d;q += 1;if x%2==0,y%2==0 {let e = s.back(f.t,Double(x)+0.5,Double(y)+0.5);c += pow(f.u[y/2*f.w/2+x/2]-e.1,2)+pow(f.v[y/2*f.w/2+x/2]-e.2,2);k += 2}}
            else if !o.insetBy(dx:r.width*0.45,dy:r.height*0.45).contains(CGPoint(x:Double(x),y:Double(y))) {b += d*d;m += 1}
        }}
        if q>0 {worst = max(worst,(one/q).squareRoot());a += one;n += q}
    }
    return ((a/max(1,n)).squareRoot(),worst,(b/max(1,m)).squareRoot(),(c/max(1,k)).squareRoot())
}
private func wood(_ x:Double,_ y:Double)->(Double,Double,Double) {let g = Wood.at(x+900,y+900);return (g,0.45+0.15*Wood.soft((x+900)/40,(y+900)/40),0.42+0.15*Wood.soft((x+300)/50,(y+300)/50))}
func erased(_ dir:URL,_ name:String,_ s:Scene,_ e:[Erase],from:Double = 0.2,to:Double? = nil,painter:Painter? = nil) async throws->(judged:(cover:Double,error:Double),all:[Shown],url:URL) {
    let u = dir.appendingPathComponent(name+".mov"),m = try await s.film(u),store = EraseStore(folder:dir.appendingPathComponent("wynik-"+name)),end = to ?? s.times.last!.seconds-0.2
    let x = try Eraser(m,e);try await x.study(0,m.range.end.seconds);let j = x.judge(0)
    let out = try await EraseMaker.make(EraseStore.Need(path:u.path,from:from,to:end,all:e),in:store,painter:painter);return (j,try await frames(out),out)
}
private func rect(_ x:Double,_ y:Double,_ w:Double,_ h:Double)->CGRect {CGRect(x:x-w/2,y:y-h/2,width:w,height:h)}
// How much neighbouring frames differ inside a place, and beside it.
private func flicker(_ all:[Shown],_ r:CGRect)->(inside:Double,beside:Double) {
    func one(_ r:CGRect)->Double {var s = 0.0,n = 0.0;for (a,b) in zip(all,all.dropFirst()) {for y in Int(r.minY)..<Int(r.maxY) {for x in Int(r.minX)..<Int(r.maxX) {let d = a.y[y*a.w+x]-b.y[y*a.w+x];s += d*d;n += 1}}};return (s/n).squareRoot()}
    return (one(r),one(r.offsetBy(dx:r.width*1.6,dy:0)))
}
private func refuses(_ f:() async throws->Void) async->String? {do {try await f();return nil} catch {return error.localizedDescription}}
@MainActor func testErase(_ dir:URL) async throws {
    // The camera passes a wall, the object goes its own way.
    var s = Scene(back:{t,x,y in wood(x+90*t,y+14*t)});func middle(_ t:Double)->(Double,Double) {(200+60*t,170+10*sin(t*3))}
    s.thing = {t,x,y in let c = middle(t);return hypot(x-c.0,y-c.1)<24};func place(_ t:Double)->CGRect {let c = middle(t);return rect(c.0,c.1,48,48)}
    let e = Erase(trail:way(s,0.08,0.14){t in let c = middle(t);return (c.0/640,c.1/360,1)},x:200/640,y:170/360,width:0.08,height:50.0/360)
    let r = try await erased(dir,"sciana",s,[e]),q = miss(r.all,s,place),before = miss(try await frames(dir.appendingPathComponent("sciana.mov")),s,place)
    check(before.inside>0.2 && r.judged.cover>0.99 && r.judged.error<0.1 && q.inside<0.009 && q.worst<0.012 && q.beside<0.008 && q.colour<0.007,"tło z innych chwil \(r.judged) \(q)")
    let m = try await Media.read(r.url);check(m.size==CGSize(width:640,height:360) && m.tagged && !m.ten,"opis pliku")
    // Exposure changes, the picture turns and grows, a film recorded on its side. The object is a tilted rectangle.
    var z = Scene(w:360,h:640,transform:CGAffineTransform(a:0,b:1,c:-1,d:0,tx:640,ty:0),back:{t,x,y in
        let a = 0.06*t,k = 1-0.04*t,u = x-180,v = y-320,c = wood((u*cos(a)-v*sin(a))*k+70*t,(u*sin(a)+v*cos(a))*k+100*t),l = 0.8+0.25*sin(t*2)
        return (0.05+(c.0-0.05)*l,c.1,c.2)})
    func spot(_ t:Double)->(Double,Double) {(170+15*t,300-40*t)}
    z.thing = {t,x,y in let c = spot(t),a = 25 * Double.pi/180,u = x-c.0,v = y-c.1;return abs(u*cos(a)+v*sin(a))<30 && abs(v*cos(a)-u*sin(a))<12}
    // Upright: x = 640-y, y = x.
    let g = Erase(trail:way(z,60.0/640,24.0/360){t in let c = spot(t);return ((640-c.1)/640,c.0/360,1)},x:(640-300)/640,y:170/360,width:26.0/640,height:62.0/360,round:false,angle:25)
    let o = try await erased(dir,"obrot",z,[g]),w = miss(o.all,z){t in let c = spot(t);return rect(c.0,c.1,54,36)}
    check(o.judged.cover>0.97 && w.inside<0.014 && w.worst<0.02 && o.all[0].w==360,"obrót, zbliżenie i jasność \(o.judged) \(w)");let t = try await Media.read(o.url).transform;check(t.b==1 && t.c == -1,"obrót pliku \(t)")
    // Two things at once, one of them passing over the other's place.
    var d = Scene(back:{t,x,y in wood(x+80*t,y)});d.thing = {t,x,y in hypot(x-300,y-120)<18 || (abs(x-120-150*t)<16 && abs(y-200)<16)}
    let two = [Erase(x:300/640,y:120/360,width:38/640.0,height:38/360.0),Erase(trail:way(d,0.05,0.09){t in ((120+150*t)/640,200/360,1)},x:120/640,y:200/360,width:34/640.0,height:34/360.0,round:false)]
    let both = try await erased(dir,"dwa",d,two),A = miss(both.all,d){_ in rect(300,120,36,36)},B = miss(both.all,d){t in rect(120+150*t,200,32,32)}
    check(A.inside<0.009 && B.inside<0.009,"dwa obiekty \(A) \(B)")
    print("OK • usuwanie: tło z innych chwil (błąd \(String(format:"%.4f",q.inside)), kodek \(String(format:"%.4f",q.beside))), kolor, zmiana jasności, obrót, przybliżenie, film pionowy, dwa obiekty")
}
@MainActor func testEraseHard(_ dir:URL) async throws {
    // A patch on a smooth sky whose light changes.
    func sky(_ t:Double,_ x:Double,_ y:Double)->(Double,Double,Double) {(0.35+0.0006*x+0.0009*y+0.1*sin(t*1.5),0.55+0.0001*x,0.45)}
    var s = Scene(back:sky);s.thing = {t,x,y in hypot(x-330-20*t,y-150)<20};func place(_ t:Double)->CGRect {rect(330+20*t,150,40,40)}
    var e = Erase(trail:way(s,0.07,0.12){t in ((330+20*t)/640,150/360,1)},x:330/640,y:150/360,width:0.07,height:0.12,way:.patch)
    let u = dir.appendingPathComponent("niebo.mov"),m = try await s.film(u),x = try Eraser(m,[e]);try await x.study(0,2.5);let fit = x.patch(0,search:true),to = x.moves[0]!;(e.fromX,e.fromY) = to
    check(fit<Verdict.fits && (abs(to.0)>0.06 || abs(to.1)>0.1),"znalezione miejsce \(fit) \(to)")
    let store = EraseStore(folder:dir.appendingPathComponent("wynik")),out = try await frames(EraseMaker.make(EraseStore.Need(path:u.path,from:0.2,to:2.3,all:[e]),in:store)),q = miss(out,s,place)
    check(q.inside<0.006 && q.worst<0.008,"łatka \(q)");let one = flicker(out,rect(350,150,30,30));check(one.inside<one.beside*1.3+0.002,"łatka nie migocze \(one)")
    // The same place is seen all the time: nothing to take the background from.
    var still = Scene(back:{_,x,y in wood(x,y)});still.thing = {_,x,y in hypot(x-300,y-180)<26}
    let v = dir.appendingPathComponent("stoi.mov");_ = try await still.film(v);let f = Erase(x:300/640,y:0.5,width:0.09,height:0.16),temp = dir.appendingPathComponent("proby")
    let t = try await EraseMaker.trial(v.path,0.2,2.3,[f],0,at:1,choose:true,into:temp);check(!t.verdict.good && t.verdict.way == .past && t.verdict.cover<0.02 && t.verdict.text.contains("nigdy nie było widać"),"nigdy nie było widać \(t.verdict)")
    // Near and far move apart: the numbers must say so.
    var deep = Scene(back:{t,x,y in let near = Wood.at(x/2+3000+140*t,y/2)>0.52;return near ? (0.9*Wood.at(x+400*t,y+2000),0.6,0.4):(0.1+0.3*Wood.at(x+40*t,y),0.4,0.5)});deep.thing = {t,x,y in hypot(x-320,y-180)<24}
    let k = dir.appendingPathComponent("warstwy.mov"),dm = try await deep.film(k),y = try Eraser(dm,[Erase(x:0.5,y:0.5,width:0.08,height:0.14)]);try await y.study(0,2.5);let bad = y.judge(0)
    check(bad.error>Verdict.fits && !Verdict(way:.past,cover:bad.cover,error:bad.error).good,"dwie warstwy \(bad)")
    // A lens spot with a camera that moves, then a still camera and an object that comes and goes: no flicker.
    var calm = Scene(back:{_,x,y in wood(x,y)});calm.thing = {t,x,y in hypot(x-100-170*t,y-180)<22}
    let c = try await erased(dir,"przejscie",calm,[Erase(trail:way(calm,0.07,0.13){t in ((100+170*t)/640,0.5,1)},x:100/640,y:0.5,width:0.075,height:0.135)]),p = miss(c.all,calm){t in rect(100+170*t,180,44,44)},w = flicker(c.all,rect(300,180,40,40))
    check(c.judged.cover>0.99 && p.inside<0.009 && w.inside<w.beside*1.4+0.003,"nieruchome tło \(p) \(w)")
    // The tracker lost the object: from there on the picture stays as it was.
    var lost = Erase(trail:way(calm,0.07,0.13){t in ((100+170*t)/640,0.5,1)},x:100/640,y:0.5,width:0.075,height:0.135);lost.trail!.lost = 1.2
    let l = try await EraseMaker.trial(dir.appendingPathComponent("przejscie.mov").path,0.2,2.3,[lost],0,at:1.5,choose:false,into:temp),after = try await frames(l.file)
    check(l.lost.map{abs($0-1.26)<0.02}==true && l.to-l.from>1.9,"zgubiony od \(String(describing:l.lost))")
    let good = miss(after.filter{$0.t>0.4 && $0.t<1.15},calm){t in rect(100+170*t,180,40,40)},stays = miss(after.filter{$0.t>1.4 && $0.t<2.3},calm){t in rect(100+170*t,180,40,40)};check(good.inside<0.02 && stays.inside>0.15,"po zgubieniu bez zmian \(good.inside) \(stays.inside)")
    print("OK • usuwanie: łatka (błąd \(String(format:"%.4f",q.inside))), tło nigdy nie widziane, dwie warstwy tła, brak migotania, zgubiony obiekt")
}
struct Brush:Painter {
    let side = 128;let calls:Calls
    final class Calls:@unchecked Sendable {var n = 0,holes:[Float] = []}
    // Fills with a pattern that is easy to recognise.
    func paint(_ p:[Float],_ hole:[Float]) async throws->[Float] {calls.n += 1;calls.holes.append(hole.reduce(0,+)/Float(hole.count));return (0..<3*side*side).map{i in hole[i%(side*side)]>0.5 ? 0.62:p[i]}}
}
@MainActor func testEraseForms(_ dir:URL) async throws {
    // Logarithmic, HLG, 10 bits, odd rates. Outside of the object nothing changes, times stay.
    let odd:[CMTime] = (0..<50).map{(i:Int)->CMTime in CMTime(value:Int64(i*1000+(i%3)*170),timescale:30000)}
    typealias Kind = (String,[CMTime],Bool,Bool,Bool)
    let kinds:[Kind] = [("film24",Lab.even(48,1001,24000),true,false,true),("hlg60",Lab.even(90,1001,60000),true,true,false),("krzywe",odd,false,false,false)]
    for (name,times,deep,hdr,log) in kinds {
        var s = Scene(times:times,deep:deep,hdr:hdr,log:log,back:{t,x,y in wood(x+110*t,y)});s.thing = {_,x,y in hypot(x-320,y-180)<18}
        let end = times.last!.seconds,r = try await erased(dir,name,s,[Erase(x:0.5,y:0.5,width:40/640.0,height:40/360.0)],from:0,to:end),was = try await frames(dir.appendingPathComponent(name+".mov")),m = try await Media.read(r.url),n = try await Media.read(dir.appendingPathComponent(name+".mov"))
        check(r.all.map{$0.time.seconds}.elementsEqual(was.map{$0.time.seconds},by:{abs($0-$1)<0.00002}),"czasy \(name) \(r.all.count) \(was.count)")
        check(m.ten==n.ten && m.hdr==n.hdr && m.tagged==n.tagged && abs(m.fps-n.fps)<0.05,"opis \(name) \(m.ten) \(m.hdr) \(m.tagged) \(m.fps), źródło \(n.ten) \(n.hdr) \(n.tagged) \(n.fps)")
        let need = SmoothStore.Need(path:r.url.path,from:0.2,to:0.5,times:2),slow = try await Media.read(SmoothMaker.make(need,in:SmoothStore(folder:dir.appendingPathComponent("wolne"))));check(slow.ten==n.ten && slow.hdr==n.hdr && slow.tagged==n.tagged,"opis zwolnienia \(name) \(slow.tagged) \(n.tagged)")
        var d = 0.0,c = 0.0
        for (a,b) in zip(r.all,was) {for y in stride(from:0,to:360,by:3) {for x in stride(from:0,to:640,by:3) {
            let u = Double(x)-320,v = Double(y)-180;guard u*u+v*v>1600 else {continue}
            let e:Double = a.y[y*640+x]-b.y[y*640+x];d += e*e;c += 1
        }}}
        let q = miss(r.all,s){_ in rect(320,180,36,36)};check((d/c).squareRoot()<0.006 && q.inside<0.011,"\(name): obok \((d/c).squareRoot()) w środku \(q)")
    }
    // Drawing: one picture for the whole clip, carried along with the background, only where nothing was ever seen.
    var s = Scene(back:{t,x,y in wood(x+20*t,y)});s.thing = {_,x,y in abs(x-300)<40 && abs(y-180)<30}
    let e = Erase(x:300/640,y:0.5,width:82/640.0,height:62/360.0,round:false,way:.drawn),calls = Brush.Calls()
    let r = try await erased(dir,"rysuj",s,[e],painter:Brush(calls:calls)),mid = r.all[r.all.count/2]
    let col = (0..<640).map{mid.y[180*640+$0]};check((1...2).contains(calls.n) && r.judged.cover>0.2 && r.judged.cover<0.8,"klatek kluczowych \(calls.n), pokrycie \(r.judged)")
    let flat = (285..<310).map{col[$0]};check(flat.max()!-flat.min()!<0.03 && abs(flat[10]-0.62)<0.03,"wymyślone w środku \(flat)")
    let edge = miss(r.all.filter{$0.t>1.6},s){t in rect(334,180,6,40)};check(edge.inside<0.03,"prawdziwe tam, gdzie było widać \(edge)")
    let f = flicker(r.all,rect(300,180,20,40));print("migotanie",f);check(f.inside<0.0075 && f.inside<f.beside,"dorysowane nie migocze \(f)")
    let need = EraseStore.Need(path:dir.appendingPathComponent("rysuj.mov").path,from:0.2,to:1,all:[e]);check(await refuses{_ = try await EraseMaker.make(need,in:EraseStore(folder:dir.appendingPathComponent("bez")))}?.contains("modelu AI")==true,"brak modelu")
    print("OK • usuwanie: LOG, HLG, 10 bitów, 23,976 i 60 kl./s, nierówne czasy, obraz obok bez zmian, dorysowanie jedną klatką kluczową")
}
@MainActor func testEraseProject(_ dir:URL) async throws {
    var s = Scene(back:{t,x,y in wood(x+90*t,y)});s.thing = {_,x,y in hypot(x-320,y-180)<22};let u = dir.appendingPathComponent("a.mov"),other = dir.appendingPathComponent("b.mov")
    _ = try await s.film(u);try await Lab.film(other,times:Lab.even(75,1000,30000),end:time(2.5),color:{_ in (0.4,0.5,0.6)})
    var p = Project();for x in [u,other] {p.addSource(try await Movie.probe(x))};try p.appendExcerpt(p.library[0],from:0.3,to:2.1);try p.appendExcerpt(p.library[1],from:0.5,to:2)
    let plain = p,store = EraseStore(folder:dir.appendingPathComponent("plynne")),smooth = SmoothStore(folder:store.folder);p.clips[0].erased = [Erase(x:0.5,y:0.5,width:50/640.0,height:50/360.0)]
    check(!p.sameCuts(plain) && p.stamped.version==15 && plain.stamped.version<14,"wersja \(p.stamped.version)")
    // Export waits, the preview shows the recording.
    check(await refuses{_ = try await Movie.make(p,fine:true,smooth:smooth)}?.contains("nie jest jeszcze usunięty")==true,"eksport czeka")
    let raw = try Lab.look(try await Movie.make(p,preview:true,smooth:smooth),0.5),was = try Lab.look(try await Movie.make(plain),0.5);check(abs(raw.1-was.1)<0.01,"podgląd przed wynikiem")
    let needs = await p.eraseNeeds();check(needs.count==1 && store.missing(needs).count==1,"potrzeba")
    // Stopping, no space, a changed film, a model that is not there: nothing half-made stays.
    func names()->[String] {(try? FileManager.default.contentsOfDirectory(atPath:store.folder.path)) ?? []}
    let stop = Task {try await EraseMaker.make(needs[0],in:store)};try await Task.sleep(nanoseconds:300_000_000);stop.cancel();let halted = await refuses{_ = try await stop.value};check(halted != nil && names().isEmpty,"przerwanie \(names())")
    let full = await refuses{_ = try await EraseMaker.make(needs[0],in:store,free:{_ in 1_000_000})};check(full?.contains("Za mało miejsca")==true && names().isEmpty,"brak miejsca")
    var last = 0.0;let file = try await EraseMaker.make(needs[0],in:store,progress:{last = max(last,$0)});check(last==1 && names().count==1 && file==store.find(needs[0])?.url,"plik");check(try await EraseMaker.make(needs[0],in:store)==file,"drugi raz bez liczenia")
    // Splitting and trimming use the same file. Colour changes make nothing new.
    var q = p;try q.cut(0,0.8,.split);q.clips[0].grade.exposure = 0.5;let same = await q.eraseNeeds();check(q.clips[1].erased==p.clips[0].erased && store.missing(same).isEmpty,"podział i kolor bez liczenia")
    q = p;q.clips[0].erased[0].grow = 0.3;check(store.missing(await q.eraseNeeds()).count==1,"inny zapas liczy od nowa")
    let clean = try Lab.look(try await Movie.make(p,fine:true,smooth:smooth),0.5),want = s.back(0.8,320,180);check(abs(clean.1-want.0)<0.06 && abs(clean.1-raw.1)>0.08,"w montażu bez obiektu \(clean) \(want) \(raw)")
    // Together with profile, style, steady picture, framing, masks, a dissolve and slow motion made of extra frames.
    q = p;q.clips[0].speed = 0.5;q.clips[0].speedEnd = 0.5;q.clips[0].smooth = true;q.clips[1].join = Join(kind:.dissolve,length:0.4);q.clips[0].grade.contrast = 0.2;q.clips[0].setFraming(Framing(zoom:1.2),.wide);q.clips[0].steady = 0.5
    q.clips[0].erased[0].grow = 0.2;check(await q.smoothNeeds(erased:store).isEmpty,"zwolnienie czeka na usunięcie");for n in store.missing(await q.eraseNeeds()) {_ = try await EraseMaker.make(n,in:store)}
    let slow = await q.smoothNeeds(erased:store);check(slow.count==1 && slow[0].path.contains("usuniete-"),"klatki z filmu bez obiektu \(slow)");_ = try await SmoothMaker.make(slow[0],in:smooth)
    let prep = PrepStore(folder:store.folder);for n in prep.missing(await q.preps()) {try await prep.make(n)}
    let all = try await Movie.make(q,fine:true,smooth:smooth),target = dir.appendingPathComponent("gotowy.mov");try await all.export(target,protecting:[u.path]);check(abs(try await Media.read(target).range.duration.seconds-q.length)<0.05,"eksport całości")
    let mixed = try Lab.look(try await Movie.make(q,fine:true,smooth:smooth),1);check(mixed.1 != raw.1,"obraz")
    // Another film: the removal goes away. The same film elsewhere keeps it.
    q = p;try q.replace(0,with:p.library[1],from:0);check(q.clips[0].erased.isEmpty,"zamiana filmu")
    // File, wrong data, history.
    let f = dir.appendingPathComponent("p.lumora");try p.save(f);check(try Project.open(f).clips[0].erased==p.clips[0].erased,"zapis i odczyt")
    let bad:[(inout Erase)->Void] = [{$0.width = 0.001},{$0.x = 2},{$0.soft = -1},{$0.angle = 400},{$0.fromX = .nan}];for b in bad {var x = p;b(&x.clips[0].erased[0]);check((try? x.validate())==nil,"złe dane")};var many = p;many.clips[0].erased = (0..<5).map{_ in Erase(x:0.5,y:0.5,width:0.1,height:0.1)};check((try? many.validate())==nil,"najwyżej cztery")
    // Tidying: a result belongs to projects that use its film.
    let app = dir.appendingPathComponent("app"),disk = Storage(app:app,proxies:store.folder,photos:dir.appendingPathComponent("zdjecia")),state = disk.read(current:p,found:[]),made = state.media.filter{$0.kind == .erased}
    check(!made.isEmpty && made.allSatisfy{state.users[$0.url.path]?.contains("otwarty")==true} && state.media.filter{$0.kind == .smooth}.allSatisfy{state.users[$0.url.path]?.contains("otwarty")==true},"sprzątanie zna właściciela \(state.media.map{($0.kind,state.users[$0.url.path] ?? [])})");check(disk.read(current:Project(),found:[]).media.filter{$0.kind == .erased}.allSatisfy{disk.read(current:Project(),found:[]).users[$0.url.path]?.isEmpty != false},"bez właściciela")
    // A film changed on the disk needs a new result.
    try await Task.sleep(nanoseconds:20_000_000);try FileManager.default.setAttributes([.modificationDate:Date(timeIntervalSinceNow:-5000)],ofItemAtPath:u.path);check(store.missing(await p.eraseNeeds()).count==1,"zmieniony film")
    print("OK • usuwanie w projekcie: eksport czeka, przerwanie, brak miejsca, podział, zwolnienie, przenikanie, stabilizacja, zamiana filmu, zapis, sprzątanie")
}
// Time and memory for a real size: 4K, 10 bits, an object of a tenth of the width.
@MainActor func testErasePace(_ dir:URL) async throws {
    var s = Scene(w:3840,h:2160,times:Lab.even(30,1001,30000),deep:true,back:{t,x,y in wood(x/3+220*t,y/3)});s.thing = {_,x,y in hypot(x-1900,y-1000)<180}
    let u = dir.appendingPathComponent("4k.mov");_ = try await s.film(u);let store = EraseStore(folder:dir.appendingPathComponent("w")),began = Date()
    _ = try await EraseMaker.make(EraseStore.Need(path:u.path,from:0,to:1,all:[Erase(x:1900/3840.0,y:1000/2160.0,width:0.1,height:0.18)]),in:store);let took = Date().timeIntervalSince(began)
    var use = rusage();getrusage(RUSAGE_SELF,&use);print(String(format:"POMIAR 4K: 1 s nagrania w %.1f s, czyli 10 s w około %.0f s, pamięć %.0f MB",took,took*10,Double(use.ru_maxrss)/1e6))
    let a = Date(),t = try await EraseMaker.trial(u.path,0,1,[Erase(x:1900/3840.0,y:1000/2160.0,width:0.1,height:0.18)],0,at:0.5,choose:true,into:dir);print(String(format:"POMIAR próba %.1f s, ",Date().timeIntervalSince(a)),t.verdict);check(t.verdict.good,"próba 4K");print("OK • pomiar")
}
