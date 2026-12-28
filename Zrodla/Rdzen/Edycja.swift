import Foundation

enum Edge {case start,end}
extension Clip {
    // Timeline time at which a source moment is shown.
    func moment(of source:Double)->Double {
        if curved {return curvedMoment(source)}
        let d = source-start
        if constant {return d/speed}
        let k = (speedEnd-speed)/(2*length)
        return 2*d/(speed+max(0,speed*speed+4*k*d).squareRoot())
    }
}
extension Project {
    func index(at t:Double)->Int? {
        guard !clips.isEmpty else {return nil}
        return clips.indices.first{offset($0+1)>t+0.000001} ?? clips.count-1
    }
    // Where a dragged clip lands: after every clip whose middle lies left of the pointer.
    func landing(_ i:Int,_ t:Double)->Int {
        var at = 0.0,n = 0
        for (k,c) in clips.enumerated() {
            if k != i && at+c.length/2<t {n += 1}
            at += c.length
        }
        return n
    }
    mutating func move(_ i:Int,to n:Int) {
        guard clips.indices.contains(i),n != i else {return}
        let c = clips.remove(at:i)
        clips.insert(c,at:max(0,min(clips.count,n)))
    }
    mutating func insert(_ source:Clip,from a:Double,to b:Double,at n:Int) throws {
        try appendExcerpt(source,from:a,to:b)
        move(clips.count-1,to:max(0,min(clips.count-1,n)))
    }
    private func limits(_ path:String,_ c:Clip,_ limit:Double)->(Double,Double) {
        if let s = library.first(where:{$0.path==path}) {return (s.start,max(s.end,c.end))}
        // A stopped frame is not in the library, but it can last as long as any photo.
        return (0,max(c.still ? Still.span:limit,c.end))
    }
    // Returns the trimmed clip and how much timeline it lost at the start.
    private func trimmed(_ c:Clip,_ edge:Edge,_ delta:Double,_ low:Double,_ high:Double)->(Clip,Double) {
        let least = min(0.1,c.length)
        var n = c
        if edge == .start {
            if delta>=0 {let t = min(delta,c.length-least);return (c.part(t,c.length),t)}
            n.start = max(low,c.start+delta*c.speed)
            // The curve keeps its shape, the new part simply goes on at the speed of the edge.
            if c.curved,n.start<c.start-0.002,c.knots.count<Clip.mostKnots {n.knots = [Knot(at:c.start,speed:c.speed)]+c.inner}
            return (n,c.length-n.length)
        }
        if delta<=0 {return (c.part(0,max(least,c.length+delta)),0)}
        n.end = min(high,c.end+delta*c.speedEnd)
        if c.curved,n.end>c.end+0.002,c.knots.count<Clip.mostKnots {n.knots = c.inner+[Knot(at:c.end,speed:c.speedEnd)]}
        return (n,0)
    }
    // Dragging an edge. The main track closes gaps, so later clips follow.
    mutating func trim(_ i:Int,_ edge:Edge,by delta:Double) throws {
        guard clips.indices.contains(i) else {return}
        let old = clips[i],(low,high) = limits(old.path,old,old.end)
        let (n,lost) = trimmed(old,edge,delta,low,high)
        let around = Set(layers.filter{bound($0,over:old)}.map{$0.id})
        clips[i] = n;clips[i].join = old.join
        layers = layers.compactMap {
            guard $0.anchor==old.id else {return $0}
            var l = $0
            if edge == .start {
                l.at -= lost
                if l.at<0,detached(l,from:old) || around.contains(l.id),lost>0 {
                    guard l.at+l.clip.length>0.001 else {return nil}
                    l.clip = l.clip.part(-l.at,l.clip.length);l.at = 0
                } else if l.at<0 {l.at = 0}
            } else if delta<0,detached(l,from:old) || around.contains(l.id) {
                guard l.at<n.length-0.001 else {return nil}
                if l.at+l.clip.length>n.length {l.clip = l.clip.part(0,n.length-l.at)}
            }
            return l
        }
        try validate()
    }
    mutating func trimLayer(_ id:UUID,_ edge:Edge,by delta:Double) throws {
        guard let i = layers.firstIndex(where:{$0.id==id}) else {return}
        let c = layers[i].clip,(low,high) = limits(c.path,c,layers[i].limit)
        let (n,lost) = trimmed(c,edge,edge == .start ? max(delta,-origin(layers[i])) : delta,low,high)
        layers[i].clip = n;layers[i].at += lost
        try validate()
    }
    func hook(_ t:Double)->(UUID?,Double) {
        guard let i = index(at:t) else {return (nil,t)}
        return (clips[i].id,t-offset(i))
    }
    mutating func moveLayer(_ id:UUID,to t:Double) throws {
        guard let i = layers.firstIndex(where:{$0.id==id}) else {return}
        let start = max(0,min(t,length-0.05))
        if layers[i].anchor == nil {layers[i].at = start}
        else {(layers[i].anchor,layers[i].at) = hook(start)}
        try validate()
    }
    // Overlay picture travels with the clip under it. Its own sound starts muted.
    @discardableResult mutating func addOverlay(_ source:Clip,from a:Double,to b:Double,at t:Double) throws->UUID {
        guard !clips.isEmpty else {throw Failure.message(tr("Najpierw dodaj ujęcie na oś główną."))}
        guard a>=source.start,b<=source.end,b-a>=0.05 else {throw Failure.message(tr("Wybierz prawidłowy fragment filmu."))}
        addSource(source)
        let (anchor,at) = hook(max(0,min(t,length-0.05)))
        let l = Layer(kind:.video,clip:Clip(path:source.path,start:a,end:b,muted:true),anchor:anchor,at:at,limit:source.end)
        layers.append(l)
        try validate();return l.id
    }
    // Music keeps its place on the timeline when clips move.
    @discardableResult mutating func addMusic(_ sound:Clip,at t:Double) throws->UUID {
        var l = Layer(kind:.audio,clip:Clip(path:sound.path,start:sound.start,end:sound.end),anchor:nil,at:max(0,min(t,length-0.05)),limit:sound.end)
        l.guide = Tunes.recorded(sound.path)
        layers.append(l)
        try validate();return l.id
    }
    @discardableResult mutating func detachSound(_ i:Int) throws->UUID {
        guard clips.indices.contains(i),!clips[i].muted else {throw Failure.message(tr("To ujęcie jest wyciszone."))}
        var c = clips[i].calm;c.id = UUID();c.grade = Grade();c.gradeEnd = nil;c.shades = nil;c.even = false;c.join = nil;c.ends = [:];c.steady = 0;c.looks = [];c.worn = nil;c.team = nil;c.spots = [:];c.tricks = []
        let l = Layer(kind:.audio,clip:c,anchor:clips[i].id,at:0,limit:library.first{$0.path==c.path}?.end ?? c.end)
        clips[i].muted = true
        layers.append(l)
        try validate();return l.id
    }
    mutating func removeClip(_ i:Int) {
        guard clips.indices.contains(i) else {return}
        sources = library;version = max(2,version)
        let c = clips[i],start = offset(i),around = Set(layers.filter{bound($0,over:c)}.map{$0.id})
        layers = layers.compactMap {
            guard $0.anchor==c.id else {return $0}
            if detached($0,from:c) || around.contains($0.id) {return nil}
            var l = $0;l.anchor = nil;l.at += start;return l
        }
        clips.remove(at:i)
        titles.removeAll{$0.pin.clip==c.id};marks.removeAll{$0.pin.clip==c.id};bars.removeAll{$0.pin.clip==c.id}
    }
    // Detached sound of the clip follows, so picture and sound stay together.
    mutating func setSpeed(_ i:Int,_ a:Double,_ b:Double) throws {try pace(i){$0.steadyPace(a,b)}}
    mutating func setPace(_ i:Int,_ p:Pace) throws {
        guard p.valid else {throw Failure.message(tr("Nieprawidłowa krzywa prędkości."))}
        try pace(i){$0.setPace(p)}
    }
    private mutating func pace(_ i:Int,_ f:(inout Clip)->Void) throws {
        guard clips.indices.contains(i) else {return}
        let old = clips[i]
        f(&clips[i])
        let new = clips[i]
        layers = layers.map {
            // Wind keeps its own speed. It starts at the same moment of the picture and still ends with the clip,
            // or earlier when the recording is too short.
            if bound($0,over:old) {
                var l = $0
                let full = l.at+l.clip.length>old.length-0.01
                l.at = min(max(0,new.moment(of:old.source(at:l.at))),max(0,new.length-0.01))
                let room = new.length-l.at
                if full,l.clip.constant {l.clip.end = max(l.clip.end,min(l.limit,l.clip.start+room*l.clip.speed))}
                if l.clip.length>room {l.clip = l.clip.part(0,room)}
                return l
            }
            guard detached($0,from:old) else {return $0}
            var l = $0
            if new.constant {let a = new.speed;l.at = (l.clip.start-new.start)/a;l.clip.steadyPace(a,a);return l}
            let t0 = new.moment(of:max(new.start,l.clip.start)),t1 = new.moment(of:min(new.end,l.clip.end))
            guard t1-t0>0.01 else {return l}
            let p = new.part(t0,t1)
            l.clip.start = p.start;l.clip.end = p.end;l.clip.speed = p.speed;l.clip.speedEnd = p.speedEnd;l.clip.knots = p.knots;l.at = t0
            return l
        }
        try validate()
    }
}
