import Foundation

// Everything that lies on the timeline besides the shots: sounds, pictures over the film, titles and bars.
extension Project {
    enum Sort {case shot,sound,over,pane,title,bars,trick}
    func sort(id:UUID)->Sort? {
        if clips.contains(where:{$0.id==id}) {return .shot}
        if let l = layers.first(where:{$0.id==id}) {return l.kind == .audio ? .sound:l.pane==nil ? .over:.pane}
        return titles.contains{$0.id==id} ? .title:bars.contains{$0.id==id} ? .bars:trickBar(id) != nil ? .trick:nil
    }
    // Where it begins and ends on the timeline.
    func piece(_ id:UUID)->(from:Double,to:Double)? {
        if let i = clips.firstIndex(where:{$0.id==id}) {return (offset(i),offset(i+1))}
        if let l = layers.first(where:{$0.id==id}) {return (origin(l),origin(l)+l.clip.length)}
        if let t = titles.first(where:{$0.id==id}) {return shown(t)}
        if let b = bars.first(where:{$0.id==id}) {return shown(b)}
        return trickBar(id).map{($0.from,$0.to)}
    }
    mutating func drop(_ id:UUID) {layers.removeAll{$0.id==id};titles.removeAll{$0.id==id};bars.removeAll{$0.id==id};dropTrick(id)}
    mutating func shift(_ id:UUID,to t:Double) throws {
        switch sort(id:id) {
        case .title:moveTitle(id,to:t)
        case .bars:moveBars(id,to:t)
        case .trick:moveTrick(id,to:t)
        case .sound,.over:try moveLayer(id,to:t)
        default:break
        }
    }
    mutating func reach(_ id:UUID,_ e:Edge,by d:Double) throws {
        guard let s = piece(id) else {return}
        switch sort(id:id) {
        case .title:trimTitle(id,e == .start ? .start:.end,to:(e == .start ? s.from:s.to)+d)
        case .bars:trimBars(id,e == .start ? .start:.end,to:(e == .start ? s.from:s.to)+d)
        case .trick:trimTrick(id,e,to:(e == .start ? s.from:s.to)+d)
        case .sound,.over:try trimLayer(id,e,by:d)
        default:break
        }
    }
    // Rows under the shots, from the top: titles, bars, pictures, sounds. Things seen or heard at the same time lie one under another.
    // Many effects lie together in one piece until it is touched.
    static let trickGroup = UUID(uuidString:"5A4D4F52-4100-4000-8000-4546454B5459")!
    static let trickMany = 3
    func rows(open:Bool = false)->(y:[UUID:(y:Double,tall:Double)],tall:Double) {
        var out:[UUID:(y:Double,tall:Double)] = [:],y = 0.0
        func lay(_ all:[(id:UUID,from:Double,to:Double)],_ tall:Double) {
            var ends:[Double] = []
            for x in all.sorted(by:{$0.from<$1.from}) {
                let k = ends.firstIndex{$0<=x.from+0.001} ?? ends.count
                if k==ends.count {ends.append(0)};ends[k] = x.to;out[x.id] = (y+Double(k)*(tall+4),tall)
            }
            y += Double(ends.count)*(tall+4)
        }
        // The fields of a split screen lie right under their shot, the first one highest.
        let split = clips.flatMap{panes(over:$0)}
        if !split.isEmpty {
            for l in split {out[l.id] = (y+Double(l.pane!.index)*25,21)}
            y += Double(split.map{$0.pane!.index}.max()!+1)*25
        }
        // Effects belong to the shots, so they lie closer to them than titles do.
        let fx = trickBars,many = fx.count>Project.trickMany
        if many {lay([(Project.trickGroup,fx.map{$0.from}.min()!,fx.map{$0.to}.max()!)],21)}
        if !many || open {lay(fx.map{($0.id,$0.from,$0.to)},21)}
        lay(titles.compactMap{t in shown(t).map{(t.id,$0.from,$0.to)}},21)
        lay(bars.compactMap{b in shown(b).map{(b.id,$0.from,$0.to)}},21)
        lay(layers.filter{$0.kind == .video && $0.pane==nil}.map{($0.id,origin($0),origin($0)+$0.clip.length)},21)
        lay(layers.filter{$0.kind == .audio}.map{($0.id,origin($0),origin($0)+$0.clip.length)},26)
        return (out,y)
    }
    func panes(over c:Clip)->[Layer] {layers.filter{$0.pane != nil && $0.anchor==c.id}.sorted{$0.pane!.index<$1.pane!.index}}
    // Shots that show the same part of a recording as a field of the split screen. The shot under the split is not one of them.
    func repeats(_ films:[(path:String,from:Double,to:Double,shot:UUID?)],besides base:UUID)->Set<UUID> {
        Set(clips.filter{c in c.id != base && films.contains{f in f.shot==c.id || (f.shot==nil && f.path==c.path && min(f.to,c.end)-max(f.from,c.start)>0.1)}}.map{$0.id})
    }
    // Every beat known so far. Music keeps its place, so these stay when shots change.
    func pulse(_ found:[String:Beats.Found])->[Mark] {
        // What the user tapped wins over what was found in the music. Two rhythms at once fit nothing.
        if !tapped.isEmpty {return rhythm}
        return (rhythm+layers.filter{l in sort(l) == .muzyka}.flatMap{l->[Mark] in
            guard let f = found[l.clip.path],let (at,c) = visible(l) else {return []}
            return Project.marks(c,f).map{Mark(t:at+$0.t,strong:$0.strong)}
        }).sorted{$0.t<$1.t}
    }
    // Moves the end of every shot to the nearest beat. Sounds that belong to no shot stay where they are.
    mutating func cutTo(_ beats:[Double]) throws->Int {
        var s = 0.0,moved = 0
        // A cut far from every beat, as before the music starts, stays where it is.
        let steps = zip(beats.dropFirst(),beats).map{$0-$1}.filter{$0>0.05}.sorted(),far = steps.isEmpty ? 1:steps[steps.count/2]+0.001
        for i in clips.indices {
            let was = clips[i].length
            var long = self;try long.trim(i,.end,by:360000);let most = long.clips[i].length
            let least = min(was,0.3)
            // Nearest one that the recording can reach.
            if let b = beats.filter({$0-s>=least && $0-s<=most+0.001 && abs($0-s-was)<=far}).min(by:{abs($0-s-was)<abs($1-s-was)}) {
                try trim(i,.end,by:b-s-was)
                if abs(clips[i].length-was)>0.005 {moved += 1}
            }
            s += clips[i].length
        }
        return moved
    }
}
extension Montage {
    var titled:Int? {chosen.flatMap{id in project.titles.firstIndex{$0.id==id}}}
    var barred:Int? {chosen.flatMap{id in project.bars.firstIndex{$0.id==id}}}
    // MARK: titles
    static var blank:String {tr("Twój napis")}
    static let blanks = ["Twój napis",English.table["Twój napis"]]
    func addTitle() {
        guard !project.clips.isEmpty else {return}
        var id:UUID?
        change {p in id = try p.addTitle(Montage.blank,at:p.length-head.t<0.5 ? max(0,p.length-3):head.t);if let i = p.titles.firstIndex(where:{$0.id==id}) {p.titles[i].place = .middle;p.titles[i].look = .big}}
        // A little later the title is fully in, so it can be seen while it is written.
        if let id {chosen = id;panel = .title;if let t = project.piece(id) {go(min(t.from+0.5,(t.from+t.to)/2))};writing = id}
    }
    func editTitle(_ id:UUID,_ f:(inout Title)->Void) {
        change(resume:true) {p in if let i = p.titles.firstIndex(where:{$0.id==id}) {var t = p.titles[i];f(&t);if t.valid {p.titles[i] = t}}}
    }
    func liveTitle(_ id:UUID,_ f:(inout Title)->Void) {live {p in if let i = p.titles.firstIndex(where:{$0.id==id}) {f(&p.titles[i])}}}
    func subtitles(_ u:URL) {
        do {
            let open = u.startAccessingSecurityScopedResource();defer {if open {u.stopAccessingSecurityScopedResource()}}
            let all = try Subtitles.open(u);var lost = 0
            change {p in lost = p.addSubtitles(all);guard lost<all.count else {throw Failure.message(tr("Wszystkie napisy z pliku zaczynają się po końcu filmu."))}}
            if lost>0,lost<all.count {problem = tr("Pominięto ")+Say.count(lost,"napis","napisy","napisów")+tr(" po końcu filmu.")}
        } catch {problem = error.localizedDescription}
    }
    // MARK: bars
    func addBars() {
        var id:UUID?
        change {p in id = try p.addBars(at:min(head.t,max(0,p.length-4)))}
        if let id {chosen = id;panel = .bars}
    }
    func editBars(_ f:(inout Bars)->Void) {guard let i = barred else {return};change(resume:true) {f(&$0.bars[i])}}
    func liveBars(_ f:(inout Bars)->Void) {guard let i = barred else {return};live {f(&$0.bars[i])}}
    // MARK: effects
    var tricked:TrickBar? {chosen.flatMap{project.trickBar($0)}}
    // The settings work on a clip, so it goes to the one under the line and comes back to the piece when they are closed.
    func tune() {
        guard let b = tricked,let id = chosen else {return}
        let under = project.index(at:head.t),i = under.flatMap{b.clips.contains($0) ? $0:nil} ?? b.clips.lowerBound
        if head.t<b.from || head.t>=b.to {go(min(b.from+min(0.3,(b.to-b.from)/2),b.to))}
        chosen = project.clips[i].id;spotted = b.kind;open(.effects);cameFrom = id
    }
    // Plays from where the effect begins.
    func playTrick(_ k:Trick.Kind?) {
        guard let i = pick else {return}
        let c = project.clips[i],a = k.flatMap{c.trick($0)}.flatMap{c.section($0)}?.from ?? 0
        pause();go(project.offset(i)+max(0,a>0 ? a-0.4:0));play()
    }
    // MARK: split screen
    func openPane(_ l:Layer) {guard let a = l.anchor else {return};choose(a);pane = l.pane?.index ?? 0;open(.split)}
    // MARK: transitions
    func join(_ j:Join?,everywhere:Bool = false) {
        guard let i = pick,i>0 else {return}
        change {p in for k in p.clips.indices.dropFirst() where everywhere || k==i {p.clips[k].join = j}}
        if j != nil {go(max(0,project.offset(i)-1));play()}
    }
    // MARK: rhythm
    var pulse:[Project.Mark] {project.pulse(beats)}
    func listen() {
        for path in Set(project.layers.filter{project.sort($0) == .muzyka}.map{$0.clip.path}) {hear(path)}
    }
    // However the tapping ends, what was tapped stays in the project.
    func endTaps() {
        guard let mine = tapping else {return}
        tapping = nil;pause();guard mine.count>=2 else {return}
        change {p in p.taps = [];for (n,t) in mine.enumerated() {p.tap(t,strong:n%4==0)};_ = p.evenTaps()}
    }
    func toBeat(strong:Bool)->String? {
        let all = pulse,some = all.contains{$0.strong} && strong ? all.filter{$0.strong}:all
        guard !some.isEmpty else {return nil}
        var n = 0;change(at:0) {n = try $0.cutTo(some.map{$0.t})}
        return n==0 ? tr("Cięcia już stoją na uderzeniach."):tr("Gotowe. Zmieniłem długość: ")+Say.count(n,"ujęcie","ujęcia","ujęć")+"."
    }
}
