import SwiftUI
import UniformTypeIdentifiers

extension Studio {
    func sky(_ f:(inout NewSky)->Void) {
        guard ready,let c=target else {return}
        smoothProblem=nil;change{x in var n=x.sky ?? NewSky(at:c.start);f(&n);x.sky=n}
    }
    // While a dial is turned only the picture changes.
    func liveSky(_ f:(inout NewSky)->Void) {
        guard ready,let c=target,var n=c.sky else {return}
        f(&n);var p=project
        for i in p.clips.indices where p.clips[i].id==c.id {p.clips[i].sky=n}
        for i in p.layers.indices where p.layers[i].clip.id==c.id {p.layers[i].clip.sky=n}
        movie?.grades.set(p);redraw()
    }
    func dropSky() {guard ready else {return};smoothProblem=nil;change{$0.sky=nil}}
    // The same sky in the other chosen clips. In every one it begins where that clip does.
    func spreadSky(_ from:Clip) {
        guard ready,let sky=from.sky else {return}
        let ids=chosenIds;var p=project
        for i in p.clips.indices where ids.contains(p.clips[i].id) && p.clips[i].id != from.id && p.clips[i].show==nil {var n=sky;n.at=p.clips[i].start;p.clips[i].sky=n}
        for i in p.layers.indices where ids.contains(p.layers[i].id) && p.layers[i].kind == .video && p.layers[i].clip.id != from.id && p.layers[i].clip.show==nil {var n=sky;n.at=p.layers[i].clip.start;p.layers[i].clip.sky=n}
        smoothProblem=nil;update(p,at:index,seek:position);note=tr("Skopiowano niebo")
    }
    func pickSky() {
        guard ready,let c=target else {return}
        let panel=NSOpenPanel();panel.allowedContentTypes=[.image];panel.prompt=tr("Wybierz niebo")
        guard panel.runModal() == .OK,let u=panel.url else {return}
        note=tr("Wczytuję obraz nieba")
        Task {
            do {
                let made=try await Still.make(u,in:stills);guard target?.id==c.id else {return}
                sky{$0.path=made.path};note=tr("Wczytano obraz nieba")
            } catch {alert=error.localizedDescription}
        }
    }
}
// Another sky in place of the recorded one.
struct SkyTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    private func hint(_ t:String)->some View {Text(t).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)}
    private func dial(_ title:String,_ key:WritableKeyPath<NewSky,Double>,_ range:ClosedRange<Double>,_ standard:Double,_ format:@escaping (Double)->String={Blur.percent($0)})->some View {
        Dial(title:title,value:(clip.sky ?? NewSky())[keyPath:key],range:range,standard:standard,scale:key == \.light ? 1:100,format:format,live:{v in s.liveSky{$0[keyPath:key]=v}}){v in s.sky{$0[keyPath:key]=v}}
    }
    private var menu:some View {
        Menu(clip.sky==nil ? tr("Wymień niebo"):clip.sky!.path.map{Still.name(($0 as NSString).lastPathComponent)} ?? trName(clip.sky!.kind.title)) {
            ForEach(NewSky.Kind.allCases,id:\.self){k in Button(trName(k.title)+(clip.sky?.kind==k && clip.sky?.path==nil ? "  ✓":"")){s.sky{$0.path=nil;$0.kind=k}}}
            Divider()
            Button(tr("Mój obraz…")){s.pickSky()}
        }.fixedSize().controlSize(.small).disabled(!s.ready)
    }
    var body:some View {
        HStack {
            Heading(tr("Nowe niebo"));Spacer()
            if clip.sky != nil {Button(tr("Usuń")){s.dropSky()}.controlSize(.small).disabled(!s.ready)}
        }
        if clip.show != nil {hint(tr("W grupie zdjęć nieba nie da się wymienić."))}
        else if let sky=clip.sky {
            menu
            Knobs {
                dial(tr("W poziomie"),\.x,-1...1,0);dial(tr("W pionie"),\.y,-1...1,0);dial(tr("Wielkość"),\.size,0.5...3,1)
                dial(tr("Miękkość brzegu"),\.soft,0...1,0);dial(tr("Jasność nieba"),\.light,-2...2,0){String(format:"%+.2f",$0)}
                dial(tr("Światło na ziemi"),\.match,0...1,0.3).help(tr("Ile reszta kadru bierze z barwy i jasności nowego nieba"))
            }.id(clip.id)
            HStack(spacing:14) {
                Toggle(tr("Idzie za kamerą"),isOn:Binding(get:{!sky.still},set:{on in s.sky{$0.still = !on}})).disabled(clip.still)
                Toggle(tr("Odbij w poziomie"),isOn:Binding(get:{sky.flip},set:{on in s.sky{$0.flip=on}}))
            }.font(.system(size:12)).disabled(!s.ready)
            WorkLine(s:s,stage:Quest.Kind.sky.stage)
            WorkLine(s:s,stage:Prep.Kind.drift.stage)
            if !sky.still,!clip.still,let p=PrepShelf.shared.drift(clip) {
                let sure=p.trust(clip.start,clip.end)
                if sure<0.85 {
                    Text(tr("W \(Int(((1-sure)*100).rounded()))% ujęcia nie da się pewnie zmierzyć ruchu kamery. Obejrzyj całe ujęcie. Gdy niebo ucieka, wyłącz „Idzie za kamerą” albo wybierz ujęcie z chmurami lub wyraźnym horyzontem.")).font(.small).foregroundColor(.warn).fixedSize(horizontal:false,vertical:true)
                } else {hint(tr("Ruch kamery zmierzony. Przybliżania obiektywem niebo nie naśladuje."))}
            }
            if s.chosenIds.count>1 {Button(tr("Na zaznaczone ujęcia")){s.spreadSky(clip)}.controlSize(.small).disabled(!s.ready)}
            hint(tr("Niebo zmienia się tam, gdzie Zmora je znajdzie. Jasna, gładka ściana, śnieg albo woda mogą zostać wzięte za niebo. Wspólny styl i LUT obejmują nowe niebo, a korekcja ujęcia nie."))
        } else {
            menu;hint(tr("Zmora znajdzie niebo w każdej klatce i wstawi w jego miejsce inne, które idzie za ruchem kamery."))
        }
    }
}
