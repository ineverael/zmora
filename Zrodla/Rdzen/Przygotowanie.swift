import Foundation
import AVFoundation
import CryptoKit

// Things worked out once from a recording and kept next to proxies: its shaking, its sound without wind, and where somebody speaks.
struct Prep:Hashable {
    enum Kind:String,CaseIterable {
        case shake = "drgania",wind = "wiatr",speech = "mowa",turns = "obroty",mend = "zyroskop",person = "osoby",light = "jasnosc",drift = "ruchnieba"
        var ending:String {self == .wind ? "caf":(self == .person ? "maski":"json")}
        var stage:String {["Mierzę drgania kamery","Usuwam szum wiatru","Szukam mowy","Czytam żyroskop","Sprawdzam żyroskop na obrazie","Szukam osoby w każdej klatce","Mierzę jasność klatek","Mierzę ruch nieba"][Kind.allCases.firstIndex(of:self)!]}
    }
    let kind:Kind
    let path:String
    let from:Double
    let to:Double
    var level = 0           // wind: 1...10, people: frames a second
}
struct PrepStore {
    let folder:URL
    static let levels = 10
    static func level(_ wind:Double)->Int {min(levels,max(1,Int((wind*Double(levels)).rounded())))}
    private func key(_ k:Prep.Kind,_ path:String,_ level:Int)->String? {
        guard let stamp = MediaCache.stamp(path) else {return nil}
        return k.rawValue+"-"+SHA256.hash(data:Data("1|\(path)|\(stamp)|\(level)".utf8)).prefix(12).map{String(format:"%02x",$0)}.joined()
    }
    // Beginnings of names of every file made from a recording, for tidying up.
    func marks(_ path:String)->[String] {
        Prep.Kind.allCases.flatMap{k in (k == .wind ? Array(1...PrepStore.levels):(k == .person || k == .drift ? [1]+SilhouetteMaker.rates:[0])).compactMap{key(k,path,$0)}}
    }
    static let pattern = "(drgania|wiatr|mowa|zyroskop|osoby|jasnosc|ruchnieba)-[0-9a-f]{24}-[0-9]+-[0-9]+\\.(json|caf|maski)"
    static func mark(_ name:String)->String {name.split(separator:"-").prefix(2).joined(separator:"-")}
    func url(_ p:Prep)->URL? {
        key(p.kind,p.path,p.level).map{folder.appendingPathComponent($0+"-\(Int((p.from*1000).rounded()))-\(Int((p.to*1000).rounded()))."+p.kind.ending)}
    }
    func find(_ p:Prep)->(url:URL,from:Double,to:Double)? {
        // Turns are read from the recording itself, so they have no file here.
        if p.kind == .turns {return GyroShelf.shared.motion(p.path,p.from,p.to).map{_ in (URL(fileURLWithPath:p.path),p.from,p.to)}}
        // Pieces of this work lie on a grid, so the name is known.
        if p.kind == .person {return url(p).flatMap{FileManager.default.fileExists(atPath:$0.path) ? ($0,p.from,p.to):nil}}
        guard let k = key(p.kind,p.path,p.level) else {return nil}
        for name in (try? FileManager.default.contentsOfDirectory(atPath:folder.path)) ?? [] where name.hasPrefix(k+"-") && name.hasSuffix("."+p.kind.ending) {
            let n = name.dropFirst(k.count+1).dropLast(p.kind.ending.count+1).split(separator:"-").compactMap{Int($0)}
            guard n.count==2 else {continue}
            let a = Double(n[0])/1000,b = Double(n[1])/1000
            if a<=p.from+0.002 && b>=p.to-0.002 {return (folder.appendingPathComponent(name),a,b)}
        }
        return nil
    }
    func missing(_ all:[Prep])->[Prep] {all.filter{find($0)==nil}}
    // What is already on the disk goes to the memory, where drawing and mixing look for it.
    func load(_ all:[Prep]) {
        for p in all where p.kind == .turns {GyroShelf.shared.load(p.path,p.from,p.to)}
        for p in all where p.kind != .wind && p.kind != .turns {
            if p.kind == .person {if let f = find(p) {Silhouettes.shared.keep(p,f.url)};continue}
            guard let f = find(p),let d = try? Data(contentsOf:f.url) else {continue}
            if p.kind == .mend {if let m = try? JSONDecoder().decode(Mend.self,from:d) {GyroShelf.shared.keep(p.path,m)}} else {PrepShelf.shared.keep(p,d)}
        }
    }
    func make(_ need:Prep,free:(URL)->Int64? = ProxyStore.free,rest:@escaping @Sendable () async->Void = {},progress:@escaping (Double)->Void = {_ in}) async throws {
        if find(need) != nil {return}
        if need.kind == .turns || need.kind == .mend {
            switch await Task.detached(operation:{GyroShelf.shared.load(need.path,need.from,need.to)}).value {
            case .ready:break
            case .none:throw Failure.message(tr("Ten plik nie ma danych z żyroskopu."))
            case .held:throw Failure.message(tr("Kamera sama ustabilizowała to nagranie, więc danych z żyroskopu nie da się użyć."))
            case .broken(let why):throw Failure.message(why)
            }
            if need.kind == .turns {progress(1);return}
        }
        let m = try await Media.read(URL(fileURLWithPath:need.path)),whole = need.kind != .wind && need.kind != .speech ? m.range:m.audioRange
        // A little more than needed, so a small trim does not start the work again.
        let wide = need.kind == .person || need.kind == .drift ? need:Prep(kind:need.kind,path:need.path,from:min(need.from,max(whole.start.seconds,need.from-1.5)),to:max(need.to,min(whole.end.seconds,need.to+1.5)),level:need.level)
        guard let target = url(wide) else {throw Failure.message(tr("Brakuje pliku źródłowego."))}
        let size = need.kind == .wind ? Int64((wide.to-wide.from)*48000*4):1_000_000
        if let space = free(folder),space<size+500_000_000 {throw Failure.message(tr("Za mało miejsca na dysku. ")+trName(need.kind.stage)+tr(" wymaga około 1 GB wolnego miejsca."))}
        let files = FileManager.default
        try files.createDirectory(at:folder,withIntermediateDirectories:true)
        let partial = folder.appendingPathComponent("niepelne-"+UUID().uuidString+"."+need.kind.ending)
        defer {try? files.removeItem(at:partial)}
        switch need.kind {
        case .shake:try JSONEncoder().encode(try await Shake.measure(m,from:wide.from,to:wide.to,progress:progress)).write(to:partial)
        case .speech:try JSONEncoder().encode(try await Speech.measure(m,from:wide.from,to:wide.to,progress:progress)).write(to:partial)
        case .mend:
            guard let g = GyroShelf.shared.motion(need.path,need.from,need.to) else {throw Failure.message(tr("Ten plik nie ma danych z żyroskopu."))}
            try JSONEncoder().encode(try await Mend.measure(m,g,from:wide.from,to:wide.to,progress:progress)).write(to:partial)
        case .light:try JSONEncoder().encode(try await Even.measure(m,from:wide.from,to:wide.to,progress:progress)).write(to:partial)
        case .drift:try JSONEncoder().encode(try await SkyPath.measure(m,need.path,from:need.from,to:need.to,rate:need.level,store:FoundStore(folder:folder),rest:rest,progress:progress)).write(to:partial)
        case .turns:break
        case .person:try await SilhouetteMaker.make(need,m,into:partial,rest:rest,progress:progress)
        case .wind:try await Wind.clean(m,from:wide.from,to:wide.to,strength:Double(wide.level)/Double(PrepStore.levels),into:partial,progress:progress)
        }
        try Task.checkCancellation()
        guard url(wide)==target else {throw Failure.message(tr("Plik zmienił się podczas przeliczania."))}
        if !files.fileExists(atPath:target.path) {try files.moveItem(at:partial,to:target)}
        load([need]);progress(1)
    }
}
// Measured data in memory. A changed recording gets a new place.
final class PrepShelf:@unchecked Sendable {
    static let shared = PrepShelf()
    private let lock = NSLock()
    private var shakes:[String:[Shake]] = [:],talks:[String:[Speech]] = [:],ready:[String:Steady] = [:],order:[String] = []
    private var skies:[String:[SkyPath]] = [:]
    private var lights:[String:[Even]] = [:],tracks:[String:Even.Track] = [:],list:[String] = []
    private func key(_ path:String)->String {path+"|"+(MediaCache.stamp(path) ?? "")}
    func keep(_ p:Prep,_ d:Data) {
        let k = key(p.path);lock.lock();defer {lock.unlock()}
        if p.kind == .shake,let s = try? JSONDecoder().decode(Shake.self,from:d),s.valid,!(shakes[k] ?? []).contains(where:{$0.from==s.from && $0.to==s.to}) {shakes[k,default:[]].append(s)}
        if p.kind == .light,let s = try? JSONDecoder().decode(Even.self,from:d),s.valid,!(lights[k] ?? []).contains(where:{$0.from==s.from && $0.to==s.to}) {lights[k,default:[]].append(s)}
        if p.kind == .drift,let s = try? JSONDecoder().decode(SkyPath.self,from:d),s.valid,!(skies[k] ?? []).contains(where:{$0.from==s.from && $0.to==s.to}) {skies[k,default:[]].append(s)}
        if p.kind == .speech,let s = try? JSONDecoder().decode(Speech.self,from:d),!(talks[k] ?? []).contains(s) {talks[k,default:[]].append(s)}
    }
    func steady(_ c:Clip)->Steady? {
        guard c.steady>0,c.gyro==nil else {return nil}
        let k = key(c.path),name = "\(k)|\(c.start)|\(c.end)|\(c.speed)|\(c.speedEnd)|\(c.steady)"+(c.knots.isEmpty ? "":"|\(c.knots)")
        lock.lock();let known = ready[name],all = shakes[k] ?? [];lock.unlock()
        if let known {return known}
        guard let s = all.first(where:{$0.from<=c.start+0.003 && $0.to>=c.end-0.003}) else {return nil}
        let new = Steady(s,c)
        lock.lock();ready[name] = new;order.append(name);if order.count>200 {ready[order.removeFirst()] = nil};lock.unlock()
        return new
    }
    // The movement of the sky, for a clip whose new sky goes with the camera.
    func drift(_ c:Clip)->SkyPath? {
        guard let s = c.newSky,!s.still else {return nil}
        let k = key(c.path);lock.lock();defer {lock.unlock()}
        return skies[k]?.first{$0.from<=min(c.start,s.at)+0.003 && $0.to>=max(c.end,s.at)-0.003}
    }
    func even(_ c:Clip)->Even.Track? {
        guard c.levels else {return nil}
        let k = key(c.path),g = c.grade.seen,name = "\(k)|\(c.start)|\(c.end)|\(c.speed)|\(c.speedEnd)|\(c.knots)|\(c.smooth)|\(g.profile?.rawValue ?? "")|\(g.inputLut ?? "")"
        lock.lock();let known = tracks[name],all = lights[k] ?? [];lock.unlock()
        if let known {return known}
        guard let s = all.first(where:{$0.from<=c.start+0.003 && $0.to>=c.end-0.003}) else {return nil}
        let new = Even.Track(s,c)
        lock.lock();tracks[name] = new;list.append(name);if list.count>100 {tracks[list.removeFirst()] = nil};lock.unlock()
        return new
    }
    // Moments of the recording with speech. Nothing when it was not measured.
    func talk(_ path:String,_ from:Double,_ to:Double)->[(Double,Double)]? {
        let k = key(path);lock.lock();defer {lock.unlock()}
        return talks[k]?.first{$0.from<=from+0.003 && $0.to>=to-0.003}.map{$0.spans.map{($0[0],$0[1])}}
    }
}
extension Project {
    func windNeed(_ c:Clip)->Prep? {c.wind>0 && !c.muted ? Prep(kind:.wind,path:c.path,from:c.start,to:c.end,level:PrepStore.level(c.wind)):nil}
    // Clips whose speech makes music quieter. Music and guide sounds never do.
    private var speakers:[(clip:Clip,at:Double)] {
        clips.enumerated().filter{!main.silent && !$0.element.muted && $0.element.volume>0.01}.map{($0.element,offset($0.offset))}
            + layers.compactMap{l in l.off || l.clip.muted || l.clip.volume<=0.01 || l.guide || l.duck>0 || (l.kind == .audio && sort(l) == .muzyka) ? nil:visible(l).map{($0.1,$0.0)}}
    }
    // Everything to be worked out before this montage looks and sounds as set.
    func preps(_ media:MediaCache = .shared) async->[Prep] {
        var all:[Prep] = []
        func add(_ p:Prep) {if !all.contains(p) {all.append(p)}}
        let shown = clips+layers.filter{$0.kind == .video}.map{$0.clip},heard = clips+layers.map{$0.clip}
        for p in gliding(media) {add(p)}
        for c in shown where c.steady>0 && c.gyro==nil {add(Prep(kind:.shake,path:c.path,from:c.start,to:c.end))}
        for c in shown where c.levels {add(Prep(kind:.light,path:c.path,from:c.start,to:c.end))}
        for c in shown {if let p = c.skyNeed(fps) {add(p)}}
        for c in shown where c.seeksPerson {for p in SilhouetteMaker.needs(c,fps) {add(p)}}
        for c in heard {if let p = windNeed(c),let m = try? await media.get(c.path),m.audio != nil {add(p)}}
        if layers.contains(where:{$0.kind == .audio && $0.duck>0 && !$0.clip.muted}) {
            for s in speakers {if let m = try? await media.get(s.clip.path),m.audio != nil {add(Prep(kind:.speech,path:s.clip.path,from:s.clip.start,to:s.clip.end))}}
        }
        return all
    }
    // Speech on the timeline, with short breaks between words closed.
    func talking(_ shelf:PrepShelf = .shared)->[(Double,Double)] {
        var all:[(Double,Double)] = []
        for s in speakers {
            for (a,b) in shelf.talk(s.clip.path,s.clip.start,s.clip.end) ?? [] {
                let x = max(a,s.clip.start),y = min(b,s.clip.end)
                if y-x>0.05 {all.append((s.at+s.clip.moment(of:x),s.at+min(s.clip.length,s.clip.moment(of:y))))}
            }
        }
        var out:[(Double,Double)] = []
        for x in all.sorted(by:{$0.0<$1.0}) {
            if let last = out.last,x.0-last.1<1.2 {out[out.count-1].1 = max(last.1,x.1)} else {out.append(x)}
        }
        return out
    }
}
// Loudness of music under speech: down just before the words, up again slowly after them.
enum Duck {
    static let down = 0.3,up = 0.7
    static func gain(_ t:Double,_ talk:[(Double,Double)],_ depth:Double)->Double {
        var g = 1.0
        for (a,b) in talk {
            let k = t<a ? 1-(a-t)/down:(t>b ? 1-(t-b)/up:1)
            g = min(g,1-depth*min(1,max(0,k)))
        }
        return g
    }
    // Moments at which the line bends, within a sound.
    static func corners(_ talk:[(Double,Double)],_ from:Double,_ to:Double)->[Double] {
        let all = talk.flatMap{[$0.0-down,$0.0,$0.1,$0.1+up]}
        // Two neighbouring slopes may cross between their ends.
        let crossings = zip(talk,talk.dropFirst()).compactMap{a,b->Double? in
            let x = (a.1/up+b.0/down)/(1/up+1/down);return a.1+up>b.0-down ? x:nil
        }
        return (all+crossings).filter{$0>from && $0<to}
    }
}
