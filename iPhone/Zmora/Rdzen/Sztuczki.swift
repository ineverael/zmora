import Foundation

// An effect on one clip. Everything is worked out on this computer, the same in the preview and in the film.
struct Trick:Codable,Hashable {
    enum Group:String,CaseIterable {
        case weather,person,motion,accent,style
        var title:String {
            switch self {
            case .weather:return tr("Pogoda")
            case .person:return tr("Osoba i tło")
            case .motion:return tr("Ruch")
            case .accent:return tr("Akcenty")
            case .style:return tr("Styl obrazu")
            }
        }
    }
    enum Kind:String,Codable,CaseIterable {
        case snow,rain,fog,lightning,rays
        case soft,solo
        case shake,push,punch
        case flash,glitch,strobe,negative,echo
        case film,comic,pixels,kaleidoscope,mirror,cloud,ascii,xray,bones
        var word:String {
            ["snieg","deszcz","mgla","blyskawica","promienie","rozmyte_tlo","kolorowa_osoba","trzesienie","najazd","uderzenie","blysk","glitch","stroboskop","negatyw","echo","film_8mm","komiks","piksele","kalejdoskop","lustro","chmura_punktow","kolorowe_ascii","rentgen","rentgen_osoby"][Kind.allCases.firstIndex(of:self)!]
        }
        var title:String {
            switch self {
            case .snow:return tr("Śnieg");case .rain:return tr("Deszcz");case .fog:return tr("Mgła i dym");case .lightning:return tr("Błyskawica");case .rays:return tr("Promienie światła")
            case .soft:return tr("Rozmyte tło");case .solo:return tr("Kolorowa osoba")
            case .shake:return tr("Trzęsienie kamery");case .push:return tr("Szybki najazd");case .punch:return tr("Uderzenie obrazu")
            case .flash:return tr("Błysk");case .glitch:return tr("Glitch");case .strobe:return tr("Stroboskop");case .negative:return tr("Negatyw");case .echo:return tr("Echo ruchu")
            case .film:return tr("Stary film 8 mm");case .comic:return tr("Komiks");case .pixels:return tr("Piksele");case .kaleidoscope:return tr("Kalejdoskop");case .mirror:return tr("Lustro")
            case .cloud:return tr("Chmura punktów");case .ascii:return tr("Kolorowe ASCII")
            case .xray:return tr("Rentgen");case .bones:return tr("Rentgen osoby")
            }
        }
        var group:Group {
            switch self {
            case .snow,.rain,.fog,.lightning,.rays:return .weather
            case .soft,.solo:return .person
            case .shake,.push,.punch:return .motion
            case .flash,.glitch,.strobe,.negative,.echo:return .accent
            default:return .style
            }
        }
        // Lies in the air, so it can go behind a person.
        var airy:Bool {self == .snow || self == .rain || self == .fog}
        // Has a side: wind, or where the light comes from.
        var sided:Bool {airy || self == .rays}
        // Can happen at chosen moments. The first group also works over the whole clip.
        var timed:Bool {[.shake,.glitch,.negative,.lightning,.xray,.bones].contains(self) || short}
        // Without moments it happens once, at the start of the clip.
        var short:Bool {[.push,.punch,.flash].contains(self)}
        // Half of a negative over the picture is only grey.
        var usual:Double {self == .negative ? 1:self == .snow || self == .rain || self == .cloud ? 0.6:self == .ascii ? 0.4:self == .xray || self == .bones ? 0.7:0.5}
        // Can go on and off by itself.
        var blinks:Bool {self == .xray || self == .bones}
        // Older Zmoras refuse a whole project with an effect they do not know, so they are told of a similar one.
        var elder:Kind? {self == .cloud ? .rays:self == .ascii ? .pixels:self == .xray ? .negative:self == .bones ? .solo:nil}
    }
    var kind:Kind
    var power:Double
    var side = 0.0                // -1 to the left, 1 to the right
    var behind = false            // behind the person
    var hits:[Double] = []        // moments of the recording, so cuts and speed do not move them away from the picture
    var blink = 0.0               // times a second, 0 stays on. Never more than three: faster flashing can cause a seizure
    var dip = 1.0                 // how much of the effect goes out between
    var from:Double?,to:Double?   // moments of the recording between which it is seen, nothing means the edge of the clip
    var bar:UUID?                 // clips next to each other with the same one share one piece on the timeline
    static let blinking = 0.5...3.0,dips = 0.1...1.0
    static let most = 6,mostHits = 200
    init(_ k:Kind,_ power:Double? = nil,side:Double = 0,behind:Bool = false,hits:[Double] = []) {kind = k;self.power = power ?? k.usual;self.side = side;self.behind = behind;self.hits = hits}
    private enum CodingKeys:String,CodingKey {case kind,power,side,behind,hits,newer,newerHits,blink,dip,from,to,bar}
    func encode(to encoder:Encoder) throws {
        var c = encoder.container(keyedBy:CodingKeys.self)
        try c.encode(kind.elder ?? kind,forKey:.kind);if kind.elder != nil {try c.encode(kind,forKey:.newer)}
        try c.encode(power,forKey:.power);try c.encode(side,forKey:.side);try c.encode(behind,forKey:.behind);// Moments of an effect whose older likeness has none would also be refused.
        let safe = hits.isEmpty || (kind.elder ?? kind).timed
        try c.encode(safe ? hits:[],forKey:.hits);if !safe {try c.encode(hits,forKey:.newerHits)}
        if blink>0 {try c.encode(blink,forKey:.blink);try c.encode(dip,forKey:.dip)}
        try c.encodeIfPresent(from,forKey:.from);try c.encodeIfPresent(to,forKey:.to);try c.encodeIfPresent(bar,forKey:.bar)
    }
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init(try (try? c.decodeIfPresent(Kind.self,forKey:.newer)) ?? c.decode(Kind.self,forKey:.kind),try c.decode(Double.self,forKey:.power),side:try c.decodeIfPresent(Double.self,forKey:.side) ?? 0,
                  behind:try c.decodeIfPresent(Bool.self,forKey:.behind) ?? false,hits:try c.decodeIfPresent([Double].self,forKey:.newerHits) ?? c.decodeIfPresent([Double].self,forKey:.hits) ?? [])
        blink = try c.decodeIfPresent(Double.self,forKey:.blink) ?? 0;dip = try c.decodeIfPresent(Double.self,forKey:.dip) ?? 1
        from = try c.decodeIfPresent(Double.self,forKey:.from);to = try c.decodeIfPresent(Double.self,forKey:.to);bar = try c.decodeIfPresent(UUID.self,forKey:.bar)
    }
    // Half of the time on, half out, with short soft edges. It begins lit.
    func lit(_ t:Double)->Double {
        guard blink>0,kind.blinks else {return 1}
        let long = 1/blink,x = t.truncatingRemainder(dividingBy:long),soft = 0.05
        let on = x<long/2 ? min(1,t<long ? 1:x/soft):max(0,1-(x-long/2)/soft)
        return 1-dip*(1-on)
    }
    var valid:Bool {
        power.isFinite && power>0 && power<=1 && (-1...1).contains(side) && (side==0 || kind.sided) && (!behind || kind.airy) && (blink==0 || kind.blinks && Trick.blinking.contains(blink)) && Trick.dips.contains(dip) && hits.count<=Trick.mostHits && (hits.isEmpty || kind.timed)
            && hits.allSatisfy{$0.isFinite && $0>=0 && $0<360000} && zip(hits,hits.dropFirst()).allSatisfy{$0<$1}
            && [from,to].allSatisfy{$0.map{$0.isFinite && $0>=0 && $0<360000} ?? true} && (from==nil || to==nil || from!<to!)
    }
}
extension Clip {
    var tricksValid:Bool {tricks.count<=Trick.most && Set(tricks.map{$0.kind}).count==tricks.count && tricks.allSatisfy{$0.valid}}
    func trick(_ k:Trick.Kind)->Trick? {tricks.first{$0.kind==k}}
    mutating func setTrick(_ new:Trick) {
        var t = new
        // Moments chosen outside the piece would never be seen, so it opens again.
        if !t.hits.isEmpty,t.hits != trick(t.kind)?.hits,t.hits.contains(where:{h in t.from.map{h<$0} ?? false || t.to.map{h>=$0} ?? false}) {t.from = nil;t.to = nil}
        if let i = tricks.firstIndex(where:{$0.kind==t.kind}) {tricks[i] = t} else if tricks.count<Trick.most {tricks.append(t)}
    }
    // Moments of the clip's own time, for those that lie in it.
    func hits(_ t:Trick)->[Double] {t.hits.filter{$0>=start-0.0005 && $0<end}.map{moment(of:max(start,$0))}}
    // From moments of the clip's own time.
    func pinned(_ times:[Double])->[Double] {
        var out:[Double] = []
        for t in times.sorted() where t>=0 && t<length {let s = source(at:t);if out.last.map({s>$0+0.001}) ?? true {out.append(s)}}
        return Array(out.prefix(Trick.mostHits))
    }
    // How long and how far back the echo reads the recording.
    var echo:Double {trick(.echo)?.power ?? 0}
}
extension Project {
    var tricked:Bool {
        func on(_ p:Project)->Bool {
            p.titles.contains{$0.behind} || p.clips.contains{$0.join.map{Join.Kind.moving.contains($0.kind)} ?? false} || (p.clips+p.layers.map{$0.clip}).contains{!$0.tricks.isEmpty}
        }
        return on(self) || past.contains{on($0.was)}
    }
}
// An effect as it stands at one moment.
struct TrickNow {
    let kind:Trick.Kind
    var power:Double
    var side:Double
    var behind:Bool
    var since:Double?      // seconds from the last chosen moment
    var count = 0          // which one it was
    var lit = 1.0          // less while it blinks
    var part = 1.0         // less near an edge that lies inside the clip
}
// What the renderer needs: effects of one clip with moments counted from its start.
struct TrickPlan {
    let items:[(Trick,[Double],Double?,Double?)]
    init?(_ c:Clip) {
        guard !c.tricks.isEmpty else {return nil}
        items = c.tricks.compactMap{t in
            guard let s = c.section(t) else {return nil}
            let all = c.hits(t).filter{$0>=(s.from ?? -1)-0.001 && $0<(s.to ?? .infinity)}
            return (t,t.hits.isEmpty && t.kind.short ? [s.from ?? 0]:all,s.from,s.to)
        }
    }
    // t: seconds from the start of the clip.
    func now(_ t:Double)->[TrickNow] {
        items.compactMap{x,hits,from,to in
            if x.hits.isEmpty && !x.kind.short {
                if let from,t<from-0.0005 {return nil};if let to,t>=to-0.0005 {return nil}
                // It comes and goes softly inside a clip, and at once at a cut.
                let soft = min(0.25,((to ?? .infinity)-(from ?? 0))/4),part = min(1,from.map{(t-$0)/soft} ?? 1,to.map{($0-t)/soft} ?? 1)
                return TrickNow(kind:x.kind,power:x.power,side:x.side,behind:x.behind,lit:x.lit(t-(from ?? 0)),part:max(0,part))
            }
            guard let i = hits.lastIndex(where:{$0<=t+0.0005}) else {return nil}
            return TrickNow(kind:x.kind,power:x.power,side:x.side,behind:x.behind,since:max(0,t-hits[i]),count:i)
        }
    }
}
