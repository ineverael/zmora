import Foundation
import CoreImage

// Pictures of effects. Only from the moment and the size of the picture, so preview and export agree.
enum TrickArt {
    // MARK: tiles drawn once
    private static func tile(_ side:Int,_ draw:(CGContext)->Void)->CIImage {
        let c = CGContext(data:nil,width:side,height:side,bitsPerComponent:8,bytesPerRow:side*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(c);return CIImage(cgImage:c.makeImage()!,options:[.colorSpace:NSNull()])
    }
    // Soft flakes. One that crosses an edge comes back on the other side.
    private static func flakes(_ seed:Int,_ count:Int,_ size:ClosedRange<Double>)->CIImage {
        let n = 1024.0
        return tile(Int(n)){c in
            let space = CGColorSpace(name:CGColorSpace.sRGB)!
            for k in 0..<count {
                let x = n*Effects.dice(seed,k*4),y = n*Effects.dice(seed,k*4+1),r = size.lowerBound+(size.upperBound-size.lowerBound)*pow(Effects.dice(seed,k*4+2),2),a = 0.55+0.45*Effects.dice(seed,k*4+3)
                let g = CGGradient(colorsSpace:space,colors:[CGColor(srgbRed:1,green:1,blue:1,alpha:a),CGColor(srgbRed:1,green:1,blue:1,alpha:a*0.75),CGColor(srgbRed:1,green:1,blue:1,alpha:0)] as CFArray,locations:[0,0.45,1])!
                for dx in [-n,0,n] {for dy in [-n,0,n] where x+dx > -r && x+dx<n+r && y+dy > -r && y+dy<n+r {
                    c.drawRadialGradient(g,startCenter:CGPoint(x:x+dx,y:y+dy),startRadius:0,endCenter:CGPoint(x:x+dx,y:y+dy),endRadius:r,options:[])
                }}
            }
        }
    }
    private static func streaks(_ seed:Int,_ count:Int,_ long:ClosedRange<Double>,_ wide:Double)->CIImage {
        let n = 1024.0
        return tile(Int(n)){c in
            c.setLineCap(.round)
            for k in 0..<count {
                let x = n*Effects.dice(seed,k*4),y = n*Effects.dice(seed,k*4+1),l = long.lowerBound+(long.upperBound-long.lowerBound)*Effects.dice(seed,k*4+2),a = 0.25+0.5*Effects.dice(seed,k*4+3)
                c.setLineWidth(wide*(0.7+0.6*Effects.dice(seed+1,k)))
                for dy in [-n,0,n] {for (from,to,part) in [(0.0,0.5,0.4),(0.35,0.85,0.7),(0.7,1.0,1.0)] {
                    c.setStrokeColor(CGColor(srgbRed:0.86,green:0.91,blue:1,alpha:a*part*0.85));c.move(to:CGPoint(x:x,y:y+dy+l*(1-from)));c.addLine(to:CGPoint(x:x,y:y+dy+l*(1-to)));c.strokePath()
                }}
            }
        }
    }
    // Soft clouds that join at the edges.
    private static func clouds(_ seed:Int)->CIImage {
        let n = 256;var v = [Double](repeating:0,count:n*n)
        for (cells,part) in [(3,0.5),(6,0.27),(12,0.15),(24,0.08)] {
            for y in 0..<n {for x in 0..<n {
                let fx = Double(x)/Double(n)*Double(cells),fy = Double(y)/Double(n)*Double(cells),ix = Int(fx),iy = Int(fy)
                func s(_ t:Double)->Double {t*t*t*(t*(t*6-15)+10)}
                func d(_ a:Int,_ b:Int)->Double {Effects.dice(seed+cells,(a%cells)*97+(b%cells))}
                let u = s(fx-Double(ix)),w = s(fy-Double(iy)),top = d(ix,iy)+(d(ix+1,iy)-d(ix,iy))*u,low = d(ix,iy+1)+(d(ix+1,iy+1)-d(ix,iy+1))*u
                v[y*n+x] += part*(top+(low-top)*w)
            }}
        }
        var p = [UInt8](repeating:255,count:n*n*4)
        for i in 0..<n*n {let a = min(1,max(0,(v[i]-0.28)/0.44)),b = UInt8(a*255);p[4*i] = b;p[4*i+1] = b;p[4*i+2] = b;p[4*i+3] = b}
        return CIImage(bitmapData:Data(p),bytesPerRow:n*4,size:CGSize(width:n,height:n),format:.RGBA8,colorSpace:nil)
    }
    private static let farSnow = flakes(11,620,2.5...6),midSnow = flakes(23,240,5...11),nearSnow = flakes(37,46,11...26)
    private static let farRain = streaks(41,520,50...120,2.2),nearRain = streaks(59,170,130...260,3.4)
    private static let fogTile = clouds(71)
    // MARK: small tools
    private static func grey(_ v:Double)->CIColor {CIColor(red:v,green:v,blue:v)}
    private static func flat(_ c:CIColor,_ r:CGRect)->CIImage {CIImage(color:c).cropped(to:r)}
    static func fade(_ i:CIImage,_ k:Double)->CIImage {
        // Premultiplied pictures: every number goes down together.
        i.applyingFilter("CIColorMatrix",parameters:["inputAVector":CIVector(x:0,y:0,z:0,w:k)])
    }
    private static func times(_ i:CIImage,_ r:Double,_ g:Double,_ b:Double,add:Double = 0)->CIImage {
        i.applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:r,y:0,z:0,w:0),"inputGVector":CIVector(x:0,y:g,z:0,w:0),"inputBVector":CIVector(x:0,y:0,z:b,w:0),"inputBiasVector":CIVector(x:add,y:add,z:add,w:0)])
    }
    static func mix(_ a:CIImage,_ b:CIImage,_ k:Double)->CIImage {k<=0 ? a:(k>=1 ? b:a.applyingFilter("CIDissolveTransition",parameters:["inputTargetImage":b,"inputTime":k]))}
    static func moved(_ i:CIImage,_ seen:CGRect,scale:Double = 1,turn:Double = 0,x:Double = 0,y:Double = 0)->CIImage {
        i.clampedToExtent().transformed(by:CGAffineTransform(translationX:-seen.midX,y:-seen.midY).concatenating(CGAffineTransform(scaleX:scale,y:scale)).concatenating(CGAffineTransform(rotationAngle:turn))
            .concatenating(CGAffineTransform(translationX:seen.midX+x,y:seen.midY+y))).cropped(to:seen)
    }
    private static func cover(_ tile:CIImage,_ seen:CGRect,_ move:CGAffineTransform)->CIImage {
        tile.applyingFilter("CIAffineTile",parameters:["inputTransform":Grain.core(move)]).cropped(to:seen)
    }
    // Even steps between random numbers, without jumps.
    static func wander(_ t:Double,_ seed:Int)->Double {
        let i = Int(t.rounded(.down)),x = t-Double(i),u = x*x*(3-2*x),a = Effects.dice(i,seed)*2-1,b = Effects.dice(i+1,seed)*2-1
        return a+(b-a)*u
    }
    private static func white(_ i:CIImage,_ white:Double)->CIImage {white==1 ? i:times(i,white,white,white)}
    // MARK: weather
    // Two layers: what is far away and what is near. A person may stand between them.
    static func air(_ kind:Trick.Kind,_ seen:CGRect,_ t:Double,_ p:Double,_ side:Double,_ white:Double)->(far:CIImage,near:CIImage) {
        let short = min(seen.width,seen.height),unit = short/1080
        func layer(_ tile:CIImage,_ scale:Double,_ fall:Double,_ blow:Double,_ sway:Double,_ k:Double)->CIImage {
            // Leaning rain goes the way it leans.
            let s = scale*unit,size = 1024*s,lean = kind == .rain ? atan2(blow,fall):0
            let x = kind == .rain ? 0:blow*t*short+sway*short*sin(t*0.9+scale*7),y = -(kind == .rain ? hypot(fall,blow):fall)*t*short
            let m = CGAffineTransform(scaleX:s,y:s).concatenating(CGAffineTransform(translationX:x.truncatingRemainder(dividingBy:size),y:y.truncatingRemainder(dividingBy:size)))
                .concatenating(CGAffineTransform(rotationAngle:lean)).concatenating(CGAffineTransform(translationX:seen.minX,y:seen.minY))
            return fade(self.white(cover(tile,seen,m),white),k)
        }
        switch kind {
        case .snow:
            let far = layer(farSnow,0.75,0.10,0.07*side,0.006,min(1,0.35+0.6*p)),mid = layer(midSnow,1,0.17,0.13*side,0.012,min(1,0.2+0.9*p)),near = layer(nearSnow,1.5,0.30,0.24*side,0.02,min(1,p*1.1)*0.85)
            // Dense snow has a second far layer.
            let more = p>0.5 ? layer(farSnow,1.1,0.13,0.10*side,0.009,(p-0.5)*1.6).composited(over:far):far
            return (mid.composited(over:more),near)
        case .rain:
            return (layer(farRain,0.8,1.9,0.55*side,0,min(1,0.3+0.6*p)),layer(nearRain,1.2,2.9,0.85*side,0,min(1,0.15+0.75*p)))
        default:
            func bank(_ scale:Double,_ speed:Double,_ k:Double,_ seed:Double)->CIImage {
                let s = short*scale/256,size = 256*s*1.6
                let m = CGAffineTransform(scaleX:s*1.6,y:s).concatenating(CGAffineTransform(translationX:(speed*t*short+seed*short).truncatingRemainder(dividingBy:size),y:seed*short*0.37)).concatenating(CGAffineTransform(translationX:seen.minX,y:seen.minY))
                return fade(times(cover(fogTile,seen,m),0.86*white,0.89*white,0.93*white),k)
            }
            let wind = side==0 ? 0.03:0.16*side
            let haze = CIImage(color:CIColor(red:0.80*white*0.45*p,green:0.83*white*0.45*p,blue:0.87*white*0.45*p,alpha:0.45*p)).cropped(to:seen)
            return (bank(1.5,wind,min(1,0.85*p),0.2).composited(over:haze),bank(2.4,wind*1.7,0.4*p,1.3))
        }
    }
    // How bright a lightning is: a few uneven flashes, then dark.
    static func bolt(_ x:Double)->Double {
        guard x>=0,x<0.9 else {return 0}
        return max(max(0,1-x/0.10),x>0.16 ? max(0,0.75*(1-(x-0.16)/0.10)):0,x>0.34 ? max(0,0.95*exp(-(x-0.34)*7)):0)
    }
    // MARK: everything on one clip
    struct Scene {
        let seen:CGRect            // the visible picture
        let t:Double               // seconds on the timeline
        let white:Double
        var cpu = false
        let person:()->CIImage?    // asked only when needed
    }
    static func draw(_ image:CIImage,_ all:[TrickNow],_ s:Scene)->CIImage {
        let seen = s.seen;guard !all.isEmpty,seen.width>2,seen.height>2 else {return image}
        var i = image.cropped(to:seen),mask:CIImage?,asked = false
        func person()->CIImage? {if !asked {asked = true;mask = s.person()};return mask}
        // The order does not depend on how the user clicked: the scene first, then the camera, then the finish.
        for k in Trick.Kind.order {
            for var x in all where x.kind==k {
                // Two pictures at once would look torn when one of them moves, so a movement only gets weaker.
                let move = k.group == .motion,part = k.group == .accent ? 1:x.part;if move {x.power *= part}
                guard x.power>0.001,part>0.001 else {continue}
                let n = one(i,x,s,person).cropped(to:seen);i = move || part>0.999 ? n:mix(i,n,part).cropped(to:seen)
            }
        }
        return i.composited(over:image)
    }
    private static func one(_ i:CIImage,_ x:TrickNow,_ s:Scene,_ person:()->CIImage?)->CIImage {
        let seen = s.seen,p = x.power,short = min(seen.width,seen.height),t = s.t,since = x.since ?? 0
        func blend(_ top:CIImage,_ low:CIImage,_ m:CIImage)->CIImage {top.applyingFilter("CIBlendWithRedMask",parameters:["inputBackgroundImage":low,"inputMaskImage":m]).cropped(to:seen)}
        switch x.kind {
        case .soft:
            guard let m = person() else {return i}
            let r = short*(0.004+0.03*p)
            // The person is taken out before the blur, or a bright edge would stay around them.
            let hole = blend(flat(CIColor(red:0,green:0,blue:0,alpha:0),seen),i,m)
            func wide(_ a:CIImage,_ r:Double)->CIImage {a.clampedToExtent().applyingFilter("CIGaussianBlur",parameters:["inputRadius":r]).cropped(to:seen)}
            let back = wide(hole,r).applyingFilter("CIColorMatrix",parameters:["inputAVector":CIVector(x:0,y:0,z:0,w:0),"inputBiasVector":CIVector(x:0,y:0,z:0,w:1)]).cropped(to:seen)
            return blend(i,back,m)
        case .solo:
            guard let m = person() else {return i}
            let g = i.applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:0.2126,y:0.7152,z:0.0722,w:0),"inputGVector":CIVector(x:0.2126,y:0.7152,z:0.0722,w:0),"inputBVector":CIVector(x:0.2126,y:0.7152,z:0.0722,w:0)])
            return blend(i,mix(i,g,min(1,0.3+p)),m)
        case .snow,.rain,.fog:
            let a = air(x.kind,seen,t,p,x.side,s.white)
            guard x.behind,let m = person() else {return a.near.composited(over:a.far.composited(over:i))}
            // Far away goes behind the person. Only a little of the near layer passes in front.
            let back = a.near.composited(over:a.far.composited(over:i))
            return blend(x.kind == .fog ? i:fade(a.near,0.35).composited(over:i),back,m)
        case .lightning:
            var k = 0.0
            if x.since != nil {k = bolt(since)} else {
                // Strikes come unevenly, every 3 to 6 seconds.
                let n = Int((t/4.5).rounded(.down));k = bolt(t-(Double(n)*4.5+1.4*Effects.dice(n,910)))
            }
            guard k>0.005 else {return i}
            let c = k*p*0.75*s.white
            let sky = CIFilter(name:"CILinearGradient",parameters:["inputPoint0":CIVector(x:seen.midX,y:seen.minY),"inputPoint1":CIVector(x:seen.midX,y:seen.maxY),"inputColor0":CIColor(red:c*0.35,green:c*0.38,blue:c*0.45),"inputColor1":CIColor(red:c*0.88,green:c*0.93,blue:c)])!.outputImage!.cropped(to:seen)
            return screen(sky,i,s.white)
        case .rays:
            // Light goes out from bright places, away from a point over the picture.
            let y = 0.5,row = CIVector(x:0.2126*3,y:0.7152*3,z:0.0722*3,w:0),bias = -y*3*s.white
            let bright = i.applyingFilter("CIColorMatrix",parameters:["inputRVector":row,"inputGVector":row,"inputBVector":row,"inputBiasVector":CIVector(x:bias,y:bias,z:bias,w:0)]).applyingFilter("CIColorClamp",parameters:["inputMaxComponents":CIVector(x:s.white,y:s.white,z:s.white,w:1)]).cropped(to:seen)
            // Worked out small: long light needs no detail.
            let q = min(1,360/short),from = CGPoint(x:seen.midX+seen.width*0.45*x.side,y:seen.maxY+seen.height*0.05)
            var light = bright.clampedToExtent().transformed(by:CGAffineTransform(scaleX:q,y:q))
            let area = CGRect(x:seen.minX*q,y:seen.minY*q,width:seen.width*q,height:seen.height*q)
            for r in [18.0,34.0] {light = light.cropped(to:area).clampedToExtent().applyingFilter("CIZoomBlur",parameters:["inputCenter":CIVector(x:from.x*q,y:from.y*q),"inputAmount":r])}
            let k = 1.7*p*(0.94+0.06*wander(t*0.8,921))
            return screen(times(light.transformed(by:CGAffineTransform(scaleX:1/q,y:1/q)).cropped(to:seen),k,k*0.93,k*0.78),i,s.white)
        case .shake:
            let k = p*(x.since == nil ? 0.55:exp(-since*6)*1.6);guard k>0.002 else {return i}
            let w = t*(x.since == nil ? 7:15),far = short*0.022*k
            return moved(i,seen,scale:1+0.05*min(1,k*1.2),turn:0.012*k*wander(w,933),x:far*wander(w,931),y:far*wander(w,932))
        case .push:
            // Every second moment goes back out.
            let u = min(1,since/0.28),e = 1-pow(1-u,3),k = 0.15+0.55*p,z = 1+k*(x.count%2==0 ? e:1-e)
            let blur = u<1 ? 22*p*sin(.pi*u)*short/1080:0
            let out = z==1 ? i:moved(i,seen,scale:z)
            return blur>0.3 ? out.clampedToExtent().applyingFilter("CIZoomBlur",parameters:["inputCenter":CIVector(x:seen.midX,y:seen.midY),"inputAmount":blur]).cropped(to:seen):out
        case .punch:
            let k = exp(-since*9)*(0.04+0.12*p);return k<0.0005 ? i:moved(i,seen,scale:1+k)
        case .echo:return i       // made from earlier frames of the recording, before this
        case .film:return film(i,s,p)
        case .comic:
            // The filter counts in pixels, so the drawing is made at one size and then fitted.
            let q = 1080/short
            let small = i.clampedToExtent().transformed(by:CGAffineTransform(scaleX:q,y:q)).cropped(to:CGRect(x:(seen.minX*q).rounded(),y:(seen.minY*q).rounded(),width:(seen.width*q).rounded(),height:(seen.height*q).rounded()))
            let flat = small.clampedToExtent().applyingFilter("CIGaussianBlur",parameters:["inputRadius":2.2]).cropped(to:small.extent).applyingFilter("CIColorPosterize",parameters:["inputLevels":7])
            let ink = small.applyingFilter("CIEdges",parameters:["inputIntensity":3.5]).applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:-1.2,y:-1.2,z:-1.2,w:0),"inputGVector":CIVector(x:-1.2,y:-1.2,z:-1.2,w:0),"inputBVector":CIVector(x:-1.2,y:-1.2,z:-1.2,w:0),"inputBiasVector":CIVector(x:1.25,y:1.25,z:1.25,w:0)]).applyingFilter("CIColorClamp")
            let drawn = ink.applyingFilter("CIMultiplyCompositing",parameters:["inputBackgroundImage":flat.applyingFilter("CIColorControls",parameters:["inputSaturation":1.35])]).cropped(to:small.extent)
            return mix(i,drawn.clampedToExtent().transformed(by:CGAffineTransform(scaleX:1/q,y:1/q)).cropped(to:seen),min(1,p*1.6))
        case .pixels:
            return i.clampedToExtent().applyingFilter("CIPixellate",parameters:["inputCenter":CIVector(x:seen.minX,y:seen.minY),"inputScale":max(2,(short*(0.006+0.05*p)).rounded())]).cropped(to:seen)
        case .cloud:return Dots.cloud(i,seen,t,p,s.white,cpu:s.cpu)
        case .ascii:return Dots.text(i,seen,t,p,s.white,cpu:s.cpu)
        case .xray:
            let k = shine(x);return k<=0 ? i:mix(i,xray(i,seen,p,s.white,nil),k)
        case .bones:
            let k = shine(x);guard k>0,let m = person() else {return i}
            // A little cold light falls on what is around the person. The mask is read from its alpha: filters divide the colours by it.
            let halo = m.cropped(to:seen).clampedToExtent().applyingFilter("CIGaussianBlur",parameters:["inputRadius":short*0.022]).cropped(to:seen),a = 0.55*p*s.white
            let light = halo.applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:0,y:0,z:0,w:0.10*a),"inputGVector":CIVector(x:0,y:0,z:0,w:0.45*a),"inputBVector":CIVector(x:0,y:0,z:0,w:a),"inputAVector":CIVector(x:0,y:0,z:0,w:0),"inputBiasVector":CIVector(x:0,y:0,z:0,w:1)])
            return mix(i,blend(xray(i,seen,p,s.white,m),screen(light,i,s.white),m),k)
        case .kaleidoscope:
            let n = 4+Int((p*8).rounded())
            return moved(i,seen,scale:1.05).clampedToExtent().applyingFilter("CIKaleidoscope",parameters:["inputCount":n,"inputCenter":CIVector(x:seen.midX,y:seen.midY),"inputAngle":t*0.15]).cropped(to:seen)
        case .mirror:
            // Low strength mirrors sides, high also top and bottom.
            let left = CGRect(x:seen.minX,y:seen.minY,width:seen.width/2,height:seen.height)
            var o = i.cropped(to:left).transformed(by:CGAffineTransform(a:-1,b:0,c:0,d:1,tx:2*seen.midX,ty:0)).composited(over:i)
            if p>0.6 {o = o.cropped(to:CGRect(x:seen.minX,y:seen.midY,width:seen.width,height:seen.height/2)).transformed(by:CGAffineTransform(a:1,b:0,c:0,d:-1,tx:0,ty:2*seen.midY)).composited(over:o)}
            return o
        case .negative:
            if x.since != nil,since>0.12+0.2*p {return i}
            return mix(i,times(i,-1,-1,-1,add:s.white),x.since == nil ? p:1)
        case .strobe:
            // Three times a second at most. Faster flashing can cause a seizure.
            let u = (t*3).truncatingRemainder(dividingBy:1);return u<0.5 ? i:mix(i,flat(grey(0),seen),0.9*p)
        case .glitch:
            var k = p
            if x.since != nil {guard since<0.35 else {return i}} else {
                // Short bursts with quiet between them.
                let n = Int((t*2.5).rounded(.down));guard Effects.dice(n,941)<0.25+0.35*p else {return i};k *= 0.6+0.4*Effects.dice(n,942)
            }
            return glitched(i,seen,Int((t*15+0.001).rounded(.down)),k,s.white)
        case .flash:
            let k = exp(-since*7)*(0.3+0.7*p);return k<0.004 ? i:mix(i,flat(grey(s.white),seen),k)
        }
    }
    // At chosen moments the plate shows for a third of a second and goes out softly.
    private static func shine(_ x:TrickNow)->Double {
        let whole = min(1,x.power*2.5)*x.lit;guard let s = x.since else {return whole}
        return s<0.24 ? whole:whole*max(0,1-(s-0.24)/0.10)
    }
    // An X-ray plate: bright turns dark, edges shine, shapes are seen through. With a mask the light gathers along the body.
    private static func xray(_ i:CIImage,_ seen:CGRect,_ p:Double,_ white:Double,_ mask:CIImage?)->CIImage {
        let u = min(seen.width,seen.height)/1080,w = 1/white,row = CIVector(x:0.2126*w,y:0.7152*w,z:0.0722*w,w:0),none = CIVector(x:0,y:0,z:0,w:0),solid = CIVector(x:0,y:0,z:0,w:1)
        func blur(_ a:CIImage,_ r:Double)->CIImage {a.clampedToExtent().applyingFilter("CIGaussianBlur",parameters:["inputRadius":r*u]).cropped(to:seen)}
        func apart(_ a:CIImage,_ b:CIImage,_ k:Double)->CIImage {times(a.applyingFilter("CIDifferenceBlendMode",parameters:["inputBackgroundImage":b]),k,k,k)}
        func add(_ a:CIImage,_ b:CIImage)->CIImage {a.applyingFilter("CILinearDodgeBlendMode",parameters:["inputBackgroundImage":b]).cropped(to:seen)}
        func curve(_ a:CIImage,_ r:CIVector,_ g:CIVector,_ b:CIVector)->CIImage {a.applyingFilter("CIColorClamp").applyingFilter("CIColorPolynomial",parameters:["inputRedCoefficients":r,"inputGreenCoefficients":g,"inputBlueCoefficients":b])}
        // The outermost pixels may be half empty, and the plate would shine there, so they are taken from inside.
        let inner = seen.insetBy(dx:1,dy:1).integral.insetBy(dx:1,dy:1)
        func whole(_ a:CIImage)->CIImage {a.cropped(to:inner).clampedToExtent().cropped(to:seen)}
        let grey = whole(i.applyingFilter("CIColorMatrix",parameters:["inputRVector":row,"inputGVector":row,"inputBVector":row,"inputAVector":none,"inputBiasVector":solid]).applyingFilter("CIColorClamp"))
        let calm = blur(grey,2),dense = CIVector(x:0.30,y:-0.50,z:0.20,w:0)
        var v = add(add(curve(calm,dense,dense,dense),apart(grey,blur(grey,4),2+4*p)),apart(calm,blur(grey,26),0.5+1.3*p))
        if let mask {
            let one = CIVector(x:0,y:0,z:0,w:1),m = whole(mask.applyingFilter("CIColorMatrix",parameters:["inputRVector":one,"inputGVector":one,"inputBVector":one,"inputAVector":none,"inputBiasVector":solid]))
            let k = 0.5+0.9*p;v = add(times(v,0.8,0.8,0.8),times(blur(m,16),-k,-k,-k,add:k).applyingFilter("CIColorClamp"))
        }
        // From nearly black through cold blue to white.
        return times(curve(v,CIVector(x:0.01,y:0.10,z:0.55,w:0.22),CIVector(x:0.03,y:0.48,z:0.50,w:-0.04),CIVector(x:0.08,y:1.05,z:-0.13,w:0)).applyingFilter("CIColorClamp"),white,white,white).cropped(to:seen)
    }
    static func screen(_ light:CIImage,_ i:CIImage,_ white:Double)->CIImage {
        // a+b-ab in parts of white.
        let room = times(i,-1/white,-1/white,-1/white,add:1).applyingFilter("CIColorClamp",parameters:["inputMinComponents":CIVector(x:0,y:0,z:0,w:1)])
        return light.applyingFilter("CIMultiplyCompositing",parameters:["inputBackgroundImage":room]).applyingFilter("CILinearDodgeBlendMode",parameters:["inputBackgroundImage":i])
    }
    static func glitched(_ i:CIImage,_ seen:CGRect,_ n:Int,_ k:Double,_ white:Double)->CIImage {
        let far = seen.width*0.018*k
        func only(_ a:CIImage,_ r:Double,_ g:Double,_ b:Double)->CIImage {times(a,r,g,b)}
        func side(_ x:Double)->CIImage {moved(i,seen,x:x)}
        func add(_ a:CIImage,_ b:CIImage)->CIImage {a.applyingFilter("CILinearDodgeBlendMode",parameters:["inputBackgroundImage":b]).cropped(to:seen)}
        var o = add(add(only(side(far*(0.4+Effects.dice(n,951))),1,0,0),only(i,0,1,0)),only(side(-far*(0.4+Effects.dice(n,952))),0,0,1))
        let base = o
        for j in 0..<(3+Int(k*6)) {
            let h = seen.height*(0.015+0.10*Effects.dice(n,960+j)),y = (seen.minY+(seen.height-h)*Effects.dice(n,980+j)).rounded(),x = seen.width*0.14*k*(Effects.dice(n,1000+j)*2-1)
            o = moved(base,seen,x:x).cropped(to:CGRect(x:seen.minX,y:y,width:seen.width,height:h.rounded())).composited(over:o)
        }
        return o
    }
    private static func film(_ i:CIImage,_ s:Scene,_ p:Double)->CIImage {
        let seen = s.seen,n = Int((s.t*18+0.001).rounded(.down)),short = min(seen.width,seen.height)
        // The film shakes in its gate 18 times a second.
        var o = moved(i,seen,scale:1.02,x:short*0.003*p*(Effects.dice(n,1101)-0.5)*2,y:short*0.005*p*(Effects.dice(n,1102)-0.5)*2)
        let warm = o.applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:0.62,y:0.36,z:0.08,w:0),"inputGVector":CIVector(x:0.24,y:0.66,z:0.07,w:0),"inputBVector":CIVector(x:0.20,y:0.30,z:0.38,w:0),"inputBiasVector":CIVector(x:0.035*s.white,y:0.025*s.white,z:0.02*s.white,w:0)])
        let light = 1+0.10*p*(Effects.dice(n,1103)-0.5)
        o = times(mix(o,warm,0.45+0.55*p),light,light,light).cropped(to:seen)
        var e = Effects();e.dust = min(1,0.35+0.6*p);e.leak = 0.35*p
        o = e.draw(o,seen,s.t,white:s.white)
        var g = Grade();g.vignette = 0.35+0.35*p;g.vignetteSize = 0.45;g.grain = 0.25+0.45*p;g.grainSize = 0.8
        return Polish(g).draw(o,seen,s.t)
    }
    // MARK: transitions that move. k runs from 0 to 1, both pictures fill the frame.
    static func pass(_ kind:Join.Kind,_ old:CIImage,_ new:CIImage,_ k:Double,_ frame:CGRect,_ white:Double,seed:Int)->CIImage {
        let short = min(frame.width,frame.height),e = k<0.5 ? 4*k*k*k:1-pow(-2*k+2,3)/2,mid = sin(.pi*k)
        switch kind {
        case .whip:
            let x = -frame.width*e
            let both = old.cropped(to:frame).transformed(by:CGAffineTransform(translationX:x,y:0)).composited(over:new.cropped(to:frame).transformed(by:CGAffineTransform(translationX:x+frame.width,y:0)))
            let r = short*0.09*mid*mid
            return r<0.5 ? both.cropped(to:frame):both.clampedToExtent().applyingFilter("CIMotionBlur",parameters:["inputRadius":r,"inputAngle":0]).cropped(to:frame)
        case .zoom:
            let a = moved(old,frame,scale:1+1.2*e),b = moved(new,frame,scale:1.25-0.25*e),r = 34*mid*mid*short/1080
            let both = mix(a,b,min(1,max(0,(k-0.35)/0.3)))
            return r<0.4 ? both.cropped(to:frame):both.clampedToExtent().applyingFilter("CIZoomBlur",parameters:["inputCenter":CIVector(x:frame.midX,y:frame.midY),"inputAmount":r]).cropped(to:frame)
        case .spin:
            let turn = -1.4*e,a = moved(old,frame,scale:1+0.6*mid,turn:turn),b = moved(new,frame,scale:1+0.6*mid,turn:turn+1.4),both = mix(a,b,min(1,max(0,(k-0.4)/0.2)))
            // Turning alone would show the stretched edge, so it goes through a zoom blur too.
            let r = 20*mid*mid*short/1080
            return r<0.4 ? both.cropped(to:frame):both.clampedToExtent().applyingFilter("CIZoomBlur",parameters:["inputCenter":CIVector(x:frame.midX,y:frame.midY),"inputAmount":r]).cropped(to:frame)
        case .glitch:
            let n = seed+Int(k*8),pick = k<0.35 ? old:(k>0.65 ? new:(Effects.dice(n,1201)<0.5 ? old:new))
            return mid<0.08 ? pick.cropped(to:frame):glitched(pick.cropped(to:frame),frame,n,0.35+0.65*mid,white)
        default:
            // Burning light comes from one side, covers everything and leaves the new picture.
            let base = mix(old,new,min(1,max(0,(k-0.4)/0.2))).cropped(to:frame),left = seed%2==0
            let x = left ? frame.minX+frame.width*(k*1.4-0.2):frame.maxX-frame.width*(k*1.4-0.2)
            let g = CIFilter(name:"CIGaussianGradient",parameters:["inputCenter":CIVector(x:x,y:frame.midY+frame.height*0.2),"inputRadius":max(frame.width,frame.height)*(0.35+0.75*mid),"inputColor0":CIColor(red:white*mid,green:white*0.62*mid,blue:white*0.22*mid),"inputColor1":grey(0)])!.outputImage!.cropped(to:frame)
            let hot = screen(g,base,white)
            return mix(hot,flat(CIColor(red:white,green:white*0.93,blue:white*0.80),frame),pow(mid,6)*0.92).cropped(to:frame)
        }
    }
}
extension Trick.Kind {
    // The scene, the air in it, the camera, then the finished picture.
    static let order:[Trick.Kind] = [.echo,.soft,.solo,.bones,.rays,.fog,.rain,.snow,.lightning,.mirror,.kaleidoscope,.shake,.punch,.push,.xray,.comic,.pixels,.cloud,.ascii,.glitch,.negative,.film,.flash,.strobe]
}
