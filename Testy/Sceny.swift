import Foundation
import CoreGraphics

// Drawn moving pictures whose masks are known exactly, for measuring how well places are found.
struct DrawnScene {
    static let w = 960,h = 540
    let name:String
    // Draws a frame. With `truth` only the wanted thing is drawn, white on black.
    let draw:(CGContext,Double,Bool)->Void
    var touches:[ObjectFinder.Touch] = []
    var noise = 0.012
    private func render(_ t:Double,_ truth:Bool)->[UInt8] {
        let c = CGContext(data:nil,width:DrawnScene.w,height:DrawnScene.h,bitsPerComponent:8,bytesPerRow:DrawnScene.w*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        // From the top left corner, as masks are.
        c.translateBy(x:0,y:CGFloat(DrawnScene.h));c.scaleBy(x:1,y:-1);c.setFillColor(CGColor(red:0,green:0,blue:0,alpha:1));c.fill(CGRect(x:0,y:0,width:DrawnScene.w,height:DrawnScene.h))
        draw(c,t,truth);return [UInt8](UnsafeRawBufferPointer(start:c.data!,count:DrawnScene.w*DrawnScene.h*4))
    }
    func truth(_ t:Double)->[Float] {let p = render(t,true);return (0..<DrawnScene.w*DrawnScene.h).map{Float(p[$0*4])/255}}
    func picture(_ t:Double,_ frame:Int)->[UInt8] {
        var p = render(t,false),r = Dice(UInt64(frame)*7919+17)
        for i in 0..<DrawnScene.w*DrawnScene.h {let n = (r.next()+r.next()+r.next()-1.5)*2*noise*255;for k in 0..<3 {let m = n+(r.next()-0.5)*noise*255*1.2;p[i*4+k] = UInt8(min(255,max(0,Double(p[i*4+k])+m)))}}
        return p
    }
    func plate(_ t:Double,_ frame:Int)->Plate {picture(t,frame).withUnsafeBufferPointer{Plate(rgba:$0.baseAddress!,DrawnScene.w,DrawnScene.h,row:DrawnScene.w*4)}}
}
struct Dice {
    var s:UInt64;init(_ s:UInt64) {self.s = s &* 0x9E3779B97F4A7C15 | 1}
    mutating func next()->Double {s ^= s<<13;s ^= s>>7;s ^= s<<17;return Double(s>>11)/9007199254740992}
}
// How good masks are against the true ones.
struct Marks {
    var iou = 1.0,worst = 1.0,edge = 0.0,jump = 0.0,empty = 0,count = 0
    // edge: average distance of the border from the real one, jump: how far it moves by itself between frames. Both in points of a 960 wide picture.
    init(_ found:[[Float]],_ real:[[Float]]) {
        var sum = 0.0,last:[Float]?,far = 0.0,shake = 0.0,n = 0
        for (m,g) in zip(found,real) {
            var a = 0.0,b = 0.0,off = 0.0,round = 0.0;let w = DrawnScene.w
            for i in 0..<m.count {
                a += Double(min(m[i],g[i]));b += Double(max(m[i],g[i]));off += Double(abs(m[i]-g[i]))
                if i%w<w-1,(g[i]>0.5) != (g[i+1]>0.5) {round += 1};if i+w<m.count,(g[i]>0.5) != (g[i+w]>0.5) {round += 1}
            }
            // Steps along a slanted line are longer than the line.
            round = max(1,round*0.785);let v = b<1 ? 1:a/b;sum += v;worst = min(worst,v);far += off/round;if m.max() ?? 0<0.5 {empty += 1}
            let e = zip(m,g).map{$0-$1};if let last {shake += Double(zip(e,last).reduce(Float(0)){$0+abs($1.0-$1.1)})/round;n += 1};last = e;count += 1
        }
        iou = sum/Double(max(1,count));edge = far/Double(max(1,count));jump = shake/Double(max(1,n))
    }
    var line:String {String(format:"zgodność %.1f%%, najgorsza klatka %.1f%%, brzeg %.2f pkt, skakanie %.2f pkt",iou*100,worst*100,edge,jump)}
}
enum DrawnScenes {
    static func rgb(_ r:Double,_ g:Double,_ b:Double)->CGColor {CGColor(srgbRed:r,green:g,blue:b,alpha:1)}
    static let white = rgb(1,1,1)
    private static func slope(_ c:CGContext,_ a:CGColor,_ b:CGColor,_ y0:Double,_ y1:Double) {
        c.drawLinearGradient(CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB)!,colors:[a,b] as CFArray,locations:[0,1])!,start:CGPoint(x:0,y:y0),end:CGPoint(x:0,y:y1),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
    }
    // Spots of changing colour over a place.
    private static func speckle(_ c:CGContext,_ box:CGRect,_ base:(Double,Double,Double),_ much:Double,_ size:Double,_ seed:UInt64,_ shift:Double) {
        var r = Dice(seed);c.setFillColor(rgb(base.0,base.1,base.2));c.fill(box)
        for _ in 0..<Int(box.width*box.height/(size*size)*0.8) {
            let k = (r.next()-0.5)*2*much,x = box.minX+r.next()*box.width-shift,y = box.minY+r.next()*box.height,s = size*(0.5+r.next())
            c.setFillColor(rgb(base.0+k,base.1+k*1.05,base.2+k*0.8));c.fill(CGRect(x:x,y:y,width:s,height:s*0.8))
        }
    }
    private static func ridge(_ x:Double,_ y:Double,_ seed:Double)->Double {y+38*sin(x/130+seed)+17*sin(x/47+seed*2.3)+6*sin(x/13+seed*5)+3*sin(x/5.3)}
    private static func hills(_ s:Double,_ y:Double,_ seed:Double)->CGPath {
        let p = CGMutablePath();p.move(to:CGPoint(x:-2,y:600));for x in stride(from:-2.0,through:964,by:2) {p.addLine(to:CGPoint(x:x,y:ridge(x+s,y,seed)))};p.addLine(to:CGPoint(x:964,y:600));p.closeSubpath();return p
    }
    private static func clouds(_ c:CGContext,_ s:Double,_ light:Double) {
        var r = Dice(5);for _ in 0..<26 {
            let x = r.next()*1500-200-s*0.3,y = r.next()*260,z = 60+r.next()*130
            for _ in 0..<7 {let a = x+(r.next()-0.5)*z*1.6,b = y+(r.next()-0.5)*z*0.5,q = z*(0.3+0.4*r.next())
                let g = CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB)!,colors:[CGColor(srgbRed:light,green:light,blue:light*1.01,alpha:0.55),CGColor(srgbRed:light,green:light,blue:light,alpha:0)] as CFArray,locations:[0,1])!
                c.drawRadialGradient(g,startCenter:CGPoint(x:a,y:b),startRadius:0,endCenter:CGPoint(x:a,y:b),endRadius:q,options:[])}
        }
    }
    private static func ground(_ c:CGContext,_ path:CGPath,_ truth:Bool,_ s:Double,_ base:(Double,Double,Double),_ much:Double = 0.12) {
        c.saveGState();c.addPath(path);c.clip()
        if truth {c.setFillColor(rgb(0,0,0));c.fill(CGRect(x:0,y:0,width:960,height:540))} else {speckle(c,CGRect(x:0,y:0,width:1160,height:540),base,much,9,11,s)}
        c.restoreGState()
    }
    // The camera moves slowly to the right, and shakes a little.
    private static func pan(_ t:Double)->Double {t*46+3*sin(t*9)}
    private static func tree(_ c:CGContext,_ x:Double,_ truth:Bool,_ sway:Double) {
        var r = Dice(23);let k = truth ? rgb(0,0,0):rgb(0.16,0.14,0.10);c.setStrokeColor(k);c.setFillColor(k);c.setLineCap(.round)
        func go(_ a:CGPoint,_ way:Double,_ long:Double,_ wide:Double) {
            let b = CGPoint(x:a.x+long*sin(way)+sway*(540-a.y)*0.004,y:a.y-long*cos(way));c.setLineWidth(wide);c.move(to:a);c.addLine(to:b);c.strokePath()
            if wide>1.6 {for _ in 0..<3 {go(b,way+(r.next()-0.5)*1.5,long*(0.62+0.25*r.next()),wide*0.6)}}
            else {for _ in 0..<2 {c.fillEllipse(in:CGRect(x:b.x+r.next()*9-5,y:b.y+r.next()*9-5,width:6,height:5))}}
        }
        go(CGPoint(x:x,y:470),0.05,120,15)
    }
    static let skies:[DrawnScene] = [
        DrawnScene(name:"czyste niebo i góry",draw:{c,t,g in let s = pan(t)
            if g {c.setFillColor(white);c.fill(CGRect(x:0,y:0,width:960,height:540))} else {slope(c,rgb(0.22,0.45,0.78),rgb(0.66,0.80,0.92),0,330)}
            if !g {c.saveGState();c.addPath(hills(s*0.5,250,2));c.clip();slope(c,rgb(0.42,0.50,0.58),rgb(0.36,0.44,0.46),200,330);c.restoreGState()} else {ground(c,hills(s*0.5,250,2),g,s,(0,0,0))}
            ground(c,hills(s,330,0.4),g,s,(0.27,0.36,0.16))}),
        DrawnScene(name:"chmury nad lasem",draw:{c,t,g in let s = pan(t)
            if g {c.setFillColor(white);c.fill(CGRect(x:0,y:0,width:960,height:540))} else {slope(c,rgb(0.28,0.48,0.76),rgb(0.70,0.80,0.90),0,330);clouds(c,s,0.95)}
            ground(c,hills(s,300,1),g,s,(0.17,0.25,0.12))}),
        DrawnScene(name:"białe niebo i drzewo",draw:{c,t,g in let s = pan(t)
            if g {c.setFillColor(white);c.fill(CGRect(x:0,y:0,width:960,height:540))} else {slope(c,rgb(0.80,0.82,0.84),rgb(0.90,0.90,0.90),0,400)}
            ground(c,hills(s,430,0.4),g,s,(0.33,0.34,0.22));tree(c,560-s,g,3*sin(t*2))}),
        DrawnScene(name:"zachód słońca nad miastem",draw:{c,t,g in let s = pan(t)
            if g {c.setFillColor(white);c.fill(CGRect(x:0,y:0,width:960,height:540))} else {slope(c,rgb(0.36,0.33,0.52),rgb(0.98,0.66,0.36),0,360)}
            var r = Dice(31);for i in 0..<16 {let x = Double(i)*78-s,top = 170+r.next()*190,b = CGRect(x:x,y:top,width:80,height:400)
                let q = 0.12+0.06*r.next();c.setFillColor(g ? rgb(0,0,0):rgb(q,0.11,0.15));c.fill(b)
                for k in 0..<30 {let lit = r.next()>0.55;if !g,lit {c.setFillColor(rgb(0.85,0.65,0.35));c.fill(CGRect(x:x+8+Double(k%5)*14,y:top+12+Double(k/5)*24,width:7,height:11))}}}}),
        DrawnScene(name:"jasne budynki, okna w kolorze nieba",draw:{c,t,g in let s = pan(t)
            if g {c.setFillColor(white);c.fill(CGRect(x:0,y:0,width:960,height:540))} else {slope(c,rgb(0.35,0.58,0.85),rgb(0.68,0.82,0.93),0,400)}
            var r = Dice(37);for i in 0..<9 {let x = Double(i)*150-s,top = 90+r.next()*230,b = CGRect(x:x,y:top,width:140,height:460),q = 0.74+0.14*r.next()
                c.setFillColor(g ? rgb(0,0,0):rgb(q,q*0.96,q*0.88));c.fill(b)
                for k in 0..<42 where !g {c.setFillColor(rgb(0.46,0.62,0.78));c.fill(CGRect(x:x+10+Double(k%6)*21,y:top+14+Double(k/6)*40,width:13,height:22))}}
            ground(c,hills(s,470,0.4),g,s,(0.36,0.36,0.36))}),
        DrawnScene(name:"niebo odbite w jeziorze",draw:{c,t,g in let s = pan(t)
            if g {c.setFillColor(white);c.fill(CGRect(x:0,y:0,width:960,height:260));return}
            slope(c,rgb(0.28,0.50,0.80),rgb(0.70,0.82,0.92),0,240);c.saveGState();c.clip(to:CGRect(x:0,y:290,width:960,height:250));slope(c,rgb(0.62,0.74,0.84),rgb(0.26,0.45,0.70),290,540);c.restoreGState()
            speckle(c,CGRect(x:0,y:260,width:1160,height:30),(0.16,0.24,0.12),0.1,6,3,s)}),
        DrawnScene(name:"noc",draw:{c,t,g in let s = pan(t)
            if g {c.setFillColor(white);c.fill(CGRect(x:0,y:0,width:960,height:540))} else {slope(c,rgb(0.05,0.07,0.15),rgb(0.13,0.15,0.25),0,330)}
            ground(c,hills(s,310,0.4),g,s,(0.05,0.05,0.04),0.03)},noise:0.02)]
    static let bare:[DrawnScene] = [
        DrawnScene(name:"las bez nieba",draw:{c,t,g in if !g {speckle(c,CGRect(x:0,y:0,width:1160,height:540),(0.22,0.31,0.14),0.2,16,7,pan(t))}}),
        DrawnScene(name:"jasna ściana w pokoju",draw:{c,t,g in let s = pan(t);if g {return};slope(c,rgb(0.80,0.78,0.72),rgb(0.86,0.84,0.78),0,400);speckle(c,CGRect(x:0,y:380,width:1160,height:160),(0.42,0.28,0.18),0.08,14,9,s)
            c.setFillColor(rgb(0.2,0.3,0.4));c.fill(CGRect(x:300-s,y:120,width:170,height:120))})]
    private static func field(_ c:CGContext,_ s:Double,_ truth:Bool,_ base:(Double,Double,Double) = (0.36,0.46,0.27),_ much:Double = 0.14) {if !truth {speckle(c,CGRect(x:-20,y:0,width:1300,height:540),base,much,13,41,s)}}
    private static func car(_ c:CGContext,_ x:Double,_ y:Double,_ k:Double,_ turn:Double,_ g:Bool) {
        c.saveGState();c.translateBy(x:x,y:y);c.rotate(by:turn);c.scaleBy(x:k,y:k)
        let p = CGMutablePath();p.addRoundedRect(in:CGRect(x:-95,y:-18,width:190,height:44),cornerWidth:14,cornerHeight:14)
        let q = CGMutablePath();q.move(to:CGPoint(x:-58,y:-14));q.addLine(to:CGPoint(x:-34,y:-50));q.addLine(to:CGPoint(x:36,y:-50));q.addLine(to:CGPoint(x:66,y:-14));q.closeSubpath()
        for (i,a) in [q,p].enumerated() {c.addPath(a);c.setFillColor(g ? white:rgb(0.74-0.1*Double(i),0.10,0.08));c.fillPath()}
        if !g {c.setFillColor(rgb(0.13,0.16,0.20));for r in [CGRect(x:-32,y:-43,width:30,height:24),CGRect(x:4,y:-43,width:32,height:24)] {c.fill(r)}}
        for a in [-55.0,55] {c.setFillColor(g ? white:rgb(0.07,0.07,0.07));c.fillEllipse(in:CGRect(x:a-19,y:8,width:38,height:38));if !g {c.setFillColor(rgb(0.6,0.6,0.62));c.fillEllipse(in:CGRect(x:a-8,y:19,width:16,height:16))}}
        c.restoreGState()
    }
    private static func walker(_ c:CGContext,_ x:Double,_ y:Double,_ t:Double,_ g:Bool) {
        c.saveGState();c.translateBy(x:x,y:y);c.setLineCap(.round);func ink(_ r:Double,_ a:Double,_ b:Double) {let k = g ? white:rgb(r,a,b);c.setFillColor(k);c.setStrokeColor(k)}
        let q = sin(t*5)*0.5;ink(0.14,0.17,0.30);c.setLineWidth(24);for d in [q,-q] {c.move(to:CGPoint(x:0,y:50));c.addLine(to:CGPoint(x:110*sin(d),y:50+110*cos(d)));c.strokePath()}
        ink(0.86,0.72,0.12);c.addPath(CGPath(roundedRect:CGRect(x:-32,y:-62,width:64,height:122),cornerWidth:18,cornerHeight:18,transform:nil));c.fillPath()
        c.setLineWidth(17);for d in [-q,q] {c.move(to:CGPoint(x:0,y:-42));c.addLine(to:CGPoint(x:82*sin(d*0.9),y:-42+82*cos(d*0.9)));c.strokePath()}
        ink(0.80,0.58,0.46);c.fillEllipse(in:CGRect(x:-23,y:-112,width:46,height:54));ink(0.20,0.12,0.08);c.fillEllipse(in:CGRect(x:-25,y:-118,width:50,height:30));c.restoreGState()
    }
    static let things:[DrawnScene] = [
        DrawnScene(name:"piłka na trawie, jedno kliknięcie",draw:{c,t,g in field(c,pan(t),g);c.setFillColor(g ? white:rgb(0.90,0.42,0.10));c.fillEllipse(in:CGRect(x:230+t*150,y:220+40*sin(t*3),width:120,height:120))},touches:[.init(x:290.0/960,y:280.0/540)]),
        DrawnScene(name:"czerwony samochód, jedno kliknięcie",draw:{c,t,g in field(c,pan(t),g);car(c,260+t*170,300,1.25,0,g)},touches:[.init(x:262.0/960,y:312.0/540)]),
        DrawnScene(name:"czerwony samochód, trzy kliknięcia",draw:{c,t,g in field(c,pan(t),g);car(c,260+t*170,300,1.25,0,g)},touches:[.init(x:262.0/960,y:312.0/540),.init(x:191.0/960,y:351.0/540),.init(x:329.0/960,y:351.0/540)]),
        DrawnScene(name:"samochód z drona: obrót i przybliżenie",draw:{c,t,g in field(c,pan(t),g,(0.45,0.44,0.42),0.08);car(c,330+t*90,270+t*20,0.8+t*0.3,t*0.4,g)},touches:[.init(x:330.0/960,y:277.0/540)]),
        DrawnScene(name:"idąca osoba, cztery kliknięcia",draw:{c,t,g in field(c,pan(t),g,(0.45,0.50,0.52),0.12);walker(c,260+t*110,240,t,g)},touches:[.init(x:260.0/960,y:240.0/540),.init(x:260.0/960,y:154.0/540),.init(x:260.0/960,y:128.0/540),.init(x:260.0/960,y:345.0/540)]),
        DrawnScene(name:"obiekt podobny do tła",draw:{c,t,g in field(c,pan(t),g,(0.40,0.38,0.30),0.10);c.setFillColor(g ? white:rgb(0.50,0.45,0.32));c.addPath(CGPath(roundedRect:CGRect(x:260+t*100,y:200,width:180,height:120),cornerWidth:30,cornerHeight:30,transform:nil));c.fillPath()},touches:[.init(x:350.0/960,y:260.0/540)]),
        DrawnScene(name:"przejazd za słupem",draw:{c,t,g in field(c,0,g);car(c,240+t*190,300,1.2,0,g);c.setFillColor(g ? rgb(0,0,0):rgb(0.62,0.62,0.60));c.fill(CGRect(x:470,y:0,width:34,height:540))},touches:[.init(x:242.0/960,y:312.0/540)])]
    // Drives out of the picture and never comes back.
    static let gone = DrawnScene(name:"wyjazd z kadru",draw:{c,t,g in field(c,0,g);car(c,600+t*420,300,1.2,0,g)},touches:[.init(x:602.0/960,y:312.0/540)])
}
