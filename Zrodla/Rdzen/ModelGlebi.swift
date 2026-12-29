import Foundation
import CoreML
import CoreImage
import Metal

// The model that tells how near everything is. It is not a part of Zmora: the user fetches it with a button, and then it works without the internet.
struct DepthPackage {
    let folder:URL
    var parts = DepthPackage.small,base = DepthPackage.source
    static let title = "Depth Anything V2 Small",license = "Apache-2.0",author = "Lihe Yang i inni, wersja Core ML: Apple",page = "https://huggingface.co/apple/coreml-depth-anything-v2-small"
    // One exact version. The one with full numbers: with halves some graphics cards lose trees and edges and report no error.
    static let source = URL(string:"https://huggingface.co/apple/coreml-depth-anything-v2-small/resolve/cfef6f6f2a70783dedc0bfae40cecbc2052285d3/DepthAnythingV2SmallF32.mlpackage/")!
    static let small = [PaintModel.Part(name:"Manifest.json",bytes:617,sha256:nil,git:"f62c21c822ded6632e98c081b2c99fdf1e6f84f6"),
        PaintModel.Part(name:spec,bytes:366829,sha256:"dfd7fd461ab2544f4951e757a59d878d6af93b5544541ed534329d84e958f0c9",git:nil),
        PaintModel.Part(name:"Data/com.apple.CoreML/weights/weight.bin",bytes:98821504,sha256:"6b02236f9b6c8c4694904f89c0fc84c3b6175cde43f9f918f77948708c36b58d",git:nil)]
    static let spec = "Data/com.apple.CoreML/model.mlmodel"
    var bytes:Int64 {parts.reduce(0){$0+$1.bytes}}
    private var compiled:URL {folder.appendingPathComponent("Glebia.mlmodelc")}
    private var verdict:URL {folder.appendingPathComponent("karta.txt")}
    var ready:Bool {FileManager.default.fileExists(atPath:compiled.path)}
    func get(_ fetch:(URL,@escaping (Int64)->Void) async throws->Data = PaintModel.fetch,prepare:(URL) async throws->URL = {try await MLModel.compileModel(at:$0)},progress:@escaping (Double)->Void = {_ in}) async throws {
        let files = FileManager.default
        if ready {return}
        try files.createDirectory(at:folder,withIntermediateDirectories:true)
        if let free = ProxyStore.free(folder),free<bytes*3+500_000_000 {throw Failure.message(tr("Za mało miejsca na model AI."))}
        let work = folder.appendingPathComponent("niepelne-"+UUID().uuidString+".mlpackage");defer {try? files.removeItem(at:work)}
        var done:Int64 = 0
        for p in parts {
            var d:Data
            do {let before = done;d = try await fetch(base.appendingPathComponent(p.name)){progress(min(0.97,Double(before+$0)/Double(bytes)))}}
            catch let e as Failure {throw e} catch is CancellationError {throw CancellationError()}
            catch {if Task.isCancelled {throw CancellationError()};throw Failure.message(tr("Nie udało się pobrać modelu. Sprawdź internet i spróbuj ponownie."))}
            try Task.checkCancellation()
            guard PaintModel.right(d,p) else {throw Failure.message(tr("Pobrany model ma złą sumę kontrolną, więc został odrzucony."))}
            if p.name==DepthPackage.spec {d = DepthPackage.older(d)}
            let u = work.appendingPathComponent(p.name);try files.createDirectory(at:u.deletingLastPathComponent(),withIntermediateDirectories:true);try d.write(to:u);done += p.bytes
        }
        let made = try await prepare(work);defer {try? files.removeItem(at:made)}
        try Task.checkCancellation()
        try? files.removeItem(at:verdict)
        if files.fileExists(atPath:compiled.path) {try files.removeItem(at:compiled)}
        try files.moveItem(at:made,to:compiled);progress(1)
    }
    // The file is marked for macOS 14, but every step in it is known to macOS 13. Only the mark changes, from version 8 to 7.
    static func older(_ d:Data)->Data {
        guard d.starts(with:[8,8]) else {return d}
        var o = d;o[o.startIndex+1] = 7;let new = Data("CoreML7".utf8),old = Data("CoreML6".utf8);var at = o.startIndex
        while let r = o.range(of:new,in:at..<o.endIndex) {o.replaceSubrange(r,with:old);at = r.upperBound}
        return o
    }
    // Slow for the first time, so never on the main thread. A graphics card that counts wrongly is found here and left out.
    func model(_ open:(URL,MLComputeUnits) throws->DepthModel = {try PictureModel($0,units:$1)}) throws->DepthModel? {
        guard ready else {return nil}
        let key = DepthPackage.machine
        if let s = try? String(contentsOf:verdict,encoding:.utf8) {
            if s==key+"\ndobrze" {return try open(compiled,.all)}
            if s==key+"\nzle" {return try open(compiled,.cpuOnly)}
        }
        let sure = try open(compiled,.cpuOnly);var fast:DepthModel?
        if let m = try? open(compiled,.all),DepthPackage.agree(m,try sure.look(DepthPackage.sample,DepthPackage.sampleSize)) {fast = m}
        try? (key+(fast==nil ? "\nzle":"\ndobrze")).write(to:verdict,atomically:true,encoding:.utf8)
        return fast ?? sure
    }
    // Another system or another card is checked anew.
    private static var machine:String {let v = ProcessInfo.processInfo.operatingSystemVersion;return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion) "+MTLCopyAllDevices().map{$0.name}.sorted().joined(separator:", ")}
    private static func agree(_ m:DepthModel,_ good:(near:[Float],w:Int,h:Int))->Bool {
        guard let r = try? m.look(sample,sampleSize),r.near.count==good.near.count,let a = good.near.min(),let b = good.near.max() else {return false}
        let far = zip(r.near,good.near).map{abs($0-$1)}.max() ?? 0;return far<=0.02*max(b-a,1e-6)
    }
    static let sampleSize = CGSize(width:640,height:480)
    // A drawn place with things near and far: ground, sky, a road, posts and a ball.
    static let sample:CIImage = {
        let w = Int(sampleSize.width),h = Int(sampleSize.height)
        guard let c = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else {return CIImage(color:.gray).cropped(to:CGRect(origin:.zero,size:sampleSize))}
        func fill(_ r:Double,_ g:Double,_ b:Double) {c.setFillColor(red:r,green:g,blue:b,alpha:1)}
        func box(_ x:Double,_ y:Double,_ a:Double,_ b:Double)->CGRect {CGRect(x:x,y:y,width:a,height:b)}
        for y in 0..<h {
            let t:Double = Double(y)/Double(h),u:Double = t-0.54
            if y<260 {fill(0.22+0.3*t,0.3+0.35*t,0.12+0.3*t)} else {fill(0.85-0.6*u,0.88-0.45*u,0.95)}
            c.fill(box(0,Double(y),Double(w),1))
        }
        fill(0.35,0.35,0.37);c.addLines(between:[CGPoint(x:120,y:0),CGPoint(x:520,y:0),CGPoint(x:330,y:260),CGPoint(x:318,y:260)]);c.fillPath()
        for i in 0..<6 {
            let s:Double = pow(0.62,Double(i)),x:Double = 324-290*s,y:Double = 260-230*s
            fill(0.3-0.1*s,0.2,0.12);c.fill(box(x,y,34*s,420*s))
            let left:Double = x-50*s,up:Double = y+300*s
            fill(0.1,0.35-0.1*s,0.12);c.fillEllipse(in:box(left,up,134*s,150*s))
        }
        for i in 0..<24 {
            let k:Double = Double(i),r:Double = 70-k*2.8,left:Double = 470-r-k,up:Double = 110-r+k
            fill(0.45+0.02*k,0.12+0.012*k,0.1);c.fillEllipse(in:box(left,up,2*r,2*r))
        }
        return c.makeImage().map{CIImage(cgImage:$0,options:[.colorSpace:NSNull()])} ?? CIImage(color:.gray).cropped(to:CGRect(origin:.zero,size:sampleSize))
    }()
}
