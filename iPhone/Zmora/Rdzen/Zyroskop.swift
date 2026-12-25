import Foundation
import simd

// How the camera turned while it recorded, as the camera itself wrote it down. Every reader of a camera ends up here,
// so a new camera needs only a new reader. Directions follow the picture: x to the right, y down, z away from the camera.
struct Motion {
    // A fisheye lens in the way of OpenCV. Lengths are in pixels of the recorded picture.
    struct Lens:Equatable {
        var f:Double
        var k:SIMD4<Double>
        var width:Double
        var height:Double
        // How far from the middle a ray lands, for its angle from the axis, both without the focal length.
        func bend(_ a:Double)->Double {let q = a*a;return a*(1+q*(k.x+q*(k.y+q*(k.z+q*k.w))))}
        private func slope(_ a:Double)->Double {let q = a*a;return 1+q*(3*k.x+q*(5*k.y+q*(7*k.z+q*9*k.w)))}
        // The widest angle at which the lens still tells one ray from another.
        var limit:Double {
            var a = 0.0
            while a<1.55,slope(a+0.01)>0.05 {a += 0.01}
            return a
        }
        func angle(_ r:Double,_ limit:Double)->Double {
            let most = bend(limit);if r>=most {return limit+(r-most)}
            // Newton's steps, kept between two angles that surely lie on both sides.
            var low = 0.0,high = limit,a = min(r,limit)*0.8
            for _ in 0..<40 {
                let e = bend(a)-r;if e>0 {high = a} else {low = a}
                var n = a-e/slope(a);if !(n>low && n<high) {n = (low+high)/2}
                if abs(n-a)<1e-10 {return n};a = n
            }
            return a
        }
    }
    var lens:Lens
    var readout:Double          // seconds from the first to the last row of a picture
    var frames:[Double]         // when each picture is shown, in seconds of the recording
    var times:[Double]
    var turns:[simd_quatd]      // from the camera to the world, whose z points down
    var held = false            // the camera has steadied its picture already
    var valid:Bool {
        times.count>1 && times.count==turns.count && frames.count>1 && lens.f.isFinite && lens.f>50 && lens.width>0 && lens.height>0
            && (0..<0.2).contains(readout) && zip(times,times.dropFirst()).allSatisfy{$0<$1}
    }
    func turn(_ t:Double)->simd_quatd {
        if t<=times[0] {return turns[0]};if t>=times[times.count-1] {return turns[turns.count-1]}
        var low = 0,high = times.count-1
        while high-low>1 {let m = (low+high)/2;if times[m]<=t {low = m} else {high = m}}
        return Motion.mix(turns[low],turns[high],(t-times[low])/(times[high]-times[low]))
    }
    // Close turns: a straight line between them is as good as the arc.
    static func mix(_ a:simd_quatd,_ b:simd_quatd,_ k:Double)->simd_quatd {
        let v = simd_dot(a.vector,b.vector)<0 ? -b.vector:b.vector
        return simd_quatd(vector:simd_normalize(a.vector*(1-k)+v*k))
    }
    // Nothing when the file has no such data. An error when it has, but cannot be used.
    static func read(_ path:String,from:Double = -.infinity,to:Double = .infinity) throws->Motion? {
        try Dji.read(URL(fileURLWithPath:path),from,to)
    }
}
// The tables of an MP4 file, only as much as is needed to find one track.
struct Boxes {
    struct Track {var code:String;var scale:Double;var offsets:[UInt64];var sizes:[Int];var times:[Double];var last:Double}
    static let broken = Failure.message(tr("Dane z żyroskopu w tym pliku są uszkodzone."))
    let file:FileHandle,length:UInt64
    init(_ url:URL) throws {file = try FileHandle(forReadingFrom:url);length = try file.seekToEnd()}
    func bytes(_ at:UInt64,_ n:Int) throws->Data {
        guard n>=0,at<=length,UInt64(n)<=length-at else {throw Boxes.broken}
        if n==0 {return Data()}
        try file.seek(toOffset:at)
        guard let d = try file.read(upToCount:n),d.count==n else {throw Boxes.broken}
        return d
    }
    static func u32(_ d:Data,_ i:Int)->Int {guard i>=0,i+4<=d.count else {return 0};let s = d.startIndex+i;return Int(d[s])<<24|Int(d[s+1])<<16|Int(d[s+2])<<8|Int(d[s+3])}
    static func u64(_ d:Data,_ i:Int)->UInt64 {UInt64(u32(d,i))<<32|UInt64(u32(d,i+4))}
    static func name(_ d:Data,_ i:Int)->String {i+4<=d.count ? String(decoding:d[(d.startIndex+i)..<(d.startIndex+i+4)],as:UTF8.self):""}
    static func each(_ d:Data)->[(String,Data)] {
        var all:[(String,Data)] = [],i = 0
        while i+8<=d.count {
            var n = u32(d,i),h = 8
            if n==1 {let big = u64(d,i+8);guard big<=UInt64(d.count) else {break};n = Int(big);h = 16} else if n==0 {n = d.count-i}
            guard n>=h,i+n<=d.count else {break}
            all.append((name(d,i+4),d.subdata(in:(d.startIndex+i+h)..<(d.startIndex+i+n))));i += n
        }
        return all
    }
    static func find(_ d:Data,_ way:[String])->Data? {
        guard let first = way.first else {return d}
        return each(d).first{$0.0==first}.flatMap{find($0.1,Array(way.dropFirst()))}
    }
    func moov() throws->Data? {
        var at:UInt64 = 0
        while at+8<=length {
            let h = try bytes(at,Int(min(16,length-at)));var n = UInt64(Boxes.u32(h,0)),head:UInt64 = 8
            if n==1 {n = Boxes.u64(h,8);head = 16} else if n==0 {n = length-at}
            guard n>=head,n<=length-at else {return nil}
            if Boxes.name(h,4)=="moov" {guard n<200_000_000 else {throw Boxes.broken};return try bytes(at+head,Int(n-head))}
            at += n
        }
        return nil
    }
    // The first track of a kind. Every count is checked against the space it needs, so a damaged table cannot ask for more memory than the file has.
    func track(_ code:String) throws->Track? {
        guard let moov = try moov() else {return nil}
        for (n,trak) in Boxes.each(moov) where n=="trak" {
            guard let table = Boxes.find(trak,["mdia","minf","stbl"]),let kind = Boxes.find(table,["stsd"]),Boxes.name(kind,12)==code else {continue}
            func rows(_ name:String,_ width:Int,_ head:Int = 8)->(Data,Int)? {
                guard let d = Boxes.find(table,[name]) else {return nil}
                let n = Boxes.u32(d,head-4);return n>=0 && head+n*width<=d.count ? (d,n):nil
            }
            guard let head = Boxes.find(trak,["mdia","mdhd"]),let size = Boxes.find(table,["stsz"]),let time = rows("stts",8),let runs = rows("stsc",12),runs.1>0 else {throw Boxes.broken}
            let new = head.first==1,scale = Double(Boxes.u32(head,new ? 20:12)),count = Boxes.u32(size,8),one = Boxes.u32(size,4)
            guard scale>0,count>0,count<50_000_000,one>0 || 12+4*count<=size.count else {throw Boxes.broken}
            var chunks:[UInt64] = []
            if let c = rows("stco",4) {chunks = (0..<c.1).map{UInt64(Boxes.u32(c.0,8+4*$0))}} else if let c = rows("co64",8) {chunks = (0..<c.1).map{Boxes.u64(c.0,8+8*$0)}}
            let sizes = one>0 ? [Int](repeating:one,count:count):(0..<count).map{Boxes.u32(size,12+4*$0)}
            var offsets:[UInt64] = [],run = 0
            for (i,start) in chunks.enumerated() {
                while run+1<runs.1,Boxes.u32(runs.0,8+12*(run+1))<=i+1 {run += 1}
                var at = start
                for _ in 0..<Boxes.u32(runs.0,12+12*run) where offsets.count<count {offsets.append(at);at &+= UInt64(sizes[offsets.count-1])}
            }
            // An edit list says which moment of the track is the beginning of the film.
            var shift = 0.0
            if let e = Boxes.find(trak,["edts","elst"]),Boxes.u32(e,4)==1 {
                let t = e.first==1 ? Double(Int64(bitPattern:Boxes.u64(e,16))):Double(Int32(truncatingIfNeeded:Boxes.u32(e,12)));if t>0 {shift = t}
            }
            var times:[Double] = [],now = 0.0,last = 0.0
            for i in 0..<time.1 {
                let n = Boxes.u32(time.0,8+8*i),d = Double(Boxes.u32(time.0,12+8*i))
                for _ in 0..<n where times.count<count {times.append((now-shift)/scale);now += d;last = d/scale}
            }
            guard offsets.count==count,times.count==count else {throw Boxes.broken}
            return Track(code:code,scale:scale,offsets:offsets,sizes:sizes,times:times,last:last)
        }
        return nil
    }
}
// Messages in the way of Protocol Buffers.
struct Fields {
    enum Value {case number(UInt64),float(Float),data(Data)}
    private(set) var all:[(Int,Value)] = []
    init?(_ d:Data) {
        var i = d.startIndex
        func number()->UInt64? {
            var v:UInt64 = 0,s:UInt64 = 0
            while i<d.endIndex,s<64 {let c = d[i];i += 1;v |= UInt64(c&127)<<s;if c<128 {return v};s += 7}
            return nil
        }
        while i<d.endIndex {
            guard let key = number(),key>>3>0,key>>3<1<<29 else {return nil}
            let n = Int(key>>3)
            switch key&7 {
            case 0:guard let v = number() else {return nil};all.append((n,.number(v)))
            case 1:guard d.endIndex-i>=8 else {return nil};i += 8
            case 2:guard let l = number(),l<=UInt64(d.endIndex-i) else {return nil};all.append((n,.data(d[i..<(i+Int(l))])));i += Int(l)
            case 5:
                guard d.endIndex-i>=4 else {return nil}
                all.append((n,.float(Float(bitPattern:UInt32(d[i])|UInt32(d[i+1])<<8|UInt32(d[i+2])<<16|UInt32(d[i+3])<<24))));i += 4
            default:return nil
            }
        }
    }
    func value(_ n:Int)->Value? {all.first{$0.0==n}?.1}
    func data(_ n:Int)->Data? {if case .data(let d)? = value(n) {return d};return nil}
    func part(_ way:Int...)->Fields? {var f:Fields? = self;for n in way {f = f?.data(n).flatMap{Fields($0)}};return f}
    func number(_ n:Int)->UInt64? {if case .number(let v)? = value(n) {return v};return nil}
    func float(_ n:Int)->Double? {if case .float(let v)? = value(n),v.isFinite {return Double(v)};return nil}
}
// Cameras of DJI that write "djmd": the layout is the same in the drones, air units and Action cameras, but not in the 360 ones.
// Field numbers come from telemetry-parser by Adrian Ulrich Eddy and others (MIT or Apache 2.0).
enum Dji {
    // From the axes of the picture to the body of the camera: ahead, right, down.
    static let mount = simd_quatd(ix:0.5,iy:0.5,iz:0.5,r:0.5)
    static func read(_ url:URL,_ from:Double,_ to:Double) throws->Motion? {
        let boxes = try Boxes(url);defer {try? boxes.file.close()}
        guard let track = try boxes.track("djmd") else {return nil}
        func sample(_ i:Int) throws->Fields? {track.sizes[i]<4_000_000 ? Fields(try boxes.bytes(track.offsets[i],track.sizes[i])):nil}
        guard let first = try sample(0),let clip = first.part(1),let stream = first.part(2,3) else {throw Boxes.broken}
        if let name = clip.part(1)?.data(1).map({String(decoding:$0,as:UTF8.self).lowercased()}),name.contains("oq101") || name.contains("wa530") {return nil}
        // Some models write only part of it. Without the lens there is nothing to work with.
        guard let f = clip.part(8)?.float(1),let bend = clip.part(3)?.data(1),let w = stream.number(1),let h = stream.number(2),w>0,h>0,w<20000,h<20000 else {return nil}
        // The list is packed inside a message of its own.
        let raw = [UInt8](bend),k = stride(from:0,to:raw.count/4*4,by:4).map{i->Double in
            var v:UInt32 = 0;for j in 0..<4 {v |= UInt32(raw[i+j])<<UInt32(8*j)};return Double(Float(bitPattern:v))
        }
        guard k.count>=4,k.allSatisfy({$0.isFinite && abs($0)<10}) else {throw Boxes.broken}
        let rate = Double(clip.part(10)?.number(1) ?? 2000),readout = Double(clip.part(4)?.number(1) ?? 0)/1e9
        guard (50...100000).contains(rate) else {throw Boxes.broken}
        struct Packet {let shown:Double,stamp:Double,offset:Double,turns:[simd_quatd?]}
        var packets:[Packet] = [],bad = 0,seen = 0
        for i in track.times.indices where track.times[i]>=from && track.times[i]<=to {
            seen += 1
            // One spoiled frame is passed over, its neighbours fill the gap.
            guard let frame = try? sample(i)?.part(3),let stamp = frame.part(1)?.number(2),let imu = frame.part(3,2) else {bad += 1;continue}
            let turns = imu.all.compactMap{n,v->simd_quatd?? in
                guard n==3,case .data(let d) = v else {return nil}
                // A zero is not written down at all.
                guard let q = Fields(d) else {return .some(nil)}
                func part(_ n:Int)->Double {if case .float(let v)? = q.value(n) {return Double(v)};return 0}
                let v = SIMD4(part(2),part(3),part(4),part(1)),l = simd_length(v)
                return .some(l.isFinite && abs(l-1)<0.05 ? simd_quatd(vector:v/l)*mount:nil)
            }
            guard !turns.isEmpty else {bad += 1;continue}
            packets.append(Packet(shown:track.times[i],stamp:Double(stamp)/1e6,offset:imu.float(4) ?? 0,turns:turns))
        }
        guard seen>0 else {throw Failure.message(tr("W tym fragmencie nie ma danych z żyroskopu."))}
        if packets.isEmpty {return nil}
        guard packets.count>1,bad*4<seen else {throw Boxes.broken}
        // A slow motion recording plays longer than it took.
        let paces = zip(packets,packets.dropFirst()).compactMap{a,b in b.stamp>a.stamp && b.shown>a.shown ? (b.shown-a.shown)/(b.stamp-a.stamp):nil}.sorted()
        guard let pace = paces.isEmpty ? nil:paces[paces.count/2],(0.05...20).contains(pace) else {throw Boxes.broken}
        let step = pace/rate
        var m = Motion(lens:.init(f:f,k:SIMD4(k[0],k[1],k[2],k[3]),width:Double(w),height:Double(h)),readout:readout*pace,frames:packets.map{$0.shown},times:[],turns:[])
        for (i,p) in packets.enumerated() {
            let start = p.shown-p.offset*step
            // Readings run evenly up to the first one of the next frame.
            var gap = step
            if i+1<packets.count {let n = packets[i+1],g = (n.shown-n.offset*step-start)/Double(p.turns.count);if abs(g-step)<step*0.2 {gap = g}}
            for (j,q) in p.turns.enumerated() {
                let t = start+Double(j)*gap
                guard var q,t>(m.times.last ?? -.infinity) else {continue}
                if let l = m.turns.last,simd_dot(l.vector,q.vector)<0 {q = simd_quatd(vector:-q.vector)}
                m.times.append(t);m.turns.append(q)
            }
        }
        m.held = (clip.part(9)?.number(1) ?? 0) != 0
        guard m.valid else {throw Boxes.broken}
        return m
    }
}
