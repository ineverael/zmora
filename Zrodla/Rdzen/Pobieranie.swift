import Foundation
import CryptoKit

struct PhotoItem:Identifiable,Hashable {
    let id:String
    let name:String
    let date:Date?
    let length:Double
    var live=false      // a photo that also carries a short film
}
protocol PhotoFetch {
    // Writes the original video to an empty file. May use iCloud.
    func fetch(_ id:String,to url:URL,progress:@escaping (Double)->Void) async throws
}
// What the user sees while videos are copied. iCloud may be silent for long, so every sign of movement is remembered.
struct Transfer:Equatable {
    let total:Int
    let started:Date
    private(set) var finished=0
    private(set) var failed=0
    private(set) var current:String?
    private(set) var fraction=0.0      // of the current video, 0 while iCloud says nothing
    private(set) var bytes:Int64=0     // of the current video, already on the disk
    private(set) var moved:Date
    private var closed=Set<String>()
    static let patience=15.0
    init(total:Int,now:Date=Date()) {self.total=total;started=now;moved=now}
    mutating func note(_ id:String,_ state:PhotoCopies.State,now:Date=Date()) {
        guard !closed.contains(id) else {return}
        if case .working(let p)=state {
            if current != id {current=id;fraction=0;bytes=0;moved=now}
            if p>fraction {fraction=min(1,p);moved=now}
            return
        }
        closed.insert(id);moved=now;current=nil;fraction=0;bytes=0
        if case .done=state {finished+=1} else {failed+=1}
    }
    mutating func wrote(_ id:String,_ n:Int64,now:Date=Date()) {
        guard id==current,n>bytes else {return}
        bytes=n;moved=now
    }
    var over:Bool {finished+failed>=total}
    var overall:Double {total==0 ? 1:min(1,(Double(finished+failed)+fraction)/Double(total))}
    // No percentage yet: show turning, not a bar that stands still.
    var unknown:Bool {!over && fraction==0}
    func waiting(_ now:Date=Date())->Int? {let s=now.timeIntervalSince(moved);return !over && s>=Transfer.patience ? Int(s):nil}
    static func time(_ s:Double)->String {let v=Int(max(0,s));return String(format:"%d:%02d",v/60,v%60)}
    func line(_ now:Date=Date())->String {
        if over {return tr("Skopiowano \(finished) z \(total)")+(failed>0 ? tr(", nieudane: \(failed)"):"")}
        var t=tr("Plik \(min(total,finished+failed+1)) z \(total)")
        if fraction>0 {t+="  •  \(Int(fraction*100))%"}
        if bytes>0 {t+=String(format:tr("  •  zapisano %.0f MB"),Double(bytes)/1_000_000)}
        return t+tr("  •  trwa ")+Transfer.time(now.timeIntervalSince(started))
    }
}
// Copies chosen videos into a separate folder. The photo library is only read.
struct PhotoCopies {
    let folder:URL
    enum State:Equatable {case working(Double),done(URL),failed(String)}
    func target(_ item:PhotoItem)->URL {
        let u = URL(fileURLWithPath:item.name.replacingOccurrences(of:"/",with:"-"))
        let tag = SHA256.hash(data:Data(item.id.utf8)).prefix(4).map{String(format:"%02x",$0)}.joined()
        let base = u.deletingPathExtension().lastPathComponent,ext = u.pathExtension.isEmpty ? "mov" : u.pathExtension
        return folder.appendingPathComponent((base.isEmpty || base.hasPrefix(".") ? "film" : base)+"-"+tag+"."+ext)
    }
    // Finished files are kept, so running again continues after a break. One failure does not stop the rest.
    func copy(_ items:[PhotoItem],_ source:PhotoFetch,report:@escaping (String,State)->Void) async->[URL] {
        var ready:[URL] = []
        for item in items {
            if Task.isCancelled {break}
            let url = target(item),files = FileManager.default
            if files.fileExists(atPath:url.path) {ready.append(url);report(item.id,.done(url));continue}
            let partial = folder.appendingPathComponent("niepelne-"+UUID().uuidString)
            defer {try? files.removeItem(at:partial)}
            do {
                try files.createDirectory(at:folder,withIntermediateDirectories:true)
                guard files.createFile(atPath:partial.path,contents:nil) else {throw Failure.message(tr("Nie można zapisać w folderze kopii."))}
                report(item.id,.working(0))
                try await source.fetch(item.id,to:partial){report(item.id,.working($0))}
                try Task.checkCancellation()
                guard let n = try files.attributesOfItem(atPath:partial.path)[.size] as? Int64,n>0 else {throw Failure.message(tr("Pobrano pusty plik."))}
                try files.moveItem(at:partial,to:url)
                ready.append(url);report(item.id,.done(url))
            } catch {
                report(item.id,.failed(error is CancellationError ? tr("Przerwano. Pobierz ponownie, aby dokończyć.") : error.localizedDescription))
            }
        }
        return ready
    }
}
