import Foundation
import CoreImage
import simd

extension Effects {
    // Numbers that follow only from a moment and a place in a list, so preview and export draw the same.
    static func dice(_ a:Int,_ b:Int)->Double {
        var s = (UInt64(bitPattern:Int64(a))&*0x9e3779b97f4a7c15)^(UInt64(bitPattern:Int64(b))&*0xc2b2ae3d27d4eb4f)&+0x165667b19e3779f9
        s = (s^(s>>30))&*0xbf58476d1ce4e5b9;s = (s^(s>>27))&*0x94d049bb133111eb;s ^= s>>31
        return Double(s>>11)/Double(1<<53)
    }
    // Which light goes out around it, as a cube: everything below the threshold is black, white never grows brighter than white.
    private final class Lights:@unchecked Sendable {
        private let lock = NSLock();private var made:[String:Data] = [:]
        func cube(_ white:Double,_ low:Double,_ high:Double,_ tint:SIMD3<Double>?)->Data {
            let name = "\(white) \(low) \(high) \(tint==nil)"
            lock.lock();defer {lock.unlock()}
            if let d = made[name] {return d}
            let n = 32;var v = [Float](repeating:1,count:n*n*n*4),i = 0
            for b in 0..<n {for g in 0..<n {for r in 0..<n {
                let c = SIMD3(Double(r),Double(g),Double(b))/Double(n-1),y = simd_dot(c,Grader.luma)/white
                let u = min(1,max(0,(y-low)/(high-low))),k = u*u*(3-2*u),out = simd_min((tint.map{$0*min(1,y)*white} ?? c)*k,SIMD3(repeating:white))
                v[i] = Float(out.x);v[i+1] = Float(out.y);v[i+2] = Float(out.z);i += 4
            }}}
            let d = v.withUnsafeBufferPointer{Data(buffer:$0)};made[name] = d;return d
        }
    }
    private static let lights = Lights()
    private static func times(_ i:CIImage,_ k:Double,_ add:Double = 0)->CIImage {
        i.applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:k,y:0,z:0,w:0),"inputGVector":CIVector(x:0,y:k,z:0,w:0),"inputBVector":CIVector(x:0,y:0,z:k,w:0),
            "inputAVector":CIVector(x:0,y:0,z:0,w:1),"inputBiasVector":CIVector(x:add,y:add,z:add,w:0)])
    }
    private static func plus(_ a:CIImage,_ b:CIImage)->CIImage {a.applyingFilter("CILinearDodgeBlendMode",parameters:["inputBackgroundImage":b])}
    // Light added to a picture: the nearer to white a place is, the less it can take.
    private static func lit(_ i:CIImage,_ light:CIImage,_ white:Double)->CIImage {
        let room = times(i,-1/white,1).applyingFilter("CIColorClamp",parameters:["inputMinComponents":CIVector(x:0,y:0,z:0,w:1),"inputMaxComponents":CIVector(x:1,y:1,z:1,w:1)])
        return plus(light.applyingFilter("CIMultiplyCompositing",parameters:["inputBackgroundImage":room]),i)
    }
    private static func grey(_ v:Double)->CIColor {CIColor(red:v,green:v,blue:v)}
    // `seen` is the visible picture in Core Image's coordinates. Nothing is drawn outside of it.
    func draw(_ image:CIImage,_ seen:CGRect,_ t:Double,white:Double)->CIImage {
        guard !empty,seen.width>1,seen.height>1 else {return image}
        let short = min(seen.width,seen.height)
        var i = image.cropped(to:seen)
        func soft(_ x:CIImage,_ r:Double)->CIImage {x.clampedToExtent().applyingFilter("CIGaussianBlur",parameters:["inputRadius":r]).cropped(to:seen)}
        func only(_ cube:Data)->CIImage {i.applyingFilter("CIColorCube",parameters:["inputCubeDimension":32,"inputCubeData":cube])}
        if glow>0 || halation>0 {
            var light:CIImage?
            if glow>0 {light = Effects.times(soft(only(Effects.lights.cube(white,0.55,0.95,nil)),short*0.025),0.75*glow)}
            if halation>0 {
                let red = Effects.times(soft(only(Effects.lights.cube(white,0.78,0.97,SIMD3(1,0.35,0.1))),short*0.008),0.9*halation)
                light = light.map{Effects.plus(red,$0)} ?? red
            }
            i = Effects.lit(i,light!,white).cropped(to:seen)
        }
        if fringe>0 {
            func apart(_ k:Double)->CIImage {
                i.clampedToExtent().transformed(by:CGAffineTransform(translationX:-seen.midX,y:-seen.midY).concatenating(CGAffineTransform(scaleX:1+k,y:1+k)).concatenating(CGAffineTransform(translationX:seen.midX,y:seen.midY))).cropped(to:seen)
            }
            func one(_ x:CIImage,_ r:Double,_ g:Double,_ b:Double)->CIImage {
                x.applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:r,y:0,z:0,w:0),"inputGVector":CIVector(x:0,y:g,z:0,w:0),"inputBVector":CIVector(x:0,y:0,z:b,w:0)])
            }
            i = Effects.plus(Effects.plus(one(apart(0.004*fringe),1,0,0),one(i,0,1,0)),one(apart(-0.004*fringe),0,0,1)).cropped(to:seen)
        }
        if leak>0 {
            var light:CIImage?
            for n in 0..<3 {
                // Each spot has its own rhythm of 3 to 6 seconds and rises and falls evenly.
                let period = 3+3*Effects.dice(n,1),at = t/period+Effects.dice(n,2),turn = Int(at.rounded(.down)),x = at-Double(turn)
                guard Effects.dice(turn,10+n)<(n==0 ? 0.9:0.5) else {continue}
                let power = pow(sin(.pi*x),2)*leak*(0.55+0.45*Effects.dice(turn,20+n)),side = Effects.dice(turn,30+n)<0.5,along = 0.15+0.7*Effects.dice(turn,40+n)+0.12*(x-0.5)
                let tall = seen.height>seen.width,edge = side ? -0.04:1.04
                let p = tall ? CIVector(x:seen.minX+seen.width*edge,y:seen.minY+seen.height*along):CIVector(x:seen.minX+seen.width*(Effects.dice(turn,50+n)<0.6 ? edge:along),y:seen.minY+seen.height*(Effects.dice(turn,50+n)<0.6 ? along:edge))
                let warm = 0.32+0.2*Effects.dice(turn,60+n),k = power*0.85*white
                let spot = CIFilter(name:"CIGaussianGradient",parameters:["inputCenter":p,"inputRadius":short*(0.32+0.1*Effects.dice(turn,70+n)),
                    "inputColor0":CIColor(red:k,green:k*warm,blue:k*0.09),"inputColor1":Effects.grey(0)])!.outputImage!.cropped(to:seen)
                light = light.map{Effects.plus(spot,$0)} ?? spot
            }
            if let light {i = Effects.lit(i,light,white).cropped(to:seen)}
        }
        if tape>0 {
            // Colour runs sideways and the whole picture leans and floats by at most 0.3% of its width.
            let wave = 0.0015*seen.width*tape,move = wave*(0.6*sin(t*2.1)+0.4*sin(t*5.3)),lean = wave*sin(t*1.3)/seen.height*2
            let base = i.clampedToExtent().transformed(by:CGAffineTransform(a:1,b:0,c:lean,d:1,tx:move-lean*seen.midY,ty:0)).cropped(to:seen)
            let blurred = base.clampedToExtent().applyingFilter("CIMotionBlur",parameters:["inputRadius":max(0.5,short*0.012),"inputAngle":0]).cropped(to:seen)
            let runny = blurred.applyingFilter("CIColorBlendMode",parameters:["inputBackgroundImage":base])
            i = base.applyingFilter("CIDissolveTransition",parameters:["inputTargetImage":runny,"inputTime":min(1,tape*1.4)]).cropped(to:seen)
            let line = short/270,k = 1-0.2*tape
            let lines = CIFilter(name:"CIStripesGenerator",parameters:["inputCenter":CIVector(x:0,y:0),"inputWidth":line,"inputSharpness":0.2,"inputColor0":Effects.grey(1),"inputColor1":Effects.grey(k)])!.outputImage!
                .transformed(by:CGAffineTransform(rotationAngle:.pi/2).concatenating(CGAffineTransform(translationX:0,y:seen.minY))).cropped(to:seen)
            i = lines.applyingFilter("CIMultiplyCompositing",parameters:["inputBackgroundImage":i]).cropped(to:seen)
        }
        if dust>0 {
            // A new set 12 times a second. A scratch stays in its place for a while.
            let n = Int((t*12+0.0001).rounded(.down)),count = Int((dust*5*Effects.dice(n,100)+0.4*dust).rounded())
            for k in 0..<count {
                let x = seen.minX+seen.width*Effects.dice(n,200+k),y = seen.minY+seen.height*Effects.dice(n,300+k),r = short*(0.0012+0.0028*pow(Effects.dice(n,400+k),3)),light = Effects.dice(n,500+k)<0.6
                let a = 0.35+0.5*dust*Effects.dice(n,600+k),v = light ? white*0.95:0.04,stretch = 1+1.5*Effects.dice(n,700+k),turn = 2 * .pi*Effects.dice(n,800+k)
                let speck = CIFilter(name:"CIRadialGradient",parameters:["inputCenter":CIVector(x:0,y:0),"inputRadius0":r*0.5,"inputRadius1":r*1.3,
                    "inputColor0":CIColor(red:v,green:v,blue:v,alpha:a),"inputColor1":CIColor(red:v,green:v,blue:v,alpha:0)])!.outputImage!.cropped(to:CGRect(x:-r*1.3,y:-r*1.3,width:r*2.6,height:r*2.6))
                    .transformed(by:CGAffineTransform(scaleX:stretch,y:1).concatenating(CGAffineTransform(rotationAngle:turn)).concatenating(CGAffineTransform(translationX:x,y:y)))
                i = speck.composited(over:i)
            }
            let slow = Int((t*1.5).rounded(.down))
            if Effects.dice(slow,900)<0.16*dust+0.04 {
                let x = seen.minX+seen.width*(0.08+0.84*Effects.dice(slow,901))+short*0.002*sin(t*9),w = short*0.0011,a = 0.18+0.25*dust*Effects.dice(n,902)
                i = CIImage(color:CIColor(red:white*0.9,green:white*0.9,blue:white*0.85,alpha:a)).cropped(to:CGRect(x:x,y:seen.minY,width:w,height:seen.height)).composited(over:i)
            }
            i = i.cropped(to:seen)
        }
        return i.composited(over:image)
    }
}
