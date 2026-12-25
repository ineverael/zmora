import Foundation

// Where a finished picture lies in the frame: moved, made smaller or larger, turned, seen through. Every format remembers its own.
// Framing chooses a part of the recording. This places the result, so what lies below shows around it.
struct Placing:Codable,Hashable {
    var x = 0.0         // how far the middle is from the middle of the frame, in parts of the frame, right and down
    var y = 0.0
    var scale = 1.0
    var turn = 0.0      // degrees, clockwise
    var opacity = 1.0
    var mirror = false
    static let sizes = 0.05...4.0
    var valid:Bool {[x,y].allSatisfy{(-2...2).contains($0)} && Placing.sizes.contains(scale) && (-360...360).contains(turn) && (0...1).contains(opacity)}
    // A point of the picture, in parts of it from the top left corner, as a point of the frame.
    func point(_ u:Double,_ v:Double,_ frame:CGSize)->CGPoint {
        let a = turn*Double.pi/180,p = (mirror ? 0.5-u:u-0.5)*frame.width*scale,q = (v-0.5)*frame.height*scale
        return CGPoint(x:frame.width*(0.5+x)+p*cos(a)-q*sin(a),y:frame.height*(0.5+y)+p*sin(a)+q*cos(a))
    }
    // The nearest full turn, half turn and so on, when it is close.
    static func settled(_ turn:Double,within d:Double = 3)->Double {
        var t = turn.truncatingRemainder(dividingBy:360);if t>180 {t -= 360};if t < -180 {t += 360}
        let near = (t/90).rounded()*90;return abs(t-near)<=d ? (near == -180 ? 180:near):t
    }
    // Ready places for a smaller picture over another one.
    enum Corner:String,CaseIterable {case topLeft = "lewy_gorny",topRight = "prawy_gorny",bottomLeft = "lewy_dolny",bottomRight = "prawy_dolny"}
    static func corner(_ c:Corner,scale k:Double = 0.35,_ frame:CGSize)->Placing {
        let edge = 0.04*min(frame.width,frame.height),dx = 0.5-k/2-edge/frame.width,dy = 0.5-k/2-edge/frame.height
        return Placing(x:c == .topLeft || c == .bottomLeft ? -dx:dx,y:c == .topLeft || c == .topRight ? -dy:dy,scale:k)
    }
}
extension Placing {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self);self.init()
        x = try c.decodeIfPresent(Double.self,forKey:.x) ?? 0;y = try c.decodeIfPresent(Double.self,forKey:.y) ?? 0
        scale = try c.decodeIfPresent(Double.self,forKey:.scale) ?? 1;turn = try c.decodeIfPresent(Double.self,forKey:.turn) ?? 0
        opacity = try c.decodeIfPresent(Double.self,forKey:.opacity) ?? 1;mirror = try c.decodeIfPresent(Bool.self,forKey:.mirror) ?? false
    }
}
extension Clip {
    func placing(_ s:Slot)->Placing {spots[s.key] ?? Placing()}
    mutating func setPlacing(_ v:Placing,_ s:Slot) {spots[s.key] = v==Placing() ? nil:v}
    // A placed picture leaves what is below it visible.
    func covers(_ s:Slot)->Bool {spots[s.key]==nil}
}
extension Project {
    // The montage with one clip as it was recorded: nothing see-through lies over it and it fills its place. For measuring and for tools that work on its picture.
    func alone(_ id:UUID)->Project {
        var p = self
        for i in p.clips.indices where p.clips[i].id==id {p.clips[i].spots = [:]}
        guard let k = p.layers.firstIndex(where:{$0.clip.id==id}) else {
            p.layers.removeAll{$0.kind == .video && !$0.clip.covers(Slot(format:format,pane:$0.pane))};return p
        }
        p.layers[k].clip.spots = [:]
        let above = Set(p.layers[(k+1)...].filter{$0.kind == .video && !$0.clip.covers(Slot(format:format,pane:$0.pane))}.map{$0.id})
        p.layers.removeAll{above.contains($0.id)};return p
    }
    var placed:Bool {(clips+layers.filter{$0.kind == .video}.map{$0.clip}).contains{!$0.spots.isEmpty}}
}
