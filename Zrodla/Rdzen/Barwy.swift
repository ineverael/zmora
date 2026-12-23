import Foundation
import simd

// Correction of one family of colours. -1...1, zero changes nothing.
struct Band:Codable,Hashable {
    var hue = 0.0          // up to 30° either way
    var saturation = 0.0
    var light = 0.0
}
enum Bands {
    static let keys = ["czerwony","pomaranczowy","zolty","zielony","morski","niebieski","fioletowy","rozowy"]
    static let names = ["Czerwony","Pomarańczowy","Żółty","Zielony","Morski","Niebieski","Fioletowy","Różowy"]
    // Sky sits near 215°, skin near 25°, foliage between yellow and green.
    static let centres = [0.0,30,60,120,170,215,270,325]
    static func set(_ list:[Band],_ i:Int,_ f:(inout Band)->Void)->[Band] {
        var b = list.isEmpty ? [Band](repeating:Band(),count:8) : list
        f(&b[i])
        return b.allSatisfy{$0==Band()} ? [] : b
    }
    private static func smooth(_ a:Double,_ b:Double,_ v:Double)->Double {let t = min(1,max(0,(v-a)/(b-a)));return t*t*(3-2*t)}
    // Grey axis removed: x points at red, y towards green.
    static func plane(_ c:SIMD3<Double>)->SIMD2<Double> {SIMD2(c.x-(c.y+c.z)/2,(c.y-c.z)*0.8660254037844386)}
    // Two neighbouring families share every hue, together they always give one. Greys belong to nobody.
    static func pick(_ c:SIMD3<Double>)->(a:Int,b:Int,part:Double,strength:Double) {
        let p = plane(c),r = simd_length(p),top = max(c.x,c.y,c.z)
        guard r>0.0001,top>0.0001 else {return (0,1,0,0)}
        var h = atan2(p.y,p.x)*180 / .pi
        if h<0 {h += 360}
        let i = centres.lastIndex{$0<=h} ?? 7,next = i==7 ? 360 : centres[i+1]
        return (i,(i+1)%8,smooth(0,1,(h-centres[i])/(next-centres[i])),smooth(0.06,0.22,r/top)*smooth(0.01,0.04,r))
    }
    static func apply(_ list:[Band],_ c:SIMD3<Double>)->SIMD3<Double> {
        let w = pick(c)
        guard w.strength>0 else {return c}
        func mix(_ k:KeyPath<Band,Double>)->Double {(list[w.a][keyPath:k]*(1-w.part)+list[w.b][keyPath:k]*w.part)*w.strength}
        let turn = mix(\.hue) * .pi/6,much = 1+mix(\.saturation),light = exp2(mix(\.light)*0.7)
        let p = plane(c),q = SIMD2(p.x*cos(turn)-p.y*sin(turn),p.x*sin(turn)+p.y*cos(turn))*much
        let k = q.y/3.0.squareRoot()
        let n = SIMD3(q.x*2/3,-q.x/3+k,-q.x/3-k)
        // The same brightness as before, then the wanted one.
        return (n+simd_dot(c,Grader.luma)-simd_dot(n,Grader.luma))*light
    }
}
