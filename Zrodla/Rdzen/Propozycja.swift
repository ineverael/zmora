import Foundation
import CryptoKit

// What the assistant may see and touch: items of the montage cut to the chosen range. No paths, names or cut-out parts.
struct Reach {
    struct Item {
        let label:String          // "2" clip, "P1" overlay, "D1" separate sound
        let id:UUID               // clip id
        let clip:Clip             // the visible part's owner, as used in the montage
        let start:Double          // place on the timeline
        let from:Double           // allowed part, in the item's own timeline seconds
        let to:Double
        let kind:Kind
        var whole:Bool {from<0.0005 && to>clip.length-0.0005}
    }
    enum Kind:String {case ujecie,przebitka,dzwiek}
    // Library films the user marked for the assistant. No names or paths leave this place.
    struct Film {let label:String;let clip:Clip}
    let films:[Film]
    let tunes:[Film]      // music from the library, M1…
    let project:Project
    let memory:Memory?
    let range:Range<Double>?
    let items:[Item]
    let revision:String
    init(_ p:Project,_ range:Range<Double>?,shared:Set<String>=[]) {
        films=p.library.enumerated().filter{shared.contains($0.element.path)}.map{Film(label:"F\($0.offset+1)",clip:$0.element)}
        tunes=p.music.enumerated().filter{shared.contains($0.element.path)}.map{Film(label:"M\($0.offset+1)",clip:$0.element)}
        // The note lies beside the montage, so writing in it does not make a waiting proposal old.
        memory=p.memory;let p=p.apart
        project=p;self.range=range
        let low=range?.lowerBound ?? 0,high=range?.upperBound ?? p.length
        var list:[Item]=[]
        func add(_ label:String,_ c:Clip,_ at:Double,_ kind:Kind) {
            let a=max(at,low),b=min(at+c.length,high)
            if b-a>=1.0/60 {list.append(Item(label:label,id:c.id,clip:c,start:at,from:a-at,to:b-at,kind:kind))}
        }
        let names=p.numbers
        for (i,c) in p.clips.enumerated() {add(names[c.id] ?? "",c,p.offset(i),.ujecie)}
        for l in p.layers {
            guard let (at,c)=p.visible(l),l.kind == .video || !c.muted else {continue}
            add(names[l.id] ?? "",c,at,l.kind == .video ? .przebitka:.dzwiek)
        }
        items=list
        let e=JSONEncoder();e.outputFormatting = .sortedKeys
        let data=((try? e.encode(p)) ?? Data())+Data("\(low)|\(high)".utf8)+Data((films+tunes).map{$0.label+$0.clip.path}.joined(separator:"|").utf8)
        revision=SHA256.hash(data:data).prefix(5).map{String(format:"%02x",$0)}.joined()
    }
    func item(_ label:String) throws->Item {
        guard let i=items.first(where:{$0.label.lowercased()==label.lowercased()}) else {throw Failure.message("Nie ma elementu „"+String(label.prefix(12))+"” w wybranym zakresie.")}
        return i
    }
    func film(_ label:String) throws->Film {
        guard let f=films.first(where:{$0.label.lowercased()==label.lowercased()}) else {throw Failure.message("Film „"+String(label.prefix(12))+"” nie jest zaznaczony do przejrzenia w zakładce AI.")}
        return f
    }
    func tune(_ label:String) throws->Film {
        guard let f=tunes.first(where:{$0.label.lowercased()==label.lowercased()}) else {throw Failure.message("Utwór „"+String(label.prefix(12))+"” nie jest zaznaczony do przejrzenia w zakładce AI.")}
        return f
    }
    // A whole recording measured like an item, with times in seconds of the recording.
    static func item(_ f:Film,_ from:Double?=nil,_ to:Double?=nil)->Item {
        Item(label:f.label,id:f.clip.id,clip:f.clip,start:f.clip.start,from:max(0,(from ?? f.clip.start)-f.clip.start),to:min(f.clip.length,(to ?? f.clip.end)-f.clip.start),kind:.dzwiek)
    }
    func layer(_ i:Item)->Layer? {project.layers.first{$0.clip.id==i.id}}
    // Is the picture of this item visible at a moment of the timeline?
    func seen(_ i:Item,_ t:Double)->Bool {
        let s=Project.stack(project.active(t),project.format)
        return i.kind == .ujecie ? s.base && !project.main.hidden:s.over.contains{$0.clip.id==i.id}
    }
}
// Speed of one part of a clip. Times are the clip's timeline seconds before the whole proposal.
struct Ramp {let from:Double;let to:Double;let start:Double;let end:Double;var blur=Blur()}
// Motion blur asked for. Settings left out keep their present value.
struct Blur {
    var blend:Double?,rush:Double?,rushEnd:Double?,x:Double?,y:Double?
    var empty:Bool {blend==nil && rush==nil && rushEnd==nil && x==nil && y==nil}
    func on(_ c:Clip)->Clip {
        var n=c
        if let blend {n.blend=blend};if let rush {n.rush=rush};if let rushEnd {n.rushEnd=rushEnd};if let x {n.rushX=x};if let y {n.rushY=y}
        return n
    }
    static func same(_ a:Clip,_ b:Clip)->Bool {[\Clip.blend,\.rush,\.rushEnd,\.rushX,\.rushY].allSatisfy{(k:KeyPath<Clip,Double>) in abs(a[keyPath:k]-b[keyPath:k])<0.0005}}
    static func percent(_ v:Double)->String {"\(Int((v*100).rounded()))%"}
    // What the user reads, for a clip that already has these settings.
    func text(_ c:Clip)->String {
        var d:[String]=[]
        if blend != nil {d.append("smuga "+Blur.percent(c.blend))}
        if rush != nil || rushEnd != nil {d.append("pęd "+Blur.percent(c.rush)+(c.rush==c.rushEnd ? "":" → "+Blur.percent(c.rushEnd)))}
        if x != nil || y != nil {d.append("środek pędu "+Blur.percent(c.rushX)+" od lewej, "+Blur.percent(c.rushY)+" od góry")}
        return d.joined(separator:", ")
    }
    static let faint="Smuga będzie prawie niewidoczna przy tej prędkości"
}
enum Change {
    case blur(String,Blur,fps:Double)
    case speed(String,[Ramp],fps:Double)
    case grade(String,Tint)
    case sound(String,volume:Double?,fadeIn:Double?,fadeOut:Double?)
    case remove(String,Double,Double)
    case drop(String)                         // a whole clip or overlay
    case frame(String,Framing)
    case format(Format)
    case add(String,Double,Double,Framing?)   // to the end, in the given order
    case ambient(String,Ambient)
    case silence(String)
    case tempo(String,Project.Tempo)
    case music(String,Track)
    case split(String,Split)
    case unsplit(String)
    case title(TitleEdit)
    case untitle(String)
    case join(String,Join?)
    case mark(String,Double,String)
    case rate(Int)                            // frames a second of the film
    case smooth(String,Bool)
    case track(String,Trail?,frame:Bool?,spot:Bool?,masks:Bool?)
    case trackShape(String,Trail?,place:Int,shape:Int)     // one shape gets a track of its own, or stands still
    case more(Extra)
    // Clips and overlays it speaks of, so none of them is changed and removed at once. Old splits go with their clip anyway.
    var about:[String] {
        switch self {
        case .blur(let l,_,_),.speed(let l,_,_),.grade(let l,_),.sound(let l,_,_,_),.remove(let l,_,_),.frame(let l,_),.tempo(let l,_),.split(let l,_),.join(let l,_),.mark(let l,_,_),.smooth(let l,_),.track(let l,_,_,_,_),.trackShape(let l,_,_,_):return [l]
        case .ambient(let l,let s):return [l]+s.more
        case .title(let e):return e.element.map{[$0]} ?? []
        case .more(let x):return x.about
        case .drop,.format,.add,.silence,.music,.unsplit,.untitle,.rate:return []
        }
    }
}
// A new title over a clip, or changes to a title that is already there. Times in seconds of the clip.
struct TitleEdit {
    var label:String?,element:String?
    var text:String?,from:Double?,to:Double?
    var place:Title.Place?,look:Title.Look?,size:Double?,gold:Bool?,behind:Bool?
    var spotX:Double?,spotY:Double?,font:String??,move:Title.Move??,soft:Bool?
}
// Several library films at once over one clip. Times in seconds of that clip.
struct Split {
    struct Part {
        let film:String,from:Double
        var enter=0.0,start=1.0,end=1.0
        var frame:Framing?,tint:Tint?
    }
    let layout:Pane.Layout
    var gap=0.0,white=false
    var until:Double?
    var parts:[Part]
}
// A track from the library. Fields left out take the whole track from the start of the timeline.
struct Track {
    var from:Double?,to:Double?    // seconds of the track
    var at=0.0                     // place on the timeline
    var volume=1.0
    var fadeIn=0.0
    var fadeOut:Double?
    var instead:String?            // music on the timeline that goes away
}
// An ambient sound under a clip. Fields left out get quiet defaults.
struct Ambient {
    let label:String
    let sound:Recording
    var file:Clip                  // the whole recording
    var from:Double?,to:Double?    // seconds of the clip
    var skip=0.0                   // seconds of the recording
    var volume=0.3
    var fadeIn:Double?,fadeOut:Double?
    var tempo=Project.Tempo.own
    var more:[String]=[]           // clips after the first one, over which the recording goes on
}
// A suggestion waits for the user. Nothing here touches the open montage.
struct Proposal:Identifiable {
    enum State:String {case czeka,przyjeta,odrzucona,niewazna}
    var id=UUID()
    let title:String
    let reason:String
    // What it was made of, so a part of it can be worked out again.
    let changes:[Change]
    let reach:Reach
    let base:Project
    let result:Project
    let lines:[String]
    // File names behind the labels, for the user's eyes only.
    let names:[String:String]
    // Looks that go to the user's list of styles together with the change.
    let keeps:[Style]
    // Settings of the export. They belong to the program, not to the project.
    let delivery:Delivery?
    var shown:[String] {plain.map(English.line)}
    private var plain:[String] {lines.map{l in
        if let r=l.range(of:"styl U[0-9]+",options:.regularExpression),let own=names[String(l[r].dropFirst(5))] {return l.replacingCharacters(in:r,with:"styl „"+own+"”")}
        if let r=l.range(of:"podmiana na film F[0-9]+",options:.regularExpression),let own=names[String(l[r].dropFirst(17))] {return l.replacingCharacters(in:r,with:"podmiana na „"+own+"”")}
        if let r=l.range(of:"preset [A-Za-z0-9]+",options:.regularExpression),let own=names[String(l[r].dropFirst(7))] {return l.replacingCharacters(in:r,with:"preset „"+own+"”")}
        if l.hasPrefix("Muzyka M"),let end=l.range(of:" • ") {
            return "Muzyka „"+(names[String(l[l.index(l.startIndex,offsetBy:7)..<end.lowerBound])] ?? "")+"”"+String(l[end.lowerBound...])
        }
        if l.contains(" • podział na ") {
            // Longest labels first, so F1 does not replace a part of F15.
            return names.keys.sorted{$0.count>$1.count}.reduce(l){$0.replacingOccurrences(of:" \($1) od",with:" „\(names[$1]!)” od")}
        }
        guard l.hasPrefix("Film F"),let end=l.range(of:" • ") else {return l}
        return (names[String(l[l.index(l.startIndex,offsetBy:5)..<end.lowerBound])] ?? "Film")+String(l[end.lowerBound...])
    }}
    static func times(_ v:Double)->String {String(format:"%.4g",(v*100).rounded()/100).replacingOccurrences(of:".",with:",")+"×"}
    static func number(_ v:Double)->String {String(format:"%+.2f",v == 0 ? 0:v)}
    static func text(_ s:String,_ limit:Int)->String {
        String(String.UnicodeScalarView(s.unicodeScalars.filter{!CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .format})).trimmingCharacters(in:.whitespaces).prefix(limit).description
    }
    init(title:String,reason:String,changes:[Change],reach:Reach) throws {
        guard !changes.isEmpty,changes.count<=200 else {throw Failure.message("Podaj od 1 do 200 zmian.")}
        try Extra.clash(changes)
        let p=reach.project
        var n=p,lines:[String]=[],ops:[(item:Reach.Item,from:Double,to:Double,speed:Ramp?)]=[],rough=false,graded=Set<String>(),heard=Set<String>(),gone=Set<String>(),paced=Set<String>()
        var tunes:[(Reach.Film,Track)]=[]
        func timed(_ label:String)->Bool {
            changes.contains{c in
                switch c {case .remove(let l,_,_),.speed(let l,_,_),.drop(let l):return l.lowercased()==label.lowercased();default:return false}
            }
        }
        func short(_ t:Double)->String {clock((t*1000).rounded()/1000+0.000001).replacingOccurrences(of:".000",with:"")}
        func pace(_ a:Double,_ b:Double)->String {abs(a-b)<0.0005 ? Proposal.times(a):Proposal.times(a)+" → "+Proposal.times(b)}
        func edit(_ i:Reach.Item,_ f:(inout Clip)->Void) {
            if let k=n.clips.firstIndex(where:{$0.id==i.id}) {f(&n.clips[k])}
            else if let k=n.layers.firstIndex(where:{$0.clip.id==i.id}) {f(&n.layers[k].clip)}
        }
        func whole(_ i:Reach.Item) throws {
            guard i.whole else {throw Failure.message("Element \(i.label) wystaje poza wybrany zakres. Kolor, dźwięk i rozmycie można zmienić tylko w całym elemencie.")}
        }
        func name(_ i:Reach.Item)->String {(i.kind == .ujecie ? "Ujęcie ":(i.kind == .przebitka ? "Przebitka ":"Dźwięk "))+i.label}
        // The new format first, because framing belongs to it.
        let formats=changes.compactMap{c->Format? in if case .format(let f)=c {return f};return nil}
        guard formats.count<2 else {throw Failure.message("Podaj jeden format.")}
        if let f=formats.first,f != p.format {n.format=f;lines.append("Format "+p.format.rawValue+" → "+f.rawValue)}
        let rates=changes.compactMap{c->Int? in if case .rate(let v)=c {return v};return nil}
        guard rates.count<2,rates.allSatisfy({[30,60].contains($0)}) else {throw Failure.message("Podaj jedną liczbę klatek: 30 albo 60.")}
        if let v=rates.first,v != p.fps {n.fps=v;lines.append("Film \(p.fps) → \(v) kl./s")}
        // Before the cuts, so every part of a divided clip has it.
        var soft=Set<UUID>()
        for case .smooth(let label,let on) in changes {
            let i=try reach.item(label);try whole(i)
            guard i.kind != .dzwiek else {throw Failure.message("Element \(i.label) to dźwięk, nie ma klatek.")}
            guard soft.insert(i.id).inserted else {throw Failure.message("Dwa ustawienia płynnego zwolnienia dla elementu \(i.label).")}
            if i.clip.smooth != on {edit(i){$0.smooth=on};lines.append(name(i)+(on ? " • płynne zwolnienie, Zmora dorobi brakujące klatki":" • bez płynnego zwolnienia"))}
        }
        // Speeds that already hold would only split the clip.
        func holds(_ i:Reach.Item,_ a:Double,_ b:Double,_ r:Ramp)->Bool {abs(i.clip.rate(at:a)-r.start)<0.0005 && abs(i.clip.rate(at:b)-r.end)<0.0005}
        func blurs(_ i:Reach.Item,_ a:Double,_ b:Double,_ r:Ramp)->Bool {let c=i.clip.part(a,b);return !Blur.same(r.blur.on(c),c)}
        var smeared=Set<String>(),faint=false
        for case .blur(let label,_,_) in changes {guard smeared.insert(try reach.item(label).label).inserted else {throw Failure.message("Dwa rozmycia dla elementu \(label).")}}
        for case .speed(let label,let ramps,_) in changes where ramps.contains(where:{!$0.blur.empty}) {
            guard !smeared.contains(try reach.item(label).label) else {throw Failure.message("Dwa rozmycia dla elementu \(label). Podaj je w odcinkach prędkości albo osobno.")}
        }
        var framed=Set<String>(),added:[(Reach.Film,Double,Double,Framing?)]=[]
        var filmed:[Reach.Film]=[]
        // Old splits go first, so one proposal can replace them.
        for case .unsplit(let label) in changes {
            let i=try reach.item(label),owner=i.kind == .ujecie ? i.id:reach.layer(i)?.anchor
            let old=n.layers.filter{$0.pane != nil && $0.anchor==owner}
            guard let owner,!old.isEmpty else {throw Failure.message("Nad elementem \(i.label) nie ma podziału ekranu.")}
            guard old.allSatisfy({l in reach.items.first{$0.id==l.clip.id}?.whole ?? (p.visible(l)==nil)}) else {throw Failure.message("Podział wystaje poza wybrany zakres.")}
            n.layers.removeAll{$0.pane != nil && $0.anchor==owner}
            lines.append("Ujęcie "+(p.numbers[owner] ?? "")+" • usunięcie podziału ekranu")
        }
        func written(_ label:String) throws->Int {
            guard let k=p.titles.indices.first(where:{"n\($0+1)"==label.lowercased()}),let s=p.shown(p.titles[k]),s.to>(reach.range?.lowerBound ?? 0),s.from<(reach.range?.upperBound ?? .infinity) else {throw Failure.message("Nie ma napisu „"+String(label.prefix(12))+"” w wybranym zakresie.")}
            return k
        }
        // Whole clips and overlays that go. Overlays at once, clips after everything that is told in the old times.
        var dropped:[Reach.Item]=[]
        for case .drop(let label) in changes {
            let i=try reach.item(label);try whole(i)
            guard i.kind != .dzwiek else {throw Failure.message("Typ usun_ujecie działa na ujęcia i przebitki. Dźwięk otoczenia usuwa usun_dzwiek, a muzykę i odłączony dźwięk usun_muzyke.")}
            guard reach.layer(i)?.pane==nil else {throw Failure.message("Element \(i.label) to pole podziału ekranu. Cały podział usuwa usun_podzial.")}
            guard !dropped.contains(where:{$0.id==i.id}) else {throw Failure.message("Element \(i.label) jest usuwany dwa razy.")}
            guard !changes.contains(where:{$0.about.contains{$0.lowercased()==i.label.lowercased()}}) else {throw Failure.message("Element \(i.label) jest w tej propozycji usuwany i zmieniany.")}
            dropped.append(i)
        }
        for i in dropped where i.kind == .przebitka {
            n.layers.removeAll{$0.clip.id==i.id};lines.append(name(i)+String(format:" • usunięcie całej przebitki (%.1f s)",i.clip.length))
        }
        func over(_ l:Layer)->Bool {l.kind == .video && !dropped.contains{$0.id==l.clip.id}}
        var retitled=Set<UUID>()
        // Tracking last, because colour changes replace masks.
        func late(_ c:Change)->Bool {switch c {case .track,.trackShape:return true;default:return false}}
        var tracked=Set<UUID>(),tied=Set<String>(),keeps:[Style]=[],known:[String:String]=[:]
        // Old bars go first, so new ones can take their place.
        func early(_ c:Change)->Bool {if case .more(.unbars)=c {return true};return false}
        for c in changes.filter(early)+changes.filter({!late($0) && !early($0)})+changes.filter(late) {
            switch c {
            case .format,.unsplit,.rate,.smooth,.drop:break
            case .more(let x):
                if x.late || x.last {continue}
                if case .style(_,let e)=x,let l=e.label,let s=e.style {known[l]=s.name}
                lines+=try x.apply(&n,reach,timed:timed,keeps:&keeps)
            case .track(let label,let t,let frame,let spot,let masks):
                let i=try reach.item(label);try whole(i)
                guard i.kind != .dzwiek else {throw Failure.message("Element \(i.label) to dźwięk, nie ma czego śledzić.")}
                guard tracked.insert(i.id).inserted else {throw Failure.message("Dwa śledzenia dla elementu \(i.label).")}
                var before=i.clip,after=i.clip
                edit(i){
                    before=$0
                    guard let t else {$0.stopTracking();after=$0;return}
                    $0.trail=t
                    if let frame {$0.frameFollows=frame};if let spot {$0.spotFollows=spot}
                    if let masks {$0.masksFollow(masks)}
                    after=$0
                }
                if after==before {continue}
                guard let t else {lines.append(name(i)+" • koniec śledzenia");continue}
                let goes=[after.frameFollows ? "kadr":nil,after.spotFollows ? "środek pędu":nil,after.maskFollows ? "maska":nil].compactMap{$0}
                guard !goes.isEmpty else {throw Failure.message("Podaj, co ma iść za obiektem: kadr_sledzi, ped_sledzi albo maski_sledza. Maski śledzą dopiero, gdy ujęcie je ma.")}
                lines.append(name(i)+" • śledzenie obiektu, idzie za nim: "+goes.joined(separator:", ")+(t.lost.map{$0<i.clip.end-0.1 ? ". Obiekt ginie w "+short(i.clip.moment(of:max(i.clip.start,$0))):""} ?? ""))
            case .trackShape(let label,let t,let place,let shape):
                let i=try reach.item(label);try whole(i)
                guard i.kind != .dzwiek else {throw Failure.message("Element \(i.label) to dźwięk, nie ma czego śledzić.")}
                guard tied.insert("\(i.id) \(place) \(shape)").inserted else {throw Failure.message("Dwa ślady dla tego samego kształtu w elemencie \(i.label).")}
                var before=i.clip,after=i.clip,fits=false
                edit(i){
                    before=$0;after=$0
                    guard $0.grade.masks.indices.contains(place),$0.grade.masks[place].areas.indices.contains(shape),$0.grade.masks[place].areas[shape].drawn else {return}
                    fits=true
                    let a=$0.grade.masks[place].areas[shape];if t==nil,!a.moving {return}
                    $0.tie(place,shape,t.map{.own($0)} ?? .none,at:min($0.length,max(0,$0.moment(of:t?.from ?? $0.start))));after=$0
                }
                guard fits else {throw Failure.message("Pole maska to numer miejsca z listy maski, a ksztalt to numer kształtu w tym miejscu, licząc od 1. Własny ślad mogą mieć gradient, owal i rysowany.")}
                if after==before {continue}
                let m=after.grade.masks[place],what="miejsce "+(m.name.map{"„"+$0+"”"} ?? "\(place+1) ("+m.words+")")+(m.areas.count>1 ? ", kształt \(shape+1)":"")
                guard let t else {lines.append(name(i)+" • "+what+": przestaje iść za obiektem");continue}
                lines.append(name(i)+" • "+what+": idzie za własnym obiektem"+(t.lost.map{$0<i.clip.end-0.1 ? ". Obiekt ginie w "+short(i.clip.moment(of:max(i.clip.start,$0))):""} ?? ""))
            case .title(let e):
                var t:Title,who="Napis "+(e.label ?? "").uppercased()
                if let label=e.label {t=p.titles[try written(label)];guard retitled.insert(t.id).inserted else {throw Failure.message("Dwie zmiany napisu \(label).")}}
                else {t=Title(text:"",pin:Pin(clip:UUID(),src:0))}
                if let x=e.text {t.text=x.components(separatedBy:.newlines).map{Proposal.text($0,Title.most)}.joined(separator:"\n")}
                if let label=e.element {
                    let i=try reach.item(label);guard i.kind == .ujecie else {throw Failure.message("Napis należy do ujęcia z głównej ścieżki. Podaj jego numer.")}
                    let a=e.from ?? i.from,b=e.to ?? min(p.length-i.start,a+t.length),last=(reach.range?.upperBound ?? p.length)-i.start
                    guard a>=i.from-0.0005,a<i.to-0.05,b-a>=0.2,b<=last+0.0005 else {throw Failure.message(String(format:"Napis w ujęciu %@ musi leżeć między %.3f a %.3f s i trwać co najmniej 0,2 s.",i.label,i.from,last))}
                    t.pin=Pin(clip:i.id,src:i.clip.source(at:max(0,a)));t.length=b-a
                    who=name(i)+" • napis „"+String(t.line.prefix(60))+"”, "+short(a)+"–"+short(b)
                } else if e.label != nil {
                    guard e.from==nil,e.to==nil else {throw Failure.message("Zmiana czasu napisu potrzebuje pola element.")}
                    who+=" • „"+String(t.line.prefix(60))+"”"
                } else {throw Failure.message("Nowy napis potrzebuje pola element.")}
                if let v=e.place {t.place=v;t.spotX=nil;t.spotY=nil};if let v=e.look {t.look=v};if let v=e.size {t.size=v};if let v=e.gold {t.gold=v};if let v=e.soft {t.soft=v};if let v=e.behind {t.behind=v}
                if let x=e.spotX,let y=e.spotY {t.spotX=x;t.spotY=y};if let v=e.font {t.font=v};if let v=e.move {t.move=v}
                guard t.valid else {throw Failure.message("Pole tekst: od 1 do \(Title.most) znaków.")}
                if let k=n.titles.firstIndex(where:{$0.id==t.id}) {if n.titles[k]==t {continue};n.titles[k]=t} else {n.titles.append(t)}
                lines.append(who+(t.behind ? ", za osobą":"")+(t.move.map{", animacja: "+$0.title.lowercased()} ?? ""))
            case .untitle(let label):
                let t=p.titles[try written(label)];guard retitled.insert(t.id).inserted else {throw Failure.message("Dwie zmiany napisu \(label).")}
                n.titles.removeAll{$0.id==t.id};lines.append("Napis "+label.uppercased()+" • usunięcie „"+String(t.line.prefix(60))+"”")
            case .join(let label,let j):
                let i=try reach.item(label)
                guard i.kind == .ujecie,let k=p.clips.firstIndex(where:{$0.id==i.id}) else {throw Failure.message("Przejścia są tylko między ujęciami z głównej ścieżki.")}
                guard k>0 else {throw Failure.message("To pierwsze ujęcie. Przejście podaje się dla ujęcia, które wchodzi po poprzednim.")}
                guard i.from<0.0005,reach.items.contains(where:{$0.id==p.clips[k-1].id && $0.to>$0.clip.length-0.0005}) else {throw Failure.message("Granica przed ujęciem \(i.label) nie leży w wybranym zakresie.")}
                guard j?.valid ?? true else {throw Failure.message("Długość przejścia od 0,2 do 3 s.")}
                if p.clips[k].join==j {continue}
                edit(i){$0.join=j}
                lines.append(name(i)+" • "+(j.map{"przejście: "+$0.kind.title.lowercased()+" "+String(format:"%.4g",$0.length).replacingOccurrences(of:".",with:",")+" s"} ?? "bez przejścia"))
            case .mark(let label,let at,let text):
                let i=try reach.item(label),clean=Proposal.text(text,80)
                guard i.kind == .ujecie,at>=i.from-0.0005,at<=i.to+0.0005,!clean.isEmpty else {throw Failure.message("Znacznik: nazwa i chwila od w ujęciu z głównej ścieżki.")}
                n.marks.append(Marker(name:clean,pin:Pin(clip:i.id,src:i.clip.source(at:max(0,min(i.clip.length,at))))))
                lines.append(name(i)+" • znacznik „"+clean+"” w "+short(at))
            case .split(let label,let s):
                let i=try reach.item(label)
                guard i.kind == .ujecie else {throw Failure.message("Podział ekranu leży nad ujęciem z głównej ścieżki. Podaj jego numer.")}
                guard !timed(label) else {throw Failure.message("Ujęcie \(i.label) ma w tej propozycji także cięcie lub zmianę prędkości. Zaproponuj to najpierw, a podział po zastosowaniu.")}
                guard s.parts.count==s.layout.count else {throw Failure.message("Układ \(s.layout.word) ma \(s.layout.count) pola, a podano \(s.parts.count).")}
                let end=min(s.until ?? i.to,i.to)
                guard (s.until ?? end)<=i.to+0.0005,s.parts.allSatisfy({$0.enter>=i.from-0.0005 && end-$0.enter>=0.2}) else {throw Failure.message(String(format:"Podział w ujęciu %@ musi leżeć między %.3f a %.3f s, a każde pole trwać co najmniej 0,2 s.",i.label,i.from,i.to))}
                let low=i.start+s.parts.map{$0.enter}.min()!,high=i.start+end
                func over(_ l:Layer)->Bool {l.kind == .video && (n.visible(l).map{$0.0<high-0.001 && $0.0+$0.1.length>low+0.001} ?? false)}
                guard !n.layers.contains(where:over) else {throw Failure.message(n.layers.contains{over($0) && $0.pane==nil} ? "Nad ujęciem \(i.label) leży przebitka na cały kadr. Wybierz inne ujęcie.":"Nad ujęciem \(i.label) jest już podział ekranu. Dodaj usun_podzial albo wybierz inne ujęcie.")}
                var texts:[String]=[]
                for (k,x) in s.parts.enumerated() {
                    let f=try reach.film(x.film),at=max(0,x.enter),long=end-at,need=long*(x.start+x.end)/2
                    guard x.from>=f.clip.start-0.0005,(0.1...8).contains(x.start),(0.1...8).contains(x.end) else {throw Failure.message("Nieprawidłowy początek lub prędkość filmu \(f.label).")}
                    guard x.from+need<=f.clip.end+0.0005 else {throw Failure.message(String(format:"Filmowi %@ od %.2f s brakuje %.2f s. Potrzeba %.2f s nagrania. Zacznij wcześniej, zwolnij albo skróć podział.",f.label,x.from,x.from+need-f.clip.end,need))}
                    let from=max(f.clip.start,x.from),slot=Slot(format:n.format,pane:Pane(layout:s.layout,index:k,gap:s.gap,white:s.white))
                    var c=Clip(path:f.clip.path,start:from,end:min(f.clip.end,from+need),muted:true)
                    c.steadyPace(x.start,x.end)
                    if let v=x.frame {guard v.valid else {throw Failure.message("Nieprawidłowy kadr filmu \(f.label).")};c.setFraming(v,slot)}
                    if let t=x.tint {
                        guard t.valid else {throw Failure.message("Nieprawidłowa korekcja filmu \(f.label).")}
                        for path in [t.from.lut,t.from.inputLut].compactMap({$0}) {_=try Luts.shared.load(path)}
                        c.tint=t
                    }
                    n.layers.append(Layer(kind:.video,clip:c,anchor:i.id,at:at,limit:f.clip.end,pane:slot.pane))
                    filmed.append(f)
                    texts.append(f.label+" od "+short(at)+(x.start==1 && x.end==1 ? "":" z prędkością "+pace(x.start,x.end))+(x.tint==nil ? "":" z korekcją"))
                }
                lines.append(name(i)+" • podział na "+s.layout.title+": "+texts.joined(separator:", "))
            case .blur(let label,let b,let fps):
                let i=try reach.item(label);try whole(i)
                guard i.kind != .dzwiek else {throw Failure.message("Element \(i.label) to dźwięk, nie ma rozmycia.")}
                let c=b.on(i.clip)
                if Blur.same(c,i.clip) {continue}
                edit(i){$0=b.on($0)};lines.append(name(i)+" • "+b.text(c))
                if b.blend ?? 0>0 {
                    // Speeds from the same proposal count too.
                    var top=c.fastest
                    for case .speed(let l,let ramps,_) in changes where (try? reach.item(l).id)==i.id {top=max(top,ramps.map{max($0.start,$0.end)}.max() ?? 0)}
                    if Clip.samples(c.blend,speed:top,fps:fps,out:Double(p.fps))<2 {faint=true}
                }
            case .frame(let label,let f):
                let i=try reach.item(label);try whole(i)
                guard i.kind != .dzwiek,f.valid else {throw Failure.message("Nieprawidłowy kadr elementu \(i.label).")}
                guard framed.insert(i.label).inserted else {throw Failure.message("Dwa kadry dla elementu \(i.label).")}
                let slot=Slot(format:n.format,pane:reach.layer(i)?.pane)
                if i.clip.framing(slot)==f {continue}
                edit(i){$0.setFraming(f,slot)};lines.append(name(i)+" • nowy kadr "+n.format.rawValue)
            case .add(let label,let a,let b,let f):
                let film=try reach.film(label)
                guard a>=film.clip.start-0.0005,b<=film.clip.end+0.0005,b-a>=0.2,f?.valid ?? true else {throw Failure.message(String(format:"Fragment filmu %@ musi leżeć między %.3f a %.3f s i trwać co najmniej 0,2 s.",film.label,film.clip.start,film.clip.end))}
                added.append((film,max(a,film.clip.start),min(b,film.clip.end),f))
            case .ambient(let label,let s):
                let all=try ([label]+s.more).map(reach.item),i=all[0],last=all[all.count-1]
                guard all.allSatisfy({$0.kind == .ujecie}) else {throw Failure.message("Dźwięk otoczenia można dodać tylko do ujęcia z głównej ścieżki.")}
                let places=all.compactMap{x in p.clips.firstIndex{$0.id==x.id}}
                guard places.count==all.count,zip(places,places.dropFirst()).allSatisfy({$0+1==$1}) else {throw Failure.message("Pole elementy: podaj ujęcia, które leżą na osi jedno po drugim.")}
                if let x=all.first(where:{timed($0.label)}) {throw Failure.message("Ujęcie \(x.label) ma w tej propozycji także cięcie lub zmianę prędkości, więc czasy dźwięku byłyby niejednoznaczne. Najpierw zaproponuj cięcie lub prędkość, a dźwięk po zastosowaniu.")}
                guard all.dropFirst().allSatisfy({$0.from<0.0005}),all.dropLast().allSatisfy({$0.to>$0.clip.length-0.0005}) else {throw Failure.message("Te ujęcia wystają poza wybrany zakres.")}
                let a=s.from ?? i.from,b=s.to ?? last.to
                func outside(_ x:Reach.Item)->Failure {.message(String(format:"Dźwięk w ujęciu %@ musi leżeć między %.3f a %.3f s i trwać co najmniej 0,2 s.",x.label,x.from,x.to))}
                guard a>=i.from-0.0005,a<i.to else {throw outside(i)}
                guard b<=last.to+0.0005,b>last.from else {throw outside(last)}
                // One layer for each clip. The recording goes on from one to the next.
                var parts:[(item:Reach.Item,at:Double,long:Double,speed:Double,end:Double)]=[]
                for (k,x) in all.enumerated() {
                    let from=k==0 ? max(a,x.from):0,to=k==all.count-1 ? min(b,x.to):x.clip.length
                    let (u,v)=s.tempo.ends(x.clip,from,to)
                    parts.append((x,from,to-from,u,v))
                }
                let long=parts.reduce(0){$0+$1.long}
                guard long>=0.2,parts.allSatisfy({$0.long>0.001}) else {throw outside(i)}
                if case .ramp(let u,let v)=s.tempo {
                    var done=0.0
                    for k in parts.indices {parts[k].speed=u+(v-u)*done/long;done += parts[k].long;parts[k].end=u+(v-u)*done/long}
                }
                let need=parts.reduce(0){$0+$1.long*($1.speed+$1.end)/2},start=s.file.start+s.skip
                guard s.skip>=0,s.file.end-start>=need-0.0005 else {throw Failure.message(String(format:"Nagranie %@ ma %.1f s, a potrzeba %.1f s%@%@. Wybierz dłuższe nagranie albo krótszy odcinek od–do.",s.label,s.file.span,need,s.skip>0 ? String(format:" od %.1f s nagrania",s.skip):"",s.tempo == .own ? "":" przy tej prędkości"))}
                let head=parts[0].long,tail=parts[parts.count-1].long
                guard (0...2).contains(s.volume),(0...head).contains(s.fadeIn ?? 0),(0...tail).contains(s.fadeOut ?? 0) else {throw Failure.message(all.count==1 ? "Głośność od 0 do 2, narastanie i zanikanie od 0 do długości dźwięku.":"Głośność od 0 do 2. Narastanie musi się zmieścić w pierwszym ujęciu, a zanikanie w ostatnim.")}
                let rise=s.fadeIn ?? min(1,long/3,head,max(0,long-(s.fadeOut ?? 0))),fall=s.fadeOut ?? min(1,long/3,tail,max(0,long-rise))
                var at=start
                for (k,x) in parts.enumerated() {
                    let stop=min(s.file.end,at+x.long*(x.speed+x.end)/2)
                    var c=Clip(path:s.file.path,start:at,end:stop)
                    c.volume=s.volume;c.speed=x.speed;c.speedEnd=x.end
                    if k==0 {c.fadeIn=rise}
                    if k==parts.count-1 {c.fadeOut=fall}
                    n.layers.append(Layer(kind:.audio,clip:c,anchor:x.item.id,at:x.at,limit:s.file.end))
                    at=stop
                }
                var tempo=""
                if s.tempo != .own {tempo=", prędkość "+(all.count==1 || s.tempo != .picture ? pace(parts[0].speed,parts[parts.count-1].end)+(s.tempo == .picture ? " jak obraz":""):"jak obraz")}
                let who=all.count==1 ? name(i):"Ujęcia "+i.label+"–"+last.label
                lines.append(who+" • dźwięk „"+s.sound.title+"” ("+s.sound.author+", CC0), "+short(parts[0].at)+"–"+short(parts[parts.count-1].at+tail)+(s.skip>0 ? ", od "+short(s.skip)+" nagrania":"")+", \(Int((s.volume*100).rounded()))%"+tempo)
            case .silence(let label):
                let i=try reach.item(label);try whole(i)
                guard let l=reach.layer(i),i.kind == .dzwiek,p.sort(l) == .otoczenie else {throw Failure.message("Typ usun_dzwiek usuwa tylko dodany dźwięk otoczenia. Muzykę i odłączony dźwięk ujęcia usuwa usun_muzyke.")}
                guard gone.insert(i.label).inserted else {throw Failure.message("Dźwięk \(i.label) jest usuwany dwa razy.")}
                n.layers.removeAll{$0.id==l.id};lines.append(name(i)+" • usunięcie dźwięku")
            case .tempo(let label,let t):
                let i=try reach.item(label);try whole(i)
                guard let l=reach.layer(i),i.kind == .dzwiek || l.pane != nil else {throw Failure.message("Element \(i.label) nie jest osobnym dźwiękiem ani polem podziału.")}
                let sort=p.sort(l)
                guard l.pane != nil || sort != .z_ujecia else {throw Failure.message("Dźwięk \(i.label) pochodzi z ujęcia i rozjechałby się z obrazem. Zmień prędkość samego ujęcia.")}
                guard t != .picture || (l.anchor != nil && l.pane==nil) else {throw Failure.message("Muzyka nie należy do żadnego ujęcia, a pole podziału ma własny film. Podaj start i koniec zamiast tempo.")}
                guard paced.insert(i.label).inserted else {throw Failure.message("Dwie prędkości dla elementu \(i.label).")}
                if let k=p.clips.firstIndex(where:{$0.id==l.anchor}),timed(p.numbers[p.clips[k].id] ?? "") {throw Failure.message("Ujęcie pod dźwiękiem \(i.label) ma w tej propozycji także cięcie lub zmianę prędkości. Zaproponuj to osobno.")}
                guard n.layers.contains(where:{$0.id==l.id}) else {continue}
                let old=l.clip,early=try n.setTempo(l.id,t),new=n.layers.first{$0.id==l.id}!.clip
                if abs(new.speed-old.speed)<0.0005,abs(new.speedEnd-old.speedEnd)<0.0005 {n.layers[n.layers.firstIndex{$0.id==l.id}!].clip=old;continue}
                lines.append(name(i)+" • prędkość "+pace(old.speed,old.speedEnd)+" → "+pace(new.speed,new.speedEnd)+(t == .picture ? " jak obraz":"")+", długość "+short(old.length)+" → "+short(new.length)+(early ? ". Nagranie skończy się wcześniej niż dotąd":""))
            case .music(let label,let t):
                let f=try reach.tune(label),a=t.from ?? f.clip.start,b=t.to ?? f.clip.end
                guard a>=f.clip.start-0.0005,b<=f.clip.end+0.0005,b-a>=0.5 else {throw Failure.message(String(format:"Fragment utworu %@ musi leżeć między %.3f a %.3f s i trwać co najmniej 0,5 s.",f.label,f.clip.start,f.clip.end))}
                guard (0...2).contains(t.volume),t.fadeIn>=0,t.fadeOut ?? 0>=0,t.fadeIn+(t.fadeOut ?? 0)<=b-a else {throw Failure.message("Głośność od 0 do 2, narastanie i zanikanie razem najwyżej tyle, ile trwa utwór.")}
                if let old=t.instead {
                    let i=try reach.item(old)
                    guard i.kind == .dzwiek,let l=reach.layer(i),p.sort(l) == .muzyka else {throw Failure.message("Pole zastap: element z muzyką, np. D1.")}
                    guard gone.insert(i.label).inserted else {throw Failure.message("Muzyka \(i.label) jest zastępowana dwa razy.")}
                    n.layers.removeAll{$0.id==l.id}
                }
                tunes.append((f,t))
            case .grade(let label,let t):
                let i=try reach.item(label);try whole(i)
                guard i.kind != .dzwiek else {throw Failure.message("Element \(i.label) to dźwięk, nie ma koloru.")}
                guard graded.insert(i.label).inserted else {throw Failure.message("Dwie korekcje dla elementu \(i.label).")}
                let g=t.from,flat=(t.looks.allSatisfy{$0==g}),end=flat ? nil:t.to,mid=flat ? []:t.mid
                guard Tint(from:g,to:end,mid:mid).valid else {throw Failure.message("Nieprawidłowa korekcja koloru. Na końcu ujęcia muszą być te same maski i ten sam LUT co na początku, inne mogą być tylko ustawienia.")}
                if let path=g.lut,path != i.clip.grade.lut {_=try Luts.shared.load(path)}
                if let path=g.inputLut,path != i.clip.grade.inputLut {_=try Luts.shared.load(path)}
                guard g != i.clip.grade || end != i.clip.gradeEnd || mid != i.clip.middle else {continue}
                var d=Proposal.differences(i.clip.grade,g)
                // The user reads where the change leads, compared with the beginning.
                if let end,end != i.clip.gradeEnd || g != i.clip.grade {d.append("zmiana w czasie, na końcu: "+Proposal.differences(g,end).joined(separator:", "))}
                if mid != i.clip.middle {
                    d+=mid.map{x in "punkt koloru w "+short(i.clip.moment(of:x.at))+": "+(Proposal.differences(g,x.grade).nonempty?.joined(separator:", ") ?? "jak na początku")}
                    if mid.isEmpty,end != nil {d.append("bez punktów koloru w środku ujęcia")}
                }
                if end==nil,i.clip.gradeEnd != nil {d.append("kolor bez zmiany w czasie")}
                guard !d.isEmpty else {continue}
                edit(i){$0.tint=Tint(from:g,to:end,mid:mid)};lines.append(name(i)+" • "+d.joined(separator:", "))
            case .sound(let label,let v,let a,let b):
                let i=try reach.item(label);try whole(i)
                guard !i.clip.muted else {throw Failure.message("Element \(i.label) jest wyciszony.")}
                guard heard.insert(i.label).inserted else {throw Failure.message("Dwie zmiany dźwięku dla elementu \(i.label).")}
                guard (0...2).contains(v ?? 1),[a,b].allSatisfy({(0...max(0.1,i.clip.length)).contains($0 ?? 0)}) else {throw Failure.message("Głośność od 0 do 2, narastanie i zanikanie od 0 do długości elementu.")}
                var d:[String]=[]
                if let v,v != i.clip.volume {d.append("głośność \(Int((i.clip.volume*100).rounded()))% → \(Int((v*100).rounded()))%")}
                if let a,a != i.clip.fadeIn {d.append(String(format:"narastanie %.1f → %.1f s",i.clip.fadeIn,a))}
                if let b,b != i.clip.fadeOut {d.append(String(format:"zanikanie %.1f → %.1f s",i.clip.fadeOut,b))}
                guard !d.isEmpty else {continue}
                edit(i){if let v {$0.volume=v};if let a {$0.fadeIn=a};if let b {$0.fadeOut=b}};lines.append(name(i)+" • "+d.joined(separator:", "))
            case .remove(let label,let a,let b):
                let i=try reach.item(label)
                guard i.kind == .ujecie else {throw Failure.message("Skracać można tylko ujęcia z głównej ścieżki.")}
                guard a>=i.from-0.0005,b<=i.to+0.0005,b-a>=0.05 else {throw Failure.message(String(format:"Fragment ujęcia %@ musi leżeć między %.3f a %.3f s i trwać co najmniej 0,05 s.",i.label,i.from,i.to))}
                guard !p.layers.contains(where:{l in over(l) && (p.visible(l).map{$0.0<i.start+b-0.001 && $0.0+$0.1.length>i.start+a+0.001} ?? false)}) else {
                    throw Failure.message("Nad fragmentem ujęcia \(i.label) leży przebitka. Zostaw ten fragment albo poproś użytkownika o przesunięcie przebitki.")
                }
                ops.append((i,max(a,i.from),min(b,i.to),nil))
            case .speed(let label,let ramps,let fps):
                let i=try reach.item(label),long=i.clip.length
                guard i.kind == .ujecie else {throw Failure.message("Prędkość można zmienić tylko w ujęciach z głównej ścieżki.")}
                guard i.whole else {throw Failure.message("Ujęcie \(i.label) wystaje poza wybrany zakres. Prędkość można zmienić tylko w ujęciu, które mieści się w nim w całości.")}
                guard (1...50).contains(ramps.count) else {throw Failure.message("Podaj od 1 do 50 odcinków prędkości.")}
                // Only detached sound is recalculated with the picture, so an overlay would slide.
                guard ramps.allSatisfy({$0.to<=long+0.001 && holds(i,max(0,$0.from),min(long,$0.to),$0)}) || !p.layers.contains(where:{l in over(l) && (p.visible(l).map{$0.0<i.start+long-0.001 && $0.0+$0.1.length>i.start+0.001} ?? false)}) else {
                    throw Failure.message("Nad ujęciem \(i.label) leży przebitka, która przesunęłaby się względem obrazu. Zostaw prędkość albo poproś użytkownika o przesunięcie przebitki.")
                }
                for r in ramps {
                    guard r.from >= -0.0005,r.to<=long+0.001,r.to-r.from>=0.0995 else {throw Failure.message(String(format:"Odcinek prędkości ujęcia %@ musi leżeć między 0 a %.3f s i trwać co najmniej 0,1 s.",i.label,long))}
                    guard (0.1...8).contains(r.start),(0.1...8).contains(r.end) else {throw Failure.message("Prędkość od 0,1 do 8.")}
                    if min(r.start,r.end)<1,fps>0,min(r.start,r.end)*fps<23.9,!(soft.contains(i.id) || i.clip.smooth) {rough=true}
                    if r.blur.blend ?? 0>0,Clip.samples(r.blur.blend ?? 0,speed:max(r.start,r.end),fps:fps,out:Double(p.fps))<2 {faint=true}
                    ops.append((i,max(0,r.from),min(long,r.to),r))
                }
            }
        }
        ops.sort{$0.item.start+$0.from<$1.item.start+$1.from}
        for k in ops.indices.dropFirst() where ops[k].item.id==ops[k-1].item.id {
            let x=ops[k-1],y=ops[k],both=x.speed==nil && y.speed==nil
            guard y.from>x.to-(both ? -0.0005:0.001) else {
                throw Failure.message(both ? "Usuwane fragmenty ujęcia \(x.item.label) nachodzą na siebie.":(x.speed != nil && y.speed != nil ? "Odcinki prędkości ujęcia \(x.item.label) nachodzą na siebie.":"Odcinek prędkości ujęcia \(x.item.label) nachodzi na usuwany fragment."))
            }
            // Leftovers too short to be a clip of their own join the neighbouring speed.
            if !both,y.from-x.to<0.05 {if y.speed != nil {ops[k].from=x.to} else {ops[k-1].to=y.from}}
        }
        for k in ops.indices where ops[k].speed != nil {
            if ops[k].from<0.05 {ops[k].from=0}
            if ops[k].item.clip.length-ops[k].to<0.05 {ops[k].to=ops[k].item.clip.length}
        }
        ops.removeAll{o in o.speed.map{holds(o.item,o.from,o.to,$0) && !blurs(o.item,o.from,o.to,$0)} ?? false}
        for id in Set(ops.map{$0.item.id}) {
            let all=ops.filter{$0.item.id==id},gone=all.filter{$0.speed==nil}.reduce(0){$0+$1.to-$1.from}
            guard all[0].item.clip.length-gone>=0.05 else {throw Failure.message("Całe ujęcie \(all[0].item.label) usuwa typ usun_ujecie, bez od i do.")}
        }
        // From the end, so earlier times stay true. The leftmost part keeps the clip's identity.
        for o in ops.reversed() {
            guard let k=n.clips.firstIndex(where:{$0.id==o.item.id}) else {throw Failure.message("Brak ujęcia \(o.item.label).")}
            let at=n.offset(k),length=n.clips[k].length,a=o.from,b=o.to
            do {
                if let r=o.speed {
                    if length-b>0.0005 {try n.cut(k,at+b,.split)}
                    if a>0.0005 {try n.cut(k,at+a,.split)}
                    let here=a>0.0005 ? k+1:k
                    if !holds(o.item,a,b,r) {try n.setSpeed(here,r.start,r.end)}
                    n.clips[here]=r.blur.on(n.clips[here])
                    continue
                }
                let first=a<0.05,untouched=abs(length-o.item.clip.length)<0.0005,last=length-b<(untouched ? 0.05:0.0005)
                if first && last {
                    // Everything before the next part goes. That part now opens the clip, with its fade.
                    guard !untouched,k+1<n.clips.count else {throw Failure.message("")}
                    let opening=n.clips[k],sound=n.layers.first{n.detached($0,from:opening) && $0.at<0.001}?.clip.fadeIn ?? 0
                    let around=n.layers.filter{n.bound($0,over:opening)}
                    n.removeClip(k)
                    let next=n.clips[k]
                    n.clips[k].fadeIn=min(opening.fadeIn,next.length)
                    for l in n.layers.indices where n.detached(n.layers[l],from:next) && n.layers[l].at<0.001 {n.layers[l].clip.fadeIn=min(sound,n.layers[l].clip.length)}
                    for l in n.layers.indices where n.bound(n.layers[l],over:next) && n.layers[l].at<0.001 {
                        if let s=around.first(where:{$0.clip.path==n.layers[l].clip.path && abs($0.clip.end-n.layers[l].clip.start)<0.001}) {n.layers[l].clip.fadeIn=min(s.clip.fadeIn,n.layers[l].clip.length)}
                    }
                }
                else if first {try n.cut(k,at+b,.first)}
                else if last {try n.cut(k,at+a,.last)}
                else {try n.cut(k,at+b,.split);try n.cut(k,at+a,.last)}
            } catch {throw Failure.message("Z ujęcia \(o.item.label) musi zostać co najmniej 0,05 s z każdej strony cięcia. Całe ujęcie usuwa typ usun_ujecie.")}
        }
        func at(_ t:Double)->String {clock((t*1000).rounded()/1000+0.000001)}
        for o in ops {
            if let r=o.speed {
                let part=o.item.clip.part(o.from,o.to),blur=blurs(o.item,o.from,o.to,r) ? r.blur.text(r.blur.on(part)):""
                if holds(o.item,o.from,o.to,r) {lines.append(name(o.item)+" • "+at(o.from)+"–"+at(o.to)+": "+blur);continue}
                lines.append(name(o.item)+" • prędkość "+at(o.from)+"–"+at(o.to)+": "+(r.start==r.end ? Proposal.times(r.start):Proposal.times(r.start)+" → "+Proposal.times(r.end))+(blur.isEmpty ? "":", "+blur))
            }
            else {lines.append(name(o.item)+" • usunięcie "+at(o.from)+"–"+at(o.to)+String(format:" (%.1f s)",o.to-o.from))}
        }
        if rough,ops.contains(where:{$0.speed != nil}) {lines.append("Zwolnienie może nie być płynne")}
        if faint {lines.append(Blur.faint)}
        let gaps=dropped.filter{$0.kind == .ujecie}.sorted{$0.start<$1.start}
        for i in gaps {
            guard let k=n.clips.firstIndex(where:{$0.id==i.id}) else {throw Failure.message("Brak ujęcia \(i.label).")}
            // A split belongs to its clip, also when it reaches past the end of it.
            n.layers.removeAll{$0.pane != nil && $0.anchor==i.id}
            n.removeClip(k)
            // What goes with the clip, so nothing disappears without a word.
            let numbers=p.numbers,bars=p.barNumbers
            var with=p.titles.enumerated().filter{t in t.element.pin.clip==i.id && !n.titles.contains{$0.id==t.element.id}}.map{"napis N\($0.offset+1)"}
            with+=p.bars.filter{b in b.pin.clip==i.id && !n.bars.contains{$0.id==b.id}}.map{"pasy "+(bars[$0.id] ?? "")}
            if p.layers.contains(where:{$0.pane != nil && $0.anchor==i.id}) {with.append("podział ekranu")}
            with+=p.layers.filter{l in l.kind == .audio && l.anchor==i.id && !n.layers.contains{$0.id==l.id}}.map{"dźwięk "+(numbers[$0.id] ?? "")}
            let marks=p.marks.filter{$0.pin.clip==i.id}.count
            if marks>0 {with.append(marks==1 ? "znacznik":"znaczniki")}
            lines.append(name(i)+String(format:" • usunięcie całego ujęcia (%.1f s)",i.clip.length)+(with.isEmpty ? "":". Razem z nim: "+with.joined(separator:", ")))
            for l in p.layers where l.anchor==i.id && n.layers.contains(where:{$0.id==l.id}) && p.visible(l) != nil {
                lines.append((l.kind == .video ? "Przebitka ":"Dźwięk ")+(numbers[l.id] ?? "")+" • zostaje w swoim miejscu na osi")
            }
        }
        if let early=(ops.map{$0.item.start}+gaps.map{$0.start}).min() {
            if p.layers.contains(where:{$0.kind == .audio && $0.anchor==nil}) {lines.append("Muzyka zostaje w swoim miejscu na osi")}
            if p.layers.contains(where:{$0.kind == .video && $0.anchor==nil && $0.at>early}) {lines.append("Przebitka bez ujęcia pod spodem zostaje w swoim miejscu na osi")}
        }
        if changes.contains(where:{if case .more(.preset)=$0 {return true};return false}) {guard changes.count==1 else {throw Failure.message("Preset układa cały film od nowa, więc musi być jedyną zmianą w propozycji. Resztę zaproponuj po jego przyjęciu.")}}
        guard changes.filter({if case .more(.delivery)=$0 {return true};return false}).count<2 else {throw Failure.message("Podaj jedną zmianę ustawienia_eksportu.")}
        for case .more(let x) in changes where x.late {
            known.merge(x.names){_,b in b}
            if case .replace(_,let film,_)=x {let f=try reach.film(film);known[f.label]=f.clip.name}
            lines+=try x.apply(&n,reach,timed:timed,keeps:&keeps)
        }
        for (f,a,b,view) in added {
            try n.appendExcerpt(f.clip,from:a,to:b)
            if let view {n.clips[n.clips.count-1].setFraming(view,n.format)}
            lines.append("Film "+f.label+" • dodanie "+clock(a)+"–"+clock(b)+String(format:" (%.1f s)",b-a))
        }
        for (f,t) in tunes {
            guard t.at>=0,t.at<n.length-0.2 else {throw Failure.message(String(format:"Muzyka musi zacząć się przed końcem montażu, który po zmianach ma %.3f s. Najpierw dodaj ujęcia.",n.length))}
            if t.instead==nil,let k=n.layers.firstIndex(where:{n.sort($0) == .muzyka}) {lines.append("Na osi jest już muzyka "+(n.numbers[n.layers[k].id] ?? "")+". Będzie słychać obie")}
            let id=try n.addMusic(f.clip,at:t.at),k=n.layers.firstIndex{$0.id==id}!
            let a=max(f.clip.start,t.from ?? f.clip.start),b=min(f.clip.end,t.to ?? f.clip.end),cut=t.at+b-a>n.length+0.01
            n.layers[k].at=t.at;n.layers[k].clip.start=a;n.layers[k].clip.end=b
            n.layers[k].clip.volume=t.volume;n.layers[k].clip.fadeIn=t.fadeIn
            // Music cut by the end of the film should not stop abruptly.
            n.layers[k].clip.fadeOut=t.fadeOut ?? (cut ? min(1.5,(n.length-t.at)/4):0)
            lines.append("Muzyka "+f.label+" • od "+short(a)+" utworu, na osi od "+short(t.at)+", \(Int((t.volume*100).rounded()))%"+(t.instead.map{", zamiast "+$0.uppercased()} ?? ""))
        }
        for case .more(let x) in changes where x.last {lines+=try x.apply(&n,reach,timed:timed,keeps:&keeps)}
        if !gaps.isEmpty {
            if n.clips.isEmpty {lines.append("Oś będzie pusta")}
            else {for l in n.layers where p.layers.contains(where:{$0.id==l.id}) && p.visible(l) != nil && n.visible(l)==nil {lines.append((l.kind == .video ? "Przebitka ":"Dźwięk ")+(p.numbers[l.id] ?? "")+" • wypadnie za koniec filmu")}}
        }
        guard gone.isDisjoint(with:heard),gone.isDisjoint(with:paced) else {throw Failure.message("Ten sam dźwięk jest w tej propozycji usuwany i zmieniany.")}
        names=Dictionary((added.map{$0.0}+tunes.map{$0.0}+filmed).map{($0.label,$0.clip.name)},uniquingKeysWith:{a,_ in a}).merging(known){a,_ in a}
        self.keeps=keeps;n.tidyTeams();n.tidyWays()
        delivery=changes.compactMap{c->Delivery? in if case .more(.delivery(let e))=c {return e.to};return nil}.last
        guard n != p || !keeps.isEmpty || delivery != nil else {throw Failure.message("Te ustawienia już obowiązują. Nie ma czego zmieniać.")}
        guard !n.breaks(p) else {throw Failure.message("Ta propozycja zmienia coś na zablokowanej ścieżce. Pomiń te elementy albo poproś użytkownika, żeby kliknął kłódkę przy ścieżce.")}
        try n.validate()
        base=p;result=n;self.lines=lines;self.changes=changes;self.reach=reach
        self.title=Proposal.text(title,80);self.reason=Proposal.text(reason,600)
        guard !self.title.isEmpty else {throw Failure.message("Podaj krótki tytuł propozycji.")}
    }
    // Changes under the names of the tiles they belong to. A place has no tiles inside, so there they stand alone.
    static func differences(_ a:Grade,_ b:Grade,inside:Bool=false)->[String] {
        var d:[String]=[],on:[Tile:[String]]=[:]
        for (name,key) in GradeText.simple where abs(a[keyPath:key]-b[keyPath:key])>0.0001 {on[.of(key),default:[]].append(name.replacingOccurrences(of:"swiatla",with:"światła").replacingOccurrences(of:"odcien",with:"odcień")+" "+number(a[keyPath:key])+" → "+number(b[keyPath:key]))}
        if abs(a.haze-b.haze)>0.0001 {on[.light,default:[]].append("zamglenie "+Blur.percent(a.haze)+" → "+Blur.percent(b.haze))}
        for (name,key) in GradeText.noise where abs(a[keyPath:key]-b[keyPath:key])>0.0001 {on[.source,default:[]].append((name=="szum_jasnosci" ? "odszumianie jasności ":"odszumianie barwy ")+Blur.percent(a[keyPath:key])+" → "+Blur.percent(b[keyPath:key]))}
        for (name,key) in GradeText.wheels where a[keyPath:key] != b[keyPath:key] {on[.colours,default:[]].append("koło "+name.replacingOccurrences(of:"swiatla",with:"światła").replacingOccurrences(of:"srednie",with:"średnie"))}
        for (name,key) in GradeText.curves where a[keyPath:key] != b[keyPath:key] {on[.colours,default:[]].append("krzywa "+name.uppercased())}
        for k in HueCurves.Kind.allCases where (a.hues ?? HueCurves())[k] != (b.hues ?? HueCurves())[k] {on[.colours,default:[]].append("krzywa barw "+k.title.lowercased()+((b.hues ?? HueCurves())[k].isEmpty ? " usunięta":""))}
        for i in 0..<8 {
            let x=a.bands.isEmpty ? Band():a.bands[i],y=b.bands.isEmpty ? Band():b.bands[i]
            let parts=[("odcień",x.hue,y.hue),("nasycenie",x.saturation,y.saturation),("jasność",x.light,y.light)].filter{abs($0.1-$0.2)>0.0001}
            if !parts.isEmpty {on[.colours,default:[]].append(Bands.names[i].lowercased()+": "+parts.map{$0.0+" "+number($0.1)+" → "+number($0.2)}.joined(separator:" i "))}
        }
        for (name,key,_) in GradeText.finish where abs(a[keyPath:key]-b[keyPath:key])>0.0001 {on[.look,default:[]].append(name.replacingOccurrences(of:"wielkosc_",with:"wielkość ")+" "+Blur.percent(a[keyPath:key])+" → "+Blur.percent(b[keyPath:key]))}
        if a.profile != b.profile {on[.source,default:[]].append(b.profile.map{"profil "+$0.title} ?? "bez profilu nagrania")}
        if a.inputLut != b.inputLut {on[.source,default:[]].append(b.inputLut.map{"tabela od producenta „"+Luts.title($0)+"”"} ?? "bez tabeli od producenta")}
        if a.lut != b.lut {on[.look,default:[]].append(b.lut.map{"LUT „"+Luts.title($0)+"” "+Blur.percent(b.lutAmount)} ?? "bez LUT")}
        else if abs(a.lutAmount-b.lutAmount)>0.0001 {on[.look,default:[]].append("siła LUT "+Blur.percent(a.lutAmount)+" → "+Blur.percent(b.lutAmount))}
        if inside {return Tile.allCases.flatMap{on[$0] ?? []}}
        if (a.exact==true) != (b.exact==true) {d.append(b.exact==true ? "włączone dokładne jasności":"wyłączone dokładne jasności")}
        for t in Tile.allCases {
            if t == .look {
                d+=places(a,b)
                // New places at the end of the row are no change of the order.
                if a.moves.filter({$0 != .place}) != b.moves.filter({$0 != .place}) || a.reordered != b.reordered || (b.flow != nil && a.flow != b.flow) {
                    var k = -1;let names=b.moves.map{(m:Move)->String in if let t=m.tile {return t.title};k+=1;return b.masks[k].name.map{"„"+$0+"”"} ?? "miejsce \(k+1)"}
                    d.append(b.reordered ? "nowa kolejność kafelków: "+names.joined(separator:", "):"zwykła kolejność kafelków")
                }
            }
            if a.works(t) != b.works(t) {d.append(b.works(t) ? "włączony kafelek "+t.title:"wyłączony kafelek "+t.title)}
            if let all=on[t] {d.append(t.title+": "+all.joined(separator:" i ")+(b.works(t) ? "":" (kafelek jest wyłączony, nic się nie zmieni)"))}
        }
        return d
    }
    // Which place of the later list came from which place of the earlier one.
    static func pairs(_ a:[Mask],_ b:[Mask])->[(Int?,Int?)] {
        var gone=Set<Int>(),need=a.count-b.count
        for i in a.indices where need>0 && !b.contains(where:{$0==a[i] || ($0.name != nil && $0.name==a[i].name)}) {gone.insert(i);need-=1}
        for i in a.indices.reversed() where need>0 && !gone.contains(i) {gone.insert(i);need-=1}
        let left=a.indices.filter{!gone.contains($0)}
        return b.indices.map{($0<left.count ? left[$0]:nil,$0)}+gone.sorted().map{($0,nil)}
    }
    private static func places(_ a:Grade,_ b:Grade)->[String] {
        var d:[String]=[]
        func tag(_ i:Int,_ m:Mask)->String {m.name.map{"„"+$0+"”"} ?? "\(i+1) ("+m.words+")"}
        for (i,j) in pairs(a.masks,b.masks) {
            guard let j else {if let i {d.append("usunięte miejsce "+tag(i,a.masks[i]))};continue}
            let y=b.masks[j],x=i.map{a.masks[$0]}
            if x==y {continue}
            var parts:[String]=[]
            if let x {
                if x.off != y.off {parts.append(y.off ? "wyłączone":"włączone")}
                if x.areas != y.areas || x.outside != y.outside {parts.append("nowe położenie lub kształt")}
                if x.name != y.name {parts.append("nowa nazwa")}
            } else if y.name != nil {parts.append(y.words)}
            parts+=differences(x?.grade ?? Grade(),y.grade,inside:true)
            d.append((x==nil ? "nowe miejsce ":"miejsce ")+tag(j,y)+(parts.isEmpty ? "":": "+parts.joined(separator:" i ")))
        }
        return d
    }
}
// Names of grade settings in the assistant's language.
enum GradeText {
    static let simple:[(String,WritableKeyPath<Grade,Double>)]=[("ekspozycja",\.exposure),("temperatura",\.temperature),("odcien",\.tint),("kontrast",\.contrast),("swiatla",\.highlights),("cienie",\.shadows),("nasycenie",\.saturation)]
    static let noise:[(String,WritableKeyPath<Grade,Double>)]=[("szum_jasnosci",\.quiet),("szum_barwy",\.quietColour)]
    static let wheels:[(String,WritableKeyPath<Grade,Wheel>)]=[("cienie",\.lift),("srednie",\.gamma),("swiatla",\.gain)]
    static let curves:[(String,WritableKeyPath<Grade,[Dot]>)]=[("rgb",\.master),("r",\.red),("g",\.green),("b",\.blue)]
    static let finish:[(String,WritableKeyPath<Grade,Double>,ClosedRange<Double>)]=[("winieta",\.vignette,-1...1),("wielkosc_winiety",\.vignetteSize,0...1),("ziarno",\.grain,0...1),("wielkosc_ziarna",\.grainSize,0...1),("wyostrzenie",\.sharp,0...1)]
    // Moments of clicks are seconds of the clip, when it is given.
    static func write(_ g:Grade,luts:LutShelf=LutShelf(),clip:Clip?=nil)->[String:Any] {
        var d:[String:Any]=[:]
        for (n,k) in simple {d[n]=Assistant.round(g[keyPath:k])}
        var w:[String:Any]=[:]
        for (n,k) in wheels where g[keyPath:k] != Wheel() {let v=g[keyPath:k];w[n]=["x":Assistant.round(v.x),"y":Assistant.round(v.y),"poziom":Assistant.round(v.level)]}
        if !w.isEmpty {d["kola"]=w}
        var c:[String:Any]=[:]
        for (n,k) in curves where !g[keyPath:k].isEmpty {c[n]=g[keyPath:k].map{[Assistant.round($0.x),Assistant.round($0.y)]}}
        if !c.isEmpty {d["krzywe"]=c}
        if let h=g.hues {
            var e:[String:Any]=[:]
            for k in HueCurves.Kind.allCases where !h[k].isEmpty {e[k.rawValue]=h[k].map{(p:Dot)->[Double] in [k.round ? (p.x*3600).rounded()/10:Assistant.round(p.x),Assistant.round(p.y*2-1)]}}
            d["krzywe_barw"]=e
        }
        var b:[String:Any]=[:]
        for (i,v) in g.bands.enumerated() where v != Band() {b[Bands.keys[i]]=["odcien":Assistant.round(v.hue),"nasycenie":Assistant.round(v.saturation),"jasnosc":Assistant.round(v.light)]}
        if !b.isEmpty {d["barwy"]=b}
        if !g.masks.isEmpty {d["maski"]=g.masks.map{write($0,clip:clip)}}
        for (n,k,_) in finish where g[keyPath:k] != Grade()[keyPath:k] {d[n]=Assistant.round(g[keyPath:k])}
        for (n,k) in noise where g[keyPath:k]>0 {d[n]=Assistant.round(g[keyPath:k])}
        if g.haze>0 {d["zamglenie"]=Assistant.round(g.haze)}
        if let p=g.profile {d["profil"]=p.word}
        if let o=g.off {d["wylaczone"]=o.map{$0.rawValue}}
        if let f=g.flow {d["kolejnosc"]=f.map{$0.rawValue}}
        if g.exact==true {d["dokladne_jasnosci"]=true}
        if let l=g.inputLut {d["lut_wejsciowy"]=luts.label(l) ?? "ustawiony przez użytkownika"}
        if let l=g.lut {d["lut"]=luts.label(l) ?? "ustawiony przez użytkownika";d["sila_lut"]=Assistant.round(g.lutAmount)}
        return d
    }
    // One shape as it was always written. What came later is written only where it is used.
    static func told(_ all:[Quest.Click],_ clip:Clip?)->[[String:Any]] {
        all.map{(c:Quest.Click)->[String:Any] in
            let points=c.touches.map{(p:ObjectFinder.Touch)->[String:Any] in var q:[String:Any]=["x":Assistant.round(p.x),"y":Assistant.round(p.y)];if !p.inside {q["odejmij"]=true};return q}
            return ["t":Assistant.round(clip?.moment(of:c.t) ?? c.t),"punkty":points]
        }
    }
    static func write(_ a:Area,clip:Clip?=nil)->[String:Any] {
        var d:[String:Any]=["typ":a.kind.word,"odwroc":a.invert]
        if let c=a.points {d["punkty"]=c.map{(c:Corner)->[String:Any] in var q:[String:Any]=["x":Assistant.round(a.x+c.x*a.width),"y":Assistant.round(a.y+c.y*a.height)];if c.round {q["luk"]=true};return q}}
        if a.drawn {for (n,k) in places where a.kind == .path ? ["kat","miekkosc"].contains(n):a.kind == .oval || !["szerokosc","wysokosc"].contains(n) {d[n]=Assistant.round(a[keyPath:k])}}
        if let t=a.tone {d["barwa"]=["odcien":Assistant.round(t.hue),"zakres":Assistant.round(t.width),"nasycenie":[Assistant.round(t.dull),Assistant.round(t.vivid)],"jasnosc":[Assistant.round(t.dark),Assistant.round(t.bright)],"miekkosc":Assistant.round(t.soft)] as [String:Any]}
        if let c=a.clicks {d["klikniecia"]=told(c,clip)}
        if let b=a.band {d["glebia"]=["od":Assistant.round(b.from),"do":Assistant.round(b.to),"miekkosc":Assistant.round(b.soft)] as [String:Any]}
        if let b=a.blur {d["rozmycie"]=Assistant.round(b)}
        if a.follow==true {d["sledz"]=true}
        if a.track != nil {d["wlasny_slad"]=true}
        if let j=a.join {d["laczenie"]=j.word}
        return d
    }
    static func write(_ m:Mask,clip:Clip?=nil)->[String:Any] {
        var d=write(m.first,clip:clip)
        if let n=m.name {d["nazwa"]=n}
        if !m.more.isEmpty {d["ksztalty"]=m.more.map{(a:Area)->[String:Any] in var x=write(a,clip:clip);x["laczenie"]=(a.join ?? .add).word;return x}}
        if m.off {d["wlaczone"]=false}
        if m.outside {d["odwroc_calosc"]=true}
        var g=write(m.grade);for (n,_) in simple where g[n] as? Double==0 {g[n]=nil}
        d["korekcja"]=g;return d
    }
    static let places:[(String,WritableKeyPath<Area,Double>)]=[("x",\.x),("y",\.y),("szerokosc",\.width),("wysokosc",\.height),("kat",\.angle),("miekkosc",\.soft)]
    static func limits(_ n:String)->ClosedRange<Double> {n=="kat" ? -180...180:(["szerokosc","wysokosc"].contains(n) ? 0.05...2:0...1)}
    private static func flag(_ v:Any,_ n:String) throws->Bool {guard let on=v as? NSNumber,CFGetTypeID(on)==CFBooleanGetTypeID() else {throw Failure.message("Pole \(n): true albo false.")};return on.boolValue}
    static func tone(_ raw:Any?) throws->Tone {
        guard let d=raw as? [String:Any],d["odcien"] != nil,d.keys.allSatisfy(["odcien","zakres","nasycenie","jasnosc","miekkosc"].contains) else {throw Failure.message("Pole barwa: odcien w stopniach 0–360, zakres 5–360, nasycenie i jasnosc jako [od, do], miekkosc.")}
        var t=Tone();t.hue=try Assistant.number(d["odcien"],"odcien",0...360)
        if let v=d["zakres"] {t.width=try Assistant.number(v,"zakres",5...360)}
        if let v=d["miekkosc"] {t.soft=try Assistant.number(v,"miekkosc",0...1)}
        func span(_ n:String) throws->(Double,Double)? {
            guard let raw=d[n] else {return nil}
            guard let l=raw as? [Any],l.count==2 else {throw Failure.message("Pole \(n) w barwa: dwie liczby od 0 do 1, np. [0.1, 1].")}
            let a=try Assistant.number(l[0],n,0...1),b=try Assistant.number(l[1],n,0...1);guard a<=b else {throw Failure.message("Pole \(n) w barwa: pierwsza liczba nie może być większa od drugiej.")};return (a,b)
        }
        if let (a,b)=try span("nasycenie") {t.dull=a;t.vivid=b}
        if let (a,b)=try span("jasnosc") {t.dark=a;t.bright=b}
        return t
    }
    // The first shape is written in the fields of the mask itself, the others in ksztalty.
    private static let lacks="Maska ma pola typ ("+Area.Kind.allCases.map{$0.word}.joined(separator:", ")+") i korekcja."
    private static func clicks(_ raw:Any,_ clip:Clip?) throws->[Quest.Click] {
        let rule="Pole klikniecia: do \(Quest.clicks) chwil, każda z polem t (sekunda ujęcia) i listą punkty z polami x i y w ułamkach obrazu. W każdej chwili co najmniej jeden punkt bez odejmij."
        guard let l=raw as? [[String:Any]],(1...Quest.clicks).contains(l.count) else {throw Failure.message(rule)}
        var all:[Quest.Click]=[]
        for d in l {
            guard d.keys.allSatisfy(["t","punkty"].contains),let some=d["punkty"] as? [[String:Any]],(1...Quest.touches).contains(some.count),some.allSatisfy({$0.keys.allSatisfy(["x","y","odejmij"].contains)}) else {throw Failure.message(rule)}
            let t=try Assistant.number(d["t"],"t",0...(clip?.length ?? 360000))
            let touches=try some.map{(p:[String:Any])->ObjectFinder.Touch in
                let out=try p["odejmij"].map{try flag($0,"odejmij")} ?? false
                return ObjectFinder.Touch(x:try Assistant.number(p["x"],"x",0...1),y:try Assistant.number(p["y"],"y",0...1),inside:!out)
            }
            all.append(Quest.Click(t:clip?.source(at:t) ?? t,touches:touches))
        }
        all.sort{$0.t<$1.t};guard Quest(kind:.object,clicks:all).valid else {throw Failure.message(rule)}
        return all
    }
    private static func band(_ raw:Any) throws->DepthBand {
        guard let d=raw as? [String:Any],d.keys.allSatisfy(["od","do","miekkosc"].contains) else {throw Failure.message("Pole glebia ma pola od, do i miekkosc, od 0 do 1.")}
        var b=DepthBand()
        if let v=d["od"] {b.from=try Assistant.number(v,"od",0...1)}
        if let v=d["do"] {b.to=try Assistant.number(v,"do",0...1)}
        if let v=d["miekkosc"] {b.soft=try Assistant.number(v,"miekkosc",0...1)}
        guard b.valid else {throw Failure.message("Pole glebia: od nie może być większe od do.")};return b
    }
    static func area(_ d:[String:Any],besides:[String],clip:Clip?=nil) throws->Area {
        guard let t=d["typ"] as? String,let kind=Area.Kind.allCases.first(where:{$0.word==t}) else {throw Failure.message(lacks)}
        var a=Area.fresh(kind)
        if kind == .colour {a.tone=try tone(d["barwa"])}
        if kind == .path {a=try drawn(d["punkty"])}
        // The track itself stays with the clip. Here it is only said that the shape keeps the one it has.
        for (n,v) in d where n != "typ" && !besides.contains(n) && !(kind == .colour && n=="barwa") && !(kind == .path && n=="punkty") && n != "wlasny_slad" {
            if n=="klikniecia",kind == .object {a.clicks=try clicks(v,clip)}
            else if n=="glebia",kind == .depth {a.band=try band(v)}
            else if n=="odwroc" {a.invert=try flag(v,n)}
            else if n=="sledz",a.drawn {a.follow=try flag(v,n) ? true:nil}
            else if n=="rozmycie",!a.drawn {a.blur=try Assistant.number(v,n,0...1)}
            else if a.drawn,let (_,k)=places.first(where:{$0.0==n}),kind == .path ? ["kat","miekkosc"].contains(n):kind == .oval || !["szerokosc","wysokosc"].contains(n) {a[keyPath:k]=try Assistant.number(v,n,limits(n))}
            else {throw Failure.message("Nieznane pole maski „"+String(n.prefix(20))+"” dla typu \(t).")}
        }
        return a
    }
    private static func drawn(_ raw:Any?) throws->Area {
        guard let l=raw as? [[String:Any]],(Corner.least...Corner.most).contains(l.count),l.allSatisfy({$0.keys.allSatisfy(["x","y","luk"].contains)}) else {throw Failure.message("Typ rysowany potrzebuje pola punkty: od \(Corner.least) do \(Corner.most) punktów z polami x i y, a przy krzywej także luk: true.")}
        let all=try l.map{(x:try Assistant.number($0["x"],"x",-0.5...1.5),y:try Assistant.number($0["y"],"y",-0.5...1.5),round:try $0["luk"].map{try flag($0,"luk")} ?? false)}
        let a=Area.path(all,CGSize(width:1600,height:900));guard a.valid else {throw Failure.message("Punkty kształtu leżą zbyt blisko siebie albo za daleko od obrazu.")};return a
    }
    // A shape written anew is still the same shape of the same place, so it keeps its points' numbers and its track.
    private static func keep(_ m:Mask,_ d:[String:Any],_ n:Int,_ old:[Mask],_ clip:Clip?) throws->Mask {
        var m=m;let was=old.first{$0.name != nil && $0.name==m.name} ?? (old.indices.contains(n) ? old[n]:nil),raw=[d]+((d["ksztalty"] as? [[String:Any]]) ?? [])
        var all=m.areas
        for k in all.indices {
            let o=was.flatMap{$0.areas.indices.contains(k) && $0.areas[k].kind==all[k].kind ? $0.areas[k]:nil}
            if let p=o?.points,p.count==all[k].points?.count {for i in p.indices {all[k].points![i].n=p[i].n}}
            // The same clicks, exactly as they were, need no new search.
            if all[k].kind == .object {
                if let c=o?.clicks,raw[k]["klikniecia"].map({NSDictionary(dictionary:["k":$0])==NSDictionary(dictionary:["k":told(c,clip)])}) ?? true {all[k].clicks=c}
                guard all[k].clicks != nil else {throw Failure.message("Typ obiekt potrzebuje pola klikniecia: chwila t i punkty x, y na obiekcie.")}
            }
            if let v=raw[k]["wlasny_slad"],try flag(v,"wlasny_slad") {
                guard all[k].follow != true,let t=o?.track else {throw Failure.message("Pole wlasny_slad tylko podtrzymuje ślad, który kształt już ma. Nowy nada zmiana sledzenie z polami slad, maska i ksztalt.")}
                all[k].track=t
            }
        }
        m.first=all[0];m.more=Array(all.dropFirst());return m
    }
    static func mask(_ d:[String:Any],clip:Clip?=nil) throws->Mask {
        guard let g=d["korekcja"] as? [String:Any] else {throw Failure.message(lacks)}
        var m=Mask(try area(d,besides:["korekcja","nazwa","wlaczone","odwroc_calosc","ksztalty"],clip:clip))
        if let v=d["nazwa"] {guard let s=v as? String else {throw Failure.message("Pole nazwa: krótki tekst, np. Niebo.")};m.name=Mask.named(s)}
        if let v=d["wlaczone"] {m.off=try !flag(v,"wlaczone")}
        if let v=d["odwroc_calosc"] {m.outside=try flag(v,"odwroc_calosc")}
        if let v=d["ksztalty"] {
            guard let l=v as? [[String:Any]],l.count<Area.most else {throw Failure.message("Pole ksztalty: najwyżej \(Area.most-1) dalsze kształty.")}
            m.more=try l.map{x in
                guard let w=x["laczenie"] as? String,let j=Area.Join.allCases.first(where:{$0.word==w}) else {throw Failure.message("Każdy z ksztalty ma pole laczenie: dodaj, odejmij albo wspolna.")}
                var a=try area(x,besides:["laczenie"],clip:clip);a.join=j;return a
            }
        }
        guard g["maski"]==nil else {throw Failure.message("Maska nie może zawierać kolejnych masek.")}
        guard (finish.map{$0.0}+["lut","sila_lut","profil","lut_wejsciowy","wylaczone","zamglenie","kolejnosc","dokladne_jasnosci"]+noise.map{$0.0}).allSatisfy({g[$0]==nil}) else {throw Failure.message("Odszumianie, zamglenie, winieta, ziarno, profil, LUT, kolejność i dokładne jasności działają na cały kadr, nie w masce.")}
        if !g.isEmpty {m.grade=try read(g,over:Grade())}
        return m
    }
    // Settings left out keep their present value.
    static func read(_ raw:Any?,over old:Grade,luts:LutShelf=LutShelf(),clip:Clip?=nil) throws->Grade {
        guard let d=raw as? [String:Any],!d.isEmpty else {throw Failure.message("Brak ustawień w polu korekcja.")}
        var g=old
        // The LUT first: a new one starts at full strength unless told otherwise.
        if let v=d["lut"] {
            guard let label=v as? String else {throw Failure.message("Pole lut: oznaczenie z odczytaj_luty, np. L1, albo „brak”.")}
            if label.lowercased()=="brak" {g.lut=nil;g.lutAmount=1}
            else if let i=luts.items.first(where:{$0.label.lowercased()==label.lowercased()}) {if old.lut.map({LutShelf.tag($0) != LutShelf.tag(i.path)}) ?? true {g.lut=i.path;g.lutAmount=1}}
            else {throw Failure.message("Nie ma LUT „"+String(label.prefix(12))+"”. Sprawdź odczytaj_luty.")}
        }
        if let v=d["profil"] {
            guard let w=v as? String,w=="brak" || Profile.allCases.contains(where:{$0.word==w}) else {throw Failure.message("Pole profil: apple_log, apple_log_2, d_log albo brak. D-Log M nie ma profilu: użyj lut_wejsciowy z tabelą producenta.")}
            g.profile=Profile.allCases.first{$0.word==w}
            if g.profile != nil {g.inputLut=nil}
        }
        if let v=d["lut_wejsciowy"] {
            guard let label=v as? String else {throw Failure.message("Pole lut_wejsciowy: oznaczenie z odczytaj_luty, np. L1, albo „brak”.")}
            if label.lowercased()=="brak" {g.inputLut=nil}
            else if let i=luts.items.first(where:{$0.label.lowercased()==label.lowercased()}) {
                guard d["profil"]==nil || d["profil"] as? String=="brak" else {throw Failure.message("Podaj profil albo lut_wejsciowy, nie oba naraz.")}
                g.profile=nil;if old.inputLut.map({LutShelf.tag($0) != LutShelf.tag(i.path)}) ?? true {g.inputLut=i.path}
            } else {throw Failure.message("Nie ma LUT „"+String(label.prefix(12))+"”. Sprawdź odczytaj_luty.")}
        }
        if let v=d["sila_lut"] {
            guard g.lut != nil else {throw Failure.message("Pole sila_lut działa tylko z LUT. Podaj też lut.")}
            g.lutAmount=try Assistant.number(v,"sila_lut",0...1)
        }
        for (name,v) in d where !["lut","sila_lut","profil","lut_wejsciowy","kolejnosc"].contains(name) {
            if let (_,k,limit)=finish.first(where:{$0.0==name}) {g[keyPath:k]=try Assistant.number(v,name,limit)}
            else if let (_,k)=noise.first(where:{$0.0==name}) {g[keyPath:k]=try Assistant.number(v,name,0...1)}
            else if name=="dokladne_jasnosci" {g.exact=try flag(v,name) ? true:nil}
            else if name=="zamglenie" {g.haze=try Assistant.number(v,name,0...1)}
            else if let (_,k)=simple.first(where:{$0.0==name}) {
                let limit=name=="ekspozycja" ? 4.0:1.0
                g[keyPath:k]=try Assistant.number(v,name,-limit...limit)
            } else if name=="kola",let all=v as? [String:Any] {
                for (part,raw) in all {
                    guard let (_,k)=wheels.first(where:{$0.0==part}),let m=raw as? [String:Any],m.keys.allSatisfy(["x","y","poziom"].contains) else {throw Failure.message("Koła: cienie, srednie, swiatla z polami x, y, poziom.")}
                    var w=g[keyPath:k]
                    if let x=m["x"] {w.x=try Assistant.number(x,"x",-1...1)}
                    if let y=m["y"] {w.y=try Assistant.number(y,"y",-1...1)}
                    if let l=m["poziom"] {w.level=try Assistant.number(l,"poziom",-1...1)}
                    g[keyPath:k]=w
                }
            } else if name=="barwy",let all=v as? [String:Any] {
                for (part,raw) in all {
                    guard let i=Bands.keys.firstIndex(of:part),let m=raw as? [String:Any],m.keys.allSatisfy(["odcien","nasycenie","jasnosc"].contains) else {throw Failure.message("Barwy: "+Bands.keys.joined(separator:", ")+" z polami odcien, nasycenie, jasnosc.")}
                    let h=try m["odcien"].map{try Assistant.number($0,"odcien",-1...1)},s=try m["nasycenie"].map{try Assistant.number($0,"nasycenie",-1...1)},l=try m["jasnosc"].map{try Assistant.number($0,"jasnosc",-1...1)}
                    g.bands=Bands.set(g.bands,i){if let h {$0.hue=h};if let s {$0.saturation=s};if let l {$0.light=l}}
                }
            } else if name=="maski" {
                guard let list=v as? [[String:Any]],list.count<=Mask.most else {throw Failure.message("Pole maski: lista do \(Mask.most) masek.")}
                var left=old.masks.map{($0,NSDictionary(dictionary:write($0,clip:clip)))}
                g.masks=try list.enumerated().map{n,d in
                    // A mask sent back unchanged keeps the user's exact values, without rounding.
                    if let i=left.firstIndex(where:{$0.1==NSDictionary(dictionary:d)}) {return left.remove(at:i).0}
                    return try keep(mask(d,clip:clip),d,n,old.masks,clip)
                }
                func deep(_ g:Grade)->Bool {g.masks.contains{$0.areas.contains{$0.kind == .depth}}}
                guard !deep(g) || deep(old) || DepthShelf.shared.ready else {throw Failure.message("Typ glebia wymaga modelu, którego użytkownik jeszcze nie pobrał. Może to zrobić sam: miejsce „Głębia” w zakładce Kolor.")}
                guard g.shapes<=Mask.shapes else {throw Failure.message("Wszystkie maski ujęcia mogą mieć razem najwyżej \(Mask.shapes) kształtów.")}
                // Places of an older project keep their order. New ones come after the colours of the whole picture.
                if old.masks.isEmpty {g.order=g.masks.isEmpty ? nil:.after} else if g.masks.isEmpty {g.order=nil}
                g.tidyFlow()
            } else if name=="wylaczone" {
                guard let list=v as? [String],list.allSatisfy({Tile(rawValue:$0) != nil}) else {throw Failure.message("Pole wylaczone: lista z nagranie, biel, swiatlo, barwy, wyglad. Pusta włącza wszystkie.")}
                let all=Tile.allCases.filter{list.contains($0.rawValue)};g.off=all.isEmpty ? nil:all
            } else if name=="krzywe_barw",let all=v as? [String:Any] {
                var h=g.hues ?? HueCurves()
                for (part,raw) in all {
                    guard let k=HueCurves.Kind(rawValue:part),let list=raw as? [[Any]],list.isEmpty || ((k.round ? 1:2)...16).contains(list.count),list.allSatisfy({$0.count==2}) else {throw Failure.message("Krzywe barw: "+HueCurves.Kind.allCases.map{$0.rawValue}.joined(separator:", ")+" jako lista do 16 punktów [miejsce, zmiana]. Pusta lista usuwa krzywą.")}
                    h[k]=try list.map{Dot(x:try Assistant.number($0[0],part,0...(k.round ? 360:1))/(k.round ? 360:1),y:(try Assistant.number($0[1],part,-1...1)+1)/2)}.sorted{$0.x<$1.x}
                }
                g.hues=h.empty ? nil:h
            } else if name=="krzywe",let all=v as? [String:Any] {
                for (part,raw) in all {
                    guard let (_,k)=curves.first(where:{$0.0==part}),let list=raw as? [[Any]],list.isEmpty || (2...16).contains(list.count),list.allSatisfy({$0.count==2}) else {throw Failure.message("Krzywe: rgb, r, g, b jako lista 2–16 punktów [x, y].")}
                    g[keyPath:k]=try list.map{Dot(x:try Assistant.number($0[0],"x",0...1),y:try Assistant.number($0[1],"y",0...1))}.sorted{$0.x<$1.x}
                }
            } else {throw Failure.message("Nieznane ustawienie „"+String(name.prefix(20))+"”.")}
        }
        // Last, because it speaks of the places as they are now.
        if let v=d["kolejnosc"] {
            let words=(v as? [String])?.map{Move(rawValue:$0)}
            guard let all=words?.compactMap({$0}),all.count==words?.count,g.arrange(all) else {throw Failure.message("Pole kolejnosc: każde z biel, swiatlo i barwy raz oraz słowo miejsce tyle razy, ile jest masek (\(g.masks.count)). Pusta lista przywraca zwykłą kolejność. Nagranie jest zawsze pierwsze, a wygląd ostatni.")}
        }
        return g
    }
    // Start, end and points of one clip. Without the end, a clip that changes over time gets the same settings everywhere.
    // Points are given in seconds of the clip and replace the ones that were there.
    static func tint(_ start:Any?,_ end:Any?,points:Any?=nil,clip:Clip?=nil,over old:Tint,luts:LutShelf) throws->Tint {
        guard start != nil || end != nil || points != nil else {throw Failure.message("Brak ustawień w polu korekcja.")}
        let from=try start.map{try read($0,over:old.from,luts:luts,clip:clip)} ?? old.from
        func other(_ raw:Any?,_ field:String) throws->Grade {
            guard let d=raw as? [String:Any],d["lut"]==nil,d["profil"]==nil,d["lut_wejsciowy"]==nil else {throw Failure.message("LUT jest wspólny dla całego ujęcia. W \(field) możesz zmienić tylko sila_lut.")}
            let g=try d.isEmpty ? from:read(d,over:from,luts:luts,clip:clip)
            guard g.matches(from) else {throw Failure.message("W \(field) podaj tyle samo masek tego samego typu co na początku. Mogą mieć inne miejsce i ustawienia, ale tę samą barwę, nazwę i te same kafelki.")}
            return g
        }
        var mid=try old.mid.map{Shade(at:$0.at,grade:try start==nil ? $0.grade:read(start,over:$0.grade,luts:luts,clip:clip))}
        if let points {
            guard let clip,let list=points as? [[String:Any]],list.count<=Clip.mostShades,list.allSatisfy({$0.keys.allSatisfy(["t","korekcja"].contains)}) else {throw Failure.message("Pole korekcja_punkty: lista do \(Clip.mostShades) punktów z polami t i korekcja.")}
            let all=try list.map{(try Assistant.number($0["t"],"t",0...360000),try other($0["korekcja"],"korekcja_punkty"))}.sorted{$0.0<$1.0},times=[0]+all.map{$0.0}+[clip.length]
            guard zip(times,times.dropFirst()).allSatisfy({$1-$0>=Clip.shadeGap-0.0005}) else {throw Failure.message(String(format:"Punkty koloru muszą leżeć wewnątrz ujęcia, które trwa %.3f s, co najmniej 0,1 s od siebie i od brzegów. Początek ustawia korekcja, a koniec korekcja_koniec.",clip.length))}
            mid=all.map{Shade(at:clip.source(at:$0.0),grade:$0.1)}
        }
        // Without its own end, colour stays as it is in the last point.
        let to=try end.map{try other($0,"korekcja_koniec")} ?? old.to.map{was in try start.map{try read($0,over:was,luts:luts,clip:clip)} ?? was} ?? mid.last?.grade
        guard let to else {return Tint(from:from)}
        return to==from && mid.allSatisfy{$0.grade==from} ? Tint(from:from):Tint(from:from,to:to,mid:mid)
    }
}
extension Project {
    // One name for the user, on the timeline, and for the assistant: 1, 2… clips, P1… overlays, D1… separate sounds.
    var numbers:[UUID:String] {
        var d:[UUID:String]=[:],over=0,sound=0
        for (i,c) in clips.enumerated() {d[c.id]=String(i+1)}
        for l in layers {
            if l.kind == .video {over+=1;d[l.id]="P\(over)"} else {sound+=1;d[l.id]="D\(sound)"}
        }
        return d
    }
}
