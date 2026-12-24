import Foundation

// Decides whether a turn of the mouse wheel belongs to the knob under the pointer or to the panel that scrolls.
struct Spin {
    // Magic Mouse and trackpad tell where a move begins and when it only glides. A wheel gives separate notches.
    enum Beat {case began,going,glide,notch}
    enum Owner:Equatable {case panel,knob(UUID),nobody}
    static let rest = 0.35,gap = 0.3
    private(set) var over:(id:UUID,since:Double)?
    private var owner = Owner.panel,last = -10.0,place:CGPoint?
    mutating func enter(_ id:UUID,at t:Double) {over = (id,t)}
    mutating func leave(_ id:UUID) {
        if over?.id==id {over = nil}
        if owner == .knob(id) {owner = .nobody}
    }
    // The pointer has to rest on the knob first. A knob that came under a still pointer, because the panel moved, does not count.
    func ready(at t:Double,mouse:CGPoint)->UUID? {
        guard let o = over,t-o.since>=Spin.rest else {return nil}
        if let p = place,hypot(p.x-mouse.x,p.y-mouse.y)<3 {return nil}
        return o.id
    }
    mutating func take(_ b:Beat,at t:Double,mouse:CGPoint)->Owner {
        if b == .began || (b == .notch && t-last>Spin.gap) {
            owner = ready(at:t,mouse:mouse).map{.knob($0)} ?? .panel
        }
        last = t
        if owner == .panel {place = mouse;return .panel}
        return b == .glide ? .nobody:owner
    }
    // Part of the whole range. Forward is always more, whatever the direction of scrolling set in macOS.
    static func step(_ d:Double,precise:Bool,inverted:Bool,slow:Bool)->Double {
        let v = precise ? d/500:min(5,max(-5,d))*0.02
        return (inverted ? -v:v)/(slow ? 4:1)
    }
}
