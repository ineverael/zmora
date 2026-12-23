import SwiftUI
import WebKit

// What Zmora can do: the page from the Opis folder, kept inside the program. Nothing in it comes from the internet.
@MainActor final class Tour:NSObject,NSWindowDelegate {
    static let shared=Tour()
    enum Page:String {
        case about="index",manual="instrukcja"
        var title:String {self == .about ? tr("O programie Zmora"):tr("Instrukcja obsługi Zmory")}
    }
    // The page in the language of the program, in Polish when the other one is missing.
    static func page(_ p:Page,_ l:Language = .now)->URL? {
        [l == .english ? p.rawValue+"-en":p.rawValue,p.rawValue].lazy.compactMap{Bundle.main.url(forResource:$0,withExtension:"html",subdirectory:"Opis")}.first
    }
    static let always="tourAlways",seen="tourSeen"
    private var windows:[Page:NSWindow]=[:]
    // By itself once in every new version, or each time when the user wants it.
    static func due(_ version:String,_ d:UserDefaults = .standard)->Bool {d.bool(forKey:always) || d.string(forKey:seen) != version}
    func welcome() {
        guard Tour.page(.about) != nil,Tour.due(Entry.version) else {return}
        // The main window first, so the description lands in front of it.
        DispatchQueue.main.async {self.show()}
    }
    func show(_ p:Page = .about,_ other:URL? = nil) {
        if let w=windows[p] {w.makeKeyAndOrderFront(nil);return}
        guard let page=other ?? Tour.page(p) else {NSApp.orderFrontStandardAboutPanel(nil);return}
        let room=NSScreen.main?.visibleFrame.size ?? NSSize(width:1280,height:800)
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:min(1080,room.width-80),height:min(820,room.height-80)),styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        w.isReleasedWhenClosed=false;w.appearance=NSAppearance(named:.darkAqua);w.backgroundColor=NSColor(Color.ground)
        fill(w,p,page);w.contentMinSize=NSSize(width:560,height:420);w.delegate=self;w.center();windows[p]=w
        w.makeKeyAndOrderFront(nil)
        if p == .about {UserDefaults.standard.set(Entry.version,forKey:Tour.seen)}
    }
    private func fill(_ w:NSWindow,_ p:Page,_ page:URL) {
        w.title=p.title
        let view=NSHostingView(rootView:TourPage(page:page,version:Entry.version,about:p == .about){[weak w] in w?.close()}.studioLook());view.sizingOptions=[];w.contentView=view
    }
    // Windows that are open turn to the new language too.
    func translate() {for (p,w) in windows {if let page=Tour.page(p) {fill(w,p,page)}}}
    func windowWillClose(_ n:Notification) {windows=windows.filter{$0.value !== n.object as? NSWindow}}
}
struct TourPage:View {
    let page:URL,version:String,about:Bool,close:()->Void
    @AppStorage(Tour.always) private var always=false
    var body:some View {
        VStack(spacing:0) {
            TourWeb(page:page)
            Rule()
            HStack(spacing:14) {
                Text("Zmora "+version).foregroundColor(.faint)
                Spacer()
                if about {Toggle(tr("Pokazuj przy każdym włączeniu"),isOn:$always)}
                Button(tr("Zamknij"),action:close).buttonStyle(KeyStyle(tone:.copper)).keyboardShortcut(.cancelAction)
            }.padding(.horizontal,16).padding(.vertical,11)
        }.background(Color.ground)
    }
}
struct TourWeb:NSViewRepresentable {
    let page:URL
    final class Guide:NSObject,WKNavigationDelegate,WKScriptMessageHandler {
        // Only this page. Anything else stays closed.
        func webView(_ v:WKWebView,decidePolicyFor a:WKNavigationAction,decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {decisionHandler(a.request.url?.isFileURL==true ? .allow:.cancel)}
        func userContentController(_ c:WKUserContentController,didReceive m:WKScriptMessage) {
            guard let t=m.body as? String,t.count<300 else {return}
            NSPasteboard.general.clearContents();NSPasteboard.general.setString(t,forType:.string)
        }
    }
    func makeCoordinator()->Guide {Guide()}
    func makeNSView(context:Context)->WKWebView {
        let c=WKWebViewConfiguration();c.websiteDataStore = .nonPersistent();c.userContentController.add(context.coordinator,name:"copy")
        let v=WKWebView(frame:.zero,configuration:c);v.navigationDelegate=context.coordinator;v.underPageBackgroundColor=NSColor(Color.ground)
        v.loadFileURL(page,allowingReadAccessTo:page.deletingLastPathComponent());return v
    }
    func updateNSView(_ v:WKWebView,context:Context) {}
    static func dismantleNSView(_ v:WKWebView,coordinator:Guide) {v.configuration.userContentController.removeScriptMessageHandler(forName:"copy")}
}
