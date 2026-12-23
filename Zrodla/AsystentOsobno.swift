import SwiftUI

// The AI panel beside the main window. It stays above Zmora, but not above other programs.
@MainActor final class AssistantWindow:NSObject,NSWindowDelegate {
    let window:NSPanel
    private var closed:()->Void
    private var watch:[NSObjectProtocol]=[]
    init(_ s:Studio,closed:@escaping ()->Void) {
        self.closed=closed
        window=NSPanel(contentRect:NSRect(x:0,y:0,width:400,height:680),styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        super.init()
        window.title="Zmora • AI";window.isReleasedWhenClosed=false;window.hidesOnDeactivate=false;window.becomesKeyOnlyIfNeeded=false
        window.appearance=NSAppearance(named:.darkAqua);window.backgroundColor=NSColor(Color.ground)
        let view=NSHostingView(rootView:AssistantPage(s:s).studioLook());view.sizingOptions=[];window.contentView=view
        window.contentMinSize=NSSize(width:320,height:360)
        window.center();window.setFrameAutosaveName("LumoraAI");window.delegate=self
        level(NSApp?.isActive ?? true)
        for (name,on) in [(NSApplication.didBecomeActiveNotification,true),(NSApplication.didResignActiveNotification,false)] {
            watch.append(NotificationCenter.default.addObserver(forName:name,object:nil,queue:.main){[weak self] _ in Task {@MainActor [weak self] in self?.level(on)}})
        }
    }
    private func level(_ up:Bool) {window.level=up ? .floating:.normal}
    func show() {window.makeKeyAndOrderFront(nil)}
    // Closed by Zmora itself, so the choice of a separate window stays.
    func leave() {closed={};window.close();watch.forEach(NotificationCenter.default.removeObserver);watch=[]}
    func windowWillClose(_ n:Notification) {closed()}
}
struct AssistantPage:View {
    @ObservedObject var s:Studio
    var body:some View {
        ScrollView {AssistantPanel(s:s,a:s.assistant).frame(maxWidth:.infinity,alignment:.leading).padding(16)}
            .frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.ground).disabled(s.busy)
    }
}
extension Studio {
    func detachAssistant() {
        if assistantWindow==nil {assistantWindow=AssistantWindow(self){[weak self] in self?.dockAssistant()}}
        assistantOut=true;assistantWindow?.show()
    }
    func dockAssistant() {
        let w=assistantWindow;assistantWindow=nil;assistantOut=false;w?.leave()
    }
}
