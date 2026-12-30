import SwiftUI

// The manual, in the same shape as on the Mac: chapters, short entries, a picture and one example.
struct Chapter:Identifiable {
    struct Entry:Identifiable {
        let icon:String?,name:String,text:String
        var id:String {name}
        init(_ icon:String?,_ name:String,_ text:String) {self.icon = icon;self.name = name;self.text = text}
    }
    let id:String,title:String,lead:String
    var steps:[Entry] = []
    var picture:String?,caption = ""
    var entries:[Entry] = []
    var example:String?
}
extension Chapter {
    static var all:[Chapter] {Language.now == .english ? english:polish}
    static let polish:[Chapter] = [
        Chapter(id:"Start",title:"Pierwszy film w 5 minut",lead:"Tyle wystarczy, żeby zmontować i zapisać krótki film. Resztę czytaj, gdy czegoś potrzebujesz.",steps:[
            .init(nil,"Zrób projekt","Dotknij „Nowy projekt” i wybierz kształt filmu. Na rolkę wybierz 9:16."),
            .init(nil,"Wybierz filmy i zdjęcia","Trafią do biblioteki projektu. Oryginały w Zdjęciach zostają bez zmian."),
            .init(nil,"Ułóż je na osi","Dotknij „Dodaj wszystko” albo dodawaj je po jednym."),
            .init(nil,"Skróć ujęcia","Dotknij ujęcia i przesuń jego miedziany brzeg."),
            .init(nil,"Dodaj muzykę","Dotknij nuty w menu i wybierz plik albo film, z którego wziąć dźwięk."),
            .init(nil,"Zapisz film","Dotknij „Eksport” w menu. Gotowy film trafi do Zdjęć.")
        ],picture:"pomoc-ekran",caption:"Film, menu pod kciukiem i oś czasu",entries:[
            .init("arrow.uturn.backward","Nic nie zepsujesz","Strzałka w lewo cofa każdą zmianę. Projekt zapisuje się sam.")
        ]),
        Chapter(id:"Menu",title:"Trzy rodzaje menu",lead:"Wybierz to, które Ci pasuje: „Więcej”, potem „Menu”. Po dotknięciu ujęcia, napisu albo muzyki każde pokazuje to, co do nich pasuje.",picture:"pomoc-narzedzia",caption:"Menu „Z boku”: nazwy widać, gdy przytrzymasz kciuk",entries:[
            .init("circle.hexagongrid","Koło","Dotknij filmu, a menu otworzy się pod palcem. Dotknięcie obok albo na środku zamyka koło i odznacza ujęcie. Otworzy je też miedziany znak w rogu."),
            .init("playpause","Środek koła","Gdy ujęcie jest zaznaczone, u góry środka jest odtwarzanie i pauza. Dotknij niżej, żeby zamknąć koło. Dwa szybkie dotknięcia przechodzą do następnego ujęcia, a koło zostaje otwarte. Gdy film gra, z koła zostaje sam przygaszony środek. Po pauzie pola wracają."),
            .init("square.split.2x1","Przed i po","Przytrzymaj środek koła albo okrągły przycisk przez sekundę. Koło zniknie, a film pokaże się na zmianę bez kolorów i efektów oraz z nimi, po 2 sekundy. Puść palec, żeby wrócić."),
            .init("hand.point.up.left","Koło jednym ruchem","Przytrzymaj film, zjedź na narzędzie i puść palec. Pola z dalszym ciągiem otwierają drugi krąg."),
            .init("hand.draw","Bez odrywania kciuka","Zatrzymaj palec na polu na pół sekundy, a menu przejdzie dalej. „Usuń”, „Podziel” i „Eksport” działają dopiero po puszczeniu palca."),
            .init("dial.medium","Pełne koło","Włącz je w „Więcej”, „Menu”. Prawie wszystko ustawisz wtedy w samym kole: wybierz narzędzie i kręć palcem, żeby zmienić wartość. Środek koła cofa do narzędzi. Podział ekranu, śledzenie, usuwanie obiektu i rytm dalej otwierają panel."),
            .init("dot.circle.and.hand.point.up.left.fill","Sterowanie z rogu","Włącz je w „Więcej”, „Menu”. Na styku obrazu i osi czasu pojawi się okrągły przycisk. „Miejsce przycisku” pozwala przesunąć go tam, gdzie masz kciuk. Działa jak gładzik: przesuwaj po nim kciuk, a kropka pójdzie po kole na środku filmu. Gdy oderwiesz kciuk, kropka czeka tam, gdzie była. Samo najechanie tylko pokazuje podgląd, a stuknięcie zatwierdza. Stuknięty kafelek trzyma swój drugi krąg, więc możesz iść do niego najkrótszą drogą. Wartość na zegarze kręcisz od razu, a stuknięcie ją zatwierdza i puszcza kropkę dalej. Najedź na środek i stuknij, żeby się cofnąć albo zamknąć koło."),
            .init("sidebar.right","Z boku","Znaki są przy brzegu filmu. Dotknij znaku albo przytrzymaj i zjedź kciukiem na nazwę. AI jest pierwsze, „Eksport” ostatni. Odsuń menu do brzegu ekranu, żeby je schować."),
            .init("rectangle.bottomthird.inset.filled","Normalne","Narzędzia są w rzędzie na dole ekranu."),
            .init("slider.horizontal.3","Panel narzędzia","Otwiera się na dole ekranu. Zakładki u góry przełączają narzędzia ujęcia. Dotknij liczby przy suwaku, żeby wrócić do zwykłej wartości."),
            .init("rectangle.split.2x1","Porównanie","Znak obok zakładek „Kolor” i „Efekty”: przytrzymaj, żeby zobaczyć film bez zmian, albo dotknij, żeby podzielić obraz na pół."),
            .init("sparkle","Szkło","Suwak „Szkło” zmienia przezroczystość menu i paneli. Na samym początku szkła nie ma. Koło ma dwa osobne: „Szkło koła” i „Szkło paneli”."),
            .init("hand.point.left","Ręka i wielkość","Koło i menu z boku ustawisz pod lewą albo prawą rękę. Koło ma trzy wielkości."),
            .init("circle.lefthalf.filled","Wygląd i tło filmu","W „Więcej”, „Menu” włączysz ciemny wygląd. Tło obok filmu może być jasne, szare albo czarne."),
            .init("iphone.radiowaves.left.and.right","Wibracje i dźwięk","W „Więcej”, „Menu” wybierz siłę wibracji i głośność kliknięć. Dźwięk na początku jest wyłączony."),
            .init("ellipsis","Miedziany znak","Znaczy, że coś w tym narzędziu zmieniono.")
        ],example:"Rozjaśnij ujęcie kołem: dotknij ujęcia na osi, wybierz „Kolor”, potem „Światło” i przesuń „Ekspozycja” w prawo."),
        Chapter(id:"Biblioteka",title:"Biblioteka",lead:"Tu czekają wszystkie filmy i zdjęcia projektu. Obejrzyj je i wybierz, co wejdzie do montażu.",picture:"pomoc-biblioteka",caption:"Podgląd, wybrany kawałek i filmy projektu",entries:[
            .init("play.fill","Podgląd","Dotknij filmu na dole, a potem obrazu, żeby go odtworzyć. Kreskę na pasku przesuniesz palcem."),
            .init("scissors","Kawałki","Przesuń miedziane brzegi paska, a powstanie kawałek. „+ Kawałek” dodaje następny z tego samego filmu."),
            .init("plus.rectangle.on.rectangle","Dodaj na oś","Wybrany film albo kawałek staje na końcu montażu. „Dodaj wszystko” i „Kawałki” dodają resztę naraz."),
            .init("checkmark.circle","Co już jest na osi","Film na osi ma znaczek, a użyte miejsca mają pod paskiem miedzianą kreskę."),
            .init("sparkles","Najlepsze momenty","AI wybiera kawałki za Ciebie. Napisz, na czym Ci zależy, i wybierz długość. Klatki zobaczy tylko za Twoją zgodą."),
            .init("film.stack","Powrót do biblioteki","Znak „Biblioteka” jest w menu, gdy nic nie jest zaznaczone."),
            .init("photo","Zdjęcia","Dodasz je tak samo jak filmy. Na osi zdjęcie jest zwykłym ujęciem: możesz je skrócić, wydłużyć i pokolorować."),
            .init("livephoto","Live Photos","Zmora zapyta, czy wziąć z nich krótki film, czy samo zdjęcie.")
        ],example:"Długi lot dronem: zaznacz trzy dobre miejsca jako kawałki i dotknij „Kawałki (3)”. Reszta nagrania nie trafi na oś."),
        Chapter(id:"Presety",title:"Presety",lead:"Wybierz rodzaj filmu, a Zmora znajdzie dobre miejsca w Twoich nagraniach, potnie je i ułoży na osi. Działa bez internetu i bez AI.",entries:[
            .init("movieclapper","Skąd wziąć","„Preset” jest w bibliotece i w menu. Dotykaj kart i oglądaj podgląd z własnych filmów. „Ułóż film” wstawia go na oś."),
            .init("bicycle","FPV, Zjazd, Drop, Sport","Szybkie. „Zjazd” ma długie ujęcia i tylko lekkie rozmycie, więc trasę dobrze widać. „Drop” zaczyna spokojnie i wybucha razem z muzyką."),
            .init("film","Kinowy, Zwiastun, Spokojny","Wolniejsze, z przenikaniem albo ściemnieniem. „Kinowy” i „Zwiastun” mają pasy."),
            .init("house","Rolka, Podróż, Rodzinny","„Podróż” i „Rodzinny” trzymają kolejność filmów z biblioteki. „Rodzinny” szuka ujęć z ludźmi i zostawia cicho ich dźwięk."),
            .init("rectangle.split.2x1","Przed i po","Dzieli ekran między dwa filmy: pierwszy i drugi z biblioteki. Następne pary idą dalej."),
            .init("rectangle.split.3x1","Trzy ekrany","Trzy ujęcia naraz: w pionie jedno pod drugim, w poziomie obok siebie. Gdy masz mniej filmów, bierze różne miejsca z tych samych. Linie między nimi mogą być białe albo czarne."),
            .init("photo.on.rectangle","Pokaz, Szybki pokaz, Wspomnienia, Album","Do zdjęć. Kadr omija ucinanie twarzy. „Album” pokazuje po dwa lub trzy zdjęcia naraz. Możesz do nich dodać filmy."),
            .init("photo.stack","Zdjęcia: co się z nimi dzieje","Od dwóch zdjęć. „Mieszane” zmienia sposób co kilka taktów, a „Seria” trafia w najmocniejsze miejsce muzyki. „Uderzenie”: mocne wejścia i błyski. „Stos”: zdjęcia wskakują jedno na drugie. „Seria”: szybko jedno po drugim. „Siatka”: kilka pól naraz. „Odbitki”: spadają na stół. „Zdjęcie w zdjęciu”: kamera się cofa. „Taśma”: przesuwa się jak film w aparacie. „Pojedynczo”: spokojnie, z lekkim ruchem."),
            .init("camera.shutter.button","Stop-klatka","Film staje z błyskiem jak przy robieniu zdjęcia i rusza dalej."),
            .init("photo","Ile zdjęć","Gdy w bibliotece są filmy i zdjęcia, w „Dodatkach” dotykaj „Ile zdjęć”, żeby zmienić na „Więcej zdjęć” albo „Mniej zdjęć”. Zdjęcia wejdą też do pozostałych presetów."),
            .init("camera.filters","Wygląd","Kolor wybierasz osobno, więc możesz połączyć „FPV” z wyglądem „Noc”."),
            .init("slider.horizontal.3","Dodatki","Włącz albo wyłącz ruch napisów, dźwięki na przejściach, rozmycie i proxy. Podgląd od razu pokazuje różnicę."),
            .init("music.note","Muzyka","Wybierz ją przed ułożeniem, a cięcia trafią w rytm. „Nagraj” łapie utwór z innej aplikacji. Nagranie służy tylko do montażu, chyba że zmienisz to w ustawieniach muzyki."),
            .init("clock","Długość i tempo","Wybierz gotową długość albo ustaw własną suwakiem, a przyciskami − i + popraw ją co do sekundy. Z muzyką film kończy się na uderzeniu, więc może wyjść odrobinę krótszy albo dłuższy. Nie będzie dłuższy od muzyki. „Szybciej” skraca ujęcia, „Spokojniej” je wydłuża."),
            .init("hand.draw","Pasek cięć","Każdy kolor to inny film albo zdjęcie, kreski nad nimi to uderzenia. W „Drop” przesuń biały znacznik tam, gdzie muzyka ma wybuchnąć."),
            .init("shuffle","Inne ujęcia","Te same cięcia, ale z innymi miejscami nagrań. Strzałka w lewo wraca do poprzednich."),
            .init("star","Zapisz jako preset","Zapamiętuje cięcia, kolor i ruch z Twojego montażu. Filmów i muzyki nie zapisuje.")
        ],example:"Zjazd na rowerze: dodaj nagrania, dotknij „Preset”, wybierz „Zjazd”, w „Muzyka” dotknij „Nagraj” i puść utwór w innej aplikacji. Potem „Ułóż film”."),
        Chapter(id:"Oś czasu",title:"Oś czasu i cięcie",lead:"Ujęcia stoją jedno za drugim, bez przerw. Pionowa kreska pokazuje miejsce, które widzisz na podglądzie.",entries:[
            .init("hand.draw","Przewijanie","Przesuwaj oś palcem. Dwoma palcami ją rozciągniesz lub ściśniesz."),
            .init("arrow.left.and.right.square","Cały film","Pokazuje całą oś naraz. Drugie dotknięcie wraca."),
            .init("scissors","Podziel","Przecina ujęcie w miejscu kreski."),
            .init("arrow.right.to.line","Początek i koniec tutaj","Ucina ujęcie dokładnie przy kresce."),
            .init("arrow.left","Kolejność","Przytrzymaj ujęcie i przenieś je. Możesz też użyć „W lewo” i „W prawo”."),
            .init("plus.square.on.square","Powiel i Usuń","Kopia staje zaraz za ujęciem. Usunięte ujęcie wróci po cofnięciu.")
        ],example:"Jazda jest za długa: ustaw kreskę tam, gdzie robi się nudno, i dotknij „Podziel”. Zrób to samo tam, gdzie znów jest ciekawie. Potem usuń środkowy kawałek."),
        Chapter(id:"Kadr i ruch",title:"Kadr, ruch i prędkość",lead:"Dotknij ujęcia, a w menu pojawią się jego narzędzia. Przesuń palcem po znakach, żeby zobaczyć wszystkie.",entries:[
            .init("crop","Kadr","Przesuń obraz palcem na podglądzie, dwoma palcami go powiększ. „Na osobę” sama szuka człowieka. „Powolny najazd” ożywia spokojne ujęcia."),
            .init("arrow.up.left.and.down.right.magnifyingglass","Ruch zdjęcia","Zdjęcie może się przybliżać, oddalać albo przesuwać. Ustawisz rodzaj ruchu i jego siłę. Gdy ujęcie to grupa zdjęć z presetu, zmienisz tu jej rodzaj, na przykład „Stos” na „Odbitki”."),
            .init("gauge.with.needle","Prędkość","Od 0,25× do 4×, stała albo zmienna. „Płynne zwolnienie” dorabia brakujące klatki."),
            .init("wind","Rozmycie","„Smuga” rozmywa to, co się rusza. Najlepiej widać ją na przyspieszonych ujęciach. „Pęd” rozciąga brzegi obrazu, jak przy dużej szybkości."),
            .init("camera.metering.center.weighted","Stabilizacja","Uspokaja drgania kamery i lekko przybliża obraz."),
            .init("person.and.background.dotted","Śledzenie","Zaznacz osobę albo obiekt, a kadr pójdzie za nim. Obraz musi być większy od kadru."),
            .init("eraser","Usuń obiekt","Obrysuj obiekt razem z cieniem i dotknij „Pokaż próbę”. Zmora powie, czy wynik będzie dobry. Najlepiej wychodzą małe rzeczy na spokojnym tle. Ujęcie może mieć najwyżej 2 minuty.")
        ],example:"Dynamiczny zjazd: „Prędkość”, potem „Zmienna”, na początku 1×, na końcu 3×. Następne ujęcie zwolnij do 0,5×."),
        Chapter(id:"Kolor",title:"Kolor",lead:"Wybierz gotowy styl albo popraw obraz sam. „Kolor” działa na zaznaczone ujęcie, a bez zaznaczenia na to pod kreską.",picture:"pomoc-kolor",caption:"Każdy styl widać na Twoim filmie",entries:[
            .init("camera.filters","Style","Przesuwaj palec po liście, a film od razu się zmienia. Potem ustaw siłę stylu."),
            .init("slider.horizontal.3","Światło i barwy","Ekspozycja rozjaśnia lub przyciemnia. Są też kontrast, światła, cienie, temperatura, odcień i nasycenie."),
            .init("square.on.square","Na cały film","Przenosi styl i ustawienia koloru na wszystkie ujęcia."),
            .init("circle.lefthalf.filled","Nagranie w LOG","Dla szarych nagrań z iPhone'a lub drona. Wybierz swój profil, a kolory wrócą.")
        ],example:"Ujęcia z różnych dni: najpierw wyrównaj ekspozycję i temperaturę, dopiero potem daj jeden styl na cały film."),
        Chapter(id:"Efekty",title:"Efekty",lead:"Dotknij ujęcia i wybierz „Efekty”. Dotknięcie efektu dodaje go od razu, a film pokazuje go w ruchu. Drugie dotknięcie wybiera go do ustawienia, „Wyłącz” usuwa. Jedno ujęcie może ich mieć do sześciu.",picture:"pomoc-efekty",caption:"Deszcz dodany do ujęcia",entries:[
            .init("cloud.snow","Pogoda","Śnieg, deszcz, mgła, błyskawica i promienie światła."),
            .init("waveform.path","Ruch","Trzęsienie kamery, szybki najazd i uderzenie obrazu."),
            .init("bolt","Akcenty","Błysk, glitch, stroboskop, negatyw i echo ruchu."),
            .init("film","Styl","Stary film, komiks, piksele, kalejdoskop i lustro. Chmura punktów zamienia obraz w świecące drobinki na czerni, najlepiej wygląda przy wyraźnym obiekcie na tle nieba. Kolorowe ASCII rysuje obraz literami, a siła zmienia ich wielkość. Rentgen pokazuje obraz jak zimną, świecącą kliszę, a Rentgen osoby tylko człowieka. Gdy telefon nie znajdzie osoby, obraz zostaje bez zmian. „Miganie” włącza i wyłącza rentgen do trzech razy na sekundę, a „Siła migania” mówi, jak mocno gaśnie."),
            .init("hand.tap","Tutaj i Do rytmu","Niektóre efekty możesz ustawić w wybranym miejscu: „Tutaj” znaczy przy kresce, „Do rytmu” w uderzeniach muzyki."),
            .init("timeline.selection","Efekty na osi","Każdy efekt ma swój fioletowy pasek pod ujęciami. Dotknij go, żeby go ustawić albo usunąć. Przeciągnij brzeg, żeby trwał krócej, dłużej albo przez kilka ujęć. Przytrzymaj i przesuń, żeby zaczął się gdzie indziej."),
            .init("sparkles","Dużo efektów","Gdy efektów jest więcej niż trzy, zwijają się w jeden pasek „Efekty”. Dotknij go, żeby je rozwinąć albo zwinąć."),
            .init("square.on.square","Na cały film","Daje ten sam efekt wszystkim ujęciom.")
        ],example:"Mocne wejście refrenu: ustaw kreskę na uderzeniu, włącz „Błysk” i dotknij „Tutaj”."),
        Chapter(id:"Dźwięk",title:"Dźwięk, muzyka i rytm",lead:"Dotknij ujęcia albo utworu na osi, żeby zmienić jego dźwięk.",picture:"pomoc-muzyka",caption:"Ustawienia muzyki",entries:[
            .init("speaker.wave.2","Dźwięk ujęcia","Głośność, narastanie, zanikanie i wyciszenie."),
            .init("wind","Usuń wiatr","Ścisza szum wiatru w mikrofonie. Mowa zostaje."),
            .init("music.note","Zacznij od","Wybierasz, od której sekundy gra utwór."),
            .init("music.note.list","Moje utwory","Każde nagranie z innej aplikacji trafia też tutaj i jest dostępne we wszystkich projektach. Muzykę z filmu albo z pliku zapiszesz gwiazdką przy utworze. „Zapisz wszystko” odkłada całą bibliotekę do folderu, także w iCloud Drive, a „Wczytaj” dodaje ją z powrotem, na przykład na nowym telefonie. Gdy Zmora wykryje rytm, dopisze do nazwy tempo (BPM). Trzy kropki: zmiana nazwy, udostępnienie i usunięcie."),
            .init("speaker.wave.2","Dźwięki","Prawdziwe nagrania: świsty, uderzenia, rower i dron. „Muzyka”, potem „Dźwięki”. Świst trafia najmocniejszą chwilą w kreskę, więc ustaw ją na cięciu. Możesz też napisać do AI: „dodaj świsty na przejściach”."),
            .init("waveform.badge.magnifyingglass","Potnij na dźwięki","Z jednego nagrania z wieloma dźwiękami robi osobne kawałki. Dotknij dźwięku na osi albo trzech kropek przy utworze. Zmora sama znajduje dźwięki między ciszą, „Czułość” zmienia, ile ich będzie. Fali użyj jak osi: przesuń ją pod kreskę i dotknij „Podziel”, „Początek” albo „Koniec”. „Zapisz” odkłada kawałki do „Moje dźwięki”, a „Potnij na osi” zostawia je w filmie na swoich miejscach."),
            .init("star","Moje dźwięki","„Muzyka”, „Dźwięki”, „Moje”. Są dostępne w każdym projekcie. Jeden kawałek z osi zapiszesz przyciskiem „Zapisz dźwięk”. „Zapisz wszystko” w „Moje utwory” zabiera też te dźwięki."),
            .init("waveform.path.badge.plus","Oddziel dźwięk","Dźwięk ujęcia dostaje własny pasek na osi, a ujęcie milknie. Możesz go ciąć, przesuwać i zapisywać. Dopóki go nie przesuniesz pod inne ujęcie, znika razem ze swoim ujęciem."),
            .init("waveform","Ścisz pod mową","Muzyka cichnie, gdy ktoś mówi, i sama wraca."),
            .init("bell.slash","Tylko do montażu","Muzykę słychać w Zmorze, ale nie w gotowym filmie. Tę samą dodasz potem w Instagramie. Jeśli ma być w filmie, włącz w eksporcie „Muzyka z montażu”."),
            .init("scissors","Przytnij i przesuń muzykę","Dotknij utworu na osi i przeciągnij jego brzeg albo użyj „Podziel”, „Początek tutaj” i „Koniec tutaj”. Żeby go przesunąć, przytrzymaj i ciągnij."),
            .init("record.circle","Nagraj z innej aplikacji","Dotknij nuty i wybierz „Nagraj”. Zacznij nagrywanie, puść utwór na przykład w Instagramie, wróć i dotknij „Zakończ”. Zmora bierze sam dźwięk, bez obrazu i mikrofonu, najwyżej 10 minut. W eksporcie zdecydujesz, czy muzyka ma być w filmie. Niektóre aplikacje blokują dźwięk."),
            .init("metronome","Cięcia do rytmu","W „Więcej”. Zmora znajduje uderzenia i dopasowuje do nich końce ujęć. Rytm możesz też wystukać palcem. Wystukane uderzenia widać na osi jako złote kreski i widzi je też AI.")
        ],example:"Muzyka jest tylko w Instagramie: nagraj ją z tamtej aplikacji, dopasuj cięcia, wyeksportuj film i dodaj ten sam utwór w Instagramie, od tego samego miejsca."),
        Chapter(id:"Napisy",title:"Napisy, przejścia i podział ekranu",lead:"Napis i pasy zobaczysz na osi pod ujęciami. Przesuniesz je i skrócisz palcem.",picture:"pomoc-napis",caption:"Ustawienia napisu",entries:[
            .init("textformat","Napis","Pojawia się w miejscu kreski. Stuknij go na filmie i pisz wprost w nim. Na podziałce zmienisz czcionkę, kolor, wygląd, wielkość i czas."),
            .init("sparkles","Animacja napisu","Wjazd z dołu, z boku, wyskok, stempel, pisanie po literze albo słowo po słowie. Możesz też poprosić AI."),
            .init("textformat.size.larger","Styl „Blok”","Grube linie tej samej szerokości. Słowa wchodzą z przezroczystości, a na osobie zostaje sam obrys liter. „Osoba” zmienia to na zwykły napis albo napis za osobą."),
            .init("waveform.and.person.filled","Napisy z mowy","„Więcej”, „Napisy”, „Napisy z mowy”. Telefon słucha filmu i sam układa napisy w chwili, gdy padają słowa. Słucha w języku aplikacji i pomija muzykę. Jeśli iPhone nie rozpoznaje tego języka sam, wyśle dźwięk do Apple."),
            .init("mic","Dyktuj napisy","Film rusza, a Ty mówisz. Słowa trafiają na oś w tej samej chwili. Dotknij „Gotowe”, żeby skończyć. Bez słuchawek film gra wtedy bez dźwięku. Ponowne dyktowanie zastępuje podyktowane napisy w tym miejscu."),
            .init("list.bullet","Lista napisów","Popraw tekst, dotknij ważnych słów, żeby dostały drugi kolor, i przesuń całą mowę wcześniej lub później."),
            .init("hand.draw","Miejsce napisu","Przesuń napis palcem na podglądzie. Przy środku sam się wyrówna."),
            .init("captions.bubble","Napisy z pliku SRT","Tam, gdzie „Napisy z mowy”. Wczytuje cały plik naraz."),
            .init("rectangle.compress.vertical","Pasy kinowe","W „Więcej”. Czarne pasy wsuwają się z góry i z dołu."),
            .init("square.on.square.dashed","Przejście","Osiem sposobów wejścia w ujęcie: przenikanie, czerń, biel, przerzut, zoom, obrót, glitch i przepalenie światłem. Długość filmu się nie zmienia."),
            .init("rectangle.split.1x2","Podział ekranu","Dwa lub trzy filmy naraz, w rzędach albo w kolumnach. Wybierzesz je z osi albo ze Zdjęć. Jeśli film już jest na osi, Zmora zapyta, czy go stamtąd usunąć. Między polami mogą być białe albo czarne linie, a ich grubość ustawisz suwakiem."),
            .init("list.number","Pola podziału na osi","Każde pole ma swój pasek pod ujęciem. Dotknij go, żeby zmienić film albo jego początek.")
        ],example:"Przed i po remoncie: dotknij ujęcia, wybierz „Podział ekranu” i 2 kolumny. W pierwsze pole daj stary film, w drugie nowy."),
        Chapter(id:"AI",title:"Asystent AI",lead:"Piszesz, co ma się zmienić, a AI przygotowuje propozycję. Film się nie zmieni, dopóki nie dotkniesz „Zastosuj”. Bez AI Zmora działa tak samo.",picture:"pomoc-ai",caption:"Propozycja czeka, a film widać nad nią",entries:[
            .init("sparkles","Gdzie jest AI","W każdym menu pod znakiem „AI”. Rozmowa leży nad montażem, więc film widać cały czas. Możesz ją schować, gdy AI pracuje. Żółta kropka znaczy, że coś na Ciebie czeka."),
            .init("mic","Mów zamiast pisać","Dotknij mikrofonu obok pola i powiedz, co zmienić. Tekst pojawia się od razu, wysyłasz go strzałką. Klawiatura się nie otwiera. Mowę rozpoznaje iPhone, a gdy nie umie sam, Apple przez internet."),
            .init("waveform.badge.magnifyingglass","Dźwięki przez AI","Napisz lub powiedz: „wyodrębnij dźwięki z tego klipu i zapisz każdy osobno”. AI znajdzie je, zapisze w „Moje dźwięki” i na prośbę potnie dźwięk na osi. Napisz „rozpoznaj moje dźwięki i zmień im nazwy”, a telefon sprawdzi, do czego są podobne, i AI nada im nazwy. Czasem się myli, zwłaszcza przy krótkich dźwiękach. „Przywróć poprzednie nazwy” cofa ostatnią zmianę."),
            .init("scope","Zaznacz i napisz","Zaznacz ujęcie, napis albo muzykę i napisz na przykład „skróć to”. AI wie, o co chodzi."),
            .init("arrow.up.left.and.arrow.down.right","Mała i duża","Przeciągnij uchwyt w górę, żeby zobaczyć całą rozmowę, a w dół, żeby ją zmniejszyć lub schować."),
            .init("rectangle.bottomhalf.inset.filled","Panele nad osią","Podział ekranu, śledzenie, usuwanie obiektu i rytm leżą nad osią, tak jak rozmowa z AI. Schowasz je przeciągnięciem w dół."),
            .init("circle.lefthalf.filled","Przezroczystość","Suwak odsłania montaż pod rozmową. Tło pod literami dobiera się samo, żeby dało się czytać."),
            .init("key","Klucz API","Asystent potrzebuje klucza od Anthropic albo OpenAI. Płacisz tej firmie za pytania. Abonament Claude lub ChatGPT tu nie działa. Klucz zostaje w telefonie."),
            .init("play.rectangle","Przed i po","Obie wersje obejrzysz na głównym podglądzie, zanim się zdecydujesz. Zastosowaną propozycję cofniesz strzałką."),
            .init("clock.arrow.circlepath","Powrót do projektu","Zapytaj: „Na czym skończyliśmy?”. AI zna ostatnie zmiany, które przyjęto z jego propozycji, i notatkę „Co dalej”. Notatkę zaproponuje samo albo wpiszesz ją w ustawieniach asystenta. Zmian zrobionych ręcznie nie zapamiętuje."),
            .init("eye","Co AI widzi","Układ filmu, treść napisów, historia zmian AI, notatka „Co dalej” i pomiary, na przykład jasność i rytm. Gdy poprosisz o napisy z mowy, także zapis tego, co mówisz w filmie. Klatki filmu zobaczy tylko za Twoją zgodą.")
        ],example:"„Zrób z tego 20 sekund na Instagram, zostaw najlepsze fragmenty i dopasuj cięcia do muzyki”."),
        Chapter(id:"Eksport",title:"Eksport",lead:"Zmora bierze oryginalne filmy w pełnej jakości i zapisuje gotowy film w Zdjęciach.",picture:"pomoc-eksport",caption:"Wybierz, gdzie pójdzie film",entries:[
            .init("camera","Instagram","Najlepsze ustawienia dla rolki i posta."),
            .init("film","Film 1080p i 4K","1080p do telefonu i YouTube. 4K ma największą jakość i największy plik."),
            .init("gauge.with.dots.needle.67percent","Jakość","Zwykła wystarcza na co dzień. Wyższa pomaga, gdy obraz jest szybki albo pełen szczegółów, ale plik rośnie. Dla Instagrama Zmora dobiera ją sama."),
            .init("speaker.wave.3","Równa głośność","Film będzie tak głośny jak inne filmy w internecie."),
            .init("iphone","Zostań w Zmorze","Eksport działa tylko przy otwartej aplikacji. Nie blokuj telefonu do końca.")
        ],example:"Rolka na Instagram: projekt w formacie 9:16, przy ujęciach z ludźmi „Kadr” i „Na osobę”, potem Eksport i „Instagram”."),
        Chapter(id:"Projekty",title:"Projekty i Mac",lead:"Trzy kropki przy projekcie pokazują, co możesz z nim zrobić.",entries:[
            .init("ellipsis","Opcje projektu","Zmiana nazwy, kopia, przeniesienie na Maca i usunięcie. Usunięty projekt przywrócisz tylko przez chwilę, przyciskiem „Cofnij”."),
            .init("laptopcomputer.and.arrow.down","Przenieś na Maca","Zmora robi jeden plik z projektem i filmami. Wyślij go przez AirDrop, na Macu kliknij dwa razy i otwórz w Zmorze plik .lumora z nowego folderu."),
            .init("square.and.arrow.down","Z Maca","Na Macu wybierz „Spakuj z filmami…”, prześlij cały folder na telefon i wskaż go tutaj."),
            .init("internaldrive","Miejsce w telefonie","Projekt ma własne kopie filmów. Po usunięciu projektu znikają razem z proxy, chyba że potrzebuje ich inny projekt."),
            .init("globe","Język","Znak globusa nad listą projektów. Zmora bierze język z telefonu albo zostaje przy tym, który wybierzesz. AI odpowiada w tym samym języku.")
        ]),
        Chapter(id:"Kłopoty",title:"Gdy coś nie działa",lead:"Najczęstsze sytuacje i co wtedy zrobić.",entries:[
            .init("hourglass","Napis z procentami nad filmem","Zmora coś przygotowuje, na przykład płynne zwolnienie. Możesz w tym czasie montować dalej."),
            .init("hare","Podgląd się zacina","Przy ciężkich filmach 4K Zmora robi w tle proxy, czyli lekkie kopie tylko do podglądu. Eksport zawsze bierze oryginały. Wyłącznik i usuwanie kopii: „Więcej”, potem „Proxy”."),
            .init("tortoise","Zwolnienie szarpie","Włącz „Płynne zwolnienie” w „Prędkości”."),
            .init("icloud.and.arrow.down","Film długo się dodaje","Pewnie pobiera się z iCloud. Połącz się z Wi-Fi."),
            .init("music.note.list","Nie ma muzyki z Instagrama","Nie da się jej pobrać. Montuj do własnego utworu albo wystukaj rytm, a muzykę dodaj w Instagramie."),
            .init("sparkles","AI nie odpowiada","Sprawdź internet oraz środki i limit na koncie z kluczem API.")
        ])
    ]
}
struct HelpView:View {
    @Environment(\.dismiss) private var dismiss
    @State private var place = ScrollPosition(id:Chapter.all[0].id,anchor:.top)
    private var at:String {place.viewID(type:String.self) ?? Chapter.all[0].id}
    var body:some View {
        VStack(spacing:0) {
            ZStack {Text(tr("Instrukcja obsługi")).font(.headline).accessibilityAddTraits(.isHeader);HStack {Sign("xmark","Zamknij instrukcję") {dismiss()};Spacer()}}.padding(.horizontal,8).frame(height:52)
            ScrollViewReader {bar in
                ScrollView(.horizontal) {
                    HStack(spacing:6) {
                        ForEach(Chapter.all) {c in
                            let on = c.id==at
                            Button {withAnimation(.easeOut(duration:0.25)) {place.scrollTo(id:c.id,anchor:.top)}} label:{
                                Text(c.id).font(.subheadline.weight(.medium)).foregroundStyle(on ? Shade.copper:Shade.ink).padding(.horizontal,14).frame(minHeight:44).background(on ? Shade.glow:.clear,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[]).id(c.id)
                        }
                    }.padding(.horizontal,12)
                }.scrollIndicators(.hidden).onChange(of:at) {_,v in withAnimation(.easeOut(duration:0.2)) {bar.scrollTo(v,anchor:.center)}}
            }.padding(.bottom,6)
            Divider().overlay(Shade.line)
            ScrollView {
                VStack(spacing:0) {ForEach(Array(Chapter.all.enumerated()),id:\.element.id) {n,c in ChapterView(c:c,first:n==0,deep:n%2==1).id(c.id)}}.scrollTargetLayout()
            }.scrollPosition($place,anchor:.top)
        }.foregroundStyle(Shade.ink).background(Shade.ground.ignoresSafeArea())
    }
}
private struct ChapterView:View {
    let c:Chapter,first:Bool,deep:Bool
    var body:some View {
        VStack(alignment:.leading,spacing:20) {
            VStack(alignment:.leading,spacing:8) {
                Text(c.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                Text(c.lead).font(.body).foregroundStyle(first ? Shade.head:Shade.faint)
            }
            ForEach(Array(c.steps.enumerated()),id:\.element.id) {n,s in
                line(s) {Text("\(n+1)").font(.headline).foregroundStyle(Shade.copper).frame(width:36,height:36).background(Shade.key,in:Circle())}
            }
            if let p = c.picture {
                VStack(alignment:.leading,spacing:8) {
                    Image(Language.now == .english && UIImage(named:p+"-en") != nil ? p+"-en":p).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(Shade.line)).accessibilityHidden(true)
                    Text(c.caption).font(.footnote).foregroundStyle(Shade.faint)
                }.padding(.vertical,4)
            }
            ForEach(c.entries) {e in
                line(e) {Image(systemName:e.icon ?? "circle").font(.system(size:18,weight:.medium)).foregroundStyle(Shade.copper).frame(width:36,height:28)}
            }
            if let x = c.example {
                VStack(alignment:.leading,spacing:4) {Text(tr("Przykład")).font(.footnote.weight(.semibold)).foregroundStyle(Shade.copper);Text(x).font(.subheadline)}
                    .padding(16).frame(maxWidth:.infinity,alignment:.leading).background(Shade.glow,in:RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(Shade.copper.opacity(0.35)))
            }
        }
        .fixedSize(horizontal:false,vertical:true).padding(.horizontal,18).padding(.vertical,28).frame(maxWidth:.infinity,alignment:.leading)
        .background {if first {LinearGradient(colors:[Shade.duo(0xF9E7DC,0x54423B),Shade.duo(0xF6EFEA,0x241C17),Shade.ground],startPoint:.top,endPoint:.bottom)} else {deep ? Shade.panel:Shade.ground}}
    }
    private func line(_ e:Chapter.Entry,@ViewBuilder _ sign:()->some View)->some View {
        HStack(alignment:.top,spacing:14) {
            sign().accessibilityHidden(true)
            VStack(alignment:.leading,spacing:3) {Text(e.name).font(.headline);Text(e.text).font(.subheadline).foregroundStyle(Shade.faint)}.padding(.top,2)
        }.accessibilityElement(children:.combine)
    }
}
