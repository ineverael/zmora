import SwiftUI
import Photos
import UniformTypeIdentifiers

enum PhotoAdd {
    // Permission only to add. Zmora does not see the library because of it.
    static func add(_ url:URL) async throws {
        let s=await PHPhotoLibrary.requestAuthorization(for:.addOnly)
        guard s == .authorized || s == .limited else {throw Failure.message(tr("Nie ma zgody na dodawanie do Zdjęć. Włączysz ją w Ustawieniach systemowych → Prywatność i ochrona → Zdjęcia."))}
        try await PHPhotoLibrary.shared().performChanges{PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL:url)}
    }
}
struct ExportSheet:View {
    @ObservedObject var s:Studio
    @State private var hardware=true
    @State private var widest=0.0
    @State private var fastest=0.0
    @State private var bright=false
    @State private var jerky=Set<UUID>()
    @State private var quick:[Flaw]=[]
    @State private var checkup:Checkup?
    @State private var checking:Double?=0
    @State private var unchecked:String?
    private var guided:Bool {s.project.layers.contains{$0.guide && !$0.off}}
    private var f:Format {s.project.format}
    private var d:Delivery {s.delivery}
    private var own:Bool {d.preset == .own}
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Text(tr("Eksport filmu")).font(.title2.bold())
            if let p=s.exporting {
                VStack(alignment:.leading,spacing:10) {
                    ProgressView(value:p).tint(.copper).accessibilityLabel(tr("Postęp eksportu"))
                    HStack {Text(trName(s.exportStage)+"  •  \(Int(p*100))%").monospacedDigit();Spacer();Text(s.exportLeft).foregroundColor(.faint).monospacedDigit()}
                    Text(tr("Możesz zostawić okno w tle. Mac nie uśpi się przed końcem.")).font(.small).foregroundColor(.faint)
                }
                HStack {Spacer();Button(tr("Przerwij eksport")){s.stopExport()}.keyboardShortcut(.cancelAction)}
            } else {
                Segments(Binding(get:{d.preset},set:{p in s.delivery=p == .own ? {var n=d;n.preset = .own;return n}():{var n=Delivery(p);n.even=d.even;return n}()}),Delivery.Preset.allCases.map{($0,$0.title)})
                Text(d.preset.hint).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
                if own {
                    Grid(alignment:.leading,horizontalSpacing:14,verticalSpacing:10) {
                        GridRow {Text(tr("Wielkość"));Segments($s.delivery.large,[(false,"1080p"),(true,"4K")])}
                        GridRow {Text(tr("Kodek"));Segments($s.delivery.codec,Delivery.Codec.allCases.map{($0,$0.title)})}
                        GridRow {Text(tr("Jakość"));Segments($s.delivery.quality,Delivery.Quality.allCases.map{($0,$0.title)})}
                        GridRow {Text(tr("Barwy"));Toggle(tr("10 bitów, łagodniejsze przejścia na niebie"),isOn:$s.delivery.deep).disabled(d.codec != .hevc || d.bright)}
                        GridRow {Text("HDR");Toggle(tr("Jasne światła na ekranach HDR (HLG)"),isOn:$s.delivery.hdr).disabled(d.codec != .hevc)}
                    }
                }
                VStack(alignment:.leading,spacing:6) {
                    Text(d.text(f,fps:s.project.fps)).monospacedDigit()
                    Text(tr("Około ")+ByteCountFormatter.string(fromByteCount:d.bytes(f,s.project.part.map{$0.upperBound-$0.lowerBound} ?? s.project.length,fps:s.project.fps),countStyle:.file)+tr("  •  dźwięk AAC 48 kHz")).foregroundColor(.faint)
                }.frame(maxWidth:.infinity,alignment:.leading).plate()
                piece
                ForEach(warnings,id:\.self){Label($0,systemImage:"info.circle").font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)}
                if !jerky.isEmpty {
                    HStack {
                        Text(tr("W zwolnieniach (\(jerky.count)) brakuje klatek i ruch będzie skokowy.")).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)
                        Spacer()
                        Button(tr("Dorób klatki")){s.smoothen(jerky);jerky=[]}.help(tr("Włącza płynne zwolnienie w tych ujęciach. Klatki powstaną przed zapisem."))
                    }
                }
                VStack(alignment:.leading,spacing:3) {
                    Toggle(tr("Równa głośność, jak na Instagramie i YouTube"),isOn:$s.delivery.even).help(tr("Ustawia głośność całego filmu na około −14 LUFS. Montaż i oryginały zostają bez zmian."))
                    if let t=loudness {Text(t).font(.small.monospacedDigit()).foregroundColor(.faint).padding(.leading,2)}
                }
                if guided {Toggle(tr("Muzyka z montażu"),isOn:$s.exportGuide).help(tr("Dodaje do pliku także dźwięki oznaczone „Tylko do montażu”"))}
                review
                Toggle(tr("Dodaj też do Zdjęć"),isOn:$s.exportToPhotos)
                HStack {
                    Spacer()
                    Button(tr("Anuluj")){s.showingExport=false}.keyboardShortcut(.cancelAction)
                    Button(tr("Eksportuj…")){s.export()}.buttonStyle(KeyStyle(tone:.copper)).keyboardShortcut(.defaultAction)
                }
            }
        }.padding(22).frame(width:540).background(Color.ground).studioLook().interactiveDismissDisabled(s.exporting != nil)
        .task(id:d){let d=d,f=f;hardware=await Task.detached{d.hardware(f)}.value}
        .task {
            var most=0.0,quick=0.0,hdr=false
            let logs=Set((s.project.clips+s.project.layers.map{$0.clip}).filter{$0.grade.profile != nil}.map{$0.path})
            for p in s.project.used {if let m=try? await MediaCache.shared.get(p),m.video != nil {most=max(most,min(m.size.width,m.size.height));quick=max(quick,m.fps);hdr=hdr || m.hdr || logs.contains(p)}}
            widest=most;fastest=quick;bright=hdr;jerky=await s.project.jerky()
        }
        .task(id:"\(d.large)|\(widest)") {
            // A film enlarged only by 4K has a remark of its own.
            quick=await Checkup.quick(s.project,d.large && widest>1200 ? d.size(f):f.size)
        }
        .task(id:"\(s.exporting==nil)|\(s.exportGuide && guided)") {
            // Writing needs the whole computer, so the check gives way.
            guard s.exporting==nil else {return}
            checkup=nil
            checking=0;unchecked=nil
            do {
                let p=s.exportGuide ? s.project.tuned:s.project,m=try await Movie.make(p,proxies:s.useProxy ? s.proxies.store.map(p.used):[:],cpu:s.cpu,smooth:s.smoothStore)
                checkup=try await Checkup.run(p,m){x in Task {@MainActor in if let c=checking {checking=max(c,x)}}}
            } catch {if !Task.isCancelled {unchecked=error.localizedDescription}}
            if !Task.isCancelled {checking=nil}
        }
    }
    // The whole film or only a part of it. The part is kept with the project.
    @ViewBuilder private var piece:some View {
        let all=s.project.length,c=s.project.chosen
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Segments(Binding(get:{c != nil},set:{on in s.fragment(on ? Fragment(from:min(s.position,max(0,all-0.5)),to:all):nil)}),[(false,tr("Cały film")),(true,tr("Tylko fragment"))])
                Spacer()
                if let r=s.project.part {Text(String(clock(r.upperBound-r.lowerBound).prefix(8))).monospacedDigit().foregroundColor(.faint)}
            }
            if let c {
                Knobs() {
                    Dial(title:tr("Od sekundy"),value:min(c.from,all),range:0...max(0.2,all),standard:0,format:{String(clock($0).prefix(8))}){v in s.fragment(Fragment(from:min(v,c.to-0.1),to:c.to))}
                    Dial(title:tr("Do sekundy"),value:min(c.to,all),range:0...max(0.2,all),standard:all,format:{String(clock($0).prefix(8))}){v in s.fragment(Fragment(from:c.from,to:max(v,c.from+0.1)))}
                }
                HStack {
                    Button(tr("Od głowicy")){s.fragment(Fragment(from:s.position,to:max(c.to,s.position+0.1)))}.disabled(s.position>all-0.1)
                    Button(tr("Do głowicy")){s.fragment(Fragment(from:min(c.from,s.position-0.1),to:s.position))}.disabled(s.position<0.1)
                    if let r=s.current.map({_ in s.project.offset(s.index)...s.project.offset(s.index+1)}) {Button(tr("Wybrane ujęcie")){s.fragment(Fragment(from:r.lowerBound,to:r.upperBound))}}
                }.controlSize(.small)
            }
        }.frame(maxWidth:.infinity,alignment:.leading).plate()
    }
    private var loudness:String? {
        guard let l=checkup?.sound,let now=l.lufs else {return nil}
        return d.even ? tr("Teraz \(Loud.text(now)), w pliku około \(Loud.text(l.after ?? now))."):tr("Teraz \(Loud.text(now)). Instagram i YouTube grają około \(Loud.text(Loud.target)).")
    }
    private var flaws:[Flaw] {quick+(checkup?.flaws(s.project,even:d.even) ?? [])}
    @ViewBuilder private var review:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:8) {
                if checking != nil {ProgressView().controlSize(.small);Text(tr("Sprawdzam film  \(Int((checking ?? 0)*100))%")).monospacedDigit()}
                else if unchecked != nil {Image(systemName:"questionmark.circle").foregroundColor(.warn);Text(tr("Nie udało się sprawdzić filmu"))}
                else if flaws.isEmpty {Image(systemName:"checkmark.circle.fill").foregroundColor(.copper);Text(tr("Nie widać błędów"))}
                else {Image(systemName:"exclamationmark.triangle.fill").foregroundColor(.warn);Text(tr("Warto sprawdzić: \(flaws.count)"))}
                Spacer()
            }
            if let unchecked {Text(unchecked).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)}
            if !flaws.isEmpty {
                ScrollView {
                    VStack(alignment:.leading,spacing:6) {
                        ForEach(flaws){x in
                            HStack(alignment:.firstTextBaseline) {
                                Text(x.text).font(.small).fixedSize(horizontal:false,vertical:true)
                                Spacer(minLength:6)
                                if let t=x.at {Button(tr("Pokaż")){s.showingExport=false;s.seek(t)}.controlSize(.small).help(tr("Zamyka okno i staje w tym miejscu na osi"))}
                            }
                        }
                    }
                }.frame(height:min(130,Double(flaws.count)*34))
            }
            Text(tr("Obraz sprawdzam przy cięciach i co chwilę między nimi. Możesz eksportować od razu.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
        }.frame(maxWidth:.infinity,alignment:.leading).plate()
    }
    private var warnings:[String] {
        var w:[String]=[]
        if d.preset == .instagram && f == .wide {w.append(tr("Projekt jest poziomy. Na rolkę zmień format pod podglądem na 9:16, na post na 4:5."))}
        if d.large && widest>0 && widest<=1200 {w.append(tr("Użyte filmy mają najwyżej 1080p. 4K nie doda szczegółów, a plik będzie większy."))}
        if s.project.fps==60 && fastest>0 && fastest<45 && !(s.project.clips+s.project.layers.map{$0.clip}).contains(where:{$0.smooth}) {w.append(tr("Projekt ma 60 kl./s, a użyte filmy około 30. Klatki będą się powtarzać, a plik będzie większy."))}
        if d.bright && fastest>0 && !bright {w.append(tr("Użyte filmy nie są HDR, więc obraz nie będzie jaśniejszy niż zwykle."))}
        if d.bright && bright {w.append(tr("Podgląd w Zmorze pokazuje zwykły obraz. Plik HDR obejrzyj na iPhonie albo ekranie HDR. Światła będą tam jaśniejsze."))}
        if !hardware {w.append(tr("Ten Mac koduje to samym procesorem, więc zapis potrwa dłużej. Szybszy wybór: ")+(d.codec == .hevc ? "H.264.":tr("HEVC albo 1080p.")))}
        return w
    }
}
extension Studio {
    static func savedDelivery()->Delivery {(UserDefaults.standard.data(forKey:"delivery")).flatMap{try? JSONDecoder().decode(Delivery.self,from:$0)} ?? Delivery()}
    func fragment(_ f:Fragment?) {
        guard f?.valid ?? true else {return}
        attempt{$0.chosen=f}
    }
    func showExport() {guard ready,!busy else {return};sourceViewer.dismiss();pause()
        // The montage was set for a size, so the export begins with it.
        // Settings from a proposal the user has just accepted stay as they were accepted.
        if deliveryKept {deliveryKept=false;showingExport=true;return}
        let even=delivery.even
        if delivery.preset == .film && project.four {delivery=Delivery(.four)} else if delivery.preset == .four && !project.four {delivery=Delivery(.film)}
        delivery.even=even
        showingExport=true}
    var exportLeft:String {
        guard let p=exporting,p>0.03,let t=exportStarted else {return ""}
        return tr("zostało ok. ")+Transfer.time(Date().timeIntervalSince(t)*(1-p)/p)
    }
    func smoothen(_ ids:Set<UUID>) {
        var p=project
        for i in p.clips.indices where ids.contains(p.clips[i].id) {p.clips[i].smooth=true}
        for i in p.layers.indices where ids.contains(p.layers[i].clip.id) {p.layers[i].clip.smooth=true}
        smoothProblem=nil;update(p,at:index,seek:position)
    }
    func export() {
        let d=delivery,panel=NSSavePanel()
        panel.nameFieldStringValue=title+(project.format == .wide ? "":" "+project.format.rawValue.replacingOccurrences(of:":",with:"x"))+"."+d.ending
        panel.allowedContentTypes=[d.ending=="mp4" ? .mpeg4Movie:.quickTimeMovie]
        panel.begin {status in
            guard status == .OK,let url=panel.url else {return}
            self.export(to:url,add:self.exportToPhotos ? PhotoAdd.add:nil)
        }
    }
    func export(to url:URL,add:((URL) async throws->Void)?) {
        guard ready,!busy else {return}
        let p=exportGuide ? project.tuned:project,d=delivery,cpu=cpu
        smoothTask?.cancel();smoothing=nil
        let store=smoothStore
        exportStage="Zapisuję film";busy=true;exporting=0;exportStarted=Date();note=tr("Eksportuję ")+url.lastPathComponent
        let awake=ProcessInfo.processInfo.beginActivity(options:[.userInitiated,.idleSystemSleepDisabled],reason:tr("Eksport filmu"))
        exportTask=Task {
            var problem:String?
            do {
                let prep=PrepStore(folder:store.folder)
                let wants=prep.missing(await p.preps()),crowd=Double(wants.filter{$0.kind == .person}.count);var found=0.0
                for need in wants {
                    // People are found in many short pieces, which make one line of progress.
                    let done=found,many=need.kind == .person ? crowd:1,from=need.kind == .person ? done:0
                    if exportStage != need.kind.stage {exportStage=need.kind.stage;exporting=0;exportStarted=Date()}
                    try await prep.make(need,progress:{x in Task {@MainActor in if self.exporting != nil,self.exportStage==need.kind.stage {self.exporting=max(self.exporting!,(from+x)/many)}}})
                    if need.kind == .person {found+=1;if found<crowd {continue}}
                    exportStage="Zapisuję film";exporting=0;exportStarted=Date()
                }
                // Places found in every frame, those not ready yet.
                let shapes=FoundStore(folder:store.folder),chase=shapes.missing(p.foundNeeds())
                if !chase.isEmpty {
                    if chase.contains(where:{$0.quest.kind == .depth}),!DepthShelf.shared.ready {throw Failure.message(tr("Miejsce „Głębia” wymaga modelu AI. Pobierz go w kafelku tego miejsca albo je wyłącz."))}
                    let depth=chase.contains{$0.quest.kind == .depth} ? try await Task.detached{try DepthShelf.shared.model()}.value:nil
                    for kind in Quest.Kind.allCases {
                        let some=chase.filter{$0.quest.kind==kind};guard !some.isEmpty else {continue}
                        exportStage=kind.stage;exporting=0;exportStarted=Date()
                        for (n,need) in some.enumerated() {
                            let from=Double(n),many=Double(some.count)
                            try await FoundMaker.make(need,in:shapes,depth:depth,progress:{x in Task {@MainActor in if self.exporting != nil,self.exportStage==kind.stage {self.exporting=max(self.exporting!,(from+x)/many)}}})
                        }
                    }
                    exportStage="Zapisuję film";exporting=0;exportStarted=Date()
                }
                let gone=EraseStore(folder:store.folder)
                for need in gone.missing(await p.eraseNeeds()) {
                    exportStage=Studio.erasing;exporting=0;exportStarted=Date()
                    try await EraseMaker.make(need,in:gone,painter:try paintModel.painter(),progress:{x in Task {@MainActor in if self.exporting != nil,self.exportStage==Studio.erasing {self.exporting=max(self.exporting!,x)}}})
                    exportStage="Zapisuję film";exporting=0;exportStarted=Date()
                }
                let needs=store.missing(await p.smoothNeeds(erased:gone))
                if !needs.isEmpty {
                    exportStage="Dorabiam klatki"
                    for (n,need) in needs.enumerated() {_=try await SmoothMaker.make(need,in:store,progress:{x in Task {@MainActor in if self.exporting != nil,self.exportStage=="Dorabiam klatki" {self.exporting=max(self.exporting!,(Double(n)+x)/Double(needs.count))}}})}
                    exportStage="Zapisuję film";exporting=0;exportStarted=Date()
                }
                try await Movie.make(p,fine:true,cpu:cpu,smooth:store,hdr:d.bright).export(url,protecting:Array(p.paths),as:d,part:p.part,progress:{x in Task {@MainActor in if self.exporting != nil {self.exporting=max(self.exporting!,x)}}})
                let r=await Delivery.hand(url,add);note=r.note;problem=r.problem
            } catch is CancellationError {note=tr("Przerwano eksport. Nie zapisano pliku.")}
            catch {problem=error.localizedDescription;note=tr("Eksport się nie udał.")}
            ProcessInfo.processInfo.endActivity(awake)
            exporting=nil;exportTask=nil;busy=false;showingExport=false
            // The sheet has to leave before an alert can come.
            if let problem {try? await Task.sleep(nanoseconds:600_000_000);alert=problem}
            makeSmooth()
        }
    }
    func stopExport() {exportTask?.cancel()}
}
