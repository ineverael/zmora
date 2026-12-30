import SwiftUI
import AVFoundation

// The assistant lies over the montage, so the film is seen all the time.
enum TalkForm {case small,large}

// The film of a proposal, before and after, shown in the place of the main preview.
@MainActor final class Trial:ObservableObject {
    let stage = Stage()
    @Published private(set) var p:Proposal?
    @Published private(set) var ready = false
    @Published private(set) var after = true
    @Published private(set) var playing = false
    @Published private(set) var t = 0.0
    @Published var covered = false {didSet {if covered {pause()}}}     // the whole talk lies over the film
    var trouble:((String)->Void)?
    private var movies:[Bool:Movie] = [:],work:Task<Void,Never>?,beat:Task<Void,Never>?
    var length:Double {(after ? p?.result.length:p?.base.length) ?? 0}
    func show(_ q:Proposal?) {
        guard q?.result != p?.result || q?.base != p?.base else {return}
        pause();work?.cancel();movies = [:];ready = false;p = nil;after = true
        guard let q,!q.result.clips.isEmpty else {stage.clear();return}
        p = q;t = q.result.firstChange(since:q.base);put()
    }
    func side(_ v:Bool) {
        guard v != after,p != nil else {return}
        let was = playing;pause();after = v;t = max(0,min(t,length-0.05));put(then:was)
    }
    // The other film is made only when it is asked for.
    private func put(then go:Bool = false) {
        guard let p else {return}
        changing = true;eager = go
        let v = after;work?.cancel()
        work = Task {
            do {
                if movies[v]==nil {let m = try await Movie.make(v ? p.result:p.base,proxies:Lite.map(v ? p.result:p.base),preview:true,smooth:Montage.workshop);try Task.checkCancellation();movies[v] = m}
                try await stage.put(movies[v]!.item()) {[weak self] in self?.t ?? 0};try Task.checkCancellation()
                ready = true;changing = false;if eager {play()}
            } catch {if !(error is CancellationError),!Task.isCancelled {changing = false;trouble?(error.localizedDescription)}}
        }
    }
    // A touch while the films are being exchanged counts when the new one is ready.
    private var changing = false,eager = false
    func toggle() {if changing {eager.toggle()} else if playing {pause()} else {play()}}
    private func play() {
        guard ready else {return}
        if t>=length-0.1 {t = 0;stage.seek(0,exact:true)}
        stage.play();playing = true
        beat = Task {
            try? await Task.sleep(for:.milliseconds(150))
            while !Task.isCancelled {
                t = min(length,stage.seconds)
                if stage.still {pause();return}
                try? await Task.sleep(for:.milliseconds(60))
            }
        }
    }
    func pause() {beat?.cancel();if playing {playing = false;stage.pause();t = min(length,stage.seconds)}}
}
struct TrialStage:View {
    @ObservedObject var x:Trial
    var body:some View {
        if x.p != nil {
            ZStack {
                ZStack {
                    Around();StageView(stage:x.stage)
                    if !x.playing {Image(systemName:"play.fill").font(.system(size:18)).foregroundStyle(Shade.ink).frame(width:46,height:46).background(Shade.veil(0.5),in:Circle())}
                }.opacity(x.ready ? 1:0.02)
                HStack(spacing:8) {if !x.ready {ProgressView().controlSize(.small)};Text(x.after ? tr("Po zmianach"):tr("Przed zmianami")).font(.footnote.weight(.semibold))}
                    .foregroundStyle(x.after ? Shade.copper:Shade.ink).padding(.horizontal,12).padding(.vertical,7).background(Shade.veil(0.7),in:Capsule()).frame(maxHeight:.infinity,alignment:.top).padding(.top,10).opacity(x.covered ? 0:1)
            }.contentShape(Rectangle()).onTapGesture {x.toggle()}
            .accessibilityElement().accessibilityLabel(x.playing ? tr("Zatrzymaj propozycję"):tr("Odtwórz propozycję")).accessibilityAddTraits(.isButton)
        }
    }
}
// Hides the usual row with the clock, because it belongs to the other film.
struct TrialShade:View {
    @ObservedObject var x:Trial
    var body:some View {if x.p != nil {Shade.ground}}
}
// The clock and the two sides of the comparison, in the card of the proposal.
struct TrialBar:View {
    @ObservedObject var x:Trial
    var body:some View {
        if let p = x.p {
            HStack(spacing:10) {
                (Text(Say.exact(x.t)).foregroundStyle(Shade.copper)+Text(" / "+Say.exact(x.length)).foregroundStyle(Shade.faint)).font(.footnote.monospacedDigit()).frame(width:104,alignment:.leading)
                Sign(x.playing ? "pause.fill":"play.fill",x.playing ? "Zatrzymaj":"Odtwórz") {x.toggle()}.disabled(!x.ready)
                Choice(all:[(false,tr("Przed ")+Say.short(p.base.length)),(true,tr("Po ")+Say.short(p.result.length))],now:x.after) {x.side($0)}
            }.frame(height:44)
        }
    }
}

// Always near the film. Shows that the assistant works, or that something waits for the user.
struct TalkButton:View {
    @ObservedObject var h:Helper
    @ObservedObject var c:Chat
    let open:()->Void
    @State private var news = false
    var body:some View {
        Button(action:open) {
            ZStack {
                Circle().fill(LinearGradient(colors:[Shade.fire,Shade.ember],startPoint:.top,endPoint:.bottom))
                if c.busy {ProgressView().tint(Shade.on)} else {Text(tr("AI")).font(.subheadline.bold()).foregroundStyle(Shade.on)}
            }.frame(width:44,height:44).shadow(color:.black.opacity(0.4),radius:4)
            .overlay(alignment:.topTrailing) {if !c.busy,news || h.proposal != nil || h.noteOffer != nil {Circle().fill(Shade.gold).frame(width:13,height:13).overlay(Circle().stroke(Shade.card,lineWidth:2))}}
        }.buttonStyle(.plain).onChange(of:c.busy) {was,now in if was,!now {news = true}}
        .accessibilityLabel(tr("Asystent AI")+(c.busy ? tr(", pracuje"):h.proposal != nil ? tr(", propozycja czeka"):news ? tr(", jest odpowiedź"):""))
    }
}

struct TalkOver:View {
    @ObservedObject var m:Montage
    @ObservedObject var h:Helper
    @ObservedObject var c:Chat
    let trial:Trial
    @Binding var form:TalkForm?
    @AppStorage("assistantClear") private var clear = 0.35
    @State private var fading = false
    @State private var settings = false
    @State private var note:String?
    @State private var tall = 60.0
    @FocusState private var writing:Bool
    @StateObject private var ear = Dictation()
    private var ideas:[String] {(h.past ? ["Na czym skończyliśmy?"]:[])+TalkOver.starts}
    private static let starts = ["Wyrównaj kolory wszystkich ujęć","Zrób z tego krótką, dynamiczną rolkę","Dopasuj cięcia do muzyki","Ustaw kadr na osobę w każdym ujęciu"]
    private var large:Bool {form == .large || !c.hasKey}
    // How dark the whole sheet is, and how much the ground under the letters adds, so that together they are always dark enough.
    private var veil:Double {c.hasKey ? 1-clear:1}
    private var under:Double {veil>=0.82 ? 0:1-0.18/(1-veil)}
    private var card:Color {Shade.card.opacity(max(0.88,veil))}
    var body:some View {
        VStack(spacing:0) {
            top
            if fading {
                HStack(spacing:12) {
                    Text(tr("Przezroczystość")).font(.subheadline)
                    Slider(value:$clear,in:0...1).accessibilityLabel(tr("Przezroczystość")).accessibilityValue(percent(clear))
                    Text(percent(clear)).font(.footnote.monospacedDigit()).foregroundStyle(Shade.gold).frame(width:44,alignment:.trailing)
                }.padding(.horizontal,12).frame(height:44).background(card,in:RoundedRectangle(cornerRadius:12)).padding(.horizontal,12).padding(.bottom,6)
            }
            if !c.hasKey {ScrollView {KeyForm(c:c).padding(16)}.scrollDismissesKeyboard(.interactively)}
            else {if large {whole} else {short};entry}
        }
        .foregroundStyle(Shade.ink)
        .background {UnevenRoundedRectangle(topLeadingRadius:18,topTrailingRadius:18).fill(Shade.ground.opacity(veil)).overlay(alignment:.top) {UnevenRoundedRectangle(topLeadingRadius:18,topTrailingRadius:18).stroke(Shade.copper.opacity(0.35),lineWidth:1)}.ignoresSafeArea(edges:.bottom)}
        .contentShape(Rectangle())
        .sheet(isPresented:$settings) {TalkSettings(h:h,c:c,memory:h.memory).presentationDetents([.large]).presentationBackground(Shade.ground)}
        .onAppear {trial.show(waiting)}
        .onChange(of:waiting?.result) {trial.show(waiting);if waiting != nil {note = nil;m.pause()}}
        .onChange(of:m.old.count) {was,now in if now<was {note = nil}}
        .onDisappear {trial.show(nil)}
    }
    private var waiting:Proposal? {h.proposal==nil ? nil:h.chosen}
    private func turn(_ f:TalkForm?) {trial.covered = f == .large;writing = false;withAnimation(.easeOut(duration:0.22)) {form = f};if f==nil {trial.show(nil)}}
    private var top:some View {
        ZStack {
            Capsule().fill(Shade.ink.opacity(0.55)).frame(width:38,height:5)
            HStack(spacing:0) {
                if c.hasKey {
                    sign("circle.lefthalf.filled","Przezroczystość") {withAnimation(.easeOut(duration:0.15)) {fading.toggle()}}
                    sign("gearshape","Ustawienia asystenta") {settings = true}
                }
                Spacer()
                if c.hasKey {sign(large ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right",large ? "Pomniejsz rozmowę":"Pokaż całą rozmowę") {turn(large ? .small:.large)}}
                sign("chevron.down","Schowaj asystenta") {turn(nil)}
            }.padding(.horizontal,6)
        }.frame(height:44).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance:12).onEnded {d in let y = d.translation.height;if y < -30 {turn(.large)} else if y>30 {turn(large && c.hasKey ? .small:nil)}})
    }
    private func sign(_ icon:String,_ name:String,_ act:@escaping ()->Void)->some View {
        Button(action:act) {Image(systemName:icon).font(.system(size:15,weight:.semibold)).frame(width:32,height:32).background(Shade.veil(under),in:Circle()).frame(width:44,height:44).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(trName(name))
    }
    private var entry:some View {
        VStack(alignment:.leading,spacing:4) {
            if h.proposal==nil,let a = h.aim.short {Label(a,systemImage:"scope").font(.caption).foregroundStyle(Shade.head).under(under).padding(.leading,4)}
            if let p = ear.problem {
                HStack {Text(p).font(.footnote).foregroundStyle(Shade.copper);if ear.denied {Button(tr("Ustawienia")) {if let u = URL(string:UIApplication.openSettingsURLString) {UIApplication.shared.open(u)}}.font(.footnote.weight(.semibold)).frame(minHeight:44)}}.under(under)
            }
            HStack(alignment:.bottom,spacing:4) {
                MicButton(d:ear,c:c) {writing = false;m.pause();trial.pause()}.background(Shade.veil(under),in:Circle())
                TextField("",text:$c.draft,prompt:Text(ear.on ? tr("Słucham…"):tr("Co zmienić?")).foregroundStyle(Shade.faint),axis:.vertical).lineLimit(1...(large ? 5:3)).focused($writing).padding(.horizontal,14).padding(.vertical,11).background(card,in:RoundedRectangle(cornerRadius:20))
                Group {
                    if c.busy {Sign("stop.circle.fill","Zatrzymaj") {c.stop()}}
                    else {Sign("arrow.up.circle.fill","Wyślij") {ear.stop();writing = false;note = nil;c.send()}.disabled(c.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)}
                }.foregroundStyle(Shade.copper).background(Shade.veil(under),in:Circle())
            }
        }.padding(.horizontal,12).padding(.vertical,6)
    }

    // MARK: small, only what matters now
    private var short:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:8) {
                if !h.asked {consent}
                else if let p = h.proposal {brief(p)}
                else {
                    if note==nil,let t = answer {said(t.text,trouble:t.who == .trouble)}
                    if c.busy {doing}
                    if let n = note {said(n)}
                    if let o = h.memory.offer {OfferCard(o:o) {h.keep(o,$0)}}
                    if let o = h.noteOffer {NoteCard(o) {h.settle(o,$0)}.id(o.id)}
                    if c.lines.isEmpty {
                        ScrollView(.horizontal) {HStack(spacing:8) {ForEach(ideas,id:\.self) {t in idea(t).fixedSize()}}}.scrollIndicators(.hidden)
                    }
                }
            }.padding(.horizontal,12).padding(.bottom,2).frame(maxWidth:.infinity,alignment:.leading).onGeometryChange(for:Double.self) {$0.size.height} action:{tall = $0}
        }.scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively).frame(height:min(tall,writing ? 130:240))
    }
    // What was said after the last question.
    private var answer:Chat.Line? {
        guard let l = c.lines.last(where:{$0.who != .work}),l.who != .user else {return nil};return l
    }
    private func brief(_ p:Proposal)->some View {
        let now = h.chosen ?? p
        return VStack(alignment:.leading,spacing:8) {
            HStack(alignment:.firstTextBaseline) {Text(verbatim:p.title).font(.headline).lineLimit(2);Spacer();Button(tr("Szczegóły")) {turn(.large)}.font(.subheadline.weight(.semibold)).foregroundStyle(Shade.copper)}
            if !p.reason.isEmpty {Text(verbatim:p.reason).font(.subheadline).lineLimit(2)}
            if let t = h.unfit {Text(t).font(.footnote).foregroundStyle(Shade.copper)}
            TrialBar(x:trial)
            decision(now)
        }.padding(12).background(card,in:RoundedRectangle(cornerRadius:14))
    }
    private func decision(_ p:Proposal)->some View {
        HStack(spacing:8) {
            Button(tr("Odrzuć")) {h.decide(false);note = tr("Odrzucone. Film się nie zmienił.");turn(.small)}.buttonStyle(Key(height:40))
            Button(tr("Zastosuj")) {h.decide(true);note = tr("Zastosowane. Cofniesz to strzałką pod filmem.");turn(.small)}.buttonStyle(Key(main:true,height:40)).disabled(h.chosen==nil)
        }
    }

    // MARK: large, the whole talk
    private var whole:some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:12) {
                if c.lines.isEmpty {ForEach(ideas,id:\.self) {idea($0).frame(maxWidth:.infinity,alignment:.leading)}}
                if !h.asked {consent}
                ForEach(c.lines) {line($0)}
                if c.busy {doing}
                if let n = note {said(n)}
                if let o = h.memory.offer {OfferCard(o:o) {h.keep(o,$0)}}
                if h.proposal==nil,let o = h.noteOffer {NoteCard(o) {h.settle(o,$0)}.id(o.id)}
                if let p = h.proposal {full(p)}
            }.padding(.horizontal,12).padding(.vertical,8)
        }.defaultScrollAnchor(.bottom).scrollDismissesKeyboard(.interactively).frame(maxHeight:.infinity)
    }
    @ViewBuilder private func line(_ l:Chat.Line)->some View {
        switch l.who {
        case .user:Text(verbatim:l.text).padding(.horizontal,14).padding(.vertical,10).background(Shade.glow.opacity(max(0.85,veil)),in:RoundedRectangle(cornerRadius:16)).frame(maxWidth:.infinity,alignment:.trailing).padding(.leading,48)
        case .ai:said(l.text).textSelection(.enabled)
        case .work:Label(l.text,systemImage:"checkmark").font(.footnote).under(under)
        case .trouble:said(l.text,trouble:true)
        }
    }
    private func full(_ p:Proposal)->some View {
        let now = h.chosen ?? p
        return VStack(alignment:.leading,spacing:10) {
            Text(verbatim:p.title).font(.headline)
            if !p.reason.isEmpty {Text(verbatim:p.reason).font(.subheadline)}
            ForEach(Array(now.shown.prefix(12).enumerated()),id:\.offset) {Text(verbatim:"• "+$1).font(.footnote)}
            if now.shown.count>12 {Text(tr("oraz \(now.shown.count-12) innych")).font(.footnote).foregroundStyle(Shade.faint)}
            Text(abs(now.base.length-now.result.length)<0.001 ? tr("Długość bez zmian"):tr("Długość \(Say.exact(now.base.length)) → \(Say.exact(now.result.length))")).font(.footnote.monospacedDigit()).foregroundStyle(Shade.copper)
            if p.parts.count>1 {
                ForEach(p.parts,id:\.self) {x in Switch(name:x.title,hint:nil,on:h.wanted.contains(x)) {on in var w = h.wanted;if on {w.insert(x)} else {w.remove(x)};h.pick(w)}}
            }
            if let t = h.unfit {Text(t).font(.footnote).foregroundStyle(Shade.copper)}
            Button(tr("Zobacz na filmie")) {turn(.small)}.buttonStyle(Key(height:40)).disabled(h.chosen==nil || now.result.clips.isEmpty)
            decision(now)
        }.padding(14).background(card,in:RoundedRectangle(cornerRadius:14)).overlay(RoundedRectangle(cornerRadius:14).stroke(Shade.copper.opacity(0.6)))
    }

    // MARK: shared pieces
    private func said(_ t:String,trouble:Bool = false)->some View {
        Text(verbatim:t).foregroundStyle(trouble ? Shade.copper:Shade.ink).under(under).frame(maxWidth:.infinity,alignment:.leading)
    }
    private var doing:some View {HStack(spacing:10) {ProgressView().controlSize(.small);Text(c.doing).font(.footnote)}.under(under)}
    private func idea(_ t:String)->some View {
        Button {c.draft = trName(t);writing = true} label:{Text(trName(t)).font(.subheadline).frame(minHeight:44).padding(.horizontal,14).background(card,in:RoundedRectangle(cornerRadius:12))}.buttonStyle(.plain)
    }
    private var consent:some View {
        VStack(alignment:.leading,spacing:10) {
            Text(tr("Czy asystent może oglądać klatki z filmu?")).font(.headline)
            Text(tr("Pojedyncze obrazy trafią do firmy \(c.talker.maker). Bez zgody wysyłane są tylko pomiary, np. jasność i rytm. Zmienisz to w ustawieniach.")).font(.footnote).foregroundStyle(Shade.faint)
            HStack(spacing:8) {Button(tr("Nie")) {h.framesAllowed = false}.buttonStyle(Key(height:40));Button(tr("Tak")) {h.framesAllowed = true}.buttonStyle(Key(height:40))}
        }.padding(12).background(card,in:RoundedRectangle(cornerRadius:14))
    }
}
// A dark ground only under the words. It grows by itself as the sheet gets clearer.
private extension View {
    func under(_ dark:Double)->some View {padding(.horizontal,8).padding(.vertical,5).background(Shade.veil(dark),in:RoundedRectangle(cornerRadius:8))}
}
