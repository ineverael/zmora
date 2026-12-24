import SwiftUI

struct FormatMenu:View {
    @ObservedObject var s:Studio
    var body:some View {
        Menu(s.project.format.title) {
            ForEach(Format.allCases,id:\.self){f in Button(f.title+(f==s.project.format ? "  ✓":"")){s.format(f)}}
        }.menuStyle(.borderlessButton).font(.system(size:12,weight:.medium)).frame(width:112)
        .padding(.horizontal,8).padding(.vertical,3).background(RoundedRectangle(cornerRadius:4).fill(Color.key)).overlay(RoundedRectangle(cornerRadius:4).stroke(Color.black.opacity(0.8),lineWidth:1))
        .disabled(s.busy).help(tr("Format filmu. Kadrowanie ujęć jest osobne dla każdego formatu, więc możesz przełączać bez utraty ustawień."))
    }
}
struct FramingTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    private var f:Framing {s.framingNow(clip)}
    private func dial(_ title:String,_ key:WritableKeyPath<Framing,Double>,_ range:ClosedRange<Double>,_ standard:Double,zoom:Bool=false)->some View {
        Dial(title:title,value:f[keyPath:key],range:range,standard:standard,scale:zoom ? 1:100,log:zoom,format:{zoom ? String(format:"%.2f×",$0):"\(Int(($0*100).rounded()))%"},
             live:{v in var n=f;n[keyPath:key]=v;s.liveFraming(n)}){v in var n=f;n[keyPath:key]=v;s.framing(n)}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Heading(s.slot.pane==nil ? tr("Kadr ")+s.project.format.rawValue:tr("Kadr pola ")+s.slot.pane!.mark)
            Segments(Binding(get:{f.fills(s.slot.size)},set:{v in var n=f;n.fit=v ? .fill:.whole;s.framing(n)}),[(true,tr("Wypełnij")),(false,tr("Cały obraz"))]).controlSize(.small)
            Knobs() {
                dial(tr("Powiększenie"),\.zoom,1...4,1,zoom:true);Group {dial(tr("Poziomo"),\.x,0...1,0.5);dial(tr("Pionowo"),\.y,0...1,0.5)}.disabled(clip.frameFollows)
            }
            HStack(spacing:4) {
                Button(tr("Na osobę")){s.autoFrame(false)}.help(tr("Ustawia kadr na osobę albo główny obiekt. Liczy to Twój Mac, bez internetu."))
                Button(tr("Wszystkie ujęcia")){s.autoFrame(true)}.help(tr("Ustawia tak kadr we wszystkich ujęciach i przebitkach"))
                Button(tr("Zeruj")){s.framing(s.slot.standard)}.disabled(f==s.slot.standard)
            }.controlSize(.small).disabled(!s.ready)
            FrameMoveTools(s:s,clip:clip)
            if clip.frameFollows {Text(tr("Kadr jedzie za obiektem, więc położenie ustawia ślad.")).font(.small).foregroundColor(.copper)}
            Text(tr("Obraz większy od kadru przeciągniesz też na podglądzie.")).font(.small).foregroundColor(.faint)
        }
    }
}
// Dragging the picture inside its frame.
struct FramingOverlay:View {
    @ObservedObject var s:Studio
    @AppStorage("inspectorTab") private var tab=0
    @State private var from:Framing?
    var body:some View {
        GeometryReader {g in
            let size=s.project.format.size,k=min(g.size.width/size.width,g.size.height/size.height)
            ZStack {
                if s.project.format != .wide {
                    Rectangle().stroke(Color.white.opacity(0.18),lineWidth:1).frame(width:size.width*k,height:size.height*k).frame(maxWidth:.infinity,maxHeight:.infinity).allowsHitTesting(false)
                }
                if tab==0,s.ready,!s.playing,!s.pointing,!s.shaping,let c=s.target,!c.frameFollows,let place=s.place(of:c),let pane=Optional(s.slot),place.width*size.width>pane.size.width*1.001 || place.height*size.height>pane.size.height*1.001 {
                    Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:2).onChanged{d in
                        if from==nil {from=s.framingNow(c)}
                        if let b=from {s.liveFraming(moved(b,d.translation,place,size,k))}
                    }.onEnded{d in
                        if let b=from {from=nil;s.framing(moved(b,d.translation,place,size,k))}
                    }).accessibilityHidden(true)
                }
            }
        }
    }
    private func moved(_ b:Framing,_ d:CGSize,_ place:CGRect,_ size:CGSize,_ k:Double)->Framing {
        var f=b
        let room=s.slot.size
        let spareX:Double=(place.width*size.width-room.width)*k,spareY:Double=(place.height*size.height-room.height)*k
        if spareX>1 {f.x=min(1,max(0,b.x-Double(d.width)/spareX))}
        if spareY>1 {f.y=min(1,max(0,b.y-Double(d.height)/spareY))}
        return f
    }
}
