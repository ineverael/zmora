import SwiftUI
import UniformTypeIdentifiers

// Saving to the same file, and settings of a montage.
extension Studio {
    // Steps of the same montage learn the place too, so undo never sends the next save to another file.
    private func settle(_ u:URL?,_ name:String?) {
        let was=(project.home,project.name)
        func same(_ p:Project)->Project {var n=p;if p.home==was.0,p.name==was.1 {n.home=u?.path;n.name=name};return n}
        project=same(project);undo=undo.map(same);redo=redo.map(same);saveBackup()
    }
    // ⌘S. Asks only when the montage has no file yet, or its folder is gone.
    func save() {
        guard !busy else {return}
        guard let u=project.home.map({URL(fileURLWithPath:$0)}),FileManager.default.fileExists(atPath:u.deletingLastPathComponent().path) else {saveAs();return}
        store(u)
    }
    func store(_ u:URL) {
        keepNote()
        do {
            var p=project;p.name=u.deletingPathExtension().lastPathComponent;p.home=u.path
            try p.save(u);settle(u,p.name);try? storage.remember(u,p)
            note=tr("Zapisano ")+u.lastPathComponent
        } catch {alert=error.localizedDescription}
    }
    func saveAs() {
        sourceViewer.dismiss();pause()
        let panel=NSSavePanel()
        panel.nameFieldStringValue=title+".lumora"
        panel.allowedContentTypes=[UTType(filenameExtension:"lumora") ?? .data]
        panel.begin {status in
            guard status == .OK,let u=panel.url,!self.busy else {return}
            self.store(u)
        }
    }
    func settings(_ c:ProjectSetup) {
        guard !busy else {return}
        var p=project;p.format=c.format;p.fps=c.fps;p.four=c.four;p.suit=c.suit
        sourceViewer.dismiss();pause();rename(c.name);p.name=project.name
        update(p,at:index,seek:position)
        if project.clips.isEmpty {note=tr("Ustawiono: ")+project.settings}
    }
    // Shape, size and frames taken from the films in the library.
    func suitable() async->ProjectSetup? {
        guard let x=await project.suiting() else {return nil}
        return ProjectSetup(name:project.name ?? "",format:x.format,fps:x.fps,four:x.four,suit:false)
    }
}
struct ProjectSetup:Equatable {
    var name=""
    var format=Format.wide
    var fps=30
    var four=false
    var suit=true
}
struct ProjectSheet:View {
    @ObservedObject var s:Studio
    let new:Bool
    @State private var c=ProjectSetup()
    @State private var found:ProjectSetup?
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Text(new ? tr("Nowy montaż"):tr("Ustawienia projektu")).font(.title2.bold())
            TextField(Studio.unnamed,text:$c.name).textFieldStyle(.roundedBorder).accessibilityLabel(tr("Nazwa projektu"))
            if new {Toggle(tr("Dopasuj do pierwszych filmów"),isOn:$c.suit).help(tr("Po dodaniu filmów Zmora sama ustawi kształt, liczbę klatek i 4K tak, jak zostały nagrane."))}
            Grid(alignment:.leading,horizontalSpacing:14,verticalSpacing:10) {
                GridRow {Text(tr("Kształt"));Segments($c.format,Format.allCases.map{($0,$0.rawValue)})}
                GridRow {Text(tr("Klatki"));Segments($c.fps,Project.rates.map{($0,tr("\($0) kl./s"))})}
                GridRow {Text(tr("Jakość"));Segments($c.four,[(false,"1080p"),(true,"4K")])}
            }.disabled(new && c.suit).opacity(new && c.suit ? 0.5:1)
            if !new,let f=found,(f.format,f.fps,f.four) != (c.format,c.fps,c.four) {
                HStack {
                    Text(tr("Filmy w bibliotece: \(f.format.rawValue), \(f.fps) kl./s, ")+(f.four ? "4K":"1080p")).foregroundColor(.faint)
                    Spacer();Button(tr("Dopasuj do filmów")){c.format=f.format;c.fps=f.fps;c.four=f.four}
                }
            }
            Text(tr("Podgląd zawsze działa w 1080p. Jakość wybrana tutaj będzie ustawiona przy eksporcie.")+(new ? tr(" Obecny montaż znajdziesz w Projekt → Przywróć kopię roboczą."):"")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
            HStack {
                Spacer()
                Button(tr("Anuluj")){s.setup=nil}.keyboardShortcut(.cancelAction)
                Button(new ? tr("Utwórz"):tr("Zmień")){s.setup=nil;if new {s.newProject(c)} else {s.settings(c)}}.buttonStyle(KeyStyle(tone:.copper)).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:520).background(Color.ground).studioLook()
        .onAppear{if !new {let p=s.project;c=ProjectSetup(name:p.name ?? "",format:p.format,fps:p.fps,four:p.four,suit:p.suit)}}
        .task{if !new {found=await s.suitable()}}
    }
}
