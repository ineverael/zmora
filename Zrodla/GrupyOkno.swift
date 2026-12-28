import SwiftUI

// One look of the whole film: a correction shared by a group of clips, and clips matched to a model.
extension Studio {
    // The group whose settings are open now. Nothing means that the tools change the clip alone.
    var openTeam:Team? {onTeam && activeMask==nil ? target.flatMap{project.team(of:$0)}:nil}
    // Clips and overlays chosen now, by the clip.
    var pickedClips:Set<UUID> {
        let ids=chosenIds
        return Set(project.clips.filter{ids.contains($0.id)}.map{$0.id}+project.layers.filter{$0.kind == .video && ids.contains($0.id)}.map{$0.clip.id})
    }
    func numbers(_ team:UUID)->String {
        let n=project.numbers,over=Dictionary(project.layers.map{($0.clip.id,$0.id)},uniquingKeysWith:{a,_ in a})
        return project.members(team).compactMap{n[$0] ?? over[$0].flatMap{n[$0]}}.joined(separator:", ")
    }
    func number(_ clip:UUID)->String? {project.numbers[clip] ?? project.layers.first{$0.clip.id==clip}.flatMap{project.numbers[$0.id]}}
    func liveTeam(_ g:Grade) {
        guard ready,let t=openTeam,let i=project.teams.firstIndex(where:{$0.id==t.id}) else {return}
        teamDraft=g;var p=project;p.teams[i].grade=g;movie?.grades.set(p);redraw()
    }
    func changeTeam(_ id:UUID,_ f:(inout Team)->Void) {
        teamDraft=nil;var p=project
        guard let i=p.teams.firstIndex(where:{$0.id==id}) else {return}
        f(&p.teams[i]);if p==project {movie?.grades.set(project);redraw();return}
        update(p,at:index,seek:position)
    }
    func newTeam() {
        let ids=pickedClips;mask=nil
        attempt{_=try $0.group(ids)};onTeam=true
        if ids.count>1 {note=tr("Grupa koloru, ujęć: \(ids.count)")}
    }
    func join(_ team:UUID?) {let ids=pickedClips;mask=nil;attempt{$0.join(ids,team)};onTeam=team != nil}
    // Matching. One step of history for all the clips.
    func match(_ ids:Set<UUID>) {
        guard !busy,ready,let id=modelClip,let model=project.painted.first(where:{$0.id==id}) else {return}
        pause();busy=true;matched=nil;note=tr("Porównuję ujęcia ze wzorem")
        let before=project,soft=cpu
        Task {
            defer {busy=false}
            do {
                let r=Reach(before,nil),items=r.items.filter{ids.contains($0.id) && $0.id != id}
                guard let first=r.items.first(where:{$0.id==id}),!items.isEmpty else {note="";matched=tr("Wybierz inne ujęcie niż wzór.");return}
                let all=try await Match.run(first,items,r,cpu:soft){n in Task {@MainActor in self.note=tr("Porównuję ujęcia ze wzorem: \(n) z \(items.count)")}}
                guard project==before else {return}
                var p=before;p.take(all);busy=false;mask=nil;update(p,at:index,seek:position)
                matched=Match.summary(all,model,before);note=tr("Gotowe. ⌘Z cofa całe dopasowanie.")
            } catch {note="";alert=error.localizedDescription}
        }
    }
    func addSkin() {
        guard ready,let c=target else {return}
        var g=side(c);g.add(Skin.place);let n=g.masks.count-1;grade(g);mask=n;shape=0
    }
}
extension Team {
    // A name like „Grupa 1” already says what it is.
    var title:String {name.lowercased().hasPrefix(tr("Grupa").lowercased()) ? name:tr("Grupa: ")+name}
    var line:String {let w=Team.tiles.filter{grade.holds($0) && grade.works($0)}.map{grade.line($0,nil)};return w.isEmpty ? tr("bez zmian"):w.joined(separator:", ")}
}
// Says, before anything is turned, what the tools below will change.
struct TeamBanner:View {
    @ObservedObject var s:Studio
    let clip:Clip
    var body:some View {
        let open=s.openTeam,mine=s.project.team(of:clip),many=s.pickedClips.count
        HStack(alignment:.firstTextBaseline,spacing:6) {
            Image(systemName:open==nil ? "film":"square.stack.3d.up.fill").foregroundColor(open==nil ? .faint:.copper)
            Text(open.map{tr("Zmieniasz: grupę „\($0.name)”, ujęcia \(s.numbers($0.id))")} ?? tr("Zmieniasz: tylko to ujęcie")).foregroundColor(open==nil ? .faint:.copper).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:4)
            Menu(tr("Grupa")) {
                Button(many>1 ? tr("Nowa grupa z zaznaczonych (\(many))"):tr("Nowa grupa z tego ujęcia")){s.newTeam()}
                if !s.project.teams.isEmpty {
                    Divider()
                    ForEach(s.project.teams){t in Button(tr("Dodaj do „\(t.name)”")){s.join(t.id)}.disabled(mine?.id==t.id && many<2)}
                }
                if mine != nil || many>1 {Divider();Button(many>1 ? tr("Wyjmij zaznaczone z grup"):tr("Wyjmij to ujęcie z grupy")){s.join(nil)}}
            }.menuStyle(.borderlessButton).fixedSize().disabled(!s.ready).help(tr("Grupa ma wspólną korekcję. Jedna zmiana działa od razu we wszystkich jej ujęciach. Zaznacz kilka ujęć z ⌘ albo ⇧."))
        }.font(.small)
    }
}
struct TeamTools:View {
    @ObservedObject var s:Studio
    let team:Team
    @State private var naming=false
    @State private var name=""
    var body:some View {
        HStack {
            Heading(team.title);Spacer()
            Button{name=team.name;naming=true} label:{Image(systemName:"pencil")}.help(tr("Zmień nazwę grupy")).accessibilityLabel(tr("Zmień nazwę grupy"))
            Button(tr("Rozwiąż")){let ids=Set(s.project.members(team.id));s.onTeam=false;s.attempt{$0.join(ids,nil)}}.help(tr("Usuwa grupę i jej korekcję. Ujęcia zostają ze swoimi ustawieniami."))
        }.controlSize(.small)
        Segments($s.teamTile,Team.tiles.map{($0,trName($0.title))}).controlSize(.small)
        Text(tr("Działa po kafelkach i miejscach ujęcia, a przed kafelkiem Wygląd.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
        EmptyView().alert(tr("Nazwa grupy"),isPresented:$naming){
            TextField(tr("Nazwa"),text:$name)
            Button(tr("Zapisz")){s.attempt{$0.rename(team.id,name)}}.keyboardShortcut(.defaultAction)
            Button(tr("Anuluj"),role:.cancel){}
        }
    }
}
struct MatchTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    private var model:Clip? {s.modelClip.flatMap{id in s.project.painted.first{$0.id==id}}}
    var body:some View {
        HStack {
            Heading(tr("Dopasuj do wzoru"));Spacer()
            Button(model?.id==clip.id ? tr("To jest wzór"):tr("Ustaw jako wzór")){s.modelClip=clip.id;s.matched=nil}.controlSize(.small).disabled(model?.id==clip.id)
        }
        if let model {
            HStack(spacing:4) {
                Text(tr("Wzór: \(s.number(model.id) ?? "")")).font(.small).foregroundColor(.copper);Spacer()
                Button(tr("To ujęcie")){s.match([clip.id])}.disabled(model.id==clip.id)
                if s.pickedClips.count>1 {Button(tr("Zaznaczone")){s.match(s.pickedClips)}}
                Button(tr("Wszystkie")){s.match(Set(s.project.painted.map{$0.id}))}.disabled(s.project.painted.count<2)
            }.controlSize(.small).disabled(!s.ready || s.busy)
        }
        Text(s.matched ?? tr("Wybierz ujęcie, które wygląda dobrze. Zmora ustawi w innych kafelki Biel, Światło i Barwy tak, żeby pasowały. Potem możesz je poprawić ręcznie."))
            .font(.small).foregroundColor(s.matched==nil ? .faint:.ink).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
    }
}
// Is skin near its natural hue? Measured in the finished picture, a moment after the last change.
struct SkinTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    let i:Int
    @State private var found:Skin.Verdict?
    private struct Key:Equatable {let tint:Tint,worn:Worn?,team:Grade?,place:Int,busy:Bool}
    var body:some View {
        let m=s.side(clip).masks[i]
        VStack(alignment:.leading,spacing:6) {
            HStack(alignment:.firstTextBaseline,spacing:6) {
                Image(systemName:found==nil ? "hourglass":(found == .natural ? "checkmark.circle.fill":(found == .yellow || found == .pink ? "exclamationmark.triangle.fill":"questionmark.circle")))
                Text(found?.text ?? tr("Sprawdzam odcień skóry")).fixedSize(horizontal:false,vertical:true)
            }.font(.small).foregroundColor(found == .yellow || found == .pink ? .warn:(found == .natural ? .copper:.faint))
            if !m.skinOnPerson,clip.show==nil,m.areas.count<Area.most {
                Button(tr("Tylko na osobie")){
                    s.addShape(i,.person,join:.common)
                }.controlSize(.small).disabled(!s.ready || s.side(clip).shapes>=Mask.shapes).help(tr("Kolor skóry mają też drewno i piasek. To zostawi tylko skórę człowieka."))
            }
        }.task(id:Key(tint:clip.tint,worn:clip.worn,team:s.project.shared(clip),place:i,busy:s.playing || s.busy || s.smoothing != nil)){
            guard !s.playing,!s.busy else {return}
            try? await Task.sleep(nanoseconds:500_000_000);if Task.isCancelled {return}
            let v=try? await Skin.look(clip,i,s.project,cpu:s.cpu);if !Task.isCancelled {found=v?.verdict ?? Skin.Verdict.none}
        }
    }
}
