import Foundation

// Two trims that change nothing else: another part of the recording in the same place, and a cut that moves between two clips.
extension Project {
    // How far the recorded part can go back and forward, in seconds of the recording.
    func slack(_ id:UUID)->ClosedRange<Double> {
        guard let c = clips.first(where:{$0.id==id}) ?? layers.first(where:{$0.id==id || $0.clip.id==id})?.clip else {return 0...0}
        let l = layers.first{$0.id==id || $0.clip.id==id}
        let known = (library+music).first{$0.path==c.path},low = known?.start ?? 0,high = max(known?.end ?? l?.limit ?? c.end,c.end)
        return min(0,low-c.start)...max(0,high-c.end)
    }
    // Shows a later (d > 0) or an earlier part. Place, length, speed, colour and titles stay where they are on the timeline.
    mutating func slide(_ id:UUID,by d:Double) throws {
        let room = slack(id),d = min(room.upperBound,max(room.lowerBound,d))
        guard abs(d)>0.0001 else {return}
        func moved(_ c:Clip,_ d:Double)->Clip {var n = c;n.start += d;n.end += d;n.knots = c.knots.map{Knot(at:$0.at+d,speed:$0.speed)};n.shades = c.shades?.map{Shade(at:$0.at+d,grade:$0.grade)};return n}
        if let k = layers.firstIndex(where:{$0.id==id || $0.clip.id==id}) {layers[k].clip = moved(layers[k].clip,d)}
        else if let i = clips.firstIndex(where:{$0.id==id}) {
            let old = clips[i];clips[i] = moved(old,d)
            // Sound taken from this clip belongs to its picture, so it goes along.
            for k in layers.indices where detached(layers[k],from:old) {let r = slack(layers[k].id);layers[k].clip = moved(layers[k].clip,min(r.upperBound,max(r.lowerBound,d)))}
            func pin(_ p:Pin)->Pin {var n = p;if p.clip==old.id {n.src += d};return n}
            for k in titles.indices {titles[k].pin = pin(titles[k].pin)};for k in marks.indices {marks[k].pin = pin(marks[k].pin)};for k in bars.indices {bars[k].pin = pin(bars[k].pin)}
        } else {return}
        try validate()
    }
    // How far the cut before a clip can move, in seconds of the timeline.
    func play(_ i:Int)->ClosedRange<Double> {
        guard clips.indices.contains(i),i>0 else {return 0...0}
        let a = clips[i-1],b = clips[i],after = slack(a.id).upperBound/a.speedEnd,before = -slack(b.id).lowerBound/b.speed
        return -max(0,min(before,a.length-0.1))...max(0,min(after,b.length-0.1))
    }
    // Moves the cut before clip i. One of the two gets longer, the other shorter, and the film stays as long as it was.
    mutating func roll(_ i:Int,by d:Double) throws {
        let room = play(i),d = min(room.upperBound,max(room.lowerBound,d))
        guard abs(d)>0.0005 else {return}
        let whole = length
        try trim(i-1,.end,by:d);try trim(i,.start,by:d)
        // A changing speed makes the longer side come out a little different. The later clip gives the rest back.
        let off = length-whole
        if abs(off)>0.0005 {try trim(i,.start,by:off)}
    }
    // Trims a chosen overlay or sound to the playhead.
    // The blade: splits this very piece, wherever the playhead is. The left part keeps its identity.
    mutating func slice(_ id:UUID,layer isLayer:Bool,_ t:Double) throws {
        let near = Failure.message(tr("Za blisko brzegu. Zostaw po obu stronach cięcia co najmniej 0,05 s."))
        if isLayer {
            guard let l = layers.first(where:{$0.id==id}) else {return}
            let x = t-origin(l);guard x>=0.05,l.clip.length-x>=0.05 else {throw near}
            try cutLayer(id,t,.split)
        } else if let i = clips.firstIndex(where:{$0.id==id}) {
            let x = t-offset(i);guard x>=0.05,clips[i].length-x>=0.05 else {throw near}
            try cut(i,t,.split)
        }
    }
    mutating func cutLayer(_ id:UUID,_ t:Double,_ action:Cut) throws {
        guard let l = layers.first(where:{$0.id==id}) else {return}
        let a = origin(l),x = t-a
        guard x>=0.05,l.clip.length-x>=0.05 else {throw Failure.message(tr("Ustaw głowicę wewnątrz wybranego klipu, co najmniej 0,05 s od brzegu."))}
        if action == .first {try trimLayer(id,.start,by:x)}
        else if action == .last {try trimLayer(id,.end,by:x-l.clip.length)}
        else {
            let k = layers.firstIndex{$0.id==id}!
            var b = l;b.id = UUID();b.clip = l.clip.part(x,l.clip.length);b.clip.id = UUID();b.clip.fadeIn = 0
            if l.anchor==nil {b.at = l.at+x} else {(b.anchor,b.at) = l.pane==nil ? hook(t):(l.anchor,l.at+x)}
            layers[k].clip = l.clip.part(0,x);layers[k].clip.fadeOut = 0
            layers.insert(b,at:k+1);try validate()
        }
    }
}
// The scale of the timeline: 1 shows the whole film across, less leaves empty space behind it. The slider works in equal ratios.
enum Zoom {
    static let most = 20.0
    static func least(_ clips:Int,_ square:Double,_ width:Double)->Double {min(0.25,max(0.01,Double(max(1,clips))*square/max(1,width)))}
    static func place(_ z:Double,_ least:Double)->Double {min(1,max(0,log(z/least)/log(most/least)))}
    static func at(_ place:Double,_ least:Double)->Double {
        let z = least*pow(most/least,min(1,max(0,place)))
        // The whole film is easy to hit.
        return abs(place-self.place(1,least))<0.02 ? 1:z
    }
}
