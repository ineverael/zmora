import Foundation

// The language of the program. Polish texts live in the code, English ones in Angielski.swift.
enum Language:String,CaseIterable {
    case polish = "pl",english = "en"
    static let key = "language"
    // Read very often and from many threads, changed only by the user in Settings.
    static var now:Language = saved()
    var title:String {self == .polish ? "Polski":"English"}
    static func saved(_ d:UserDefaults = .standard,system:[String] = Locale.preferredLanguages)->Language {
        d.string(forKey:key).flatMap(Language.init) ?? (system.contains{$0.hasPrefix("pl")} ? .polish:.english)
    }
    static func set(_ l:Language,_ d:UserDefaults = .standard) {
        now = l;d.set(l.rawValue,forKey:key)
        // Open and save panels and standard menus come from macOS, and follow after the next start.
        d.set([l.rawValue],forKey:"AppleLanguages")
    }
    // For the assistant, which reads Zmora's tools in Polish.
    static var forAssistant:String? {now == .english ? "The user works in English. Write everything meant for the user in English: answers, proposal titles and reasons, rules. Names of buttons and tabs in the program are in English too: Apply, Frame, Color, AI. Field names and values of the tools stay as they are.":nil}
}
// A text with values inside. The Polish pattern, with {} in place of values, is the key of the translation.
struct Words:ExpressibleByStringInterpolation {
    struct StringInterpolation:StringInterpolationProtocol {
        var pattern = "",values:[String] = []
        init(literalCapacity:Int,interpolationCount:Int) {pattern.reserveCapacity(literalCapacity+2*interpolationCount)}
        mutating func appendLiteral(_ s:String) {pattern += s}
        mutating func appendInterpolation<X>(_ x:X) {pattern += "{}";values.append(String(describing:x))}
    }
    let pattern:String,values:[String]
    init(stringLiteral s:String) {pattern = s;values = []}
    init(stringInterpolation s:StringInterpolation) {pattern = s.pattern;values = s.values}
    func filled(_ p:String)->String {
        guard !values.isEmpty else {return p}
        var out = "",rest = p[...],next = 0
        while let a = rest.firstIndex(of:"{"),let b = rest[a...].firstIndex(of:"}") {
            let n = Int(String(rest[rest.index(after:a)..<b])).map{$0-1} ?? next
            out += String(rest[..<a]);if values.indices.contains(n) {out += values[n]};next += 1
            rest = rest[rest.index(after:b)...]
        }
        return out+String(rest)
    }
    // Spaces and dots at the edges belong to the layout, not to the words.
    static func core(_ s:String)->(String,Range<String.Index>) {
        func edge(_ c:Character)->Bool {c.isWhitespace || c=="•"}
        guard let a = s.firstIndex(where:{!edge($0)}),let b = s.lastIndex(where:{!edge($0)}) else {return ("",s.startIndex..<s.startIndex)}
        let r = a..<s.index(after:b);return (String(s[r]),r)
    }
    static func english(_ p:String)->String? {
        let (k,r) = core(p);guard !k.isEmpty,let e = English.table[k] else {return nil}
        return String(p[..<r.lowerBound])+e+String(p[r.upperBound...])
    }
}
// The sign between whole and tenths.
var comma:String {Language.now == .polish ? ",":"."}
func tr(_ w:Words)->String {w.filled(Language.now == .polish ? w.pattern:Words.english(w.pattern) ?? w.pattern)}
// For names kept in data: a kind of file, a style, a colour. Unknown ones, like the user's own, stay as they are.
func trName(_ s:String)->String {Language.now == .polish ? s:Words.english(s) ?? s}
extension English {
    static func read(_ s:String)->[(String,String)] {
        s.split(separator:"\n").compactMap{l in l.range(of:" = ").map{(String(l[..<$0.lowerBound]),String(l[$0.upperBound...]))}}
    }
    static let table = Dictionary(read(PhoneEnglish.words)+read(words),uniquingKeysWith:{a,_ in a})
    private static let pieces:[(NSRegularExpression,String)] = (read(phrases)+read(PhoneEnglish.phrases)).sorted{$0.0.count>$1.0.count}.map{k,e in
        // Whole words only, and with a capital letter where the Polish one had it.
        (try! NSRegularExpression(pattern:"(?<![\\p{L}])"+NSRegularExpression.escapedPattern(for:k)+"(?![\\p{L}])"),NSRegularExpression.escapedTemplate(for:e))
    }
    // Lines of a proposal are put together from many small words. What stands in „” belongs to the user and stays.
    static func line(_ l:String)->String {
        guard Language.now == .english else {return l}
        var out = "",rest = l[...]
        func turn(_ s:Substring)->String {
            pieces.reduce(String(s).replacingOccurrences(of:"(?<=[0-9]),(?=[0-9])",with:".",options:.regularExpression)){t,p in p.0.stringByReplacingMatches(in:t,range:NSRange(t.startIndex...,in:t),withTemplate:p.1)}
        }
        while let a = rest.firstIndex(of:"„"),let b = rest[a...].firstIndex(of:"”") {
            out += turn(rest[..<a])+"“"+String(rest[rest.index(after:a)..<b])+"”";rest = rest[rest.index(after:b)...]
        }
        return out+turn(rest)
    }
    // Remarks meant for the assistant are written in Polish only. The user gets the meaning.
    static func remark(_ t:String)->String {
        guard Language.now == .english,t.range(of:"[ąćęłńóśźżĄĆĘŁŃÓŚŹŻ„]|\\b(Pole|Pola|Podaj|nie|Element|Strefa|najwyżej)\\b",options:.regularExpression) != nil else {return t}
        return "the assistant asked for something that is not possible. It has been told why and can try again."
    }
}
