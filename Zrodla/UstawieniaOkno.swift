import SwiftUI

// Everything shown is built again when the language changes.
struct Tongue<V:View>:View {
    let view:V
    @AppStorage(Language.key) private var chosen=""
    var body:some View {view.id(chosen)}
}
struct SettingsPage:View {
    @AppStorage(Language.key) private var chosen=""
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Heading(tr("Język programu"))
            // Both names stay in their own language, so the right one can be found from either.
            Segments(Binding(get:{Language(rawValue:chosen) ?? .now},set:{Language.set($0);Tour.shared.translate()}),Language.allCases.map{($0,$0.title)}).frame(width:240)
            Text(tr("Zmiana działa od razu. Okna macOS, na przykład otwieranie pliku, zmienią język po ponownym otwarciu Zmory.")).font(.small).foregroundColor(.faint).fixedSize(horizontal:false,vertical:true)
        }.padding(22).frame(width:420,alignment:.leading).background(Color.ground).navigationTitle(tr("Ustawienia"))
    }
}
