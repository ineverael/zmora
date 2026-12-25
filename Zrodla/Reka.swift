import SwiftUI

// What the user holds while dragging a piece of film. It lives apart from the montage, so the window does not redraw with every step of the mouse.
@MainActor final class Hand:ObservableObject {
    static let shared=Hand()
    struct Held {var clip:Clip,sound:Bool,label:String,width:Double,height:Double,grip:Double}
    @Published private(set) var held:Held?
    @Published private(set) var point=CGPoint.zero
    @Published var say=""
    // Panes of the split screen that take a dropped piece, in the coordinates of the window.
    var panes:[Int:CGRect]=[:]
    @Published private(set) var over:Int?
    var window=CGPoint.zero
    func take(_ h:Held) {held=h;NSCursor.closedHand.push()}
    func move(_ p:CGPoint) {
        point=p;let n=held?.sound==true ? nil:panes.first{$0.value.contains(p)}?.key
        if n != over {over=n}
    }
    func leave() {if held != nil {NSCursor.pop()};held=nil;over=nil;say=""}
}
struct HeldView:View {
    @ObservedObject var hand=Hand.shared
    var body:some View {
        GeometryReader {g in
            let zero=g.frame(in:.global).origin
            if let h=hand.held {
                VStack(alignment:.leading,spacing:4) {
                    ZStack(alignment:.topLeading) {
                        Color(red:0.22,green:0.27,blue:0.32)
                        if h.sound {Wave(clip:h.clip)} else {Strip(clip:h.clip,width:h.width,height:h.height)}
                        Text(h.label).font(.system(size:11,weight:.bold)).foregroundColor(Color(white:0.05)).padding(.horizontal,5).padding(.vertical,1).background(RoundedRectangle(cornerRadius:3).fill(Color.copper)).padding(3)
                    }.frame(width:h.width,height:h.height).clipShape(RoundedRectangle(cornerRadius:5))
                    .overlay(RoundedRectangle(cornerRadius:5).stroke(Color.copper,lineWidth:2)).shadow(color:.black.opacity(0.75),radius:12,y:7).rotationEffect(.degrees(-1.5))
                    if !hand.say.isEmpty {Text(hand.say).font(.small.weight(.medium)).padding(.horizontal,7).padding(.vertical,3).background(Capsule().fill(Color.black.opacity(0.85))).overlay(Capsule().stroke(Color.copper.opacity(0.7),lineWidth:1)).fixedSize()}
                }.offset(x:hand.point.x-zero.x-h.grip,y:hand.point.y-zero.y-h.height*0.6).transition(.opacity)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
// Single keys that work on the montage. A field being typed in, a sheet, another window and tapping the rhythm keep them.
struct Keys:NSViewRepresentable {
    let s:Studio
    final class Catcher:NSView {
        var s:Studio?,watch:Any?,clicks:Any?
        override func hitTest(_ p:NSPoint)->NSView? {nil}
        override func viewDidMoveToWindow() {
            for w in [watch,clicks].compactMap({$0}) {NSEvent.removeMonitor(w)}
            watch=nil;clicks=nil
            guard window != nil else {return}
            watch=NSEvent.addLocalMonitorForEvents(matching:.keyDown){[weak self] e in
                guard let self,let s=self.s,let w=self.window,e.window===w,w.attachedSheet==nil,e.modifierFlags.intersection([.command,.control,.option]).isEmpty else {return e}
                // No message starts with a space, so in an empty chat the space bar still plays the film.
                if e.keyCode==49,let a=w.firstResponder as? ChatField.Area,a.string.isEmpty,!a.hasMarkedText() {
                    var mine=false;MainActor.assume{mine=Keys.play(e,s)};return mine ? nil:e
                }
                guard !((w.firstResponder as? NSText)?.isEditable ?? false) else {return e}
                var mine=false;MainActor.assume{mine=Keys.act(e,s)};return mine ? nil:e
            }
            // A click outside a field of many lines ends typing there. Such a field does not let the keyboard go by itself.
            clicks=NSEvent.addLocalMonitorForEvents(matching:.leftMouseDown){[weak self] e in
                if let w=self?.window,e.window===w,w.attachedSheet==nil,let t=w.firstResponder as? NSTextView,t.isEditable,!t.isFieldEditor,
                   !(t.enclosingScrollView ?? t).bounds.contains((t.enclosingScrollView ?? t).convert(e.locationInWindow,from:nil)) {w.makeFirstResponder(nil)}
                return e
            }
        }
        deinit {for w in [watch,clicks].compactMap({$0}) {NSEvent.removeMonitor(w)}}
    }
    func makeNSView(context:Context)->Catcher {let v=Catcher();v.s=s;return v}
    func updateNSView(_ v:Catcher,context:Context) {v.s=s}
    @MainActor static func play(_ e:NSEvent,_ s:Studio)->Bool {
        guard !Typing.shared.on,s.tapping==nil,s.ready,!s.busy else {return false}
        if !e.isARepeat {if s.sourceViewer.inline {s.sourceViewer.toggle()} else {s.toggle()}}
        return true
    }
    @MainActor static func act(_ e:NSEvent,_ s:Studio)->Bool {
        guard !Typing.shared.on,s.tapping==nil,!s.sourceViewer.inline,s.ready,!s.busy else {return false}
        let far=e.modifierFlags.contains(.shift)
        switch e.keyCode {
        case 123:s.step(far ? -10:-1);return true
        case 124:s.step(far ? 10:1);return true
        case 53 where Tools.shared.tool == .blade:Tools.shared.take(.plain);return true
        default:break
        }
        guard !far else {return false}
        switch (e.charactersIgnoringModifiers ?? "").lowercased() {
        case "j":if !e.isARepeat {s.shuttle(-1)}
        case "k":s.pause()
        case "b":Tools.shared.take(.blade)
        case "a":Tools.shared.take(.plain)
        case "l":if !e.isARepeat {s.shuttle(1)}
        case "q":if !e.isARepeat {s.edit(.first)}
        case "w":if !e.isARepeat {s.edit(.last)}
        default:return false
        }
        return true
    }
}
extension Studio {
    // Whole frames, always exactly on one.
    func step(_ n:Int) {
        pause();let f=Double(project.fps)
        seek(min(max(0,project.length-1/f),((position*f).rounded()+Double(n))/f));index=project.index(at:position) ?? index
    }
    // Every press in the same direction doubles the speed, up to eight times.
    func shuttle(_ way:Int) {
        guard ready,let item=player.currentItem else {return}
        sourceViewer.stop()
        let now=playing ? Double(player.rate):0,fresh=now*Double(way)<=0
        var r=fresh ? Double(way):min(8,abs(now)*2)*Double(way)
        if way>0,fresh,position>=project.length-0.01 {seek(0)}
        if way<0,position<=0.01 {return}
        if r < -1,!item.canPlayFastReverse {r = -1};if r<0,!item.canPlayReverse {step(-1);return}
        if r>2,!item.canPlayFastForward {r=2}
        player.rate=Float(r);playing=true
    }
}
