import SwiftUI

// One encoding at a time, only after "Rozpocznij". Nothing resumes by itself after a restart.
@MainActor final class ProxyQueue:ObservableObject {
    struct Job:Identifiable {
        enum State:Equatable {case waiting,working,done,failed(String)}
        let id=UUID()
        let path:String
        let kind:ProxyKind
        var state=State.waiting
        var progress=0.0
    }
    @Published var jobs:[Job]=[]
    @Published var paused=false {didSet{gate.paused=paused;if !paused {next()}}}
    @Published var folder:URL {didSet{UserDefaults.standard.set(folder.path,forKey:"proxyFolder")}}
    var finished:()->Void={}
    private let gate=Gate()
    private var task:Task<Void,Never>?
    var store:ProxyStore {ProxyStore(folder:folder)}
    var active:Bool {jobs.contains{$0.state == .waiting || $0.state == .working}}
    var line:String? {
        guard let j=jobs.first(where:{$0.state == .working}) ?? jobs.first(where:{$0.state == .waiting}) else {return nil}
        let left=jobs.filter{$0.state == .waiting}.count
        return tr("Proxy ")+(paused ? tr("wstrzymane"):"\(Int(j.progress*100))%")+(left>0 ? tr("  •  w kolejce \(left)"):"")
    }
    init() {
        folder=UserDefaults.standard.string(forKey:"proxyFolder").map{URL(fileURLWithPath:$0)}
            ?? Storage.home("Proxy",in:FileManager.default.urls(for:.moviesDirectory,in:.userDomainMask)[0])
    }
    func start(_ paths:[String],_ kind:ProxyKind) {
        jobs.removeAll{$0.state != .waiting && $0.state != .working}
        let known=Set(jobs.map{$0.path})
        jobs+=paths.filter{!known.contains($0)}.map{Job(path:$0,kind:kind)}
        next()
    }
    func cancel() {
        jobs.removeAll{$0.state == .waiting}
        task?.cancel()
        if paused {paused=false}
    }
    private func set(_ id:UUID,_ f:(inout Job)->Void) {if let i=jobs.firstIndex(where:{$0.id==id}) {f(&jobs[i])}}
    private func next() {
        guard task==nil,!paused,let job=jobs.first(where:{$0.state == .waiting}) else {return}
        set(job.id){$0.state = .working}
        let store=store,gate=gate
        task=Task {
            do {
                _=try await ProxyMaker.make(job.path,job.kind,in:store,gate:gate,progress:{p in
                    Task {@MainActor in self.set(job.id){if $0.state == .working {$0.progress=p}}}
                })
                set(job.id){$0.state = .done;$0.progress=1}
                finished()
            } catch is CancellationError {jobs.removeAll{$0.id==job.id}}
            catch {set(job.id){$0.state = .failed(error.localizedDescription)}}
            task=nil;next()
        }
    }
}
struct ProxySheet:View {
    @ObservedObject var s:Studio
    @ObservedObject var q:ProxyQueue
    @State private var chosen=Set<String>()
    @State private var kind=ProxyKind()
    @State private var media:[String:Media]=[:]
    private var items:[Clip] {s.project.library.filter{media[$0.path]?.video != nil && !$0.still}}
    private var need:Int64 {chosen.compactMap{media[$0]}.reduce(0){$0+kind.suited($1.hdr).bytes($1)}}
    private func size(_ n:Int64)->String {ByteCountFormatter.string(fromByteCount:n,countStyle:.file)}
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(tr("Proxy do płynnego podglądu")).font(.title2.bold())
            Text(tr("Mniejsze kopie całych filmów. Eksport i dźwięk zawsze korzystają z oryginałów.")).foregroundColor(.faint)
            HStack {
                Button(tr("Użyte na osi")){chosen=s.project.used.intersection(items.map{$0.path})}
                Button(tr("Wszystkie")){chosen=Set(items.map{$0.path})}
                Button(tr("Żadne")){chosen=[]}
                Spacer()
                Text(tr("Wysokość"))
                Segments($kind.height,[(540,"540p"),(720,"720p")]).frame(width:130)
                Segments($kind.codec,[(ProxyKind.Codec.prores,"ProRes"),(.h264,"H.264")]).frame(width:150)
            }.disabled(q.active)
            List(items){c in
                HStack {
                    Toggle(isOn:Binding(get:{chosen.contains(c.path)},set:{if $0 {chosen.insert(c.path)} else {chosen.remove(c.path)}})){
                        Text(c.name).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    if media[c.path]?.hdr==true {Text("HDR • ProRes").font(.small).foregroundColor(.warn)}
                    Text(status(c)).font(.small.monospacedDigit()).foregroundColor(.faint).lineLimit(1)
                }
            }.scrollContentBackground(.hidden).frame(height:230).plate(2).disabled(q.active)
            HStack {
                Text(q.folder.path).font(.small).lineLimit(1).truncationMode(.middle).foregroundColor(.faint)
                Button(tr("Zmień folder…")){pick()}.disabled(q.active)
                Spacer()
                Text(tr("Około ")+size(need)+tr("  •  wolne ")+(ProxyStore.free(q.folder).map(size) ?? "?")).monospacedDigit()
            }
            HStack {
                if q.active {
                    Button(q.paused ? tr("Wznów"):tr("Wstrzymaj")){q.paused.toggle()}
                    Button(tr("Anuluj tworzenie")){q.cancel()}
                    Text(q.line ?? "").foregroundColor(.copper)
                }
                Spacer()
                Button(tr("Zamknij")){s.showingProxy=false}.keyboardShortcut(.cancelAction)
                Button(tr("Rozpocznij")){q.start(items.map{$0.path}.filter(chosen.contains),kind)}.buttonStyle(KeyStyle(tone:.copper)).disabled(chosen.isEmpty || q.active)
            }
        }.padding(22).frame(width:760).background(Color.ground).studioLook()
        .task {
            for c in s.project.library {if let m=try? await MediaCache.shared.get(c.path) {media[c.path]=m}}
        }
    }
    private func status(_ c:Clip)->String {
        if let j=q.jobs.first(where:{$0.path==c.path}) {
            switch j.state {
            case .waiting:return tr("w kolejce")
            case .working:return "\(Int(j.progress*100))%"
            case .failed(let t):return t
            case .done:break
            }
        }
        return q.store.find(c.path) == nil ? tr("oryginał"):tr("ma proxy")
    }
    private func pick() {
        let p=NSOpenPanel();p.canChooseDirectories=true;p.canChooseFiles=false;p.canCreateDirectories=true;p.prompt=tr("Wybierz")
        p.begin{if $0 == .OK,let u=p.url {q.folder=Storage.home("Proxy",in:u)}}
    }
}
