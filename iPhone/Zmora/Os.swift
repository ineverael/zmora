import SwiftUI
import UIKit

private let tile = 48.0,band = 0.0,rulerHeight = 17.0,top = 20.0

// One shot on the timeline: a row of pictures, its number and its length.
private final class Block:UIView {
    // Very short pieces get smaller corners, or they would look like lenses.
    override func layoutSubviews() {super.layoutSubviews();layer.cornerRadius = min(8,bounds.width*0.3)}
    private var tiles:[Int:CALayer] = [:]
    private let badge = UILabel(),lasts = UILabel(),film = CALayer()
    private(set) var clip:Clip?
    override init(frame:CGRect) {
        super.init(frame:frame)
        backgroundColor = UIColor(Shade.key);layer.cornerRadius = 8;clipsToBounds = true
        layer.addSublayer(film)
        for l in [badge,lasts] {l.font = .monospacedDigitSystemFont(ofSize:10.5,weight:.semibold);l.textColor = UIColor(Shade.ink);l.backgroundColor = UIColor(Shade.card).withAlphaComponent(0.85);l.layer.cornerRadius = 5;l.clipsToBounds = true;l.textAlignment = .center;addSubview(l)}
        
        isAccessibilityElement = true;accessibilityTraits = .button
    }
    required init?(coder:NSCoder) {nil}
    func set(_ c:Clip,_ n:Int,_ on:Bool,_ panes:Int) {
        if clip?.path != c.path {for t in tiles.values {t.removeFromSuperlayer()};tiles = [:]}
        clip = c
        badge.text = "\(n+1)"+(panes>0 ? " ▦":"")+(c.erased.isEmpty ? "":" ✕");lasts.text = Say.number(c.length)+" s"
        let w = max(20,badge.intrinsicContentSize.width+10)
        badge.frame = CGRect(x:3,y:3,width:w,height:15);badge.isHidden = bounds.width<w+8
        lasts.frame = CGRect(x:3,y:tile-18,width:lasts.intrinsicContentSize.width+8,height:15);lasts.isHidden = bounds.width<lasts.intrinsicContentSize.width+14
        layer.borderWidth = on ? 2:0;layer.borderColor = UIColor(Shade.copper).cgColor
        accessibilityLabel = tr("Ujęcie \(n+1), \(Say.number(c.length)) s");accessibilityTraits = on ? [.button,.selected]:.button
    }
    // Fills only what is on the screen and returns the pictures still missing.
    func fill(_ low:Double,_ high:Double,_ pps:Double)->[Thumbs.Need] {
        guard let clip,high>low else {for t in tiles.values {t.removeFromSuperlayer()};tiles = [:];return []}
        let a = max(0,Int(low/tile)),b = min(Int(bounds.width/tile),Int(high/tile));guard a<=b else {return []}
        for k in tiles.keys where k<a || k>b {tiles.removeValue(forKey:k)?.removeFromSuperlayer()}
        var need:[Thumbs.Need] = []
        for k in a...b {
            let l = tiles[k] ?? {let l = CALayer();l.contentsGravity = .resizeAspectFill;l.masksToBounds = true;film.addSublayer(l);tiles[k] = l;return l}()
            l.frame = CGRect(x:Double(k)*tile,y:0,width:tile,height:tile)
            let at = min(clip.end-0.02,clip.source(at:min(clip.length,(Double(k)+0.5)*tile/pps)))
            // A group shows the photo of this moment. A photo is still, so any moment of its film will do.
            let n = clip.show.map{Thumbs.Need($0.photo(at),Still.middle,1)} ?? Thumbs.Need(clip.path,at,tile/pps*clip.speed)
            if let i = Thumbs.shared.get(n) {l.contents = i.cgImage} else {need.append(n)}
        }
        return need
    }
    var cover:Any? {tiles.min{$0.key<$1.key}?.value.contents}
}
// Music under the shots. Only the visible part of its sound is drawn, because a song can be very long.
private final class Song:UIView {
    // Very short pieces get smaller corners, or they would look like lenses.
    override func layoutSubviews() {super.layoutSubviews();layer.cornerRadius = min(8,bounds.width*0.3)}
    private final class Wave:UIView {
        var peaks:[Float] = [],source:(Double)->Double = {$0},gain = 1.0
        override func draw(_ r:CGRect) {
            UIColor(Shade.sound).withAlphaComponent(0.9).setFill()
            var x = 1.0
            while x<bounds.width {
                let k = Int(source(Double(frame.minX)+x)*Double(Waves.rate)),v = peaks.indices.contains(k) ? min(1,Double(peaks[k])*gain):0,h = max(1.5,v*Double(bounds.height-4))
                UIBezierPath(rect:CGRect(x:x,y:bounds.height-2-h,width:2,height:h)).fill();x += 3
            }
        }
    }
    private let wave = Wave(),name = UILabel()
    func redress() {wave.setNeedsDisplay()}
    private var path = ""
    override init(frame:CGRect) {
        super.init(frame:frame)
        backgroundColor = UIColor(Shade.soundDark);layer.cornerRadius = 8;clipsToBounds = true;wave.backgroundColor = .clear;wave.isUserInteractionEnabled = false
        name.font = .systemFont(ofSize:11,weight:.semibold);name.textColor = UIColor(Shade.ink)
        addSubview(wave);addSubview(name);isAccessibilityElement = true
    }
    required init?(coder:NSCoder) {nil}
    func set(_ l:Layer,_ pps:Double,_ on:Bool) {
        name.text = "♪ "+Picked.title(l.clip.path);layer.borderWidth = on ? 2:0;layer.borderColor = UIColor(Shade.copper).cgColor;alpha = l.guide || l.clip.muted ? 0.6:1
        accessibilityLabel = tr("Muzyka: ")+Picked.title(l.clip.path);accessibilityTraits = on ? [.button,.selected]:.button
        wave.source = {l.clip.source(at:$0/pps)};wave.gain = l.clip.muted ? 0:l.clip.volume
        if path != l.clip.path {
            path = l.clip.path;wave.peaks = [];let p = path
            Task {[weak self] in let w = (try? await Waves.shared.peaks(p)) ?? [];if self?.path==p {self?.wave.peaks = w;self?.wave.setNeedsDisplay()}}
        }
    }
    func fill(_ low:Double,_ high:Double) {
        let a = max(0,low),b = min(bounds.width,high);wave.isHidden = b<=a;guard b>a else {return}
        wave.frame = CGRect(x:a,y:0,width:b-a,height:bounds.height);wave.setNeedsDisplay()
        name.frame = CGRect(x:min(a+8,max(8,bounds.width-60)),y:1,width:max(0,min(240,bounds.width-a-12)),height:14)
    }
}
// A title, bars, a picture over the film or a field of a split screen.
private final class Chip:UIView {
    // Very short pieces get smaller corners, or they would look like lenses.
    override func layoutSubviews() {super.layoutSubviews();layer.cornerRadius = min(8,bounds.width*0.3)}
    private let name = UILabel(),picture = UIImageView()
    private let arrow = UIImageView(),marks = CAShapeLayer()
    private var film:Thumbs.Need?
    func redress() {marks.fillColor = UIColor(Shade.spark).cgColor}
    override init(frame:CGRect) {
        super.init(frame:frame);layer.addSublayer(marks);marks.fillColor = UIColor(Shade.spark).cgColor;arrow.tintColor = UIColor(Shade.spark);arrow.contentMode = .center;arrow.isHidden = true;addSubview(arrow);layer.cornerRadius = 8;clipsToBounds = true;isAccessibilityElement = true
        name.font = .systemFont(ofSize:11,weight:.semibold);name.textColor = UIColor(Shade.ink);addSubview(name)
        picture.contentMode = .scaleAspectFill;picture.clipsToBounds = true;picture.isHidden = true;addSubview(picture)
    }
    required init?(coder:NSCoder) {nil}
    func set(_ text:String,_ kind:Project.Sort,_ on:Bool,_ clip:Clip? = nil) {
        let n = clip.map{Thumbs.Need($0.path,$0.start+0.5,1)};if n != film {film = n;picture.image = nil}
        picture.isHidden = n==nil
        name.attributedText = nil;name.textColor = kind == .title ? UIColor(Shade.gold):kind == .trick ? UIColor(Shade.spark):UIColor(Shade.ink)
        name.text = (kind == .title ? "T  ":kind == .bars ? "▬  ":kind == .pane || kind == .trick ? "":"▣  ")+text
        backgroundColor = kind == .title ? UIColor(Shade.goldDark):kind == .trick ? UIColor(Shade.sparkDark):kind == .bars ? UIColor(Shade.duo(0xDCDAD8,0x404040)):kind == .pane ? UIColor(Shade.duo(0xD9E1EA,0x384552)):UIColor(Shade.duo(0xD6EADD,0x294033))
        layer.borderWidth = on ? 2:0;layer.borderColor = UIColor(Shade.copper).cgColor
        accessibilityLabel = (kind == .title ? tr("Napis: "):kind == .pane ? tr("Pole podziału "):kind == .trick ? tr("Efekt: "):"")+text;accessibilityTraits = on ? [.button,.selected]:.button
    }
    // Many effects in one piece, with a mark where each of them lies.
    func gather(_ n:Int,_ open:Bool,_ spots:[(Double,Double)]) {
        set(tr("Efekty (\(n))"),.trick,false);sign("sparkles");arrow.isHidden = false
        arrow.image = UIImage(systemName:open ? "chevron.up":"chevron.down",withConfiguration:UIImage.SymbolConfiguration(pointSize:12,weight:.bold))
        let p = CGMutablePath();for (a,b) in spots {p.addRect(CGRect(x:a,y:bounds.height-4,width:max(2,b-a-1),height:2))}
        marks.path = p;marks.isHidden = open;accessibilityLabel = tr("Efekty: \(n)");accessibilityHint = open ? tr("Zwija efekty na osi"):tr("Rozwija efekty na osi")
    }
    func sign(_ icon:String) {
        let a = NSTextAttachment();a.image = UIImage(systemName:icon,withConfiguration:UIImage.SymbolConfiguration(pointSize:12,weight:.semibold))?.withTintColor(UIColor(Shade.spark))
        let s = NSMutableAttributedString(attachment:a);s.append(NSAttributedString(string:"  "+(name.text ?? "")));name.attributedText = s
        // A very short piece shows its sign, not three dots.
        name.lineBreakMode = .byClipping
    }
    // The words stay in sight while a long piece goes past the edge.
    func fill(_ low:Double,_ high:Double)->[Thumbs.Need] {
        let a = max(0,min(low,bounds.width-40)),side = film==nil ? 0:min(44,bounds.width)
        picture.frame = CGRect(x:a,y:0,width:side,height:bounds.height)
        name.frame = CGRect(x:a+side+8,y:0,width:max(0,bounds.width-a-side-12),height:bounds.height)
        let seen = min(bounds.width,high);arrow.frame = CGRect(x:max(a,seen-30),y:0,width:min(26,bounds.width),height:bounds.height);if film==nil,!arrow.isHidden {name.frame.size.width = max(0,arrow.frame.minX-name.frame.minX)}
        guard let film,picture.image==nil,high>0,low<bounds.width else {return []}
        picture.image = Thumbs.shared.get(film);return picture.image==nil ? [film]:[]
    }
}
private final class Handle:UIView {
    let left:Bool
    init(left:Bool) {self.left = left;super.init(frame:.zero);backgroundColor = .clear;isAccessibilityElement = true;accessibilityLabel = left ? tr("Początek ujęcia"):tr("Koniec ujęcia");accessibilityHint = tr("Przeciągnij, żeby skrócić albo wydłużyć")}
    required init?(coder:NSCoder) {nil}
    var inner = 12.0 {didSet {setNeedsDisplay()}}
    override func draw(_ r:CGRect) {
        let bar = CGRect(x:left ? bounds.width-inner-18:inner,y:0,width:18,height:bounds.height)
        UIColor(Shade.copper).setFill()
        UIBezierPath(roundedRect:bar,byRoundingCorners:left ? [.topLeft,.bottomLeft]:[.topRight,.bottomRight],cornerRadii:CGSize(width:8,height:8)).fill()
        UIColor(Shade.on).setFill();UIBezierPath(roundedRect:CGRect(x:bar.midX-1.25,y:bar.midY-min(12,bar.height*0.28),width:2.5,height:min(24,bar.height*0.56)),cornerRadius:1.25).fill()
    }
}
private final class Ruler:UIView {
    var start = 0.0,pps = 46.0,end = 0.0    // the time at the left edge, may be below zero
    var beats:[Project.Mark] = []
    override func draw(_ r:CGRect) {
        guard end>0 else {return}
        // Weak beats give way when there is no room.
        let weak = beats.count<2 || (beats.last!.t-beats[0].t)/Double(beats.count-1)*pps>=5
        for b in beats where b.t<=end && (b.strong || weak) {
            let x = (b.t-start)*pps;guard x > -2,x<bounds.width+2 else {continue}
            UIColor(Shade.copper).withAlphaComponent(b.strong ? 1:0.55).setFill();UIRectFill(CGRect(x:x-0.75,y:bounds.height-(b.strong ? 9:5),width:1.5,height:b.strong ? 9:5))
        }
        let step = [0.1,0.2,0.5,1,2,5,10,15,30,60,120,300,600].first{$0*pps>=58} ?? 1200
        let look:[NSAttributedString.Key:Any] = [.font:UIFont.monospacedDigitSystemFont(ofSize:10.5,weight:.regular),.foregroundColor:UIColor(Shade.faint)]
        var k = max(0,Int(((start-1)/step).rounded(.up)))
        while Double(k)*step<=end+0.0001 {
            let t = Double(k)*step,x = (t-start)*pps;if x>bounds.width+40 {break}
            let s = (step<1 ? Say.exact(t+0.001):Say.short(t)) as NSString,w = s.size(withAttributes:look).width
            s.draw(at:CGPoint(x:x-w/2,y:beats.isEmpty ? 6:1),withAttributes:look);k += 1
        }
    }
}
// The timeline. The line stands still in the middle and the film goes under it.
final class Strip:UIView,UIScrollViewDelegate,UIGestureRecognizerDelegate {
    weak var m:Montage?
    private let scroll = UIScrollView(),ruler = Ruler(),line = UIView(),arrow = UIView()
    private let left = Handle(left:true),right = Handle(left:false)
    private var blocks:[UUID:Block] = [:],songs:[UUID:Song] = [:],chips:[UUID:Chip] = [:],joints:[UUID:UIImageView] = [:],beats:[Project.Mark] = [],film = Project(),chosen:UUID?,open = false
    private(set) var pps = 46.0 {didSet {m?.pps = pps}}
    private let pulse = CAShapeLayer(),faint = CAShapeLayer()     // tapped beats, drawn over all rows
    private var tapped:[Project.Mark] = []
    private var pressed:Double?         // where a long press took a sound or a title
    private var width = 0.0,quiet = false
    private var carried:(id:UUID,base:Project,at:Double)?,snapped = false
    private var drag:(i:Int,layer:UUID?,edge:Edge,base:Project,from:Double,x:Double,offset:Double,rolled:Double,delta:Double)?
    private var hold:(i:Int,slot:Int,row:UIView,cells:[UIView],x0:Double,x:Double)?
    private var roll:CADisplayLink?
    private var pinch = (pps:46.0,t:0.0)
    private let bump = UIImpactFeedbackGenerator(style:.medium),tick = UISelectionFeedbackGenerator()

    init(_ m:Montage) {
        self.m = m;pps = m.pps;super.init(frame:.zero)
        backgroundColor = UIColor(Shade.panel);clipsToBounds = true
        scroll.showsHorizontalScrollIndicator = false;scroll.alwaysBounceHorizontal = true;scroll.delegate = self;scroll.decelerationRate = .fast;scroll.isDirectionalLockEnabled = true;scroll.contentInsetAdjustmentBehavior = .never
        ruler.backgroundColor = .clear;ruler.isUserInteractionEnabled = false;ruler.contentMode = .redraw
        line.backgroundColor = UIColor(Shade.head);line.isUserInteractionEnabled = false;arrow.backgroundColor = .clear;arrow.isUserInteractionEnabled = false
        let a = CAShapeLayer(),p = UIBezierPath();p.move(to:.zero);p.addLine(to:CGPoint(x:12,y:0));p.addLine(to:CGPoint(x:6,y:8));p.close();a.path = p.cgPath;a.fillColor = UIColor(Shade.head).cgColor;arrow.layer.addSublayer(a)
        for v in [scroll,ruler,line,arrow] {addSubview(v)}
        for (l,a) in [(pulse,0.6),(faint,0.25)] {l.fillColor = UIColor(Shade.gold).withAlphaComponent(a).cgColor;layer.insertSublayer(l,below:ruler.layer)}
        for h in [left,right] {
            let g = UIPanGestureRecognizer(target:self,action:#selector(pull(_:)));g.maximumNumberOfTouches = 1
            h.addGestureRecognizer(g);scroll.panGestureRecognizer.require(toFail:g);h.isHidden = true;scroll.addSubview(h)
        }
        let tap = UITapGestureRecognizer(target:self,action:#selector(touched(_:))),press = UILongPressGestureRecognizer(target:self,action:#selector(held(_:))),zoom = UIPinchGestureRecognizer(target:self,action:#selector(pinched(_:)))
        press.minimumPressDuration = 0.35;press.delegate = self
        for g in [tap,press,zoom] as [UIGestureRecognizer] {scroll.addGestureRecognizer(g)}
        Thumbs.shared.fresh = {[weak self] in self?.fill()}
        // Colours of layers do not change by themselves with the look.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) {(s:Strip,_) in s.dress();s.film = Project();if let m = s.m {s.show(m.project,m.chosen,m.pulse,m.unfolded)}}
    }
    private func dress() {
        traitCollection.performAsCurrent {
            (arrow.layer.sublayers?.first as? CAShapeLayer)?.fillColor = UIColor(Shade.head).cgColor
            for (l,a) in [(pulse,0.6),(faint,0.25)] {l.fillColor = UIColor(Shade.gold).withAlphaComponent(a).cgColor}
        }
        for v in songs.values {v.redress()};for v in chips.values {v.redress()};for h in [left,right] {h.setNeedsDisplay()};ruler.setNeedsDisplay()
    }
    required init?(coder:NSCoder) {nil}
    func gestureRecognizer(_ g:UIGestureRecognizer,shouldReceive t:UITouch)->Bool {!(t.view is Handle)}

    override func gestureRecognizerShouldBegin(_ g:UIGestureRecognizer)->Bool {
        guard let s = g.view,s is Song || s is Chip,g is UIPanGestureRecognizer else {return true}
        return drag==nil && hold==nil && (songs.first{$0.value===s}?.key ?? chips.first{$0.value===s}?.key)==chosen
    }

    // MARK: layout
    // More rows than fit are reached by moving the timeline up.
    static func tall(_ p:Project,_ open:Bool)->Double {88+min(110,p.rows(open:open).tall)}
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width != width || scroll.frame.height != bounds.height else {return}
        width = bounds.width;scroll.frame = bounds
        quiet = true;scroll.contentInset = UIEdgeInsets(top:0,left:width/2,bottom:0,right:width/2);quiet = false
        ruler.frame = CGRect(x:0,y:0,width:width,height:rulerHeight)
        line.frame = CGRect(x:width/2-1,y:0,width:2,height:bounds.height);arrow.frame = CGRect(x:width/2-6,y:0,width:12,height:8)
        place();follow(animated:false)
    }
    func show(_ p:Project,_ id:UUID?,_ marks:[Project.Mark],_ wide:Bool) {
        guard drag==nil,hold==nil,carried==nil else {return}
        if marks != beats {beats = marks;ruler.beats = marks;ruler.setNeedsDisplay()}
        guard p != film || id != chosen || wide != open else {return}
        open = wide
        let moved = p != film
        film = p;chosen = id;place()
        if moved {follow(animated:false)}
    }
    private func place() {
        CATransaction.begin();CATransaction.setDisableActions(true)
        quiet = true
        let lie = film.rows(open:open);tapped = film.tapped
        scroll.contentSize = CGSize(width:film.length*pps,height:max(bounds.height,88+lie.tall))
        var at = 0.0,seen = Set<UUID>()
        for (n,c) in film.clips.enumerated() {
            let b = blocks[c.id] ?? {let b = Block();blocks[c.id] = b;scroll.insertSubview(b,at:0);return b}()
            seen.insert(c.id)
            if n>0,let j = film.joint(n) {
                let v = joints[c.id] ?? {let v = UIImageView();v.contentMode = .center;v.layer.cornerRadius = 11;v.tintColor = UIColor(Shade.on);v.backgroundColor = UIColor(Shade.fire);joints[c.id] = v;scroll.addSubview(v);return v}()
                v.image = UIImage(systemName:j.kind == .dissolve ? "square.on.square.dashed":"circle.lefthalf.filled",withConfiguration:UIImage.SymbolConfiguration(pointSize:11,weight:.bold))
                v.frame = CGRect(x:at*pps-12,y:top+tile/2-11,width:22,height:22)
            } else {joints.removeValue(forKey:c.id)?.removeFromSuperview()}
            b.frame = CGRect(x:at*pps,y:top,width:max(3,c.length*pps-2),height:tile+band);b.set(c,n,c.id==chosen,film.panes(over:c).count)
            if c.id==chosen {
                let inner = min(12,b.bounds.width/2)
                left.inner = inner;right.inner = inner
                left.frame = CGRect(x:b.frame.minX-44+inner,y:top,width:44,height:tile+band);right.frame = CGRect(x:b.frame.maxX-inner,y:top,width:44,height:tile+band)
            }
            at += c.length
        }
        for (k,b) in blocks where !seen.contains(k) {b.removeFromSuperview();blocks[k] = nil}
        for (k,v) in joints where !seen.contains(k) {v.removeFromSuperview();joints[k] = nil}
        func grip<V:UIView>(_ v:V)->V {
            let g = UIPanGestureRecognizer(target:self,action:#selector(carry(_:)));g.maximumNumberOfTouches = 1;g.delegate = self
            v.addGestureRecognizer(g);scroll.panGestureRecognizer.require(toFail:g);scroll.insertSubview(v,at:0);return v
        }
        func put(_ v:UIView,_ id:UUID,_ from:Double,_ to:Double) {
            seen.insert(id);guard let r = lie.y[id] else {return}
            v.frame = CGRect(x:from*pps,y:top+tile+band+6+r.y,width:max(3,(min(film.length,to)-from)*pps-2),height:r.tall)
            if id==chosen {
                let inner = min(12,v.bounds.width/2);left.inner = inner;right.inner = inner
                left.frame = CGRect(x:v.frame.minX-44+inner,y:v.frame.minY,width:44,height:r.tall);right.frame = CGRect(x:v.frame.maxX-inner,y:v.frame.minY,width:44,height:r.tall)
            }
        }
        func chip(_ id:UUID,_ text:String,_ kind:Project.Sort) {
            guard let s = film.piece(id) else {return}
            let v = chips[id] ?? {let v = grip(Chip());chips[id] = v;return v}()
            put(v,id,s.from,s.to);v.set(text,kind,id==chosen)
        }
        for t in film.titles {chip(t.id,t.line,.title)}
        for b in film.bars {chip(b.id,"Pasy kinowe",.bars)}
        let fx = film.trickBars,many = fx.count>Project.trickMany
        if many {
            let id = Project.trickGroup,a = fx.map{$0.from}.min()!,b = fx.map{$0.to}.max()!
            let v = chips[id] ?? {let v = Chip();scroll.insertSubview(v,at:0);chips[id] = v;return v}()
            put(v,id,a,b);v.gather(fx.count,open,fx.map{(($0.from-a)*pps,($0.to-a)*pps)})
        }
        if !many || open {for b in fx {
            let v = chips[b.id] ?? {let v = grip(Chip());chips[b.id] = v;return v}()
            put(v,b.id,b.from,b.to);v.set(b.kind.title,.trick,b.id==chosen);v.sign(b.kind.icon)
        }}
        for l in film.layers where l.kind == .video && l.pane==nil {chip(l.id,Picked.title(l.clip.path),.over)}
        for c in film.clips {for l in film.panes(over:c) {
            guard let s = film.piece(l.id) else {continue}
            let v = chips[l.id] ?? {let v = Chip();scroll.insertSubview(v,at:0);chips[l.id] = v;return v}()
            put(v,l.id,s.from,s.to);v.set("\(l.pane!.index+1)  "+Picked.title(l.clip.path),.pane,c.id==chosen,l.clip)
        }}
        for l in film.layers where l.kind == .audio {
            let v = songs[l.id] ?? {let v = grip(Song());songs[l.id] = v;return v}(),a = film.origin(l)
            put(v,l.id,a,a+l.clip.length);v.set(l,pps,l.id==chosen)
        }
        for (k,v) in chips where !seen.contains(k) {v.removeFromSuperview();chips[k] = nil}
        for (k,v) in songs where !seen.contains(k) {v.removeFromSuperview();songs[k] = nil}
        for h in [left,right] {h.setNeedsDisplay();scroll.bringSubviewToFront(h)}
        let on = chosen.map(seen.contains) ?? false
        left.isHidden = !on;right.isHidden = !on
        quiet = false
        CATransaction.commit()
        fill()
    }
    private func fill() {
        guard width>0 else {return}
        CATransaction.begin();CATransaction.setDisableActions(true)
        let x = scroll.contentOffset.x
        var need:[Thumbs.Need] = []
        for b in blocks.values {need += b.fill(max(0,x-tile-b.frame.minX),min(b.bounds.width,x+width+tile-b.frame.minX),pps)}
        for v in songs.values {v.fill(x-20-v.frame.minX,x+width+20-v.frame.minX)}
        for v in chips.values {need += v.fill(x-v.frame.minX,x+width-v.frame.minX)}
        ruler.start = x/pps;ruler.pps = pps;ruler.end = film.length;ruler.setNeedsDisplay()
        let strong = CGMutablePath(),weak = CGMutablePath(),room = tapped.count<2 || (tapped.last!.t-tapped[0].t)/Double(tapped.count-1)*pps>=8
        for b in tapped where b.strong || room {let at = b.t*pps-x;if at>=0,at<=width {(b.strong ? strong:weak).addRect(CGRect(x:at-0.5,y:rulerHeight,width:1,height:max(0,bounds.height-rulerHeight)))}}
        pulse.path = strong;faint.path = weak
        CATransaction.commit()
        Thumbs.shared.want(need)
    }
    // Brings the film to the time of the line.
    func follow(animated:Bool) {
        guard let m,width>0,drag==nil else {return}
        let x = m.head.t*pps-width/2
        if animated {UIView.animate(withDuration:0.25,delay:0,options:[.allowUserInteraction,.curveEaseOut]) {self.jump(x)}} else {jump(x)}
        fill()
    }
    private func jump(_ x:Double) {quiet = true;scroll.contentOffset = CGPoint(x:x,y:max(0,min(scroll.contentOffset.y,scroll.contentSize.height-bounds.height)));quiet = false}

    // MARK: scrolling and zooming
    private var here:Double {max(0,min(film.length,(scroll.contentOffset.x+width/2)/pps))}
    func scrollViewWillBeginDragging(_ s:UIScrollView) {m?.pause();m?.touched?()}
    func scrollViewDidScroll(_ s:UIScrollView) {
        guard !quiet else {return}
        fill();if drag==nil,hold==nil,s.isDragging || s.isDecelerating {m?.scrub(here,exact:false)}
    }
    func scrollViewDidEndDragging(_ s:UIScrollView,willDecelerate d:Bool) {if !d {m?.scrub(here,exact:true)}}
    func scrollViewDidEndDecelerating(_ s:UIScrollView) {m?.scrub(here,exact:true)}
    private var least:Double {max(0.5,min(20,(width-40)/max(1,film.length)))}
    private func zoom(_ v:Double,_ t:Double) {pps = max(least,min(320,v));place();jump(t*pps-width/2);fill()}
    @objc private func pinched(_ g:UIPinchGestureRecognizer) {
        guard let m,drag==nil,hold==nil else {return}
        if g.state == .began {m.touched?();m.pause();pinch = (pps,m.head.t)}
        if g.state == .began || g.state == .changed {zoom(pinch.pps*g.scale,pinch.t)}
    }
    // The whole film, or back to a comfortable size.
    func fit() {
        guard let m,width>0 else {return}
        let all = max(least,min(320,(width-40)/max(0.5,film.length)))
        let whole = abs(pps-all)<0.01
        zoom(whole ? 46:all,m.head.t)
    }

    // MARK: touching
    private func block(_ x:Double)->Int? {
        var at = 0.0
        for (n,c) in film.clips.enumerated() {if x>=at*pps && x<(at+c.length)*pps {return n};at += c.length}
        return nil
    }
    @objc private func touched(_ g:UITapGestureRecognizer) {
        let p = g.location(in:scroll),i = p.y>=top-4 && p.y<=top+tile+band+3 ? block(p.x):nil,id = i.map{film.clips[$0].id} ?? songs.first{$0.value.frame.insetBy(dx:0,dy:-3).contains(p)}?.key ?? chips.first{$0.value.frame.insetBy(dx:-6,dy:-3).contains(p)}?.key
        if let id,let l = film.layers.first(where:{$0.id==id}),l.pane != nil {m?.openPane(l);return}
        if id==Project.trickGroup {
            // A chosen effect cannot stay chosen when it is not to be seen.
            if open,m?.tricked != nil {m?.choose(nil)}
            UIView.performWithoutAnimation {m?.unfolded.toggle()};tick.selectionChanged()
            // With many layers the effects would open below the edge, so the timeline goes to them.
            DispatchQueue.main.asyncAfter(deadline:.now()+0.05) {[weak self] in
                guard let self,let v = self.chips[Project.trickGroup] else {return}
                let most = max(0,self.scroll.contentSize.height-self.bounds.height),y = self.open ? min(most,max(self.scroll.contentOffset.y,v.frame.minY-30)):min(most,self.scroll.contentOffset.y)
                UIView.animate(withDuration:0.22) {self.quiet = true;self.scroll.contentOffset.y = y;self.quiet = false}
            }
            return
        }
        // With the effects open, another effect is set in the same panel.
        if let id,m?.panel == .effects,id != chosen,film.sort(id:id) == .trick {m?.choose(id);m?.tune();return}
        // With a clear panel over the timeline, the next shot is set in the same panel.
        let open = m?.panel,other = id != chosen;m?.choose(other ? id:nil)
        // Music and a title have only one panel, so it opens at once.
        if other,let id {switch film.sort(id:id) {case .title:m?.open(.title);return;case .sound:m?.open(.music);return;default:break}}
        if let open,[.colour,.effects,.frame,.sound,.speed,.blur,.steady,.join].contains(open),m?.pick != nil {m?.open(open)}
    }

    // MARK: music
    @objc private func carry(_ g:UIPanGestureRecognizer) {
        guard let m else {return}
        switch g.state {
        case .began:
            guard carried==nil,let id = chosen,let s = film.piece(id) else {return}
            m.touched?();m.pause();bump.impactOccurred(intensity:0.6);carried = (id,film,s.from)
        case .changed:if pressed==nil {carry(by:g.translation(in:self).x)}
        case .ended,.cancelled,.failed:if pressed==nil {dropped(g.translation(in:self).x,g.state == .ended)}
        default:break
        }
    }
    private func carry(by x:Double) {
        guard let c = carried else {return}
        var p = c.base;try? p.shift(c.id,to:c.at+x/pps);film = p;place()
    }
    private func dropped(_ x:Double,_ done:Bool) {
        guard let m,let c = carried else {return}
        carried = nil;film = Project()
        if done,abs(x)>1 {m.change {try $0.shift(c.id,to:c.at+x/pps)}}
        show(m.project,m.chosen,m.pulse,m.unfolded)
    }

    // MARK: edges
    // Everything before the shot moves with its beginning, everything after it with its end, so the edge always stays under the finger.
    @objc private func pull(_ g:UIPanGestureRecognizer) {
        guard let m else {return}
        switch g.state {
        case .began:
            guard hold==nil,carried==nil else {return}
            m.touched?();let e:Edge = g.view===left ? .start:.end,x = g.location(in:self).x
            if let id = chosen,film.sort(id:id) != .shot,let s = film.piece(id) {
                // A song may go on after the film. Its edge is then where the film ends.
                var p = film;let over = s.to-p.length
                if e == .end,over>0 {try? p.reach(id,.end,by:-over)}
                jump(scroll.contentOffset.x);m.pause()
                drag = (0,id,e,p,x-g.translation(in:self).x,x,scroll.contentOffset.x,0,0)
                bump.impactOccurred(intensity:0.6);rolling(true);return
            }
            guard let i = film.clips.firstIndex(where:{$0.id==chosen}) else {return}
            jump(scroll.contentOffset.x)
            drag = (i,nil,e,film,x-g.translation(in:self).x,x,scroll.contentOffset.x,0,0)
            bump.impactOccurred(intensity:0.6);m.edgeBegan(i);rolling(true)
        case .changed:
            guard drag != nil else {return}
            drag!.x = g.location(in:self).x;pulled()
        case .ended,.cancelled,.failed:
            guard let d = drag else {return}
            rolling(false);drag = nil
            // The montage answers with a new project, or with the old one when nothing changed.
            film = Project()
            if let id = d.layer {
                if g.state == .ended,abs(d.delta)>0.0001 {m.change {p in var n = d.base;try n.reach(id,d.edge,by:d.delta);p.layers = n.layers;p.titles = n.titles;p.bars = n.bars;if n.sort(id:id) == .trick {p.clips = n.clips}}}
                show(m.project,m.chosen,m.pulse,m.unfolded);follow(animated:false);return
            }
            m.edgeEnded(d.i,d.edge,g.state == .ended ? d.delta:0);show(m.project,m.chosen,m.pulse,m.unfolded);follow(animated:true)
        default:break
        }
    }
    private func pulled() {
        guard let d = drag,let m else {return}
        let delta = (d.x-d.from+d.rolled)/pps
        if let id = d.layer {
            var p = d.base,delta = delta
            // The edge of an effect sticks to a cut that is close.
            if p.sort(id:id) == .trick,let s = p.piece(id) {
                let t = (d.edge == .start ? s.from:s.to)+delta,cuts = (0...p.clips.count).map{p.offset($0)},near = cuts.min{abs($0-t)<abs($1-t)}!
                let held = abs(near-t)*pps<9;if held {delta += near-t;if !snapped {tick.selectionChanged()}};snapped = held
            }
            guard (try? p.reach(id,d.edge,by:delta)) != nil,let was = d.base.piece(id),let now = p.piece(id) else {return}
            drag!.delta = d.edge == .start ? now.from-was.from:now.to-was.to;film = p;place();jump(d.offset+d.rolled);fill();return
        }
        var p = d.base;guard (try? p.trim(d.i,d.edge,by:delta)) != nil else {return}
        // The cut after the shot sticks to a beat that is close.
        let cut = p.offset(d.i+1),near = beats.min{abs($0.t-cut)<abs($1.t-cut)}
        var held = false
        if let b = near,abs(b.t-cut)*pps<9 {
            var n = d.base;let more = b.t-cut
            if (try? n.trim(d.i,d.edge,by:d.edge == .end ? delta+more:delta-more)) != nil,abs(n.offset(d.i+1)-b.t)<0.02 {p = n;held = true}
        }
        if held,!snapped {tick.selectionChanged()};snapped = held
        let was = d.base.clips[d.i].length,now = p.clips[d.i].length,real = d.edge == .start ? was-now:now-was
        if !held,abs(delta)>abs(real)+0.02,abs(d.delta-real)>0.001 {tick.selectionChanged()}   // no more recording there
        drag!.delta = real;film = p;place()
        jump(d.edge == .start ? d.offset-real*pps+d.rolled:d.offset+d.rolled);fill()
        m.edgeMoved(p.clips[d.i],d.edge)
    }
    // A finger at the side of the screen keeps the film going.
    private func rolling(_ on:Bool) {
        roll?.invalidate();roll = nil
        if on {let l = CADisplayLink(target:Beat{[weak self] in self?.rolled()},selector:#selector(Beat.go));l.add(to:.main,forMode:.common);roll = l}
    }
    private func push(_ x:Double)->Double {x<40 ? -(40-x)/5:x>width-40 ? (x-width+40)/5:0}
    private func rolled() {
        if let d = drag {
            let v = push(d.x);guard v != 0 else {return}
            let limit = d.delta;drag!.rolled += v;pulled()
            if drag?.delta==limit {drag!.rolled -= v;pulled()}   // nothing left to take, so the film stands still
        } else if let h = hold {
            let v = push(h.x),all = 64*Double(h.cells.count);guard v != 0 else {return}
            let x0 = v<0 ? min(max(h.x0,20),h.x0-v):max(min(h.x0,width-20-all),h.x0-v)
            hold!.x0 = x0;arrange(false)
        }
    }

    // MARK: order
    // The shots turn into equal squares, because a long one could not be carried past another long one.
    @objc private func held(_ g:UILongPressGestureRecognizer) {
        guard let m else {return}
        switch g.state {
        case .began:
            let p = g.location(in:scroll)
            // Music, a title or bars go with the finger at once, without being chosen first.
            if drag==nil,hold==nil,carried==nil,p.y>top+tile+band+3,let id = (songs.first{$0.value.frame.insetBy(dx:0,dy:-3).contains(p)}?.key ?? chips.first{$0.value.frame.insetBy(dx:-6,dy:-3).contains(p)}?.key),film.sort(id:id) != .pane,let s = film.piece(id) {
                if m.chosen != id {m.choose(id);show(m.project,id,m.pulse,m.unfolded)}
                m.pause();bump.impactOccurred();pressed = g.location(in:self).x;carried = (id,film,s.from);return
            }
            guard drag==nil,film.clips.count>1,p.y>=top-4,p.y<=top+tile+band+3,let i = block(p.x) else {return}
            m.touched?();m.pause();bump.impactOccurred()
            let row = UIView(frame:CGRect(x:0,y:rulerHeight,width:width,height:bounds.height-rulerHeight));row.backgroundColor = backgroundColor
            let cells = film.clips.enumerated().map {n,c in
                let v = UIView(frame:CGRect(x:0,y:top-rulerHeight+4,width:60,height:60));v.layer.cornerRadius = 8;v.clipsToBounds = true;v.backgroundColor = UIColor(Shade.key)
                v.layer.contentsGravity = .resizeAspectFill;v.layer.contents = blocks[c.id]?.cover ?? Thumbs.shared.get(Thumbs.Need(c.path,c.source(at:min(c.length,0.5*tile/pps)),tile/pps*c.speed))?.cgImage
                let l = UILabel(frame:CGRect(x:4,y:4,width:20,height:18));l.text = "\(n+1)";l.textAlignment = .center;l.font = .monospacedDigitSystemFont(ofSize:10.5,weight:.semibold);l.textColor = UIColor(Shade.ink);l.backgroundColor = UIColor(Shade.card).withAlphaComponent(0.85);l.layer.cornerRadius = 5;l.clipsToBounds = true
                v.addSubview(l);row.addSubview(v)
                if v.layer.contents==nil {Task {[weak v] in v?.layer.contents = await Thumbs.shared.still(c.path,c.start)?.cgImage}}
                return v
            }
            cells[i].layer.borderWidth = 2;cells[i].layer.borderColor = UIColor(Shade.copper).cgColor;row.bringSubviewToFront(cells[i])
            addSubview(row);line.isHidden = true;arrow.isHidden = true;ruler.isHidden = true
            let x = g.location(in:self).x
            hold = (i,i,row,cells,x-(Double(i)*64+32),x);arrange(false);rolling(true)
        case .changed:
            if let x = pressed {carry(by:g.location(in:self).x-x);return}
            guard hold != nil else {return}
            hold!.x = g.location(in:self).x;arrange(true)
        case .ended,.cancelled,.failed:
            if let x = pressed {pressed = nil;dropped(g.location(in:self).x-x,g.state == .ended);return}
            guard let h = hold else {return}
            rolling(false);hold = nil;h.row.removeFromSuperview();line.isHidden = false;arrow.isHidden = false;ruler.isHidden = false
            if g.state == .ended {m.move(h.i,to:h.slot)}
            show(m.project,m.chosen,m.pulse,m.unfolded);follow(animated:false)
        default:break
        }
    }
    private func arrange(_ animated:Bool) {
        guard let h = hold else {return}
        let slot = max(0,min(h.cells.count-1,Int(((h.x-h.x0)/64).rounded(.down))))
        if slot != h.slot {tick.selectionChanged();hold!.slot = slot}
        func lay() {
            for (n,v) in h.cells.enumerated() where n != h.i {
                let at = n<h.i ? (n>=slot ? n+1:n):(n<=slot ? n-1:n)
                v.center.x = h.x0+Double(at)*64+32
            }
        }
        if animated {UIView.animate(withDuration:0.18,delay:0,options:[.beginFromCurrentState,.allowUserInteraction]) {lay()}} else {lay()}
        h.cells[h.i].center.x = h.x;h.cells[h.i].transform = CGAffineTransform(scaleX:1.12,y:1.12)
    }
}
struct StripView:UIViewRepresentable {
    @ObservedObject var m:Montage
    func makeUIView(context:Context)->Strip {let s = Strip(m);m.strip = s;return s}
    func updateUIView(_ v:Strip,context:Context) {v.show(m.project,m.chosen,m.pulse,m.unfolded)}
}
