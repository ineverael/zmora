import Foundation
import AVFoundation
import UniformTypeIdentifiers

// The user's own songs: recordings from other apps and whatever the user saved, shared by all projects. A project gets a copy, so deleting here breaks no film.
enum Tunes {
    struct Tune:Identifiable {let url:URL,name:String,length:Double,added:Date;var id:URL {url}}
    static let folder = URL.documentsDirectory.appendingPathComponent("Utwory")
    // Short pieces cut out of songs and films. They lie apart, so they do not mix with the songs.
    static let noises = URL.documentsDirectory.appendingPathComponent("Moje dzwieki")
    static func all(_ folder:URL = Tunes.folder) async->[Tune] {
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
    private static func place(_ name:String,_ old:URL? = nil,in folder:URL = Tunes.folder)->URL {
        var k = 1;while true {
            let u = folder.appendingPathComponent(k==1 ? name:"\(name) \(k)").appendingPathExtension("m4a")
            if u==old || !FileManager.default.fileExists(atPath:u.path) {return u};k += 1
        }
    }
    // Written inside the file, so it survives a new name and a journey through iCloud. Songs without it were recorded from another app.
    private static let own = "Zmora: wlasna"
    static func free(_ u:URL) async->Bool {
        for i in (try? await AVURLAsset(url:u).load(.metadata)) ?? [] {if let v = try? await i.load(.stringValue),v==own {return true}}
        return false
    }
    private static var sign:AVMetadataItem {let i = AVMutableMetadataItem();i.identifier = .iTunesMetadataUserComment;i.value = own as NSString;i.dataType = kCMMetadataBaseDataType_UTF8 as String;return i}
    // A part of any file with sound, also of a film. What came from another app stays marked as such.
    static func keep(piece path:String,_ a:Double,_ b:Double,speed:Double = 1,name:String,own mine:Bool) async throws {
        try FileManager.default.createDirectory(at:noises,withIntermediateDirectories:true)
        let bad = Failure.message(tr("Nie udało się zapisać dźwięku.")),m = AVMutableComposition(),film = AVURLAsset(url:URL(fileURLWithPath:path))
        defer {withExtendedLifetime(film) {}}       // a track without its file cannot be read
        guard let from = try await film.loadTracks(withMediaType:.audio).first,let to = m.addMutableTrack(withMediaType:.audio,preferredTrackID:kCMPersistentTrackID_Invalid) else {throw bad}
        let whole = CMTimeRange(start:.zero,duration:time(b-a));try to.insertTimeRange(CMTimeRange(start:time(a),duration:whole.duration),of:from,at:.zero)
        if abs(speed-1)>0.001 {to.scaleTimeRange(whole,toDuration:time((b-a)/speed))}
        guard let s = AVAssetExportSession(asset:m,presetName:AVAssetExportPresetAppleM4A) else {throw bad}
        s.audioTimePitchAlgorithm = .spectral;if mine {s.metadata = [sign]}
        // A cut in the middle of a wave would click.
        let long = (b-a)/speed,soft = min(0.005,long/4),p = AVMutableAudioMixInputParameters(track:to),mix = AVMutableAudioMix()
        p.setVolumeRamp(fromStartVolume:0,toEndVolume:1,timeRange:CMTimeRange(start:.zero,duration:time(soft)));p.setVolumeRamp(fromStartVolume:1,toEndVolume:0,timeRange:CMTimeRange(start:time(long-soft),duration:time(soft)))
        mix.inputParameters = [p];s.audioMix = mix
        let part = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".m4a");defer {try? FileManager.default.removeItem(at:part)}
        try await s.export(to:part,as:.m4a)
        // A name with a number already taken goes on counting: after 6 comes 7.
        var n = tidy(name);if n.isEmpty {n = tr("Dźwięk 1")}
        while FileManager.default.fileExists(atPath:noises.appendingPathComponent(n+".m4a").path),let r = n.range(of:" [0-9]{1,6}$",options:.regularExpression),let k = Int(n[r].dropFirst()) {n.replaceSubrange(r,with:" \(k+1)")}
        try FileManager.default.moveItem(at:part,to:place(n,in:noises))
    }
    // As m4a, because other people's phones do not open what the recorder writes. With a name the song is the user's own, without one it is a recording.
    static func keep(_ from:URL,_ day:Date = .now,name given:String? = nil) async throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        guard let s = AVAssetExportSession(asset:AVURLAsset(url:from),presetName:AVAssetExportPresetAppleM4A) else {throw Failure.message(tr("Nie udało się zapisać utworu."))}
        if given != nil {s.metadata = [sign]}
        let part = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".m4a");defer {try? FileManager.default.removeItem(at:part)}
        try await s.export(to:part,as:.m4a)
        let f = DateFormatter();f.locale = Language.now.dates;f.dateFormat = "d MMM HH-mm"
        let name = given.map(tidy).flatMap{$0.isEmpty ? nil:$0} ?? (given==nil ? tr("Nagranie "):tr("Utwór "))+f.string(from:day),to = place(name);try FileManager.default.moveItem(at:part,to:to)
        // The song is safe already. The tempo joins its name when there is a rhythm.
        if !name.contains(" BPM"),let c = try? await Movie.probeSound(to),let b = try? await Beats.whole(c),b.reason==nil,b.tempo>0 {
            try? FileManager.default.moveItem(at:to,to:place(name+", \(Int(b.tempo.rounded())) BPM"))
        }
    }

    // MARK: the whole collection
    private static let sounds = "Dźwięki",mine = "Moje dźwięki"
    // An ordinary folder with ordinary files, so it can be listened to anywhere. The built-in sounds lie beside the songs.
    static func pack() async throws->URL {
        try await Task.detached(priority:.userInitiated) {
            let f = FileManager.default,to = f.temporaryDirectory.appendingPathComponent("Biblioteka").appendingPathComponent("Zmora muzyka"),extra = to.appendingPathComponent(sounds)
            try? f.removeItem(at:to);try f.createDirectory(at:extra,withIntermediateDirectories:true)
            for u in (try? f.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)) ?? [] where u.pathExtension=="m4a" {try f.copyItem(at:u,to:to.appendingPathComponent(u.lastPathComponent))}
            let cut = (try? f.contentsOfDirectory(at:noises,includingPropertiesForKeys:nil,options:.skipsHiddenFiles))?.filter{$0.pathExtension=="m4a"} ?? []
            if !cut.isEmpty {let t = to.appendingPathComponent(mine);try f.createDirectory(at:t,withIntermediateDirectories:true);for u in cut {try f.copyItem(at:u,to:t.appendingPathComponent(u.lastPathComponent))}}
            for s in Bank.all {if let u = Bank.source(s.word) {try? f.copyItem(at:u,to:extra.appendingPathComponent(tidy(s.name)+".m4a"))}}
            return to
        }.value
    }
    // Songs from folders and files chosen by the user. Those already here are left out.
    static func bring(_ from:[URL],_ told:@escaping @Sendable (Int,Int)->Void) async throws->(new:Int,known:Int,bad:Int) {
        try await Task.detached(priority:.userInitiated) {
            let f = FileManager.default,open = from.filter{$0.startAccessingSecurityScopedResource()};defer {for u in open {u.stopAccessingSecurityScopedResource()}}
            for u in [folder,noises] {try f.createDirectory(at:u,withIntermediateDirectories:true)}
            func song(_ u:URL)->Bool {UTType(filenameExtension:u.pathExtension)?.conforms(to:.audio)==true}
            var all:[URL] = []
            for u in from {
                guard (try? u.resourceValues(forKeys:[.isDirectoryKey]).isDirectory)==true else {all.append(u);continue}
                // The sounds are built into every Zmora.
                for case let x as URL in f.enumerator(at:u,includingPropertiesForKeys:nil,options:.skipsHiddenFiles) ?? .init() where song(x) && x.deletingLastPathComponent().lastPathComponent.precomposedStringWithCanonicalMapping != sounds {all.append(x)}
            }
            var out = (new:0,known:0,bad:0),have = await Tunes.all().map{($0.name.precomposedStringWithCanonicalMapping,$0.length)}
            var had = await Tunes.all(noises).map{($0.name.precomposedStringWithCanonicalMapping,$0.length)}
            for (n,u) in all.sorted(by:{$0.lastPathComponent<$1.lastPathComponent}).enumerated() {
                try Task.checkCancellation();told(n+1,all.count)
                let part = f.temporaryDirectory.appendingPathComponent(UUID().uuidString+"."+u.pathExtension);defer {try? f.removeItem(at:part)}
                // A file that is still only in iCloud is fetched here.
                var bad:NSError?,worse:Error?
                NSFileCoordinator().coordinate(readingItemAt:u,error:&bad) {x in do {try f.copyItem(at:x,to:part)} catch {worse = error}}
                let name = tidy(u.deletingPathExtension().lastPathComponent.precomposedStringWithCanonicalMapping)
                guard bad==nil,worse==nil,let long = try? await AVURLAsset(url:part).load(.duration).seconds,long.isFinite,long>0 else {out.bad += 1;continue}
                if u.deletingLastPathComponent().lastPathComponent.precomposedStringWithCanonicalMapping==mine {
                    if had.contains(where:{$0.0==name && abs($0.1-long)<0.1}) {out.known += 1;continue}
                    do {if u.pathExtension.lowercased()=="m4a" {try f.copyItem(at:part,to:place(name,in:noises))} else {try await keep(piece:part.path,0,long,name:name,own:true)};out.new += 1;had.append((name,long))} catch {out.bad += 1}
                    continue
                }
                if have.contains(where:{($0.0==name || $0.0.hasPrefix(name+", ")) && abs($0.1-long)<0.3}) {out.known += 1;continue}
                do {
                    // What comes from Zmora stays as it is.
                    if u.pathExtension.lowercased()=="m4a",["Nagranie ","Recording "].contains(where:name.hasPrefix) {try f.copyItem(at:part,to:place(name))}
                    else if u.pathExtension.lowercased()=="m4a",await free(part) {try f.copyItem(at:part,to:place(name))}
                    else {try await keep(part,name:name)}
                    out.new += 1;have.append((name,long))
                } catch {out.bad += 1}
            }
            return out
        }.value
    }
    @discardableResult static func rename(_ t:Tune,_ name:String) throws->URL {
        let n = tidy(name);guard !n.isEmpty,n != t.name else {return t.url}
        let to = place(n,t.url,in:t.url.deletingLastPathComponent());try FileManager.default.moveItem(at:t.url,to:to);return to
    }
    static func delete(_ t:Tune) throws {try FileManager.default.removeItem(at:t.url)}
    // A copy for the open project.
    static func lend(_ t:Tune) async throws->URL {
        try FileManager.default.createDirectory(at:Shelf.films,withIntermediateDirectories:true)
        let n = Picked.name(t.url),cut = n.index(n.endIndex,offsetBy:-13)      // before "-XXXXXXXX.m4a"
        let mark = await free(t.url) ? "":"-NAGR"
        let to = Shelf.films.appendingPathComponent(n[..<cut]+mark+n[cut...]);try FileManager.default.copyItem(at:t.url,to:to);return to
    }
}
extension Picked {
    // Music recorded from another app is for editing only, until the user decides otherwise.
    static func recorded(_ path:String)->Bool {raw(path)=="Nagrana muzyka" || path.contains("-NAGR-")}
}
