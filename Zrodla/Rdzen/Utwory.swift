import Foundation
import AVFoundation
import CryptoKit
import UniformTypeIdentifiers

// The user's own songs, shared by all projects. A project gets a copy, so deleting here breaks no film.
// The phone reads and writes the same folder: ordinary m4a files with the tempo in the name.
struct Tunes {
    struct Tune:Identifiable,Equatable {let url:URL,name:String,length:Double,added:Date;var id:URL {url}}
    let folder:URL          // the collection
    let loans:URL           // copies used by projects
    func all() async->[Tune] {
        var out:[Tune] = []
        for u in Tunes.songs(folder) {
            guard let d = try? await AVURLAsset(url:u).load(.duration).seconds,d.isFinite,d>0 else {continue}
            out.append(Tune(url:u,name:Tunes.plain(u),length:d,added:(try? u.resourceValues(forKeys:[.creationDateKey]).creationDate) ?? .distantPast))
        }
        return out.sorted{$0.added==$1.added ? $0.name<$1.name:$0.added>$1.added}
    }
    private static func songs(_ u:URL)->[URL] {((try? FileManager.default.contentsOfDirectory(at:u,includingPropertiesForKeys:[.creationDateKey],options:.skipsHiddenFiles)) ?? []).filter{$0.pathExtension.lowercased()=="m4a"}}
    private static func plain(_ u:URL)->String {u.deletingPathExtension().lastPathComponent.precomposedStringWithCanonicalMapping}
    static func tidy(_ s:String)->String {String(s.replacingOccurrences(of:"[/:\\\\\\n\\r]+",with:" ",options:.regularExpression).trimmingCharacters(in:CharacterSet(charactersIn:". ").union(.whitespaces)).prefix(40)).trimmingCharacters(in:.whitespaces)}
    private func place(_ name:String,_ old:URL? = nil)->URL {
        var k = 1;while true {
            let u = folder.appendingPathComponent(k==1 ? name:"\(name) \(k)").appendingPathExtension("m4a")
            if u==old || !FileManager.default.fileExists(atPath:u.path) {return u};k += 1
        }
    }
    // Written inside the file, so it survives a new name and a journey through iCloud. Songs without it were recorded from another app.
    static let own = "Zmora: wlasna"
    static func free(_ u:URL) async->Bool {
        for i in (try? await AVURLAsset(url:u).load(.metadata)) ?? [] {if let v = try? await i.load(.stringValue),v==own {return true}}
        return false
    }
    // A song recorded from another app is for editing only, until the user decides otherwise.
    static func recorded(_ path:String)->Bool {let n = URL(fileURLWithPath:path).lastPathComponent;return n.contains("-NAGR-") || n.hasPrefix("Nagrana muzyka")}
    // The name for people, without the marks of a copy: "Lato, 120 BPM-NAGR-1A2B3C4D.m4a" is "Lato, 120 BPM".
    static func title(_ path:String)->String {
        if let b = Bank.at(path) {return trName(b.name)}
        return URL(fileURLWithPath:path).deletingPathExtension().lastPathComponent.replacingOccurrences(of:"(-NAGR)?-[0-9A-F]{8}$",with:"",options:.regularExpression)
    }
    @discardableResult func keep(_ from:URL,name given:String,recorded:Bool = false) async throws->URL {
        let f = FileManager.default;try f.createDirectory(at:folder,withIntermediateDirectories:true)
        let asset = AVURLAsset(url:from)
        guard let s = AVAssetExportSession(asset:asset,presetName:AVAssetExportPresetAppleM4A) else {throw Failure.message(tr("Nie udało się zapisać utworu."))}
        if !recorded {let i = AVMutableMetadataItem();i.identifier = .iTunesMetadataUserComment;i.value = Tunes.own as NSString;i.dataType = kCMMetadataBaseDataType_UTF8 as String;s.metadata = [i]}
        let part = f.temporaryDirectory.appendingPathComponent(UUID().uuidString+".m4a");defer {try? f.removeItem(at:part)}
        s.outputURL = part;s.outputFileType = .m4a;await s.export()
        guard s.status == .completed else {throw s.error ?? Failure.message(tr("Nie udało się zapisać utworu."))}
        let n = Tunes.tidy(given),name = n.isEmpty ? tr("Utwór"):n;var to = place(name);try f.moveItem(at:part,to:to)
        // The song is safe already. The tempo joins its name when there is a rhythm.
        if !name.contains(" BPM"),let c = try? await Movie.probeSound(to),let b = try? await Beats.whole(c),b.reason==nil,b.tempo>0 {
            let better = place(name+", \(Int(b.tempo.rounded())) BPM");if (try? f.moveItem(at:to,to:better)) != nil {to = better}
        }
        return to
    }
    func rename(_ t:Tune,_ name:String) throws {
        let n = Tunes.tidy(name);guard !n.isEmpty,n != t.name else {return}
        try FileManager.default.moveItem(at:t.url,to:place(n,t.url))
    }
    // A copy for the open project. The same song lent twice is one file.
    static let pattern = ".+-[0-9A-F]{8}\\.m4a"
    func lend(_ t:Tune) async throws->URL {
        let f = FileManager.default;try f.createDirectory(at:loans,withIntermediateDirectories:true)
        guard let stamp = MediaCache.stamp(t.url.path) else {throw Failure.message(tr("Brakuje pliku ")+t.name+".")}
        let mark = SHA256.hash(data:Data((t.name+"|"+stamp).utf8)).prefix(4).map{String(format:"%02X",$0)}.joined()
        let to = loans.appendingPathComponent(t.name+(await Tunes.free(t.url) ? "":"-NAGR")+"-"+mark+".m4a")
        if !f.fileExists(atPath:to.path) {
            let part = loans.appendingPathComponent("niepelne-"+UUID().uuidString+".m4a");defer {try? f.removeItem(at:part)}
            try f.copyItem(at:t.url,to:part);if !f.fileExists(atPath:to.path) {try f.moveItem(at:part,to:to)}
        }
        return to
    }

    // MARK: the whole collection
    static let parcel = "Zmora muzyka",sounds = "Dźwięki"
    // An ordinary folder with ordinary files, so it can be listened to anywhere. The built-in sounds lie beside the songs. What is there already stays.
    @discardableResult func pack(into parent:URL) throws->(folder:URL,new:Int) {
        let f = FileManager.default,to = parent.lastPathComponent==Tunes.parcel ? parent:parent.appendingPathComponent(Tunes.parcel),extra = to.appendingPathComponent(Tunes.sounds);var new = 0
        try f.createDirectory(at:extra,withIntermediateDirectories:true)
        func put(_ from:URL,_ dir:URL,_ name:String) throws->Bool {
            var k = 1;while true {
                let u = dir.appendingPathComponent(k==1 ? name:"\(name) \(k)").appendingPathExtension("m4a")
                if !f.fileExists(atPath:u.path) {try f.copyItem(at:from,to:u);return true}
                if f.contentsEqual(atPath:u.path,andPath:from.path) {return false}
                k += 1
            }
        }
        for u in Tunes.songs(folder) where try put(u,to,Tunes.plain(u)) {new += 1}
        for s in Bank.all {if let u = Bank.source(s.word),f.fileExists(atPath:u.path) {_ = try put(u,extra,Tunes.tidy(s.name))}}
        return (to,new)
    }
    // Songs from folders and files chosen by the user. Those already here are left out.
    func bring(_ from:[URL],_ told:(Int,Int)->Void = {_,_ in}) async throws->(new:Int,known:Int,bad:Int) {
        let f = FileManager.default;try f.createDirectory(at:folder,withIntermediateDirectories:true)
        var all:[URL] = []
        for u in from {
            guard (try? u.resourceValues(forKeys:[.isDirectoryKey]).isDirectory)==true else {all.append(u);continue}
            // The sounds are built into every Zmora.
            let inside = (f.enumerator(at:u,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)?.allObjects as? [URL]) ?? []
            all += inside.filter{x in UTType(filenameExtension:x.pathExtension)?.conforms(to:.audio)==true && x.deletingLastPathComponent().lastPathComponent.precomposedStringWithCanonicalMapping != Tunes.sounds}
        }
        var out = (new:0,known:0,bad:0),have = await self.all().map{($0.name,$0.length)}
        for (n,u) in all.sorted(by:{$0.lastPathComponent<$1.lastPathComponent}).enumerated() {
            try Task.checkCancellation();told(n+1,all.count)
            let part = f.temporaryDirectory.appendingPathComponent(UUID().uuidString+"."+u.pathExtension);defer {try? f.removeItem(at:part)}
            // A file that is still only in iCloud is fetched here.
            var bad:NSError?,worse:Error?
            NSFileCoordinator().coordinate(readingItemAt:u,error:&bad) {x in do {try f.copyItem(at:x,to:part)} catch {worse = error}}
            let name = Tunes.tidy(Tunes.plain(u))
            guard bad==nil,worse==nil,let long = try? await AVURLAsset(url:part).load(.duration).seconds,long.isFinite,long>0 else {out.bad += 1;continue}
            if have.contains(where:{($0.0==name || $0.0.hasPrefix(name+", ")) && abs($0.1-long)<0.3}) {out.known += 1;continue}
            do {
                // What comes from Zmora stays as it is, also a song recorded from another app, which has no mark.
                let done = u.pathExtension.lowercased()=="m4a",ours = done ? await Tunes.free(part):false
                if done,ours || name.hasPrefix("Nagranie ") || u.deletingLastPathComponent().lastPathComponent.precomposedStringWithCanonicalMapping==Tunes.parcel {try f.copyItem(at:part,to:place(name))} else {try await keep(part,name:name)}
                out.new += 1;have.append((name,long))
            } catch {out.bad += 1}
        }
        return out
    }
}
extension Project {
    // Sounds that come with every Zmora are found again when the project was made on another computer or phone.
    func sounded()->Project {
        var p = self
        for x in Set(layers.map{$0.clip.path}) where !FileManager.default.fileExists(atPath:x) {
            if let s = Bank.at(x),let c = try? s.clip() {p.repath{$0==x ? c.path:$0}}
        }
        return p
    }
    // The film with the music kept only for editing.
    var tuned:Project {var p = self;for i in p.layers.indices {p.layers[i].guide = false};return p}
}
