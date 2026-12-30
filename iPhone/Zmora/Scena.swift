import AVFoundation
import SwiftUI

// The preview. A new version of the montage is prepared under the old one and shown only when its picture is ready, so the screen never blinks.
@MainActor final class Stage:UIView {
    private final class Act {let player:AVPlayer,layer:AVPlayerLayer;init(_ i:AVPlayerItem) {player = AVPlayer(playerItem:i);layer = AVPlayerLayer(player:player);player.actionAtItemEnd = .pause}}
    private var act:Act?,coming:Act?
    private var goal:(Double,Bool)?,seeking = false
    var player:AVPlayer? {act?.player}
    var muted = false {didSet {act?.player.isMuted = muted}}
    var seconds:Double {let s = act?.player.currentTime().seconds ?? 0;return s.isFinite ? max(0,s):0}
    override init(frame:CGRect) {super.init(frame:frame);backgroundColor = .clear;isUserInteractionEnabled = false}
    required init?(coder:NSCoder) {nil}
    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin();CATransaction.setDisableActions(true)
        act?.layer.frame = bounds;coming?.layer.frame = bounds
        CATransaction.commit()
    }
    func clear() {drop(act);drop(coming);act = nil;coming = nil;goal = nil}
    private func drop(_ a:Act?) {a?.player.pause();a?.player.replaceCurrentItem(with:nil);a?.layer.removeFromSuperlayer()}
    // at is asked again at the end, because the user may have moved meanwhile.
    func put(_ item:AVPlayerItem,at:@MainActor ()->Double) async throws {
        drop(coming)
        let a = Act(item);coming = a
        a.layer.frame = bounds;layer.insertSublayer(a.layer,at:0)
        do {
            // A seek before the item is ready leaves the screen black.
            while item.status == .unknown {try await Task.sleep(for:.milliseconds(8))}
            if item.status == .failed {throw item.error ?? Failure.message(tr("Nie można pokazać filmu."))}
            var t = at()
            await a.player.seek(to:time(t),toleranceBefore:.zero,toleranceAfter:.zero)
            for _ in 0..<150 where !a.layer.isReadyForDisplay {try await Task.sleep(for:.milliseconds(10))}
            if at() != t {t = at();await a.player.seek(to:time(t),toleranceBefore:.zero,toleranceAfter:.zero)}
            try Task.checkCancellation()
        } catch {if coming===a {drop(a);coming = nil};throw error}
        guard coming===a else {throw CancellationError()}
        a.player.isMuted = muted;let old = act;act = a;coming = nil;goal = nil;drop(old)
    }
    // Only the newest place counts. The ones passed over while the picture was being read are skipped.
    func seek(_ t:Double,exact:Bool) {
        goal = (t,exact);guard !seeking else {return}
        seeking = true
        Task {
            while let (t,exact) = goal {
                goal = nil;guard let p = act?.player else {break}
                let slack = exact ? CMTime.zero:time(0.08)
                await p.seek(to:time(t),toleranceBefore:slack,toleranceAfter:slack)
            }
            seeking = false
        }
    }
    func redraw(_ v:AVVideoComposition) {act?.player.currentItem?.videoComposition = (v.mutableCopy() as! AVMutableVideoComposition)}
    func play() {act?.player.play()}
    func pause() {act?.player.pause()}
    var still:Bool {act?.player.timeControlStatus == .paused || act==nil}
}
struct StageView:UIViewRepresentable {
    let stage:Stage
    func makeUIView(context:Context)->Stage {stage}
    func updateUIView(_ v:Stage,context:Context) {}
}
