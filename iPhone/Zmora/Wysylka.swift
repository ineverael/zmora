import SwiftUI
import Photos

// Export of the whole montage to Photos.
@MainActor final class Sender:ObservableObject {
    enum State {case choice,running(Double),done(URL,String),stopped(Double,Bool)}   // stopped: how far it came, was it because the app left the screen
    @Published private(set) var state = State.choice
    @Published private(set) var step:String?      // what is made before the export itself
    @Published var problem:String?
    @Published private(set) var remains = ""          // how much longer, in words
    let fingers = Fingers()
    private var job:Task<Void,Never>?,away = false,first:(Date,Double)?,moved = Date()
    func start(_ p:Project,_ set:Delivery) {
        switch state {case .choice,.stopped:break;default:return}
        let d = set;first = nil;remains = tr("Liczę czas");fingers.begin(p);state = .running(0);away = false;step = tr("Przygotowuję film")
        job = Task {[weak self] in
            guard let self else {return}
            Awake.keep("eksport",true);Lite.shared.hold("eksport",true);defer {Awake.keep("eksport",false);Lite.shared.hold("eksport",false)}
            let clock = Task {[weak self] in while !Task.isCancelled {self?.tell();try? await Task.sleep(for:.seconds(1))}};defer {clock.cancel()}
            if let c = p.clips.first {fingers.first(await Thumbs.shared.still(c.path,c.start+min(0.5,c.span/2)))}
            let folder = URL.temporaryDirectory.appendingPathComponent("Eksport")
            do {
                // Asked first, so nobody waits for a film that cannot be saved.
                let ok = await PHPhotoLibrary.requestAuthorization(for:.addOnly)
                guard ok == .authorized || ok == .limited else {throw Failure.message(tr("Zmora nie ma zgody na zapis do Zdjęć. Włącz ją w Ustawieniach iPhone'a."))}
                try? FileManager.default.removeItem(at:folder);try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                let out = folder.appendingPathComponent(file(p.name)+"."+d.ending),from = Date()
                _ = try await Montage.prepare(p,strict:true) {n,v in Task {@MainActor [weak self] in self?.step = n+", "+percent(v)}}
                step = tr("Przygotowuję film")
                let film = try await Movie.make(p,fine:true,smooth:Montage.workshop)
                fingers.give(await Fingers.pictures(film,p.length))
                try Task.checkCancellation();step = nil
                try await film.export(out,protecting:Array(p.paths),as:d,progress:{v in Task {@MainActor [weak self] in
                    if let self,case .running(let was) = self.state {self.step = nil;self.reach(max(was,v))}
                }})
                try Task.checkCancellation()
                try await PHPhotoLibrary.shared().performChanges {PHAssetCreationRequest.forAsset().addResource(with:.video,fileURL:out,options:nil)}
                let size = Int64((try? out.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0),s = d.size(p.format)
                fingers.finish();state = .done(out,tr("\(Int(s.width)) × \(Int(s.height)), \(Say.size(size)). Eksport trwał \(Say.exact(Date().timeIntervalSince(from)))."))
            } catch {
                try? FileManager.default.removeItem(at:folder);step = nil
                if away || Task.isCancelled {var part = 0.0;if case .running(let v) = state {part = v};fingers.stop();state = .stopped(part,away)}
                else {state = .choice;problem = error.localizedDescription}
            }
        }
    }
    private func reach(_ v:Double) {
        if case .running(let was) = state,v>was {moved = Date();if first==nil {first = (moved,v);tell()}}
        state = .running(v);fingers.want = v
    }
    // Told once a second and rounded, so the number does not jump.
    private func tell() {
        guard case .running(let v) = state,step==nil else {return}
        guard v<0.985 else {remains = tr("Kończę");return}
        guard let (began,from) = first else {remains = tr("Liczę czas");return}
        let gone = Date().timeIntervalSince(began),done = v-from
        if Date().timeIntervalSince(moved)>4 {remains = tr("Jeszcze pracuję");return}
        guard gone>=1.5,done>=0.015 else {remains = tr("Liczę czas");return}
        let s = (1-v)*gone/done
        remains = s<5 ? tr("Jeszcze chwila"):s<55 ? tr("Zostało ok. \(Int((s/5).rounded(.up))*5) s"):tr("Zostało ok. \(max(1,Int((s/60).rounded()))) min")
    }
    func stop() {job?.cancel()}
    // The phone takes the encoder away from an app that is not on the screen.
    func left() {if case .running = state {away = true;job?.cancel()}}
    func clean() {if case .done(let u,_) = state {try? FileManager.default.removeItem(at:u.deletingLastPathComponent())}}
    private func file(_ s:String?)->String {
        let t = (s ?? "").components(separatedBy:CharacterSet(charactersIn:"/\\:?%*|\"<>\n")).joined(separator:" ").trimmingCharacters(in:CharacterSet(charactersIn:" ."))
        return t.isEmpty ? "Zmora":t
    }
}
struct SendView:View {
    let project:Project
    @StateObject private var s = Sender()
    @AppStorage("exportTune") private var tune = false      // music kept only for editing goes into this film too
    private var film:Project {var p = project;if tune {for k in p.layers.indices {p.layers[k].guide = false}};return p}
    @State private var preset = Delivery.Preset.instagram
    @AppStorage("evenLoudness") private var even = true
    @AppStorage("quality1080") private var fine = Delivery.Quality.normal
    @AppStorage("quality4K") private var fine4 = Delivery.Quality.normal
    private func delivery(_ k:Delivery.Preset)->Delivery {var d = Delivery(k);d.even = even;if k == .film {d.quality = fine};if k == .four {d.quality = fine4};return d}
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    private let kinds:[(Delivery.Preset,String,String)] = [(.instagram,"Instagram","Najlepsze ustawienia dla rolki i posta."),(.film,"Film 1080p","Do telefonu, komputera i YouTube."),(.four,"Film 4K","Największa jakość i największy plik.")]
    var body:some View {
        VStack(spacing:0) {
            ZStack {
                Text(title).font(.headline)
                if case .running = s.state {} else {HStack {Sign("xmark","Zamknij") {dismiss()};Spacer()}}
            }.padding(.horizontal,8).frame(height:44)
            if case .choice = s.state {choice} else {show}
        }
        .foregroundStyle(Shade.ink).background(Shade.ground.ignoresSafeArea())
        .onChange(of:phase) {_,p in if p == .background {s.left()}}
        .onDisappear {s.stop();s.clean()}
        .problem($s.problem)
    }
    private var title:String {switch s.state {case .choice:tr("Eksport");case .running:tr("Eksportuję");case .done:tr("Film gotowy");case .stopped:tr("Eksport przerwany")}}
    private var choice:some View {
        VStack(spacing:0) {
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    ForEach(kinds,id:\.1) {k,n,why in
                        let on = k==preset
                        VStack(spacing:0) {
                        Button {preset = k} label:{
                            HStack(spacing:14) {
                                Image(systemName:on ? "largecircle.fill.circle":"circle").font(.system(size:22)).foregroundStyle(on ? Shade.copper:Shade.faint)
                                VStack(alignment:.leading,spacing:2) {Text(trName(n)).font(.headline);Text(trName(why)).font(.subheadline).foregroundStyle(Shade.faint).multilineTextAlignment(.leading)}
                                Spacer(minLength:0)
                                Text(tr("ok. ")+Say.size(delivery(k).bytes(project.format,project.length,fps:project.fps))).font(.subheadline.monospacedDigit()).foregroundStyle(Shade.faint).layoutPriority(1)
                            }.padding(14).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
                        if on,k != .instagram {
                            Choice(all:Delivery.Quality.allCases.map{q in var d = delivery(k);d.quality = q;return (q,q.title+"\n\(Int(d.rate(project.format,fps:project.fps)/1_000_000)) Mb/s")},now:delivery(k).quality,lines:2) {if k == .four {fine4 = $0} else {fine = $0}}.padding(.horizontal,14).padding(.bottom,14)
                        }
                        }.background(on ? Shade.glow:Shade.card,in:RoundedRectangle(cornerRadius:12))
                    }
                    let z = Delivery(preset).size(project.format)
                    Text(tr("\(Int(z.width)) × \(Int(z.height)), \(project.fps) kl./s, \(Say.exact(project.length))")).font(.subheadline.monospacedDigit()).foregroundStyle(Shade.faint)
                    Switch(name:"Równa głośność",hint:"Film będzie tak głośny jak inne filmy w internecie.",on:even) {even = $0}.padding(.horizontal,14).padding(.vertical,8).background(Shade.card,in:RoundedRectangle(cornerRadius:12))
                    if project.layers.contains(where:{$0.guide && !$0.off}) {Switch(name:"Muzyka z montażu",hint:"Dodaj do filmu muzykę „Tylko do montażu”.",on:tune) {tune = $0}.padding(.horizontal,14).padding(.vertical,8).background(Shade.card,in:RoundedRectangle(cornerRadius:12))}
                    Text(tr("Gotowy film zapiszę w Zdjęciach. Nie wychodź ze Zmory do końca eksportu.")).font(.subheadline).foregroundStyle(Shade.faint)
                }.padding(16)
            }
            Divider().overlay(Shade.line)
            Button(tr("Eksportuj do Zdjęć")) {s.start(film,delivery(preset))}.buttonStyle(Key(main:true)).padding(.horizontal,16).padding(.vertical,12)
        }
    }
    // One animation for all the states, so it can come to its end.
    private var show:some View {
        let (part,over):(Double,Bool) = switch s.state {case .running(let v):(v,false);case .stopped(let v,_):(v,true);default:(1,true)}
        return VStack(spacing:0) {
            // Its colours are made for a dark ground.
            FingersView(fingers:s.fingers,part:part,over:over).frame(maxWidth:.infinity,maxHeight:.infinity).background(Shade.ground).environment(\.colorScheme,.dark).clipShape(RoundedRectangle(cornerRadius:18)).padding(.horizontal,12)
            switch s.state {
            case .running(let v):running(v)
            case .done(let u,let facts):done(u,facts)
            case .stopped(let v,let away):stopped(v,away)
            case .choice:EmptyView()
            }
        }
    }
    private func running(_ v:Double)->some View {
        VStack(spacing:0) {
            HStack(alignment:.firstTextBaseline) {
                Text("\(Int(v*100))%").font(.system(size:52,weight:.bold)).monospacedDigit().lineLimit(1).fixedSize()
                Spacer(minLength:12)
                Text(s.step ?? s.remains).font(.headline.monospacedDigit()).multilineTextAlignment(.trailing)
            }.accessibilityElement(children:.combine)
            Text(tr("Zostaw Zmorę na ekranie do końca.")).font(.subheadline).foregroundStyle(Shade.faint).frame(maxWidth:.infinity,alignment:.leading)
            Button(tr("Przerwij")) {s.stop()}.buttonStyle(Key()).padding(.top,28).padding(.horizontal,-8)
        }.padding(.horizontal,24).padding(.vertical,12)
    }
    private func words(_ title:String,_ facts:String)->some View {
        VStack(spacing:6) {
            Text(trName(title)).font(.title2.bold())
            Text(trName(facts)).font(.subheadline.monospacedDigit()).foregroundStyle(Shade.faint).multilineTextAlignment(.center)
        }.padding(.horizontal,24).padding(.bottom,24)
    }
    private func done(_ u:URL,_ facts:String)->some View {
        VStack(spacing:10) {
            words("Film jest w Zdjęciach",facts)
            ShareLink(item:u) {Label(tr("Udostępnij"),systemImage:"square.and.arrow.up")}.buttonStyle(Key())
            Button(tr("Gotowe")) {dismiss()}.buttonStyle(Key(main:true))
        }.padding(.horizontal,16).padding(.vertical,12)
    }
    private func stopped(_ v:Double,_ away:Bool)->some View {
        VStack(spacing:10) {
            words(tr("Przerwano na \(Int(v*100))%"),away ? "Zmora zeszła z ekranu. Filmu nie zapisano.":"Filmu nie zapisano.")
            Button(tr("Zamknij")) {dismiss()}.buttonStyle(Key())
            Button(tr("Eksportuj jeszcze raz")) {s.start(film,delivery(preset))}.buttonStyle(Key(main:true))
        }.padding(.horizontal,16).padding(.vertical,12)
    }
}
