import Foundation
import CoreImage

// Takes noise out of a recorded frame before anything else touches its colours: first with the frames next to it, moved onto this one, then inside the frame.
// A neighbour counts only where it shows the same thing, so nothing leaves a trail and a cut in the recording mixes nothing.
enum Quiet {
    // How strong a noise is looked for, as its spread in the numbers of the picture.
    static func spread(_ strength:Double)->Double {0.08*pow(min(1,max(0,strength)),1.5)}
    private static let luma = "vec3(0.2126,0.7152,0.0722)"
    private static let square:[(Int,Int)] = [(-1,-1),(0,-1),(1,-1),(-1,0),(0,0),(1,0),(-1,1),(0,1),(1,1)]
    // The same line of work for each of the nine places around: # is its number, @ its shift.
    private static func nine(_ line:String)->String {
        var s = "";for (k,o) in square.enumerated() {s += line.replacingOccurrences(of:"#",with:String(k)).replacingOccurrences(of:"@",with:at(o.0,o.1))+"\n"}
        return s
    }
    private static func at(_ i:Int,_ j:Int)->String {"vec2(\(i).0,\(j).0)"}
    // Brightness of three frames side by side, half as large: this one, the earlier, the later.
    private static let pack = Dots.made("noisePack",["now","past","later"],[],"","""
     vec2 p = g*2.0;vec3 l = \(luma);
     return vec4(dot(READ(now,p).rgb,l),dot(READ(past,p).rgb,l),dot(READ(later,p).rgb,l),1.0);
    """)
    private static let half = Dots.made("noiseHalf",["src"],[],"","""
     vec2 p = g*2.0;return READ(src,p);
    """)
    // Difference between a place now and a moved place of a neighbour.
    private static func cost(_ side:String,_ off:String,_ to:String)->String {
        "\(to) = 0.0;"+nine("p = g+@+\(off);\(to) += abs(c#-READ(src,p).\(side));")
    }
    private static let here = nine("p = g+@;float c# = READ(src,p).r;")
    // The smallest picture: every shift up to three points. Shifts are kept in points of the level they come from.
    private static func first(_ side:String,_ n:String)->String {"""
     vec2 b\(n) = vec2(0.0);float s\(n);\(cost(side,"vec2(0.0)","s\(n)"));s\(n) *= 0.9;
     for (int j=-3;j<=3;j++) {for (int i=-3;i<=3;i++) {
      o = vec2(float(i),float(j));\(cost(side,"o","s"));s += 0.002*length(o);
      if (s<s\(n)) {s\(n) = s;b\(n) = o;}
     }}
    """}
    private static let begin = Dots.made("noiseBegin",["src"],[],"","""
     vec2 p, o;float s;
     \(here)
     \(first("g","1"))
     \(first("b","2"))
     return vec4(b1,b2);
    """)
    // A larger picture: the shift of this place or of a place beside it, then its surroundings.
    private static func beside(_ side:String,_ n:String,_ part:String)->String {
        var s = "";let all:[(Int,Int)] = [(0,0),(1,0),(-1,0),(0,1),(0,-1)]
        for o in all {s += "p = q+\(at(o.0,o.1));o = floor(READ(low,p).\(part)*2.0+0.5);"+cost(side,"o","s")+"if (s<s\(n)) {s\(n) = s;b\(n) = o;}\n"}
        return s
    }
    private static func next(_ side:String,_ n:String,_ part:String,_ fine:Bool)->String {"""
     vec2 b\(n) = vec2(0.0), a\(n);float s\(n);\(cost(side,"vec2(0.0)","s\(n)"))
     \(beside(side,n,part))
     a\(n) = b\(n);
     for (int j=-1;j<=1;j++) {for (int i=-1;i<=1;i++) {
      o = a\(n)+vec2(float(i),float(j));\(cost(side,"o","s"));s += 0.0005;
      if (s<s\(n)) {s\(n) = s;b\(n) = o;}
     }}
     \(fine ? """
     o = b\(n)+vec2(1.0,0.0);\(cost(side,"o","s"));e = s;o = b\(n)-vec2(1.0,0.0);\(cost(side,"o","s"));
     a\(n).x = clamp(0.5*(s-e)/max(s+e-2.0*s\(n),0.0001),-0.5,0.5);
     o = b\(n)+vec2(0.0,1.0);\(cost(side,"o","s"));e = s;o = b\(n)-vec2(0.0,1.0);\(cost(side,"o","s"));
     a\(n).y = clamp(0.5*(s-e)/max(s+e-2.0*s\(n),0.0001),-0.5,0.5);
     b\(n) += a\(n);
     """:"")
    """}
    private static func level(_ name:String,_ fine:Bool)->(new:CIKernel?,old:CIKernel?) {Dots.made(name,["src","low"],[],"","""
     vec2 p, o, q = g*0.5;float s, e = 0.0;
     \(here)
     \(next("g","1","rg",fine))
     \(next("b","2","ba",fine))
     return vec4(b1,b2);
    """)}
    private static let follow = level("noiseFollow",false),settle = level("noiseSettle",true)
    // par: spread of brightness, of colour, whether there is an earlier and a later frame. net: scale of the shifts.
    private static func meet(_ side:String,_ n:String,_ part:String,_ on:String)->String {"""
     float y\(n) = 0.0, k\(n) = 0.0;vec3 z\(n) = vec3(0.0);
     if (\(on)>0.5) {
      float v = 0.0, m = 0.0;vec3 h = vec3(0.0), x, d;vec2 w = m0.\(part)*net.y;
      \(nine("p = g+@+w;x = READ(\(side),p).rgb;d = c#-x;e = dot(d,l);v += e*e;m += e;h += d-vec3(e);"))p = g+w;z\(n) = READ(\(side),p).rgb;
      v /= 9.0;m = m*m/9.0;h /= 9.0;
      float t = 2.0*par.x*par.x, u = max(t,0.5*par.y*par.y), r = dot(h,h)/(3.0*par.y*par.y+0.000001);
      y\(n) = par.x>0.0 ? exp(-2.5*max(0.0,max(v/t-1.4,(m/t-3.0)*0.5))) : 0.0;
      k\(n) = par.y>0.0 ? exp(-1.2*max(0.0,max(max(v/u-1.6,(m/u-3.0)*0.5),r-1.5))) : 0.0;
     }
    """}
    private static let merge = Dots.made("noiseMerge",["now","past","later","move"],["par","net"],"","""
     vec2 p, q = g*net.x;vec3 l = \(luma);float e;vec4 m0 = READ(move,q);
     \(nine("p = g+@;vec3 c# = READ(now,p).rgb;"))
     \(meet("past","1","rg","par.z"))
     \(meet("later","2","ba","par.w"))
     float a = dot(c4,l), a1 = dot(z1,l), a2 = dot(z2,l), n = 1.0+y1+y2, y = (a+y1*a1+y2*a2)/n;
     vec3 c = (c4-vec3(a)+k1*(z1-vec3(a1))+k2*(z2-vec3(a2)))/(1.0+k1+k2);
     return vec4(vec3(y)+c,(1.0+y1*y1+y2*y2)/(n*n));
    """)
    // Brightness, its soft form and its slopes: enough to tell whether two places look alike.
    private static let signs = Dots.made("noiseSigns",["src"],[],"","""
     vec2 p;vec3 l = \(luma);
     \(nine("p = g+@;float c# = dot(READ(src,p).rgb,l);"))
     return vec4(c4,(c0+c2+c6+c8+2.0*(c1+c3+c5+c7)+4.0*c4)/16.0,(c2+c8-c0-c6+2.0*(c5-c3))/8.0,(c6+c8-c0-c2+2.0*(c7-c1))/8.0);
    """)
    private static let alike = Dots.made("noiseAlike",["src","signs"],["par"],"","""
     vec2 p;vec4 c = READ(signs,g), x, d;float k = 1.0/(6.0*par.x*par.x*max(READ(src,g).a,0.1)), n = 0.0, y = 0.0, w;
     for (int j=-3;j<=3;j++) {for (int i=-3;i<=3;i++) {
      p = g+vec2(float(i),float(j));x = READ(signs,p);d = x-c;
      w = exp(-1.1*max(0.0,(d.y*d.y*7.1+d.z*d.z*5.33+d.w*d.w*5.33)*k-0.7)-0.04*float(i*i+j*j));
      n += w;y += w*x.r;
     }}
     return vec4(y/n,0.0,0.0,1.0);
    """)
    // Colour without brightness, four times smaller.
    private static let low = Dots.made("noiseLow",["src"],[],"","""
     vec2 p;vec3 c = vec3(0.0);
     p = g*4.0+vec2(-1.0,-1.0);c += READ(src,p).rgb*0.25;p = g*4.0+vec2(1.0,-1.0);c += READ(src,p).rgb*0.25;
     p = g*4.0+vec2(-1.0,1.0);c += READ(src,p).rgb*0.25;p = g*4.0+vec2(1.0,1.0);c += READ(src,p).rgb*0.25;
     float y = dot(c,\(luma));return vec4(c.r-y,c.b-y,y,1.0);
    """)
    // par: spread of colour, of brightness, step between points.
    private static let calm = Dots.made("noiseCalm",["src"],["par"],"","""
     vec2 p;vec4 c = READ(src,g), x, d;vec2 u = vec2(0.0);float n = 0.0, w;
     for (int j=-2;j<=2;j++) {for (int i=-2;i<=2;i++) {
      p = g+vec2(float(i),float(j))*par.z;x = READ(src,p);d = x-c;
      w = exp(-dot(d.rg,d.rg)*par.x-d.b*d.b*par.y-0.12*float(i*i+j*j));
      n += w;u += w*x.rg;
     }}
     return vec4(u/n,c.b,1.0);
    """)
    private static let join = Dots.made("noiseJoin",["now","src","light","low","soft"],["par"],"","""
     vec4 o = READ(now,g);vec3 l = \(luma), t = READ(src,g).rgb;vec2 q = g*0.25;
     float y0 = dot(o.rgb,l), y1 = dot(t,l), y = par.x>0.0 ? READ(light,g).r : y0;
     vec2 u = o.rb-vec2(y0);
     if (par.y>0.0) {
      vec2 f = t.rb-vec2(y1)-READ(low,q).rg;float e = dot(f,f);
      u = READ(soft,q).rg+f*e/(e+par.y*par.y*1.5);
     }
     float r = y+u.x, b = y+u.y;
     return vec4(r,(y-0.2126*r-0.0722*b)/0.7152,b,o.a);
    """)
    static func warm() {_ = pack;_ = half;_ = begin;_ = follow;_ = settle;_ = merge;_ = signs;_ = alike;_ = low;_ = calm;_ = join}
    static var broken:[String] {
        let all:[(String,(new:CIKernel?,old:CIKernel?))] = [("pack",pack),("half",half),("begin",begin),("follow",follow),("settle",settle),("merge",merge),("signs",signs),("alike",alike),("low",low),("calm",calm),("join",join)]
        var s:[String] = [];for (n,k) in all {if k.new==nil {s.append(n+" metal")};if k.old==nil {s.append(n+" cpu")}}
        return s
    }
    // reach: for every picture, how its points lie against the result and how far around a place is read. A large picture is drawn in pieces, and each piece asks only for what it needs.
    private static func run(_ k:(new:CIKernel?,old:CIKernel?),_ cpu:Bool,_ r:CGRect,_ all:[Any],_ reach:[(scale:Double,pad:Double)])->CIImage? {
        let ends = all.map{($0 as? CIImage).map{$0.clampedToExtent()} ?? $0}
        return (cpu ? k.old:(k.new ?? k.old))?.apply(extent:r,roiCallback:{i,d in
            let (s,p) = reach[Int(i)];return CGRect(x:d.minX*s,y:d.minY*s,width:d.width*s,height:d.height*s).insetBy(dx:-p-1,dy:-p-1).integral
        },arguments:ends)?.cropped(to:r)
    }
    // Two strengths, 0...1: grain of brightness and patches of colour.
    struct Power:Equatable {var light = 0.0,colour = 0.0;var none:Bool {light<=0 && colour<=0}}
    // A preview works on a smaller picture, in which the same noise is weaker. Patches of colour are wide, so they lose less.
    static func shrink(_ i:CIImage,_ most:Double = 1920)->CIImage {
        var o = i,long = max(i.extent.width,i.extent.height)
        func scaled(_ x:CIImage,_ k:Double)->CIImage {
            let w = (x.extent.width*k).rounded(),h = (x.extent.height*k).rounded()
            return x.clampedToExtent().transformed(by:CGAffineTransform(scaleX:w/x.extent.width,y:h/x.extent.height)).cropped(to:CGRect(x:0,y:0,width:w,height:h))
        }
        while long>=most*1.99 {o = scaled(o,0.5);long = max(o.extent.width,o.extent.height)}
        return long>most*1.01 ? scaled(o,most/long):o
    }
    // One frame of a clip. size: how large it was recorded, because a proxy is smaller too.
    static func frame(_ b:CVPixelBuffer,_ near:(CVPixelBuffer?,CVPixelBuffer?),_ p:Power,size:CGSize,preview:Bool,cpu:Bool)->CIImage {
        func image(_ b:CVPixelBuffer)->CIImage {let i = CIImage(cvPixelBuffer:b,options:[.colorSpace:NSNull()]);return preview ? shrink(i):i}
        func fits(_ n:CVPixelBuffer?)->CVPixelBuffer? {n.flatMap{CVPixelBufferGetWidth($0)==CVPixelBufferGetWidth(b) && CVPixelBufferGetHeight($0)==CVPixelBufferGetHeight(b) ? $0:nil}}
        let i = image(b),k = min(1,max(i.extent.width,i.extent.height)/max(1,size.width,size.height))
        return draw(i,(fits(near.0).map(image),fits(near.1).map(image)),light:p.light,colour:p.colour,scale:k,cpu:cpu)
    }
    // near: the frame before and the frame after, of the same size, where there are any. All begin at zero.
    static func draw(_ i:CIImage,_ near:(CIImage?,CIImage?),light:Double,colour:Double,scale:Double = 1,cpu:Bool)->CIImage {
        let r = i.extent;guard light>0 || colour>0,!r.isInfinite,r.width>=64,r.height>=64 else {return i}
        func box(_ k:Double)->CGRect {CGRect(x:0,y:0,width:(r.width/k).rounded(.up),height:(r.height/k).rounded(.up))}
        let sy = spread(light)*scale,sc = spread(colour)*scale.squareRoot();var t = i
        if near.0 != nil || near.1 != nil {
            let a = near.0 ?? i,b = near.1 ?? i
            // The longest shift grows with the picture: 3 points in the smallest one, then twice that and a point or so in every next.
            guard let h = run(pack,cpu,box(2),[i,a,b],[(2,1),(2,1),(2,1)]),let q = run(half,cpu,box(4),[h],[(2,1)]),let e = run(half,cpu,box(8),[q],[(2,1)]),let s = run(half,cpu,box(16),[e],[(2,1)]),
                  let m0 = run(begin,cpu,box(16),[s],[(1,4)]),let m1 = run(follow,cpu,box(8),[e,m0],[(1,9),(0.5,2)]),let m2 = run(settle,cpu,box(4),[q,m1],[(1,18),(0.5,2)]),
                  let out = run(merge,cpu,r,[i,a,b,m2,CIVector(x:sy,y:sc,z:near.0==nil ? 0:1,w:near.1==nil ? 0:1),CIVector(x:0.25,y:4,z:0,w:0)],[(1,1),(1,66),(1,66),(0.25,1)]) else {return i}
            t = out
        }
        var y = t,small = t,soft = t
        if light>0 {
            guard let f = run(signs,cpu,r,[t],[(1,1)]),let o = run(alike,cpu,r,[t,f,CIVector(x:sy,y:0,z:0,w:0)],[(1,1),(1,3)]) else {return i}
            y = o
        }
        if colour>0 {
            guard let l = run(low,cpu,box(4),[t],[(4,2)]) else {return i}
            small = l;soft = l
            for (step,wide) in [(1.0,2.2),(2.0,1.6),(4.0,1.2)] {
                let k = sc*wide,b = max(sy,sc*0.5)*0.8+0.012
                guard let n = run(calm,cpu,box(4),[soft,CIVector(x:1/(2*k*k),y:1/(2*b*b),z:step,w:0)],[(1,step*2)]) else {return i}
                soft = n
            }
        }
        return run(join,cpu,r,[i,t,y,small,soft,CIVector(x:sy,y:sc,z:0,w:0)],[(1,0),(1,0),(1,0),(0.25,1),(0.25,1)]) ?? i
    }
}
