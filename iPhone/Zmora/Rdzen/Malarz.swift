import Foundation
import CoreML
import CryptoKit

// The model that draws what was never recorded. It is not a part of Zmora: the user fetches it with a button, and then it works without the internet.
struct PaintModel {
    struct Part {let name:String,bytes:Int64;let sha256:String?,git:String?}
    var folder:URL
    var parts = PaintModel.lama,base = PaintModel.source
    static let title = "LaMa",license = "Apache-2.0",author = "advimman/lama, wersja Core ML: Dadm-n/lama-dilated-coreml",page = "https://huggingface.co/Dadm-n/lama-dilated-coreml"
    // One exact version, so nobody can put another file in its place.
    static let source = URL(string:"https://huggingface.co/Dadm-n/lama-dilated-coreml/resolve/51853822134974a99c9a473175228104f6c97767/Resources/LaMa.mlpackage/")!
    static let lama = [Part(name:"Manifest.json",bytes:617,sha256:nil,git:"fd6647a23c221ba1c4d68fd5ef8e977df98cd04d"),
        Part(name:"Data/com.apple.CoreML/model.mlmodel",bytes:1386464,sha256:"f39493f520a05444c3112c491249d855626d0b296b404f0b1a3a49641f527bd3",git:nil),
        Part(name:"Data/com.apple.CoreML/weights/weight.bin",bytes:38472128,sha256:"2b2226b91788047b75794bd990c6eac7200853389d636692799764f40fb93bbd",git:nil)]
    var bytes:Int64 {parts.reduce(0){$0+$1.bytes}}
    private var package:URL {folder.appendingPathComponent("LaMa.mlpackage")}
    private var compiled:URL {folder.appendingPathComponent("LaMa.mlmodelc")}
    var ready:Bool {FileManager.default.fileExists(atPath:compiled.path)}
    var size:Int64 {
        let all = FileManager.default.enumerator(at:folder,includingPropertiesForKeys:[.fileSizeKey])?.allObjects as? [URL] ?? []
        return all.reduce(0){$0+Int64((try? $1.resourceValues(forKeys:[.fileSizeKey]))?.fileSize ?? 0)}
    }
    static func right(_ d:Data,_ p:Part)->Bool {
        func hex<D:Sequence>(_ x:D)->String where D.Element==UInt8 {x.map{String(format:"%02x",$0)}.joined()}
        guard Int64(d.count)==p.bytes else {return false}
        if let s = p.sha256 {return hex(SHA256.hash(data:d))==s}
        if let g = p.git {return hex(Insecure.SHA1.hash(data:Data("blob \(d.count)\0".utf8)+d))==g}
        return false
    }
    static func fetch(_ u:URL,_ tell:@escaping (Int64)->Void) async throws->Data {
        let c = URLSessionConfiguration.ephemeral;c.timeoutIntervalForRequest = 60;c.httpAdditionalHeaders = ["User-Agent":"Mozilla/5.0"]
        let session = URLSession(configuration:c);defer {session.finishTasksAndInvalidate()}
        let (stream,r) = try await session.bytes(from:u)
        guard (r as? HTTPURLResponse)?.statusCode==200 else {throw Failure.message(tr("Serwer z modelem nie odpowiada. Spróbuj później."))}
        var d = Data();d.reserveCapacity(Int(max(0,min(r.expectedContentLength,100_000_000))));var part = [UInt8]();part.reserveCapacity(65536)
        for try await b in stream {
            part.append(b)
            if part.count==65536 {d.append(contentsOf:part);part.removeAll(keepingCapacity:true);tell(Int64(d.count));guard d.count<100_000_000 else {throw Failure.message(tr("Plik modelu jest za duży."))}}
        }
        d.append(contentsOf:part);return d
    }
    func get(_ fetch:(URL,@escaping (Int64)->Void) async throws->Data = PaintModel.fetch,prepare:(URL) async throws->URL = {try await MLModel.compileModel(at:$0)},progress:@escaping (Double)->Void = {_ in}) async throws {
        let files = FileManager.default
        if ready {return}
        try files.createDirectory(at:folder,withIntermediateDirectories:true)
        if let free = ProxyStore.free(folder),free<bytes*3+500_000_000 {throw Failure.message(tr("Za mało miejsca na model AI."))}
        let work = folder.appendingPathComponent("niepelne-"+UUID().uuidString+".mlpackage");defer {try? files.removeItem(at:work)}
        var done:Int64 = 0
        for p in parts {
            let d:Data
            do {let before = done;d = try await fetch(base.appendingPathComponent(p.name)){progress(min(0.97,Double(before+$0)/Double(bytes)))}}
            catch let e as Failure {throw e} catch is CancellationError {throw CancellationError()}
            catch {if Task.isCancelled {throw CancellationError()};throw Failure.message(tr("Nie udało się pobrać modelu. Sprawdź internet i spróbuj ponownie."))}
            try Task.checkCancellation()
            guard PaintModel.right(d,p) else {throw Failure.message(tr("Pobrany model ma złą sumę kontrolną, więc został odrzucony."))}
            let u = work.appendingPathComponent(p.name);try files.createDirectory(at:u.deletingLastPathComponent(),withIntermediateDirectories:true);try d.write(to:u);done += p.bytes
        }
        let made = try await prepare(work);defer {try? files.removeItem(at:made)}
        try Task.checkCancellation()
        if files.fileExists(atPath:compiled.path) {try files.removeItem(at:compiled)}
        try files.moveItem(at:made,to:compiled);progress(1)
    }
    func painter() throws->Painter? {ready ? try LamaPainter(compiled):nil}
}
final class LamaPainter:Painter,@unchecked Sendable {
    let side = 512
    private let model:MLModel,lock = NSLock()
    init(_ u:URL,units:MLComputeUnits = .all) throws {let c = MLModelConfiguration();c.computeUnits = units;model = try MLModel(contentsOf:u,configuration:c)}
    func paint(_ picture:[Float],_ hole:[Float]) async throws->[Float] {try run(picture,hole)}
    private func run(_ picture:[Float],_ hole:[Float]) throws->[Float] {
        lock.lock();defer {lock.unlock()}
        let n = side,a = try MLMultiArray(shape:[1,3,NSNumber(value:n),NSNumber(value:n)],dataType:.float32),b = try MLMultiArray(shape:[1,1,NSNumber(value:n),NSNumber(value:n)],dataType:.float32)
        a.withUnsafeMutableBufferPointer(ofType:Float.self){p,_ in for i in 0..<picture.count {p[i] = picture[i]}};b.withUnsafeMutableBufferPointer(ofType:Float.self){p,_ in for i in 0..<hole.count {p[i] = hole[i]}}
        let out = try model.prediction(from:MLDictionaryFeatureProvider(dictionary:["image":a,"mask":b]))
        guard let name = out.featureNames.first,let r = out.featureValue(for:name)?.multiArrayValue,r.count==3*n*n else {throw Failure.message(tr("Model AI zwrócił zły obraz."))}
        let s = r.strides.map{$0.intValue};var v = [Float](repeating:0,count:3*n*n)
        // Rows may have gaps between them.
        func copy<T:BinaryFloatingPoint>(_ p:UnsafeBufferPointer<T>) {for c in 0..<3 {for y in 0..<n {for x in 0..<n {v[c*n*n+y*n+x] = Float(p[c*s[1]+y*s[2]+x*s[3]])}}}}
        if r.dataType == .float32 {r.withUnsafeBufferPointer(ofType:Float.self){copy($0)}}
        else if r.dataType == .double {r.withUnsafeBufferPointer(ofType:Double.self){copy($0)}}
        else {
            let k = try MLMultiArray(shape:r.shape,dataType:.float32);for i in 0..<r.count {k[i] = r[i]}
            let z = k.strides.map{$0.intValue};k.withUnsafeBufferPointer(ofType:Float.self){p in for c in 0..<3 {for y in 0..<n {for x in 0..<n {v[c*n*n+y*n+x] = p[c*z[1]+y*z[2]+x*z[3]]}}}}
        }
        guard v.allSatisfy({$0.isFinite}) else {throw Failure.message(tr("Model AI nie policzył obrazu na tym Macu."))}
        return v
    }
}
