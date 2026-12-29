import Foundation

@MainActor private final class Desk:AssistantHost {
    var project = Project(),framesAllowed = false,filtersOnCPU = false,proposalState:(id:UUID,state:Proposal.State)?,notes:[String] = []
    func reach() throws->Reach {throw Failure.message("Oś montażu jest pusta.")}
    func receive(_ p:Proposal) throws {}
    func log(_ t:String) {notes.append(t)}
}
// The assistant has to know everything it can do: one topic and one description for each type of change.
@MainActor func testSkills(_ dir:URL) async throws {
    let said = Assistant.guidance
    check(said.count<4000,"instrukcja mieści się w limicie: \(said.count)")
    for t in Topic.allCases {check(said.contains(t.rawValue),"instrukcja wymienia dział \(t.rawValue)");check(!t.title.isEmpty && !t.about.isEmpty && !t.rules.isEmpty && t.rules.allSatisfy{$0.count>20},"dział \(t.rawValue)")}
    for w in ["Zastosuj","wersja","zgod","od początku danego ujęcia","bez prośby","opis_dzialu","zasady_uzytkownika"] {check(said.contains(w),"instrukcja: \(w)")}
    // Types: the list given to the assistant, the catalogue and the code agree.
    let tools = Assistant.tools,names = tools.compactMap{$0["name"] as? String}
    func fields(_ n:String)->[String:Any] {((tools.first{$0["name"] as? String==n}!["inputSchema"] as! [String:Any])["properties"] as! [String:Any])}
    let change = (fields("zaproponuj_zmiany")["zmiany"] as! [String:Any])["items"] as! [String:Any],props = change["properties"] as! [String:Any],kind = props["typ"] as! [String:Any],types = kind["enum"] as! [String]
    check(types==Skills.types && Set(types).count==types.count,"każdy typ raz")
    check(Skills.all.allSatisfy{$0.text.count>5},"opisy typów");check(Set(Extra.types).isSubset(of:types),"nowsze typy w spisie \(Set(Extra.types).subtracting(types))")
    for t in types {check((kind["description"] as! String).contains(t+": "),"opis pola typ: \(t)")}
    for t in Topic.allCases {check(Skills.all.contains{$0.topic==t},"dział z typami \(t.rawValue)")}
    for t in ["transformacja","sciezka","wlacz_sciezke","zablokuj_sciezke","krzywa","przesun_zawartosc","przesun_ciecie","fragment_eksportu","dopasuj_muzyke"] {check(types.contains(t),"ścieżki: \(t)")}
    check(Skills.all.first{$0.type=="efekt"}!.text.contains("padaczką"),"ostrzeżenie o błyskach przy samym typie")
    // Every tool has a short description and a title in the conversation.
    for t in tools {let n = t["name"] as! String,d = t["description"] as! String;check(d.count<4000 && d.count>20,"opis narzędzia \(n): \(d.count)");check(Chat.title(n) != "Pracuję","tytuł narzędzia \(n)")}
    check(Set(names).count==names.count,"narzędzia bez powtórek")
    // The tool answers also with an empty timeline and with Zmora closed.
    let desk = Desk(),s = Assistant(host:desk)
    func text(_ r:[String:Any])->String {((r["content"] as? [[String:Any]])?.first?["text"] as? String) ?? ""}
    func bad(_ r:[String:Any])->Bool {r["isError"] as? Bool==true}
    var seen = Set<String>()
    for t in Topic.allCases {
        let r = await s.call("opis_dzialu",["dzial":t.rawValue]),d = try JSONSerialization.jsonObject(with:Data(text(r).utf8)) as! [String:Any],mine = d["typy_zmian"] as! [String:String]
        check(!bad(r) && (d["zasady"] as! [String])==t.rules && seen.isDisjoint(with:mine.keys),"dział \(t.rawValue)");seen.formUnion(mine.keys)
        check(text(Bridge.forward("opis_dzialu",["dzial":t.rawValue],to:NSTemporaryDirectory()+"nie-ma-\(getpid()).sock"))==text(r),"zamknięta Zmora: \(t.rawValue)")
    }
    check(seen==Set(types),"działy obejmują wszystkie typy")
    let mine = await s.call("opis_dzialu",["dzial":Skills.user]),told = try JSONSerialization.jsonObject(with:Data(text(mine).utf8)) as! [String:Any]
    check((told["tylko_uzytkownik"] as! [[String:String]]).count==Skills.reserved.count && said.contains(Skills.user) && text(Bridge.forward("opis_dzialu",["dzial":Skills.user],to:NSTemporaryDirectory()+"nie-ma-\(getpid()).sock"))==text(mine),"czego AI nie zrobi")
    let none = await s.call("opis_dzialu",["dzial":"pogoda"]),empty = await s.call("opis_dzialu",[:]);check(bad(none) && bad(empty) && text(none).contains("kolor"),"nieznany dział")
    check(bad(Bridge.forward("odczytaj_montaz",[:],to:NSTemporaryDirectory()+"nie-ma-\(getpid()).sock")),"reszta narzędzi chce otwartej Zmory")
    check(desk.notes.count>=Topic.allCases.count,"ostatnie działania")
    try testCovered()
    print("OK • spis możliwości: \(types.count) typów, \(Topic.allCases.count) działów, instrukcja \(said.count) znaków")
}
// Every button and switch of the program: which type of change does the same, what only the user does, or „okno” when it changes nothing in the film.
// A new one has to be put here, so the assistant never stays behind the program without anybody knowing.
private let everything = #"""
okno: Anuluj | Anuluj tworzenie | Asystent pyta o zasadę | Bez muzyki | Całość | Cały ten film | Co potrafi Zmora | Czekaj | Dalej | Gotowe | I   Od | Instrukcja obsługi | Instrukcja obsługi Zmory | Klikanie | Mierzę szum… | Montaż | Moje utwory | Nie | Nowa propozycja asystenta | O programie Zmora | O   Do | Obejrzyj przed i po… | Obejrzyj… | Odtwórz zaznaczenie | Odśwież | Otwórz… | Podgląd pod kursorem | Pokazuj przy każdym włączeniu | Pokaż | Pokaż mniej | Pokaż okno | Pokaż próbę | Pokaż to miejsce | Pokaż w Finderze | Pokaż wszystkie (\(list.count)) | Pokaż wybrane miejsce | Pomiń | Preset | Projekt | Przed i teraz… | Przejdź do kliknięcia | Przerwij | Przerwij i zamknij | Przypnij | Sprawdź fragmenty… | Sprawdź ponownie | Spróbuj ponownie | To ujęcie | Uchwyty | Uderzenia | Więcej… | Wróć | Wróć do montażu | Wstecz | Wszystkie | Wszystkie ujęcia | Wybrane ujęcie | Wyślij | Zacznij rozmowę | Zamknij | Zatrzymaj | Zaznacz wszystko | Zaznaczone | Żadne | Użyte na osi | Zapisz | Usuń | Zmień
decyzja: Zastosuj | Zastosuj część | Odrzuć
cofanie: Cofnij | Ponów | Przywróć kolor | Przywróć kolor sprzed tej zmiany | Przywróć kopię roboczą
eksport: Eksportuj… | Przerwij eksport | Dodaj też do Zdjęć | Muzyka z montażu
kasowanie: Przenieś do Kosza | Przenieś do Kosza… | Usuń pliki, których nie używa żaden projekt  • | Usuń też filmy, dźwięki i proxy, których nie używa inny projekt | Usuń z biblioteki
zgody: Pozwól szukać dźwięków w internecie | Pozwól wysyłać klatki | Otwórz Ustawienia systemowe | Poproś o dostęp do Zdjęć
konto: Kopiuj i otwórz Terminal | Kopiuj ustawienia połączenia | Mam abonament ChatGPT | Mam abonament Claude | Mam klucz API | Połączenie z asystentem | Połączenie… | Połącz… | Sprawdź | Usuń klucz \(c.talker.maker)… | Wskaż program… | Wyloguj | Wyloguj… | Zaloguj się kontem \(plan.account)
nagrywanie: Nagraj z Maca | Zakończ i zapisz | Zakończ i zmierz | Posłuchaj | Poproś AI o dopasowanie | Stukaj rytm | Zacznij od głowicy | Wyrównaj do tempa
import: Brak pliku. Wskaż… | Wskaż… | Dodaj muzykę do biblioteki | Importuj filmy i zdjęcia… | Importuj filmy, zdjęcia i muzykę | Importuj… | Jako ruchome filmy | Jako zdjęcia | Mój obraz… | Pobierz wybrane (\(m.chosen.count)) | Tabela od producenta… | Wczytaj .cube… | Wczytaj… | Wybierz filmy z dysku… | Z pliku… | Ze Zdjęć…
projekt: Nowy montaż… | Otwórz projekt… | Projekty i miejsce na dysku… | Spakuj z filmami… | Utwórz | Zapisz jako… | Zapisz projekt | Zapisz projekt jako… | Zapisz wszystko… | Zmień folder… | Zmień nazwę… | Wbuduj | Odłącz
modele: Dorysowywanie przez AI… | Pobierz model | Przenieś model do Kosza
wydajnosc: Renderuj do płynnego podglądu | Rozpocznij | Utwórz proxy… | Wstrzymaj | Wznów
listy: Usuń tę wersję | Usuń z listy… | Usuń… | Zapisz jako preset | Zapisz montaż jako preset… | Zapisz w moich utworach
zasady: Usuń zasadę | Zapamiętaj
notatka: Dopisz | Usuń notatkę | Zapomnij odrzucone
kolor: Brak | Dodaj punkt | Usuń punkt | Dokładne jasności | Gotowe krzywe | Kopiuj | Wklej | Pipeta bieli | Tabela | Użyj \(p.title) | Dobierz | Wszędzie | Zeruj | Zmiana koloru w ujęciu | Przesuń niżej | Przesuń wyżej | Zwykła kolejność | Dodaj miejsce | Skóra | Pipeta | Odwróć całość | Odwróć kształt | Usuń kształt | Usuń miejsce razem z jego korekcją | Zmień nazwę miejsca | Cofnij punkt | Obrysuj od nowa | Popraw od tego miejsca | Tylko przesuń | Wszędzie prosto | Wszędzie łuki | Wyczyść
zapisz_wersje: Zapisz wersję…
wyrownaj_jasnosc: Wyrównaj skaczącą jasność
podmien_niebo: Idzie za kamerą | Na zaznaczone ujęcia | Odbij w poziomie | Wymień niebo
dopasuj_kolor: To jest wzór | Ustaw jako wzór
grupa_koloru: Dodaj do „\(t.name)” | Grupa | Zmień nazwę grupy | Tylko na osobie
usun_z_grupy: Rozwiąż
styl: Na cały film
zapisz_styl: Zapisz i przenieś wygląd do stylu | Zapisz jako styl…
format: Ustawienia projektu…
klatki_filmu: \(n) kl./s | \(s.project.fps) kl./s | Dopasuj do filmów | Dopasuj do pierwszych filmów
kadr: Cały kadr | Na osobę | Powolny najazd | Powolny odjazd | Ruch kadru w ujęciu | Różny ruch na wszystkich zdjęciach
transformacja: Odbicie lustrzane
sciezka: Na główną ścieżkę | Na ścieżkę wyżej | Niżej | Wyżej | Q   Jako przebitkę | Ścieżka niżej | Ścieżka wyżej
podzial: Nad ujęciem \(s.index+1) | Podziel ekran | Podziel ekran… | Wybierz film
usun_podzial: Zabierz z osi
fragment_eksportu: Do głowicy | Od głowicy
ustawienia_eksportu: 10 bitów, łagodniejsze przejścia na niebie | Jasne światła na ekranach HDR (HLG) | Równa głośność, jak na Instagramie i YouTube
dodaj: Dodaj | E   Dodaj do osi
potnij: Cięcie | Podziel
brzegi: I   Ustaw początek | O   Ustaw koniec
powiel: Powiel
usun_ujecie: Usuń z osi | Wytnij
predkosc: Zmiana prędkości w ujęciu
plynnie: Dorób klatki | Płynne zwolnienie
rozmycie: Rozmycie | Ustaw środek na osobie | Zmiana pędu w ujęciu
znacznik: M   Znacznik
dzwiek: Wycisz | Włącz dźwięk
odlacz_dzwiek: Odłącz dźwięk
dodaj_muzyke: Dodaj na oś przy głowicy | Muzyka…
dopasuj_muzyke: Dopasuj do długości filmu
tylko_do_montazu: Tylko do montażu
metronom: Metronom | Rytm…
napis: Bez animacji | Napis | Napis   ⌘T | Przypnij tutaj | Taki wygląd we wszystkich napisach | Za osobą | Złoty kolor | Łagodne pojawianie i znikanie
usun_napis: Usuń napis
napisy_srt: Napisy z pliku SRT… | Wczytaj napisy SRT…
przejscie: Takie przejście wszędzie
pasy: Dodaj pasy kinowe | Pasy kinowe | Pasy na tę przebitkę
usun_pasy: Usuń pasy
sledzenie: Kadr jedzie za obiektem | Stoi w miejscu | Usuń ślad | Własny ślad, zacznij tutaj | Za obiektem ujęcia | Śledź dalej | Śledź osobę | Śledź to miejsce | Środek pędu idzie za obiektem | Zaznacz obiekt
stabilizacja: Licz drgania z obrazu | Przywróć ustawienia | Usuwaj falowanie obrazu | Z żyroskopu kamery
usun_obiekt: Tło | Usuń obiekt | Wskaż ponownie
cofnij_usuniecie: Przywróć obiekt
efekt: Dodaj tutaj | Te same efekty wszędzie | W rytm
usun_efekt: Usuń wszystkie efekty
uloz_presetem: Dźwięki na cięciach | Inne ujęcia | Presety… | Ruch napisów | Ułóż film
"""#
func testCovered() throws {
    let folder = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Zrodla"),known = Set(Skills.types),mine = Set(Skills.reserved.map{$0.id})
    check(Skills.reserved.allSatisfy{$0.what.count>5 && $0.why.count>10 && $0.place.count>5} && mine.count==Skills.reserved.count && mine.isDisjoint(with:known),"co robi użytkownik")
    var home:[String:String] = [:]
    for l in everything.split(separator:"\n") {
        let i = l.range(of:": ")!,to = String(l[..<i.lowerBound]);check(to=="okno" || known.contains(to) || mine.contains(to),"nieznany cel \(to)")
        for t in l[i.upperBound...].components(separatedBy:" | ") {check(home[t]==nil,"dwa razy \(t)");home[t] = to}
    }
    let word = #"tr\("((?:[^"\\]|\\.)+)"\)"#
    let shapes = try [#"(?:Button|Toggle|Menu)\((?:[A-Za-z.!?= ]+ \? )?"#+word+#"(?:\s*:\s*"#+word+")?",#"Button\{[^\n]{0,200}?\} ?label:\{[^\n]{0,60}?"#+word].map{try NSRegularExpression(pattern:$0)}
    var seen = Set<String>()
    for f in try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil) where f.pathExtension=="swift" {
        let s = try String(contentsOf:f,encoding:.utf8) as NSString
        for r in shapes {for m in r.matches(in:s as String,range:NSRange(location:0,length:s.length)) {for k in 1..<m.numberOfRanges where m.range(at:k).location != NSNotFound {seen.insert(s.substring(with:m.range(at:k)).trimmingCharacters(in:.whitespaces))}}}
    }
    let lost = seen.subtracting(home.keys).sorted(),old = Set(home.keys).subtracting(seen).sorted()
    check(seen.count>250,"przyciski programu \(seen.count)")
    check(lost.isEmpty,"funkcje programu, o których AI nic nie wie. Dodaj typ zmiany albo wpis „robi to użytkownik”: \(lost)");check(old.isEmpty,"tych przycisków już nie ma: \(old)")
    print("OK • funkcje programu: \(seen.count), każda ma typ zmiany albo powód, dlaczego robi ją użytkownik")
}
