import Foundation
import AVFoundation

// A preset: how long the shots are, how they move and what they look like. The films and the music are always the user's own.
struct PresetShot:Codable,Equatable {
    var beats = 0.0             // length in beats, 0 means seconds
    var secs = 1.0              // length when there is no rhythm to follow
    var speed = 1.0,speedEnd = 1.0
    var knots:[Knot] = []       // places as a part of the shot, 0...1
    var blend = 0.0,rush = 0.0,rushEnd = 0.0
    var zoom = 1.0,zoomEnd = 1.0
    var join:Join?
    var worn:Worn?
    var tricks:[Trick] = []     // their moments are counted from the start of the shot
    // Not there in presets saved earlier, so they may be missing.
    var hold:Bool?              // the film stops: the last picture of the shot before stands still
    var wall:Int?               // so many photos on the screen at once
    var show:Show.Kind?         // a group of photos
    // How long one second of the recording lasts at these speeds.
    func unit(_ slowest:Double)->Double {
        var c = Clip(path:"/",start:0,end:1);c.speed = max(slowest,speed);c.speedEnd = max(slowest,speedEnd);c.knots = knots.map{Knot(at:$0.at,speed:max(slowest,$0.speed))};return c.length
    }
}
struct Caption:Codable,Equatable {var title:Title,at:Double}
struct Preset:Codable,Identifiable,Equatable {
    enum Taste:String,Codable {case best,fast,calm,people}
    enum Words:String,Codable {case none,opening,big,trailer}
    var id:String,name:String
    var shots:[PresetShot]
    var lead:[PresetShot] = []        // before the music comes in with full strength
    var taste = Taste.best,inOrder = false,bars = false,pairs = false
    var voice = 0.0             // how loud the films are under the music
    var words = Words.none
    var look:String?
    var captions:[Caption] = []
    var own = false
    var stills:Bool?            // meant for photos
    var panes:Int?              // so many films on the screen at once, one beside another
}
struct Vibe:Identifiable {let id:String,name:String,worn:Worn?,tricks:[Trick]}
// What happens with the photos.
enum Way:String,CaseIterable {
    case mix,punch,stack,burst,grid,prints,nest,strip,single
    var kind:Show.Kind? {Show.Kind(rawValue:rawValue)}
    var title:String {switch self {case .mix:"Mieszane";case .punch:"Uderzenie";case .single:"Pojedynczo";default:kind!.title}}
}
struct Recipe:Equatable {
    var way:Way?                // nothing means what the preset wants
    var preset = "fpv",seconds = 30.0 /* 0 is the whole song */,song:String?,tempo = 1,look:String?,words = "",seed = 0,photos = 1     // fewer, half and half, more
    var moving = true,sounds = false,blur = true    // titles that move, whooshes on cuts, streaks
    var drop:Double?,begin:Double?   // moments of the song file, shown by the user
    static let span = 5.0...600
    // A length typed by hand: "90" are seconds, "1:30" are minutes and seconds.
    static func length(_ s:String)->Double? {
        let p = s.trimmingCharacters(in:.whitespaces).split(separator:":",omittingEmptySubsequences:false).map(String.init)
        guard (1...2).contains(p.count),p.allSatisfy({(1...4).contains($0.count) && $0.allSatisfy{$0.isASCII && $0.isNumber}}) else {return nil}
        if p.count==2 {guard p[1].count==2,Int(p[1])!<60 else {return nil}}
        return min(span.upperBound,max(span.lowerBound,Double(p.reduce(0){$0*60+Int($1)!})))
    }
}

extension Vibe {
    static let all:[Vibe] = {
        func made(_ id:String,_ name:String,_ raw:String,_ e:Effects = Effects())->Vibe {
            let d = (try? JSONSerialization.jsonObject(with:Data(raw.utf8))) as? [String:Any]
            return Vibe(id:id,name:name,worn:(try? GradeText.read(d,over:Grade())).map{Worn(style:Style(id:"p-"+id,name:name,grade:$0,effects:e))},tricks:[])
        }
        var night = Effects();night.glow = 0.45;night.halation = 0.35
        var old = Effects();old.leak = 0.35;old.dust = 0.45;old.tape = 0.25;old.fringe = 0.25
        let winter = made("zima","Zima",#"{"ekspozycja":0.08,"temperatura":-0.35,"kontrast":0.08,"swiatla":-0.25,"nasycenie":-0.2}"#)
        return [Vibe(id:"bez",name:"Bez zmian",worn:nil,tricks:[]),
                made("mocny","Mocny",#"{"ekspozycja":-0.05,"kontrast":0.22,"cienie":0.06,"swiatla":-0.25,"nasycenie":0.16}"#)]
            + Styles.built.map{Vibe(id:$0.id,name:$0.name,worn:Worn(style:$0),tricks:[])}
            + [made("retro","Retro",#"{"ekspozycja":0.02,"temperatura":0.35,"kontrast":-0.12,"cienie":0.25,"swiatla":-0.4,"nasycenie":-0.32}"#,old),
               made("noc","Noc",#"{"ekspozycja":-0.85,"temperatura":-0.3,"kontrast":0.2,"swiatla":-0.25,"nasycenie":-0.05}"#,night),
               Vibe(id:"zima",name:"Zima",worn:winter.worn,tricks:[Trick(.snow,0.5,side:0.2)])]
    }()
    static func find(_ id:String?)->Vibe? {all.first{$0.id==id}}
}

extension Preset {
    private static func s(_ b:Double,_ secs:Double,_ f:(inout PresetShot)->Void = {_ in})->PresetShot {var x = PresetShot(beats:b,secs:secs);f(&x);return x}
    static let built:[Preset] = {
        func ride(_ b:Double)->PresetShot {s(b,b*0.5) {x in x.blend = 0.5;x.rush = 0.22;if b>=2 {x.speed = 1.8;x.speedEnd = 0.9} else {x.speed = 1.2;x.speedEnd = 1.2}}}
        func dash(_ b:Double,_ secs:Double,_ v:Double = 1.15)->PresetShot {s(b,secs) {$0.speed = v;$0.speedEnd = 1.15;$0.blend = 0.1;$0.rush = 0.1;$0.rushEnd = 0.1}}
        func hit(_ b:Double,_ t:[Trick] = [])->PresetShot {s(b,b*0.5) {$0.blend = 0.4;$0.speed = 1.3;$0.speedEnd = 1.1;$0.tricks = t}}
        func hero(_ b:Double)->PresetShot {s(b,b*0.5) {$0.speed = 2;$0.speedEnd = 2;$0.knots = [Knot(at:0.35,speed:0.5),Knot(at:0.6,speed:0.5)];$0.blend = 0.4}}
        func slow(_ secs:Double,_ v:Double,_ j:Join? = nil)->PresetShot {s(0,secs) {$0.speed = v;$0.speedEnd = v;$0.zoomEnd = 1.1;$0.join = j}}
        func cut(_ b:Double,_ j:Join? = nil)->PresetShot {s(b,b*0.5) {$0.join = j}}
        let mix = Join(kind:.dissolve,length:0.8),dark = Join(kind:.black,length:0.6),jump = Join(kind:.zoom,length:0.3),throwing = Join(kind:.whip,length:0.3)
        let shake = Trick(.shake,0.35,hits:[0])
        func still(_ b:Double,_ secs:Double,_ j:Join? = nil,_ t:[Trick] = [])->PresetShot {s(b,secs) {$0.join = j;$0.tricks = t}}
        func wall(_ n:Int,_ b:Double,_ secs:Double)->PresetShot {s(b,secs) {$0.wall = n}}
        func stop(_ b:Double)->PresetShot {s(b,b*0.5) {$0.hold = true;$0.tricks = [Trick(.flash,0.8,hits:[0])]}}
        let soft = Join(kind:.dissolve,length:1.1),bump = Trick(.punch,0.4,hits:[0])
        return [
            Preset(id:"fpv",name:"FPV",shots:[2,1,1,2,1,1,4,1,1,2].map(ride),taste:.fast,look:"mocny"),
            // From the handlebars or behind another rider: long shots with only a touch of blur, the ground has to stay readable.
            Preset(id:"zjazd",name:"Zjazd",shots:[dash(8,4),dash(12,6),dash(8,4.5,1.5),dash(16,7)],taste:.fast,look:"mocny"),
            Preset(id:"drop",name:"Drop",shots:[hit(2,[Trick(.flash,0.7),Trick(.punch,0.5),shake]),hit(1),hit(1),hit(1),hit(1),hit(2,[Trick(.punch,0.4)]),hit(1),hit(1),hit(1),hit(1)],
                   lead:[s(4,2.5) {$0.speed = 0.7;$0.speedEnd = 0.7;$0.zoomEnd = 1.1;$0.join = Join(kind:.dissolve,length:0.6)}],taste:.fast,look:"mocny"),
            Preset(id:"sport",name:"Sport",shots:[hero(4),hit(1),hit(1),hit(2),hit(1),hit(1),hero(4),hit(2)],taste:.fast,look:"reklama"),
            Preset(id:"rolka",name:"Rolka",shots:[cut(1),cut(1),cut(2,jump),cut(1),cut(1),cut(2,throwing),cut(1),cut(1)],words:.big,look:"reklama"),
            Preset(id:"kino",name:"Kinowy",shots:[slow(4,0.7),slow(3.5,0.7,mix),slow(5,0.7,mix),slow(4,0.7,mix)],taste:.calm,bars:true,look:"filmowy"),
            Preset(id:"podroz",name:"Podróż",shots:[cut(4),cut(2),cut(2),cut(4,mix),cut(3),cut(3)],inOrder:true,words:.opening,look:"zachod"),
            Preset(id:"zwiastun",name:"Zwiastun",shots:[cut(2),cut(2,dark),cut(1),cut(1),cut(2),cut(4,dark)],bars:true,words:.trailer,look:"mroczny"),
            Preset(id:"rodzinny",name:"Rodzinny",shots:[slow(3.5,1),slow(3,1,mix),slow(4,1,mix)],taste:.people,inOrder:true,voice:0.35,look:"zachod"),
            Preset(id:"spokojny",name:"Spokojny",shots:[slow(5,0.6),slow(4.5,0.6,mix),slow(6,0.6,mix)],taste:.calm,look:"mgla"),
            Preset(id:"przedpo",name:"Przed i po",shots:[s(0,6)],pairs:true),
            Preset(id:"trzy",name:"Trzy ekrany",shots:[s(8,4),s(4,2.5),s(8,4)],panes:3),
            Preset(id:"retro",name:"Retro",shots:[cut(4),cut(2),cut(4),cut(2,Join(kind:.burn,length:0.5))],look:"retro"),
            Preset(id:"noc",name:"Noc",shots:[cut(4),cut(2),cut(2),cut(4,dark)],look:"noc"),
            Preset(id:"zima",name:"Zima",shots:[slow(4,0.8),slow(3,0.8),slow(4,0.8,mix)],taste:.calm,look:"zima"),
            Preset(id:"stopklatka",name:"Stop-klatka",shots:[hit(4),stop(2),hit(2),hit(2),stop(2),hit(4),stop(2)],taste:.fast,look:"mocny"),
            Preset(id:"pokaz",name:"Pokaz",shots:[still(8,4),still(8,4,mix),still(4,3,mix),still(8,4,mix)],taste:.calm,stills:true),
            Preset(id:"szybki",name:"Szybki pokaz",shots:[still(2,1,nil,[bump]),still(1,0.5),still(1,0.5),still(2,1,jump),still(1,0.5),still(1,0.5),still(2,1,nil,[Trick(.flash,0.6,hits:[0])]),still(1,0.5),still(1,0.5)],look:"mocny",stills:true),
            Preset(id:"wspomnienia",name:"Wspomnienia",shots:[still(0,5),still(0,4.5,soft),still(0,5,soft),still(0,4.5,Join(kind:.burn,length:0.9))],taste:.people,inOrder:true,voice:0.35,words:.opening,look:"zachod",stills:true),
            Preset(id:"album",name:"Album",shots:[wall(2,4,2.5),still(4,2.5),wall(3,4,3),still(4,2.5)],stills:true)
        ]
    }()
    var worn:Worn? {shots.first?.worn}
    // A preset made by the user keeps its own cuts.
    var way:Way {own ? .single:.mix}
}

// Puts a film together from a preset. The same input always gives the same film.
struct Cook {
    struct Dish {var project:Project,short = false,drop:Double? /* on the timeline */,beats:[Project.Mark] = [],from = 0.0 /* where the song begins */,holds:[Hold] = []}
    // Where a film stops. The picture is cut out afterwards.
    struct Hold {let clip:UUID,path:String,at:Double}
    let base:Project,preset:Preset,recipe:Recipe
    let takes:[String:[Take]],fps:[String:Double],sizes:[String:CGSize],song:Clip?,found:Beats.Found?
    var parts:[String:[(Double,Double)]] = [:]    // of films in which the user chose a part
    var lost:Set<String> = []                     // files that are not on the disk now
    var bright:Set<String> = []                   // HDR and log: as a photo their picture would change its colours

    // Everything a film needs, as far as it is known now. What has not been looked through yet is simply missing.
    static func gather(_ base:Project,_ r:Recipe,_ preset:Preset,_ beats:[String:Beats.Found],parts:[String:[(Double,Double)]] = [:],look:Bool = true) async->Cook {
        var takes:[String:[Take]] = [:],fps:[String:Double] = [:],sizes:[String:CGSize] = [:],lost = Set<String>(),bright = Set<String>()
        for f in base.library {
            guard FileManager.default.fileExists(atPath:f.path) else {lost.insert(f.path);continue}
            if f.still,look {if let t = await Still.look(f.path) {takes[f.path] = [t]}} else if let t = Seen.get(f.path) {takes[f.path] = t}
            if let m = try? await MediaCache.shared.get(f.path) {fps[f.path] = m.fps;sizes[f.path] = m.upright;if m.hdr || m.log || !m.tagged {bright.insert(f.path)}}
        }
        let song = r.song.flatMap{p in base.music.first{$0.path==p && FileManager.default.fileExists(atPath:p)}}
        return Cook(base:base,preset:preset,recipe:r,takes:takes,fps:fps,sizes:sizes,song:song,found:song.flatMap{beats[$0.path]},parts:parts,lost:lost,bright:bright)
    }
    static func chance(_ a:Int,_ b:Int,_ c:Int)->Double {
        var h = UInt64(bitPattern:Int64(a &* 73856093 ^ b &* 19349663 ^ c &* 83492791)) &+ 0x9E3779B97F4A7C15
        h = (h ^ (h>>30)) &* 0xBF58476D1CE4E5B9;h = (h ^ (h>>27)) &* 0x94D049BB133111EB;return Double((h ^ (h>>31))>>11)/Double(1<<53)
    }
    // Beats without holes, from one moment of the file to another. A very quick pulse counts every second one.
    static func grid(_ all:[Double],strong:[Double],_ a:Double,_ b:Double)->[Double] {
        var x = all.sorted();guard x.count>=4 else {return []}
        func middle(_ v:[Double])->Double {let g = zip(v,v.dropFirst()).map{$1-$0}.sorted();return g[g.count/2]}
        var step = middle(x);guard step>0.1 else {return []}
        if step<0.3 {let odd = strong.first.flatMap{s in x.firstIndex{abs($0-s)<0.03}}.map{$0%2} ?? 0;x = x.enumerated().filter{$0.offset%2==odd}.map{$0.element};guard x.count>=2 else {return []};step = middle(x)}
        var out:[Double] = [],t = x[0]-step
        while t>=a-0.001 {out.insert(t,at:0);t -= step}
        for (p,q) in zip(x,x.dropFirst()) {let n = max(1,Int(((q-p)/step).rounded()));for i in 0..<n {out.append(p+(q-p)*Double(i)/Double(n))}}
        t = x.last!;while t<=b+0.001 {out.append(t);t += step}
        return out.filter{$0>=a-0.001 && $0<=b+0.001}
    }

    // One place of the film. pics: how many photos belong to it, 0 when nobody has decided yet.
    private struct Spell {var from:Double,to:Double,shot:PresetShot,pics = 0,cuts:[Double] = []}
    private struct Room {let film:Int,path:String,from:Double,to:Double}
    // Worth of a recording at every quarter of a second, summed up from its beginning.
    private struct Worth {
        let sums:[Double]
        func mean(_ a:Double,_ b:Double)->Double {let i = min(sums.count-2,max(0,Int(a*4))),j = min(sums.count-1,max(i+1,Int((b*4).rounded(.up))));return (sums[j]-sums[i])/Double(j-i)}
    }
    private func worth(_ films:[Clip])->[String:Worth] {
        let moves = takes.values.flatMap{$0.map{$0.motion}}.sorted()
        func rank(_ v:Double)->Double {guard moves.count>1 else {return 0.5};var lo = 0,hi = moves.count;while lo<hi {let k = (lo+hi)/2;if moves[k]<v {lo = k+1} else {hi = k}};return Double(lo)/Double(moves.count-1)}
        var out:[String:Worth] = [:]
        for f in films {
            let all = takes[f.path] ?? [],crisp = max(0.15,all.map{$0.sharp}.sorted().dropLast(all.count/10).last ?? 0)
            var sums = [0.0]
            for i in 0..<max(1,Int((f.end*4).rounded(.up))) {
                let t = (Double(i)+0.5)/4;var v = 50.0
                if let k = all.first(where:{t>=$0.from && t<$0.to}) ?? all.last {
                    let r = rank(k.motion)
                    switch preset.taste {
                    case .best:v = k.score*0.8+r*20
                    case .calm:v = k.score*0.85+(1-r)*15
                    case .people:v = k.score*0.7+(k.people>0 ? 30:0)
                    // Flying shakes and blurs by nature, so speed counts most and only a really bad picture is left out.
                    case .fast:v = 60*r+25*min(1,k.sharp/crisp)+15*max(0,1-k.clipped*2)-(k.light<0.06 ? 40:0)
                    }
                }
                // The first and the last second is usually a hand on the button.
                if f.length>6,t<f.start+1 || t>f.end-1 {v -= 14}
                sums.append(sums.last!+v)
            }
            out[f.path] = Worth(sums:sums)
        }
        return out
    }
    // The frame is always filled. What is cut off is chosen by where the person is, or whatever catches the eye.
    private func aim(_ path:String,_ a:Double,_ b:Double,_ frame:CGSize,_ zoom:Double = 1)->Framing {
        let f = Framing(fit:.fill,zoom:zoom);guard let size = sizes[path] else {return f}
        let seen = (takes[path] ?? []).filter{$0.to>a && $0.from<b && $0.middle != nil},people = seen.filter{$0.people>0},use = people.isEmpty ? seen:people
        guard !use.isEmpty else {return f}
        let n = Double(use.count);return f.centred(CGPoint(x:use.reduce(0.0){$0+$1.middle!.x}/n,y:use.reduce(0.0){$0+$1.middle!.y}/n),size,frame)
    }
    private func slowest(_ path:String)->Double {let f = fps[path] ?? 30;return f<Double(base.fps)*1.3 ? 1:max(0.25,Double(base.fps)/f)}

    func make() throws->Dish {
        let all = base.library.filter{!lost.contains($0.path)},films = all.filter{!$0.still},photos = all.filter{$0.still}
        guard !all.isEmpty || base.library.isEmpty else {throw Failure.message(tr("Brakuje plików wszystkich filmów i zdjęć z biblioteki. Podłącz dysk."))}
        guard !all.isEmpty else {throw Failure.message(tr("Najpierw dodaj filmy albo zdjęcia do biblioteki."))}
        var rooms:[Room] = []
        for (n,f) in films.enumerated() {
            // Parts chosen by hand win over the whole recording.
            let p = (parts[f.path] ?? []).map{(max(f.start,$0.0),min(f.end,$0.1))}.filter{$0.1-$0.0>0.05}
            if p.isEmpty {rooms.append(Room(film:n,path:f.path,from:f.start,to:f.end))} else {for x in p {rooms.append(Room(film:n,path:f.path,from:x.0,to:x.1))}}
        }
        // MARK: music
        let taps = song.map{s in base.taps.filter{$0.path==s.path}} ?? [],heard = taps.count>=4 ? taps.map{$0.t}:found?.reason==nil ? found?.beats ?? []:[]
        let strong = taps.count>=4 ? taps.filter{$0.strong}.map{$0.t}:found?.bars ?? []
        var beats = song.map{Cook.grid(heard,strong:strong,$0.start,$0.end)} ?? []
        let tempo = [2,1,0.5][min(2,max(0,recipe.tempo))],stretch = [1.4,1,0.65][min(2,max(0,recipe.tempo))]
        func near(_ t:Double)->Double {beats.min{abs($0-t)<abs($1-t)} ?? t}
        var long = recipe.seconds>0 ? recipe.seconds:song?.length ?? 30
        var begin = song.map{s in beats.isEmpty ? s.start:strong.first{$0>=s.start}.map(near) ?? beats[0]} ?? 0
        var fall:Double?
        if !preset.lead.isEmpty {
            if let s = song {
                let from = beats.first ?? s.start
                let d = recipe.drop ?? found?.entries.filter{$0.0>=from+2 && $0.0<=s.end-4}.max{$0.1<$1.1}?.0 ?? min(s.end-1,from+min(long,s.end-from)*0.35)
                let before = min(12,max(3,long*0.4))
                // A long film asked for by hand starts earlier, or the song would end before it does.
                let latest = recipe.seconds>60 ? min(d-before,s.end-long):d-before
                begin = recipe.begin ?? near(max(from,latest));fall = max(0,near(d)-begin)
            } else {fall = recipe.drop.map{min(long-1,$0)} ?? long*0.35}
        }
        if let s = song {long = min(long,s.end-begin)}
        if !beats.isEmpty {beats = beats.filter{$0>=begin-0.001}.map{$0-begin};if long<beats.last ?? 0,let b = beats.filter({$0<=long+0.3}).last,b>2 {long = b}}
        guard long>=1 else {throw Failure.message(tr("Ta muzyka jest za krótka na film."))}

        var p = base;p.clips = [];p.layers = [];p.titles = [];p.bars = [];p.marks = [];p.metro = nil;p.chosen = nil;p.sources = base.library;p.version = max(2,p.version)
        let look = Vibe.find(recipe.look ?? preset.look),value = worth(films);var short = false,holds:[Hold] = []
        func dress(_ c:inout Clip,_ s:PresetShot) {
            c.worn = recipe.look==nil && preset.look==nil ? s.worn:look?.worn
            var t = s.tricks.map{x->Trick in var n = x;if !x.hits.isEmpty {n.hits = x.hits.map{$0+c.start+0.0005}.filter{$0<c.end-0.001};if n.hits.isEmpty {n.hits = [c.start+0.0005]}};return n}
            for x in look?.tricks ?? [] where !t.contains(where:{$0.kind==x.kind}) {t.append(x)}
            c.tricks = Array(t.prefix(Trick.most))
            if song != nil {c.muted = preset.voice==0;c.volume = preset.voice==0 ? 1:preset.voice}
        }
        // MARK: two films side by side
        if preset.pairs {
            guard all.count>=2 else {throw Failure.message(tr("Do tego presetu potrzeba dwóch filmów albo zdjęć. Pierwsze to „Przed”, drugie „Po”."))}
            let n = all.count/2,layout:Pane.Layout = base.format == .tall ? .rows2:.columns2;var at = 0.0
            for k in 0..<n {
                let two = [all[2*k],all[2*k+1]].map{f->(Clip,Double,Double) in if f.still {return (f,Still.middle,Still.middle+120)};let r = rooms.first{$0.path==f.path}!;return (f,r.from,r.to)}
                var d = min((long-at)/Double(n-k),two.map{$0.2-$0.1}.min()!);if !beats.isEmpty,let b = beats.filter({$0<=at+d+0.001}).last,b-at>=1 {d = b-at}
                guard d>=0.5 else {continue}
                let cuts = two.enumerated().map{i,x->Clip in
                    let best = x.0.still ? x.1:stride(from:x.1,through:x.2-d,by:0.5).max{a,b in score(a)<score(b)} ?? x.1
                    func score(_ a:Double)->Double {(value[x.0.path]?.mean(a,a+d) ?? 50)+Cook.chance(recipe.seed,k*2+i,Int(a*2))*(recipe.seed==0 ? 2:30)}
                    var c = Clip(path:x.0.path,start:best,end:min(x.2,best+d));dress(&c,preset.shots[0]);c.tricks = [];return c
                }
                var home = cuts[0];home.id = UUID();p.clips.append(home)
                let id = try p.split(cuts,layout,over:p.clips.count-1);p.setLine(id,6,true);at = p.length
                for i in p.layers.indices.suffix(2) {let c = p.layers[i].clip,slot = Slot(format:base.format,pane:p.layers[i].pane);p.layers[i].clip.setFraming(aim(c.path,c.start,c.end,slot.size),slot)}
            }
            guard at>0 else {throw Failure.message(tr("Te filmy są za krótkie."))}
            short = at<long-1.5 && recipe.seconds>0
            for (i,t) in [tr("Przed"),tr("Po")].enumerated() {
                let id = try p.addTitle(t,at:0,length:at);let k = p.titles.firstIndex{$0.id==id}!
                p.titles[k].look = .box;p.titles[k].size = 0.8;p.titles[k].soft = false
                p.titles[k].spotX = layout.rows ? 0.5:0.25+0.5*Double(i);p.titles[k].spotY = layout.rows ? 0.07+0.5*Double(i):0.09
            }
            long = at
        } else if let n = preset.panes {
            // MARK: three films at once
            let layout:Pane.Layout = base.format == .tall ? .rows3:.columns3;var at = 0.0,k = 0,used:[String:[(Double,Double)]] = [:]
            while at<long-0.4,k<300 {
                let s = preset.shots[k%preset.shots.count];var d = max(1,s.secs*stretch)
                if let i = beats.lastIndex(where:{$0<=at+0.02}),i+1<beats.count {d = beats[min(beats.count-1,i+max(1,Int((s.beats*tempo).rounded())))]-at}
                if long-at-d<1 {d = long-at}
                // The best place of a film that is not in this film yet. Photos never run out.
                func place(_ f:Clip,_ d:Double)->Double? {
                    if f.still {return Still.middle}
                    let taken = used[f.path] ?? [];var best:(Double,Double)?
                    for r in rooms where r.path==f.path && r.to-r.from>=d {
                        for a in Array(stride(from:r.from,through:r.to-d,by:0.25))+[r.to-d] where !taken.contains(where:{a<$0.1 && a+d>$0.0}) {
                            let v = (value[f.path]?.mean(a,a+d) ?? 50)+Cook.chance(recipe.seed,k,Int(a*4))*(recipe.seed==0 ? 2:30)
                            if best==nil || v>best!.1 {best = (a,v)}
                        }
                    }
                    return best?.0
                }
                // Films take turns. One that has nothing left gives its field to the next.
                func fill(_ d:Double)->[Clip]? {
                    let before = used;var out:[Clip] = []
                    // With as many films as fields they change places, or every cut would show the same picture.
                    for i in 0..<n {
                        let here = Set(out.map{$0.path}),from = k*n+i+(n%all.count==0 ? k:0),line = (0..<all.count).map{(j:Int)->Clip in all[(from+j)%all.count]}
                        let turn = line.filter{!here.contains($0.path)}+line.filter{here.contains($0.path)}
                        guard let (f,a) = turn.lazy.compactMap({f in place(f,d).map{(f,$0)}}).first else {used = before;return nil}
                        used[f.path,default:[]].append((a,a+d))
                        var c = Clip(path:f.path,start:a,end:a+d);dress(&c,s);c.tricks = [];out.append(c)
                    }
                    return out
                }
                var cuts = fill(d);while cuts==nil,d>1.2 {d *= 0.6;if let b = beats.filter({$0<=at+d+0.001}).last,b-at>=0.6 {d = b-at};cuts = fill(d)}
                guard let cuts else {break}
                var home = cuts[0];home.id = UUID();p.clips.append(home)
                let id = try p.split(cuts,layout,over:p.clips.count-1);p.setLine(id,6,true);at = p.length
                for i in p.layers.indices.suffix(n) {let c = p.layers[i].clip,slot = Slot(format:base.format,pane:p.layers[i].pane);p.layers[i].clip.setFraming(aim(c.path,c.start,c.end,slot.size),slot)}
                k += 1
            }
            guard at>0 else {throw Failure.message(tr("Te filmy są za krótkie."))}
            short = at<long-1.5 && recipe.seconds>0;long = at
        } else {
            // MARK: lengths of the shots
            var slots:[Spell] = [],t = 0.0,i = 0,late = false,first:Int?
            // MARK: groups of photos
            let way = recipe.way ?? preset.way,alone = films.isEmpty,grouped = way != .single && photos.count>=2
            let slow = preset.taste == .calm || preset.taste == .people
            // A unit is a beat, or two, or a half of it, whatever is the nearest to a comfortable pace.
            let pulse = beats.count>1 ? (beats.last!-beats[0])/Double(beats.count-1):0.5
            let wish = (slow ? 0.9:0.5)*[1.6,1,0.62][min(2,max(0,recipe.tempo))],unit = [0.25,0.5,1,2,4].min{abs(log2($0*pulse/wish))<abs(log2($1*pulse/wish))}!
            func after(_ t:Double,_ n:Double)->Double {
                let n = n*unit;guard beats.count>1,let k = beats.lastIndex(where:{$0<=t+0.02}) else {return t+n*pulse}
                func at(_ x:Double)->Double {let j = Int(x);return j+1<beats.count ? beats[j]+(beats[j+1]-beats[j])*(x-Double(j)):beats.last!+(x-Double(beats.count-1))*pulse}
                let base = Double(k)+(k+1<beats.count ? max(0,t-beats[k])/(beats[k+1]-beats[k]):max(0,t-beats[k])/pulse);return max(t,at((base*4).rounded()/4+n))
            }
            // When the photos of a group come, in units from its beginning.
            func steps(_ k:Show.Kind,_ n:Double)->[Double] {
                switch k {
                case .stack:return [0,0.5,1,1.5,2,2.5,3,3.5,4,4.5,5,6].filter{$0<n}
                case .prints:return stride(from:0.0,to:n,by:1).map{$0}
                case .nest,.strip:return stride(from:0.0,to:n,by:2).map{$0}
                case .grid:return n<=4 ? [0,1,2,3].filter{$0<n}:[0,0.5,1,1.5,2,2.5,3,3.5,4]+stride(from:5.0,to:n,by:0.5)
                case .burst:
                    // Fast at first, then slower and slower, as in reels full of photos.
                    var out:[Double] = [];let long = unit*pulse
                    for (a,b,m) in [(0.0,4.0,6.0),(4,6,4),(6,8,3),(8,12,2),(12,1000,1)] {
                        var m = m;while m>1,long/m<Show.Kind.burst.least {m = (m/2).rounded(.up)}
                        var x = a;while x<min(b,n)-0.01 {out.append(x);x += 1/m}
                    }
                    return out
                }
            }
            // Photos already asked for, so a long film does not show the same few for ever.
            var asked = 0,turnOf = recipe.seed,rest = 0.0;let most = photos.count*(alone || preset.stills==true ? 12:3)
            let order:[Way] = (slow ? [.strip,.prints,.grid,.nest,.stack]:[.strip,.stack,.grid,.burst,.prints,.nest,.punch]).filter{$0 != .burst || photos.count>=6}
            // The strongest place of the music gets the fastest photos.
            let peaks:[(Double,Double)] = (found?.entries ?? []).map{($0.0-begin,$0.1)},loudest = peaks.filter{$0.0>=4 && $0.0<=long-4}.max{$0.1<$1.1}
            let high:Double? = fall ?? loudest?.0;var peaked = false
            func put(_ s:PresetShot,_ to:Double,_ pics:Int,_ cuts:[Double] = []) {slots.append(Spell(from:t,to:to,shot:s,pics:pics,cuts:cuts));asked += s.show == .burst ? 0:pics;t = to}
            // Returns false when there is no room for a group here.
            func group()->Bool {
                let step = after(t,1)-t;guard step>0.05,long-t>=step*2.5 else {return false}
                var end = long,pick = way,peak = false
                if let h = high,!peaked,h>t+0.1 {
                    if h-t<step*3 {if fall != nil && !late {return false}} else if after(t,way == .mix ? 14:10)>h {end = h}
                } else if let h = high,!peaked,abs(h-t)<=0.1 {peaked = true;peak = true}
                if way == .mix {pick = peak && !slow && photos.count>=6 ? .burst:order[((turnOf%order.count)+order.count)%order.count];turnOf += 1}
                func close(_ n:Double)->Double {let to = min(end,after(t,n));return end-to<step*2.5 ? end:to}
                if pick == .punch {
                    let whip = Join(kind:.whip,length:0.3),zoom = Join(kind:.zoom,length:0.3)
                    let row:[(Double,Join?,[Trick])] = [(2,nil,[Trick(.punch,0.5,hits:[0])]),(1,whip,[]),(1,nil,[Trick(.flash,0.7,hits:[0])]),(2,zoom,[]),(1,nil,[Trick(.shake,0.4,hits:[0])]),(1,whip,[])]
                    for (n,j,x) in row {
                        guard end-t>0.36 else {break}
                        var to = after(t,n);if to-t<0.36 {to = after(t,n*2)};if end-to<0.4 {to = end}
                        var s = PresetShot(beats:n,secs:to-t);s.join = j;s.tricks = x;put(s,to,1)
                    }
                    return true
                }
                guard let k = pick.kind else {return false}
                func one(_ n:Double,_ pics:Int,_ cuts:[Double]) {
                    let to = close(n),at = cuts.map{after(t,$0)}.filter{$0<to-0.04};var s = PresetShot(secs:to-t);s.show = k;if slow,t>0 {s.join = Join(kind:.dissolve,length:0.6)}
                    put(s,to,max(1,min(pics,at.count,photos.count)),at)
                }
                switch k {
                case .burst:let c = steps(k,16);one(16,min(Show.most,c.count),c)
                case .grid:
                    // Two, four, nine, as far as there are photos for it. Each field count is a part of its own.
                    let all = photos.count>=9 ? [2,4,9]:photos.count>=4 ? [2,4]:[2]
                    for n in all where end-t>=step*2.5 || t==0 {
                        if n==2 {one(4,2,[0,1])} else if n==4 {one(4,4,[0,1,2,3])} else {one(8,min(18,photos.count),steps(k,7))}
                    }
                case .stack,.prints:let c = Array(steps(k,8).prefix(photos.count)),n = min(8,max(4,(c.last ?? 0).rounded(.up)+2));one(n,c.count,c)
                case .nest,.strip:let c = steps(k,8);one(8,c.count,c)
                }
                return true
            }
            while t<long-0.05,slots.count<1800 {
                if !late,let f = fall,t>=f-0.05 {late = true;i = 0;first = slots.count}
                // With films between them, groups take the share that the user chose. The music comes in with a film.
                let much = min(2,max(0,recipe.photos)),wait = min(long*[0.4,0.25,0.15][much],(preset.stills==true ? [12.0,6,3]:[24,12,6])[much]*unit*pulse)
                if grouped,asked<most,alone || (rest>=wait-0.05 && first != slots.count),group() {rest = 0;continue}
                if grouped,alone,asked>=most {long = t;short = true;break}
                let list = !late && fall != nil && !preset.lead.isEmpty ? preset.lead:preset.shots,s = list[i%list.count];i += 1
                var to:Double
                if s.beats>0,let k = beats.lastIndex(where:{$0<=t+0.02}),k+1<beats.count {
                    var n = max(1,Int((s.beats*tempo).rounded()));while k+n<beats.count,beats[k+n]-t<0.36 {n += 1}
                    to = beats[min(beats.count-1,k+n)]
                } else {
                    to = t+max(0.4,s.secs*stretch)
                    if let b = beats.min(by:{abs($0-to)<abs($1-to)}),abs(b-to)<0.6,b-t>=0.36 {to = b}
                }
                if to<=t+0.1 {to = t+max(0.4,s.secs)}
                if !late,let f = fall,to>f-0.4 {to = max(f,t+0.2)}
                if long-to<max(0.36,(to-t)*0.45) {to = long}
                // A preset saved from a film with groups has them in the same places.
                if let k = s.show,!photos.isEmpty {let at = steps(k,(to-t)/(unit*pulse)).map{after(t,$0)}.filter{$0<to-0.04};put(s,to,max(1,min(at.count,photos.count)),at)}
                else {rest += to-t;slots.append(Spell(from:t,to:to,shot:s,pics:grouped && alone ? 1:0));t = to}
            }
            // MARK: which shots are photos
            var lens:[Int:[Clip]] = [:],line:[Clip] = [],turn = 0
            // The next photo. When all were shown they come again in another order, but not at once.
            func photo(_ last:[Clip],_ here:[Clip] = [])->Clip? {
                guard !photos.isEmpty else {return nil}
                if line.isEmpty {
                    guard turn<(films.isEmpty || preset.stills==true ? 3:1) else {return nil}
                    let k = turn;turn += 1
                    line += recipe.seed==0 && k==0 || preset.inOrder ? photos:photos.enumerated().sorted{Cook.chance(recipe.seed,k*97+$0.offset,5)<Cook.chance(recipe.seed,k*97+$1.offset,5)}.map{$0.element}
                }
                // Not one shown a moment ago, and never twice at once. With very few photos the rule gives way step by step.
                for no in [last+here,Array(last.prefix(2))+here,Array(last.prefix(1))+here,here] {
                    func fits(_ x:Clip)->Bool {!no.contains{$0.path==x.path}}
                    if let i = line.firstIndex(where:fits) {return line.remove(at:i)}
                    if let x = photos.first(where:fits) {return x}
                }
                return line.removeFirst()
            }
            // Photos on both sides of a shot, those right at its edges first. A group with more changes than photos goes round, so it may end with any of them.
            func beside(_ n:Int)->[Clip] {
                var edge:[Clip] = [],rest:[Clip] = []
                if let a = lens[n-1],!a.isEmpty {edge.append(a[ending(n-1,a.count)]);rest += a}
                if let b = lens[n+1],!b.isEmpty {edge.append(b[0]);rest += b}
                return edge+rest
            }
            func ending(_ n:Int,_ count:Int)->Int {
                guard count>1 else {return 0}
                guard let k = slots[n].shot.show else {return count-1}
                let from = slots[n].from,cuts = [0]+slots[n].cuts.map{$0-from}.filter{$0>0.02 && $0<slots[n].to-from}
                return (Show(kind:k,photos:[],cuts:cuts).moments.count-1)%count
            }
            func share() {
                lens = [:];line = [];turn = 0;guard !photos.isEmpty else {return}
                if slots.contains(where:{$0.pics>0}) {
                    // Photos go round and round, every time in another order.
                    var row:[Clip] = [],k = 0
                    func deal() {row += (recipe.seed==0 && k==0) || preset.inOrder ? photos:photos.enumerated().sorted{Cook.chance(recipe.seed,k*97+$0.offset,5)<Cook.chance(recipe.seed,k*97+$1.offset,5)}.map{$0.element};k += 1}
                    var before:[String] = []
                    for n in slots.indices where slots[n].pics>0 {
                        var got:[Clip] = []
                        while got.count<slots[n].pics {
                            if row.count<photos.count {deal()}
                            func new(_ x:Clip)->Bool {!got.contains{$0.path==x.path}}
                            // Not one of the last two, or with very few photos at least not the last one.
                            var pick = row.firstIndex{x in new(x) && !(got.count<2 && before.suffix(2).contains(x.path))}
                            if pick==nil,got.isEmpty,let old = before.last {
                                pick = row.firstIndex{$0.path != old}
                                if pick==nil,let other = photos.first(where:{$0.path != old}) {row.insert(other,at:0);pick = 0}
                            }
                            guard let j = pick ?? row.firstIndex(where:new) else {break}
                            got.append(row.remove(at:j))
                        }
                        lens[n] = got;before = got.map{$0.path}
                        if !got.isEmpty {before.append(before[ending(n,got.count)])}
                    }
                    if grouped {return}
                }
                let open = slots.indices.filter{slots[$0].pics==0 && (films.isEmpty || slots[$0].shot.hold != true)}
                var mine = open
                if !films.isEmpty {
                    let part = preset.stills==true ? [0.5,0.75,1]:[0.15,0.33,0.6],free = open.filter{$0 != first}
                    var k = max(1,Int((Double(free.count)*part[min(2,max(0,recipe.photos))]).rounded()));if preset.stills != true {k = min(k,photos.count)}
                    k = min(k,free.count);mine = []
                    for j in 0..<k {
                        // Spread evenly, and if a strong beat is near, right on it.
                        let e = min(free.count-1,Int((Double(j)+0.5)/Double(k)*Double(free.count))),near = [e,e-1,e+1].filter{free.indices.contains($0) && !mine.contains(free[$0])}
                        if let n = near.first(where:{i in strong.contains{abs($0-begin-slots[free[i]].from)<0.03}}) ?? near.first {mine.append(free[n])}
                    }
                    mine.sort()
                }
                var last:[Clip] = []
                for n in mine {
                    var got:[Clip] = [];let want = min(slots[n].shot.wall ?? 1,photos.count)
                    for _ in 0..<want {if let x = photo(last+beside(n),got) {got.append(x)}}
                    if got.isEmpty {break}
                    lens[n] = got;last = got
                }
            }
            func held(_ n:Int)->Bool {slots[n].shot.hold==true && n>0 && lens[n-1]==nil && slots[n-1].shot.hold != true && !films.isEmpty}
            // MARK: which place of which film
            var taken:[Int:(room:Room,from:Double,to:Double)] = [:],spent:[Int:Double] = [:]
            // What the music comes in with is chosen first, so it gets the best place.
            var splits = 0
            again:while true {
            taken = [:];spent = [:];share()
            for n in (first.map{[$0]} ?? [])+slots.indices.filter({$0 != first}) {
                if lens[n] != nil || held(n) {continue}
                let s = slots[n],d = s.to-s.from;var best:(Double,Room,Double,Double)?
                let goal = s.from/long*Double(films.count)
                for (ri,r) in rooms.enumerated() {
                    let span = d/s.shot.unit(slowest(r.path));guard r.to-r.from>=span-0.0001 else {continue}
                    let free = r.to-r.from-span,step = max(0.2,free/200),used = taken.values.filter{$0.room.path==r.path}
                    var extra = 0.0
                    if films.count>1 {
                        for k in [n-1,n+1] where taken[k]?.room.film==r.film {extra -= 22}
                        extra -= 45*(spent[r.film] ?? 0)/max(1,rooms.filter{$0.film==r.film}.reduce(0){$0+$1.to-$1.from})+Double(used.count)*3
                        if preset.inOrder {extra -= 30*abs(Double(r.film)+0.5-goal)}
                    }
                    var a = r.from
                    while a<=r.to-span+0.0001 {
                        let b = a+span
                        if !used.contains(where:{min($0.to,b)-max($0.from,a)>0.02}) {
                            var v = (value[r.path]?.mean(a,b) ?? 50)+extra+Cook.chance(recipe.seed,n*131+ri,Int(a*5))*(recipe.seed==0 ? 4:34)
                            if used.contains(where:{min(abs($0.from-b),abs($0.to-a))<0.8}) {v -= 8}
                            if preset.inOrder,used.contains(where:{u in u.from>a && taken.contains{$0.key<n && $0.value.from==u.from}}) {v -= 25}
                            if best==nil || v>best!.0 {best = (v,r,a,min(r.to,b))}
                        }
                        a += step;if free<0.0002 {break}
                    }
                }
                guard let b = best else {
                    if let x = photo(beside(n)) {lens[n] = [x];continue}
                    // No film is that long any more, so two shorter shots take its place.
                    let mid = (s.from+s.to)/2,cut = beats.min{abs($0-mid)<abs($1-mid)}.flatMap{abs($0-mid)<d*0.2 ? $0:nil} ?? mid
                    guard d>=1.6,splits<60 else {continue}
                    splits += 1;slots[n].to = cut;slots.insert(Spell(from:cut,to:s.to,shot:s.shot),at:n+1);if let k = first,n<k {first = k+1}
                    continue again
                }
                taken[n] = (b.1,b.2,b.3);spent[b.1.film,default:0] += b.3-b.2
            }
            break
            }
            // With too little film, photos meant for later come earlier instead of being lost behind the end.
            for n in slots.indices where taken[n]==nil && lens[n]==nil && !held(n) {
                let by = Set([n-1,n+1].flatMap{lens[$0] ?? []}.map{$0.path})
                guard let m = lens.keys.filter({$0>n+1 && !lens[$0]!.contains{by.contains($0.path)}}).max() else {continue}
                lens[n] = lens.removeValue(forKey:m)
            }
            // The film ends where there is nothing left to show.
            let count = slots.indices.first{n in taken[n]==nil && lens[n]==nil && !(held(n) && taken[n-1] != nil)} ?? slots.count
            guard count>0 else {throw Failure.message(tr("Za mało filmów i zdjęć na ten preset. Dodaj więcej albo wybierz szybsze tempo."))}
            if count<slots.count {short = true;long = slots[count-1].to}
            var shown = recipe.seed
            func enter(_ c:inout Clip,_ n:Int) {
                let s = slots[n].shot,d = slots[n].to-slots[n].from
                if n>0,var j = s.join {j.length = min(j.length,0.45*min(d,slots[n-1].to-slots[n-1].from));if j.valid {c.join = j}}
                dress(&c,s)
            }
            for n in 0..<count {
                let long = slots[n].to-slots[n].from
                if let some = lens[n],let kind = slots[n].shot.show {
                    var c = Clip(path:some[0].path,start:Still.middle,end:Still.middle+long);var cuts = [Still.middle]
                    for x in slots[n].cuts.map({$0-slots[n].from+Still.middle}) where x>cuts.last!+0.02 && x<c.end {cuts.append(x)}
                    let seen = some.prefix(Show.most).map{p->Show.Photo in let m = takes[p.path]?.first?.middle ?? CGPoint(x:0.5,y:0.45);return Show.Photo(path:p.path,x:min(1,max(0,m.x)),y:min(1,max(0,m.y)))}
                    c.show = Show(kind:kind,photos:Array(seen),cuts:Array(cuts.prefix(Show.most)),seed:(recipe.seed+n)%1000);enter(&c,n);p.clips.append(c);continue
                }
                if let some = lens[n] {
                    func sight(_ c:Clip)->Still.Sight {Still.Sight(size:sizes[c.path] ?? base.format.size,middle:takes[c.path]?.first?.middle ?? CGPoint(x:0.5,y:0.45))}
                    func one(_ c:Clip,_ pane:Pane? = nil)->Clip {
                        var x = Clip(path:c.path,start:Still.middle,end:Still.middle+long);let v = sight(c),slot = Slot(format:base.format,pane:pane)
                        x.drift(Drift.next(shown,v,slot.size),Drift.power(long),v,slot);shown += 1;return x
                    }
                    var c = one(some[0]);enter(&c,n);p.clips.append(c)
                    if some.count>1 {
                        let layout:Pane.Layout = base.format == .tall ? some.count==3 ? .rows3:.rows2:some.count==3 ? .columns3:.columns2
                        let parts = some.map{f->Clip in var x = Clip(path:f.path,start:Still.middle,end:Still.middle+long);dress(&x,slots[n].shot);return x}
                        let id = try p.split(parts,layout,over:p.clips.count-1);p.setLine(id,18,true)
                        for (k,i) in p.layers.indices.suffix(some.count).enumerated() {let m = one(some[k],p.layers[i].pane);p.layers[i].clip.frames = m.frames;p.layers[i].clip.ends = m.ends}
                    }
                    continue
                }
                if held(n),let was = p.clips.last {
                    // The picture stands where the film stopped, comes a little closer and then the film goes on.
                    let key = base.format.rawValue,at = max(was.start,was.end-0.04);var c = Clip(path:was.path,start:Still.middle,end:Still.middle+long)
                    let f = was.ends[key] ?? was.framing(base.format);c.frames[key] = f;var e = f;e.zoom = min(4,f.zoom*1.1);c.ends[key] = e
                    if bright.contains(was.path),let film = films.first(where:{$0.path==was.path}) {
                        // The recording itself, as slow as it can be, keeps its colours in every kind of file.
                        let need = 0.1001*long,a = max(film.start,min(was.end,film.end-need))
                        c.path = was.path;c.start = a;c.end = min(film.end,a+need);c.speed = (c.end-a)/long;c.speedEnd = c.speed
                        enter(&c,n);c.muted = true;p.clips.append(c);continue
                    }
                    enter(&c,n);holds.append(Hold(clip:c.id,path:was.path,at:at));p.clips.append(c);continue
                }
                let s = slots[n].shot,x = taken[n]!,low = slowest(x.room.path),span = x.to-x.from
                var c = Clip(path:x.room.path,start:x.from,end:x.to)
                c.speed = max(low,s.speed);c.speedEnd = max(low,s.speedEnd);c.knots = s.knots.map{Knot(at:x.from+$0.at*span,speed:max(low,$0.speed))}
                if recipe.blur {c.blend = s.blend;c.rush = s.rush;c.rushEnd = s.rushEnd}
                // The place that stays sharp is the rider in front, when there is one.
                if c.rush>0 || c.rushEnd>0 {
                    let seen = (takes[x.room.path] ?? []).filter{$0.to>x.from && $0.from<x.to && $0.people>0}.compactMap{$0.middle}
                    if !seen.isEmpty {c.rushX = min(1,max(0,seen.reduce(0){$0+$1.x}/Double(seen.count)));c.rushY = min(1,max(0,seen.reduce(0){$0+$1.y}/Double(seen.count)))}
                }
                c.setFraming(aim(x.room.path,x.from,x.to,base.format.size,s.zoom),base.format)
                if s.zoomEnd != s.zoom {c.ends[base.format.rawValue] = aim(x.room.path,x.from,x.to,base.format.size,s.zoomEnd)}
                enter(&c,n);p.clips.append(c)
            }
            long = p.length
        }
        // MARK: music, words, bars
        if let s = song {
            p.addMusicSource(s);let id = try p.addMusic(Clip(path:s.path,start:begin,end:min(s.end,begin+long)),at:0),k = p.layers.firstIndex{$0.id==id}!
            p.layers[k].limit = s.end;p.layers[k].clip.volume = 0.8;p.layers[k].clip.fadeOut = min(1.2,long/4);p.layers[k].guide = Tunes.recorded(s.path)
        }
        if preset.bars {try p.addBars(at:0,length:long);p.bars[0].slideIn = 0;p.bars[0].slideOut = 0}
        let lines = recipe.words.split(whereSeparator:{$0.isNewline}).map{$0.trimmingCharacters(in:.whitespaces)}.filter{!$0.isEmpty}
        func write(_ s:String,_ at:Double,_ l:Double,_ f:(inout Title)->Void) throws {let id = try p.addTitle(String(s.prefix(Title.most)),at:at,length:l);f(&p.titles[p.titles.firstIndex{$0.id==id}!])}
        switch preset.words {
        case .none:break
        case .opening:if !lines.isEmpty {try write(lines.joined(separator:"\n"),0.3,min(3.2,long-0.4)) {$0.place = .middle;$0.move = recipe.moving ? .words:nil}}
        case .big:if !lines.isEmpty {try write(lines.joined(separator:"\n"),0,min(2.2,long)) {$0.place = .middle;$0.look = .big;$0.size = 1.2;$0.soft = false;$0.move = recipe.moving ? .pop:nil}}
        case .trailer:
            for (n,s) in lines.prefix(8).enumerated() {
                let last = n==min(8,lines.count)-1,part = long/Double(min(8,lines.count)),l = min(last ? 2.6:1.7,part*0.8)
                try write(s,last ? long-l-0.2:part*(Double(n)+0.25),l) {$0.place = .middle;$0.look = .big;$0.size = last ? 1.3:1;$0.move = recipe.moving ? last ? .stamp:.rise:nil}
            }
        }
        for c in preset.captions where c.at<long-0.4 {try write(c.title.text,c.at,min(c.title.length,long-c.at)) {t in let (id,pin,l) = (t.id,t.pin,t.length);t = c.title;t.id = id;t.pin = pin;t.length = l;if !recipe.moving {t.move = nil}}}
        if recipe.sounds {try sound(&p,fall)}
        try p.validate()
        return Dish(project:p,short:short,drop:fall,beats:beats.filter{$0<=long+0.001}.map{b in Project.Mark(t:b,strong:strong.contains{abs($0-begin-b)<0.03})},from:begin,holds:holds)
    }
    // Whooshes on transitions and on some plain cuts, a hit where the music comes in. Never two close together.
    private func sound(_ p:inout Project,_ fall:Double?) throws {
        let soft = song==nil ? 0.6:0.5;var last = -9.0,k = recipe.seed,at = 0.0
        func put(_ w:String,_ t:Double,_ v:Double) throws {if let s = Bank.find(w) {try p.addSound(s,at:t,volume:v)}}
        let drop = fall.flatMap{f in f>1.5 && f<p.length-0.5 ? f:nil}
        if let drop {try put("narastanie",drop-0.05,soft*0.7);try put("uderzenie",drop,soft)}
        for (i,c) in p.clips.enumerated() {
            defer {at += c.length}
            guard i>0,at-last>=(c.join==nil ? 2.4:1),drop.map({abs($0-at)>1}) ?? true,at<p.length-0.3,p.layers.count<60 else {continue}
            let all = c.join==nil ? ["swist_lekki","swist","swist_przejscie"]:["swist","swist_gleboki","machniecie","swist_wsteczny"]
            try put(all[k%all.count],at,soft*(c.join==nil ? 0.6:1));k += 1;last = at
        }
    }
    // The whole work, with the pictures of stopped films.
    func serve(_ stills:URL) async throws->Dish {
        var d = try make()
        for h in d.holds {
            try Task.checkCancellation()
            let path = try await Still.freeze(h.path,h.at,in:stills);if let i = d.project.clips.firstIndex(where:{$0.id==h.clip}) {d.project.clips[i].path = path}
        }
        return d
    }
}

extension Preset {
    enum Keep:String,CaseIterable {case cuts = "Cięcia",colour = "Kolor",joins = "Przejścia",pace = "Prędkość i smuga",tricks = "Efekty",words = "Napisy i pasy"}
    // What a finished montage can teach.
    init(_ p:Project,_ name:String,_ keep:Set<Keep>,beats:[Double]) {
        let list = p.clips.prefix(200).enumerated().map {n,c->PresetShot in
            let a = p.offset(n),b = a+c.length;var s = PresetShot(secs:max(0.2,c.length));s.show = c.show?.kind
            func on(_ t:Double)->Int? {beats.indices.min{abs(beats[$0]-t)<abs(beats[$1]-t)}.flatMap{abs(beats[$0]-t)<0.07 ? $0:nil}}
            if let i = on(a),let j = on(b),j>i {s.beats = Double(j-i)}
            if !keep.contains(.cuts) {s.beats = 0;s.secs = 3}
            if keep.contains(.pace) {
                s.speed = c.speed;s.speedEnd = c.speedEnd;s.knots = c.inner.map{Knot(at:($0.at-c.start)/c.span,speed:$0.speed)};s.blend = c.blend;s.rush = c.rush;s.rushEnd = c.rushEnd
                let k = p.format.rawValue;if c.ends[k] != nil {s.zoom = c.frames[k]?.zoom ?? 1;s.zoomEnd = c.ends[k]!.zoom}
            }
            if keep.contains(.joins) {s.join = c.join}
            if keep.contains(.colour) {
                // The evening out of light belongs to that one recording, so only the look goes on.
                var w = c.worn ?? (try? c.styled(name)).map{Worn(style:$0)}
                w?.style.grade.lut = nil;w?.style.grade.masks = [];s.worn = w
            }
            if keep.contains(.tricks) {s.tricks = c.tricks.map{t in var n = t;n.hits = t.hits.filter{$0>=c.start-0.001 && $0<c.end}.map{max(0,$0-c.start)};return n}}
            return s
        }
        self.init(id:"u-"+UUID().uuidString.lowercased(),name:name,shots:Array(list),own:true)
        if keep.contains(.words) {
            bars = !p.bars.isEmpty
            captions = p.titles.prefix(20).compactMap{t in p.shown(t).map{Caption(title:t,at:$0.from)}}
        }
        stills = p.clips.filter{$0.still}.count*2>p.clips.count ? true:nil
        if let c = p.clips.first,!c.muted,p.layers.contains(where:{$0.kind == .audio}) {voice = min(1,c.volume)}
    }
}
// Presets made by the user, one file for each. The phone reads and writes the same files.
struct PresetShelf {
    static let most = 100
    let folder:URL
    private(set) var own:[Preset] = []
    private var files:[String:URL] = [:]
    init(_ folder:URL) {
        self.folder = folder
        var read:[(Preset,Date)] = []
        for u in ((try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.creationDateKey,.fileSizeKey])) ?? []).sorted(by:{$0.path<$1.path}) where u.pathExtension=="json" {
            let v = try? u.resourceValues(forKeys:[.creationDateKey,.fileSizeKey])
            guard (v?.fileSize ?? 0)<5_000_000,let d = try? Data(contentsOf:u),var p = try? JSONDecoder().decode(Preset.self,from:d),p.valid,files[p.id]==nil,!Preset.built.contains(where:{$0.id==p.id}) else {continue}
            p.own = true;files[p.id] = u;read.append((p,v?.creationDate ?? .distantPast))
        }
        own = read.sorted{$0.1==$1.1 ? $0.0.id<$1.0.id:$0.1<$1.1}.map{$0.0}
    }
    var all:[Preset] {Preset.built+own}
    mutating func save(_ p:Preset) throws {
        guard p.valid,!Preset.built.contains(where:{$0.id==p.id}) else {throw Failure.message(tr("Nie można zapisać tego presetu."))}
        guard files[p.id] != nil || own.count<PresetShelf.most else {throw Failure.message(tr("Możesz mieć najwyżej \(PresetShelf.most) własnych presetów. Usuń któryś."))}
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let u = files[p.id] ?? folder.appendingPathComponent(p.id+".json")
        try JSONEncoder().encode(p).write(to:u,options:.atomic);files[p.id] = u
        if let i = own.firstIndex(where:{$0.id==p.id}) {own[i] = p} else {own.append(p)}
    }
    mutating func delete(_ id:String) throws {
        guard let u = files[id] else {return}
        try FileManager.default.removeItem(at:u);files[id] = nil;own.removeAll{$0.id==id}
    }
}
extension Preset {
    // A file from elsewhere must not hang or crash the program.
    var valid:Bool {
        func ok(_ v:Double,_ r:ClosedRange<Double>)->Bool {v.isFinite && r.contains(v)}
        guard !id.isEmpty,id.range(of:"^[A-Za-z0-9-]{1,80}$",options:.regularExpression) != nil,!name.isEmpty,name.count<=60,(1...200).contains(shots.count),lead.count<=200,captions.count<=100,ok(voice,0...1) else {return false}
        return (shots+lead).allSatisfy{s in ok(s.beats,0...10_000) && ok(s.secs,0.05...36_000) && ok(s.speed,0.05...100) && ok(s.speedEnd,0.05...100) && s.knots.count<=64 && s.knots.allSatisfy{ok($0.at,0...1) && ok($0.speed,0.05...100)}
            && ok(s.blend,0...1) && ok(s.rush,0...1) && ok(s.rushEnd,0...1) && ok(s.zoom,0.05...20) && ok(s.zoomEnd,0.05...20) && (s.wall.map{(1...3).contains($0)} ?? true)} && captions.allSatisfy{ok($0.at,0...100_000)}
    }
}
// What was seen in the recordings, kept so that every film is looked through only once.
enum Seen {
    private struct Line:Codable {var a:[Double],people:Int,x:Double?,y:Double?}
    static var folder = URL.cachesDirectory.appendingPathComponent("Zmora/Obejrzane")
    private static func file(_ path:String)->URL? {MediaCache.stamp(path).map{s in folder.appendingPathComponent(URL(fileURLWithPath:path).lastPathComponent+"-"+s.replacingOccurrences(of:"|",with:"_")+".json")}}
    static func get(_ path:String)->[Take]? {
        guard let u = file(path),let d = try? Data(contentsOf:u),let all = try? JSONDecoder().decode([Line].self,from:d) else {return nil}
        return all.compactMap{l in guard l.a.count==9 else {return nil};var t = Take();(t.from,t.to,t.sharp,t.shake,t.pan,t.motion,t.light,t.clipped,t.score) = (l.a[0],l.a[1],l.a[2],l.a[3],l.a[4],l.a[5],l.a[6],l.a[7],l.a[8]);t.people = l.people;if let x = l.x,let y = l.y {t.middle = CGPoint(x:x,y:y)};return t}
    }
    static func put(_ path:String,_ all:[Take]) {
        guard let u = file(path) else {return}
        try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try? JSONEncoder().encode(all.map{t in Line(a:[t.from,t.to,t.sharp,t.shake,t.pan,t.motion,t.light,t.clipped,t.score].map{$0.isFinite ? $0:0},people:t.people,x:t.middle.map{Double($0.x)},y:t.middle.map{Double($0.y)})}).write(to:u,options:.atomic)
    }
}
