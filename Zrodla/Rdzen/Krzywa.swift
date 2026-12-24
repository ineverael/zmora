import Foundation

// A point of a speed curve: a moment of the recording and the speed there. Between points the speed changes evenly over time.
struct Knot:Codable,Hashable {var at:Double;var speed:Double}
extension Clip {
    static let mostKnots = 12
    // Only points inside the clip count. Trimming may leave some outside, and pulling the edge back brings them to life.
    var inner:[Knot] {knots.isEmpty ? []:knots.filter{$0.at>start+0.001 && $0.at<end-0.001}}
    struct Stretch {let time:Double,length:Double,src:Double,span:Double,from:Double,to:Double
        func source(_ t:Double)->Double {src+from*t+(to-from)*t*t/(2*length)}
        func moment(_ d:Double)->Double {let k = (to-from)/(2*length);return abs(to-from)<1e-9 ? d/from:2*d/(from+max(0,from*from+4*k*d).squareRoot())}
    }
    var stretches:[Stretch] {
        let all = [Knot(at:start,speed:speed)]+inner+[Knot(at:end,speed:speedEnd)]
        var out:[Stretch] = [],t = 0.0
        for (a,b) in zip(all,all.dropFirst()) {
            let d = b.at-a.at,l = 2*d/(a.speed+b.speed);out.append(Stretch(time:t,length:l,src:a.at,span:d,from:a.speed,to:b.speed));t += l
        }
        return out
    }
    var curved:Bool {!knots.isEmpty && !inner.isEmpty}
    var slowest:Double {curved ? min(speed,speedEnd,inner.map{$0.speed}.min()!):min(speed,speedEnd)}
    var fastest:Double {curved ? max(speed,speedEnd,inner.map{$0.speed}.max()!):max(speed,speedEnd)}
    // How fast the speed itself changes at most, for drawing it in pieces.
    var steepest:Double {curved ? stretches.map{abs($0.to-$0.from)/max(0.001,$0.length)}.max()!:abs(speedEnd-speed)/max(0.001,length)}
    func curvedSource(_ t:Double)->Double {
        let s = stretches
        if t<=0 {return start+speed*t}
        guard let x = s.last(where:{$0.time<=t}) else {return start}
        let past = t-x.time-x.length
        return past>0 && x.time==s.last!.time ? end+past*speedEnd:x.source(min(x.length,t-x.time))
    }
    func curvedRate(_ t:Double)->Double {
        guard t>0,let x = stretches.last(where:{$0.time<=t}) else {return speed}
        return x.from+(x.to-x.from)*min(1,(t-x.time)/x.length)
    }
    func curvedMoment(_ source:Double)->Double {
        if source<=start {return (source-start)/speed}
        if source>=end {return length+(source-end)/speedEnd}
        let x = stretches.last{$0.src<=source}!;return x.time+x.moment(source-x.src)
    }
    var knotsValid:Bool {knots.count<=Clip.mostKnots && knots.allSatisfy{$0.at.isFinite && abs($0.at)<720000 && (0.05...20).contains($0.speed)} && zip(knots,knots.dropFirst()).allSatisfy{$0.at<$1.at}}
}
// A whole curve: places are parts of the recorded fragment.
struct Pace:Equatable {
    struct Point:Equatable {var at:Double;var speed:Double}
    var points:[Point]
    // From 0 to 1, growing, with speeds the program can show.
    var valid:Bool {
        points.count>=2 && points.count<=Clip.mostKnots+2 && points.first!.at==0 && points.last!.at==1 && points.allSatisfy{(0.1...8).contains($0.speed)}
            && zip(points,points.dropFirst()).allSatisfy{$1.at-$0.at>=0.01}
    }
    init(_ p:[(Double,Double)]) {points = p.map{Point(at:$0.0,speed:$0.1)}}
    init(_ c:Clip) {points = [Point(at:0,speed:c.speed)]+c.inner.map{Point(at:($0.at-c.start)/c.span,speed:$0.speed)}+[Point(at:1,speed:c.speedEnd)]}
    static let ready:[(word:String,title:String,pace:Pace)] = [
        ("bohater","Szybko, wolno, szybko",Pace([(0,2.5),(0.38,2.5),(0.46,0.5),(0.58,0.5),(0.66,2.5),(1,2.5)])),
        ("skok","Wolno, szybko, wolno",Pace([(0,0.6),(0.2,0.6),(0.4,4),(0.7,4),(0.88,0.6),(1,0.6)])),
        ("rozbieg","Rozpędza się",Pace([(0,0.6),(0.3,0.8),(1,4)])),
        ("hamowanie","Zwalnia",Pace([(0,4),(0.7,0.8),(1,0.6)])),
        ("fala","Fala",Pace([(0,1),(0.25,2.5),(0.5,0.6),(0.75,2.5),(1,1)]))]
    static func word(_ c:Clip)->String? {let p = Pace(c).points;return ready.first{r in r.pace.points.count==p.count && zip(r.pace.points,p).allSatisfy{abs($0.at-$1.at)<0.01 && abs($0.speed-$1.speed)<0.01}}?.word}
}
extension Clip {
    mutating func setPace(_ p:Pace) {
        speed = p.points.first!.speed;speedEnd = p.points.last!.speed
        knots = p.points.dropFirst().dropLast().map{Knot(at:start+$0.at*span,speed:$0.speed)}
    }
    mutating func steadyPace(_ a:Double,_ b:Double) {speed = a;speedEnd = b;knots = []}
}
