import SwiftUI

struct HabitOffer:View {
    @ObservedObject var h:Habits
    let o:Habits.Offer
    let done:(String?)->Void
    @State private var text=""
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Text(tr("Zapamiętać na przyszłość?")).font(.system(size:13,weight:.semibold))
            TextField(tr("Zasada"),text:$text,axis:.vertical).textFieldStyle(.plain).lineLimit(1...12).plate(6).accessibilityLabel(tr("Treść zasady"))
            // Written by the assistant, so it is shown as plain text only.
            if !o.why.isEmpty {Text(verbatim:o.why).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
            HStack(spacing:6) {
                Button{h.decide(o.id,false);done(nil)} label:{Text(tr("Nie")).frame(maxWidth:136)}
                Button{if let t=h.decide(o.id,true,text:text) {done(t)}} label:{Text(tr("Zapamiętaj")).frame(maxWidth:136)}.buttonStyle(KeyStyle(tone:.copper)).disabled(Habits.clean(text)==nil)
            }
        }.plate().onAppear{text=o.text}
    }
}
struct HabitList:View {
    @ObservedObject var h:Habits
    @State private var new=""
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            Heading(tr("Zapamiętany styl"))
            ForEach(h.all){x in HabitRow(h:h,x:x).id(x.id)}
            if h.all.count<Habits.most {
                HStack(spacing:6) {
                    TextField(tr("np. mało przejść, ciemny kolor"),text:$new).textFieldStyle(.roundedBorder).onSubmit(add).accessibilityLabel(tr("Nowa zasada"))
                    Button(tr("Dodaj"),action:add).disabled(Habits.clean(new)==nil)
                }.controlSize(.small)
            }
            Text(tr("AI stosuje te zasady w każdym filmie. Może zaproponować nową, ale zapisuje się dopiero po Twojej zgodzie. Lista leży na tym Macu, a włączone zasady dostaje AI, z którym rozmawiasz.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
        }
    }
    private func add() {if h.add(new) != nil {new=""}}
}
private struct HabitRow:View {
    @ObservedObject var h:Habits
    let x:Habit
    @State private var text=""
    @FocusState private var writing:Bool
    var body:some View {
        HStack(alignment:.firstTextBaseline,spacing:6) {
            Toggle("",isOn:Binding(get:{x.on},set:{h.use(x.id,$0)})).labelsHidden().accessibilityLabel(tr("Stosuj: ")+x.text)
            TextField(tr("Zasada"),text:$text,axis:.vertical).textFieldStyle(.plain).lineLimit(1...4).focused($writing).onSubmit(save).foregroundColor(x.on ? .primary:.faint)
            Button{h.remove(x.id)} label:{Image(systemName:"trash")}.buttonStyle(.borderless).help(tr("Usuń zasadę")).accessibilityLabel(tr("Usuń zasadę: ")+x.text)
        }.onAppear{text=x.text}.onChange(of:writing){if !$0 {save()}}
    }
    private func save() {h.edit(x.id,text);text=h.all.first{$0.id==x.id}?.text ?? x.text}
}
