# Zmora: co potrafi

Edytor wideo na Maca, w którym montujesz ręcznie albo mówisz asystentowi AI, co ma zrobić.
Montaż działa bez internetu, a oryginałów Zmora nigdy nie zmienia. Asystent AI jest dodatkiem.

Działa na macOS 13 i nowszym, na Macach z procesorem Intel i Apple Silicon.

**Oznaczenia:** 🆕 = nowe w 2.5. Stan z 30 grudnia 2026.
Dokładna obsługa krok po kroku jest w [START.md](START.md), a opis z obrazkami w [Opis/index.html](Opis/index.html).

## W skrócie
- Montaż z biblioteki, przebitki, muzyka, napisy, przejścia i podział ekranu.
- Jeden projekt w kilku formatach: poziomo, na telefon, 4:5 i kwadrat.
- Kolor od prostych suwaków po krzywe, LUT i nagrania LOG.
- Kolor w kafelkach: Nagranie, Biel, Światło, Barwy, miejsca w kadrze i Wygląd. Każdy ma opis i wyłącznik, a kolejność na liście jest kolejnością liczenia. Biel, Światło, Barwy i miejsca możesz przestawiać.
- Miejsca w kadrze z własną korekcją: po kolorze (pipeta), osoba, gradient, owal i własny kształt z punktów. Kształty można dodawać, odejmować i brać ich część wspólną. Do 6 miejsc w ujęciu.
- Obiekt kliknięty na podglądzie, niebo i głębia (blisko albo daleko) jako miejsca, które Zmora znajduje w każdej klatce.
- Podmiana nieba, które idzie za ruchem kamery.
- Prędkość, płynne zwolnienie, rozmycie ruchu i śledzenie obiektu.
- Asystent, który mierzy film, proponuje zmiany i czeka na Twoje „Zastosuj”.

## Montaż
- Import z dysku i z aplikacji Zdjęcia, także z iCloud.
- Wybór fragmentu w bibliotece, dodanie na oś albo jako przebitka nad ujęciem.
- Cięcie, skracanie, przestawianie. Luki zamykają się same. Żyletka pod klawiszem B.
- Przejścia: przenikanie, przez czerń, przez biel.
- Podział ekranu na 2–3 filmy, w rzędach lub kolumnach.
- Znaczniki na osi, cofanie i ponawianie, kopie robocze.
- Zamiana dwóch ujęć miejscami i podmiana filmu z zachowaniem długości, koloru i prędkości.
- Zaznaczanie wielu ujęć, kopiowanie, wklejanie, powielanie.
- Zdjęcia na osi, z wybranym czasem. Ruch zdjęcia: zbliżenie, oddalenie i ruch w cztery strony.
- Presety: 20 gotowych pomysłów na film z filmów i zdjęć. Zmora wybiera najlepsze miejsca i tnie do rytmu. Własny czas trwania do 10 minut, „Inne ujęcia” i własne presety.
- Grupy zdjęć: stos, seria, siatka, odbitki, zdjęcie w zdjęciu i taśma.
- Preset „Trzy ekrany” oraz ruch napisów, dźwięki na cięciach i rozmycie do włączenia w presetach.
- Projekty z iPhone'a otwierają się na Macu. Nowości telefonu z 30 grudnia (czas trwania efektów, rentgen, kolory napisów, wygląd „Blok”) Mac pokazuje prościej i gubi po zapisie.
- Live Photos jako zdjęcia albo ruchome filmy.
- Filmy jeden nad drugim na wielu ścieżkach. Nowa ścieżka powstaje też przy przeciągnięciu ujęcia w dół. Przy przeciąganiu widać trzymany kawałek i miejsce, w które trafi.
- Kłódka, oko i głośnik przy każdej ścieżce. Ukryta albo wyciszona ścieżka nie trafia do gotowego filmu.
- Przesuwanie zawartości ujęcia i samego cięcia bez zmiany długości filmu.
- Klawisze: strzałki o klatkę, J K L do przewijania, Q i W do przycinania.
- Większe pola podziału ekranu, na które można upuszczać kawałki z osi i filmy z biblioteki.

## Obraz i ruch
- Formaty 16:9, 9:16, 4:5 i 1:1. Każdy pamięta własne kadry.
- Kadrowanie ręczne lub „Na osobę”.
- Stała albo płynnie zmieniana prędkość ujęcia.
- Transformacja: wielkość, obrót, położenie, krycie i odbicie, także uchwytami na podglądzie.
- Krzywa prędkości z punktami i gotowymi kształtami.
- Płynne zwolnienie: Zmora dorabia brakujące klatki.
- Rozmycie ruchu: smuga i pęd z ostrym punktem.
- Śledzenie osoby lub obiektu. Może za nim iść kadr, owal w zakładce Kolor albo środek pędu.
- Stabilizacja drgań.
- Stabilizacja z żyroskopu kamery, gdy nagranie ma te dane, np. z DJI O4 Pro. Prostuje obiektyw, trzyma poziom i usuwa falowanie obrazu.
- Renderowanie ujęć z żyroskopem do płynnego podglądu, do włączenia. Kreska nad ujęciem i procent pokazują postęp.
- Usuwanie obiektu: ptak, śmieć, słup, plamka. Zmora najpierw robi próbę i mówi, czy wynik jest dobry.
- Czarne pasy kinowe, które wysuwają się z góry i z dołu. Uchwyty na osi do ich wydłużania i skracania.
- Powolny najazd i inny ruch kadru w ujęciu.

## Kolor
- Ekspozycja, balans bieli, kontrast, światła, cienie, nasycenie.
- Koła barw, krzywe, osobna zmiana ośmiu barw i tabele LUT (.cube).
- 🆕 Usuwanie zamglenia: jedno pokrętło oczyszcza daleki plan, bliski zostaje prawie bez zmian.
- 🆕 Rysowany kształt: stawiasz punkty na podglądzie, z prostymi i krzywymi krawędziami. Punkty przesuwasz, dodajesz i usuwasz.
- 🆕 Osobny ślad dla każdego kształtu. Zmora mówi, kiedy obiekt zniknął, i pozwala poprawić ślad od wybranego miejsca.
- 🆕 Obiekt: klikasz rzecz na podglądzie, a Zmora prowadzi ją przez całe ujęcie. Osobne kliknięcia odejmują to, co do niej nie należy. Gdy obiekt się zgubi, Zmora podaje sekundę i prosi o kliknięcie.
- 🆕 Niebo: znajdowane w każdej klatce, z dokładnym brzegiem. Jasna gładka ściana, śnieg i woda mogą zostać wzięte za niebo, wtedy odejmij je owalem.
- 🆕 Głębia: miejsce według odległości od kamery, z miękkim przejściem. Wymaga modelu AI, który pobierasz sam (99 MB) i możesz usunąć.
- 🆕 Krzywe barw: odcień do odcienia, nasycenia i jasności, jasność do nasycenia oraz nasycenie do nasycenia. Pipeta dodaje punkt koloru z obrazu. Działają w całym kadrze, w miejscach i w punktach w czasie.
- 🆕 Podmiana nieba: cztery wbudowane nieba albo własny obraz, z położeniem, wielkością, miękkością brzegu i światłem na ziemi. Zmora mówi, kiedy nie umie pewnie zmierzyć ruchu kamery.
- 🆕 Dokładne jasności: miejsca jaśniejsze od bieli nie giną między kafelkami, więc następny może je odzyskać.
- 🆕 Odszumianie nagrania: osobno ziarno i kolorowe plamy. Zmora porównuje też sąsiednie klatki i sama może dobrać siłę.
- 🆕 Kolor zmieniający się w czasie, z punktami w dowolnych chwilach ujęcia (do 12 w środku).
- 🆕 Wyrównanie skaczącej jasności, np. gdy dron sam zmienia ekspozycję. Powolne zmiany światła zostają.
- 🆕 Pipeta bieli: kliknięcie czegoś szarego lub białego ustawia temperaturę i odcień, także w LOG.
- Winieta, ziarno.
- Wyostrzenie obrazu.
- Histogram, przebieg, porównanie przed i po.
- 🆕 Parada RGB i wektoroskop z kreską naturalnej skóry.
- 🆕 Dopasowanie ujęć do wzoru: Zmora sama ustawia w innych biel, światło i nasycenie. Ujęcia zbyt inne zostawia i mówi dlaczego.
- 🆕 Grupy koloru: wspólna korekcja kilku ujęć. Jedna zmiana działa od razu we wszystkich.
- 🆕 Zakres skóry dla każdej karnacji, z podpowiedzią, czy ma naturalny odcień.
- Nagrania LOG z iPhone'a: Apple Log i Apple Log 2.
- Sześć stylów: Mroczny, Filmowy, Zachód słońca, Reklama, Mgła, Czarno-biały. Można zapisać własne.
- Efekty: poświata, czerwona obwódka świateł, przebłyski, kurz, rozjechane kolory, kaseta.
- Rozpoznawanie Apple Log zapisanego w pliku z iPhone'a, z przyciskiem „Użyj Apple Log”. Nic nie włącza się samo.
- D-Log z DJI oraz D-Log M przez tabelę pobraną od DJI.
- Kilka wersji koloru jednego ujęcia, przełączanych kliknięciem.

## Dźwięk i muzyka
- Głośność, narastanie, zanikanie, odłączenie dźwięku od obrazu.
- Muzyka z wyborem miejsca startu i kreskami uderzeń, do których przyciągają się cięcia.
- Szukanie darmowych dźwięków otoczenia na licencji CC0, np. wiatr albo rower.
- Usuwanie szumu wiatru.
- Muzyka na długość filmu: Zmora wycina albo powtarza takty w środku utworu.
- Muzyka cichnie, gdy ktoś mówi.
- „Tylko do montażu”: muzyka gra w podglądzie, ale nie trafia do filmu.
- 25 wbudowanych dźwięków: świsty, uderzenia, rower i dron.
- Nagrywanie muzyki z innej aplikacji prosto z systemu, bez mikrofonu, do 10 minut.
- „Moje utwory” wspólne dla wszystkich projektów, z przenoszeniem na iPhone'a i drugi Mac.
- Przełącznik „Muzyka z montażu” przy eksporcie dodaje też dźwięki „Tylko do montażu”.
- Wystukiwanie rytmu utworu, który gra np. na telefonie.

## Napisy
- Trzy style, miejsce, wielkość, biały lub złoty kolor.
- Sześć animacji i wybór czcionki.
- Wczytanie całego pliku SRT.
- Napis idzie razem z obrazem, gdy przesuwasz lub skracasz ujęcie.

## Asystent AI
Możesz połączyć Zmorę z Claude lub Codex. Jest też czat w samym programie:
na Twoim abonamencie Claude lub ChatGPT albo na własnym płatnym kluczu API.

**O co możesz poprosić:**
- „Wybierz najlepsze fragmenty i zrób 40 sekund na telefon”.
- „Dopasuj cięcia do muzyki”.
- „Wyrównaj kolory i zrób ciemny, filmowy wygląd”.
- „Dopasuj ujęcia 2–6 do pierwszego” albo „Zrób z ujęć w lesie jedną grupę i ociepl ją”.
- „Przyspiesz nudny fragment, a tu zwolnij”.
- „Dodaj rozmycie w ujęciu 12”.
- „Dodaj napis na początku”.
- „Usuń ten znak z ujęcia 3”.
- „Usuń całe ujęcie 3”.
- „Daj pasy kinowe na przebitkę”.
- „Połóż ujęcie 4 małe w rogu nad ujęciem 2”.
- „Dopasuj muzykę do długości filmu”.
- „Ułóż z tych filmów rolkę presetem FPV do tej muzyki”.
- „Zrób z tych zdjęć siatkę za ujęciem 2”.
- „Daj ujęcie 5 na początek”.
- „Dodaj te napisy SRT”.
- „Usuń muzykę z osi”.
- „Przygotuj eksport na Instagram”.

**Zasady:**
- Nic się nie zmienia, dopóki nie klikniesz „Zastosuj”. Jedno ⌘Z cofa całą propozycję.
- Klatki filmu widzi tylko za Twoją zgodą. Wtedy trafiają do firmy, która prowadzi asystenta.
- Bez zgody dostaje pomiary, układ osi, treść napisów i nazwy znaczników, bez samego obrazu.
- Przygotuje ustawienia eksportu, ale eksport zaczynasz Ty. Nie kasuje plików i nie widzi niezaznaczonych filmów z biblioteki.
- Gdy czegoś nie może zrobić, powie dlaczego i gdzie w programie zrobisz to sam.
- Zablokowanej ścieżki nie zmieni i nie odblokuje.
- Nie słyszy dźwięku jak człowiek. Mierzy głośność i rytm.
- Oś pokazuje kolorem, co propozycja doda, zmieni i usunie. Możesz przyjąć tylko część.
- Zapamiętany styl: stałe zasady dla każdego filmu. Asystent może zaproponować nową, zapisuje się po Twojej zgodzie.
- 🆕 Zna spis możliwości programu, więc nie zgaduje, co da się zrobić.
- 🆕 Układa film presetem, zmienia kolejność ujęć, dodaje grupy zdjęć i napisy SRT, usuwa muzykę z osi i przygotowuje ustawienia eksportu.
- 🆕 Pamięć projektu: gdy wrócisz do filmu, asystent wie, które propozycje przyjęto i odrzucono oraz co zmieniono od jego ostatniego odczytu.
- 🆕 „Notatka projektu”: piszesz, o czym jest film. Asystent może zaproponować wpis, a zapisuje go tylko Twoja zgoda. Notatkę dostaje firma, której AI używasz, i zapisuje się ona w pliku projektu.
- Mikrofon przy czacie: mówisz, a tekst wpisuje się w pole wiadomości. Zmora sama go nie wysyła.
- Historia zmian AI pozwala przywrócić wcześniejszy kolor bez utraty późniejszych cięć.

## Efekty
- Pogoda: śnieg, deszcz, mgła, błyskawica, promienie światła.
- Wycinanie osoby z tła: rozmyte tło, kolorowa osoba na czarno-białym obrazie, napis oraz śnieg, deszcz i mgła za człowiekiem.
- Ruch: trzęsienie kamery, szybki najazd, uderzenie obrazu.
- Akcenty: błysk, glitch, stroboskop, negatyw, echo ruchu.
- Styl: stary film 8 mm, komiks, piksele, kalejdoskop, lustro.
- Miniatury Twojego ujęcia z każdym efektem, pod kursorem w ruchu.
- Efekty w wybranych chwilach albo na uderzeniach muzyki.
- „Posłuchaj”: rytm utworu puszczonego z telefonu, zmierzony przez mikrofon.
- Cięcia do nagranej, wystukanej albo zmierzonej muzyki, zaproponowane bez AI.
- Przejścia: przerzut, zoom, obrót kadru, glitch, przepalenie światłem.
- Wszystko to ustawisz też przez AI, a instrukcja opisuje, co rozpoznaje sam Mac.

## Eksport
- Gotowe ustawienia: Film 1080p, Instagram, 4K.
- Własne: MOV lub MP4, H.264 lub HEVC, 8 lub 10 bitów, HDR, wybór jakości.
- 30 lub 60 klatek na sekundę.
- Eksport całego filmu albo tylko fragmentu.
- Przewidywany rozmiar, pozostały czas, przerwanie, dodanie do Zdjęć.
- Kontrola przed eksportem: czarne klatki, zły dźwięk, za duże powiększenie, brakujące pliki, zasłonięte napisy.
- Równa głośność całego filmu, około −14 LUFS.

## Praca na słabszym Macu i porządek
- Lekkie kopie do podglądu (proxy) 540p i 720p, tworzone tylko po Twoim kliknięciu.
- Podgląd zajętego miejsca i usuwanie zbędnych plików do Kosza.
- „Spakuj z filmami…” przygotowuje projekt na drugi komputer.

## Język i pomoc
- Program po polsku albo po angielsku, zmiana w Ustawieniach bez ponownego uruchamiania.
- Instrukcja obsługi w obu językach, z obrazkami i przykładami, w menu obok „O programie”.

## Czego Zmora nie potrafi
- Nie eksportuje ProRes.
- Nie rozpoznaje słów w filmach i nie robi napisów z mowy. Mikrofon służy tylko do czatu.
- Nie pobiera muzyki z Instagrama.
- Nie zawsze zmienia tempo dźwięku bez śladu: przy przejściu na inną prędkość czasem słychać krótki trzask.
- Bardzo szybki obrót kamery ku słońcu może wziąć za skok jasności. Wtedy wyłącz wyrównanie w tym ujęciu.
- Usuwanie zamglenia nie odtworzy szczegółów, których mgła całkiem zakryła.
- Dokładne jasności nie odtworzą tego, czego kamera nie zapisała. Całkiem wypalone niebo zostaje białe.
- Ślad kształtu nie zmienia jego obrysu. Gdy obiekt się obraca, kształt trzeba poprawić punktami koloru.
- Odszumianie nie odtworzy szczegółów słabszych od szumu. Mocno ustawione wygładza liście, trawę i tkaniny.
- Nie usunie czysto wody, gałęzi tuż przy kamerze ani obiektu na pół kadru. Mówi o tym przy próbie.

## Sprawdzone przez autora na prawdziwych filmach
- Pełne pliki 4K 60 kl./s z iPhone'a i z DJI O4 Pro.
- Nagrania LOG z iPhone'a 17 Pro Max.
- Kilkanaście pociętych filmów w jednym montażu.
- Dopasowanie do muzyki i praca z asystentami AI.
- iMac z procesorem Intel i MacBook z M1.

## Jeszcze niesprawdzone w praktyce
- Nagrywanie dźwięku z systemu z prawdziwej aplikacji.
- Nowości od 2.0 do 2.5 na prawdziwych filmach. Sprawdzone są na filmach testowych.
- Usuwanie zamglenia i wyrównanie skaczącej jasności na prawdziwych nagraniach z drona.
- Rysowane kształty, osobne ślady, własna kolejność kafelków i dokładne jasności na prawdziwych nagraniach. Sprawdzone są na sztucznych obrazach.
- Odszumianie na prawdziwych nagraniach nocnych. Sprawdzone jest na sztucznym szumie.
- Mikrofon w czacie z prawdziwym głosem.
- Wygląd HDR na ekranie HDR.
- D-Log i D-Log M na prawdziwych nagraniach.
- Usuwanie obiektów i dorysowywanie tła na prawdziwych nagraniach. Na zdjęciach krajobrazów model AI działa dobrze, na płaskiej grafice potrafi zostawić lekki ślad koloru.
