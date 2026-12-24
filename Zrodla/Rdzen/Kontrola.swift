import Foundation
import AVFoundation

// Looks for mistakes in a montage before it is written. It only tells, it never changes anything or stops the export.
struct Flaw:Identifiable,Equatable {
    enum Kind:String {case missing,black,cut,rough,loud,small,covered}
    let kind:Kind
    let text:String
    var at:Double?              // where to look on the timeline
    var id:String {kind.rawValue+text}
}
// What takes time to find out. It does not depend on the settings of the file.
struct Checkup {
    var black:[(from:Double,to:Double)] = []
    var sound:Loud?
    var cuts:[Double] = []                      // ends of music that stops in the middle of a bar
    var rough:[(clip:UUID,at:Double)] = []      // recordings that were too loud for their microphone
    static let apart = 0.5                      // seconds between looked at frames, besides cuts
    static let most = 240
    static let enlarged = 1.6

    // Moments worth a look: regular ones, and both sides of every cut, where single black frames hide.
    static func moments(_ p:Project)->[Double] {
        let long = p.length,frame = 1/Double(p.fps);guard long>frame else {return []}
        // The finished film has only whole frames, so these are the ones to look at.
        func next(_ t:Double)->Double {(t/frame-0.001).rounded(.up)*frame}
        var all = [0,next(long)-frame],t = 0.0
        func edge(_ t:Double) {all += [next(t)-frame,next(t)]}
        for c in p.clips.dropLast() {t += c.length;edge(t)}
        for l in p.layers where l.kind == .video {if let (a,c) = p.visible(l) {edge(a);edge(a+c.length)}}
        let step = max(apart,long/Double(max(40,most-all.count)))
        all += stride(from:step,to:long-frame,by:step).map(next)
        var out:[Double] = []
        for t in all.sorted() where t>=0 && t<long-0.001 {if t-(out.last ?? -1)>frame/2 {out.append(t)}}
        return out
    }
    // Black on purpose: a transition through black.
    static func meant(_ t:Double,_ p:Project)->Bool {
        p.clips.indices.contains{i in p.joint(i).map{$0.kind == .black && abs(t-p.offset(i))<=$0.length/2+0.02} ?? false}
    }
    static func dark(_ i:CGImage)->Bool {
        let w = min(64,i.width),h = min(64,i.height);var p = [UInt8](repeating:0,count:w*h*4)
        guard let c = CGContext(data:&p,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:i.colorSpace ?? CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else {return false}
        c.draw(i,in:CGRect(x:0,y:0,width:w,height:h))
        var lit = 0;for k in stride(from:0,to:p.count,by:4) where max(p[k],p[k+1],p[k+2])>14 {lit += 1}
        return Double(lit)<0.002*Double(w*h)
    }
    static func run(_ p:Project,_ m:Movie,media:MediaCache = .shared,progress:@escaping (Double)->Void = {_ in}) async throws->Checkup {
        let p = p.sounding
        var out = Checkup()
        out.sound = try await m.loudness{progress($0*0.3)}
        for l in p.layers where l.kind == .audio && !l.guide && !l.clip.muted && p.sort(l) == .muzyka && l.clip.fadeOut<0.05 {
            guard let (at,c) = p.visible(l),at+c.length<p.length-0.3,c.fadeOut<0.05,let f = try? await media.get(c.path),f.audioRange.end.seconds>c.end+0.1 else {continue}
            if try await loudest(c.path,c.end-0.1,c.end)*c.volume>0.1 {out.cuts.append(at+c.length)}
        }
        let heard = p.clips.indices.map{(p.offset($0),p.clips[$0])}+p.layers.filter{!$0.guide && ($0.kind == .video || p.sort($0) != .muzyka)}.compactMap{p.visible($0)}
        for (at,c) in heard where !c.muted && c.volume>0.01 {
            try Task.checkCancellation()
            guard let f = try? await media.get(c.path),f.audio != nil else {continue}
            let peaks = try await Waves.shared.peaks(c.path),a = max(0,Int(c.start*Double(Waves.rate))),z = min(peaks.count,Int(c.end*Double(Waves.rate)))
            guard a<z else {continue}
            let full = (a..<z).filter{peaks[$0]>=0.998}
            // One full peak means nothing. Three within a second are heard as a crackle.
            if let k = full.indices.dropLast(2).first(where:{full[$0+2]-full[$0]<Waves.rate}) {out.rough.append((c.id,at+c.moment(of:min(c.end,max(c.start,Double(full[k])/Double(Waves.rate))))))}
        }
        let g = AVAssetImageGenerator(asset:m.asset);g.videoComposition = m.video;g.maximumSize = CGSize(width:160,height:160)
        g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
        let all = moments(p);var last = false
        for (n,t) in all.enumerated() {
            try Task.checkCancellation()
            let black = try autoreleasepool{dark(try g.copyCGImage(at:time(t),actualTime:nil))} && !meant(t,p)
            if black {if last {out.black[out.black.count-1].to = t} else {out.black.append((t,t))}}
            last = black;progress(0.3+0.7*Double(n+1)/Double(all.count))
        }
        progress(1);return out
    }
    private static func loudest(_ path:String,_ a:Double,_ b:Double) async throws->Double {
        let p = try await Waves.shared.peaks(path),x = max(0,Int(a*Double(Waves.rate))),y = min(p.count,Int(b*Double(Waves.rate)))
        return x<y ? Double(p[x..<y].max() ?? 0):0
    }
    static func short(_ t:Double)->String {String(format:"%d:%04.1f",Int(t)/60,t-Double(Int(t)/60*60)).replacingOccurrences(of:".",with:comma)}
    func flaws(_ p:Project,even:Bool)->[Flaw] {
        var all:[Flaw] = []
        for b in black.prefix(5) {all.append(Flaw(kind:.black,text:b.to>b.from ? tr("Czarny obraz od \(Checkup.short(b.from)) do \(Checkup.short(b.to))."):tr("Czarna klatka w \(Checkup.short(b.from))."),at:b.from))}
        if black.count>5 {all.append(Flaw(kind:.black,text:tr("Czarny obraz jest jeszcze w \(black.count-5) miejscach."),at:black[5].from))}
        if let s = sound,s.tail>0.05 {all.append(Flaw(kind:.cut,text:tr("Dźwięk urywa się na końcu filmu. Pomoże „Zanikanie” w ostatnim ujęciu i w muzyce."),at:max(0,p.length-2)))}
        for t in cuts.prefix(3) {all.append(Flaw(kind:.cut,text:tr("Muzyka urywa się w \(Checkup.short(t)). Pomoże „Zanikanie” tego dźwięku."),at:max(0,t-2)))}
        for r in rough.prefix(4) {
            let name = p.clips.firstIndex{$0.id==r.clip}.map{tr("ujęciu \($0+1)")} ?? tr("dodanym nagraniu")
            all.append(Flaw(kind:.rough,text:tr("Dźwięk nagrany za głośno w \(name), od \(Checkup.short(r.at)). Trzasków z nagrania Zmora nie usunie."),at:r.at))
        }
        // With even loudness the peaks are lowered cleanly, so then nothing breaks.
        if !even,let t = sound?.over.first {all.append(Flaw(kind:.loud,text:tr("Dźwięki razem są za głośne i będą trzeszczeć od \(Checkup.short(t)). Włącz równą głośność albo coś ścisz."),at:t))}
        return all
    }
    // What is known at once. `size` is that of the finished picture.
    static func quick(_ p:Project,_ size:CGSize,media:MediaCache = .shared) async->[Flaw] {
        var all:[Flaw] = []
        for path in p.used.union(p.luts).sorted() where !FileManager.default.fileExists(atPath:path) {all.append(Flaw(kind:.missing,text:tr("Brakuje pliku ")+URL(fileURLWithPath:path).lastPathComponent+"."))}
        var big:[(name:String,k:Double,at:Double)] = []
        let more = Double(size.width/p.format.size.width)
        func measure(_ c:Clip,_ name:String,_ at:Double) async {
            guard let m = try? await media.get(c.path),m.video != nil,m.upright.width>0 else {return}
            let slot = p.slot(c.id),k = [c.framing(slot),c.framingEnd(slot)].compactMap{$0}.map{Double($0.place(m.upright,slot.size).width/m.upright.width)}.max() ?? 1
            if k*more>=enlarged {big.append((name,k*more,at))}
        }
        for (i,c) in p.clips.enumerated() {await measure(c,"\(i+1)",p.offset(i))}
        for l in p.layers where l.kind == .video && !l.off {if let (at,c) = p.visible(l) {await measure(c,tr("przebitka w \(short(at))"),at)}}
        if let first = big.first {
            let names = big.prefix(6).map{$0.name}.joined(separator:", ")+(big.count>6 ? tr(" i \(big.count-6) innych"):""),top = String(format:"%.1f",big.map{$0.k}.max()!).replacingOccurrences(of:".",with:comma)
            all.append(Flaw(kind:.small,text:tr("Obraz jest mocno powiększony, do \(top)×, i może być nieostry. Ujęcia: \(names)."),at:first.at))
        }
        if p.format == .tall {
            for t in p.titles {if let s = p.shown(t),covered(t) {all.append(Flaw(kind:.covered,text:tr("Przyciski Instagrama mogą zasłonić napis „")+String(t.text.replacingOccurrences(of:"\n",with:" ").prefix(24))+"”.",at:s.from))}}
        }
        return all
    }
    // Where Instagram draws over an upright film: the top, the description at the bottom, and the buttons on the right.
    static func covered(_ t:Title)->Bool {
        let f = Format.tall.size,r = TitleArt.layout(t,f).1
        let areas = [CGRect(x:0,y:f.height*0.87,width:f.width,height:f.height*0.13),CGRect(x:0,y:0,width:f.width,height:f.height*0.18),CGRect(x:f.width*0.87,y:0,width:f.width*0.13,height:f.height*0.45)]
        return areas.contains{let x = $0.intersection(r);return !x.isNull && x.width>2 && x.height>2}
    }
}
