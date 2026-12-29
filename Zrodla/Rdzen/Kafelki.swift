import Foundation

// Colour as a row of steps, in the order in which they are really worked out. The user and the assistant see the same row.
enum Tile:String,Codable,CaseIterable {
    // The words are written in projects and used by the assistant.
    case source = "nagranie",white = "biel",light = "swiatlo",colours = "barwy",look = "wyglad"
    var title:String {["Nagranie","Biel","Światło","Barwy","Wygląd"][Tile.allCases.firstIndex(of:self)!]}
    static let numbers:[Tile:[WritableKeyPath<Grade,Double>]] = [.source:[\.quiet,\.quietColour],.white:[\.temperature,\.tint],.light:[\.exposure,\.contrast,\.highlights,\.shadows,\.haze],.colours:[\.saturation],.look:[\.vignette,\.grain,\.sharp]]
    // Which step a number belongs to.
    static func of(_ k:WritableKeyPath<Grade,Double>)->Tile {
        if k == \.lutAmount || k == \.vignetteSize || k == \.grainSize {return .look}
        return numbers.first{$0.value.contains(k)}?.key ?? .colours
    }
}
extension Grade {
    // Places in the picture come before all the rest in older projects, and after the colours of the whole picture in new ones.
    // One word, so more kinds of order may come later.
    enum Order:String,Codable {case after = "po barwach"}
    var late:Bool {order == .after || flow != nil}
    var shapes:Int {masks.reduce(0){$0+$1.areas.count}}
    // The row for this clip. Places are given by their numbers.
    enum Step:Hashable {case tile(Tile),place(Int)}
    var row:[Step] {
        if flow != nil {var k = -1;return [.tile(.source)]+moves.map{m in if let t = m.tile {return .tile(t)};k += 1;return .place(k)}+[.tile(.look)]}
        let places = masks.indices.map{Step.place($0)}
        // A clip without places will get them where new ones go.
        return late || masks.isEmpty ? [.tile(.source),.tile(.white),.tile(.light),.tile(.colours)]+places+[.tile(.look)]:earlyRow(places)
    }
    // Older order. A maker's table gives an ordinary picture first, and a profile takes white balance and exposure with it.
    private func earlyRow(_ places:[Step])->[Step] {
        profile != nil ? [.tile(.source),.tile(.white)]+places+[.tile(.light),.tile(.colours),.tile(.look)]:[.tile(.source)]+places+[.tile(.white),.tile(.light),.tile(.colours),.tile(.look)]
    }
    func works(_ t:Tile)->Bool {!(off ?? []).contains(t)}
    mutating func turn(_ t:Tile,_ on:Bool) {
        let all = Tile.allCases.filter{$0==t ? !on:!works($0)}
        off = all.isEmpty ? nil:all
    }
    // The same grade with one step set back to nothing.
    func without(_ t:Tile)->Grade {
        var g = self;let none = Grade()
        for k in Tile.numbers[t] ?? [] {g[keyPath:k] = none[keyPath:k]}
        switch t {
        case .source:g.profile = nil;g.inputLut = nil
        case .colours:g.lift = Wheel();g.gamma = Wheel();g.gain = Wheel();g.bands = [];g.master = [];g.red = [];g.green = [];g.blue = [];g.hues = nil
        case .look:g.lut = nil;g.lutAmount = 1;g.vignetteSize = 0.5;g.grainSize = 0.3
        default:break
        }
        return g
    }
    func holds(_ t:Tile)->Bool {without(t) != self}
    // What is really drawn: steps switched off do nothing. Places keep their numbers.
    var seen:Grade {
        var g = self
        for t in off ?? [] {g = g.without(t)}
        g.off = nil
        for i in g.masks.indices where g.masks[i].off {g.masks[i].grade = Grade()}
        return g
    }
    // The first place decides where all of them go. Places of older projects stay where they were.
    mutating func add(_ m:Mask) {
        if masks.isEmpty {order = .after}
        masks.append(m);if flow != nil {order = .after;flow!.append(.place);tidyFlow()}
    }
    mutating func drop(_ i:Int) {
        guard masks.indices.contains(i) else {return}
        if let p = position(.place(i)),flow != nil {flow!.remove(at:p)}
        masks.remove(at:i);if masks.isEmpty {order = nil};tidyFlow()
    }
    // Written with something that versions before 2.5 do not know.
    var recent:Bool {order != nil || off != nil || masks.count>4 || masks.contains{$0.recent}}
    var noisy:Bool {quiet>0 || quietColour>0}
    var hazy:Bool {haze != 0 || masks.contains{$0.grade.haze != 0}}
    // Parts of the newer order: the whole picture before the places, and what lies over them.
    var body:Grade {var g = plain;g.lut = nil;g.lutAmount = 1;return g}
    var coat:Grade {var g = Grade();g.lut = lut;g.lutAmount = lut==nil ? 1:lutAmount;return g}
}
extension Clip {
    var seeksPerson:Bool {show==nil && grades.contains{$0.masks.contains{$0.seeksPerson && !$0.off}}}
}
extension Clip {
    // Noise is really taken out somewhere in this clip. Photos shown together have no recording.
    var quieted:Bool {show==nil && grades.contains{$0.works(.source) && $0.noisy}}
}
extension Grade {
    // Written with something that versions with numbers up to 22 do not know.
    var free:Bool {flow != nil || exact != nil || masks.contains{$0.areas.contains{$0.kind == .path || $0.track != nil}}}
}
extension Project {
    var free:Bool {
        func on(_ c:Clip)->Bool {c.trails != nil || c.grades.contains{$0.free} || c.looks.contains{$0.tint.looks.contains{$0.free}}}
        func on(_ p:Project)->Bool {(p.clips+p.library+p.layers.map{$0.clip}).contains(where:on)}
        return on(self) || past.contains{on($0.was)}
    }
    // Written with noise taken out, also in versions of colour and in the history.
    var hushed:Bool {
        func on(_ c:Clip)->Bool {c.grades.contains{$0.noisy} || c.looks.contains{l in l.tint.looks.contains{$0.noisy}}}
        func on(_ p:Project)->Bool {(p.clips+p.library+p.layers.map{$0.clip}).contains(where:on)}
        return on(self) || past.contains{on($0.was)}
    }
    var tiled:Bool {
        func on(_ p:Project)->Bool {(p.clips+p.library+p.layers.map{$0.clip}).contains{$0.grade.recent || $0.gradeEnd?.recent==true || $0.looks.contains{$0.from.recent || $0.to?.recent==true}}}
        return on(self) || past.contains{on($0.was)}
    }
}
