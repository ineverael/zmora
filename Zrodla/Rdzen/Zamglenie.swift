import Foundation
import CoreImage

// Haze is a bright veil that grows with distance. Where even the darkest colour around a point is bright, there is a veil, and it is taken away.
// Everything comes from the frame itself and changes evenly with it, so nothing flickers and nothing has to be measured ahead.
enum Clearing {
    // How bright the veil itself is, against white.
    static let air = 0.92
    // Height of the small picture on which the veil is looked for, the same in the preview and in the film.
    static let rows = 180.0
    // small: the picture made small. low: the darkest of its neighbours. Sums for a line that follows the edges of the picture.
    private static let sums = Dots.made("hazeSums",["small","low"],["par"],"","""
     vec4 c = READ(small,g), d = READ(low,g);
     float y = clamp(dot(c.rgb,vec3(0.2126,0.7152,0.0722))*par.x,0.0,1.2), v = clamp(min(d.r,min(d.g,d.b))*par.x,0.0,1.0);
     return vec4(y,v,y*v,y*y);
    """)
    private static let lines = Dots.made("hazeLines",["sums"],[],"","""
     vec4 s = READ(sums,g);
     float a = clamp((s.z-s.x*s.y)/(max(s.w-s.x*s.x,0.0)+0.004),-1.0,1.5);
     return vec4(a,s.y-a*s.x,0.0,1.0);
    """)
    // par: one over white, strength, brightness of the veil. net: scale of the small picture and its corner.
    private static let work = Dots.made("hazeOut",["src","lines"],["par","net"],"",text)
    private static let text = """
     vec4 c = READ(src,g);vec2 q = (g-net.zw)*net.xy;vec4 l = READ(lines,q);
     vec3 u = c.rgb*par.x;
     float y = dot(u,vec3(0.2126,0.7152,0.0722)), v = clamp(l.r*y+l.g,0.0,par.z), t = max(0.32,1.0-par.y*v/par.z);
     float n = y<par.z ? max(par.z-(par.z-y)/t,y*0.3) : y;
     float k = min(1.0+(1.0/t-1.0)*0.5,1.8);
     vec3 o = max(vec3(n)+(u-vec3(y))*k,vec3(0.0));
     return vec4(o/par.x,c.a);
    """
    // The same without cutting what is below black.
    private static let free = Dots.made("hazeOutOpen",["src","lines"],["par","net"],"",text.replacingOccurrences(of:"max(vec3(n)+(u-vec3(y))*k,vec3(0.0))",with:"vec3(n)+(u-vec3(y))*k"))
    // Building the kernels takes a moment, so it is done before the first frame needs them.
    static func warm() {_ = sums;_ = lines;_ = work;_ = free}
    private static func run(_ k:(new:CIKernel?,old:CIKernel?),_ cpu:Bool,_ r:CGRect,_ rooms:[CGRect],_ all:[Any])->CIImage? {
        (cpu ? k.old:(k.new ?? k.old))?.apply(extent:r,roiCallback:{i,x in rooms[Int(i)].isNull ? x:rooms[Int(i)]},arguments:all)?.cropped(to:r)
    }
    // seen: the whole visible picture. white: the number of white in this picture.
    static func draw(_ i:CIImage,_ strength:Double,_ seen:CGRect,white:Double,open:Bool = false,cpu:Bool)->CIImage {
        let r = i.extent;guard strength>0,!seen.isEmpty,!r.isEmpty,!r.isInfinite else {return i}
        let s = min(1,rows/min(seen.width,seen.height)),w = max(2,(r.width*s).rounded(.up)),h = max(2,(r.height*s).rounded(.up)),x = w/r.width,y = h/r.height,box = CGRect(x:0,y:0,width:w,height:h)
        let small = i.clampedToExtent().transformed(by:CGAffineTransform(translationX:-r.minX,y:-r.minY).concatenating(CGAffineTransform(scaleX:x,y:y)),highQualityDownsample:true).cropped(to:box)
        let low = small.clampedToExtent().applyingFilter("CIMorphologyRectangleMinimum",parameters:["inputWidth":5,"inputHeight":5]).cropped(to:box)
        func soft(_ i:CIImage,_ d:Double)->CIImage {i.clampedToExtent().applyingGaussianBlur(sigma:d).cropped(to:box)}
        guard let a = run(sums,cpu,box,[box,box],[small.clampedToExtent(),low.clampedToExtent(),CIVector(x:1/white,y:0,z:0,w:0)]),
              let b = run(lines,cpu,box,[box],[soft(a,7).clampedToExtent()]),
              let c = run(open ? free:work,cpu,r,[.null,box],[i.clampedToExtent(),soft(b,4).clampedToExtent(),CIVector(x:1/white,y:0.9*strength,z:air,w:0),CIVector(x:x,y:y,z:r.minX,w:r.minY)]) else {return i}
        return c
    }
}
// Brightness of a whole frame changed in its light, as the camera changes it.
enum Lamp {
    // Which numbers the picture is made of here.
    enum Kind:Double {case screen = 0,log = 1,hlg = 2}
    private static let work = Dots.made("lamp",["src"],["par"],"""
    float opened(float v) {return v<=0.857142857 ? v/0.857142857 : 1.0+(v-0.857142857)*10.5;}
    float closed(float v) {return v<=1.0 ? max(v,0.0)*0.857142857 : 0.857142857+min(1.0,(v-1.0)/1.5)*0.142857143;}
    float lit(float v,float k) {
     float r = pow(0.3818*v/(1.0523-v),1.25)*k, x = pow(r,0.8);return min(1.0,1.0523*x/(x+0.3818));
    }
    float glowing(float h,float k) {
     float e = (h<=0.5 ? h*h/3.0 : (exp((h-0.55991073)/0.17883277)+0.28466892)/12.0)*k;
     return e<=1.0/12.0 ? sqrt(3.0*e) : min(1.0,0.17883277*log(12.0*e-0.28466892)+0.55991073);
    }
    """,{
        func all(_ f:(String)->String)->String {"vec3("+["c.r","c.g","c.b"].map(f).joined(separator:",")+")"}
        return """
         vec4 c = READ(src,g);vec3 o;
         if (par.y<0.5) {o = \(all{"closed(opened(\($0))*par.x)"});}
         else if (par.y<1.5) {o = \(all{"closed(lit(clamp(opened(\($0)),0.0,0.9999),par.x))"});}
         else {o = \(all{"glowing(max(\($0),0.0),par.x)"});}
         return vec4(o,c.a);
        """
    }())
    // The same for a picture with its real numbers, above white and below black.
    private static let free = Dots.made("lampOpen",["src"],["par"],"""
    float lit(float v,float k) {
     float x = clamp(v,0.0,0.9999), r = pow(0.3818*x/(1.0523-x),1.25)*k, y = pow(r,0.8);return 1.0523*y/(y+0.3818)+(v-x)*pow(k,0.4167);
    }
    float glowing(float h,float k) {
     float e = (h<=0.5 ? h*h/3.0 : (exp((h-0.55991073)/0.17883277)+0.28466892)/12.0)*k;
     return e<=1.0/12.0 ? sqrt(3.0*e) : 0.17883277*log(12.0*e-0.28466892)+0.55991073;
    }
    ""","""
     vec4 c = READ(src,g);vec3 o;
     if (par.y<0.5) {o = c.rgb*par.x;}
     else if (par.y<1.5) {o = vec3(lit(c.r,par.x),lit(c.g,par.x),lit(c.b,par.x));}
     else {o = vec3(glowing(max(c.r,0.0),par.x),glowing(max(c.g,0.0),par.x),glowing(max(c.b,0.0),par.x));}
     return vec4(o,c.a);
    """)
    static func warm() {_ = work;_ = free}
    // light: how many times brighter. gamma: how the recording turned light into its numbers.
    static func draw(_ i:CIImage,_ light:Double,_ kind:Kind,open:Bool = false,cpu:Bool)->CIImage {
        let work = open ? free:work
        guard abs(light-1)>0.0005,!i.extent.isInfinite,let k = cpu ? work.old:(work.new ?? work.old) else {return i}
        let v = kind == .screen ? pow(light,1/2.4):light
        return k.apply(extent:i.extent,roiCallback:{_,r in r},arguments:[i,CIVector(x:v,y:kind.rawValue,z:0,w:0)]) ?? i
    }
}
