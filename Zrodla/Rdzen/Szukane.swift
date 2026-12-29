import Foundation
import CoreGraphics

// Places whose shape has to be found in every frame: an object under clicks, the sky, things at some distance.
extension Quest.Kind {
    // Written on the screen while it is looked for.
    var stage:String {switch self {case .object:return "Szukam obiektu w każdej klatce";case .sky:return "Szukam nieba w każdej klatce";case .depth:return "Liczę głębię w każdej klatce"}}
}
extension Area {
    // What has to be looked for. Nothing for shapes known from numbers, and for an object nobody clicked yet.
    var quest:Quest? {
        switch kind {
        case .sky:return .sky
        case .depth:return .depth
        case .object:return clicks.map{Quest(kind:.object,clicks:$0)}
        default:return nil
        }
    }
}
extension Clip {
    var quests:[Quest] {
        guard show==nil else {return []}
        var all:[Quest] = []
        if newSky != nil {all.append(.sky)}
        for g in grades {for m in g.masks where !m.off {for a in m.areas {if let q = a.quest,!all.contains(q) {all.append(q)}}}}
        return all
    }
    // Clicks are moments and places of one recording. On another film they would point at something else.
    mutating func forgetClicks() {
        if sky != nil {sky!.at = start}
        guard grades.contains(where:{$0.masks.contains{$0.areas.contains{$0.clicks != nil}}}) else {return}
        eachArea{$0.clicks = nil}
    }
}
extension Grade {
    // Written with something that versions with numbers up to 23 do not know.
    var charted:Bool {hues != nil || masks.contains{$0.grade.hues != nil || $0.areas.contains{[.object,.sky,.depth].contains($0.kind)}}}
}
extension Project {
    var charted:Bool {
        func on(_ c:Clip)->Bool {c.sky != nil || c.grades.contains{$0.charted} || c.worn?.style.grade.charted==true || c.looks.contains{$0.worn?.style.grade.charted==true || $0.tint.looks.contains{$0.charted}}}
        func on(_ p:Project)->Bool {p.teams.contains{$0.grade.charted} || (p.clips+p.library+p.layers.map{$0.clip}).contains(where:on)}
        return on(self) || past.contains{on($0.was)}
    }
    // Every piece of masks needed by this montage. Pieces of one object stay in the order in which they have to be made.
    func foundNeeds()->[FoundStore.Need] {
        var all:[FoundStore.Need] = [],known = Set<FoundStore.Need>()
        for c in clips+layers.filter({$0.kind == .video}).map({$0.clip}) {for q in c.quests {for n in FoundStore.needs(q,c,fps) where known.insert(n).inserted {all.append(n)}}}
        return all
    }
}
// The model of distance, opened once. Opening takes a while, so never on the main thread.
final class DepthShelf:@unchecked Sendable {
    static let shared = DepthShelf()
    private let lock = NSLock(),gate = NSLock()
    private var place:URL?,open:DepthModel?
    var folder:URL? {
        get {lock.lock();defer {lock.unlock()};return place}
        set {lock.lock();if place != newValue {open = nil};place = newValue;lock.unlock()}
    }
    var ready:Bool {lock.lock();let o = open != nil,f = place;lock.unlock();return o || f.map{DepthPackage(folder:$0).ready}==true}
    func model() throws->DepthModel? {
        gate.lock();defer {gate.unlock()}
        lock.lock();let known = open,f = place;lock.unlock()
        if let known {return known}
        guard let f,let m = try DepthPackage(folder:f).model() else {return nil}
        keep(m);return m
    }
    func keep(_ m:DepthModel?) {lock.lock();open = m;lock.unlock()}
}
extension GradeTable {
    // A point of the upright recorded picture, seen in the steadied one. back: the other way round. Points are parts of the picture from its top left corner.
    func calmed(_ id:UUID,_ p:CGPoint,at t:Double,part:Double,_ size:CGSize,_ turn:CGAffineTransform,back:Bool)->CGPoint {
        let whole = CGRect(origin:.zero,size:size).applying(turn),up = turn.concatenating(CGAffineTransform(translationX:-whole.minX,y:-whole.minY))
        let from = CGPoint(x:p.x*whole.width,y:p.y*whole.height).applying(up.inverted());var to = from
        if let g = glide(id) {
            let k = g.motion.lens.width/size.width,big = CGAffineTransform(scaleX:k,y:k),s = g.shown(t)
            func warp(_ q:CGPoint)->CGAffineTransform {big.concatenating(g.move(s,at:q.applying(big))).concatenating(big.inverted())}
            // Every line of the picture moves a little differently, so the way back is found step by step.
            if back {for _ in 0..<5 {to = from.applying(warp(to).inverted())}} else {to = from.applying(warp(from))}
        } else if let w = steady(id,part,size) {to = from.applying(back ? w.inverted():w)}
        else {return p}
        let q = to.applying(up);return CGPoint(x:q.x/whole.width,y:q.y/whole.height)
    }
}
