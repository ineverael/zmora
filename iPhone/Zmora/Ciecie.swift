import SwiftUI
import AVFoundation

// A recording to be cut into single sounds. Times are seconds of the file.
struct Strand:Identifiable {
    let id = UUID()
    let path:String,title:String,from:Double,to:Double
    var speed = 1.0,own = true      // a recording from another app is not the user's own
    var layer:UUID?                 // where it lies on the timeline
}
@MainActor final class Cutter:ObservableObject {
    struct Piece:Identifiable,Equatable {let id = UUID();var from:Double,to:Double,name:String? = nil,on = true,saved = false}
    let reel:Strand
    @Published var pieces:[Piece] = []
    @Published var t:Double
    @Published var chosen:UUID?
    @Published private(set) var peaks:[Float]?
    @Published private(set) var running = false
    @Published private(set) var work:String?
    @Published var problem:String?
    @Published var sense = 0.5 {didSet {find()}}
    private let player:AVPlayer
    private var watch:Any?,stop = Double.infinity
    init(_ r:Strand) {
        reel = r;t = r.from;player = AVPlayer(url:URL(fileURLWithPath:r.path))
        watch = player.addPeriodicTimeObserver(forInterval:CMTime(value:1,timescale:40),queue:.main) {[weak self] x in MainActor.assumeIsolated {
            guard let self,self.running else {return}
            if x.seconds>=min(self.stop,self.reel.to)-0.01 {self.quiet();self.t = min(self.stop,self.reel.to)} else {self.t = max(self.reel.from,x.seconds)}
        }}
    }
    func load() async {
        guard peaks==nil else {return}
        do {peaks = try await Waves.shared.peaks(reel.path);find()} catch {peaks = [];problem = error.localizedDescription}
    }
    func find() {
        guard let peaks else {return}
        pieces = Pieces.search(peaks,Double(Waves.rate),reel.from,reel.to,sense).map{Piece(from:$0.0,to:$0.1)}
        chosen = pieces.first?.id
    }
    func name(_ p:Piece)->String {p.name ?? String(reel.title.prefix(32))+" \((pieces.firstIndex{$0.id==p.id} ?? 0)+1)"}
    var ready:[Piece] {pieces.filter{$0.on && !$0.saved}}
    // MARK: cutting by hand
    private var under:Int? {pieces.firstIndex{t>$0.from+0.03 && t<$0.to-0.03}}
    var canSplit:Bool {under != nil}
    func split() {
        guard let k = under else {return}
        quiet();var a = pieces[k];let b = Piece(from:t,to:a.to,on:a.on);a.to = t;a.saved = false;pieces[k] = a;pieces.insert(b,at:k+1);chosen = b.id
    }
    private var at:Int? {pieces.firstIndex{$0.id==chosen}}
    var canStart:Bool {at.map{k in t<pieces[k].to-0.05 && t>=(k==0 ? reel.from:pieces[k-1].to)-0.001 && abs(t-pieces[k].from)>0.001} ?? false}
    var canEnd:Bool {at.map{k in t>pieces[k].from+0.05 && t<=(k==pieces.count-1 ? reel.to:pieces[k+1].from)+0.001 && abs(t-pieces[k].to)>0.001} ?? false}
    func start() {if canStart,let k = at {pieces[k].from = t;pieces[k].saved = false}}
    func end() {if canEnd,let k = at {pieces[k].to = t;pieces[k].saved = false}}
    func join(_ p:Piece) {guard let k = pieces.firstIndex(of:p),k+1<pieces.count else {return};quiet();pieces[k].to = pieces[k+1].to;pieces[k].saved = false;pieces.remove(at:k+1);chosen = p.id}
    func change(_ p:Piece,_ f:(inout Piece)->Void) {if let k = pieces.firstIndex(where:{$0.id==p.id}) {f(&pieces[k])}}
    // MARK: listening
    func go(_ x:Double) {quiet();t = max(reel.from,min(reel.to,x))}
    func choose(_ p:Piece) {go(p.from);chosen = p.id}
    func play(_ p:Piece? = nil) {
        let was = running && (p==nil || chosen==p!.id);quiet();if was {return}
        if let p {chosen = p.id;t = p.from;stop = p.to} else {stop = .infinity;if t>=reel.to-0.05 {t = reel.from}}
        running = true;player.seek(to:time(t),toleranceBefore:.zero,toleranceAfter:.zero) {[weak self] _ in Task {@MainActor in if let self,self.running {self.player.play()}}}
    }
    func quiet() {running = false;player.pause()}
    func close() {quiet();if let watch {player.removeTimeObserver(watch)};watch = nil}
    // MARK: saving
    func save() async {
        quiet();let all = ready;guard !all.isEmpty,work==nil else {return}
        for (n,p) in all.enumerated() {
            work = tr("Zapisuję \(n+1) z \(all.count)")
            do {try await Tunes.keep(piece:reel.path,p.from,p.to,speed:reel.speed,name:name(p),own:reel.own)} catch {problem = error.localizedDescription;break}
            change(p) {$0.name = $0.name ?? name(p);$0.saved = true}
        }
        work = nil
    }
}
struct CutView:View {
    @StateObject private var c:Cutter
    let place:(([(Double,Double)])->Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var pps = 60.0
    @State private var grip:Double?
    @State private var pinch:Double?
    @State private var naming:Cutter.Piece?
    @State private var name = ""
    init(_ r:Strand,place:(([(Double,Double)])->Void)? = nil) {_c = StateObject(wrappedValue:Cutter(r));self.place = place}
    var body:some View {
        VStack(spacing:0) {
            HStack {Text(tr("Potnij na dźwięki")).font(.headline);Spacer();Sign("xmark","Zamknij") {dismiss()}}.padding(.leading,16).padding(.trailing,6).padding(.top,10)
            wave.frame(height:112).background(Shade.card)
            HStack(spacing:6) {
                Button {c.play()} label:{Image(systemName:c.running ? "pause.fill":"play.fill").font(.system(size:17)).frame(width:48,height:44).background(Shade.key,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(c.running ? tr("Zatrzymaj"):tr("Odtwórz"))
                tool("Podziel","scissors",c.canSplit) {c.split()}
                tool("Początek","arrow.right.to.line",c.canStart) {c.start()}
                tool("Koniec","arrow.left.to.line",c.canEnd) {c.end()}
            }.padding(.horizontal,16).padding(.top,10)
            Dial(name:"Czułość",value:c.sense,range:0...1,usual:0.5,text:percent) {c.sense = $0}.padding(.horizontal,16).padding(.vertical,4)
            if c.peaks==nil {ProgressView().frame(maxWidth:.infinity,maxHeight:.infinity)}
            else if c.pieces.isEmpty {Text(tr("Nie słychać tu żadnych dźwięków")).font(.subheadline).foregroundStyle(Shade.faint).frame(maxWidth:.infinity,maxHeight:.infinity)}
            else {
                ScrollViewReader {bar in
                    ScrollView {LazyVStack(spacing:6) {ForEach(c.pieces) {row($0).id($0.id)}}.padding(.horizontal,16).padding(.bottom,10)}
                        .onChange(of:c.chosen) {_,i in if let i {withAnimation {bar.scrollTo(i)}}}
                }
            }
            HStack(spacing:8) {
                if let place {Button(tr("Potnij na osi")) {let all = c.pieces.filter{$0.on}.map{($0.from,$0.to)};dismiss();place(all)}.buttonStyle(Key()).disabled(!c.pieces.contains{$0.on} || c.work != nil)}
                let n = c.ready.count
                Button(c.work ?? (n==0 && c.pieces.contains{$0.saved} ? tr("Zapisane"):tr("Zapisz \(n)"))) {Task {await c.save()}}.buttonStyle(Key(main:true)).disabled(n==0 || c.work != nil).accessibilityHint(tr("Do katalogu Moje dźwięki"))
            }.padding(.horizontal,16).padding(.vertical,8)
        }
        .foregroundStyle(Shade.ink).presentationDetents([.large]).presentationBackground(Shade.ground).interactiveDismissDisabled(c.work != nil)
        .task {await c.load()}.onDisappear {c.close()}
        .alert(tr("Nazwa dźwięku"),isPresented:Binding(get:{naming != nil},set:{if !$0 {naming = nil}})) {
            TextField(tr("Nazwa"),text:$name);Button(tr("Zapisz")) {if let p = naming,!name.trimmingCharacters(in:.whitespaces).isEmpty {c.change(p) {$0.name = name;$0.saved = false}}};Button(tr("Anuluj"),role:.cancel) {}
        }
        .problem($c.problem)
    }
    // The line stays in the middle and the sound moves under it, the same as on the timeline.
    private var wave:some View {
        GeometryReader {g in
            let mid = g.size.width/2
            let now = c.t,pps = pps,pieces = c.pieces,chosen = c.chosen,peaks = c.peaks,strand = c.reel
            Canvas {x,size in
                let a = now-mid/pps,b = now+mid/pps,h = size.height,rate = Double(Waves.rate)
                func at(_ s:Double)->Double {mid+(s-now)*pps}
                for p in pieces where p.to>a && p.from<b {
                    let r = CGRect(x:at(p.from)+0.5,y:6,width:max(2,(p.to-p.from)*pps-1),height:h-12),box = Path(roundedRect:r,cornerRadius:6)
                    x.fill(box,with:.color(p.on ? Shade.ember.opacity(0.45):Shade.key));x.stroke(box,with:.color(p.id==chosen ? Shade.gold:Shade.line),lineWidth:p.id==chosen ? 2:1)
                }
                if let peaks,!peaks.isEmpty {
                    let step = max(1,Int((2.5/pps*rate).rounded(.up))),first = max(0,Int(max(a,strand.from)*rate)/step*step),last = min(peaks.count,Int(min(b,strand.to)*rate)+1)
                    for k in stride(from:first,to:max(first,last),by:step) {
                        let v = Double(peaks[k..<min(peaks.count,k+step)].max() ?? 0),tall = max(2,v.squareRoot()*(h-28))
                        x.fill(Path(CGRect(x:at(Double(k)/rate),y:(h-tall)/2,width:max(1,Double(step)/rate*pps-1),height:tall)),with:.color(Shade.sound))
                    }
                }
                x.fill(Path(CGRect(x:mid-1,y:0,width:2,height:h)),with:.color(.white))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:4).onChanged {d in if grip==nil {grip = c.t};if pinch==nil {c.go(grip!-d.translation.width/pps)}}.onEnded {_ in grip = nil})
            .simultaneousGesture(MagnifyGesture().onChanged {v in if pinch==nil {pinch = self.pps};self.pps = max(4,min(600,pinch!*v.magnification))}.onEnded {_ in pinch = nil;grip = nil})
            .onTapGesture {p in let s = c.t+(p.x-mid)/pps;if let hit = c.pieces.first(where:{s>=$0.from && s<=$0.to}) {c.chosen = hit.id};c.go(s)}
            .overlay(alignment:.bottomTrailing) {Text(Say.exact(c.t-c.reel.from)).font(.caption.monospacedDigit()).padding(.horizontal,6).padding(.vertical,2).background(Shade.veil(0.6),in:Capsule()).padding(8).allowsHitTesting(false)}
            .accessibilityElement().accessibilityLabel(tr("Fala dźwięku")).accessibilityValue(Say.exact(c.t-c.reel.from)).accessibilityAdjustableAction {d in c.go(c.t+(d == .increment ? 0.1:-0.1))}
        }
    }
    private func tool(_ n:String,_ icon:String,_ on:Bool,_ act:@escaping ()->Void)->some View {
        Button(action:act) {HStack(spacing:5) {Image(systemName:icon).foregroundStyle(Shade.copper);Text(trName(n)).lineLimit(1).minimumScaleFactor(0.7)}.font(.subheadline.weight(.semibold)).padding(.horizontal,4).frame(maxWidth:.infinity,minHeight:44).background(Shade.card,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())}.buttonStyle(.plain).disabled(!on).opacity(on ? 1:0.4)
    }
    private func row(_ p:Cutter.Piece)->some View {
        let on = p.id==c.chosen,plays = on && c.running
        return HStack(spacing:0) {
            Button {c.play(p)} label:{Image(systemName:plays ? "pause.fill":"play.fill").font(.system(size:16)).foregroundStyle(Shade.sound).frame(width:48,height:50).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(plays ? tr("Zatrzymaj"):tr("Posłuchaj: \(c.name(p))"))
            Button {c.choose(p)} label:{
                HStack {Text(c.name(p)).font(.body.weight(.medium)).lineLimit(1);if p.saved {Image(systemName:"checkmark").font(.footnote.bold()).foregroundStyle(Shade.copper).accessibilityLabel(tr("Zapisany"))};Spacer(minLength:4);Text(Say.number(p.to-p.from,1)+" s").font(.footnote.monospacedDigit()).foregroundStyle(Shade.faint)}
                    .frame(maxWidth:.infinity,minHeight:50).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
            Menu {
                Button {name = c.name(p);naming = p} label:{Label(tr("Zmień nazwę"),systemImage:"pencil")}
                if c.pieces.last?.id != p.id {Button {c.join(p)} label:{Label(tr("Połącz z następnym"),systemImage:"arrow.right.and.line.vertical.and.arrow.left")}}
            } label:{Image(systemName:"ellipsis").font(.system(size:17)).foregroundStyle(Shade.ink).frame(width:44,height:50).contentShape(Rectangle())}.accessibilityLabel(tr("Opcje: \(c.name(p))"))
            Button {c.change(p) {$0.on.toggle()}} label:{Image(systemName:p.on ? "checkmark.circle.fill":"circle").font(.system(size:20)).foregroundStyle(p.on ? Shade.copper:Shade.faint).frame(width:46,height:50).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(p.on ? tr("Wybrany"):tr("Pominięty"))
        }.background(Shade.card,in:RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(on ? Shade.gold:.clear,lineWidth:1.5)).opacity(p.on ? 1:0.55)
    }
}
extension Montage {
    // The sound of a shot gets a place of its own on the timeline and the shot goes silent.
    func detach() {
        guard let i = pick else {return}
        let shot = project.clips[i]
        Task {
            guard (try? await MediaCache.shared.get(shot.path))?.audio != nil else {problem = tr("To nagranie nie ma dźwięku.");return}
            var id:UUID?;change {p in guard let k = p.clips.firstIndex(where:{$0.id==shot.id}) else {return};id = try p.detachSound(k)}
            if let id {choose(id);tell(tr("Dźwięk leży pod ujęciem"))}
        }
    }
    private func reel(_ l:Layer)->Strand {
        let c = l.clip;return Strand(path:c.path,title:Bank.at(c.path)?.name ?? Picked.title(c.path),from:c.start,to:c.end,speed:c.constant ? c.speed:1,own:!Picked.recorded(c.path),layer:l.id)
    }
    func chop() {if let k = song {pause();reel = reel(project.layers[k])}}
    // The whole piece as it lies on the timeline.
    func keepSound() {
        guard let k = song else {return};let r = reel(project.layers[k]);pause()
        Task {do {try await Tunes.keep(piece:r.path,r.from,r.to,speed:r.speed,name:r.title,own:r.own);tell(tr("Zapisane w „Moje dźwięki”"))} catch {problem = error.localizedDescription}}
    }
    // Parts come in seconds of the file.
    func chop(_ id:UUID,_ parts:[(Double,Double)]) {
        change {p in
            guard let l = p.layers.first(where:{$0.id==id}) else {return}
            let c = l.clip;try p.chop(id,parts.map{a,b in (a<=c.start+0.001 ? 0:c.moment(of:a),b>=c.end-0.001 ? c.length:c.moment(of:b))})
        }
        choose(nil);tell(tr("Na osi: ")+Say.count(parts.count,"kawałek","kawałki","kawałków"))
    }
    func addNoise(_ t:Tunes.Tune) async {
        do {
            let u = try await Tunes.lend(t),c = try await Movie.probeSound(u);var id:UUID?
            change {p in id = try p.addOwn(c,at:head.t,guide:Picked.recorded(c.path))}
            if let id {chosen = id;panel = .music}
        } catch {problem = error.localizedDescription}
    }
    func tell(_ s:String) {note = s;Task {try? await Task.sleep(for:.seconds(2.5));if note==s {note = nil}}}
}
