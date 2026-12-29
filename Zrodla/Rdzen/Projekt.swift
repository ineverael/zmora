import Foundation
import CoreMedia

enum Failure:LocalizedError {
    case message(String)
    var errorDescription:String? { if case .message(let text) = self {return text};return nil }
}
let scale:Int32 = 60000
func time(_ seconds:Double)->CMTime {CMTime(seconds:seconds,preferredTimescale:scale)}
func clock(_ seconds:Double)->String {
    let v = Int(max(0,seconds)*1000)
    return String(format:"%02d:%02d.%03d",v/60000,v/1000%60,v%1000)
}
struct Clip:Identifiable,Codable,Equatable {
    var id = UUID()
    var path:String
    var start:Double
    var end:Double
    var muted = false
    var volume = 1.0
    var fadeIn = 0.0
    var fadeOut = 0.0
    // Speed changes linearly over the clip's own time on the timeline. Equal values mean constant speed.
    var speed = 1.0
    var speedEnd = 1.0
    var grade = Grade()
    var gradeEnd:Grade?                 // the look at the end of the clip, when colour changes over its time
    var shades:[Shade]?                 // points of colour between both ends
    var evened:Bool?                    // sudden changes of brightness made by the camera are taken out
    var even:Bool {get {evened==true} set {evened = newValue ? true:nil}}
    var frames:[String:Framing] = [:]   // by format
    func framing(_ f:Format)->Framing {frames[f.rawValue] ?? Framing()}
    mutating func setFraming(_ v:Framing,_ f:Format) {frames[f.rawValue] = v==Framing() ? nil:v}
    // Motion blur. blend is the part of one finished frame for which the shutter stays open, 0.5 is the classic 180 degrees.
    var blend = 0.0
    // Zoom blur at the edges, from its strength at the start to the strength at the end. The point is measured from the top left corner of the picture.
    var rush = 0.0
    var rushEnd = 0.0
    var rushX = 0.5
    var rushY = 0.5
    var join:Join?                      // how it comes in after the previous clip, main track only
    var smooth = false                  // missing frames of slow motion are made, not repeated
    // Where a chosen object goes in the recording, and what goes with it. Masks have a switch of their own.
    var trail:Trail?
    var trails:[OwnTrail]?                   // tracks of single shapes
    var frameFollows = false
    var spotFollows = false
    var ends:[String:Framing] = [:]     // framing at the end of the clip, by format, when the frame moves
    var steady = 0.0                    // how much camera shake is taken out
    var wind = 0.0                      // how much wind is taken out of its sound
    var looks:[SavedLook] = []          // other versions of its colour
    var worn:Worn?                      // a ready look over the correction
    var erased:[Erase] = []             // things taken out of the recording, before its colour and frame
    var spots:[String:Placing] = [:]    // size, place and turn in the frame, by format like framing
    var knots:[Knot] = []               // points of a speed curve between speed and speedEnd
    var tricks:[Trick] = []             // weather, camera movement, accents and what is done with a person
    var gyro:Gyro?                      // steadied by the camera's own gyroscope
    var show:Show?                      // several photos shown together in place of this one
    var sky:NewSky?                     // another sky in place of the recorded one
    var team:UUID?                      // the group whose correction lies over its own colour
    var blurred:Bool {blend>0 || rush>0 || rushEnd>0}
    func rushing(at t:Double)->Double {rush==rushEnd ? rush : rush+(rushEnd-rush)*t/length}
    // How many different source frames fall into one open shutter.
    static func samples(_ blend:Double,speed:Double,fps:Double,out:Double = 30)->Int {min(8,max(1,Int((speed*fps/out*blend).rounded())))}
    func samples(fps:Double,out:Double = 30)->Int {Clip.samples(blend,speed:fastest,fps:fps,out:out)}
    // The same clip without both blurs.
    var calm:Clip {var c = self;c.blend = 0;c.rush = 0;c.rushEnd = 0;c.rushX = 0.5;c.rushY = 0.5;c.spotFollows = false;return c}
    var span:Double {end-start}
    var length:Double {curved ? stretches.reduce(0){$0+$1.length}:(speed==1 && speedEnd==1 ? span : span*2/(speed+speedEnd))}
    var name:String {
        let n = URL(fileURLWithPath:path).lastPathComponent
        // Sounds of the program and copies of the user's songs have marks in their names that are not for people.
        return n.hasPrefix("baza-") || path.contains("/Lumora/Muzyka/") ? Tunes.title(path):Still.name(n)
    }
    var constant:Bool {speed==speedEnd && !curved}
    func rate(at t:Double)->Double {curved ? curvedRate(t):constant ? speed : speed+(speedEnd-speed)*t/length}
    func source(at t:Double)->Double {
        curved ? curvedSource(t):constant ? start+speed*t : start+speed*t+(speedEnd-speed)*t*t/(2*length)
    }
    // The same material between two moments of the clip's timeline time.
    func part(_ from:Double,_ to:Double)->Clip {
        var c = self
        if from>0 {c.join = nil;c.start = source(at:from);c.speed = rate(at:from);c.rush = rushing(at:from);c.grade = look(at:from);for k in ends.keys {c.frames[k] = framing(k,at:from/length)}}
        if to<length {c.end = source(at:to);c.speedEnd = rate(at:to);c.rushEnd = rushing(at:to);if gradeEnd != nil {c.gradeEnd = look(at:to)};for k in ends.keys {c.ends[k] = framing(k,at:to/length)}}
        if !knots.isEmpty {c.knots = c.inner}
        if shades != nil {let m = c.middle;c.shades = m.isEmpty ? nil:m}
        return c
    }
}
extension Clip {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init(id:try c.decode(UUID.self,forKey:.id),path:try c.decode(String.self,forKey:.path),
                  start:try c.decode(Double.self,forKey:.start),end:try c.decode(Double.self,forKey:.end))
        muted = try c.decodeIfPresent(Bool.self,forKey:.muted) ?? false
        volume = try c.decodeIfPresent(Double.self,forKey:.volume) ?? 1
        fadeIn = try c.decodeIfPresent(Double.self,forKey:.fadeIn) ?? 0
        fadeOut = try c.decodeIfPresent(Double.self,forKey:.fadeOut) ?? 0
        speed = try c.decodeIfPresent(Double.self,forKey:.speed) ?? 1
        speedEnd = try c.decodeIfPresent(Double.self,forKey:.speedEnd) ?? 1
        grade = try c.decodeIfPresent(Grade.self,forKey:.grade) ?? Grade()
        gradeEnd = try c.decodeIfPresent(Grade.self,forKey:.gradeEnd)
        shades = try c.decodeIfPresent([Shade].self,forKey:.shades)
        evened = try c.decodeIfPresent(Bool.self,forKey:.evened)
        frames = try c.decodeIfPresent([String:Framing].self,forKey:.frames) ?? [:]
        blend = try c.decodeIfPresent(Double.self,forKey:.blend) ?? 0
        rush = try c.decodeIfPresent(Double.self,forKey:.rush) ?? 0
        rushEnd = try c.decodeIfPresent(Double.self,forKey:.rushEnd) ?? 0
        rushX = try c.decodeIfPresent(Double.self,forKey:.rushX) ?? 0.5
        rushY = try c.decodeIfPresent(Double.self,forKey:.rushY) ?? 0.5
        join = try c.decodeIfPresent(Join.self,forKey:.join)
        smooth = try c.decodeIfPresent(Bool.self,forKey:.smooth) ?? false
        trail = try c.decodeIfPresent(Trail.self,forKey:.trail)
        trails = try c.decodeIfPresent([OwnTrail].self,forKey:.trails)
        frameFollows = try c.decodeIfPresent(Bool.self,forKey:.frameFollows) ?? false
        spotFollows = try c.decodeIfPresent(Bool.self,forKey:.spotFollows) ?? false
        ends = try c.decodeIfPresent([String:Framing].self,forKey:.ends) ?? [:]
        steady = try c.decodeIfPresent(Double.self,forKey:.steady) ?? 0
        wind = try c.decodeIfPresent(Double.self,forKey:.wind) ?? 0
        looks = try c.decodeIfPresent([SavedLook].self,forKey:.looks) ?? []
        worn = try c.decodeIfPresent(Worn.self,forKey:.worn)
        erased = try c.decodeIfPresent([Erase].self,forKey:.erased) ?? []
        spots = try c.decodeIfPresent([String:Placing].self,forKey:.spots) ?? [:]
        knots = try c.decodeIfPresent([Knot].self,forKey:.knots) ?? []
        tricks = try c.decodeIfPresent([Trick].self,forKey:.tricks) ?? []
        gyro = try c.decodeIfPresent(Gyro.self,forKey:.gyro)
        // A group from a newer version may be of an unknown kind. Then the first photo stands alone.
        show = (try? c.decodeIfPresent(Show.self,forKey:.show)).flatMap{$0?.valid == true ? $0:nil}
        team = try c.decodeIfPresent(UUID.self,forKey:.team);sky = try c.decodeIfPresent(NewSky.self,forKey:.sky)
    }
}
// Overlay picture or separate sound. Anchored layers travel with their main clip.
struct Layer:Identifiable,Codable,Equatable {
    enum Kind:String,Codable {case video,audio}
    var id = UUID()
    var kind:Kind
    var clip:Clip
    var anchor:UUID?
    var at = 0.0
    var limit = 0.0   // end of the source file
    var pane:Pane?    // part of the screen, nothing means the whole frame
    var guide = false // heard while editing, left out of the finished film
    var duck = 0.0    // how much quieter this sound gets under speech
    var row:Int?      // the row of the timeline where the user put it, nothing means the first free one
    var locked = false
    var off = false   // neither seen nor heard, in the preview and in the film
}
extension Layer {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init(id:try c.decode(UUID.self,forKey:.id),kind:try c.decode(Kind.self,forKey:.kind),clip:try c.decode(Clip.self,forKey:.clip),
                  anchor:try c.decodeIfPresent(UUID.self,forKey:.anchor),at:try c.decode(Double.self,forKey:.at),
                  limit:try c.decodeIfPresent(Double.self,forKey:.limit) ?? 0,pane:try c.decodeIfPresent(Pane.self,forKey:.pane),
                  guide:try c.decodeIfPresent(Bool.self,forKey:.guide) ?? false,duck:try c.decodeIfPresent(Double.self,forKey:.duck) ?? 0,
                  row:try c.decodeIfPresent(Int.self,forKey:.row),locked:try c.decodeIfPresent(Bool.self,forKey:.locked) ?? false,off:try c.decodeIfPresent(Bool.self,forKey:.off) ?? false)
    }
}
// Half-open intervals. Never attach URLs or media outside the edited timeline.
struct Slice:Identifiable,Equatable {
    let id:UUID
    let at:Double
    let start:Double
    let end:Double
}
// A part of a library film set aside on the phone before it goes to the timeline. The Mac only keeps them, so nothing is lost on the way back.
struct Pick:Identifiable,Codable,Equatable {
    var id = UUID()
    var film:UUID           // which film of the library
    var start:Double
    var end:Double
    var ai = false          // chosen by the assistant
}
struct Project:Codable,Equatable {
    static let rates=[30,60]
    var version = 1
    var clips:[Clip] = []
    // Older projects only stored timeline items. Recover distinct paths without altering cuts.
    var sources:[Clip]?
    var layers:[Layer] = []
    var format = Format.wide
    // Whole recordings chosen for this montage. Kept apart from films, so film labels never change.
    var music:[Clip] = []
    var name:String?
    var titles:[Title] = []
    var marks:[Marker] = []
    var fps = 30            // frames a second of the finished film, 30 or 60
    var four = false        // meant for 4K. The preview stays in 1080p
    var suit = false        // takes its settings from the first films
    var past:[Past] = []    // accepted proposals, the newest last
    var taps:[Tap] = []     // beats tapped by the user
    var metro:Metro?        // steady tempo without any music file
    var home:String?        // the file it was last saved to
    var bars:[Bars] = []    // cinema bars
    var main = MainTrack()
    var chosen:Fragment?    // only this much goes to the finished film
    var picks:[Pick] = []
    var teams:[Team] = []   // corrections shared by several clips
    var memory:Memory?      // the note of the user and refused proposals, for the assistant
    var library:[Clip] {
        if let sources {return sources}
        var paths=Set<String>()
        return clips.filter{paths.insert($0.path).inserted}
    }
    private var shown:Set<String> {Set((clips+layers.map{$0.clip}).flatMap{($0.show?.photos.map{$0.path} ?? [])+($0.sky?.path.map{[$0]} ?? [])})}
    var paths:Set<String> {Set((clips+library+music+layers.map{$0.clip}).map{$0.path}).union(shown)}
    // Files needed to show the montage.
    var used:Set<String> {Set((clips+layers.map{$0.clip}).map{$0.path}).union(shown)}
    mutating func addSource(_ clip:Clip) {
        var items=library
        if let i=items.firstIndex(where:{$0.path==clip.path}) {
            var c=clip;c.id=items[i].id;items[i]=c
        } else {items.append(clip)}
        sources=items
        version=max(2,version)
    }
    mutating func appendExcerpt(_ source:Clip, from a:Double, to b:Double) throws {
        guard library.contains(where:{$0.path==source.path}),a>=source.start,b<=source.end,b-a>=0.001 else {
            throw Failure.message(tr("Wybierz prawidłowy fragment filmu."))
        }
        var copy=self
        copy.addSource(source)
        copy.clips.append(Clip(path:source.path,start:a,end:b))
        try copy.validate()
        self=copy
    }
    var length:Double {clips.reduce(0){$0+$1.length}}
    func offset(_ index:Int)->Double {clips.prefix(index).reduce(0){$0+$1.length}}
    func scope(_ range:Range<Double>? = nil)->[Slice] {
        var offset = 0.0
        var result:[Slice] = []
        for clip in clips {
            let stop = offset+clip.length
            let a = max(offset,range?.lowerBound ?? 0)
            let b = min(stop,range?.upperBound ?? stop)
            if b-a >= 1/Double(scale) {
                result.append(Slice(id:clip.id,at:a,start:max(clip.start,clip.source(at:a-offset)),
                                    end:b==stop ? clip.end : min(clip.end,clip.source(at:b-offset))))
            }
            offset = stop
        }
        return result
    }
    mutating func cut(_ index:Int,_ position:Double,_ action:Cut) throws {
        guard clips.indices.contains(index) else {throw Failure.message(tr("Wybierz klip."))}
        let whole = clips[index]
        let t = position-offset(index)
        guard t >= 0.05, whole.length-t >= 0.05 else {throw Failure.message(tr("Ustaw głowicę wewnątrz wybranego klipu, co najmniej 0,05 s od brzegu."))}
        var left = whole.part(0,t), right = whole.part(t,whole.length)
        let start = offset(index)
        if action == .first {
            right.fadeIn = min(right.fadeIn,right.length);right.join = whole.join
            clips[index] = right
            layers = layers.compactMap {
                guard $0.anchor==whole.id else {return $0}
                var l=$0;l.at -= t
                if l.at<0 {
                    guard l.at+l.clip.length>0.001 else {return nil}
                    l.clip=l.clip.part(-l.at,l.clip.length);l.at=0
                }
                return l
            }
            return
        }
        if action == .last {
            left.fadeOut = min(left.fadeOut,left.length)
            clips[index] = left
            layers = layers.compactMap {
                guard $0.anchor==whole.id else {return $0}
                var l=$0
                if detached(l,from:whole) || bound(l,over:whole) {
                    guard l.at<t-0.001 else {return nil}
                    if l.at+l.clip.length>t {l.clip=l.clip.part(0,t-l.at)}
                } else if l.at>=t {l.anchor=nil;l.at += start}
                return l
            }
            return
        }
        right.id = UUID()
        left.fadeOut = 0;right.fadeIn = 0
        clips[index] = left
        clips.insert(right,at:index+1)
        adopt(whole.id,right)
        layers = layers.flatMap {(l:Layer)->[Layer] in
            guard l.anchor==whole.id else {return [l]}
            var a=l
            let around=bound(l,over:whole)
            if l.at>=t || (around && l.at>=t-0.001) {a.anchor=right.id;a.at=max(0,l.at-t);return [a]}
            guard detached(l,from:whole) || around,l.at+l.clip.length>t+0.001 else {return [a]}
            var b=l
            b.id=UUID();b.clip.id=UUID();b.anchor=right.id;b.at=0
            b.clip=l.clip.part(t-l.at,l.clip.length);b.clip.id=UUID();b.clip.fadeIn=0
            a.clip=l.clip.part(0,t-l.at);a.clip.fadeOut=0
            return [a,b]
        }
    }
    func detached(_ l:Layer,from clip:Clip)->Bool {l.kind == .audio && l.anchor==clip.id && l.clip.path==clip.path}
    // Sound added from outside the library that lies within its clip, such as wind. It must never run into the next clip.
    // Sound dragged past the edge by the user, and music, stay as they are.
    func ambient(_ l:Layer,over clip:Clip)->Bool {
        l.kind == .audio && l.anchor==clip.id && l.at>=0 && l.at+l.clip.length<=clip.length+0.001 && !library.contains{$0.path==l.clip.path}
    }
    func validate() throws {
        let files = sources ?? []
        let all = clips+files+music+layers.map{$0.clip}
        let ids = Set(clips.map{$0.id})
        guard (1...25).contains(version),all.allSatisfy({$0.tricksValid}),Project.rates.contains(fps),all.allSatisfy({($0.trail?.valid ?? true) && $0.waysValid}),all.allSatisfy({$0.erased.count<=Erase.most && Set($0.erased.map{$0.id}).count==$0.erased.count && $0.erased.allSatisfy{$0.valid}}), Set(music.map{$0.path}).count==music.count, name?.count ?? 0<=120, Set(files.map{$0.id}).count==files.count,
            Set(files.map{$0.path}).count==files.count, length < 360000, ids.count == clips.count,
            Set(layers.map{$0.id}).count==layers.count,
            layers.allSatisfy({$0.at.isFinite && abs($0.at)<360000 && ($0.anchor.map(ids.contains) ?? true) && ($0.pane.map{$0.valid} ?? true)}),
            layers.allSatisfy({$0.pane==nil || $0.kind == .video}),
            titles.count<=2000,marks.count<=2000,titles.allSatisfy({$0.valid}),marks.allSatisfy({$0.name.count<=80 && $0.pin.src.isFinite}),
            bars.count<=Bars.most,bars.allSatisfy({$0.valid}),Set(bars.map{$0.id}).count==bars.count,
            Set(titles.map{$0.id}).count==titles.count,Set(marks.map{$0.id}).count==marks.count,clips.allSatisfy({$0.join?.valid ?? true}),
            all.allSatisfy({$0.start >= 0 && $0.end < 360000 && $0.span >= 0.001 && $0.path.hasPrefix("/")
                && (0.05...20).contains($0.speed) && (0.05...20).contains($0.speedEnd)
                && (0...2).contains($0.volume) && $0.fadeIn>=0 && $0.fadeOut>=0 && $0.grade.valid && ($0.gradeEnd?.valid ?? true) && ($0.gradeEnd?.matches($0.grade) ?? true) && $0.shadesValid
                && $0.frames.allSatisfy{Slot.known($0.key) && $0.value.valid} && $0.fresh && $0.skyValid
                && [$0.blend,$0.rush,$0.rushEnd,$0.rushX,$0.rushY].allSatisfy((0...1).contains)})
        else {throw Failure.message(tr("Nieobsługiwana wersja lub błędne dane projektu."))}
        guard extras,teamsValid else {throw Failure.message(tr("Nieobsługiwana wersja lub błędne dane projektu."))}
    }
    // Older versions would silently drop these edits, so they must refuse the file instead.
    var stamped:Project {
        var p=self
        let plain = clips.allSatisfy{$0.volume==1 && $0.fadeIn==0 && $0.fadeOut==0 && $0.speed==1 && $0.speedEnd==1 && $0.grade==Grade()}
        if !layers.isEmpty || !plain {p.version=3}
        // Colour families are unknown before 0.7.1.
        let all = (clips+layers.map{$0.clip}).map{$0.grade}
        if all.contains(where:{!$0.bands.isEmpty}) {p.version=4} else {p.version=min(3,p.version)}
        // Masks before 0.7.2.
        if all.contains(where:{!$0.masks.isEmpty}) {p.version=5}
        // Formats and framing before 0.7.3.
        if format != .wide || (clips+layers.map{$0.clip}).contains(where:{!$0.frames.isEmpty}) {p.version=6}
        // Motion blur before 0.7.6.
        if clips.contains(where:{$0.blurred}) || layers.contains(where:{$0.kind == .video && $0.clip.blurred}) {p.version=7}
        // Colour over time, vignette and grain before 0.7.7.
        if (clips+layers.map{$0.clip}).contains(where:{$0.tinted || !Polish($0.grade).empty}) {p.version=8}
        // Music in the library and split screen before 1.0.
        // So are titles, markers and transitions.
        if !titles.isEmpty || !marks.isEmpty || clips.contains(where:{$0.join != nil}) || !music.isEmpty || layers.contains(where:{$0.pane != nil}) || (clips+layers.map{$0.clip}).contains(where:{$0.frames.keys.contains{$0.contains("|")}}) {p.version=9}
        // 60 frames, smooth slow motion, tracking and recording profiles before 1.1.
        if fps != 30 || (clips+layers.map{$0.clip}).contains(where:{$0.smooth || $0.trail != nil || $0.grade.log}) {p.version=10}
        // Moving frame, steady picture, wind, colour versions, history, tapping and guide music before 1.4.
        if newer {p.version=11}
        // Styles, also those kept in versions of colour and in the history.
        if dressed {p.version=12}
        // Recordings from DJI.
        if drone {p.version=13}
        // Cinema bars before 1.7.
        if barred {p.version=14}
        // So are things taken out of a recording.
        if emptied {p.version=15}
        // Placed pictures, rows, speed curves and sharpening before 1.9.
        if arranged {p.version=16}
        // Effects, people cut out and moving transitions before 2.0.
        if tricked {p.version=17}
        // Steadying by a gyroscope keeps its own number.
        if gyroscopic {p.version=18}
        // Places made of colours, people and a few shapes, and steps switched off, before 2.5.
        if tiled {p.version=19}
        // Haze, points of colour in time and evened brightness before 2.6.
        if scenic {p.version=20}
        // Corrections shared by a group of clips.
        if teamed {p.version=21}
        // Noise taken out of a recording.
        if hushed {p.version=22}
        // Drawn shapes, tracks of single shapes, steps in another order and exact brightness.
        if free {p.version=23}
        // Places found by clicks, sky and distance.
        if charted {p.version=24}
        // The note and refused proposals.
        if remembers {p.version=25}
        return p
    }
    func save(_ url:URL)throws {
        try validate()
        guard url.pathExtension.lowercased()=="lumora", !paths.contains(url.path) else {throw Failure.message(tr("Wybierz osobny plik .lumora."))}
        try JSONEncoder().encode(stamped).write(to:url,options:.atomic)
    }
    static func open(_ url:URL)throws->Project {
        let p = try JSONDecoder().decode(Self.self,from:Data(contentsOf:url))
        try p.validate();return p
    }
    // Same cuts, sound, format and shutter: only colours, framing and zoom blur may differ.
    func sameCuts(_ o:Project)->Bool {
        func bare(_ p:Project)->Project {
            var n=p;n.version=1;n.sources=nil;n.music=[];n.name=nil;n.titles=[];n.bars=[];n.marks=[];n.four=false;n.suit=false;n.past=[];n.taps=[];n.home=nil;if n.metro?.click != true {n.metro=nil}
            func bare(_ c:Clip)->Clip {var b=c.calm;b.blend=c.blend;b.grade=Grade();if c.quieted {b.grade.quiet=1};if c.grade.exact==true {b.grade.exact=true};b.gradeEnd=nil;b.shades=nil;b.even=false;b.frames=[:];b.trail=nil;b.trails=nil;b.frameFollows=false;b.spotFollows=false;b.ends=[:];b.steady=0;b.gyro=nil;b.looks=[];b.worn=nil;b.team=nil;b.sky=nil;b.spots=c.spots.mapValues{_ in Placing(turn:1)};b.tricks=c.echo>0 ? [Trick(.echo,1)]:[];return b}
            for i in n.clips.indices {n.clips[i]=bare(n.clips[i])}
            for i in n.layers.indices {n.layers[i].clip=bare(n.layers[i].clip);n.layers[i].guide=false;n.layers[i].row=nil;n.layers[i].locked=false}
            n.main.locked=false;n.chosen=nil;n.picks=[];n.teams=[];n.memory=nil
            return n
        }
        return bare(self)==bare(o)
    }
    // Which clips are steadied, and from what. A change needs new data although the cuts stay the same.
    var steadying:[String] {(clips+layers.map{$0.clip}).filter{$0.steady>0}.map{"\($0.id) \($0.gyro != nil) \(($0.gyro?.repair ?? 0)>0)"}+(clips+layers.map{$0.clip}).filter{$0.levels}.map{"\($0.id) jasnosc"}}
    // Clips with something to be found in every frame, and what it is. A new one needs work, although the cuts stay the same.
    var seeking:Set<String> {Set((clips+layers.map{$0.clip}).flatMap{c in (c.seeksPerson ? ["\(c.id)"]:[])+c.quests.map{"\(c.id) \($0.hashValue)"}+(c.skyNeed(fps)==nil ? []:["\(c.id) ruch"])})}
    var missing:[String] {paths.filter{!FileManager.default.fileExists(atPath:$0)}.sorted()}
    // Point every use of a moved file at its new place. Cuts must still fit inside.
    mutating func relink(_ old:String,to fresh:Clip) throws {
        let uses = (clips+layers.map{$0.clip}).filter{$0.path==old}
        guard uses.allSatisfy({$0.start>=fresh.start-0.05 && $0.end<=fresh.end+0.05}) else {
            throw Failure.message("„"+fresh.name+tr("” jest krótszy niż użyte fragmenty. To inny film."))
        }
        guard old==fresh.path || !(library+music).contains(where:{$0.path==fresh.path}) else {
            throw Failure.message("„"+fresh.name+tr("” jest już w bibliotece jako inny film."))
        }
        func moved(_ c:Clip)->Clip {
            var c=c;if var s=c.show {for i in s.photos.indices where s.photos[i].path==old {s.photos[i].path=fresh.path};c.show=s};if c.sky?.path==old {c.sky?.path=fresh.path}
            guard c.path==old else {return c}
            var n=c;n.path=fresh.path;n.start=max(c.start,fresh.start);n.end=min(c.end,fresh.end);return n
        }
        sources=library.map {c in
            guard c.path==old else {return c}
            var n=fresh;n.id=c.id;return n
        }
        music=music.map {c in
            guard c.path==old else {return c}
            var n=fresh;n.id=c.id;return n
        }
        clips=clips.map(moved)
        for i in past.indices {past[i].was.clips=past[i].was.clips.map(moved);past[i].was.layers=past[i].was.layers.map{var l=$0;l.clip=moved(l.clip);return l}}
        for i in taps.indices where taps[i].path==old {taps[i].path=fresh.path}
        layers=layers.map{var l=$0;l.clip=moved(l.clip);return l}
        version=max(2,version)
        try validate()
    }
}
extension Project {
    // Blur and grain would falsify measurements of movement and sharpness.
    var calm:Project {
        var p=self
        func still(_ c:Clip)->Clip {var n=c.calm;n.eachGrade{$0.grain=0;$0.sharp=0};n.worn?.style.grade.grain=0;n.worn?.style.effects=Effects();n.join=nil;n.smooth=false;n.steady=0;n.gyro=nil;n.ends=[:];n.tricks=[];return n}
        p.titles=[];p.bars=[]
        for i in p.clips.indices {p.clips[i]=still(p.clips[i])}
        for i in p.layers.indices {p.layers[i].clip=still(p.layers[i].clip)}
        return p
    }
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init(version:try c.decode(Int.self,forKey:.version),clips:try c.decode([Clip].self,forKey:.clips),
                  sources:try c.decodeIfPresent([Clip].self,forKey:.sources),
                  layers:try c.decodeIfPresent([Layer].self,forKey:.layers) ?? [],
                  format:try c.decodeIfPresent(Format.self,forKey:.format) ?? .wide,
                  music:try c.decodeIfPresent([Clip].self,forKey:.music) ?? [],name:try c.decodeIfPresent(String.self,forKey:.name),
                  titles:try c.decodeIfPresent([Title].self,forKey:.titles) ?? [],marks:try c.decodeIfPresent([Marker].self,forKey:.marks) ?? [],fps:try c.decodeIfPresent(Int.self,forKey:.fps) ?? 30,
                  four:try c.decodeIfPresent(Bool.self,forKey:.four) ?? false,suit:try c.decodeIfPresent(Bool.self,forKey:.suit) ?? false,past:try c.decodeIfPresent([Past].self,forKey:.past) ?? [],
                  taps:try c.decodeIfPresent([Tap].self,forKey:.taps) ?? [],metro:try c.decodeIfPresent(Metro.self,forKey:.metro),home:try c.decodeIfPresent(String.self,forKey:.home),bars:try c.decodeIfPresent([Bars].self,forKey:.bars) ?? [],main:try c.decodeIfPresent(MainTrack.self,forKey:.main) ?? MainTrack(),chosen:try c.decodeIfPresent(Fragment.self,forKey:.chosen),picks:(try? c.decodeIfPresent([Pick].self,forKey:.picks)) ?? [],teams:try c.decodeIfPresent([Team].self,forKey:.teams) ?? [],memory:try c.decodeIfPresent(Memory.self,forKey:.memory))
    }
}
enum Cut {case first,last,split}

enum Skim {
    static func fraction(_ x:Double,width:Double)->Double {
        guard width>0 else{return 0}
        return min(1,max(0,x/width))
    }
    static func target(_ fraction:Double,clip:Clip)->Double {
        // The end boundary is exclusive. Keep the last hover inside the video.
        min(clip.end-min(1.0/600,clip.length/2),clip.start+clip.length*min(1,max(0,fraction)))
    }
}
