import SwiftUI
import AVFoundation

extension Studio {
    static let erasing="Usuwam obiekt"
    var smoothStore:SmoothStore {SmoothStore(folder:proxies.folder)}
    // Makes missing frames after the montage has been still for a moment. The preview works on ordinary frames until then.
    func makeSmooth(again:Bool=false) {
        if again {smoothProblem=nil}
        smoothTask?.cancel()
        let p=project,store=smoothStore
        guard smoothProblem==nil,p.prepares,eraser.part==nil else {
            smoothing=nil
            if !p.prepares {smoothProblem=nil}
            makeCalm();return
        }
        smoothTask=Task {
            var made=false
            do {
                let clean=EraseStore(folder:store.folder),gone=clean.missing(await p.eraseNeeds())
                var first=store.missing(await p.smoothNeeds(erased:clean));let prep=PrepStore(folder:store.folder),all=await p.preps(),people=all.filter{$0.kind == .person || $0.kind == .drift}
                // Found earlier, for another clip or before the program was opened.
                if !people.isEmpty {await Task.detached{prep.load(people)}.value;redraw()}
                let lights=all.filter{$0.kind == .light};if !lights.isEmpty {await Task.detached{prep.load(lights)}.value;movie?.grades.set(project);redraw();objectWillChange.send()}
                let wants=nearest(prep.missing(all)),crowd=wants.filter{$0.kind == .person}.count;var met=0
                // So is what was found around clicks, in the sky and by distance. Without its model depth waits and stops nothing else.
                let found=FoundStore(folder:store.folder),sought=p.foundNeeds()
                if !sought.isEmpty {await Task.detached{FoundShelf.shared.load(sought,found)}.value;redraw()}
                let chase=sorted(found.missing(sought).filter{$0.quest.kind != .depth || DepthShelf.shared.ready})
                if first.isEmpty,wants.isEmpty,gone.isEmpty,chase.isEmpty {if !Task.isCancelled {smoothing=nil;makeCalm()};return}
                try await Task.sleep(nanoseconds:900_000_000)
                if crowd>0,let c=target ?? current,c.seeksPerson {
                    // What is on the screen first, so the place is seen at once.
                    workStage=Prep.Kind.person.stage;smoothing=(0,1)
                    try await SilhouetteMaker.first(c.path,c.source(at:part(of:c)*c.length),SilhouetteMaker.rate(c,p.fps));redraw()
                }
                // The sky has to be found before its movement is measured, so this comes last.
                @MainActor func work(_ some:[Prep]) async throws {for need in some where prep.find(need)==nil {
                    if need.kind == .person {
                        // Many short pieces, one line of progress. They are drawn from memory, so no new preview is needed.
                        let done=Double(met);workStage=need.kind.stage;smoothing=(done/Double(crowd),1)
                        try await prep.make(need,rest:{while await self.playing,!Task.isCancelled {try? await Task.sleep(nanoseconds:200_000_000)}},progress:{x in Task {@MainActor in if let was=self.smoothing,self.workStage==need.kind.stage,!(self.smoothTask?.isCancelled ?? true) {self.smoothing=(max((done+x)/Double(crowd),was.part),1)}}})
                        met+=1;redraw();continue
                    }
                    workStage=need.kind.stage;smoothing=(0,1)
                    try await prep.make(need,rest:{while await self.playing,need.kind == .drift,!Task.isCancelled {try? await Task.sleep(nanoseconds:200_000_000)}},progress:{x in Task {@MainActor in if let was=self.smoothing,self.workStage==need.kind.stage,!(self.smoothTask?.isCancelled ?? true) {self.smoothing=(max(x,was.part),1)}}})
                    // Brightness is evened while drawing, so the montage need not be built again.
                    if need.kind == .light {movie?.grades.set(project);redraw();continue}
                    if need.kind == .drift {movie?.grades.set(project);redraw();objectWillChange.send();continue}
                    made=true
                }}
                try await work(wants.filter{$0.kind != .drift})
                try await seek(chase,found)
                try await work(wants.filter{$0.kind == .drift})
                for need in gone where clean.find(need)==nil {
                    workStage=Studio.erasing;smoothing=(0,1);eraser.began=Date();let painter=try paintModel.painter()
                    let work=Task.detached(priority:.medium){try await EraseMaker.make(need,in:clean,painter:painter,rest:{while await self.playing,!Task.isCancelled {try? await Task.sleep(nanoseconds:200_000_000)}},progress:{x in Task {@MainActor in if let was=self.smoothing,self.workStage==Studio.erasing,!(self.smoothTask?.isCancelled ?? true) {self.smoothing=(max(x,was.part),1)}}})}
                    _=try await withTaskCancellationHandler{try await work.value} onCancel:{work.cancel()};made=true
                }
                // Missing frames are made from films that no longer show the object.
                if !gone.isEmpty {first=store.missing(await p.smoothNeeds(erased:clean))}
                if !first.isEmpty {workStage="Dorabiam klatki"}
                for (n,need) in first.enumerated() where store.find(need)==nil {
                    smoothing=(0,first.count-n)
                    // Half a second more on both sides, so a small change of the edges needs no new file.
                    var wide=need
                    if let m=try? await MediaCache.shared.get(need.path),!need.path.contains("/usuniete-") {wide=SmoothStore.Need(path:need.path,from:max(m.range.start.seconds,need.from-0.5),to:min(m.range.end.seconds,need.to+0.5),times:need.times)}
                    _=try await SmoothMaker.make(wide,in:store,progress:{x in Task {@MainActor in if self.smoothing?.left==first.count-n,!(self.smoothTask?.isCancelled ?? true) {self.smoothing=(max(x,self.smoothing!.part),first.count-n)}}})
                    made=true
                }
                try Task.checkCancellation()
                smoothing=nil
                // The new picture comes when nothing is played or built.
                while made,playing || busy {try await Task.sleep(nanoseconds:200_000_000)}
                if made,ready {prepare(project)} else {makeCalm()}
            } catch is CancellationError {}
            catch {if !Task.isCancelled {smoothing=nil;smoothProblem=error.localizedDescription}}
        }
    }
    // Pieces of the chosen clip go first. Those of one object keep their order, because each begins where the one before ended.
    private func sorted(_ all:[FoundStore.Need])->[FoundStore.Need] {
        guard let c=target ?? current else {return all}
        let t=c.source(at:part(of:c)*c.length),mine=all.filter{$0.path==c.path},things=mine.filter{$0.quest.kind == .object}
        func far(_ n:FoundStore.Need)->Double {let mid:Double=(n.from+n.to)/2;return abs(mid-t)}
        let rest=mine.filter{$0.quest.kind != .object}.sorted{far($0)<far($1)}
        return things+rest+all.filter{$0.path != c.path}
    }
    private func seek(_ all:[FoundStore.Need],_ store:FoundStore) async throws {
        guard !all.isEmpty else {return}
        // The model opens for some seconds, the first time for longer, so its line is shown at once.
        if all.contains(where:{$0.quest.kind == .depth}) {workStage=Quest.Kind.depth.stage;smoothing=(0,1)}
        let depth=all.contains{$0.quest.kind == .depth} ? try await Task.detached{try DepthShelf.shared.model()}.value:nil
        try Task.checkCancellation()
        // What is on the screen first, so the place is seen at once.
        if let c=target ?? current {
            for q in c.quests where all.contains(where:{$0.quest==q && $0.path==c.path}) {
                workStage=q.kind.stage;smoothing=(0,1);let t=moment(c),rate=SilhouetteMaker.rate(c,project.fps)
                if try await FoundMaker.first(q,c.path,t,rate,depth:depth) {redraw()}
                else if q.kind == .object {throw Failure.message(tr("Nie widać obiektu w tym miejscu. Kliknij go dokładniej."))}
            }
        }
        for kind in Quest.Kind.allCases {
            let some=all.filter{$0.quest.kind==kind}
            for (n,need) in some.enumerated() where !store.has(need) {
                let done=Double(n),many=Double(some.count);workStage=kind.stage;smoothing=(done/many,1)
                try await FoundMaker.make(need,in:store,depth:depth,rest:{while await self.playing,!Task.isCancelled {try? await Task.sleep(nanoseconds:200_000_000)}},progress:{x in Task {@MainActor in if let was=self.smoothing,self.workStage==kind.stage,!(self.smoothTask?.isCancelled ?? true) {self.smoothing=(max((done+x)/many,was.part),1)}}})
                redraw()
            }
        }
    }
    // People are looked for around the playhead first.
    private func nearest(_ all:[Prep])->[Prep] {
        guard let c=target ?? current else {return all}
        let t=c.source(at:part(of:c)*c.length)
        func far(_ p:Prep)->Double {p.path==c.path ? abs((p.from+p.to)/2-t):1e6+p.from}
        return all.filter{$0.kind != .person}+all.filter{$0.kind == .person}.sorted{far($0)<far($1)}
    }
    func stopSmooth() {smoothTask?.cancel();smoothing=nil;smoothProblem=workStage=="Dorabiam klatki" ? tr("Przerwano dorabianie klatek."):tr("Przerwano. ")+trName(workStage)+tr(" od nowa po „Spróbuj ponownie”.")}
}
struct RateMenu:View {
    @ObservedObject var s:Studio
    var body:some View {
        Menu(tr("\(s.project.fps) kl./s")) {
            ForEach(Project.rates,id:\.self){n in Button(tr("\(n) kl./s")+(n==60 ? tr("  ruch jest gładszy"):tr("  mniejszy plik"))+(n==s.project.fps ? "  ✓":"")){s.rate(n)}}
        }.menuStyle(.borderlessButton).font(.system(size:12,weight:.medium)).frame(width:74)
        .padding(.horizontal,8).padding(.vertical,3).background(RoundedRectangle(cornerRadius:4).fill(Color.key)).overlay(RoundedRectangle(cornerRadius:4).stroke(Color.black.opacity(0.8),lineWidth:1))
        .disabled(s.busy).help(tr("Liczba klatek gotowego filmu. 60 ma sens dla nagrań w 60 klatkach bez dużych zwolnień."))
    }
}
struct SmoothTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    @State private var fps:Double?
    private var times:Int {fps.map{SmoothStore.times(clip,fps:$0,out:Double(s.project.fps))} ?? 1}
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            Toggle(tr("Płynne zwolnienie"),isOn:Binding(get:{clip.smooth},set:{on in s.smoothProblem=nil;s.change{$0.smooth=on}})).font(.small).disabled(!s.ready)
                .help(tr("Zmora dorabia klatki, których brakuje w zwolnieniu. Liczy je Twój Mac, bez internetu."))
            if clip.smooth {
                if fps != nil,times<2 {hint(tr("Przy tej prędkości nagranie ma dość klatek, więc nic nie trzeba dorabiać."))}
                else if let x=s.smoothing,s.workStage=="Dorabiam klatki" {
                    ProgressView(value:x.part).tint(.copper).accessibilityLabel(tr("Postęp dorabiania klatek"))
                    HStack {hint(tr("Dorabiam klatki  •  \(Int(x.part*100))%")+(x.left>1 ? tr("  •  w kolejce \(x.left-1)"):""));Spacer();Button(tr("Przerwij")){s.stopSmooth()}.controlSize(.small)}
                } else if let p=s.smoothProblem,s.workStage=="Dorabiam klatki" {
                    Text(p).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)
                    Button(tr("Spróbuj ponownie")){s.makeSmooth(again:true)}.controlSize(.small)
                } else {hint(tr("Szprychy, śmigła i gałęzie tuż przy kamerze mogą falować. Obejrzyj wynik."))}
            } else if times>1 {hint(tr("W tym zwolnieniu klatki się powtarzają. Płynne zwolnienie dorobi brakujące."))}
        }.task(id:clip.path){fps=try? await MediaCache.shared.get(clip.path).fps}
    }
    private func hint(_ t:String)->some View {Text(t).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
}
