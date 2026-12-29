import Foundation
import CoreImage
import CoreML

// Tells how near every point is. One picture alone does not say it, so a model is needed, and it is not a part of Zmora.
protocol DepthModel:Sendable {
    // The picture is upright. Larger numbers are nearer, in any scale, row by row from the top.
    func look(_ image:CIImage,_ size:CGSize) throws->(near:[Float],w:Int,h:Int)
}
// Any Core ML model that takes one picture and gives one plane of numbers back.
final class PictureModel:DepthModel,@unchecked Sendable {
    private let model:MLModel,input:String,output:String,w:Int,h:Int,lock = NSLock()
    init(_ compiled:URL,units:MLComputeUnits = .all) throws {
        let c = MLModelConfiguration();c.computeUnits = units;model = try MLModel(contentsOf:compiled,configuration:c)
        let d = model.modelDescription
        guard let i = d.inputDescriptionsByName.first(where:{$0.value.type == .image}),let size = i.value.imageConstraint,let o = d.outputDescriptionsByName.sorted(by:{$0.key<$1.key}).first(where:{$0.value.type == .image || $0.value.type == .multiArray})
        else {throw Failure.message(tr("Ten model AI nie przyjmuje obrazu."))}
        input = i.key;output = o.key;w = size.pixelsWide;h = size.pixelsHigh
    }
    func look(_ image:CIImage,_ size:CGSize) throws->(near:[Float],w:Int,h:Int) {
        lock.lock();defer {lock.unlock()}
        var made:CVPixelBuffer?;CVPixelBufferCreate(nil,w,h,kCVPixelFormatType_32BGRA,[kCVPixelBufferMetalCompatibilityKey:true,kCVPixelBufferIOSurfacePropertiesKey:[:] as CFDictionary] as CFDictionary,&made)
        guard let b = made else {throw Failure.message(tr("Model AI nie policzył obrazu na tym Macu."))}
        // Squeezed to what the model takes. The answer is stretched back.
        Renderer.gpu.render(image.transformed(by:CGAffineTransform(scaleX:Double(w)/size.width,y:Double(h)/size.height)),to:b,bounds:CGRect(x:0,y:0,width:w,height:h),colorSpace:nil)
        let r = try model.prediction(from:MLDictionaryFeatureProvider(dictionary:[input:MLFeatureValue(pixelBuffer:b)])).featureValue(for:output)
        var v:[Float] = [],ow = 0,oh = 0
        if let p = r?.imageBufferValue {
            CVPixelBufferLockBaseAddress(p,.readOnly);defer {CVPixelBufferUnlockBaseAddress(p,.readOnly)}
            ow = CVPixelBufferGetWidth(p);oh = CVPixelBufferGetHeight(p);let row = CVPixelBufferGetBytesPerRow(p);guard let q = CVPixelBufferGetBaseAddress(p) else {throw Failure.message(tr("Model AI zwrócił zły obraz."))}
            v.reserveCapacity(ow*oh)
            switch CVPixelBufferGetPixelFormatType(p) {
            case kCVPixelFormatType_OneComponent8:for y in 0..<oh {for x in 0..<ow {v.append(Float(q.load(fromByteOffset:y*row+x,as:UInt8.self))/255)}}
            case kCVPixelFormatType_OneComponent16Half:for y in 0..<oh {for x in 0..<ow {v.append(PictureModel.half(q.load(fromByteOffset:y*row+x*2,as:UInt16.self)))}}
            case kCVPixelFormatType_OneComponent32Float:for y in 0..<oh {for x in 0..<ow {v.append(q.load(fromByteOffset:y*row+x*4,as:Float.self))}}
            default:throw Failure.message(tr("Model AI zwrócił zły obraz."))
            }
        } else if let a = r?.multiArrayValue,a.shape.count>=2 {
            ow = a.shape.last!.intValue;oh = a.shape[a.shape.count-2].intValue
            guard a.count==ow*oh else {throw Failure.message(tr("Model AI zwrócił zły obraz."))}
            let sx = a.strides.last!.intValue,sy = a.strides[a.strides.count-2].intValue
            for y in 0..<oh {for x in 0..<ow {
                switch a.dataType {
                case .float32:v.append(a.dataPointer.load(fromByteOffset:(y*sy+x*sx)*4,as:Float.self))
                case .double:v.append(Float(a.dataPointer.load(fromByteOffset:(y*sy+x*sx)*8,as:Double.self)))
                case .float16:v.append(PictureModel.half(a.dataPointer.load(fromByteOffset:(y*sy+x*sx)*2,as:UInt16.self)))
                default:v.append(a[y*ow+x].floatValue)
                }
            }}
        }
        guard v.count==ow*oh,!v.isEmpty,v.allSatisfy({$0.isFinite}) else {throw Failure.message(tr("Model AI nie policzył obrazu na tym Macu."))}
        return (v,ow,oh)
    }
    // Swift has no Float16 on Intel.
    static func half(_ b:UInt16)->Float {
        let s = Float(b>>15==1 ? -1:1),e = Int(b>>10 & 31),m = Float(b & 1023)
        if e==0 {return s*m*Float(sign:.plus,exponent:-24,significand:1)};if e==31 {return m==0 ? s * .infinity:.nan}
        return s*(1+m/1024)*Float(sign:.plus,exponent:e-15,significand:1)
    }
}
// Every frame comes from a model in its own scale. Here all are brought to one, 0 far and 1 near, so the picture does not pulse.
struct DepthLine {
    private(set) var last:[Float]?
    private var low:Float = 0,high:Float = 1
    init() {}
    // Goes on from a map found before.
    init(going map:[Float]) {last = map}
    mutating func next(_ raw:[Float])->[Float] {
        let n = raw.count,skip = max(1,n/20000);var s = stride(from:0,to:n,by:skip).map{raw[$0]};s.sort()
        let a = s[s.count/50],b = s[s.count-1-s.count/50],own = 1/max(b-a,1e-6)
        guard let old = last,old.count==n else {let o = raw.map{min(1,max(0,($0-a)*own*0.9+0.05))};last = o;return o}
        // The scale and shift that agree best with the frame before. What moved is left out step by step.
        var k = own*0.9,c = 0.05-a*k,limit:Float = .infinity
        for round in 0..<6 {
            var x = 0.0,y = 0.0,xx = 0.0,xy = 0.0,m = 0.0,off:[Float] = []
            for i in stride(from:0,to:n,by:skip) {
                let e = abs(raw[i]*k+c-old[i]);off.append(e);guard e<=limit,old[i]>0.004,old[i]<0.996 else {continue}
                let p = Double(raw[i]),q = Double(old[i]);x += p;y += q;xx += p*p;xy += p*q;m += 1
            }
            guard m>50 else {break};let d = m*xx-x*x;guard d>1e-9*m*m else {break}
            let nk = Float((m*xy-x*y)/d);guard nk>0 else {break};k = nk;c = Float((y-Double(nk)*x)/m)
            off.sort();limit = max(0.01,off[off.count*(round<2 ? 8:6)/10])
        }
        // A cut or a wholly different view begins its own scale slowly, never in a jump.
        k += (own*0.9-k)*0.01;c += (0.05-a*own*0.9-c)*0.01
        var o = [Float](repeating:0,count:n)
        for i in 0..<n {let v = min(1,max(0,raw[i]*k+c)),d = v-old[i],w = 0.45*max(0,1-abs(d)/0.05);o[i] = v-d*w}
        last = o;return o
    }
}
// The part of a map of distance that a place takes. 1 is the nearest.
struct DepthBand:Codable,Hashable {
    var from = 0.0,to = 0.4,soft = 0.15
    var valid:Bool {[from,to,soft].allSatisfy{(0...1).contains($0)} && from<=to}
    func weight(_ v:Double)->Double {
        let s = 0.01+0.4*soft;func ease(_ t:Double)->Double {let x = min(1,max(0,t));return x*x*(3-2*x)}
        // An end that reaches the limit is open.
        return (from<=0 ? 1:ease(1-(from-v)/s))*(to>=1 ? 1:ease(1-(v-to)/s))
    }
    private static let work = Dots.made("depthBand",["map"],["par"],"","""
     float v = READ(map,g).r;
     float a = clamp(1.0-(par.x-v)/par.z,0.0,1.0), b = clamp(1.0-(v-par.y)/par.z,0.0,1.0);
     a = par.x<=0.0 ? 1.0 : a*a*(3.0-2.0*a);b = par.y>=1.0 ? 1.0 : b*b*(3.0-2.0*b);
     return vec4(a*b,a*b,a*b,1.0);
    """)
    // The same as weight, drawn by Core Image.
    func image(_ map:CIImage,cpu:Bool)->CIImage? {
        (cpu ? DepthBand.work.old:(DepthBand.work.new ?? DepthBand.work.old))?.apply(extent:map.extent,roiCallback:{_,r in r},arguments:[map,CIVector(x:from,y:to,z:0.01+0.4*soft,w:0)])
    }
}
