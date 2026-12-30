import SwiftUI
import AVFoundation

// What is seen while the film is being exported: touches that build it on a small timeline.
// The timeline shows only real progress: for every part of the export there is one state of it.
// The panels and the preview are a show by the clock and change nothing in the exported film.
final class Fingers {
    enum Mode {case run,finish,stopped}
    enum Kind:CaseIterable {case shot,trim,colour,join,title,music,trick}
    struct Shot {let at:Double,colour:CGImage,grey:CGImage}
    struct Block {var from:Double,to:Double,trick:Bool,join:Bool}
    struct Strip {let colour:Image,grey:Image}
    struct Item {let kind:Kind,k:Int,p:Double,x:Double;var a = 0.0,ox = 0.0,oy = 0.0}
    struct Touch {var x:Double,y:Double,vx = 0.0,vy = 0.0,press = 0.0,shown = 1.0;let tint:Color}
    struct Ring {let x:Double,y:Double,t:Double,tint:Color}
    // One move of a finger: where to, how long, whether it touches, what it does on the way and at the end.
    struct Move {
        let to:(Double,Double)?,second:(Double,Double)?,t:Double,press:Bool,tap:Bool,on:((Double)->Void)?,end:(()->Void)?
        init(to:(Double,Double)? = nil,second:(Double,Double)? = nil,t:Double,press:Bool = false,tap:Bool = false,on:((Double)->Void)? = nil,end:(()->Void)? = nil) {
            self.to = to;self.second = second;self.t = t;self.press = press;self.tap = tap;self.on = on;self.end = end
        }
    }
    private final class Player {var list:[Move] = [],now:Move?,u = 0.0,from = (0.0,0.0),second = (0.0,0.0),round = 0}

    static let width = 402.0,height = 486.0
    private static let left = 24.0,wide = 354.0,spare = 13.0
    private static var effects:[String] {["Błysk","Ziarno","Pasy","Szary","Zoom","Barwy"].map(trName)}
    private static let plainSliders = [[0.5,0.45,0.2],[0.7,0.5,0.35]]

    private(set) var mode = Mode.run
    var want = 0.0                          // progress told by the export
    private var p = 0.0,pace = 0.0,clock = 0.0,last:Date?,since = 0.0
    private var blocks:[Block] = [],titles:[(from:Double,to:Double,text:String)] = [],songs:[(from:Double,to:Double)] = []
    private var items:[Item] = [],tools:[Kind] = [],aspect = 0.5625
    private var shots:[(at:Double,colour:Image,grey:Image)] = [],strips:[Strip] = []
    private var hands:[Touch] = [],touches:[Touch] = [],players:[Player] = [],rings:[Ring] = []
    private var turn = -1,turned = 0.0,ready = false,held = -1,picked:(k:Int,n:Int,t:Double)?
    private var seen = -1,before = -1,swap = 1.0
    private var alive = 0.0,ending = 0.0,calm = false
    // the show: what the touches have set
    private var menu = 0.0,menuOpen = false,on:[Int] = [],power = [Double](repeating:0,count:6)
    private var card = 0.0,sound = false,sliders = plainSliders,switches = [false,true],switched = [0.0,1.0]
    private var zoom = 1.0,sx = 201.0,sy = 70.0,turnBy = -0.08,grown = 1.0,gripped = false

    // MARK: the plan
    func begin(_ project:Project) {
        let long = max(0.1,project.length)
        mode = .run;want = 0;p = 0;pace = 0;clock = 0;last = nil;since = 0;ending = 0;alive = 0
        aspect = project.format.size.width/project.format.size.height
        shots = [];strips = [];seen = -1;before = -1;swap = 1
        blocks = [];var at = 0.0
        for c in project.clips {blocks.append(Block(from:at/long,to:(at+c.length)/long,trick:!c.tricks.isEmpty,join:c.join != nil && at>0));at += c.length}
        // Many shots are joined into a few, a film of one or two is laid in parts.
        func size(_ b:Block)->Double {b.to-b.from}
        while blocks.count>1,let i = blocks.indices.min(by:{size(blocks[$0])<size(blocks[$1])}),blocks.count>6 || size(blocks[i])<0.06 {
            let j = i==0 ? 1:(i==blocks.count-1 ? i-1:(size(blocks[i-1])<size(blocks[i+1]) ? i-1:i+1)),a = min(i,j),b = max(i,j)
            blocks[a].to = blocks[b].to;blocks[a].trick = blocks[a].trick || blocks[b].trick;blocks.remove(at:b)
        }
        while !blocks.isEmpty,blocks.count<4,let i = blocks.indices.max(by:{size(blocks[$0])<size(blocks[$1])}) {
            var b = blocks[i];let mid = (b.from+b.to)/2;blocks[i].to = mid;b.from = mid;b.join = false;blocks.insert(b,at:i+1)
        }
        titles = Fingers.packed(project.titles.compactMap {t in project.shown(t).map{($0.from/long,$0.to/long,t.line)}},4,0.09)
        songs = Fingers.packed(project.layers.filter{$0.kind == .audio && !$0.off && !$0.guide}.map{l in let o = project.origin(l);return (o/long,(o+l.clip.length)/long,"")},3,0.05).map{($0.from,$0.to)}
        items = []
        func add(_ kind:Kind,_ k:Int,_ p:Double,_ x:Double) {items.append(Item(kind:kind,k:k,p:min(0.97,p),x:px(x)))}
        for (k,b) in blocks.enumerated() {
            let mid = (b.from+b.to)/2,put = max(0.012+0.01*Double(k),b.from-0.1),cut = max(put+0.02,b.from-0.066),paint = max(cut+0.015,b.from-0.036)
            add(.shot,k,put,mid);add(.colour,k,paint,mid)
            if k<blocks.count-1 {add(.trim,k,cut,b.to)}
            if b.trick {add(.trick,k,max(paint+0.008,b.from-0.022),mid)}
            if b.join {add(.join,k,max(paint+0.012,b.from-0.01),b.from)}
        }
        for (k,t) in titles.enumerated() {add(.title,k,max(0.045,t.from-0.01),(t.from+t.to)/2)}
        for (k,s) in songs.enumerated() {add(.music,k,max(0.03,s.from-0.018),(s.from+s.to)/2)}
        items.sort{$0.p<$1.p}
        tools = [.shot,.trim,.colour,.join,.title,.music].filter{k in items.contains{$0.kind==k}}
        hands = [Touch(x:-30,y:250,tint:Shade.copper),Touch(x:430,y:300,tint:Shade.head)]
        touches = [Touch(x:337,y:150,tint:Shade.gold),Touch(x:64,y:150,tint:Shade.sound),Touch(x:190,y:120,tint:.white),Touch(x:215,y:150,shown:0,tint:.white)]
        players = (0..<3).map{_ in Player()};rings = [];turn = -1;ready = false;held = -1;picked = nil
        menu = 0;menuOpen = false;on = [];power = [Double](repeating:0,count:6);card = 0;sound = false
        sliders = Fingers.plainSliders;switches = [false,true];switched = [0,1];zoom = 1;sx = 201;sy = 70;turnBy = -0.08;grown = 1;gripped = false
    }
    // Things that lie close together become one, and only a few are left.
    private static func packed(_ all:[(from:Double,to:Double,text:String)],_ most:Int,_ least:Double)->[(from:Double,to:Double,text:String)] {
        var r:[(from:Double,to:Double,text:String)] = []
        for x in all.map({(from:max(0,$0.from),to:min(1,$0.to),text:$0.text)}).filter({$0.to>$0.from}).sorted(by:{$0.from<$1.from}) {
            if let l = r.last,x.from<l.to+0.005 {r[r.count-1].to = max(l.to,x.to)} else {r.append(x)}
        }
        while r.count>most {
            let i = (0..<r.count-1).min{r[$0+1].from-r[$0].to<r[$1+1].from-r[$1].to}!
            r[i].to = r[i+1].to;r.remove(at:i+1)
        }
        // Wide enough to be seen, as far as the neighbours allow.
        for i in r.indices {
            let low = i==0 ? 0:r[i-1].to+0.005,high = i==r.count-1 ? 1:r[i+1].from-0.005
            if r[i].to-r[i].from<least {r[i].to = min(high,r[i].from+least);r[i].from = max(low,min(r[i].from,r[i].to-least))}
        }
        return r
    }
    func finish() {want = 1;mode = .finish;since = clock}
    func stop() {mode = .stopped;since = clock}
    // Until the pictures of the film are ready, one picture of the recording stands for all of them.
    func first(_ i:UIImage?) {
        guard shots.isEmpty,let c = i?.cgImage else {return}
        let w = Double(c.width),h = Double(c.height),cw = min(w,h*aspect),ch = min(h,w/aspect)
        guard let cut = c.cropping(to:CGRect(x:(w-cw)/2,y:(h-ch)/2,width:cw,height:ch)),let grey = Fingers.greyed(cut) else {return}
        give([Shot(at:0,colour:cut,grey:grey)])
    }
    func give(_ all:[Shot]) {
        guard !all.isEmpty else {return}
        shots = all.map{($0.at,Image(decorative:$0.colour,scale:1),Image(decorative:$0.grey,scale:1))}
        let h = rows.h,tile = h*aspect
        strips = blocks.map {b in
            let size = CGSize(width:(b.to-b.from)*Fingers.wide+Fingers.spare,height:h),f = UIGraphicsImageRendererFormat();f.scale = 3;f.opaque = true
            func strip(_ grey:Bool)->Image {
                Image(uiImage:UIGraphicsImageRenderer(size:size,format:f).image {_ in
                    var x = 0.0
                    while x<size.width {
                        let at = b.from+(b.to-b.from)*min(1,(x+tile/2)/size.width),s = all.min{abs($0.at-at)<abs($1.at-at)}!
                        UIImage(cgImage:grey ? s.grey:s.colour).draw(in:CGRect(x:x,y:0,width:tile+0.5,height:h));x += tile
                    }
                })
            }
            return Strip(colour:strip(false),grey:strip(true))
        }
    }

    // MARK: places
    private func px(_ f:Double)->Double {Fingers.left+f*Fingers.wide}
    private var rows:(t:Double,v:Double,h:Double,m:Double,end:Double) {
        let v = titles.isEmpty ? 336.0:364,end = 452.0,h = (songs.isEmpty ? end:420)-v
        return (336,v,h,426,end)
    }
    private func toolX(_ k:Kind)->Double {201+(Double(tools.firstIndex(of:k) ?? 0)-Double(tools.count-1)/2)*48}
    private func level(_ i:Item)->Double {let r = rows;return switch i.kind {case .title:r.t+11;case .music:r.m+13;case .trick:r.v+r.h-11;default:r.v+r.h/2}}
    private static func slider(_ i:Int)->Double {80+Double(i)*48}
    private static func tile(_ i:Int)->(Double,Double) {(312+Double(i%2)*50,82+Double(i/2)*69)}
    private static func mix(_ a:Double,_ b:Double,_ k:Double)->Double {a+(b-a)*k}
    private static func soft(_ t:Double)->Double {t*t*(3-2*t)}
    private static func clamp(_ v:Double,_ a:Double,_ b:Double)->Double {max(a,min(b,v))}
    private func near(_ a:Double,_ b:Double,_ step:Double)->Double {a+Fingers.clamp(b-a,-step,step)}
    private func placed(_ kind:Kind,_ k:Int)->Item? {items.first{$0.kind==kind && $0.k==k}}

    // MARK: movement
    // Without movement: the state that belongs to this progress, at once.
    func still(_ v:Double) {
        calm = true;p = mode == .finish ? 1:v;for i in items.indices {items[i].a = p>=items[i].p ? 1:0;items[i].ox = 0;items[i].oy = 0}
        menu = 1;alive = 0;ending = mode == .run ? 0:1;turn = -1;swap = 1
    }
    func step(_ now:Date) {
        calm = false
        guard let was = last else {last = now;return}
        let dt = min(0.1,now.timeIntervalSince(was));guard dt>0.001 else {return}
        last = now;clock += dt
        if mode != .stopped {
            let old = p;p += max(0,want-p)*min(1,dt*(mode == .finish ? 9:5));if want-p<0.0005 {p = max(p,want)}
            pace += ((p-old)/dt-pace)*min(1,dt*3)
        }
        let n = items.firstIndex{$0.p>p} ?? items.count
        if n != turn {turn = n;turned = clock;ready = false}
        // A quick export makes the pieces quicker too.
        let lasting = 0.4*Fingers.clamp(0.035/max(pace,0.0001),0.3,1)
        for i in items.indices {
            let there = p>=items[i].p
            if there,items[i].a==0 {
                if held==i,mode == .run {
                    let h = hands[i%2],y = level(items[i]);items[i].ox = Fingers.clamp(h.x-items[i].x,-60,60);items[i].oy = Fingers.clamp(h.y-22-y,-60,60)
                    rings.append(Ring(x:items[i].x,y:y,t:clock,tint:h.tint))
                } else {items[i].ox = 0;items[i].oy = -12}
            }
            if there {items[i].a = min(1,items[i].a+dt/lasting)}
        }
        rings.removeAll{clock-$0.t>0.45}
        let moving = mode == .run || (mode == .finish && clock-since<1.1)
        alive = near(alive,moving ? 1:0,dt*4)
        if !moving {ending = min(1,ending+dt/0.4)}
        show(dt,moving)
        lay(dt,n)
        // The picture on the preview changes with a short fade.
        if !shots.isEmpty {
            let i = shots.lastIndex{$0.at<=p+0.0001} ?? 0,k = mode == .finish && !moving ? 0:i
            if k != seen {before = seen;seen = k;swap = 0}
            swap = min(1,swap+dt/0.35)
        }
    }
    // Two hands on the timeline: one brings the next thing, the other gets the one after it ready.
    private func lay(_ dt:Double,_ n:Int) {
        let quick = Fingers.clamp(5/max(0.05,0.035/max(pace,0.0001)),10,17)
        for i in hands.indices {
            var h = hands[i],to = (h.x,h.y),w = quick
            if mode == .finish {
                let f = clock*4+Double(i)*Double.pi;to = (201+cos(f)*70,392+sin(f)*34);h.press = 1
            } else if mode == .run,n<items.count {
                let q = items[n]
                if i==n%2 {
                    let was = n>0 ? items[n-1].p:0,part = (p-was)/max(0.0001,q.p-was)
                    if (q.p-p)/max(pace,1e-6)<1 || part>0.9 {ready = true}
                    if ready {to = (q.x+sin(clock*3.1)*4,level(q)+22+sin(clock*4.3)*4-(1-Fingers.clamp(part,0,1))*10);held = n}
                    else if clock-turned<0.65 {to = start(q.kind)}
                    else {to = (201+140*sin(clock*1.2),404+30*sin(clock*2.4+0.7));held = n}
                    h.press = 1
                } else {
                    let z = n+1<items.count ? items[n+1]:q,laid = blocks.indices.filter{(placed(.shot,$0)?.a ?? 0)==1}
                    if !laid.isEmpty,(z.p-p)/max(pace,1e-6)>3 {
                        // There is clock, so it taps the shots that already stand.
                        let m = Int(clock/1.3),k = laid[(m*7+3)%laid.count],f = clock/1.3-Double(m)
                        to = (px((blocks[k].from+blocks[k].to)/2),rows.v+rows.h/2);w = 9;h.press = f>0.55 && f<0.75 ? 1:0
                        if h.press>0,picked?.n != m {picked = (k,m,clock);rings.append(Ring(x:h.x,y:h.y,t:clock,tint:h.tint))}
                    } else {to = start(z.kind);h.press = hypot(h.x-to.0,h.y-to.1)<14 ? 1:0}
                }
            }
            // A spring solved exactly, so it is steady however long a step is.
            func pull(_ x:inout Double,_ v:inout Double,_ t:Double) {let d = x-t,s = v+w*d,e = exp(-w*dt);x = t+(d+s*dt)*e;v = (v-w*s*dt)*e}
            pull(&h.x,&h.vx,to.0);pull(&h.y,&h.vy,to.1);hands[i] = h
        }
    }
    private func start(_ k:Kind)->(Double,Double) {k == .trick ? (337,24):(toolX(k),304)}

    // MARK: the show
    private func show(_ dt:Double,_ moving:Bool) {
        menu = near(menu,menuOpen ? 1:0,dt*5.5);card = near(card,sound ? 1:0,dt*5)
        for i in power.indices {power[i] = near(power[i],on.contains(i) ? 1:0,dt*6)}
        for i in switched.indices {switched[i] = near(switched[i],switches[i] ? 1:0,dt*7)}
        if mode == .finish {
            for i in touches.indices {
                let f = clock*4+Double(i)*Double.pi/2+0.5,e = 1-exp(-dt*9)
                touches[i].x += (201+cos(f)*92-touches[i].x)*e;touches[i].y += (132+sin(f)*92-touches[i].y)*e;touches[i].press = 1;touches[i].shown = 1
            }
            return
        }
        guard moving else {return}
        let quick = Fingers.clamp(0.95+pace*5,1,2)
        for (i,l) in players.enumerated() {
            if l.now==nil {
                if l.list.isEmpty {l.list = script(i,l.round);l.round += 1}
                let m = l.list.removeFirst();l.now = m;l.u = 0;l.from = (touches[i].x,touches[i].y)
                if i==2 {
                    if let s = m.second,touches[3].shown<0.05 {touches[3].x = s.0;touches[3].y = s.1}
                    l.second = (touches[3].x,touches[3].y)
                }
                if m.tap {
                    rings.append(Ring(x:touches[i].x,y:touches[i].y,t:clock,tint:touches[i].tint))
                    if m.second != nil {rings.append(Ring(x:touches[3].x,y:touches[3].y,t:clock,tint:touches[3].tint))}
                }
            }
            guard let m = l.now else {continue}
            l.u = min(1,l.u+dt*quick/m.t);let e = Fingers.soft(l.u)
            if let to = m.to {touches[i].x = Fingers.mix(l.from.0,to.0,e);touches[i].y = Fingers.mix(l.from.1,to.1,e)}
            touches[i].press = near(touches[i].press,m.press ? 1:0,dt*12)
            if i==2 {
                if let s = m.second {touches[3].x = Fingers.mix(l.second.0,s.0,e);touches[3].y = Fingers.mix(l.second.1,s.1,e)}
                touches[3].shown = near(touches[3].shown,m.second==nil ? 0:1,dt*7);touches[3].press = touches[2].press
            }
            m.on?(e);if l.u>=1 {m.end?();l.now = nil}
        }
    }
    private func script(_ who:Int,_ n:Int)->[Move] {
        func go(_ to:(Double,Double),_ t:Double = 0.38)->Move {Move(to:to,t:t)}
        func tap(_ at:(Double,Double),_ f:@escaping ()->Void)->[Move] {[go(at),Move(to:at,t:0.15,press:true,tap:true,end:f)]}
        func rest(_ t:Double)->Move {Move(t:t)}
        let mix = Fingers.mix
        switch who {
        case 0:     // opens the menu, turns effects on and off, closes it
            var r = tap((337,24)) {[unowned self] in menuOpen = true}+[rest(0.25)]
            for e in [n*2%6,(n*2+3)%6,(n*2+1)%6] {
                r += tap(Fingers.tile(e)) {[unowned self] in if on.contains(e) {on.removeAll{$0==e}} else {on = Array(on.suffix(1))+[e]}}+[rest(0.55)]
            }
            return r+tap((337,24)) {[unowned self] in menuOpen = false}+[rest(0.7)]
        case 1:     // moves sliders, taps the switch, turns to the other card
            let k = n%2;var r:[Move] = []
            for j in [n%3,(n+1)%3] {
                let a = sliders[k][j],b = a>0.5 ? 0.12+0.1*Double(j):0.95-0.1*Double(j),y = Fingers.slider(j)
                r += [go((24+81*a,y)),Move(to:(24+81*b,y),t:0.6,press:true,tap:true,on:{[unowned self] u in sliders[k][j] = mix(a,b,u)}),rest(0.12)]
            }
            r += tap((94,228)) {[unowned self] in switches[k].toggle()}+[rest(0.2)]
            return r+tap((k==1 ? 37:85,26)) {[unowned self] in sound = k==0}+[rest(0.3)]
        default:    // two fingers bring the picture closer, then move and turn a title
            let z0 = zoom,z:Double = n%2==1 ? 1:1.45,a:Double = z>z0 ? 14:52,b = 66-a,x0 = sx,y0 = sy,k0 = turnBy,s0 = grown
            let places:[(Double,Double)] = [(191,142),(212,108),(195,60),(209,150)],turns:[Double] = [0.14,-0.12,0.08,-0.08],sizes:[Double] = [1.25,0.9,1.1,1]
            let (x1,y1) = places[n%4],k1 = turns[n%4],s1 = sizes[n%4],tilt:Double = k1<0 ? 1:-1
            let one:(Double,Double) = (x1-20,y1+(tilt>0 ? 16:-10)),two:(Double,Double) = (x1+30,y1+(tilt>0 ? -14:12))
            var r:[Move] = [
                Move(to:(201-a*0.6,132+a),second:(201+a*0.6,132-a),t:0.35),
                Move(to:(201-b*0.6,132+b),second:(201+b*0.6,132-b),t:0.75,press:true,tap:true,on:{[unowned self] u in zoom = mix(z0,z,u)}),rest(0.15)]
            r += [
                go((x0,y0),0.35),
                Move(to:(x1,y1),t:0.65,press:true,tap:true,on:{[unowned self] u in gripped = true;sx = mix(x0,x1,u);sy = mix(y0,y1,u)}),
                Move(to:(x1-14,y1+8),second:(x1+22,y1-6),t:0.2,press:true),
                Move(to:one,second:two,t:0.55,press:true,on:{[unowned self] u in turnBy = mix(k0,k1,u);grown = mix(s0,s1,u)},end:{[unowned self] in gripped = false}),
                rest(0.35)]
            return r
        }
    }

    // MARK: drawing
    private typealias Pen = GraphicsContext
    private func box(_ x:Double,_ y:Double,_ w:Double,_ h:Double,_ r:Double)->Path {Path(roundedRect:CGRect(x:x,y:y,width:max(0,w),height:h),cornerRadius:min(r,max(0,w)/2))}
    private func dot(_ x:Double,_ y:Double,_ r:Double)->Path {Path(ellipseIn:CGRect(x:x-r,y:y-r,width:2*r,height:2*r))}
    private func write(_ c:Pen,_ s:String,_ x:Double,_ y:Double,_ size:Double,_ tint:Color,_ w:Font.Weight = .semibold,_ a:UnitPoint = .center) {
        c.draw(Text(s).font(.system(size:size,weight:w)).foregroundStyle(tint),at:CGPoint(x:x,y:y),anchor:a)
    }
    private func sign(_ c:Pen,_ k:Kind,_ x:Double,_ y:Double,_ size:Double,_ tint:Color) {
        let n = switch k {case .shot:"film";case .trim:"scissors";case .colour:"drop.halffull";case .join:"arrowtriangle.right.and.line.vertical.and.arrowtriangle.left.fill";case .title:"textformat";case .music:"music.note";case .trick:"sparkle"}
        c.draw(Text(Image(systemName:n)).font(.system(size:size,weight:.semibold)).foregroundStyle(tint),at:CGPoint(x:x,y:y))
    }
    func draw(_ context:GraphicsContext,_ size:CGSize) {
        var c = context
        let k = min(size.width/Fingers.width,size.height/Fingers.height)
        c.translateBy(x:(size.width-Fingers.width*k)/2,y:(size.height-Fingers.height*k)/2);c.scaleBy(x:k,y:k)
        var g = c;if mode == .stopped {g.opacity = Fingers.mix(1,0.38,ending)}
        preview(g)
        var side = g;if mode == .finish {side.opacity = 1-ending}
        if side.opacity>0 {panels(side);shelf(side)}
        timeline(g)
        if mode == .finish,ending>0 {
            var o = c;let e = Fingers.soft(ending),s = calm ? 1:Fingers.mix(0.6,1,e)*(1+0.25*sin(ending*Double.pi))
            o.opacity = e;o.translateBy(x:201,y:132);o.scaleBy(x:s,y:s);o.fill(dot(0,0,36),with:.color(Shade.copper))
            o.draw(Text(Image(systemName:"checkmark")).font(.system(size:32,weight:.bold)).foregroundStyle(Color(red:0.1,green:0.06,blue:0.04)),at:.zero)
        }
        guard !calm else {return}
        for r in rings {let e = (clock-r.t)/0.45;var o = c;o.opacity = max(0,1-e)*alive;o.stroke(dot(r.x,r.y,8+e*24),with:.color(r.tint),lineWidth:2)}
        for t in touches {finger(c,t,t.shown)}
        for i in hands.indices.reversed() {
            let h = hands[i];finger(c,h,1)
            if mode == .run,turn>=0,turn<items.count,i==turn%2,held==turn {carried(c,items[turn],h.x,h.y-22)}
        }
    }
    private func finger(_ c:Pen,_ t:Touch,_ shown:Double) {
        let a = shown*alive;guard a>0.01 else {return}
        var o = c;o.translateBy(x:t.x,y:t.y);let s = Fingers.mix(1.25,0.92,t.press);o.scaleBy(x:s,y:s)
        o.opacity = a*Fingers.mix(0.22,0.5,t.press);o.fill(dot(0,0,17),with:.color(t.tint))
        o.opacity = a*Fingers.mix(0.45,0.95,t.press);o.fill(dot(0,0,10),with:.color(t.tint))
        o.opacity = a*0.55;o.stroke(dot(0,0,17.6),with:.color(.black),lineWidth:1.2)
    }
    private func carried(_ c:Pen,_ i:Item,_ x:Double,_ y:Double) {
        if i.kind == .shot {
            let r = CGRect(x:x-23,y:y-19,width:46,height:38);var o = c;o.clip(to:box(r.minX,r.minY,46,38,7));o.fill(Path(r),with:.color(Shade.key))
            if let s = picture(at:blocks[i.k].from+0.001) {fill(o,s.grey,r)}
            c.stroke(box(r.minX,r.minY,46,38,7),with:.color(Shade.head),lineWidth:1.5);return
        }
        let (back,front):(Color,Color) = switch i.kind {case .title:(Shade.goldDark,Shade.gold);case .music:(Shade.soundDark,Shade.sound);case .join:(Shade.head,Color(red:0.16,green:0.1,blue:0.07));case .trick:(Shade.copper,.black);default:(Shade.glow,Shade.head)}
        c.fill(box(x-16,y-16,32,32,9),with:.color(back));c.stroke(box(x-16,y-16,32,32,9),with:.color(.black),lineWidth:1.5);sign(c,i.kind,x,y,14,front)
    }
    private func picture(at f:Double)->(at:Double,colour:Image,grey:Image)? {shots.min{abs($0.at-f)<abs($1.at-f)}}
    // The picture covers the whole place, what sticks out is cut by the clip of the caller.
    private func fill(_ c:Pen,_ i:Image,_ r:CGRect,_ zoom:Double = 1,_ dx:Double = 0) {
        let w = max(r.width,r.height*aspect)*zoom,h = w/aspect;c.draw(i,in:CGRect(x:r.midX-w/2+dx,y:r.midY-h/2,width:w,height:h))
    }
    private static let grain:Image = {
        let f = UIGraphicsImageRendererFormat();f.scale = 2
        return Image(uiImage:UIGraphicsImageRenderer(size:CGSize(width:160,height:270),format:f).image {g in
            for i in 0..<1600 {UIColor(white:i%2==0 ? 0:1,alpha:0.5).setFill();let d = Double(i);g.fill(CGRect(x:(d*73.13).truncatingRemainder(dividingBy:160),y:(d*127.7+d*d*0.37).truncatingRemainder(dividingBy:270),width:1.3,height:1.3))}
        })
    }()
    // Effects are only moved, grown and half clear copies, so they cost little.
    private func painted(_ c:Pen,_ r:CGRect,_ s:(at:Double,colour:Image,grey:Image),_ e:[Double],_ zoom:Double,_ small:Bool) {
        let z = zoom*(1+0.16*e[4]*(small ? 1.5:0.5+0.5*sin(clock*5))),m = small ? 3.0:6
        func copy(_ i:Image,_ a:Double,_ dx:Double = 0) {guard a>0 else {return};var o = c;o.opacity *= a;fill(o,i,r,z,dx)}
        copy(s.colour,1);copy(s.grey,e[3])
        if e[5]>0 {
            copy(s.colour,0.4*e[5],-m);copy(s.colour,0.3*e[5],m);var o = c;o.opacity *= 0.2*e[5]
            o.fill(Path(r),with:.linearGradient(Gradient(colors:[.red,.clear,.cyan]),startPoint:CGPoint(x:r.minX,y:r.minY),endPoint:CGPoint(x:r.maxX,y:r.maxY)))
        }
        if e[1]>0 {var o = c;o.opacity *= 0.5*e[1];let j = small ? 0:Double(Int(clock*12)%4);o.draw(Fingers.grain,in:CGRect(x:r.minX-j*3,y:r.minY-j*2,width:160,height:270))}
        if e[0]>0 {var o = c;o.opacity *= e[0]*(small ? 0.45:0.65*pow(max(0,sin(clock*4)),6));o.fill(Path(r),with:.color(.white))}
        if e[2]>0 {let q = r.height*0.13*e[2];c.fill(Path(CGRect(x:r.minX,y:r.minY,width:r.width,height:q)),with:.color(.black));c.fill(Path(CGRect(x:r.minX,y:r.maxY-q,width:r.width,height:q)),with:.color(.black))}
    }
    private func preview(_ base:Pen) {
        let room = CGRect(x:129,y:4,width:144,height:256),h = min(256,144/aspect),r = CGRect(x:129,y:132-h/2,width:144,height:h),edge = box(129,4,144,256,14)
        let playing = !calm && !(mode == .finish && ending>0)
        var c = base;c.clip(to:edge);c.fill(Path(room),with:.color(Shade.card))
        let shown = shots.isEmpty ? nil:(calm ? shots[mode == .finish ? 0:(shots.lastIndex{$0.at<=p+0.0001} ?? 0)]:shots[max(0,min(seen,shots.count-1))])
        let painting = playing ? power:[0,0,0,0,0,0]
        if let s = shown {
            // A film lying on its side leaves room above and below: the same picture lies there, darker.
            if h<250 {var o = c;o.opacity *= 0.28;fill(o,s.colour,room)}
            c.clip(to:Path(r))
            if !calm,swap<1,before>=0,before<shots.count {painted(c,r,shots[before],painting,playing ? zoom:1,false)}
            var o = c;if !calm,before>=0 {o.opacity *= swap};painted(o,r,s,painting,playing ? zoom:1,false)
        }
        guard playing,shown != nil else {base.stroke(edge,with:.color(Shade.line),lineWidth:1);return}
        let s = sliders[0]
        func veil(_ a:Double,_ t:Color) {var o = c;o.opacity *= a;o.fill(Path(r),with:.color(t))}
        veil(abs(s[0]-0.5)*0.55,s[0]>0.5 ? .white:.black);veil(abs(s[1]-0.45)*0.5,s[1]>0.45 ? .orange:.blue)
        var o = c;o.opacity *= s[2];o.fill(Path(r),with:.radialGradient(Gradient(colors:[.clear,.black.opacity(0.9)]),center:CGPoint(x:r.midX,y:r.midY),startRadius:h*0.23,endRadius:h*0.6))
        var t = base;t.clip(to:edge);t.translateBy(x:sx,y:sy);t.rotate(by:.radians(turnBy));t.scaleBy(x:grown,y:grown)
        let text = t.resolve(Text("Zmora").font(.system(size:24,weight:.heavy)).foregroundStyle(Color.white)),w = text.measure(in:CGSize(width:300,height:60))
        t.draw(text,at:.zero)
        if gripped {t.stroke(Path(CGRect(x:-w.width/2-6,y:-w.height/2-2,width:w.width+12,height:w.height+4)),with:.color(Shade.head),style:StrokeStyle(lineWidth:1.3,dash:[4,3]))}
        base.stroke(edge,with:.color(Shade.line),lineWidth:1)
    }
    private func panels(_ c:Pen) {
        let turn = Fingers.soft(card)
        c.fill(box(10,4,109,256,14),with:.color(Shade.card));c.fill(box(16,12,97,28,9),with:.color(Shade.panel));c.fill(box(17+41*turn,13,41+13*turn,26,8),with:.color(Shade.glow))
        write(c,tr("Kolor"),37.5,26,11.5,card<0.5 ? Shade.head:Shade.faint);write(c,tr("Dźwięk"),85,26,11.5,card>=0.5 ? Shade.head:Shade.faint)
        var inside = c;inside.clip(to:box(10,44,109,212,10))
        for q in 0...1 {
            let dx = (Double(q)-turn)*109;guard abs(dx)<108.5 else {continue}
            var o = inside;o.translateBy(x:dx,y:0);let tint = q==1 ? Shade.sound:Shade.copper
            for (i,n) in [[tr("Światło",en:"Light"),tr("Ciepło",en:"Warmth"),tr("Winieta")],[tr("Film"),tr("Muzyka"),tr("Głos",en:"Voice")]][q].enumerated() {
                let y = Fingers.slider(i),v = sliders[q][i]
                write(o,n,24,y-17,11.5,Shade.ink,.medium,.leading);o.fill(box(24,y-2,81,4,2),with:.color(Shade.line));o.fill(box(24,y-2,81*v,4,2),with:.color(tint));o.fill(dot(24+81*v,y,7),with:.color(.white))
            }
            let a = switched[q];write(o,q==1 ? tr("Wiatr"):tr("Płynnie",en:"Smooth"),24,228,11.5,Shade.ink,.medium,.leading)
            o.fill(box(78,218,32,20,10),with:.color(Color(white:0.29)));var l = o;l.opacity *= a;l.fill(box(78,218,32,20,10),with:.color(tint));o.fill(dot(88+12*a,228,8),with:.color(.white))
        }
        let m = Fingers.soft(menu)
        c.fill(box(283,4,109,38,12),with:.color(m>0.5 ? Shade.glow:Shade.card));write(c,tr("Efekty"),329,23,13,m>0.5 ? Shade.head:Shade.ink)
        var arrow = c;arrow.translateBy(x:370,y:23);arrow.scaleBy(x:1,y:1-2*m);var v = Path();v.move(to:CGPoint(x:-4,y:-2));v.addLine(to:CGPoint(x:0,y:2));v.addLine(to:CGPoint(x:4,y:-2))
        arrow.stroke(v,with:.color(Shade.faint),style:StrokeStyle(lineWidth:2,lineCap:.round,lineJoin:.round))
        guard m>0 else {return}
        var o = c;o.opacity *= m;o.translateBy(x:337,y:46);o.scaleBy(x:Fingers.mix(0.8,1,m),y:Fingers.mix(0.55,1,m));o.translateBy(x:-337,y:-46)
        o.fill(box(283,46,109,214,14),with:.color(Shade.card));let s = picture(at:p)
        for (i,n) in Fingers.effects.enumerated() {
            let (x,y) = Fingers.tile(i),lit = calm ? 0:power[i],r = CGRect(x:-21,y:-26,width:42,height:42),edge = box(-21,-26,42,42,9)
            var t = o;t.translateBy(x:x,y:y);let q = 1-0.08*sin(lit*Double.pi);t.scaleBy(x:q,y:q)
            var inner = t;inner.clip(to:edge);inner.fill(edge,with:.color(Shade.key));if let s {painted(inner,r,s,(0..<6).map{$0==i ? 1:0},1,true)}
            var rim = t;rim.opacity *= lit;rim.stroke(edge,with:.color(Shade.copper),lineWidth:2.5);write(o,n,x,y+26,11,lit>0.5 ? Shade.head:Shade.faint,.medium)
        }
    }
    private func shelf(_ c:Pen) {
        let now = !calm && mode == .run && turn>=0 && turn<items.count ? items[turn].kind:nil
        for t in tools {
            let x = toolX(t),b = box(x-18,282,36,36,10);c.fill(b,with:.color(t==now ? Shade.glow:Shade.card))
            if t==now {c.stroke(b,with:.color(Shade.copper),lineWidth:1.5)};sign(c,t,x,300,15,t==now ? Shade.head:Color(white:0.54))
        }
    }
    private func put(_ c:Pen,_ i:Item?,_ x:Double,_ y:Double,_ f:(Pen)->Void) {
        guard let i,i.a>0 else {return}
        let e = 1-pow(1-i.a,3),s = calm ? 1:1+0.1*sin(i.a*Double.pi)
        var o = c;o.opacity *= min(1,i.a*3);o.translateBy(x:x+i.ox*(1-e),y:y+i.oy*(1-e));o.scaleBy(x:s,y:s);o.translateBy(x:-x,y:-y);f(o)
    }
    private func timeline(_ c:Pen) {
        let r = rows,head = px(p),wide = Fingers.wide,last = blocks.count-1
        for (k,b) in blocks.enumerated() {
            let x = px(b.from)+1,w0 = (b.to-b.from)*wide-2,cut = placed(.trim,k)?.a ?? 1,w = w0+(k<last ? Fingers.spare*(1-Fingers.soft(cut)):0),paint = placed(.colour,k)?.a ?? 0
            put(c,placed(.shot,k),x+w/2,r.v+r.h/2) {o in
                let edge = box(x,r.v,w,r.h,7);o.fill(edge,with:.color(Shade.key));guard k<strips.count else {return}
                var i = o;i.clip(to:edge);let place = CGRect(x:x,y:r.v,width:w0+2+Fingers.spare,height:r.h)
                i.draw(strips[k].grey,in:place);if paint>0 {i.opacity *= paint;i.draw(strips[k].colour,in:place)}
            }
            if k<last,cut>0,cut<1,!calm {var o = c;o.opacity *= 1-cut;o.fill(box(x+w0+2,r.v+cut*26,Fingers.spare-3,r.h,4),with:.color(Color(white:0.47)))}
        }
        for (k,s) in songs.enumerated() {
            let x = px(s.from)+1,w = (s.to-s.from)*wide-2,loud = calm ? 1:0.35+0.9*sliders[1][1]
            put(c,placed(.music,k),x+w/2,r.m+13) {o in
                o.fill(box(x,r.m,w,26,6),with:.color(Shade.soundDark));var bars = Path(),j = 5.0
                while j<w-4 {let h = 3+8*loud*abs(sin(j*0.31+Double(k))*sin(j*0.083+1));bars.addRect(CGRect(x:x+j,y:r.m+13-h,width:2,height:2*h));j += 4}
                o.fill(bars,with:.color(Shade.sound))
            }
        }
        for (k,t) in titles.enumerated() {
            let x = px(t.from)+1,w = (t.to-t.from)*wide-2
            put(c,placed(.title,k),x+w/2,r.t+11) {o in
                let edge = box(x,r.t,w,22,6);o.fill(edge,with:.color(Shade.goldDark));var i = o;i.clip(to:edge)
                let s = i.resolve(Text(t.text).font(.system(size:11.5,weight:.semibold)).foregroundStyle(Shade.gold)),long = s.measure(in:CGSize(width:2000,height:22)).width
                // A long text on a short piece would be only a scrap of a word.
                if long>1.5*w {sign(i,.title,x+w/2,r.t+11,12,Shade.gold);return}
                i.draw(s,at:CGPoint(x:long<w-8 ? x+w/2:x+6,y:r.t+11),anchor:long<w-8 ? .center:.leading)
            }
        }
        // In front of the line the film still waits, so it is darker.
        let top = titles.isEmpty ? r.v:r.t
        if p<1 {c.fill(Path(CGRect(x:head,y:top-1,width:Fingers.left+wide-head+Fingers.spare+2,height:r.end-top+2)),with:.color(Color(white:0.086).opacity(0.52)))}
        func empty(_ i:Item?,_ from:Double,_ to:Double,_ y:Double,_ h:Double) {
            let a = 1-(i?.a ?? 0);guard a>0 else {return}
            var o = c;o.opacity *= a;o.stroke(box(px(from)+1.5,y+0.5,(to-from)*wide-3,h-1,6),with:.color(Color(white:0.29)),style:StrokeStyle(lineWidth:1,dash:[4,4]))
        }
        for (k,b) in blocks.enumerated() {empty(placed(.shot,k),b.from,b.to,r.v,r.h)}
        for (k,t) in titles.enumerated() {empty(placed(.title,k),t.from,t.to,r.t,22)}
        for (k,s) in songs.enumerated() {empty(placed(.music,k),s.from,s.to,r.m,26)}
        for (k,b) in blocks.enumerated() {
            let x = px(b.from),y = r.v+r.h/2,mid = px((b.from+b.to)/2),low = r.v+r.h-11
            put(c,placed(.join,k),x,y) {o in o.fill(box(x-10,y-10,20,20,6),with:.color(Shade.head));sign(o,.join,x,y,9,Color(red:0.16,green:0.1,blue:0.07))}
            put(c,placed(.trick,k),mid,low) {o in o.fill(dot(mid,low,8),with:.color(Shade.copper));sign(o,.trick,mid,low,9,.black)}
        }
        if let q = picked,mode == .run,!calm,clock-q.t<1.1,q.k<blocks.count {let b = blocks[q.k];c.stroke(box(px(b.from)+2,r.v+1,(b.to-b.from)*wide-4,r.h-2,6),with:.color(Shade.copper),lineWidth:2.5)}
        let off = mode == .stopped
        c.fill(box(Fingers.left,r.end+10,wide,4,2),with:.color(Shade.key));c.fill(box(Fingers.left,r.end+10,wide*p,4,2),with:.color(off ? Shade.faint:Shade.copper))
        if p<1 {let t = off ? Shade.faint:Shade.head;c.fill(box(head-1.25,top-6,2.5,r.end-top+20,1.2),with:.color(t));c.fill(dot(head,top-7,4.5),with:.color(t))}
    }

    // MARK: pictures of the finished film
    // Taken before the export starts, so the two never ask for the decoder at once. Small, and only for as long as it is worth waiting.
    static func pictures(_ movie:Movie,_ long:Double,most:Int = 14,wait:Double = 2.5) async->[Shot] {
        let v = movie.video.mutableCopy() as! AVMutableVideoComposition,full = v.renderSize,k = 480/max(full.width,full.height)
        v.renderSize = CGSize(width:(full.width*k/2).rounded()*2,height:(full.height*k/2).rounded()*2)
        let g = AVAssetImageGenerator(asset:movie.asset);g.videoComposition = v
        let n = max(4,min(most,Int(long*2))),began = Date();g.requestedTimeToleranceBefore = time(0.2);g.requestedTimeToleranceAfter = time(0.2)
        var all:[Shot] = []
        // Every second one first, so a slow film is still covered to its end.
        for i in Array(stride(from:0,to:n,by:2))+Array(stride(from:1,to:n,by:2)) {
            guard !Task.isCancelled,all.count<2 || Date().timeIntervalSince(began)<wait else {break}
            let f = (Double(i)+0.3)/Double(n)
            if let c = try? await g.image(at:time(f*long)).image,let grey = greyed(c) {all.append(Shot(at:Double(i)/Double(n),colour:c,grey:grey))}
        }
        return all.sorted{$0.at<$1.at}
    }
    private static func greyed(_ i:CGImage)->CGImage? {
        guard let c = CGContext(data:nil,width:i.width,height:i.height,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else {return nil}
        let r = CGRect(x:0,y:0,width:i.width,height:i.height);c.draw(i,in:r);c.setFillColor(gray:0.25,alpha:0.4);c.fill(r);return c.makeImage()
    }
}
struct FingersView:View {
    let fingers:Fingers,part:Double,over:Bool      // over: finished or stopped, so the movement ends soon
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var quiet = false
    @State private var hot = FingersView.isHot
    @State private var saving = ProcessInfo.processInfo.isLowPowerModeEnabled
    private static var isHot:Bool {let t = ProcessInfo.processInfo.thermalState;return t == .serious || t == .critical}
    var body:some View {
        Group {
            if reduced || hot {Still(fingers:fingers,part:(part*200).rounded(.down)/200,over:over)}
            else {
                TimelineView(.animation(minimumInterval:saving ? 1.0/15:1.0/30,paused:quiet)) {t in
                    Canvas {c,s in fingers.step(t.date);fingers.draw(c,s)}
                }
            }
        }
        .accessibilityHidden(true).allowsHitTesting(false)
        .task(id:over) {quiet = false;if over {try? await Task.sleep(for:.seconds(2.5));if !Task.isCancelled {quiet = true}}}
        .onReceive(NotificationCenter.default.publisher(for:ProcessInfo.thermalStateDidChangeNotification).receive(on:DispatchQueue.main)) {_ in hot = FingersView.isHot}
        .onReceive(NotificationCenter.default.publisher(for:.NSProcessInfoPowerStateDidChange).receive(on:DispatchQueue.main)) {_ in saving = ProcessInfo.processInfo.isLowPowerModeEnabled}
    }
    // Drawn only when the progress has moved.
    private struct Still:View {
        let fingers:Fingers,part:Double,over:Bool
        var body:some View {Canvas {c,s in _ = over;fingers.still(part);fingers.draw(c,s)}}
    }
}
