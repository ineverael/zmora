import Foundation

// Swapping, replacing, and working on several items at once.
extension Project {
    // The clip whose middle half lies under a moment. Its edges belong to the places between clips.
    func heart(_ t:Double,except i:Int? = nil)->Int? {
        guard t>=0,t<length,let k = index(at:t),k != i else {return nil}
        let c = clips[k].length,x = t-offset(k)
        return x>c*0.25 && x<c*0.75 ? k:nil
    }
    mutating func swap(_ i:Int,_ k:Int) {
        guard clips.indices.contains(i),clips.indices.contains(k),i != k else {return}
        // A transition belongs to its place between clips, not to the clip.
        let a = clips[i].join,b = clips[k].join
        clips.swapAt(i,k);clips[i].join = a;clips[k].join = b
    }
    // Another film in the same place. Length, speed, colour, framing and titles stay. Says whether the new film was long enough.
    @discardableResult mutating func replace(_ i:Int,with source:Clip,from a:Double) throws->Bool {
        guard clips.indices.contains(i) else {throw Failure.message(tr("Wskaż ujęcie."))}
        let old = clips[i],whole = source.end-source.start
        guard whole>=0.1 else {throw Failure.message(tr("Ten film jest za krótki."))}
        addSource(source)
        let enough = whole>=old.span-0.001
        let span = min(old.span,whole),from = max(source.start,min(a,source.end-span))
        // Titles and markers are pinned to moments of the recording, so they move together with it.
        func moved(_ p:Pin)->Pin {guard p.clip==old.id else {return p};var n = p;n.src = from+(p.src-old.start)*span/old.span;return n}
        for k in titles.indices {titles[k].pin = moved(titles[k].pin)};for k in marks.indices {marks[k].pin = moved(marks[k].pin)};for k in bars.indices {bars[k].pin = moved(bars[k].pin)}
        var n = old
        // Moments of effects too. They keep their time in the clip.
        for k in n.tricks.indices {n.tricks[k].hits = n.tricks[k].hits.map{from+($0-old.start)*span/old.span}.filter{$0>=from-0.0005 && $0<from+span}}
        n.tricks = zip(old.tricks,n.tricks).filter{$0.hits.isEmpty || !$1.hits.isEmpty}.map{$1}
        // Points of colour keep their place in the clip as well.
        n.shades = n.shades?.map{Shade(at:from+($0.at-old.start)*span/old.span,grade:$0.grade)}
        n.path = source.path;n.start = from;n.end = from+span;n.stopTracking();n.forgetClicks();n.erased = [];n.join = old.join
        // A film without gyroscope data is steadied by its picture.
        if n.gyro != nil,GyroShelf.shared.probe(n.path) != .ready {n.gyro = nil}
        n.fadeIn = min(n.fadeIn,n.length);n.fadeOut = min(n.fadeOut,n.length)
        // Sound taken from the old film would no longer fit the picture.
        let gone = Set(layers.filter{detached($0,from:old)}.map{$0.id}),had = !gone.isEmpty
        layers.removeAll{gone.contains($0.id)};if had {n.muted = false}
        if !enough {
            layers = layers.compactMap{l in
                guard l.anchor==old.id,l.at>=n.length-0.05 else {return l}
                return nil
            }
        }
        clips[i] = n
        try validate();return enough
    }
    // Everything that belongs to a copied part: clips in order, and layers with their place against the first moment.
    struct Piece:Equatable {
        var clips:[Clip] = []
        var layers:[(layer:Layer,at:Double)] = []
        var teams:[Team] = []       // groups of colour that the copied clips belong to
        static func ==(a:Piece,b:Piece)->Bool {a.clips==b.clips && a.layers.map{$0.layer}==b.layers.map{$0.layer} && a.layers.map{$0.at}==b.layers.map{$0.at}}
        var count:Int {clips.count+layers.count}
    }
    func copy(_ ids:Set<UUID>)->Piece {
        let mine = clips.filter{ids.contains($0.id)}
        let more = layers.filter{l in ids.contains(l.id) || mine.contains{detached(l,from:$0)}}
        // Places on the timeline of the copy: clips close up, so their layers go with them.
        var at:[UUID:Double] = [:],sum = 0.0
        for c in mine {at[c.id] = sum;sum += c.length}
        let loose = more.filter{l in l.anchor.map{at[$0]==nil} ?? true},first = mine.isEmpty ? loose.map(origin).min() ?? 0:offset(clips.firstIndex{$0.id==mine[0].id}!)
        return Piece(clips:mine,layers:more.map{l in (l,(l.anchor.flatMap{at[$0]}).map{$0+l.at} ?? max(0,origin(l)-first))},teams:teams.filter{t in (mine+more.map{$0.clip}).contains{$0.team==t.id}})
    }
    // Clips go in at the nearest cut. Says what is new, so it can be selected.
    mutating func paste(_ x:Piece,at t:Double) throws->Set<UUID> {
        guard x.count>0 else {return []}
        if clips.isEmpty,x.clips.isEmpty,x.layers.contains(where:{$0.layer.kind == .video}) {throw Failure.message(tr("Najpierw dodaj ujęcie na oś główną."))}
        var new = Set<UUID>(),n = 0,start = max(0,t)
        if !x.clips.isEmpty {n = landing(-1,t);start = offset(n)}
        var names:[UUID:UUID] = [:]
        for (k,c) in x.clips.enumerated() {
            var c = c;let id = UUID();names[c.id] = id;c.id = id
            addSource(library.first{$0.path==c.path} ?? Clip(path:c.path,start:c.start,end:c.end))
            clips.insert(c,at:n+k);new.insert(id)
        }
        for (l,at) in x.layers {
            var l = l;l.id = UUID();l.clip.id = UUID()
            if let a = l.anchor.flatMap({names[$0]}) {l.anchor = a}
            else if l.anchor != nil {(l.anchor,l.at) = hook(max(0,min(start+at,length-0.05)))}
            else {l.at = start+at}
            layers.append(l);new.insert(l.id)
        }
        welcome(x.teams)
        try validate();return new
    }
    mutating func remove(_ ids:Set<UUID>) {
        layers.removeAll{ids.contains($0.id)};titles.removeAll{ids.contains($0.id)};bars.removeAll{ids.contains($0.id)}
        for id in ids {if let i = clips.firstIndex(where:{$0.id==id}) {removeClip(i)}}
    }
}
extension Project {
    var settings:String {tr("\(format.rawValue), \(fps) kl./s, ")+(four ? "4K":"1080p")}
    // Settings nearest to most of the films.
    func suiting(_ media:MediaCache = .shared) async->(format:Format,fps:Int,four:Bool)? {
        var all:[Media] = []
        // Films decide. Photos do only when there is nothing else, and then only about the shape.
        let films = library.filter{!$0.still}
        for c in films.isEmpty ? library:films {if let m = try? await media.get(c.path),m.video != nil {all.append(m)}}
        guard !all.isEmpty else {return nil}
        func most(_ f:(Media)->Bool)->Bool {all.filter(f).count*2>all.count}
        return (most{$0.upright.height>$0.upright.width*1.1} ? .tall:.wide,most{$0.fps>=49} ? 60:30,!films.isEmpty && most{min($0.size.width,$0.size.height)>=2000})
    }
    // A new montage takes them from its first films, and only once.
    func suited() async->Project {
        guard suit,let x = await suiting() else {return self}
        var p = self;p.format = x.format;p.fps = x.fps;p.four = x.four;p.suit = false;return p
    }
    // Slowed clips in which frames repeat.
    func jerky(_ media:MediaCache = .shared) async->Set<UUID> {
        var out = Set<UUID>()
        for c in clips+layers.filter({$0.kind == .video}).map({$0.clip}) where !c.smooth && c.slowest<0.99 {
            if let m = try? await media.get(c.path),SmoothStore.times(c,fps:m.fps,out:Double(fps))>1 {out.insert(c.id)}
        }
        return out
    }
}
