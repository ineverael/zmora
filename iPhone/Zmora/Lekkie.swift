import SwiftUI
import AVFoundation

// Light copies of heavy films, only for the preview. An export always reads the originals.
@MainActor final class Lite:ObservableObject {
    static let shared = Lite()
    nonisolated static let store = ProxyStore(folder:URL.cachesDirectory.appendingPathComponent("Proxy"))
    nonisolated static let kind = ProxyKind(height:720,codec:.h264)
    nonisolated static let limit:Int64 = 4_000_000_000     // for all projects together
    nonisolated static var on:Bool {UserDefaults.standard.object(forKey:"proxy") as? Bool ?? true}
    // What the preview reads instead of the originals.
    nonisolated static func map(_ p:Project)->[String:URL] {on ? store.map(Set((p.clips+p.layers.map{$0.clip}).map{$0.path})):[:]}

    @Published private(set) var part:Double?        // how far the copy being made is
    @Published private(set) var made = 0            // changes when the preview should read something else
    @Published private(set) var note:String?
    @Published private(set) var bytes:Int64 = 0
    private var want:[String] = [],known = Set<String>(),over = Set<String>(),job:Task<Void,Never>?,now:String?,turn = 0,away = false
    private let gate = Gate();private var held = Set<String>()
    private init() {
        NotificationCenter.default.addObserver(forName:ProcessInfo.thermalStateDidChangeNotification,object:nil,queue:.main) {_ in Task {@MainActor in Lite.shared.feel()}}
        feel()
    }
    private func feel() {hold("cieplo",ProcessInfo.processInfo.thermalState.rawValue>=ProcessInfo.ThermalState.serious.rawValue)}
    // While someone needs the whole phone, the work stands still and then goes on from the same place.
    func hold(_ why:String,_ on:Bool) {if on {held.insert(why)} else {held.remove(why)};gate.paused = !held.isEmpty}
    // The films of the open project. Those on the timeline come first.
    func serve(_ p:Project?) {
        let films = p.map{p in ((p.clips+p.layers.filter{$0.kind == .video}.map{$0.clip}).filter{!$0.still}+p.library.filter{!$0.still}).map{$0.path}} ?? []
        var seen = Set<String>();let all = films.filter{seen.insert($0).inserted}
        guard all != want else {return}
        want = all;if p==nil {known = [];over = [];note = nil}
        if let now,!all.contains(now) {stop()}
        run()
    }
    func turn(_ v:Bool) {
        guard v != Lite.on else {return}
        UserDefaults.standard.set(v,forKey:"proxy");known = [];note = nil;made += 1
        if v {run()} else {stop()}
    }
    // Off the screen the phone takes the encoder away.
    func left(_ v:Bool) {guard v != away else {return};away = v;if v {stop()} else {run()}}
    func clear() {
        let was = known;stop();known = was.union(want)      // they are not made again at once
        try? FileManager.default.removeItem(at:Lite.store.folder);note = nil;made += 1;weigh()
    }
    // The light copy of a film, also one that is just being made.
    func copy(_ path:String) async->URL? {
        guard Lite.on else {return nil}
        while job != nil,held.isEmpty,want.contains(path),!over.contains(path),!Task.isCancelled {try? await Task.sleep(for:.milliseconds(200))}
        return Lite.store.find(path)
    }
    func weigh() {bytes = Lite.files().reduce(0){$0+$1.size}}
    private func stop() {if let now {known.remove(now)};turn += 1;job?.cancel();job = nil;now = nil;part = nil}
    private func run() {
        guard job==nil,Lite.on,!away,want.contains(where:{!known.contains($0)}) else {return}
        turn += 1;let mine = turn
        job = Task {[weak self] in
            while let self,turn==mine,let path = want.first(where:{!self.known.contains($0)}) {
                known.insert(path);now = path
                if let need = await Lite.need(path),turn==mine {
                    if Lite.room(need,for:Set(want)) {
                        part = 0
                        do {
                            _ = try await ProxyMaker.make(path,Lite.kind,in:Lite.store,gate:gate) {v in Task {@MainActor in if Lite.shared.turn==mine {Lite.shared.part = max(Lite.shared.part ?? 0,v)}}}
                            if turn==mine {made += 1}
                        } catch {if turn==mine {note = error.localizedDescription}}
                    } else {note = tr("Kopie zajmują już ")+Say.size(Lite.limit)+"."}
                }
                guard turn==mine else {return}
                now = nil;part = nil;over.insert(path)
            }
            guard let self,turn==mine else {return}
            job = nil;weigh()
        }
    }

    // MARK: files
    // How big a copy would be. Nil when the film is light enough, or its copy is there.
    nonisolated private static func need(_ path:String) async->Int64? {
        if let u = store.find(path) {try? FileManager.default.setAttributes([.modificationDate:Date()],ofItemAtPath:u.path);return nil}
        guard let m = try? await Media.read(URL(fileURLWithPath:path)),Lite.heavy(m,path) else {return nil}
        return kind.suited(m.hdr).bytes(m)
    }
    nonisolated static func heavy(_ m:Media,_ path:String)->Bool {
        let size = (try? FileManager.default.attributesOfItem(atPath:path)[.size] as? NSNumber)?.doubleValue ?? 0,rate = size*8/max(0.1,m.range.duration.seconds)
        // Copies of HDR are several times bigger, and the phone's own films play well without them.
        return m.heavy(m.hdr ? 90:45) || (m.size.width*m.size.height>1920*1200 && rate>(m.hdr ? 100e6:60e6))
    }
    private struct Copy {let url:URL,size:Int64,date:Date}
    nonisolated private static func files()->[Copy] {
        ((try? FileManager.default.contentsOfDirectory(at:store.folder,includingPropertiesForKeys:[.fileSizeKey,.contentModificationDateKey])) ?? []).map {u in
            let v = try? u.resourceValues(forKeys:[.fileSizeKey,.contentModificationDateKey]);return Copy(url:u,size:Int64(v?.fileSize ?? 0),date:v?.contentModificationDate ?? .distantPast)
        }
    }
    // Room for a new copy. The ones unused for the longest time go first, never those of the open project.
    nonisolated private static func room(_ need:Int64,for open:Set<String>)->Bool {
        let mine = Set(open.compactMap{store.find($0)?.lastPathComponent}),all = files();var sum = all.reduce(need){$0+$1.size}
        guard sum-all.filter{!mine.contains($0.url.lastPathComponent)}.reduce(0,{$0+$1.size})<=limit else {return false}
        for f in all.sorted(by:{$0.date<$1.date}) where sum>limit && !mine.contains(f.url.lastPathComponent) {try? FileManager.default.removeItem(at:f.url);sum -= f.size}
        return true
    }
    nonisolated static func copies(_ films:[URL])->Set<String> {Set(films.flatMap{f in ProxyKind.all.compactMap{store.url(f.path,$0)?.lastPathComponent}})}
    // Leaves only copies of the films that are still on the phone and were used lately.
    nonisolated static func sweep(_ films:[URL],since start:Date) {
        let keep = copies(films)
        for f in files() where f.date<start && (!keep.contains(f.url.lastPathComponent) || f.date<start.addingTimeInterval(-14*86400)) {try? FileManager.default.removeItem(at:f.url)}
    }
    nonisolated static func drop(_ films:[URL]) {for n in copies(films) {try? FileManager.default.removeItem(at:store.folder.appendingPathComponent(n))}}
}
extension Media {
    // So many pixels a second that the phone cannot read them a few times at once.
    func heavy(_ frames:Double = 45)->Bool {size.width*size.height*max(fps,1)>=3840*2160*frames}
}

struct LightPill:View {
    @ObservedObject private var l = Lite.shared
    var body:some View {
        if let p = l.part {
            HStack(spacing:8) {ProgressView(value:p).progressViewStyle(.linear).frame(width:44).tint(Shade.copper);Text(tr("Proxy ")+percent(p)).font(.footnote).monospacedDigit()}
                .padding(.horizontal,12).padding(.vertical,7).background(Shade.veil(0.7),in:Capsule()).allowsHitTesting(false)
        }
    }
}
struct LightSettings:View {
    let done:()->Void
    @ObservedObject private var l = Lite.shared
    @AppStorage("proxy") private var on = true
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {Text(tr("Proxy")).font(.headline);Spacer();Button(tr("Gotowe"),action:done).fontWeight(.semibold).foregroundStyle(Shade.copper).frame(minHeight:44)}
            Choice(all:[(true,"Włączone"),(false,"Wyłączone")],now:on) {l.turn($0)}
            HStack(spacing:12) {
                Text(l.bytes>0 ? tr("Zajmują ")+Say.size(l.bytes):tr("Brak kopii")).font(.subheadline).monospacedDigit()
                Spacer()
                if let p = l.part {Text(tr("Robię kopię, ")+percent(p)).font(.subheadline).foregroundStyle(Shade.faint).monospacedDigit()}
                else if l.bytes>0 {Button(tr("Usuń kopie")) {l.clear()}.font(.subheadline.weight(.semibold)).foregroundStyle(Shade.copper).frame(minHeight:44)}
            }.frame(minHeight:44)
            if let n = l.note {Text(n).font(.footnote).foregroundStyle(Shade.gold)}
            Spacer(minLength:0)
        }.padding(.horizontal,16).padding(.top,14).foregroundStyle(Shade.ink).presentationDetents([.height(l.note==nil ? 190:236)]).presentationBackground(Shade.ground).presentationBackgroundInteraction(.enabled)
        .onAppear {l.weigh()}
    }
}
