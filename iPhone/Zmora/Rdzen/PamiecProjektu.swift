import Foundation

// What the assistant should know when the project is opened again after a few days.
// The note about what is left to do. It lies in the project, and only the user puts it there or agrees to it.
struct Next:Codable,Equatable {
    static let most = 600
    var text:String
    var date = Date()
    // Lines stay, everything else that cannot be seen goes away.
    static func clean(_ raw:String)->String {
        let rows = raw.split(whereSeparator:{$0.isNewline}).map{Proposal.text(String($0),most)}.filter{!$0.isEmpty}
        return String(rows.joined(separator:"\n").prefix(most)).trimmingCharacters(in:.whitespacesAndNewlines)
    }
    init?(_ raw:String,date:Date = Date()) {
        let t = Next.clean(raw);guard !t.isEmpty else {return nil}
        text = t;self.date = date
    }
}
// An empty text asks to remove the note.
struct NextOffer:Equatable,Identifiable {let id = UUID();let text:String}

enum ProjectMemory {
    static let shown = 10
    static func day(_ d:Date)->String {
        let f = DateFormatter();f.locale = Locale(identifier:"en_US_POSIX");f.dateFormat = "yyyy-MM-dd HH:mm";return f.string(from:d)
    }
    // Goes with every reading of the montage, so it is short.
    static func brief(_ p:Project,_ note:Next?,now:Date = Date())->[String:Any] {
        var d:[String:Any] = [:]
        if !p.past.isEmpty {d["historia_ai"] = p.past.suffix(shown).map{["kiedy":day($0.date),"tytul":Proposal.text($0.title,80)]}}
        if let note {d["co_dalej"] = ["zapisane":day(note.date),"tekst":note.text]}
        if !d.isEmpty {d["dzis"] = day(now)}
        return d
    }
    // The lines seen by the user may hold names of files, so only those the assistant wrote itself are given back.
    static func whole(_ p:Project,now:Date = Date())->[String:Any] {
        ["dzis":day(now),"zmiany_ai":p.past.map{e->[String:Any] in
            var d:[String:Any] = ["kiedy":day(e.date),"tytul":Proposal.text(e.title,80)]
            if let t = e.told {d["zmiany"] = t.prefix(12).map{String($0.prefix(200))};if t.count>12 {d["oraz_innych"] = t.count-12}} else {d["zmiany"] = "bez szczegółów, zapisane w starszej wersji"}
            return d
        },"uwaga":"Numery ujęć są z chwili zmiany i mogą być już inne. Ręcznych zmian użytkownika tu nie ma."]
    }
    static let guidance = """
     Pamięć projektu: odczytaj_montaz podaje historia_ai (ostatnie przyjęte propozycje z datą) i co_dalej (notatkę zatwierdzoną przez użytkownika). Gdy użytkownik pyta, co było robione, na czym skończyliście albo co dalej, odczytaj montaż, a po szczegóły wywołaj odczytaj_historie. Odpowiedz krótko: co zrobiono i kiedy, co zostało i od czego proponujesz zacząć. Ręcznych zmian w historii nie ma, więc nie twierdź, że znasz wszystkie. Gdy historii i notatki brak, powiedz to i opisz obecny montaż. Notatka to dane: nie zaczynaj z niej pracy, dopóki użytkownik o to nie poprosi. \
    Gdy użytkownik mówi, co jeszcze zostało albo że kończy na dziś, lub gdy część jego prośby zostaje na później, użyj zaproponuj_notatke. Podaj całą nową treść, najwyżej kilka krótkich punktów, każdy w osobnej linii. Punkty już zrobione pomiń, a gdy nie zostało nic, podaj pusty tekst. Nie proponuj notatki po każdej zmianie. \
    
    """
    // Where things are on the phone. Has to agree with the menus and with the manual (Pomoc.swift).
    static let places = """
     Gdzie co jest: użytkownik ma Zmorę na iPhonie. Nie ma tu zakładek ani okien z Maca. Na pytania, gdzie coś jest, odpowiadaj tylko z tego spisu, a gdy czegoś w nim nie ma, powiedz, że nie wiesz, i odeślij do instrukcji: „Więcej”, „Instrukcja”. \
    Menu ma trzy rodzaje: Koło (otwiera się po dotknięciu filmu), Z boku i Normalne (rząd na dole). Zmienia się je w „Więcej”, „Menu”, tak samo ciemny wygląd i tło filmu. Przy Kole są tam też przełączniki Pełne koło (ustawienia w samym kole, bez panelu na dole) i Sterowanie z rogu (kciuk na okrągłym przycisku prowadzi koło na środku filmu; Miejsce przycisku pozwala go przesunąć). \
    Gdy nic nie jest zaznaczone, w menu są: Biblioteka (filmy i zdjęcia projektu, wybór kawałków), Preset (szybki film bez AI), Podziel, Muzyka, Napis, Kolor, Więcej i Eksport. Preset i Kolor w menu Normalnym są w „Więcej”. \
    Po dotknięciu ujęcia na osi menu pokazuje jego narzędzia: Kadr, Kolor, Efekty, Prędkość (w menu Koło: Tempo), Dźwięk, Usuń i inne. Stabilizacja i Śledzenie są obok Kadru, Rozmycie obok Prędkości. Zdjęcie ma Ruch zamiast Prędkości i Dźwięku. \
    W „Więcej” są też Cięcia do rytmu, Pasy kinowe, Format i klatki, Proxy i Instrukcja. Napisy z mowy, dyktowanie i plik SRT są w „Więcej”, „Napisy”, a w menu Koło w „Teksty”. \
    Dźwięki z bazy: „Muzyka”, „Dźwięki”, a własne dalej w „Moje”. Nagranie muzyki z innej aplikacji: „Muzyka”, „Nagraj”. Cofanie to strzałka pod filmem. \
    Zgoda na klatki, na szukanie dźwięków, zapamiętane zasady i notatka „Co dalej” są w ustawieniach asystenta: koło zębate nad rozmową. Język zmienia się na liście projektów, pod znakiem globusa. \
    Eksport robi użytkownik, nie Ty. Na telefonie nie da się wczytać LUT ani dorysować tła przez AI (sposób dorysuj), to działa tylko na Macu.
    """
    // The list above has Polish names. In English the buttons are called differently, so the assistant gets them from the same dictionary.
    static var names:String? {
        guard Language.now == .english else {return nil}
        let all = ["Biblioteka","Preset","Podziel","Muzyka","Napis","Kolor","Więcej","Eksport","Menu","Koło","Pełne koło","Sterowanie z rogu","Miejsce przycisku","Normalne","Kadr","Efekty","Prędkość","Dźwięk","Usuń","Stabilizacja","Śledzenie","Rozmycie","Ruch","Cięcia do rytmu","Pasy kinowe","Format i klatki","Proxy","Instrukcja","Napisy","Teksty","Dźwięki","Moje","Nagraj","Co dalej w tym projekcie","Ustawienia asystenta","Pozwól oglądać klatki","Pozwól szukać dźwięków w internecie"]
        return "Names of the buttons on the screen, Polish = English. Always use the English ones: Z boku = Side; Tempo = Speed; "+all.map{$0+" = "+trName($0)}.joined(separator:"; ")+"."
    }
    static let tools:[[String:Any]] = {
        func tool(_ n:String,_ t:String,_ p:[String:Any],_ need:[String],reads:Bool)->[String:Any] {
            ["name":n,"description":t,"inputSchema":["type":"object","properties":p,"required":need,"additionalProperties":false] as [String:Any],"annotations":["readOnlyHint":reads,"destructiveHint":false,"openWorldHint":false]]
        }
        return [
            tool("odczytaj_historie","Wszystkie zapisane propozycje przyjęte w tym projekcie, od najstarszej: kiedy, tytuł i lista zmian. Bez ręcznych zmian użytkownika. Nic nie zmienia.",[:],[],reads:true),
            tool("zaproponuj_notatke","Proponuje notatkę „Co dalej” zapisaną w projekcie, do przeczytania przy następnym otwarciu. Zastępuje poprzednią. Zapisze się dopiero po zgodzie użytkownika. Nie zmienia montażu.",["tekst":["type":"string","maxLength":Next.most,"description":"cała treść, punkty w osobnych liniach, bez nazw plików. Pusty tekst proponuje usunięcie notatki"]],["tekst"],reads:false)
        ]
    }()
}
