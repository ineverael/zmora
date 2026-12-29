import Foundation
import simd

// Curves that change colours chosen by their hue, brightness or saturation. The middle, 0.5, changes nothing.
struct HueCurves:Codable,Hashable {
    enum Kind:String,CaseIterable {
        // The assistant uses these words.
        case hue = "odcien_odcien",vivid = "odcien_nasycenie",light = "odcien_jasnosc",byLight = "jasnosc_nasycenie",byVivid = "nasycenie_nasycenie"
        var title:String {["Odcień → odcień","Odcień → nasycenie","Odcień → jasność","Jasność → nasycenie","Nasycenie → nasycenie"][Kind.allCases.firstIndex(of:self)!]}
        // Hues lie on a circle: red is at both ends.
        var round:Bool {self == .hue || self == .vivid || self == .light}
        fileprivate var key:WritableKeyPath<HueCurves,[Dot]> {switch self {case .hue:return \.hue;case .vivid:return \.vivid;case .light:return \.light;case .byLight:return \.byLight;case .byVivid:return \.byVivid}}
    }
    private var hue:[Dot] = [],vivid:[Dot] = [],light:[Dot] = [],byLight:[Dot] = [],byVivid:[Dot] = []
    static let turn = 90.0          // degrees at the top of the first curve
    static let near = 1.0/12        // a new point on a circle moves only its neighbourhood
    subscript(_ k:Kind)->[Dot] {
        get {self[keyPath:k.key]}
        // A line in the middle is the same as no curve.
        set {self[keyPath:k.key] = newValue.allSatisfy{abs($0.y-0.5)<0.0005} ? []:newValue}
    }
    var empty:Bool {Kind.allCases.allSatisfy{self[$0].isEmpty}}
    var valid:Bool {!empty && Kind.allCases.allSatisfy{self[$0].count<=Grade.mostDots && self[$0].allSatisfy{(0...1).contains($0.x) && (0...1).contains($0.y)}}}
    var tidy:HueCurves {var c = self;for k in Kind.allCases {c[keyPath:k.key] = self[k].map{Dot(x:Grade.tidy($0.x),y:Grade.tidy($0.y))}};return c}
    // The line itself. Points of a circle are repeated on both sides, so nothing is seen where it closes.
    static func line(_ p:[Dot],_ k:Kind)->Curve {
        guard !p.isEmpty else {return Curve([Dot(x:0,y:0.5)])}
        guard k.round else {return Curve(p)}
        var all:[Dot] = p
        for d in p {all.append(Dot(x:d.x-1,y:d.y));all.append(Dot(x:d.x+1,y:d.y))}
        return Curve(all)
    }
    // What is dragged when nothing is drawn yet.
    static func rest(_ k:Kind)->[Dot] {k.round ? []:[Dot(x:0,y:0.5),Dot(x:1,y:0.5)]}
    // A new point and its number. The first one on a circle gets neighbours that hold the other colours in place.
    static func adding(_ x:Double,_ y:Double,to old:[Dot],_ k:Kind)->([Dot],Int) {
        let x = min(1,max(0,x)),y = min(1,max(0,y));var p = old.isEmpty ? rest(k):old
        if k.round,p.isEmpty {
            let left:Double = x<near ? x-near+1:x-near,right:Double = x+near>1 ? x+near-1:x+near
            p = [Dot(x:min(left,right),y:0.5),Dot(x:max(left,right),y:0.5)]
        }
        let i = p.firstIndex{$0.x>x} ?? p.count;p.insert(Dot(x:x,y:y),at:i);return (p,i)
    }
    // A point taken with the pipette, at the height the line has there now.
    mutating func pin(_ k:Kind,_ x:Double)->Bool {
        let old = self[k]
        if old.contains(where:{abs($0.x-x)<0.012}) {return true}
        guard old.count<16 else {return false}
        // Lifted a little, or a new curve would be no curve at all.
        let y = HueCurves.line(old,k)(x);self[k] = HueCurves.adding(x,old.isEmpty ? 0.6:y,to:old,k).0;return true
    }
    // Where on a curve a colour lies.
    static func place(_ c:SIMD3<Double>,_ k:Kind)->Double? {
        let v = Tone.read(simd_clamp(c,SIMD3(repeating:0),SIMD3(repeating:1)))
        switch k {
        case .hue,.vivid,.light:return v.vivid<0.05 ? nil:v.hue/360
        case .byLight:return v.light
        case .byVivid:return v.vivid
        }
    }
    static func mix(_ a:HueCurves,_ b:HueCurves,_ t:Double)->HueCurves {
        var out = a
        for k in Kind.allCases where a[k] != b[k] {
            let p = a[k],q = b[k];var xs:[Double] = []
            let all:[Double] = (p+q+rest(k)).map{$0.x}
            for x in all.sorted() where xs.isEmpty || x-xs[xs.count-1]>0.0005 {xs.append(x)}
            if xs.count>Grade.mostDots {let n = Double(k.round ? Grade.mostDots:Grade.mostDots-1);xs = (0..<Grade.mostDots).map{Double($0)/n}}
            let u = line(p,k),v = line(q,k)
            func at(_ dots:[Dot],_ c:Curve,_ x:Double)->Double {dots.first{abs($0.x-x)<=0.0005}?.y ?? c(x)}
            out[k] = xs.map{(x:Double)->Dot in let m = at(p,u,x),n = at(q,v,x);return Dot(x:x,y:min(1,max(0,m+(n-m)*t)))}
        }
        return out
    }
    // The curves made ready for many colours.
    struct Table {
        private let hue:Curve?,vivid:Curve?,light:Curve?,byLight:Curve?,byVivid:Curve?
        init?(_ c:HueCurves?) {
            guard let c,!c.empty else {return nil}
            func made(_ k:Kind)->Curve? {c[k].isEmpty ? nil:HueCurves.line(c[k],k)}
            hue = made(.hue);vivid = made(.vivid);light = made(.light);byLight = made(.byLight);byVivid = made(.byVivid)
        }
        private static func ease(_ v:Double)->Double {let t = min(1,max(0,v));return t*t*(3-2*t)}
        func callAsFunction(_ c:SIMD3<Double>)->SIMD3<Double> {
            let safe = simd_max(c,SIMD3(repeating:0)),v = Tone.read(safe),x = v.hue/360,y = simd_dot(c,Grader.luma)
            // Greys have no hue, so the curves by hue leave them alone.
            let w = Table.ease((v.vivid-0.04)/0.14)*Table.ease((safe.max()-safe.min()-0.01)/0.03)
            var turn = 0.0,much = 1.0,bright = 1.0
            if w>0 {
                if let hue {turn = (hue(x)-0.5)*2*HueCurves.turn*w * .pi/180}
                if let vivid {much *= 1+(vivid(x)*2-1)*w}
                if let light {bright = exp2((light(x)*2-1)*w)}
            }
            if let byLight {much *= byLight(min(1,max(0,v.light)))*2}
            if let byVivid {much *= byVivid(min(1,max(0,v.vivid)))*2}
            if turn==0,much==1,bright==1 {return c}
            let p = Bands.plane(c),q = SIMD2(p.x*cos(turn)-p.y*sin(turn),p.x*sin(turn)+p.y*cos(turn))*much,k = q.y/3.0.squareRoot()
            let n = SIMD3(q.x*2/3,-q.x/3+k,-q.x/3-k)
            // The same brightness as before, then the wanted one.
            return (n+y-simd_dot(n,Grader.luma))*bright
        }
    }
}
extension Grade {
    func hueCurve(_ k:HueCurves.Kind)->[Dot] {hues?[k] ?? []}
    mutating func setHue(_ k:HueCurves.Kind,_ p:[Dot]) {var c = hues ?? HueCurves();c[k] = p;hues = c.empty ? nil:c}
    // A colour of the recording as these curves get it: after the steps that come before them. place: the curves of a place.
    func reaching(_ c:SIMD3<Double>,place:Int? = nil)->SIMD3<Double> {
        func plainly(_ g:Grade)->Grade {var p = g.seen.plain;p.profile = nil;p.inputLut = nil;p.lut = nil;p.lutAmount = 1;return p}
        func early(_ g:Grade)->Grade {var p = plainly(g);p.hues = nil;p.master = [];p.red = [];p.green = [];p.blue = [];return p}
        var before = plainly(self),k = -1,done = Set<Tile>(),ended = false
        for m in moves where !ended {
            if m == .place {k += 1;ended = k==place} else if let t = m.tile {if place==nil,t == .colours {ended = true} else {done.insert(t)}}
        }
        for t in [Tile.white,.light,.colours] where !done.contains(t) && !(place==nil && t == .colours) {before = before.without(t)}
        if let place,masks.indices.contains(place) {return Grader(early(masks[place].grade))(Grader(before)(c))}
        return Grader(early(before))(c)
    }
}
