import Foundation

// Sizes of the panels as the user set them. What is shown also depends on the window, so a small window never spoils them.
struct Panels:Codable,Equatable {
    enum Side:CaseIterable {case library,inspector,timeline,clips}
    var library = 242.0
    var inspector = 306.0
    var timeline = 190.0    // height of the tracks
    var clips = 175.0       // height of the list below the library
    static let picture = CGSize(width:460,height:250)   // the preview never gets smaller
    static let chrome = 166.0                            // toolbar, status line and the timeline's buttons
    static let key = "panels"
    static func limits(_ s:Side)->ClosedRange<Double> {
        switch s {
        case .library:return 200...640
        case .inspector:return 290...560
        case .timeline:return 110...700
        case .clips:return 80...600
        }
    }
    subscript(_ s:Side)->Double {
        get {switch s {case .library:return library;case .inspector:return inspector;case .timeline:return timeline;case .clips:return clips}}
        set {switch s {case .library:library=newValue;case .inspector:inspector=newValue;case .timeline:timeline=newValue;case .clips:clips=newValue}}
    }
    private static func held(_ v:Double,_ s:Side,_ room:Double)->Double {
        let l=limits(s);return max(l.lowerBound,min(v.isFinite ? v:Panels()[s],l.upperBound,room))
    }
    // The sizes that fit in a window. The library gives way first.
    func fit(_ w:CGSize)->Panels {
        var p=self
        p.inspector=Panels.held(inspector,.inspector,w.width-Panels.picture.width-Panels.limits(.library).lowerBound-2)
        p.library=Panels.held(library,.library,w.width-Panels.picture.width-p.inspector-2)
        p.timeline=Panels.held(timeline,.timeline,w.height-Panels.chrome-Panels.picture.height)
        p.clips=Panels.held(clips,.clips,w.height-Panels.chrome-p.timeline-190)
        return p
    }
    // One border moved. The neighbour across the preview keeps its size.
    func moved(_ s:Side,to v:Double,_ w:CGSize)->Panels {
        let now=fit(w)
        var room=Double.infinity
        if s == .library {room=w.width-Panels.picture.width-now.inspector-2}
        if s == .inspector {room=w.width-Panels.picture.width-now.library-2}
        var p=self
        p[s]=Panels.held(v,s,room)
        p[s]=p.fit(w)[s];return p
    }
    static func read(_ d:UserDefaults = .standard)->Panels {d.data(forKey:key).flatMap{try? JSONDecoder().decode(Panels.self,from:$0)} ?? Panels()}
    func save(_ d:UserDefaults = .standard) {if let v=try? JSONEncoder().encode(self) {d.set(v,forKey:Panels.key)}}
}
