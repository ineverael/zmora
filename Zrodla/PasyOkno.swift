import SwiftUI

extension Studio {
    var chosenBars:Bars? {caption.flatMap{id in project.bars.first{$0.id==id}}}
    func addBars() {
        guard ready else {return}
        pause();sourceViewer.dismiss()
        attempt{let id=try $0.addBars(at:position);layer=nil;caption=id}
        UserDefaults.standard.set(0,forKey:"inspectorTab")
    }
    func addBars(over l:Layer) {
        guard ready,let (at,c)=project.visible(l) else {return}
        pause()
        attempt{let id=try $0.addBars(over:at,min($0.length,at+c.length));layer=nil;caption=id}
    }
    func liveBars(_ b:Bars) {
        guard let i=project.bars.firstIndex(where:{$0.id==b.id}) else {return}
        var p=project;p.bars[i]=b;show(p)
    }
    func setBars(_ b:Bars) {
        guard let i=project.bars.firstIndex(where:{$0.id==b.id}) else {return}
        if project.bars[i]==b || !b.valid {show(project);return}
        attempt{$0.bars[i]=b}
    }
}
struct BarsTools:View {
    @ObservedObject var s:Studio
    let bars:Bars
    private func change(_ f:(inout Bars)->Void) {var b=bars;f(&b);s.setBars(b)}
    private func live(_ f:(inout Bars)->Void) {var b=bars;f(&b);s.liveBars(b)}
    private func seconds(_ v:Double)->String {String(format:"%.1f s",v)}
    private func percent(_ v:Double)->String {String(format:"%.1f%%",v*100)}
    var body:some View {
        Sections {
            Block(line:false) {
                Heading(tr("Pasy kinowe ")+(s.project.barNumbers[bars.id] ?? ""))
                if let v=s.project.veil(bars) {
                    VStack(alignment:.leading,spacing:4) {
                        Text(tr("Od        ")+clock(v.from))
                        Text(tr("Pełne od  ")+clock(v.shut.from))
                        Text(tr("Pełne do  ")+clock(v.shut.to))
                        Text(tr("Do        ")+clock(v.to))
                    }.font(.system(size:12,design:.monospaced)).frame(maxWidth:260,alignment:.leading).plate()
                } else {Text(tr("Pasy są poza przyciętym ujęciem.")).font(.small).foregroundColor(.faint)}
                Button(tr("Usuń pasy")){s.remove()}.controlSize(.small)
            }
            Block {
                Heading(tr("Wygląd pasów"))
                Segments(Binding(get:{bars.height != nil},set:{own in change{$0.height=own ? $0.share(s.project.format):nil}}),[(false,tr("Kinowe")),(true,tr("Własna"))]).controlSize(.small)
                Knobs() {
                    if let h=bars.height {Dial(title:tr("Wysokość"),value:h,range:Bars.heights,standard:Bars.cinema(s.project.format),scale:100,format:percent,live:{v in live{$0.height=v}}){v in change{$0.height=v}}}
                    Dial(title:tr("Wsuwanie"),value:bars.slideIn,range:Bars.slides,standard:0.7,format:seconds,live:{v in live{$0.slideIn=v}}){v in change{$0.slideIn=v}}
                    Dial(title:tr("Wysuwanie"),value:bars.slideOut,range:Bars.slides,standard:0.7,format:seconds,live:{v in live{$0.slideOut=v}}){v in change{$0.slideOut=v}}
                }
                Text(tr("Pas zakrywa obraz. Gdy ucina głowę, popraw kadr ujęcia.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
}
