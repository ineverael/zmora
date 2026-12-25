import SwiftUI
import AVFoundation
import CoreImage
import simd

extension Studio {
    func wearing(_ w:Worn?) {
        guard target?.worn != w else {movie?.grades.set(project);redraw();return}
        change{$0.worn=w}
    }
    // A style under a moving slider, not yet in history.
    func liveStyle(_ w:Worn) {
        guard let c=target,ready else {return}
        var p=project
        for i in p.clips.indices where p.clips[i].id==c.id {p.clips[i].worn=w}
        for i in p.layers.indices where p.layers[i].clip.id==c.id {p.layers[i].clip.worn=w}
        movie?.grades.set(p);redraw()
    }
    func wearAll(_ w:Worn?) {
        var p=project;p.wear(w)
        guard p != project else {note=tr("Cały film ma już ten styl.");return}
        update(p,at:index,seek:position)
    }
    // Same meaning of the recording's numbers in every clip of one film, or in chosen clips.
    func readAlike(_ c:Clip,picked:Bool) {
        var p=project;let ids=chosenIds,over=Set(p.layers.filter{ids.contains($0.id)}.map{$0.clip.id})
        let n=p.read(c.grade){x in picked ? ids.contains(x.id) || over.contains(x.id):x.path==c.path}
        guard n>0 else {note=tr("Te ujęcia mają już ten profil.");return}
        update(p,at:index,seek:position);note=tr("Profil ustawiony, ujęć: \(n)")
    }
    func keepStyle(_ name:String,move:Bool) {
        guard let c=target else {return}
        do {
            var after=c
            if move {try after.moveLook(name);guard let s=after.worn?.style else {return};try styles.save(s);draft=nil;change{$0=after}}
            else {try styles.save(try c.styled(name))}
            note=tr("Zapisano styl „")+Proposal.text(name,60)+"”"
        } catch {alert=error.localizedDescription}
    }
    func renameStyle(_ s:Style,_ name:String) {
        var n=s;n.name=Proposal.text(name,60)
        guard !n.name.isEmpty else {alert=tr("Wpisz nazwę stylu.");return}
        do {try styles.save(n)} catch {alert=error.localizedDescription}
    }
    func deleteStyle(_ s:Style) {do {try styles.delete(s.id);note=tr("Usunięto styl z listy. Filmy zostają bez zmian.")} catch {alert=error.localizedDescription}}
}
// Small pictures of one frame in every style. The frame never leaves the program.
@MainActor final class StyleShots:ObservableObject {
    @Published private(set) var shots:[String:NSImage]=[:]
    private var key="",work:Task<Void,Never>?
    func show(_ c:Clip,at t:Double,_ all:[Style]) {
        let source=c.source(at:min(max(0,t),max(0,c.length-0.05)))
        let new="\(c.path) \((source*2).rounded()) \(c.grade.hashValue) \(all.hashValue)"
        guard new != key else {return}
        key=new;work?.cancel()
        work=Task.detached(priority:.utility){[weak self] in
            try? await Task.sleep(nanoseconds:350_000_000)
            guard !Task.isCancelled,let m=try? await MediaCache.shared.get(c.path) else {return}
            let g=AVAssetImageGenerator(asset:m.asset);g.maximumSize=CGSize(width:160,height:160);g.appliesPreferredTrackTransform=true
            g.requestedTimeToleranceBefore=time(0.5);g.requestedTimeToleranceAfter=time(0.5)
            guard let i=try? g.copyCGImage(at:time(source),actualTime:nil) else {return}
            for s in [nil]+all.map({Optional($0)}) {
                guard !Task.isCancelled,let made=StyleShots.draw(i,c.grade,s.map{Worn(style:$0)},t) else {return}
                await self?.put(s?.id ?? "",made,new)
            }
        }
    }
    private func put(_ id:String,_ i:CGImage,_ k:String) {if k==key {shots[id]=NSImage(cgImage:i,size:NSSize(width:i.width,height:i.height))}}
    nonisolated static func draw(_ i:CGImage,_ grade:Grade,_ worn:Worn?,_ t:Double)->CGImage? {
        let w=i.width,h=i.height;var p=[UInt8](repeating:0,count:w*h*4)
        guard let ctx=CGContext(data:&p,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else {return nil}
        ctx.draw(i,in:CGRect(x:0,y:0,width:w,height:h))
        let g=Grader(grade.plain,dye:worn?.dye)
        for k in stride(from:0,to:p.count,by:4) {
            let v=g(SIMD3(Double(p[k]),Double(p[k+1]),Double(p[k+2]))/255)
            p[k]=UInt8(v.x*255);p[k+1]=UInt8(v.y*255);p[k+2]=UInt8(v.z*255);p[k+3]=255
        }
        let all=CGRect(x:0,y:0,width:w,height:h)
        var c=CIImage(bitmapData:Data(p),bytesPerRow:w*4,size:all.size,format:.RGBA8,colorSpace:nil)
        if let worn {
            c=worn.effects.draw(c,all,t,white:1)
            let f=Polish(worn.finish(grade));if !f.empty {c=f.draw(c,all,t)}
        }
        return picture(c,all)
    }
    nonisolated static func picture(_ c:CIImage,_ all:CGRect)->CGImage? {
        let w=Int(all.width),h=Int(all.height);var out=[UInt8](repeating:0,count:w*h*4)
        Renderer.gpu.render(c.cropped(to:all),toBitmap:&out,rowBytes:w*4,bounds:all,format:.RGBA8,colorSpace:nil)
        return CGDataProvider(data:Data(out) as CFData).flatMap{CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),provider:$0,decode:nil,shouldInterpolate:true,intent:.defaultIntent)}
    }
}
// A small picture with its name below.
struct ShotTile:View {
    let image:NSImage?
    let title:String
    let on:Bool
    var body:some View {
        VStack(spacing:4) {
            // Laid over, so a wide picture does not widen the tile.
            Color.black.overlay{if let image {Image(nsImage:image).resizable().scaledToFill()}}
            .frame(height:52).frame(maxWidth:.infinity).clipShape(RoundedRectangle(cornerRadius:5))
                .overlay(RoundedRectangle(cornerRadius:5).stroke(on ? Color.copper:Color.white.opacity(0.08),lineWidth:on ? 2:1))
            Text(verbatim:title).font(.small).lineLimit(1).truncationMode(.tail).minimumScaleFactor(0.85).foregroundColor(on ? .ink:.faint)
        }.contentShape(Rectangle())
    }
}
struct StyleTools:View {
    @ObservedObject var s:Studio
    let clip:Clip
    @StateObject private var shots=StyleShots()
    @State private var naming=false
    @State private var move=false
    @State private var name=""
    @State private var renamed:Style?
    @State private var removed:Style?
    @AppStorage("styleEffects") private var open=false
    private var worn:Worn? {clip.worn}
    // The style on the clip may have been changed here or deleted from the list.
    private var changed:Bool {worn.map{w in s.styles.all.first{$0.id==w.style.id} != w.style} ?? false}
    private func tile(_ style:Style?)->some View {
        let on=worn?.style.id==style?.id,own=style.map{x in s.styles.own.contains{$0.id==x.id}} ?? false
        return Button{s.wearing(style.map{Worn(style:$0,strength:worn?.strength ?? 1)})} label:{
            ShotTile(image:shots.shots[style?.id ?? ""],title:style.map{(s.styles.label($0).map{$0.hasPrefix("U") ? $0+"  ":""} ?? "")+trName($0.name)} ?? tr("Bez stylu"),on:on)
        }.buttonStyle(.plain).disabled(!s.ready).accessibilityAddTraits(on ? .isSelected:[])
        .contextMenu {
            if own,let style {
                Button(tr("Zmień nazwę…")){name=style.name;renamed=style}
                Button(tr("Usuń z listy…")){removed=style}
            }
        }
    }
    private func edit(_ f:(inout Worn)->Void)->Worn {var w=worn ?? Worn(style:Styles.built[0]);f(&w);return w}
    var body:some View {
        let line=worn.map{trName($0.style.name)+(changed ? tr(", zmieniony"):"")} ?? tr("bez stylu")
        HStack {Heading(tr("Style"));Spacer();Text(verbatim:line).font(.small).foregroundColor(.faint).lineLimit(1)}
        LazyVGrid(columns:[GridItem(.adaptive(minimum:78),spacing:6)],spacing:8) {
            tile(nil)
            ForEach(s.styles.all,id:\.id){tile($0)}
        }
        if !s.styles.broken.isEmpty {Text(tr("Nie udało się wczytać stylów: \(s.styles.broken.count). Pliki zostały na dysku.")).font(.small).foregroundColor(.warn)}
        if let worn {
            Knobs {
                Dial(title:tr("Siła"),value:worn.strength,range:0...1,standard:1,scale:100,format:Blur.percent,live:{v in s.liveStyle(edit{$0.strength=v})}){v in s.wearing(edit{$0.strength=v})}
            }.id(clip.id)
            Button{open.toggle()} label:{HStack(spacing:5) {Image(systemName:open ? "chevron.down":"chevron.right").font(.system(size:9,weight:.semibold));Text(tr("Efekty"));if !worn.style.effects.empty {Circle().fill(Color.copper).frame(width:4,height:4)}}.contentShape(Rectangle())}.buttonStyle(.plain).font(.small).foregroundColor(.faint)
            if open {
                Knobs {
                    ForEach(Effects.all,id:\.word){x in
                        Dial(title:trName(x.title),value:worn.style.effects[keyPath:x.key],range:0...1,scale:100,format:Blur.percent,live:{v in s.liveStyle(edit{$0.style.effects[keyPath:x.key]=v})}){v in s.wearing(edit{$0.style.effects[keyPath:x.key]=v})}
                    }
                }.id(clip.id)
            }
        }
        HStack(spacing:4) {
            Button(tr("Na cały film")){s.wearAll(worn)}.disabled(!s.ready).help(tr("Ten sam styl i siła we wszystkich ujęciach i przebitkach. Korekcja każdego ujęcia zostaje."))
            Button(tr("Zapisz jako styl…")){name=tr("Mój styl \(s.styles.own.count+1)");move=false;naming=true}.disabled(!s.ready || (worn==nil && clip.grade.looking==Grade()))
                .help(worn==nil && clip.grade.looking==Grade() ? tr("Najpierw ustaw wygląd, na przykład kontrast albo koła barw"):tr("Zapisuje wygląd bez ekspozycji i temperatury, do użycia w innych filmach"))
        }.controlSize(.small)
        .task(id:"\(clip.id) \((s.position*2).rounded()) \(clip.grade.hashValue) \(s.styles.all.count)"){if !s.playing {shots.show(clip,at:s.part(of:clip)*clip.length,s.styles.all)}}
        .alert(tr("Nazwa stylu"),isPresented:$naming){
            TextField(tr("Nazwa"),text:$name)
            Button(tr("Zapisz")){s.keepStyle(name,move:false)}.keyboardShortcut(.defaultAction)
            if clip.unmovable==nil {Button(tr("Zapisz i przenieś wygląd do stylu")){s.keepStyle(name,move:true)}}
            Button(tr("Anuluj"),role:.cancel){}
        } message:{Text(clip.unmovable==nil ? tr("Przeniesienie zostawia w ujęciu samo wyrównanie, a wygląd daje jako styl. Obraz się nie zmieni."):tr("Do stylu nie wchodzą ekspozycja, temperatura, odcień ani maski."))}
        EmptyView().alert(tr("Zmień nazwę stylu"),isPresented:Binding(get:{renamed != nil},set:{if !$0 {renamed=nil}})){
            TextField(tr("Nazwa"),text:$name)
            Button(tr("Zapisz")){if let r=renamed {s.renameStyle(r,name)};renamed=nil}.keyboardShortcut(.defaultAction)
            Button(tr("Anuluj"),role:.cancel){renamed=nil}
        }
        EmptyView().alert(tr("Usunąć styl z listy?"),isPresented:Binding(get:{removed != nil},set:{if !$0 {removed=nil}})){
            Button(tr("Usuń"),role:.destructive){if let r=removed {s.deleteStyle(r)};removed=nil}
            Button(tr("Anuluj"),role:.cancel){removed=nil}
        } message:{Text(tr("Filmy z tym stylem zostaną bez zmian."))}
    }
}
