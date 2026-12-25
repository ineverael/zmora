import Foundation
import Vision

// Plain words for what a picture shows, found on this computer. Only words from this list can reach the assistant.
enum Content {
    static let words:[(String,String)] = [
        ("bicycle","rower"),("cycling","jazda na rowerze"),("motorcycle","motocykl"),("car","samochód"),("helmet","kask"),
        ("road","droga"),("dirt_road","droga gruntowa"),("street","ulica"),("path","ścieżka"),("trail","szlak"),("bridge","most"),("railroad","tory"),
        ("cityscape","miasto"),("skyscraper","wieżowiec"),("building","budynek"),
        ("forest","las"),("tree","drzewa"),("grass","trawa"),("flower","kwiaty"),("mountain","góry"),("hill","wzgórze"),("snow","śnieg"),("sand","piasek"),("rocks","skały"),
        ("ocean","morze"),("beach","plaża"),("lake","jezioro"),("river","rzeka"),("waterfall","wodospad"),("underwater","pod wodą"),("boat","łódź"),
        ("sunset_sunrise","wschód lub zachód słońca"),("night_sky","nocne niebo"),("cloudy","chmury"),
        ("dog","pies"),("cat","kot"),("horse","koń"),("bird","ptak"),("food","jedzenie")]
    // Real roads next to a cyclist score low, wrong words stay well below this.
    static let least:Float = 0.35
    static func pick(_ sure:[String:Float])->[String] {
        Array(words.compactMap{(k,w) in (sure[k] ?? 0)>=least ? (sure[k]!,w):nil}.sorted{$0.0>$1.0}.prefix(6).map{$0.1})
    }
    // Only the moments at which the words become different.
    static func changes(_ all:[(Double,[String])])->[(Double,[String])] {
        var out:[(Double,[String])] = []
        for x in all where out.last.map({Set($0.1) != Set(x.1)}) ?? true {out.append(x)}
        return out
    }
    static func find(_ h:VNImageRequestHandler)->[String] {
        let r = VNClassifyImageRequest()
        try? h.perform([r])
        return pick(Dictionary((r.results ?? []).map{($0.identifier,$0.confidence)},uniquingKeysWith:max))
    }
}
