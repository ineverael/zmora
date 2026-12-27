import SwiftUI
import Photos

struct PhotoLibrary:PhotoFetch {
    var moving=Set<String>()    // Live Photos wanted as films
    var wrote:(String,Int64)->Void={_,_ in}
    private final class Box:@unchecked Sendable {
        let lock=NSLock();var id:PHAssetResourceDataRequestID?;var failure:Error?;var stopped=false;var size:Int64=0;var told=Date.distantPast
        func use<T>(_ f:()->T)->T {lock.lock();defer{lock.unlock()};return f()}
    }
    static func resource(_ a:PHAsset,film:Bool=false)->PHAssetResource? {
        let all=PHAssetResource.assetResources(for:a)
        if film,let f=all.first(where:{$0.type == .fullSizePairedVideo}) ?? all.first(where:{$0.type == .pairedVideo}) {return f}
        // The edited version when it exists, otherwise the original.
        if a.mediaType == .image {return all.first{$0.type == .fullSizePhoto} ?? all.first{$0.type == .photo}}
        return all.first{$0.type == .fullSizeVideo} ?? all.first{$0.type == .video}
    }
    func fetch(_ id:String,to url:URL,progress:@escaping (Double)->Void) async throws {
        guard let asset=PHAsset.fetchAssets(withLocalIdentifiers:[id],options:nil).firstObject,let r=PhotoLibrary.resource(asset,film:moving.contains(id)) else {
            throw Failure.message(tr("Filmu nie ma już w Zdjęciach."))
        }
        let file=try FileHandle(forWritingTo:url),box=Box()
        defer {try? file.close()}
        let options=PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed=true
        options.progressHandler={progress($0)}
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {(c:CheckedContinuation<Void,Error>) in
                let request=PHAssetResourceManager.default().requestData(for:r,options:options){data in
                    if box.use({box.failure==nil}) {do {try file.write(contentsOf:data)} catch {box.use{box.failure=error}}}
                    // A few times a second is enough for the eye.
                    let size=box.use{()->Int64? in
                        box.size+=Int64(data.count)
                        guard Date().timeIntervalSince(box.told)>0.25 else {return nil}
                        box.told=Date();return box.size
                    }
                    if let size {wrote(id,size)}
                } completionHandler:{error in
                    if box.use({box.stopped}) {c.resume(throwing:CancellationError());return}
                    if let e=box.use({box.failure}) ?? error {c.resume(throwing:e)} else {c.resume()}
                }
                let stop=box.use{()->Bool in box.id=request;return box.stopped}
                if stop {PHAssetResourceManager.default().cancelDataRequest(request)}
            }
        } onCancel: {
            let id=box.use{()->PHAssetResourceDataRequestID? in box.stopped=true;return box.id}
            if let id {PHAssetResourceManager.default().cancelDataRequest(id)}
        }
    }
}
@MainActor final class PhotosModel:ObservableObject {
    struct Album:Identifiable,Hashable {let id:String;let name:String;let count:Int}
    @Published var allowed=PhotosModel.permitted(PHPhotoLibrary.authorizationStatus(for:.readWrite))
    @Published var refused=false
    @Published var albums:[Album]=[]
    @Published var album:String? {didSet{if album != oldValue {load()}}}
    @Published var stills=false {didSet{if stills != oldValue {albums=[];album=nil;refresh()}}}
    @Published var items:[PhotoItem]=[]
    @Published var chosen=Set<String>()
    @Published var states:[String:PhotoCopies.State]=[:]
    @Published var working=false
    @Published var transfer:Transfer?
    @Published var folder:URL {didSet{UserDefaults.standard.set(folder.path,forKey:"photosFolder")}}
    private var task:Task<Void,Never>?
    static func permitted(_ s:PHAuthorizationStatus)->Bool {s == .authorized || s == .limited}
    init() {
        folder=UserDefaults.standard.string(forKey:"photosFolder").map{URL(fileURLWithPath:$0)}
            ?? Storage.home("Zdjęcia",in:FileManager.default.urls(for:.moviesDirectory,in:.userDomainMask)[0])
    }
    // The system asks only after this button.
    func ask() async {
        let s=await PHPhotoLibrary.requestAuthorization(for:.readWrite)
        allowed=PhotosModel.permitted(s);refused = !allowed
        if allowed {refresh()}
    }
    private var videos:PHFetchOptions {
        let o=PHFetchOptions()
        o.predicate=NSPredicate(format:"mediaType == %d",(stills ? PHAssetMediaType.image:.video).rawValue)
        o.sortDescriptors=[NSSortDescriptor(key:"creationDate",ascending:false)]
        return o
    }
    func refresh() {
        guard allowed else {return}
        var list:[Album]=[]
        for (type,sub) in [(PHAssetCollectionType.smartAlbum,stills ? PHAssetCollectionSubtype.smartAlbumUserLibrary:.smartAlbumVideos),(.album,.any)] {
            PHAssetCollection.fetchAssetCollections(with:type,subtype:sub,options:nil).enumerateObjects{c,_,_ in
                let n=PHAsset.fetchAssets(in:c,options:self.videos).count
                if n>0 {list.append(Album(id:c.localIdentifier,name:c.localizedTitle ?? "Album",count:n))}
            }
        }
        albums=list
        if album==nil || !list.contains(where:{$0.id==album}) {album=list.first?.id} else {load()}
    }
    private func load() {
        chosen=[];items=[]
        guard let album,let c=PHAssetCollection.fetchAssetCollections(withLocalIdentifiers:[album],options:nil).firstObject else {return}
        var list:[PhotoItem]=[]
        PHAsset.fetchAssets(in:c,options:videos).enumerateObjects{a,_,_ in
            list.append(PhotoItem(id:a.localIdentifier,name:"",date:a.creationDate,length:a.duration,live:a.mediaSubtypes.contains(.photoLive)))
        }
        items=list
    }
    var living:Int {items.filter{$0.live && chosen.contains($0.id)}.count}
    func download(films:Bool=false,_ done:@escaping ([URL])->Void) {
        guard !working else {return}
        working=true
        // Names are read only for chosen videos. Reading them all is slow in big libraries.
        let moving=films ? Set(items.filter{$0.live && chosen.contains($0.id)}.map{$0.id}):[]
        let list=items.filter{chosen.contains($0.id)}.map{i->PhotoItem in
            let a=PHAsset.fetchAssets(withLocalIdentifiers:[i.id],options:nil).firstObject
            return PhotoItem(id:i.id,name:a.flatMap{PhotoLibrary.resource($0,film:moving.contains(i.id))}?.originalFilename ?? (stills ? "zdjęcie.heic":"film.mov"),date:i.date,length:i.length)
        }
        let copies=PhotoCopies(folder:folder)
        for i in list {states[i.id]=nil}
        transfer=Transfer(total:list.count)
        task=Task {
            let source=PhotoLibrary(moving:moving){id,n in Task {@MainActor in self.transfer?.wrote(id,n)}}
            let urls=await copies.copy(list,source){id,state in Task {@MainActor in
                // Late progress must not undo a finished video.
                if case .working=state {switch self.states[id] {case .done?,.failed?:if self.transfer?.current != id {return};default:break}}
                self.states[id]=state;self.transfer?.note(id,state)
            }}
            if Task.isCancelled {transfer=nil}
            working=false;task=nil
            if !urls.isEmpty {done(urls)}
        }
    }
    func cancel(){task?.cancel()}
}
struct PhotoThumb:View {
    let id:String
    @State private var image:NSImage?
    var body:some View {
        Color.black.overlay{if let image {Image(nsImage:image).resizable().scaledToFill()} else {Image(systemName:"icloud").foregroundColor(.faint)}}.clipped()
        .task(id:id) {
            guard let a=PHAsset.fetchAssets(withLocalIdentifiers:[id],options:nil).firstObject else {return}
            let o=PHImageRequestOptions()
            o.isNetworkAccessAllowed=false;o.deliveryMode = .opportunistic
            PHImageManager.default().requestImage(for:a,targetSize:CGSize(width:320,height:180),contentMode:.aspectFill,options:o){i,_ in
                if let i {DispatchQueue.main.async{image=i}}
            }
        }
    }
}
struct TransferView:View {
    let t:Transfer
    var body:some View {
        // Redrawn every second, so the clock runs even when iCloud is silent.
        TimelineView(.periodic(from:t.started,by:1)) {c in
            VStack(alignment:.leading,spacing:6) {
                HStack(spacing:8) {
                    if t.over {Image(systemName:t.failed==0 ? "checkmark.circle.fill":"exclamationmark.triangle.fill").foregroundColor(t.failed==0 ? .copper:.warn)}
                    else {ProgressView().controlSize(.small)}
                    Text(t.line(c.date)).font(.system(size:12).monospacedDigit())
                    Spacer()
                    if !t.over {Text(tr("Całość \(Int(t.overall*100))%")).font(.system(size:12).monospacedDigit()).foregroundColor(.copper)}
                }
                GeometryReader {g in
                    ZStack(alignment:.leading) {
                        Capsule().fill(Color.black)
                        Capsule().fill(Color.copper).frame(width:g.size.width*t.overall)
                    }
                }.frame(height:6).accessibilityLabel(tr("Postęp pobierania")).accessibilityValue("\(Int(t.overall*100))%")
                if let s=t.waiting(c.date) {
                    Text(tr("Zmora działa, ale iCloud nie wysłał nic od \(s) s. Czekam dalej. Sprawdź internet, jeśli to potrwa.")).font(.small).foregroundColor(.warn)
                } else if t.unknown {
                    Text(tr("Czekam na pierwsze dane z iCloud albo kopiuję z dysku.")).font(.small).foregroundColor(.faint)
                }
            }
        }.plate(10)
    }
}
struct PhotosSheet:View {
    @ObservedObject var s:Studio
    @StateObject private var m=PhotosModel()
    @State private var asking=false
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(tr("Filmy i zdjęcia z aplikacji Zdjęcia")).font(.title2.bold());Spacer()
                if m.allowed {Segments($m.stills,[(false,tr("Filmy")),(true,tr("Zdjęcia"))]).frame(width:170).disabled(m.working)}
            }
            if m.allowed {browser} else {consent}
        }.padding(22).frame(width:860,height:600).background(Color.ground).studioLook()
        .onAppear{m.refresh()}
        .alert(tr("Wybrane Live Photos: \(m.living)"),isPresented:$asking) {
            Button(tr("Jako zdjęcia")){m.download{s.add($0)}}.keyboardShortcut(.defaultAction)
            Button(tr("Jako ruchome filmy")){m.download(films:true){s.add($0)}}
            Button(tr("Anuluj"),role:.cancel){}
        } message:{Text(tr("Zdjęcia są ostrzejsze. Filmy trwają około 3 sekund i naprawdę się ruszają."))}
    }
    private var consent:some View {
        VStack(spacing:14) {
            Spacer()
            Image(systemName:"photo.on.rectangle.angled").font(.system(size:44)).foregroundColor(.copper)
            Text(tr("Zmora pokaże albumy z biblioteki systemowej i skopiuje tylko wybrane filmy i zdjęcia.")).multilineTextAlignment(.center)
            Text(tr("Biblioteka Zdjęć nie jest zmieniana. Bez zgody nadal możesz montować pliki z dysku.")).foregroundColor(.faint)
            if m.refused {Text(tr("Dostęp jest wyłączony. Zmienisz to w Ustawieniach systemowych → Prywatność i ochrona → Zdjęcia.")).foregroundColor(.warn)}
            else {Button(tr("Poproś o dostęp do Zdjęć")){Task {await m.ask()}}.buttonStyle(KeyStyle(tone:.copper))}
            Spacer()
            HStack {Spacer();Button(tr("Zamknij")){s.showingPhotos=false}.keyboardShortcut(.cancelAction)}
        }.frame(maxWidth:.infinity)
    }
    private var browser:some View {
        VStack(spacing:12) {
            HStack(spacing:12) {
                List(m.albums,selection:$m.album){a in
                    HStack {Text(a.name).lineLimit(1);Spacer();Text(String(a.count)).foregroundColor(.faint)}
                }.scrollContentBackground(.hidden).frame(width:220).plate(2).disabled(m.working)
                ScrollView {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:140),spacing:8)],spacing:8) {
                        ForEach(m.items){i in cell(i)}
                    }.padding(4)
                }
            }
            if let t=m.transfer {TransferView(t:t)}
            HStack {
                Text(m.folder.path).font(.small).foregroundColor(.faint).lineLimit(1).truncationMode(.middle)
                Button(tr("Zmień folder…")){pick()}.disabled(m.working)
                Button(tr("Odśwież")){m.refresh()}.disabled(m.working)
                Spacer()
                if m.working {Button(tr("Przerwij")){m.cancel()}}
                Button(m.working ? tr("Przerwij i zamknij"):tr("Zamknij")){m.cancel();s.showingPhotos=false}.keyboardShortcut(.cancelAction)
                Button(tr("Pobierz wybrane (\(m.chosen.count))")){if m.living>0 {asking=true} else {m.download{s.add($0)}}}.buttonStyle(KeyStyle(tone:.copper)).disabled(m.chosen.isEmpty || m.working)
            }
            Text(tr("Pliki przechowywane w iCloud zostaną pobrane po kliknięciu „Pobierz wybrane”.")).font(.small).foregroundColor(.faint)
        }
    }
    private func cell(_ i:PhotoItem)->some View {
        let on=m.chosen.contains(i.id)
        return VStack(alignment:.leading,spacing:3) {
            PhotoThumb(id:i.id).frame(height:84).overlay(alignment:.topTrailing){
                if on {Image(systemName:"checkmark.circle.fill").foregroundColor(.copper).padding(5)}
            }.overlay(alignment:.topLeading){if i.live {Image(systemName:"livephoto").foregroundColor(.white).shadow(radius:2).padding(5).help("Live Photo")}}
            HStack {
                Text(i.date?.formatted(date:.numeric,time:.omitted) ?? "");Spacer();if i.length>0 {Text(clock(i.length).dropLast(4))}
            }.font(.small.monospacedDigit()).foregroundColor(.faint)
            switch m.states[i.id] {
            case .working(let p):if p>0 {ProgressView(value:min(1,p))} else {HStack(spacing:5) {ProgressView().controlSize(.small);Text(tr("Pobieranie…")).font(.small).foregroundColor(.faint)}}
            case .done:Text(tr("Skopiowano")).font(.small).foregroundColor(.copper)
            case .failed(let t):Text(t).font(.small).foregroundColor(.warn).lineLimit(2).help(t)
            case nil:EmptyView()
            }
        }.padding(4).background(RoundedRectangle(cornerRadius:6).fill(on ? Color.copper.opacity(0.2):Color.white.opacity(0.04)))
        .contentShape(Rectangle()).onTapGesture{if !m.working {if on {m.chosen.remove(i.id)} else {m.chosen.insert(i.id)}}}
    }
    private func pick() {
        let p=NSOpenPanel();p.canChooseDirectories=true;p.canChooseFiles=false;p.canCreateDirectories=true;p.prompt=tr("Wybierz")
        p.begin{if $0 == .OK,let u=p.url {m.folder=u}}
    }
}
