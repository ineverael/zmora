import SwiftUI
import AVFoundation
import Combine

// The library: films are looked through and cut before they go to the timeline.
extension Project {
    struct Part:Equatable {let path:String,start:Double,end:Double;var length:Double {end-start}}
    // An older state of the film with the library as it is now.
    func shelved(_ was:Project)->Project {
        var n = was,all = library;let have = Set(all.map{$0.path}),need = was.used
        all += was.library.filter{need.contains($0.path) && !have.contains($0.path)}
        n.sources = all;n.version = max(2,n.version);n.picks = picks;n.next = next;return n
    }
    func parts(_ film:Clip)->[Pick] {picks.filter{$0.film==film.id}.sorted{$0.start<$1.start}}
    func part(_ p:Pick)->Part? {library.first{$0.id==p.film}.map{Part(path:$0.path,start:max($0.start,p.start),end:min($0.end,p.end))}}
    // Where a recording is already used, on the timeline or in a split screen.
    func used(_ path:String)->[ClosedRange<Double>] {(clips+layers.filter{$0.kind == .video}.map{$0.clip}).filter{c in c.path==path || c.show?.photos.contains{$0.path==path} == true}.map{$0.start...max($0.start,$0.end)}}
    // A photo is as long as you like, so it comes for a few seconds.
    func whole(_ f:Clip)->Part {let r = Still.range(f);return Part(path:f.path,start:r.0,end:r.1)}
    func laid(_ x:Part)->Bool {used(x.path).contains{min($0.upperBound,x.end)-max($0.lowerBound,x.start)>x.length/2}}
    // Chosen parts not yet on the timeline. The assistant's order is the order of the film.
    var chosenByAI:[Part] {picks.filter{$0.ai}.compactMap(part).filter{!laid($0)}}
    var ready:[Part] {
        let order = Dictionary(uniqueKeysWithValues:library.enumerated().map{($1.id,$0)})
        let list = picks.contains{$0.ai} ? picks:picks.sorted{(order[$0.film] ?? 0,$0.start)<(order[$1.film] ?? 0,$1.start)}
        return list.compactMap(part).filter{!laid($0)}
    }
    // Everything not yet on the timeline: parts of the films that were cut, and the other films whole.
    var everything:[Part] {
        library.flatMap{f in let p = parts(f);return p.isEmpty ? (used(f.path).isEmpty ? [whole(f)]:[]):p.compactMap(part).filter{!laid($0)}}
    }
}
// Plays one recording straight from its file.
@MainActor final class Viewer:ObservableObject {
    let player = AVPlayer()
    @Published private(set) var t = 0.0
    @Published private(set) var playing = false
    private var watch:Any?,limit = 0.0,goal:(Double,Bool)?,seeking = false,path = ""
    init() {
        player.actionAtItemEnd = .pause
        watch = player.addPeriodicTimeObserver(forInterval:time(1/30),queue:.main) {[weak self] n in MainActor.assumeIsolated {self?.beat(n.seconds)}}
    }
    func show(_ c:Clip?) {
        guard c?.path != path else {return}
        pause();goal = nil;path = c?.path ?? "";t = c.map{Still.range($0).0} ?? 0
        player.replaceCurrentItem(with:c.map{AVPlayerItem(url:URL(fileURLWithPath:$0.path))});if c != nil {seek(t,exact:true)}
    }
    private func beat(_ n:Double) {
        guard playing,n.isFinite else {return}
        t = min(limit,n)
        if n>=limit-0.02 {pause();seek(limit-0.04,exact:true)} else if player.timeControlStatus == .paused {playing = false}
    }
    func seek(_ to:Double,exact:Bool) {
        t = max(0,to);goal = (t,exact);guard !seeking else {return}
        seeking = true
        Task {
            while let (x,e) = goal {goal = nil;let s = e ? CMTime.zero:time(0.08);await player.seek(to:time(x),toleranceBefore:s,toleranceAfter:s)}
            seeking = false
        }
    }
    func play(_ from:Double,_ to:Double) {
        if t<from-0.02 || t>=to-0.1 {t = from}
        limit = to;playing = true;let x = t
        Task {await player.seek(to:time(x),toleranceBefore:.zero,toleranceAfter:.zero);if playing {player.play()}}
    }
    func pause() {player.pause();playing = false}
    func close() {pause();if let watch {player.removeTimeObserver(watch)};watch = nil;player.replaceCurrentItem(with:nil)}
}
private struct Screen:UIViewRepresentable {
    final class Face:UIView {override class var layerClass:AnyClass {AVPlayerLayer.self}}
    let player:AVPlayer
    func makeUIView(context:Context)->Face {let v = Face();(v.layer as! AVPlayerLayer).player = player;v.isUserInteractionEnabled = false;return v}
    func updateUIView(_ v:Face,context:Context) {}
}

struct LibraryView:View {
    @ObservedObject var m:Montage
    let add:()->Void,preset:()->Void,leave:()->Void
    @StateObject private var v = Viewer()
    @StateObject private var scout:Scout
    @State private var film:UUID?
    @State private var part:UUID?
    @State private var asking = false
    @State private var dropping = false
    @State private var said:String?
    @State private var hush:Task<Void,Never>?
    @Environment(\.scenePhase) private var phase
    init(m:Montage,add:@escaping ()->Void,preset:@escaping ()->Void,leave:@escaping ()->Void) {self.m = m;self.add = add;self.preset = preset;self.leave = leave;_scout = StateObject(wrappedValue:Scout(m))}
    private var all:[Clip] {m.project.library}
    private var now:Clip? {all.first{$0.id==film} ?? all.first}
    private var piece:Pick? {m.project.picks.first{$0.id==part && $0.film==now?.id}}
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:0) {
                Sign("chevron.left","Wróć do projektów",leave)
                Sign("plus","Dodaj filmy i zdjęcia") {v.pause();add()}.disabled(m.loading != nil)
                Text(tr("Biblioteka")).font(.headline).frame(maxWidth:.infinity).accessibilityAddTraits(.isHeader)
                Button {go()} label:{Text(tr("Montaż",en:"Edit")+(m.project.clips.isEmpty ? "":" \(m.project.clips.count)")).monospacedDigit()}.buttonStyle(Key(main:true,height:32)).frame(width:104).disabled(m.project.clips.isEmpty || m.loading != nil).accessibilityLabel(tr("Przejdź do montażu"))
            }.padding(.leading,4).padding(.trailing,12).frame(height:52)
            if let c = now {looking(c)} else {
                VStack(spacing:16) {
                    if m.loading==nil {
                        Image(systemName:"film.stack").font(.system(size:38)).foregroundStyle(Shade.copper).accessibilityHidden(true)
                        Text(tr("Dodaj filmy albo zdjęcia")).font(.headline)
                        Button(tr("Wybierz ze Zdjęć"),action:add).buttonStyle(Key(main:true)).frame(width:220)
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
        .overlay {if let l = m.loading {Fetching(m:m,l:l)}}
        .sheet(isPresented:$asking) {ScoutView(m:m,s:scout,h:m.helper) {scout.reset();asking = false;put(m.project.chosenByAI,then:true)}.presentationDetents([.medium,.large]).presentationBackground(Shade.ground)}
        .ask(now?.still==true ? "Usunąć zdjęcie z biblioteki?":"Usunąć film z biblioteki?",note:"Oryginał w Zdjęciach zostaje.",on:$dropping) {
            [Answer(name:now?.still==true ? "Usuń zdjęcie":"Usuń film") {if let c = now {v.pause();part = nil;film = nil;m.stock {p in p.sources?.removeAll{$0.id==c.id};p.picks.removeAll{$0.film==c.id}}}}]
        }
        .onAppear {v.show(now)}
        .onDisappear {v.close()}
        .onChange(of:now?.id) {part = nil;v.show(now)}
        .onChange(of:m.came) {_,p in if let p,let c = all.first(where:{$0.path==p}) {film = c.id;m.came = nil}}
        .onChange(of:phase) {_,p in if p != .active {v.pause()}}
    }
    private func looking(_ c:Clip)->some View {
        let parts = m.project.parts(c),used = m.project.used(c.path),some = m.project.whole(c),from = piece?.start ?? some.start,to = piece?.end ?? some.end
        return VStack(spacing:0) {
            ZStack {
                Screen(player:v.player)
                if !v.playing,!c.still {Image(systemName:"play.fill").font(.system(size:18)).foregroundStyle(Shade.ink).frame(width:46,height:46).background(Shade.veil(0.5),in:Circle())}
            }.frame(maxWidth:.infinity,maxHeight:.infinity).background {Around()}.contentShape(Rectangle()).onTapGesture {if c.still {return};v.playing ? v.pause():v.play(from,to)}
            .accessibilityElement().accessibilityLabel(v.playing ? tr("Zatrzymaj"):tr("Odtwórz")).accessibilityAddTraits(.isButton).accessibilityAction {v.playing ? v.pause():v.play(from,to)}
            .overlay(alignment:.bottom) {if let said {Text(said).font(.subheadline).padding(.horizontal,14).padding(.vertical,9).background(Shade.veil(0.75),in:Capsule()).padding(.bottom,12).transition(.opacity)}}
            if !c.still {
            HStack {
                Text(Say.exact(v.t-c.start)).foregroundStyle(Shade.copper)+Text(" / "+Say.exact(c.length)).foregroundStyle(Shade.faint)
                Spacer()
                Text(seconds(to-from)).foregroundStyle(piece==nil ? Shade.faint:Shade.gold)
            }.font(.footnote.monospacedDigit()).padding(.horizontal,16).padding(.top,8).padding(.bottom,4)
            FilmStrip(c:c,v:v,piece:piece,others:parts.filter{$0.id != part},used:used) {a,b in trim(c,a,b)}.id(c.id).padding(.horizontal,16)
            ScrollView(.horizontal) {
                HStack(spacing:6) {
                    chip("Całość",on:piece==nil,done:false) {part = nil}
                    ForEach(Array(parts.enumerated()),id:\.element.id) {n,p in chip("\(n+1) • "+seconds(p.length),on:p.id==part,done:m.project.part(p).map(m.project.laid) ?? false,ai:p.ai) {v.pause();part = p.id;v.seek(p.start,exact:true)}}
                    Button {fresh(c)} label:{Label(tr("Kawałek"),systemImage:"plus").font(.subheadline).padding(.horizontal,12).frame(minHeight:36).foregroundStyle(Shade.copper).frame(minHeight:44).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(tr("Nowy kawałek"))
                }.padding(.horizontal,16)
            }.scrollIndicators(.hidden).padding(.top,4)
            }
            HStack(spacing:8) {
                if !c.still {
                Button {let t = v.t;trim(c,min(t,to-0.3),to)} label:{Image(systemName:"arrow.right.to.line")}.buttonStyle(Key(height:42)).frame(width:56).disabled(v.t<=from+0.05 || v.t>to-0.3).accessibilityLabel(tr("Początek tutaj"))
                Button {let t = v.t;trim(c,from,max(t,from+0.3))} label:{Image(systemName:"arrow.left.to.line")}.buttonStyle(Key(height:42)).frame(width:56).disabled(v.t>=to-0.05 || v.t<from+0.3).accessibilityLabel(tr("Koniec tutaj"))
                }
                Button {if let p = piece {part = nil;m.stock {$0.picks.removeAll{$0.id==p.id}}} else {dropping = true}} label:{Image(systemName:"trash")}.buttonStyle(Key(height:42)).frame(width:56).disabled(piece==nil && !used.isEmpty).accessibilityLabel(piece==nil ? tr("Usuń z biblioteki"):tr("Usuń kawałek"))
                Button(tr("Dodaj na oś")) {v.pause();put([Project.Part(path:c.path,start:from,end:to)],then:false)}.buttonStyle(Key(height:42))
            }.padding(.horizontal,16).padding(.top,c.still ? 10:2).padding(.bottom,10)
            Rectangle().fill(Shade.line).frame(height:1)
            ScrollView {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:78),spacing:6)],spacing:6) {ForEach(all) {cell($0,on:$0.id==c.id)}}.padding(.horizontal,16).padding(.vertical,8)
            }.frame(height:all.count>4 ? 178:98).scrollBounceBehavior(.basedOnSize)
            Rectangle().fill(Shade.line).frame(height:1)
            bottom
        }
    }
    private var bottom:some View {
        let some = m.project.ready,every = m.project.everything
        return HStack(spacing:8) {
            Button {v.pause();asking = true} label:{HStack(spacing:6) {if scout.busy {ProgressView().controlSize(.small)} else {Image(systemName:"sparkles")};Text(tr("AI"))}.foregroundStyle(Shade.copper)}.buttonStyle(Key(height:46)).frame(width:70).accessibilityLabel(tr("Wybierz najlepsze momenty z AI"))
            Button {v.pause();preset()} label:{HStack(spacing:6) {Image(systemName:"movieclapper").foregroundStyle(Shade.copper);Text(tr("Preset"))}}.buttonStyle(Key(height:46)).frame(width:112)
            if !some.isEmpty {Button(tr("Kawałki (\(some.count))")) {put(some,then:true)}.buttonStyle(Key(main:true,height:46)).accessibilityLabel(tr("Dodaj wszystkie kawałki na oś"))}
            if some.isEmpty || every.count>some.count {Button((some.isEmpty ? tr("Dodaj wszystko"):tr("Całość (\(every.count))"))) {put(every,then:true)}.buttonStyle(Key(main:some.isEmpty,height:46)).disabled(every.isEmpty)}
        }.lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal,16).padding(.vertical,8).disabled(m.loading != nil)
    }
    private func chip(_ t:String,on:Bool,done:Bool,ai:Bool = false,_ act:@escaping ()->Void)->some View {
        Button(action:act) {
            HStack(spacing:5) {if ai {Image(systemName:"sparkles").font(.caption2).foregroundStyle(Shade.copper)};Text(trName(t)).font(.subheadline.monospacedDigit());if done {Image(systemName:"checkmark").font(.caption2.bold()).foregroundStyle(Shade.copper)}}
                .padding(.horizontal,12).frame(minHeight:34).background(on ? Shade.glow:Shade.card,in:RoundedRectangle(cornerRadius:10)).overlay(RoundedRectangle(cornerRadius:10).stroke(on ? Shade.copper:.clear,lineWidth:1.5)).frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[]).accessibilityValue(done ? tr("już na osi"):"")
    }
    private func cell(_ c:Clip,on:Bool)->some View {
        let n = m.project.parts(c).count,done = !m.project.used(c.path).isEmpty
        return Button {film = c.id} label:{
            Peek(path:c.path,at:Still.range(c).0+min(0.5,c.span/2)).frame(height:78).clipShape(RoundedRectangle(cornerRadius:10))
                .overlay(alignment:.bottomTrailing) {(c.still ? Text(Image(systemName:"photo")):Text(Say.short(c.length))).font(.caption2.monospacedDigit().weight(.semibold)).foregroundStyle(Shade.ink).padding(.horizontal,5).padding(.vertical,2).background(Shade.veil(0.6),in:RoundedRectangle(cornerRadius:5)).padding(4)}
                .overlay(alignment:.topTrailing) {if done {Image(systemName:"checkmark.circle.fill").font(.system(size:17)).symbolRenderingMode(.palette).foregroundStyle(Shade.on,Shade.fire).padding(4)}}
                .overlay(alignment:.topLeading) {if n>0 {Label("\(n)",systemImage:"scissors").labelStyle(.titleAndIcon).font(.caption2.weight(.semibold)).foregroundStyle(Shade.gold).padding(.horizontal,5).padding(.vertical,2).background(Shade.veil(0.6),in:RoundedRectangle(cornerRadius:5)).padding(4)}}
                .overlay(RoundedRectangle(cornerRadius:10).stroke(on ? Shade.copper:.clear,lineWidth:2.5))
        }.buttonStyle(.plain).accessibilityLabel(Picked.title(c.path)+", "+(c.still ? tr("zdjęcie"):Say.short(c.length))).accessibilityValue([done ? tr("na osi"):nil,n>0 ? Say.count(n,"kawałek","kawałki","kawałków"):nil].compactMap{$0}.joined(separator:", ")).accessibilityAddTraits(on ? .isSelected:[])
    }
    // The first change of the edges makes a part, later ones move it.
    private func trim(_ c:Clip,_ a:Double,_ b:Double) {
        let a = max(c.start,a),b = min(c.end,b);guard b-a>=0.25 else {return}
        if let p = piece {m.stock {x in if let i = x.picks.firstIndex(where:{$0.id==p.id}) {x.picks[i].start = a;x.picks[i].end = b}}}
        else if a>c.start+0.01 || b<c.end-0.01 {let n = Pick(film:c.id,start:a,end:b);m.stock {$0.picks.append(n)};part = n.id}
    }
    private func fresh(_ c:Clip) {
        v.pause()
        // It starts at the line, or after the part that begins there.
        let old = m.project.parts(c);var a = v.t
        if let x = old.last(where:{abs(a-$0.start)<0.1}) {a = x.end}
        a = max(c.start,min(a,c.end-min(1,c.length)));let n = Pick(film:c.id,start:a,end:min(c.end,a+3))
        m.stock {$0.picks.append(n)};part = n.id;v.seek(a,exact:true)
    }
    private func put(_ all:[Project.Part],then away:Bool) {
        guard !all.isEmpty else {return}
        m.lay(all)
        if away {go();return}
        withAnimation {said = tr("Dodane na koniec osi")};hush?.cancel();hush = Task {try? await Task.sleep(for:.seconds(1.6));if !Task.isCancelled {withAnimation {said = nil}}}
    }
    private func go() {v.pause();m.browsing = false}
}
// The whole recording as a strip, with the edges of one part.
private struct FilmStrip:View {
    let c:Clip
    @ObservedObject var v:Viewer
    let piece:Pick?,others:[Pick],used:[ClosedRange<Double>],done:(Double,Double)->Void
    private enum Grip {case start,end,line}
    @State private var grip:Grip?
    @State private var held:(a:Double,b:Double)?
    @State private var shots:[UIImage] = []
    private static let edge = 14.0,tall = 54.0
    var body:some View {
        GeometryReader {g in
            let w = g.size.width-2*Self.edge,a = held?.a ?? piece?.start ?? c.start,b = held?.b ?? piece?.end ?? c.end
            let x = {(t:Double) in Self.edge+w*max(0,min(1,(t-c.start)/max(0.01,c.length)))}
            ZStack(alignment:.topLeading) {
                HStack(spacing:0) {ForEach(0..<max(1,shots.count),id:\.self) {i in Shade.key.overlay {if shots.indices.contains(i) {Image(uiImage:shots[i]).resizable().scaledToFill()}}.clipped()}}.accessibilityHidden(true)
                    .frame(width:w,height:Self.tall).clipShape(RoundedRectangle(cornerRadius:6)).offset(x:Self.edge)
                ForEach(others) {p in Rectangle().fill(Shade.gold.opacity(0.35)).frame(width:max(2,x(p.end)-x(p.start)),height:Self.tall).offset(x:x(p.start))}
                Color.black.opacity(0.6).frame(width:max(0,x(a)-Self.edge),height:Self.tall).offset(x:Self.edge)
                Color.black.opacity(0.6).frame(width:max(0,Self.edge+w-x(b)),height:Self.tall).offset(x:x(b))
                ForEach(Array(used.enumerated()),id:\.offset) {_,u in Capsule().fill(Shade.copper).frame(width:max(3,x(u.upperBound)-x(u.lowerBound)),height:4).offset(x:x(u.lowerBound),y:Self.tall+3)}
                Rectangle().stroke(Shade.copper,lineWidth:2).frame(width:max(0,x(b)-x(a)),height:Self.tall-2).offset(x:x(a),y:1)
                handle(true).offset(x:x(a)-Self.edge).accessibilityLabel(tr("Początek kawałka")).accessibilityValue(Say.exact(a-c.start)).accessibilityAdjustableAction {k in done(max(c.start,min(b-0.3,a+(k == .increment ? 0.5:-0.5))),b)}
                handle(false).offset(x:x(b)).accessibilityLabel(tr("Koniec kawałka")).accessibilityValue(Say.exact(b-c.start)).accessibilityAdjustableAction {k in done(a,min(c.end,max(a+0.3,b+(k == .increment ? 0.5:-0.5))))}
                Capsule().fill(Shade.head).frame(width:3,height:Self.tall+6).offset(x:x(v.t)-1.5,y:-3).allowsHitTesting(false)
            // Moved children do not widen the view, so without this the right edge could not be touched.
            }.frame(width:g.size.width,height:g.size.height,alignment:.topLeading).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged {d in
                let t = c.start+c.length*(d.location.x-Self.edge)/max(1,w)
                if grip==nil {
                    v.pause();let s = d.startLocation.x,l = x(a)-Self.edge/2-s,r = s-x(b)-Self.edge/2
                    // The nearer edge, when the finger is close to one of them.
                    grip = min(abs(l),abs(r))>20 ? .line:abs(l)<abs(r) ? .start:.end
                }
                switch grip! {
                case .line:v.seek(max(c.start,min(c.end-0.04,t)),exact:false)
                case .start:let n = max(c.start,min(b-0.3,t+Self.edge/2*c.length/max(1,w)));held = (n,b);v.seek(n,exact:false)
                case .end:let n = min(c.end,max(a+0.3,t-Self.edge/2*c.length/max(1,w)));held = (a,n);v.seek(n-0.04,exact:false)
                }
            }.onEnded {_ in
                if let h = held {done(h.a,h.b)};v.seek(v.t,exact:true);held = nil;grip = nil
            })
        }.frame(height:Self.tall+8)
        .task {
            let g = AVAssetImageGenerator(asset:AVURLAsset(url:URL(fileURLWithPath:c.path)));g.appliesPreferredTrackTransform = true;g.maximumSize = CGSize(width:160,height:160)
            var got:[UIImage] = []
            for i in 0..<9 {
                guard !Task.isCancelled else {return}
                if let k = try? await g.image(at:time(c.start+c.length*(Double(i)+0.5)/9)).image {got.append(UIImage(cgImage:k))}
            }
            shots = got
        }
    }
    private func handle(_ left:Bool)->some View {
        UnevenRoundedRectangle(topLeadingRadius:left ? 7:0,bottomLeadingRadius:left ? 7:0,bottomTrailingRadius:left ? 0:7,topTrailingRadius:left ? 0:7).fill(Shade.copper).overlay {Capsule().fill(.black.opacity(0.7)).frame(width:3,height:20)}.frame(width:Self.edge,height:Self.tall).accessibilityElement()
    }
}

// MARK: the assistant looks for the best moments
// It sees only the library, with an empty timeline, and what it proposes becomes parts of films. The film itself stays as it is.
@MainActor final class Scout:ObservableObject,AssistantHost {
    private weak var m:Montage?
    private var chat:Chat?,watch:Set<AnyCancellable> = [],spare = UIBackgroundTaskIdentifier.invalid
    @Published private(set) var busy = false
    @Published private(set) var doing = ""
    @Published private(set) var problem:String?
    @Published private(set) var found:(title:String,reason:String,count:Int,length:Double)?
    init(_ m:Montage) {self.m = m}
    private var table:Project? {
        guard let p = m?.project else {return nil}
        var n = Project();n.sources = p.library;n.format = p.format;n.fps = p.fps;n.version = 2;return n
    }
    func reach() throws->Reach {
        guard let p = table else {throw Failure.message(tr("Zmora się zamyka."))}
        return Reach(p,nil,shared:Set(p.library.map{$0.path}).subtracting(p.missing))
    }
    var framesAllowed:Bool {m?.helper.framesAllowed ?? false}
    var filtersOnCPU:Bool {false}
    var proposalState:(id:UUID,state:Proposal.State)? {nil}
    var habits:Habits? {m?.helper.memory}
    func log(_ text:String) {}
    func receive(_ p:Proposal) throws {
        guard let m,p.base==table else {throw Failure.message(tr("Biblioteka się zmieniła. Odczytaj ją ponownie."))}
        let films = Dictionary(m.project.library.map{($0.path,$0.id)},uniquingKeysWith:{a,_ in a})
        let all = p.result.clips.compactMap{c in films[c.path].map{Pick(film:$0,start:c.start,end:c.end,ai:true)}}
        guard !all.isEmpty else {throw Failure.message(tr("Propozycja ma zawierać zmiany typu dodaj."))}
        // A new choice takes the place of the old one. Parts cut by hand stay.
        m.stock {x in x.picks.removeAll{$0.ai};x.picks += all}
        found = (p.title,p.reason,all.count,all.reduce(0){$0+$1.length})
        // Nothing more is needed, so no further answer is paid for.
        chat?.stop()
    }
    func start(_ wish:String,_ long:Double?) {
        guard !busy,let m else {return}
        problem = nil;found = nil;watch = []
        let c = Helper.talker();chat = c;c.host = self;c.look()
        let used = m.project.library.enumerated().compactMap{n,f->String? in let u = m.project.used(f.path);return u.isEmpty ? nil:"F\(n+1): "+u.map{String(format:"%.1f–%.1f s",$0.lowerBound,$0.upperBound)}.joined(separator:", ")}
        var ask = ["Przejrzyj bibliotekę i wybierz najlepsze momenty do filmu. Zacznij od odczytaj_biblioteke, potem zmierz_filmy, a jeśli klatki są dozwolone, obejrzyj najlepsze miejsca przez pokaz_klatki_filmu."]
        ask.append("Potem bez pytania wywołaj zaproponuj_zmiany tylko ze zmianami typu dodaj, z polami film, od i do, w kolejności, w jakiej mają iść w filmie. Z jednego nagrania możesz wziąć kilka kawałków. Pomiń miejsca nieostre, roztrzęsione, nudne i powtórzenia. Oś jest celowo pusta.")
        if let long {ask.append("Wszystkie kawałki razem mają trwać około \(Int(long)) s.")} else {ask.append("Długość dobierz sam.")}
        if !used.isEmpty {ask.append("Te miejsca są już w filmie, więc ich nie bierz: "+used.joined(separator:"; ")+".")}
        if !wish.isEmpty {ask.append("Użytkownikowi zależy na tym: „"+wish+"”.")}
        ask.append("W uzasadnieniu napisz "+(Language.now == .polish ? "po polsku":"po angielsku")+" jedno lub dwa krótkie zdania, co wybrałeś i dlaczego.")
        c.draft = ask.joined(separator:" ")
        c.$doing.sink {[weak self] in self?.doing = $0}.store(in:&watch)
        c.send()
        guard c.busy else {problem = tr("Nie udało się zapytać AI. Sprawdź klucz.");return}
        run(true)
        c.$busy.dropFirst().filter{!$0}.sink {[weak self,weak c] _ in
            guard let self,let c else {return}
            if found==nil {problem = c.lines.last{$0.who == .trouble || $0.who == .ai}?.text ?? tr("AI nie wybrało żadnych kawałków.")}
            run(false)
        }.store(in:&watch)
    }
    func stop() {chat?.stop()}
    func reset() {found = nil;problem = nil}
    private func run(_ on:Bool) {
        busy = on;Awake.keep("wybor",on)
        if on,spare == .invalid {spare = UIApplication.shared.beginBackgroundTask(withName:"Wybór") {[weak self] in MainActor.assumeIsolated {self?.rest()}}} else if !on {rest()}
    }
    private func rest() {if spare != .invalid {UIApplication.shared.endBackgroundTask(spare);spare = .invalid}}
}
private struct ScoutView:View {
    let m:Montage
    @ObservedObject var s:Scout
    @ObservedObject var h:Helper
    @ObservedObject private var c:Chat
    let lay:()->Void
    @State private var wish = ""
    @State private var long = 0.0
    @Environment(\.dismiss) private var dismiss
    init(m:Montage,s:Scout,h:Helper,lay:@escaping ()->Void) {self.m = m;self.s = s;self.h = h;c = h.chat;self.lay = lay}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                HStack {Text(tr("Najlepsze momenty")).font(.headline);Spacer();Button(tr("Zamknij")) {dismiss()}.fontWeight(.semibold).foregroundStyle(Shade.copper).frame(minHeight:44)}
                if !c.hasKey {KeyForm(c:c)}
                else if !h.asked {
                    Text(tr("Czy AI może oglądać klatki z filmów?")).font(.headline)
                    Text(tr("Pojedyncze obrazy trafią do firmy \(c.talker.maker). Bez zgody AI wybiera tylko z pomiarów: ostrości, drgań, ruchu i dźwięku.")).font(.subheadline).foregroundStyle(Shade.faint)
                    HStack(spacing:8) {Button(tr("Nie")) {h.framesAllowed = false}.buttonStyle(Key(height:46));Button(tr("Tak")) {h.framesAllowed = true}.buttonStyle(Key(height:46))}
                } else if s.busy {
                    HStack(spacing:12) {ProgressView();Text(s.doing.isEmpty ? tr("Myślę"):s.doing)}.frame(maxWidth:.infinity,minHeight:90)
                    Button(tr("Zatrzymaj")) {s.stop()}.buttonStyle(Key(height:46))
                } else if let f = s.found {
                    Text(Say.count(f.count,"kawałek","kawałki","kawałków")+tr(", razem ")+seconds(f.length)).font(.title3.bold())
                    if !f.reason.isEmpty {Text(verbatim:f.reason).font(.subheadline)}
                    HStack(spacing:8) {Button(tr("Obejrzyj")) {s.reset();dismiss()}.buttonStyle(Key(height:46));Button(tr("Dodaj na oś"),action:lay).buttonStyle(Key(main:true,height:46)).disabled(m.project.chosenByAI.isEmpty)}
                    Button(tr("Wybierz jeszcze raz")) {s.reset()}.foregroundStyle(Shade.copper).frame(maxWidth:.infinity,minHeight:44)
                } else {
                    if let t = s.problem {Text(verbatim:t).font(.subheadline).foregroundStyle(Shade.copper)}
                    Choice(all:[(0.0,"Dowolnie"),(15,"15 s"),(30,"30 s"),(60,"60 s")],now:long) {long = $0}
                    TextField("",text:$wish,prompt:Text(tr("Na czym Ci zależy? Np. same skoki")).foregroundStyle(Shade.faint),axis:.vertical).lineLimit(1...3).padding(14).background(Shade.card,in:RoundedRectangle(cornerRadius:12))
                    Button(tr("Wybierz")) {UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil);s.start(wish.trimmingCharacters(in:.whitespacesAndNewlines),long>0 ? long:nil)}.buttonStyle(Key(main:true))
                }
            }.padding(16)
        }.scrollDismissesKeyboard(.interactively).foregroundStyle(Shade.ink)
    }
}
