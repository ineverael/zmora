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
    enum Move:String,Codable,CaseIterable {case rise,side,pop,stamp,type,words
        var word:String {["z_dolu","z_boku","wyskok","stempel","pisanie","slowa"][Move.allCases.firstIndex(of:self)!]}
        var title:String {[tr("Z dołu"),tr("Z boku"),tr("Wyskok"),tr("Stempel"),tr("Pisanie"),tr("Słowa")][Move.allCases.firstIndex(of:self)!]}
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
    static let most = 300
    var valid:Bool {!text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && text.count<=Title.most && pin.src.isFinite && (0.2...3600).contains(length) && (0.5...2).contains(size) && [spotX,spotY].allSatisfy{$0.map{(0...1).contains($0)} ?? true}}
    var line:String {text.split(whereSeparator:{$0.isNewline}).joined(separator:" ")}
}
extension Title {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init(id:try c.decode(UUID.self,forKey:.id),text:try c.decode(String.self,forKey:.text),pin:try c.decode(Pin.self,forKey:.pin),length:try c.decode(Double.self,forKey:.length),
                  look:try c.decode(Look.self,forKey:.look),place:try c.decode(Place.self,forKey:.place),size:try c.decode(Double.self,forKey:.size),gold:try c.decode(Bool.self,forKey:.gold),
                  soft:try c.decode(Bool.self,forKey:.soft),spotX:try c.decodeIfPresent(Double.self,forKey:.spotX),spotY:try c.decodeIfPresent(Double.self,forKey:.spotY),font:try c.decodeIfPresent(String.self,forKey:.font),move:(try? c.decodeIfPresent(Move.self,forKey:.move)) ?? nil,behind:try c.decodeIfPresent(Bool.self,forKey:.behind) ?? false)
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
    private struct Key:Hashable {let text:String,look:String,place:String,x:Double?,y:Double?,font:String?,size:Double,gold:Bool,w:Int,h:Int,clear:Double,first:Int?}
    private let lock = NSLock()
    private var made:[Key:CIImage] = [:],order:[Key] = []
    func image(_ t:Title,_ frame:CGSize,clear:Double = 0,first:Int? = nil)->CIImage? {
        let k = Key(text:t.text,look:t.look.rawValue,place:t.place.rawValue,x:t.spotX,y:t.spotY,font:t.font,size:t.size,gold:t.gold,w:Int(frame.width),h:Int(frame.height),clear:clear,first:first)
        lock.lock();if let i = made[k] {lock.unlock();return i};lock.unlock()
        guard let i = TitleArt.draw(t,frame,clear,first) else {return nil}
        lock.lock();defer {lock.unlock()}
        if made[k]==nil {order.append(k)};made[k] = i
        if order.count>24 {made[order.removeFirst()] = nil}
        return i
    }
    // Where the text lies, from the bottom left corner. Phone films keep clear of the buttons that apps draw over them.
    // clear is the part of the height taken by cinema bars at each edge. The text stands still, away from bars that are fully in.
    static func layout(_ t:Title,_ frame:CGSize,clear:Double = 0,first:Int? = nil)->(CTFramesetter,CGRect,Double) {
        let short = min(frame.width,frame.height),tall = frame.height>frame.width*1.5,wide = frame.width*(tall ? 0.8:0.84),away = clear>0 ? frame.height*(clear+0.03):0
        var points = short*(t.look == .big ? 0.1:0.05)*t.size
        while true {
            let edge = away>0 && t.look == .box ? away+points*0.28:away,room = min(frame.height*0.6,frame.height-2*edge)
            let font = t.font.map{CTFontCreateWithName($0 as CFString,points,nil)} ?? CTFontCreateUIFontForLanguage(.emphasizedSystem,points,"pl" as CFString)!
            var align = CTTextAlignment.center,gap = points*0.12
            let style = withUnsafeBytes(of:&align){a in withUnsafeBytes(of:&gap){g in
                CTParagraphStyleCreate([CTParagraphStyleSetting(spec:.alignment,valueSize:MemoryLayout<CTTextAlignment>.size,value:a.baseAddress!),
                    CTParagraphStyleSetting(spec:.lineSpacingAdjustment,valueSize:MemoryLayout<CGFloat>.size,value:g.baseAddress!)],2)}}
            let colour = t.gold ? CGColor(red:1,green:0.84,blue:0.3,alpha:1):CGColor(red:1,green:1,blue:1,alpha:1)
            let text = NSMutableAttributedString(string:t.text,attributes:[NSAttributedString.Key(kCTFontAttributeName as String):font,NSAttributedString.Key(kCTForegroundColorAttributeName as String):colour,NSAttributedString.Key(kCTParagraphStyleAttributeName as String):style])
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
    private static func draw(_ t:Title,_ frame:CGSize,_ clear:Double,_ first:Int?)->CIImage? {
        let (setter,text,points) = layout(t,frame,clear:clear,first:first),pad = points*0.7,box = text.insetBy(dx:-pad,dy:-pad*0.8).integral
        guard let c = CGContext(data:nil,width:Int(box.width),height:Int(box.height),bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return nil}
        c.translateBy(x:-box.minX,y:-box.minY)
        if t.look == .box {
            let r = text.insetBy(dx:-points*0.5,dy:-points*0.28)
            c.setFillColor(CGColor(red:0,green:0,blue:0,alpha:0.62));c.addPath(CGPath(roundedRect:r,cornerWidth:points*0.22,cornerHeight:points*0.22,transform:nil));c.fillPath()
        } else {c.setShadow(offset:CGSize(width:0,height:-points*0.04),blur:points*0.28,color:CGColor(red:0,green:0,blue:0,alpha:0.85))}
        CTFrameDraw(CTFramesetterCreateFrame(setter,CFRange(),CGPath(rect:text,transform:nil),nil),c)
        return c.makeImage().map{CIImage(cgImage:$0,options:[.colorSpace:NSNull()]).transformed(by:CGAffineTransform(translationX:box.minX,y:box.minY))}
    }
    static func fade(_ i:CIImage,_ k:Double)->CIImage {k>=0.999 ? i:i.applyingFilter("CIColorMatrix",parameters:["inputAVector":CIVector(x:0,y:0,z:0,w:max(0,k))])}
}
struct ShownTitle {
    let from:Double,to:Double,title:Title
    var clear = 0.0
    func strength(_ t:Double)->Double {
        let f = min(0.25,(to-from)/3),out = title.soft ? (to-t)/f:1
        let enter:Double = switch title.move {
        case .type,.words,.side:1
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
            let n = Int(now/min(0.28,span*0.6/Double(max(1,ends.count))));return n<ends.count-1 ? s.distance(from:s.startIndex,to:ends[n])+1:nil
        default:return nil
        }
    }
    // The finished picture on its way to its place.
    func moved(_ i:CIImage,_ t:Double,_ frame:CGSize)->CIImage {
        guard let move = title.move,move != .type,move != .words else {return i}
        let long = min(move == .stamp ? 0.22:0.45,(to-from)/3),k = min(1,max(0,(t-from+1.0/60)/long));guard k<1 else {return i}
        let left = pow(1-k,3),e = i.extent
        func grown(_ s:Double)->CIImage {i.transformed(by:CGAffineTransform(translationX:e.midX,y:e.midY).scaledBy(x:s,y:s).translatedBy(x:-e.midX,y:-e.midY))}
        switch move {
        case .rise:return i.transformed(by:CGAffineTransform(translationX:0,y:-frame.height*0.09*left))
        case .side:return i.transformed(by:CGAffineTransform(translationX:-e.maxX*left,y:0))
        // Slightly too large for a moment, then back.
        case .pop:return grown(0.3+0.7*(1-2.7*left+1.7*(1-k)*(1-k)))
        case .stamp:return grown(1+1.3*(1-k*k))
        case .type,.words:return i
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
        if let c = clips.first(where:{$0.id==titles[i].pin.clip}),titles[i].pin.src<c.start-0.0005 {titles[i].length = max(0.2,s.to-s.from)}
        titles[i].pin = p
    }
    mutating func trimTitle(_ id:UUID,_ edge:TitleEdge,to t:Double) {
        guard let i = titles.firstIndex(where:{$0.id==id}),let s = shown(titles[i]) else {return}
        if edge == .start,let p = pin(max(0,min(t,s.to-0.2))),let from = moment(p) {titles[i].pin = p;titles[i].length = max(0.2,s.to-from)}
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
