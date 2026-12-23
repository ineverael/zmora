import Foundation

func testPanels() {
    let usual=CGSize(width:1280,height:800),small=CGSize(width:1080,height:660),large=CGSize(width:2560,height:1400)
    let p=Panels()
    check(p.fit(usual)==p,"układ domyślny bez zmian")
    for w in [usual,small,large] {
        for s in Panels.Side.allCases {for v in [-500,0,150,300,5000,Double.nan] {
            let q=p.moved(s,to:v,w),f=q.fit(w)
            check(Panels.limits(s).contains(q[s]) && f[s]==q[s],"granice \(s) \(v) \(q)")
            check(Panels.Side.allCases.allSatisfy{$0==s || q[$0]==p[$0]},"zmienia się tylko jeden panel")
            check(w.width-f.library-f.inspector>=Panels.picture.width && w.height-Panels.chrome-f.timeline>=Panels.picture.height,"miejsce na podgląd \(w) \(f)")
        }}
    }
    let wide=p.moved(.library,to:460,large).moved(.inspector,to:560,large).moved(.timeline,to:600,large)
    let squeezed=wide.fit(small)
    check(squeezed.library<460 && squeezed.timeline<600 && wide.fit(large)==wide,"małe okno nie psuje zapamiętanych rozmiarów")
    let name="lumora.test.\(getpid())",d=UserDefaults(suiteName:name)!
    check(Panels.read(d)==p,"brak zapisu");wide.save(d);check(Panels.read(d)==wide,"zapamiętany układ")
    d.set(Data("x".utf8),forKey:Panels.key);check(Panels.read(d)==p,"uszkodzony zapis")
    d.removePersistentDomain(forName:name)
    print("OK • rozmiary paneli: granice, miejsce na podgląd, małe okno, zapis")
}
