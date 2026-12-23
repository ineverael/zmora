import Foundation

// A proposal in parts, and what it does told on the timeline.
@MainActor func testParts(_ dir:URL) async throws {
    func clip(_ n:String,_ a:Double,_ b:Double)->Clip {Clip(path:"/tmp/\(n).mov",start:a,end:b)}
    var p = Project(clips:[clip("a",0,4),clip("b",2,6),clip("c",0,6)]);p.sources = [clip("a",0,10),clip("b",0,10),clip("c",0,10),clip("d",0,8)]
    let ids = p.clips.map{$0.id},r = Reach(p,nil,shared:["/tmp/d.mov"])
    var g = Grade();g.exposure = 0.4
    let all:[Change] = [.remove("1",1,2),.speed("2",[Ramp(from:0,to:4,start:2,end:2)],fps:30),.grade("1",Tint(from:g)),.grade("3",Tint(from:g)),.sound("3",volume:0.5,fadeIn:nil,fadeOut:nil),
        .title(TitleEdit(element:"3",text:"Szczyt",from:1,to:3)),.add("F4",1,3,nil)]
    let whole = try Proposal(title:"Próba",reason:"Test",changes:all,reach:r)
    check(whole.parts==[.shots,.cuts,.colour,.sound,.text],"części \(whole.parts)")
    let cuts = try whole.taking([.cuts]);check(cuts.id==whole.id && cuts.base==p && same(cuts.result.length,14-1-2) && cuts.result.clips.allSatisfy{$0.grade==Grade()} && cuts.result.titles.isEmpty && cuts.lines.count==2,"same cięcia \(cuts.lines)")
    let rest = try whole.taking([.colour,.text]);check(same(rest.result.length,14) && rest.result.clips[0].grade==g && rest.result.titles.count==1 && rest.result.clips[2].volume==1,"kolor i napis")
    let again = try whole.taking(Set(whole.parts));check(again.result==whole.result,"wszystkie części to ta sama propozycja")
    check(await fails{_ = try whole.taking([])},"nic");check(p.clips.map{$0.id}==ids && p.clips[0].grade==Grade(),"montaż nietknięty")
    // A part that needs another one is refused, never half applied.
    let needy = try Proposal(title:"Muzyka",reason:"",changes:[.format(.tall),.frame("1",Framing(zoom:2))],reach:r);check(needy.parts==[.frame],"kadr z formatem razem")
    print("OK • propozycja w częściach: same cięcia, kolor z napisem, całość bez zmian")

    func told(_ x:Proposal)->[Planned] {x.base.differences(to:x.result)}
    func on(_ m:[Planned],_ id:UUID)->[Planned] {m.filter{$0.row == .item(id)}}
    let m = told(whole),one = on(m,ids[0]),two = on(m,ids[1]),three = on(m,ids[2])
    check(one.filter{$0.kind == .removed}.map{[$0.from,$0.to]}.count==1 && same(one.first{$0.kind == .removed}!.from,1,0.01) && same(one.first{$0.kind == .removed}!.to,2,0.01),"wycięty kawałek \(one)")
    check(one.filter{$0.kind == .changed}.count==2 && one.filter{$0.kind == .changed}.allSatisfy{$0.text=="Zmiana: kolor"},"kolor po obu stronach cięcia \(one)")
    check(two.count==1 && two[0].text=="Zmiana: prędkość" && same(two[0].from,4) && same(two[0].to,8),"prędkość \(two)")
    check(three.count==1 && three[0].text=="Zmiana: kolor, dźwięk" && same(three[0].from,8),"kolor i dźwięk \(three)")
    let news = m.filter{$0.kind == .added};check(news.count==2 && news.first{$0.row == .clips}.map{same($0.from,14) && same($0.to,16)}==true && news.first{$0.row == .over}.map{same($0.from,9,0.01) && same($0.to,11,0.01) && $0.text.contains("Szczyt")}==true,"nowe rzeczy w czasie starej osi \(news)")
    check(Set(m.map{$0.id}).count==m.count && told(cuts).allSatisfy{$0.kind != .added},"oznaczenia")
    // Cuts alone say nothing about colour, also with colour that changes over time and a moving frame.
    var q = p;q.clips[0].grade = g;q.clips[0].gradeEnd = Grade();q.clips[0].frames = ["16:9":Framing(zoom:1.5)];q.clips[0].ends = ["16:9":Framing(zoom:3)];q.clips[0].speedEnd = 2;q.clips[0].rushEnd = 0.4
    let bare = told(try Proposal(title:"x",reason:"",changes:[.remove("1",1,1.5)],reach:Reach(q,nil)));check(bare.count==1 && bare[0].kind == .removed && same(bare[0].from,1,0.01),"samo cięcie \(bare)")
    // Another order, a swapped film, a removed and a new layer.
    let swap = told(try Proposal(title:"x",reason:"",changes:[.more(.swap("1","3"))],reach:r));check(Set(swap.map{$0.text})==["Zmiana: miejsce"] && swap.count==2,"zamiana \(swap)")
    let other = told(try Proposal(title:"x",reason:"",changes:[.more(.replace("2","F4",0))],reach:r));check(other.count==1 && other[0].text.hasPrefix("Inny film") && other[0].row == .item(ids[1]),"podmiana \(other)")
    var l = p;l.music = [clip("song",0,60)];let old = try l.addMusic(l.music[0],at:0),lr = Reach(l,nil,shared:["/tmp/song.mov"])
    let quiet = told(try Proposal(title:"x",reason:"",changes:[.sound("D1",volume:0.4,fadeIn:nil,fadeOut:nil)],reach:lr));check(quiet.count==1 && quiet[0].row == .item(old) && quiet[0].text=="Zmiana: dźwięk","ciszej \(quiet)")
    var z = l;z.layers = [];let gone = l.differences(to:z),back = z.differences(to:l);check(gone.map{$0.kind}==[.removed] && back.count==1 && back[0].kind == .added && back[0].row == .sound && back[0].text=="Nowa muzyka" && same(back[0].to,14,0.01),"dźwięk dodany i usunięty \(gone) \(back)")
    let tune = told(try Proposal(title:"x",reason:"",changes:[.remove("1",0,2)],reach:lr));check(tune.count==1,"cięcie nie rusza muzyki \(tune)")
    check(p.differences(to:p).isEmpty && Project().differences(to:p).count==3,"pusta oś i brak zmian")
    print("OK • kolory na osi: dodane, zmienione i usunięte we właściwych miejscach")
}
