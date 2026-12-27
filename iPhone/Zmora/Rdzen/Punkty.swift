import Foundation
import CoreImage
import CoreText

// Two looks drawn point by point: a cloud of glowing points, and letters in the colours of the picture.
// Everything comes from the place, the moment and the picture, so the preview and the film agree.
enum Dots {
    // One text for both languages of kernels. READ takes only names.
    private static func made(_ name:String,_ samplers:[String],_ values:[String],_ tools:String,_ work:String)->(new:CIKernel?,old:CIKernel?) {
        func metal(_ s:String)->String {s.replacingOccurrences(of:#"READ\((\w+),(\w+)\)"#,with:"$1.sample($1.transform($2))",options:.regularExpression).replacingOccurrences(of:"vec",with:"float")}
        func plain(_ s:String)->String {s.replacingOccurrences(of:"atan2(",with:"atan(").replacingOccurrences(of:#"READ\((\w+),(\w+)\)"#,with:"sample($1,samplerTransform($1,$2))",options:.regularExpression)}
        let a = "#include <CoreImage/CoreImage.h>\nusing namespace metal;\n"+metal(tools)+"\nextern \"C\" { [[ stitchable ]] float4 \(name)("+(samplers.map{"coreimage::sampler "+$0}+values.map{"float4 "+$0}+["coreimage::destination dest"]).joined(separator:",")+") {\n float2 g = dest.coord();\n"+metal(work)+"\n}}"
        let b = plain(tools)+"\nkernel vec4 \(name)("+(samplers.map{"sampler "+$0}+values.map{"vec4 "+$0}).joined(separator:",")+") {\n vec2 g = destCoord();\n"+plain(work)+"\n}"
        return (try? CIKernel.kernels(withMetalString:a).first,CIKernel(source:b))
    }
    private static let tools = """
    vec2 dice2(vec2 p) {vec3 a = fract(vec3(p.x,p.y,p.x)*vec3(0.1031,0.1030,0.0973));a += dot(a,a.yzx+33.33);return fract((a.xx+a.yz)*a.zy);}
    float hills(vec2 p) {
     vec2 i = floor(p), f = fract(p);f = f*f*(3.0-2.0*f);
     float a = dice2(i).x, b = dice2(i+vec2(1.0,0.0)).x, c = dice2(i+vec2(0.0,1.0)).x, d = dice2(i+vec2(1.0,1.0)).x;
     return mix(mix(a,b,f.x),mix(c,d,f.x),f.y);
    }
    vec2 wind(vec2 p,float t) {
     float a = (hills(p*0.0042+vec2(3.7,-t*0.10))-0.5)*5.0+(hills(p*0.013+vec2(t*0.05,9.1))-0.5)*1.6;
     return vec2(sin(a),cos(a));
    }
    """
    // src: the picture. low: small and soft, its colours, with how much is going on there in the last number.
    // back: the colour of the smooth places around, and how much of them there is. A point of that colour belongs to the sky or to the wall behind, so it goes dark.
    // box: the visible place. par: units in one pixel, seconds, strength, white. net: size of a cell, scale of the small picture.
    private static let cloudWork = """
     vec2 q = (g-box.xy)*par.x;
     float t = par.y, p = par.z, s = net.x;
     vec3 sum = vec3(0.0);
     vec2 home = floor(q/s);
     for (int j=-1;j<=1;j++) {for (int i=-1;i<=1;i++) {
      vec2 id = home+vec2(float(i),float(j)), h = dice2(id), k = dice2(id+vec2(57.0,113.0));
      vec2 at = (id+0.15+0.7*h+0.14*sin(t*1.4+6.28*k))*s;
      float far = pow(k.x,10.0)*130.0*p;
      vec2 from = at-vec2((h.x-0.5)*1.4,0.25+0.75*h.y)*far;
      vec2 a = from/par.x+box.xy, b = from*net.y;
      vec3 c = max(READ(src,a).rgb/par.w,vec3(0.0));
      vec4 k2 = READ(back,b);float d = READ(low,b).a*mix(1.0,smoothstep(0.05,0.20,distance(c,k2.rgb/max(k2.a,0.02))),min(1.0,k2.a*3.0));d = max(d,0.55*(1.0-p)*(1.0-p));float l0 = max(c.r,max(c.g,c.b)), up = 1.0/(0.52+0.48*min(1.0,l0)), l = min(1.0,l0*up);c *= up;
      float here = step(k.y,d*(0.16+1.05*l));
      float r = s*(0.36+0.34*l*h.y), x = distance(q,at);
      float spark = 0.6+1.1*pow(h.x,5.0)+0.18*sin(t*3.0+40.0*k.x);
      sum = max(sum,c*(0.45+0.95*l)*spark*here*(1.0-smoothstep(r*0.45,r,x))*(1.0-0.5*far/130.0));
     }}
     vec2 m = q*net.y;
     vec4 soft = READ(low,m);
     vec4 k4 = READ(back,m);soft *= mix(1.0,smoothstep(0.05,0.20,distance(soft.rgb/max(soft.a,0.02),k4.rgb/max(k4.a,0.02))),min(1.0,k4.a*3.0));
     vec3 base = max(soft.rgb,vec3(0.0));
     base /= 0.52+0.48*min(1.0,max(base.r,max(base.g,base.b)));
     sum += base*base*soft.a*0.42;
     vec2 y = q;float left = 1.0;vec3 smoke = vec3(0.0);
     for (int n=0;n<18;n++) {
      y -= wind(y,t)*17.0;
      vec2 z = y*net.y;vec4 e = READ(low,z);vec4 k3 = READ(back,z);e *= mix(1.0,smoothstep(0.05,0.20,distance(e.rgb/max(e.a,0.02),k3.rgb/max(k3.a,0.02))),min(1.0,k3.a*3.0));
      float born = smoothstep(0.66,0.86,hills(y*0.0125+vec2(21.0,5.0)));
      smoke += max(e.rgb,vec3(0.0))*e.a*born*left;left *= 0.93;
     }
     float hair = pow(hills(vec2(y.x*0.24,y.y*0.05)),3.2)*2.6+0.10;
     vec2 v = floor(q/3.2), o1 = dice2(v+vec2(41.0,3.0));float grain = 0.22+2.1*step(0.45,o1.x)*(0.7+0.3*sin(t*3.0+30.0*o1.y))*(1.0-smoothstep(0.2,0.55,distance(q/3.2-v,0.3+0.4*o1)));
     sum += smoke*hair*grain*(0.14+0.26*p)*(1.0-0.72*soft.a);
     for (int n=0;n<2;n++) {
      float w = n==0 ? 30.0:120.0;vec2 o = q+vec2(sin(t*0.21+float(n))*14.0,-t*(5.0+9.0*float(n)));
      vec2 id = floor(o/w), h = dice2(id+vec2(7.0,31.0*float(n))), k = dice2(id+vec2(91.0,17.0));
      float r = n==0 ? 0.9+0.9*k.x:1.6+3.4*k.x*k.x, x = distance(o,(id+0.15+0.7*h)*w);
      sum += (vec3(0.55,0.68,0.82)+0.6*base)*step(k.y,0.5)*(0.30+0.25*sin(t*1.7+50.0*h.x))*(1.0-smoothstep(r*0.4,r*1.5,x));
     }
     float grey = dot(sum,vec3(0.2126,0.7152,0.0722));
     sum = mix(vec3(grey),sum,1.35)*vec3(0.94,1.0,1.10)*1.45+vec3(0.006,0.010,0.018);
     sum = max(sum,vec3(0.0));sum = 1.0-exp(-sum*1.25);
     vec4 whole = READ(src,g);
     return vec4(mix(whole.rgb,sum*par.w,smoothstep(0.0,0.35,p)),1.0);
    """
    // Which way the picture runs in every place, as a doubled angle, so that both ways of one line agree. Its length says how sure it is.
    private static let leanWork = """
     vec3 y = vec3(0.2126,0.7152,0.0722);
     vec2 a1 = g+vec2(-1.0,1.0), a2 = g+vec2(0.0,1.0), a3 = g+vec2(1.0,1.0), b1 = g+vec2(-1.0,0.0), b3 = g+vec2(1.0,0.0), c1 = g+vec2(-1.0,-1.0), c2 = g+vec2(0.0,-1.0), c3 = g+vec2(1.0,-1.0);
     float p1 = dot(READ(src,a1).rgb,y), p2 = dot(READ(src,a2).rgb,y), p3 = dot(READ(src,a3).rgb,y), q1 = dot(READ(src,b1).rgb,y), q3 = dot(READ(src,b3).rgb,y), r1 = dot(READ(src,c1).rgb,y), r2 = dot(READ(src,c2).rgb,y), r3 = dot(READ(src,c3).rgb,y);
     vec2 d = vec2(p3+2.0*q3+r3-p1-2.0*q1-r1,p1+2.0*p2+p3-r1-2.0*r2-r3)*0.25;
     float m = length(d), k = min(1.0,m*9.0)*box.x;
     vec2 n = d/max(m,0.0001);
     return vec4((n.y*n.y-n.x*n.x)*k*0.5+0.5,-n.x*n.y*k+0.5,k,1.0);
    """
    // Letters lie along the shapes: long signs on edges, round ones inside, large and rare ones in empty places. letters: all of them in one row, first the long ones.
    // net: size of a cell, scale of the small pictures, how many long signs, how many others.
    private static let textWork = """
     vec2 q = (g-box.xy)*par.x;
     float t = par.y, p = par.z, s = net.x;
     vec3 sum = vec3(0.0);
     vec2 home = floor(q/s);
     for (int j=-1;j<=1;j++) {for (int i=-1;i<=1;i++) {
      vec2 id = home+vec2(float(i),float(j)), h = dice2(id), k = dice2(id+vec2(57.0,113.0));
      vec2 at = (id+0.2+0.6*h)*s, b = at*net.y;
      vec4 e = READ(low,b), way = READ(lean,b);e.a = READ(busy,b).r;
      vec3 c = max(e.rgb,vec3(0.0));
      float l0 = max(c.r,max(c.g,c.b)), l = min(1.0,l0/(0.45+0.55*l0));c *= l/max(l0,0.01);
      vec2 v = way.xy*2.0-1.0;float sure = length(v), line = smoothstep(0.16,0.42,sure);
      float turn = line>k.x*0.8 ? 0.5*atan2(v.y,v.x)-1.5708:(h.y-0.5)*0.7;
      float high = s*(line>k.x*0.8 ? 1.45:1.15+0.35*h.x), full = e.a;
      vec2 o = q-at, w = vec2(cos(turn)*o.x+sin(turn)*o.y,cos(turn)*o.y-sin(turn)*o.x);
      vec2 f = vec2(w.x/(high*0.625)+0.5,w.y/high+0.5);
      float inside = step(0.02,f.x)*step(f.x,0.98)*step(0.02,f.y)*step(f.y,0.98);
      float n = line>k.x*0.8 ? floor(h.x*net.z*0.999):net.z+clamp(floor((l*0.9+0.22*(h.x-0.5))*net.w),0.0,net.w-1.0);
      vec2 a = vec2((n+clamp(f.x,0.02,0.98))*40.0,f.y*64.0);
      float ink = READ(letters,a).r*inside*step(k.y,0.16+0.55*full+0.9*l*full+0.5*line);
      sum = max(sum,c*ink*(0.20+0.65*full+0.75*line)*(0.7+0.6*h.y));
     }}
     vec2 m = q*net.y;vec4 soft = READ(low,m);soft.a = READ(busy,m).r;vec3 base = max(soft.rgb,vec3(0.0));
     float wide = 118.0;vec2 z = q+vec2(sin(t*0.3)*10.0,-t*9.0), id = floor(z/wide), h = dice2(id+vec2(5.0,77.0)), k = dice2(id+vec2(19.0,3.0));
     float turn = (h.x-0.5)*2.4+t*0.25*(k.x-0.5), high = 20.0+26.0*k.x;
     vec2 o = z-(id+0.25+0.5*h)*wide, w = vec2(cos(turn)*o.x+sin(turn)*o.y,cos(turn)*o.y-sin(turn)*o.x), f = vec2(w.x/(high*0.625)+0.5,w.y/high+0.5);
     float n = net.z+floor(net.w*(0.4+0.55*h.y));
     vec2 a = vec2((n+clamp(f.x,0.02,0.98))*40.0,f.y*64.0);
     sum += (vec3(0.22,0.24,0.26)+0.4*base)*READ(letters,a).r*step(0.02,f.x)*step(f.x,0.98)*step(0.02,f.y)*step(f.y,0.98)*step(k.y,0.42);
     float grey = dot(sum,vec3(0.2126,0.7152,0.0722));
     sum = max(mix(vec3(grey),sum,1.75),vec3(0.0))*1.25;
     float top = max(sum.r,max(sum.g,sum.b));sum *= (1.0-exp(-top*1.5))/max(top,0.001);
     float glow = max(base.r,max(base.g,base.b));sum += base*(0.05+0.07*glow)*(1.2-0.5*soft.a);
     vec4 whole = READ(src,g);
     return vec4(mix(whole.rgb,sum*par.w,min(1.0,p*8.0)),1.0);
    """
    private static let clouds = made("points",["src","low","back"],["box","par","net"],tools,cloudWork)
    private static let texts = made("letters",["src","low","lean","busy","letters"],["box","par","net"],tools,textWork)
    private static let leans = made("lean",["src"],["box"],"",leanWork)
    // Compiled before they are needed, or the first picture would wait.
    static func warm() {_ = clouds;_ = texts;_ = leans;_ = sheet}
    private static func run(_ k:(new:CIKernel?,old:CIKernel?),_ cpu:Bool,_ seen:CGRect,_ all:[CIImage],_ values:[CIVector])->CIImage? {
        guard let kernel = cpu ? k.old:(k.new ?? k.old) else {return nil}
        let rooms = all.map{$0.extent}
        return kernel.apply(extent:seen,roiCallback:{i,_ in rooms[Int(i)]},arguments:all.map{$0.clampedToExtent()}+values)?.cropped(to:seen)
    }
    private static func box(_ r:CGRect)->CIVector {CIVector(x:r.minX,y:r.minY,z:r.width,w:r.height)}
    private static func shrunk(_ i:CIImage,_ seen:CGRect,_ x:Double,_ y:Double)->CIImage {
        let w = max(1,(seen.width*x).rounded(.up)),h = max(1,(seen.height*y).rounded(.up))
        return i.clampedToExtent().transformed(by:CGAffineTransform(translationX:-seen.minX,y:-seen.minY).concatenating(CGAffineTransform(scaleX:x,y:y)),highQualityDownsample:true).cropped(to:CGRect(x:0,y:0,width:w,height:h))
    }
    private struct Ground {let small:CIImage,busy:CIImage,area:CGRect,q:Double}
    private static func soft(_ a:CIImage,_ r:Double,_ area:CGRect)->CIImage {a.clampedToExtent().applyingFilter("CIGaussianBlur",parameters:["inputRadius":r]).cropped(to:area)}
    private static func cut(_ i:CIImage,_ mask:CIImage,_ area:CGRect)->CIImage {
        i.applyingFilter("CIBlendWithRedMask",parameters:["inputBackgroundImage":CIImage(color:CIColor(red:0,green:0,blue:0,alpha:0)).cropped(to:area),"inputMaskImage":mask]).cropped(to:area)
    }
    // Where something is going on: sharp and rich places stay, smooth sky and blurred background go dark.
    private static func ground(_ i:CIImage,_ seen:CGRect,_ white:Double,_ keen:Double)->Ground {
        let q = min(1,270/min(seen.width,seen.height)),raw = shrunk(i,seen,q,q),area = raw.extent
        let small = raw.applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:1/white,y:0,z:0,w:0),"inputGVector":CIVector(x:0,y:1/white,z:0,w:0),"inputBVector":CIVector(x:0,y:0,z:1/white,w:0),"inputAVector":CIVector(x:0,y:0,z:0,w:0),"inputBiasVector":CIVector(x:0,y:0,z:0,w:1)]).cropped(to:area)
        let row = CIVector(x:keen,y:keen,z:keen,w:0),five = CIVector(x:5,y:0,z:0,w:0)
        let edges = small.applyingFilter("CIDifferenceBlendMode",parameters:["inputBackgroundImage":soft(small,2,area)]).applyingFilter("CIColorMatrix",parameters:["inputRVector":row,"inputGVector":row,"inputBVector":row]).applyingFilter("CIColorClamp",parameters:["inputMaxComponents":CIVector(x:0.7,y:0.7,z:0.7,w:1)])
        let busy = soft(edges,4,area).applyingFilter("CIColorMatrix",parameters:["inputRVector":five,"inputGVector":five,"inputBVector":five,"inputBiasVector":CIVector(x:-0.22,y:-0.22,z:-0.22,w:0)]).applyingFilter("CIColorClamp",parameters:[:])
        return Ground(small:small,busy:busy,area:area,q:q)
    }
    static func cloud(_ i:CIImage,_ seen:CGRect,_ t:Double,_ p:Double,_ white:Double,cpu:Bool)->CIImage {
        let unit = 1080/min(seen.width,seen.height),g = ground(i,seen,white,3)
        // Colour and that number travel in one picture.
        let low = cut(soft(g.small,1.6,g.area),g.busy,g.area)
        let calm = g.busy.applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:-2.5,y:0,z:0,w:0),"inputBiasVector":CIVector(x:1,y:0,z:0,w:0)]).applyingFilter("CIColorClamp",parameters:[:])
        let back = soft(cut(g.small,calm,g.area),22,g.area)
        return run(clouds,cpu,seen,[i.cropped(to:seen),low,back],[box(seen),CIVector(x:unit,y:t,z:p,w:white),CIVector(x:max(3.6,2.2*unit),y:g.q/unit,z:0,w:0)]) ?? i
    }
    // Long signs first, then the others by how much light they give.
    private static let long = Array("IIl|I/X=1I:").map(String.init),round = Array(".:;+icsozx5n860#&@").map(String.init),signs = long+round
    private static let tile = (w:40.0,h:64.0)
    private static let sheet:CIImage = {
        let w = Int(tile.w)*signs.count,h = Int(tile.h)
        let c = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(srgbRed:0,green:0,blue:0,alpha:1));c.fill(CGRect(x:0,y:0,width:w,height:h))
        let font = CTFontCreateWithName("Menlo-Bold" as CFString,58,nil)
        for (k,s) in signs.enumerated() {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string:s,attributes:[NSAttributedString.Key(kCTFontAttributeName as String):font,NSAttributedString.Key(kCTForegroundColorAttributeName as String):CGColor(srgbRed:1,green:1,blue:1,alpha:1)]))
            let wide = CTLineGetTypographicBounds(line,nil,nil,nil)
            c.saveGState();c.clip(to:CGRect(x:Double(k)*tile.w,y:0,width:tile.w,height:tile.h));c.textPosition = CGPoint(x:Double(k)*tile.w+(tile.w-wide)/2,y:13);CTLineDraw(line,c);c.restoreGState()
        }
        return CIImage(cgImage:c.makeImage()!,options:[.colorSpace:NSNull()])
    }()
    static func text(_ i:CIImage,_ seen:CGRect,_ t:Double,_ p:Double,_ white:Double,cpu:Bool)->CIImage {
        let unit = 1080/min(seen.width,seen.height),g = ground(i,seen,white,4.5)
        // The mask goes in as a number beside the full colour, not multiplied into it.
        let low = soft(g.small,0.7,g.area).applyingFilter("CIColorMatrix",parameters:["inputAVector":CIVector(x:0,y:0,z:0,w:0),"inputBiasVector":CIVector(x:0,y:0,z:0,w:1)]).cropped(to:g.area)
        guard let raw = run(leans,cpu,g.area,[soft(g.small,0.8,g.area)],[CIVector(x:1,y:0,z:0,w:0)]) else {return i}
        return run(texts,cpu,seen,[i.cropped(to:seen),low,soft(raw,1.6,g.area),g.busy,sheet],[box(seen),CIVector(x:unit,y:t,z:p,w:white),CIVector(x:max(7+15*p,6*unit),y:g.q/unit,z:CGFloat(long.count),w:CGFloat(round.count))]) ?? i
    }
}
