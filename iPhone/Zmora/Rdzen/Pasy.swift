import Foundation
import CoreImage

// Black cinema bars that slide in from above and below. The size of the film stays, the bars only cover it.
struct Bars:Identifiable,Codable,Equatable {
    var id = UUID()
    var pin:Pin             // where they begin to move in
    var length = 4.0        // together with moving in and out
    var height:Double?      // part of the picture's height for ONE bar, nothing means cinema
    var slideIn = 0.7,slideOut = 0.7
    static let heights = 0.03...0.3,slides = 0.0...3.0,shortest = 0.3,most = 500
    var valid:Bool {pin.src.isFinite && (Bars.shortest...3600).contains(length) && (height.map(Bars.heights.contains) ?? true) && Bars.slides.contains(slideIn) && Bars.slides.contains(slideOut)}
    // 2.39:1 inside a wide film. Upright films have no such shape, so a tenth looks right.
    static func cinema(_ f:Format)->Double {f == .wide ? (1-(16.0/9)/2.39)/2:0.1}
    func share(_ f:Format)->Double {height ?? Bars.cinema(f)}
}
struct ShownBars {
    let from:Double,to:Double,share:Double,slideIn:Double,slideOut:Double
    init(_ b:Bars,_ s:(from:Double,to:Double),_ f:Format) {
        from = s.from;to = s.to;share = b.share(f)
        let both = b.slideIn+b.slideOut,k = both>s.to-s.from ? (s.to-s.from)/both:1
        slideIn = b.slideIn*k;slideOut = b.slideOut*k
    }
    var shut:(from:Double,to:Double) {(from+slideIn,max(from+slideIn,to-slideOut))}
    // How far they are in, from 0 to 1.
    func reach(_ t:Double)->Double {
        guard t>=from-0.0005,t<to-0.0005 else {return 0}
        let x = min(slideIn>0 ? (t-from)/slideIn:1,slideOut>0 ? (to-t)/slideOut:1)
        return x>0.9995 ? 1:max(0,x)*max(0,x)*(3-2*max(0,x))
    }
}
extension Project {
    func shown(_ b:Bars)->(from:Double,to:Double)? {shown(b.pin,b.length)}
    func veil(_ b:Bars)->ShownBars? {shown(b).map{ShownBars(b,$0,format)}}
    var barNumbers:[UUID:String] {Dictionary(uniqueKeysWithValues:bars.enumerated().map{($1.id,"B\($0+1)")})}
    // Free place around a moment, between the neighbours.
    private func room(_ t:Double,except id:UUID?)->(low:Double,high:Double) {
        var low = 0.0,high = length
        for b in bars where b.id != id {if let s = shown(b) {if (s.from+s.to)/2<=t {low = max(low,s.to)} else {high = min(high,s.from)}}}
        return (low,high)
    }
    var barsMeet:Bool {
        let all = bars.compactMap{shown($0)}.sorted{$0.from<$1.from}
        return zip(all,all.dropFirst()).contains{$0.to>$1.from+0.002}
    }
    @discardableResult mutating func addBars(at t:Double,length long:Double = 4)throws->UUID {
        let at = max(0,min(t,length-Bars.shortest))
        guard !bars.contains(where:{shown($0).map{at>=$0.from-0.001 && at<$0.to-0.001} ?? false}) else {throw Failure.message(tr("W tym miejscu są już pasy."))}
        let next = bars.compactMap{shown($0)?.from}.filter{$0>at}.min() ?? length,end = min(at+long,next)
        guard length>=Bars.shortest,end-at>=Bars.shortest-0.0005,bars.count<Bars.most,let p = pin(at) else {throw Failure.message(tr("Jest za mało miejsca na pasy."))}
        let b = Bars(pin:p,length:max(Bars.shortest,end-at));bars.append(b);return b.id
    }
    // Fully closed exactly from one moment to another. Moving in and out gets shorter when there is no room.
    @discardableResult mutating func addBars(over a:Double,_ b:Double,within limit:Range<Double>? = nil,like old:Bars? = nil)throws->UUID {
        let id = old?.id
        guard !bars.contains(where:{x in x.id != id && (shown(x).map{$0.from<b-0.002 && $0.to>a+0.002} ?? false)}) else {throw Failure.message(tr("Nad tą przebitką są już pasy."))}
        let (l,h) = room((a+b)/2,except:id),low = max(l,limit?.lowerBound ?? 0),high = min(h,limit?.upperBound ?? length)
        var n = old ?? Bars(pin:Pin(clip:UUID(),src:0))
        n.slideIn = max(0,min(n.slideIn,a-low));n.slideOut = max(0,min(n.slideOut,high-b))
        if n.slideIn<0.02 {n.slideIn = 0};if n.slideOut<0.02 {n.slideOut = 0}
        let from = a-n.slideIn;n.length = b+n.slideOut-from
        guard n.length>=Bars.shortest,bars.count<Bars.most,let p = pin(from) else {throw Failure.message(tr("Ta przebitka jest za krótka na pasy."))}
        n.pin = p;if let i = bars.firstIndex(where:{$0.id==id}) {bars[i] = n} else {bars.append(n)}
        return n.id
    }
    mutating func moveBars(_ id:UUID,to t:Double) {
        guard let i = bars.firstIndex(where:{$0.id==id}),let s = shown(bars[i]) else {return}
        let long = s.to-s.from,(low,high) = room((s.from+s.to)/2,except:id)
        guard high-low>=long-0.001,let p = pin(max(low,min(t,high-long))) else {return}
        bars[i].pin = p;bars[i].length = max(Bars.shortest,long)
    }
    mutating func trimBars(_ id:UUID,_ edge:TitleEdge,to t:Double) {
        guard let i = bars.firstIndex(where:{$0.id==id}),let s = shown(bars[i]) else {return}
        let (low,high) = room((s.from+s.to)/2,except:id),start = edge == .start ? max(low,min(t,s.to-Bars.shortest)):s.from,end = edge == .end ? min(high,max(t,s.from+Bars.shortest)):s.to
        guard let p = pin(start),let from = moment(p) else {return}
        bars[i].pin = p;bars[i].length = min(3600,max(Bars.shortest,end-from))
    }
    var barred:Bool {!bars.isEmpty || past.contains{!$0.was.bars.isEmpty}}
}
extension GradeTable {
    // Pixels covered at each edge now. Whole when the bars stand still, with a fraction while they move.
    func cover(_ t:Double,_ height:Double)->Double {bars(t).map{($0.share*height).rounded()*$0.reach(t)}.max() ?? 0}
}
extension Renderer {
    static func bars(_ i:CIImage,_ h:Double,_ frame:CGRect)->CIImage {
        guard h>0.002 else {return i}
        let whole = h.rounded(.down),rest = h-whole;var out = i
        func band(_ y:Double,_ tall:Double,_ a:Double) {
            guard tall>0,a>0.002 else {return}
            for low in [y,frame.height-y-tall] {out = CIImage(color:CIColor(red:0,green:0,blue:0,alpha:a)).cropped(to:CGRect(x:frame.minX,y:frame.minY+low,width:frame.width,height:tall)).composited(over:out)}
        }
        band(0,whole,1);band(whole,1,rest)
        return out.cropped(to:frame)
    }
}
// The assistant's side.
struct BarsEdit {
    var label:String?,element:String?,over:String?
    var from:Double?,to:Double?,height:Double??,slideIn:Double?,slideOut:Double?
    static let keys = ["pasy","element","przebitka","od","do","wysokosc","wsuwanie","wysuwanie"]
    static func read(_ c:[String:Any]) throws->BarsEdit {
        func word(_ k:String) throws->String? {try c[k].map{guard let s = $0 as? String,!s.isEmpty else {throw Failure.message("Pole \(k) to oznaczenie, np. "+(k=="pasy" ? "B1.":k=="przebitka" ? "P1.":"2."))};return s}}
        var e = BarsEdit(label:try word("pasy"),element:try word("element"),over:try word("przebitka"))
        guard e.element==nil || e.over==nil else {throw Failure.message("Podaj element albo przebitka, nie oba pola.")}
        guard e.label != nil || e.element != nil || e.over != nil else {throw Failure.message("Nowe pasy potrzebują pola element albo przebitka. Istniejące wskaż polem pasy, np. B1.")}
        e.from = try c["od"].map{try Assistant.number($0,"od",0...360000)};e.to = try c["do"].map{try Assistant.number($0,"do",0...360000)}
        guard e.element != nil || (e.from==nil && e.to==nil) else {throw Failure.message("Pola od i do potrzebują pola element.")}
        if let v = c["wysokosc"] {e.height = .some(v as? String=="kinowe" ? nil:try Assistant.number(v,"wysokosc",Bars.heights))}
        e.slideIn = try c["wsuwanie"].map{try Assistant.number($0,"wsuwanie",Bars.slides)};e.slideOut = try c["wysuwanie"].map{try Assistant.number($0,"wysuwanie",Bars.slides)}
        return e
    }
    // Places are those before the whole proposal, like the ones of titles.
    func apply(_ n:inout Project,_ reach:Reach) throws->[String] {
        let p = reach.project,low = reach.range?.lowerBound ?? 0,high = reach.range?.upperBound ?? p.length
        func short(_ t:Double)->String {clock((t*1000).rounded()/1000+0.000001).replacingOccurrences(of:".000",with:"")}
        // Only new and removed bars differ from the open montage here, so its clips give the right times.
        var m = p;m.bars = n.bars;m.format = n.format
        var b = Bars(pin:Pin(clip:UUID(),src:0)),who = "Pasy"
        if let label {b = m.bars[try BarsEdit.find(label,reach,m)];who = "Pasy "+label.uppercased()}
        let before = b
        if let height {b.height = height};if let slideIn {b.slideIn = slideIn};if let slideOut {b.slideOut = slideOut}
        if let over {
            let i = try reach.item(over);guard i.kind != .dzwiek else {throw Failure.message("Element \(i.label) to dźwięk. Pole przebitka to np. P1.")}
            guard i.whole else {throw Failure.message("Element \(i.label) wystaje poza wybrany zakres.")}
            b.id = before.id;if label != nil {m.bars.removeAll{$0.id==b.id};m.bars.append(b)}
            try m.addBars(over:i.start,min(p.length,i.start+i.clip.length),within:low..<high,like:b)
            b = m.bars.first{$0.id==b.id}!
            who = label==nil ? (i.kind == .przebitka ? "Przebitka ":"Ujęcie ")+i.label+" • pasy kinowe":who+" • na element "+i.label
        } else if let element {
            let i = try reach.item(element);guard i.kind == .ujecie else {throw Failure.message("Pasy liczą się od ujęcia z głównej ścieżki. Podaj jego numer albo pole przebitka.")}
            let a = from ?? i.from,last = high-i.start,e = to ?? min(last,a+b.length)
            guard a>=i.from-0.0005,a<i.to-0.05,e-a>=Bars.shortest-0.0005,e<=last+0.0005 else {throw Failure.message(String(format:"Pasy w ujęciu %@ muszą leżeć między %.3f a %.3f s i trwać co najmniej 0,3 s.",i.label,i.from,last))}
            b.pin = Pin(clip:i.id,src:i.clip.source(at:max(0,a)));b.length = max(Bars.shortest,e-a)
            who = (label==nil ? "Ujęcie "+i.label+" • pasy kinowe ":who+" • ")+short(a)+"–"+short(e)
        }
        guard b.valid else {throw Failure.message("Nieprawidłowe pasy.")}
        if label != nil,b==before {return []}
        if let i = n.bars.firstIndex(where:{$0.id==b.id}) {n.bars[i] = b} else {n.bars.append(b)}
        m.bars = n.bars;guard !m.barsMeet else {throw Failure.message("Pasy nachodzą na inne pasy. Zmień czas albo usuń tamte typem usun_pasy.")}
        if b.height != before.height {who += ", wysokość "+(b.height.map(Blur.percent) ?? "kinowa")}
        if (slideIn != nil || slideOut != nil),over==nil {who += String(format:", wsuwanie %.1f s, wysuwanie %.1f s",b.slideIn,b.slideOut).replacingOccurrences(of:".",with:",")}
        return [who]
    }
    static func find(_ label:String,_ reach:Reach,_ m:Project) throws->Int {
        guard let k = reach.project.bars.indices.first(where:{"b\($0+1)"==label.lowercased()}),let s = reach.project.shown(reach.project.bars[k]),s.to>(reach.range?.lowerBound ?? 0),s.from<(reach.range?.upperBound ?? .infinity),
              let i = m.bars.firstIndex(where:{$0.id==reach.project.bars[k].id}) else {throw Failure.message("Nie ma pasów „"+String(label.prefix(12))+"” w wybranym zakresie.")}
        return i
    }
    static func told(_ r:Reach)->[[String:Any]] {
        r.project.bars.enumerated().compactMap{k,b in
            guard let s = r.project.veil(b),s.to>(r.range?.lowerBound ?? 0),s.from<(r.range?.upperBound ?? .infinity) else {return nil}
            return ["pasy":"B\(k+1)","od_s":Assistant.round(s.from),"do_s":Assistant.round(s.to),"zamkniete_od_s":Assistant.round(s.shut.from),"zamkniete_do_s":Assistant.round(s.shut.to),"wysokosc":Assistant.round(s.share),"kinowe":b.height==nil,"pod_ujeciem":r.project.numbers[b.pin.clip] ?? ""]
        }
    }
}
