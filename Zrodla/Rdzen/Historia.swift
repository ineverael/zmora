import Foundation

// Another version of a clip's colour, kept under a name.
struct SavedLook:Codable,Equatable {
    static let most = 12
    var name:String
    var from:Grade
    var to:Grade?
    var worn:Worn?
    var mid:[Shade]?
    var tint:Tint {Tint(from:from,to:to,mid:mid ?? [])}
    var valid:Bool {!name.isEmpty && name.count<=60 && from.valid && (to?.valid ?? true) && (to?.matches(from) ?? true) && Clip.valid(mid,over:from,end:to) && (worn?.valid ?? true)}
}
// One accepted proposal and the montage right before it.
struct Past:Codable,Equatable,Identifiable {
    static let most = 30
    var id = UUID()
    var date:Date
    var title:String
    var lines:[String]
    var was:Project             // without the library, its own history and tracks still known to the montage
    var tinted:[UUID]           // clips whose colour it changed
    var said:[String]?          // the first lines as the assistant wrote them, without names of files
    var left:[String]?          // parts the user did not want
    static let words = 6
}
extension Clip {
    // Tracks kept somewhere else, for shapes that still need them.
    mutating func recall(_ all:[OwnTrail]?) {
        let used = Set(grades.flatMap{$0.masks.flatMap{$0.areas.compactMap{$0.track}}}),mine = Set((trails ?? []).map{$0.id})
        let more = (all ?? []).filter{used.contains($0.id) && !mine.contains($0.id)};if !more.isEmpty {trails = (trails ?? [])+more}
    }
    var fresh:Bool {
        ends.allSatisfy{Slot.known($0.key) && $0.value.valid} && spots.allSatisfy{Slot.known($0.key) && $0.value.valid} && knotsValid && (0...1).contains(steady) && (gyro?.valid ?? true) && (0...1).contains(wind)
            && looks.count<=SavedLook.most && looks.allSatisfy{$0.valid} && Set(looks.map{$0.name}).count==looks.count && (worn?.valid ?? true)
    }
    // Which saved version is on the clip now.
    var version:Int? {looks.firstIndex{$0.tint==tint && $0.worn==worn}}
    // Saves the present colour. The same name replaces its old version.
    mutating func keepLook(_ raw:String) throws {
        let name = Proposal.text(raw,60)
        guard !name.isEmpty else {throw Failure.message(tr("Wpisz nazwę wersji."))}
        let new = SavedLook(name:name,from:grade,to:gradeEnd,worn:worn,mid:middle.nonempty)
        if let i = looks.firstIndex(where:{$0.name.lowercased()==name.lowercased()}) {looks[i] = new;return}
        guard looks.count<SavedLook.most else {throw Failure.message(tr("Ujęcie może mieć najwyżej \(SavedLook.most) wersji koloru. Usuń którąś."))}
        looks.append(new)
    }
    // Colour that is saved nowhere would be lost, so it is kept first.
    mutating func wear(_ i:Int) {
        guard looks.indices.contains(i) else {return}
        let new = looks[i]
        if version==nil,!(grade==Grade() && gradeEnd==nil && worn==nil),looks.count<SavedLook.most {
            var n = 1;while looks.contains(where:{$0.name=="Poprzednia"+(n==1 ? "":" \(n)")}) {n += 1}
            looks.append(SavedLook(name:tr("Poprzednia")+(n==1 ? "":" \(n)"),from:grade,to:gradeEnd,worn:worn,mid:middle.nonempty))
        }
        tint = new.tint;worn = new.worn
    }
}
extension Project {
    // Where a preview of this montage should begin when it is compared with an older one: the first changed clip.
    // The start of the film when the change is about all of it.
    func firstChange(since a:Project)->Double {
        guard !a.clips.isEmpty,!clips.isEmpty,a.format==format else {return 0}
        // Saved colour versions are not seen in the film.
        func bare(_ c:Clip)->Clip {var x = c;x.looks = [];return x}
        let old = Dictionary(a.clips.map{($0.id,bare($0))}){x,_ in x},ids = Set(clips.map{$0.id})
        var here = Set<Int>(),places:[Double] = []
        for (i,c) in clips.enumerated() where old[c.id] != bare(c) || regrouped(c,since:a) {here.insert(i)}
        if here.count==clips.count {return 0}
        // Another order.
        let was = a.clips.map{$0.id}.filter(ids.contains),now = clips.indices.filter{old[clips[$0].id] != nil}
        if let k = now.indices.first(where:{clips[now[$0]].id != was[$0]}) {here.insert(now[k])}
        // A removed clip: the one that took its place.
        for (i,c) in a.clips.enumerated() where !ids.contains(c.id) {
            let next = a.clips[(i+1)...].first{ids.contains($0.id)}
            here.insert(next.flatMap{n in clips.firstIndex{$0.id==n.id}} ?? clips.count-1)
        }
        if let i = here.min() {places = [offset(i)]}
        else {
            // The clips are as they were, so it is about something over or under them.
            places += layers.filter{l in !a.layers.contains(l)}.map{origin($0)}+a.layers.filter{l in !layers.contains{$0.id==l.id}}.map{a.origin($0)}
            places += titles.filter{t in !a.titles.contains(t)}.compactMap{moment($0.pin)}+a.titles.filter{t in !titles.contains{$0.id==t.id}}.compactMap{a.moment($0.pin)}
            places += bars.filter{b in !a.bars.contains(b)}.compactMap{moment($0.pin)}+a.bars.filter{b in !bars.contains{$0.id==b.id}}.compactMap{a.moment($0.pin)}
        }
        guard let t = places.min(),t>0,t<length else {return 0}
        // The first whole frame of the clip, never the last one of the clip before.
        return (t*Double(fps)-0.001).rounded(.up)/Double(fps)
    }
    var newer:Bool {
        four || suit || !past.isEmpty || !taps.isEmpty || metro != nil || layers.contains{$0.guide || $0.duck>0}
            || (clips+layers.map{$0.clip}).contains{!$0.ends.isEmpty || $0.steady>0 || $0.wind>0 || !$0.looks.isEmpty}
    }
    var arranged:Bool {
        func on(_ p:Project)->Bool {
            p.main != MainTrack() || p.chosen != nil || p.layers.contains{$0.row != nil || $0.locked || $0.off}
                || (p.clips+p.layers.map{$0.clip}).contains{!$0.spots.isEmpty || !$0.knots.isEmpty || $0.grade.sharp>0 || ($0.gradeEnd?.sharp ?? 0)>0 || $0.looks.contains{$0.from.sharp>0 || ($0.to?.sharp ?? 0)>0}}
        }
        return on(self) || past.contains{on($0.was)}
    }
    var drone:Bool {
        func one(_ g:Grade)->Bool {g.inputLut != nil || g.profile?.recent==true}
        func on(_ p:Project)->Bool {(p.clips+p.library+p.layers.map{$0.clip}).contains{one($0.grade) || $0.looks.contains{one($0.from)}}}
        return on(self) || past.contains{on($0.was)}
    }
    var dressed:Bool {
        func on(_ p:Project)->Bool {(p.clips+p.layers.map{$0.clip}).contains{$0.worn != nil || $0.looks.contains{$0.worn != nil}}}
        return on(self) || past.contains{on($0.was)}
    }
    var extras:Bool {
        layers.allSatisfy{(0...500).contains($0.row ?? 0) && (0...1).contains($0.duck) && ($0.kind == .audio || (!$0.guide && $0.duck==0))} && past.count<=Past.most && taps.count<=Tap.most && taps.allSatisfy{$0.t.isFinite && $0.t>=0}
            && (metro?.valid ?? true) && (chosen?.valid ?? true) && (memory?.valid ?? true) && past.allSatisfy{$0.was.past.isEmpty && (try? $0.was.validate()) != nil}
    }
    static func remembering(_ p:Proposal,without left:[Change.Part] = [])->Project {
        var n = remembering(p.title,p.shown,p.base,p.result);let k = n.past.count-1
        n.past[k].said = Array(p.lines.prefix(Past.words));n.past[k].left = left.isEmpty ? nil:left.map{$0.rawValue}
        return n
    }
    // The montage after a proposal, with a note of how it was before.
    static func remembering(_ title:String,_ lines:[String],_ before:Project,_ after:Project,now:Date = Date())->Project {
        var n = after,was = before
        was.past = [];was.sources = nil;was.music = [];was.name = nil;was.taps = [];was.metro = nil;was.chosen = nil;was.home = nil;was.memory = nil;was.version = 1
        let after = Dictionary((n.clips+n.layers.map{$0.clip}).map{($0.id,$0)},uniquingKeysWith:{a,_ in a})
        let tinted = (was.clips+was.layers.map{$0.clip}).filter{c in after[c.id].map{$0.tint != c.tint || $0.worn != c.worn || n.regrouped($0,since:before)} ?? false}.map{$0.id}
        // Tracks are long. One that the montage still has is not written twice.
        func light(_ c:Clip)->Clip {var x = c;x.looks = [];if x.trail != nil,after[c.id]?.trail==x.trail {x.trail = nil};if let t = x.trails {let known = after[c.id]?.trails ?? [];x.trails = t.filter{!known.contains($0)}.nonempty};return x}
        was.clips = was.clips.map(light);for i in was.layers.indices {was.layers[i].clip = light(was.layers[i].clip)}
        n.past = Array((n.past+[Past(date:now,title:title,lines:Array(lines.prefix(20)),was:was,tinted:tinted)]).suffix(Past.most))
        return n
    }
    // The montage as it was right before a proposal, ready to be played.
    func before(_ e:Past)->Project {
        let now = Dictionary((clips+layers.map{$0.clip}).map{($0.id,$0)},uniquingKeysWith:{a,_ in a})
        func full(_ c:Clip)->Clip {var x = c;if x.trail==nil,x.frameFollows || x.spotFollows || x.maskFollows {x.trail = now[c.id]?.trail};x.recall(now[c.id]?.trails);return x}
        var p = e.was
        p.clips = p.clips.map(full);for i in p.layers.indices {p.layers[i].clip = full(p.layers[i].clip)}
        return p
    }
    // Colour from before a proposal, on the clips it changed. Cuts, speeds and everything later stay. Says how many clips got it.
    mutating func uncolour(_ e:Past)->Int {
        let old = (e.was.clips+e.was.layers.map{$0.clip}).filter{e.tinted.contains($0.id)}
        var n = 0,groups:[(now:UUID,was:Clip)] = []
        // A clip cut in two later has a part with a new identity. It is known by its film and place in it.
        func home(_ c:Clip)->Clip? {
            if let x = old.first(where:{$0.id==c.id}) {return x}
            guard !e.was.clips.contains(where:{$0.id==c.id}) else {return nil}
            let mid = (c.start+c.end)/2
            return old.first{$0.path==c.path && mid>$0.start && mid<$0.end}
        }
        func one(_ c:Clip)->Clip {
            guard let x = home(c),x.tint != c.tint || x.worn != c.worn || x.team != c.team || e.was.shared(x) != shared(c) else {return c}
            groups.append((c.id,x))
            var y = c;y.tint = x.tint;y.worn = x.worn;y.recall(x.trails);y.tidyWays();n += 1;return y
        }
        clips = clips.map(one)
        for i in layers.indices where layers[i].kind == .video {layers[i].clip = one(layers[i].clip)}
        reteam(e.was,groups)
        return n
    }
}
