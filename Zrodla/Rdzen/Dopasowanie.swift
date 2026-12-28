import Foundation
import AVFoundation
import simd

// Makes clips look like a chosen one, with ordinary settings of the tiles Biel, Światło and Barwy. Only measurements, no model.
enum Match {
    // What two pictures are compared by, in display code values.
    struct Shade {
        var light = 0.0,p5 = 0.0,p50 = 0.0,p95 = 0.0,warm = 0.0,green = 0.0,colour = 0.0
        var clipped = 0.0                                       // how much is burnt or drowned
        var grey = 0.0                                          // share of pixels that tell the colour of light
        var families = [Double](repeating:0,count:8)
        init(_ all:[SIMD3<Double>]) {
            guard !all.isEmpty else {return}
            var lights:[Double] = [],sum = 0.0,cast = SIMD3<Double>.zero
            lights.reserveCapacity(all.count)
            for raw in all {
                let c = simd_clamp(raw,SIMD3(repeating:0),SIMD3(repeating:1)),l = simd_dot(c,Grader.luma),d = c.max()-c.min()
                lights.append(l);light += l;colour += d
                if l>251.0/255 || l<4.5/255 {clipped += 1}
                // White balance is read from what is close to grey. Leaves and sky say nothing about it.
                let w = exp(-(d/0.22)*(d/0.22))*min(1,l*6)*(l>0.985 ? 0:1);sum += w;cast += c*w
                let f = Bands.pick(c);if f.strength>0.5 {families[f.part>0.5 ? f.b:f.a] += 1}
            }
            let k = 1/Double(all.count);light *= k;colour *= k;clipped *= k;grey = sum*k;families = families.map{$0*k}
            if sum>0.001 {cast /= sum;warm = cast.x-cast.z;green = cast.y-(cast.x+cast.z)/2}
            lights.sort();func at(_ q:Double)->Double {lights[min(all.count-1,Int(q*Double(all.count)))]}
            p5 = at(0.05);p50 = at(0.5);p95 = at(0.95)
        }
        static let parts:[(WritableKeyPath<Shade,Double>,Double)] = [(\.light,1.5),(\.p5,0.6),(\.p50,1),(\.p95,0.7),(\.warm,1.6),(\.green,1.6),(\.colour,1)]
        // Moved by what separates two others. Not an operator: more of those slow the compiler down everywhere.
        func moved(from a:Shade,to b:Shade)->Shade {var n = self;for (k,_) in Shade.parts {n[keyPath:k] += b[keyPath:k]-a[keyPath:k]};return n}
        // How differently the two are coloured, 0...1. Only when both have colours to speak of.
        func strange(_ o:Shade)->Double {
            let a = families.reduce(0,+),b = o.families.reduce(0,+);guard a>0.15,b>0.15 else {return 0}
            // Neighbouring families are alike, so a small turn of hue is not another scene.
            func soft(_ f:[Double],_ s:Double)->[Double] {f.indices.map{(f[$0]*2+f[($0+1)%8]+f[($0+7)%8])/4/s}}
            return zip(soft(families,a),soft(o.families,b)).reduce(0){$0+abs($1.0-$1.1)}/2
        }
    }
    // The settings it may turn, with the step for measuring their work and how far they may go.
    struct Knob {let key:WritableKeyPath<Grade,Double>,tile:Tile,step:Double,far:Double,range:ClosedRange<Double>}
    static let knobs = [Knob(key:\.exposure,tile:.light,step:0.05,far:2.5,range:-4...4),Knob(key:\.contrast,tile:.light,step:0.03,far:0.6,range:-1...1),
                        Knob(key:\.temperature,tile:.white,step:0.03,far:0.8,range:-1...1),Knob(key:\.tint,tile:.white,step:0.03,far:0.6,range:-1...1),Knob(key:\.saturation,tile:.colours,step:0.04,far:0.6,range:-1...1)]
    enum Doubt:String,CaseIterable {
        case light = "różnica jasności jest za duża, jak między dniem a nocą",burnt = "zniknęłyby szczegóły w światłach albo cieniach",off = "nie da się dojść blisko wzoru samą bielą, światłem i barwami"
        case short = "ujęcie jest za krótkie",hidden = "nie widać go w filmie",tiles = "kafelki Biel, Światło i Barwy są wyłączone",sound = "to dźwięk"
    }
    enum Outcome {
        case done(Tint,only:Bool)       // only: light alone, because the scenes have other colours
        case near                       // already like the model
        case no(Doubt)
    }
    struct Result {let id:UUID,label:String,outcome:Outcome,skipped:[Tile]}
    // A few frames of a clip: colours as recorded, and the same places as they look now without the tile Wygląd.
    final class Film {
        let clip:Clip,team:Grade?,movie:Movie
        private(set) var raw:[(part:Double,pixels:[SIMD3<Double>])] = []
        private let generator:AVAssetImageGenerator,box:CGRect,times:[Double]
        private var project:Project
        init?(_ i:Reach.Item,_ p:Project,cpu:Bool) async throws {
            var c = i.clip;c.eachGrade{$0 = $0.without(.look)};c.worn = nil;c.spots = [:]
            let slot = p.slot(i.id);let f = c.framing(slot);c.frames = [:];c.setFraming(f,p.format)
            clip = c;team = p.shared(c)
            var one = Project();one.format = p.format;one.fps = p.fps;one.teams = p.teams;one.clips = [c];project = one.calm;project.clips[0].id = c.id
            let long = i.to-i.from,edge = min(0.1,long/6),n = 4;guard long>=0.12 else {return nil}
            let first = i.from+edge,step:Double = (long-2*edge)/Double(n)
            times = (0..<n).map{(k:Int)->Double in first+step*(Double(k)+0.5)}
            movie = try await Movie.make(project,cpu:cpu);generator = Probe.generator(movie,width:200)
            box = Probe.picture(try await MediaCache.shared.get(c.path),f,Slot(format:p.format))
            movie.grades.compare = .original;raw = shots();movie.grades.compare = .graded
            guard !raw.isEmpty else {return nil}
        }
        private func shots()->[(part:Double,pixels:[SIMD3<Double>])] {
            var out:[(part:Double,pixels:[SIMD3<Double>])] = []
            for t in times {
                guard let image = try? generator.copyCGImage(at:time(t),actualTime:nil),let all = Match.pixels(image,box) else {continue}
                out.append((t/clip.length,all))
            }
            return out
        }
        // Drawn for real, together with the places.
        func seen(_ t:Tint)->Shade {
            project.clips[0].tint = t;movie.grades.set(project);return Shade(shots().flatMap{$0.pixels})
        }
        // Worked out from the numbers alone, without the places. Quick, so it can be asked many times.
        func guess(_ t:Tint)->Shade {
            var c = clip;c.tint = t.each{$0.seen};
            return Shade(raw.flatMap{part,all in let g = Grader(c.look(at:part*c.length).plain,team:team);return all.map{g($0)}})
        }
    }
    static func pixels(_ image:CGImage,_ part:CGRect)->[SIMD3<Double>]? {
        let w = Double(image.width),h = Double(image.height)
        let box = CGRect(x:part.minX*w,y:part.minY*h,width:part.width*w,height:part.height*h).intersection(CGRect(x:0,y:0,width:w,height:h)).insetBy(dx:1,dy:1).integral
        guard !box.isNull,box.width>=2,box.height>=2,let cut = image.cropping(to:box) else {return nil}
        // Pixels are taken as they are, never mixed, or colours of small things would be lost.
        var p = [UInt8](repeating:0,count:cut.width*cut.height*4)
        guard let c = CGContext(data:&p,width:cut.width,height:cut.height,bitsPerComponent:8,bytesPerRow:cut.width*4,space:cut.colorSpace ?? CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return nil}
        c.draw(cut,in:CGRect(x:0,y:0,width:cut.width,height:cut.height))
        let step = max(1,Int((Double(cut.width*cut.height)/900).squareRoot().rounded()))
        return stride(from:step/2,to:cut.height,by:step).flatMap{y in stride(from:step/2,to:cut.width,by:step).map{x in let i = (y*cut.width+x)*4;return SIMD3(Double(p[i]),Double(p[i+1]),Double(p[i+2]))/255}}
    }
    static func turned(_ t:Tint,_ by:[Double],_ use:[Knob])->Tint {
        func on(_ g:Grade)->Grade {var n = g;for (k,v) in zip(use,by) {n[keyPath:k.key] = min(k.range.upperBound,max(k.range.lowerBound,g[keyPath:k.key]+v))};return n}
        return t.each(on)
    }
    private static func gaps(_ a:Shade,_ b:Shade)->[Double] {Shade.parts.map{k,w in (a[keyPath:k]-b[keyPath:k])*w}}
    // The smallest turn of the knobs that brings the picture nearest to the goal.
    static func solve(_ film:Film,_ goal:Shade,_ use:[Knob],from start:[Double],light:Bool)->[Double] {
        var x = start,firm = 1e-3
        // Colour of light says nothing while only the light is being set.
        func miss(_ s:Shade)->[Double] {var g = gaps(s,goal);if light {for k in 4..<7 {g[k] = 0}};return g}
        func cost(_ g:[Double],_ x:[Double])->Double {g.reduce(0){$0+$1*$1}+zip(x,use).reduce(0){$0+pow($1.0/$1.1.far*0.012,2)}}
        var now = miss(film.guess(turned(film.clip.tint,x,use))),best = cost(now,x)
        for _ in 0..<14 {
            let slopes = use.indices.map{k->[Double] in var y = x;y[k] += use[k].step;return zip(miss(film.guess(turned(film.clip.tint,y,use))),now).map{($0-$1)/use[k].step}}
            var better = false
            for _ in 0..<4 {
                let n = use.count;var a = [[Double]](repeating:[Double](repeating:0,count:n+1),count:n)
                for r in 0..<n {
                    let keep = pow(0.012/use[r].far,2)
                    for c in 0..<n {a[r][c] = zip(slopes[r],slopes[c]).reduce(0){$0+$1.0*$1.1}}
                    a[r][r] += keep+firm*max(a[r][r],1e-4);a[r][n] = -(zip(slopes[r],now).reduce(0){$0+$1.0*$1.1}+keep*x[r])
                }
                guard let d = solve(a) else {break}
                let y = x.indices.map{min(use[$0].far,max(-use[$0].far,x[$0]+d[$0]))},g = miss(film.guess(turned(film.clip.tint,y,use))),c = cost(g,y)
                if c<best {better = best-c>best*0.002;x = y;now = g;best = c;firm = max(1e-5,firm/4);break}
                firm *= 8
            }
            if !better {break}
        }
        return x
    }
    private static func solve(_ rows:[[Double]])->[Double]? {
        var a = rows;let n = a.count
        for i in 0..<n {
            let p = (i..<n).max{abs(a[$0][i])<abs(a[$1][i])}!;a.swapAt(i,p);guard abs(a[i][i])>1e-12 else {return nil}
            for r in 0..<n where r != i {let k = a[r][i]/a[i][i];for c in i...n {a[r][c] -= k*a[i][c]}}
        }
        return (0..<n).map{a[$0][n]/a[$0][$0]}
    }
    // Stops of light between two brightnesses of an ordinary picture.
    static func stops(_ a:Double,_ b:Double)->Double {2.4*log2(max(a,0.01)/max(b,0.01))}
    static func one(_ film:Film,_ model:Shade)->Outcome {
        let old = film.clip.tint,use = knobs.filter{old.from.works($0.tile)};guard !use.isEmpty else {return .no(.tiles)}
        let now = film.seen(old);if alike(now,model,use) {return .near}
        func fit(_ use:[Knob],light:Bool)->(Tint,Shade) {
            var x = [Double](repeating:0,count:use.count),t = old,real = now
            // Places are only in the drawn picture. What the numbers alone did not foresee is taken into account the next time.
            for _ in 0..<3 {
                let goal = model.moved(from:real,to:film.guess(t));x = solve(film,goal,use,from:x,light:light);t = turned(old,x,use);real = film.seen(t)
                if alike(real,model,use) {break}
            }
            return (t,real)
        }
        guard abs(stops(now.p50*0.5+now.light*0.5,model.p50*0.5+model.light*0.5))<5 else {return .no(.light)}
        var (t,real) = fit(use,light:false),only = false
        // Other colours and next to nothing grey: there is no telling light from things.
        if real.strange(model)>0.45,min(real.grey,model.grey)<0.35 {
            let lights = use.filter{$0.tile == .light};guard !lights.isEmpty else {return .no(.off)}
            (t,real) = fit(lights,light:true);only = true
        }
        if real.clipped>now.clipped+0.08,real.clipped>model.clipped+0.05 {return .no(.burnt)}
        // Did the light have to go further than a picture can take?
        if use.contains(where:{$0.tile == .light}),abs(t.from.exposure-old.from.exposure)>2.05 {return .no(.light)}
        if abs(real.light-model.light)>0.07 {return .no(use.contains{$0.tile == .light} ? .light:.off)}
        if !only,abs(real.warm-model.warm)>0.07 || abs(real.green-model.green)>0.05 {return .no(.off)}
        func neat(_ g:Grade)->Grade {var n = g;for k in use {n[keyPath:k.key] = (g[keyPath:k.key]*100).rounded()/100};return n}
        let out = t.each(neat);return out==old ? .near:.done(out,only:only)
    }
    private static func alike(_ a:Shade,_ b:Shade,_ use:[Knob])->Bool {
        abs(a.light-b.light)<0.008 && abs(a.p50-b.p50)<0.015 && abs(a.p95-b.p95)<0.02 && abs(a.warm-b.warm)<0.006 && abs(a.green-b.green)<0.005 && abs(a.colour-b.colour)<0.01
    }
    static func run(_ model:Reach.Item,_ items:[Reach.Item],_ reach:Reach,cpu:Bool,step:((Int)->Void)? = nil) async throws->[Result] {
        guard model.kind != .dzwiek else {throw Failure.message("Wzór musi mieć obraz.")}
        guard let first = try await Film(model,reach.project,cpu:cpu) else {throw Failure.message(tr("Wzór jest za krótki."))}
        let goal = first.seen(first.clip.tint);var out:[Result] = []
        for (n,i) in items.enumerated() where i.id != model.id {
            try Task.checkCancellation();step?(n+1)
            let off = Team.tiles.filter{!i.clip.grade.works($0)}
            func add(_ o:Outcome) {out.append(Result(id:i.id,label:i.label,outcome:o,skipped:off))}
            guard i.kind != .dzwiek else {add(.no(.sound));continue}
            guard let f = try await Film(i,reach.project,cpu:cpu) else {add(.no(.short));continue}
            switch one(f,goal) {
            // The tile Wygląd was left out of the measuring, not of the clip.
            case .done(let t,let only):
                var whole = i.clip,k = 0;let new = [t.from]+(t.to.map{[$0]} ?? [])+t.mid.map{$0.grade}
                func back(_ g:Grade,_ old:Grade)->Grade {var n = old;for k in knobs {n[keyPath:k.key] = g[keyPath:k.key]};return n}
                whole.tint = whole.tint.each{old in defer {k += 1};return back(new[k],old)}
                add(.done(whole.tint,only:only))
            case let o:add(o)
            }
        }
        return out
    }
    // Another look over the pictures: a LUT, a style, a vignette.
    static func dressed(_ a:Clip,_ b:Clip)->Bool {
        func look(_ c:Clip)->(String?,Double,Polish,Worn?) {let g = c.grade.seen;return (g.lut,g.lut==nil ? 1:g.lutAmount,Polish(g),c.grade.works(.look) ? c.worn:nil)}
        let x = look(a),y = look(b);return x.0 != y.0 || x.1 != y.1 || x.2 != y.2 || x.3 != y.3
    }
    // What the user reads when it is over.
    static func summary(_ all:[Result],_ model:Clip,_ p:Project)->String {
        func list(_ l:[Result])->String {l.map{$0.label}.joined(separator:", ")}
        var done:[Result] = [],part:[Result] = [],near:[Result] = [],no:[(Doubt,[Result])] = []
        for r in all {
            switch r.outcome {
            case .done(_,let only):if only {part.append(r)} else {done.append(r)}
            case .near:near.append(r)
            case .no(let d):if let k = no.firstIndex(where:{$0.0==d}) {no[k].1.append(r)} else {no.append((d,[r]))}
            }
        }
        var w:[String] = []
        if !done.isEmpty {w.append(tr("Dopasowano ujęcia: \(list(done))."))}
        if !part.isEmpty {w.append(tr("Tylko światło, bo sceny mają inne kolory: \(list(part))."))}
        if !near.isEmpty {w.append(tr("Już podobne do wzoru: \(list(near))."))}
        for (d,l) in no {w.append(tr("Bez zmian: \(list(l)). Powód: \(trName(d.rawValue))."))}
        let off = all.filter{r in if case .no = r.outcome {return false};return !r.skipped.isEmpty}
        if !off.isEmpty {w.append(tr("Pominięto wyłączone kafelki w ujęciach: \(list(off))."))}
        if all.contains(where:{r in p.painted.first{$0.id==r.id}.map{dressed($0,model)} ?? false}) {w.append(tr("Część ujęć ma inny kafelek Wygląd niż wzór, a tego dopasowanie nie zmienia."))}
        return w.joined(separator:" ")
    }
}
extension Project {
    // One step of history for all the clips.
    mutating func take(_ all:[Match.Result]) {
        for r in all {
            guard case .done(let t,_) = r.outcome else {continue}
            for i in clips.indices where clips[i].id==r.id {clips[i].tint = t}
            for i in layers.indices where layers[i].clip.id==r.id {layers[i].clip.tint = t}
        }
    }
}
