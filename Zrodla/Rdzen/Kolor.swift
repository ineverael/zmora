import Foundation
import CoreImage
import simd
import CryptoKit

struct Dot:Codable,Hashable {var x:Double;var y:Double}
struct Wheel:Codable,Hashable {
    var x = 0.0
    var y = 0.0
    var level = 0.0
    // Red points right, green and blue follow every 120°.
    var rgb:SIMD3<Double> {
        let h = 3.0.squareRoot()/2
        return SIMD3(x,-x/2+y*h,-x/2-y*h)+level
    }
}
// Every operation maps one colour to another, so the whole grade bakes into a single cube.
struct Grade:Codable,Hashable {
    var exposure = 0.0      // stops
    var temperature = 0.0   // the rest: -1...1
    var tint = 0.0
    var contrast = 0.0
    var highlights = 0.0
    var shadows = 0.0
    var saturation = 0.0
    var lift = Wheel()
    var gamma = Wheel()
    var gain = Wheel()
    var master:[Dot] = []
    var red:[Dot] = []
    var green:[Dot] = []
    var blue:[Dot] = []
    var lut:String?
    var lutAmount = 1.0
    var bands:[Band] = []   // empty or one for each family of colours
    var profile:Profile?    // turns a log recording into an ordinary picture, before every correction
    var inputLut:String?    // the maker's table for a log recording, in place of a profile and also before every correction
    var masks:[Mask] = []   // corrections of chosen places, before the correction of the whole picture
    // Finish of the visible picture, not of a mask. A positive vignette darkens the edges, a negative one lightens them.
    var vignette = 0.0
    var vignetteSize = 0.5
    var grain = 0.0
    var grainSize = 0.3
    var sharp = 0.0
    var order:Order?        // where the places are worked out. Nothing: before the correction of the whole picture
    var flow:[Move]?        // the row of steps put in another order
    var exact:Bool?         // numbers above white and below black go from step to step. Written only when on
    var off:[Tile]?         // steps switched off, which keep their settings
    var clearing:Double?    // how much haze is taken out, 0...1. Nothing is written when there is none
    var haze:Double {get {clearing ?? 0} set {clearing = newValue==0 ? nil:newValue}}
    // Noise taken out of the recording before everything else, 0...1: grain of brightness and patches of colour. Written like haze.
    var cleanLight:Double?
    var cleanColour:Double?
    var quiet:Double {get {cleanLight ?? 0} set {cleanLight = newValue==0 ? nil:newValue}}
    var quietColour:Double {get {cleanColour ?? 0} set {cleanColour = newValue==0 ? nil:newValue}}
    var hues:HueCurves?     // curves by hue, brightness and saturation. Nothing when none is drawn
    var valid:Bool {
        let one = [temperature,tint,contrast,highlights,shadows,saturation]
        let wheels = [lift,gamma,gain].flatMap{[$0.x,$0.y,$0.level]}
        return (-6...6).contains(exposure) && (one+wheels).allSatisfy{(-1...1).contains($0)} && (0...1).contains(lutAmount)
            && (bands.isEmpty || bands.count==8) && bands.allSatisfy{(-1...1).contains($0.hue) && (-1...1).contains($0.saturation) && (-1...1).contains($0.light)}
            && (-1...1).contains(vignette) && [vignetteSize,grain,grainSize,sharp,haze,quiet,quietColour].allSatisfy{(0...1).contains($0)}
            && !(profile != nil && inputLut != nil) && masks.count<=Mask.most && shapes<=Mask.shapes && masks.allSatisfy{$0.valid} && flowValid && exact != false && (off.map{!$0.isEmpty && Set($0).count==$0.count} ?? true)
            && [master,red,green,blue].allSatisfy{$0.count<=Grade.mostDots && $0.allSatisfy{(0...1).contains($0.x) && (0...1).contains($0.y)}} && (hues?.valid ?? true)
    }
}
extension Grade {
    // Projects made before 0.7.1 have no colour families.
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init()
        for (k,p) in [(CodingKeys.exposure,\Grade.exposure),(.temperature,\.temperature),(.tint,\.tint),(.contrast,\.contrast),(.highlights,\.highlights),(.shadows,\.shadows),(.saturation,\.saturation),(.lutAmount,\.lutAmount)] as [(CodingKeys,WritableKeyPath<Grade,Double>)] {self[keyPath:p] = try c.decode(Double.self,forKey:k)}
        for (k,p) in [(CodingKeys.lift,\Grade.lift),(.gamma,\.gamma),(.gain,\.gain)] as [(CodingKeys,WritableKeyPath<Grade,Wheel>)] {self[keyPath:p] = try c.decode(Wheel.self,forKey:k)}
        for (k,p) in [(CodingKeys.master,\Grade.master),(.red,\.red),(.green,\.green),(.blue,\.blue)] as [(CodingKeys,WritableKeyPath<Grade,[Dot]>)] {self[keyPath:p] = try c.decode([Dot].self,forKey:k)}
        lut = try c.decodeIfPresent(String.self,forKey:.lut)
        bands = try c.decodeIfPresent([Band].self,forKey:.bands) ?? []
        masks = try c.decodeIfPresent([Mask].self,forKey:.masks) ?? []
        profile = try c.decodeIfPresent(Profile.self,forKey:.profile)
        inputLut = try c.decodeIfPresent(String.self,forKey:.inputLut)
        vignette = try c.decodeIfPresent(Double.self,forKey:.vignette) ?? 0
        vignetteSize = try c.decodeIfPresent(Double.self,forKey:.vignetteSize) ?? 0.5
        grain = try c.decodeIfPresent(Double.self,forKey:.grain) ?? 0
        grainSize = try c.decodeIfPresent(Double.self,forKey:.grainSize) ?? 0.3
        sharp = try c.decodeIfPresent(Double.self,forKey:.sharp) ?? 0
        order = try c.decodeIfPresent(Order.self,forKey:.order);off = try c.decodeIfPresent([Tile].self,forKey:.off)
        flow = try c.decodeIfPresent([Move].self,forKey:.flow);exact = try c.decodeIfPresent(Bool.self,forKey:.exact)
        clearing = try c.decodeIfPresent(Double.self,forKey:.clearing)
        hues = try c.decodeIfPresent(HueCurves.self,forKey:.hues)
        cleanLight = try c.decodeIfPresent(Double.self,forKey:.cleanLight);cleanColour = try c.decodeIfPresent(Double.self,forKey:.cleanColour)
    }
}
struct Curve {
    private var table:[Double]?
    // Monotone cubic, so a curve never overshoots its points.
    init(_ raw:[Dot]) {
        var p:[Dot]=[]
        for d in raw.sorted(by:{$0.x<$1.x}) where p.last.map({d.x-$0.x>0.0005}) ?? true {p.append(d)}
        guard !p.isEmpty,p.contains(where:{abs($0.x-$0.y)>0.0005}) else {return}
        guard p.count>1 else {table=[Double](repeating:p[0].y,count:1025);return}
        let n=p.count
        let d=(0..<n-1).map{(p[$0+1].y-p[$0].y)/(p[$0+1].x-p[$0].x)}
        var m=[Double](repeating:0,count:n)
        m[0]=d[0];m[n-1]=d[n-2]
        for i in 1..<max(1,n-1) {m[i]=d[i-1]*d[i]<=0 ? 0 : (d[i-1]+d[i])/2}
        for i in 0..<n-1 {
            if d[i]==0 {m[i]=0;m[i+1]=0;continue}
            let a=m[i]/d[i],b=m[i+1]/d[i],s=a*a+b*b
            if s>9 {let k=3/s.squareRoot();m[i]=k*a*d[i];m[i+1]=k*b*d[i]}
        }
        var t=[Double](repeating:0,count:1025)
        var i=0
        for k in 0...1024 {
            let x=Double(k)/1024
            if x<=p[0].x {t[k]=p[0].y;continue}
            if x>=p[n-1].x {t[k]=p[n-1].y;continue}
            while x>p[i+1].x {i+=1}
            let h=p[i+1].x-p[i].x,u=(x-p[i].x)/h,u2=u*u,u3=u2*u
            t[k]=(2*u3-3*u2+1)*p[i].y+(u3-2*u2+u)*h*m[i]+(3*u2-2*u3)*p[i+1].y+(u3-u2)*h*m[i+1]
        }
        table=t
    }
    func callAsFunction(_ v:Double)->Double {
        guard let table else {return v}
        let x=min(1,max(0,v))*1024,i=min(1023,Int(x)),f=x-Double(i)
        return table[i]*(1-f)+table[i+1]*f
    }
    // Beyond both ends it goes on as it ended.
    func open(_ v:Double)->Double {
        guard let table else {return v}
        if v<0 {return table[0]+v*(table[4]-table[0])*256};if v>1 {return table[1024]+(v-1)*(table[1024]-table[1020])*256}
        return self(v)
    }
}
struct Lut {
    let size:Int
    let low:SIMD3<Double>
    let high:SIMD3<Double>
    let values:[SIMD3<Float>]
    init(size:Int,values:[SIMD3<Float>]) {self.size=size;low=SIMD3(repeating:0);high=SIMD3(repeating:1);self.values=values}
    init(_ text:String) throws {
        var size=0,low=SIMD3<Double>(repeating:0),high=SIMD3<Double>(repeating:1)
        var values:[SIMD3<Float>]=[]
        for raw in text.split(whereSeparator:\.isNewline) {
            let line=raw.trimmingCharacters(in:.whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("TITLE") {continue}
            let w=line.split(whereSeparator:\.isWhitespace)
            if w[0]=="LUT_1D_SIZE" {throw Failure.message(tr("To jest LUT 1D. Zmora obsługuje pliki .cube 3D."))}
            if w[0]=="LUT_3D_SIZE",w.count==2 {
                size=Int(w[1]) ?? 0
                guard (2...129).contains(size) else {throw Failure.message(tr("Nieobsługiwany rozmiar LUT."))}
                values.reserveCapacity(size*size*size);continue
            }
            let n=w.suffix(3).compactMap{Double($0)}
            if w[0]=="DOMAIN_MIN",n.count==3 {low=SIMD3(n);continue}
            if w[0]=="DOMAIN_MAX",n.count==3 {high=SIMD3(n);continue}
            guard w.count==3,n.count==3,n.allSatisfy({$0.isFinite}) else {
                if w[0].first?.isLetter == true {continue}
                throw Failure.message(tr("Uszkodzony plik LUT."))
            }
            values.append(SIMD3(Float(n[0]),Float(n[1]),Float(n[2])))
        }
        guard size>1,values.count==size*size*size,high.x>low.x,high.y>low.y,high.z>low.z else {throw Failure.message(tr("Plik LUT jest niepełny."))}
        self.size=size;self.low=low;self.high=high;self.values=values
    }
    func callAsFunction(_ c:SIMD3<Double>)->SIMD3<Double> {
        let top=Double(size-1)
        let p=simd_clamp((c-low)/(high-low),SIMD3(repeating:0),SIMD3(repeating:1))*top
        let a=SIMD3<Int>(Int(p.x),Int(p.y),Int(p.z)),f=p-SIMD3(Double(a.x),Double(a.y),Double(a.z))
        func at(_ x:Int,_ y:Int,_ z:Int)->SIMD3<Double> {
            let i=min(size-1,a.x+x)+size*(min(size-1,a.y+y)+size*min(size-1,a.z+z))
            return SIMD3<Double>(values[i])
        }
        func row(_ y:Int,_ z:Int)->SIMD3<Double> {at(0,y,z)*(1-f.x)+at(1,y,z)*f.x}
        let near=row(0,0)*(1-f.y)+row(1,0)*f.y,far=row(0,1)*(1-f.y)+row(1,1)*f.y
        return near*(1-f.z)+far*f.z
    }
}
final class Luts:@unchecked Sendable {
    static let shared=Luts()
    private let lock=NSLock()
    private var items:[String:Lut]=[:]
    // Own copy named by content, so moving the original changes nothing.
    static func keep(_ url:URL,in folder:URL) throws->String {
        let data=try Data(contentsOf:url)
        _=try Lut(String(decoding:data,as:UTF8.self))
        let tag=SHA256.hash(data:data).prefix(4).map{String(format:"%02x",$0)}.joined()
        let target=folder.appendingPathComponent(url.deletingPathExtension().lastPathComponent+"-"+tag+".cube")
        if !FileManager.default.fileExists(atPath:target.path) {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            try data.write(to:target,options:.atomic)
        }
        return target.path
    }
    static func title(_ path:String)->String {String(URL(fileURLWithPath:path).deletingPathExtension().lastPathComponent.dropLast(9))}
    func load(_ path:String) throws->Lut {
        lock.lock();defer{lock.unlock()}
        if let l=items[path] {return l}
        guard let data=FileManager.default.contents(atPath:path) else {throw Failure.message(tr("Brakuje pliku LUT ")+URL(fileURLWithPath:path).lastPathComponent+".")}
        let l=try Lut(String(decoding:data,as:UTF8.self))
        items[path]=l;return l
    }
}
struct Grader {
    let g:Grade
    private let route:Route,light:SIMD3<Double>
    private let gains:SIMD3<Double>,lift:SIMD3<Double>,power:SIMD3<Double>,top:SIMD3<Double>
    private let master:Curve,red:Curve,green:Curve,blue:Curve,lut:Lut?,entry:Lut?
    static let luma=SIMD3(0.2126,0.7152,0.0722)
    private let hues:HueCurves.Table?
    private let bare:Bool,converted:Bool
    private let dye:Dye?,after:[Grader]     // a style, made of another correction of the same kind
    private let fold:Fold
    private let chain:[Grader]              // more steps of the same clip in the same cube
    private let loose:Bool                  // numbers keep going above white and below black
    private let team:[Grader]               // the correction of the group, after everything of the clip and before its LUT and style
    // converted: the system has already turned a log recording tagged as an ordinary one into HLG.
    init(_ g:Grade,_ route:Route = .plain,converted:Bool = false,dye:Dye? = nil,fold:Fold = [],team:Grade? = nil,then:[Grade] = []) {
        let loose=fold.contains(.free);self.loose=loose;chain=then.map{Grader($0,fold:loose ? .free:[])}
        self.dye=dye;self.fold=fold;self.team=team.map{[Grader($0,fold:loose ? .free:[])]} ?? [];after=dye.map{[Grader($0.grade)]} ?? []
        self.g=g;self.route=route;self.converted=converted
        var rest=g;rest.inputLut=nil;if g.profile != nil {rest.profile=nil;rest.exposure=0;rest.temperature=0;rest.tint=0};bare=rest==Grade() && dye==nil && team==nil && then.isEmpty
        // Rec.709 display gamma 2.4: a gain in light is a gain in code values.
        let light=SIMD3(exp2(g.temperature*0.5),exp2(-g.tint*0.4),exp2(-g.temperature*0.5))*exp2(g.exposure)
        self.light=light
        gains=g.profile==nil ? SIMD3(pow(light.x,1/2.4),pow(light.y,1/2.4),pow(light.z,1/2.4)):SIMD3(repeating:1)
        lift=g.lift.rgb*0.25
        let e=g.gamma.rgb
        power=SIMD3(exp2(-e.x),exp2(-e.y),exp2(-e.z))
        top=SIMD3(repeating:1)+g.gain.rgb*0.5
        master=Curve(g.master);red=Curve(g.red);green=Curve(g.green);blue=Curve(g.blue);hues=HueCurves.Table(g.hues)
        lut=g.lut.flatMap{try? Luts.shared.load($0)}
        entry=g.inputLut.flatMap{try? Luts.shared.load($0)}
    }
    private func smooth(_ a:Double,_ b:Double,_ v:Double)->Double {
        let t=min(1,max(0,(v-a)/(b-a)));return t*t*(3-2*t)
    }
    // Undoes the system's change into HLG.
    func recorded(_ input:SIMD3<Double>)->SIMD3<Double> {
        guard converted else {return input}
        return Light.each(Light.toNarrow*Light.each(input,Light.light)){(max(0,$0)/Light.paper).squareRoot()}
    }
    func callAsFunction(_ input:SIMD3<Double>)->SIMD3<Double> {
        if g.inputLut != nil {
            // The table gives an ordinary picture, so in an HDR film its white is ordinary white.
            let raw=recorded(input),v=entry.map{simd_clamp($0(simd_clamp(raw,SIMD3(repeating:0),SIMD3(repeating:1))),SIMD3(repeating:0),SIMD3(repeating:1))} ?? raw
            if route == .plain {return correct(v)}
            let h=Light.each(Light.toWide*Light.each(v){$0*$0*Light.paper},Light.hlg)
            return bare ? h:Route.white.apply(h,open:loose,correct)
        }
        guard let p=g.profile else {return route == .plain ? correct(input):route.apply(input,open:loose,correct)}
        // Exposure and white balance of a log recording work on its light, so highlights come back.
        let wide=p.toWide*Light.each(recorded(input),p.decode)
        if route == .plain {return correct(Light.each((Light.toNarrow*wide)*light,Light.screen))}
        let lit=Light.toWide*((Light.toNarrow*wide)*light),h=Light.each(simd_max(lit,SIMD3(repeating:0)),Light.glow)
        return bare ? h:Route.scene.apply(h,open:loose,correct)
    }
    private func correct(_ input:SIMD3<Double>)->SIMD3<Double> {
        let c=develop(fold.contains(.into) ? Fold.open(input):input)
        if fold.contains(.out) {return loose ? c:Fold.close(c)}
        let plain=simd_clamp(c,SIMD3(repeating:0),SIMD3(repeating:1))
        guard let dye,let next=after.first else {return plain}
        // The style gets what the correction made too bright as well, so it can bring a sky back.
        var s=next.develop(c)
        if dye.grey {s=SIMD3(repeating:simd_dot(simd_max(s,SIMD3(repeating:0)),Grader.luma))}
        s=simd_clamp(s,SIMD3(repeating:0),SIMD3(repeating:1))
        return plain*(1-dye.strength)+s*dye.strength
    }
    private func develop(_ input:SIMD3<Double>)->SIMD3<Double> {
        var c=input*gains
        if g.contrast != 0 {c=(c-0.435)*exp2(g.contrast)+0.435}
        if g.shadows != 0 || g.highlights != 0 {
            let y=simd_dot(c,Grader.luma)
            if y>0.0001 {
                let u=min(1,y)
                let d=g.shadows*0.9*u*pow(1-u,4)+g.highlights*0.25*smooth(0.4,1,y)
                c*=max(0,y+d)/y
            }
        }
        c=c*top+lift*(1-c)
        if !loose {c=simd_max(c,SIMD3(repeating:0))}
        if power != SIMD3(repeating:1),loose {func odd(_ v:Double,_ p:Double)->Double {v<0 ? -pow(-v,p):pow(v,p)};c=SIMD3(odd(c.x,power.x),odd(c.y,power.y),odd(c.z,power.z))}
        else if power != SIMD3(repeating:1) {c=SIMD3(pow(c.x,power.x),pow(c.y,power.y),pow(c.z,power.z))}
        if g.saturation != 0 {
            let y=simd_dot(c,Grader.luma)
            c=SIMD3(repeating:y)+(c-y)*(1+g.saturation)
        }
        if !g.bands.isEmpty {c=Bands.apply(g.bands,c);if !loose {c=simd_max(c,SIMD3(repeating:0))}}
        if let hues {c=hues(c);if !loose {c=simd_max(c,SIMD3(repeating:0))}}
        c=loose ? SIMD3(red.open(master.open(c.x)),green.open(master.open(c.y)),blue.open(master.open(c.z))):SIMD3(red(master(c.x)),green(master(c.y)),blue(master(c.z)))
        for t in chain {c=t.develop(c)}
        if let t=team.first {c=t.develop(c)}
        if let lut {c=c*(1-g.lutAmount)+lut(c)*g.lutAmount}
        return c
    }
    static let size=64
    // Between the steps of the newer order a picture keeps what is brighter than white, so a place can still bring a burnt sky back.
    // A cube takes only 0...1, so the ordinary picture is squeezed a little. White lies exactly on a knot of the cube.
    struct Fold:OptionSet,Hashable {
        let rawValue:Int
        static let into=Fold(rawValue:1),out=Fold(rawValue:2),free=Fold(rawValue:4),both:Fold=[.into,.out]
        static let white=54.0/63,room=1.5
        static func close(_ c:SIMD3<Double>)->SIMD3<Double> {Light.each(c){v in v<=1 ? max(0,v)*white:white+(1-white)*min(1,(v-1)/room)}}
        static func open(_ c:SIMD3<Double>)->SIMD3<Double> {Light.each(c){v in v<=white ? v/white:1+(v-white)/(1-white)*room}}
    }
    func cube()->Data {loose ? Grader.cube{self(Open.out($0))}:Grader.cube(callAsFunction)}
    static func cube(_ f:(SIMD3<Double>)->SIMD3<Double>)->Data {
        let n=size
        var data=[Float](repeating:1,count:n*n*n*4)
        data.withUnsafeMutableBufferPointer {p in
            let base=UncheckedPointer(p.baseAddress!)
            DispatchQueue.concurrentPerform(iterations:n){b in
                var i=b*n*n*4
                for g in 0..<n {for r in 0..<n {
                    let v=f(SIMD3(Double(r),Double(g),Double(b))/Double(n-1))
                    base.p[i]=Float(v.x);base.p[i+1]=Float(v.y);base.p[i+2]=Float(v.z);i+=4
                }}
            }
        }
        return data.withUnsafeBufferPointer{Data(buffer:$0)}
    }
}
private struct UncheckedPointer:@unchecked Sendable {let p:UnsafeMutablePointer<Float>;init(_ p:UnsafeMutablePointer<Float>){self.p=p}}
// Shared by the interface and the render thread. Grades change without rebuilding the montage.
final class GradeTable:@unchecked Sendable {
    enum Compare:Int {case graded,original,split}
    private let lock=NSLock()
    private var tints:[UUID:[(part:Double,grade:Grade)]]=[:]
    private var evens:[UUID:Even.Track]=[:]
    // Brightness of a clip evened out, by the moment of its recording.
    func even(_ id:UUID)->Even.Track? {lock.lock();defer{lock.unlock()};return evens[id]}
    private var styles:[UUID:Worn]=[:]
    private var teams:[UUID:Grade]=[:]
    private var frames:[UUID:Framing]=[:]
    private var ends:[UUID:Framing]=[:]
    private var steadies:[UUID:Steady]=[:]
    private var glides:[UUID:Glide]=[:]
    var reel:Reel?
    func glide(_ id:UUID)->Glide? {lock.lock();defer{lock.unlock()};return glides[id]}
    func follow(_ id:UUID)->Follow? {lock.lock();defer{lock.unlock()};return trails[id]}
    private var rushes:[UUID:Rush]=[:]
    private var texts:[ShownTitle]=[]
    private struct Key:Hashable {
        let grade:Grade,route:Route,converted:Bool;var dye:Dye?,fold:Grader.Fold = [],tone:Tone?,team:Grade?,then:[Grade] = []
        // Leaves the picture as it is.
        var idle:Bool {plain && tone==nil && (fold.isEmpty || fold == .both || fold.contains(.free))}
        // Changes no colour, though it may fold the picture.
        var plain:Bool {grade==Grade() && dye==nil && team==nil && then.isEmpty}
    }
    private var faces:[UUID:Clip]=[:]
    // A clip with a place found in every frame.
    func face(_ id:UUID)->Clip? {lock.lock();defer{lock.unlock()};return faces[id]}
    // One place shown apart from the rest: the rest goes grey and dark, or the place alone in white. Never set for an export.
    struct Spotlight:Equatable {let clip:UUID;let place:Int;var plain=false}
    private var lamp:Spotlight?
    var spotlight:Spotlight? {
        get {lock.lock();defer{lock.unlock()};return lamp}
        set {lock.lock();lamp=newValue;lock.unlock()}
    }
    // Colours of the picture around a point of a clip, as a place sees them. Read once, with the next drawn frame.
    struct Pipette {let clip:UUID;let x:Double;let y:Double;var light:(([SIMD3<Double>])->Void)?=nil;let done:([SIMD3<Double>])->Void}
    private var drop:Pipette?
    func ask(_ p:Pipette?) {lock.lock();drop=p;lock.unlock()}
    func asked(_ id:UUID)->Pipette? {lock.lock();defer{lock.unlock()};guard let d=drop,d.clip==id else {return nil};drop=nil;return d}
    private var cubes:[Key:Data]=[:]
    private var sheets:[Key:CIImage]=[:]
    private var order:[Key]=[]
    private var warming=Set<Key>()
    private var belts:[ShownBars]=[]
    private var trails:[UUID:Follow]=[:]
    private var ways:[UUID:[UUID:Follow]]=[:]    // tracks of single shapes, by clip
    private var spots:[UUID:Placing]=[:]
    private var plans:[UUID:TrickPlan]=[:]
    private var groups:[UUID:Clip]=[:]
    private var starts:[(Double,Show)]=[]
    // The group that begins in a moment, so its first photos can be read in time.
    func coming(_ t:Double)->Show? {lock.lock();defer{lock.unlock()};return starts.first{$0.0>t && $0.0<t+0.8}?.1}
    // Photos shown together, and the moment of the recording. t: seconds from the start of the clip.
    func show(_ id:UUID,_ t:Double)->(Show,Double)? {lock.lock();let c=groups[id];lock.unlock();return c.flatMap{c in c.show.map{($0,c.constant ? c.start+c.speed*t:c.source(at:min(c.length,max(0,t))))}}}
    private var changes=0
    var revision:Int {lock.lock();defer{lock.unlock()};return changes}
    // t: seconds from the start of the clip.
    func tricks(_ id:UUID,_ t:Double)->[TrickNow] {lock.lock();let p=plain==id ? nil:plans[id];lock.unlock();return p?.now(t) ?? []}
    // A clip shown as recorded while a tool works on its picture.
    private var plain:UUID?
    var flat:UUID? {
        get {lock.lock();defer{lock.unlock()};return plain}
        set {lock.lock();plain=newValue;lock.unlock()}
    }
    func spot(_ id:UUID)->Placing? {lock.lock();defer{lock.unlock()};return plain==id ? nil:spots[id]}
    var hdr=false
    var stretched:Bool {lock.lock();defer{lock.unlock()};return tints.values.contains{$0[0].grade.log}}
    private var mode=Compare.graded
    var compare:Compare {
        get {lock.lock();defer{lock.unlock()};return mode}
        set {lock.lock();mode=newValue;lock.unlock()}
    }
    func set(_ project:Project) {
        let glides=Dictionary((project.clips.map{($0,project.beyond($0))}+project.layers.filter{$0.kind == .video}.map{($0.clip,(0,0))}).compactMap{c,b in GyroShelf.shared.glide(c,beyond:b).map{(c.id,$0)}},uniquingKeysWith:{a,_ in a})
        let evens=Dictionary((project.clips+project.layers.filter{$0.kind == .video}.map{$0.clip}).compactMap{c in PrepShelf.shared.even(c).map{(c.id,$0)}},uniquingKeysWith:{a,_ in a})
        let hazy=(project.clips+project.layers.map{$0.clip}).contains{$0.grades.contains{$0.hazy}}
        if (project.clips+project.layers.map{$0.clip}).contains(where:{$0.quieted}) {DispatchQueue.global(qos:.userInitiated).async{Quiet.warm()}}
        if (project.clips+project.layers.map{$0.clip}).contains(where:{$0.grade.exact==true}) {DispatchQueue.global(qos:.userInitiated).async{Open.warm()}}
        if hazy || !evens.isEmpty {DispatchQueue.global(qos:.userInitiated).async{if hazy {Clearing.warm()};if !evens.isEmpty {Lamp.warm()}}}
        lock.lock();defer{lock.unlock()}
        changes&+=1
        plans=Dictionary((project.clips+project.layers.filter{$0.kind == .video}.map{$0.clip}).compactMap{c in TrickPlan(c).map{(c.id,$0)}},uniquingKeysWith:{a,_ in a})
        self.glides=glides
        var at=0.0;starts=project.clips.compactMap{c in defer{at+=c.length};return c.show.map{(at,$0)}}
        groups=Dictionary((project.clips+project.layers.filter{$0.kind == .video}.map{$0.clip}).filter{$0.show != nil}.map{($0.id,$0)},uniquingKeysWith:{a,_ in a})
        tints=Dictionary((project.clips+project.layers.map{$0.clip}).map{($0.id,$0.stops.map{($0.part,$0.grade.seen)})},uniquingKeysWith:{a,_ in a})
        self.evens=evens
        faces=Dictionary((project.clips+project.layers.map{$0.clip}).filter{$0.seeksPerson || !$0.quests.isEmpty}.map{($0.id,$0)},uniquingKeysWith:{a,_ in a})
        teams=Dictionary(project.painted.compactMap{c in project.shared(c).map{(c.id,$0)}},uniquingKeysWith:{a,_ in a})
        styles=Dictionary((project.clips+project.layers.map{$0.clip}).filter{$0.grade.works(.look)}.compactMap{c in c.worn.map{(c.id,$0)}},uniquingKeysWith:{a,_ in a})
        frames=Dictionary(project.clips.map{($0.id,$0.framing(project.format))}+project.layers.map{($0.clip.id,$0.clip.framing(Slot(format:project.format,pane:$0.pane)))},uniquingKeysWith:{a,_ in a})
        spots=Dictionary(project.clips.compactMap{c in c.spots[project.format.rawValue].map{(c.id,$0)}}+project.layers.compactMap{l in l.clip.spots[Slot(format:project.format,pane:l.pane).key].map{(l.clip.id,$0)}},uniquingKeysWith:{a,_ in a})
        ends=Dictionary(project.clips.compactMap{c in c.ends[project.format.rawValue].map{(c.id,$0)}}+project.layers.compactMap{l in l.clip.ends[Slot(format:project.format,pane:l.pane).key].map{(l.clip.id,$0)}},uniquingKeysWith:{a,_ in a})
        steadies=Dictionary((project.clips+project.layers.filter{$0.kind == .video}.map{$0.clip}).compactMap{c in PrepShelf.shared.steady(c).map{(c.id,$0)}},uniquingKeysWith:{a,_ in a})
        rushes=Dictionary((project.clips+project.layers.map{$0.clip}).filter{$0.rush>0 || $0.rushEnd>0}.map{($0.id,Rush($0))},uniquingKeysWith:{a,_ in a})
        trails=Dictionary((project.clips+project.layers.map{$0.clip}).compactMap{c in Follow(c).map{(c.id,$0)}},uniquingKeysWith:{a,_ in a})
        ways=Dictionary((project.clips+project.layers.map{$0.clip}).compactMap{c in c.trails.map{t in (c.id,Dictionary(t.compactMap{w in Follow(c,w.trail).map{(w.id,$0)}},uniquingKeysWith:{a,_ in a}))}},uniquingKeysWith:{a,_ in a})
        let veils=project.bars.compactMap{project.veil($0)};belts=veils
        texts=project.titles.compactMap{t in project.shown(t).map{s in ShownTitle(from:s.from,to:s.to,title:t,clear:veils.filter{$0.from<s.to-0.001 && $0.to>s.from+0.001}.map{$0.share}.max() ?? 0)}}
    }
    func bars(_ t:Double)->[ShownBars] {lock.lock();defer{lock.unlock()};return belts.filter{t>=$0.from-0.001 && t<$0.to}}
    func titles(_ t:Double)->[ShownTitle] {lock.lock();defer{lock.unlock()};return texts.filter{t>=$0.from-0.001 && t<$0.to-0.001}}
    // Movement that takes the shaking out, for the recorded picture.
    func steady(_ id:UUID,_ part:Double,_ size:CGSize)->CGAffineTransform? {
        lock.lock();let s=steadies[id];lock.unlock()
        return s?.warp(part,size)
    }
    func rush(_ id:UUID,_ part:Double,warp:CGAffineTransform?=nil,_ picture:CGSize = .zero)->Rush.Spot? {
        lock.lock();let r=rushes[id],f=trails[id];lock.unlock()
        guard let r,let s=r.now(part) else {return nil}
        guard let f,f.rush else {return s}
        let d=f.shift(part);var p=CGPoint(x:s.x+d.x,y:s.y+d.y)
        if let warp {let q=CGPoint(x:p.x*picture.width,y:p.y*picture.height).applying(warp);p=CGPoint(x:q.x/picture.width,y:q.y/picture.height)}
        return Rush.Spot(strength:s.strength,x:p.x,y:p.y)
    }
    // Framing at a moment. A frame that goes with an object keeps it as near the middle as the picture allows.
    func framing(_ id:UUID,_ part:Double,_ picture:CGSize,_ frame:CGSize,warp:CGAffineTransform?=nil,spot:CGPoint?=nil)->Framing {
        lock.lock();let a=frames[id] ?? Framing(),b=ends[id],f=trails[id];lock.unlock()
        let v=b.map{Framing.mix(a,$0,part)} ?? a
        guard let f,f.frame else {return v}
        var p=f.aim(part)
        // The steadied picture has the object in another place.
        if let spot {p=spot} else if let warp {let q=CGPoint(x:p.x*picture.width,y:p.y*picture.height).applying(warp);p=CGPoint(x:q.x/picture.width,y:q.y/picture.height)}
        return v.centred(p,picture,frame)
    }
    // Noise to be taken out at a part of the clip's time.
    func quiet(_ id:UUID,_ part:Double)->Quiet.Power {
        lock.lock();let stops=tints[id] ?? [];lock.unlock()
        guard stops.contains(where:{$0.grade.noisy}) else {return Quiet.Power()}
        let at=min(1,max(0,part)),k=max(0,min(stops.count-2,stops.lastIndex{$0.part<=at} ?? 0)),a=stops[k],b=stops[min(stops.count-1,k+1)]
        let t=b.part>a.part ? min(1,max(0,(at-a.part)/(b.part-a.part))):0
        return Quiet.Power(light:a.grade.quiet+(b.grade.quiet-a.grade.quiet)*t,colour:a.grade.quietColour+(b.grade.quietColour-a.grade.quietColour)*t)
    }
    // Two cubes and how far the picture is from the first to the second. One cube when colour stands still.
    struct Paint {
        let first:Data?,second:Data?,part:Double
        var sheets:(CIImage?,CIImage?) = (nil,nil)      // the same cubes for exact brightness
        var empty:Bool {first==nil && second==nil}
    }
    func first(_ id:UUID)->Grade {lock.lock();defer{lock.unlock()};return tints[id]?[0].grade ?? Grade()}
    func exact(_ id:UUID)->Bool {first(id).exact==true}
    // Colours of a clip's picture as its places see them.
    func eyes(_ id:UUID,_ source:Step.Picture.Source,_ all:[SIMD3<Double>])->[SIMD3<Double>] {
        let from=first(id);var g=Grade();g.profile=from.profile;g.inputLut=from.inputLut
        let route:Route=hdr ? (source == .hdr ? .hlg:.white):.plain,view=hdr && g.log ? (g.profile != nil ? .scene:.white):route,grader=Grader(g,route,converted:hdr && source == .sdr && g.log)
        return all.map{view.seen(g.log ? grader($0):$0)}
    }
    // A place that changes something, with a cube for every colour it looks for.
    struct Place {let mask:Mask;let paint:Paint;let tones:[Data?]}
    enum Act {case paint(Paint,last:Bool),clean,place(Place)}
    struct Look {
        var base=Paint(first:nil,second:nil,part:0)     // what comes before the places
        // Haze and jumps of brightness are taken out between the white balance and the rest, on a picture with head already on it.
        var clean=false,haze=0.0,head=Paint(first:nil,second:nil,part:0)
        var early=false                                 // the places of an older project come before all this
        var masks:[Place]=[]
        var whole=Paint(first:nil,second:nil,part:0)
        var wide=false                                  // between base and whole the picture is folded
        var shown:Place?,plain=false                    // the place under the spotlight
        var acts:[Act]=[],exact=false                   // the row put in another order, or counted exactly. Then it stands in place of all the above
        var sky:Sky?                                    // another sky, over the finished colours
        var free=false                                  // made with something new since format 23
        var polish=Polish(Grade())
        var effects=Effects()
        var empty:Bool {acts.allSatisfy{if case .paint(let p,_)=$0 {return p.empty};return false} && !clean && base.empty && masks.isEmpty && whole.empty && polish.empty && effects.empty && shown==nil && sky==nil}
    }
    // It takes the LUT, the style and the correction of the group, but not that of the clip.
    struct Sky {let new:NewSky;let paint:Paint}
    // A change of colour is drawn between this many exact looks. Between two of them the error is below one level of 8 bits.
    static let steps=8
    // Places that change something and the whole picture, at a part of the clip's time. Moving a place makes no new cube.
    func look(_ id:UUID,_ part:Double=0,_ source:Step.Picture.Source = .sdr)->Look {
        lock.lock();let stops=tints[id] ?? [(0,Grade())],follow=trails[id],paths=ways[id],worn=styles[id],lamp=lamp,evened=evens[id] != nil,team=teams[id],sky=faces[id]?.newSky;lock.unlock()
        // The style lies over all the places, once.
        let last0=stops.count-1,at=min(1,max(0,part)),leg=max(0,min(last0-1,stops.lastIndex{$0.part<=at} ?? 0)),next=min(last0,leg+1)
        let dye=worn?.dye,from=stops[leg].grade,to=stops[next].grade,late=from.late
        let route:Route=hdr ? (source == .hdr ? .hlg:.white):.plain,converted=hdr && source == .sdr
        let split=late ? stops.contains{$0.grade.masks.contains{$0.grade != Grade()}}:from.log && !from.masks.isEmpty
        let after:Route=hdr && from.log ? (from.profile != nil ? .scene:.white):route,wide=late && split && !hdr
        // Haze and evening need the white balance to be on the picture already, so it goes into a cube of its own.
        let clean=evened || stops.contains{$0.grade.haze>0},early = !late && !from.masks.isEmpty,folded=(wide || clean) && !hdr
        func key(_ g:Grade,_ dye:Dye? = nil,_ fold:Grader.Fold = [],_ folds:Bool,_ team:Grade? = nil)->Key {Key(grade:g.plain,route:g.log ? route:after,converted:converted && g.log,dye:dye,fold:folds ? fold:[],team:team)}
        func rest(_ g:Grade)->Grade {clean ? g.tail:g}
        func head(_ g:Grade)->Key {key(early ? (g.profile != nil ? Grade():g.balance):g.head,nil,.out,folded)}
        func first(_ g:Grade)->Key {late ? key(rest(g).body,nil,clean ? .both:.out,wide):key(g.opening,nil,.out,false)}
        func last(_ g:Grade)->Key {split ? key(late ? g.coat:rest(g.closing),dye,.into,folded,team):key(rest(g),dye,.into,folded,team)}
        func spot(_ m:Mask)->Key {key(m.grade,nil,.both,wide)}
        // A place looks for colours in the picture before any correction. A log recording is an ordinary picture by then.
        var input=Grade();input.profile=from.profile;input.inputLut=from.inputLut
        func tones(_ m:Mask)->[Data?] {m.areas.map{a in a.tone.flatMap{t in cube(Key(grade:input,route:input.log ? route:after,converted:converted && input.log,tone:t))}}}
        func moved(_ m:Mask)->Mask {
            guard follow != nil || paths != nil else {return m}
            var n=m;n.areas=m.areas.map{a in (a.follow==true ? follow:a.track.flatMap{paths?[$0]}).map{Follow.on(a,$0.shift(part))} ?? a};return n
        }
        let n=Double(GradeTable.steps),x=(leg==next ? 0:min(1,max(0,(at-stops[leg].part)/max(1e-9,stops[next].part-stops[leg].part))))*n,i=min(n-1,x.rounded(.down)),f=x-i,still=from==to
        let now=still ? from:Grade.mix(from,to,x/n),a=still ? from:Grade.mix(from,to,i/n),b=still ? from:Grade.mix(from,to,(i+1)/n)
        let exact=from.exact==true
        func paint(_ p:Key,_ q:Key)->Paint {
            // Folding alone needs no cube.
            var out = p==q ? Paint(first:p.plain ? nil:cube(p),second:nil,part:0):Paint(first:cube(p),second:cube(q),part:f)
            if exact {out.sheets=(out.first.map{sheet(p,$0)},out.second.map{sheet(q,$0)})}
            return out
        }
        // The next one is made ahead, so playback does not wait for it.
        // The same row in every look of the clip, so the acts of two of them always go in pairs.
        let fresh=from.flow != nil || exact
        func keys(_ g:Grade)->[Key?] {
            var begun=false
            return g.acts(clean:clean).map{act in
                defer {begun=true}
                guard case .paint(let run,let end)=act else {return nil}
                let entry = !begun,fold:Grader.Fold=exact ? (end ? .free:[.free,.out]):(hdr ? []:(entry ? (end ? []:.out):(end ? .into:.both)))
                return Key(grade:run[0].plain,route:entry && g.log ? route:after,converted:entry && converted && g.log,dye:end ? dye:nil,fold:fold,team:end ? team:nil,then:run.dropFirst().filter{$0 != Grade()})
            }
        }
        func ahead(_ c:Grade) {
            if fresh {warm(keys(c).compactMap{$0}+c.masks.map{key($0.grade,nil,exact ? [.free,.out]:.both,exact || !hdr)});return}
            warm((clean ? [head(c)]:[])+(split ? [first(c)]:[])+c.masks.map(spot)+[last(c)])
        }
        if !still,i+2<=n {ahead(Grade.mix(from,to,(i+2)/n))}
        // Past a point another change begins.
        else if next<last0,still ? stops[next].part-at<0.1:true,stops[next+1].grade != to {ahead(Grade.mix(to,stops[next+1].grade,1/n))}
        var out=Look(polish:Polish(worn?.finish(now) ?? now),effects:worn?.effects ?? Effects())
        out.free=from.free || from.charted || sky != nil
        if let sky {
            func over(_ g:Grade)->Key {Key(grade:g.coat,route:hdr ? .white:.plain,converted:false,dye:dye,fold:exact ? .free:[],team:team)}
            out.sky=Sky(new:sky,paint:paint(over(a),over(b)))
        }
        func lit() {
            guard let lamp,lamp.clip==id,now.masks.indices.contains(lamp.place) else {return}
            let m=now.masks[lamp.place];out.shown=Place(mask:moved(m),paint:Paint(first:nil,second:nil,part:0),tones:tones(m));out.plain=lamp.plain
        }
        if fresh {
            let p=keys(a),q=keys(b)
            out.haze=now.haze;out.exact=exact
            out.acts=zip(now.acts(clean:clean).indices,now.acts(clean:clean)).compactMap{n,act in
                switch act {
                case .paint(_,let end):return .paint(paint(p[n]!,q[n]!),last:end)
                case .clean:return .clean
                case .place(let k):
                    func one(_ m:Mask)->Key {key(m.grade,nil,exact ? [.free,.out]:.both,exact || !hdr)}
                    let c=paint(one(a.masks[k]),one(b.masks[k]));return c.empty ? nil:.place(Place(mask:moved(now.masks[k]),paint:c,tones:tones(now.masks[k])))
                }
            }
            lit();return out
        }
        if split {out.base=paint(first(a),first(b))}
        if clean {out.clean=true;out.early=early;out.haze=now.haze;out.head=paint(head(a),head(b))}
        out.masks=now.masks.indices.compactMap{k in
            let p=paint(spot(a.masks[k]),spot(b.masks[k]));return p.empty ? nil:Place(mask:moved(now.masks[k]),paint:p,tones:tones(now.masks[k]))
        }
        out.whole=paint(last(a),last(b));out.wide=folded
        lit();return out
    }
    private func warm(_ all:[Key]) {
        lock.lock()
        let new=all.filter{!$0.idle && cubes[$0]==nil && warming.insert($0).inserted}
        lock.unlock()
        guard !new.isEmpty else {return}
        DispatchQueue.global(qos:.utility).async {
            for g in new {_=self.cube(g);self.lock.lock();self.warming.remove(g);self.lock.unlock()}
        }
    }
    // Enough for every place of a clip whose colour changes in time, and for the clips next to it. A cube takes 4 MB.
    private static let kept=80
    private func sheet(_ k:Key,_ d:Data)->CIImage {
        lock.lock();let known=sheets[k];lock.unlock();if let known {return known}
        let made=Open.sheet(d);lock.lock();sheets[k]=made;lock.unlock();return made
    }
    private func cube(_ grade:Key)->Data? {
        if grade.idle {return nil}
        lock.lock();let known=cubes[grade];lock.unlock()
        if let known {return known}
        let grader=Grader(grade.grade,grade.route,converted:grade.converted,dye:grade.dye,fold:grade.fold,team:grade.team,then:grade.then),fresh:Data
        if let t=grade.tone {
            let log=grade.grade.log,view=grade.route == .plain ? Route.plain:(log ? (grade.grade.profile != nil ? .scene:.white):grade.route)
            fresh=Grader.cube{SIMD3(repeating:t.weight(view.seen(log ? grader($0):$0)))}
        } else {fresh=grader.cube()}
        lock.lock();defer{lock.unlock()}
        if cubes[grade]==nil {order.append(grade)}
        cubes[grade]=fresh
        if order.count>GradeTable.kept {let old=order.removeFirst();cubes[old]=nil;sheets[old]=nil}
        return fresh
    }
}
extension Grade {
    // Only what one cube can hold.
    var plain:Grade {var g=self;g.masks=[];g.order=nil;g.flow=nil;g.exact=nil;g.off=nil;g.clearing=nil;g.cleanLight=nil;g.cleanColour=nil;g.vignette=0;g.vignetteSize=0.5;g.grain=0;g.grainSize=0.3;g.sharp=0;return g}
    // A log recording with masks: first its light, then the masks, then the rest.
    // A table gives an ordinary picture, whose light is corrected with the rest, as in every other clip.
    var log:Bool {profile != nil || inputLut != nil}
    var opening:Grade {var g=Grade();if inputLut != nil {g.inputLut=inputLut;return g};g.profile=profile;g.exposure=exposure;g.temperature=temperature;g.tint=tint;return g}
    // What comes before haze and evened brightness: the recording and its white balance, with a profile its exposure too. Tail is all the rest.
    var balance:Grade {var g=Grade();g.temperature=temperature;g.tint=tint;return g}
    var head:Grade {var g=opening;if profile==nil {g.exposure=0};g.temperature=temperature;g.tint=tint;return g}
    var tail:Grade {var g=self;g.inputLut=nil;if profile != nil {g.profile=nil;g.exposure=0};g.temperature=0;g.tint=0;g.haze=0;return g}
    var closing:Grade {var g=self;g.masks=[];if inputLut != nil {g.inputLut=nil;return g};g.profile=nil;g.exposure=0;g.temperature=0;g.tint=0;g.masks=[];return g}
}
