import SwiftUI
import PhotosUI

// A film from Photos. The file they lend disappears after the call, so it is copied, which takes no more room until one of them changes.
struct Picked:Transferable {
    let url:URL
    static var transferRepresentation:some TransferRepresentation {
        FileRepresentation(importedContentType:.movie) {got in
            try FileManager.default.createDirectory(at:Shelf.films,withIntermediateDirectories:true)
            let to = Shelf.films.appendingPathComponent(name(got.file));try FileManager.default.copyItem(at:got.file,to:to)
            return Picked(url:to)
        }
    }
    // Only plain letters, because the name is later looked for in the bare text of projects.
    static func name(_ u:URL)->String {
        let plain = u.deletingPathExtension().lastPathComponent.replacingOccurrences(of:"-[0-9A-F]{8}$",with:"",options:.regularExpression).replacingOccurrences(of:"ł",with:"l").replacingOccurrences(of:"Ł",with:"L").folding(options:.diacriticInsensitive,locale:nil).replacingOccurrences(of:" ",with:"_").filter{$0.isASCII && ($0.isLetter || $0.isNumber || $0=="_" || $0=="-")}.prefix(40)
        return (plain.isEmpty ? "Film":String(plain))+"-"+UUID().uuidString.prefix(8)+"."+(u.pathExtension.isEmpty ? "mov":u.pathExtension)
    }
    // The name as the user knew it.
    static func title(_ path:String)->String {
        if let b = Bank.at(path) {return trName(b.name)}
        let n = raw(path);return n=="Nagrana muzyka" ? tr("Nagrana muzyka"):n
    }
    static func raw(_ path:String)->String {
        let n = URL(fileURLWithPath:Still.name(URL(fileURLWithPath:path).lastPathComponent)).deletingPathExtension().lastPathComponent
        return (n.range(of:"(-NAGR)?-[0-9A-F]{8}$",options:.regularExpression).map{String(n[..<$0.lowerBound])} ?? n).replacingOccurrences(of:"_",with:" ")
    }
}
extension PhotosPickerItem {
    // Films kept in iCloud are downloaded first, which may take long and can be stopped.
    func film(_ tell:@escaping @Sendable (Double)->Void) async throws->URL {
        final class Held:@unchecked Sendable {
            private let lock = NSLock();private var p:Progress?,watch:NSKeyValueObservation?,stopped = false
            func set(_ n:Progress,_ tell:@escaping @Sendable (Double)->Void) {
                lock.lock();p = n;watch = n.observe(\.fractionCompleted) {q,_ in tell(q.fractionCompleted)};let s = stopped;lock.unlock()
                if s {n.cancel()}
            }
            func stop() {lock.lock();stopped = true;let n = p;lock.unlock();n?.cancel()}
        }
        let held = Held()
        let got:Picked? = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {c in held.set(loadTransferable(type:Picked.self) {c.resume(with:$0)},tell)}
        } onCancel:{held.stop()}
        guard let got else {throw Failure.message(tr("Nie udało się pobrać filmu ze Zdjęć."))}
        if Task.isCancelled {try? FileManager.default.removeItem(at:got.url);throw CancellationError()}
        return got.url
    }
}
