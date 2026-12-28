import SwiftUI

extension Studio {
    // The playhead inside a clip, 0...1 of its length.
    func part(of c:Clip)->Double {
        let a=project.clips.firstIndex{$0.id==c.id}.map{project.offset($0)} ?? project.layers.first{$0.clip.id==c.id}.map{project.origin($0)} ?? 0
        return c.length>0 ? min(1,max(0,(position-a)/c.length)):0
    }
    func drift(_ c:Clip)->(x:Double,y:Double,size:Double) {c.drift(part(of:c)*c.length)}
    private func sourceNow(_ c:Clip)->Double {min(c.end-0.02,max(c.start,c.source(at:part(of:c)*c.length)))}
    // One tracking at a time. `also` ties something to the new way in the same step of history.
    func track(_ box:CGRect,also:@escaping (inout Clip)->Void={_ in}) {
        guard ready,!busy,tracking==nil,let c=target else {return}
        pause();pointing=false;tracking=0;note=tr("Śledzę obiekt")
        let at=sourceNow(c),here=drift(c)
        trackTask=Task {
            do {
                let m=try await MediaCache.shared.get(c.path),low=max(m.range.start.seconds,c.start-0.5),high=min(m.range.end.seconds,c.end+0.5)
                let work=Task.detached(priority:.userInitiated){try await Tracker.follow(c.path,in:low...high,from:at,box:box){x in Task {@MainActor in if self.tracking != nil {self.tracking=max(self.tracking!,x)}}}}
                let t=try await withTaskCancellationHandler{try await work.value} onCancel:{work.cancel()}
                while busy {try await Task.sleep(nanoseconds:50_000_000)}
                guard target?.id==c.id,target?.path==c.path else {tracking=nil;note=tr("Ujęcie się zmieniło, śledzenie odrzucono.");return}
                tracking=nil
                change{
                    // What already went with an object stays where it is seen now.
                    let had=$0.trail != nil
                    if had {$0.rebase(here)}
                    $0.trail=t;also(&$0)
                }
                if let l=t.lost,l<c.end-0.1 {note=tr("Obiekt widać do ")+clock(c.moment(of:max(c.start,l)))+tr(" ujęcia")}
                else {note=tr("Ślad gotowy. Wybierz, co ma iść za obiektem.")}
            } catch is CancellationError {tracking=nil;note=tr("Przerwano śledzenie.")}
            catch {tracking=nil;note=tr("Śledzenie się nie udało.");alert=error.localizedDescription}
        }
    }
    func trackPerson() {
        guard ready,!busy,tracking==nil,let c=target else {return}
        pause();note=tr("Szukam osoby");let at=sourceNow(c)
        Task {
            let b=try? await Tracker.person(c.path,at:at)
            guard target?.id==c.id else {return}
            guard let b else {note=tr("Nie widać osoby. Zaznacz obiekt ręcznie.");return}
            track(b)
        }
    }
    func followMask(_ i:Int,_ k:Int,_ on:Bool) {
        guard let c=target else {return}
        let d=drift(c)
        change{
            func set(_ g:inout Grade) {guard g.masks.indices.contains(i),g.masks[i].areas.indices.contains(k) else {return};let a=g.masks[i].areas[k];guard (a.follow==true) != on else {return};var n=on ? Follow.back(a,d):Follow.back(a,(-d.x,-d.y,1/d.size));n.follow=on ? true:nil;g.masks[i].areas[k]=n}
            set(&$0.grade);if $0.gradeEnd != nil {set(&$0.gradeEnd!)}
        }
    }
    func followSpot(_ on:Bool) {
        guard let c=target else {return}
        let d=drift(c),k:Double=on ? -1:1
        change{$0.spotFollows=on;$0.rushX=min(1,max(0,$0.rushX+k*d.x));$0.rushY=min(1,max(0,$0.rushY+k*d.y))}
    }
}
extension Clip {
    // Positions become those of a moment with the given movement, before a new way begins there.
    mutating func rebase(_ d:(x:Double,y:Double,size:Double)) {
        func set(_ g:inout Grade) {for i in g.masks.indices {g.masks[i].areas=g.masks[i].areas.map{$0.follow==true ? Follow.back($0,(-d.x,-d.y,1/d.size)):$0}}}
        set(&grade);if gradeEnd != nil {set(&gradeEnd!)}
        if spotFollows {rushX=min(1,max(0,rushX+d.x));rushY=min(1,max(0,rushY+d.y))}
    }
}
struct TrackTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    private var room:Bool {
        guard let c=s.target,let p=s.place(of:c) else {return true}
        let size=s.project.format.size
        return p.width*size.width>s.slot.size.width*1.01 || p.height*size.height>s.slot.size.height*1.01
    }
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Heading(tr("Śledzenie obiektu"))
            if let x=s.tracking {
                ProgressView(value:x).tint(.copper).accessibilityLabel(tr("Postęp śledzenia"))
                HStack {text(tr("Śledzę obiekt  •  \(Int(x*100))%"));Spacer();Button(tr("Przerwij")){s.trackTask?.cancel()}.controlSize(.small)}
            } else {
                HStack(spacing:4) {
                    Button(tr("Śledź osobę")){s.trackPerson()}.help(tr("Bierze największą osobę widoczną pod głowicą"))
                    Button(s.pointing ? tr("Anuluj"):tr("Zaznacz obiekt")){s.pause();s.pointing.toggle()}.help(tr("Obrysuj obiekt na podglądzie"))
                    if clip.trail != nil {Button(tr("Usuń ślad")){s.change{$0.stopTracking()}}}
                }.controlSize(.small).disabled(!s.ready)
                if s.pointing {text(tr("Obrysuj obiekt na podglądzie, ciasno wokół niego.")).foregroundColor(.copper)}
                else if let t=clip.trail {
                    Toggle(tr("Kadr jedzie za obiektem"),isOn:Binding(get:{clip.frameFollows},set:{on in s.change{$0.frameFollows=on}}))
                    if clip.frameFollows,!room {text(tr("Obraz nie ma zapasu. Powiększ kadr albo wybierz format 9:16.")).foregroundColor(.warn)}
                    Toggle(tr("Środek pędu idzie za obiektem"),isOn:Binding(get:{clip.spotFollows},set:{s.followSpot($0)})).disabled(clip.rush==0 && clip.rushEnd==0)
                    if clip.grade.masks.contains(where:{$0.areas.contains{$0.kind == .oval}}) {text(tr("Owal przypniesz w zakładce Kolor, w kafelku miejsca."))}
                    if let l=t.lost,l<clip.end-0.1 {text(tr("Obiekt widać do ")+clock(clip.moment(of:max(clip.start,l)))+tr(" ujęcia. Dalej wszystko stoi w ostatnim miejscu.")).foregroundColor(.warn)}
                } else {text(tr("Ustaw głowicę tam, gdzie obiekt dobrze widać. Kadr, środek pędu albo owal w zakładce Kolor pójdą potem za nim."))}
            }
        }.font(.small)
    }
    private func text(_ t:String)->Text {Text(t).font(.small).foregroundColor(.faint)}
}
// Drawing a frame around an object, and the way it is seen later.
struct TrackOverlay:View {
    @ObservedObject var s:Studio
    @AppStorage("inspectorTab") private var tab=0
    @State private var drawn:CGRect?
    var body:some View {
        if s.ready,!s.playing,s.pointing || (tab==0 && s.target?.trail != nil),let c=s.target,let place=s.place(of:c) {
            GeometryReader {g in
                let size=s.project.format.size,k=min(g.size.width/size.width,g.size.height/size.height),fw=k*size.width,fh=k*size.height
                let r=CGRect(x:(g.size.width-fw)/2+place.minX*fw,y:(g.size.height-fh)/2+place.minY*fh,width:place.width*fw,height:place.height*fh)
                if s.pointing {
                    ZStack {
                        Color.black.opacity(0.25)
                        if let d=drawn {Rectangle().stroke(Color.copper,lineWidth:2).frame(width:d.width,height:d.height).position(x:d.midX,y:d.midY)}
                    }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:2).onChanged{d in drawn=TrackOverlay.box(d.startLocation,d.location)}.onEnded{d in
                        let b=TrackOverlay.box(d.startLocation,d.location);drawn=nil
                        let p=TrackOverlay.inside(b,r)
                        if p.width<0.015 || p.height<0.015 {s.note=tr("Zaznacz większy prostokąt wokół obiektu.");return}
                        s.track(p)
                    }).accessibilityLabel(tr("Zaznacz obiekt"))
                } else if let t=c.trail {
                    let p=t.at(c.source(at:s.part(of:c)*c.length)),w=t.width*p.size*r.width,h=t.height*p.size*r.height
                    Rectangle().stroke(Color.copper.opacity(0.9),style:StrokeStyle(lineWidth:1,dash:[4,3])).frame(width:max(4,w),height:max(4,h)).position(x:r.minX+p.x*r.width,y:r.minY+p.y*r.height).allowsHitTesting(false).accessibilityHidden(true)
                }
            }.clipped()
        }
    }
    static func box(_ a:CGPoint,_ b:CGPoint)->CGRect {CGRect(x:min(a.x,b.x),y:min(a.y,b.y),width:abs(a.x-b.x),height:abs(a.y-b.y))}
    // Parts of the upright picture.
    static func inside(_ b:CGRect,_ r:CGRect)->CGRect {
        CGRect(x:(b.minX-r.minX)/r.width,y:(b.minY-r.minY)/r.height,width:b.width/r.width,height:b.height/r.height).intersection(CGRect(x:0,y:0,width:1,height:1))
    }
}
