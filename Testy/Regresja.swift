import Foundation
import AVFoundation

@main struct Regression {
    static let rate = 44100
    static let pcm:[String:Any] = [AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:44100,AVNumberOfChannelsKey:1,
        AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false]
    // One video frame of sound: 500 Hz, 1000 Hz and 2000 Hz in consecutive seconds.
    static func tone(_ frame:Int) throws -> CMSampleBuffer {
        let count = rate/30, first = frame*count
        let hz = [500.0,1000.0,2000.0][frame/30]
        let step:Double = 2*Double.pi*hz/Double(rate)
        var samples = [Int16](repeating:0,count:count)
        for i in 0..<count {
            let angle:Double = step*Double(first+i)
            samples[i] = Int16(8000*sin(angle))
        }
        var layout = AudioStreamBasicDescription(mSampleRate:Double(rate),mFormatID:kAudioFormatLinearPCM,
            mFormatFlags:kLinearPCMFormatFlagIsSignedInteger|kLinearPCMFormatFlagIsPacked,mBytesPerPacket:2,mFramesPerPacket:1,
            mBytesPerFrame:2,mChannelsPerFrame:1,mBitsPerChannel:16,mReserved:0)
        var format:CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator:nil,asbd:&layout,layoutSize:0,layout:nil,magicCookieSize:0,magicCookie:nil,extensions:nil,formatDescriptionOut:&format)
        var block:CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator:nil,memoryBlock:nil,blockLength:count*2,blockAllocator:nil,customBlockSource:nil,offsetToData:0,dataLength:count*2,flags:kCMBlockBufferAssureMemoryNowFlag,blockBufferOut:&block)
        guard let format,let block else {throw Failure.message("Dźwięk")}
        CMBlockBufferReplaceDataBytes(with:samples,blockBuffer:block,offsetIntoDestination:0,dataLength:count*2)
        var result:CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator:nil,dataBuffer:block,formatDescription:format,sampleCount:count,
            presentationTimeStamp:CMTime(value:Int64(first),timescale:Int32(rate)),packetDescriptions:nil,sampleBufferOut:&result)
        guard let result else {throw Failure.message("Próbki")}
        return result
    }
    // Middle of every second: nil for silence, otherwise frequency in Hz.
    static func hear(_ asset:AVAsset,seconds:Int) async throws -> [Double?] {
        var sound = [Int16](repeating:0,count:rate*seconds)
        let reader = try AVAssetReader(asset:asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks:try await asset.loadTracks(withMediaType:.audio),audioSettings:pcm)
        reader.add(output)
        guard reader.startReading() else {throw reader.error ?? Failure.message("Reader")}
        while let buffer = output.copyNextSampleBuffer() {
            guard let data = CMSampleBufferGetDataBuffer(buffer) else {continue}
            let at = Int((CMSampleBufferGetPresentationTimeStamp(buffer).seconds*Double(rate)).rounded())
            let count = CMBlockBufferGetDataLength(data)/2
            var chunk = [Int16](repeating:0,count:count)
            CMBlockBufferCopyDataBytes(data,atOffset:0,dataLength:count*2,destination:&chunk)
            for i in 0..<count where sound.indices.contains(at+i) {sound[at+i] = chunk[i]}
        }
        guard reader.status == .completed else {throw reader.error ?? Failure.message("Reader")}
        return (0..<seconds).map {(second:Int)->Double? in
            let from = second*rate+rate*3/10, to = second*rate+rate*7/10
            var energy = 0.0, crossings = 0
            for i in from..<to {
                let value = Double(sound[i])
                energy += value*value
                if (sound[i]<0) != (sound[i+1]<0) {crossings += 1}
            }
            if (energy/Double(to-from)).squareRoot()<100 {return nil}
            return Double(crossings)/2/0.4
        }
    }
    static func near(_ value:Double?,_ hz:Double)->Bool {value.map{abs($0-hz)<40} ?? false}
    static func main() async throws {
        setbuf(stdout,nil);alarm(90);Language.now = .polish
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:dir)}
        let src = dir.appendingPathComponent("source.mov")
        let out = dir.appendingPathComponent("cut.mov")
        let file = dir.appendingPathComponent("test.lumora")
        var plan = Project(clips:[Clip(path:src.path,start:10,end:15),Clip(path:src.path,start:30,end:40)])
        let sample = plan.clips[0]
        precondition(Skim.fraction(-10,width:220)==0 && Skim.fraction(260,width:220)==1)
        precondition(Skim.target(Skim.fraction(110,width:220),clip:sample)==12.5)
        precondition(Skim.target(0,clip:sample)==10 && Skim.target(1,clip:sample)<15)
        precondition(Skim.target(1,clip:sample)>14.99)
        print("OK • przewijanie miniatury, początek, środek, koniec i przesunięcie źródła")
        try plan.cut(0,2,.first)
        try plan.cut(1,8,.last)
        let s = plan.scope(2..<6)
        precondition(s.count==2 && s[0].start==14 && s[0].end==15 && s[1].start==30 && s[1].end==33)
        precondition(plan.scope(0..<3).count==1 && plan.scope(8..<9).isEmpty)
        try plan.cut(0,1,.split)
        precondition(plan.length==8 && plan.scope()[1].start==13)
        try plan.save(file)
        let read = try Project.open(file)
        precondition(plan==read)
        print("OK • zakres AI, granice, cięcia, plik projektu")
        precondition(read.library.count == 1 && read.clips.count == 3)
        var library = Project()
        let first = Clip(path:src.path,start:0,end:40)
        library.addSource(first)
        library.addSource(first)
        library.addSource(Clip(path:out.path,start:0,end:10))
        precondition(library.library.count == 2 && library.clips.isEmpty && library.scope().isEmpty)
        try library.save(file)
        let empty = try Project.open(file)
        precondition(library==empty)
        try library.appendExcerpt(first,from:10,to:15)
        try library.appendExcerpt(first,from:30,to:32)
        precondition(library.scope().map{$0.start} == [10,30] && library.length==7 && library.library.count==2)
        precondition(library.clips.first?.id != library.clips.last?.id)
        do {
            try library.appendExcerpt(first,from:36,to:50)
            fatalError("Odcinek poza źródłem")
        } catch {precondition(library.clips.count==2)}
        try library.save(file)
        let restored = try Project.open(file)
        precondition(restored==library)
        library.clips.removeAll()
        precondition(library.library.count==2 && library.scope().isEmpty)
        print("OK • biblioteka, zgodność 0.1.0, dwa wycinki, bez odrzutów w zakresie AI")
        guard !CommandLine.arguments.contains("--model") else{return}
        let writer = try AVAssetWriter(outputURL:src,fileType:.mov)
        let track = AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:320,AVVideoHeightKey:180])
        let fmt = kCVPixelFormatType_32BGRA
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:track,sourcePixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:fmt])
        writer.add(track)
        let audio = AVAssetWriterInput(mediaType:.audio,outputSettings:pcm)
        writer.add(audio)
        guard writer.startWriting() else {throw writer.error ?? Failure.message("Writer")}
        writer.startSession(atSourceTime:.zero)
        // The writer interleaves tracks, so either input may stay blocked until the other gets data.
        var i = 0, sounds = 0
        var limit = Date().addingTimeInterval(10)
        while i<90 || sounds<90 {
            var moved = false
            if sounds<90 && audio.isReadyForMoreMediaData {
                guard audio.append(try tone(sounds)) else {throw writer.error ?? Failure.message("Dźwięk")}
                sounds += 1;moved = true
                if sounds==90 {audio.markAsFinished()}
            }
            if i==90 || !track.isReadyForMoreMediaData {
                if moved {limit = Date().addingTimeInterval(10);continue}
                if Date()>limit {throw writer.error ?? Failure.message("Timeout: wideo \(i), dźwięk \(sounds)")}
                try await Task.sleep(nanoseconds:1_000_000)
                continue
            }
            var buf:CVPixelBuffer?
            CVPixelBufferCreate(nil,320,180,fmt,nil,&buf)
            let b = buf!
            CVPixelBufferLockBaseAddress(b,[])
            let mem = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to:UInt32.self)
            let color:UInt32 = i<30 ? 0xffff0000 : (i<60 ? 0xff00ff00 : 0xff0000ff)
            mem.initialize(repeating:color,count:CVPixelBufferGetBytesPerRow(b)*180/4)
            CVPixelBufferUnlockBaseAddress(b,[])
            guard adaptor.append(b,withPresentationTime:CMTime(value:Int64(i),timescale:30)) else {throw Failure.message("Klatka")}
            i += 1;limit = Date().addingTimeInterval(10)
            if i==90 {track.markAsFinished()}
        }
        writer.endSession(atSourceTime:time(3))
        await writer.finishWriting()
        guard writer.status == .completed else {throw writer.error ?? Failure.message("Writer")}
        let source = try await Movie.probe(src)
        let thumb = AVAssetImageGenerator(asset:AVURLAsset(url:src))
        thumb.requestedTimeToleranceBefore = .zero
        thumb.requestedTimeToleranceAfter = .zero
        for (x,channel) in [(180.0,2),(108.0,1),(36.0,0)] {
            let at = Skim.target(Skim.fraction(x,width:216),clip:source)
            let picture = try thumb.copyCGImage(at:time(at),actualTime:nil)
            var pixel = [UInt8](repeating:0,count:4)
            pixel.withUnsafeMutableBytes {p in
                let ctx = CGContext(data:p.baseAddress,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                ctx.draw(picture,in:CGRect(x:0,y:0,width:1,height:1))
            }
            precondition(pixel[channel]>170)
        }
        print("OK • współrzędne miniatury wskazują właściwe klatki wideo B/G/R")
        var rough = Project()
        rough.addSource(source)
        rough.addSource(Clip(path:dir.appendingPathComponent("unused.mov").path,start:0,end:5))
        try rough.appendExcerpt(source,from:2,to:3)
        try rough.appendExcerpt(source,from:0,to:1)
        rough.clips[1].muted=true
        let m = try await Movie.make(rough)
        try await m.export(out,protecting:[src.path])
        print("Eksport zakończony")
        let saved = try await Movie.probe(out)
        precondition(abs(saved.length-2)<0.04)
        let generator = AVAssetImageGenerator(asset:AVURLAsset(url:out))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        for (t,index) in [(0.5,2),(1.5,0)] {
            let frame = try generator.copyCGImage(at:time(t),actualTime:nil)
            precondition(frame.width==1920 && frame.height==1080)
            var pixel = [UInt8](repeating:0,count:4)
            pixel.withUnsafeMutableBytes {p in
                let ctx = CGContext(data:p.baseAddress,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                ctx.draw(frame,in:CGRect(x:0,y:0,width:1,height:1))
            }
            print("RGB",pixel)
            precondition(pixel[index]>170 && pixel[1]<80)
        }
        print("OK • H.264, eksport 1080p, 2 s, właściwa kolejność kolorów, środek wycięty")
        let exported = try await hear(AVURLAsset(url:out),seconds:2)
        print("Dźwięk eksportu, Hz:",exported)
        precondition(near(exported[0],2000) && exported[1]==nil)
        rough.clips[0].muted=true;rough.clips[1].muted=false
        let late = try await hear(try await Movie.make(rough).asset,seconds:2)
        print("Cisza przed dźwiękiem, Hz:",late)
        precondition(late[0]==nil && near(late[1],500))
        print("OK • dźwięk po cięciu, wyciszenie na końcu i na początku osi")
        let before = try Data(contentsOf:src)
        let link = dir.appendingPathComponent("link.mov")
        try FileManager.default.createSymbolicLink(at:link,withDestinationURL:src)
        for target in [src,link] {
            var refused = false
            do {try await m.export(target,protecting:[src.path])} catch {refused = true}
            precondition(refused)
        }
        let after = try Data(contentsOf:src)
        precondition(after==before)
        var short = Project()
        short.addSource(source)
        try short.appendExcerpt(source,from:0,to:1)
        try await Movie.make(short).export(out,protecting:[src.path])
        let replaced = try await Movie.probe(URL(fileURLWithPath:out.path))
        precondition(abs(replaced.length-1)<0.04)
        print("OK • zastąpienie eksportu, oryginał nietknięty")
    }
}
