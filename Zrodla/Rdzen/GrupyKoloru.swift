import Foundation

// A correction shared by several clips, over their own colour. Not to be mistaken for a group of photos, which is a Show.
struct Team:Codable,Hashable,Identifiable {
    static let most = 50
    // Steps that a group may have. A recording profile, a LUT, a style and haze, which is taken out before the light, belong to one clip.
    static let tiles:[Tile] = [.white,.light,.colours]
    var id = UUID()
    var name:String
    var grade = Grade()
    var off = false         // keeps its settings, but changes no clip
    var valid:Bool {
        !name.isEmpty && name.count<=60 && grade.valid && grade.masks.isEmpty && grade.order==nil && grade.flow==nil && grade.exact==nil && !grade.log && grade.haze==0 && !grade.noisy && grade.lut==nil && Polish(grade).empty
            && (grade.off ?? []).allSatisfy(Team.tiles.contains)
    }
    // What is really drawn over a clip. Nothing when the group changes nothing.
    var working:Grade? {let g = grade.seen.plain;return off || g==Grade() ? nil:g}
}
extension Grade {
    // The part of a correction that a group can take.
    var sharable:Grade {
        var g = plain;g.profile = nil;g.inputLut = nil;g.lut = nil;g.lutAmount = 1;g.haze = 0;g.quiet = 0;g.quietColour = 0
        for t in Team.tiles where !works(t) {g.turn(t,false)}
        return g
    }
    // The row with the group in it: after the places and the whole picture, right before the look.
    enum Line:Hashable {case step(Step),team}
    func rows(grouped:Bool)->[Line] {
        var out = row.map{Line.step($0)}
        if grouped {out.insert(.team,at:out.lastIndex(of:.step(.tile(.look))) ?? out.count)}
        return out
    }
}
extension Project {
    var painted:[Clip] {clips+layers.filter{$0.kind == .video}.map{$0.clip}}
    func team(of c:Clip)->Team? {c.team.flatMap{id in teams.first{$0.id==id}}}
    func shared(_ c:Clip)->Grade? {team(of:c)?.working}
    func members(_ id:UUID)->[UUID] {painted.filter{$0.team==id}.map{$0.id}}
    // Labels for the assistant. The names are the user's.
    func label(_ id:UUID)->String? {teams.firstIndex{$0.id==id}.map{"G\($0+1)"}}
    var teamsValid:Bool {
        let ids = Set(teams.map{$0.id})
        return teams.count<=Team.most && ids.count==teams.count && teams.allSatisfy{$0.valid} && (clips+layers.map{$0.clip}).allSatisfy{$0.team.map(ids.contains) ?? true}
    }
    var teamed:Bool {
        func on(_ p:Project)->Bool {!p.teams.isEmpty || (p.clips+p.layers.map{$0.clip}).contains{$0.team != nil}}
        return on(self) || past.contains{on($0.was)}
    }
    private mutating func each(_ ids:Set<UUID>,_ f:(inout Clip)->Void) {
        for i in clips.indices where ids.contains(clips[i].id) {f(&clips[i])}
        for i in layers.indices where layers[i].kind == .video && ids.contains(layers[i].clip.id) {f(&layers[i].clip)}
    }
    // A group that lost all its clips is gone. A sound never belongs to one.
    mutating func tidyTeams() {
        for i in layers.indices where layers[i].kind == .audio && layers[i].clip.team != nil {layers[i].clip.team = nil}
        guard !teams.isEmpty else {return}
        let used = Set(painted.compactMap{$0.team});teams.removeAll{!used.contains($0.id)}
    }
    private func free(_ raw:String,except id:UUID? = nil)->String {
        let taken = Set(teams.filter{$0.id != id}.map{$0.name.lowercased()}),base = String(raw.prefix(55))
        if !taken.contains(base.lowercased()) {return base}
        var n = 2;while taken.contains("\(base) \(n)".lowercased()) {n += 1};return "\(base) \(n)"
    }
    var teamName:String {var n = teams.count+1;while teams.contains(where:{$0.name==tr("Grupa \(n)")}) {n += 1};return tr("Grupa \(n)")}
    // A new group of these clips. Each of them leaves the group it was in.
    @discardableResult mutating func group(_ ids:Set<UUID>,_ raw:String = "",_ grade:Grade = Grade()) throws->UUID {
        let mine = painted.filter{ids.contains($0.id)}
        guard !mine.isEmpty else {throw Failure.message(tr("Zaznacz ujęcia albo przebitki do grupy."))}
        let name = Proposal.text(raw,60),t = Team(name:free(name.isEmpty ? teamName:name),grade:grade)
        teams.append(t);each(ids){$0.team = t.id};tidyTeams()
        guard teams.count<=Team.most else {throw Failure.message(tr("Film może mieć najwyżej \(Team.most) grup koloru."))}
        return t.id
    }
    mutating func join(_ ids:Set<UUID>,_ team:UUID?) {
        guard team==nil || teams.contains(where:{$0.id==team}) else {return}
        each(ids){$0.team = team};tidyTeams()
    }
    mutating func rename(_ team:UUID,_ raw:String) {
        let name = Proposal.text(raw,60);guard !name.isEmpty,let i = teams.firstIndex(where:{$0.id==team}) else {return}
        teams[i].name = free(name,except:team)
    }
    // Groups that came with copied clips. One that is already here stays as it is now.
    mutating func welcome(_ all:[Team]) {
        for t in all where !teams.contains(where:{$0.id==t.id}) {var t = t;t.name = free(t.name);teams.append(t)}
        let ids = Set(teams.map{$0.id})
        for i in clips.indices where clips[i].team.map({!ids.contains($0)}) ?? false {clips[i].team = nil}
        for i in layers.indices where layers[i].clip.team.map({!ids.contains($0)}) ?? false {layers[i].clip.team = nil}
        tidyTeams()
    }
    // Did a clip get another shared colour? Names do not count.
    func regrouped(_ c:Clip,since o:Project)->Bool {
        guard let old = o.painted.first(where:{$0.id==c.id}) else {return false}
        return o.shared(old) != shared(c)
    }
    // The groups of some clips as they were in an older montage.
    mutating func reteam(_ old:Project,_ pairs:[(now:UUID,was:Clip)]) {
        for id in Set(pairs.compactMap{$0.was.team}) {
            guard let t = old.teams.first(where:{$0.id==id}) else {continue}
            if let i = teams.firstIndex(where:{$0.id==id}) {teams[i].grade = t.grade;teams[i].off = t.off} else {teams.append(t)}
        }
        for p in pairs {each([p.now]){$0.team = p.was.team}}
        tidyTeams()
    }
    // What a group changes on one clip, for the marks on the timeline.
    func painted(_ a:Clip,_ b:Clip,what new:Project)->[String] {shared(a) == new.shared(b) ? []:["kolor grupy"]}
}
