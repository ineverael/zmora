import Foundation
import AVFoundation
import CoreImage
import CoreText

// A moment of the recording inside one clip. Cuts, speed and moving clips need no correction, because the moment stays the same.
struct Pin:Codable,Hashable {var clip:UUID;var src:Double}
struct Title:Identifiable,Codable,Equatable {
    enum Look:String,Codable,CaseIterable {case plain,box,big
        var word:String {["zwykly","na_tle","duzy"][Look.allCases.firstIndex(of:self)!]}
        var title:String {[tr("Zwykły"),tr("Na tle"),tr("Duży")][Look.allCases.firstIndex(of:self)!]}
    }
    enum Place:String,Codable,CaseIterable {case top,middle,bottom
        var word:String {["gora","srodek","dol"][Place.allCases.firstIndex(of:self)!]}
        var title:String {[tr("Góra"),tr("Środek"),tr("Dół")][Place.allCases.firstIndex(of:self)!]}
    }
    // How the text comes in. It always ends in its usual place.
    enum Move:String,Codable,CaseIterable {case rise,side,pop,stamp,type,words,fade
        var word:String {["z_dolu","z_boku","wyskok","stempel","pisanie","slowa","przenikanie"][Move.allCases.firstIndex(of:self)!]}
        var title:String {[tr("Z dołu"),tr("Z boku"),tr("Wyskok"),tr("Stempel"),tr("Pisanie"),tr("Słowa"),tr("Przenikanie")][Move.allCases.firstIndex(of:self)!]}
    }
    // The name for the assistant, the PostScript name and the name for people. All are on the iPhone and on the Mac and have Polish letters.
    static let fonts:[(word:String,face:String?,title:String)] = [("zwykla",nil,"Zwykła"),("avenir","AvenirNext-Bold","Avenir"),("impact","Impact","Impact"),("waska","DINCondensed-Bold","Wąska"),("futura","Futura-CondensedExtraBold","Futura"),("georgia","Georgia-Bold","Georgia"),("didot","Didot-Bold","Didot"),("maszyna","AmericanTypewriter-Bold","Maszyna"),("pisak","MarkerFelt-Wide","Pisak"),("notatka","Noteworthy-Bold","Notatka"),("odreczna","SnellRoundhand-Bold","Odręczna")]
    var id = UUID()
    var text:String
    var pin:Pin
    var length = 3.0
    var look = Look.plain
    var place = Place.bottom
    var size = 1.0
    var gold = false
    var soft = true         // short fade at both ends
    // Set on the phone. Older programs do not know them and use the place and the usual font.
    var spotX:Double?,spotY:Double?     // the middle of the text as a part of the frame, from the top left corner
    var font:String?                    // PostScript name, nil is the font of the system
    var move:Move?                      // nil stands still
    var behind = false      // a person in the picture covers it
    var colour:String?      // word of an ink. White and gold stay in gold, which older programs know
    // Older programs do not know what follows either. Its work is in Bloki.swift.
    var block = false       // every line has the same width
    var rim = false         // on the person who covers the title only the edges of its letters stay
    var strong:[Int]?       // important words, by number
    var accent:String?      // their colour
    var times:[Double]?     // when each word comes in, from the start of the title
    struct Ink:Equatable {
        let word:String,name:String,r:Double,g:Double,b:Double
        var title:String {tr(Words(stringLiteral:name))}
        var dark:Bool {0.2126*r+0.7152*g+0.0722*b<0.25}     // needs something light behind it
    }
    static let inks:[Ink] = [
        .init(word:"bialy",name:"Biały",r:1,g:1,b:1),
        .init(word:"czarny",name:"Czarny",r:0.05,g:0.05,b:0.05),
        .init(word:"szary",name:"Szary",r:0.68,g:0.68,b:0.7),
        .init(word:"kremowy",name:"Kremowy",r:1,g:0.93,b:0.78),
        .init(word:"zloty",name:"Złoty",r:1,g:0.84,b:0.3),
        .init(word:"zolty",name:"Żółty",r:1,g:0.95,b:0.1),
        .init(word:"bursztynowy",name:"Bursztynowy",r:1,g:0.78,b:0),
        .init(word:"pomaranczowy",name:"Pomarańczowy",r:1,g:0.55,b:0.1),
        .init(word:"miedziany",name:"Miedziany",r:0.86,g:0.5,b:0.32),
        .init(word:"czerwony",name:"Czerwony",r:0.95,g:0.15,b:0.13),
        .init(word:"rozowy",name:"Różowy",r:1,g:0.6,b:0.77),
        .init(word:"malinowy",name:"Malinowy",r:0.95,g:0.12,b:0.45),
        .init(word:"fioletowy",name:"Fioletowy",r:0.66,g:0.4,b:1),
        .init(word:"granatowy",name:"Granatowy",r:0.1,g:0.15,b:0.45),
        .init(word:"niebieski",name:"Niebieski",r:0.2,g:0.48,b:1),
        .init(word:"blekitny",name:"Błękitny",r:0.45,g:0.82,b:1),
        .init(word:"turkusowy",name:"Turkusowy",r:0.1,g:0.85,b:0.82),
        .init(word:"mietowy",name:"Miętowy",r:0.62,g:1,b:0.8),
        .init(word:"zielony",name:"Zielony",r:0.2,g:0.8,b:0.32),
        .init(word:"limonkowy",name:"Limonkowy",r:0.75,g:1,b:0.15)
    ]
    var ink:Ink {
        get {let w = colour ?? (gold ? "zloty":"bialy");return Title.inks.first{$0.word==w} ?? Title.inks[0]}
        set {gold = newValue.word=="zloty";colour = ["zloty","bialy"].contains(newValue.word) ? nil:newValue.word}
    }
    static let most = 300
    var valid:Bool {!text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && text.count<=Title.most && pin.src.isFinite && (0.2...3600).contains(length) && (0.5...2).contains(size) && [spotX,spotY].allSatisfy{$0.map{(0...1).contains($0)} ?? true} && (times ?? []).allSatisfy{$0.isFinite && $0>=0}}
    var line:String {text.split(whereSeparator:{$0.isNewline}).joined(separator:" ")}
}
extension Title {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init(id:try c.decode(UUID.self,forKey:.id),text:try c.decode(String.self,forKey:.text),pin:try c.decode(Pin.self,forKey:.pin),length:try c.decode(Double.self,forKey:.length),
                  look:try c.decode(Look.self,forKey:.look),place:try c.decode(Place.self,forKey:.place),size:try c.decode(Double.self,forKey:.size),gold:try c.decode(Bool.self,forKey:.gold),
                  soft:try c.decode(Bool.self,forKey:.soft),spotX:try c.decodeIfPresent(Double.self,forKey:.spotX),spotY:try c.decodeIfPresent(Double.self,forKey:.spotY),font:try c.decodeIfPresent(String.self,forKey:.font),move:(try? c.decodeIfPresent(Move.self,forKey:.move)) ?? nil,behind:try c.decodeIfPresent(Bool.self,forKey:.behind) ?? false,colour:try c.decodeIfPresent(String.self,forKey:.colour),
                  block:try c.decodeIfPresent(Bool.self,forKey:.block) ?? false,rim:try c.decodeIfPresent(Bool.self,forKey:.rim) ?? false,strong:try c.decodeIfPresent([Int].self,forKey:.strong),accent:try c.decodeIfPresent(String.self,forKey:.accent),times:try c.decodeIfPresent([Double].self,forKey:.times))
    }
}
struct Marker:Identifiable,Codable,Equatable {
    var id = UUID()
    var name:String
    var pin:Pin
}
// How a clip comes in after the previous one. The length of the montage never changes, so cuts stay on their beats.
struct Join:Codable,Equatable {
    enum Kind:String,Codable,CaseIterable {case dissolve,black,white,whip,zoom,spin,glitch,burn
        var word:String {["przenikanie","czern","biel","przerzut","zoom","obrot","glitch","przepalenie"][Kind.allCases.firstIndex(of:self)!]}
        var title:String {[tr("Przenikanie"),tr("Przez czerń"),tr("Przez biel"),tr("Przerzut"),tr("Zoom"),tr("Obrót kadru"),tr("Glitch"),tr("Przepalenie światłem")][Kind.allCases.firstIndex(of:self)!]}
        // Movement or light carries one picture into the other.
        static let moving:[Kind] = [.whip,.zoom,.spin,.glitch,.burn]
        // Both clips are seen at the same time, so each goes on past its edge.
        var crosses:Bool {self != .black && self != .white}
    }
    var kind = Kind.dissolve
    var length = 0.5
    var valid:Bool {(0.2...3).contains(length)}
}
extension Project {
    func pin(_ t:Double)->Pin? {
        guard let i = index(at:t) else {return nil}
        let c = clips[i];return Pin(clip:c.id,src:min(c.end,max(c.start,c.source(at:min(c.length,max(0,t-offset(i)))))))
    }
    func moment(_ p:Pin)->Double? {
        guard let i = clips.firstIndex(where:{$0.id==p.clip}),p.src>=clips[i].start-0.0005,p.src<clips[i].end+0.0005 else {return nil}
        return offset(i)+clips[i].moment(of:min(clips[i].end,max(clips[i].start,p.src)))
    }
    // Start and end on the timeline. A title whose beginning was cut off starts with its clip.
    func shown(_ t:Title)->(from:Double,to:Double)? {shown(t.pin,t.length)}
    func shown(_ pin:Pin,_ long:Double)->(from:Double,to:Double)? {
        guard let i = clips.firstIndex(where:{$0.id==pin.clip}) else {return nil}
        let c = clips[i],start:Double,left:Double
        if pin.src<c.start-0.0005 {left = long-(c.start-pin.src)/c.speed;start = offset(i)}
        else {guard let m = moment(pin),pin.src<c.end-0.0005 else {return nil};start = m;left = long}
        let end = min(length,start+left)
        return end-start>=0.1 ? (start,end):nil
    }
    // Half of a clip at most, so two transitions never meet.
    func joint(_ i:Int)->Join? {
        guard i>0,clips.indices.contains(i),var j = clips[i].join else {return nil}
        j.length = min(j.length,clips[i-1].length,clips[i].length)
        return j.length>=0.1 ? j:nil
    }
    // After a split the new clip takes over what lies in it.
    mutating func adopt(_ old:UUID,_ new:Clip) {
        func moved(_ p:Pin)->Pin {p.clip==old && p.src>=new.start-0.0005 ? Pin(clip:new.id,src:p.src):p}
        titles = titles.map{var t = $0;t.pin = moved(t.pin);return t};marks = marks.map{var m = $0;m.pin = moved(m.pin);return m};bars = bars.map{var b = $0;b.pin = moved(b.pin);return b}
    }
    var titleNumbers:[UUID:String] {Dictionary(uniqueKeysWithValues:titles.enumerated().map{($1.id,"N\($0+1)")})}
}
enum Subtitles {
    // SRT, also with commas, dots and old Polish encoding.
    static func open(_ u:URL) throws->[(from:Double,to:Double,text:String)] {
        let d = try Data(contentsOf:u)
        guard d.count<5_000_000,let s = String(data:d,encoding:.utf8) ?? String(data:d,encoding:.windowsCP1250) else {throw Failure.message(tr("Nie można odczytać napisów."))}
        let all = read(s);guard !all.isEmpty else {throw Failure.message(tr("W pliku nie ma napisów SRT."))}
        return all
    }
    static func read(_ raw:String)->[(from:Double,to:Double,text:String)] {
        func seconds(_ s:Substring)->Double? {
            let p = s.trimmingCharacters(in:.whitespaces).replacingOccurrences(of:",",with:".").split(separator:" ").first.map{$0.split(separator:":").map{Double($0)}} ?? []
            guard p.count==3,let h = p[0],let m = p[1],let x = p[2] else {return nil};return h*3600+m*60+x
        }
        var out:[(from:Double,to:Double,text:String)] = []
        let lines = raw.replacingOccurrences(of:"\u{feff}",with:"").replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n").components(separatedBy:"\n")
        var i = 0
        while i<lines.count {
            guard let arrow = lines[i].range(of:"-->"),let a = seconds(lines[i][..<arrow.lowerBound]),let b = seconds(lines[i][arrow.upperBound...]),b>a else {i += 1;continue}
            i += 1;var text:[String] = []
            while i<lines.count,!lines[i].trimmingCharacters(in:.whitespaces).isEmpty {text.append(lines[i]);i += 1}
            let clean = text.joined(separator:"\n").replacingOccurrences(of:"<[^>]{1,40}>|\\{\\\\[^}]{1,40}\\}",with:"",options:.regularExpression).trimmingCharacters(in:.whitespacesAndNewlines)
            if !clean.isEmpty {out.append((a,b,String(clean.prefix(Title.most))))}
        }
        return out
    }
}
// Finished pictures of titles. The same drawing for every size of the film.
final class TitleArt:@unchecked Sendable {
    static let shared = TitleArt()
    private struct Key:Hashable {let text:String,look:String,place:String,x:Double?,y:Double?,font:String?,size:Double,ink:String,w:Int,h:Int,clear:Double,first:Int?,only:Range<Int>?,bare:Bool,rim:Bool,block:Bool,strong:[Int]?,second:String}
    private let lock = NSLock()
    private var made:[Key:CIImage] = [:],order:[Key] = []
    // only: these words and no others, bare: without the plate under them, rim: just the edges of the letters.
    func image(_ t:Title,_ frame:CGSize,clear:Double = 0,first:Int? = nil,only:Range<Int>? = nil,bare:Bool = false,rim:Bool = false)->CIImage? {
        let k = Key(text:t.text,look:t.look.rawValue,place:t.place.rawValue,x:t.spotX,y:t.spotY,font:t.font,size:t.size,ink:t.ink.word,w:Int(frame.width),h:Int(frame.height),clear:clear,first:first,only:only,bare:bare,rim:rim,block:t.block,strong:t.strong,second:t.second.word)
        lock.lock();if let i = made[k] {lock.unlock();return i};lock.unlock()
        guard let i = TitleArt.draw(t,frame,clear,first,only,bare,rim) else {return nil}
        lock.lock();defer {lock.unlock()}
        if made[k]==nil {order.append(k)};made[k] = i
        if order.count>24 {made[order.removeFirst()] = nil}
        return i
    }
    // Where the text lies, from the bottom left corner. Phone films keep clear of the buttons that apps draw over them.
    // clear is the part of the height taken by cinema bars at each edge. The text stands still, away from bars that are fully in.
    static func layout(_ t:Title,_ frame:CGSize,clear:Double = 0,first:Int? = nil,only:Range<Int>? = nil,rim:Bool = false)->(CTFramesetter,CGRect,Double) {
        if t.block {let (_,r,p) = rows(t,frame,clear:clear);return (CTFramesetterCreateWithAttributedString(NSAttributedString()),r,p)}
        let short = min(frame.width,frame.height),tall = frame.height>frame.width*1.5,wide = frame.width*(tall ? 0.8:0.84),away = clear>0 ? frame.height*(clear+0.03):0
        var points = short*(t.look == .big ? 0.1:0.05)*t.size
        while true {
            let edge = away>0 && t.look == .box ? away+points*0.28:away,room = min(frame.height*0.6,frame.height-2*edge)
            let font = t.font.map{CTFontCreateWithName($0 as CFString,points,nil)} ?? CTFontCreateUIFontForLanguage(.emphasizedSystem,points,"pl" as CFString)!
            var align = CTTextAlignment.center,gap = points*0.12
            let style = withUnsafeBytes(of:&align){a in withUnsafeBytes(of:&gap){g in
                CTParagraphStyleCreate([CTParagraphStyleSetting(spec:.alignment,valueSize:MemoryLayout<CTTextAlignment>.size,value:a.baseAddress!),
                    CTParagraphStyleSetting(spec:.lineSpacingAdjustment,valueSize:MemoryLayout<CGFloat>.size,value:g.baseAddress!)],2)}}
            let colour = CGColor(red:t.ink.r,green:t.ink.g,blue:t.ink.b,alpha:1)
            let text = NSMutableAttributedString(string:t.text,attributes:[NSAttributedString.Key(kCTFontAttributeName as String):font,NSAttributedString.Key(kCTForegroundColorAttributeName as String):colour,NSAttributedString.Key(kCTParagraphStyleAttributeName as String):style])
            let paint = NSAttributedString.Key(kCTForegroundColorAttributeName as String)
            if t.strong != nil || only != nil {
                for (k,w) in t.text.split(whereSeparator:{$0.isWhitespace}).enumerated() {
                    let r = NSRange(w.startIndex..<w.endIndex,in:t.text)
                    if t.strong?.contains(k)==true {text.addAttribute(paint,value:TitleArt.colour(t.second),range:r)}
                    if let only,!only.contains(k) {text.addAttribute(paint,value:colour.copy(alpha:0)!,range:r)}
                }
            }
            if rim {text.addAttribute(NSAttributedString.Key(kCTStrokeWidthAttributeName as String),value:3.0,range:NSRange(location:0,length:text.length))}
            // Letters still to come keep their place, so nothing jumps while the text is being written.
            if let first,first<t.text.count {
                let from = t.text.prefix(max(0,first)).utf16.count
                text.addAttribute(NSAttributedString.Key(kCTForegroundColorAttributeName as String),value:colour.copy(alpha:0)!,range:NSRange(location:from,length:text.length-from))
            }
            let setter = CTFramesetterCreateWithAttributedString(text),s = CTFramesetterSuggestFrameSizeWithConstraints(setter,CFRange(),nil,CGSize(width:wide,height:100_000),nil)
            // A word wider than the line would be broken in the middle.
            let word = t.text.split(whereSeparator:{$0.isWhitespace}).map{w in CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string:String(w),attributes:[NSAttributedString.Key(kCTFontAttributeName as String):font])),nil,nil,nil)}.max() ?? 0
            if (s.height<=room && word<=wide) || points<short*0.012 {
                let size = CGSize(width:min(wide,s.width.rounded(.up)+2),height:s.height.rounded(.up)+2),low = max(edge.rounded(.up),frame.height*(tall ? 0.2:0.08)),high = max(edge.rounded(.up),frame.height*(tall ? 0.14:0.08))
                let y = t.place == .bottom ? low:(t.place == .top ? frame.height-high-size.height:(frame.height-size.height)/2)
                if let sx = t.spotX,let sy = t.spotY {
                    // The whole text stays in the frame.
                    let x = max(0,min(frame.width-size.width,sx*frame.width-size.width/2)),y = max(0,min(frame.height-size.height,(1-sy)*frame.height-size.height/2))
                    return (setter,CGRect(x:x.rounded(),y:y.rounded(),width:size.width,height:size.height),points)
                }
                return (setter,CGRect(x:((frame.width-size.width)/2).rounded(),y:y.rounded(),width:size.width,height:size.height),points)
            }
            points *= 0.92
        }
    }
    private static func draw(_ t:Title,_ frame:CGSize,_ clear:Double,_ first:Int?,_ only:Range<Int>?,_ bare:Bool,_ rim:Bool)->CIImage? {
        if t.block {return blocks(t,frame,clear,first,only,rim)}
        let (setter,text,points) = layout(t,frame,clear:clear,first:first,only:only,rim:rim),pad = points*0.7,box = text.insetBy(dx:-pad,dy:-pad*0.8).integral
        guard let c = CGContext(data:nil,width:Int(box.width),height:Int(box.height),bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return nil}
        c.translateBy(x:-box.minX,y:-box.minY)
        let under = t.ink.dark ? 1.0:0
        if t.look == .box,bare || rim {} else if t.look == .box {
            let r = text.insetBy(dx:-points*0.5,dy:-points*0.28)
            c.setFillColor(CGColor(red:under,green:under,blue:under,alpha:under>0 ? 0.8:0.62));c.addPath(CGPath(roundedRect:r,cornerWidth:points*0.22,cornerHeight:points*0.22,transform:nil));c.fillPath()
        } else if !rim {c.setShadow(offset:CGSize(width:0,height:-points*0.04),blur:points*0.28,color:CGColor(red:under,green:under,blue:under,alpha:0.85))}
        CTFrameDraw(CTFramesetterCreateFrame(setter,CFRange(),CGPath(rect:text,transform:nil),nil),c)
        return c.makeImage().map{CIImage(cgImage:$0,options:[.colorSpace:NSNull()]).transformed(by:CGAffineTransform(translationX:box.minX,y:box.minY))}
    }
    private static func blocks(_ t:Title,_ frame:CGSize,_ clear:Double,_ first:Int?,_ only:Range<Int>?,_ rim:Bool)->CIImage? {
        let (all,r,points) = rows(t,frame,clear:clear),pad = points*0.35,box = r.insetBy(dx:-pad,dy:-pad).integral,short = min(frame.width,frame.height)
        guard !all.isEmpty,let c = CGContext(data:nil,width:Int(box.width),height:Int(box.height),bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return nil}
        c.translateBy(x:-box.minX,y:-box.minY)
        if !rim {let v = t.ink.dark ? 1.0:0;c.setShadow(offset:.zero,blur:points*0.14,color:CGColor(red:v,green:v,blue:v,alpha:0.4))}
        draw(rows:all,c,t,line:rim ? max(1,short*0.0034):nil) {w,k in (first.map{k<$0} ?? true) && (only?.contains(w) ?? true)}
        return c.makeImage().map{CIImage(cgImage:$0,options:[.colorSpace:NSNull()]).transformed(by:CGAffineTransform(translationX:box.minX,y:box.minY))}
    }
    static func fade(_ i:CIImage,_ k:Double)->CIImage {k>=0.999 ? i:i.applyingFilter("CIColorMatrix",parameters:["inputAVector":CIVector(x:0,y:0,z:0,w:max(0,k))])}
}
struct ShownTitle {
    let from:Double,to:Double,title:Title
    var clear = 0.0
    var missed = 0.0        // seconds cut off together with the beginning of the clip
    // What is to be drawn now, from the bottom. Words on their way in are pictures of their own.
    struct Part {var first:Int?,only:Range<Int>?,bare = false,alpha = 1.0}
    static let easing = 0.2
    func parts(_ t:Double)->[Part] {
        guard title.move == .fade else {return [Part(first:letters(t))]}
        let now = max(0,t-from)+missed+1.0/60,all = title.starts(to-from+missed),done = all.firstIndex{now<$0+ShownTitle.easing} ?? all.count
        if done==all.count {return [Part()]}
        // The plate is there from the beginning, so the words do not move it.
        var out = done>0 || (title.look == .box && !title.block) ? [Part(only:0..<done)]:[]
        for i in done..<all.count where now>all[i] {out.append(Part(only:i..<i+1,bare:true,alpha:min(1,(now-all[i])/ShownTitle.easing)))}
        return out
    }
    func strength(_ t:Double)->Double {
        let f = min(0.25,(to-from)/3),out = title.soft ? (to-t)/f:1
        let enter:Double = switch title.move {
        case .type,.words,.side,.fade:1
        case .rise,.pop,.stamp:(t-from+1.0/60)/min(0.15,f)
        case nil:title.soft ? (t-from+1.0/60)/f:1
        }
        return min(1,max(0,min(enter,out)))
    }
    // How many letters are written by now, nil for the whole text.
    func letters(_ t:Double)->Int? {
        let now = max(0,t-from),span = to-from,s = title.text
        switch title.move {
        case .type:
            let all = s.count,n = Int(now/min(0.06,span*0.5/Double(max(1,all))))+1;return n<all ? n:nil
        case .words:
            let ends = s.indices.filter{!s[$0].isWhitespace && (s.index(after:$0)==s.endIndex || s[s.index(after:$0)].isWhitespace)}
            let n = max(0,(title.starts(span).firstIndex{now+missed+0.0005<$0} ?? ends.count)-1);return n<ends.count-1 ? s.distance(from:s.startIndex,to:ends[n])+1:nil
        default:return nil
        }
    }
    // The finished picture on its way to its place.
    func moved(_ i:CIImage,_ t:Double,_ frame:CGSize)->CIImage {
        guard let move = title.move,move != .type,move != .words,move != .fade else {return i}
        let long = min(move == .stamp ? 0.22:0.45,(to-from)/3),k = min(1,max(0,(t-from+1.0/60)/long));guard k<1 else {return i}
        let left = pow(1-k,3),e = i.extent
        func grown(_ s:Double)->CIImage {i.transformed(by:CGAffineTransform(translationX:e.midX,y:e.midY).scaledBy(x:s,y:s).translatedBy(x:-e.midX,y:-e.midY))}
        switch move {
        case .rise:return i.transformed(by:CGAffineTransform(translationX:0,y:-frame.height*0.09*left))
        case .side:return i.transformed(by:CGAffineTransform(translationX:-e.maxX*left,y:0))
        // Slightly too large for a moment, then back.
        case .pop:return grown(0.3+0.7*(1-2.7*left+1.7*(1-k)*(1-k)))
        case .stamp:return grown(1+1.3*(1-k*k))
        case .type,.words,.fade:return i
        }
    }
}
// Changes made by hand on the timeline.
extension Project {
    enum TitleEdge {case start,end}
    mutating func addTitle(_ text:String,at t:Double,length long:Double = 3) throws->UUID {
        let at = max(0,min(t,length-0.2))
        guard length>=0.2,let p = pin(at) else {throw Failure.message(tr("Najpierw dodaj ujęcie, nad którym ma być napis."))}
        let n = Title(text:text,pin:p,length:max(0.2,min(long,length-at)));titles.append(n);return n.id
    }
    mutating func moveTitle(_ id:UUID,to t:Double) {
        guard let i = titles.firstIndex(where:{$0.id==id}),let s = shown(titles[i]),let p = pin(max(0,min(t,length-0.2))) else {return}
        // A title cut at its beginning moves as it is seen.
        if let c = clips.first(where:{$0.id==titles[i].pin.clip}),titles[i].pin.src<c.start-0.0005 {let gone = missed(titles[i]);titles[i].times = titles[i].times.map{$0.map{max(0,$0-gone)}};titles[i].length = max(0.2,s.to-s.from)}
        titles[i].pin = p
    }
    mutating func trimTitle(_ id:UUID,_ edge:TitleEdge,to t:Double) {
        guard let i = titles.firstIndex(where:{$0.id==id}),let s = shown(titles[i]) else {return}
        if edge == .start,let p = pin(max(0,min(t,s.to-0.2))),let from = moment(p) {
            // Words keep the moments they are said at.
            titles[i].times = titles[i].times.map{$0.map{max(0,$0-missed(titles[i])-from+s.from)}}
            titles[i].pin = p;titles[i].length = max(0.2,s.to-from)
        }
        if edge == .end {
            moveTitle(id,to:s.from);titles[i].length = min(3600,max(0.2,min(t,length)-s.from))
        }
    }
    // Every title from a file that begins before the end of the film. Returns how many were left out.
    mutating func addSubtitles(_ all:[(from:Double,to:Double,text:String)])->Int {
        var lost = 0
        for x in all {
            guard x.from<length-0.2,x.to-x.from>=0.2,titles.count<2000,(try? addTitle(x.text,at:x.from,length:min(3600,x.to-x.from))) != nil else {lost += 1;continue}
        }
        return lost
    }
    mutating func toggleMark(_ t:Double) {
        if let m = marks.first(where:{moment($0.pin).map{abs($0-t)<0.04} ?? false}) {marks.removeAll{$0.id==m.id};return}
        guard let p = pin(t),marks.count<2000 else {return}
        var k = marks.count+1;while marks.contains(where:{$0.name=="Znacznik \(k)"}) {k += 1}
        marks.append(Marker(name:tr("Znacznik \(k)"),pin:p))
    }
}
