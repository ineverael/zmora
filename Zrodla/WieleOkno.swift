import SwiftUI

// Several items chosen at once, and the shelf for copies.
extension Studio {
    // Everything chosen now. One item without any keys held is the ordinary choice.
    var chosenIds:Set<UUID> {
        if !picked.isEmpty {return picked}
        if let c=caption {return [c]}
        if let l=chosen {return [l.id]}
        return current.map{[$0.id]} ?? []
    }
    // ⌘ adds or takes away one item, ⇧ takes every clip up to it.
    func pickMore(_ id:UUID,layer isLayer:Bool,range:Bool) {
        var all=chosenIds
        if range,!isLayer,let k=project.clips.firstIndex(where:{$0.id==id}) {
            for i in min(index,k)...max(index,k) {all.insert(project.clips[i].id)}
        } else if all.contains(id),all.count>1 {all.remove(id)} else {all.insert(id)}
        if all.contains(id) {
            caption=nil
            if isLayer {layer=id} else {layer=nil;index=project.clips.firstIndex{$0.id==id} ?? index}
        }
        picked=all.count>1 ? all:[]
        note=all.count>1 ? tr("Zaznaczono: \(all.count)"):""
    }
    func pickAll() {picked=Set(project.clips.map{$0.id}+project.layers.map{$0.id}+project.titles.map{$0.id}+project.bars.map{$0.id});note=tr("Zaznaczono: \(picked.count)")}
    func copyItems() {
        let x=project.copy(chosenIds)
        guard x.count>0 else {note=tr("Zaznacz ujęcie, przebitkę albo dźwięk.");return}
        clipboard=x;note=tr("Skopiowano: \(x.count)")
    }
    func cutItems() {let n=clipboard;copyItems();if clipboard != n || clipboard != nil {remove()}}
    func pasteItems() {
        guard !busy,let x=clipboard else {return}
        place(x,at:position)
    }
    // Right behind what is chosen.
    func duplicate() {
        let ids=chosenIds,x=project.copy(ids)
        guard !busy,x.count>0 else {return}
        let end=project.clips.lastIndex{ids.contains($0.id)}.map{project.offset($0+1)} ?? project.layers.filter{ids.contains($0.id)}.map{project.origin($0)+$0.clip.length}.max() ?? position
        place(x,at:end)
    }
    private func place(_ x:Project.Piece,at t:Double) {
        var p=project
        do {
            let new=try p.paste(x,at:t),first=p.clips.firstIndex{new.contains($0.id)}
            layer=nil;caption=nil
            let i=first ?? index
            update(p,at:i,seek:first.map{p.offset($0)} ?? position)
            if first==nil {layer=p.layers.first{new.contains($0.id)}?.id}
            picked=new.count>1 ? new:[]
        } catch {alert=error.localizedDescription}
    }
    // Another film in the place of a clip.
    func replaceClip(_ i:Int,with c:Clip,from a:Double) {
        var p=project;let had=p.clips.indices.contains(i) && !p.clips[i].erased.isEmpty
        do {
            let enough=try p.replace(i,with:c,from:a)
            layer=nil;caption=nil;picked=[];update(p,at:i,seek:p.offset(i))
            replaced=tr("Podmieniono film w ujęciu \(i+1).")+(enough ? tr(" Długość i kolor zostały."):tr(" Nowy film jest krótszy, więc ujęcie też."))+(had ? tr(" Usuwanie obiektu skasowane, bo dotyczyło poprzedniego filmu."):"")+tr(" ⌘Z cofa.")
        } catch {alert=error.localizedDescription}
    }
}
// Copy and paste belong to a field while somebody types in it, and to the montage otherwise.
struct PasteCommands:Commands {
    @ObservedObject var s:Studio
    private func act(_ field:Selector,_ work:()->Void) {
        if NSApp.keyWindow?.firstResponder is NSText {NSApp.sendAction(field,to:nil,from:nil)} else if !s.busy,!s.sourceViewer.inline {work()}
    }
    var body:some Commands {
        CommandGroup(replacing:.pasteboard) {
            Button(tr("Wytnij")){act(#selector(NSText.cut(_:))){s.cutItems()}}.keyboardShortcut("x")
            Button(tr("Kopiuj")){act(#selector(NSText.copy(_:))){s.copyItems()}}.keyboardShortcut("c")
            Button(tr("Wklej")){act(#selector(NSText.paste(_:))){s.pasteItems()}}.keyboardShortcut("v")
            Button(tr("Powiel")){if !s.busy,s.ready {s.duplicate()}}.keyboardShortcut("d")
            Button(tr("Zaznacz wszystko")){act(#selector(NSText.selectAll(_:))){s.pickAll()}}.keyboardShortcut("a")
        }
    }
}
