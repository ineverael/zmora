import SwiftUI
import AVKit

extension Studio {
    func uncolour(_ e:Past) {
        guard !busy else {return}
        var p=project
        let n=p.uncolour(e)
        guard n>0 else {note=tr("Kolor tych ujęć jest już taki jak przed zmianą.");return}
        sourceViewer.dismiss();pause();update(p,at:index,seek:position)
        note=tr("Przywrócono kolor, ujęć: \(n). Cięcia i reszta zostały.")
    }
    func keepLook(_ name:String) {
        guard var c=target else {return}
        do {try c.keepLook(name);change{$0.looks=c.looks}} catch {alert=error.localizedDescription}
    }
}
struct LookTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    @State private var naming=false
    @State private var name=""
    var body:some View {
        HStack {
            Heading(tr("Wersje koloru"));Spacer()
            Button(tr("Zapisz wersję…")){name=fresh;naming=true}.controlSize(.small).disabled(!s.ready)
        }
        if clip.looks.isEmpty {Text(tr("Zapisz obecny kolor pod nazwą, a potem przełączaj się między wersjami jednym kliknięciem.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
        ForEach(Array(clip.looks.enumerated()),id:\.element.name){i,l in
            let on=clip.version==i
            HStack(spacing:4) {
                Button{s.mask=nil;s.draft=nil;s.change{$0.wear(i)}} label:{Text(verbatim:l.name).lineLimit(1).truncationMode(.tail).frame(maxWidth:.infinity,alignment:.leading)}
                    .buttonStyle(KeyStyle(tone:on ? .copper:.plain)).accessibilityAddTraits(on ? .isSelected:[])
                Button{s.change{$0.looks.remove(at:i)}} label:{Image(systemName:"trash")}.help(tr("Usuń tę wersję")).accessibilityLabel(tr("Usuń wersję ")+l.name)
            }.controlSize(.small)
        }
        EmptyView().alert(tr("Nazwa wersji"),isPresented:$naming){
            TextField(tr("Nazwa"),text:$name)
            Button(tr("Zapisz")){s.keepLook(name)}.keyboardShortcut(.defaultAction)
            Button(tr("Anuluj"),role:.cancel){}
        } message:{Text(tr("Ta sama nazwa zastąpi starą wersję."))}
    }
    private var fresh:String {var n=clip.looks.count+1;while clip.looks.contains(where:{$0.name=="Wersja \(n)"}) {n+=1};return tr("Wersja \(n)")}
}
struct PastList:View {
    @ObservedObject var s:Studio
    @State private var seen:Past?
    @State private var all=false
    var body:some View {
        if !s.project.past.isEmpty {
            let list=Array(s.project.past.reversed())
            Rule()
            Heading(tr("Historia zmian AI"))
            ForEach(list.prefix(all ? Past.most:5)){e in
                VStack(alignment:.leading,spacing:5) {
                    HStack(alignment:.firstTextBaseline,spacing:6) {
                        Text(verbatim:e.title).fixedSize(horizontal:false,vertical:true);Spacer(minLength:4)
                        Text(e.date.formatted(Calendar.current.isDateInToday(e.date) ? .dateTime.hour().minute():.dateTime.day().month())).font(.small).foregroundColor(.faint)
                    }.help(Text(verbatim:e.lines.joined(separator:"\n")))
                    HStack(spacing:4) {
                        Button(tr("Przed i teraz…")){s.pause();seen=e}.disabled(!s.ready).help(tr("Porównuje montaż sprzed tej zmiany z obecnym"))
                        if !e.tinted.isEmpty {Button(tr("Przywróć kolor")){s.uncolour(e)}.disabled(!s.ready).help(tr("Przywraca kolor sprzed tej zmiany. Późniejsze cięcia zostają."))}
                    }.controlSize(.small)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(7).background(RoundedRectangle(cornerRadius:6).fill(Color.white.opacity(0.045)))
            }
            if list.count>5 {Button(all ? tr("Pokaż mniej"):tr("Pokaż wszystkie (\(list.count))")){all.toggle()}.controlSize(.small)}
            EmptyView().sheet(item:$seen){PastSheet(s:s,e:$0)}
        }
    }
}
struct PastSheet:View {
    @ObservedObject var s:Studio
    let e:Past
    @StateObject private var m=ProposalPlayer()
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            CompareView(m:m,names:(tr("Przed"),tr("Teraz")))
            ScrollView {
                VStack(alignment:.leading,spacing:6) {
                    Text(verbatim:e.title).font(.system(size:14,weight:.semibold))
                    ForEach(Array(e.lines.enumerated()),id:\.offset){_,l in Text(verbatim:l)}
                }.font(.system(size:12)).frame(maxWidth:.infinity,alignment:.leading)
            }.frame(height:100).plate()
            HStack {
                if e.tinted.isEmpty {Text(tr("Ta zmiana nie dotyczyła koloru.")).font(.small).foregroundColor(.faint)}
                Spacer()
                Button(tr("Zamknij")){dismiss()}.keyboardShortcut(.cancelAction)
                Button(tr("Przywróć kolor sprzed tej zmiany")){s.uncolour(e);dismiss()}.buttonStyle(KeyStyle(tone:.copper)).disabled(e.tinted.isEmpty)
            }
        }.padding(18).frame(width:756).background(Color.ground).studioLook()
        .task{await m.load(s.project.before(e),s.project,cpu:s.cpu,smooth:s.smoothStore)}
        .onDisappear{m.pause()}
    }
}
struct CompareView:View {
    @ObservedObject var m:ProposalPlayer
    let names:(String,String)
    var body:some View {
        ZStack {
            Color.black
            if m.ready {Screen(player:m.player)}
            else if let t=m.problem {Text(t).foregroundColor(.warn).padding()}
            else {ProgressView()}
        }.frame(height:405)
        .onReceive(Timer.publish(every:0.05,on:.main,in:.common).autoconnect()){_ in m.tick()}
        HStack(spacing:12) {
            Button{m.toggle()} label:{Image(systemName:m.playing ? "pause.fill":"play.fill").frame(width:18)}.keyboardShortcut(.space,modifiers:[]).accessibilityLabel(m.playing ? tr("Pauza"):tr("Odtwórz"))
            Text(clock(m.position)).foregroundColor(.copper)
            Fader(value:Binding(get:{m.position},set:{m.pause();m.seek($0)}),range:0...max(0.001,m.length))
            Text(clock(m.length))
            Segments($m.after,[(false,names.0),(true,names.1)]).frame(width:150).disabled(m.fresh || m.bare)
        }.monospacedDigit().disabled(!m.ready)
    }
}
