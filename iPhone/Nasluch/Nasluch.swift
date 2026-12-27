import ReplayKit

// Works while another app is on the screen. It keeps only the sound of apps: never the picture, never the microphone.
@objc(Nasluch) final class Nasluch:RPBroadcastSampleHandler {
    private let lock = NSLock()
    private var tape:TapeWriter?,clock:DispatchSourceTimer?
    override func broadcastStarted(withSetupInfo info:[String:NSObject]?) {
        lock.lock();defer {lock.unlock()}
        Tape.remove(Tape.live);Tape.remove(Tape.file("stop"))
        guard let u = Tape.live,let w = try? TapeWriter(u) else {end();return}
        tape = w;tell()
        let c = DispatchSource.makeTimerSource(queue:.global(qos:.utility));c.schedule(deadline:.now()+0.5,repeating:0.5)
        c.setEventHandler {[weak self] in self?.tick()};c.resume();clock = c
    }
    override func broadcastFinished() {lock.lock();shut();lock.unlock()}
    override func processSampleBuffer(_ b:CMSampleBuffer,with kind:RPSampleBufferType) {
        guard kind == .audioApp else {return}
        lock.lock();tape?.add(b);lock.unlock()
    }
    private func tick() {
        lock.lock();defer {lock.unlock()}
        guard let t = tape else {return}
        tell()
        if Tape.asked || t.seconds>=Tape.longest {shut();end()}
    }
    private func tell() {
        guard let t = tape,let u = Tape.file("stan.json"),let d = try? JSONEncoder().encode(Tape.State(seconds:t.seconds,peak:t.peak)) else {return}
        try? d.write(to:u,options:.atomic)
    }
    private func shut() {
        guard tape != nil else {return}
        clock?.cancel();clock = nil;tell();tape?.close();tape = nil;Tape.close();Tape.remove(Tape.file("stop"))
    }
    // Without an error the system says nothing more. Swift does not let nil in here, so the call goes around it.
    private func end() {let s = NSSelectorFromString("finishBroadcastWithError:");if responds(to:s) {perform(s,with:nil)}}
}
