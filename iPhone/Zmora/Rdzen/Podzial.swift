import Foundation

// Several pictures at once. A pane belongs to an overlay, the clip under it stays as the background.
struct Pane:Codable,Hashable {
    enum Layout:String,Codable,CaseIterable {
        case rows2,rows3,columns2,columns3
        var count:Int {self == .rows3 || self == .columns3 ? 3:2}
        var rows:Bool {self == .rows2 || self == .rows3}
        var title:String {
            switch self {
            case .rows2:return "2 rzędy"
            case .rows3:return "3 rzędy"
            case .columns2:return "2 kolumny"
            case .columns3:return "3 kolumny"
            }
        }
        // Names used by the assistant.
        var word:String {title.replacingOccurrences(of:" ",with:"_").replacingOccurrences(of:"ę",with:"e")}
        init?(word:String) {guard let l = Layout.allCases.first(where:{$0.word==word}) else {return nil};self = l}
    }
    var layout:Layout
    var index:Int          // from the top or from the left
    var gap = 0.0          // line between panes, in pixels of a 1080 film, the same in the whole group
    var white = false
    var valid:Bool {(0..<layout.count).contains(index) && (0...20).contains(gap)}
    var mark:String {"\(index+1)/\(layout.count)"}
    // Edges on whole, even pixels, so nothing shows between neighbours.
    private func edge(_ i:Int,_ long:Double)->Double {i==0 ? 0:(i==layout.count ? long:(long*Double(i)/Double(layout.count)/2).rounded()*2)}
    // The pane with its share of the line, from the top left corner.
    func full(_ frame:CGSize)->CGRect {
        let long = layout.rows ? frame.height:frame.width,a = edge(index,long),b = edge(index+1,long)
        return layout.rows ? CGRect(x:0,y:a,width:frame.width,height:b-a):CGRect(x:a,y:0,width:b-a,height:frame.height)
    }
    func rect(_ frame:CGSize)->CGRect {
        let r = full(frame),line = (gap/2).rounded()*2,before = (line/4).rounded(.down)*2,after = line-before
        let a = index==0 ? 0:after,b = index==layout.count-1 ? 0:before
        return layout.rows ? CGRect(x:r.minX,y:r.minY+a,width:r.width,height:r.height-a-b):CGRect(x:r.minX+a,y:r.minY,width:r.width-a-b,height:r.height)
    }
}
// Where a clip is shown: the whole film or one pane. Each place remembers its own framing.
struct Slot:Hashable {
    let format:Format
    var pane:Pane?
    var size:CGSize {pane?.rect(format.size).size ?? format.size}
    var rect:CGRect {pane?.rect(format.size) ?? CGRect(origin:.zero,size:format.size)}
    var key:String {format.rawValue+(pane.map{"|"+$0.layout.rawValue} ?? "")}
    // A pane is filled unless the user wants otherwise.
    var standard:Framing {pane==nil ? Framing():Framing(fit:.fill)}
    static func known(_ key:String)->Bool {
        let p = key.split(separator:"|",omittingEmptySubsequences:false).map(String.init)
        return Format(rawValue:p[0]) != nil && (p.count==1 || (p.count==2 && Pane.Layout(rawValue:p[1]) != nil))
    }
}
extension Clip {
    func framing(_ s:Slot)->Framing {frames[s.key] ?? s.standard}
    mutating func setFraming(_ v:Framing,_ s:Slot) {frames[s.key] = v==s.standard ? nil:v}
}
extension Project {
    // By clip, because tools work on clips wherever they lie.
    func slot(_ id:UUID)->Slot {Slot(format:format,pane:layers.first{$0.clip.id==id}?.pane)}
    // What is on screen, from the bottom. Nothing hidden is decoded.
    static func stack(_ active:[Layer],_ format:Format)->(base:Bool,over:[Layer]) {
        // A picture that is smaller, turned or see-through hides nothing.
        func covers(_ l:Layer)->Bool {l.clip.covers(Slot(format:format,pane:l.pane))}
        let top = active.lastIndex{$0.pane==nil && covers($0)},rest = Array(active.dropFirst(top.map{$0+1} ?? 0))
        // The newest one wins in a pane.
        var seen = Set<Pane>(),over:[Layer] = []
        for l in rest.reversed() {
            guard var p = l.pane else {over.insert(l,at:0);continue}
            guard covers(l) else {if !seen.contains(Pane(layout:p.layout,index:p.index)) {over.insert(l,at:0)};continue}
            p.gap = 0;p.white = false
            if seen.insert(p).inserted {over.insert(l,at:0)}
        }
        // A layout whose every pane is taken hides everything below its first pane that is needed.
        for k in Pane.Layout.allCases where (0..<k.count).allSatisfy({seen.contains(Pane(layout:k,index:$0))}) {
            let first = over.firstIndex{$0.pane?.layout==k && covers($0)}!
            return (false,Array(over[first...]))
        }
        if let top {return (false,[active[top]]+over)}
        return (true,over)
    }
    func active(_ t:Double)->[Layer] {layers.filter{l in l.kind == .video && !l.off && (visible(l).map{t>=$0.0 && t<$0.0+$0.1.length} ?? false)}}
    // Panes and ambient sounds belong to one clip and never run into the next one.
    func bound(_ l:Layer,over c:Clip)->Bool {
        ambient(l,over:c) || (l.pane != nil && l.anchor==c.id && l.at>=0 && l.at+l.clip.length<=c.length+0.001)
    }
    func group(_ l:Layer)->[Layer] {
        guard let p = l.pane else {return []}
        return layers.filter{$0.anchor==l.anchor && $0.pane?.layout==p.layout}
    }
    // The line is common to all panes of a group.
    mutating func setLine(_ id:UUID,_ gap:Double,_ white:Bool) {
        guard let l = layers.first(where:{$0.id==id}) else {return}
        let all = Set(group(l).map{$0.id})
        for i in layers.indices where all.contains(layers[i].id) {layers[i].pane!.gap = min(20,max(0,gap));layers[i].pane!.white = white}
    }
    mutating func setPane(_ id:UUID,_ pane:Pane?) throws {
        guard let i = layers.firstIndex(where:{$0.id==id}),layers[i].kind == .video else {return}
        var p = pane
        layers[i].pane = nil
        if p != nil,let other = layers.first(where:{$0.anchor==layers[i].anchor && $0.pane?.layout==p!.layout})?.pane {p!.gap = other.gap;p!.white = other.white}
        layers[i].pane = p
        // A pane ends with its clip.
        if p != nil,let c = clips.first(where:{$0.id==layers[i].anchor}),layers[i].at+layers[i].clip.length>c.length {
            guard c.length-layers[i].at>0.05 else {throw Failure.message(tr("Przebitka zaczyna się na samym końcu ujęcia. Przesuń ją wcześniej."))}
            layers[i].clip = layers[i].clip.part(0,c.length-layers[i].at)
        }
        try validate()
    }
    // One film for each pane, over the clip at a moment. All end together with the clip or with the shortest film.
    @discardableResult mutating func split(_ films:[(film:Clip,from:Double,to:Double)],_ layout:Pane.Layout,over i:Int) throws->UUID {
        for f in films {addSource(f.film)}
        return try split(films.map{Clip(path:$0.film.path,start:$0.from,end:$0.to)},layout,over:i)
    }
    // The same with ready pieces, which keep their colour, framing and speed. taking: they leave the timeline, apart from the clip under the split.
    @discardableResult mutating func split(_ films:[Clip],_ layout:Pane.Layout,over n:Int,taking:Set<UUID> = []) throws->UUID {
        guard clips.indices.contains(n) else {throw Failure.message(tr("Najpierw dodaj ujęcie na oś główną."))}
        let home = clips[n].id
        layers.removeAll{taking.contains($0.id)}
        for c in clips where taking.contains(c.id) && c.id != home {removeClip(clips.firstIndex{$0.id==c.id}!)}
        let i = clips.firstIndex{$0.id==home}!
        guard films.count==layout.count else {throw Failure.message(tr("Ten podział potrzebuje filmów: \(layout.count)."))}
        let base = clips[i]
        let long = min(base.length,films.map{$0.length}.min()!)
        guard long>=0.2 else {throw Failure.message(tr("Zaznaczone fragmenty są za krótkie."))}
        guard !layers.contains(where:{$0.kind == .video && $0.anchor==base.id}) else {throw Failure.message(tr("Nad tym ujęciem leży już przebitka albo podział."))}
        for (k,f) in films.enumerated() {
            var c = f.length>long ? f.part(0,long):f
            c.id = UUID();c.muted = true;c.join = nil;c.spots = [:];c.tricks = [];c.frames = [:];c.ends = [:]
            layers.append(Layer(kind:.video,clip:c,anchor:base.id,at:0,limit:max(c.end,library.first{$0.path==c.path}?.end ?? c.end),pane:Pane(layout:layout,index:k)))
        }
        try validate();return layers[layers.count-films.count].id
    }
}
