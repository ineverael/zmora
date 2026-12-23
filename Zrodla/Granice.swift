import SwiftUI

// A border between two panels. Drag to resize, double-click for the standard size.
struct Border:View {
    let side:Panels.Side
    @Binding var panels:Panels
    let window:CGSize
    @State private var lit=false
    private var upright:Bool {side == .library || side == .inspector}
    var body:some View {
        Rule(vertical:upright).overlay{
            ZStack {
                if lit {Rectangle().fill(Color.copper).frame(width:upright ? 3:nil,height:upright ? nil:3).allowsHitTesting(false)}
                BorderGrip(upright:upright,start:{panels.fit(window)[side]},
                           move:{panels=panels.moved(side,to:$0,window)},end:{panels.save()},
                           reset:{panels[side]=Panels()[side];panels.save()},lit:{lit=$0},grows:side == .library ? 1:-1)
            }.frame(width:upright ? 9:nil,height:upright ? nil:9)
        }.zIndex(5).help(tr("Przeciągnij, aby zmienić rozmiar. Dwuklik przywraca domyślny."))
    }
}
private struct BorderGrip:NSViewRepresentable {
    let upright:Bool
    let start:()->Double
    let move:(Double)->Void
    let end:()->Void
    let reset:()->Void
    let lit:(Bool)->Void
    let grows:Double    // 1: moving right makes the panel larger
    final class Grip:NSView {
        var owner:BorderGrip?
        private var from:(NSPoint,Double)?
        private var inside=false
        override var mouseDownCanMoveWindow:Bool {false}
        override func acceptsFirstMouse(for e:NSEvent?)->Bool {true}
        override func resetCursorRects() {addCursorRect(bounds,cursor:owner?.upright == true ? .resizeLeftRight:.resizeUpDown)}
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect:bounds,options:[.mouseEnteredAndExited,.activeInKeyWindow],owner:self))
        }
        override func mouseEntered(with e:NSEvent) {inside=true;owner?.lit(true)}
        override func mouseExited(with e:NSEvent) {inside=false;if from==nil {owner?.lit(false)}}
        override func mouseDown(with e:NSEvent) {
            if e.clickCount==2 {from=nil;owner?.reset();return}
            from=(e.locationInWindow,owner?.start() ?? 0);owner?.lit(true)
        }
        override func mouseDragged(with e:NSEvent) {
            guard let (p,size)=from,let o=owner else {return}
            // Window coordinates run upwards, so a border moved up makes the lower panel larger.
            let d=o.upright ? (e.locationInWindow.x-p.x)*o.grows:e.locationInWindow.y-p.y
            (o.upright ? NSCursor.resizeLeftRight:.resizeUpDown).set()
            o.move(size+d)
        }
        override func mouseUp(with e:NSEvent) {
            if from != nil {from=nil;owner?.end()}
            if !inside {owner?.lit(false)}
        }
    }
    func makeNSView(context:Context)->Grip {let v=Grip();v.owner=self;v.setAccessibilityRole(.splitter);return v}
    func updateNSView(_ v:Grip,context:Context) {v.owner=self}
}
