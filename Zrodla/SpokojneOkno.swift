import SwiftUI
import AVFoundation

// Steadied clips being drawn into files for the preview. It lives apart from the montage, so the window does not redraw with every percent.
@MainActor final class CalmWork:ObservableObject {
    @Published fileprivate(set) var waiting:[UUID]=[]     // the first one is being drawn
    @Published fileprivate(set) var part=0.0
    @Published fileprivate(set) var held=false
    @Published fileprivate(set) var problem:String?
    // Off until the user asks for it: an ordinary preview keeps up on most computers.
    @Published var on=UserDefaults.standard.bool(forKey:"calmFiles") {didSet{UserDefaults.standard.set(on,forKey:"calmFiles");if !on {task?.cancel();problem=nil}}}
    fileprivate var task:Task<Void,Never>?
    fileprivate func step(_ x:Double) {if x-part>=0.01 || x<part {part=x}}
}
extension Studio {
    private struct Unwanted:Error {}
    // Goes through clips one after another and looks at the montage anew after each, so ordinary editing never stops it.
    func makeCalm() {
        guard calm.on,calm.task==nil else {return}
        calm.task=Task {
            defer {calm.task=nil;calm.waiting=[];calm.held=false}
            let store=smoothStore,files=CalmStore(folder:store.folder);var tried=Set<String>()
            calm.problem=nil
            while !Task.isCancelled {
                let all=await project.calmNeeds(store),left=all.filter{files.find($0)==nil && !tried.contains($0.mark)}
                // The clip under the playhead comes first.
                guard let need=left.first(where:{$0.clip.id==current?.id}) ?? left.first else {
                    calm.waiting=[]
                    // What was finished while the film played or something was being built.
                    let ripe=Set(all.filter{files.find($0) != nil}.map{$0.mark})
                    while !Task.isCancelled,playing || busy || !ready {try? await Task.sleep(nanoseconds:200_000_000);if project.clips.isEmpty {return}}
                    if !ripe.subtracting(movie.map{Set($0.calm.values)} ?? []).isEmpty {
                        let before=project;await swapCalm()
                        // Edited in the meantime: look once more.
                        if project.apart != before.apart {continue}
                    }
                    return
                }
                calm.waiting=[need.clip.id]+left.map{$0.clip.id}.filter{$0 != need.clip.id};calm.part=0
                do {
                    try await files.make(need,rest:{[weak self] in try await self?.calmRest(need)},progress:{x in Task {@MainActor [weak self] in self?.calm.step(x)}})
                    files.tidy(need.clip.path,keep:Set(await project.calmNeeds(store).compactMap{files.url($0)?.lastPathComponent}))
                    if ready,!playing,!busy {await swapCalm()}
                } catch is Unwanted {} catch is CancellationError {return}
                catch {tried.insert(need.mark);calm.problem=error.localizedDescription}
            }
        }
    }
    // Watching the film, exporting and other work come first.
    private func calmRest(_ need:CalmStore.Need) async throws {
        while true {
            if project.calmMark(need.clip.id) != need.mark {throw Unwanted()}
            guard playing || busy || smoothing != nil || eraser.part != nil else {break}
            if calm.held != playing {calm.held=playing}
            try await Task.sleep(nanoseconds:200_000_000)
        }
        if calm.held {calm.held=false}
    }
    // The preview quietly gets the finished files.
    private func swapCalm() async {
        let p=project,map=useProxy ? proxies.store.map(p.used):[:]
        guard !eraser.hidden,let m=try? await Movie.make(p,proxies:map,preview:true,cpu:cpu,smooth:smoothStore),project.apart==p.apart,ready,!busy,!playing else {return}
        m.grades.compare=compare;show(movie:m)
    }
}
// A thin line over a clip whose steadied file is not ready yet. It fills up and goes away.
struct CalmLine:View {
    @ObservedObject var c:CalmWork
    let id:UUID,width:Double
    var body:some View {
        if c.waiting.contains(id) {
            ZStack(alignment:.leading) {
                Rectangle().fill(Color.black.opacity(0.75))
                Rectangle().fill(Color.copper.opacity(0.35))
                if c.waiting.first==id {Rectangle().fill(Color.copper).frame(width:max(2,width*c.part))}
            }.frame(width:width,height:4).allowsHitTesting(false).accessibilityElement().accessibilityLabel(tr("To ujęcie renderuje się do płynnego podglądu"))
        }
    }
}
struct CalmStatus:View {
    @ObservedObject var c:CalmWork
    var body:some View {
        if !c.waiting.isEmpty {
            Group {
                if c.held {Text(tr("Renderowanie czeka, aż zatrzymasz film"))}
                else if c.waiting.count>1 {Text(tr("Renderuję podgląd  •  \(Int(c.part*100))%  •  w kolejce \(c.waiting.count-1)"))}
                else {Text(tr("Renderuję podgląd  •  \(Int(c.part*100))%"))}
            }.monospacedDigit().foregroundColor(.copper).help(tr("Ustabilizowane ujęcia zapisują się w gotowe pliki, żeby podgląd szedł płynnie. Podczas odtwarzania praca czeka."))
        } else if let p=c.problem {Text(tr("Nie udało się przygotować płynnego podglądu")).foregroundColor(.warn).help(p)}
    }
}
struct CalmSwitch:View {
    @ObservedObject var s:Studio
    @ObservedObject var c:CalmWork
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            Toggle(tr("Renderuj do płynnego podglądu"),isOn:Binding(get:{c.on},set:{c.on=$0;s.makeCalm()})).font(.small)
            Text(tr("Włącz, gdy podgląd mimo wszystko się zacina. Nad ujęciem pojawi się kreska, a na dole okna procent. Dotyczy wszystkich ujęć z żyroskopem.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
        }
    }
}
