import SwiftUI
import AVKit

@MainActor final class SourcePanel:NSPanel {
    weak var viewer:SourceViewer?
    override var canBecomeKey:Bool {true}
    override func performKeyEquivalent(with event:NSEvent)->Bool {
        if isKeyWindow,event.modifierFlags.intersection([.command,.control,.option]).isEmpty,
           ["i","o","e","q"," "].contains(event.charactersIgnoringModifiers?.lowercased() ?? "") {
            keyDown(with:event);return true
        }
        return super.performKeyEquivalent(with:event)
    }
    override func keyDown(with event:NSEvent) {
        if event.modifierFlags.intersection([.command,.control,.option]).isEmpty,let viewer {
            switch event.keyCode {
            case 53:viewer.dismiss();return
            case 49:viewer.toggle();return
            case 123:viewer.seek(viewer.position-1/30);return
            case 124:viewer.seek(viewer.position+1/30);return
            default:break
            }
            switch event.charactersIgnoringModifiers?.lowercased(){
            case "i":viewer.mark(true);return
            case "o":viewer.mark(false);return
            case "e":viewer.append();return
            case "q":viewer.overlay();return
            default:break
            }
        }
        super.keyDown(with:event)
    }
}
@MainActor final class SourceViewer:NSObject,ObservableObject,NSWindowDelegate {
    private weak var studio:Studio?
    private var window:SourcePanel?
    private var hoverTask:Task<Void,Never>?
    private var loadTask:Task<Void,Never>?
    private var timer:AnyCancellable?
    private var marks:[String:(Double,Double)] = [:]
    let player=AVPlayer()
    @Published var path=""
    @Published var source:Clip?
    @Published var position=0.0
    @Published var lower=0.0
    @Published var upper=0.0
    @Published var playing=false
    @Published var status=""
    @Published var pinned=false
    private var audition=false
    @Published var detached=UserDefaults.standard.bool(forKey:"sourceDetached")
    var inline:Bool {!detached && !path.isEmpty}
    private var hovering:UUID?
    private var lockedClick:UUID?
    private var fraction:Double?
    private var initialFraction:Double?
    private var skimTask:Task<Void,Never>?
    private var queuedTime:Double?
    private func cancelSkim(){
        skimTask?.cancel();skimTask=nil;queuedTime=nil
    }
    func leave(_ item:Clip){
        if lockedClick==item.id {lockedClick=nil}
        if hovering==item.id {hoverTask?.cancel();hovering=nil;fraction=nil}
    }
    func clicked(_ item:Clip,studio:Studio){
        lockedClick=item.id
        show(item,studio:studio)
    }
    func skim(_ item:Clip,at value:Double,studio:Studio) {
        if playing {
            // Entering during playback must also keep the frame after a pause.
            hovering=item.id
            if path==item.path {lockedClick=item.id}
            return
        }
        guard !studio.busy,!studio.playing,!studio.showingScope,!pinned,
              lockedClick != item.id,NSApp.isActive,NSApp.modalWindow==nil else{return}
        fraction=value
        if path==item.path && source==nil {initialFraction=value}
        if path==item.path {
            if hovering != item.id {
                hoverTask?.cancel()
                // I/O/E must reach the source under the cursor, not trim the timeline behind it.
                if detached,let window,!window.isKeyWindow {window.makeKeyAndOrderFront(nil)}
            }
            hovering=item.id
            if let c=source,!c.still {
                position=Skim.target(value,clip:c)
                queuedTime=position
                scheduleSeek()
            }
            return
        }
        guard hovering != item.id else{return}
        hoverTask?.cancel();hovering=item.id
        hoverTask=Task { [weak self,weak studio] in
            try? await Task.sleep(nanoseconds:80_000_000)
            guard !Task.isCancelled,let self,let studio,!self.pinned,!self.playing,!studio.playing,
                  !studio.showingScope,self.hovering==item.id else{return}
            self.show(item,studio:studio)
        }
    }
    private func scheduleSeek(){
        guard skimTask==nil else{return}
        skimTask=Task { [weak self] in
            guard let self else{return}
            while !Task.isCancelled,let t=self.queuedTime {
                self.queuedTime=nil
                let tolerance=time(0.055)
                _ = await self.player.seek(to:time(t),toleranceBefore:tolerance,toleranceAfter:tolerance)
                try? await Task.sleep(nanoseconds:42_000_000)
                if !Task.isCancelled,self.queuedTime==nil {
                    _ = await self.player.seek(to:time(t),toleranceBefore:.zero,toleranceAfter:.zero)
                }
            }
            if !Task.isCancelled {self.skimTask=nil}
        }
    }
    func switchLayout(){
        detached.toggle()
        UserDefaults.standard.set(detached,forKey:"sourceDetached")
        if detached {presentPanel()}
        else {
            window?.orderOut(nil);window?.contentView=nil;window=nil
            NSApp.mainWindow?.makeKeyAndOrderFront(nil)
        }
    }
    func timeline(){
        if inline {dismiss()} else {stop()}
    }
    func reconcile(_ items:[Clip]){
        hoverTask?.cancel();hovering=nil
        let paths=Set(items.map{$0.path})
        if !path.isEmpty && !paths.contains(path){dismiss()}
        marks=marks.filter{paths.contains($0.key)}
    }
    func show(_ item:Clip,studio:Studio){
        hoverTask?.cancel()
        guard !studio.busy,studio.project.library.contains(where:{$0.path==item.path}) else{return}
        self.studio=studio
        studio.pause()
        if detached {presentPanel(name:item.name)}
        if path==item.path && source != nil {
            if playing {stop()}
            return
        }
        stop();loadTask?.cancel();timer=nil
        player.replaceCurrentItem(with:nil)
        initialFraction=hovering==item.id ? fraction:nil
        path=item.path;source=nil;status=tr("Otwieram film…")
        loadTask=Task { [weak self] in
            do {
                let url=URL(fileURLWithPath:item.path)
                let c=try await Movie.probe(url)
                guard !Task.isCancelled,let self,self.path==item.path else{return}
                self.source=c
                let saved=self.range(c)
                self.lower=max(c.start,min(saved.0,c.end))
                self.upper=min(c.end,max(saved.1,c.start))
                if self.upper-self.lower<0.001 {self.lower=c.start;self.upper=c.end}
                self.player.replaceCurrentItem(with:AVPlayerItem(url:url))
                self.seek(c.still ? self.lower:self.initialFraction.map{Skim.target($0,clip:c)} ?? self.lower)
                self.status=c.still ? tr("E   Dodaj na oś     Q   Jako przebitkę"):tr("I   Początek     O   Koniec     E   Dodaj     Spacja   Odtwarzaj")
                self.timer=Timer.publish(every:0.05,on:.main,in:.common).autoconnect().sink { [weak self] _ in self?.tick() }
            } catch {
                if !Task.isCancelled {self?.status=error.localizedDescription}
            }
        }
    }
    private func presentPanel(name:String?=nil){
        if window==nil {
            let w=SourcePanel(contentRect:NSRect(x:0,y:0,width:650,height:500),styleMask:[.titled,.closable,.resizable,.utilityWindow],backing:.buffered,defer:false)
            w.isReleasedWhenClosed=false;w.isFloatingPanel=true;w.hidesOnDeactivate=true
            w.delegate=self;w.viewer=self
            w.contentView=NSHostingView(rootView:SourceMonitor(v:self).studioLook())
            if let parent=NSApp.mainWindow {
                let f=parent.frame
                w.setFrameTopLeftPoint(NSPoint(x:f.midX-265,y:f.maxY-66))
            } else {w.center()}
            w.setFrameAutosaveName("LumoraSourceViewer")
            window=w
        }
        window?.title=tr("Źródło  •  ")+(name ?? URL(fileURLWithPath:path).lastPathComponent)
        window?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification:Notification){clear()}
    func dismiss(){window?.orderOut(nil);clear()}
    private func clear(){
        hoverTask?.cancel();loadTask?.cancel();timer=nil;stop()
        hovering=nil;lockedClick=nil;fraction=nil;initialFraction=nil
        player.replaceCurrentItem(with:nil);path="";source=nil;pinned=false
    }
    func stop(){cancelSkim();player.pause();playing=false;audition=false;player.currentItem?.forwardPlaybackEndTime = .invalid}
    func seek(_ t:Double){
        guard let c=source else{return}
        stop();position=max(c.start,min(t,c.end))
        player.seek(to:time(position),toleranceBefore:.zero,toleranceAfter:.zero)
    }
    func tick(){
        guard let c=source else{return}
        if player.currentItem?.status == .failed {
            stop();status=tr("Nie można odtworzyć źródła.");timer=nil;return
        }
        guard playing,player.currentTime().seconds.isFinite else{return}
        let limit=audition ? upper:c.end
        position=min(limit,max(c.start,player.currentTime().seconds))
        if position >= limit-0.001 || (player.rate==0 && position >= limit-0.05){stop();position=limit}
    }
    func toggle(selected:Bool=false){
        guard let c=source else{return}
        if playing && !selected {stop();return}
        cancelSkim();studio?.pause()
        if selected {seek(lower)} else if position>=c.end-0.01 {seek(c.start)}
        audition=selected
        player.currentItem?.forwardPlaybackEndTime=selected ? time(upper):.invalid
        // Keep the frame after pausing: hover stays off until the cursor leaves this thumbnail.
        if let hovering {lockedClick=hovering}
        playing=true;player.play()
    }
    func mark(_ first:Bool){
        guard let c=source,!c.still else{return}
        stop()
        if first {
            guard position<c.end-0.001 else {status=tr("Przesuń głowicę przed koniec filmu.");return}
            lower=position
            if upper<=lower+0.001 {upper=c.end}
        } else {
            guard position>c.start+0.001 else {status=tr("Przesuń głowicę za początek filmu.");return}
            upper=position
            if lower>=upper-0.001 {lower=c.start}
        }
        marks[c.path]=(lower,upper)
        status=tr("Zaznaczono ")+clock(upper-lower)
    }
    // How long a photo will stay on the screen.
    func hold(_ seconds:Double){
        guard let c=source,c.still else{return}
        lower=Still.middle;upper=min(c.end,lower+seconds);marks[c.path]=(lower,upper)
    }
    // Parts of films chosen by the user, for presets.
    var chosenParts:[String:[(Double,Double)]] {marks.filter{!Still.made($0.key)}.mapValues{[$0]}}
    func range(_ c:Clip)->(Double,Double) {marks[c.path] ?? Still.range(c)}
    // Overlay starts at the montage playhead.
    func overlay(){
        guard let c=source,let studio else{return}
        stop()
        studio.addOverlay(c,from:lower,to:upper,at:studio.position)
        status=tr("Dodano przebitkę przy głowicy ")+clock(studio.position)
    }
    func reset(){
        guard let c=source else{return}
        (lower,upper)=Still.range(c);marks.removeValue(forKey:c.path);status=tr("Cały film")
    }
    func append(){
        guard let c=source,let studio else{return}
        stop()
        do {
            try studio.appendSource(c,from:lower,to:upper)
            status=tr("Dodano ")+clock(upper-lower)+tr(" na koniec osi. Wybierz kolejny fragment.")
        } catch {status=error.localizedDescription}
    }
}
import Combine
struct SourceMonitor:View {
    @ObservedObject var v:SourceViewer
    var body:some View {
        VStack(spacing:12){
            HStack {
                Text(Still.name(URL(fileURLWithPath:v.path).lastPathComponent)).font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer()
                Toggle(tr("Przypnij"),isOn:$v.pinned).font(.small).help(tr("Zablokuj zmianę podglądu po najechaniu na inny film"))
                Button(v.detached ? tr("Wbuduj"):tr("Odłącz")){v.switchLayout()}
                Button(v.detached ? tr("Zamknij"):tr("Montaż")){v.dismiss()}.keyboardShortcut(.cancelAction)
            }
            ZStack {
                Color.black
                if v.source != nil {Screen(player:v.player)}
                else {Text(v.status).foregroundColor(.white)}
            }
            if let c=v.source,c.still {
                HStack(spacing:8) {
                    Text(tr("Czas na osi"))
                    Segments(Binding(get:{((v.upper-v.lower)*1000).rounded()/1000},set:{v.hold($0)}),Still.lengths.map{($0,"\(Int($0)) s")}).controlSize(.small).frame(maxWidth:220)
                    Spacer()
                    Button(tr("Q   Jako przebitkę")){v.overlay()}.keyboardShortcut("q",modifiers:[]).help(tr("Obraz nad montażem od miejsca głowicy"))
                    Button(tr("E   Dodaj do osi")){v.append()}.keyboardShortcut("e",modifiers:[]).buttonStyle(KeyStyle(tone:.copper))
                }
                Text(v.status).font(.small).foregroundColor(.faint).frame(maxWidth:.infinity,alignment:.leading)
            } else if let c=v.source {
                HStack {
                    Button{v.toggle()} label:{Image(systemName:v.playing ? "pause.fill":"play.fill")}.keyboardShortcut(.space,modifiers:[]).accessibilityLabel(v.playing ? tr("Pauza"):tr("Odtwórz"))
                    Text(clock(v.position)).foregroundColor(.copper)
                    Fader(value:Binding(get:{v.position},set:{v.seek($0)}),range:c.start...c.end)
                    Text(clock(c.end))
                }.monospacedDigit()
                GeometryReader{g in
                    ZStack(alignment:.leading){
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule().fill(Color.copper).frame(width:g.size.width*(v.upper-v.lower)/c.length).offset(x:g.size.width*(v.lower-c.start)/c.length)
                    }
                }.frame(height:5)
                HStack{
                    Button(tr("I   Od  ")+clock(v.lower)){v.mark(true)}.keyboardShortcut("i",modifiers:[])
                    Button(tr("O   Do  ")+clock(v.upper)){v.mark(false)}.keyboardShortcut("o",modifiers:[])
                    Button(tr("Całość")){v.reset()}
                    Spacer()
                    Text(clock(v.upper-v.lower)).font(.headline).foregroundColor(.copper)
                }.monospacedDigit()
                HStack{
                    Button(tr("Odtwórz zaznaczenie")){v.toggle(selected:true)}
                    Spacer()
                    Button(tr("Q   Jako przebitkę")){v.overlay()}.keyboardShortcut("q",modifiers:[]).help(tr("Obraz nad montażem od miejsca głowicy"))
                    Button(tr("E   Dodaj do osi")){v.append()}.keyboardShortcut("e",modifiers:[]).buttonStyle(KeyStyle(tone:.copper))
                }
                Text(v.status).font(.small).foregroundColor(.faint).frame(maxWidth:.infinity,alignment:.leading)
            }
        }.padding(12).frame(minWidth:480,minHeight:340).background(Color.ground)
    }
}
struct MediaLibrary:View {
    @ObservedObject var s:Studio
    @ObservedObject var viewer:SourceViewer
    @Binding var panels:Panels
    let window:CGSize
    @AppStorage("libraryView") private var look=SourceRow.Look.large
    // Tiles keep their size and a wider library shows more of them in a row.
    private var columns:[GridItem] {
        switch look {
        case .large:return [GridItem(.adaptive(minimum:176,maximum:300),spacing:6,alignment:.top)]
        case .small:return [GridItem(.adaptive(minimum:92,maximum:140),spacing:6,alignment:.top)]
        case .list:return [GridItem(.adaptive(minimum:176,maximum:640),spacing:6,alignment:.top)]
        }
    }
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:6) {
                Heading(tr("Biblioteka"))
                Spacer(minLength:2)
                ForEach(SourceRow.Look.allCases,id:\.self){k in
                    Button{look=k} label:{Image(systemName:k.icon).font(.system(size:11)).foregroundColor(k==look ? .copper:.faint).frame(width:16,height:18).contentShape(Rectangle())}
                        .buttonStyle(.plain).help(k.title).accessibilityLabel(k.title).accessibilityAddTraits(k==look ? .isSelected:[])
                }
                Text(String(s.project.library.count)).foregroundColor(.faint)
                Button{ s.pick() }label:{Image(systemName:"plus")}.help(tr("Importuj filmy, zdjęcia i muzykę")).accessibilityLabel(tr("Importuj filmy, zdjęcia i muzykę"))
            }.padding(12)
            ScrollView {
                if s.project.library.isEmpty {
                    Button(tr("Importuj filmy i zdjęcia…")){s.pick()}.padding(.top,18)
                }
                LazyVGrid(columns:columns,alignment:.leading,spacing:6) {
                    ForEach(s.project.library){item in
                        SourceRow(s:s,viewer:viewer,item:item,look:look)
                    }
                }.padding(.horizontal,8)
                MusicShelf(s:s)
            }.frame(minHeight:80)
            Text(tr("Kliknij, aby zatrzymać klatkę. Przeciągnij film na oś.")).font(.small).foregroundColor(.faint).padding(8)
            if !s.project.clips.isEmpty {
                Border(side:.clips,panels:$panels,window:window)
                ClipList(s:s,hint:panels.fit(window).clips>=140).frame(height:panels.fit(window).clips)
            }
        }
    }
}
struct SourceRow:View {
    let s:Studio
    @ObservedObject var viewer:SourceViewer
    let item:Clip
    var look=Look.large
    enum Look:String,CaseIterable {
        case large,small,list
        var icon:String {self == .large ? "rectangle.grid.1x2":(self == .small ? "square.grid.3x3":"list.bullet")}
        var title:String {self == .large ? tr("Duże miniaturki"):(self == .small ? tr("Małe miniaturki"):tr("Lista"))}
    }
    @State private var image:NSImage?
    private var chosen:Bool {viewer.path==item.path}
    private var picture:some View {
        GeometryReader { geo in
            ZStack(alignment:.leading) {
                Color.black
                if let image {
                    // An upright film gets its own soft picture at the sides instead of black.
                    if image.size.width<image.size.height*1.5 {
                        Image(nsImage:image).resizable().scaledToFill().frame(width:geo.size.width,height:geo.size.height).blur(radius:12,opaque:true).opacity(0.4).clipped()
                    }
                    Image(nsImage:image).resizable().scaledToFit().frame(width:geo.size.width,height:geo.size.height)
                }
                else {Image(systemName:"film").frame(maxWidth:.infinity).foregroundColor(.faint)}
                if chosen,let c=viewer.source,!c.still {
                    let unit=geo.size.width/c.length
                    Rectangle().fill(Color.copper).frame(width:max(1,(viewer.upper-viewer.lower)*unit),height:4)
                        .offset(x:(viewer.lower-c.start)*unit,y:geo.size.height/2-2)
                    Rectangle().fill(Color.head).frame(width:2)
                        .offset(x:max(0,min(geo.size.width-2,(viewer.position-c.start)*unit)))
                }
            }.clipped().contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    viewer.skim(item,at:Skim.fraction(point.x,width:geo.size.width),studio:s)
                case .ended:viewer.leave(item)
                }
            }
        }
    }
    @ViewBuilder private var length:some View {
        if item.still {Text(tr("zdjęcie")).font(.small).foregroundColor(.faint).fixedSize()} else if s.project.sources != nil {Text(clock(item.length)).font(.small.monospacedDigit()).foregroundColor(.faint).fixedSize()}
    }
    private var name:some View {Text(item.name).font(look == .large ? .body:.small).lineLimit(1).truncationMode(.middle)}
    @ViewBuilder private var tile:some View {
        switch look {
        case .large:
            picture.aspectRatio(16.0/9,contentMode:.fit)
            HStack {name;Spacer(minLength:2);length}
        case .small:
            picture.aspectRatio(4.0/3,contentMode:.fit)
            VStack(alignment:.leading,spacing:1) {name;length}.frame(maxWidth:.infinity,alignment:.leading)
        case .list:
            HStack(spacing:8) {
                picture.frame(width:54,height:32)
                VStack(alignment:.leading,spacing:1) {name;length}
                Spacer(minLength:0)
            }
        }
    }
    var body:some View {
        VStack(spacing:4) {
            tile
            if s.missing.contains(item.path) {
                Button{s.relink(item.path)} label:{Label(look == .small ? tr("Wskaż…"):tr("Brak pliku. Wskaż…"),systemImage:"exclamationmark.triangle").font(.small)}.foregroundColor(.warn)
            }
        }.padding(look == .large ? 5:4).background(RoundedRectangle(cornerRadius:6).fill(chosen ? Color.copper.opacity(0.18):Color.white.opacity(0.045))).help(item.name)
        .contentShape(Rectangle()).onTapGesture{viewer.clicked(item,studio:s)}.draggable(item.path)
        .contextMenu {Button(tr("Usuń z biblioteki")){s.removeSource(item.path)}.disabled(s.project.used.contains(item.path))}
        .onDisappear{viewer.leave(item)}
        .task(id:item.path) {
            guard image==nil else{return}
            let url=URL(fileURLWithPath:item.path)
            let result=await Thumbs.shared.frame(url,at:item.start+min(0.35,item.length/2))
            if !Task.isCancelled,let result {image=NSImage(cgImage:result,size:.zero)}
        }
    }
}
actor Thumbs {
    static let shared=Thumbs()
    private var known:[String:CGImage]=[:]
    func frame(_ url:URL,at t:Double)->CGImage? {
        guard !Task.isCancelled,let stamp=MediaCache.stamp(url.path) else{return nil}
        let key=url.path+"|"+stamp+"|"+String(Int((t*20).rounded()))
        if let i=known[key] {return i}
        let gen=AVAssetImageGenerator(asset:AVURLAsset(url:url))
        gen.appliesPreferredTrackTransform=true;gen.maximumSize=CGSize(width:400,height:220)
        gen.requestedTimeToleranceBefore=time(0.5);gen.requestedTimeToleranceAfter=time(0.5)
        guard let i=try? gen.copyCGImage(at:time(t),actualTime:nil) else {return nil}
        if known.count>600 {known.removeAll()}
        known[key]=i;return i
    }
}
// Frames along a clip on the timeline.
struct Strip:View {
    let clip:Clip
    let width:Double
    let height:Double
    var body:some View {
        let count=max(1,min(60,Int((width/(height*16/9)).rounded(.up))))
        HStack(spacing:0){
            ForEach(0..<count,id:\.self){i in
                let at=clip.source(at:min(clip.length*0.98,clip.length*(Double(i)+0.1)/Double(count)))
                Tile(path:clip.show?.photo(at) ?? clip.path,at:clip.show==nil ? at:Still.middle)
                    .frame(width:width/Double(count),height:height).clipped()
            }
        }.frame(width:width,height:height,alignment:.leading).allowsHitTesting(false)
    }
    struct Tile:View {
        let path:String
        let at:Double
        @State private var image:NSImage?
        var body:some View {
            Color.clear.overlay{if let image {Image(nsImage:image).resizable().scaledToFill()}}.clipped()
            .task(id:path+String(Int(at*20))) {
                try? await Task.sleep(nanoseconds:120_000_000)
                guard !Task.isCancelled else {return}
                let r=await Thumbs.shared.frame(URL(fileURLWithPath:path),at:at)
                if !Task.isCancelled,let r {image=NSImage(cgImage:r,size:.zero)}
            }
        }
    }
}
