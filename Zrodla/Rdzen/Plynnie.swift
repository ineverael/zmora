import Foundation
import AVFoundation
import Metal
import VideoToolbox
import CryptoKit

// Smooth slow motion: frames that were never recorded, made from the movement between two real ones.
// They are made once into a file of their own with the times of the recording, so playback costs no more than an ordinary film.
struct SmoothStore {
    let folder:URL
    static let most = 8
    struct Need:Hashable {let path:String;let from:Double;let to:Double;let times:Int}
    // How many times more frames the slowest moment needs.
    static func times(_ c:Clip,fps:Double,out:Double)->Int {
        guard fps>0 else {return 1}
        return min(most,max(1,Int((out/(min(c.speed,c.speedEnd)*fps)-0.05).rounded(.up))))
    }
    private func key(_ path:String,_ n:Int)->String? {
        guard let stamp = MediaCache.stamp(path) else {return nil}
        return "plynne-"+SHA256.hash(data:Data("1|\(path)|\(stamp)|\(n)".utf8)).prefix(12).map{String(format:"%02x",$0)}.joined()
    }
    // Beginnings of names of every file made from a film, for tidying up.
    func marks(_ path:String)->[String] {(2...SmoothStore.most).compactMap{key(path,$0)}}
    func missing(_ all:[Need])->[Need] {all.filter{find($0)==nil}}
    func url(_ n:Need)->URL? {
        key(n.path,n.times).map{folder.appendingPathComponent($0+"-\(Int((n.from*1000).rounded()))-\(Int((n.to*1000).rounded())).mov")}
    }
    // A longer or denser file serves as well, so trimming inside it needs no new one.
    func find(_ n:Need)->(url:URL,from:Double,to:Double,times:Int)? {
        let all = (try? FileManager.default.contentsOfDirectory(atPath:folder.path)) ?? []
        for times in n.times...max(n.times,SmoothStore.most) {
            guard let k = key(n.path,times) else {return nil}
            for name in all where name.hasPrefix(k+"-") && name.hasSuffix(".mov") {
                let p = name.dropFirst(k.count+1).dropLast(4).split(separator:"-").compactMap{Int($0)}
                guard p.count==2 else {continue}
                let a = Double(p[0])/1000,b = Double(p[1])/1000
                if a<=n.from+0.002 && b>=n.to-0.002 {return (folder.appendingPathComponent(name),a,b,times)}
            }
        }
        return nil
    }
}
extension Project {
    // What has to be made for every clip with smooth slow motion. Nothing for a clip with enough real frames.
    // Objects are taken out first, so such a clip waits for the file without them.
    func smoothNeeds(_ media:MediaCache = .shared,erased:EraseStore? = nil) async->[SmoothStore.Need] {
        var all:[SmoothStore.Need] = []
        for (c,before,after) in smoothSpans {
            guard var m = try? await media.get(c.path),m.video != nil else {continue}
            var c = c
            if let erased,let e = eraseNeed(c,m) {
                guard let f = erased.find(e),let x = try? await media.get(f.url.path) else {continue}
                c.path = f.url.path;m = x
            }
            if let n = need(c,before,after,m),!all.contains(n) {all.append(n)}
        }
        return all
    }
    // Clips on screen with the seconds of recording that dissolves show beyond their edges.
    private var smoothSpans:[(Clip,Double,Double)] {
        func half(_ i:Int)->Double {joint(i).map{$0.kind == .dissolve ? $0.length/2:0} ?? 0}
        return clips.enumerated().filter{$0.element.smooth}.map{i,c in (c,half(i)*c.speed,half(i+1)*c.speedEnd)}
            + layers.filter{$0.kind == .video && $0.clip.smooth}.map{($0.clip,0,0)}
    }
    func beyond(_ c:Clip)->(Double,Double) {
        guard let i = clips.firstIndex(where:{$0.id==c.id}) else {return (0,0)}
        func half(_ i:Int)->Double {joint(i).map{$0.kind == .dissolve ? $0.length/2:0} ?? 0}
        return (half(i)*c.speed,half(i+1)*c.speedEnd)
    }
    func need(_ c:Clip,_ m:Media)->SmoothStore.Need? {
        // The path may be that of the file without objects.
        guard c.smooth,let s = smoothSpans.first(where:{$0.0.id==c.id}) else {return nil}
        return need(c,s.1,s.2,m)
    }
    private func need(_ c:Clip,_ before:Double,_ after:Double,_ m:Media)->SmoothStore.Need? {
        let n = SmoothStore.times(c,fps:m.fps,out:Double(fps))
        guard n>1 else {return nil}
        return SmoothStore.Need(path:c.path,from:max(m.range.start.seconds,c.start-before),to:min(m.range.end.seconds,c.end+after),times:n)
    }
}
// Finds where every part of one frame went in the next one. Runs on the graphics card.
final class Between:@unchecked Sendable {
    static let shared = Between()
    private let device:MTLDevice?,queue:MTLCommandQueue?,cache:CVMetalTextureCache?
    private var pipes:[String:MTLComputePipelineState] = [:]
    var ready:Bool {pipes.count==6}
    private init() {
        device = MTLCreateSystemDefaultDevice();queue = device?.makeCommandQueue()
        var c:CVMetalTextureCache?
        if let device {CVMetalTextureCacheCreate(nil,nil,device,nil,&c)}
        cache = c
        guard let device,let lib = try? device.makeLibrary(source:Between.source,options:nil) else {return}
        for n in ["join","shrink","search","settle","betweenY","betweenC"] {
            if let f = lib.makeFunction(name:n),let p = try? device.makeComputePipelineState(function:f) {pipes[n] = p}
        }
    }
    // Pictures of one size share all working textures.
    final class Work {
        fileprivate struct Level {let w:Int,h:Int;let a:MTLTexture,b:MTLTexture,swap:[MTLTexture]}
        fileprivate let levels:[Level],forth:MTLTexture,back:MTLTexture
        fileprivate let deep:Bool,top:Int
        fileprivate var newest = false           // which of the two pyramids holds the later frame
        fileprivate var known = false
        fileprivate init(_ l:[Level],_ f:MTLTexture,_ g:MTLTexture,deep:Bool,top:Int) {levels = l;forth = f;back = g;self.deep = deep;self.top = top}
    }
    private func texture(_ w:Int,_ h:Int)->MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba16Float,width:w,height:h,mipmapped:false)
        d.usage = [.shaderRead,.shaderWrite];d.storageMode = .private;return device?.makeTexture(descriptor:d)
    }
    static let width = 480      // movement is looked for in pictures this large
    func work(_ w:Int,_ h:Int,deep:Bool,width:Int = Between.width)->Work? {
        guard ready else {return nil}
        var all:[Work.Level] = [],x = w,y = h,top = 0
        while min(x,y)>24 || all.isEmpty {
            x = max(2,x/2);y = max(2,y/2)
            guard let a = texture(x,y),let b = texture(x,y),let p = texture(x,y),let q = texture(x,y) else {return nil}
            if max(x,y)>width*2-1 {top = all.count+1}
            all.append(Work.Level(w:x,h:y,a:a,b:b,swap:[p,q]))
        }
        top = min(top,all.count-1)
        guard let f = texture(all[top].w,all[top].h),let g = texture(all[top].w,all[top].h) else {return nil}
        return Work(all,f,g,deep:deep,top:top)
    }
    private func planes(_ b:CVPixelBuffer,_ deep:Bool)->[(CVMetalTexture,MTLTexture)] {
        guard let cache else {return []}
        return [(0,deep ? MTLPixelFormat.r16Unorm:.r8Unorm),(1,deep ? .rg16Unorm:.rg8Unorm)].compactMap{i,f in
            var t:CVMetalTexture?
            CVMetalTextureCacheCreateTextureFromImage(nil,cache,b,nil,f,CVPixelBufferGetWidthOfPlane(b,i),CVPixelBufferGetHeightOfPlane(b,i),i,&t)
            guard let t,let m = CVMetalTextureGetTexture(t) else {return nil}
            return (t,m)
        }
    }
    private func run(_ c:MTLCommandBuffer,_ name:String,_ t:[MTLTexture],_ w:Int,_ h:Int,_ set:(MTLComputeCommandEncoder)->Void = {_ in}) {
        guard let e = c.makeComputeCommandEncoder(),let p = pipes[name] else {return}
        e.setComputePipelineState(p);for (i,x) in t.enumerated() {e.setTexture(x,index:i)}
        set(e)
        e.dispatchThreadgroups(MTLSize(width:(w+7)/8,height:(h+7)/8,depth:1),threadsPerThreadgroup:MTLSize(width:8,height:8,depth:1));e.endEncoding()
    }
    private struct Pass {var size:SIMD2<Float>;var pull:Float;var far:Int32;var first:Int32}
    // Fills `out` with evenly spaced moments between two frames. The later frame of one call is the earlier one of the next.
    func fill(_ a:CVPixelBuffer,_ b:CVPixelBuffer,_ out:[CVPixelBuffer],_ k:Work) throws {
        let fail = Failure.message(tr("Karta graficzna nie przeliczyła klatki."))
        let A = planes(a,k.deep),B = planes(b,k.deep),O = out.map{planes($0,k.deep)}
        guard A.count==2,B.count==2,O.allSatisfy({$0.count==2}),let c = queue?.makeCommandBuffer() else {throw fail}
        func pyramid(_ p:[(CVMetalTexture,MTLTexture)],_ second:Bool) {
            for (i,l) in k.levels.enumerated() {
                let t = second ? l.b:l.a
                if i==0 {run(c,"join",[p[0].1,p[1].1,t],l.w,l.h)} else {run(c,"shrink",[second ? k.levels[i-1].b:k.levels[i-1].a,t],l.w,l.h)}
            }
        }
        if !k.known {k.newest = false;pyramid(A,false)}
        k.newest.toggle();pyramid(B,k.newest);k.known = true
        func flow(_ from:(Work.Level)->MTLTexture,_ to:(Work.Level)->MTLTexture,_ result:MTLTexture) {
            var last:MTLTexture?
            for i in (k.top..<k.levels.count).reversed() {
                let l = k.levels[i]
                for r in 0..<3 {
                    var z = Pass(size:SIMD2(Float(l.w),Float(l.h)),pull:0.006,far:[1,3,2][r],first:last==nil ? 2:(r==0 ? 1:0))
                    run(c,"search",[from(l),to(l),last ?? from(l),l.swap[0]],l.w,l.h){$0.setBytes(&z,length:MemoryLayout<Pass>.stride,index:0)}
                    let done = i==k.top && r==2 ? result:(r==2 ? l.swap[1]:l.swap[1])
                    run(c,"settle",[l.swap[0],done],l.w,l.h);last = done
                }
            }
        }
        let late = k.newest
        flow({late ? $0.a:$0.b},{late ? $0.b:$0.a},k.forth);flow({late ? $0.b:$0.a},{late ? $0.a:$0.b},k.back)
        let small = k.levels[k.top],x = late ? small.a:small.b,y = late ? small.b:small.a
        for (i,o) in O.enumerated() {
            var t = Float(i+1)/Float(out.count+1)
            run(c,"betweenY",[A[0].1,B[0].1,x,y,k.forth,k.back,o[0].1],o[0].1.width,o[0].1.height){$0.setBytes(&t,length:4,index:0)}
            run(c,"betweenC",[A[1].1,B[1].1,x,y,k.forth,k.back,o[1].1],o[1].1.width,o[1].1.height){$0.setBytes(&t,length:4,index:0)}
        }
        c.commit();c.waitUntilCompleted()
        guard c.status == .completed else {throw c.error ?? fail}
        withExtendedLifetime((A,B,O)) {}
    }
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    constexpr sampler m(coord::normalized,address::mirrored_repeat,filter::linear);
    constexpr sampler e(coord::normalized,address::clamp_to_edge,filter::linear);
    constant float3 heavy=float3(1.4,1.2,1.2);
    // Brightness and colour together, half as large as the picture.
    kernel void join(texture2d<float> a[[texture(0)]],texture2d<float> c[[texture(1)]],texture2d<float,access::write> o[[texture(2)]],uint2 i[[thread_position_in_grid]]) {
      if(i.x>=o.get_width()||i.y>=o.get_height()) return;
      float2 n=float2(o.get_width(),o.get_height()),p=(float2(i)+0.5)/n,q=0.375/n;
      float y=0;for(int v=-1;v<=1;v+=2) for(int u=-1;u<=1;u+=2) y+=a.sample(e,p+float2(u,v)*q).r;
      o.write(float4(y/4,c.sample(e,p).rg,1),i);
    }
    kernel void shrink(texture2d<float> a[[texture(0)]],texture2d<float,access::write> o[[texture(1)]],uint2 i[[thread_position_in_grid]]) {
      if(i.x>=o.get_width()||i.y>=o.get_height()) return;
      float2 n=float2(o.get_width(),o.get_height()),p=(float2(i)+0.5)/n,q=0.375/n;
      float4 c=0;for(int v=-1;v<=1;v+=2) for(int u=-1;u<=1;u+=2) c+=a.sample(e,p+float2(u,v)*q);
      o.write(c/4,i);
    }
    struct Pass {float2 size;float pull;int far;int first;};
    static float cost(texture2d<float> a,texture2d<float> b,float2 p,float2 v,float2 n) {
      float c=0,w=0;
      for(int y=-2;y<=2;y++) for(int x=-2;x<=2;x++) {
        float2 d=float2(x,y)*1.5/n;float k=1.0/(1.0+0.25*float(x*x+y*y));
        c+=k*min(dot(abs(a.sample(m,p+d).rgb-b.sample(m,p+d+v/n).rgb),heavy),0.6);w+=k;
      }
      float2 t=p+v/n;if(any(t<0)||any(t>1)) c+=w*0.15;
      return c/w;
    }
    // Tries the movements of neighbours and small steps, keeps the best. Vectors are pixels of this level.
    kernel void search(texture2d<float> a[[texture(0)]],texture2d<float> b[[texture(1)]],texture2d<float> f[[texture(2)]],texture2d<float,access::write> o[[texture(3)]],constant Pass &z[[buffer(0)]],uint2 i[[thread_position_in_grid]]) {
      if(i.x>=o.get_width()||i.y>=o.get_height()) return;
      float2 n=z.size,p=(float2(i)+0.5)/n,s=0;
      float2 c[13];int k=0;float up=z.first==1?2.0:(z.first==2?0.0:1.0);
      c[k++]=f.sample(e,p).xy*up;
      for(int j=0;j<8;j++){int2 d=int2(j<3?-1:(j<5?0:1),j<3?j-1:(j<5?(j==3?-1:1):j-6));float2 v=f.sample(e,p+float2(d*z.far)/n).xy*up;c[k++]=v;s+=v;}
      s/=8;c[k++]=s;c[k++]=float2(0);
      float2 best=c[0];float low=1e9;
      for(int j=0;j<k;j++){float l=length(c[j]-s),q=cost(a,b,p,c[j],n)+z.pull*l/(1+l*0.5);if(q<low){low=q;best=c[j];}}
      for(float r=z.first==2?2.0:1.0;r>0.1;r*=0.5) {float2 from=best;for(int j=0;j<4;j++){float2 v=from+r*float2(j==0?1:(j==1?-1:0),j==2?1:(j==3?-1:0));float l=length(v-s),q=cost(a,b,p,v,n)+z.pull*l/(1+l*0.5);if(q<low){low=q;best=v;}}}
      o.write(float4(best,low,1),i);
    }
    // The movement nearest to all its neighbours. Single wrong ones go, edges stay.
    kernel void settle(texture2d<float> f[[texture(0)]],texture2d<float,access::write> o[[texture(1)]],uint2 i[[thread_position_in_grid]]) {
      int2 n=int2(f.get_width(),f.get_height());if(int(i.x)>=n.x||int(i.y)>=n.y) return;
      float4 v[9];int k=0;for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++) v[k++]=f.read(uint2(clamp(int2(i)+int2(x,y),int2(0),n-1)));
      float low=1e9;float4 best=v[4];
      for(int j=0;j<9;j++){float q=0;for(int l=0;l<9;l++) q+=length(v[j].xy-v[l].xy);if(q<low){low=q;best=v[j];}}
      o.write(best,i);
    }
    // Several guesses of which movement passes here at the wanted moment. The one whose two ends look alike wins.
    // Where none does, as at a cut, the nearer real frame stays.
    static float4 made(texture2d<float> a,texture2d<float> b,texture2d<float> x,texture2d<float> y,texture2d<float> f,texture2d<float> g,float t,float2 p) {
      float2 n=float2(f.get_width(),f.get_height()),q=1.0/n;
      float4 sum=0;float mass=0;
      for(int j=0;j<10;j++) {
        float2 d=j<2?float2(0):float2((j&1)?1:-1,(j&2)?1:-1)*(j<6?1.0:3.0)*q;
        for(int side=0;side<2;side++) {
          if(j<2&&side!=j) continue;
          float2 v;
          if(side==0){v=f.sample(e,p+d).xy*q;for(int k=0;k<3;k++) v=f.sample(e,p+d-t*v).xy*q;}
          else {v=g.sample(e,p+d).xy*q;for(int k=0;k<3;k++) v=g.sample(e,p+d-(1-t)*v).xy*q;v=-v;}
          float2 pa=p-t*v,pb=p+(1-t)*v,u=0.75*q;
          float w=dot(abs(x.sample(e,pa).rgb-y.sample(e,pb).rgb),heavy);
          w+=0.5*dot(abs(x.sample(e,pa+u).rgb-y.sample(e,pb+u).rgb)+abs(x.sample(e,pa-u).rgb-y.sample(e,pb-u).rgb),heavy);
          float c=length((v+g.sample(e,pb).xy*q)*n),c2=length((v-f.sample(e,pa).xy*q)*n);
          float k=exp(-9*w-(min(c,12.0)+min(c2,12.0)))*(j<2?2.0:0.5);
          bool ia=all(pa>=0)&&all(pa<=1),ib=all(pb>=0)&&all(pb<=1);
          float s=ia&&ib?t:(ia?0.0:(ib?1.0:t));
          sum+=mix(a.sample(e,pa),b.sample(e,pb),s)*k;mass+=k;
        }
      }
      return (sum+(t<0.5?a.sample(e,p):b.sample(e,p))*2e-4)/(mass+2e-4);
    }
    kernel void betweenY(texture2d<float> a[[texture(0)]],texture2d<float> b[[texture(1)]],texture2d<float> x[[texture(2)]],texture2d<float> y[[texture(3)]],texture2d<float> f[[texture(4)]],texture2d<float> g[[texture(5)]],texture2d<float,access::write> o[[texture(6)]],constant float &t[[buffer(0)]],uint2 i[[thread_position_in_grid]]) {
      if(i.x>=o.get_width()||i.y>=o.get_height()) return;
      o.write(made(a,b,x,y,f,g,t,(float2(i)+0.5)/float2(o.get_width(),o.get_height())),i);
    }
    kernel void betweenC(texture2d<float> a[[texture(0)]],texture2d<float> b[[texture(1)]],texture2d<float> x[[texture(2)]],texture2d<float> y[[texture(3)]],texture2d<float> f[[texture(4)]],texture2d<float> g[[texture(5)]],texture2d<float,access::write> o[[texture(6)]],constant float &t[[buffer(0)]],uint2 i[[thread_position_in_grid]]) {
      if(i.x>=o.get_width()||i.y>=o.get_height()) return;
      o.write(made(a,b,x,y,f,g,t,(float2(i)+0.5)/float2(o.get_width(),o.get_height())),i);
    }
    """
}
enum SmoothMaker {
    // A little more than needed, so a small trim does not start the work again.
    static let spare = 0.7
    static func bytes(_ n:SmoothStore.Need,_ m:Media)->Int64 {
        let frames = (n.to-n.from+2*spare)*max(24,m.fps)*Double(n.times)
        return Int64(frames*bits(m.size)/8*1.1)
    }
    private static func bits(_ s:CGSize)->Double {Double(s.width*s.height)*0.18}
    static func make(_ need:SmoothStore.Need,in store:SmoothStore,free:(URL)->Int64? = ProxyStore.free,progress:@escaping (Double)->Void = {_ in}) async throws->URL {
        if let f = store.find(need) {return f.url}
        let m = try await Media.read(URL(fileURLWithPath:need.path))
        guard let track = m.video else {throw Failure.message(tr("Brak obrazu."))}
        guard Between.shared.ready else {throw Failure.message(tr("Ten Mac nie ma karty graficznej z Metal. Płynne zwolnienie nie zadziała."))}
        var wide = need
        wide = SmoothStore.Need(path:need.path,from:max(m.range.start.seconds,need.from-spare),to:min(m.range.end.seconds,need.to+spare),times:need.times)
        guard let target = store.url(wide) else {throw Failure.message(tr("Brakuje pliku źródłowego."))}
        if let space = free(store.folder),space<bytes(need,m)+1_000_000_000 {
            throw Failure.message(tr("Za mało miejsca na płynne zwolnienie. Potrzeba około ")+ByteCountFormatter.string(fromByteCount:bytes(need,m),countStyle:.file)+tr(" i 1 GB zapasu."))
        }
        let files = FileManager.default
        try files.createDirectory(at:store.folder,withIntermediateDirectories:true)
        let partial = store.folder.appendingPathComponent("niepelne-"+UUID().uuidString+".mov")
        defer {try? files.removeItem(at:partial)}
        let deep = m.ten,format = deep ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange:kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let w = Int(m.size.width),h = Int(m.size.height)
        let look:[String:Any] = [kCVPixelBufferPixelFormatTypeKey as String:format,kCVPixelBufferMetalCompatibilityKey as String:true]
        let reader = try AVAssetReader(asset:m.asset),output = AVAssetReaderTrackOutput(track:track,outputSettings:look)
        output.alwaysCopiesSampleData = false
        reader.timeRange = CMTimeRange(start:time(max(m.range.start.seconds,wide.from-0.1)),end:time(min(m.range.end.seconds,wide.to+0.1)));reader.add(output)
        guard let work = Between.shared.work(w,h,deep:deep) else {throw Failure.message(tr("Za mało pamięci karty graficznej na płynne zwolnienie."))}
        let writer = try AVAssetWriter(outputURL:partial,fileType:.mov)
        let rate = bits(m.size)*max(24,m.fps)*Double(need.times)
        var settings:[String:Any] = [AVVideoCodecKey:AVVideoCodecType.hevc,AVVideoWidthKey:w,AVVideoHeightKey:h,
            AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:Int(min(400_000_000,rate)),AVVideoMaxKeyFrameIntervalKey:15,AVVideoAllowFrameReorderingKey:false,
                AVVideoProfileLevelKey:(deep ? kVTProfileLevel_HEVC_Main10_AutoLevel:kVTProfileLevel_HEVC_Main_AutoLevel) as String]]
        let marks = (try await track.load(.formatDescriptions).first).flatMap{CMFormatDescriptionGetExtensions($0) as? [String:Any]} ?? [:]
        if let p = marks[kCMFormatDescriptionExtension_ColorPrimaries as String],let t = marks[kCMFormatDescriptionExtension_TransferFunction as String],let y = marks[kCMFormatDescriptionExtension_YCbCrMatrix as String] {
            settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey:p,AVVideoTransferFunctionKey:t,AVVideoYCbCrMatrixKey:y]
        }
        // A recording that does not say what its numbers mean must stay silent, or its profile would be read wrongly.
        let plain = settings[AVVideoColorPropertiesKey]==nil
        let input = AVAssetWriterInput(mediaType:.video,outputSettings:settings)
        input.mediaTimeScale = min(1_000_000,try await track.load(.naturalTimeScale)*CMTimeScale(need.times))
        let feed = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:look.merging([kCVPixelBufferWidthKey as String:w,kCVPixelBufferHeightKey as String:h]){a,_ in a})
        writer.add(input)
        guard reader.startReading() else {throw reader.error ?? Failure.message(tr("Nie można odczytać filmu."))}
        guard writer.startWriting() else {throw writer.error ?? Failure.message(tr("Nie można zapisać płynnego zwolnienia."))}
        // Times of the recording are kept, so cuts need no correction.
        writer.startSession(atSourceTime:.zero)
        func stop(_ e:Error)->Error {reader.cancelReading();writer.cancelWriting();return e}
        func put(_ b:CVPixelBuffer,_ t:CMTime) async throws {
            while !input.isReadyForMoreMediaData {
                if writer.status == .failed {throw stop(writer.error ?? Failure.message(tr("Nie można zapisać płynnego zwolnienia.")))}
                if Task.isCancelled {throw stop(CancellationError())}
                try? await Task.sleep(nanoseconds:2_000_000)
            }
            if plain {CVBufferRemoveAllAttachments(b)}
            guard feed.append(b,withPresentationTime:t) else {throw stop(writer.error ?? Failure.message(tr("Nie można zapisać płynnego zwolnienia.")))}
        }
        var last:(CVPixelBuffer,CMTime)?,count = 0
        while true {
            if Task.isCancelled {throw stop(CancellationError())}
            guard let sample = output.copyNextSampleBuffer() else {break}
            guard let image = CMSampleBufferGetImageBuffer(sample) else {continue}
            let t = CMSampleBufferGetPresentationTimeStamp(sample)
            if let (a,from) = last {
                guard t>from else {continue}
                var made:[CVPixelBuffer] = []
                for _ in 1..<need.times {
                    var b:CVPixelBuffer?
                    guard let pool = feed.pixelBufferPool,CVPixelBufferPoolCreatePixelBuffer(nil,pool,&b)==kCVReturnSuccess,let b else {throw stop(Failure.message(tr("Za mało pamięci na płynne zwolnienie.")))}
                    CVBufferPropagateAttachments(image,b);made.append(b)
                }
                do {try autoreleasepool{try Between.shared.fill(a,image,made,work)}} catch {throw stop(error)}
                for (k,b) in made.enumerated() {
                    try await put(b,CMTime(seconds:from.seconds+(t-from).seconds*Double(k+1)/Double(need.times),preferredTimescale:input.mediaTimeScale))
                }
            }
            try await put(image,t);last = (image,t);count += 1
            if count%5==0 {
                progress(min(0.99,max(0,(t.seconds-wide.from)/max(0.1,wide.to-wide.from))))
                if count%300==0,let space = free(store.folder),space<500_000_000 {throw stop(Failure.message(tr("Kończy się miejsce na dysku. Przerwano płynne zwolnienie.")))}
            }
        }
        guard reader.status == .completed else {throw stop(reader.error ?? Failure.message(tr("Nie można odczytać filmu do końca.")))}
        input.markAsFinished();writer.endSession(atSourceTime:time(min(m.range.end.seconds,wide.to+0.1)))
        await writer.finishWriting()
        guard writer.status == .completed else {throw writer.error ?? Failure.message(tr("Nie można zapisać płynnego zwolnienia."))}
        guard store.url(wide)==target else {throw Failure.message(tr("Film zmienił się podczas przeliczania."))}
        let check = try await Media.read(partial)
        guard check.size==m.size,check.hdr==m.hdr,check.range.end.seconds>=wide.to-0.1 else {throw Failure.message(tr("Płynne zwolnienie zapisało się niepełne. Spróbuj ponownie."))}
        try Task.checkCancellation()
        try files.moveItem(at:partial,to:target);progress(1)
        return target
    }
}
