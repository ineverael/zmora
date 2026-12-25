import SwiftUI

// Steadying by the camera's gyroscope: a switch in the clip tab, and the rest in a window of its own next to the preview.
struct GyroTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    let state:GyroShelf.State?
    @State private var open=false
    var body:some View {
        if clip.steady>0 {
            switch state {
            case .ready?:
                HStack {
                    Toggle(tr("Z żyroskopu kamery"),isOn:Binding(get:{clip.gyro != nil},set:{on in s.smoothProblem=nil;s.change{$0.gyro=on ? Gyro():nil}})).font(.small).disabled(!s.ready)
                        .help(tr("Kamera zapisała w pliku, jak się obracała. To dokładniejsze niż szukanie drgań w obrazie."))
                    Spacer()
                    if clip.gyro != nil {Button(tr("Więcej…")){open=true}.controlSize(.small).popover(isPresented:$open,arrowEdge:.leading){GyroPanel(s:s,clip:clip)}}
                }
                if clip.gyro != nil {
                    WorkLine(s:s,stage:Prep.Kind.turns.stage)
                    WorkLine(s:s,stage:Prep.Kind.mend.stage)
                    if s.smoothing==nil,s.smoothProblem==nil,let k=GyroShelf.shared.glide(clip,beyond:s.project.beyond(clip)) {
                        note(tr("Obraz przybliżony o \(max(0,Int(((k.zoom/k.plain-1)*100).rounded())))%, żeby nie było widać brzegów."))
                    }
                }
            case .held?:back;note(tr("Kamera sama ustabilizowała to nagranie, więc danych z żyroskopu nie da się użyć."))
            case .broken(let why)?:back;note(why)
            case .none?:back
            case nil:EmptyView()
            }
        }
    }
    // A film found again somewhere else may have lost its data.
    @ViewBuilder private var back:some View {
        if clip.gyro != nil {WorkLine(s:s,stage:Prep.Kind.turns.stage);Button(tr("Licz drgania z obrazu")){s.smoothProblem=nil;s.change{$0.gyro=nil}}.controlSize(.small).disabled(!s.ready)}
    }
    private func note(_ t:String)->some View {Text(t).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
}
struct GyroPanel:View {
    @ObservedObject var s:Studio
    let clip:Clip
    private var g:Gyro {clip.gyro ?? Gyro()}
    private func set(_ f:@escaping (inout Gyro)->Void) {s.smoothProblem=nil;s.change{c in var g=c.gyro ?? Gyro();f(&g);c.gyro=g}}
    private func percent(_ v:Double)->String {"\(Int((v*100).rounded()))%"}
    private func round(_ v:Double)->Double {(v*100).rounded()/100}
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Heading(tr("Stabilizacja z żyroskopu"))
            Knobs(least:130,most:136) {
                Dial(title:tr("Największe przybliżenie"),value:g.most-1,range:0.05...1,standard:0.3,scale:100,format:percent){v in set{$0.most=1+round(v)}}
                    .help(tr("Ile obrazu wolno uciąć na brzegach. Więcej daje spokojniejszy obraz przy ostrych manewrach."))
                Dial(title:tr("Prostuj obiektyw"),value:g.straight,range:0...1,scale:100,format:percent){v in set{$0.straight=round(v)}}
                    .help(tr("Usuwa wygięcie szerokiego obiektywu. Linie proste robią się proste, a brzegi się rozciągają."))
                Dial(title:tr("Trzymaj poziom"),value:g.level,range:0...1,scale:100,format:percent){v in set{$0.level=round(v)}}
                    .help(tr("Prostuje horyzont. Przy przechyłach drona ucina więcej obrazu."))
                Dial(title:tr("Popraw żyroskop"),value:g.repair,range:0...1,scale:100,format:percent){v in set{$0.repair=round(v)}}
                    .help(tr("Dla dronów, których żyroskop źle stabilizuje, na przykład DJI O4 Pro z 2026 roku. Zmora sprawdza ruch na obrazie, więc trwa to dłużej."))
            }
            Toggle(tr("Usuwaj falowanie obrazu"),isOn:Binding(get:{g.rows},set:{v in set{$0.rows=v}})).font(.small)
                .help(tr("Kamera czyta obraz rząd po rzędzie, więc drgania go wyginają. To je prostuje."))
            WorkLine(s:s,stage:Prep.Kind.mend.stage)
            Text(tr("Obraz dalej drży? Zacznij od „Popraw żyroskop” na 100%.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
            CalmSwitch(s:s,c:s.calm)
            Button(tr("Przywróć ustawienia")){set{$0=Gyro()}}.controlSize(.small).disabled(g==Gyro())
        }.padding(14).frame(width:300).disabled(!s.ready)
    }
}
