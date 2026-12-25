import Foundation

// Cuts laid on the beats without any assistant: it only leaves out parts of clips, and the user decides.
enum CutPace:String,CaseIterable {
    case ends      // clips stay whole, only their ends move to a beat
    case calm,even,quick
}
extension Project {
    // Beats of the whole film with their strength: tapped, heard or steady ones first, else the ones measured in music.
    func pulse(_ found:[String:Beats.Found] = [:])->[Mark] {
        var all = rhythm
        if all.isEmpty {
            all = layers.filter{sort($0) == .muzyka && !$0.off}.flatMap{(l:Layer)->[Mark] in
                guard let f = found[l.clip.path],let (at,c) = visible(l) else {return []}
                return Project.marks(c,f).map{Mark(t:at+$0.t,strong:$0.strong)}
            }.sorted{$0.t<$1.t}
        }
        all = all.reduce(into:[]){out,m in
            if let l = out.last,m.t-l.t<0.09 {if m.strong,!l.strong {out[out.count-1] = Mark(t:l.t,strong:true)}} else {out.append(m)}
        }
        // Somebody who taps every beat the same still means bars of four.
        if all.filter({$0.strong}).count*12<all.count {all = all.enumerated().map{Mark(t:$0.element.t,strong:$0.offset%4==0)}}
        return all
    }
    // Many short clips are a montage already. A few long ones wait for cuts.
    func cutPace(_ pulse:[Mark])->CutPace {
        let bars = pulse.filter{$0.strong}.map{$0.t},gaps = zip(bars,bars.dropFirst()).map{$1-$0}.sorted(),all = clips.map{$0.length}.sorted()
        guard let bar = gaps.isEmpty ? nil:gaps[gaps.count/2],clips.count>2 else {return .even}
        return all[all.count/2]<=bar*3 ? .ends:.even
    }
    // Parts to leave out, clip by clip, so that every cut falls on a beat. Each clip opens and closes with its own opening and end.
    func cuts(_ pulse:[Mark],_ pace:CutPace)->[(clip:Int,from:Double,to:Double)] {
        let gaps = zip(pulse,pulse.dropFirst()).map{$1.t-$0.t}.sorted()
        guard !gaps.isEmpty else {return []}
        let step = gaps[gaps.count/2],strong = pulse.filter{$0.strong}
        // Where a picture that begins at t gives way to the next one.
        func next(_ t:Double)->Double? {
            switch pace {
            case .ends:return nil
            case .quick:return pulse.first{$0.t-t>=max(0.4,step*1.5)}?.t
            case .even:return strong.first{$0.t-t>=max(0.6,step*2.5)}?.t
            case .calm:return strong.first{$0.t-t>=max(1.2,step*5.5)}?.t
            }
        }
        var out:[(clip:Int,from:Double,to:Double)] = [],now = 0.0
        for (i,c) in clips.enumerated() {
            let long = c.length,at = offset(i),least = max(0.4,step*0.9)
            var gone:[(Double,Double)] = []
            // Pictures on beats, as long as about six tenths of the clip lasts.
            var ends = [now]
            while ends.count<400,let n = next(ends.last!),n-now<=long*0.6 || ends.count==1,n-now<=long {ends.append(n)}
            let some = ends.count-1,kept = ends.last!-now
            if some>1 {
                let skip = (long-kept)/Double(some-1);var p = 0.0
                for k in 0..<some {
                    let e = p+ends[k+1]-ends[k]
                    if k<some-1 {gone.append((e,e+skip))}
                    p = e+skip
                }
            } else {
                // One picture: up to the last strong beat, unless too much would be lost.
                let fit = pulse.filter{$0.t-now>=least && $0.t-now<=long+0.0005}
                let bar = fit.last{$0.strong}.map{$0.t-now},any = fit.last.map{$0.t-now}
                if let e = bar.flatMap({$0>=long*(pace == .ends ? 0.8:0.6) ? $0:nil}) ?? any,long-e>=0.05 {gone.append((e,long))}
            }
            // An overlay lies over its picture, so nothing goes from under it.
            let held = layers.contains{l in l.kind == .video && (visible(l).map{v in gone.contains{v.0<at+$0.1-0.001 && v.0+v.1.length>at+$0.0+0.001}} ?? false)}
            if held {gone = []}
            out += gone.map{(clip:i,from:$0.0,to:$0.1)}
            now += long-gone.reduce(0){$0+$1.1-$1.0}
        }
        return out
    }
}
extension Proposal {
    static func rhythm(_ p:Project,_ pulse:[Project.Mark],_ pace:CutPace) throws->Proposal {
        guard !p.clips.isEmpty else {throw Failure.message(tr("Najpierw dodaj ujęcia na oś."))}
        guard pulse.count>3 else {throw Failure.message(tr("Nie ma rytmu. Posłuchaj muzyki, wystukaj rytm albo włącz metronom."))}
        let all = p.cuts(pulse,pace),names = p.numbers
        guard !all.isEmpty else {throw Failure.message(tr("Cięcia już leżą na uderzeniach albo ujęcia są za krótkie."))}
        guard all.count<=200 else {throw Failure.message(tr("Wyszłoby ponad 200 cięć. Wybierz spokojniejsze tempo."))}
        return try Proposal(title:tr("Cięcia do rytmu"),reason:pace == .ends ? tr("Końce ujęć przesuwają się na uderzenia muzyki. Reszta zostaje."):tr("Długie ujęcia skracają się w środku, a każde cięcie wypada na uderzeniu muzyki."),
                            changes:all.map{.remove(names[p.clips[$0.clip].id] ?? "",$0.from,$0.to)},reach:Reach(p,nil))
    }
}
