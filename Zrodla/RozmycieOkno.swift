import SwiftUI

struct BlurTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    @State private var fps:Double?
    private func dial(_ title:String,_ value:Double,_ set:@escaping (inout Clip,Double)->Void)->some View {
        Dial(title:title,value:value,range:0...1,standard:0,scale:100,format:Blur.percent,live:{v in s.liveRush{set(&$0,v)}}){v in s.rush{set(&$0,v)}}
    }
    // Speed at which two different source frames meet in one finished frame.
    private var hint:String? {
        guard clip.blend>0,let fps,fps>0,clip.samples(fps:fps,out:Double(s.project.fps))<2 else {return nil}
        let need=2*Double(s.project.fps)/(fps*clip.blend)
        return need>8 ? tr("Smuga jest za słaba dla tego nagrania. Zwiększ ją i przyspiesz ujęcie."):tr("Smuga działa od około ")+Proposal.times((need*2).rounded(.up)/2)+"."
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Heading(tr("Rozmycie"))
            Knobs() {
                // The number of source frames changes, so the montage is built again after the move.
                Dial(title:tr("Smuga"),value:clip.blend,range:0...1,standard:0,scale:100,format:Blur.percent){v in s.rush{$0.blend=v}}
                if clip.rush==clip.rushEnd {dial(tr("Pęd"),clip.rush){$0.rush=$1;$0.rushEnd=$1}}
                else {dial(tr("Pęd na początku"),clip.rush){$0.rush=$1};dial(tr("Pęd na końcu"),clip.rushEnd){$0.rushEnd=$1}}
            }
            if let hint {Text(hint).font(.small).foregroundColor(.faint)}
            Toggle(tr("Zmiana pędu w ujęciu"),isOn:Binding(get:{clip.rush != clip.rushEnd},set:{on in s.rush{$0.rushEnd=on ? ($0.rush<0.7 ? $0.rush+0.3:$0.rush-0.3):$0.rush}})).font(.small)
            if clip.rush>0 || clip.rushEnd>0 {
                Knobs() {
                    Dial(title:tr("Środek poziomo"),value:clip.rushX,range:0...1,standard:0.5,scale:100,format:Blur.percent,live:{v in s.liveRush{$0.rushX=v}}){v in s.rush{$0.rushX=v}}
                    Dial(title:tr("Środek pionowo"),value:clip.rushY,range:0...1,standard:0.5,scale:100,format:Blur.percent,live:{v in s.liveRush{$0.rushY=v}}){v in s.rush{$0.rushY=v}}
                }
            }
            HStack(spacing:4) {
                Button(tr("Ustaw środek na osobie")){s.aimRush()}.disabled(!s.ready).help(tr("Środek pędu zostaje ostry. Miejsce znajduje Twój Mac, bez internetu."))
                Button(tr("Zeruj")){s.rush{$0=$0.calm}}.disabled(clip==clip.calm)
            }.controlSize(.small)
            Text(tr("Smuga łączy klatki przy przyspieszeniu. Pęd rozmywa brzegi kadru, środek zostaje ostry.")).font(.small).foregroundColor(.faint)
        }.task(id:clip.path){fps=try? await MediaCache.shared.get(clip.path).fps}
    }
}
