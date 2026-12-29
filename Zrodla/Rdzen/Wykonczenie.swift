import Foundation
import CoreImage
import simd

// Colour that changes over a clip: from its grade to its gradeEnd, linearly in the clip's own time, through the points between them.
struct Tint:Equatable {
    var from:Grade
    var to:Grade?
    var mid:[Shade] = []    // by moments of the recording
}
extension Grade {
    static let numbers:[WritableKeyPath<Grade,Double>] = [\.exposure,\.temperature,\.tint,\.contrast,\.highlights,\.shadows,\.saturation,\.lutAmount,\.vignette,\.vignetteSize,\.grain,\.grainSize,\.sharp,\.haze,\.quiet,\.quietColour]
    // Both ends must be able to blend: one LUT and the same masks, which may move.
    func matches(_ o:Grade)->Bool {
        lut==o.lut && profile==o.profile && inputLut==o.inputLut && order==o.order && flow==o.flow && exact==o.exact && off==o.off && masks.count==o.masks.count && zip(masks,o.masks).allSatisfy{$0.matches($1)}
    }
    // The look at a part of the way to another one. A clip split anywhere keeps exactly these looks at the cut.
    static func mix(_ a:Grade,_ b:Grade,_ t:Double)->Grade {
        if t<=0 || a==b {return a}
        if t>=1 {return b}
        func mid(_ x:Double,_ y:Double)->Double {x+(y-x)*t}
        var g = a
        for k in numbers {g[keyPath:k] = mid(a[keyPath:k],b[keyPath:k])}
        let wheels:[WritableKeyPath<Grade,Wheel>] = [\.lift,\.gamma,\.gain]
        for k in wheels {
            let p = a[keyPath:k],q = b[keyPath:k]
            g[keyPath:k] = Wheel(x:mid(p.x,q.x),y:mid(p.y,q.y),level:mid(p.level,q.level))
        }
        let curves:[WritableKeyPath<Grade,[Dot]>] = [\.master,\.red,\.green,\.blue]
        for k in curves {g[keyPath:k] = mix(a[keyPath:k],b[keyPath:k],t)}
        if a.hues != b.hues {let c = HueCurves.mix(a.hues ?? HueCurves(),b.hues ?? HueCurves(),t);g.hues = c.empty ? nil:c}
        if !a.bands.isEmpty || !b.bands.isEmpty {
            let p = a.bands.isEmpty ? [Band](repeating:Band(),count:8):a.bands,q = b.bands.isEmpty ? [Band](repeating:Band(),count:8):b.bands
            g.bands = zip(p,q).map{(x:Band,y:Band)->Band in var n = x;n.hue = mid(x.hue,y.hue);n.saturation = mid(x.saturation,y.saturation);n.light = mid(x.light,y.light);return n}
        }
        g.masks = zip(a.masks,b.masks).map{(x:Mask,y:Mask)->Mask in
            var m = x
            m.areas = zip(x.areas,y.areas).map{p,q in
                var a = p
                let places:[WritableKeyPath<Area,Double>] = [\.x,\.y,\.width,\.height,\.soft]
                for k in places {a[keyPath:k] = mid(p[keyPath:k],q[keyPath:k])}
                // The shorter way round.
                var turn = q.angle-p.angle
                if turn>180 {turn -= 360};if turn < -180 {turn += 360}
                a.angle = p.angle+turn*t
                if a.angle>180 {a.angle -= 360};if a.angle < -180 {a.angle += 360}
                if p.kind == .path {a.points = Area.mix(p,q,t,in:a)}
                return a
            }
            m.grade = mix(x.grade,y.grade,t);return m
        }
        return g
    }
    static let mostDots = 32
    private static func mix(_ a:[Dot],_ b:[Dot],_ t:Double)->[Dot] {
        if a==b {return a}
        var xs:[Double] = []
        let all:[Double] = (a+b).map{$0.x}
        for x in all.sorted() where xs.isEmpty || x-xs[xs.count-1]>0.0005 {xs.append(x)}
        // A curve without points is a straight line from corner to corner.
        if a.isEmpty || b.isEmpty {
            if xs[0]>0.0005 {xs.insert(0,at:0)}
            if xs.last!<0.9995 {xs.append(1)}
        }
        if xs.count>mostDots {xs = (0..<mostDots).map{Double($0)/Double(mostDots-1)}}
        let p = Curve(a),q = Curve(b)
        func at(_ dots:[Dot],_ c:Curve,_ x:Double)->Double {dots.first{abs($0.x-x)<=0.0005}?.y ?? c(x)}
        return xs.map{(x:Double)->Dot in let u = at(a,p,x),v = at(b,q,x);return Dot(x:x,y:min(1,max(0,u+(v-u)*t)))}
    }
    // The other end after a LUT or a mask was added, removed or changed at this one.
    func following(_ now:Grade,was:Grade)->Grade {
        var g = self
        if now.lut != was.lut || g.lut != now.lut {g.lut = now.lut;g.lutAmount = now.lutAmount}
        g.profile = now.profile;g.inputLut = now.inputLut;g.order = now.order;g.flow = now.flow;g.exact = now.exact;g.off = now.off
        if now.masks.count<g.masks.count {
            // The removed one is the first that no longer agrees.
            while g.masks.count>now.masks.count {
                var i = g.masks.count-1
                if was.masks.count==g.masks.count,let k = was.masks.indices.first(where:{$0>=now.masks.count || now.masks[$0] != was.masks[$0]}) {i = k}
                g.masks.remove(at:i)
            }
        }
        for i in now.masks.indices {
            if i>=g.masks.count {g.masks.append(now.masks[i])}
            else {g.masks[i] = g.masks[i].following(now.masks[i])}
        }
        return g
    }
}
extension Clip {
    // The look at a moment of the clip's own time.
    func look(at t:Double)->Grade {
        guard shades != nil else {return gradeEnd.map{Grade.mix(grade,$0,length>0 ? t/length:0)} ?? grade}
        let s = stops,x = length>0 ? t/length:0,k = max(0,min(s.count-2,(s.lastIndex{$0.part<=x} ?? 0)))
        return s.count<2 ? grade:Grade.mix(s[k].grade,s[k+1].grade,(x-s[k].part)/max(1e-9,s[k+1].part-s[k].part))
    }
    var tint:Tint {
        get {Tint(from:grade,to:gradeEnd,mid:middle)}
        // Points that fall outside the clip have nothing to say here.
        set {grade = newValue.from;gradeEnd = newValue.to;shades = newValue.mid;let m = middle;shades = m.isEmpty ? nil:m}
    }
    var tinted:Bool {gradeEnd != nil && stops.contains{$0.grade != grade}}
}
// Vignette and grain of the finished picture, after every other correction and blur.
struct Polish:Equatable {
    var vignette = 0.0,size = 0.5,grain = 0.0,coarse = 0.3,sharp = 0.0
    init(_ g:Grade) {vignette = g.vignette;size = g.vignetteSize;grain = g.grain;coarse = g.grainSize;sharp = g.sharp}
    var empty:Bool {vignette==0 && grain==0 && sharp==0}
    // Distance from the middle: 1 in every corner, whatever the shape of the picture.
    private var inner:Double {0.1+0.7*size}
    private var outer:Double {inner+0.6}
    // What the picture is multiplied by, at a point given in parts of the visible picture.
    func factor(_ x:Double,_ y:Double)->Double {
        let r:Double = hypot(x*2-1,y*2-1)/2.0.squareRoot(),u:Double = min(1,max(0,(r-inner)/(outer-inner))),s:Double = u*u*(3-2*u)
        let most:Double = vignette>0 ? 0.85:0.6
        return 1-most*vignette*s
    }
    // `seen` is the visible picture inside the frame, in Core Image's coordinates.
    func draw(_ image:CIImage,_ seen:CGRect,_ t:Double)->CIImage {
        var out = image
        if sharp>0,!seen.isEmpty {
            // First, so grain stays as it was chosen. The radius grows with the film, so 4K and the preview look the same.
            let r = max(0.6,1.4*min(seen.width,seen.height)/1080)
            out = out.clampedToExtent().applyingFilter("CIUnsharpMask",parameters:["inputRadius":r,"inputIntensity":1.6*sharp]).cropped(to:image.extent)
        }
        if vignette != 0,!seen.isEmpty {
            let r = 1000.0,most:Double = vignette>0 ? 0.85:0.6,k:Double = -most*vignette
            let s = CIVector(x:1,y:0,z:3*k,w:-2*k)
            let map = CIFilter(name:"CIRadialGradient",parameters:["inputCenter":CIVector(x:0,y:0),"inputRadius0":r*inner,"inputRadius1":r*outer,
                "inputColor0":CIColor(red:0,green:0,blue:0),"inputColor1":CIColor(red:1,green:1,blue:1)])!.outputImage!
                .transformed(by:CGAffineTransform(scaleX:seen.width/2.0.squareRoot()/r,y:seen.height/2.0.squareRoot()/r).concatenating(CGAffineTransform(translationX:seen.midX,y:seen.midY)))
                .applyingFilter("CIColorPolynomial",parameters:["inputRedCoefficients":s,"inputGreenCoefficients":s,"inputBlueCoefficients":s])
            out = map.cropped(to:out.extent).applyingFilter("CIMultiplyCompositing",parameters:["inputBackgroundImage":out])
        }
        if grain>0 {
            // Every frame has its own piece of one noise tile, the same in preview and export.
            // Finer grain than two pixels does not survive the export's compression.
            let n = Grain.side,scale = (2+3*coarse)*min(seen.width,seen.height)/1080,k = grain*0.5
            var seed = UInt64(bitPattern:Int64((t*60).rounded()))&+1
            func dice()->Double {seed = (seed ^ (seed>>30))&*0xbf58476d1ce4e5b9;seed = (seed ^ (seed>>27))&*0x94d049bb133111eb;seed ^= seed>>31;return Double(seed%UInt64(n))}
            let move = CGAffineTransform(translationX:-dice(),y:-dice()).concatenating(CGAffineTransform(scaleX:max(0.5,scale),y:max(0.5,scale)))
            let row = CIVector(x:k,y:0,z:0,w:0),half = (1-k)/2
            let noise = Grain.tile.applyingFilter("CIAffineTile",parameters:["inputTransform":NSAffineTransform.core(move)])
                .applyingFilter("CIColorMatrix",parameters:["inputRVector":row,"inputGVector":row,"inputBVector":row,"inputAVector":CIVector(x:0,y:0,z:0,w:1),"inputBiasVector":CIVector(x:half,y:half,z:half,w:0)])
                .cropped(to:out.extent)
            // Overlay leaves black and white alone, so grain sits in the middle tones, as on film, and does not change brightness.
            out = noise.applyingFilter("CIOverlayBlendMode",parameters:["inputBackgroundImage":out])
        }
        return out
    }
}
private extension NSAffineTransform {
    static func core(_ t:CGAffineTransform)->NSAffineTransform {
        let n = NSAffineTransform()
        n.transformStruct = NSAffineTransformStruct(m11:t.a,m12:t.b,m21:t.c,m22:t.d,tX:t.tx,tY:t.ty);return n
    }
}
enum Grain {
    static let side = 1024
    // Grey noise around one half with a bell-shaped spread, always the same.
    static let tile:CIImage = {
        var seed:UInt64 = 0x9e3779b97f4a7c15
        func dice()->Double {seed ^= seed<<13;seed ^= seed>>7;seed ^= seed<<17;return Double(seed>>11)/Double(1<<53)}
        var p = [UInt8](repeating:255,count:side*side*4)
        for i in 0..<side*side {
            let sum:Double = dice()+dice()+dice()+dice(),v:Double = (sum-2)*0.43+0.5
            let b = UInt8(min(255,max(0,(v*255).rounded())))
            p[4*i] = b;p[4*i+1] = b;p[4*i+2] = b
        }
        return CIImage(bitmapData:Data(p),bytesPerRow:side*4,size:CGSize(width:side,height:side),format:.RGBA8,colorSpace:nil)
    }()
}
// LUTs the user has loaded, under labels that never change their meaning. The assistant sees labels and numbers, not names.
struct LutShelf {
    struct Item:Identifiable,Equatable {let label:String;let path:String;var id:String {path};var title:String {Luts.title(path)}}
    var items:[Item] = []
    init() {}
    // `known` keeps the order in which files were met for the first time.
    init(folder:URL,used:[String],known:inout [String]) {
        let files = ((try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.creationDateKey])) ?? []).filter{$0.pathExtension=="cube"}
        func made(_ u:URL)->Date {(try? u.resourceValues(forKeys:[.creationDateKey]))?.creationDate ?? .distantPast}
        let dated:[(String,Date)] = files.map{($0.path,made($0))}
        let sorted:[String] = dated.sorted{(x,y)->Bool in x.1==y.1 ? x.0<y.0:x.1<y.1}.map{$0.0}
        var paths:[String] = []
        for p in sorted+used where !paths.contains(where:{Movie.sameFile($0,p)}) && FileManager.default.fileExists(atPath:p) {paths.append(p)}
        for p in paths where !known.contains(LutShelf.tag(p)) {known.append(LutShelf.tag(p))}
        let order = known
        let placed:[(Int,String)] = paths.map{p in (order.firstIndex(of:LutShelf.tag(p))!+1,p)}
        items = placed.sorted{$0.0<$1.0}.map{Item(label:"L\($0.0)",path:$0.1)}
    }
    static func tag(_ path:String)->String {String(URL(fileURLWithPath:path).deletingPathExtension().lastPathComponent.suffix(8))}
    func label(_ path:String)->String? {items.first{$0.path==path || LutShelf.tag($0.path)==LutShelf.tag(path)}?.label}
}
extension Lut {
    // What it does to a picture, in numbers a person or an assistant can compare. Zero means no change.
    var effect:[(String,Double)] {
        func luma(_ c:SIMD3<Double>)->Double {simd_dot(c,Grader.luma)}
        func grey(_ v:Double)->SIMD3<Double> {self(SIMD3(repeating:v))}
        func warm(_ c:SIMD3<Double>)->Double {c.x-c.z}
        var before = 0.0,after = 0.0
        for k in 0..<12 {
            let a:Double = Double(k)*Double.pi/6,third:Double = 2*Double.pi/3
            let r:Double = 0.45+0.15*cos(a),g:Double = 0.45+0.15*cos(a-third),b:Double = 0.45+0.15*cos(a+third)
            let c = SIMD3<Double>(r,g,b),d = self(c)
            before += c.max()-c.min();after += d.max()-d.min()
        }
        let light:Double = luma(grey(0.45))-0.45,steep:Double = (luma(grey(0.7))-luma(grey(0.2)))/0.5-1,vivid:Double = after/before-1
        return [("jasnosc",light),("kontrast",steep),("nasycenie",vivid),
                ("cieplo_cieni",warm(grey(0.2))),("cieplo_srednich",warm(grey(0.45))),("cieplo_swiatel",warm(grey(0.8))),
                ("czern",luma(grey(0))),("biel",luma(grey(1))-1)]
    }
}
