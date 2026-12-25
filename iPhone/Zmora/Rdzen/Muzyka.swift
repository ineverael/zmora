import Foundation

// Music in the library, and the speed of separate sounds.
extension Project {
    enum Sound:String {case muzyka,otoczenie,z_ujecia}
    func sort(_ l:Layer)->Sound {
        if music.contains(where:{$0.path==l.clip.path}) && l.anchor==nil {return .muzyka}
        if library.contains(where:{$0.path==l.clip.path}) {return .z_ujecia}
        return l.anchor==nil ? .muzyka:.otoczenie
    }
    mutating func addMusicSource(_ clip:Clip) {
        if let i = music.firstIndex(where:{$0.path==clip.path}) {var c = clip;c.id = music[i].id;music[i] = c}
        else {music.append(clip)}
    }
    // Only the entry goes. The file on the disk is never touched.
    mutating func removeSource(_ path:String) throws {
        guard !used.contains(path) else {throw Failure.message(tr("Ten plik jest na osi. Najpierw usuń go z montażu."))}
        if library.contains(where:{$0.path==path}) {sources = library.filter{$0.path != path};version = max(2,version)}
        music.removeAll{$0.path==path}
    }
    // Plays another part of the recording at the same place of the timeline.
    mutating func slip(_ id:UUID,to start:Double) throws {
        guard let i = layers.firstIndex(where:{$0.id==id}),layers[i].kind == .audio else {return}
        let c = layers[i].clip,low = music.first{$0.path==c.path}?.start ?? 0
        let whole = c.end>layers[i].limit-0.01,a = max(low,min(start,layers[i].limit-0.1))
        layers[i].clip.start = a
        layers[i].clip.end = whole ? layers[i].limit:min(layers[i].limit,a+c.span)
        try validate()
    }
    enum Tempo:Equatable {
        case own,picture,ramp(Double,Double)
        // Speeds of a sound that lies between two moments of a clip.
        func ends(_ c:Clip,_ a:Double,_ b:Double)->(Double,Double) {
            switch self {
            case .own:return (1,1)
            case .picture:return (c.rate(at:a),c.rate(at:b))
            case .ramp(let x,let y):return (x,y)
            }
        }
    }
    // The start stays in place. The end moves with the speed, but never into the next clip.
    // Returns true when the recording is too short to reach the previous end.
    mutating func setTempo(_ id:UUID,_ tempo:Tempo) throws->Bool {
        guard let i = layers.firstIndex(where:{$0.id==id}),layers[i].kind == .audio || layers[i].pane != nil else {throw Failure.message(tr("Brak dźwięku."))}
        var l = layers[i]
        let host = clips.first{$0.id==l.anchor},was = l.clip.length,spare = max(l.clip.end,l.limit)-l.clip.start
        let room = host.map{$0.length-l.at} ?? .infinity
        guard room>0.05 else {throw Failure.message(tr("Ten dźwięk zaczyna się poza swoim ujęciem."))}
        let long:Double,used:Double,ends:(Double,Double)
        switch tempo {
        case .own:return try setTempo(id,.ramp(1,1))
        case .ramp(let a,let b):
            let mean = (a+b)/2
            long = min(room,max(was,l.clip.span/mean),spare/mean)
            used = long*mean;ends = (a,b);l.clip.knots = []
        case .picture:
            guard let host else {throw Failure.message(tr("Ten dźwięk nie należy do żadnego ujęcia."))}
            let from = host.source(at:l.at)
            func reach(_ span:Double)->Double {from+span>=host.end-0.0001 ? room:host.moment(of:from+span)-l.at}
            long = min(room,max(was,reach(l.clip.span)),reach(spare))
            used = min(spare,host.source(at:l.at+long)-from);ends = (host.rate(at:l.at),host.rate(at:l.at+long))
            l.clip.knots = host.part(l.at,l.at+long).inner.map{Knot(at:l.clip.start+$0.at-from,speed:$0.speed)}
        }
        l.clip.end = min(l.clip.start+used,l.clip.start+spare);l.clip.speed = ends.0;l.clip.speedEnd = ends.1
        l.clip.fadeIn = min(l.clip.fadeIn,long);l.clip.fadeOut = min(l.clip.fadeOut,long)
        layers[i] = l
        try validate()
        return long<min(was,room)-0.02
    }
}
