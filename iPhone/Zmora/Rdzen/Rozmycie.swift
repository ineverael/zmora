import Foundation
import CoreImage

// Motion blur: the mean of neighbouring frames in linear light.
enum Blend {
    // Rec.709 as the system reads it. A plain power runs both ways without loss.
    static let gamma = 1.961
    static func mean(_ all:[CIImage])->CIImage {
        guard all.count>1 else {return all[0]}
        let k = 1/Double(all.count)
        // Colour is multiplied by its opacity, so weighted samples add up to an opaque picture.
        let parts = all.map{$0.applyingFilter("CIGammaAdjust",parameters:["inputPower":gamma])
            .applyingFilter("CIColorMatrix",parameters:["inputAVector":CIVector(x:0,y:0,z:0,w:k)])}
        return parts.dropFirst().reduce(parts[0]){$1.applyingFilter("CIAdditionCompositing",parameters:["inputBackgroundImage":$0])}
            .applyingFilter("CIGammaAdjust",parameters:["inputPower":1/gamma])
    }
}
// Zoom blur of one clip. The sharp point stays in its place of the picture.
struct Rush {
    let from:Double,to:Double,x:Double,y:Double
    init(_ c:Clip) {from = c.rush;to = c.rushEnd;x = c.rushX;y = c.rushY}
    // At a part of the clip's time, 0...1.
    func now(_ part:Double)->Spot? {
        let k = from+(to-from)*min(1,max(0,part))
        return k>0.001 ? Spot(strength:k,x:x,y:y) : nil
    }
    struct Spot {
        let strength:Double,x:Double,y:Double
        // Core Image measures from the bottom of the frame, `shown` from its top.
        private func centre(_ shown:CGRect,_ frame:CGRect)->CGPoint {CGPoint(x:shown.minX+x*shown.width,y:frame.height-shown.minY-y*shown.height)}
        // The filter gathers colour on the way to the sharp point, which may lie outside a narrow frame.
        func reach(_ shown:CGRect,_ frame:CGRect)->CGRect {
            let c = centre(shown,frame)
            return frame.union(CGRect(x:c.x-1,y:c.y-1,width:2,height:2)).integral
        }
        // Streaks grow with the distance, so the look does not depend on the size of the picture. Sizes follow its shorter side.
        func draw(_ image:CIImage,_ shown:CGRect,_ frame:CGRect)->CIImage {
            let c = centre(shown,frame),v = CIVector(x:c.x,y:c.y),side = min(shown.width,shown.height)
            let blurred = image.clampedToExtent().applyingFilter("CIZoomBlur",parameters:["inputCenter":v,"inputAmount":15*strength])
            let s = CIVector(x:0,y:0,z:3,w:-2)
            let mask = CIFilter(name:"CIRadialGradient",parameters:["inputCenter":v,"inputRadius0":0.12*side,"inputRadius1":0.6*side,
                "inputColor0":CIColor(red:0,green:0,blue:0),"inputColor1":CIColor(red:1,green:1,blue:1)])!.outputImage!
                .applyingFilter("CIColorPolynomial",parameters:["inputRedCoefficients":s,"inputGreenCoefficients":s,"inputBlueCoefficients":s])
            return blurred.applyingFilter("CIBlendWithRedMask",parameters:["inputBackgroundImage":image,"inputMaskImage":mask]).cropped(to:image.extent)
        }
    }
}
