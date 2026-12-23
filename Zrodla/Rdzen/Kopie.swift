import Foundation

// Dated copies of the montage. Old ones are removed only from this folder and only by exact name pattern.
struct Backups {
    let folder:URL
    var keep = 40
    var spacing = 120.0
    static let format:DateFormatter = {
        let f = DateFormatter();f.locale = Locale(identifier:"en_US_POSIX");f.dateFormat = "yyyyMMdd-HHmmss-SSS";return f
    }()
    func list()->[(url:URL,date:Date)] {
        let files = (try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? []
        return files.compactMap {u in
            guard u.pathExtension=="lumora",let d = Backups.format.date(from:u.deletingPathExtension().lastPathComponent) else {return nil}
            return (u,d)
        }.sorted{$0.date>$1.date}
    }
    @discardableResult func store(_ p:Project,force:Bool = false,now:Date = Date()) throws->Bool {
        guard !p.clips.isEmpty || !p.library.isEmpty || !p.music.isEmpty else {return false}
        let known = list()
        if !force,let last = known.first,now.timeIntervalSince(last.date)<spacing,now>=last.date {return false}
        if let last = known.first,let old = try? Project.open(last.url),old==p.stamped {return false}
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try p.save(folder.appendingPathComponent(Backups.format.string(from:now)+".lumora"))
        for old in list().dropFirst(keep) {try? FileManager.default.removeItem(at:old.url)}
        return true
    }
}
