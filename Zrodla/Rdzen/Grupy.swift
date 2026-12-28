import Foundation
import AVFoundation
import CoreImage
import CoreGraphics

// Several photos shown together by one clip of the timeline. The clip itself is the first of them, so an older version, which does not know groups, shows that photo.
struct Show:Codable,Hashable {
    enum Kind:String,Codable,CaseIterable {
        case stack,burst,grid,prints,nest,strip
        var title:String {["Stos","Seria","Siatka","Odbitki","Zdjęcie w zdjęciu","Taśma"][Kind.allCases.firstIndex(of:self)!]}
        // Photos never change faster than this, in seconds. A burst quicker than 12 a second would flicker.
        var least:Double {switch self {case .burst:0.08;case .stack,.grid:0.12;case .prints:0.28;case .nest,.strip:0.7}}
    }
    // The middle is the person or the main thing, from the top left corner.
    struct Photo:Codable,Hashable {var path:String,x = 0.5,y = 0.45}
    var kind:Kind
    var photos:[Photo]
    var cuts:[Double]       // when the next photo comes, in the time of the recording, so cutting the clip leaves them in place
    var seed = 0
    static let most = 200
    var valid:Bool {
        (1...Show.most).contains(photos.count) && (1...Show.most).contains(cuts.count) && cuts.allSatisfy{$0.isFinite && $0>=0} && zip(cuts,cuts.dropFirst()).allSatisfy{$0<$1}
            && photos.allSatisfy{$0.path.hasPrefix("/") && (0...1).contains($0.x) && (0...1).contains($0.y)}
    }
    // Moments that this kind can show. All of them stay in the project, so another kind can be tried and left again.
    var moments:[Double] {var out:[Double] = [];for c in cuts where out.last.map({c-$0>=kind.least-0.001}) ?? true {out.append(c)};return out}
    func photo(_ t:Double)->String {photos[(moments.lastIndex{$0<=t} ?? 0)%photos.count].path}
    var cells:Int {let n = min(photos.count,moments.count);return n>=9 ? 9:n>=4 ? 4:n>=2 ? 2:1}
}
// Photos read from their films, small enough for the frame. The ones used longest ago go first.
final class PhotoStore:@unchecked Sendable {
    static let shared = PhotoStore()
    private struct Key:Hashable {let path:String,level:Int,hdr:Bool}
    private let lock = NSCondition(),queue = DispatchQueue(label:"Zmora.zdjecia",qos:.userInitiated,attributes:.concurrent)
    private var all:[Key:(CVPixelBuffer,Int)] = [:],order:[Key] = [],busy = Set<Key>(),lost = Set<Key>(),bytes = 0
    private static let most = 200_000_000
    func forget() {lock.lock();all = [:];order = [];lost = [];bytes = 0;lock.unlock()}
    // side: how long the shorter side has to be, in pixels. Sizes go in steps, so nearly the same size is not read twice.
    private static func level(_ side:Double)->Int {[180,360,720,1080,1440,2160,4096].first{Double($0)>=side*0.92} ?? 4096}
    func get(_ path:String,_ side:Double,hdr:Bool = false,cpu:Bool = false)->CIImage? {
        let k = Key(path:path,level:PhotoStore.level(side),hdr:hdr)
        lock.lock()
        while busy.contains(k) {lock.wait()}
        if let b = all[k]?.0 {order.removeAll{$0==k};order.append(k);lock.unlock();return image(b)}
        if lost.contains(k) {lock.unlock();return nil}
        busy.insert(k);lock.unlock()
        return load(k,cpu).map(image)
    }
    // The next photos are read before they are needed.
    func ready(_ paths:[String],_ side:Double,hdr:Bool,cpu:Bool) {
        for p in paths {
            let k = Key(path:p,level:PhotoStore.level(side),hdr:hdr);lock.lock()
            let skip = all[k] != nil || busy.contains(k) || lost.contains(k) || busy.count>=3;if !skip {busy.insert(k)};lock.unlock()
            if !skip {queue.async {_ = autoreleasepool {self.load(k,cpu)}}}
        }
    }
    private func image(_ b:CVPixelBuffer)->CIImage {CIImage(cvPixelBuffer:b,options:[.colorSpace:NSNull()])}
    private func load(_ k:Key,_ cpu:Bool)->CVPixelBuffer? {
        let b = PhotoStore.read(k.path,k.level,k.hdr,cpu)
        lock.lock();defer {busy.remove(k);lock.broadcast();lock.unlock()}
        guard let b else {lost.insert(k);return nil}
        let n = CVPixelBufferGetDataSize(b);all[k] = (b,n);order.append(k);bytes += n
        while bytes>PhotoStore.most,order.count>1 {let old = order.removeFirst();bytes -= all.removeValue(forKey:old)?.1 ?? 0}
        return b
    }
    // The numbers stay as they are in the file, the same that the compositor gets for a photo standing alone.
    private static func read(_ path:String,_ side:Int,_ hdr:Bool,_ cpu:Bool)->CVPixelBuffer? {
        let asset = AVURLAsset(url:URL(fileURLWithPath:path)),done = DispatchSemaphore(value:0);var track:AVAssetTrack?
        asset.loadTracks(withMediaType:.video) {t,_ in track = t?.first;done.signal()};done.wait()
        guard let track,let r = try? AVAssetReader(asset:asset) else {return nil}
        let o = AVAssetReaderTrackOutput(track:track,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,kCVPixelBufferIOSurfacePropertiesKey as String:[String:Any]()]);o.alwaysCopiesSampleData = false
        guard r.canAdd(o) else {return nil}
        r.add(o);r.timeRange = CMTimeRange(start:.zero,duration:time(1));guard r.startReading(),let s = o.copyNextSampleBuffer(),let full = CMSampleBufferGetImageBuffer(s) else {return nil}
        defer {r.cancelReading()}
        let w = Double(CVPixelBufferGetWidth(full)),h = Double(CVPixelBufferGetHeight(full)),z = min(1,Double(side)/min(w,h)),a = max(2,Int((w*z).rounded())),b = max(2,Int((h*z).rounded()))
        var made:CVPixelBuffer?
        CVPixelBufferCreate(nil,a,b,kCVPixelFormatType_32BGRA,[kCVPixelBufferIOSurfacePropertiesKey:[:],kCVPixelBufferMetalCompatibilityKey:true] as CFDictionary,&made)
        guard let out = made else {return nil}
        var i = CIImage(cvPixelBuffer:full,options:[.colorSpace:NSNull()])
        if z<1 {i = i.clampedToExtent().applyingFilter("CILanczosScaleTransform",parameters:["inputScale":Double(b)/h,"inputAspectRatio":(Double(a)/w)/(Double(b)/h)])}
        let to = CGRect(x:0,y:0,width:a,height:b);(cpu ? Renderer.software:Renderer.gpu).render(i.cropped(to:to),to:out,bounds:to,colorSpace:nil)
        CVBufferPropagateAttachments(full,out)
        return hdr ? Conform().frame(out,hdr:true,deep:true):out
    }
}
// What a group of photos looks like at a moment. The same in the preview and in the film.
struct ShowArt {
    let show:Show,frame:CGSize,white:Double,hdr:Bool,cpu:Bool
    var store = PhotoStore.shared
    private var w:Double {frame.width}
    private var h:Double {frame.height}
    private var tall:Bool {h>=w*0.95}
    private var bounds:CGRect {CGRect(origin:.zero,size:frame)}
    static func out(_ k:Double)->Double {1-pow(1-min(1,max(0,k)),3)}
    static func smooth(_ k:Double)->Double {let k = min(1,max(0,k));return k<0.5 ? 4*k*k*k:1-pow(-2*k+2,3)/2}
    static func dice(_ n:Int)->Double {let x = sin(Double(n)*127.1+311.7)*43758.5453;return x-x.rounded(.down)}
    private func photo(_ n:Int)->Show.Photo {let c = show.photos.count;return show.photos[((n%c)+c)%c]}
    private func colour(_ r:Double,_ g:Double,_ b:Double,_ a:Double = 1)->CIImage {CIImage(color:CIColor(red:r*white,green:g*white,blue:b*white,alpha:a))}
    // Places are counted from the top left corner, Core Image counts from the bottom.
    private func flip(_ r:CGRect)->CGRect {CGRect(x:r.minX,y:h-r.maxY,width:r.width,height:r.height)}
    private func picture(_ n:Int,_ side:Double)->CIImage? {store.get(photo(n).path,side,hdr:hdr,cpu:cpu)}
    // One photo filling a rectangle, with its main thing kept inside. fine: less than 1 for photos seen only for a blink.
    private func tile(_ n:Int,_ r:CGRect,zoom:Double = 1,fine:Double = 1,flipped:Bool = true)->CIImage {
        let to = (flipped ? flip(r):r)
        let seen = to.integral.intersection(bounds.insetBy(dx:-w,dy:-h));guard r.width>1,r.height>1,!seen.isEmpty else {return CIImage.empty()}
        let need = max(min(r.width,r.height),8)*zoom*fine*1.25
        guard let i = picture(n,min(need,min(w,h)*1.34)) else {return colour(0.12,0.12,0.12).cropped(to:seen)}
        let e = i.extent,p = photo(n),s = max(r.width/e.width,r.height/e.height)*zoom,a = r.width/s,b = r.height/s
        let x = min(e.width-a/2,max(a/2,p.x*e.width)),y = min(e.height-b/2,max(b/2,(1-p.y)*e.height))
        return i.clampedToExtent().transformed(by:CGAffineTransform(a:s,b:0,c:0,d:s,tx:to.midX-x*s,ty:to.midY-y*s)).cropped(to:seen)
    }
    private func ratio(_ n:Int)->Double {picture(n,min(w,h)*0.5).map{$0.extent.width/$0.extent.height} ?? 1}
    private func veil(_ i:CIImage,_ a:Double,_ r:CGRect)->CIImage {a<0.01 ? i:colour(a,a,a,a).cropped(to:r).composited(over:i)}

    func draw(_ t:Double)->CIImage {
        let all = show.moments,now = max(0,all.lastIndex{$0<=t+0.0005} ?? 0)
        let quick = all.indices.contains(now+1) && all[now+1]-all[now]<0.2
        let soon = all.indices.filter{$0>now && all[$0]<t+0.6}.prefix(4).map{photo($0).path}
        store.ready(soon,side(quick),hdr:hdr,cpu:cpu)
        let black = colour(0,0,0).cropped(to:bounds),i:CIImage
        switch show.kind {
        case .burst:i = tile(now,bounds,fine:quick ? 0.5:1)
        case .stack:i = stack(all,now)
        case .grid:i = grid(all,now,t)
        case .prints:i = prints(all,t)
        case .nest:i = nest(all,now,t)
        case .strip:i = strip(all,now,t)
        }
        return i.composited(over:black).cropped(to:bounds)
    }
    // Before the group begins. A few now, more with every frame that passes.
    func warm() {
        let all = show.moments;store.ready(all.indices.prefix(4).map{photo($0).path},side(all.count>1 && all[1]-all[0]<0.2),hdr:hdr,cpu:cpu)
    }
    // About how large the next photos will be, only for reading them early.
    private func side(_ quick:Bool)->Double {
        let s = min(w,h)
        switch show.kind {
        case .burst:return s*(quick ? 0.625:1.25)
        case .stack:return s*0.9
        case .grid:let c = Double(show.cells==9 ? 3:show.cells==4 ? 2:1);return min(w/c,h/c)*1.27
        case .prints:return s*0.7
        case .nest:return s*1.25
        case .strip:return s*0.55
        }
    }
    private static let spots:[(Double,Double)] = [(0.5,0.36),(0.34,0.3),(0.64,0.24),(0.7,0.62),(0.33,0.66),(0.55,0.82),(0.42,0.5),(0.3,0.2),(0.68,0.4),(0.36,0.78),(0.62,0.6),(0.5,0.46)]
    // Every photo jumps onto the ones before and nothing goes away.
    private func stack(_ all:[Double],_ now:Int)->CIImage {
        var o = CIImage.empty()
        for n in 0...now {
            let q = ratio(n),d = Self.dice(n*3+show.seed),high = h*(tall ? 0.62:0.86)
            var a = w*(tall ? (q>1 ? 0.86+0.14*d:0.6+0.14*d):(q>1 ? 0.5+0.12*d:0.32)),b = a/q;if b>high {a *= high/b;b = high}
            let p = Self.spots[(n+show.seed*5)%Self.spots.count],x = min(w*1.06-a,max(-w*0.06,p.0*w-a/2)),y = min(h*1.02-b,max(-h*0.02,p.1*h-b/2))
            o = tile(n,CGRect(x:x,y:y,width:a,height:b)).composited(over:o)
        }
        return o
    }
    // Fields fill up one by one. When all are full, new photos come in place of the old ones.
    private func grid(_ all:[Double],_ now:Int,_ t:Double)->CIImage {
        let n = show.cells,(cols,rows) = n==9 ? (3,3):n==4 ? (2,2):n==2 ? (tall ? (1,2):(2,1)):(1,1),line = min(w,h)*0.012
        var last = [Int?](repeating:nil,count:n);for k in 0...now {last[k<n ? k:(k*4+1)%n] = k}
        var o = CIImage.empty()
        for (c,k) in last.enumerated() {
            guard let k else {continue}
            let a = w/Double(cols),b = h/Double(rows),r = CGRect(x:Double(c%cols)*a,y:Double(c/cols)*b,width:a,height:b).insetBy(dx:line/2,dy:line/2)
            let since = t-all[k],e = Self.out(since/0.2),m = (1-e)*a*0.12,box = r.insetBy(dx:m,dy:m)
            o = veil(tile(k,box),0.4*(1-e),flip(box).integral).composited(over:o)
        }
        return o
    }
    // Prints with a white edge fall on a table. Each lies down exactly on its moment.
    private func prints(_ all:[Double],_ t:Double)->CIImage {
        let s = min(w,h*0.75)
        var o = CIImage(color:CIColor(red:0.115*white,green:0.08*white,blue:0.062*white)).cropped(to:bounds)
        if let g = CIFilter(name:"CIRadialGradient",parameters:["inputCenter":CIVector(x:w*0.4,y:h*0.65),"inputRadius0":0,"inputRadius1":max(w,h)*0.62,"inputColor0":CIColor(red:0.29*white,green:0.21*white,blue:0.16*white),"inputColor1":CIColor(red:0.115*white,green:0.08*white,blue:0.062*white)])?.outputImage {o = g.cropped(to:bounds)}
        for n in all.indices where n==0 || all[n]-0.2<=t {
            let e = n==0 && t<all[0]+0.02 ? 1:Self.out((t-all[n]+0.2)/0.22),q = ratio(n),wide = q>1,a = s*(wide ? 0.74:0.56),b = wide ? a*0.7:a*1.2,edge = s*0.034
            let big = CGSize(width:a+2*edge,height:b+edge*4.4),p = Self.spots[(n*5+show.seed*3)%Self.spots.count],side = n%2==0 ? -1.0:1.0
            let turn = (Self.dice(n*7+show.seed)-0.5)*0.5+(1-e)*0.9*side,grow = 1+(1-e)*0.7
            // Laid out around the point 0, then turned and thrown.
            let paper = colour(0.955,0.935,0.9).cropped(to:CGRect(x:-big.width/2,y:-big.height/2,width:big.width,height:big.height))
            let far = s*(0.012+0.06*(1-e)),shade = colour(0,0,0,0.38).cropped(to:CGRect(x:-big.width/2+far,y:-big.height/2-far*1.4,width:big.width,height:big.height))
            let one = tile(n,CGRect(x:-a/2,y:big.height/2-edge-b,width:a,height:b),flipped:false).composited(over:paper).composited(over:shade)
            let move = CGAffineTransform(scaleX:grow,y:grow).concatenating(CGAffineTransform(rotationAngle:-turn)).concatenating(CGAffineTransform(translationX:w*0.5+(p.0-0.5)*w+(1-e)*w*0.7*side,y:h*(1-p.1)+(1-e)*h*0.25))
            o = one.transformed(by:move).composited(over:o)
        }
        return o
    }
    private static let holes:[(Double,Double)] = [(0.36,0.3),(0.12,0.5),(0.5,0.16),(0.3,0.56),(0.52,0.44)],part = 0.34
    // The camera goes back and the photo turns out to hang in the next one.
    private func nest(_ all:[Double],_ now:Int,_ t:Double)->CIImage {
        let gap = all.indices.contains(now+1) ? all[now+1]-all[now]:1,f = now==0 ? 1:Self.smooth((t-all[now])/min(1,gap*0.75)+0.12),z = pow(1/Self.part,1-f)
        func hole(_ n:Int)->(Double,Double) {Self.holes[((n%5)+5)%5]}
        func room(_ n:Int,_ x:Double,_ y:Double,_ s:Double,_ deep:Int)->CIImage {
            let o = tile(n,CGRect(x:x,y:y,width:w*s,height:h*s));guard deep>0,show.photos.count>1 else {return o}
            let g = hole(n),k = s*Self.part,a = x+g.0*w*s,b = y+g.1*h*s,line = min(w,h)*0.012*s,box = CGRect(x:a,y:b,width:w*k,height:h*k)
            return room(n-1,a,b,k,deep-1).composited(over:colour(0.97,0.97,0.97).cropped(to:flip(box.insetBy(dx:-line,dy:-line)).intersection(bounds))).composited(over:o)
        }
        let g = hole(now);return room(now,g.0/(1-Self.part)*w*(1-z),g.1/(1-Self.part)*h*(1-z),z,2)
    }
    // A film strip that moves to the next frame and stops on its moment.
    private func strip(_ all:[Double],_ now:Int,_ t:Double)->CIImage {
        let next = all.indices.contains(now+1) ? all[now+1]:.infinity,long = min(0.42,(next-all[now])*0.4),k = next.isFinite ? min(1,max(0,(t-next+long)/long)):0
        let at = Double(now)+Self.smooth(k),fast = sin(.pi*k)
        // Upright in a tall film, lying in a wide one.
        let step = tall ? h*0.4:w*0.44,cross = tall ? w:h,edge = cross*0.12
        func box(_ along:Double,_ size:Double,_ from:Double,_ to:Double)->CGRect {tall ? CGRect(x:from,y:along,width:to-from,height:size):CGRect(x:along,y:from,width:size,height:to-from)}
        var o = colour(0.105,0.08,0.07).cropped(to:bounds)
        for n in (now-2)...(now+3) {
            let a = (tall ? h:w)/2-step/2+(Double(n)-at)*step;guard a<(tall ? h:w),a+step>0 else {continue}
            for j in 0..<5 {for x in [edge*0.28,cross-edge*0.72] {o = colour(0.91,0.86,0.8).cropped(to:flip(box(a+step*(Double(j)+0.28)/5,step*0.09,x,x+edge*0.44))).composited(over:o)}}
            let far = min(1,abs(Double(n)-at)),field = box(a+step*0.03,step*0.94,edge,cross-edge)
            var i = tile(n,field)
            if fast>0.2 {i = i.clampedToExtent().applyingFilter("CIMotionBlur",parameters:["inputRadius":step*0.05*fast,"inputAngle":tall ? Double.pi/2:0]).cropped(to:flip(field).integral)}
            if far>0.02 {i = colour(0,0,0,0.55*far).cropped(to:i.extent).composited(over:i)}
            o = i.composited(over:o)
        }
        return o
    }
}
