import Foundation
import CoreImage
import simd

// Another sky in place of the recorded one: a picture of the user, or one drawn here.
struct NewSky:Codable,Hashable {
    // The words are written in projects and used by the assistant.
    enum Kind:String,Codable,CaseIterable {
        case clear = "czyste",clouds = "chmury",sunset = "zachod",overcast = "pochmurne"
        var title:String {["Czyste niebo","Białe chmury","Zachód słońca","Pochmurne"][Kind.allCases.firstIndex(of:self)!]}
    }
    var path:String?            // the user's picture, a photo kept like the ones on the timeline. Nothing: the drawn one
    var kind = Kind.clouds
    var x = 0.0                 // moved from the middle, in widths and heights of the picture, to the right and down
    var y = 0.0
    var size = 1.0              // 1 just covers the picture
    var soft = 0.0              // how soft the edge is
    var match = 0.3             // how much the rest of the picture takes from the light of this sky
    var light = 0.0             // stops
    var flip = false
    var still = false           // does not go with the camera
    var at = 0.0                // the second of the recording in which it lies as set. Later it goes with the camera
    var valid:Bool {
        (-1...1).contains(x) && (-1...1).contains(y) && (0.5...3).contains(size) && (0...1).contains(soft) && (0...1).contains(match) && (-2...2).contains(light) && at.isFinite && (0..<360000).contains(at) && (path?.hasPrefix("/") ?? true)
    }
}
extension Clip {
    var skyValid:Bool {sky?.valid ?? true}
    // A new sky only where one can be found.
    var newSky:NewSky? {show==nil ? sky:nil}
    // The movement of the sky, measured on whole pieces of the recording, so a small trim needs no new work.
    func skyNeed(_ fps:Int)->Prep? {
        guard let s = newSky,!s.still,!still else {return nil}
        let long = SilhouetteMaker.piece,a = (min(start,s.at)/long+0.0001).rounded(.down)*long,b = max(a+long,(max(end,s.at)/long-0.0001).rounded(.up)*long)
        return Prep(kind:.drift,path:path,from:a,to:b,level:SilhouetteMaker.rate(self,fps))
    }
}
enum SkyArt {
    static let size = (w:2048,h:1024)
    private static let lock = NSLock()
    private static var made:[NewSky.Kind:CIImage] = [:],tones:[String:SIMD3<Double>] = [:]
    static func forget() {lock.lock();made = [:];tones = [:];lock.unlock()}
    private static func ease(_ a:Double,_ b:Double,_ v:Double)->Double {let t = min(1,max(0,(v-a)/(b-a)));return t*t*(3-2*t)}
    private static func dice(_ x:Int,_ y:Int)->Double {
        var h = UInt32(truncatingIfNeeded:x &* 374761393 &+ y &* 668265263);h = (h^(h>>13)) &* 1274126177;return Double((h^(h>>16))&0xffffff)/16777215
    }
    private static func noise(_ x:Double,_ y:Double)->Double {
        let i = x.rounded(.down),j = y.rounded(.down),u = x-i,v = y-j,a = Int(i),b = Int(j),p = u*u*(3-2*u),q = v*v*(3-2*v)
        let top = dice(a,b)*(1-p)+dice(a+1,b)*p,low = dice(a,b+1)*(1-p)+dice(a+1,b+1)*p;return top*(1-q)+low*q
    }
    private static func puffs(_ x:Double,_ y:Double)->Double {
        var s = 0.0,k = 0.5,u = x,v = y
        for _ in 0..<6 {s += noise(u,v)*k;let n = u*1.62+v*1.21;v = v*1.62-u*1.21+17.3;u = n+5.1;k *= 0.5}
        return s
    }
    // Colour of a drawn sky. x: -1...1 across, e: height over the horizon, 0...1.
    static func colour(_ kind:NewSky.Kind,_ x:Double,_ e:Double)->SIMD3<Double> {
        func way(_ stops:[(Double,SIMD3<Double>)])->SIMD3<Double> {
            guard let k = stops.lastIndex(where:{$0.0<=e}) else {return stops[0].1};guard k+1<stops.count else {return stops[k].1}
            let t = ease(stops[k].0,stops[k+1].0,e);return stops[k].1*(1-t)+stops[k+1].1*t
        }
        let z = 1/(e*0.9+0.13),u = x*2*z,v = z*1.7,base:SIMD3<Double>
        switch kind {
        case .clear:base = way([(0,SIMD3(0.80,0.88,0.94)),(0.35,SIMD3(0.55,0.73,0.90)),(1,SIMD3(0.23,0.46,0.76))])
        case .clouds:base = way([(0,SIMD3(0.78,0.86,0.93)),(0.35,SIMD3(0.50,0.69,0.88)),(1,SIMD3(0.20,0.43,0.74))])
        case .sunset:base = way([(0,SIMD3(1.00,0.70,0.36)),(0.22,SIMD3(0.96,0.54,0.38)),(0.5,SIMD3(0.66,0.42,0.52)),(1,SIMD3(0.25,0.27,0.48))])+SIMD3(0.16,0.10,0.02)*exp(-(x*x*3+e*e*14))
        case .overcast:base = way([(0,SIMD3(0.80,0.82,0.84)),(1,SIMD3(0.62,0.65,0.69))])
        }
        if kind == .clear {return base}
        let n = puffs(u+11,v+3),n2 = puffs(u+11.10,v+2.86),shade = min(1,max(0,0.5+(n-n2)*3.2))
        let from = kind == .overcast ? 0.26:(kind == .sunset ? 0.50:0.49),thick = ease(from,from+(kind == .overcast ? 0.34:0.20),n)*ease(0.0,0.10,e)
        let (lit,dark):(SIMD3<Double>,SIMD3<Double>)
        switch kind {
        case .sunset:lit = SIMD3(1.0,0.66,0.46);dark = SIMD3(0.42,0.30,0.42)
        case .overcast:lit = SIMD3(0.84,0.86,0.88);dark = SIMD3(0.50,0.53,0.57)
        default:lit = SIMD3(0.98,0.985,0.99);dark = SIMD3(0.70,0.76,0.84)
        }
        let cloud = dark*(1-shade)+lit*shade,a = thick*(kind == .overcast ? 0.75:0.92);return base*(1-a)+cloud*a
    }
    private static func drawn(_ kind:NewSky.Kind)->CIImage {
        lock.lock();defer {lock.unlock()};if let i = made[kind] {return i}
        let (w,h) = size;var d = [UInt8](repeating:255,count:w*h*4)
        d.withUnsafeMutableBufferPointer{p in
            let q = UncheckedSendable(p.baseAddress!)
            DispatchQueue.concurrentPerform(iterations:h){y in for x in 0..<w {
                let c = colour(kind,Double(x)/Double(w)*2-1,1-(Double(y)+0.5)/Double(h)),grain = dice(x,y+5000)
                for k in 0..<3 {q.value[(y*w+x)*4+k] = UInt8(min(255,max(0,c[k]*255+grain)))}
            }}
        }
        let i = CIImage(bitmapData:Data(d),bytesPerRow:w*4,size:CGSize(width:w,height:h),format:.RGBA8,colorSpace:nil);made[kind] = i;return i
    }
    private struct UncheckedSendable:@unchecked Sendable {let value:UnsafeMutablePointer<UInt8>;init(_ v:UnsafeMutablePointer<UInt8>) {value = v}}
    // The picture itself, in the numbers of the film. Nothing when its file is lost.
    static func picture(_ s:NewSky,_ side:Double,hdr:Bool,cpu:Bool)->CIImage? {
        if let p = s.path {return PhotoStore.shared.get(p,side,hdr:hdr,cpu:cpu)}
        let i = drawn(s.kind);return hdr ? scaled(i,Light.white):i
    }
    private static func scaled(_ i:CIImage,_ k:Double)->CIImage {i.applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:k,y:0,z:0,w:0),"inputGVector":CIVector(x:0,y:k,z:0,w:0),"inputBVector":CIVector(x:0,y:0,z:k,w:0)])}
    // Light that falls from this sky on the ground, as a gain of every colour. Only a hint, 1 is no change.
    static func tone(_ s:NewSky,cpu:Bool = false)->SIMD3<Double> {
        let full:SIMD3<Double>
        if let p = s.path {
            lock.lock();let known = tones[p];lock.unlock()
            if let known {full = known} else {
                guard let i = PhotoStore.shared.get(p,360,cpu:cpu) else {return SIMD3(repeating:1)}
                // Its lower half, where light is less blue.
                let e = i.extent,part = CGRect(x:e.minX,y:e.minY,width:e.width,height:e.height/2)
                var v = [Float](repeating:0,count:4);(cpu ? Renderer.software:Renderer.gpu).render(i.applyingFilter("CIAreaAverage",parameters:["inputExtent":CIVector(cgRect:part)]),toBitmap:&v,rowBytes:16,bounds:CGRect(x:0,y:0,width:1,height:1),format:.RGBAf,colorSpace:nil)
                full = tone(of:SIMD3(Double(v[0]),Double(v[1]),Double(v[2])));lock.lock();tones[p] = full;lock.unlock()
            }
        } else {
            switch s.kind {
            case .clear,.clouds:full = SIMD3(repeating:1)
            case .sunset:full = SIMD3(1.16,0.95,0.78)*0.90
            case .overcast:full = SIMD3(0.97,1.0,1.04)*0.90
            }
        }
        return simd_double3(pow(full.x,s.match*2),pow(full.y,s.match*2),pow(full.z,s.match*2))
    }
    static func tone(of c:SIMD3<Double>)->SIMD3<Double> {
        let y = max(0.02,simd_dot(c,Grader.luma)),bright = min(1.06,max(0.75,pow(y/0.62,0.35)));var g = SIMD3(repeating:1.0)
        for k in 0..<3 {g[k] = min(1.25,max(0.75,pow(max(0.02,c[k])/y,0.35)))}
        return g/simd_dot(g,Grader.luma)*bright
    }
    // The sky as it lies over an upright picture. Beyond its left and right edge it goes on mirrored, above and below as it ended.
    // move: how the camera went since the sky was put there, in points from the top left corner.
    static func laid(_ s:NewSky,_ up:CGSize,_ move:CGAffineTransform,hdr:Bool,cpu:Bool)->CIImage? {
        guard let i = picture(s,min(up.width,up.height)*min(2,s.size),hdr:hdr,cpu:cpu) else {return nil}
        let e = i.extent,k = max(up.width/e.width,up.height/e.height)*s.size,to = CGRect(origin:.zero,size:up),turn = CGAffineTransform(a:1,b:0,c:0,d:-1,tx:0,ty:up.height)
        // From the picture with 0 in its middle.
        let put = CGAffineTransform(scaleX:s.flip ? -k:k,y:k).concatenating(CGAffineTransform(translationX:up.width/2+s.x*up.width,y:up.height/2-s.y*up.height)).concatenating(turn).concatenating(move).concatenating(turn)
        let seen = to.applying(put.inverted()),first = Int(((seen.minX+e.width/2)/e.width).rounded(.down)),last = Int(((seen.maxX+e.width/2)/e.width).rounded(.down))
        // A sky that has gone very far is left at its edge.
        let mid = (first+last)/2,over = 2/k,middle = i.clampedToExtent().transformed(by:CGAffineTransform(translationX:-e.midX,y:-e.midY))
        let one = middle.cropped(to:CGRect(x:-e.width/2-over,y:min(-e.height/2,seen.minY-8/k),width:e.width+2*over,height:max(e.height/2,seen.maxY+8/k)-min(-e.height/2,seen.minY-8/k)))
        var out:CIImage?
        for n in max(first,mid-4)...min(last,mid+4) {
            let t = one.transformed(by:CGAffineTransform(a:n%2==0 ? 1:-1,b:0,c:0,d:1,tx:CGFloat(n)*e.width,ty:0).concatenating(put)).cropped(to:to);out = out.map{t.composited(over:$0)} ?? t
        }
        return out?.cropped(to:to)
    }
    // Thin branches keep some of the old sky in their points. It is taken out before the new one comes, so nothing glows around them.
    private static let work = Dots.made("newSky",["src","mask","old","fresh"],["tone"],"","""
     vec3 s = READ(src,g).rgb;float m = clamp(READ(mask,g).r,0.0,1.0);vec4 o = READ(old,g);
     vec3 n = clamp(READ(fresh,g).rgb*tone.w,vec3(0.0),vec3(1.0));
     vec3 k = o.rgb/max(o.a,0.02);
     vec3 f = mix(s*(1.0-m),max(s-k*m,vec3(0.0)),smoothstep(0.02,0.10,o.a));
     f *= 1.0-smoothstep(0.90,1.0,m);
     return vec4(f*tone.rgb+n*m,1.0);
    """)
    static func join(_ image:CIImage,_ fresh:CIImage,_ mask:CIImage,_ s:NewSky,side:Double,edge:CGRect,cpu:Bool)->CIImage {
        guard let k = cpu ? work.old:(work.new ?? work.old),edge.width>=1,edge.height>=1 else {return image}
        let m = s.soft>0 ? mask.clampedToExtent().applyingGaussianBlur(sigma:s.soft*0.03*side).cropped(to:edge):mask
        let none = CIImage(color:CIColor(red:0,green:0,blue:0,alpha:0)).cropped(to:edge)
        let old = image.applyingFilter("CIBlendWithRedMask",parameters:["inputBackgroundImage":none,"inputMaskImage":mask]).cropped(to:edge).applyingGaussianBlur(sigma:0.03*side).cropped(to:edge)
        let t = tone(s,cpu:cpu),light = exp2(s.light/2.4)
        return k.apply(extent:edge,roiCallback:{_,r in r},arguments:[image,m,old,fresh,CIVector(x:t.x,y:t.y,z:t.z,w:light)]) ?? image
    }
}
