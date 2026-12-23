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
struct SplitSheet:View {
    @ObservedObject var s:Studio
    @State private var layout=Pane.Layout.rows3
    @State private var films=["","",""]
    private var ready:Bool {(0..<layout.count).allSatisfy{i in s.project.library.contains{$0.path==films[i]}} && s.current != nil}
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(tr("Podziel ekran")).font(.title2.bold())
            Text(tr("Filmy pojawią się nad ujęciem \(s.index+1), pod głowicą. Ich dźwięk będzie wyciszony. Gdy w bibliotece zaznaczysz fragment (I i O), użyty będzie ten fragment.")).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:12) {
                ForEach(Pane.Layout.allCases,id:\.self){l in
                    Button{layout=l} label:{
                        VStack(spacing:6) {
                            PanePicture(layout:l,frame:s.project.format.size,tall:70).allowsHitTesting(false)
                            Text(trName(l.title)).font(.small).foregroundColor(l==layout ? .copper:.faint)
                        }.padding(8).background(RoundedRectangle(cornerRadius:6).fill(l==layout ? Color.copper.opacity(0.16):Color.clear))
                    }.buttonStyle(.plain).accessibilityLabel(trName(l.title)).accessibilityAddTraits(l==layout ? .isSelected:[])
                }
            }
            ForEach(0..<layout.count,id:\.self){i in
                HStack {
                    Text(layout.rows ? [tr("Na górze"),layout.count==3 ? tr("W środku"):tr("Na dole"),tr("Na dole")][i]:[tr("Z lewej"),layout.count==3 ? tr("W środku"):tr("Z prawej"),tr("Z prawej")][i]).frame(width:80,alignment:.leading)
                    Picker("",selection:$films[i]) {
                        Text(tr("Wybierz film")).tag("")
                        ForEach(s.project.library){c in Text(c.name).tag(c.path)}
                    }.labelsHidden()
                }
            }
            HStack {
                Spacer()
                Button(tr("Anuluj")){s.showingSplit=false}.keyboardShortcut(.cancelAction)
                Button(tr("Podziel ekran")){s.showingSplit=false;s.split(Array(films.prefix(layout.count)),layout)}.buttonStyle(KeyStyle(tone:.copper)).keyboardShortcut(.defaultAction).disabled(!ready)
            }
        }.padding(22).frame(width:540).background(Color.ground).studioLook()
        .onAppear {
            if s.project.format == .wide {layout = .columns2}
            for (i,c) in s.project.library.filter({$0.path != s.current?.path}).prefix(3).enumerated() {films[i]=c.path}
        }
    }
}
extension Studio {
    func openSplit() {pause();sourceViewer.dismiss();showingSplit=true}
    func pane(_ id:UUID,_ p:Pane?) {attempt{try $0.setPane(id,p)}}
    func line(_ id:UUID,_ gap:Double,_ white:Bool) {attempt{$0.setLine(id,gap,white)}}
    func split(_ paths:[String],_ layout:Pane.Layout) {
        let films=paths.compactMap{p in project.library.first{$0.path==p}}.map{c->(film:Clip,from:Double,to:Double) in let r=sourceViewer.range(c);return (c,r.0,r.1)}
        attempt{layer=try $0.split(films,layout,over:index)}
    }
}
