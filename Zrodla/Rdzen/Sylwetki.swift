import Foundation
import AVFoundation
import CoreImage
import Accelerate

// Exact masks of people, found once for every frame of a recording and kept next to proxies. White is a person.
// Finding one takes about half a second, so it never happens while a film is drawn.
struct SilhouetteFile {
    // Pictures are upright, one byte a point, each packed on its own.
    struct Head:Codable {var width:Int;var height:Int;var times:[Double];var sizes:[Int]}
    static let word = Data("ZMORA-OSOBY-1\n".utf8)
    let head:Head
    private let data:Data,places:[Int]
    init?(_ url:URL) {
        guard let d = try? Data(contentsOf:url,options:.mappedIfSafe),d.count>SilhouetteFile.word.count+4,d.prefix(SilhouetteFile.word.count)==SilhouetteFile.word else {return nil}
        let a = SilhouetteFile.word.count,n = d[a..<a+4].reduce(0){$0<<8|Int($1)}
        guard n>0,a+4+n<=d.count,let h = try? JSONDecoder().decode(Head.self,from:d[(a+4)..<(a+4+n)]),(1...4096).contains(h.width),(1...4096).contains(h.height),h.times.count==h.sizes.count,!h.times.isEmpty,h.sizes.allSatisfy({$0>0}) else {return nil}
        var at = a+4+n,all:[Int] = [];for s in h.sizes {guard s<=d.count-at else {return nil};all.append(at);at += s}
        guard at==d.count else {return nil}
        head = h;data = d;places = all
    }
    static func write(_ head:Head,_ packed:[Data],to url:URL) throws {
        var d = word;let h = try JSONEncoder().encode(head);for k in [24,16,8,0] {d.append(UInt8(h.count>>k & 255))}
        d.append(h);for p in packed {d.append(p)};try d.write(to:url)
    }
    func picture(_ i:Int)->Data? {
        let d = data[places[i]..<places[i]+head.sizes[i]];guard let p = try? (Data(d) as NSData).decompressed(using:.lzfse) as Data,p.count==head.width*head.height else {return nil};return p
    }
    // The frame on the screen at a moment: the last one that has begun.
    static func index(_ times:[Double],_ t:Double)->Int {
        var low = 0,high = times.count;while low<high {let k = (low+high)/2;if times[k]<=t+0.0006 {low = k+1} else {high = k}}
        return max(0,low-1)
    }
}
enum SilhouetteMaker {
    static let piece = 2.0          // seconds of a recording in one file, so an interrupted work loses little
    static let rates = [30,60,120,240]
    static let side = 960.0
    // How many frames a second are needed. Slow motion shows more of them.
    static func rate(_ c:Clip,_ fps:Int)->Int {
        if Still.made(c.path) {return 1}
        let need = Double(fps)/max(0.05,min(1,c.slowest));return rates.first{Double($0)>=need-0.5} ?? 240
    }
    // Pieces lie on a fixed grid, so trimming a clip does not start the work again.
    static func needs(_ c:Clip,_ fps:Int)->[Prep] {
        let r = rate(c,fps);if r==1 {return [Prep(kind:.person,path:c.path,from:0,to:piece,level:1)]}
        let a = Int((c.start/piece+0.0001).rounded(.down)),b = max(a+1,Int((c.end/piece-0.0001).rounded(.up)))
        return (a..<b).map{Prep(kind:.person,path:c.path,from:Double($0)*piece,to:Double($0+1)*piece,level:r)}
    }
    // One upright frame: the exact mask, packed.
    static func find(_ image:CIImage,_ size:CGSize)->(Data,Int,Int)? {
        let area = CGRect(origin:.zero,size:size),k = min(1,side/max(size.width,size.height)),w = max(16,Int(size.width*k)),h = max(16,Int(size.height*k))
        guard let m = People.find(image,area,fine:true,cpu:false) else {return nil}
        var p = [UInt8](repeating:0,count:w*h*4)
        Renderer.gpu.render(m.transformed(by:CGAffineTransform(scaleX:Double(w)/size.width,y:Double(h)/size.height)),toBitmap:&p,rowBytes:w*4,bounds:CGRect(x:0,y:0,width:w,height:h),format:.RGBA8,colorSpace:nil)
        var one = Data(count:w*h);one.withUnsafeMutableBytes{(d:UnsafeMutableRawBufferPointer) in for i in 0..<w*h {d[i] = p[i*4]}}
        return (one,w,h)
    }
    static func upright(_ b:CVPixelBuffer,_ m:Media)->CIImage {
        let i = CIImage(cvPixelBuffer:b,options:[.colorSpace:NSNull()]),e = i.extent,r = CGRect(origin:.zero,size:m.size).applying(m.transform)
        return i.transformed(by:CGAffineTransform(a:m.size.width/e.width,b:0,c:0,d:-m.size.height/e.height,tx:0,ty:m.size.height).concatenating(m.transform).concatenating(CGAffineTransform(a:1,b:0,c:0,d:-1,tx:-r.minX,ty:r.maxY)))
    }
    // Frames of a part of a recording, not more often than asked.
    static func frames(_ m:Media,_ from:Double,_ to:Double,_ rate:Int,_ each:(CVPixelBuffer,Double) async throws->Void) async throws {
        guard let track = m.video else {throw Failure.message(tr("Ten plik nie ma obrazu."))}
        let reader = try AVAssetReader(asset:m.asset),k = min(1,1280/max(m.size.width,m.size.height))
        let out = AVAssetReaderTrackOutput(track:track,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,kCVPixelBufferMetalCompatibilityKey as String:true,
            kCVPixelBufferWidthKey as String:max(16,Int(m.size.width*k/2)*2),kCVPixelBufferHeightKey as String:max(16,Int(m.size.height*k/2)*2)])
        out.alwaysCopiesSampleData = false
        // One frame before the grid may still be on the screen at its beginning.
        reader.timeRange = CMTimeRange(start:time(max(m.range.start.seconds,from)),end:time(min(m.range.end.seconds,to)));reader.add(out)
        guard reader.startReading() else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu."))}
        defer {if reader.status == .reading {reader.cancelReading()}}
        var last = -Double.infinity
        while let s = out.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let b = CMSampleBufferGetImageBuffer(s) else {continue}
            let t = CMSampleBufferGetPresentationTimeStamp(s).seconds
            guard t-last>0.75/Double(rate) else {continue}
            try await each(b,t);last = t
            if rate==1 {return}
        }
        guard reader.status != .failed else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu do końca."))}
    }
    // rest: waits while the film is played, so the preview stays smooth.
    static func make(_ need:Prep,_ m:Media,into url:URL,rest:@escaping @Sendable () async->Void,progress:@escaping (Double)->Void) async throws {
        var head = SilhouetteFile.Head(width:0,height:0,times:[],sizes:[]),packed:[Data] = []
        try await frames(m,need.from,need.to,need.level){b,t in
            await rest();try Task.checkCancellation()
            guard let (p,w,h) = autoreleasepool(invoking:{find(upright(b,m),m.upright)}) else {throw Failure.message(tr("Nie można znaleźć osoby w filmie."))}
            head.width = w;head.height = h;head.times.append(t)
            let d = try (p as NSData).compressed(using:.lzfse) as Data;head.sizes.append(d.count);packed.append(d)
            Silhouettes.shared.early(need.path,t,1.6/Double(need.level),p,w,h)
            progress(min(1,max(0,(t-need.from)/(need.to-need.from))))
        }
        // A piece past the last frame has nothing in it. One empty picture says so.
        if packed.isEmpty {head = SilhouetteFile.Head(width:16,height:16,times:[need.from],sizes:[]);let d = try (Data(count:256) as NSData).compressed(using:.lzfse) as Data;head.sizes = [d.count];packed = [d]}
        try SilhouetteFile.write(head,packed,to:url)
    }
    // The frame on the screen goes first, so the place is seen at once and the rest comes later.
    static func first(_ path:String,_ t:Double,_ rate:Int) async throws {
        guard Silhouettes.shared.mask(path,t)==nil else {return}
        let m = try await MediaCache.shared.get(path);var last:(CVPixelBuffer,Double)?
        if rate==1 {try await frames(m,0,1,1){last = ($0,$1)}} else {try await frames(m,max(0,t-0.12),t+0.001,240){last = ($0,$1)}}
        guard let last,let (p,w,h) = autoreleasepool(invoking:{find(upright(last.0,m),m.upright)}) else {return}
        Silhouettes.shared.early(path,last.1,1.6/Double(rate),p,w,h)
    }
}
// Masks of people in memory. Files are only opened here, one picture is unpacked when it is drawn.
final class Silhouettes:@unchecked Sendable {
    static let shared = Silhouettes()
    private struct Part {let from:Double,to:Double,level:Int,file:SilhouetteFile}
    private struct Loose {let t:Double,long:Double,picture:CIImage}
    private let lock = NSLock()
    private var parts:[String:[Part]] = [:],loose:[String:[Loose]] = [:],made:[String:CIImage] = [:],order:[String] = []
    private func key(_ path:String)->String {path+"|"+(MediaCache.stamp(path) ?? "")}
    func keep(_ p:Prep,_ url:URL) {
        let k = key(p.path);lock.lock();let known = parts[k]?.contains{$0.from==p.from && $0.level==p.level} == true;lock.unlock()
        guard !known,let f = SilhouetteFile(url) else {return}
        lock.lock();defer {lock.unlock()}
        parts[k,default:[]].append(Part(from:p.from,to:p.to,level:p.level,file:f))
        loose[k]?.removeAll{$0.t>=p.from && $0.t<p.to}
    }
    func early(_ path:String,_ t:Double,_ long:Double,_ p:Data,_ w:Int,_ h:Int) {
        guard let i = Silhouettes.picture(p,w,h) else {return}
        let k = key(path);lock.lock();defer {lock.unlock()}
        // Only the ones just made. The rest comes with its file.
        loose[k,default:[]].append(Loose(t:t,long:long,picture:i));if loose[k]!.count>24 {loose[k]!.remove(at:1)}
    }
    func mask(_ path:String,_ t:Double)->CIImage? {
        let k = key(path),still = Still.made(path);lock.lock()
        let all = parts[k]?.filter{still || ($0.from<=t+0.0006 && $0.to>t+0.0006)} ?? []
        // The densest one knows the most.
        guard let part = all.max(by:{$0.level<$1.level}) else {
            defer {lock.unlock()};return loose[k]?.filter{still || ($0.t<=t+0.0006 && t-$0.t<$0.long)}.max{$0.t<$1.t}?.picture
        }
        // The first frame of a piece may begin a moment after its edge.
        var i = SilhouetteFile.index(part.file.head.times,t),from = part
        if !still,part.file.head.times[0]>t+0.0006,let before = parts[k]?.first(where:{abs($0.to-part.from)<0.001 && $0.level==part.level}) {from = before;i = before.file.head.times.count-1}
        let name = "\(k)|\(from.from)|\(from.level)|\(i)"
        if let m = made[name] {lock.unlock();return m}
        lock.unlock()
        let h = from.file.head;guard let p = from.file.picture(i),let m = Silhouettes.picture(p,h.width,h.height) else {return nil}
        lock.lock();defer {lock.unlock()}
        if made[name]==nil {order.append(name)};made[name] = m
        if order.count>12 {made[order.removeFirst()] = nil}
        return m
    }
    func forget() {lock.lock();parts = [:];loose = [:];made = [:];order = [];lock.unlock()}
    // Four channels: a picture with one is not drawn by the processor renderer.
    private static func picture(_ one:Data,_ w:Int,_ h:Int)->CIImage? {
        var p = Data(count:w*h*4)
        let ok = p.withUnsafeMutableBytes{(d:UnsafeMutableRawBufferPointer)->Bool in one.withUnsafeBytes{(s:UnsafeRawBufferPointer)->Bool in
            var a = vImage_Buffer(data:UnsafeMutableRawPointer(mutating:s.baseAddress!),height:vImagePixelCount(h),width:vImagePixelCount(w),rowBytes:w),b = vImage_Buffer(data:d.baseAddress!,height:vImagePixelCount(h),width:vImagePixelCount(w),rowBytes:w*4)
            guard withUnsafePointer(to:&a,{vImageConvert_Planar8toARGB8888($0,$0,$0,$0,&b,vImage_Flags(kvImageNoFlags))})==kvImageNoError else {return false}
            // Nothing in it may be transparent, or a turned mask would stay empty.
            return withUnsafePointer(to:&b){vImageOverwriteChannelsWithScalar_ARGB8888(255,$0,$0,1,vImage_Flags(kvImageNoFlags))}==kvImageNoError
        }}
        return ok ? CIImage(bitmapData:p,bytesPerRow:w*4,size:CGSize(width:w,height:h),format:.RGBA8,colorSpace:nil):nil
    }
}
