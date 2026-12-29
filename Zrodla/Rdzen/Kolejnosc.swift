import Foundation
import CoreImage
import simd

// The order of the steps of colour, when the user changed it. The recording is always first and the look last, so they have no words here.
// One word stands for every place: the first of them is the first place. A new kind of a step needs a word here, a tile and its numbers in Grade.take.
enum Move:String,Codable,CaseIterable {
    case white = "biel",light = "swiatlo",colours = "barwy",place = "miejsce"
    var tile:Tile? {switch self {case .white:return .white;case .light:return .light;case .colours:return .colours;case .place:return nil}}
}
extension Grade {
    private var spots:[Move] {[Move](repeating:.place,count:masks.count)}
    // What every new project begins with.
    var usual:[Move] {[.white,.light,.colours]+spots}
    // The steps that may change places, as they are worked out now.
    var moves:[Move] {
        if let flow {return flow}
        return late || masks.isEmpty ? usual:(profile != nil ? [.white]+spots+[.light,.colours]:spots+[.white,.light,.colours])
    }
    var flowValid:Bool {
        guard let flow else {return true}
        return flow.filter{$0 == .place}.count==masks.count && [Move.white,.light,.colours].allSatisfy{m in flow.filter{$0==m}.count==1} && flow != usual && (masks.isEmpty || late)
    }
    // Is the row other than the usual one, also because the project is an older one?
    var reordered:Bool {moves != usual}
    private mutating func set(_ m:[Move]) {order = masks.isEmpty ? nil:.after;flow = m==usual ? nil:m}
    mutating func usualOrder() {set(usual)}
    // One step goes to another place in the row, both counted among the ones that can move. The same in every point of colour.
    mutating func move(_ from:Int,to:Int) {
        var m = moves;guard m.indices.contains(from),m.indices.contains(to),from != to else {return}
        var all:[Mask?] = [],k = 0;for x in m {if x == .place {all.append(masks[k]);k += 1} else {all.append(nil)}}
        m.insert(m.remove(at:from),at:to);all.insert(all.remove(at:from),at:to)
        masks = all.compactMap{$0};set(m)
    }
    // Which of the steps that can move this one is.
    func position(_ s:Step)->Int? {
        switch s {
        case .tile(let t):return moves.firstIndex{$0.tile==t}
        case .place(let i):let p = moves.indices.filter{moves[$0] == .place};return p.indices.contains(i) ? p[i]:nil
        }
    }
    // Places were added or taken away somewhere else.
    mutating func tidyFlow() {
        guard var m = flow else {return}
        while m.filter({$0 == .place}).count>masks.count,let i = m.lastIndex(of:.place) {m.remove(at:i)}
        while m.filter({$0 == .place}).count<masks.count {m.append(.place)}
        set(m)
    }
    // Numbers of one step from another grade.
    mutating func take(_ m:Move,_ g:Grade) {
        switch m {
        case .white:temperature = g.temperature;tint = g.tint
        case .light:exposure = g.exposure;contrast = g.contrast;highlights = g.highlights;shadows = g.shadows
        case .colours:saturation = g.saturation;lift = g.lift;gamma = g.gamma;gain = g.gain;bands = g.bands;master = g.master;red = g.red;green = g.green;blue = g.blue
        case .place:break
        }
    }
    // What is really done one after another. Steps in a row become one cube, places and haze lie between them.
    enum Act {case paint([Grade],last:Bool),clean,place(Int)}
    // clean: haze or jumps of brightness are taken out, right before the light.
    func acts(clean:Bool)->[Act] {
        var out:[Act] = [],run:[Grade] = [],last = -1,first = true,k = 0
        let words = Move.allCases
        // The recording is read by the first cube.
        func flush(_ end:Bool) {
            if run.isEmpty,!end,!(first && log) {return}
            if run.isEmpty {run = [Grade()]}
            if first {run[0].profile = profile;run[0].inputLut = inputLut}
            if end {run[0].lut = lut;run[0].lutAmount = lut==nil ? 1:lutAmount}
            out.append(.paint(run,last:end));run = [];last = -1;first = false
        }
        let all = moves,light = all.firstIndex(of:.light) ?? 0
        // Exposure of a log recording works on its light, so it goes before the haze when nothing but white balance is there.
        let early = clean && profile != nil && all[..<light].allSatisfy{$0 == .white}
        for m in all {
            if m == .place {flush(false);out.append(.place(k));k += 1;first = false;continue}
            var rest = self
            if m == .light,clean {
                if early {if run.isEmpty {run = [Grade()]};run[0].exposure = exposure;rest.exposure = 0}
                flush(false);out.append(.clean);first = false
            }
            let n = words.firstIndex(of:m)!
            if run.isEmpty || n<last {run.append(Grade())}
            run[run.count-1].take(m,rest);last = n
        }
        flush(true);return out
    }
}
// Exact brightness: between the steps a picture keeps its real numbers, also far above white and below black.
// A cube takes only 0...1, so on its way in a number is bent by straight lines that meet exactly on the knots of the cube.
enum Open {
    // Number of the picture and the knot of the cube it lies on.
    static let bends:[(v:Double,k:Double)] = [(-1,0),(-0.2,1),(0,3),(1,53),(2,58),(6,63)]
    static func out(_ x:Double)->Double {
        let k = min(1,max(0,x))*63,i = bends.dropLast().lastIndex{$0.k<=k} ?? 0,a = bends[i],b = bends[i+1]
        return a.v+(b.v-a.v)*(k-a.k)/(b.k-a.k)
    }
    static func out(_ c:SIMD3<Double>)->SIMD3<Double> {Light.each(c,out)}
    private static let bend = Dots.made("openBend",["src"],[],"""
    float bent(float v) {
     float k = v<-0.2 ? (v+1.0)*1.25 : (v<0.0 ? 1.0+(v+0.2)*10.0 : (v<1.0 ? 3.0+v*50.0 : (v<2.0 ? 53.0+(v-1.0)*5.0 : 58.0+(v-2.0)*1.25)));
     return clamp(k/63.0,0.0,1.0);
    }
    ""","vec4 c = READ(src,g);return vec4(bent(c.r),bent(c.g),bent(c.b),c.a);")
    static func warm() {_ = bend}
    static func into(_ i:CIImage,cpu:Bool)->CIImage {
        guard let k = cpu ? bend.old:(bend.new ?? bend.old) else {return i}
        return k.apply(extent:i.extent,roiCallback:{_,r in r},arguments:[i]) ?? i
    }
}
