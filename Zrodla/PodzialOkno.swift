import SwiftUI

// Small drawing of a layout. A click chooses a pane.
struct PanePicture:View {
    let layout:Pane.Layout
    let frame:CGSize
    var chosen:Int?
    var tall=54.0
    var pick:((Int)->Void)?
    var body:some View {
        let k=tall/max(frame.width,frame.height),size=CGSize(width:frame.width*k,height:frame.height*k)
        ZStack(alignment:.topLeading) {
            ForEach(0..<layout.count,id:\.self){i in
                let r=Pane(layout:layout,index:i).rect(CGSize(width:size.width,height:size.height))
                RoundedRectangle(cornerRadius:2).fill(i==chosen ? Color.copper:Color.white.opacity(0.14))
                    .overlay(Text(String(i+1)).font(.system(size:9,weight:.bold)).foregroundColor(i==chosen ? .black:.faint))
                    .frame(width:max(4,r.width-2),height:max(4,r.height-2)).offset(x:r.minX+1,y:r.minY+1)
                    .onTapGesture{pick?(i)}
                    .accessibilityElement().accessibilityLabel(tr("Pole \(i+1), ")+trName(layout.title)).accessibilityAddTraits(i==chosen ? [.isButton,.isSelected]:.isButton).accessibilityAction{pick?(i)}
            }
        }.frame(width:size.width,height:size.height,alignment:.topLeading).background(Color.black)
        .overlay(RoundedRectangle(cornerRadius:3).stroke(chosen==nil ? Color.line:Color.copper,lineWidth:1))
    }
}
struct PaneTools:View {
    @ObservedObject var s:Studio
    let layer:Layer
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Heading(tr("Miejsce"))
            HStack(spacing:6) {
                ForEach(Pane.Layout.allCases,id:\.self){l in
                    PanePicture(layout:l,frame:s.project.format.size,chosen:layer.pane?.layout==l ? layer.pane?.index:nil){i in s.pane(layer.id,Pane(layout:l,index:i))}
                        .help(trName(l.title))
                }
            }
            Button(tr("Cały kadr")){s.pane(layer.id,nil)}.controlSize(.small).disabled(layer.pane==nil)
            if let p=layer.pane {
                Knobs() {
                    Dial(title:tr("Linia"),value:p.gap,range:0...20,format:{"\(Int($0.rounded())) px"}){v in s.line(layer.id,v,p.white)}
                }
                Segments(Binding(get:{p.white},set:{s.line(layer.id,p.gap,$0)}),[(false,tr("Czarna")),(true,tr("Biała"))]).controlSize(.small).disabled(p.gap==0)
                Text(tr("Linia jest wspólna dla całego podziału.")).font(.small).foregroundColor(.faint)
            }
        }
    }
}
// Bigger panes over the preview. The timeline and the library stay in reach, so pieces can be dragged from both.
struct SplitPanel:View {
    @ObservedObject var s:Studio
    @ObservedObject private var hand=Hand.shared
    private var ready:Bool {(0..<s.splitLayout.count).allSatisfy{s.splitPicks[$0] != nil} && base != nil}
    private var base:Int? {s.project.clips.firstIndex{$0.id==s.splitBase}}
    private var taken:Bool {s.splitPicks.contains{$0.key<s.splitLayout.count && $0.value.from != nil && $0.value.from != s.splitBase}}
    var body:some View {
        VStack(spacing:10) {
            HStack(spacing:10) {
                Text(tr("Podziel ekran")).font(.headline)
                HStack(spacing:6) {
                    ForEach(Pane.Layout.allCases,id:\.self){l in
                        Button{s.splitLayout=l} label:{
                            PanePicture(layout:l,frame:s.project.format.size,tall:34).allowsHitTesting(false).padding(4).background(RoundedRectangle(cornerRadius:5).fill(l==s.splitLayout ? Color.copper.opacity(0.35):Color.clear))
                        }.buttonStyle(.plain).help(trName(l.title)).accessibilityLabel(trName(l.title)).accessibilityAddTraits(l==s.splitLayout ? .isSelected:[])
                    }
                }
                Spacer()
                Button{s.closeSplit()} label:{Image(systemName:"xmark")}.controlSize(.small).keyboardShortcut(.cancelAction).help(tr("Zamknij bez zmian")).accessibilityLabel(tr("Zamknij bez zmian"))
            }
            GeometryReader {g in
                let f=s.project.format.size,k=min(g.size.width/f.width,g.size.height/f.height),size=CGSize(width:f.width*k,height:f.height*k)
                ZStack(alignment:.topLeading) {
                    Color.black
                    ForEach(0..<s.splitLayout.count,id:\.self){i in
                        let r=Pane(layout:s.splitLayout,index:i).rect(size)
                        pane(i,r.size).frame(width:max(10,r.width-4),height:max(10,r.height-4)).offset(x:r.minX+2,y:r.minY+2)
                    }
                }.frame(width:size.width,height:size.height).frame(maxWidth:.infinity,maxHeight:.infinity)
            }
            HStack(spacing:10) {
                Text(base.map{tr("Podział położy się nad ujęciem \($0+1). Filmy w polach będą bez dźwięku.")} ?? tr("Wybierz ujęcie pod podział.")).font(.small).foregroundColor(.faint).lineLimit(2)
                if s.current?.id != s.splitBase,s.layer==nil,s.current != nil {Button(tr("Nad ujęciem \(s.index+1)")){s.splitBase=s.current?.id}.controlSize(.small)}
                Spacer(minLength:4)
                if taken {Toggle(tr("Zabierz z osi"),isOn:$s.splitTakes).font(.small).help(tr("Kawałki przeciągnięte z osi znikną ze starego miejsca. Zostaną tylko w polach."))}
                Button(tr("Podziel ekran")){s.splitNow()}.buttonStyle(KeyStyle(tone:.copper)).keyboardShortcut(.defaultAction).disabled(!ready)
            }
        }.padding(12).frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.ground)
        .onDisappear{hand.panes=[:]}
        .onChange(of:s.splitLayout){_ in hand.panes=hand.panes.filter{$0.key<s.splitLayout.count}}
    }
    private func pane(_ i:Int,_ size:CGSize)->some View {
        let pick=s.splitPicks[i],on=hand.over==i
        return ZStack {
            RoundedRectangle(cornerRadius:5).fill(Color.white.opacity(on ? 0.16:0.07))
            if let c=pick?.clip {
                Strip.Tile(path:c.path,at:c.source(at:c.length*0.3)).clipShape(RoundedRectangle(cornerRadius:5))
                VStack {
                    Spacer()
                    Text(c.name+"  •  "+String(clock(c.length).prefix(8))).font(.small).lineLimit(1).truncationMode(.middle).padding(.horizontal,6).padding(.vertical,2).background(Capsule().fill(Color.black.opacity(0.7))).padding(5)
                }
            } else {
                VStack(spacing:6) {
                    Text(String(i+1)).font(.system(size:22,weight:.bold)).foregroundColor(.copper)
                    if size.height>90,size.width>110 {Text(tr("Przeciągnij tu kawałek z osi albo film z biblioteki")).font(.small).foregroundColor(.faint).multilineTextAlignment(.center).padding(.horizontal,6)}
                }
            }
            VStack {
                HStack(spacing:4) {
                    Menu(pick==nil ? tr("Wybierz film"):tr("Zmień")) {
                        ForEach(s.project.library){c in Button(c.name){s.offer(c.path,to:i)}}
                    }.menuStyle(.borderlessButton).font(.small).frame(width:pick==nil ? 96:66).padding(.horizontal,5).padding(.vertical,2).background(RoundedRectangle(cornerRadius:4).fill(Color.key))
                    Spacer(minLength:0)
                    if pick != nil {Button{s.splitPicks[i]=nil} label:{Image(systemName:"xmark")}.controlSize(.small).accessibilityLabel(tr("Opróżnij pole \(i+1)"))}
                }.padding(5)
                Spacer()
            }
        }.overlay(RoundedRectangle(cornerRadius:5).strokeBorder(on ? Color.copper:Color.line,style:StrokeStyle(lineWidth:on ? 3:1,dash:pick==nil && !on ? [6,4]:[])))
        .contentShape(Rectangle()).dropDestination(for:String.self){paths,_ in guard let p=paths.first else {return false};return s.offer(p,to:i)}
        .background(GeometryReader{g in Color.clear.onAppear{hand.panes[i]=g.frame(in:.global)}.onChange(of:g.frame(in:.global)){hand.panes[i]=$0}})
        .accessibilityElement(children:.contain).accessibilityLabel(tr("Pole \(i+1), ")+trName(s.splitLayout.title))
    }
}
// A piece chosen for a pane. from: the clip or overlay it was dragged from.
struct SplitPick:Equatable {var clip:Clip;var from:UUID?}
extension Studio {
    func openSplit() {
        pause();sourceViewer.dismiss()
        splitPicks=[:];splitBase=current?.id
        if project.format == .wide {if splitLayout.rows {splitLayout = .columns2}} else if !splitLayout.rows {splitLayout = .rows3}
        showingSplit=true
    }
    func closeSplit() {showingSplit=false;splitPicks=[:]}
    @discardableResult func offer(_ path:String,to i:Int)->Bool {
        guard let c=project.library.first(where:{$0.path==path}) else {return false}
        let (a,b)=sourceViewer.range(c);splitPicks[i]=SplitPick(clip:Clip(path:c.path,start:a,end:b));return true
    }
    func offer(_ id:UUID,to i:Int) {
        guard let c=project.clips.first(where:{$0.id==id}) ?? project.layers.first(where:{$0.id==id && $0.kind == .video})?.clip else {return}
        // One piece can be in one pane only.
        for k in splitPicks.keys where splitPicks[k]?.from==id {splitPicks[k]=nil}
        splitPicks[i]=SplitPick(clip:c,from:id)
    }
    func splitNow() {
        guard !busy,let n=project.clips.firstIndex(where:{$0.id==splitBase}) else {return}
        let picks=(0..<splitLayout.count).compactMap{splitPicks[$0]};guard picks.count==splitLayout.count else {return}
        var p=project
        do {
            let first=try p.split(picks.map{$0.clip},splitLayout,over:n,taking:splitTakes ? Set(picks.compactMap{$0.from}):[])
            let base=splitBase;closeSplit();layer=first
            let i=p.clips.firstIndex{$0.id==base} ?? index;update(p,at:i,seek:p.offset(i))
        } catch {alert=error.localizedDescription}
    }
    // Puts down what was carried on the timeline. A clip taken off the main track stays chosen as an overlay, and the other way round.
    func put(_ p:Project,_ id:UUID) {
        let was=chosen?.clip.id ?? id
        if let l=p.layers.first(where:{$0.id==id || $0.clip.id==id}) {layer=l.id} else if p.clips.contains(where:{$0.id==was}) {layer=nil}
        commit(p,keeping:was)
    }
    func pane(_ id:UUID,_ p:Pane?) {attempt{try $0.setPane(id,p)}}
    func line(_ id:UUID,_ gap:Double,_ white:Bool) {attempt{$0.setLine(id,gap,white)}}
}
