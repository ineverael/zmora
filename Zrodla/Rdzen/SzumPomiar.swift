import Foundation
import AVFoundation
import CoreGraphics

// How much noise a recording has. Seen only in whole frames, a smaller picture has already lost it.
extension Quiet {
    struct Noise:Equatable {
        var light = 0.0,colour = 0.0        // spread in the numbers of the picture
        // Strengths that look for exactly this much. Next to no noise needs nothing.
        var power:Power {
            func fit(_ v:Double,_ least:Double)->Double {v<least ? 0:min(1,(pow(v/0.08,1/1.5)*20).rounded()/20)}
            return Power(light:fit(light,0.004),colour:fit(colour,0.004))
        }
    }
    // The calmest part of the picture tells about the noise, the rest is mostly the scene itself.
    static func measure(_ p:[UInt8],_ w:Int,_ h:Int)->Noise? {
        let n = 16;guard w>=n*4,h>=n*4 else {return nil}
        // Spread around a slope, which is light on a wall or in the sky, and next to it only what changes from point to point.
        func spread(_ v:[Double],_ room:Double)->Double {
            var s = 0.0,x = 0.0,y = 0.0,q = 0.0,fine = 0.0;let mid = Double(n-1)/2,side = Double(n*n)*(Double(n*n)-1)/12
            for j in 0..<n {for i in 0..<n {let a = v[j*n+i];s += a;q += a*a;x += a*(Double(i)-mid);y += a*(Double(j)-mid)}}
            for j in 1..<n-1 {for i in 1..<n-1 {
                let k = j*n+i,cross = v[k-1]+v[k+1]+v[k-n]+v[k+n],far = v[k-n-1]+v[k-n+1]+v[k+n-1]+v[k+n+1];fine += abs(4*v[k]-2*cross+far)
            }}
            let all = max(0,q-s*s/Double(n*n)-(x*x+y*y)/side)/Double(n*n-3)
            return min(all.squareRoot(),room*fine/Double((n-2)*(n-2))*0.2089)
        }
        var light:[Double] = [],colour:[Double] = []
        var y = [Double](repeating:0,count:n*n),r = y,b = y
        for v in stride(from:0,to:h-n+1,by:n) {for u in stride(from:0,to:w-n+1,by:n*2) {
            var mean = 0.0
            for j in 0..<n {for i in 0..<n {
                let k = ((v+j)*w+u+i)*4,c = SIMD3(Double(p[k]),Double(p[k+1]),Double(p[k+2]))/255,l = 0.2126*c.x+0.7152*c.y+0.0722*c.z
                y[j*n+i] = l;r[j*n+i] = c.x-l;b[j*n+i] = c.z-l;mean += l/Double(n*n)
            }}
            // Where the picture is cut off there is no noise left to see.
            guard mean>0.03,mean<0.95 else {continue}
            light.append(spread(y,2))
            let c = spread(r,15),d = spread(b,15);colour.append(((c*c+d*d)/2).squareRoot())
        }}
        guard light.count>=12 else {return nil}
        light.sort();colour.sort();return Noise(light:light[light.count/5],colour:colour[colour.count/5])
    }
    // Moments of the recording, in its own seconds. The picture is read at its full size and before any correction.
    static func measure(_ path:String,_ moments:[Double],cpu:Bool) async throws->Noise? {
        let m = try await MediaCache.shared.get(path)
        guard m.video != nil,m.fps>=1,!moments.isEmpty else {return nil}
        let clip = Clip(path:path,start:max(0,m.range.start.seconds),end:m.range.end.seconds),movie = try await Movie.make(Project(clips:[clip]),cpu:cpu)
        movie.video.renderSize = CGSize(width:m.upright.width.rounded(),height:m.upright.height.rounded())
        let g = AVAssetImageGenerator(asset:movie.asset);g.videoComposition = movie.video
        g.requestedTimeToleranceBefore = .zero;g.requestedTimeToleranceAfter = .zero
        var all:[Noise] = []
        for t in moments {
            try Task.checkCancellation()
            guard let i = try? g.copyCGImage(at:time(min(clip.length-0.02,max(0,t-clip.start))),actualTime:nil) else {continue}
            var p = [UInt8](repeating:0,count:i.width*i.height*4)
            guard let c = CGContext(data:&p,width:i.width,height:i.height,bitsPerComponent:8,bytesPerRow:i.width*4,space:i.colorSpace ?? CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else {continue}
            c.draw(i,in:CGRect(x:0,y:0,width:i.width,height:i.height))
            if let n = measure(p,i.width,i.height) {all.append(n)}
        }
        guard !all.isEmpty else {return nil}
        return Noise(light:all.map{$0.light}.sorted()[all.count/2],colour:all.map{$0.colour}.sorted()[all.count/2])
    }
}
