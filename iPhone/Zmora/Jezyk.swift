import SwiftUI

// The language of the app. It follows the phone, until the user picks another one here or in the Settings of the iPhone.
// Both write the same system value, so there is one truth and the pickers of the system speak the same language.
extension Language {
    private static let system = "AppleLanguages"
    // For a phone set to neither of the two it is English.
    static var phone:Language {
        Bundle.preferredLocalizations(from:["en","pl"],forPreferences:UserDefaults.standard.stringArray(forKey:system) ?? Locale.preferredLanguages).first=="pl" ? .polish:.english
    }
    // What the user picked, or nothing when it follows the phone.
    static var picked:Language? {
        guard let id = Bundle.main.bundleIdentifier,let own = UserDefaults.standard.persistentDomain(forName:id)?[system] as? [String] else {return nil}
        return own.first.map{$0.hasPrefix("pl") ? .polish:.english}
    }
    static func pick(_ l:Language?) {
        if let l {UserDefaults.standard.set([l.rawValue],forKey:system)} else {UserDefaults.standard.removeObject(forKey:system)}
        now = phone
    }
    // Days and months. English of the phone keeps its own habits, like the order of day and month.
    var dates:Locale {self == .polish ? Locale(identifier:"pl_PL"):Locale.current.language.languageCode?.identifier=="en" ? .current:Locale(identifier:"en_GB")}
    // What the microphone and the films are listened to in.
    var speech:Locale {
        guard self == .english else {return Locale(identifier:"pl-PL")}
        return Locale.preferredLanguages.first{$0.hasPrefix("en-")}.map{Locale(identifier:$0)} ?? Locale(identifier:"en-US")
    }
}
// For a Polish word that has two meanings and so two English words.
func tr(_ polish:String,en:String)->String {Language.now == .polish ? polish:en}

struct LanguageButton:View {
    @Binding var now:Language
    var body:some View {
        Menu {
            Picker(tr("Język"),selection:Binding(get:{Language.picked},set:{Language.pick($0);now = Language.now})) {
                Text(tr("Jak w telefonie")).tag(Language?.none)
                ForEach(Language.allCases,id:\.self) {Text(verbatim:$0.title).tag(Optional($0))}
            }
        } label:{Image(systemName:"globe").font(.system(size:19,weight:.medium)).frame(width:44,height:44).contentShape(Rectangle())}
            .foregroundStyle(Shade.copper).accessibilityLabel(tr("Język"))
    }
}
