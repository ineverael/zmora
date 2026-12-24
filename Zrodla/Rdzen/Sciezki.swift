import Foundation

// The main track has switches of its own, because its clips decide how long the film is.
struct MainTrack:Codable,Equatable {
    var locked = false
    var hidden = false      // no picture, in the preview and in the film
    var silent = false
}
// A part of the montage that is exported alone, in seconds of the timeline.
struct Fragment:Codable,Equatable {
    var from:Double,to:Double
    var valid:Bool {from.isFinite && to.isFinite && from>=0 && to-from>=0.1}
}
extension Project {
    // The fragment as far as the film reaches now. Nothing when cutting left too little of it.
    var part:Range<Double>? {
        guard let f = chosen else {return nil}
        let b = min(f.to,length);return b-f.from>=0.1 && (f.from>0 || b<length) ? f.from..<b:nil
    }
    // Rows of overlays, 0 lies right over the main track, or of sounds, 0 lies right under it.
    // A picture always lies higher than everything it covers. Locked and switched off things never share a row with others.
    func rows(_ kind:Layer.Kind)->[UUID:Int] {
        var all:[(id:UUID,from:Double,to:Double,row:Int,locked:Bool,off:Bool)] = []
        for l in layers where l.kind==kind {
            let a = origin(l),b = a+l.clip.length
            func meets(_ x:(id:UUID,from:Double,to:Double,row:Int,locked:Bool,off:Bool))->Bool {a<x.to-0.001 && b>x.from+0.001}
            var r = max(l.row ?? 0,kind == .video ? (all.filter(meets).map{$0.row}.max() ?? -1)+1:0)
            while all.contains(where:{$0.row==r && (meets($0) || $0.locked != l.locked || $0.off != l.off)}) {r += 1}
            all.append((l.id,a,b,r,l.locked,l.off))
        }
        let used = Set(all.map{$0.row}).sorted()
        return Dictionary(uniqueKeysWithValues:all.map{($0.id,used.firstIndex(of:$0.row)!)})
    }
    // Rows as they are seen now become fixed, so a change in one place does not move things elsewhere.
    mutating func pinRows() {
        for kind in [Layer.Kind.video,.audio] {let r = rows(kind);for i in layers.indices where layers[i].kind==kind {layers[i].row = r[layers[i].id]}}
        sortRows()
    }
    // Pictures are drawn in the order of the list, so the list follows the rows.
    private mutating func sortRows() {
        let places = layers.indices.filter{layers[$0].kind == .video},old = places.map{layers[$0]}
        let new = old.enumerated().sorted{($0.element.row ?? 0,$0.offset)<($1.element.row ?? 0,$1.offset)}.map{$0.element}
        for (k,i) in places.enumerated() {layers[i] = new[k]}
    }
    // Puts a layer in another row. Where something already lies, or when asked to, a new row opens there.
    mutating func place(_ id:UUID,row wanted:Int,between:Bool = false) throws {
        guard let kind = layers.first(where:{$0.id==id})?.kind else {return}
        pinRows()
        let i = layers.firstIndex{$0.id==id}!,most = (layers.filter{$0.kind==kind && $0.id != id}.compactMap{$0.row}.max() ?? -1)+1
        let r = max(0,min(most,wanted)),a = origin(layers[i]),b = a+layers[i].clip.length
        let there = layers.filter{$0.kind==kind && $0.id != id && $0.row==r}
        let taken = there.contains{a<origin($0)+$0.clip.length-0.001 && b>origin($0)+0.001}
        if between || taken || there.contains(where:{$0.locked}) {
            for k in layers.indices where layers[k].kind==kind && layers[k].id != id && (layers[k].row ?? 0)>=r {layers[k].row = layers[k].row!+1}
        } else if let x = there.first {layers[i].off = x.off}
        layers[i].row = r;sortRows()
        try validate()
    }
    // One step up or down among pictures or sounds that it meets in time.
    mutating func shift(_ id:UUID,up:Bool) throws {
        guard let l = layers.first(where:{$0.id==id}) else {return}
        let r = rows(l.kind),now = r[id] ?? 0,step = (l.kind == .video)==up ? 1:-1
        guard now+step>=0 else {return}
        // Going up, it has to land above the row that opens under it.
        try place(id,row:step>0 ? now+2:now-1,between:true)
    }
    enum Switch {case locked,off}
    // Switches of one row. Nothing means the main track.
    mutating func set(_ x:Switch,_ on:Bool,_ kind:Layer.Kind,row:Int) {
        pinRows()
        for i in layers.indices where layers[i].kind==kind && layers[i].row==row {if x == .locked {layers[i].locked = on} else {layers[i].off = on}}
    }
    static let shut = tr("Ta ścieżka jest zablokowana. Kliknij kłódkę przy ścieżce, żeby ją odblokować.")
    // Did an edit touch something that the user locked? Where a locked thing lies in time may follow its clip.
    func breaks(_ old:Project)->Bool {
        func bare(_ c:Clip)->Clip {var x = c;x.path = "";x.looks = [];return x}
        if old.main.locked,clips.map(bare) != old.clips.map(bare) {return true}
        let locked = old.layers.filter{$0.locked}
        guard !locked.isEmpty else {return false}
        let now = Dictionary(layers.map{($0.id,$0)},uniquingKeysWith:{a,_ in a})
        return locked.contains{l in
            guard let n = now[l.id] else {return true}
            return bare(n.clip) != bare(l.clip) || n.pane != l.pane || n.duck != l.duck || n.guide != l.guide
                || (abs(origin(n)-old.origin(l))>0.001 && (n.anchor != l.anchor || abs(n.at-l.at)>0.001))
        }
    }
    func locked(_ id:UUID)->Bool {layers.first{$0.id==id || $0.clip.id==id}?.locked ?? (main.locked && clips.contains{$0.id==id})}
    // What is really heard and seen. Everything stays on the timeline.
    var sounding:Project {
        var p = self;p.layers.removeAll{$0.off}
        if main.silent {for i in p.clips.indices {p.clips[i].muted = true}}
        return p
    }
}
extension Project {
    // A clip leaves the main track and lies over what stays there. Its own sounds and titles go with it in time.
    @discardableResult mutating func lift(_ i:Int,to t:Double,row:Int? = nil) throws->UUID {
        guard clips.indices.contains(i) else {throw Failure.message(tr("Wskaż ujęcie."))}
        guard clips.count>1 else {throw Failure.message(tr("Na głównej ścieżce musi zostać co najmniej jedno ujęcie."))}
        let c = clips[i],source = library.first{$0.path==c.path}
        let own = layers.filter{detached($0,from:c) || ambient($0,over:c)},words = titles.filter{$0.pin.clip==c.id},flags = marks.filter{$0.pin.clip==c.id}
        layers.removeAll{l in own.contains{$0.id==l.id}}
        removeClip(i)
        let start = max(0,min(t,length-0.05)),(anchor,at) = hook(start)
        var n = c;n.join = nil
        let l = Layer(kind:.video,clip:n,anchor:anchor,at:at,limit:max(c.end,source?.end ?? c.end))
        layers.append(l)
        for var x in own {let (a,b) = hook(max(0,min(start+x.at,length-0.05)));x.anchor = a;x.at = b;layers.append(x)}
        func moved(_ p:Pin)->Pin? {pin(max(0,min(length-0.01,start+c.moment(of:min(c.end,max(c.start,p.src))))))}
        for var x in words {if let p = moved(x.pin) {x.pin = p;titles.append(x)}}
        for var x in flags {if let p = moved(x.pin) {x.pin = p;marks.append(x)}}
        if let row {try place(l.id,row:row)}
        try validate();return l.id
    }
    // The other way: an overlay becomes a clip of the main track.
    @discardableResult mutating func lower(_ id:UUID,at n:Int) throws->UUID {
        guard let k = layers.firstIndex(where:{$0.id==id}),layers[k].kind == .video else {throw Failure.message(tr("Wskaż przebitkę."))}
        let l = layers.remove(at:k)
        var c = l.clip;c.join = nil
        // The sound of an overlay is switched off when it is laid. On the main track it is wanted.
        if !layers.contains(where:{$0.kind == .audio && $0.anchor==l.anchor && $0.clip.path==c.path}) {c.muted = false}
        if library.first(where:{$0.path==c.path})==nil {addSource(Clip(path:c.path,start:0,end:max(l.limit,c.end)))}
        clips.insert(c,at:max(0,min(clips.count,n)))
        try validate();return c.id
    }
}
