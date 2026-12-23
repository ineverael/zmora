import Foundation
import CoreImage

// A place in the picture with its own correction. Positions are parts of the upright picture, from its top left corner.
struct Mask:Codable,Hashable {
    enum Kind:String,Codable {case gradient,oval}
    static let most = 4
    var kind:Kind
    var x = 0.5
    var y = 0.5
    var width = 0.5         // ovals only, the whole size
    var height = 0.6
    var angle = 0.0         // degrees clockwise. A gradient at 0 works above its line
    var soft = 0.4          // gradient: length of the transition in picture heights, oval: part of the radius
    var invert = false
    var grade = Grade()
    var follow:Bool?        // goes with the object tracked in its clip
    static func fresh(_ k:Kind)->Mask {k == .gradient ? Mask(kind:k,y:0.45,soft:0.3):Mask(kind:k)}
    var title:String {kind == .gradient ? tr("gradient"):tr("owal")}
    var valid:Bool {
        (0...1).contains(x) && (0...1).contains(y) && (0.05...2).contains(width) && (0.05...2).contains(height)
            && (-180...180).contains(angle) && (0...1).contains(soft) && grade.masks.isEmpty && Polish(grade)==Polish(Grade()) && grade.lut==nil && !grade.log && grade.valid
    }
    var firm:Double {max(0.01,soft)}
    // How strongly the correction works at one point of a picture of the given size, 0...1.
    func weight(_ u:Double,_ v:Double,_ size:CGSize)->Double {
        let w:Double = size.width,h:Double = size.height
        let dx:Double = (u-x)*w,dy:Double = (v-y)*h,a:Double = angle * .pi/180
        let c:Double = cos(a),s:Double = sin(a)
        var t:Double
        if kind == .gradient {
            let far:Double = dx*s-dy*c
            t = 0.5+far/(firm*h)
        } else {
            let p:Double = dx*c+dy*s,q:Double = dy*c-dx*s
            t = (1-hypot(p*2/(width*w),q*2/(height*h)))/firm
        }
        t = min(1,max(0,t));t = t*t*(3-2*t)
        return invert ? 1-t : t
    }
    // The same as weight, drawn by Core Image. The picture lies in `shown`, measured from the top of the frame.
    func image(_ shown:CGRect,_ frame:CGRect)->CIImage {
        let black = CIColor(red:0,green:0,blue:0),white = CIColor(red:1,green:1,blue:1),a = angle * .pi/180
        let c = CGPoint(x:shown.minX+x*shown.width,y:frame.height-shown.minY-y*shown.height)
        var plain:CIImage
        if kind == .gradient {
            let k = firm*shown.height/2,d = CGPoint(x:sin(a)*k,y:cos(a)*k)
            plain = CIFilter(name:"CILinearGradient",parameters:["inputPoint0":CIVector(x:c.x-d.x,y:c.y-d.y),"inputColor0":black,"inputPoint1":CIVector(x:c.x+d.x,y:c.y+d.y),"inputColor1":white])!.outputImage!
        } else {
            let r = 1000.0
            plain = CIFilter(name:"CIRadialGradient",parameters:["inputCenter":CIVector(x:0,y:0),"inputRadius0":r*(1-firm),"inputRadius1":r,"inputColor0":white,"inputColor1":black])!.outputImage!
                .transformed(by:CGAffineTransform(scaleX:width*shown.width/2/r,y:height*shown.height/2/r).concatenating(CGAffineTransform(rotationAngle:-a)).concatenating(CGAffineTransform(translationX:c.x,y:c.y)))
        }
        let s = invert ? CIVector(x:1,y:0,z:-3,w:2) : CIVector(x:0,y:0,z:3,w:-2)
        return plain.applyingFilter("CIColorPolynomial",parameters:["inputRedCoefficients":s,"inputGreenCoefficients":s,"inputBlueCoefficients":s])
    }
}
