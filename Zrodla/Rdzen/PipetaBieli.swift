import Foundation
import simd

// White balance from something that was grey or white in reality.
enum Balance {
    struct Found:Equatable {var temperature:Double,tint:Double,whole:Bool}      // whole: the settings reach far enough
    enum Trouble:Error,Equatable {case nothing,burnt,dark}
    // light: the picked place in linear light, on which the white balance works. seen: the same place as people see it.
    static func solve(_ light:[SIMD3<Double>],seen:[SIMD3<Double>]) throws->Found {
        guard !light.isEmpty,!seen.isEmpty else {throw Trouble.nothing}
        let eye = seen.reduce(SIMD3<Double>.zero,+)/Double(seen.count),l = light.reduce(SIMD3<Double>.zero,+)/Double(light.count)
        // A burnt place has lost its colour, a black one has only noise.
        if eye.max()>0.985 {throw Trouble.burnt}
        if eye.max()<0.05 || l.min()<=1e-5 {throw Trouble.dark}
        // The same gains as in the correction itself: red and blue meet in the middle, green comes to them.
        let warm = log2(l.z/l.x),green = log2(l.y/(l.x*l.z).squareRoot())/0.4
        func held(_ v:Double)->Double {(min(1,max(-1,v))*1000).rounded()/1000}
        return Found(temperature:held(warm),tint:held(green),whole:abs(warm)<=1.0005 && abs(green)<=1.0005)
    }
}
extension Grader {
    // Light of a log recording, on which exposure and white balance work.
    func scene(_ input:SIMD3<Double>)->SIMD3<Double>? {
        guard let p = g.profile else {return nil}
        return simd_max(Light.toNarrow*(p.toWide*Light.each(recorded(input),p.decode)),SIMD3(repeating:0))
    }
}
extension GradeTable {
    func lights(_ id:UUID,_ source:Step.Picture.Source,_ all:[SIMD3<Double>])->[SIMD3<Double>] {
        let g = first(id)
        if let p = g.profile {
            var one = Grade();one.profile = p
            let grader = Grader(one,hdr ? (source == .hdr ? .hlg:.white):.plain,converted:hdr && source == .sdr)
            return all.compactMap(grader.scene)
        }
        return eyes(id,source,all).map{Light.each($0){pow(max(0,$0),2.4)}}
    }
}
