import Foundation
import AVFoundation
import CoreImage

func check(_ ok:Bool,_ what:String,line:Int = #line) {
    if !ok {print("BŁĄD w linii \(line): "+what);exit(1)}
}
func same(_ a:Double,_ b:Double,_ e:Double = 0.0001)->Bool {abs(a-b)<e}
func fails(_ work:() async throws->Void) async->Bool {do {try await work();return false} catch {return true}}
let trace = ProcessInfo.processInfo.environment["ZMORA_TRACE"] != nil
typealias RGB = (Double,Double,Double)
enum Lab {
    static let pcm:[String:Any] = [AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:44100,AVNumberOfChannelsKey:1,
        AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false]
    static func sound(_ first:Int,_ count:Int,_ hz:(Double)->Double) throws->CMSampleBuffer {
        var samples = [Int16](repeating:0,count:count)
        for i in 0..<count {let t = Double(first+i)/44100;samples[i] = Int16(8000*sin(2*Double.pi*hz(t)*t))}
        var d = AudioStreamBasicDescription(mSampleRate:44100,mFormatID:kAudioFormatLinearPCM,mFormatFlags:kLinearPCMFormatFlagIsSignedInteger|kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket:2,mFramesPerPacket:1,mBytesPerFrame:2,mChannelsPerFrame:1,mBitsPerChannel:16,mReserved:0)
        var f:CMAudioFormatDescription?,b:CMBlockBuffer?,s:CMSampleBuffer?
        CMAudioFormatDescriptionCreate(allocator:nil,asbd:&d,layoutSize:0,layout:nil,magicCookieSize:0,magicCookie:nil,extensions:nil,formatDescriptionOut:&f)
        CMBlockBufferCreateWithMemoryBlock(allocator:nil,memoryBlock:nil,blockLength:count*2,blockAllocator:nil,customBlockSource:nil,offsetToData:0,dataLength:count*2,flags:kCMBlockBufferAssureMemoryNowFlag,blockBufferOut:&b)
        guard let f,let b else {throw Failure.message("Dźwięk")}
        CMBlockBufferReplaceDataBytes(with:samples,blockBuffer:b,offsetIntoDestination:0,dataLength:count*2)
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator:nil,dataBuffer:b,formatDescription:f,sampleCount:count,
            presentationTimeStamp:CMTime(value:Int64(first),timescale:44100),packetDescriptions:nil,sampleBufferOut:&s)
        guard let s else {throw Failure.message("Dźwięk")}
        return s
    }
    // Frames at given times. hdr writes 10-bit HLG where colour is (Y,Cb,Cr) as 0...1.
    static func film(_ url:URL,times:[CMTime],end:CMTime,size:(Int,Int) = (320,180),hdr:Bool = false,transform:CGAffineTransform = .identity,
                     hz:((Double)->Double)? = nil,color:(Int)->RGB,pixel:((Int,Int)->RGB)? = nil) async throws {
        let w = try AVAssetWriter(outputURL:url,fileType:.mov)
        var settings:[String:Any] = [AVVideoCodecKey:hdr ? AVVideoCodecType.hevc : AVVideoCodecType.h264,AVVideoWidthKey:size.0,AVVideoHeightKey:size.1]
        if hdr {
            settings[AVVideoCompressionPropertiesKey] = [AVVideoProfileLevelKey:"HEVC_Main10_AutoLevel"]
            settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey:AVVideoColorPrimaries_ITU_R_2020,
                AVVideoTransferFunctionKey:AVVideoTransferFunction_ITU_R_2100_HLG,AVVideoYCbCrMatrixKey:AVVideoYCbCrMatrix_ITU_R_2020]
        } else {
            settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey:AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey:AVVideoTransferFunction_ITU_R_709_2,AVVideoYCbCrMatrixKey:AVVideoYCbCrMatrix_ITU_R_709_2]
        }
        let v = AVAssetWriterInput(mediaType:.video,outputSettings:settings)
        v.transform = transform;v.mediaTimeScale = 60000
        let format = hdr ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_32BGRA
        let feed = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:v,sourcePixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:format,
            kCVPixelBufferWidthKey as String:size.0,kCVPixelBufferHeightKey as String:size.1])
        w.add(v)
        let a = AVAssetWriterInput(mediaType:.audio,outputSettings:pcm)
        if hz != nil {w.add(a)}
        if trace {print("film",url.lastPathComponent)}
        guard w.startWriting() else {throw w.error ?? Failure.message("Writer")}
        w.startSession(atSourceTime:.zero)
        var i = 0,s = 0
        let total = hz == nil ? 0 : Int(end.seconds*44100)
        var limit = Date().addingTimeInterval(15)
        while i<times.count || s<total {
            var moved = false
            if s<total,a.isReadyForMoreMediaData {
                let n = min(1470,total-s)
                guard a.append(try sound(s,n,hz!)) else {throw w.error ?? Failure.message("Dźwięk")}
                s += n;moved = true
                if s==total {a.markAsFinished()}
            }
            if i<times.count,v.isReadyForMoreMediaData {
                var made:CVPixelBuffer?
                CVPixelBufferCreate(nil,size.0,size.1,format,[kCVPixelBufferIOSurfacePropertiesKey:[:]] as CFDictionary,&made)
                let b = made!
                CVPixelBufferLockBaseAddress(b,[])
                let c = color(i)
                if hdr {
                    for (k,v) in [(kCVImageBufferColorPrimariesKey,kCVImageBufferColorPrimaries_ITU_R_2020),(kCVImageBufferTransferFunctionKey,kCVImageBufferTransferFunction_ITU_R_2100_HLG),(kCVImageBufferYCbCrMatrixKey,kCVImageBufferYCbCrMatrix_ITU_R_2020)] {CVBufferSetAttachment(b,k,v,.shouldPropagate)}
                    let y = CVPixelBufferGetBaseAddressOfPlane(b,0)!.assumingMemoryBound(to:UInt16.self)
                    y.initialize(repeating:UInt16(64+876*c.0)<<6,count:CVPixelBufferGetBytesPerRowOfPlane(b,0)/2*size.1)
                    let uv = CVPixelBufferGetBaseAddressOfPlane(b,1)!.assumingMemoryBound(to:UInt16.self)
                    for k in 0..<CVPixelBufferGetBytesPerRowOfPlane(b,1)/2*(size.1/2) {uv[k] = UInt16(64+896*(k%2==0 ? c.1 : c.2))<<6}
                } else {
                    let row = CVPixelBufferGetBytesPerRow(b),p = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to:UInt8.self)
                    if pixel==nil {
                        let one = UInt32(c.2*255)|UInt32(c.1*255)<<8|UInt32(c.0*255)<<16|0xff000000
                        UnsafeMutableRawPointer(p).assumingMemoryBound(to:UInt32.self).initialize(repeating:one,count:row/4*size.1)
                    } else {for y in 0..<size.1 {for x in 0..<size.0 {
                        let q = pixel?(x,y) ?? c,o = y*row+x*4
                        p[o] = UInt8(q.2*255);p[o+1] = UInt8(q.1*255);p[o+2] = UInt8(q.0*255);p[o+3] = 255
                    }}}
                }
                CVPixelBufferUnlockBaseAddress(b,[])
                guard feed.append(b,withPresentationTime:times[i]) else {throw w.error ?? Failure.message("Klatka")}
                i += 1;moved = true
                if i==times.count {v.markAsFinished()}
            }
            if moved {limit = Date().addingTimeInterval(15)}
            else {
                if Date()>limit {throw w.error ?? Failure.message("Timeout")}
                try await Task.sleep(nanoseconds:1_000_000)
            }
        }
        w.endSession(atSourceTime:end)
        if trace {print(" koniec")}
        await w.finishWriting()
        if trace {print(" zapisany")}
        guard w.status == .completed else {throw w.error ?? Failure.message("Writer")}
    }
    static func even(_ count:Int,_ value:Int64,_ timescale:Int32)->[CMTime] {(0..<count).map{CMTime(value:Int64($0)*value,timescale:timescale)}}
    static func look(_ asset:AVAsset,_ t:Double,movie:Movie? = nil,x:Double = 0.5,y:Double = 0.5) throws->RGB {
        if trace {print(" klatka",t)}
        let g = AVAssetImageGenerator(asset:asset)
        g.videoComposition = movie?.video
        g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
        g.appliesPreferredTrackTransform = true
        let i = try g.copyCGImage(at:time(t),actualTime:nil)
        var p = [UInt8](repeating:0,count:4)
        // Same code values, no conversion between similar RGB profiles.
        let ctx = CGContext(data:&p,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:i.colorSpace ?? CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .none
        ctx.draw(i,in:CGRect(x:-x*Double(i.width),y:-(1-y)*Double(i.height),width:Double(i.width),height:Double(i.height)))
        return (Double(p[0])/255,Double(p[1])/255,Double(p[2])/255)
    }
    static func look(_ m:Movie,_ t:Double,x:Double = 0.5,y:Double = 0.5) throws->RGB {try look(m.asset,t,movie:m,x:x,y:y)}
    // Mixed mono sound of a montage.
    static func hear(_ m:Movie) async throws->[Double] {
        let r = try AVAssetReader(asset:m.asset)
        let o = AVAssetReaderAudioMixOutput(audioTracks:try await m.asset.loadTracks(withMediaType:.audio),audioSettings:pcm)
        o.audioMix = m.mix;o.audioTimePitchAlgorithm = .spectral
        r.add(o)
        guard r.startReading() else {throw r.error ?? Failure.message("Reader")}
        var sound = [Double](repeating:0,count:Int(m.asset.duration.seconds*44100)+1)
        while let b = o.copyNextSampleBuffer() {
            guard let d = CMSampleBufferGetDataBuffer(b) else {continue}
            let at = Int((CMSampleBufferGetPresentationTimeStamp(b).seconds*44100).rounded()),n = CMBlockBufferGetDataLength(d)/2
            var c = [Int16](repeating:0,count:n)
            CMBlockBufferCopyDataBytes(d,atOffset:0,dataLength:n*2,destination:&c)
            for i in 0..<n where sound.indices.contains(at+i) {sound[at+i] = Double(c[i])}
        }
        guard r.status == .completed else {throw r.error ?? Failure.message("Reader")}
        return sound
    }
    static func level(_ s:[Double],_ a:Double,_ b:Double)->Double {
        let p = s[Int(a*44100)..<min(s.count,Int(b*44100))]
        return (p.reduce(0){$0+$1*$1}/Double(p.count)).squareRoot()
    }
    static func pitch(_ s:[Double],_ a:Double,_ b:Double)->Double {
        let p = Array(s[Int(a*44100)..<min(s.count,Int(b*44100))])
        return Double(zip(p,p.dropFirst()).filter{($0<0) != ($1<0)}.count)/2/(b-a)
    }
}
@main struct Stages {
    static func main() async {
        setbuf(stdout,nil);alarm(300);Language.now = .polish
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ZmoraTest-"+UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            for name in CommandLine.arguments.dropFirst() {
                switch name {
                case "media":try await testMedia(dir)
                case "montaz":try await testEdit(dir)
                case "miks":try await testMix(dir)
                case "zdjecia":try await testPhotos(dir)
                case "kolor":try await testColor(dir)
                case "asystent":try await testAssistant(dir)
                case "dzwieki":try await testSounds(dir)
                case "muzyka":try await testMusic(dir)
                case "podzial":try await testSplit(dir)
                case "warstwy":try await testLayers(dir)
                case "efekty":try await testTricks(dir)
                case "osoba":try await testPeople(dir)
                case "efektyai":try await testTricksByAssistant(dir)
                case "sciezki":try await testRows(dir)
                case "dodatkios":try await testTracksByAssistant(dir)
                case "przesuwanie":try await testSlide(dir)
                case "dlugosc":try await testRefit(dir)
                case "eksport":try await testExport(dir)
                case "sprzatanie":try await testStorage(dir)
                case "napisy":try await testTitles(dir)
                case "wybor":try await testChoice(dir)
                case "predkosc":try await testSpeed(dir)
                case "rytm":try await testRhythm(dir)
                case "kolko":try testKnobWheel()
                case "presety":try await testPresets(dir)
                case "posluchaj":try await testListening(dir)
                case "uklad":testPanels()
                case "kadr":try await testFrames(dir)
                case "rozmycie":try await testBlur(dir)
                case "maski":try await testMasks(dir)
                case "kafelki":try await testTiles(dir)
                case "ksztalt":try await testShapes(dir)
                case "slady":try await testTracks(dir)
                case "kolejnosc":try await testOrder(dir)
                case "jasnosci":try await testExact(dir)
                case "swobodaai":try await testFreedomAssistant(dir)
                case "krajobraz":try await testScenery(dir)
                case "zamglenie":try await testHaze(dir)
                case "odszumianie":try await testNoise(dir)
                case "razem":try await testTogether(dir)
                case "grupykoloru":try await testTeams(dir)
                case "dopasowanie":try await testMatching(dir)
                case "wskazane":try await testFound(dir)
                case "wskazanemiara":testFoundQuality()
                case "szukane":try await testSought(dir)
                case "krzywebarw":try await testHueCurves(dir)
                case "kolor_ai":try await testColourTalk(dir)
                case "nowe_niebo":try await testNewSky(dir)
                case "sylwetki":try await testSilhouettes(dir)
                case "wykonczenie":try await testFinish(dir)
                case "barwy":try await testBands(dir)
                case "proxy":try await testProxy(dir)
                case "klatki":try await testRates(dir)
                case "plynnie":try await testSmooth(dir)
                case "sledzenie":try await testTracking(dir)
                case "hdr":try await testHDR(dir)
                case "zmiany":try await testChanges(dir)
                case "stabilizacja":try await testSteady(dir)
                case "zyroskop":try await testGyro(dir)
                case "wiatr":try await testWind(dir)
                case "style":try await testStyles(dir)
                case "dlog":try await testDlog(dir)
                case "hdr27","dlog27":
                    // The way of macOS 27, forced on this system: the same results are expected.
                    check(Conform.needed("26.1.0") && !Conform.needed("25.0.0") && !Conform.needed("22.6.0") && !Conform.needed(""),"wersja systemu")
                    Conform.on = true;if CommandLine.arguments.contains("hdr27") {try await testHDR(dir)} else {try await testDlog(dir)}
                case "czat":try await testChat(dir)
                case "usuwanie":try await testErase(dir)
                case "usuwanie2":try await testEraseHard(dir)
                case "usuwanie3":try await testEraseForms(dir)
                case "usuwanie4":try await testEraseProject(dir)
                case "usuwanie6":try await testEraseAssistant(dir)
                case "usuwanie5":try await testErasePace(dir)
                case "pasy":try await testBars(dir)
                case "abonament":try await testPlan(dir)
                case "glosnosc":try await testLoudness(dir)
                case "kontrola":try await testCheckup(dir)
                case "czesci":try await testParts(dir)
                case "wspolne":try await testShared(dir)
                case "jezyk":try testLanguage(dir)
                case "mozliwosci":try await testSkills(dir)
                case "aimontaz":try await testLayoutAI(dir)
                case "pamiec":try await testHabits(dir)
                case "pamiecprojektu":try await testProjectMemory(dir)
                case "obraz":try await testStill(dir)
                case "dodatki":try await testExtras(dir)
                default:print("Nieznana grupa "+name);exit(1)
                }
            }
            try FileManager.default.removeItem(at:dir)
        } catch {
            try? FileManager.default.removeItem(at:dir)
            print("BŁĄD: "+error.localizedDescription+" \(error)");exit(1)
        }
    }
}
