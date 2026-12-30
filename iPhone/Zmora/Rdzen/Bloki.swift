import CoreImage
import CoreText
import Foundation

// Words of a title: which are important, when each is said, and lines of big letters that all have the same width.
extension Title {
    enum Dress:String,CaseIterable {case plain,box,big,block
        var word:String {self == .block ? "blok":Look(rawValue:rawValue)!.word}
        var title:String {self == .block ? tr("Blok"):Look(rawValue:rawValue)!.title}
    }
    // The block comes with everything that belongs to it, so one touch is enough.
    var dress:Dress {
        get {block ? .block:Dress(rawValue:look.rawValue)!}
        set {
            guard newValue != dress else {return}
            if newValue == .block {block = true;look = .big;behind = true;rim = true;move = .fade} else {block = false;look = Look(rawValue:newValue.rawValue)!}
        }
    }
    // What happens where a person stands in the picture.
    enum Person:String,CaseIterable {case under,over,line
        var title:String {switch self {case .under:tr("Na osobie");case .over:tr("Za osobą");case .line:tr("Obrys")}}
    }
    var person:Person {
        get {behind ? (rim ? .line:.over):.under}
        set {behind = newValue != .under;rim = newValue == .line}
    }
    var words:[String] {text.split(whereSeparator:{$0.isWhitespace}).map(String.init)}
    // The colour of the important words. White next to yellow, yellow next to the others.
    var second:Ink {
        get {accent.flatMap{w in Title.inks.first{$0.word==w}} ?? Title.inks.first{$0.word==(["zloty","zolty","bursztynowy"].contains(ink.word) ? "bialy":"bursztynowy")}!}
        set {accent = newValue.word}
    }
    mutating func stress(_ k:Int) {var s = Set(strong ?? []);if s.remove(k)==nil {s.insert(k)};strong = s.isEmpty ? nil:s.sorted()}
    // New words. The ones left as they were keep their moments and colours, the changed ones share the time between them.
    mutating func write(_ new:String) {
        let a = words;text = new;let b = words
        guard a != b,times != nil || strong != nil else {return}
        var head = 0;while head<min(a.count,b.count),a[head]==b[head] {head += 1}
        var tail = 0;while tail<min(a.count,b.count)-head,a[a.count-1-tail]==b[b.count-1-tail] {tail += 1}
        // One word put right is still the same word.
        let same = a.count==b.count
        func old(_ k:Int)->Int? {same || k<head ? k:k>=b.count-tail ? k-b.count+a.count:nil}
        if let s = strong {let all = b.indices.filter{k in old(k).map(s.contains) ?? false};strong = all.isEmpty ? nil:all}
        if let t = times,t.count==a.count {
            let from = head<t.count ? t[head]:(t.last ?? 0)+0.3,to = tail>0 ? t[t.count-tail]:max(from+0.25*Double(b.count-head),(t.last ?? 0)+0.25),n = b.count-head-tail
            times = b.indices.map{k in old(k).map{t[$0]} ?? from+(to-from)*Double(k-head)/Double(max(1,n))}
        }
    }
    // When every word comes in, from the start of the title.
    func starts(_ span:Double)->[Double] {
        let n = words.count
        if let t = times,t.count==n {return t}
        let step = min(0.28,span*0.6/Double(max(1,n)));return (0..<n).map{Double($0)*step}
    }
}
// A word heard by the phone, in seconds.
struct Said:Equatable {var text:String,from:Double,to:Double}
extension Project {
    // How much of a title was cut off with the beginning of its clip.
    func missed(_ t:Title)->Double {
        guard let c = clips.first(where:{$0.id==t.pin.clip}),t.pin.src<c.start-0.0005 else {return 0}
        return (c.start-t.pin.src)/c.speed
    }
    // Words said one after another become short titles. A pause, the end of a sentence or too many letters begins a new one.
    static func phrases(_ all:[Said])->[[Said]] {
        var out:[[Said]] = [],long = 0
        for w in all.sorted(by:{$0.from<$1.from}) {
            if let last = out.last?.last {
                let ends = last.text.last.map{".?!…".contains($0)} ?? false,rests = last.text.hasSuffix(",") && long>=14
                if w.from-last.to<=0.55,!ends,!rests,out[out.count-1].count<6,long+w.text.count<=28 {out[out.count-1].append(w);long += w.text.count+1;continue}
            }
            out.append([w]);long = w.text.count+1
        }
        return out
    }
    // Returns the new titles. The ones made this way before in the same time go away.
    @discardableResult mutating func addSpoken(_ all:[Said],over range:ClosedRange<Double>? = nil,stressed:Set<String>? = nil,like:Title? = nil) throws->[UUID] {
        func bare(_ s:String)->String {s.trimmingCharacters(in:CharacterSet(charactersIn:".,;:…„”\"'()«»–—"))}
        func key(_ s:String)->String {s.lowercased().trimmingCharacters(in:.punctuationCharacters)}
        let heard = all.filter{$0.from<length-0.2 && $0.from>=0 && !bare($0.text).isEmpty},groups = Project.phrases(heard)
        guard !groups.isEmpty else {throw Failure.message(tr("Nie usłyszałem żadnych słów."))}
        if let range {let gone = Set(titles.filter{t in t.times != nil && (shown(t).map{$0.from<range.upperBound-0.05 && $0.to>range.lowerBound+0.05} ?? false)}.map{$0.id});titles.removeAll{gone.contains($0.id)}}
        guard titles.count+groups.count<=2000 else {throw Failure.message(tr("Napisów jest już za dużo."))}
        var made:[UUID] = []
        for (n,g) in groups.enumerated() {
            let from = max(0,g[0].from-0.04),next = n+1<groups.count ? max(0,groups[n+1][0].from-0.04):length
            let to = min(length,next,max(from+0.5,g[g.count-1].to+0.6));guard to-from>=0.2 else {continue}
            let id = try addTitle(g.map{bare($0.text)}.joined(separator:" "),at:from,length:to-from)
            guard let i = titles.firstIndex(where:{$0.id==id}) else {continue}
            if let like {titles[i].wear(like)} else {titles[i].dress = .block;titles[i].place = .top}
            titles[i].times = g.map{max(0,$0.from-from)}
            let w = titles[i].words
            if let stressed {let s = w.indices.filter{stressed.contains(key(w[$0]))};titles[i].strong = s.isEmpty ? nil:s}
            else if let k = w.indices.max(by:{w[$0].count<w[$1].count}),w[k].count>=7 {titles[i].strong = [k]}
            made.append(id)
        }
        return made
    }
    // Everything said and dictated goes earlier or later by the same time.
    mutating func shiftSpoken(_ d:Double) {
        let all = titles.filter{$0.times != nil}.compactMap{t in shown(t).map{(t.id,$0.from)}}
        for (id,from) in all.sorted(by:{d>0 ? $0.1>$1.1:$0.1<$1.1}) {moveTitle(id,to:from+d)}
    }
}
extension Title {
    // The look of another title, with the own words and time.
    mutating func wear(_ t:Title) {
        look = t.look;place = t.place;spotX = t.spotX;spotY = t.spotY;font = t.font;size = t.size;ink = t.ink;soft = t.soft;move = t.move
        block = t.block;behind = t.behind;rim = t.rim;accent = t.accent
    }
}
// MARK: lines of one width
extension TitleArt {
    struct Row {let line:CTLine,x:Double,y:Double,words:[Range<Int>],first:Int,chars:Int}      // words as UTF-16 places, first is the number of the first word
    static func rows(_ t:Title,_ frame:CGSize,clear:Double = 0)->([Row],CGRect,Double) {
        let short = min(frame.width,frame.height),tall = frame.height>frame.width*1.5,most = min(frame.width*0.94,short*(tall ? 0.8:0.9)*t.size)
        let face = CTFontCreateWithName((t.font ?? "Impact") as CFString,100,nil),key = NSAttributedString.Key(kCTFontAttributeName as String)
        func set(_ s:String,_ f:CTFont)->CTLine {CTLineCreateWithAttributedString(NSAttributedString(string:s,attributes:[key:f]))}
        func ink(_ l:CTLine)->CGRect {let r = CTLineGetBoundsWithOptions(l,.useGlyphPathBounds);return r.isNull || r.isInfinite || r.width<1 ? CTLineGetBoundsWithOptions(l,[]):r}
        // The best way to break: lines of about nine letters, none very long or very short.
        var lines:[(words:[String],first:Int,chars:Int)] = [],n = 0,chars = 0
        for p in t.text.uppercased(with:Locale(identifier:"pl_PL")).split(whereSeparator:{$0.isNewline}) {
            let w = p.split(whereSeparator:{$0.isWhitespace}).map(String.init);guard !w.isEmpty else {continue}
            var cost = [Double](repeating:.infinity,count:w.count+1),from = [Int](repeating:0,count:w.count+1);cost[0] = 0
            for b in 1...w.count {
                var long = -1
                for a in stride(from:b-1,through:0,by:-1) {
                    long += w[a].count+1;if a<b-1,long>16 {break}
                    let c = cost[a]+pow(log(Double(max(1,long))/9),2)+0.03;if c<cost[b] {cost[b] = c;from[b] = a}
                }
            }
            var cuts:[(Int,Int)] = [],b = w.count;while b>0 {cuts.insert((from[b],b),at:0);b = from[b]}
            for (a,b) in cuts {let words = Array(w[a..<b]);lines.append((words,n+a,chars));chars += words.joined(separator:" ").count+1}
            n += w.count
        }
        guard !lines.isEmpty else {return ([],CGRect(x:frame.width/2,y:frame.height/2,width:1,height:1),short*0.05)}
        let away = clear>0 ? frame.height*(clear+0.03):0,room = min(frame.height*(tall ? 0.45:0.62),frame.height-2*away)
        var k = 1.0,sets:[(CTLine,CGRect,Double)] = [],high = 0.0,gap = 0.0
        for _ in 0..<4 {
            sets = lines.map{l in
                let s = l.words.joined(separator:" "),wide = ink(set(s,face)).width,size = min(most*0.42,most/max(1,wide)*100)*k,line = set(s,CTFontCreateCopyWithAttributes(face,size,nil,nil))
                return (line,ink(line),size)
            }
            gap = most*0.03*k;high = sets.reduce(0){$0+$1.1.height}+gap*Double(sets.count-1)
            if high<=room*1.001 {break};k *= room/high
        }
        let wide = sets.map{$0.1.width}.max() ?? 1,low = max(away,frame.height*(tall ? 0.2:0.08)),top = max(away,frame.height*(tall ? 0.14:0.08))
        var r = CGRect(x:(frame.width-wide)/2,y:t.place == .bottom ? low:t.place == .top ? frame.height-top-high:(frame.height-high)/2,width:wide,height:high)
        if let sx = t.spotX,let sy = t.spotY {r.origin = CGPoint(x:max(0,min(frame.width-wide,sx*frame.width-wide/2)),y:max(0,min(frame.height-high,(1-sy)*frame.height-high/2)))}
        var y = r.maxY,out:[Row] = []
        for (i,s) in sets.enumerated() {
            y -= s.1.height
            var at = 0,places:[Range<Int>] = [];for w in lines[i].words {let c = w.utf16.count;places.append(at..<at+c);at += c+1}
            out.append(Row(line:s.0,x:r.midX-s.1.width/2-s.1.minX,y:y-s.1.minY,words:places,first:lines[i].first,chars:lines[i].chars));y -= gap
        }
        return (out,r,sets.map{$0.2}.min() ?? short*0.05)
    }
    // seen says whether a letter is to be drawn, by its word and its place in the whole text.
    static func draw(rows all:[Row],_ c:CGContext,_ t:Title,line:Double?,seen:(Int,Int)->Bool) {
        let strong = Set(t.strong ?? []),a = colour(t.ink),b = colour(t.second)
        for r in all {
            let paths = [false:CGMutablePath(),true:CGMutablePath()]
            for run in CTLineGetGlyphRuns(r.line) as! [CTRun] {
                let n = CTRunGetGlyphCount(run);guard n>0 else {continue}
                var glyphs = [CGGlyph](repeating:0,count:n),spots = [CGPoint](repeating:.zero,count:n),from = [CFIndex](repeating:0,count:n)
                CTRunGetGlyphs(run,CFRange(),&glyphs);CTRunGetPositions(run,CFRange(),&spots);CTRunGetStringIndices(run,CFRange(),&from)
                let f = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
                for i in 0..<n {
                    guard let w = r.words.firstIndex(where:{$0.contains(from[i])}),seen(r.first+w,r.chars+from[i]) else {continue}
                    let at = CGPoint(x:r.x+spots[i].x,y:r.y+spots[i].y)
                    guard var move = Optional(CGAffineTransform(translationX:at.x,y:at.y)),let p = CTFontCreatePathForGlyph(f,glyphs[i],&move) else {
                        // Small pictures have no outline.
                        if line==nil {var g = glyphs[i],q = at;CTFontDrawGlyphs(f,&g,&q,1,c)};continue
                    }
                    paths[strong.contains(r.first+w)]!.addPath(p)
                }
            }
            for (s,p) in paths where !p.isEmpty {
                c.addPath(p)
                if let line {c.setStrokeColor(s ? b:a);c.setLineWidth(line);c.setLineJoin(.round);c.strokePath()} else {c.setFillColor(s ? b:a);c.fillPath()}
            }
        }
    }
    static func colour(_ i:Title.Ink)->CGColor {CGColor(red:i.r,green:i.g,blue:i.b,alpha:1)}
}
