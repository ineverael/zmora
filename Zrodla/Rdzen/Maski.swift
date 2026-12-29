import Foundation
import CoreImage
import simd

// One shape of a place in the picture. Positions are parts of the upright picture, from its top left corner.
struct Area:Codable,Hashable {
    // The words are written in projects.
    enum Kind:String,Codable,CaseIterable {case gradient,oval,colour,person,path,object,sky,depth}
    enum Join:String,Codable,CaseIterable {case add,subtract,common}
    static let most = 4
    var kind:Kind
    var x = 0.5
    var y = 0.5
    var width = 0.5         // ovals and drawn shapes, the whole size
    var height = 0.6
    var angle = 0.0         // degrees clockwise. A gradient at 0 works above its line
    var soft = 0.4          // gradient: length of the transition in picture heights, oval: part of the radius
    var invert = false
    var follow:Bool?        // goes with the object tracked in its clip
    var track:UUID?         // or on a track of its own, one of those in Clip.trails
    var points:[Corner]?    // of a shape drawn by hand
    // What came later may be missing in a file, so places from older projects are written as they always were.
    var tone:Tone?          // colours only
    var blur:Double?        // colours and people: how soft the found edge is
    var join:Join?          // how it meets the shapes before it. Nothing means added
    var clicks:[Quest.Click]? // objects: where they were pointed at. Nothing until the first click
    var band:DepthBand?     // depth: how near things have to be
    static func fresh(_ k:Kind)->Area {
        switch k {
        case .gradient:return Area(kind:k,y:0.45,soft:0.3)
        case .oval:return Area(kind:k)
        case .colour:return Area(kind:k,tone:Tone(),blur:0.15)
        case .person,.object,.sky:return Area(kind:k,blur:0.05)
        case .depth:return Area(kind:k,blur:0,band:DepthBand())
        // A soft square to begin with.
        case .path:return Area(kind:k,width:0.4,height:0.4,soft:0.1,points:[(-0.5,-0.5),(0.5,-0.5),(0.5,0.5),(-0.5,0.5)].enumerated().map{Corner(n:$0.offset,x:$0.element.0,y:$0.element.1)})
        }
    }
    // Drawn from numbers, not found in the picture.
    var drawn:Bool {kind == .gradient || kind == .oval || kind == .path}
    var title:String {
        switch kind {case .gradient:return tr("gradient");case .oval:return tr("owal");case .colour:return tr("barwa");case .person:return tr("osoba");case .path:return tr("rysowany");case .object:return tr("obiekt");case .sky:return tr("niebo");case .depth:return tr("głębia")}
    }
    // A drawn shape may lie beside the picture and wait there for its object.
    var room:ClosedRange<Double> {kind == .path ? -1...2:0...1}
    var valid:Bool {
        room.contains(x) && room.contains(y) && (0.05...2).contains(width) && (0.05...2).contains(height)
            && (-180...180).contains(angle) && (0...1).contains(soft) && (0...1).contains(blur ?? 0) && (kind == .colour)==(tone != nil) && (tone?.valid ?? true) && (kind == .depth)==(band != nil) && (band?.valid ?? true) && (clicks==nil || (kind == .object && Quest(kind:.object,clicks:clicks!).valid)) && (drawn ? blur==nil:!moving) && pointsValid && !(follow==true && track != nil)
    }
    var firm:Double {max(0.01,soft)}
    // How strongly the correction works at one point of a picture of the given size, 0...1.
    func weight(_ u:Double,_ v:Double,_ size:CGSize)->Double {
        if kind == .path {return drawn(at:u,v,size)}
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
        if kind == .path {return drawing(shown,frame)}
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
// Which colours a place takes: a range of hues, how vivid and how bright they are. Colours are as in the picture before any correction.
struct Tone:Codable,Hashable {
    var hue = 210.0             // the middle, in degrees
    var width = 60.0            // all of the range. 360 means every hue
    var dull = 0.12             // the least and the most vivid
    var vivid = 1.0
    var dark = 0.0              // the darkest and the brightest
    var bright = 1.0
    var soft = 0.3              // how gently it ends
    var valid:Bool {
        (0...360).contains(hue) && (5...360).contains(width) && [dull,vivid,dark,bright,soft].allSatisfy{(0...1).contains($0)} && dull<=vivid && dark<=bright
    }
    static func read(_ c:SIMD3<Double>)->(hue:Double,vivid:Double,light:Double) {
        let top = c.max(),d = top-c.min()
        var h = 0.0
        if d>1e-9 {h = top==c.x ? (c.y-c.z)/d:(top==c.y ? 2+(c.z-c.x)/d:4+(c.x-c.y)/d);h *= 60;if h<0 {h += 360}}
        // In deep shadows a tiny difference is only noise.
        return (h,d/max(top,0.2),simd_dot(c,Grader.luma))
    }
    func weight(_ c:SIMD3<Double>)->Double {
        func ease(_ t:Double)->Double {let x = min(1,max(0,t));return x*x*(3-2*x)}
        let v = Tone.read(c),slope = 0.02+0.25*soft
        // An end that reaches the limit is open.
        func within(_ x:Double,_ a:Double,_ b:Double)->Double {(a<=0 ? 1:ease(1-(a-x)/slope))*(b>=1 ? 1:ease(1-(x-b)/slope))}
        var w = within(v.vivid,dull,vivid)*within(v.light,dark,bright)
        if width<360 {
            var d = abs(v.hue-hue);if d>180 {d = 360-d}
            // Grey has no hue, so it belongs to none.
            w *= ease(1-(d-width/2)/(4+50*soft))*ease(v.vivid/0.05)
        }
        return w
    }
    // A range around the colours that were pointed at.
    init(around all:[SIMD3<Double>]) {
        let v = all.map(Tone.read)
        guard !v.isEmpty else {return}
        func sorted(_ f:((hue:Double,vivid:Double,light:Double))->Double)->[Double] {v.map(f).sorted()}
        let c = sorted{$0.vivid},l = sorted{$0.light},n = v.count-1
        func at(_ a:[Double],_ q:Double)->Double {a[Int((Double(n)*q).rounded())]}
        func round(_ x:Double)->Double {(min(1,max(0,x))*100).rounded()/100}
        let mid = at(c,0.5)
        if mid<0.06 {
            // Something grey: brightness tells it from the rest.
            hue = 0;width = 360;dull = 0;vivid = round(max(0.12,at(c,0.9)+0.06));dark = round(at(l,0.1)-0.12);bright = round(at(l,0.9)+0.12)
        } else {
            let s = v.reduce(0){$0+$1.vivid*sin($1.hue * .pi/180)},k = v.reduce(0){$0+$1.vivid*cos($1.hue * .pi/180)}
            var h = atan2(s,k)*180 / .pi;if h<0 {h += 360}
            let far = v.map{x->Double in let d = abs(x.hue-h);return d>180 ? 360-d:d}.sorted()
            hue = h.rounded();width = min(120,max(40,(at(far,0.9)*2+24).rounded()))
            dull = round(max(0.04,mid*0.45));vivid = 1;dark = round(at(l,0.1)-0.3);bright = round(at(l,0.9)+0.3)
        }
        if hue>=360 {hue = 0}
        soft = 0.3
    }
    init() {}
}
// A place in the picture with its own correction, made of one shape or a few.
@dynamicMemberLookup struct Mask:Codable,Hashable {
    typealias Kind = Area.Kind
    // Measured on an iMac from 2017: six places found by colour take 26 ms of a 1080p frame, and 33 ms is all there is at 30 frames a second.
    static let most = 6,shapes = 12
    var first:Area
    var more:[Area] = []
    var grade = Grade()
    var name:String?
    var off = false
    var outside = false         // everything but the shapes
    subscript<T>(dynamicMember k:WritableKeyPath<Area,T>)->T {get {first[keyPath:k]} set {first[keyPath:k] = newValue}}
    init(_ a:Area) {first = a}
    init(kind:Kind) {self.init(Area(kind:kind))}
    static func fresh(_ k:Kind)->Mask {Mask(Area.fresh(k))}
    var areas:[Area] {
        get {[first]+more}
        set {if let a = newValue.first {first = a;first.join = nil;more = Array(newValue.dropFirst())}}
    }
    // Polish words for the assistant and for lines of a proposal, which are translated as a whole.
    var words:String {areas.map{$0.kind.word}.joined(separator:" + ")}
    // A name given by the user or the assistant. Quotes would break the lines in which it stands.
    static func named(_ s:String)->String? {let n = Proposal.text(s.replacingOccurrences(of:"„",with:"").replacingOccurrences(of:"”",with:""),40);return n.isEmpty ? nil:n}
    var title:String {name ?? (more.isEmpty ? first.title:areas.map{$0.title}.joined(separator:" + "))}
    var valid:Bool {
        areas.count<=Area.most && areas.allSatisfy{$0.valid} && first.join==nil && (name.map{!$0.isEmpty && $0.count<=40} ?? true)
            && grade.masks.isEmpty && grade.order==nil && grade.flow==nil && grade.exact==nil && grade.off==nil && Polish(grade)==Polish(Grade()) && grade.lut==nil && !grade.log && grade.haze==0 && !grade.noisy && grade.valid
    }
    // Versions before 2.5 cannot read such a place.
    var recent:Bool {!more.isEmpty || !first.drawn || name != nil || off || outside}
    var seeksPerson:Bool {areas.contains{$0.kind == .person}}
    // Both ends of a change in time must have the same shapes. Only drawn ones move.
    func matches(_ o:Mask)->Bool {
        name==o.name && off==o.off && outside==o.outside && areas.count==o.areas.count && zip(areas,o.areas).allSatisfy{a,b in
            a.kind==b.kind && a.invert==b.invert && (a.follow==true)==(b.follow==true) && a.track==b.track && a.points?.map{Corner(n:$0.n,x:0,y:0,round:$0.round)}==b.points?.map{Corner(n:$0.n,x:0,y:0,round:$0.round)} && a.tone==b.tone && a.clicks==b.clicks && a.band==b.band && a.blur==b.blur && (a.join ?? .add)==(b.join ?? .add)
        }
    }
    // The other end after something was changed at this one: its own places and numbers, everything else from here.
    func following(_ now:Mask)->Mask {
        guard areas.count==now.areas.count,zip(areas,now.areas).allSatisfy({$0.kind==$1.kind}) else {var m = now;m.grade = grade;return m}
        var m = self;m.name = now.name;m.off = now.off;m.outside = now.outside
        m.areas = zip(areas,now.areas).map{a,b in var n = a;n.invert = b.invert;n.follow = b.follow;n.track = b.track;n.points = a.points(following:b);n.tone = b.tone;n.clicks = b.clicks;n.band = b.band;n.blur = b.blur;n.join = b.join;return n}
        return m
    }
    private enum Key:String,CodingKey {case more,grade,name,off,outside}
    init(from decoder:Decoder) throws {
        first = try Area(from:decoder)
        let c = try decoder.container(keyedBy:Key.self)
        grade = try c.decode(Grade.self,forKey:.grade);more = try c.decodeIfPresent([Area].self,forKey:.more) ?? []
        name = try c.decodeIfPresent(String.self,forKey:.name);off = try c.decodeIfPresent(Bool.self,forKey:.off) ?? false;outside = try c.decodeIfPresent(Bool.self,forKey:.outside) ?? false
    }
    // Next to the fields of the first shape, exactly as places with one shape were always written.
    func encode(to encoder:Encoder) throws {
        try first.encode(to:encoder)
        var c = encoder.container(keyedBy:Key.self);try c.encode(grade,forKey:.grade);try c.encodeIfPresent(name,forKey:.name)
        if !more.isEmpty {try c.encode(more,forKey:.more)}
        if off {try c.encode(true,forKey:.off)}
        if outside {try c.encode(true,forKey:.outside)}
    }
    // Shapes put together from pictures in which white is inside. `image` draws one of them, or nothing when it is not known yet.
    func image(_ image:(Area)->CIImage?)->CIImage? {
        func turned(_ i:CIImage)->CIImage {
            let s = CIVector(x:1,y:-1,z:0,w:0);return i.applyingFilter("CIColorPolynomial",parameters:["inputRedCoefficients":s,"inputGreenCoefficients":s,"inputBlueCoefficients":s])
        }
        guard var all = image(first) else {return nil}
        for a in more {
            guard let i = image(a) else {return nil}
            switch a.join ?? .add {
            case .add:all = i.applyingFilter("CIMaximumCompositing",parameters:["inputBackgroundImage":all])
            case .common:all = i.applyingFilter("CIMultiplyCompositing",parameters:["inputBackgroundImage":all])
            case .subtract:all = turned(i).applyingFilter("CIMultiplyCompositing",parameters:["inputBackgroundImage":all])
            }
        }
        return outside ? turned(all):all
    }
    // The same for one point, from the shares of its shapes.
    func share(_ all:[Double])->Double {
        var w = all[0]
        for (a,v) in zip(more,all.dropFirst()) {switch a.join ?? .add {case .add:w = max(w,v);case .common:w *= v;case .subtract:w *= 1-v}}
        return outside ? 1-w:w
    }
}
extension Area.Kind {
    // How the assistant calls them.
    var word:String {switch self {case .gradient:return "gradient";case .oval:return "owal";case .colour:return "barwa";case .person:return "osoba";case .path:return "rysowany";case .object:return "obiekt";case .sky:return "niebo";case .depth:return "glebia"}}
}
extension Area.Join {
    var word:String {switch self {case .add:return "dodaj";case .subtract:return "odejmij";case .common:return "wspolna"}}
}
