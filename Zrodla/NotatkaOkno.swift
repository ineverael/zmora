import SwiftUI

struct NoteOffer:View {
    @ObservedObject var s:Studio
    @ObservedObject var d:ProjectDesk
    let o:ProjectDesk.Offer
    let done:(Bool)->Void
    @State private var text=""
    var body:some View {
        let note=s.project.memory?.note ?? "",clean=Memory.clean(text),room=note.count+clean.count+1<=Memory.length
        VStack(alignment:.leading,spacing:8) {
            Text(tr("Dopisać do notatki projektu?")).font(.system(size:13,weight:.semibold))
            TextField(tr("Wpis"),text:$text,axis:.vertical).textFieldStyle(.plain).lineLimit(1...12).plate(6).accessibilityLabel(tr("Treść wpisu"))
            // Written by the assistant, so it is shown as plain text only.
            if !o.why.isEmpty {Text(verbatim:o.why).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
            if !room {Text(tr("Notatka jest za długa. Skróć ją.")).font(.small).foregroundColor(.warn)}
            HStack(spacing:6) {
                Button{_=d.decide(o.id,false,text:text,note:note);done(false)} label:{Text(tr("Nie")).frame(maxWidth:136)}
                Button{if let new=d.decide(o.id,true,text:text,note:note) {s.remember{$0.write(note:new)};done(true)}} label:{Text(tr("Dopisz")).frame(maxWidth:136)}.buttonStyle(KeyStyle(tone:.copper)).disabled(clean.count<3 || !room)
            }
        }.plate().onAppear{text=o.text}
    }
}
// The note is always in sight of the user, who alone writes in it.
struct NoteBox:View {
    @ObservedObject var s:Studio
    @State private var text=""
    @FocusState private var writing:Bool
    private var note:String {s.project.memory?.note ?? ""}
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Heading(tr("Notatka projektu"));Spacer()
                if !note.isEmpty {Button{writing=false;text="";s.noteDraft=nil;s.remember{$0.write(note:"")}} label:{Image(systemName:"trash")}.buttonStyle(.borderless).help(tr("Usuń notatkę")).accessibilityLabel(tr("Usuń notatkę"))}
            }
            // Grows with the text up to a limit, then scrolls. The same words, not seen, give the height.
            Text(verbatim:text+" ").font(.system(size:13)).padding(.horizontal,5).frame(maxWidth:.infinity,minHeight:34,maxHeight:170,alignment:.topLeading).fixedSize(horizontal:false,vertical:true).hidden().accessibilityHidden(true)
            .overlay {
                TextEditor(text:$text).font(.system(size:13)).scrollContentBackground(.hidden).focused($writing).accessibilityLabel(tr("Notatka projektu"))
            }
            .overlay(alignment:.topLeading) {
                if text.isEmpty {Text(tr("np. film dla rodziny, spokojny, około 2 minut")).font(.system(size:13)).foregroundColor(.faint).padding(.horizontal,5).allowsHitTesting(false).accessibilityHidden(true)}
            }.plate(6)
            if text.count>Memory.length {Text(tr("Notatka jest za długa. Skróć ją.")).font(.small).foregroundColor(.warn)}
            if text.count>Memory.length-200 {Text("\(text.count) / \(Memory.length)").font(.small.monospacedDigit()).foregroundColor(text.count>Memory.length ? .warn:.faint)}
            Text(tr("Dzięki niej AI wie, o co chodzi w tym filmie, także gdy wrócisz do niego później. Notatkę dostaje firma, której AI używasz. Zapisuje się w projekcie, więc zobaczy ją też osoba, której wyślesz plik projektu. AI może tylko zaproponować wpis.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
            if let n=s.project.memory?.refused.count,n>0 {
                HStack {
                    Text(tr("AI pamięta odrzucone propozycje: \(n)")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true);Spacer(minLength:4)
                    Button(tr("Zapomnij odrzucone")){s.remember{$0.forgetRefused()}}.controlSize(.small)
                }
            }
        }
        .onAppear{text=s.noteDraft ?? note}.onChange(of:note){if Memory.clean(text) != $0 {text=$0}}
        .onChange(of:text){s.noteDraft=Memory.clean($0)==note ? nil:$0}.onChange(of:writing){if !$0 {s.keepNote()}}.onDisappear{s.keepNote()}
        // Saved by itself after a short rest from writing.
        .task(id:text){try? await Task.sleep(nanoseconds:800_000_000);if !Task.isCancelled {s.keepNote()}}
    }
}
