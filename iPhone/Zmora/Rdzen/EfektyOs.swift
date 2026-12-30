import Foundation

// Effects as pieces of the timeline. An effect belongs to a clip, so that cuts and speed never move it away from its picture.
// One piece may go over many clips next to each other: they then carry the same name in „bar”.
struct TrickBar {
    let id:UUID,kind:Trick.Kind
    var clips:Range<Int>
    let from:Double
    var to:Double
    var loose:Bool          // reaches the end of its last clip, so it can go on in the next one
}
extension Trick {
    static let shortest = 0.1
    // Happens at moments, so it stays with one clip.
    var bound:Bool {kind.short || !hits.isEmpty}
    // A new effect. A short one takes only as much of the timeline as it is seen.
    static func fresh(_ k:Kind,_ c:Clip)->Trick {
        var t = Trick(k);if k.short,c.length>1 {t.to = c.source(at:0.6)}
        return t
    }
}
extension Clip {
    // Where the effect is seen, in the clip's own time. Nothing means that the edge goes with the edge of the clip.
    func section(_ t:Trick)->(from:Double?,to:Double?)? {
        if let a = t.from,a>=end-0.0005 {return nil}
        if let b = t.to,b<=start+0.0005 {return nil}
        return (t.from.flatMap{$0<=start+0.0005 ? nil:moment(of:$0)},t.to.flatMap{$0>=end-0.0005 ? nil:moment(of:$0)})
    }
    // The name of a piece that has never been touched. It is always the same for the same clip.
    func barName(_ k:Trick.Kind)->UUID {
        var b = id.uuid;b.15 ^= 0xA5;b.14 ^= UInt8(Trick.Kind.allCases.firstIndex(of:k)!+1);return UUID(uuid:b)
    }
    mutating func nameTricks() {for i in tricks.indices where tricks[i].bar==nil {tricks[i].bar = barName(tricks[i].kind)}}
}
extension Project {
    var trickBars:[TrickBar] {
        var out:[TrickBar] = [],last:[Trick.Kind:Int] = [:],used = Set<UUID>(),at = 0.0
        for (i,c) in clips.enumerated() {
            for t in c.tricks {
                guard let s = c.section(t) else {continue}
                let a = at+(s.from ?? 0),b = at+(s.to ?? c.length),open = s.to==nil && !t.bound
                if let k = last[t.kind],let name = t.bar,s.from==nil,!t.bound,out[k].loose,out[k].clips.upperBound==i,out[k].id==name {
                    out[k].clips = out[k].clips.lowerBound..<i+1;out[k].to = b;out[k].loose = open;continue
                }
                var id = t.bar ?? c.barName(t.kind);if used.contains(id) {id = c.barName(t.kind)}
                guard used.insert(id).inserted else {continue}
                last[t.kind] = out.count;out.append(TrickBar(id:id,kind:t.kind,clips:i..<i+1,from:a,to:b,loose:open))
            }
            at += c.length
        }
        return out
    }
    func trickBar(_ id:UUID)->TrickBar? {trickBars.first{$0.id==id}}
    // Free place for a piece: up to the clips that have such an effect already, or no room for one more.
    private func room(_ b:TrickBar)->(low:Double,high:Double) {
        guard let t = clips[b.clips.lowerBound].trick(b.kind) else {return (b.from,b.to)}
        if !t.hits.isEmpty {return (offset(b.clips.lowerBound),offset(b.clips.upperBound))}
        func shut(_ i:Int)->Bool {clips[i].trick(b.kind) != nil || clips[i].tricks.count>=Trick.most}
        let low = (0..<b.clips.lowerBound).last(where:shut).map{$0+1} ?? 0,high = (b.clips.upperBound..<clips.count).first(where:shut) ?? clips.count
        return (offset(low),offset(high))
    }
    private mutating func layTrick(_ b:TrickBar,_ a:Double,_ z:Double) {
        guard let like = clips[b.clips.lowerBound].trick(b.kind) else {return}
        var hits:[Int:[Double]] = [:]
        for i in b.clips {hits[i] = clips[i].trick(b.kind)?.hits;clips[i].tricks.removeAll{$0.kind==b.kind}}
        var at = 0.0,done = false
        for i in clips.indices {
            let long = clips[i].length,p = max(a,at)-at,q = min(z,at+long)-at;at += long
            guard q-p>0.02,!(done && like.bound) else {continue}
            var t = like;t.bar = b.id;t.hits = hits[i] ?? []
            t.from = p<0.02 ? nil:clips[i].source(at:p);t.to = q>long-0.02 ? nil:clips[i].source(at:q)
            if clips[i].tricks.count<Trick.most {clips[i].tricks.append(t)};done = true
        }
    }
    mutating func moveTrick(_ id:UUID,to t:Double) {
        guard let b = trickBar(id),let x = clips[b.clips.lowerBound].trick(b.kind),x.hits.isEmpty else {return}
        let (low,high) = room(b),long = b.to-b.from;guard high-low>=long-0.001 else {return}
        var a = max(low,min(t,high-long)),z = a+long
        // What happens once lies whole in the clip where it begins.
        if x.bound,let i = index(at:a) {
            let from = offset(i),end = offset(i+1);guard end-from>=Trick.shortest else {return}
            if z>end {a = max(from,end-long);z = end}
        }
        layTrick(b,a,z)
    }
    mutating func trimTrick(_ id:UUID,_ e:Edge,to t:Double) {
        guard let b = trickBar(id),let x = clips[b.clips.lowerBound].trick(b.kind) else {return}
        var (low,high) = room(b);if x.bound {low = max(low,offset(b.clips.lowerBound));high = min(high,offset(b.clips.upperBound))}
        let least = min(Trick.shortest,b.to-b.from)
        if e == .start {layTrick(b,max(low,min(t,b.to-least)),b.to)} else {layTrick(b,b.from,min(high,max(t,b.from+least)))}
    }
    mutating func dropTrick(_ id:UUID) {
        guard let b = trickBar(id) else {return}
        for i in b.clips {clips[i].tricks.removeAll{$0.kind==b.kind}}
    }
    // The same effect on every clip. What lasts becomes one piece.
    mutating func spreadTrick(_ i:Int,_ k:Trick.Kind) {
        guard clips.indices.contains(i),let t = clips[i].trick(k) else {return}
        let one = !t.bound,name = t.bar ?? clips[i].barName(k)
        for n in clips.indices where n != i || one {
            var x = t;x.hits = [];x.from = nil;x.to = nil;x.bar = one ? name:nil
            if x.kind.short {x.to = Trick.fresh(k,clips[n]).to}
            clips[n].setTrick(x)
        }
    }
    // A change made on one clip of a piece counts for the whole piece.
    mutating func agreeTricks(_ i:Int,_ was:Project) {
        guard was.clips.indices.contains(i),clips.count==was.clips.count,was.clips[i].tricks != clips[i].tricks else {return}
        for b in was.trickBars where b.clips.count>1 && b.clips.contains(i) {
            let old = was.clips[i].trick(b.kind),new = clips[i].trick(b.kind)
            for n in b.clips where n != i {
                guard let new else {clips[n].tricks.removeAll{$0.kind==b.kind};continue}
                guard new != old,var x = clips[n].trick(b.kind) else {continue}
                x.power = new.power;x.side = new.side;x.behind = new.behind;x.blink = new.blink;x.dip = new.dip;clips[n].setTrick(x)
            }
        }
    }
}
