import SwiftUI

extension Studio {
    // The looks of a clip in time: 0 is its beginning, the last one its end.
    func side(_ c:Clip)->Grade {c.shade(stop)}
    func tint(_ c:Clip,_ g:Grade)->Tint {c.toned(stop,g)}
    // Where the clip begins on the timeline and how long it is seen.
    private func span(_ c:Clip)->(start:Double,length:Double)? {
        if let l=chosen {return project.visible(l).map{($0.0,$0.1.length)}}
        return project.clips.indices.contains(index) ? (project.offset(index),c.length):nil
    }
    // Goes to the moment where the chosen look is the only one in the picture.
    func show(stop k:Int,stay:Bool=false) {
        stop=k;draft=nil
        guard !stay,ready,let c=target,c.gradeEnd != nil,let x=span(c) else {return}
        let all=c.stops,k=min(all.count-1,max(0,k));pause()
        seek(x.start+min(all[k].part*x.length,max(0,x.length-1.0/Double(project.fps))))
    }
    func changeColour(_ on:Bool) {
        draft=nil;stop=0
        change{$0.gradeEnd=on ? $0.grade:nil;$0.shades=nil}
        if on {show(stop:1)}
    }
    // At the playhead. The picture stays as it was until something is changed there.
    func addPoint() {
        guard ready,let c=target else {return}
        var n=c
        do {let k=try n.addShade(part(of:c)*c.length);draft=nil;change{$0=n};stop=k;note=tr("Dodano punkt koloru")} catch {note=error.localizedDescription}
    }
    func movePoint(_ k:Int,to t:Double) {change{$0.moveShade(k,to:t)};show(stop:k)}
    func dropPoint(_ k:Int) {draft=nil;change{$0.dropShade(k)};show(stop:max(0,k-1))}
    func paste(_ from:Clip) {mask=nil;draft=nil;stop=0;change{$0.tint=from.tint(for:$0)}}
    func gradeAll(_ from:Clip) {
        var p=project
        for i in p.clips.indices {p.clips[i].tint=from.tint(for:p.clips[i])}
        for i in p.layers.indices where p.layers[i].kind == .video {p.layers[i].clip.tint=from.tint(for:p.layers[i].clip)}
        update(p,at:index,seek:position)
    }
}
// Points of colour on a line that stands for the whole clip.
struct ColourPoints:View {
    @ObservedObject var s:Studio
    let clip:Clip
    @State private var held:(k:Int,part:Double)?
    private var stops:[Double] {clip.stops.map{$0.part}}
    private var now:Int {min(stops.count-1,max(0,s.stop))}
    private func name(_ k:Int)->String {k==0 ? tr("początek ujęcia"):(k==stops.count-1 ? tr("koniec ujęcia"):tr("punkt \(k) w \(Planned.seconds(stops[k]*clip.length))"))}
    var body:some View {
        Toggle(tr("Zmiana koloru w ujęciu"),isOn:Binding(get:{clip.gradeEnd != nil},set:{s.changeColour($0)})).font(.small).disabled(!s.ready)
            .help(tr("Kolor przechodzi równo od punktu do punktu. Początek i koniec ujęcia to też punkty."))
        if clip.gradeEnd != nil {
            line.frame(height:26)
            HStack(spacing:4) {
                Button(tr("Dodaj punkt")){s.addPoint()}.disabled(!s.ready || clip.middle.count>=Clip.mostShades).help(tr("Nowy punkt pod głowicą. Obraz się nie zmieni, dopóki nie zmienisz w nim koloru."))
                Button(tr("Usuń punkt")){s.dropPoint(now)}.disabled(!s.ready || now==0 || now==stops.count-1).help(tr("Usuwa wybrany punkt. Początku i końca nie można usunąć."))
            }.controlSize(.small)
            Text(tr("Narzędzia ustawiają: ")+name(now)).font(.small).foregroundColor(.copper)
            Text(tr("Kliknij punkt, aby go zmienić. Przeciągnij, aby go przesunąć.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
        }
    }
    private var line:some View {
        GeometryReader {g in
            let w=max(1,g.size.width-14),y=g.size.height/2
            ZStack(alignment:.topLeading) {
                Capsule().fill(Color.black).frame(width:w,height:4).position(x:w/2+7,y:y)
                Rectangle().fill(Color.head.opacity(0.7)).frame(width:1,height:g.size.height).position(x:7+w*s.part(of:clip),y:y)
                ForEach(stops.indices,id:\.self){k in
                    let x=held?.k==k ? held!.part:stops[k],middle=k>0 && k<stops.count-1
                    Rectangle().fill(k==now ? Color.copper:Color(white:0.55)).frame(width:middle ? 10:7,height:middle ? 10:14).rotationEffect(.degrees(middle ? 45:0))
                        .overlay(Rectangle().stroke(Color.black,lineWidth:1).rotationEffect(.degrees(middle ? 45:0)))
                        .frame(width:18,height:g.size.height).contentShape(Rectangle())
                        .position(x:7+w*x,y:y)
                        .gesture(DragGesture(minimumDistance:0,coordinateSpace:.named("punkty"))
                            .onChanged{d in if middle,abs(d.translation.width)>2 {held=(k,min(1,max(0,(d.location.x-7)/w)))}}
                            .onEnded{d in if let h=held {held=nil;s.movePoint(h.k,to:h.part*clip.length)} else {s.show(stop:k)}})
                        .help(name(k)).accessibilityElement().accessibilityLabel(name(k)).accessibilityAddTraits(k==now ? [.isButton,.isSelected]:.isButton)
                        .accessibilityAction{s.show(stop:k)}
                }
            }.coordinateSpace(name:"punkty")
        }.disabled(!s.ready)
    }
}
// Jumps of brightness made by the camera, with a drawing of what will change.
struct EvenTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            Toggle(tr("Wyrównaj skaczącą jasność"),isOn:Binding(get:{clip.even},set:{on in s.smoothProblem=nil;s.change{$0.even=on}})).font(.small).disabled(!s.ready || clip.still || clip.show != nil)
                .help(tr("Usuwa nagłe zmiany jasności, które zrobiła sama kamera, np. w dronie. Powolne zmiany światła zostają."))
            if clip.even {
                WorkLine(s:s,stage:Prep.Kind.light.stage)
                if !clip.grade.works(.light) {hint(tr("Kafelek Światło jest wyłączony, więc wyrównanie nie działa."))}
                else if let k=PrepShelf.shared.even(clip) {
                    let all=k.mine
                    if all.isEmpty {hint(tr("Nie znaleziono nagłych skoków. Obraz się nie zmienił."))}
                    else {
                        let top=all.map{abs($0.stops)}.max()!
                        Text(tr("Skoki: \(all.count), największy \(String(format:"%.1f",top).replacingOccurrences(of:".",with:comma)) EV")).font(.small)
                        chart(k).frame(height:54).background(Color.black)
                        hint(tr("Szara linia to jasność nagrania, miedziana po wyrównaniu."))
                    }
                }
            }
        }
    }
    private func chart(_ k:Even.Track)->some View {
        Canvas {ctx,size in
            let i=k.times.indices.filter{k.times[$0]>=clip.start && k.times[$0]<=clip.end};guard i.count>1 else {return}
            let every=max(1,i.count/400),some=stride(from:0,to:i.count,by:every).map{i[$0]}
            let old=some.map{k.level[$0]},new=some.map{k.level[$0]+k.change[$0]},low=(old+new).min()!-0.1,high=max(low+0.8,(old+new).max()!+0.1)
            func path(_ v:[Double])->Path {
                var p=Path()
                for (n,x) in v.enumerated() {let q=CGPoint(x:clip.moment(of:k.times[some[n]])/max(0.001,clip.length)*size.width,y:size.height*(1-(x-low)/(high-low)));if n==0 {p.move(to:q)} else {p.addLine(to:q)}}
                return p
            }
            ctx.stroke(path(old),with:.color(.faint),lineWidth:1);ctx.stroke(path(new),with:.color(.copper),lineWidth:1.5)
        }.accessibilityLabel(tr("Jasność nagrania przed wyrównaniem i po nim"))
    }
    private func hint(_ t:String)->some View {Text(t).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
}
