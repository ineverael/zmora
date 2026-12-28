import SwiftUI
import UniformTypeIdentifiers

extension Studio {
    var chosenTitle:Title? {caption.flatMap{id in project.titles.first{$0.id==id}}}
    func chooseTitle(_ id:UUID) {layer=nil;caption=id}
    func addTitle() {
        guard ready else {return}
        pause();sourceViewer.dismiss()
        attempt{caption=try $0.addTitle(tr("Napis"),at:position)}
        UserDefaults.standard.set(0,forKey:"inspectorTab")
    }
    // Plays the beginning of a title, so its movement can be seen.
    func preview(_ id:UUID) {
        guard ready,!busy,let t=project.titles.first(where:{$0.id==id}),t.move != nil,let at=project.shown(t)?.from else {return}
        seek(max(0,at-0.3));player.play();playing=true;glance?.cancel()
        glance=Task {try? await Task.sleep(nanoseconds:1_900_000_000);if !Task.isCancelled,playing {pause()}}
    }
    // The picture follows at once, history gets one step.
    func liveTitle(_ t:Title) {
        guard let i=project.titles.firstIndex(where:{$0.id==t.id}) else {return}
        var p=project;p.titles[i]=t;show(p)
    }
    func setTitle(_ t:Title) {
        guard let i=project.titles.firstIndex(where:{$0.id==t.id}) else {return}
        if project.titles[i]==t || !t.valid {show(project);return}
        attempt{$0.titles[i]=t}
    }
    // Words typed one after another in the same title are one step too.
    func write(_ id:UUID,_ text:String) {
        guard !busy,let i=project.titles.firstIndex(where:{$0.id==id}),project.titles[i].text != text else {return}
        var p=project;p.titles[i].text=text
        guard p.titles[i].valid else {return}
        if writing==id {redo.removeAll();rebuild(p,at:index,seek:position)} else {update(p,at:index,seek:position);writing=id}
    }
    func styleAll(_ t:Title) {
        attempt{p in for i in p.titles.indices {p.titles[i].look=t.look;p.titles[i].place=t.place;p.titles[i].spotX=t.spotX;p.titles[i].spotY=t.spotY;p.titles[i].font=t.font;p.titles[i].move=t.move;p.titles[i].size=t.size;p.titles[i].gold=t.gold;p.titles[i].soft=t.soft;p.titles[i].behind=t.behind}}
    }
    func pickSubtitles() {
        pause();sourceViewer.dismiss()
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[UTType(filenameExtension:"srt") ?? .plainText];panel.prompt=tr("Wczytaj")
        panel.message=tr("Napisy SRT. Czasy liczą się od początku montażu.")
        panel.begin {status in if status == .OK,let u=panel.url {self.addSubtitles(u)}}
    }
    func addSubtitles(_ u:URL) {
        guard ready,!busy else {return}
        do {
            let all=try Subtitles.open(u);var p=project
            let lost=p.addSubtitles(all)
            guard lost<all.count else {throw Failure.message(tr("Wszystkie napisy z pliku zaczynają się po końcu montażu."))}
            update(p,at:index,seek:position)
            note=tr("Wczytano napisów: \(all.count-lost)")+(lost>0 ? tr(", pominięto po końcu montażu: \(lost)"):"")
        } catch {alert=error.localizedDescription}
    }
    func toggleMark() {
        guard ready else {return}
        attempt{$0.toggleMark(position)}
    }
    func rename(_ m:Marker,_ raw:String) {
        let text=Proposal.text(raw,80)
        guard !text.isEmpty,text != m.name,let i=project.marks.firstIndex(where:{$0.id==m.id}) else {return}
        attempt{$0.marks[i].name=text}
    }
    func join(_ j:Join?,everywhere:Bool=false) {
        guard index>0 || everywhere else {return}
        attempt{p in for i in p.clips.indices.dropFirst() where everywhere || i==index {p.clips[i].join=j}}
    }
}
struct TitleTools:View {
    @ObservedObject var s:Studio
    let title:Title
    @State private var text=""
    @State private var mine=false
    @State private var wait:Task<Void,Never>?
    @FocusState private var focus:Bool
    private func change(_ f:(inout Title)->Void) {keep();guard var t=s.project.titles.first(where:{$0.id==title.id}) else {return};f(&t);s.setTitle(t)}
    private func live(_ f:(inout Title)->Void) {var t=title;f(&t);s.liveTitle(t)}
    private func keep() {wait?.cancel();wait=nil;if mine {s.write(title.id,text)}}
    var body:some View {
        let place=s.project.shown(title)
        Sections {
            Block(line:false) {
                Heading(tr("Napis ")+(s.project.titleNumbers[title.id] ?? ""))
                TextEditor(text:$text).font(.system(size:14)).scrollContentBackground(.hidden).focused($focus).frame(height:76).plate(4)
                    .accessibilityLabel(tr("Treść napisu"))
                    .onChange(of:text){new in
                        guard focus else {return}
                        if new.count>Title.most {text=String(new.prefix(Title.most));return}
                        mine=true;live{$0.text=new};wait?.cancel()
                        wait=Task {try? await Task.sleep(nanoseconds:350_000_000);if !Task.isCancelled {keep()}}
                    }
                Text(place.map{tr("Od ")+clock($0.from)+tr(" do ")+clock($0.to)} ?? tr("Napis jest poza przyciętym ujęciem.")).font(.small.monospacedDigit()).foregroundColor(.faint)
                Button(tr("Usuń napis")){s.remove()}.controlSize(.small)
            }
            Block {
                Heading(tr("Wygląd napisu"))
                Segments(Binding(get:{title.place},set:{v in change{$0.place=v;$0.spotX=nil;$0.spotY=nil}}),Title.Place.allCases.map{($0,$0.title)}).controlSize(.small)
                Segments(Binding(get:{title.look},set:{v in change{$0.look=v}}),Title.Look.allCases.map{($0,$0.title)}).controlSize(.small)
                LazyVGrid(columns:[GridItem(.adaptive(minimum:72),spacing:4)],spacing:4) {
                    ForEach([Title.Move?.none]+Title.Move.allCases.map{Optional($0)},id:\.self){m in
                        let on=title.move==m
                        Button{change{$0.move=m};s.preview(title.id)} label:{Text(m?.title ?? tr("Bez animacji")).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth:.infinity)}
                            .buttonStyle(KeyStyle(tone:on ? .steel:.plain)).controlSize(.small).accessibilityAddTraits(on ? .isSelected:[])
                    }
                }.help(tr("Jak napis wchodzi na ekran"))
                Picker(tr("Czcionka"),selection:Binding(get:{title.font},set:{v in change{$0.font=v}})) {
                    ForEach(Title.fonts,id:\.word){f in Text(trName(f.title)).tag(f.face)}
                    if let f=title.font,!Title.fonts.contains(where:{$0.face==f}) {Text(f).tag(Optional(f))}
                }.controlSize(.small)
                Knobs() {
                    Dial(title:tr("Wielkość"),value:title.size,range:0.5...2,standard:1,scale:100,format:Blur.percent,live:{v in live{$0.size=v}}){v in change{$0.size=v}}
                    Dial(title:tr("Czas"),value:min(title.length,20),range:0.2...20,standard:3,log:true,format:{String(format:"%.1f s",$0)}){v in change{$0.length=v}}
                }
                Toggle(tr("Złoty kolor"),isOn:Binding(get:{title.gold},set:{v in change{$0.gold=v}})).font(.small)
                Toggle(tr("Łagodne pojawianie i znikanie"),isOn:Binding(get:{title.soft},set:{v in change{$0.soft=v}})).font(.small)
                Toggle(tr("Za osobą"),isOn:Binding(get:{title.behind},set:{v in change{$0.behind=v}})).font(.small).help(tr("Człowiek w kadrze zasłania napis. Najlepiej wygląda duży napis na środku."))
                if s.project.titles.count>1 {Button(tr("Taki wygląd we wszystkich napisach")){keep();s.styleAll(s.chosenTitle ?? title)}.controlSize(.small)}
                Text(tr("Napis idzie razem z obrazem, gdy przycinasz i przesuwasz ujęcia.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
            }
        }
        .onAppear{text=title.text}
        // Undo or the assistant changed the words.
        .onChange(of:title.text){new in if !focus {text=new;mine=false}}
        .onChange(of:focus){on in Typing.shared.on=on;if !on {keep();mine=false;s.writing=nil;text=s.project.titles.first{$0.id==title.id}?.text ?? text;s.liveTitle(s.chosenTitle ?? title)}}
        .onReceive(Typing.shared.leave){focus=false}
        .onDisappear{keep();s.writing=nil;if focus {Typing.shared.on=false}}
    }
}
struct JoinTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    private func set(_ f:(inout Join)->Void) {var j=clip.join ?? Join();f(&j);s.join(j)}
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Heading(tr("Wejście po poprzednim ujęciu"))
            LazyVGrid(columns:[GridItem(.adaptive(minimum:112),spacing:4)],spacing:4) {
                ForEach([Join.Kind?.none]+Join.Kind.allCases.map{Optional($0)},id:\.self){k in
                    let on=clip.join?.kind==k
                    Button{if let k {set{$0.kind=k}} else {s.join(nil)}} label:{Text(k?.title ?? tr("Cięcie")).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth:.infinity)}
                        .buttonStyle(KeyStyle(tone:on ? .steel:.plain)).controlSize(.small).accessibilityAddTraits(on ? .isSelected:[])
                }
            }
            if let j=clip.join {
                Knobs() {Dial(title:tr("Długość"),value:j.length,range:0.2...3,standard:0.5,log:true,format:{String(format:"%.1f s",$0)}){v in set{$0.length=v}}}
                if let real=s.project.joint(s.index),real.length<j.length-0.001 {Text(String(format:tr("Skrócone do %.1f s, bo jedno z ujęć jest krótsze."),real.length)).font(.small).foregroundColor(.warn)}
                if s.project.clips.count>2 {Button(tr("Takie przejście wszędzie")){s.join(j,everywhere:true)}.controlSize(.small)}
                Text(tr("Długość filmu się nie zmienia. Gdy nagranie nie ma zapasu poza cięciem, na chwilę staje skrajna klatka.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
}
struct MarkerFlag:View {
    @ObservedObject var s:Studio
    let marker:Marker
    let at:Double
    @State private var open=false
    @State private var name=""
    @FocusState private var focus:Bool
    private func finish() {s.rename(marker,name);open=false}
    var body:some View {
        Button{s.pause();s.seek(at);name=marker.name;open=true} label:{
            Image(systemName:"bookmark.fill").font(.system(size:11)).foregroundColor(.warn).frame(width:16,height:20).contentShape(Rectangle())
        }.buttonStyle(.plain).help(marker.name+tr(". Kliknij, aby zmienić nazwę lub usunąć.")).accessibilityLabel(tr("Znacznik ")+marker.name+", "+clock(at))
        .popover(isPresented:$open,arrowEdge:.bottom) {
            VStack(alignment:.leading,spacing:10) {
                TextField(tr("Nazwa"),text:$name).textFieldStyle(.roundedBorder).frame(width:200).focused($focus).onSubmit{finish()}
                HStack {
                    Button(tr("Usuń")){open=false;s.attempt{$0.marks.removeAll{$0.id==marker.id}}}
                    Spacer()
                    Button(tr("Gotowe")){finish()}.buttonStyle(KeyStyle(tone:.copper))
                }
            }.padding(14).background(Color.ground).studioLook()
            .onAppear{Typing.shared.on=true;focus=true}.onDisappear{Typing.shared.on=false}
        }
    }
}
