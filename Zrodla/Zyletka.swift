import SwiftUI

// The tool in the hand on the timeline, and where the blade would cut. The place lives apart, so the timeline does not redraw with every step of the mouse.
@MainActor final class Tools:ObservableObject {
    enum Tool:CaseIterable {case plain,blade,slip,roll}
    static let shared=Tools()
    @Published private(set) var tool=Tool.plain
    let edge=Edge()
    @MainActor final class Edge:ObservableObject {@Published var at:Double?}
    func take(_ t:Tool) {
        guard t != tool else {return}
        tool=t;if t != .blade {leave()}
    }
    func aim(_ t:Double) {Blade.cursor.set();if edge.at != t {edge.at=t}}
    func leave() {if edge.at != nil {edge.at=nil;NSCursor.arrow.set()}}
}
struct BladeLine:View {
    @ObservedObject var edge=Tools.shared.edge
    let unit:Double,top:Double
    var body:some View {
        if let t=edge.at {Rectangle().fill(Color.white).frame(width:1.5).shadow(color:.black,radius:2).padding(.top,top).offset(x:t*unit-0.75).allowsHitTesting(false).accessibilityHidden(true)}
    }
}
// A razor blade: the double-edged kind, with a slot in the middle.
struct Blade:Shape {
    func path(in r:CGRect)->Path {
        let w=r.width,h=r.height,cut=min(w,h)*0.16
        func p(_ x:Double,_ y:Double)->CGPoint {CGPoint(x:r.minX+x*w,y:r.minY+y*h)}
        var q=Path()
        q.addLines([p(0.14,0),p(0.86,0),p(0.86,0.16),p(1,0.24),p(1,0.76),p(0.86,0.84),p(0.86,1),p(0.14,1),p(0.14,0.84),p(0,0.76),p(0,0.24),p(0.14,0.16)]);q.closeSubpath()
        q.addRoundedRect(in:CGRect(x:r.midX-cut/2,y:r.minY+h*0.2,width:cut,height:h*0.6),cornerSize:CGSize(width:cut/2,height:cut/2))
        q.addEllipse(in:CGRect(x:r.midX-cut*0.95,y:r.midY-cut*0.95,width:cut*1.9,height:cut*1.9))
        return q
    }
    // The blade hangs to the right of the line, so the place of the cut stays in sight.
    @MainActor static let cursor:NSCursor={
        let i=NSImage(size:NSSize(width:30,height:24),flipped:true){_ in
            guard let c=NSGraphicsContext.current?.cgContext else {return false}
            let p=Blade().path(in:CGRect(x:12,y:2,width:14,height:20)).cgPath
            c.addPath(p);c.setStrokeColor(.black);c.setLineWidth(2.5);c.strokePath()
            c.addPath(p);c.setFillColor(.white);c.fillPath(using:.evenOdd)
            return true
        }
        return NSCursor(image:i,hotSpot:NSPoint(x:5,y:12))
    }()
}
