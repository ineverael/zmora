import Foundation
import CoreImage
import CoreGraphics

// One point of a shape drawn by hand. Its place is a part of the shape's own box, from the middle of it, so the whole shape moves, turns and grows like an oval.
struct Corner:Codable,Hashable {
    var n:Int               // stays with the point, so the same one is known in every point of colour
    var x:Double
    var y:Double
    var round = false       // the edge goes through it in a curve
    static let least = 3,most = 32
    var valid:Bool {n>=0 && abs(x)<=60 && abs(y)<=60}
}
extension Area {
    // Points given in parts of the upright picture.
    static func path(_ all:[(x:Double,y:Double,round:Bool)],_ size:CGSize,soft:Double = 0.1)->Area {
        var a = Area(kind:.path,x:0.5,y:0.5,width:1,height:1,soft:soft)
        a.points = all.enumerated().map{Corner(n:$0.offset,x:$0.element.x-0.5,y:$0.element.y-0.5,round:$0.element.round)}
        return a.settled(size)
    }
    // Moves with the picture of an object, on the clip's track or on one of its own.
    var moving:Bool {follow==true || track != nil}
    // Has a width and a height of its own.
    var sized:Bool {kind == .oval || kind == .path}
    var pointsValid:Bool {
        guard let points else {return kind != .path}
        return kind == .path && (Corner.least...Corner.most).contains(points.count) && points.allSatisfy{$0.valid} && Set(points.map{$0.n}).count==points.count
    }
    // Between a point in the picture, in its pixels from the top left corner, and one in the box.
    func seen(_ c:Corner,_ size:CGSize)->CGPoint {
        let px:Double = c.x*width*size.width,py:Double = c.y*height*size.height,a:Double = angle * .pi/180
        return CGPoint(x:x*size.width+px*cos(a)-py*sin(a),y:y*size.height+px*sin(a)+py*cos(a))
    }
    func boxed(_ p:CGPoint,_ size:CGSize)->(x:Double,y:Double) {
        let dx:Double = p.x-x*size.width,dy:Double = p.y-y*size.height,a:Double = angle * .pi/180
        return ((dx*cos(a)+dy*sin(a))/(width*size.width),(dy*cos(a)-dx*sin(a))/(height*size.height))
    }
    // The edge around the middle of the box, before it is turned.
    func loop(_ w:Double,_ h:Double)->CGPath {
        let path = CGMutablePath();guard let points,points.count>=Corner.least else {return path}
        let p = points.map{CGPoint(x:$0.x*w,y:$0.y*h)},n = p.count
        // Which way the edge goes through a curved point: along the line between its neighbours.
        func way(_ i:Int)->CGPoint {
            let a = p[(i+n-1)%n],b = p[(i+1)%n],l = hypot(b.x-a.x,b.y-a.y);return points[i].round && l>1e-9 ? CGPoint(x:(b.x-a.x)/l,y:(b.y-a.y)/l):.zero
        }
        path.move(to:p[0])
        for i in 0..<n {
            let j = (i+1)%n,a = p[i],b = p[j]
            if !points[i].round,!points[j].round {path.addLine(to:b);continue}
            let l:Double = hypot(b.x-a.x,b.y-a.y)*0.38,u = way(i),v = way(j)
            path.addCurve(to:b,control1:CGPoint(x:a.x+u.x*l,y:a.y+u.y*l),control2:CGPoint(x:b.x-v.x*l,y:b.y-v.y*l))
        }
        path.closeSubpath();return path
    }
    // The edge in a picture, from its top left corner.
    func outline(_ size:CGSize)->CGPath {
        let w = width*size.width,h = height*size.height
        var t = CGAffineTransform(rotationAngle:angle * .pi/180).concatenating(CGAffineTransform(translationX:x*size.width,y:y*size.height))
        let path = kind == .oval ? CGPath(ellipseIn:CGRect(x:-w/2,y:-h/2,width:w,height:h),transform:nil):loop(w,h)
        return path.copy(using:&t) ?? path
    }
    // Everything the shape covers, in parts of the picture.
    func reach(_ size:CGSize)->CGRect {
        let r = outline(size).boundingBoxOfPath;return CGRect(x:r.minX/size.width,y:r.minY/size.height,width:r.width/size.width,height:r.height/size.height)
    }
    // The same shape with its box drawn tightly around it, so its width and height mean what they say.
    func settled(_ size:CGSize)->Area {
        guard let old = points else {return self}
        let w:Double = width*size.width,h:Double = height*size.height,r = loop(w,h).boundingBoxOfPath
        guard !r.isNull,!r.isInfinite else {return self}
        var a = self;let k:Double = angle * .pi/180
        func part(_ v:Double)->Double {min(2,max(0.05,v))}
        a.width = part(r.width/size.width);a.height = part(r.height/size.height)
        a.x = min(room.upperBound,max(room.lowerBound,x+(r.midX*cos(k)-r.midY*sin(k))/size.width));a.y = min(room.upperBound,max(room.lowerBound,y+(r.midX*sin(k)+r.midY*cos(k))/size.height))
        a.points = old.map{c in let q = a.boxed(seen(c,size),size);var c = c;c.x = q.x;c.y = q.y;return c}
        return a
    }
    // One point put somewhere else, in pixels of the picture.
    func putting(_ i:Int,at p:CGPoint,_ size:CGSize)->Area {
        var a = self;guard points?.indices.contains(i)==true else {return self}
        // Not further than one picture away.
        let q = a.boxed(CGPoint(x:min(2*size.width,max(-size.width,p.x)),y:min(2*size.height,max(-size.height,p.y))),size)
        a.points![i].x = q.x;a.points![i].y = q.y;return a.settled(size)
    }
    // The nearest place on the edge: the side it lies on and how far it is. A side begins at the point of its number.
    func side(near p:CGPoint,_ size:CGSize)->(side:Int,at:CGPoint,far:Double)? {
        guard let points else {return nil}
        var best:(side:Int,at:CGPoint,far:Double)?,k = -1,last = CGPoint.zero
        func look(_ q:CGPoint) {let d:Double = hypot(q.x-p.x,q.y-p.y);if d<(best?.far ?? .infinity) {best = (k,q,d)}}
        outline(size).applyWithBlock{e in
            let e = e.pointee
            switch e.type {
            case .moveToPoint:last = e.points[0]
            case .addLineToPoint:
                // Closing the shape is not one more side.
                k += 1;guard k<points.count else {return}
                let b = e.points[0],dx:Double = b.x-last.x,dy:Double = b.y-last.y,l:Double = dx*dx+dy*dy
                let t:Double = l>0 ? min(1,max(0,((p.x-last.x)*dx+(p.y-last.y)*dy)/l)):0
                look(CGPoint(x:last.x+dx*t,y:last.y+dy*t));last = b
            case .addCurveToPoint:
                k += 1;let a = last,b = e.points[0],c = e.points[1],d = e.points[2]
                for i in 0...40 {
                    let t:Double = Double(i)/40,u:Double = 1-t,q0:Double = u*u*u,q1:Double = 3*u*u*t,q2:Double = 3*u*t*t,q3:Double = t*t*t
                    let qx:Double = q0*a.x+q1*b.x+q2*c.x+q3*d.x,qy:Double = q0*a.y+q1*b.y+q2*c.y+q3*d.y
                    look(CGPoint(x:qx,y:qy))
                }
                last = d
            default:break
            }
        }
        return best
    }
    // A new point on the edge, after the one of the given number. Says its place in the row.
    mutating func addPoint(_ side:Int,at p:CGPoint,_ size:CGSize)->Int? {
        guard let old = points,old.indices.contains(side),old.count<Corner.most else {return nil}
        let q = boxed(p,size),next = old[(side+1)%old.count]
        points!.insert(Corner(n:(old.map{$0.n}.max() ?? 0)+1,x:q.x,y:q.y,round:old[side].round || next.round),at:side+1)
        self = settled(size);return side+1
    }
    mutating func dropPoint(_ i:Int,_ size:CGSize) {
        guard let old = points,old.indices.contains(i),old.count>Corner.least else {return}
        points!.remove(at:i);self = settled(size)
    }
    // The points of this shape after the ones of another point of colour changed. Those that stay keep their places, a new one falls between the same neighbours.
    func points(following now:Area)->[Corner]? {
        guard let mine = points,let all = now.points else {return now.points}
        let known = Dictionary(mine.map{($0.n,$0)},uniquingKeysWith:{a,_ in a})
        guard all.filter({known[$0.n] != nil}).count>1 else {return all}
        let n = all.count
        return all.indices.map{i in
            var c = all[i];if let k = known[c.n] {c.x = k.x;c.y = k.y;return c}
            // The nearest known points before and after, and where the new one stood between them.
            var a = (i+n-1)%n,b = (i+1)%n;while known[all[a].n]==nil {a = (a+n-1)%n};while known[all[b].n]==nil {b = (b+1)%n}
            let p = all[a],q = all[b],u = known[p.n]!,v = known[q.n]!
            let dx:Double = q.x-p.x,dy:Double = q.y-p.y,l:Double = dx*dx+dy*dy;guard l>1e-9 else {return c}
            let ex:Double = c.x-p.x,ey:Double = c.y-p.y,s:Double = (ex*dx+ey*dy)/l,t:Double = (ey*dx-ex*dy)/l
            let fx:Double = v.x-u.x,fy:Double = v.y-u.y
            c.x = min(60,max(-60,u.x+fx*s-fy*t));c.y = min(60,max(-60,u.y+fy*s+fx*t));return c
        }
    }
    // Half way between two shapes with the same points. Boxes are mixed already, so points are mixed as they are seen in them.
    static func mix(_ a:Area,_ b:Area,_ t:Double,in box:Area)->[Corner]? {
        guard let p = a.points,let q = b.points,p.count==q.count else {return a.points}
        return zip(p,q).map{u,v in
            var c = u;let ax:Double = u.x*a.width,bx:Double = v.x*b.width,ay:Double = u.y*a.height,by:Double = v.y*b.height
            c.x = (ax+(bx-ax)*t)/box.width;c.y = (ay+(by-ay)*t)/box.height;return c
        }
    }
    // How wide the soft edge is, for a shape of this size in pixels.
    static func spread(_ soft:Double,_ w:Double,_ h:Double)->Double {soft*0.18*(w*h).squareRoot()}
    // The drawn shape for Core Image, white inside.
    func drawing(_ shown:CGRect,_ frame:CGRect)->CIImage {
        let w:Double = width*shown.width,h:Double = height*shown.height,black = CIImage(color:CIColor(red:0,green:0,blue:0))
        guard let r = Raster.get(self,w,h) else {return invert ? CIImage(color:CIColor(red:1,green:1,blue:1)):black}
        let k = r.scale,low = CGAffineTransform(a:1/k,b:0,c:0,d:1/k,tx:r.left,ty:-r.top-Double(r.height)/k)
        var i = r.image.transformed(by:low.concatenating(CGAffineTransform(rotationAngle:-angle * .pi/180)).concatenating(CGAffineTransform(translationX:shown.minX+x*shown.width,y:frame.height-shown.minY-y*shown.height)))
        i = i.composited(over:black);guard invert else {return i}
        let s = CIVector(x:1,y:-1,z:0,w:0);return i.applyingFilter("CIColorPolynomial",parameters:["inputRedCoefficients":s,"inputGreenCoefficients":s,"inputBlueCoefficients":s])
    }
    // The same at one point of a picture of the given size.
    func drawn(at u:Double,_ v:Double,_ size:CGSize)->Double {
        let w:Double = width*size.width,h:Double = height*size.height
        guard let r = Raster.get(self,w,h) else {return invert ? 1:0}
        let q = boxed(CGPoint(x:u*size.width,y:v*size.height),size),t = r.at(q.x*w,q.y*h);return invert ? 1-t:t
    }
}
// A drawn shape as a small picture. It is made again only when its points, size or softness change, so a shape on an object costs one picture.
final class Raster {
    let image:CIImage,width:Int,height:Int
    let scale:Double,left:Double,top:Double     // pixels of the picture for one of the shape as it is seen, and its corner from the middle of the box
    private let raw:[Float]
    private struct Key:Hashable {let points:[Corner],w:Int,h:Int,soft:Double}
    private static var kept:[Key:Raster] = [:],order:[Key] = []
    private static let lock = NSLock()
    private static let largest = 4096.0
    static func get(_ a:Area,_ w:Double,_ h:Double)->Raster? {
        guard let points = a.points,w>0.5,h>0.5 else {return nil}
        // Made for one of a few sizes and drawn a little smaller, so an object that comes nearer does not make a new one in every frame.
        let k:Double = exp2((log2(w)*8).rounded(.up)/8)/w,big = (w:w*k,h:h*k)
        let key = Key(points:points,w:Int((big.w*4).rounded()),h:Int((big.h*4).rounded()),soft:a.soft)
        lock.lock();let known = kept[key];lock.unlock()
        if let known {return known.sized(k)}
        guard let made = Raster(a.loop(big.w,big.h),Area.spread(a.soft,big.w,big.h)) else {return nil}
        lock.lock();defer{lock.unlock()}
        if kept[key]==nil {order.append(key)};kept[key] = made
        if order.count>40 {kept[order.removeFirst()] = nil}
        return made.sized(k)
    }
    private func sized(_ k:Double)->Raster {k==1 ? self:Raster(self,k)}
    private init(_ r:Raster,_ k:Double) {image = r.image;width = r.width;height = r.height;scale = r.scale*k;left = r.left/k;top = r.top/k;raw = r.raw}
    private init?(_ path:CGPath,_ spread:Double) {
        let b = path.boundingBoxOfPath;guard !b.isNull,!b.isInfinite else {return nil}
        // A soft edge needs few pixels.
        let r = b.insetBy(dx:-3*spread-2,dy:-3*spread-2),k:Double = min(1,spread>4 ? 4/spread:1,Raster.largest/max(r.width,r.height))
        let w = Int((r.width*k).rounded(.up))+2,h = Int((r.height*k).rounded(.up))+2,s:Double = spread*k
        guard let c = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else {return nil}
        c.setFillColor(gray:0,alpha:1);c.fill(CGRect(x:0,y:0,width:w,height:h))
        // The first row is the top of the shape.
        c.translateBy(x:0,y:CGFloat(h));c.scaleBy(x:k,y:-k);c.translateBy(x:-r.minX,y:-r.minY)
        c.addPath(path);c.setFillColor(gray:1,alpha:1);c.fillPath()
        guard let d = c.data else {return nil}
        let bytes = UnsafeRawBufferPointer(start:d,count:w*h)
        width = w;height = h;scale = k;left = r.minX;top = r.minY
        let size = CGSize(width:w,height:h)
        if s<0.3 {
            raw = bytes.map{Float($0)/255}
            image = CIImage(bitmapData:Data(bytes),bytesPerRow:w,size:size,format:.L8,colorSpace:nil)
        } else {
            let soft = Raster.blurred(bytes.map{Float($0)/255},w,h,s);raw = soft
            image = CIImage(bitmapData:soft.withUnsafeBytes{Data($0)},bytesPerRow:w*4,size:size,format:.Lf,colorSpace:nil)
        }
    }
    // Three averages in a row are very near a bell. Parts of a pixel at both ends keep it even when softness changes slowly.
    private static func blurred(_ p:[Float],_ w:Int,_ h:Int,_ s:Double)->[Float] {
        let r:Double = ((4*s*s+1).squareRoot()-1)/2,n = Int(r),f = Float(r-Double(n)),all = Float(2*r+1)
        func rows(_ p:[Float],_ w:Int,_ h:Int)->[Float] {
            // Turned on its side on the way out, so the second time the columns are done.
            var out = [Float](repeating:0,count:w*h)
            p.withUnsafeBufferPointer{p in out.withUnsafeMutableBufferPointer{o in
                let o = Loose(o.baseAddress!),p = Loose(UnsafeMutablePointer(mutating:p.baseAddress!)),parts = 8
                DispatchQueue.concurrentPerform(iterations:parts){part in
                    var a = [Float](repeating:0,count:w+2*n+2),b = a;let m = n+1
                    for y in (h*part/parts)..<(h*(part+1)/parts) {
                        for x in 0..<w {a[x+m] = p.p[y*w+x]}
                        for _ in 0..<3 {
                            for x in 0..<m {a[x] = 0;a[w+m+x] = 0}
                            var sum:Float = 0;for x in 0..<(2*n+1) {sum += a[1+x]}
                            for x in 0..<w {b[x+m] = (sum+f*(a[x]+a[x+2*m]))/all;if x+1<w {sum += a[x+2*m]-a[x+1]}}
                            swap(&a,&b)
                        }
                        for x in 0..<w {o.p[x*h+y] = a[x+m]}
                    }
                }
            }}
            return out
        }
        return rows(rows(p,w,h),h,w)
    }
    private struct Loose:@unchecked Sendable {let p:UnsafeMutablePointer<Float>;init(_ p:UnsafeMutablePointer<Float>) {self.p = p}}
    // From the middle of the box, in pixels of the picture for which it was asked.
    func at(_ x:Double,_ y:Double)->Double {
        let u:Double = (x-left)*scale-0.5,v:Double = (y-top)*scale-0.5,i = Int(u.rounded(.down)),j = Int(v.rounded(.down)),f = Float(u-Double(i)),g = Float(v-Double(j))
        func p(_ i:Int,_ j:Int)->Float {i>=0 && j>=0 && i<width && j<height ? raw[j*width+i]:0}
        let a:Float = p(i,j)*(1-f)+p(i+1,j)*f,b:Float = p(i,j+1)*(1-f)+p(i+1,j+1)*f;return Double(a*(1-g)+b*g)
    }
}
