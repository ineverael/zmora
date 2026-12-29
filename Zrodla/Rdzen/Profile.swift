import Foundation
import simd

// What a recording's numbers mean. Curves and colours of Apple Log as published by Apple, the same as in OpenColorIO and in the ACES transforms.
// D-Log and D-Gamut from the DJI paper of 29 September 2017. D-Log M has no public formula, so it needs the maker's table instead.
enum Profile:String,Codable,CaseIterable {
    case appleLog,appleLog2,dLog
    var title:String {switch self {case .appleLog:return "Apple Log";case .appleLog2:return "Apple Log 2";case .dLog:return "D-Log (DJI)"}}
    // Name used by the assistant.
    var word:String {switch self {case .appleLog:return "apple_log";case .appleLog2:return "apple_log_2";case .dLog:return "d_log"}}
    // Older Zmora does not know it.
    var recent:Bool {self == .dLog}
    func decode(_ c:Double)->Double {
        guard self == .dLog else {return Profile.decode(c)}
        return c<=0.14 ? (c-0.0929)/6.025:(pow(10,3.89616*c-2.27752)-0.0108)/0.9892
    }
    func encode(_ r:Double)->Double {
        guard self == .dLog else {return Profile.encode(r)}
        return r<=0.0078 ? 6.025*r+0.0929:log10(r*0.9892+0.0108)*0.256663+0.584555
    }
    static func decode(_ c:Double)->Double {
        let low = -0.05641088,edge = 0.01,sharp = 47.28711236
        let turn:Double = sharp*(edge-low)*(edge-low)
        if c>=turn {return exp2((c-0.69336945)/0.08550479)-0.00964052}
        return c>0 ? (c/sharp).squareRoot()+low:low
    }
    static func encode(_ r:Double)->Double {
        let low = -0.05641088
        if r>=0.01 {return 0.69336945+0.08550479*log2(r+0.00964052)}
        return r>low ? 47.28711236*(r-low)*(r-low):0
    }
    // From the light of the recording to the primaries of a finished film.
    var toWide:simd_double3x3 {switch self {case .appleLog:return matrix_identity_double3x3;case .appleLog2:return Profile.wide2;case .dLog:return Profile.gamut}}
    private static let gamut = Light.wide.inverse*Light.primaries((0.71,0.31),(0.21,0.88),(0.09,-0.08))
    private static let wide2 = Light.wide.inverse*Light.primaries((0.725,0.301),(0.221,0.814),(0.068,-0.076))
}
enum Light {
    static func primaries(_ r:(Double,Double),_ g:(Double,Double),_ b:(Double,Double))->simd_double3x3 {
        func xyz(_ p:(Double,Double))->SIMD3<Double> {SIMD3(p.0/p.1,1,(1-p.0-p.1)/p.1)}
        let m = simd_double3x3(columns:(xyz(r),xyz(g),xyz(b))),s = m.inverse*xyz((0.3127,0.3290))
        return simd_double3x3(columns:(m.columns.0*s.x,m.columns.1*s.y,m.columns.2*s.z))
    }
    static let wide = primaries((0.708,0.292),(0.170,0.797),(0.131,0.046))         // Rec.2020
    static let narrow = primaries((0.64,0.33),(0.30,0.60),(0.15,0.06))             // Rec.709
    static let toNarrow = narrow.inverse*wide,toWide = wide.inverse*narrow
    static func each(_ v:SIMD3<Double>,_ f:(Double)->Double)->SIMD3<Double> {SIMD3(f(v.x),f(v.y),f(v.z))}
    // HLG, from light 0...1 to the number in the file and back.
    static func hlg(_ e:Double)->Double {
        let x = max(0,e);return x<=1.0/12 ? (3*x).squareRoot():0.17883277*log(12*x-0.28466892)+0.55991073
    }
    static func light(_ h:Double)->Double {
        let x = max(0,h);return x<=0.5 ? x*x/3:(exp((x-0.55991073)/0.17883277)+0.28466892)/12
    }
    // White of an ordinary film lies at 75% of HLG, so highlights have room above it.
    static let white = 0.75,paper = light(0.75)
    // Light of the scene as a picture for an ordinary screen: 18% grey lands at 0.42, light 12 times stronger than white at 1.
    static func screen(_ r:Double)->Double {let x = pow(max(0,r),0.8);return min(1,1.0523*x/(x+0.3818))}
    static func scene(_ s:Double)->Double {let x = min(0.9999,max(0,s));return pow(0.3818*x/(1.0523-x),1.25)}
    // The same light in HLG. Up to white exactly, above it the brightest places bend gently.
    private static let bend = 0.615,far = log(12.0)
    static func glow(_ r:Double)->Double {
        if r<=1 {return hlg(r*paper)}
        return white+0.25*(1-exp(-bend*min(far,log(r))))/(1-exp(-bend*far))
    }
    static func unglow(_ h:Double)->Double {
        if h<=white {return light(h)/paper}
        return exp(-log(1-min(1,(h-white)/0.25)*(1-exp(-bend*far)))/bend)
    }
}
// An HDR film is corrected through the picture seen in the preview. What has no place in that picture is kept beside it.
enum Route:Hashable {
    case plain          // ordinary film
    case hlg            // HDR recording in an HDR film
    case white          // ordinary recording in an HDR film
    case scene          // a log recording already turned into HLG
    // How the system shows HLG on an ordinary screen, measured with grey steps.
    private static let shown = Curve([(0,0),(0.111,0.095),(0.222,0.191),(0.333,0.274),(0.444,0.348),(0.556,0.419),(0.667,0.512),(0.778,0.635),(0.889,0.792),(1,1)].map{Dot(x:$0.0,y:$0.1)})
    private func view(_ e:Double)->Double {
        switch self {
        case .plain:return e
        case .hlg:return Route.shown(Light.hlg(e))
        case .white:return (e/Light.paper).squareRoot()
        case .scene:return Light.screen(Light.unglow(Light.hlg(e)))
        }
    }
    private func back(_ s:Double)->Double {
        switch self {
        case .plain:return s
        case .hlg:
            var low = 0.0,high = 1.0
            for _ in 0..<24 {let m = (low+high)/2;if Route.shown(m)<s {low = m} else {high = m}}
            return Light.light((low+high)/2)
        case .white:return s*s*Light.paper
        case .scene:return Light.light(Light.glow(Light.scene(s)))
        }
    }
    // The picture as an ordinary screen would show it, where hue and brightness mean what people see.
    func seen(_ h:SIMD3<Double>)->SIMD3<Double> {
        self == .plain ? h:simd_clamp(Light.each(simd_max(Light.toNarrow*Light.each(h,Light.light),SIMD3(repeating:0)),view),SIMD3(repeating:0),SIMD3(repeating:1))
    }
    // Brighter than the brightest number of HLG both ways go on straight, as steep as they ended.
    private static let end = (shown(1)-shown(0.99))/0.01
    private func far(_ e:Double)->Double {
        guard self == .hlg else {return view(e)}
        let h = Light.hlg(e);return h>1 ? 1+(h-1)*Route.end:view(e)
    }
    private func home(_ s:Double)->Double {self == .hlg && s>1 ? Light.light(1+(s-1)/Route.end):back(max(0,s))}
    func apply(_ h:SIMD3<Double>,open:Bool = false,_ grade:(SIMD3<Double>)->SIMD3<Double>)->SIMD3<Double> {
        if open {
            let e = Light.each(h,Light.light),n = simd_max(Light.toNarrow*e,SIMD3(repeating:0)),rest = e-Light.toWide*n
            let new = Light.each(grade(Light.each(n,far)),home),k:Double = min(4,new.sum()/max(1e-6,n.sum()))
            return Light.each(Light.toWide*new+rest*k,Light.hlg)
        }
        let e = Light.each(h,Light.light),n = simd_max(Light.toNarrow*e,SIMD3(repeating:0)),rest = e-Light.toWide*n
        let new = Light.each(grade(Light.each(n,view)),back)
        let k:Double = min(4,new.sum()/max(1e-6,n.sum()))
        return simd_clamp(Light.each(Light.toWide*new+rest*k,Light.hlg),SIMD3(repeating:0),SIMD3(repeating:1))
    }
}
