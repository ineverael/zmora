import Foundation
import CoreImage

// Small pictures that show what every effect does with the user's own frame.
struct TrickShot {
    let base:CIImage,old:[CIImage],area:CGRect          // the frame, and earlier ones for the echo, nearest first
    var person:CIImage?
    // Quiet effects are drawn stronger, or nobody would see them in a picture this small.
    static func power(_ k:Trick.Kind)->Double {[.soft,.rays,.shake,.push,.punch].contains(k) ? 1:k.usual}
    static let frames = 16,pace = 0.08
    // Those that change in time play under the pointer.
    static func moves(_ k:Trick.Kind)->Bool {![.soft,.solo,.echo,.comic,.pixels,.mirror,.rays,.ascii].contains(k)}
    private func one(_ k:Trick.Kind,_ t:Double,_ since:Double?)->CIImage {
        TrickArt.draw(base,[TrickNow(kind:k,power:TrickShot.power(k),side:k == .rays ? 0.4:0,behind:false,since:since)],TrickArt.Scene(seen:area,t:t,white:1){person})
    }
    private func laid(_ all:[CIImage])->CIImage {
        var o = all[0];for (n,i) in all.enumerated().dropFirst() {o = TrickArt.mix(o,i,1/Double(n+1))};return o.cropped(to:area)
    }
    // One picture has to tell what the effect is, so movement shows as a trace and an accent at its height.
    func still(_ k:Trick.Kind)->CIImage {
        switch k {
        case .echo:
            guard var o = old.last else {return base}
            for i in old.dropLast().reversed() {o = TrickArt.mix(o,i,0.5)}
            return TrickArt.mix(o,base,0.4).cropped(to:area)
        case .shake:return laid([0.0,0.21,0.47,0.8].map{one(k,$0,0)})
        case .push:return one(k,0,0.1)
        case .punch:return laid([one(k,0,9),one(k,0,0.05),one(k,0,0)])
        case .flash:return one(k,0,0.05)
        case .lightning,.glitch,.negative:return one(k,0.4,0.02)
        case .strobe:
            // One half as it is, the other in the dark moment.
            let half = CGRect(x:area.midX,y:area.minY,width:area.width/2,height:area.height)
            return one(k,0.2,nil).cropped(to:half).composited(over:base).cropped(to:area)
        default:return one(k,2,nil)
        }
    }
    func moving(_ k:Trick.Kind,_ n:Int)->CIImage {
        let t = Double(n)*TrickShot.pace
        return one(k,2+t,k.timed ? (k == .shake ? nil:t):nil)
    }
}
