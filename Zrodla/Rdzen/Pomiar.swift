import Foundation
import AVFoundation
import CoreImage
import Vision

// Numbers describing a picture, in display code values 0...1.
struct Look {
    var r=0.0,g=0.0,b=0.0,light=0.0,p5=0.0,p50=0.0,p95=0.0,black=0.0,white=0.0,colour=0.0
    var luma:[Float]=[]
    // Share, brightness and saturation of every colour family.
    var families=[SIMD3<Double>](repeating:.zero,count:8)
    init(){}
    init?(_ image:CGImage,picture:CGRect) {
        // Bars around the picture are not part of the film.
        let w=image.width,h=image.height
        let box=CGRect(x:picture.minX*Double(w),y:picture.minY*Double(h),width:picture.width*Double(w),height:picture.height*Double(h)).intersection(CGRect(x:0,y:0,width:w,height:h)).insetBy(dx:1,dy:1).integral
        guard !box.isNull,box.width>=2,box.height>=2 else {return nil}
        guard let cut=image.cropping(to:box),cut.width>1,cut.height>1 else {return nil}
        let n=cut.width*cut.height
        var p=[UInt8](repeating:0,count:n*4)
        guard let c=CGContext(data:&p,width:cut.width,height:cut.height,bitsPerComponent:8,bytesPerRow:cut.width*4,space:cut.colorSpace ?? CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return nil}
        c.draw(cut,in:CGRect(x:0,y:0,width:cut.width,height:cut.height))
        var bins=[Int](repeating:0,count:256)
        luma.reserveCapacity(n)
        for i in 0..<n {
            let x=Double(p[i*4])/255,y=Double(p[i*4+1])/255,z=Double(p[i*4+2])/255
            r+=x;g+=y;b+=z
            let l=0.2126*x+0.7152*y+0.0722*z
            colour+=max(x,y,z)-min(x,y,z)
            let f=Bands.pick(SIMD3(x,y,z))
            if f.strength>0.5 {families[f.part>0.5 ? f.b:f.a]+=SIMD3(1,l,max(x,y,z)-min(x,y,z))}
            bins[min(255,Int(l*255+0.5))]+=1;luma.append(Float(l))
        }
        let k=1/Double(n);r*=k;g*=k;b*=k;colour*=k
        families=families.map{$0*k}
        light=0.2126*r+0.7152*g+0.0722*b
        func level(_ q:Double)->Double {var s=0;for (i,v) in bins.enumerated() {s+=v;if Double(s)>=q*Double(n) {return Double(i)/255}};return 1}
        p5=level(0.05);p50=level(0.5);p95=level(0.95)
        black=Double(bins[0...4].reduce(0,+))*k;white=Double(bins[251...255].reduce(0,+))*k
    }
    // The same picture weighted by a mask, inside and outside. A side that takes next to nothing says nothing.
    static func split(_ image:CGImage,_ mask:CGImage,_ picture:CGRect)->(share:Double,inside:Look?,outside:Look?)? {
        let w=image.width,h=image.height
        let box=CGRect(x:picture.minX*Double(w),y:picture.minY*Double(h),width:picture.width*Double(w),height:picture.height*Double(h)).intersection(CGRect(x:0,y:0,width:w,height:h)).insetBy(dx:1,dy:1).integral
        guard mask.width==w,mask.height==h,!box.isNull,box.width>=2,box.height>=2 else {return nil}
        func read(_ i:CGImage)->[UInt8]? {
            guard let cut=i.cropping(to:box) else {return nil}
            var p=[UInt8](repeating:0,count:cut.width*cut.height*4)
            guard let c=CGContext(data:&p,width:cut.width,height:cut.height,bitsPerComponent:8,bytesPerRow:cut.width*4,space:cut.colorSpace ?? CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return nil}
            c.draw(cut,in:CGRect(x:0,y:0,width:cut.width,height:cut.height));return p
        }
        guard let p=read(image),let q=read(mask),p.count==q.count else {return nil}
        var sides=[Look(),Look()],sum=[0.0,0.0]
        for i in stride(from:0,to:p.count,by:4) {
            let x=Double(p[i])/255,y=Double(p[i+1])/255,z=Double(p[i+2])/255,m=Double(q[i])/255,l=0.2126*x+0.7152*y+0.0722*z
            for (k,v) in [(0,m),(1,1-m)] where v>0 {
                sum[k]+=v;sides[k].r+=v*x;sides[k].g+=v*y;sides[k].b+=v*z;sides[k].light+=v*l;sides[k].colour+=v*(max(x,y,z)-min(x,y,z))
                if l>=251.0/255 {sides[k].white+=v};if l<=4.5/255 {sides[k].black+=v}
            }
        }
        let all=sum[0]+sum[1]
        for k in 0...1 where sum[k]>0 {for key in [\Look.r,\.g,\.b,\.light,\.colour,\.white,\.black] as [WritableKeyPath<Look,Double>] {sides[k][keyPath:key]/=sum[k]}}
        return (sum[0]/all,sum[0]>0.002*all ? sides[0]:nil,sum[1]>0.002*all ? sides[1]:nil)
    }
    static func mean(_ all:[Look])->Look {
        var m=Look();let k=1/Double(max(1,all.count))
        for key in [\Look.r,\.g,\.b,\.light,\.p5,\.p50,\.p95,\.black,\.white,\.colour] as [WritableKeyPath<Look,Double>] {m[keyPath:key]=all.reduce(0){$0+$1[keyPath:key]}*k}
        for i in 0..<8 {m.families[i]=all.reduce(SIMD3<Double>.zero){$0+$1.families[i]}*k}
        return m
    }
    // Only families that cover at least 2% of the picture.
    var colours:[String:Any] {
        var d:[String:Any]=[:]
        for (i,f) in families.enumerated() where f.x>=0.02 {d[Bands.keys[i]]=["udzial":Assistant.round(f.x),"jasnosc":Assistant.round(f.y/f.x),"nasycenie":Assistant.round(f.z/f.x)]}
        return d
    }
    var json:[String:Any] {
        ["jasnosc":Assistant.round(light),"p5":Assistant.round(p5),"p50":Assistant.round(p50),"p95":Assistant.round(p95),"r":Assistant.round(r),"g":Assistant.round(g),"b":Assistant.round(b),
         "czern_przycieta":Assistant.round(black),"biel_przycieta":Assistant.round(white),"nasycenie":Assistant.round(colour),"barwy":colours,
         "cieplo_r_minus_b":Assistant.round(r-b),"zielen_minus_magenta":Assistant.round(g-(r+b)/2)]
    }
}
// A part of the picture, 0...1 from its top left corner.
struct Zone {
    let name:String
    let box:CGRect
    static let grid:[Zone]=(0..<3).flatMap{y in (0..<4).map{x in Zone(name:"w\(y+1)k\(x+1)",box:CGRect(x:Double(x)/4,y:Double(y)/3,width:0.25,height:1.0/3))}}
    static func read(_ raw:Any?) throws->[Zone] {
        guard let raw else {return []}
        guard let list=raw as? [[String:Any]],list.count<=6 else {throw Failure.message("Pole strefy: lista do 6 prostokątów.")}
        return try list.enumerated().map{i,d in
            guard d.keys.allSatisfy(["nazwa","x","y","szerokosc","wysokosc"].contains) else {throw Failure.message("Strefa ma pola nazwa, x, y, szerokosc, wysokosc.")}
            let x=try Assistant.number(d["x"],"x",0...0.9),y=try Assistant.number(d["y"],"y",0...0.9)
            let w=try Assistant.number(d["szerokosc"],"szerokosc",0.1...1),h=try Assistant.number(d["wysokosc"],"wysokosc",0.1...1)
            guard x+w<=1.0001,y+h<=1.0001 else {throw Failure.message("Strefa \(i+1) wychodzi poza kadr. x + szerokosc i y + wysokosc mogą dać najwyżej 1.")}
            return Zone(name:Proposal.text(d["nazwa"] as? String ?? "strefa \(i+1)",30),box:CGRect(x:x,y:y,width:min(w,1-x),height:min(h,1-y)))
        }
    }
    func inside(_ p:CGRect)->CGRect {CGRect(x:p.minX+box.minX*p.width,y:p.minY+box.minY*p.height,width:box.width*p.width,height:box.height*p.height)}
}
struct Measured {
    // One place with its own correction: how much of the picture it takes, and the picture inside and outside of it.
    struct Place {let number:Int,name:String?,words:String,share:Double,inside:Look?,outside:Look?,jumps:Bool}
    let item:Reach.Item;let look:Look?;let move:Double;let count:Int;let zones:[(String,Look)];var places:[Place]=[]
}
enum Probe {
    // Moments well inside the allowed part, only where the item is really visible.
    static func moments(_ i:Reach.Item,_ reach:Reach,_ count:Int,fps:Double,all:Bool=false)->[Double] {
        let edge=min((i.to-i.from)/2,max(1.0/30,1/max(1,fps)/i.clip.slowest)+0.001)
        let a=i.from+edge,b=i.to-edge
        // A finer net first, then an even choice among visible moments.
        let fine=count*8,step:Double=(b-a)/Double(fine)
        var net:[Double]=[]
        for k in 0..<fine {let t:Double=a+(Double(k)+0.5)*step;if all || reach.seen(i,i.start+t) {net.append(t)}}
        guard !net.isEmpty else {return []}
        let n=min(count,net.count)
        let jump=Double(net.count)/Double(n)
        return (0..<n).map{k->Double in net[min(net.count-1,Int((Double(k)+0.5)*jump))]}
    }
    // Place of the upright picture in the frame, in parts of the frame. It may reach outside.
    static func picture(_ m:Media,_ framing:Framing=Framing(),_ slot:Slot=Slot(format:.wide))->CGRect {
        let s=slot.format.size,r=framing.place(m.upright,slot.size).offsetBy(dx:slot.rect.minX,dy:slot.rect.minY)
        // A picture larger than its pane is seen only inside the pane.
        let v=slot.pane==nil ? r:r.intersection(slot.rect)
        return CGRect(x:v.minX/s.width,y:v.minY/s.height,width:v.width/s.width,height:v.height/s.height)
    }
    static func generator(_ movie:Movie,width:Double)->AVAssetImageGenerator {
        let g=AVAssetImageGenerator(asset:movie.asset)
        g.videoComposition=movie.video;g.maximumSize=CGSize(width:width,height:width)
        g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
        return g
    }
    // The real time of every frame is checked again, a frame outside the allowed part is thrown away.
    static func frame(_ g:AVAssetImageGenerator,_ i:Reach.Item,_ t:Double)->CGImage? {shot(g,i,t)?.0}
    static func shot(_ g:AVAssetImageGenerator,_ i:Reach.Item,_ t:Double)->(CGImage,Double)? {
        var real=CMTime.zero
        guard let image=try? g.copyCGImage(at:time(i.start+t),actualTime:&real) else {return nil}
        let x=real.seconds-i.start
        // An open shutter must not reach past the allowed part either. The end of the clip itself is never crossed.
        let open=i.to<i.clip.length-0.0005 ? i.clip.blend/30:0
        return x>=i.from-0.0005 && x+open<i.to && abs(x-t)<0.04 ? (image,x):nil
    }
    static func project(_ reach:Reach,_ trial:[(Reach.Item,Tint,Worn?)])->Project {
        var p=reach.project
        for (i,t,w) in trial {
            for k in p.clips.indices where p.clips[k].id==i.id {p.clips[k].tint=t;p.clips[k].worn=w}
            for k in p.layers.indices where p.layers[k].clip.id==i.id {p.layers[k].clip.tint=t;p.layers[k].clip.worn=w}
        }
        return p
    }
    static func look(_ items:[Reach.Item],_ reach:Reach,trial:[(Reach.Item,Tint,Worn?)],samples:Int,zones:[Zone]=[],cpu:Bool) async throws->[Measured] {
        // A placed picture is measured as it was recorded, not where it lies, and what lies over others does not count.
        let film=project(reach,trial).calm,apart=film.placed,whole=apart ? nil:try await Movie.make(film,cpu:cpu),width=zones.isEmpty ? 240.0:480,common=whole.map{generator($0,width:width)}
        var out:[Measured]=[]
        for i in items {
            try Task.checkCancellation()
            let g:AVAssetImageGenerator,movie:Movie
            if let common,let whole {g=common;movie=whole} else {movie=try await Movie.make(film.alone(i.id),cpu:cpu);g=generator(movie,width:width)}
            let m=try await MediaCache.shared.get(i.clip.path),slot=reach.project.slot(i.id),box=picture(m,i.clip.framing(slot),slot)
            var looks:[Look]=[],moves:[Double]=[],parts=[[Look]](repeating:[],count:zones.count),shots:[(Double,CGImage)]=[]
            let masks=(trial.first{$0.0.id==i.id}?.1 ?? i.clip.tint).from.masks
            for t in moments(i,reach,samples,fps:m.fps) {
                guard let f=frame(g,i,t),let a=Look(f,picture:box) else {continue}
                looks.append(a);if !masks.isEmpty {shots.append((t,f))}
                for (k,z) in zones.enumerated() {if let l=Look(f,picture:z.inside(box)) {parts[k].append(l)}}
                if t+0.2<i.to-0.04,reach.seen(i,i.start+t+0.2),let f2=frame(g,i,t+0.2),let b=Look(f2,picture:box),a.luma.count==b.luma.count {
                    moves.append(Double(zip(a.luma,b.luma).reduce(Float(0)){$0+abs($1.0-$1.1)})/Double(a.luma.count))
                }
            }
            // The mask alone, in the same frames. Found places are looked at in three frames in a row: one that differs from both its neighbours flickers.
            var places:[Measured.Place]=[]
            for (n,x) in masks.enumerated() where !x.off {
                try Task.checkCancellation()
                movie.grades.spotlight=GradeTable.Spotlight(clip:i.id,place:n,plain:true)
                defer {movie.grades.spotlight=nil}
                var all:[(share:Double,inside:Look?,outside:Look?)]=[],jump=0.0,step=1/Double(film.fps)
                step=max(step,1/max(1,m.fps)/max(0.05,i.clip.slowest))
                for (t,f) in shots {
                    guard let q=frame(g,i,t),let s=Look.split(f,q,box) else {continue}
                    all.append(s)
                    guard x.areas.contains(where:{!$0.drawn}),t-step>i.from,t+step<i.to,let q0=frame(g,i,t-step),let q2=frame(g,i,t+step),let s0=Look.split(f,q0,box),let s2=Look.split(f,q2,box) else {continue}
                    jump=max(jump,abs(s0.share-2*s.share+s2.share)/max(0.02,s.share))
                }
                guard !all.isEmpty else {continue}
                func mean(_ l:[Look])->Look? {l.isEmpty ? nil:Look.mean(l)}
                places.append(Measured.Place(number:n+1,name:x.name,words:x.words,share:all.reduce(0){$0+$1.share}/Double(all.count),inside:mean(all.compactMap{$0.inside}),outside:mean(all.compactMap{$0.outside}),jumps:jump>0.15))
            }
            out.append(Measured(item:i,look:looks.isEmpty ? nil:Look.mean(looks),move:moves.isEmpty ? 0:moves.reduce(0,+)/Double(moves.count),count:looks.count,
                                zones:zip(zones,parts).filter{!$0.1.isEmpty}.map{($0.0.name,Look.mean($0.1))},places:places))
        }
        return out
    }
    // Brightness and movement along one item. Only numbers, only from the allowed and visible part.
    static func course(_ i:Reach.Item,_ reach:Reach,cpu:Bool) async throws->[(Double,Double?,Double,[String])] {
        let m=try await MediaCache.shared.get(i.clip.path),slot=reach.project.slot(i.id),box=picture(m,i.clip.framing(slot),slot)
        let g=generator(try await Movie.make(reach.project.calm.alone(i.id),cpu:cpu),width:240),long=i.to-i.from
        let n=min(60,max(1,Int(long/0.25))),step=long/Double(n)
        func light(_ t:Double)->(Look,CGImage)? {
            guard t>=i.from,t<i.to-0.001,reach.seen(i,i.start+t) else {return nil}
            return frame(g,i,t).flatMap{f in Look(f,picture:box).map{($0,f)}}
        }
        var out:[(Double,Double?,Double,[String])]=[]
        for k in 0..<n {
            try Task.checkCancellation()
            let t=i.from+(Double(k)+0.5)*step
            guard let (a,image)=light(t) else {continue}
            // The pair looks forward, near the end back.
            let b=(light(t+0.2) ?? light(t-0.2))?.0
            var move:Double?
            if let b,a.luma.count==b.luma.count {
                var sum:Float=0
                for k in a.luma.indices {sum += abs(a.luma[k]-b.luma[k])}
                move=Double(sum)/Double(a.luma.count)
            }
            out.append((t,move,a.light,Content.find(VNImageRequestHandler(cgImage:image,options:[:]))))
        }
        return out
    }
    // Sudden changes of brightness in the recording, in seconds of the clip. Nil when there is nowhere to keep the measurement, or it would take too long.
    static func jumps(_ i:Reach.Item,_ made:SmoothStore?) async throws->[Even.Jump]? {
        var c=i.clip;c.even=true;c.grade.turn(.light,true)
        guard let made,c.levels,c.span<=180 else {return nil}
        let store=PrepStore(folder:made.folder),need=Prep(kind:.light,path:c.path,from:c.start,to:c.end)
        if store.find(need)==nil {try await store.make(need)} else {store.load([need])}
        return PrepShelf.shared.even(c)?.mine.compactMap{j in
            let a=max(0,c.moment(of:max(c.start,j.from))),b=c.moment(of:min(c.end,j.to));return b>i.from && a<i.to ? Even.Jump(from:a,to:b,stops:j.stops):nil
        }
    }
    // Only the pane of a clip in a split screen.
    static func cut(_ image:CGImage,_ slot:Slot)->CGImage {
        guard slot.pane != nil else {return image}
        let k=Double(image.width)/slot.format.size.width,r=slot.rect
        return image.cropping(to:CGRect(x:r.minX*k,y:r.minY*k,width:r.width*k,height:r.height*k).integral) ?? image
    }
    static func jpeg(_ image:CGImage)->Data? {
        let d=NSMutableData()
        guard let w=CGImageDestinationCreateWithData(d,"public.jpeg" as CFString,1,nil) else {return nil}
        CGImageDestinationAddImage(w,image,[kCGImageDestinationLossyCompressionQuality:0.8] as CFDictionary)
        return CGImageDestinationFinalize(w) ? d as Data:nil
    }
    static func decibels(_ v:Double)->Double {v>0.001 ? (200*log10(v)).rounded()/10:-60}
    // Loudness of one item with its own volume and fades, only inside the allowed part.
    static func sound(_ i:Reach.Item) async throws->[String:Any] {
        guard !i.clip.muted else {return ["element":i.label,"dzwiek":"wyciszony"]}
        let m=try await MediaCache.shared.get(i.clip.path)
        guard m.audio != nil else {return ["element":i.label,"dzwiek":tr("brak")]}
        let peaks=try await Waves.shared.stereo(i.clip.path),c=i.clip,rate=Double(Waves.rate),step=0.05
        // Only whole 20 ms pieces inside the allowed part. One more is skipped at each end, because resampling smears sound across a cut.
        let first=Int((c.source(at:i.from)*rate-0.001).rounded(.up))+1,last=min(peaks.count-1,Int((c.source(at:i.to)*rate+0.001).rounded(.down))-2)
        var values:[Double]=[],t=i.from
        while t<i.to-0.001 {
            let a=max(first,Int(c.source(at:t)*rate)),b=min(last,Int(c.source(at:min(i.to,t+step))*rate))
            let top=a<=b ? peaks[a...b].reduce(Float(0)){max($0,$1.x,$1.y)}:0
            values.append(Double(top)*Meter.gain(c,t,step));t+=step
        }
        var quiet:[[Double]]=[],start:Int?
        for k in 0...values.count {
            if k<values.count,values[k]<0.0056 {if start==nil {start=k}}
            else if let s=start {
                if Double(k-s)*step>=0.5 {quiet.append([Assistant.round(i.from+Double(s)*step),Assistant.round(min(i.to,i.from+Double(k)*step))])}
                start=nil
            }
        }
        let block=max(10,Int((Double(values.count)/120).rounded(.up)))
        let levels=stride(from:0,to:values.count,by:block).map{decibels(values[$0..<min(values.count,$0+block)].max() ?? 0)}
        return ["element":i.label,"szczyt_db":decibels(values.max() ?? 0),"krok_s":Assistant.round(Double(block)*step),"od_s":Assistant.round(i.from),"szczyty_db":levels,"cisza_ponizej_minus_45_db_s":Array(quiet.prefix(100))]
    }
}
