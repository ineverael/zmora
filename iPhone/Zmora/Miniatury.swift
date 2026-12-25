import AVFoundation
import UIKit

// Small pictures of recordings for the timeline and the list of projects.
@MainActor final class Thumbs {
    static let shared = Thumbs()
    struct Need:Hashable {
        let path:String,at:Double,step:Double
        // Moments are rounded, so moving and zooming a little finds the same pictures again.
        init(_ path:String,_ t:Double,_ lasting:Double) {
            step = min(64,max(0.125,pow(2,floor(log2(max(0.01,lasting))))))
            self.path = path;at = (t/step).rounded(.down)*step
        }
        var key:NSString {"\(path)|\(at)" as NSString}
    }
    var fresh:(()->Void)?
    private let cache = NSCache<NSString,UIImage>()
    private var makers:[String:AVAssetImageGenerator] = [:]
    private var wanted:[Need] = [],busy:Set<Need> = [],failed:[Need:Int] = [:]
    // A picture may fail only because the phone is busy or the screen is off, so it is tried again a little later.
    private var resting:Set<Need> = []
    private static let most = 6
    private init() {
        cache.countLimit = 400
        NotificationCenter.default.addObserver(forName:UIApplication.didBecomeActiveNotification,object:nil,queue:.main) {_ in MainActor.assumeIsolated {Thumbs.shared.failed = [:];Thumbs.shared.fresh?()}}
    }
    private func failure(_ n:Need) {
        let k = failed[n,default:0]+1;failed[n] = k;makers[n.path] = nil;guard k<Thumbs.most else {return}
        resting.insert(n)
        Task {try? await Task.sleep(for:.milliseconds(400*k));resting.remove(n);fresh?()}
    }
    func get(_ n:Need)->UIImage? {cache.object(forKey:n.key)}
    // Replaces what was wanted before, because only pictures now on the screen matter.
    func want(_ list:[Need]) {wanted = list.filter{!busy.contains($0) && !resting.contains($0) && failed[$0,default:0]<Thumbs.most};pump()}
    private func pump() {
        while busy.count<2,!wanted.isEmpty {
            let n = wanted.removeFirst();guard get(n)==nil,!busy.contains(n) else {continue}
            busy.insert(n)
            Task {
                if let i = try? await maker(n.path,n.step).image(at:time(n.at+n.step/2)).image {cache.setObject(UIImage(cgImage:i),forKey:n.key);failed[n] = nil} else {failure(n)}
                busy.remove(n);fresh?();pump()
            }
        }
    }
    func still(_ path:String,_ t:Double)->Task<UIImage?,Never> {
        Task {
            let g = AVAssetImageGenerator(asset:AVURLAsset(url:URL(fileURLWithPath:path)));set(g,400)
            return (try? await g.image(at:time(t)).image).map{UIImage(cgImage:$0)}
        }
    }
    func still(_ path:String,_ t:Double) async->UIImage? {await (still(path,t) as Task<UIImage?,Never>).value}
    func forget() {wanted = [];makers = [:];failed = [:];fresh = nil}
    private func set(_ g:AVAssetImageGenerator,_ side:Double) {g.appliesPreferredTrackTransform = true;g.maximumSize = CGSize(width:side,height:side)}
    private func maker(_ path:String,_ step:Double)->AVAssetImageGenerator {
        let g:AVAssetImageGenerator
        if let k = makers[path] {g = k} else {
            if makers.count>=12 {makers = [:]}
            g = AVAssetImageGenerator(asset:AVURLAsset(url:URL(fileURLWithPath:path)));set(g,260);makers[path] = g
        }
        g.requestedTimeToleranceBefore = time(step/2);g.requestedTimeToleranceAfter = time(step/2)
        return g
    }
}
