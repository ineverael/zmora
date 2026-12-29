import Foundation
import AVFoundation

struct Media {
    let asset:AVURLAsset
    let video:AVAssetTrack?
    let range:CMTimeRange
    let transform:CGAffineTransform
    let size:CGSize
    let fps:Double
    let hdr:Bool
    let tagged:Bool     // says what its numbers mean. Log recordings from an iPhone do not
    let log:Bool        // looks like a log recording
    let ten:Bool
    let recorded:Profile?   // kind of log written in the file. Nil when nothing is written, or a kind Zmora does not know
    let stated:Bool     // the file itself says that it is log
    let audio:AVAssetTrack?
    let audioRange:CMTimeRange
    // Apple writes the kind in an atom called "logs". The word for Apple Log 2 is not known yet, so it counts as unknown.
    static func kind(_ e:[String:Any])->(stated:Bool,profile:Profile?) {
        let raw = (e[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms as String] as? [String:Any])?["logs"]
        for d in (raw as? Data).map({[$0]}) ?? raw as? [Data] ?? [] where d.count<=64 && d.starts(with:Data("com.apple.rec2020.apple-log".utf8)) {
            if d.dropFirst(27).allSatisfy({$0==0}) {return (true,.appleLog)}
        }
        if #available(macOS 14.2,*),let v = e[kCMFormatDescriptionExtension_LogTransferFunction as String] as? String {return (true,v==kCMFormatDescriptionLogTransferFunction_AppleLog as String ? .appleLog:nil)}
        return (raw != nil,nil)
    }
    static func read(_ url:URL) async throws->Media {
        let asset = AVURLAsset(url:url)
        let video = try await asset.loadTracks(withMediaType:.video).first
        let audio = try await asset.loadTracks(withMediaType:.audio).first
        guard video != nil || audio != nil else {throw Failure.message(tr("Brak obrazu i dźwięku w ")+url.lastPathComponent)}
        var range=CMTimeRange.zero,transform=CGAffineTransform.identity,size=CGSize.zero,fps=0.0,hdr=false,tagged=true,log=false,ten=false,kind:(stated:Bool,profile:Profile?)=(false,nil)
        if let video {
            range = try await video.load(.timeRange)
            transform = try await video.load(.preferredTransform)
            size = try await video.load(.naturalSize)
            fps = Double(try await video.load(.nominalFrameRate));if fps<1 {fps = 0}    // a photo has no frames to count
            hdr = try await video.load(.mediaCharacteristics).contains(.containsHDRVideo)
            if let d = try await video.load(.formatDescriptions).first {
                let e = CMFormatDescriptionGetExtensions(d) as? [String:Any] ?? [:]
                tagged = e[kCMFormatDescriptionExtension_TransferFunction as String] != nil
                kind = Media.kind(e)
                log = kind.stated || e.keys.contains{$0.contains("LogTransferFunction")} || (!tagged && (e[kCMFormatDescriptionExtension_ColorPrimaries as String] as? String)?.contains("2020") == true)
                ten = hdr || (e["BitsPerComponent"] as? Int ?? 8)>8
            }
        }
        let sound = try await audio?.load(.timeRange) ?? .zero
        return Media(asset:asset,video:video,range:range,transform:transform,size:size,fps:fps,hdr:hdr,tagged:tagged,log:log,ten:ten,recorded:kind.profile,stated:kind.stated,audio:audio,audioRange:sound)
    }
}
// Opened files stay open between edits. A changed file on disk is read again.
actor MediaCache {
    static let shared = MediaCache()
    private var items:[String:(stamp:String,task:Task<Media,Error>)] = [:]
    private(set) var opened = 0
    static func stamp(_ path:String)->String? {
        guard let a = try? FileManager.default.attributesOfItem(atPath:URL(fileURLWithPath:path).resolvingSymlinksInPath().path) else {return nil}
        let date = (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(a[.size] ?? 0)|\(date)|\(a[.systemFileNumber] ?? 0)"
    }
    func get(_ path:String) async throws->Media {
        let url = URL(fileURLWithPath:path)
        guard let stamp = MediaCache.stamp(path) else {
            items[path]=nil
            throw Failure.message(tr("Brakuje pliku ")+url.lastPathComponent+tr(". Podłącz dysk lub wskaż plik."))
        }
        if let known = items[path],known.stamp==stamp {return try await known.task.value}
        opened += 1
        let task = Task {try await Media.read(url)}
        if items.count>300 {items.removeAll()}
        items[path]=(stamp,task)
        do {return try await task.value}
        catch {if items[path]?.stamp==stamp {items[path]=nil};throw error}
    }
}
struct Movie {
    let asset:AVMutableComposition
    let video:AVMutableVideoComposition
    let mix:AVMutableAudioMix?
    let grades:GradeTable
    let format:Format
    let fps:Int
    var calm:[UUID:String] = [:]        // clips read from finished steadied files, and what those were made for
    var hdr:Bool {grades.hdr}
    static func probe(_ url:URL) async throws -> Clip {
        let m = try await MediaCache.shared.get(url.path)
        guard m.video != nil else {throw Failure.message(tr("Brak obrazu w ")+url.lastPathComponent)}
        let clip = Clip(path:url.path,start:max(0,m.range.start.seconds),end:m.range.end.seconds)
        try Project(clips:[clip]).validate()
        return clip
    }
    static func probeSound(_ url:URL) async throws -> Clip {
        let m = try await MediaCache.shared.get(url.path)
        guard m.audio != nil else {throw Failure.message(tr("Brak dźwięku w ")+url.lastPathComponent)}
        return Clip(path:url.path,start:max(0,m.audioRange.start.seconds),end:m.audioRange.end.seconds)
    }
    private static func pad(_ track:AVMutableCompositionTrack,to t:CMTime) {
        let end = track.segments.isEmpty ? CMTime.zero : track.timeRange.end
        if t > end {track.insertEmptyTimeRange(CMTimeRange(start:end,end:t))}
    }
    private static func lay(_ c:Clip,_ source:AVAssetTrack,_ range:CMTimeRange,on track:AVMutableCompositionTrack,at:CMTime,lasting:CMTime,fill:Bool,shift:Double = 0) throws {
        // Sound loses short taps where its pieces meet, so it gets longer ones, as long as it stays within 0.02 s of the picture.
        let slope = max(0.0001,c.steepest)
        let step = fill ? 0.1 : min(0.5,max(0.1,(0.16*c.slowest/slope).squareRoot()))
        let steps = c.constant ? 1 : min(400,max(2,Int((c.length/step).rounded(.up))))
        func out(_ k:Int)->CMTime {k==steps ? at+lasting : at+time(lasting.seconds*Double(k)/Double(steps))}
        func from(_ k:Int)->CMTime {k==0 ? time(c.start+shift) : (k==steps ? time(c.end+shift) : time(c.source(at:c.length*Double(k)/Double(steps))+shift))}
        for k in 0..<steps {
            let want = CMTimeRange(start:from(k),end:from(k+1))
            let piece = CMTimeRangeGetIntersection(want,otherRange:range)
            guard piece.duration.seconds > 0 else {continue}
            var start = out(k), lasts = out(k+1)-out(k)
            if (!fill || shift != 0) && piece != want {
                let ratio = lasts.seconds/want.duration.seconds
                if c.speed==1 && c.constant {start = start+(piece.start-want.start);lasts = piece.duration}
                else {start = start+time((piece.start-want.start).seconds*ratio);lasts = time(piece.duration.seconds*ratio)}
            }
            pad(track,to:start)
            try track.insertTimeRange(piece,of:source,at:start)
            if CMTimeCompare(piece.duration,lasts) != 0 {
                track.scaleTimeRange(CMTimeRange(start:start,duration:piece.duration),toDuration:lasts)
            }
        }
    }
    private final class Lane {
        let track:AVMutableCompositionTrack
        var end = CMTime.zero
        var sound:AVMutableAudioMixInputParameters?
        var heard:(track:AVAssetTrack,range:CMTimeRange)?   // the recording that ends this track
        var level:(volume:Float,free:CMTime,end:CMTime)?    // how the last sound ends, and since when its volume does not change
        init(_ t:AVMutableCompositionTrack){track=t}
        // The system glides from one volume to the next, so without a hold a sound would slowly take the volume of the one after it.
        func hold(before v:Float) {
            guard let l = level,l.volume != v else {return}
            let start = CMTimeMaximum(l.free,l.end-time(0.01))
            if (l.end-start).seconds>0.001 {sound?.setVolumeRamp(fromStartVolume:l.volume,toEndVolume:l.volume,timeRange:CMTimeRange(start:start,end:l.end))}
        }
    }
    // proxies: original path -> smaller picture for preview. Sound always comes from originals.
    // fine: every sample of motion blur, for export. Anything watched live takes at most 4.
    // So does a picture above full HD: 8 readings of 4K made export 7.6 times longer, 4 only 3.4 times.
    static func make(_ project:Project,proxies:[String:URL] = [:],preview:Bool = false,fine:Bool = false,cpu:Bool = false,smooth:SmoothStore? = nil,hdr:Bool = false,media:MediaCache = .shared) async throws -> Movie {
        try project.validate()
        let prep = smooth.map{PrepStore(folder:$0.folder)}
        if let prep {
            let needs = await project.preps(media)
            prep.load(needs)
            let found = FoundStore(folder:prep.folder),sought = project.foundNeeds();FoundShelf.shared.load(sought,found)
            if fine,let lost = found.missing(sought).first {throw Failure.message(trName(lost.quest.kind.stage)+tr(" w „")+URL(fileURLWithPath:lost.path).lastPathComponent+tr("”. Poczekaj na koniec albo to wyłącz."))}
            if fine,let lost = prep.missing(needs).first {throw Failure.message(trName(lost.kind.stage)+tr(" w „")+URL(fileURLWithPath:lost.path).lastPathComponent+tr("”. Poczekaj na koniec albo to wyłącz."))}
        }
        guard !project.clips.isEmpty else {throw Failure.message(tr("Brak klipów."))}
        // Export must not quietly lose a missing LUT.
        if !preview {for path in Set((project.clips+project.layers.map{$0.clip}).flatMap{[$0.grade.lut,$0.grade.inputLut,$0.worn?.style.grade.lut].compactMap{$0}}) {_ = try Luts.shared.load(path)}}
        let asset = AVMutableComposition()
        func lane(_ type:AVMediaType,_ list:inout [Lane],at:CMTime)throws->Lane {
            if let l = list.first(where:{$0.end<=at}) {return l}
            guard let t = asset.addMutableTrack(withMediaType:type,preferredTrackID:kCMPersistentTrackID_Invalid) else {throw Failure.message(tr("Nie można utworzyć ścieżki."))}
            let l = Lane(t);list.append(l);return l
        }
        var main:[Lane] = [],over:[Lane] = [],more:[Lane] = [],sounds:[Lane] = []
        var shaped = false
        // A steadied clip already drawn into a file is only read.
        var calm:[UUID:String] = [:]
        func picture(_ c:Clip) async throws->(AVAssetTrack,CMTimeRange,Media,Double,Step.Picture.Source) {
            let x = try await source(c)
            guard preview,let smooth,c.glides,let need = await project.calmNeed(c.id,smooth,media),let u = CalmStore(folder:smooth.folder).find(need),let p = try? await media.get(u.path),let v = p.video else {return x}
            calm[c.id] = need.mark
            return (v,CMTimeRange(start:time(max(0,need.from)),end:CMTimeMinimum(time(need.to),p.range.end)),x.2,x.3,p.hdr ? .hdr:(p.tagged ? .sdr:.raw))
        }
        // The last two: frames a second that the picture really has, and what its numbers mean.
        func source(_ c:Clip) async throws->(AVAssetTrack,CMTimeRange,Media,Double,Step.Picture.Source) {
            let m = try await media.get(c.path)
            guard let v = m.video else {throw Failure.message(tr("Brak ścieżki wideo: ")+c.name)}
            guard c.start >= m.range.start.seconds-0.0001, c.end <= m.range.end.seconds+0.0001 else {throw Failure.message(tr("Zmieniła się długość ")+c.name)}
            guard CGRect(origin:.zero,size:m.size).applying(m.transform).width > 0 else {throw Failure.message(tr("Nieznany rozmiar obrazu."))}
            func kind(_ m:Media)->Step.Picture.Source {m.hdr ? .hdr:(m.tagged ? .sdr:.raw)}
            // Without its objects first, then slowed down.
            var c = c,clean:(AVAssetTrack,CMTimeRange,Media)?
            if let need = project.eraseNeed(c,m) {
                if let f = smooth.flatMap({EraseStore(folder:$0.folder).find(need)}),let p = try? await media.get(f.url.path),let pv = p.video {
                    clean = (pv,CMTimeRange(start:time(f.from),end:CMTimeMinimum(time(f.to),p.range.end)),p);c.path = f.url.path
                } else if fine {throw Failure.message(tr("Obiekt w „")+c.name+tr("” nie jest jeszcze usunięty. Poczekaj na koniec albo cofnij usuwanie."))}
            }
            if let smooth,let need = project.need(c,clean?.2 ?? m) {
                if let f = smooth.find(need),let p = try? await media.get(f.url.path),let pv = p.video {
                    return (pv,CMTimeRange(start:time(f.from),end:CMTimeMinimum(time(f.to),p.range.end)),m,m.fps*Double(f.times),kind(p))
                }
                if fine {throw Failure.message(tr("Płynne zwolnienie „")+c.name+tr("” nie jest jeszcze przeliczone. Poczekaj na koniec albo je wyłącz."))}
            }
            if let clean {return (clean.0,clean.1,m,m.fps,kind(clean.2))}
            if let url = proxies[c.path],let p = try? await media.get(url.path),let pv = p.video,abs(p.range.duration.seconds-m.range.duration.seconds)<0.1 {
                return (pv,p.range,m,m.fps,kind(p))
            }
            return (v,m.range,m,m.fps,kind(m))
        }
        // Motion blur reads the same clip a few more times, every time a little later. No sample leaves the clip, so its end simply has fewer.
        func smear(_ c:Clip,_ source:AVAssetTrack,_ range:CMTimeRange,_ m:Media,_ fps:Double,at:CMTime,lasting:CMTime) throws->[CMPersistentTrackID] {
            let n = min(fine && m.size.width*m.size.height<=1920*1200 ? 8:4,c.samples(fps:fps,out:Double(project.fps)))
            return try (1..<max(1,n)).compactMap{k in
                let late = c.blend/Double(project.fps)*Double(k)/Double(n),rest = lasting-time(late)
                guard c.length-late>0.001,rest.seconds>0.001 else {return nil}
                let l = try lane(.video,&more,at:at)
                try lay(c.part(late,c.length),source,range,on:l.track,at:at,lasting:rest,fill:true)
                l.end = at+lasting
                return l.track.trackID
            }
        }
        // The echo reads the same clip a little earlier. At its start there is nothing earlier, so the echo grows from nothing.
        func ghosts(_ c:Clip,_ source:AVAssetTrack,_ range:CMTimeRange,at:CMTime,lasting:CMTime) throws->[CMPersistentTrackID] {
            guard c.echo>0 else {return []}
            return try (1...3).compactMap{k in
                let late = 0.07*Double(k),rest = lasting-time(late)
                guard c.length-late>0.05,rest.seconds>0.05 else {return nil}
                let l = try lane(.video,&more,at:at)
                try lay(c.part(0,c.length-late),source,range,on:l.track,at:at+time(late),lasting:rest,fill:true)
                l.end = at+lasting
                return l.track.trackID
            }
        }
        // Taking noise out reads the recorded frame before and the one after, also from outside the clip. Where the recording ends there is none.
        func near(_ c:Clip,_ source:AVAssetTrack,_ range:CMTimeRange,_ m:Media,at:CMTime,lasting:CMTime,before:CMTime = .zero,after:CMTime = .zero) throws->[CMPersistentTrackID] {
            guard c.quieted,m.fps>=1 else {return []}
            return try [-1/m.fps,1/m.fps].map{d in
                let l = try lane(.video,&more,at:at-before)
                if before.seconds>0 {try tail(c,source,range,on:l.track,at:at-before,lasting:before,head:true,freeze:true,shift:d)}
                try lay(c,source,range,on:l.track,at:at,lasting:lasting,fill:true,shift:d)
                if after.seconds>0 {try tail(c,source,range,on:l.track,at:at+lasting,lasting:after,head:false,freeze:true,shift:d)}
                l.end = at+lasting+after
                return l.track.trackID
            }
        }
        // The clip goes on past its edges for a dissolve. Where the recording ends, its last frame stands.
        func tail(_ c:Clip,_ source:AVAssetTrack,_ range:CMTimeRange,on track:AVMutableCompositionTrack,at:CMTime,lasting:CMTime,head:Bool,freeze:Bool,shift:Double = 0) throws {
            let v = head ? c.speed:c.speedEnd,need = lasting.seconds*v
            let room = max(0,head ? c.start-range.start.seconds:range.end.seconds-c.end)
            // Leftovers shorter than a frame join the moving part.
            let use = need-room<1.0/30 && room>0.05 ? min(room,need):(room>=1.0/30 ? min(room,need):0)
            var moving = min(lasting,time(use/v));if lasting.seconds-moving.seconds<1.0/60,use>0 {moving = lasting}
            let still = lasting-moving
            let live = head ? at+still:at,stand = head ? at:at+moving
            func put() throws {
                guard use>0,moving.seconds>0.001 else {return}
                var p = c;p.start = head ? c.start-use:c.end;p.end = head ? c.start:c.end+use;p.steadyPace(v,v)
                try lay(p,source,range,on:track,at:live,lasting:moving,fill:freeze,shift:shift)
            }
            func hold() throws {
                guard freeze,shift==0,still.seconds>0.001 else {return}
                let edge = head ? max(range.start.seconds,c.start-use):min(range.end.seconds,c.end+use)-1.0/30
                pad(track,to:stand)
                let r = CMTimeRange(start:time(max(range.start.seconds,edge)),duration:time(1.0/30))
                try track.insertTimeRange(r,of:source,at:stand);track.scaleTimeRange(CMTimeRange(start:stand,duration:r.duration),toDuration:still)
            }
            if head {try hold();try put()} else {try put();try hold()}
        }
        // before and after: how far a dissolve reaches out. dipIn and dipOut: half of a transition through black or white.
        func hear(_ c:Clip,at:CMTime,lasting:CMTime,before:CMTime = .zero,after:CMTime = .zero,dipIn:Double = 0,dipOut:Double = 0,duck:Double = 0) async throws {
            guard !c.muted else {return}
            let m = try await media.get(c.path)
            guard var source = m.audio,CMTimeRangeGetIntersection(CMTimeRange(start:time(c.start),end:time(c.end)),otherRange:m.audioRange).duration.seconds>0 else {return}
            var c = c,range = m.audioRange
            // The cleaned sound lies in a file of its own, which begins at another moment.
            if let prep,let need = project.windNeed(c),let f = prep.find(need),let w = try? await media.get(f.url.path),let track = w.audio {
                source = track;range = w.audioRange;c.end = min(range.end.seconds,c.end-f.from);c.start = max(0,c.start-f.from)
            }
            let from = at-before,to = at+lasting+after,l = try lane(.audio,&sounds,at:from)
            if before.seconds>0 {try tail(c,source,range,on:l.track,at:from,lasting:before,head:true,freeze:false)}
            try lay(c,source,range,on:l.track,at:at,lasting:lasting,fill:false)
            if after.seconds>0 {try tail(c,source,range,on:l.track,at:at+lasting,lasting:after,head:false,freeze:false)}
            l.end = to;l.heard = (source,range)
            let p = l.sound ?? AVMutableAudioMixInputParameters(track:l.track)
            l.sound = p
            let v = Float(c.volume)
            let crossIn = before.seconds*2,crossOut = after.seconds*2
            var a = max(c.fadeIn,crossIn,dipIn), b = max(c.fadeOut,crossOut,dipOut)
            let whole = (to-from).seconds
            if a+b>whole {let k = whole/(a+b);a *= k;b *= k}
            if duck>0,!talk.isEmpty {
                // Fades and speech together make one line without overlaps.
                let s = from.seconds,e = to.seconds
                func level(_ t:Double)->Float {
                    let fade = min(a>0.001 ? min(1,max(0,(t-s)/a)):1,b>0.001 ? min(1,max(0,(e-t)/b)):1)
                    return Float(Double(v)*fade*Duck.gain(t,talk,duck))
                }
                let all = ([s,e]+[s+a,e-b].filter{$0>s && $0<e}+Duck.corners(talk,s,e)).sorted()
                l.hold(before:level(s));l.level = nil
                p.setVolume(level(s),at:from)
                for (x,y) in zip(all,all.dropFirst()) where y-x>0.002 {
                    p.setVolumeRamp(fromStartVolume:level(x),toEndVolume:level(y),timeRange:CMTimeRange(start:time(x),end:time(y)))
                }
                shaped = true;return
            }
            l.hold(before:a>0.001 ? 0 : v)
            p.setVolume(a>0.001 ? 0 : v,at:from)
            // Two different sounds keep their loudness when the middle of the crossing is at 71%, not at half.
            func ramp(_ x:Double,_ start:CMTime,_ rising:Bool,_ cross:Bool) {
                guard cross else {p.setVolumeRamp(fromStartVolume:rising ? 0:v,toEndVolume:rising ? v:0,timeRange:CMTimeRange(start:start,duration:time(x)));return}
                let half = time(x/2),mid = v*0.7071
                p.setVolumeRamp(fromStartVolume:rising ? 0:v,toEndVolume:mid,timeRange:CMTimeRange(start:start,duration:half))
                p.setVolumeRamp(fromStartVolume:mid,toEndVolume:rising ? v:0,timeRange:CMTimeRange(start:start+half,duration:half))
            }
            if a>0.001 {ramp(a,from,true,crossIn>0 && crossIn>=c.fadeIn)}
            if b>0.001 {ramp(b,to-time(b),false,crossOut>0 && crossOut>=c.fadeOut)}
            l.level = b>0.001 ? nil:(v,from+time(a+0.001),to)
            if v != 1 || a>0.001 || b>0.001 {shaped = true}
        }
        let talk = project.layers.contains{$0.duck>0} ? project.talking():[]
        var scenes:[(CMTimeRange,Step.Picture)] = [],tops:[(CMTimeRange,Step.Picture,Layer)] = []
        var cursor = CMTime.zero,previous:Step.Picture?,open = CMTime.zero
        for (i,c) in project.clips.enumerated() {
            let (track,range,m,rate,source) = try await picture(c)
            let used = CMTimeRange(start:CMTimeMaximum(time(c.start),m.range.start),end:CMTimeMinimum(time(c.end),m.range.end))
            let lasting = c.speed==1 && c.constant ? used.duration : time(c.length)
            let into = project.joint(i),out = project.joint(i+1)
            func half(_ j:Join?,_ dissolve:Bool)->CMTime {j.map{$0.kind.crosses==dissolve ? time($0.length/2):.zero} ?? .zero}
            let before = half(into,true),after = half(out,true)
            let l = try lane(.video,&main,at:cursor-before)
            if before.seconds>0 {try tail(c,track,range,on:l.track,at:cursor-before,lasting:before,head:true,freeze:true)}
            try lay(c,track,range,on:l.track,at:cursor,lasting:lasting,fill:true)
            if after.seconds>0 {try tail(c,track,range,on:l.track,at:cursor+lasting,lasting:after,head:false,freeze:true)}
            l.end = cursor+lasting+after
            let later = try smear(c,track,range,m,rate,at:cursor,lasting:lasting)
            var now = Step.Picture(track:l.track.trackID,later:later,clip:c.id,size:m.size,transform:m.transform,start:cursor.seconds,length:lasting.seconds)
            now.calm = calm[c.id] != nil;now.source = source;now.ghosts = try ghosts(c,track,range,at:cursor,lasting:lasting);now.near = try near(c,track,range,m,at:cursor,lasting:lasting,before:before,after:after);now.dense = m.fps>0 ? max(1,Int((rate/m.fps).rounded())):1
            if let into,let old = previous {
                let h = time(into.length/2),a = cursor-h,b = cursor+h
                var x = now;x.turn = Step.Picture.Turn(kind:into.kind,start:a.seconds,length:(b-a).seconds)
                if into.kind.crosses {x.under = [old];scenes.append((CMTimeRange(start:a,end:b),x))}
                else {
                    var y = old;y.turn = x.turn
                    scenes.append((CMTimeRange(start:a,end:cursor),y));scenes.append((CMTimeRange(start:cursor,end:b),x))
                }
                open = b
            }
            let close = cursor+lasting-(out.map{time($0.length/2)} ?? .zero)
            if close>open {scenes.append((CMTimeRange(start:open,end:close),now))}
            previous = now;open = close
            if !project.main.silent {try await hear(c,at:cursor,lasting:lasting,before:before,after:after,dipIn:half(into,false).seconds,dipOut:half(out,false).seconds)}
            cursor = cursor+lasting
        }
        for layer in project.layers {
            // Music that is added later, for example in Instagram, plays only here.
            if layer.off || (layer.guide && !preview) {continue}
            guard let (at,c) = project.visible(layer) else {continue}
            let start = time(at), lasting = CMTimeMinimum(time(c.length),cursor-start)
            guard lasting.seconds>0.001 else {continue}
            if layer.kind == .video {
                let (track,range,m,rate,source) = try await picture(c)
                let l = try lane(.video,&over,at:start)
                try lay(c,track,range,on:l.track,at:start,lasting:lasting,fill:true)
                l.end = start+lasting
                let later = try smear(c,track,range,m,rate,at:start,lasting:lasting)
                // The strength runs over the whole overlay, also over a part hidden before the start of the film.
                var top = Step.Picture(track:l.track.trackID,later:later,clip:c.id,size:m.size,transform:m.transform,start:project.origin(layer),length:layer.clip.length,pane:layer.pane)
                top.calm = calm[c.id] != nil;top.source = source;top.ghosts = try ghosts(c,track,range,at:start,lasting:lasting);top.near = try near(c,track,range,m,at:start,lasting:lasting);top.dense = m.fps>0 ? max(1,Int((rate/m.fps).rounded())):1
                tops.append((CMTimeRange(start:start,duration:lasting),top,layer))
            }
            try await hear(c,at:start,lasting:lasting,duck:layer.duck)
        }
        if preview,let metro = project.metro,metro.click,let u = try? metro.sound(cursor.seconds) {
            let m = try await media.get(u.path)
            if let track = m.audio {
                let l = try lane(.audio,&sounds,at:.zero),r = CMTimeRange(start:.zero,duration:CMTimeMinimum(cursor,m.audioRange.duration))
                try l.track.insertTimeRange(r,of:track,at:.zero);l.end = r.end
            }
        }
        // macOS 27 cuts the end of a sound with a changed speed when nothing follows it on its track. So something silent follows.
        // Older systems end it well, and there the addition would only make it a little longer.
        for l in sounds where Conform.on {
            guard let (track,range) = l.heard,let p = l.sound,let m = l.track.segments.last?.timeMapping,abs(m.source.duration.seconds-m.target.duration.seconds)>0.0005 else {continue}
            let end = l.track.timeRange.end,more = CMTimeMinimum(CMTimeMinimum(time(0.5),range.duration),cursor-end)
            guard more.seconds>0.001 else {continue}
            try l.track.insertTimeRange(CMTimeRange(start:range.start,duration:more),of:track,at:end)
            l.hold(before:0);p.setVolume(0,at:end);shaped = true
        }
        let grades = GradeTable()
        grades.reel = Reel(asset);grades.set(project);grades.hdr = hdr
        var edges = Set((scenes.map{$0.0}+tops.map{$0.0}).flatMap{[$0.start.convertScale(scale,method:.default).value,$0.end.convertScale(scale,method:.default).value]})
        edges.insert(0)
        let sorted = edges.sorted()
        let video = AVMutableVideoComposition()
        let ordinary = (scenes.map{$0.1}+tops.map{$0.1}).allSatisfy{$0.source == .sdr && $0.under.allSatisfy{$0.source == .sdr}}
        video.customVideoCompositorClass = preview && !hdr && ordinary ? LiveRenderer.self:((project.clips+project.layers.map{$0.clip}).contains{$0.grade.exact==true} ? RichRenderer.self:Renderer.self)
        video.renderSize = project.format.size
        video.frameDuration = CMTime(value:1,timescale:CMTimeScale(project.fps))
        // The montage is SDR, only an HDR export is not. Sources are converted, never passed on with wrong tags.
        video.colorPrimaries = hdr ? AVVideoColorPrimaries_ITU_R_2020:AVVideoColorPrimaries_ITU_R_709_2
        video.colorTransferFunction = hdr ? AVVideoTransferFunction_ITU_R_2100_HLG:AVVideoTransferFunction_ITU_R_709_2
        video.colorYCbCrMatrix = hdr ? AVVideoYCbCrMatrix_ITU_R_2020:AVVideoYCbCrMatrix_ITU_R_709_2
        var i = 0
        video.instructions = zip(sorted,sorted.dropFirst()).compactMap {a,b in
            let start = CMTime(value:a,timescale:scale), range = CMTimeRange(start:start,end:CMTime(value:b,timescale:scale))
            while i+1<scenes.count,scenes[i].0.end<=start {i += 1}
            // A whole overlay hides the rest completely. Panes leave the clip under them visible until all are taken.
            let active = tops.filter{$0.0.containsTime(start)},stack = Project.stack(active.map{$0.2},project.format)
            let shown = (stack.base && !project.main.hidden ? [scenes[i].1]:[])+stack.over.compactMap{l in active.first{$0.2.id==l.id}?.1}
            return Step(range,shown,grades,preview:preview,cpu:cpu)
        }
        var mix:AVMutableAudioMix?
        if shaped {mix = AVMutableAudioMix();mix?.inputParameters = sounds.compactMap{$0.sound}}
        return Movie(asset:asset,video:video,mix:mix,grades:grades,format:project.format,fps:project.fps,calm:calm)
    }
    func item()->AVPlayerItem {
        let item = AVPlayerItem(asset:asset)
        item.videoComposition = video;item.audioMix = mix;item.audioTimePitchAlgorithm = .spectral
        return item
    }
    // Compares file identity too, so links and letter case cannot hide an original.
    static func sameFile(_ a:String,_ b:String)->Bool {
        let x = URL(fileURLWithPath:a).resolvingSymlinksInPath(), y = URL(fileURLWithPath:b).resolvingSymlinksInPath()
        if x.path==y.path {return true}
        guard let i = try? x.resourceValues(forKeys:[.fileResourceIdentifierKey]).fileResourceIdentifier,
              let j = try? y.resourceValues(forKeys:[.fileResourceIdentifierKey]).fileResourceIdentifier else {return false}
        return i.isEqual(j)
    }
}
extension Project {
    func origin(_ l:Layer)->Double {
        (l.anchor.flatMap{id in clips.firstIndex{$0.id==id}}.map(offset) ?? 0)+l.at
    }
    // The part of a layer that lies on the main track, with its place on the timeline.
    func visible(_ l:Layer)->(Double,Clip)? {
        let start = origin(l), a = max(0,start), b = min(length,start+l.clip.length)
        guard b-a >= 1.0/60 else {return nil}
        return (a,a==start && b==start+l.clip.length ? l.clip : l.clip.part(a-start,b-start))
    }
}
