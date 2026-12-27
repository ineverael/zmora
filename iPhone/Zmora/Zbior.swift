import Foundation
import AVFoundation

// The user's own songs: every recording from another app, shared by all projects. A project gets a copy, so deleting here breaks no film.
enum Tunes {
    struct Tune:Identifiable {let url:URL,name:String,length:Double,added:Date;var id:URL {url}}
    static let folder = URL.documentsDirectory.appendingPathComponent("Utwory")
    static func all() async->[Tune] {
        await Task.detached {
            var out:[Tune] = []
            for u in (try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.creationDateKey],options:.skipsHiddenFiles)) ?? [] where u.pathExtension=="m4a" {
                guard let d = try? await AVURLAsset(url:u).load(.duration).seconds,d.isFinite,d>0 else {continue}
                out.append(Tune(url:u,name:u.deletingPathExtension().lastPathComponent,length:d,added:(try? u.resourceValues(forKeys:[.creationDateKey]).creationDate) ?? .distantPast))
            }
            return out.sorted{$0.added>$1.added}
        }.value
    }
    private static func tidy(_ s:String)->String {String(s.replacingOccurrences(of:"[/:\\\\\\n\\r]+",with:" ",options:.regularExpression).trimmingCharacters(in:CharacterSet(charactersIn:". ").union(.whitespaces)).prefix(40))}
    private static func place(_ name:String,_ old:URL? = nil)->URL {
        var k = 1;while true {
            let u = folder.appendingPathComponent(k==1 ? name:"\(name) \(k)").appendingPathExtension("m4a")
            if u==old || !FileManager.default.fileExists(atPath:u.path) {return u};k += 1
        }
    }
    // As m4a, because other people's phones do not open what the recorder writes.
    static func keep(_ from:URL,_ day:Date = .now) async throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let f = DateFormatter();f.locale = Locale(identifier:"pl_PL");f.dateFormat = "d MMM HH-mm"
        guard let s = AVAssetExportSession(asset:AVURLAsset(url:from),presetName:AVAssetExportPresetAppleM4A) else {throw Failure.message("Nie udało się zapisać utworu.")}
        let part = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".m4a");defer {try? FileManager.default.removeItem(at:part)}
        try await s.export(to:part,as:.m4a)
        let name = "Nagranie "+f.string(from:day),to = place(name);try FileManager.default.moveItem(at:part,to:to)
        // The song is safe already. The tempo joins its name when there is a rhythm.
        if let c = try? await Movie.probeSound(to),let b = try? await Beats.whole(c),b.reason==nil,b.tempo>0 {
            try? FileManager.default.moveItem(at:to,to:place(name+", \(Int(b.tempo.rounded())) BPM"))
        }
    }
    static func rename(_ t:Tune,_ name:String) throws {
        let n = tidy(name);guard !n.isEmpty,n != t.name else {return}
        try FileManager.default.moveItem(at:t.url,to:place(n,t.url))
    }
    static func delete(_ t:Tune) throws {try FileManager.default.removeItem(at:t.url)}
    // A copy for the open project.
    static func lend(_ t:Tune) throws->URL {
        try FileManager.default.createDirectory(at:Shelf.films,withIntermediateDirectories:true)
        let n = Picked.name(t.url),cut = n.index(n.endIndex,offsetBy:-13)      // before "-XXXXXXXX.m4a"
        let to = Shelf.films.appendingPathComponent(n[..<cut]+"-NAGR"+n[cut...]);try FileManager.default.copyItem(at:t.url,to:to);return to
    }
}
extension Picked {
    // Music recorded from another app is for editing only, until the user decides otherwise.
    static func recorded(_ path:String)->Bool {title(path)=="Nagrana muzyka" || path.contains("-NAGR-")}
}
