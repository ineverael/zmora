import Foundation

// A point of colour inside a clip whose colour changes in time. It belongs to a moment of the recording, so cuts, trims and changes of speed leave it where it was seen.
// The first and the last point are the clip's own two ends. Between points colour goes evenly over the time of the finished film.
struct Shade:Codable,Hashable {var at:Double;var grade:Grade}
extension Clip {
    static let mostShades = 12
    // The least time between two points, in the finished film.
    static let shadeGap = 0.1
    // Only points inside the clip count.
    var middle:[Shade] {
        guard gradeEnd != nil,let shades else {return []}
        return shades.filter{$0.at>start+0.001 && $0.at<end-0.001}
    }
    // Every look of the clip with its place, as a part of the clip's time.
    var stops:[(part:Double,grade:Grade)] {
        guard let gradeEnd else {return [(0,grade)]}
        let l = max(0.001,length);return [(0,grade)]+middle.map{(min(1,max(0,moment(of:$0.at)/l)),$0.grade)}+[(1,gradeEnd)]
    }
    var grades:[Grade] {[grade]+(shades ?? []).map{$0.grade}+(gradeEnd.map{[$0]} ?? [])}
    // The same change in every look, so they still agree.
    mutating func eachGrade(_ f:(inout Grade)->Void) {
        f(&grade);if gradeEnd != nil {f(&gradeEnd!)}
        for i in (shades ?? []).indices {f(&shades![i].grade)}
    }
    var shadesValid:Bool {Clip.valid(shades,over:grade,end:gradeEnd)}
    static func valid(_ s:[Shade]?,over g:Grade,end:Grade?)->Bool {
        guard let s else {return true}
        return end != nil && !s.isEmpty && s.count<=mostShades && s.allSatisfy{$0.at.isFinite && abs($0.at)<720000 && $0.grade.valid && $0.grade.matches(g)} && zip(s,s.dropFirst()).allSatisfy{$0.at<$1.at}
    }
    // Looks by their number: 0 is the beginning, then the points, the last one is the end.
    func shade(_ k:Int)->Grade {let s = stops;return s[min(s.count-1,max(0,k))].grade}
    // One look changed. The others get what all of them must have in common.
    func toned(_ k:Int,_ g:Grade)->Tint {
        let s = stops,k = min(s.count-1,max(0,k)),was = s[k].grade,all = s.enumerated().map{$0.offset==k ? g:$0.element.grade.following(g,was:was)}
        return Tint(from:all[0],to:s.count>1 ? all[s.count-1]:nil,mid:zip(middle,all.dropFirst()).map{Shade(at:$0.at,grade:$1)})
    }
    // t: seconds from the beginning of the clip. The new point changes nothing in the picture. Says its number.
    mutating func addShade(_ t:Double) throws->Int {
        let near = stops.map{$0.part*length}
        guard t>0,t<length,near.allSatisfy({abs($0-t)>=Clip.shadeGap-0.0005}) || gradeEnd==nil && t>=Clip.shadeGap && length-t>=Clip.shadeGap else {throw Failure.message(tr("Punkt musi leżeć co najmniej 0,1 s od innego punktu i od brzegu ujęcia."))}
        guard middle.count<Clip.mostShades else {throw Failure.message(tr("Ujęcie może mieć najwyżej \(Clip.mostShades) punktów koloru w środku."))}
        let new = Shade(at:source(at:t),grade:look(at:t))
        if gradeEnd==nil {gradeEnd = grade}
        let all = (middle+[new]).sorted{$0.at<$1.at};shades = all
        return all.firstIndex(of:new)!+1
    }
    // Between its neighbours only, so the order stays.
    mutating func moveShade(_ k:Int,to t:Double) {
        var all = middle;guard all.indices.contains(k-1) else {return}
        let s = stops,low = s[k-1].part*length+Clip.shadeGap,high = s[k+1].part*length-Clip.shadeGap
        guard low<=high else {return}
        all[k-1].at = source(at:min(high,max(low,t)));shades = all
    }
    mutating func dropShade(_ k:Int) {
        var all = middle;guard all.indices.contains(k-1) else {return}
        all.remove(at:k-1);shades = all.isEmpty ? nil:all
    }
    // The colour of this clip for another one: every point falls in the same part of its time.
    func tint(for c:Clip)->Tint {
        guard c.path != path || c.start != start || c.end != end || c.speed != speed || c.speedEnd != speedEnd || c.knots != knots else {return tint}
        var t = tint;let s = stops
        t.mid = middle.indices.map{Shade(at:c.source(at:s[$0+1].part*c.length),grade:middle[$0].grade)};return t
    }
}
extension Array {var nonempty:[Element]? {isEmpty ? nil:self}}
extension Tint {
    // The same change in every look.
    func each(_ f:(Grade)->Grade)->Tint {Tint(from:f(from),to:to.map(f),mid:mid.map{Shade(at:$0.at,grade:f($0.grade))})}
    var looks:[Grade] {[from]+mid.map{$0.grade}+(to.map{[$0]} ?? [])}
    var valid:Bool {from.valid && (to.map{$0.valid && $0.matches(from)} ?? true) && Clip.valid(mid.isEmpty ? nil:mid,over:from,end:to)}
}
extension Project {
    // Written with something that versions before 2.6 do not know: haze, points of colour in time, evened brightness.
    var scenic:Bool {
        func on(_ c:Clip)->Bool {
            c.shades != nil || c.even || c.grades.contains{$0.hazy} || c.worn?.style.grade.hazy==true || c.looks.contains{$0.mid != nil || $0.from.hazy || $0.to?.hazy==true || $0.worn?.style.grade.hazy==true}
        }
        func on(_ p:Project)->Bool {(p.clips+p.library+p.layers.map{$0.clip}).contains(where:on)}
        return on(self) || past.contains{on($0.was)}
    }
}
