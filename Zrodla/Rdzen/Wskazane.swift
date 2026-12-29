import Foundation
import AVFoundation
import CoreImage
import CryptoKit
import Accelerate

// What is looked for in a recording: the thing under the clicks, the sky, or how near everything is.
struct Quest:Codable,Hashable {
    // The words are in names of files.
    enum Kind:String,Codable,CaseIterable {case object = "obiekt",sky = "niebo",depth = "glebia"}
    // Clicks at one moment, in seconds of the recording. A later one corrects everything after it.
    struct Click:Codable,Hashable {var t:Double;var touches:[ObjectFinder.Touch]}
    static let clicks = 20,touches = 30
    var kind:Kind
    var clicks:[Click] = []
    static let sky = Quest(kind:.sky),depth = Quest(kind:.depth)
    static func object(_ t:Double,_ touches:[ObjectFinder.Touch])->Quest {Quest(kind:.object,clicks:[Click(t:t,touches:touches)])}
    var valid:Bool {
        guard kind == .object else {return clicks.isEmpty}
        return (1...Quest.clicks).contains(clicks.count) && zip(clicks,clicks.dropFirst()).allSatisfy{$0.t<$1.t}
            && clicks.allSatisfy{$0.t.isFinite && $0.t>=0 && $0.t<360000 && $0.touches.count<=Quest.touches && $0.touches.contains{$0.inside} && $0.touches.allSatisfy{(0...1).contains($0.x) && (0...1).contains($0.y)}}
    }
    // The clicks on which a part of the recording depends. Correcting a later moment leaves the earlier work as it is.
    func clicks(_ from:Double,_ to:Double)->[Click] {
        guard let first = clicks.first else {return []}
        let before = clicks.last{$0.t<=from+0.0005} ?? first
        return [before]+clicks.filter{$0.t>before.t && $0.t<to-0.0005}
    }
}
// Files with found masks, next to proxies, in the same form as masks of people. White is inside, for depth white is near.
struct FoundStore {
    let folder:URL
    struct Need:Hashable {let quest:Quest,path:String,from:Double,to:Double,rate:Int}
    static let pattern = "(obiekt|niebo|glebia)-[0-9a-f]{24}-[0-9a-f]{12}-[0-9]+-[0-9]+\\.maski"
    private static func short(_ s:String,_ n:Int)->String {SHA256.hash(data:Data(s.utf8)).prefix(n).map{String(format:"%02x",$0)}.joined()}
    // Beginning of names of every file made from a recording, for tidying up.
    static func mark(_ kind:Quest.Kind,_ path:String)->String? {MediaCache.stamp(path).map{kind.rawValue+"-"+short("1|\(path)|\($0)",12)}}
    static func marks(_ path:String)->[String] {Quest.Kind.allCases.compactMap{mark($0,path)}}
    static func name(_ n:Need)->String? {
        let c = n.quest.clicks(n.from,n.to).map{c in "\(c.t):"+c.touches.map{"\($0.x),\($0.y),\($0.inside)"}.joined(separator:";")}.joined(separator:"|")
        return mark(n.quest.kind,n.path).map{$0+"-"+short("1|\(n.rate)|"+c,6)+"-\(Int((n.from*1000).rounded()))-\(Int((n.to*1000).rounded())).maski"}
    }
    func url(_ n:Need)->URL? {FoundStore.name(n).map{folder.appendingPathComponent($0)}}
    func has(_ n:Need)->Bool {url(n).map{FileManager.default.fileExists(atPath:$0.path)} ?? false}
    // Every piece for a part of a recording, in the order in which they have to be made: from the click onwards, then back from it.
    static func needs(_ q:Quest,_ path:String,_ from:Double,_ to:Double,rate:Int)->[Need] {
        let long = SilhouetteMaker.piece;if rate==1 {return [Need(quest:q,path:path,from:0,to:long,rate:1)]}
        func grid(_ t:Double)->Int {Int((t/long+0.0001).rounded(.down))}
        let a = grid(from),b = max(a+1,Int((to/long-0.0001).rounded(.up)))
        func one(_ i:Int)->Need {Need(quest:q,path:path,from:Double(i)*long,to:Double(i+1)*long,rate:rate)}
        guard q.kind == .object,let first = q.clicks.first else {return (a..<b).map(one)}
        // The way from the click to the clip is needed too. Each run starts at the last click before it.
        let c = grid(first.t),start = grid((q.clicks.last{$0.t<=from+0.0005} ?? first).t)
        let ahead = b>c ? (min(max(c,start),b-1)..<b).map(one):[]
        return ahead+(a..<max(a,c+(ahead.isEmpty ? 1:0))).reversed().map(one)
    }
    static func needs(_ q:Quest,_ c:Clip,_ fps:Int)->[Need] {needs(q,c.path,c.start,c.end,rate:SilhouetteMaker.rate(c,fps))}
    func missing(_ all:[Need])->[Need] {all.filter{!has($0)}}
    private var names:[String] {((try? FileManager.default.contentsOfDirectory(atPath:folder.path)) ?? []).filter{$0.range(of:"^"+FoundStore.pattern+"$",options:.regularExpression) != nil}.sorted()}
    // All files made from these recordings, and all the others. Only files with names made here are ever given.
    func files(of paths:Set<String>)->(used:[URL],loose:[URL]) {
        let m = Set(paths.flatMap(FoundStore.marks));var a:[URL] = [],b:[URL] = []
        for n in names {let u = folder.appendingPathComponent(n);if m.contains(n.split(separator:"-").prefix(2).joined(separator:"-")) {a.append(u)} else {b.append(u)}}
        return (a,b)
    }
    // What was made for other clicks of the same recording and is needed no more.
    func old(_ path:String,keeping:[Need])->[URL] {
        let keep = Set(keeping.compactMap(FoundStore.name));return files(of:[path]).used.filter{!keep.contains($0.lastPathComponent)}
    }
}
enum FoundMaker {
    typealias Frame = (t:Double,rgba:[UInt8])
    // Large pictures for the edge, half of them for looking.
    static let side = 960.0
    static func size(_ s:CGSize)->(w:Int,h:Int) {let k = min(1,side/max(s.width,s.height));return (max(16,Int(s.width*k)),max(16,Int(s.height*k)))}
    private static func bytes(_ i:CIImage,_ s:CGSize)->[UInt8] {
        let (w,h) = size(s);var p = [UInt8](repeating:0,count:w*h*4)
        Renderer.gpu.render(i.transformed(by:CGAffineTransform(scaleX:Double(w)/s.width,y:Double(h)/s.height)),toBitmap:&p,rowBytes:w*4,bounds:CGRect(x:0,y:0,width:w,height:h),format:.RGBA8,colorSpace:nil);return p
    }
    private static func plate(_ p:[UInt8],_ s:CGSize)->Plate {let (w,h) = size(s);return p.withUnsafeBufferPointer{Plate(rgba:$0.baseAddress!,w,h,row:w*4)}}
    private static func packed(_ m:[Float])->Data {Data(m.map{UInt8(min(255,max(0,$0*255+0.5)))})}
    private static func open(_ d:Data)->[Float] {d.map{Float($0)/255}}
    // One picture and what to look for in it. The mask is in the size of the picture, white is inside. Nothing when it was not found.
    static func look(_ image:CIImage,_ size:CGSize,_ q:Quest,depth:DepthModel? = nil) throws->CIImage? {
        guard size.width>=16,size.height>=16,q.valid,let (p,w,h) = try one(image,size,q,q.clicks.first,depth) else {return nil}
        return FoundShelf.picture(p,w,h)?.transformed(by:CGAffineTransform(scaleX:size.width/Double(w),y:size.height/Double(h)))
    }
    private static func one(_ image:CIImage,_ s:CGSize,_ q:Quest,_ c:Quest.Click?,_ depth:DepthModel?) throws->(Data,Int,Int)? {
        let (w,h) = size(s)
        if q.kind == .depth {
            guard let depth else {throw Failure.message(tr("Mapa głębi wymaga modelu AI."))}
            let r = try depth.look(image,s);var line = DepthLine();return (packed(Planes.scaled(line.next(r.near),r.w,r.h,w,h)),w,h)
        }
        let p = plate(bytes(image,s),s),half = p.half
        if q.kind == .sky {var f = SkyFinder();let m = f.next(half);return m.contains{$0>0.5} ? (packed(SkyFinder.fine(p,m,half.w,half.h)),w,h):nil}
        guard let c,let f = ObjectFinder(half,c.touches) else {return nil}
        return (packed(Rim.fine(p,f.mask,half.w,half.h,reach:4)),w,h)
    }
    // The frame on the screen at a moment, for the time before everything is ready. For an object it is the frame that was clicked.
    static func first(_ q:Quest,_ path:String,_ t:Double,_ rate:Int,depth:DepthModel? = nil) async throws->Bool {
        guard q.valid else {throw Failure.message(tr("Najpierw kliknij obiekt w podglądzie."))}
        let m = try await MediaCache.shared.get(path),c = q.clicks.last{$0.t<=t+0.0005} ?? q.clicks.first
        guard let f = try await frame(m,c?.t ?? t,rate) else {return false}
        guard let (p,w,h) = try autoreleasepool(invoking:{try one(f.image,m.upright,q,c,depth)}) else {return false}
        FoundShelf.shared.early(q,path,f.t,1.6/Double(max(1,rate)),p,w,h);return true
    }
    // The frame that is on the screen at a moment.
    private static func frame(_ m:Media,_ t:Double,_ rate:Int) async throws->(t:Double,image:CIImage)? {
        var last:(CVPixelBuffer,Double)?
        if rate==1 {try await SilhouetteMaker.frames(m,0,1,1){last = ($0,$1)}} else {try await SilhouetteMaker.frames(m,max(0,t-0.25),t+0.001,240){if $1<=t+0.0006 || last==nil {last = ($0,$1)}}}
        return last.map{($0.1,SilhouetteMaker.upright($0.0,m))}
    }
    // Everything for a part of a recording. Finished pieces stay, so interrupted work goes on from where it was.
    static func run(_ all:[FoundStore.Need],in store:FoundStore,depth:DepthModel? = nil,rest:@escaping @Sendable () async->Void = {},progress:@escaping (Double)->Void = {_ in}) async throws {
        let left = store.missing(all);for (i,n) in left.enumerated() {try await make(n,in:store,depth:depth,rest:rest){progress((Double(i)+$0)/Double(left.count))}}
        FoundShelf.shared.load(all,store);progress(1)
    }
    // rest: waits while the film is played, so the preview stays smooth.
    static func make(_ need:FoundStore.Need,in store:FoundStore,depth:DepthModel? = nil,free:(URL)->Int64? = ProxyStore.free,rest:@escaping @Sendable () async->Void = {},progress:@escaping (Double)->Void = {_ in}) async throws {
        if store.has(need) {return}
        guard need.quest.valid else {throw Failure.message(tr("Najpierw kliknij obiekt w podglądzie."))}
        if need.quest.kind == .depth,depth==nil {throw Failure.message(tr("Mapa głębi wymaga modelu AI."))}
        guard let target = store.url(need) else {throw Failure.message(tr("Brakuje pliku źródłowego."))}
        if let space = free(store.folder),space<550_000_000 {throw Failure.message(tr("Za mało miejsca na dysku na maski. Potrzeba około 1 GB."))}
        let m = try await Media.read(URL(fileURLWithPath:need.path)),files = FileManager.default,(w,h) = size(m.upright)
        try files.createDirectory(at:store.folder,withIntermediateDirectories:true)
        let partial = store.folder.appendingPathComponent("niepelne-"+UUID().uuidString+".maski");defer {try? files.removeItem(at:partial)}
        var done:[(t:Double,d:Data)] = []
        func keep(_ t:Double,_ mask:Data) throws {
            done.append((t,try (mask as NSData).compressed(using:.lzfse) as Data));FoundShelf.shared.early(need.quest,need.path,t,1.6/Double(max(1,need.rate)),mask,w,h)
        }
        func inside(_ t:Double)->Bool {need.rate==1 || (t>=need.from-0.0005 && t<need.to-0.0005)}
        func tell(_ t:Double) {progress(min(0.99,max(0,(t-need.from)/(need.to-need.from))))}
        switch need.quest.kind {
        case .sky:
            // A few frames earlier, so the edge does not jump where two pieces meet.
            var f = SkyFinder()
            try await SilhouetteMaker.frames(m,max(0,need.from-(need.rate==1 ? 0:0.3)),need.to,need.rate){b,t in
                await rest();try Task.checkCancellation()
                let mask:Data? = autoreleasepool{let p = plate(bytes(SilhouetteMaker.upright(b,m),m.upright),m.upright),q = p.half,r = f.next(q);return inside(t) ? packed(SkyFinder.fine(p,r,q.w,q.h)):nil}
                if let mask {try keep(t,mask);tell(t)}
            }
        case .depth:
            // The scale goes on from the neighbour that is already there.
            var line = DepthLine(),begun = false
            try await SilhouetteMaker.frames(m,need.from,need.to,need.rate){b,t in
                await rest();try Task.checkCancellation();guard inside(t) else {return}
                try keep(t,try autoreleasepool{
                    let r = try depth!.look(SilhouetteMaker.upright(b,m),m.upright)
                    if !begun {begun = true;if let n = neighbour(need,store,before:true) ?? neighbour(need,store,before:false) {line = DepthLine(going:Planes.scaled(n.mask,n.w,n.h,r.w,r.h))}}
                    return packed(Planes.scaled(line.next(r.near),r.w,r.h,w,h))
                });tell(t)
            }
        case .object:try await object(need,m,store,rest:rest,keep:keep,tell:tell)
        }
        try Task.checkCancellation();done.sort{$0.t<$1.t}
        // A piece past the last frame has nothing in it. One empty picture says so.
        if done.isEmpty {done = [(need.from,try (Data(count:w*h) as NSData).compressed(using:.lzfse) as Data)]}
        try SilhouetteFile.write(SilhouetteFile.Head(width:w,height:h,times:done.map{$0.t},sizes:done.map{$0.d.count}),done.map{$0.d},to:partial)
        guard store.url(need)==target else {throw Failure.message(tr("Plik zmienił się podczas przeliczania."))}
        if !files.fileExists(atPath:target.path) {try files.moveItem(at:partial,to:target)}
        FoundShelf.shared.load([need],store);progress(1)
    }
    // The nearest mask of the piece before or after.
    private static func neighbour(_ n:FoundStore.Need,_ store:FoundStore,before:Bool)->(t:Double,mask:[Float],w:Int,h:Int)? {
        let d = n.to-n.from;guard n.rate != 1,before ? n.from>0.0005:true else {return nil}
        let o = FoundStore.Need(quest:n.quest,path:n.path,from:before ? n.from-d:n.to,to:before ? n.from:n.to+d,rate:n.rate)
        guard let u = store.url(o),let f = SilhouetteFile(u) else {return nil}
        let i = before ? f.head.times.count-1:0;return f.picture(i).map{(f.head.times[i],open($0),f.head.width,f.head.height)}
    }
    private static func object(_ need:FoundStore.Need,_ m:Media,_ store:FoundStore,rest:@escaping @Sendable () async->Void,keep:(Double,Data) throws->Void,tell:(Double)->Void) async throws {
        let s = m.upright,all = need.quest.clicks(need.from,need.to),nothing = Failure.message(tr("Nie widać obiektu w tym miejscu. Kliknij go dokładniej."))
        func fine(_ p:Plate,_ mask:[Float])->Data {packed(Rim.fine(p,mask,p.w/2,p.h/2,reach:4))}
        // The object as it was clicked, and the time of its frame.
        func clicked(_ c:Quest.Click) async throws->(f:ObjectFinder,t:Double,p:Plate) {
            guard let x = try await frame(m,c.t,need.rate) else {throw nothing}
            let p = autoreleasepool{plate(bytes(x.image,s),s)};guard let f = ObjectFinder(p.half,c.touches) else {throw nothing};return (f,x.t,p)
        }
        var starts:[(f:ObjectFinder,t:Double,p:Plate)] = [];for c in all {starts.append(try await clicked(c))}
        if need.rate==1 {try keep(starts[0].t,fine(starts[0].p,starts[0].f.mask));return}
        // Where a run beginning in another piece goes on.
        func onward(_ x:ObjectFinder,before:Bool) async throws->ObjectFinder {
            guard let n = neighbour(need,store,before:before),let f = try await frame(m,n.t,need.rate) else {throw Failure.message(tr("Brakuje wcześniejszej części maski. Policz ją od początku."))}
            let p = autoreleasepool{plate(bytes(f.image,s),s)}.half;return ObjectFinder(going:x,mask:Planes.scaled(n.mask,n.w,n.h,p.w,p.h),p)
        }
        let first = starts[0],ahead = first.t<need.to-0.0005
        if ahead {
            var now = first.f,next = 1,at = first.t
            if all[0].t<need.from-0.0005 {now = try await onward(now,before:true)} else if first.t>=need.from-0.0005 {try keep(first.t,fine(first.p,first.f.mask))}
            try await SilhouetteMaker.frames(m,max(need.from,first.t),need.to,need.rate){b,t in
                await rest();try Task.checkCancellation()
                guard t>=need.from-0.0005,t<need.to-0.0005,t>at+0.0005 else {return}
                // The next click begins anew.
                if next<starts.count,t>=starts[next].t-0.0005 {now = starts[next].f;at = t;next += 1;try keep(t,fine(starts[next-1].p,now.mask));return}
                let d:Data = autoreleasepool{let p = plate(bytes(SilhouetteMaker.upright(b,m),s),s);return fine(p,now.next(p.half))}
                try keep(t,d);tell(t)
            }
        }
        // Backwards, a little at a time, because films are read only forwards.
        guard first.t>need.from+0.0005 else {return}
        var now = first.f,end = min(need.to,first.t);if !ahead {now = try await onward(now,before:false)}
        while end>need.from+0.0005 {
            let start = max(need.from,end-0.5);var held:[Frame] = [],last = end
            // Read from a little earlier: a reader that starts within a frame gives that frame the time of the start, and the next one would be left out.
            try await SilhouetteMaker.frames(m,max(0,start-0.1),end,need.rate){b,t in
                try Task.checkCancellation();if t>=start-0.0005,t<end-0.0005 {autoreleasepool{held.append((t,bytes(SilhouetteMaker.upright(b,m),s)))}}
            }
            for f in held.reversed() {
                await rest();try Task.checkCancellation();let p = plate(f.rgba,s);try keep(f.t,fine(p,now.next(p.half)));last = f.t;tell(need.to-(last-need.from))
            }
            end = start
        }
    }
}
// FoundShelf masks in memory. Files are only opened here, one picture is unpacked when it is drawn.
final class FoundShelf:@unchecked Sendable {
    static let shared = FoundShelf()
    private struct Loose {let t:Double,long:Double,picture:CIImage}
    private let lock = NSLock()
    private var parts:[String:SilhouetteFile] = [:],loose:[String:[Loose]] = [:],made:[String:CIImage] = [:],order:[String] = []
    private func key(_ q:Quest,_ path:String)->String {"\(q.hashValue)|"+path+"|"+(MediaCache.stamp(path) ?? "")}
    func load(_ all:[FoundStore.Need],_ store:FoundStore) {
        for n in all {
            guard let name = FoundStore.name(n) else {continue}
            lock.lock();let known = parts[name] != nil;lock.unlock()
            guard !known,let f = SilhouetteFile(store.folder.appendingPathComponent(name)) else {continue}
            let k = key(n.quest,n.path);lock.lock();parts[name] = f;loose[k]?.removeAll{$0.t>=n.from && $0.t<n.to};lock.unlock()
        }
    }
    func early(_ q:Quest,_ path:String,_ t:Double,_ long:Double,_ p:Data,_ w:Int,_ h:Int) {
        guard let i = FoundShelf.picture(p,w,h) else {return}
        let k = key(q,path);lock.lock();defer {lock.unlock()}
        loose[k,default:[]].append(Loose(t:t,long:long,picture:i));if loose[k]!.count>24 {loose[k]!.remove(at:1)}
    }
    // The mask of the frame on the screen at a second of the recording, in its own small size. Nothing when it was not found yet.
    func mask(_ q:Quest,_ path:String,_ t:Double)->CIImage? {
        let still = Still.made(path),long = SilhouetteMaker.piece,g = Double(Int((t/long+0.0001).rounded(.down)))*long
        for r in still ? [1]:SilhouetteMaker.rates.reversed() {
            func part(_ from:Double)->(String,SilhouetteFile)? {
                guard from>=0,let n = FoundStore.name(.init(quest:q,path:path,from:from,to:from+long,rate:r)) else {return nil}
                lock.lock();defer {lock.unlock()};return parts[n].map{(n,$0)}
            }
            guard var p = part(still ? 0:g) else {continue}
            var i = still ? 0:SilhouetteFile.index(p.1.head.times,t)
            // The first frame of a piece may begin a moment after its edge.
            if !still,p.1.head.times[0]>t+0.0006,let b = part(g-long) {p = b;i = b.1.head.times.count-1}
            let name = p.0+"|\(i)";lock.lock();let known = made[name];lock.unlock();if let known {return known}
            guard let d = p.1.picture(i),let m = FoundShelf.picture(d,p.1.head.width,p.1.head.height) else {return nil}
            lock.lock();defer {lock.unlock()}
            if made[name]==nil {order.append(name)};made[name] = m;if order.count>12 {made[order.removeFirst()] = nil}
            return m
        }
        let k = key(q,path);lock.lock();defer {lock.unlock()}
        return loose[k]?.filter{still || ($0.t<=t+0.0006 && t-$0.t<$0.long)}.max{$0.t<$1.t}?.picture
    }
    // The first moment after the clicks from which the object was no longer found, within finished pieces.
    func lost(_ all:[FoundStore.Need])->Double? {
        guard let first = all.first?.quest.clicks.first?.t else {return nil}
        var from:Double?
        for n in all.sorted(by:{$0.from<$1.from}) {
            guard let name = FoundStore.name(n) else {continue}
            lock.lock();let f = parts[name];lock.unlock();guard let f else {continue}
            for (i,t) in f.head.times.enumerated() where t>=first {
                // An empty picture packs into next to nothing, so only small ones are opened.
                let none = f.head.sizes[i]<2000 && f.picture(i)?.contains{$0>127} == false
                if none {from = from ?? t} else {from = nil}
            }
        }
        return from
    }
    func forget() {lock.lock();parts = [:];loose = [:];made = [:];order = [];lock.unlock()}
    // Four channels: a picture with one is not drawn by the processor renderer. Nothing in it may be transparent.
    static func picture(_ one:Data,_ w:Int,_ h:Int)->CIImage? {
        guard one.count==w*h else {return nil};var p = Data(count:w*h*4)
        let ok = p.withUnsafeMutableBytes{(d:UnsafeMutableRawBufferPointer)->Bool in one.withUnsafeBytes{(s:UnsafeRawBufferPointer)->Bool in
            var a = vImage_Buffer(data:UnsafeMutableRawPointer(mutating:s.baseAddress!),height:vImagePixelCount(h),width:vImagePixelCount(w),rowBytes:w),b = vImage_Buffer(data:d.baseAddress!,height:vImagePixelCount(h),width:vImagePixelCount(w),rowBytes:w*4)
            guard withUnsafePointer(to:&a,{vImageConvert_Planar8toARGB8888($0,$0,$0,$0,&b,vImage_Flags(kvImageNoFlags))})==kvImageNoError else {return false}
            return withUnsafePointer(to:&b){vImageOverwriteChannelsWithScalar_ARGB8888(255,$0,$0,1,vImage_Flags(kvImageNoFlags))}==kvImageNoError
        }}
        return ok ? CIImage(bitmapData:p,bytesPerRow:w*4,size:CGSize(width:w,height:h),format:.RGBA8,colorSpace:nil):nil
    }
}
