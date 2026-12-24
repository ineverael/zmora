import SwiftUI
import AVFoundation

// Work on one object at a time, from drawing it to the finished film without it.
@MainActor final class EraseDesk:ObservableObject {
    enum Aim:Equatable {case new,again(UUID)}
    @Published var aim:Aim?                 // waiting for a drawing on the preview
    @Published var draft:Erase?
    @Published var clip:UUID?
    @Published var moving=true
    @Published var part:Double?
    @Published var stage=""
    @Published var trial:EraseMaker.Trial?
    @Published var chosen=false             // the user picked the way
    @Published var hidden=false             // shows the recording as it was
    @Published var getting:Double?
    @Published var ready=false
    var at=0.0,task:Task<Void,Never>?,fetch:Task<Void,Never>?,began=Date()
    var folder=FileManager.default.temporaryDirectory.appendingPathComponent("ZmoraProby")
    init() {
        // Trials left by an earlier run.
        for u in (try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.contentModificationDateKey])) ?? [] where u.lastPathComponent.hasPrefix("proba-") {
            if let t=(try? u.resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate,t<Date(timeIntervalSinceNow:-86400) {try? FileManager.default.removeItem(at:u)}
        }
    }
    func clear() {task?.cancel();task=nil;aim=nil;draft=nil;clip=nil;part=nil;if let t=trial {try? FileManager.default.removeItem(at:t.file)};trial=nil}
}
extension Studio {
    var paintModel:PaintModel {PaintModel(folder:storage.app.appendingPathComponent("Modele/LaMa"))}
    func pointErase(_ a:EraseDesk.Aim) {
        guard ready,let c=target else {return}
        pause();pointing=false
        if a == .new {
            guard c.erased.count<Erase.most else {alert=tr("W jednym ujęciu można usunąć najwyżej \(Erase.most) obiekty.");return}
            eraser.clear()
        }
        eraser.clip=c.id;eraser.aim=a
    }
    private func now(_ c:Clip)->Double {min(c.end-0.02,max(c.start,c.source(at:part(of:c)*c.length)))}
    // The user has drawn around something.
    func drew(_ b:CGRect) {
        guard let a=eraser.aim,let c=target,c.id==eraser.clip else {return}
        eraser.aim=nil
        if case .again(let id)=a {again(id,b,c);return}
        eraser.at=now(c)
        eraser.draft=Erase(x:b.midX,y:b.midY,width:min(1,max(0.005,b.width)),height:min(1,max(0.005,b.height)),round:eraser.draft?.round ?? true)
    }
    private func run(_ stage:String,_ work:@escaping () async throws->Void) {
        eraser.task?.cancel();smoothTask?.cancel();smoothing=nil;eraser.stage=stage;eraser.part=0;eraser.began=Date()
        eraser.task=Task {
            do {try await work()} catch is CancellationError {note=tr("Przerwano.")} catch {if !Task.isCancelled {alert=error.localizedDescription}}
            if !Task.isCancelled {eraser.part=nil};makeSmooth()
        }
    }
    private func step(_ from:Double,_ size:Double)->(Double)->Void {{x in Task {@MainActor in if let p=self.eraser.part {self.eraser.part=max(p,from+size*x)}}}}
    private func follow(_ c:Clip,_ b:CGRect,_ at:Double,from low:Double?=nil,_ tell:@escaping (Double)->Void) async throws->Trail {
        let m=try await MediaCache.shared.get(c.path),a=low ?? max(m.range.start.seconds,c.start-EraseMaker.spare),z=min(m.range.end.seconds,c.end+EraseMaker.spare)
        let work=Task.detached(priority:.userInitiated){try await Tracker.follow(c.path,in:a...z,from:at,box:Erase.wide(b),progress:tell)}
        return try await withTaskCancellationHandler{try await work.value} onCancel:{work.cancel()}
    }
    // way: nothing means that Zmora chooses.
    func tryErase(_ way:Erase.Way?) {
        guard ready,!busy,var e=eraser.draft,let c=target,c.id==eraser.clip else {return}
        if let t=eraser.trial {e.trail=t.erase.trail;try? FileManager.default.removeItem(at:t.file);eraser.trial=nil}
        let had=e.trail != nil && eraser.moving
        if !eraser.moving {e.trail=nil}
        if let way {e.way=way};e.fromX=0;e.fromY=0
        eraser.chosen=way != nil
        let at=eraser.at,folder=eraser.folder,painter=try? paintModel.painter()
        run(had || !eraser.moving ? tr("Robię próbę"):tr("Śledzę obiekt")) {[self] in
            if eraser.moving,!had {e.trail=try await follow(c,CGRect(x:e.x-e.width/2,y:e.y-e.height/2,width:e.width,height:e.height),at,step(0,0.4));eraser.draft?.trail=e.trail}
            eraser.stage="Robię próbę";let all=c.erased+[e],start=eraser.part ?? 0,tell=step(start,1-start)
            let work=Task.detached(priority:.userInitiated){try await EraseMaker.trial(c.path,c.start,c.end,all,all.count-1,at:at,choose:way==nil,painter:painter,into:folder,progress:tell)}
            let t=try await withTaskCancellationHandler{try await work.value} onCancel:{work.cancel()}
            guard target?.id==c.id else {try? FileManager.default.removeItem(at:t.file);return}
            eraser.draft=t.erase;eraser.trial=t
        }
    }
    func acceptErase() {
        guard let t=eraser.trial,let c=target,c.id==eraser.clip else {return}
        let e=t.erase;eraser.clear();eraser.hidden=false;smoothProblem=nil;change{$0.erased.append(e)};note=tr("Usuwam obiekt. Podgląd zmieni się po przeliczeniu.")
    }
    private func again(_ id:UUID,_ b:CGRect,_ c:Clip) {
        guard var e=c.erased.first(where:{$0.id==id}) else {return}
        let at=now(c),low=max(0,e.known.upperBound-0.06)
        guard at>low else {alert=tr("Ustaw głowicę po chwili, w której obiekt się zgubił, i wskaż go tam.");return}
        run("Śledzę obiekt") {[self] in
            try e.rejoin(try await follow(c,b,at,from:low,step(0,1)),b);guard target?.id==c.id else {return}
            smoothProblem=nil;change{x in if let i=x.erased.firstIndex(where:{$0.id==id}) {x.erased[i]=e}}
        }
    }
    func erase(_ id:UUID,_ f:@escaping (inout Erase)->Void) {smoothProblem=nil;change{c in if let i=c.erased.firstIndex(where:{$0.id==id}) {f(&c.erased[i])}}}
    func showErased(_ on:Bool) {guard !busy,eraser.hidden==on else {return};pause();eraser.hidden = !on;prepare(project)}
    func getModel() {
        guard eraser.getting==nil else {return}
        eraser.getting=0;let m=paintModel
        eraser.fetch=Task {
            do {let work=Task.detached{try await m.get(progress:{x in Task {@MainActor in if self.eraser.getting != nil {self.eraser.getting=x}}})}
                try await withTaskCancellationHandler{try await work.value} onCancel:{work.cancel()};note=tr("Model AI jest gotowy.")}
            catch is CancellationError {note=tr("Przerwano pobieranie modelu.")} catch {alert=error.localizedDescription}
            eraser.getting=nil;eraser.ready=paintModel.ready;if eraser.ready {makeSmooth(again:true)}
        }
    }
    func dropModel() {guard eraser.getting==nil else {return};do {if paintModel.ready {try FileManager.default.trashItem(at:paintModel.folder,resultingItemURL:nil)}} catch {alert=error.localizedDescription};eraser.ready=paintModel.ready}
}
struct EraseTools:View {
    @ObservedObject var s:Studio
    @ObservedObject var d:EraseDesk
    let clip:Clip
    @State private var more=false
    private func text(_ t:String)->some View {Text(t).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
    static func left(_ part:Double,_ from:Date)->String {
        let past=Date().timeIntervalSince(from);guard part>0.06,past>3 else {return ""}
        let s=past*(1-part)/part;return s<60 ? tr("  •  jeszcze około \(max(5,Int((s/5).rounded(.up))*5)) s"):tr("  •  jeszcze około \(Int((s/60).rounded(.up))) min")
    }
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Heading(tr("Usuń obiekt"))
            if let x=d.part,d.clip==clip.id {
                ProgressView(value:x).tint(.copper).accessibilityLabel(tr("Postęp: ")+trName(d.stage))
                HStack {text(trName(d.stage)+"  •  \(Int(x*100))%"+EraseTools.left(x,d.began)).monospacedDigit();Spacer();Button(tr("Przerwij")){d.task?.cancel();d.part=nil}.controlSize(.small)}
            } else if d.aim != nil,d.clip==clip.id {
                Text(tr("Obrysuj obiekt na podglądzie razem z jego cieniem.")).font(.small).foregroundColor(.copper)
                Button(tr("Anuluj")){d.aim=nil}.controlSize(.small)
            } else if let e=d.draft,d.clip==clip.id {draft(e)}
            else {
                Button(tr("Zaznacz obiekt")){s.pointErase(.new)}.controlSize(.small).disabled(!s.ready || clip.erased.count>=Erase.most).help(tr("Obrysuj na podglądzie rzecz, która ma zniknąć"))
                if clip.erased.isEmpty {text(tr("Zatrzymaj film tam, gdzie obiekt dobrze widać. Liczy to Twój Mac, film nigdzie nie trafia."))}
            }
            if !clip.erased.isEmpty,d.draft==nil {ready}
            if !d.ready {
                if more || d.getting != nil || clip.erased.contains(where:{$0.way == .drawn}) {ModelLine(s:s,d:d)}
                else {Button(tr("Dorysowywanie przez AI…")){more=true}.controlSize(.small).help(tr("Dla miejsc, których tła nigdy nie było widać. Wymaga pobrania modelu."))}
            }
        }.onAppear{d.ready=s.paintModel.ready}
    }
    @ViewBuilder private func draft(_ e:Erase)->some View {
        Segments(Binding(get:{e.round},set:{d.draft?.round=$0}),[(true,tr("Owal")),(false,tr("Prostokąt"))]).controlSize(.small)
        Segments($d.moving,[(true,tr("Rusza się")),(false,tr("Stałe miejsce"))]).controlSize(.small)
        text(d.moving ? tr("Rusza się obiekt albo kamera. Zmora pójdzie za nim przez całe ujęcie."):tr("Na przykład plamka na obiektywie, zawsze w tym samym miejscu kadru."))
        Button(tr("Pokaż próbę")){s.tryErase(nil)}.buttonStyle(KeyStyle(tone:.copper)).controlSize(.small).disabled(!s.ready)
        HStack(spacing:4) {
            Button(tr("Obrysuj od nowa")){s.pointErase(.new)}
            Button(tr("Anuluj")){d.clear()}
        }.controlSize(.small).disabled(!s.ready)
        text(tr("Cień i odbicie zostaną w obrazie, jeśli nie są w zaznaczeniu."))
    }
    @ViewBuilder private var ready:some View {
        Segments(Binding(get:{!d.hidden},set:{s.showErased($0)}),[(false,tr("Przed")),(true,tr("Po"))]).controlSize(.small).disabled(!s.ready)
        if s.smoothing != nil,s.workStage==Studio.erasing,let x=s.smoothing {
            ProgressView(value:x.part).tint(.copper).accessibilityLabel(tr("Postęp usuwania obiektu"))
            HStack {text(trName(Studio.erasing)+"  •  \(Int(x.part*100))%"+EraseTools.left(x.part,d.began)).monospacedDigit();Spacer();Button(tr("Przerwij")){s.stopSmooth()}.controlSize(.small)}
        } else if let p=s.smoothProblem,s.workStage==Studio.erasing {
            Text(p).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true);Button(tr("Spróbuj ponownie")){s.makeSmooth(again:true)}.controlSize(.small)
        }
        ForEach(Array(clip.erased.enumerated()),id:\.element.id) {n,e in
            VStack(alignment:.leading,spacing:6) {
                HStack {
                    Text(tr("Obiekt \(n+1)")).font(.system(size:12,weight:.semibold));Spacer()
                    Menu(trName(e.way.title)){ForEach(Erase.Way.allCases,id:\.self){w in Button(trName(w.title)+(w==e.way ? "  ✓":"")){s.erase(e.id){$0.way=w;$0.fromX=0;$0.fromY=0}}.disabled(w == .drawn && !d.ready)}}.menuStyle(.borderlessButton).font(.small).fixedSize()
                }
                Knobs() {
                    Dial(title:tr("Brzeg"),value:e.soft,range:0...1,standard:0.15,scale:100,format:{"\(Int(($0*100).rounded()))%"}){v in s.erase(e.id){$0.soft=v}}
                    Dial(title:tr("Zapas"),value:e.grow,range:0...1,standard:0.1,scale:100,format:{"\(Int(($0*100).rounded()))%"}){v in s.erase(e.id){$0.grow=v}}
                }
                if e.way == .drawn {text(tr("To tło jest wymyślone przez AI."))}
                if let l=Project.lost(e,clip) {
                    Text(tr("Obiekt widać do ")+clock(clip.moment(of:max(clip.start,l)))+tr(" ujęcia. Dalej zostaje w obrazie.")).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)
                    Button(tr("Wskaż ponownie")){s.pointErase(.again(e.id))}.controlSize(.small).help(tr("Ustaw głowicę zaraz po tej chwili i obrysuj obiekt jeszcze raz"))
                }
                Button(tr("Przywróć obiekt")){s.smoothProblem=nil;s.change{$0.erased.removeAll{$0.id==e.id}}}.controlSize(.small)
            }.plate()
        }.disabled(!s.ready)
    }
}
// The drawing itself, and the shape that will be filled.
struct EraseOverlay:View {
    @ObservedObject var s:Studio
    @ObservedObject var d:EraseDesk
    @State private var drawn:CGRect?
    var body:some View {
        if s.ready,!s.playing,let c=s.target,c.id==d.clip,d.aim != nil || d.draft != nil,let place=s.place(of:c) {
            GeometryReader {g in
                let size=s.project.format.size,k=min(g.size.width/size.width,g.size.height/size.height),fw=k*size.width,fh=k*size.height
                let r=CGRect(x:(g.size.width-fw)/2+place.minX*fw,y:(g.size.height-fh)/2+place.minY*fh,width:place.width*fw,height:place.height*fh)
                if d.aim != nil {
                    ZStack {
                        Color.black.opacity(0.25)
                        if let b=drawn {shape(d.draft?.round ?? true).frame(width:b.width,height:b.height).position(x:b.midX,y:b.midY)}
                    }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:1).onChanged{x in drawn=TrackOverlay.box(x.startLocation,x.location)}.onEnded{x in
                        let b=TrackOverlay.box(x.startLocation,x.location);drawn=nil
                        let p=TrackOverlay.inside(b,r);if p.isNull || p.width<0.005 || p.height<0.005 {s.note=tr("Zaznacz większe miejsce wokół obiektu.");return}
                        s.drew(p)
                    }).accessibilityLabel(tr("Zaznacz obiekt do usunięcia"))
                } else if let e=d.draft {
                    shape(e.round).frame(width:max(4,e.width*r.width),height:max(4,e.height*r.height)).position(x:r.minX+e.x*r.width,y:r.minY+e.y*r.height).allowsHitTesting(false).accessibilityHidden(true)
                }
            }.clipped()
        }
    }
    @ViewBuilder private func shape(_ round:Bool)->some View {
        if round {Ellipse().fill(Color.copper.opacity(0.22)).overlay(Ellipse().stroke(Color.copper,lineWidth:2))}
        else {Rectangle().fill(Color.copper.opacity(0.22)).overlay(Rectangle().stroke(Color.copper,lineWidth:2))}
    }
}
struct EraseSheet:View {
    @ObservedObject var s:Studio
    @ObservedObject var d:EraseDesk
    let t:EraseMaker.Trial
    @StateObject private var m=ProposalPlayer()
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            CompareView(m:m,names:(tr("Przed"),tr("Po")))
            VStack(alignment:.leading,spacing:6) {
                Text(trName(t.erase.way.title)).font(.system(size:14,weight:.semibold))
                Text(d.chosen ? t.verdict.short:t.verdict.text).foregroundColor(t.verdict.good ? .ink:.warn)
                if t.erase.way == .drawn {Text(tr("To tło jest wymyślone przez AI.")).foregroundColor(.copper)}
                if let l=t.lost,let c=s.target {Text(tr("Obiekt widać tylko do ")+clock(c.moment(of:max(c.start,l)))+tr(" ujęcia. Potem wskażesz go ponownie.")).foregroundColor(.warn)}
                Text(tr("To szybka próba w mniejszym obrazie. Obejrzyj ją w ruchu.")).font(.small).foregroundColor(.faint)
            }.font(.system(size:12)).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading).plate()
            if !d.ready,!t.verdict.good {ModelLine(s:s,d:d)}
            HStack(spacing:6) {
                Text(tr("Inny sposób:")).font(.small).foregroundColor(.faint)
                ForEach(Erase.Way.allCases.filter{$0 != t.erase.way},id:\.self){w in Button(w == .past ? tr("Tło"):(w == .patch ? tr("Łatka"):tr("Dorysuj"))){m.pause();s.tryErase(w)}.disabled(w == .drawn && !d.ready)}
                Spacer()
                Button(tr("Wróć")){close()}.keyboardShortcut(.cancelAction)
                Button(tr("Usuń obiekt")){m.pause();s.acceptErase()}.buttonStyle(KeyStyle(tone:.copper))
            }
        }.padding(18).frame(width:756).background(Color.ground).studioLook()
        .task(id:t.file){await load()}.onDisappear{m.pause()}
    }
    private func close() {m.pause();if let f=d.trial?.file {try? FileManager.default.removeItem(at:f)};d.trial=nil}
    private func load() async {
        guard var c=s.target,let end=try? await Media.read(t.file).range.end.seconds else {return}
        c.start=t.from;c.end=min(t.to,end);c.steadyPace(1,1);c.spots=[:];c.tricks=[];c.smooth=false;c.steady=0;c.erased=[];c.join=nil;c.fadeIn=0;c.fadeOut=0;c.muted=true
        var a=Project();a.format=s.project.format;a.fps=s.project.fps;var b=a;a.clips=[c];c.path=t.file.path;b.clips=[c]
        await m.load(a,b,cpu:s.cpu,smooth:s.smoothStore)
    }
}
struct ModelLine:View {
    @ObservedObject var s:Studio
    @ObservedObject var d:EraseDesk
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            Text(tr("AI może dorysować to, czego nie było widać.")).font(.system(size:12,weight:.semibold))
            Text(tr("Potrzebny jest model \(PaintModel.title), ")+StorageSheet.size(s.paintModel.bytes)+tr(", licencja \(PaintModel.license), z huggingface.co. Potem działa na tym Macu bez internetu.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
            if let x=d.getting {HStack {ProgressView(value:x).tint(.copper);Text("\(Int(x*100))%").font(.small).monospacedDigit();Button(tr("Przerwij")){d.fetch?.cancel()}.controlSize(.small)}}
            else {VStack(alignment:.leading,spacing:6) {Button(tr("Pobierz model")){s.getModel()};Link(tr("Strona modelu"),destination:URL(string:PaintModel.page)!).font(.small)}.controlSize(.small)}
        }.frame(maxWidth:.infinity,alignment:.leading).plate()
    }
}
struct EraseHost:View {
    @ObservedObject var s:Studio
    @ObservedObject var d:EraseDesk
    var body:some View {Color.clear.sheet(isPresented:Binding(get:{d.trial != nil},set:{if !$0,d.part==nil {d.trial=nil}})){if let t=d.trial {EraseSheet(s:s,d:d,t:t)}}}
}
