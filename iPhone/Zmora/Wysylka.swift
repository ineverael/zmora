import SwiftUI
import Photos

// Export of the whole montage to Photos.
@MainActor final class Sender:ObservableObject {
    enum State {case choice,running(Double),done(URL,String)}
    @Published private(set) var state = State.choice
    @Published private(set) var step:String?      // what is made before the export itself
    @Published var problem:String?
    private var job:Task<Void,Never>?,away = false
    func start(_ p:Project,_ set:Delivery) {
        guard case .choice = state else {return}
        let d = set;state = .running(0);away = false;step = "Przygotowuję film"
        job = Task {[weak self] in
            guard let self else {return}
            Awake.keep("eksport",true);defer {Awake.keep("eksport",false)}
            let folder = URL.temporaryDirectory.appendingPathComponent("Eksport")
            do {
                // Asked first, so nobody waits for a film that cannot be saved.
                let ok = await PHPhotoLibrary.requestAuthorization(for:.addOnly)
                guard ok == .authorized || ok == .limited else {throw Failure.message("Zmora nie ma zgody na zapis do Zdjęć. Włącz ją w Ustawieniach iPhone'a.")}
                try? FileManager.default.removeItem(at:folder);try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                let out = folder.appendingPathComponent(file(p.name)+"."+d.ending),from = Date()
                _ = try await Montage.prepare(p,strict:true) {n,v in Task {@MainActor [weak self] in self?.step = n+", "+percent(v)}}
                step = nil
                try await Movie.make(p,fine:true,smooth:Montage.workshop).export(out,protecting:Array(p.paths),as:d,progress:{v in Task {@MainActor [weak self] in
                    if let self,case .running(let was) = self.state {self.step = nil;self.state = .running(max(was,v))}
                }})
                try Task.checkCancellation()
                try await PHPhotoLibrary.shared().performChanges {PHAssetCreationRequest.forAsset().addResource(with:.video,fileURL:out,options:nil)}
                let size = Int64((try? out.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0),s = d.size(p.format)
                state = .done(out,"\(Int(s.width)) × \(Int(s.height)), \(Say.size(size)). Eksport trwał \(Say.exact(Date().timeIntervalSince(from))).")
            } catch {
                try? FileManager.default.removeItem(at:folder);state = .choice
                if away {problem = "Eksport się przerwał, bo Zmora zeszła z ekranu. Uruchom go jeszcze raz i nie wychodź do końca."}
                else if !Task.isCancelled {problem = error.localizedDescription}
            }
        }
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
            }.padding(.horizontal,8).frame(height:52)
            switch s.state {
            case .choice:choice
            case .running(let v):running(v)
            case .done(let u,let facts):done(u,facts)
            }
        }
        .foregroundStyle(Shade.ink).background(Shade.ground.ignoresSafeArea())
        .onChange(of:phase) {_,p in if p == .background {s.left()}}
        .onDisappear {s.stop();s.clean()}
        .problem($s.problem)
    }
    private var title:String {switch s.state {case .choice:"Eksport";case .running:"Eksportuję";case .done:"Film gotowy"}}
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
                                VStack(alignment:.leading,spacing:2) {Text(n).font(.headline);Text(why).font(.subheadline).foregroundStyle(Shade.faint).multilineTextAlignment(.leading)}
                                Spacer(minLength:0)
                                Text("ok. "+Say.size(delivery(k).bytes(project.format,project.length,fps:project.fps))).font(.subheadline.monospacedDigit()).foregroundStyle(Shade.faint).layoutPriority(1)
                            }.padding(14).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
                        if on,k != .instagram {
                            Choice(all:Delivery.Quality.allCases.map{q in var d = delivery(k);d.quality = q;return (q,q.title+"\n\(Int(d.rate(project.format,fps:project.fps)/1_000_000)) Mb/s")},now:delivery(k).quality,lines:2) {if k == .four {fine4 = $0} else {fine = $0}}.padding(.horizontal,14).padding(.bottom,14)
                        }
                        }.background(on ? Shade.glow:Shade.card,in:RoundedRectangle(cornerRadius:12))
                    }
                    let z = Delivery(preset).size(project.format)
                    Text("\(Int(z.width)) × \(Int(z.height)), \(project.fps) kl./s, \(Say.exact(project.length))").font(.subheadline.monospacedDigit()).foregroundStyle(Shade.faint)
                    Switch(name:"Równa głośność",hint:"Film będzie tak głośny jak inne filmy w internecie.",on:even) {even = $0}.padding(.horizontal,14).padding(.vertical,8).background(Shade.card,in:RoundedRectangle(cornerRadius:12))
                    Text("Gotowy film zapiszę w Zdjęciach. Nie wychodź ze Zmory do końca eksportu.").font(.subheadline).foregroundStyle(Shade.faint)
                }.padding(16)
            }
            Divider().overlay(Shade.line)
            Button("Eksportuj do Zdjęć") {s.start(project,delivery(preset))}.buttonStyle(Key(main:true)).padding(.horizontal,16).padding(.vertical,12)
        }
    }
    private func running(_ v:Double)->some View {
        VStack(spacing:18) {
            Spacer()
            Cover(project:project).scaleEffect(1.6).padding(.bottom,36)
            Text("\(Int(v*100))%").font(.system(size:44,weight:.bold)).monospacedDigit()
            ProgressView(value:v).padding(.horizontal,48)
            if let t = s.step {Text(t).font(.headline.monospacedDigit())}
            Text("Zostaw Zmorę na ekranie do końca.").font(.subheadline).foregroundStyle(Shade.faint)
            Spacer()
            Button("Przerwij") {s.stop()}.buttonStyle(Key()).padding(.horizontal,16).padding(.vertical,12)
        }
    }
    private func done(_ u:URL,_ facts:String)->some View {
        VStack(spacing:14) {
            Spacer()
            Image(systemName:"checkmark.circle.fill").font(.system(size:64)).foregroundStyle(Shade.copper)
            Text("Film jest w Zdjęciach").font(.title2.bold())
            Text(facts).font(.subheadline.monospacedDigit()).foregroundStyle(Shade.faint).multilineTextAlignment(.center).padding(.horizontal,24)
            Spacer()
            VStack(spacing:10) {
                ShareLink(item:u) {Label("Udostępnij",systemImage:"square.and.arrow.up")}.buttonStyle(Key())
                Button("Gotowe") {dismiss()}.buttonStyle(Key(main:true))
            }.padding(.horizontal,16).padding(.vertical,12)
        }
    }
}
