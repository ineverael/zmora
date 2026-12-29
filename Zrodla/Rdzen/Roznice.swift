import Foundation

// A proposal in parts, so the user can take its cuts and leave its colour.
extension Change {
    enum Part:String,CaseIterable {
        case shots,cuts,colour,effects,frame,sound,text,export
        var title:String {
            switch self {
            case .shots:return tr("Dodane i zamienione ujęcia")
            case .cuts:return tr("Cięcia i prędkość")
            case .colour:return tr("Kolor i styl")
            case .effects:return tr("Efekty")
            case .frame:return tr("Kadr i format")
            case .sound:return tr("Dźwięk i muzyka")
            case .text:return tr("Napisy, przejścia i pasy")
            case .export:return tr("Ustawienia eksportu")
            }
        }
    }
    var part:Part {
        switch self {
        case .remove,.drop,.speed,.blur,.smooth:return .cuts
        case .grade,.trackShape:return .colour
        case .sound,.ambient,.silence,.tempo,.music:return .sound
        case .frame,.format,.rate,.track:return .frame
        case .add,.split,.unsplit:return .shots
        case .title,.untitle,.join,.mark:return .text
        case .more(let x):
            switch x {
            case .shared,.style,.keepStyle,.keepLook,.wearLook,.even,.sky:return .colour
            case .frameEnd,.steady,.place,.turn,.lock,.fragment:return .frame
            case .wind,.duck,.guide,.metro,.song,.sound:return .sound
            case .swap,.replace,.erase,.unerase,.row:return .shots
            case .curve,.slide,.roll:return .cuts
            case .bars,.unbars:return .text
            case .trick,.untrick:return .effects
            case .preset,.group,.copy:return .shots
            case .order,.cut,.edges:return .cuts
            case .unsound,.detach:return .sound
            case .subtitles,.unmark:return .text
            case .delivery:return .export
            }
        }
    }
}
extension Proposal {
    var parts:[Change.Part] {let all = Set(changes.map{$0.part});return Change.Part.allCases.filter(all.contains)}
    // The same proposal with only some of its parts. It is worked out from the beginning, so what is left is always a proper montage.
    func taking(_ some:Set<Change.Part>) throws->Proposal {
        guard !some.isEmpty else {throw Failure.message(tr("Zaznacz co najmniej jedną część."))}
        if Set(parts).isSubset(of:some) {return self}
        var p = try Proposal(title:title,reason:reason,changes:changes.filter{some.contains($0.part)},reach:reach)
        p.id = id;return p
    }
}
// One thing that a proposal does, with its place on the timeline as it is now.
struct Planned:Identifiable,Equatable {
    enum Kind:String {case added = "dodane",changed = "zmienione",removed = "usunięte"}
    enum Row:Equatable {case item(UUID),clips,over,sound}   // on something that is there, or new in one of the rows
    let id:Int
    let kind:Kind
    let row:Row
    let from:Double,to:Double
    let text:String
}
extension Project {
    func differences(to new:Project)->[Planned] {
        var out:[Planned] = []
        func add(_ k:Planned.Kind,_ r:Planned.Row,_ a:Double,_ b:Double,_ t:String) {out.append(Planned(id:out.count,kind:k,row:r,from:max(0,a),to:max(a,b),text:t))}
        let mine = Dictionary(clips.enumerated().map{($1.id,$0)}){a,_ in a}
        // Every clip of the new montage and the clip it was cut from.
        var owner:[Int?] = [],last:Int?
        for c in new.clips {
            if let i = mine[c.id] {last = i}
            else if let l = last,clips[l].path==c.path,c.start>=clips[l].start-0.002,c.end<=clips[l].end+0.002 {} else {last = nil}
            owner.append(last)
        }
        // A moment of the new montage, told in the time of the old one.
        func back(_ t:Double)->Double {
            for (k,c) in new.clips.enumerated() {
                let a = new.offset(k);guard t<a+c.length+0.0005 else {continue}
                if let i = owner[k],clips[i].path==c.path {let s = min(clips[i].end,max(clips[i].start,c.source(at:min(c.length,max(0,t-a)))));return offset(i)+clips[i].moment(of:s)}
                return owner[..<k].last{$0 != nil}.flatMap{$0}.map{offset($0)+clips[$0].length} ?? 0
            }
            return length
        }
        let order = new.clips.compactMap{mine[$0.id]},was = clips.indices.filter{Set(order).contains($0)}
        let moved = Set(zip(order,was).filter{$0 != $1}.map{$0.0})
        for (i,c) in clips.enumerated() {
            let at = offset(i),here = new.clips.indices.filter{owner[$0]==i}
            if here.isEmpty,new.layers.contains(where:{$0.clip.id==c.id}) {add(.changed,.item(c.id),at,at+c.length,"Zmiana: ścieżka");continue}
            guard !here.isEmpty else {add(.removed,.item(c.id),at,at+c.length,"Usunięte ujęcie");continue}
            if new.clips[here[0]].path != c.path {add(.changed,.item(c.id),at,at+c.length,"Inny film w tym miejscu");continue}
            var edge = 0.0
            for k in here {
                let n = new.clips[k],a = max(0,min(c.length,c.moment(of:max(c.start,min(c.end,n.start))))),b = max(a,min(c.length,c.moment(of:max(c.start,min(c.end,n.end)))))
                if a-edge>0.01 {add(.removed,.item(c.id),at+edge,at+a,"Wycięte "+Planned.seconds(a-edge))}
                edge = b
                var what = Planned.words(c.part(a,b),n,whole:here.count==1 && a<0.01 && c.length-b<0.01)+painted(c,n,what:new)
                if moved.contains(i) {what.insert("miejsce",at:0)}
                if !what.isEmpty {add(.changed,.item(c.id),at+a,at+b,"Zmiana: "+what.joined(separator:", "))}
            }
            if c.length-edge>0.01 {add(.removed,.item(c.id),at+edge,at+c.length,"Wycięte "+Planned.seconds(c.length-edge))}
        }
        // New clips stand where they come in. At the end they get room of their own.
        var room = length
        for (k,c) in new.clips.enumerated() where owner[k]==nil && !layers.contains(where:{$0.clip.id==c.id}) {
            if owner[k...].contains(where:{$0 != nil}) {let t = back(new.offset(k)+0.0001);add(.added,.over,t,t+c.length,"Nowe ujęcie "+Planned.seconds(c.length))}
            else {add(.added,.clips,room,room+c.length,"Nowe ujęcie "+Planned.seconds(c.length));room += c.length}
        }
        func shares(_ a:Clip,_ b:Clip)->Bool {a.path==b.path && a.start<b.end-0.01 && b.start<a.end-0.01}
        for l in layers {
            guard let (at,c) = visible(l) else {continue}
            if new.clips.contains(where:{$0.id==l.clip.id}) {add(.changed,.item(l.id),at,at+c.length,"Zmiana: ścieżka");continue}
            let word = l.kind == .video ? "Przebitka":"Dźwięk"
            if let n = new.layers.first(where:{$0.id==l.id}) {
                var what = Planned.words(l.clip,n.clip,whole:true)+painted(l.clip,n.clip,what:new)
                if abs(l.clip.start-n.clip.start)>0.002 || abs(l.clip.end-n.clip.end)>0.002 {what.append("długość")}
                if l.duck != n.duck {what.append("ściszanie pod mową")};if l.guide != n.guide {what.append("tylko do montażu")}
                if l.off != n.off || l.locked != n.locked || (n.row != nil && rows(l.kind)[l.id] != new.rows(n.kind)[n.id]) {what.append("ścieżka")}
                if abs(origin(l)-back(new.origin(n)))>0.05,l.anchor != n.anchor || l.at != n.at {what.append("miejsce")}
                if !what.isEmpty {add(.changed,.item(l.id),at,at+c.length,"Zmiana: "+what.joined(separator:", "))}
            } else if !new.layers.contains(where:{$0.kind==l.kind && shares($0.clip,l.clip)}) {add(.removed,.item(l.id),at,at+c.length,word+" do usunięcia")}
        }
        for l in new.layers where !clips.contains(where:{$0.id==l.clip.id}) && !layers.contains(where:{$0.id==l.id || ($0.kind==l.kind && $0.pane==l.pane && shares($0.clip,l.clip))}) {
            guard let (at,c) = new.visible(l) else {continue}
            let a = back(at);add(.added,l.kind == .video ? .over:.sound,a,max(a+0.1,back(at+c.length)),l.kind == .video ? (l.pane==nil ? "Nowa przebitka":"Podział ekranu"):(new.sort(l) == .muzyka ? "Nowa muzyka":"Nowy dźwięk"))
        }
        func pinned(_ id:UUID,_ old:(from:Double,to:Double)?,_ now:(from:Double,to:Double)?,_ same:Bool,_ word:String) {
            if let o = old {
                if now==nil {add(.removed,.item(id),o.from,o.to,word+" do usunięcia")} else if !same {add(.changed,.item(id),o.from,o.to,"Zmiana: "+word.lowercased())}
            } else if let n = now {let a = back(n.from);add(.added,.over,a,max(a+0.1,back(n.to)),word)}
        }
        for t in titles {let n = new.titles.first{$0.id==t.id};pinned(t.id,shown(t),n.flatMap{new.shown($0)},n==t,"Napis")}
        for t in new.titles where !titles.contains(where:{$0.id==t.id}) {pinned(t.id,nil,new.shown(t),false,"Napis „"+String(t.line.prefix(30))+"”")}
        for b in bars {let n = new.bars.first{$0.id==b.id};pinned(b.id,shown(b),n.flatMap{new.shown($0)},n==b,"Pasy kinowe")}
        for b in new.bars where !bars.contains(where:{$0.id==b.id}) {pinned(b.id,nil,new.shown(b),false,"Pasy kinowe")}
        return out
    }
}
extension Planned {
    static func short(_ v:Double)->String {String(format:"%.2f",v).replacingOccurrences(of:".",with:comma)}
    static func seconds(_ t:Double)->String {String(format:"%.1f s",t).replacingOccurrences(of:".",with:comma)}
    // What differs between a clip as it would be after bare cuts and as it is proposed.
    static func words(_ a:Clip,_ b:Clip,whole:Bool)->[String] {
        var w:[String] = []
        func near(_ x:Double,_ y:Double)->Bool {abs(x-y)<0.002}
        if !near(a.speed,b.speed) || !near(a.speedEnd,b.speedEnd) || a.knots != b.knots || a.smooth != b.smooth {w.append("prędkość")}
        if !Blur.same(a,b) {w.append("rozmycie")}
        // The same looks at every point, wherever a point stands.
        func alike(_ a:Clip,_ b:Clip)->Bool {(a.stops+b.stops).allSatisfy{s in Proposal.differences(a.look(at:s.part*a.length),b.look(at:s.part*b.length)).isEmpty}}
        // Colour that changes over time is worked out again at every cut, so tiny differences do not count.
        if a.worn != b.worn || !Proposal.differences(a.grade,b.grade).isEmpty || !Proposal.differences(a.gradeEnd ?? a.grade,b.gradeEnd ?? b.grade).isEmpty || a.even != b.even || !alike(a,b) {w.append("kolor")}
        func alike(_ x:[String:Framing],_ y:[String:Framing])->Bool {Set(x.keys).union(y.keys).allSatisfy{k in guard let p = x[k],let q = y[k] else {return false};return p.fit==q.fit && near(p.zoom,q.zoom) && near(p.x,q.x) && near(p.y,q.y)}}
        if !alike(a.frames,b.frames) || !alike(a.ends,b.ends) || a.steady != b.steady || a.gyro != b.gyro || a.trail != b.trail || a.frameFollows != b.frameFollows {w.append("kadr")}
        if a.spots != b.spots {w.append("transformacja")}
        if a.sky != b.sky {w.append("niebo")}
        if a.volume != b.volume || a.muted != b.muted || a.wind != b.wind || (whole && (!near(a.fadeIn,b.fadeIn) || !near(a.fadeOut,b.fadeOut))) {w.append("dźwięk")}
        if a.tricks != b.tricks {w.append("efekty")}
        if a.erased != b.erased {w.append("usunięty obiekt")}
        if whole && a.join != b.join || (!whole && b.join != nil && a.join != b.join) {w.append("przejście")}
        return w
    }
}
