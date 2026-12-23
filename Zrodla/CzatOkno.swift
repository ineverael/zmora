import SwiftUI
import AppKit

extension Color {
    static let chatEdge=Color(red:0.42,green:0.39,blue:0.52)
}
// Letters of even width, as in a code editor. JetBrains Mono when the user has it, otherwise the one from macOS.
enum ChatFont {
    static func face(_ size:Double)->NSFont {NSFont(name:"JetBrainsMono-Regular",size:size) ?? .monospacedSystemFont(ofSize:size,weight:.regular)}
}
// Enter sends, Shift+Enter makes a new line. The caret blinks from the start.
struct ChatField:NSViewRepresentable {
    @Binding var text:String
    let hint:String
    var ready=false          // the caret waits here as soon as the window opens
    let send:()->Void
    final class Area:NSTextView {
        var hint="",send:()->Void={}
        override func draw(_ r:NSRect) {
            super.draw(r)
            guard string.isEmpty else {return}
            hint.draw(at:NSPoint(x:textContainerInset.width+(textContainer?.lineFragmentPadding ?? 0),y:textContainerInset.height),withAttributes:[.font:font!,.foregroundColor:NSColor(white:0.45,alpha:1)])
        }
        override func keyDown(with e:NSEvent) {
            if e.keyCode==36 || e.keyCode==76,!e.modifierFlags.contains(.shift),!hasMarkedText() {send();return}
            super.keyDown(with:e)
        }
    }
    final class Link:NSObject,NSTextViewDelegate {
        var box:ChatField;init(_ b:ChatField) {box=b}
        func textDidChange(_ n:Notification) {if let v=n.object as? Area {box.text=v.string;v.needsDisplay=true}}
    }
    func makeCoordinator()->Link {Link(self)}
    func makeNSView(context:Context)->NSScrollView {
        let v=Area(frame:.zero),s=NSScrollView()
        v.isRichText=false;v.allowsUndo=true;v.isAutomaticQuoteSubstitutionEnabled=false;v.isAutomaticDashSubstitutionEnabled=false
        v.font=ChatFont.face(13);v.textColor=NSColor(white:0.93,alpha:1);v.insertionPointColor=NSColor(red:0.76,green:0.7,blue:0.95,alpha:1)
        v.drawsBackground=false;v.textContainerInset=NSSize(width:6,height:8);v.delegate=context.coordinator
        v.isVerticallyResizable=true;v.autoresizingMask=[.width];v.textContainer?.widthTracksTextView=true
        v.setAccessibilityLabel(tr("Wiadomość do AI"))
        s.documentView=v;s.drawsBackground=false;s.hasVerticalScroller=true;s.autohidesScrollers=true;s.scrollerStyle = .overlay
        if ready {DispatchQueue.main.async{v.window?.makeFirstResponder(v)}}
        return s
    }
    func updateNSView(_ s:NSScrollView,context:Context) {
        guard let v=s.documentView as? Area else {return}
        context.coordinator.box=self;v.hint=hint;v.send=send
        if v.string != text {v.string=text;v.needsDisplay=true}
    }
}
struct ChatView:View {
    @ObservedObject var c:Chat
    let tall:Bool
    @State private var key=""
    @State private var problem:String?
    @State private var settings=false
    @State private var way:Way?
    @State private var looked=false
    @State private var films=false
    @StateObject private var voice=Dictation()
    enum Way:Equatable {case claude,codex,key}
    private var mono:Font {Font(ChatFont.face(12))}
    private var modelName:String {let t=c.models(c.talker).first{$0.id==c.model}?.title.components(separatedBy:",")[0] ?? c.model;return c.talker.plan==nil ? c.talker.title+" "+t:(c.talker.plan!.account+" "+t)}
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:6) {
                Heading(tr("Czat"));Spacer()
                if c.ready,way==nil {
                    menu
                    Button{c.fresh()} label:{Image(systemName:"square.and.pencil")}.controlSize(.small).disabled(c.lines.isEmpty && c.session==nil).help(tr("Nowa rozmowa")).accessibilityLabel(tr("Nowa rozmowa"))
                } else if way != nil {Button(c.ready ? tr("Zamknij"):tr("Wstecz")){way=nil}.controlSize(.small)}
            }
            switch way {
            case .claude:JoinView(.claude,c){way=nil}.id(1)
            case .codex:JoinView(.codex,c){way=nil}.id(2)
            case .key:setup
            case nil:if c.ready {talk} else if !looked {ProgressView().controlSize(.small)} else {start}
            }
        }
        .task{
            c.look();if let p=c.talker.plan {await c.check(p)};looked=true
            for p in Plan.allCases where p != c.talker.plan {await c.check(p)}
        }
        .alert(tr("Usunąć klucz \(c.talker.maker)?"),isPresented:$settings){Button(tr("Usuń"),role:.destructive){c.forgetKey()};Button(tr("Anuluj"),role:.cancel){}} message:{Text(tr("Zmora usunie go z pęku kluczy macOS. Na koncie \(c.talker.maker) klucz zostanie."))}
    }
    private var menu:some View {
        Menu(modelName) {
            ForEach(Talker.allCases,id:\.self){t in
                Section(t.plan==nil ? tr("\(t.maker) • klucz API"):t.title) {
                    if joined(t) {ForEach(c.models(t),id:\.id){m in Button(m.title+(t==c.talker && m.id==c.model ? "  ✓":"")){pick(t,m.id)}}} else {Button(tr("Połącz…")){pick(t,nil)}}
                }
            }
            Divider()
            if c.talker.plan != nil {Button(tr("Połączenie…")){way=c.talker == .claudePlan ? .claude:.codex}} else {Button(tr("Usuń klucz \(c.talker.maker)…")){settings=true}}
        }.menuStyle(.borderlessButton).font(.small).fixedSize().help(c.actual.isEmpty ? tr("Zmiana modelu zaczyna nową rozmowę"):tr("Odpowiada \(c.actual). Zmiana modelu zaczyna nową rozmowę"))
    }
    private func joined(_ t:Talker)->Bool {if let p=t.plan {if case .ready=c.standing[p] {return true};return false};return c.keyed.contains(t)}
    // Something not joined yet opens its own steps.
    private func pick(_ t:Talker,_ m:String?) {
        c.choose(t,m)
        guard let p=t.plan else {if !c.hasKey {way = .key};return}
        Task {if case .ready=await c.check(p) {} else if c.talker==t {way=p == .claude ? .claude:.codex}}
    }
    @ViewBuilder private var start:some View {
        VStack(alignment:.leading,spacing:6) {
            Button{pick(.claudePlan,nil);way = .claude} label:{Text(tr("Mam abonament Claude")).frame(maxWidth:280)}.buttonStyle(KeyStyle(tone:.copper))
            Button{pick(.codexPlan,nil);way = .codex} label:{Text(tr("Mam abonament ChatGPT")).frame(maxWidth:280)}
            Button{c.choose(.claude);way = .key} label:{Text(tr("Mam klucz API")).frame(maxWidth:280)}
        }
        Text(tr("Nie masz abonamentu? Zmora działa też bez AI.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
    }
    @ViewBuilder private var setup:some View {
        Segments(Binding(get:{c.talker},set:{c.choose($0);key="";problem=nil}),Talker.keyed.map{($0,$0.title)}).controlSize(.small)
        Text(tr("Czat działa na Twoim kluczu API. Za pytania płacisz \(c.talker.maker) osobno, abonament go nie obejmuje. Klucz zostaje w pęku kluczy macOS.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
        HStack(spacing:6) {
            SecureField(tr("Klucz API"),text:$key).textFieldStyle(.plain).font(mono).padding(7).background(RoundedRectangle(cornerRadius:7).fill(Color.black)).overlay(RoundedRectangle(cornerRadius:7).stroke(Color.chatEdge,lineWidth:1)).onSubmit(save)
            Button(tr("Zapisz"),action:save).disabled(key.isEmpty)
        }
        if let problem {Text(problem).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)}
        Link(tr("Gdzie zrobić klucz \(c.talker.maker)"),destination:c.talker.console).font(.small)
    }
    private func save() {do {try c.setKey(key);problem=nil} catch {problem=error.localizedDescription};key=""}
    @ViewBuilder private var talk:some View {
        if let p=c.talker.plan,c.lines.isEmpty {
            Text(tr("Zużywa limit Twojego abonamentu, tak jak rozmowa w aplikacji \(p.account). Do \(p.maker) trafiają treść rozmowy, pomiary, układ osi i napisy, a klatki tylko po włączeniu zgody.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
        }
        if !c.lines.isEmpty {
            ScrollViewReader {r in
                ScrollView {
                    VStack(alignment:.leading,spacing:9) {
                        ForEach(c.lines){l in line(l).id(l.id)}
                        if c.busy {HStack(spacing:6) {ProgressView().controlSize(.small);Text(c.doing+"…").font(.small).foregroundColor(.faint)}.id("busy")}
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(10)
                }.frame(height:tall ? 380:240).background(RoundedRectangle(cornerRadius:9).fill(Color.black))
                .onChange(of:c.lines.last?.text.count){_ in if let l=c.lines.last {r.scrollTo(l.id,anchor:.bottom)}}
                .onChange(of:c.lines.count){_ in if let l=c.lines.last {r.scrollTo(l.id,anchor:.bottom)}}
            }
        }
        if c.quiet {
            HStack(spacing:6) {
                Text(tr("Od 3 minut nie ma odpowiedzi. Czekać dalej?")).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)
                Spacer();Button(tr("Czekaj")){c.goOn()}
            }.controlSize(.small)
        }
        ChatField(text:$c.draft,hint:tr("Napisz, co zmienić w filmie…"),ready:tall,send:c.send).frame(height:tall ? 84:64)
            .background(RoundedRectangle(cornerRadius:9).fill(Color.black)).overlay(RoundedRectangle(cornerRadius:9).stroke(Color.chatEdge,lineWidth:1))
        HStack {
            Text(c.tokens>0 ? tr("\(c.tokens.formatted()) tokenów w tej rozmowie"):tr("Enter wysyła, Shift+Enter nowa linia")).font(.small.monospacedDigit()).foregroundColor(.faint).lineLimit(1)
            Spacer()
            MicButton(d:voice,c:c)
            if c.busy {Button(tr("Zatrzymaj")){c.stop()}} else {Button(tr("Wyślij")){c.send()}.buttonStyle(KeyStyle(tone:.copper)).disabled(c.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)}
        }.controlSize(.small)
        MicNote(d:voice)
        if c.talker.plan != nil {
            HStack(spacing:8) {
                Segments($c.careful,[(false,tr("Szybko")),(true,tr("Dokładnie"))]).controlSize(.small).frame(maxWidth:170).disabled(c.busy).help(tr("„Dokładnie” myśli dłużej i szybciej zużywa limit"))
                Spacer(minLength:0)
                if !c.limit.isEmpty {Text(c.limit).font(.small.monospacedDigit()).foregroundColor(.faint).lineLimit(2).fixedSize(horizontal:false,vertical:true)}
            }
        }
        DisclosureGroup(isExpanded:$films) {
            TextEditor(text:$c.about).font(mono).scrollContentBackground(.hidden).padding(5).frame(height:76).background(RoundedRectangle(cornerRadius:7).fill(Color.black)).overlay(RoundedRectangle(cornerRadius:7).stroke(Color.chatEdge,lineWidth:1)).accessibilityLabel(tr("O moich filmach"))
            Text(tr("Na przykład: ciemny styl, filmy na telefon, dużo widoków. AI dostanie to w nowej rozmowie. \(c.about.count) z 1000 znaków.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
        } label:{Text(tr("O moich filmach")).font(.small)}
    }
    // Everything is plain text, also what the model writes.
    @ViewBuilder private func line(_ l:Chat.Line)->some View {
        switch l.who {
        case .user:Text(verbatim:l.text).font(mono).textSelection(.enabled).padding(.horizontal,9).padding(.vertical,6).background(RoundedRectangle(cornerRadius:8).fill(Color.chatEdge.opacity(0.35))).frame(maxWidth:.infinity,alignment:.trailing)
        case .ai:Text(verbatim:l.text.trimmingCharacters(in:.newlines)).font(mono).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
        case .work:Text(verbatim:"· "+l.text).font(.small).foregroundColor(.faint)
        case .trouble:Text(verbatim:l.text).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)
        }
    }
}

// Step by step to the user's own subscription, for somebody who has never used a terminal.
struct JoinView:View {
    @StateObject private var j:Joining
    @ObservedObject private var c:Chat
    let close:()->Void
    @State private var code=""
    @State private var leaving=false
    @State private var tried=false
    init(_ p:Plan,_ c:Chat,close:@escaping ()->Void) {_j=StateObject(wrappedValue:Joining(p,c));self.c=c;self.close=close}
    private var plan:Plan {j.plan}
    private var names:[String] {[plan == .claude ? tr("Zainstaluj program Claude"):tr("Znajdź program Codex"),tr("Zaloguj się"),tr("Sprawdź połączenie")]}
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            if j.standing==nil {ProgressView().controlSize(.small)} else {
                ForEach(0..<3,id:\.self){i in
                    let now=j.step.rawValue
                    VStack(alignment:.leading,spacing:6) {
                        HStack(spacing:6) {
                            Image(systemName:i<now ? "checkmark.circle.fill":i==now ? "circle.inset.filled":"circle").foregroundColor(i<now ? .copper:.faint)
                            Text(names[i]).foregroundColor(i>now ? .faint:.primary)
                        }.accessibilityElement(children:.combine).accessibilityValue(i<now ? tr("gotowe"):i==now ? tr("teraz"):tr("później"))
                        if i==now {VStack(alignment:.leading,spacing:6) {step(i)}.padding(.leading,22)}
                    }
                }
                if j.step == .done {
                    if case .ready(let kind)=j.standing {Text(tr("Działa, abonament \(plan.account)\(kind.isEmpty ? "":" "+kind).")).font(.small).fixedSize(horizontal:false,vertical:true)}
                    Button(tr("Zacznij rozmowę")){if tried {c.fresh()};close()}.buttonStyle(KeyStyle(tone:.copper))
                }
            }
            if let t=j.problem {Text(t).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)}
            if !j.details.isEmpty {DisclosureGroup(tr("Szczegóły")){Text(verbatim:j.details).font(.small).foregroundColor(.faint).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)}.font(.small)}
            Rule()
            HStack(spacing:6) {
                Button(tr("Wskaż program…"),action:choose)
                Button(tr("Sprawdź ponownie")){Task {await j.refresh()}}.disabled(j.signing)
            }.controlSize(.small)
            if case .ready=j.standing {Button(tr("Wyloguj…")){leaving=true}.controlSize(.small).disabled(c.busy)}
        }.plate()
        .task{while !Task.isCancelled {if case .ready=j.standing {} else {await j.refresh()};try? await Task.sleep(nanoseconds:3_000_000_000)}}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in Task {await j.refresh()}}
        .onDisappear{j.cancel();if tried,c.busy {c.stop()}}
        .alert(tr("Wylogować konto \(plan.account)?"),isPresented:$leaving){Button(tr("Wyloguj"),role:.destructive){Task {await j.logout()}};Button(tr("Anuluj"),role:.cancel){}} message:{Text(tr("Wylogujesz też \(plan == .claude ? "Claude Code":"Codex") poza Zmorą, na przykład w Terminalu."))}
    }
    @ViewBuilder private func step(_ i:Int)->some View {
        switch i {
        case 0 where plan == .claude:
            note(tr("Claude Code to program firmy Anthropic, z jej strony claude.ai. Zmora go nie instaluje, tylko z niego korzysta."))
            Text(verbatim:Plan.install).font(Font(ChatFont.face(11))).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
            Button(tr("Kopiuj i otwórz Terminal")) {
                NSPasteboard.general.clearContents();NSPasteboard.general.setString(Plan.install,forType:.string)
                NSWorkspace.shared.openApplication(at:URL(fileURLWithPath:"/System/Applications/Utilities/Terminal.app"),configuration:.init())
            }.buttonStyle(KeyStyle(tone:.copper))
            note(tr("Wklej w Terminalu przez ⌘V i naciśnij Enter."))
            Link(tr("Instrukcja Anthropic"),destination:plan.help).font(.small)
        case 0:
            note(tr("Codex to program firmy OpenAI. Jest w aplikacji ChatGPT na Maca."))
            Link(tr("Pobierz aplikację ChatGPT"),destination:URL(string:"https://chatgpt.com/download")!).font(.small)
            Link(tr("Instrukcja Codex"),destination:plan.help).font(.small)
        case 1:
            if j.signing {
                HStack(spacing:6) {ProgressView().controlSize(.small);note(tr("Dokończ logowanie w przeglądarce."))}
                if plan == .claude {
                    note(tr("Jeśli strona pokaże kod, wklej go tutaj:"))
                    HStack(spacing:6) {
                        SecureField(tr("Kod"),text:$code).onSubmit(give);Button(tr("Dalej"),action:give).disabled(code.isEmpty)
                    }
                }
                Button(tr("Anuluj")){j.cancel()}
            } else {
                Button(tr("Zaloguj się kontem \(plan.account)")){j.login()}.buttonStyle(KeyStyle(tone:.copper))
                note(tr("Otworzy się przeglądarka. Zmora nie widzi hasła."))
            }
        default:
            if c.busy {HStack(spacing:6) {ProgressView().controlSize(.small);note(tr("Czekam na odpowiedź…"));Button(tr("Anuluj")){c.stop()}}}
            else {
                Button(tr("Sprawdź")){tried=true;c.trial()}.buttonStyle(KeyStyle(tone:.copper))
                note(tr("Zmora zada jedno krótkie pytanie. Zużyje to odrobinę limitu."))
                Button(tr("Pomiń")){close()}
            }
            if tried,let l=c.lines.last,l.who == .trouble {Text(verbatim:l.text).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)}
        }
    }
    private func give() {j.give(code);code=""}
    private func note(_ t:String)->some View {Text(t).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
    private func choose() {
        let p=NSOpenPanel();p.canChooseDirectories=false;p.showsHiddenFiles=true;p.message=tr("Wskaż program \(plan.program)");p.prompt=tr("Wybierz")
        guard p.runModal() == .OK,let u=p.url else {return}
        c.place(plan,u.path);Task {await j.refresh()}
    }
}
