import Foundation

// Makes a song as long as the film. Bars are taken out or played again only where the music before and after sounds alike,
// and always on a beat. Its beginning and ending stay as recorded.
enum Refit {
    struct Plan:Equatable {
        var pieces:[(from:Double,to:Double)]    // seconds of the recording, in the order they play
        var rough:Double                        // how different the joints are, 0 the same, 1 like two random places
        var length:Double {pieces.reduce(0){$0+$1.to-$1.from}}
        static func ==(a:Plan,b:Plan)->Bool {a.pieces.count==b.pieces.count && zip(a.pieces,b.pieces).allSatisfy{$0==$1}}
    }
    static let keep = 8         // beats at the start and at the end that always stay
    static let blend = 0.03     // two pieces meet in this time, just before the beat
    // from and to: the part of the recording to work with. long: how long it should play.
    static func plan(_ c:Beats.Curves,_ f:Beats.Found,from:Double,to:Double,long:Double) throws->Plan {
        if abs(to-from-long)<0.05 {return Plan(pieces:[(from,to)],rough:0)}
        guard f.reason==nil else {throw Failure.message(tr("W tym utworze nie słychać równego rytmu, więc nie da się go równo skrócić ani wydłużyć: ")+trName(f.reason!)+".")}
        let b = f.beats.filter{$0>=from-0.01 && $0<=to-0.05},n = b.count
        guard n>=keep*2+8 else {throw Failure.message(tr("Ten utwór jest za krótki, żeby go dopasować."))}
        let head = b[0]-from,tail = to-b[n-1],mean = (b[n-1]-b[0])/Double(n-1)
        guard long>=head+tail+Double(keep*2)*mean else {throw Failure.message(tr("Film jest za krótki na ten utwór. Potrzeba co najmniej ")+String(Int((head+tail+Double(keep*2)*mean).rounded(.up)))+" s.")}
        // Every beat described by its sound in two halves: eight bands, how much begins, and the bass.
        func mark(_ t:Double)->Int {max(0,min(c.level.count,Int((((t-Beats.lead-c.origin)*Beats.hz+Double(Beats.pad)-Double(Beats.window)/2)/Double(Beats.hop)).rounded())))}
        let deep = Beats.coarse+2
        var x = [[Float]](repeating:[Float](repeating:0,count:deep*2),count:n)
        for i in 0..<n {
            let p = mark(b[i]),q = mark(i+1<n ? b[i+1]:b[i]+mean),m = (p+q)/2
            for (h,r) in [(0,p..<max(p,m)),(1,max(p,m)..<max(p,q))] where !r.isEmpty {
                let k = Float(r.count)
                for w in 0..<Beats.coarse {x[i][h*deep+w] = max(-60,c.bands[w][r].reduce(0,+)/k)}
                x[i][h*deep+Beats.coarse] = c.onset[r].reduce(0,+)/k*4;x[i][h*deep+Beats.coarse+1] = c.low[r].reduce(0,+)/k*4
            }
        }
        for d in 0..<deep*2 {
            let v = x.map{$0[d]},a = v.reduce(0,+)/Float(n),s = max(d%deep<Beats.coarse ? 1.5:0.05,(v.reduce(0){$0+($1-a)*($1-a)}/Float(n)).squareRoot())
            for i in 0..<n {x[i][d] = (x[i][d]-a)/s}
        }
        func far(_ i:Int,_ j:Int)->Float {var s:Float = 0;for d in 0..<deep*2 {let v = x[i][d]-x[j][d];s += v*v};return (s/Float(deep*2)).squareRoot()}
        // What is typical between two random beats gives the scale.
        var seed:UInt64 = 7,sum:Float = 0
        func dice(_ m:Int)->Int {seed = seed&*6364136223846793005&+1442695040888963407;return Int((seed>>33)%UInt64(m))}
        for _ in 0..<400 {sum += far(dice(n),dice(n))}
        let usual = max(0.05,sum/400)
        // Playing goes up to beat i, then from beat j. The bars before the cut and after it must fit each other.
        struct Hop {let to:Int;let cost:Float}
        var hops = [[Hop]](repeating:[],count:n)
        for i in keep..<max(keep,n-3) {
            var all:[Hop] = []
            for j in keep..<max(keep,n-keep) where abs(j-i)>=4 {
                var s:Float = 0,w:Float = 0
                for k in -4..<4 where i+k>=0 && j+k>=0 && i+k<n && j+k<n {let g:Float = k == -1 || k==0 ? 2:1;s += far(i+k,j+k)*g;w += g}
                // The same place in a bar of four, otherwise the listener stumbles.
                all.append(Hop(to:j,cost:s/w/usual+((j-i)%4==0 ? 0:1.2)))
            }
            // Some that break the bar too, for a length that whole bars cannot give.
            let best = all.sorted{$0.cost<$1.cost};hops[i] = Array(best.filter{($0.to-i)%4==0}.prefix(12))+Array(best.filter{($0.to-i)%4 != 0}.prefix(5))
        }
        // The cheapest way from the first to the last beat in a given number of steps. After a hop four beats play straight.
        let wish = max(1,Int(((long-head-tail)/mean).rounded())),most = wish+2
        guard most<=6000,most*n<=6_000_000 else {throw Failure.message(tr("Ten film jest za długi, żeby dopasować do niego jeden utwór."))}
        let price:Float = 0.35
        var cost = [Float](repeating:.infinity,count:(most+1)*n),back = [Int32](repeating:-1,count:(most+1)*n)
        cost[0] = 0
        for t in 0..<most {for i in 0..<n {
            let v = cost[t*n+i];guard v<Float.infinity else {continue}
            if i+1<n,v<cost[(t+1)*n+i+1] {cost[(t+1)*n+i+1] = v;back[(t+1)*n+i+1] = Int32(i)}
            guard t+4<=most else {continue}
            for h in hops[i] where h.to+4<n {
                let w = v+h.cost+price,k = (t+4)*n+h.to+4
                if w<cost[k] {cost[k] = w;back[k] = Int32(-2-(i*n+h.to))}
            }
        }}
        var best:(Plan,Double)?
        for t in max(1,wish-2)...most where cost[t*n+n-1]<Float.infinity {
            var k = t,i = n-1,joins:[(Int,Int)] = []
            while k>0 {
                let v = Int(back[k*n+i])
                if v>=0 {k -= 1;i = v} else {let e = -2-v;joins.append((e/n,e%n));i = e/n;k -= 4}
            }
            var at = from,p:[(from:Double,to:Double)] = []
            for (x,y) in joins.reversed() {p.append((at,b[x]));at = b[y]}
            p.append((at,to))
            let plan = Plan(pieces:p,rough:joins.isEmpty ? 0:Double(cost[t*n+n-1]/Float(joins.count)-price)),off = abs(plan.length-long)
            // Half a beat is not heard at the end. Beyond that the right length matters most.
            let worth = Double(cost[t*n+n-1])+max(0,off/mean-0.5)+0.2*off/mean
            if best.map({worth<$0.1}) ?? true {best = (plan,worth)}
        }
        guard let best else {throw Failure.message(tr("Nie znaleziono w tym utworze miejsc, które do siebie pasują."))}
        return best.0
    }
    // Reads the song and finds the plan. The reading stays in memory, so another length is found at once.
    static func plan(_ path:String,from:Double,to:Double,long:Double) async throws->Plan {
        let c = try await Rhythm.shared.curves(path)
        return try await Task.detached(priority:.userInitiated){try plan(c,Beats.find(c,from:from,to:to),from:from,to:to,long:long)}.value
    }
}
extension Project {
    // All parts of one song that were made from it by an earlier fitting, in order.
    func tune(_ id:UUID)->[Layer] {
        guard let l = layers.first(where:{$0.id==id}),l.kind == .audio,l.anchor==nil else {return []}
        let all = layers.filter{$0.kind == .audio && $0.anchor==nil && $0.clip.path==l.clip.path}.sorted{$0.at<$1.at}
        guard let k = all.firstIndex(where:{$0.id==id}) else {return []}
        func meets(_ a:Layer,_ b:Layer)->Bool {abs(a.at+a.clip.length-b.at-Refit.blend)<0.02}
        var x = k,y = k
        while x>0,meets(all[x-1],all[x]) {x -= 1};while y+1<all.count,meets(all[y],all[y+1]) {y += 1}
        return Array(all[x...y])
    }
    // What a fitting starts from: the chosen beginning of the song, its real end, and how long it should play.
    func refitting(_ id:UUID,to end:Double? = nil) throws->(path:String,from:Double,to:Double,long:Double) {
        guard let first = tune(id).first else {throw Failure.message(tr("Wskaż muzykę na osi."))}
        guard first.clip.constant else {throw Failure.message(tr("Muzyka ma zmienną prędkość. Najpierw ustaw stałą."))}
        let stop = music.first{$0.path==first.clip.path}?.end ?? first.limit,long = (min(end ?? length,length)-first.at)*first.clip.speed
        guard long>=4 else {throw Failure.message(tr("Muzyka zaczyna się za blisko końca filmu."))}
        return (first.clip.path,first.clip.start,max(stop,first.clip.end),long)
    }
    // Puts the pieces on the timeline. Volume, quietening under speech and other settings stay.
    @discardableResult mutating func refit(_ id:UUID,_ plan:Refit.Plan) throws->UUID {
        let old = tune(id);guard let first = old.first,let last = old.last,!plan.pieces.isEmpty else {throw Failure.message(tr("Wskaż muzykę na osi."))}
        let gone = Set(old.map{$0.id}),place = layers.firstIndex{gone.contains($0.id)}!,v = first.clip.speed,x = Refit.blend*v
        var new:[Layer] = [],at = first.at
        for (k,p) in plan.pieces.enumerated() {
            var l = first;if k>0 {l.id = UUID();l.clip.id = UUID()}
            l.clip.start = k==0 ? p.from:max(0,p.from-x);l.clip.end = p.to
            let lead = (p.from-l.clip.start)/v
            l.at = at-lead;l.clip.fadeIn = k==0 ? first.clip.fadeIn:lead;l.clip.fadeOut = k==plan.pieces.count-1 ? last.clip.fadeOut:min(Refit.blend,(p.to-p.from)/v/2)
            at += (p.to-p.from)/v;new.append(l)
        }
        // A song that ends a moment after the film would break off, so it goes quiet with it.
        if at>length+0.02,let l = new.last {new[new.count-1].clip = l.clip.part(0,max(0.1,length-l.at));new[new.count-1].clip.fadeOut = max(last.clip.fadeOut,min(0.8,at-length+0.2))}
        layers.removeAll{gone.contains($0.id)}
        layers.insert(contentsOf:new,at:min(place,layers.count))
        try validate();return first.id
    }
}
