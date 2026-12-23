import Foundation

// Joins the user's subscription step by step. Finished steps are noticed by themselves.
@MainActor final class Joining:ObservableObject {
    enum Step:Int,CaseIterable {case program,account,test,done}
    let plan:Plan,chat:Chat
    @Published private(set) var standing:Plan.Standing?
    @Published private(set) var signing = false
    @Published private(set) var problem:String?
    @Published private(set) var details = ""
    private var run:Errand?,task:Task<Void,Never>?
    var patience = 300.0
    init(_ p:Plan,_ c:Chat) {plan = p;chat = c}
    var step:Step {
        switch standing {
        case nil,.missing?:return .program
        case .out?,.paid?,.broken?:return .account
        case .ready?:return chat.lines.contains{$0.who == .ai} ? .done:.test
        }
    }
    func refresh() async {if !signing {await look()}}
    private func look() async {
        let s = await chat.check(plan);if standing != s {standing = s}
        switch s {
        case .paid:problem = tr("Zalogowano kluczem API, nie abonamentem, więc użycie jest płatne. Zaloguj się ponownie i wybierz konto \(plan.account).")
        case .broken(let t):problem = tr("Nie udało się sprawdzić konta. Spróbuj ponownie albo wskaż inny program.");details = t
        case .ready:problem = nil;details = ""
        default:break
        }
    }
    func login() {
        guard !signing,let path = chat.program(plan) else {return}
        problem = nil;details = ""
        let e:Errand
        do {e = try Errand(path,plan == .claude ? ["auth","login","--claudeai"]:["login"],folder:FileManager.default.temporaryDirectory,keep:true)} catch {problem = error.localizedDescription;return}
        run = e;signing = true
        task = Task {
            let clock = Task {try await Task.sleep(nanoseconds:UInt64(patience*1e9));e.stop();return true}
            let talk = await Task.detached{var t = "";for await l in e.lines {t += String(decoding:l,as:UTF8.self)+"\n"};return t}.value
            let code = await e.code();clock.cancel()
            if (try? await clock.value)==true {problem = tr("Logowanie trwało za długo. Spróbuj ponownie.")}
            else if code != 0,!Task.isCancelled {problem = tr("Logowanie się nie udało. Spróbuj ponownie.");details = Plan.hide(talk+e.said)}
            // Signing in ends when it is known which account it was.
            run = nil;let kept = problem;await look();if problem==nil,standing == .out {problem = kept};signing = false
        }
    }
    // The code goes straight to the program and is not kept anywhere.
    func give(_ code:String) {let c = code.trimmingCharacters(in:.whitespacesAndNewlines);if !c.isEmpty {run?.send(c+"\n")}}
    func cancel() {task?.cancel();run?.stop()}
    func logout() async {
        guard let path = chat.program(plan) else {return}
        chat.fresh();_ = await Errand.quick(path,plan == .claude ? ["auth","logout"]:["logout"],seconds:30);await refresh()
    }
}
