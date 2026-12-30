# Zmora 2.5 • montaż, dźwięk, kolor, napisy i asystent

**Lumora nazywa się teraz ZMORA: Zintegrowany Montaż Obrazu, Ruchu i Audio.** Nowa nazwa i ikona są od wersji 1.8. Projekty `.lumora`, ustawienia, foldery z danymi i połączenie z AI zostają bez zmian.

Po zbudowaniu program leży w folderze `Wydania/2.5`, razem z plikiem `Zmora-2.5.dmg` na drugi Mac. Gotowe wydania są na [GitHubie](https://github.com/ineverael/zmora/releases/latest). Wersja dla macOS 13+, Intel i Apple Silicon. Program budujesz poleceniem `bash ./Zbuduj.command` w tym folderze. Źródła i licencje opisuje plik [LICENCJE.md](LICENCJE.md).

Przed pierwszym uruchomieniem zamknij starszą Zmorę i zapisz montaż do osobnego pliku. Wszystkie wersje mają wspólną kopię roboczą. Projekt z muzyką w bibliotece, podziałem ekranu, napisami, znacznikami lub przejściami ma format 9, a projekt w 60 kl./s, z płynnym zwolnieniem, śladem obiektu lub profilem nagrania format 10. Projekt z rzeczami dodanymi w 1.7 ma format od 11 do 15 (style 12, D-Log 13, pasy 14, usunięty obiekt 15) i nie otworzy się w starszej Zmorze. Projekt z rzeczami dodanymi w 1.9 (transformacja, ustawienia ścieżek, krzywa prędkości, wyostrzenie, fragment do eksportu) ma format 16 i też nie otworzy się w starszej wersji. Projekt z efektami, napisem za osobą lub przejściem w ruchu ma format 17. Starsze projekty otwierają się bez zmian.

Podpis jest lokalny (ad hoc), bez konta Apple Developer. Na drugim Macu system zablokuje pierwsze otwarcie: kliknij Zmorę prawym przyciskiem i wybierz „Otwórz”, a w nowszym macOS użyj „Otwórz mimo to” w Ustawieniach systemowych, w części Prywatność i ochrona.

## Jak używać

1. **Import.** ⌘I dodaje pliki z dysku. „Ze Zdjęć…” pokazuje albumy po Twojej zgodzie i kopiuje tylko wybrane filmy do folderu Filmy/Zmora Zdjęcia, a gdy masz już Filmy/Lumora Zdjęcia, to dalej do niego. Po każdej nowej wersji system może zapytać o zgodę ponownie. Podczas pobierania z iCloud widać numer filmu, procent, czas i zapisane MB. Gdy iCloud milczy ponad 15 s, Zmora o tym mówi.
2. **Wybór fragmentu.** Najedź na miniaturę, zaznacz I i O. E dodaje fragment na koniec osi, Q kładzie go jako przebitkę od miejsca głowicy. Film możesz też przeciągnąć z biblioteki na oś.
3. **Oś.** Przeciągnij środek ujęcia, aby zmienić kolejność, albo krawędź, aby je skrócić lub wydłużyć. Luki zamykają się same. Przebitki i odłączony dźwięk jadą ze swoim ujęciem, muzyka zostaje w miejscu. ⌘B dzieli, Delete usuwa wybrany element. Każde przeciągnięcie to jeden krok ⌘Z. Każdy element ma numer: ujęcia 1, 2…, przebitki P1, P2…, osobne dźwięki D1, D2… Napisy to N1, N2… Tych samych numerów używa asystent, więc wystarczy napisać „zmień klip 4”.
4. **Zakładka Ujęcie.** Głośność, narastanie i zanikanie, odłączenie dźwięku, stała lub płynnie zmieniana prędkość. Zmiana prędkości nie zmienia wysokości dźwięku. Pokrętło przeciągaj w górę lub w dół, z Shift wolniej. Kliknij liczbę pod nim, aby wpisać wartość. Dwuklik w pokrętło przywraca ustawienie domyślne.
5. **Zakładka Kolor.** Histogram i przebieg, porównanie przed/po, ekspozycja, balans bieli, kontrast, światła, cienie, nasycenie, koła, krzywe i LUT .cube. „Kopiuj” i „Wklej” przenoszą korekcję, „Wszędzie” ustawia ją w całym montażu. Przełącznik Metal/CPU zmienia tylko sposób liczenia filtrów. „Zmiana koloru w ujęciu” daje osobne ustawienia na początku i na końcu, a kolor przechodzi między nimi równo, także po podziale ujęcia. Miejsca w kadrze i LUT są wspólne dla obu końców, ale owal i gradient mogą mieć inne położenie, a każde miejsce inną siłę. „Winieta” przyciemnia brzegi obrazu, na minusie je rozjaśnia. „Ziarno” jest inne w każdej klatce i nie zmienia jasności. Eksport zachowuje około trzech czwartych jego siły, więc ustaw je odrobinę mocniej niż na oko w podglądzie. Czarne pasy zostają czyste.
6. **Proxy.** „Utwórz proxy…” na dole okna. Nic nie powstaje bez kliknięcia „Rozpocznij”. Eksport i dźwięk zawsze korzystają z oryginałów.
7. **Brakujące pliki.** Po odłączeniu dysku montaż zostaje. Podłącz dysk albo kliknij „Wskaż…”. Projekt → Przywróć kopię roboczą pokazuje wcześniejsze stany.
8. **Asystent.** W zakładce AI pisz w czacie (punkt 24) albo włącz „Połączenie z asystentem” i pisz w Claude lub Codex. Asystent mierzy obraz i dźwięk, a potem wysyła propozycję. „Obejrzyj przed i po…” odtwarza obie wersje. Dopiero „Zastosuj” zmienia montaż, jedno ⌘Z cofa całość. W części „Filmy do przejrzenia” zaznacz filmy z biblioteki, z których asystent ma wybrać ujęcia. Oś może być wtedy pusta. Zakres ograniczysz do ujęcia albo odcinka od–do.
9. **Format.** Menu pod podglądem przełącza 16:9, 9:16 (telefon), 4:5 i 1:1. W zakładce Ujęcie część „Kadr” ustawia wycinek, „Na osobę” znajduje go sama. Obraz przeciągniesz też na podglądzie. Każdy format pamięta własne kadry, więc wersja pozioma i na telefon mieszczą się w jednym projekcie.
10. **Rozmycie.** W zakładce Ujęcie, pod prędkością. „Smuga” łączy sąsiednie klatki nagrania i działa przy przyspieszeniu, zwykle od 2×. „Pęd” rozmywa brzegi kadru, a wybrany punkt zostaje ostry. Punkt ustawisz pokrętłami albo przyciskiem „Ustaw środek na osobie”. Do jazdy na wprost zacznij od smugi 50% i pędu 30%. Smuga mocno wydłuża eksport.
11. **Eksport.** „Eksportuj…” albo ⌘E. Gotowe ustawienia: Film (1080p), Instagram (1080 × 1920 lub 1080 × 1350, H.264), 4K (HEVC) i własne: MOV lub MP4, H.264 lub HEVC, 10 bitów, jakość. Widać przewidywany rozmiar, postęp i pozostały czas, a eksport można przerwać. „Dodaj też do Zdjęć” pyta macOS o zgodę tylko na dodawanie. Gdy dodanie się nie uda, plik na dysku zostaje. Jakość „Najwyższa” daje największy plik i najwięcej szczegółów. Film ma tyle klatek, ile ustawisz pod podglądem, i kolor Rec.709. Nagrania HDR są zamieniane na SDR, chyba że włączysz HDR (punkt 22).
12. **Układ okna.** Przeciągnij granicę między panelami, aby zmienić ich rozmiar. Podgląd dopasuje się sam. Dwuklik granicy przywraca domyślny rozmiar. Zmora pamięta układ. W szerszej bibliotece mieści się więcej miniaturek w rzędzie, a trzy ikony obok nazwy przełączają widok: duże, małe i lista. W szerszym panelu narzędzi pokrętła zachowują rozmiar i układają się w dwie kolumny.

13. **Muzyka.** Dodaj ją do biblioteki przyciskiem + w części „Muzyka” i przeciągnij na oś. Wczytuje się cały utwór. Gdy jest dłuższy od filmu, na osi widać, ile zostało, a w zakładce Ujęcie wybierzesz, od której sekundy ma grać. „Uderzenia” pokazują kreski rytmu na muzyce, do których przyciągają się krawędzie.
14. **Napisy.** „Dodaj → Napis” (⌘T) kładzie napis pod głowicą. Treść, miejsce, styl, wielkość i kolor zmienisz w zakładce Ujęcie. Na osi przeciągniesz go lub zmienisz długość krawędzią. Napis należy do obrazu, więc idzie z nim, gdy przycinasz i przestawiasz ujęcia. „Napisy z pliku SRT…” wczytuje cały plik, z czasami od początku montażu. W filmie na telefon napisy omijają miejsce na przyciski aplikacji.
15. **Przejścia.** Wybierz ujęcie, a w części „Wejście po poprzednim ujęciu” przenikanie, czerń albo biel i długość. Dźwięk przechodzi razem z obrazem. Film nie zmienia długości, więc cięcia zostają na uderzeniach. Przenikanie używa nagrania zza cięcia. Gdy go brakuje, na chwilę staje skrajna klatka.
16. **Znaczniki.** M dodaje znacznik pod głowicą, drugie M go usuwa. Kliknij chorągiewkę nad osią, aby zmienić nazwę. Krawędzie i napisy przyciągają się do znaczników.
17. **Podział ekranu.** „Dodaj → Podziel ekran…” pokazuje 2–3 filmy naraz nad wybranym ujęciem, w rzędach lub kolumnach. Każde pole ma własny kadr, kolor i prędkość. W zakładce Ujęcie zmienisz miejsce pola i linię między polami.
18. **Projekty i dysk.** Menu Projekt. „Nowy montaż…” pyta o nazwę. „Projekty i miejsce na dysku…” pokazuje, co ile zajmuje, i przenosi wybrane rzeczy do Kosza. Tam też usuniesz niepotrzebny projekt. Plików używanych przez inny znany projekt oraz Twoich oryginałów Zmora nie rusza. „Spakuj z filmami…” tworzy folder z projektem i kopiami wszystkich plików, gotowy na drugi Mac. Usunięcie spakowanego projektu z listy kasuje tylko plik .lumora. Folder `Media` obok usuń w Finderze.
19. **30 albo 60 kl./s.** Przełącznik jest pod podglądem, obok formatu. 60 daje gładszy ruch, gdy nagrania mają 60 klatek. Przy nagraniach w 30 klatkach obraz się nie zmieni, a plik będzie większy. Instagram przyjmuje oba.
20. **Płynne zwolnienie.** Zakładka Ujęcie, pod prędkością. Gdy w zwolnieniu brakuje klatek, Zmora dorabia je z ruchu między dwiema prawdziwymi. Liczy w tle, podgląd podmienia się sam, a eksport poczeka na brakujące. Klatki leżą w folderze proxy i usuniesz je w „Projekty i miejsce na dysku…”. Szprychy, śmigła, gałęzie tuż przy kamerze i szybki asfalt mogą falować. Do zwolnienia o połowę w filmie 30 kl./s nagranie w 60 klatkach wystarcza bez dorabiania.
21. **Śledzenie.** Ustaw głowicę tam, gdzie obiekt dobrze widać. „Śledź osobę” znajdzie największą osobę, „Zaznacz obiekt” pozwala obrysować cokolwiek na podglądzie. Potem włącz, co ma iść za obiektem: kadr, środek pędu albo owal w zakładce Kolor. Owal możesz też założyć na obiekt i kliknąć „Śledź to miejsce”. Kadr potrzebuje zapasu, czyli poziomego nagrania w formacie 9:16 albo powiększenia. Śledź jedno ujęcie bez cięć w środku nagrania. Obiekt zasłonięty lub poza kadrem gubi się, a Zmora mówi, od kiedy.
22. **HDR.** Eksport → Własne → HEVC → HDR. Plik ma jasne światła na iPhonie i ekranach HDR (HLG, 10 bitów). Podgląd w Zmorze pokazuje zwykły obraz. Zysk dają tylko nagrania HDR z iPhone'a i DJI oraz Apple Log. Zwykłe filmy i nagrania z LUT nie będą jaśniejsze.
23. **Profil nagrania.** Zakładka Kolor, kafelek Nagranie. Gdy plik z iPhone'a mówi, że to Apple Log, Zmora to pokaże i da przycisk „Użyj Apple Log”. Nie wybieraj po modelu: iPhone 17 Pro też może nagrać zwykły Apple Log. Oznaczenia Apple Log 2 Zmora jeszcze nie zna, więc wtedy sprawdź w aplikacji, którą nagrywasz. iPhone 13 Pro nie nagrywa LOG. Kamery DJI z trybem D-Log: „D-Log (DJI)”. Tryb D-Log M to co innego: wybierz „Tabela od producenta…” i wskaż plik .cube pobrany ze strony DJI dla Twojego modelu. Tabela działa przed korekcją, a zwykły LUT na końcu, więc można używać obu. Świateł obciętych przez tabelę ekspozycja nie odzyska. Podpowiedź „Wygląda na LOG” niczego sama nie włącza. **Niesprawdzone na prawdziwych nagraniach D-Log i D-Log M.**
24. **Czat z AI.** Zakładka AI, na górze. Możesz pisać na swoim abonamencie (punkt 32) albo na własnym kluczu API. Przy kluczu za pytania płacisz bezpośrednio tej firmie. Gdy model Claude odmówi odpowiedzi, może odpowiedzieć inny model Claude. Claude Opus 5.6 na kluczu API wymaga, żeby Anthropic przechowywał dane przez 30 dni. Klucz leży tylko w pęku kluczy macOS. Po nowej wersji Zmory system może zapytać o dostęp do niego, wybierz „Pozwalaj zawsze”. Enter wysyła, Shift+Enter robi nową linię. Czat ma te same narzędzia i ograniczenia co połączenie z zewnątrz: sam niczego nie zmienia, a propozycję oglądasz przed i po nad czatem. Rozmowa znika po zamknięciu Zmory lub zmianie modelu. Panel otworzysz też w osobnym oknie. Czcionka to JetBrains Mono, jeśli masz ją w systemie, a bez niej podobna z macOS.
25. **Style.** Zakładka Kolor, kafelek Wygląd. Miniatury pokazują bieżącą klatkę w każdym stylu. „Siła” ustawia, ile stylu widać, „Na cały film” daje go wszystkim ujęciom. Styl leży nad korekcją i nigdy jej nie zmienia, więc najpierw wyrównaj ujęcia, a potem próbuj stylów. „Efekty” to poświata, czerwona obwódka świateł, przebłyski, kurz, rozjechane kolory i kaseta. „Zapisz jako styl…” zapamiętuje wygląd ujęcia dla innych projektów. „Przenieś wygląd do stylu” rozdziela wygląd i wyrównanie w starszych filmach.
26. **Historia zmian AI.** Zakładka AI, na dole. Każda zastosowana propozycja ma „Przed i teraz…” oraz „Przywróć kolor”, który cofa sam kolor i zostawia późniejsze cięcia. Lista zapisuje się w projekcie. W zakładce Kolor „Zapisz wersję…” zachowuje kilka kolorów ujęcia i przełącza je jednym kliknięciem.
27. **Zamiana i podmiana.** Upuść ujęcie na środek innego, a zamienią się miejscami. Upuść film z biblioteki na środek ujęcia, a zajmie jego miejsce z tą samą długością, kolorem i prędkością. ⌘ lub Shift zaznacza kilka ujęć, ⌘X, ⌘C, ⌘V i ⌘D działają na nich razem. Ruch myszy nad osią pokazuje klatkę pod kursorem.
28. **Projekt.** ⌘S zapisuje do tego samego pliku. Nowy montaż pyta o kształt, klatki i jakość albo dopasowuje się do pierwszych filmów. Eksport to przejmuje.
29. **Stabilizacja i ruch kadru.** Zakładka Ujęcie. Stabilizacja usuwa drgania i lekko przybliża obraz. „Ruch kadru w ujęciu” płynnie przesuwa kadr od początku do końca, na przykład „Powolny najazd”. Nagrania z dronów i kamer DJI, które zapisują ruch kamery w pliku (np. O4 Pro z wyłączonym RockSteady), Zmora stabilizuje dokładniej, „Z żyroskopu kamery”. Przycisk „Więcej…” otwiera ustawienia: największe przybliżenie, prostowanie obiektywu, trzymanie poziomu, usuwanie falowania i „Popraw żyroskop” dla dronów, które po stabilizacji dalej drżą. Projekt z tą stabilizacją ma format 18.
30. **Wiatr i mowa.** „Usuń wiatr” czyści dźwięk ujęcia. Przy muzyce suwak ściszania sprawia, że cichnie ona, gdy ktoś mówi.
31. **Muzyka z Instagrama.** Zmora jej nie pobiera. Jeśli masz własny plik, włącz przy nim „Tylko do montażu”: gra w podglądzie, a gotowy film jej nie ma. Bez pliku puść utwór na telefonie i wybierz „Stukaj rytm”. Cięcia i asystent używają Twoich stuknięć. Zmora podpowie, którą sekundę utworu ustawić w Instagramie.
32. **Czat na abonamencie.** W zakładce AI wybierz „Mam abonament Claude” albo „Mam abonament ChatGPT”. Zmora prowadzi przez trzy kroki: program tej firmy, zalogowanie, sprawdzenie. Dla Claude to Claude Code, dla ChatGPT program Codex. Logujesz się w ich oknie, Zmora nie widzi hasła ani pliku logowania i niczego z nich nie kopiuje. Pytania zużywają limit Twojego abonamentu, a po jego wyczerpaniu trzeba poczekać na odnowienie. Pomiary, układ osi i klatki (tylko za zgodą) trafiają do tej firmy, z którą rozmawiasz. Własne narzędzia tych programów są wyłączone, ale Codex nadal widzi kilka swoich, a tego, czy może czytać pliki spoza swojego folderu, nie sprawdzono. Zanim dasz Zmorę innym osobom, sprawdź aktualne warunki obu firm.
33. **Pasy kinowe.** „Dodaj → Pasy kinowe” wysuwa czarne pasy z góry i z dołu od głowicy. Przy zaznaczonej przebitce „Pasy na tę przebitkę” zamykają się dokładnie na niej. Wysokość, wsuwanie i wysuwanie ustawisz w zakładce Ujęcie, a długość przeciągniesz na osi. Napisy zostają nad pasami.
34. **Usuwanie obiektu.** Zakładka Ujęcie, „Usuń obiekt”. Zatrzymaj film tam, gdzie obiekt dobrze widać, kliknij „Zaznacz obiekt” i obrysuj go razem z cieniem. „Stałe miejsce” wybierz tylko dla plamki na obiektywie. „Pokaż próbę” robi krótki film przed i po i mówi wprost, czy wynik jest dobry. Dopiero „Usuń obiekt” liczy całe ujęcie w pełnej jakości, w tle. Obejrzyj wynik w ruchu.
    - **Trzy sposoby.** Łatka kopiuje czyste miejsce obok, na przykład niebo. Tło bierze prawdziwy obraz z innych chwil, gdy obiekt lub kamera się przesuwa. Dorysowanie wymyśla brakujące tło przez AI, tylko gdy nic innego nie pasuje.
    - **Udaje się:** ptak, śmieć, słup, plamka, znak przy ruchu kamery, osoba przechodząca. **Nie udaje się:** woda, gałęzie i trawa tuż przy kamerze, obiekt na pół kadru, obiekt zasłaniający to samo miejsce przez cały film bez modelu AI. Zmora wtedy podpowiada przycięcie, inny kadr albo przebitkę.
    - **Czas:** 60–90 s na 10 s nagrania 4K na iMacu, próba kilka–kilkanaście sekund. Najwyżej 4 obiekty w ujęciu. Podczas odtwarzania liczenie czeka.
    - **Gdy obiekt się zgubi,** widać od kiedy. Ustaw tam głowicę i kliknij „Wskaż ponownie”.
    - **Model AI** pobierasz sam przyciskiem: LaMa, 40 MB z huggingface.co. Zmora sprawdza sumę kontrolną i nie wysyła przy tym żadnych obrazów. Model usuniesz w „Projekty i miejsce na dysku…”.
    - Podmiana filmu w ujęciu kasuje usuwanie, bo dotyczyło poprzedniego nagrania.
35. **Kontrola przed eksportem.** Okno eksportu samo sprawdza film i wypisuje, co może być nie tak: czarna klatka, ucięty lub przesterowany dźwięk, zbyt duże powiększenie, brakujący plik, napis pod przyciskami Instagrama. „Pokaż” ustawia głowicę w tym miejscu. To tylko podpowiedzi, eksport możesz zacząć zawsze, o ile są wszystkie pliki.
36. **Równa głośność.** Przełącznik w oknie eksportu, włączony domyślnie. Cały film dostaje jedną głośność około −14 LUFS, a najgłośniejsze miejsca są łagodnie przytrzymane. Proporcje między muzyką a resztą zostają. Podgląd na osi gra po staremu.
37. **Zmiany AI na osi.** Gdy czeka propozycja, oś pokazuje kolorem, co dojdzie, co się zmieni i co zniknie. W zakładce AI, w części „Co przyjąć”, zostaw tylko wybrane rzeczy, na przykład kolor bez cięć, i kliknij „Zastosuj część”.
38. **Zdjęcia na osi.** Dodaj je jak filmy: ⌘I albo „Ze Zdjęć…” i przełącznik „Zdjęcia”. W bibliotece wybierz czas (3, 4, 6 lub 10 s) i kliknij „Dodaj do osi”. W zakładce Ujęcie zmienisz czas, kadr i włączysz „Powolny najazd”. Zmora robi ze zdjęcia nieruchomy film w `~/Library/Application Support/Lumora/Obrazy`, a samego zdjęcia nie zmienia. Najdłuższy bok to 4096 pikseli.
39. **Zapamiętany styl.** Zakładka AI. Wpisz stałe zasady, na przykład „mało przejść, cięcia na mocne uderzenia”. Asystent dostaje je przy każdym filmie. Może też sam zaproponować zasadę, ale zapisze się dopiero, gdy klikniesz „Zapamiętaj”. Zasadę poprawisz, wyłączysz lub usuniesz w tym samym miejscu. Najwyżej 20 zasad.
40. **Mikrofon w czacie.** Kliknij mikrofon obok „Wyślij” i mów. Tekst wpisuje się w pole wiadomości, możesz go poprawić i dopiero wysłać. Drugie kliknięcie kończy słuchanie. Za pierwszym razem macOS zapyta o mikrofon i rozpoznawanie mowy. Zmora słucha w języku programu. Mowę zamienia na tekst macOS. Gdy Mac nie umie tego sam, nagranie głosu trafia do Apple, a Zmora pokazuje to podczas mówienia.
41. **Język programu.** Zmora → Ustawienia… (⌘,) → Polski albo English. Zmienia się od razu cały program, „O programie”, instrukcja i język odpowiedzi asystenta. Nazwy plików i Twoje teksty zostają.
42. **Kafelki koloru.** Zakładka Kolor pokazuje kolor ujęcia jako rząd kafelków: Nagranie (odszumianie i profil LOG), Biel, Światło, Barwy, miejsca w kadrze i Wygląd (style, LUT, winieta, ziarno, ostrość). Kliknij kafelek, aby go ustawić. Przełącznik go wyłącza, a ustawienia zostają. Kolejność na liście to prawdziwa kolejność liczenia.
    - **Miejsca w kadrze.** „Dodaj miejsce” → Barwa, Osoba, Obiekt, Niebo, Głębia, Gradient, Owal albo Rysowany. Przy Barwie klikasz kolor na podglądzie. Kolor jest czytany z obrazu sprzed korekcji, a w LOG po zamianie na zwykły obraz. Najwyżej 6 miejsc i 12 kształtów w ujęciu.
    - **Łączenie.** „Dodaj kształt” dokłada do miejsca kolejny kształt: Dodaj, Odejmij albo Wspólna. Niebo bez niebieskiej kurtki to barwa i gradient jako część wspólna. Najwyżej 4 kształty w miejscu.
    - **Rysowany kształt.** Klikaj na podglądzie wokół miejsca, a na końcu kliknij pierwszy punkt albo „Gotowe”. Punkt przeciągniesz, kliknięcie krawędzi dodaje nowy, dwa kliknięcia w punkt zmieniają róg w łuk, a Backspace usuwa wybrany. Od 3 do 32 punktów. „Miękkość” zmiękcza brzeg. ⌘Z cofa każdy krok.
    - **Osobny ślad.** Zaznacz kształt, obejmij nim obiekt i kliknij „Śledź to miejsce”. Każdy kształt może iść za innym obiektem. Gdy obiekt zniknie, Zmora poda sekundę i kształt zostanie w ostatnim miejscu. „Popraw od tego miejsca” przesuwa ślad od głowicy albo szuka obiektu dalej. Tak działają gradient, owal i rysowany kształt.
    - **Własna kolejność.** Przeciągnij kafelek za uchwyt z trzema kreskami albo kliknij uchwyt i wybierz „Przesuń wyżej” lub „Przesuń niżej”. Obraz naprawdę liczy się w tej kolejności. Nagranie, Grupa i Wygląd mają kłódkę, a jej kliknięcie mówi dlaczego. „Zwykła kolejność” wraca do początku i nie rusza ustawień.
    - **Dokładne jasności.** Przełącznik w kafelku Nagranie. Miejsca jaśniejsze od bieli i ciemniejsze od czerni nie giną między kafelkami, więc jasne niebo można przyciemnić następnym kafelkiem. Nie wróci to, czego kamera nie zapisała.
    - **Format 23** dostaje tylko projekt z rysowanym kształtem, osobnym śladem, własną kolejnością albo dokładnymi jasnościami. Starsza Zmora i obecna Zmora na iPhone'a go nie otworzą.
    - **Osoba.** Zmora szuka jej w każdej klatce w tle, około pół sekundy na klatkę, więc 10 s filmu to 2–3 minuty. Zaczyna od klatki pod głowicą, możesz pracować dalej albo przerwać. Podczas odtwarzania czeka. Eksport sam dokończy brakujące klatki. Gotowe maski leżą obok proxy i widać je w „Projekty i miejsce na dysku…” jako „Maski osób”. W grupie zdjęć osoba nie działa.
    - **Obiekt.** Zatrzymaj film tam, gdzie rzecz dobrze widać, i kliknij ją na podglądzie. Wielobarwną kliknij w każdym kolorze. „Odejmij” albo klawisz ⌥ zaznacza to, co do niej nie należy, a kliknięcie punktu go usuwa. Gdy Zmora zgubi obiekt, poda sekundę: przejdź tam i kliknij go jeszcze raz.
    - **Niebo.** Nie trzeba nic klikać. Zmora nie rozumie, co widzi: jasna gładka ściana, śnieg i woda mogą zostać wzięte za niebo. Włącz „Pokaż wybrane miejsce”, obejrzyj ujęcie i odejmij złe miejsce owalem.
    - **Głębia.** Wybiera to, co blisko albo daleko. Wymaga modelu AI: Depth Anything V2 Small, około 99 MB z huggingface.co. Pobiera się tylko po kliknięciu, z kontrolą sumy. Potem działa bez internetu i nie wysyła filmów. Usuniesz go w tym samym kafelku. W lustrach, szybach i wodzie odległość bywa zła.
    - **Liczenie w tle.** Obiekt i niebo to około ćwierć sekundy na klatkę na iMacu z 2017 roku, czyli około 75 s na 10 s filmu. Możesz pracować dalej albo przerwać, a podczas odtwarzania liczenie czeka. Eksport sam dokończy brakujące klatki. Wyniki widać w „Projekty i miejsce na dysku…” jako „Maski obiektów, nieba i głębi”.
    - **„Pokaż wybrane miejsce”** zostawia w kolorze tylko to miejsce. Działa tylko na podglądzie.
    - **Starsze projekty** wyglądają tak samo. Ich miejsca działają przed korekcją całego kadru i tak pokazuje je lista. Nowe miejsca działają po Barwach. Projekt z nowymi możliwościami ma format 19 i nie otworzy się w starszej Zmorze ani w obecnej Zmorze na iPhone'a.
    - **Zamglenie.** Pokrętło w kafelku Światło. Zdejmuje mgiełkę z dalekiego planu, zwykle wystarczy 30–60%. Działa na cały kadr, nie w pojedynczym miejscu.
    - **Odszumianie.** Kafelek Nagranie. „Szum jasności” usuwa ziarno, a „Plamy koloru” kolorowe plamki z cieni. Kliknij „Dobierz”, a Zmora zmierzy szum i ustawi oba pokrętła. Gdy znikają drobne szczegóły, zmniejsz „Szum jasności”. Działa na nagranie przed całą korekcją, na cały kadr, i korzysta z klatki przed i po. Gdy włączasz je pierwszy raz w ujęciu, podgląd przygotuje się od nowa. Nagrania większe niż 1920 punktów podgląd odszumia po zmniejszeniu, a eksport w pełnym rozmiarze, więc eksport trwa dłużej. Projekt z odszumianiem ma format 22 i nie otworzy się w starszej Zmorze ani w obecnej Zmorze na iPhone'a.
    - **Wyrównaj skaczącą jasność.** Przełącznik w kafelku Światło. Zmora mierzy ujęcie w tle, pokazuje postęp i można to przerwać. Potem widać liczbę skoków i wykres: szara linia to nagranie, miedziana to wynik. Usuwa tylko nagłe zmiany całego kadru do 1,5 EV, a zachód słońca zostaje. Należy do ujęcia, więc „Kopiuj” i „Wszędzie” go nie przenoszą.
    - **Pipeta bieli.** Kafelek Biel. Kliknij na podglądzie coś, co było szare lub białe, np. asfalt albo chmurę. Zmora ustawi temperaturę i odcień. Miejsce prześwietlone albo za ciemne odrzuci i powie dlaczego.
    - **Punkty koloru.** Włącz „Zmiana koloru w ujęciu”, ustaw głowicę i kliknij „Dodaj punkt”. Kolor przechodzi równo od punktu do punktu. Punkt klikniesz, aby go zmienić, i przeciągniesz, aby go przesunąć. Zostaje przy swojej chwili nagrania także po cięciu i zmianie prędkości.
    - **Krzywe barw.** Pod krzywymi w kafelku Barwy i w każdym miejscu. Wybierz, co wybiera kolor i co się zmienia, np. „Odcień → nasycenie”. Pipeta doda punkt koloru klikniętego na podglądzie, a potem przeciągasz go w górę albo w dół. Szarości zostają bez zmian. Kropka oznacza krzywą, która już działa.
    - **Nowe niebo.** Na dole zakładki Kolor „Wymień niebo”: Czyste niebo, Białe chmury, Zachód słońca, Pochmurne albo „Mój obraz…”. Ustawiasz położenie, wielkość, miękkość brzegu, jasność nieba i światło na ziemi. Zmora najpierw znajduje niebo, a potem mierzy ruch kamery. Gdy pomiar jest niepewny, mówi o tym. Obrotu i przesuwania kamery niebo pilnuje, przybliżania obiektywem nie. Korekcja ujęcia nie zmienia nowego nieba, a styl i LUT tak. Do czasu policzenia podgląd pokazuje stare niebo.
    - **Format 24** dostaje tylko projekt z obiektem, niebem, głębią, krzywymi barw albo nowym niebem. Starsza Zmora i obecna Zmora na iPhone'a go nie otworzą.
    - **Format 20** dostaje tylko projekt z zamgleniem, punktami koloru albo wyrównaną jasnością. Starsza Zmora i obecna Zmora na iPhone'a go nie otworzą.
43. **Wspólny wygląd filmu.** Zakładka Kolor.
    - **Dopasuj do wzoru.** Stań na ujęciu, które wygląda dobrze, i kliknij „Ustaw jako wzór”. Potem wybierz „To ujęcie”, „Zaznaczone” albo „Wszystkie”. Zmora ustawi zwykłe kafelki Biel, Światło i Barwy, więc wszystko poprawisz ręcznie, a ⌘Z cofa całość. Miejsc, stylów, LUT i grup nie rusza. Gdy sceny mają inne kolory, dopasuje samo światło. Gdy różnią się za bardzo, jak dzień i noc, zostawi ujęcie i powie dlaczego.
    - **Grupy.** Zaznacz kilka ujęć i wybierz „Grupa → Nowa grupa z zaznaczonych”. Na liście pojawi się kafelek „Grupa”. Gdy go klikniesz, zmieniasz wszystkie ujęcia grupy naraz, a napis nad kafelkami mówi, które. Każde ujęcie ma też nadal swoje ustawienia. Grupa działa po miejscach w kadrze, a przed Wyglądem. Odszumiania i zamglenia grupa nie ma, ustawiasz je w każdym ujęciu.
    - **Wykresy.** Obok histogramu i przebiegu są Parada (czerwony, zielony i niebieski osobno) i Wektory (same kolory). Skóra leży zwykle blisko kreski „skóra”.
    - **Skóra.** „Dodaj miejsce” → Skóra. Działa dla różnych karnacji i mówi, czy odcień jest naturalny. Drewno i piasek mają podobny kolor, wtedy kliknij „Tylko na osobie”. Podpowiedź wyłapuje mocny zafarb, a słabszego może nie zauważyć. Przy kolorowym świetle inny odcień może być zamierzony.
    - Projekt z grupą koloru ma format 21 i nie otworzy się w starszej Zmorze. Samo dopasowanie nie zmienia formatu.
44. **Instrukcja obsługi.** Menu Zmora albo Pomoc (⌘?). Rozdział na każdą część programu, z przykładami i obrazkami, po polsku i angielsku. Działa bez internetu.

**Skróty:** strzałki o jedną klatkę, J K L przewijanie, Q i W przycinają do głowicy, ⌘I import, ⌘O otwórz, ⌘S zapisz, ⌘E eksport, ⌘Z i ⇧⌘Z cofnij i ponów, spacja odtwarza, I i O ustawiają początek i koniec, ⌘B dzieli, ⌘X, ⌘C, ⌘V i ⌘D wycinają, kopiują, wklejają i powielają ujęcia, M znacznik, ⌘T napis, Delete usuwa. W bibliotece E dodaje fragment na oś, Q kładzie go jako przebitkę.

## Zmiany od 0.1.3

- **0.2.0** Cięcie nie otwiera plików ponownie. Konwersja HDR i znaczniki Rec.709. Wskazywanie brakujących plików, datowane kopie robocze, miniatury na osi. Klatka źródła zostaje po pauzie także wtedy, gdy kursor wjechał na miniaturę podczas odtwarzania.
- **0.3.0** Proxy na żądanie: 540p i 720p, ProRes Proxy i H.264, kolejka, pauza, anulowanie, kontrola miejsca.
- **0.4.0** Przeciąganie, krawędzie, przebitki, muzyka, głośność, fala dźwięku, prędkość.
- **0.5.0** Import z Apple Photos.
- **0.6.0** Korekcja koloru, LUT, wskaźniki, Metal i CPU.
- **0.6.1** Nowy wygląd: grafit, miedź i stal. Pokrętła z wpisywaniem wartości, miernik głośności przy podglądzie. Format projektu bez zmian.
- **0.7.0** Sterowanie z rozmowy z Claude lub Codex przez MCP: pomiary, próby koloru, propozycje z podglądem.
- **0.7.1** Wybrane barwy w zakładce Kolor: osobny odcień, nasycenie i jasność dla ośmiu barw. Asystent mierzy strefy kadru i udział barw, także bez klatek. Projekt z ustawionymi barwami ma format 4 i nie otworzy się w 0.7.0. Pozostałe projekty bez zmian.
- **0.7.2** Maski w zakładce Kolor: gradient (np. samo niebo) i owal (np. twarz), do czterech na ujęcie. Każda ma własne pokrętła, koła, barwy i krzywe. Kształt ustawiasz kółkami na podglądzie. Asystent też może proponować maski. Projekt z maskami ma format 5 i nie otworzy się w starszych wersjach.
- **0.7.3** Formaty na telefon i kadrowanie ujęć. Asystent wybiera ujęcia z zaznaczonych filmów, zmienia prędkość na odcinkach, ogląda klatki ze wskazanych chwil i mierzy ruch w czasie. Projekt z innym formatem niż 16:9 lub z kadrowaniem ma format 6 i nie otworzy się w starszych wersjach.
- **0.7.4** Zmiana rozmiaru paneli myszą, postęp pobierania z iCloud, zapamiętany przełącznik klatek. Format projektu bez zmian.
- **0.7.6** Rozmycie ruchu: smuga i pęd. Dźwięki otoczenia z internetu przez asystenta, za osobną zgodą. Rytm muzyki dla asystenta. Słowa opisujące obraz. Backspace znów usuwa zaznaczone ujęcie albo dźwięk. Numer 0.7.5 pominięty. Projekt z włączonym rozmyciem ma format 7 i nie otworzy się w starszych wersjach. Pozostałe projekty bez zmian.
- **0.7.7** Własna ikona programu. Kolor zmienny w czasie ujęcia, winieta i ziarno, lista wczytanych LUT. Asystent wybiera LUT i jego siłę, ustawia kolor na początku i na końcu ujęcia, winietę i ziarno. Numery elementów na osi. Siatka miniaturek z trzema widokami. Narzędzia układają się w kolumny zamiast się rozciągać. Projekt z kolorem zmiennym w czasie, winietą lub ziarnem ma format 8 i nie otworzy się w starszych wersjach. Pozostałe projekty bez zmian.

- **1.0** Muzyka w bibliotece i uderzenia na osi. Podział ekranu na 2–3 filmy. Napisy, pliki SRT, przejścia i znaczniki. Własny eksport: MP4 i MOV, H.264 i HEVC, 4K, 10 bitów, ustawienie dla Instagrama, dodawanie do Zdjęć, przerwanie eksportu. Porządki na dysku i pakowanie projektu. Nazwa nowego projektu. Prędkość osobnych dźwięków. Asystent układa cały montaż pod muzykę w jednej propozycji, dzieli ekran, dodaje napisy, przejścia i znaczniki. Daty po polsku. Format projektu 9.
- **1.1** Film w 30 lub 60 kl./s. Jakość „Najwyższa”. Płynne zwolnienie z dorabianiem klatek. Śledzenie obiektu dla kadru, maski i środka pędu. Eksport HDR. Profile Apple Log i Apple Log 2. Asystent korzysta z klatek, płynnego zwolnienia, śledzenia i profili. Format projektu 10 tylko przy użyciu tych funkcji.
- **1.4** Czat z AI w programie na własny klucz API, także w osobnym oknie. Style i efekty. D-Log i tabela od producenta, rozpoznawanie Apple Log zapisanego w pliku. Historia zmian AI i wersje koloru. Zamiana i podmiana ujęć, zaznaczanie wielu, podgląd pod kursorem. Stabilizacja, ruch kadru, usuwanie wiatru, ściszanie muzyki pod mową, muzyka tylko do montażu, stukanie rytmu. Zawiera rzeczy planowane jako 1.2 i 1.3. Format projektu 11–13 tylko przy użyciu tych funkcji.
- **2.5** Kolor w kafelkach, które można wyłączać i przestawiać. Miejsca w kadrze: kliknięty obiekt, niebo, osoba, barwa, głębia, gradient, owal i rysowany kształt, łączone ze sobą, każdy z własnym śladem. Krzywe barw z pipetą, podmiana nieba, usuwanie zamglenia, odszumianie, wyrównanie skaczącej jasności, pipeta bieli i kolor w punktach w czasie. Dopasowanie ujęć do wzoru, grupy koloru, parada, wektoroskop i zakres skóry. Asystent zna spis możliwości programu, układa film presetem, zmienia kolejność ujęć, dodaje grupy zdjęć i napisy SRT, usuwa muzykę z osi i przygotowuje ustawienia eksportu. Pamięć projektu i „Notatka projektu”. Formaty projektu 19–25 tylko przy użyciu tych funkcji, nie otworzy ich starsza Zmora ani Zmora na iPhone'a. Projekt z iPhone'a z nowościami z 30 grudnia otwiera się, ale czas trwania efektów, rentgen, kolory napisów i wygląd „Blok” giną po zapisie na Macu.
- **2.4** Nagrywanie muzyki z innej aplikacji prosto z systemu, bez mikrofonu: „Nagraj z Maca” w „Moich utworach”. Zmora ucina ciszę, mierzy tempo i oznacza nagranie „Tylko do montażu”. macOS prosi przy tym o zgodę na nagrywanie ekranu, a Zmora zapisuje tylko dźwięk. Pasy kinowe mają na osi widoczne uchwyty do wydłużania i skracania. Format projektu bez zmian.
- **2.3** Projekty z iPhone'a otwierają się bez strat. Grupy zdjęć: stos, seria, siatka, odbitki, zdjęcie w zdjęciu i taśma, także w presetach. Nowy preset „Trzy ekrany” oraz dodatki: ruch napisów, dźwięki na cięciach i rozmycie. Sześć animacji napisów i wybór czcionki. Efekty: chmura punktów i kolorowe ASCII. 25 wbudowanych dźwięków. „Moje utwory” wspólne dla wszystkich projektów, z zapisem do folderu i wczytaniem na iPhonie lub drugim Macu. Przy eksporcie przełącznik „Muzyka z montażu”. Asystent ustawia animację, czcionkę i miejsce napisu oraz dodaje wbudowane dźwięki. Wersja 2.2 pokaże grupę jako jedno zdjęcie i zgubi ją przy zapisie.
- **2.2** Presety: dziewiętnaście gotowych pomysłów na film, z filmów, zdjęć albo jednych i drugich. Program sam wybiera najlepsze miejsca nagrań i układa je do rytmu muzyki, a podgląd gra przed ułożeniem. Osobny wybór wyglądu, długości, tempa, kształtu i tekstu. Własny czas trwania do 10 minut, „Inne ujęcia” i własne presety. Ruch zdjęcia w Inspektorze. Live Photos jako zdjęcia albo ruchome filmy. Ujęcie przeciągnięte pod główną ścieżkę też tworzy nową ścieżkę. Pierwsze oglądanie filmów 4K 120 kl./s w 10 bitach jest prawie trzy razy szybsze. Format projektu bez zmian.
- **2.1** Podgląd na żywo nadąża za filmami 4K 120 kl./s, a stabilizacja z żyroskopu nie skacze: każda klatka dostaje ruch ze swojej chwili. Do włączenia: renderowanie ujęć z żyroskopem w tle, z kreską nad ujęciem i procentem. Cięcia do rytmu muzyki proponowane bez AI, od razu po nagraniu z mikrofonu. Żyletka pod klawiszem B. Oś zmniejsza się tak, że ujęcia są małymi kwadratami. Miniatury efektów z klatki użytkownika. Wyszukiwanie w instrukcji. Format projektu bez zmian.
- **2.0** Stabilizacja z żyroskopu kamery dla nagrań DJI, np. O4 Pro. Każda stabilizacja liczy się od razu po włączeniu. Zakładka Efekty: pogoda, ruch, akcenty i styl obrazu, także na uderzeniach muzyki. Wycinanie osoby z tła: rozmyte tło, kolorowa osoba, napis i śnieg za człowiekiem. Pięć przejść w ruchu. Rytm utworu puszczonego z telefonu przez mikrofon. AI proponuje to wszystko. Instrukcja opisuje, co rozpoznaje sam Mac. Nowe kolory: błękit dla dźwięku, złoto dla napisów i wartości, koral dla przesterowania. Pokrętła kręcą się też kółkiem i gładzikiem myszy. Każde ujęcie trzyma swoją głośność do końca, także przed cichszym lub głośniejszym. Spacja odtwarza film także wtedy, gdy panel AI jest w oknie. Format projektu 17 tylko z efektami, wyciętą osobą lub nowym przejściem, a 18 tylko ze stabilizacją z żyroskopu.
- **1.9** Filmy jeden nad drugim, transformacja z uchwytami, kłódka, oko i głośnik przy ścieżkach. Widoczny kawałek przy przeciąganiu, większy podział ekranu z upuszczaniem. Zawartość ujęcia i samo cięcie z klawiszem ⌥, klawisze strzałek, J K L, Q i W. Krzywa prędkości, wyostrzenie, eksport fragmentu, muzyka na długość filmu. AI może to wszystko proponować i usuwa też całe ujęcia. Format projektu 16 tylko przy użyciu nowych funkcji.
- **1.8** Nowa nazwa ZMORA i ikona. Kontrola przed eksportem, równa głośność, zmiany AI na osi z wyborem części, zdjęcia na osi, zapamiętany styl. Mikrofon w czacie, wersja angielska i instrukcja obsługi w menu. Format projektu bez zmian.
- **1.7.1** Modele ChatGPT, np. Astra, na abonamencie widzą oś czasu i narzędzia Zmory. Dorysowane tło lepiej trafia w kolor. Okno „O programie Zmora” z opisem i obrazkami: pokazuje się raz po włączeniu nowej wersji, potem z menu Zmora, z menu Pomoc albo po kliknięciu numeru wersji na dole okna.
- **1.7** Usuwanie obiektów z trzema sposobami, próbą i jasną oceną, czarne pasy kinowe, czat na abonamencie Claude lub ChatGPT. Zawiera wszystko z 1.4, 1.5 i 1.6, które nie miały osobnych wydań. Poprawka: plik płynnego zwolnienia z nagrania LOG nie dostaje już oznaczeń koloru, których nagranie nie miało. Format projektu 14 (pasy) i 15 (usunięty obiekt) tylko przy użyciu tych funkcji.

## Połączenie z asystentem

„Kopiuj ustawienia połączenia” w zakładce AI daje gotowy wpis dla Claude, Claude Code i Codex. Ustawia się go raz, bo adres `~/Library/Application Support/Lumora/lumora-mcp` prowadzi zawsze do ostatnio połączonej wersji. Zmora musi być otwarta.

- Po aktualizacji z 0.7.2 lub starszej zacznij nową rozmowę, bo trwająca pamięta starą listę narzędzi. Od 0.7.3 Zmora zgłasza zmianę listy sama, przy najbliższym użyciu narzędzia.
- Asystent ma szesnaście narzędzi: odczytaj_montaz, zmierz_obraz, sledz_obiekt, sprawdz_usuniecie, zmierz_dzwiek, zmierz_rytm, szukaj_dzwieku, pokaz_klatki, odczytaj_biblioteke, zmierz_filmy, pokaz_klatki_filmu, odczytaj_luty, odczytaj_style, zaproponuj_zmiany, stan_propozycji, zaproponuj_zasade. Nie może zatwierdzić zmian ani eksportować. Kolejność zmienia tylko przez zamianę dwóch ujęć.
- Ustawia te same kafelki i miejsca co Ty, także rysowany kształt, osobny ślad kształtu, kolejność kafelków i dokładne jasności. Kolejności nie zmienia bez powodu i zawsze pokazuje ją w propozycji. Mierzy obraz w miejscu i poza nim, jego udział w kadrze i to, czy miejsce skacze między klatkami. Klatkę z pokazanym miejscem dostaje tylko przy włączonym „Pozwól wysyłać klatki”. Opis propozycji mówi, który kafelek się zmienia.
- Wczytane tabele LUT widzi pod oznaczeniami L1, L2… razem z opisem w liczbach, bez nazw. Nazwy obok oznaczeń widzisz w zakładce Kolor.
- Nie dostaje nazw plików ani ścieżek. Treść napisów i nazwy znaczników widzi. Poza osią widzi tylko filmy i muzykę zaznaczone w zakładce AI (F1…, M1…), za to w całości. Zaznaczenie znika po zamknięciu Zmory. Klatki tylko przy włączonym „Pozwól wysyłać klatki”. Zmora pamięta ten przełącznik także po zmianie montażu i ponownym otwarciu, dopóki go nie wyłączysz. Wysyła klatki tylko z bieżącego zakresu i zaznaczonych filmów.
- Pomiary filmów i przebiegu ujęcia zawierają słowa opisujące obraz, np. „rower”, „droga”, „las”. Rozpoznaje je Twój Mac bez internetu, z krótkiej stałej listy. Obraz nie opuszcza komputera, ale słowa trafiają do asystenta także bez zgody na klatki.
- Może zaproponować kolor, głośność i zanikanie, usunięcie fragmentu, prędkość i rozmycie na odcinkach, format, kadr, dźwięk otoczenia pod ujęciem, muzykę z biblioteki, podział ekranu, napisy, przejścia, znaczniki, płynne zwolnienie, śledzenie obiektu, liczbę klatek filmu, profil nagrania, styl z efektami, stabilizację, usuwanie wiatru, ściszanie muzyki pod mową, ruch kadru, zamianę i podmianę ujęć, wersje koloru, metronom, pasy kinowe, usunięcie obiektu po próbie i dodanie fragmentów zaznaczonych filmów na koniec osi. Całego ujęcia nie usunie. Nie usunie też fragmentu pod przebitką ani nie zmieni prędkości ujęcia, nad którym leży przebitka.
- Połączenie działa tylko na tym komputerze i tylko dla Twojego konta, bez portu sieciowego. Domyślnie jest wyłączone.

## Cięcia do muzyki

Dodaj muzykę i napisz w rozmowie „dopasuj cięcia do muzyki”. Asystent dostaje ze Zmory czasy uderzeń, początki taktów i mocne wejścia, a potem proponuje cięcia i prędkość. Muzyka zostaje w miejscu. Analiza działa na Twoim Macu, bez internetu i bez zgody na klatki. Rozpoznaje metrum 4/4. Gdy rytmu nie ma, Zmora mówi „nie wykryto”, zamiast zgadywać. Możesz też zacząć od muzyki: dodaj ją do biblioteki, zaznacz w „Muzyka do przejrzenia” i poproś o montaż pod nią. Oś może być pusta.

## Dźwięki otoczenia

Napisz w rozmowie na przykład „dodaj cichy wiatr w drzewach do ujęcia 2”. Asystent wyszuka nagranie, a Zmora pokaże propozycję. „Obejrzyj przed i po…” odtwarza ją z dźwiękiem. W zakładce AI lista „Znalezione dźwięki” pozwala odsłuchać inne wyniki.

- **Zgoda.** Najpierw włącz „Pozwól szukać dźwięków w internecie” w zakładce AI. Przełącznik jest domyślnie wyłączony i pamiętany po zamknięciu. Bez niego Zmora nie szuka i nie pobiera.
- **Co wychodzi do sieci.** Do `api.openverse.org` tylko hasło, do 60 liter, cyfr i spacji, na przykład „wind in trees”. Do `cdn.freesound.org` tylko prośba o wybrane nagranie. Oba serwery widzą adres internetowy komputera, jak każda strona. Zmora nie wysyła filmów, nazw plików, danych o Tobie ani o systemie. Każde hasło widać w „Ostatnich działaniach”.
- **Co wraca.** Tylko nagrania na licencji CC0, bez obowiązku podawania autora. Mp3 128 kb/s, do 60 MB. Zmora sprawdza licencję, adres, rozmiar i to, czy plik jest dźwiękiem.
- **Czas.** Serwer nagrań jest wolny: pobranie trwa około jednej piątej długości nagrania, na przykład minutę dla pięciu minut. Idzie w tle, a asystent ponawia propozycję, gdy plik jest gotowy.
- **Limit.** Openverse pozwala na 10 wyszukiwań na dobę. Powtórzone hasło nie zużywa limitu, bo wyniki zostają na dysku.
- **Pliki.** `~/Library/Application Support/Lumora/Dzwieki`, obok każdego nagrania opis z tytułem, autorem i stroną. Zmora ich nie kasuje, bo mogą być w zapisanych projektach. Projekt nie zawiera samego nagrania, więc na drugi Mac trzeba je przenieść osobno.
- **Na osi.** Dźwięk jest przypięty do ujęcia i jedzie razem z nim. Po skróceniu, podziale lub zmianie prędkości nie wchodzi na następne ujęcie. Po usunięciu ujęcia znika razem z nim. Muzyka działa jak dotąd. Zbyt krótkiego nagrania Zmora nie zapętla, tylko odmawia.

## Sprawdzone przez autora na prawdziwych filmach • 23 grudnia 2026

Pełne pliki 4K 60 kl./s z iPhone'a i DJI O4 Pro, nagrania LOG z iPhone'a 17 Pro Max, kilkanaście pociętych filmów w jednym montażu, dopasowanie do muzyki, asystenci AI oraz praca na MacBooku z M1. Punkty „Niesprawdzone” niżej opisują stan z dnia tamtych testów.

## Weryfikacja mikrofonu, języka i instrukcji • 23 grudnia 2026, iMac Intel

- Wszystkie grupy testów, regresja i nowa grupa „jezyk”: każdy tekst okien ma angielski odpowiednik z tymi samymi wartościami. Kod kompiluje się też dla Apple Silicon.
- Okna i strony opisu obejrzane po polsku i angielsku na zrzutach.
- Niesprawdzone: mikrofon z prawdziwym głosem, pytania macOS o zgodę oraz menu w zbudowanej aplikacji. Na tym Macu mowę rozpoznają serwery Apple, bo system nie ma tu polskiego ani angielskiego rozpoznawania bez internetu.

## Weryfikacja pięciu nowych funkcji • 23 grudnia 2026, iMac Intel

- Wszystkie dotychczasowe grupy testów, regresja oraz nowe grupy „glosnosc”, „kontrola”, „czesci”, „obraz” i „pamiec”. Kod kompiluje się też dla Apple Silicon.
- Głośność sprawdzona na sygnałach wzorcowych EBU. Gotowy plik ma −14,0 LUFS.
- Zdjęcie: barwy zgodne z oryginałem, także Display P3, obrót aparatu, płynny najazd w gotowym pliku. 12 Mpx przygotowuje się w około 1 s.
- Okna obejrzane na obrazach z osobnego, pustego katalogu: oś z propozycją, zdjęcie, eksport, zakładka AI.
- Niesprawdzone: klikanie w gotowym programie, obraz zdjęcia w odtwarzaczu na ekranie, import zdjęć z aplikacji Zdjęcia, prawdziwe pliki HEIC z iPhone'a, zasady w prawdziwej rozmowie z AI, Mac z M1.

## Weryfikacja 1.7.1 • 23 grudnia 2026, iMac Intel, Radeon Pro

- Astra odpowiadała, ale nie widziała montażu, bo Zmora wyłączała w Codexie funkcję potrzebną do wywoływania narzędzi. Sprawdzone prawdziwym programem Codex 0.180 z udawanym serwerem: przed poprawką 0 wywołań narzędzia, po niej wywołanie dochodzi. Zapis pliku przez Codexa został odrzucony.
- Prawdziwy model LaMa na tym Macu: pierwsze wczytanie około 13 s, potem około 0,3 s na obraz. Próba 2,8 s, film 1,5 s gotowy w 2,7 s. Sześć zdjęć krajobrazów w małym rozmiarze: skały, droga i woda łączą się dobrze. Na płaskiej ilustracji zostaje lekki fioletowy ślad.
- Okno z opisem: wszystkie obrazki się wczytują, kopiowanie przykładów działa, połączenie z siecią jest zablokowane.
- Niesprawdzone: rozmowa z prawdziwą Astrą na koncie użytkownika, dorysowanie na prawdziwych nagraniach, Mac z M1.

## Weryfikacja 1.7 • 23 grudnia 2026, iMac Intel, Radeon Pro

Wszystkie wcześniejsze testy oraz grupy „abonament”, „pasy” i sześć grup „usuwanie”.

- Usuwanie na filmach sztucznych, w których prawdziwe tło jest znane: błąd w miejscu obiektu 0,0054, a sam zapis pliku daje 0,0055. Przed usunięciem było 0,22. Poza maską obraz się nie zmienia, wypełnienie nie miga.
- Działa w 10 bitach, HDR, LOG, 23,976 i 60 kl./s i przy nierównych klatkach. Czasy klatek zostają te same. Podział, przycięcie i kolor nie liczą od nowa.
- Wydajność 4K, 10 bitów: 10 s nagrania liczy się 60–90 s, próba 2–9 s, pamięć około 350 MB.
- Pobieranie modelu sprawdzone na podstawionych plikach: zła suma, brak internetu, jedno pobranie. Dorysowanie sprawdzone zastępczym modelem.
- Okno: obrys, próba, zmiana sposobu, liczenie w tle, przed i po, eksport, cofanie.
- Niesprawdzone: prawdziwe nagrania z niechcianym obiektem, prawdziwa rozmowa na obu abonamentach, Mac z M1.

## Weryfikacja 1.4 • 23 grudnia 2026, iMac Intel, Radeon Pro

Wszystkie wcześniejsze testy oraz grupy „zmiany”, „stabilizacja”, „wiatr”, „style”, „dlog”, „dodatki” i „czat”.

- Style na kopii montażu z roweru (26 ujęć, 36,9 s, każde z inną korekcją): korekcja zostaje bez zmian, każdy styl i efekt rysuje się na wszystkich ujęciach. Eksport: 22 s bez stylu, 24,5 s ze stylem, 25,3 s ze stylem i dwoma efektami.
- Ten montaż ma już ciemny wygląd w korekcji, więc „Mroczny” przyciemnia go drugi raz. Do tego służy „Przenieś wygląd do stylu”.
- D-Log: wartości zgodne z dokumentem DJI. Rodzaj LOG odczytany z prawdziwego nagrania z iPhone'a: Apple Log.
- Czat: rozmowa, propozycja, zatrzymanie, zły klucz i ponawianie sprawdzone na udawanych odpowiedziach, bez prawdziwego klucza i bez kosztów.
- Niesprawdzone: czat z prawdziwym kluczem i nazwy modeli OpenAI, prawdziwe nagrania D-Log i D-Log M, ocena stylów i efektów w ruchu, wygląd HDR na ekranie HDR, Mac z M1, dodanie do prawdziwej biblioteki Zdjęć.
- Znane: przy stabilizowanym ujęciu ramka śledzenia na podglądzie nie uwzględnia poprawki drgań.

## Weryfikacja 1.1 • 22 grudnia 2026, iMac Intel, Radeon Pro

Wszystkie wcześniejsze testy oraz grupy „klatki”, „plynnie”, „sledzenie” i „hdr”.

- 60 kl./s: 2 s nagrania w 60 klatkach dają 120 różnych klatek na swoich miejscach, dźwięk zgodny.
- Dorobione klatki porównane z prawdziwymi, które usunięto z Twoich nagrań: lot FPV 35–42 dB zamiast 22–26 dB przy powtarzaniu, iPhone 32 zamiast 20, kamera na rowerze 29–30 zamiast 21–25. Liczenie: ok. 0,05 s na klatkę 1080p i 0,07 s na klatkę 4K. Cięcie w środku nagrania nie miesza dwóch miejsc.
- Śledzenie: na filmie sztucznym błąd poniżej 3% szerokości. Na czterech prawdziwych nagraniach rowerzystów ślad trzyma się osoby, 4–5 s nagrania liczy się ok. 2 s.
- HDR: nagranie HLG bez korekcji przechodzi bez zmian, biel zwykłego filmu trafia na 75%, znaczniki pliku są poprawne.
- Apple Log: wartości zgodne z opublikowanymi, szarość 18% i biel na właściwych miejscach.
- Niesprawdzone: prawdziwe nagrania Apple Log i D-Log M, wygląd HDR na ekranie HDR, Mac z M1, rozmowa z asystentem w nowym czacie, dodanie do prawdziwej biblioteki Zdjęć.

## Weryfikacja 1.0 • 22 grudnia 2026, iMac Intel, Radeon Pro

Wszystkie wcześniejsze testy oraz grupy „muzyka”, „podzial”, „eksport”, „sprzatanie” i „napisy”.

- Eksport H.264 1080p zachowuje 77% siły ziarna, wcześniej około 50%. W 10 bitach płynne przejście jasności ma 66 stopni zamiast 17. Film 1,5 s: 1080p 1,6 s, HEVC 2,8 s, 10 bitów 7,5 s, 4K 4,7 s. Wszystkie kodeki liczy karta graficzna. Przerwany eksport nie zostawia pliku.
- Napisy mieszczą się w kadrze w każdym formacie, stylu i miejscu, także długie słowa i 280 znaków. Idą za obrazem przy cięciu, zmianie prędkości i przestawianiu.
- Przejścia: kolory zgodne ze wzorem, dźwięk bez dziury w środku, długość filmu bez zmian, bez czarnych klatek przy krótkich ujęciach i braku zapasu.
- Asystent nie widzi w klatkach jednego ujęcia ani sąsiada, ani nagrania zza cięcia.
- Okno: pisanie napisu, przeciąganie, cofanie do stanu początkowego, podział ekranu, eksport i pakowanie.
- Niesprawdzone: prawdziwe nagrania i muzyka, Mac z M1, dodanie filmu do prawdziwej biblioteki Zdjęć, rozmowa z asystentem w nowym czacie, spakowany projekt na drugim komputerze.
- Nie ma jeszcze: profili kamer DJI, GoPro i iPhone (LOG), eksportu HDR.

## Weryfikacja 0.7.7 • 22 grudnia 2026

- Kolor w czasie: obraz zgodny ze wzorem do 0,004 (jeden poziom z 255), tak samo na Metalu, procesorze i w eksporcie. Podział ujęcia nie daje skoku koloru.
- Winieta: zgodna ze wzorem na obu silnikach, także w pionowym filmie. Czarne pasy zostają czarne.
- Ziarno: stała jasność, ta sama klatka ma zawsze to samo ziarno. Eksport systemowy (ok. 11 Mb/s) zostawia około połowy jego siły.
- Zapis w formacie 8, odczyt starszych projektów, odmowa błędnych danych.
- Asystent: LUT pod oznaczeniem i bez nazwy, oba końce ujęcia, winieta i ziarno, odmowy złych wartości.
- Okno: trzy widoki biblioteki, wąskie i szerokie panele, zmiana koloru, wklejanie, cofanie, Backspace.
- Niesprawdzone: prawdziwe nagrania, rozmowa z asystentem w nowym czacie, komputer z M1.

## Weryfikacja rytmu i klawisza Backspace • 22 grudnia 2026

- Kliknięcia i mocno skompresowana perkusja przy 85, 120 i 170 uderzeniach na minutę: tempo z błędem do 0,5, każde uderzenie do 0,03 s. Przy tempie rosnącym 100→106 do 0,04 s.
- Muzyka przesunięta, przycięta i zwolniona do 0,8×: uderzenia zgadzają się z wyeksportowanym plikiem do 0,03 s. Dźwięk spoza dozwolonego zakresu nie zmienia wyniku.
- Szum, cisza i nierówne stuknięcia dają „nie wykryto”. 4 minuty dźwięku: ok. 0,3 s na iMacu, bez zauważalnego wzrostu pamięci.
- Backspace i Delete usuwają zaznaczone ujęcie albo dźwięk w każdej zakładce. Sprawdzone prawdziwymi klawiszami w oknie. W polu z liczbą kasują tylko cyfry.

Niesprawdzone: uderzenia na prawdziwej muzyce, porównane z odsłuchem.

## Weryfikacja dźwięków otoczenia • 22 grudnia 2026

Wszystkie wcześniejsze testy oraz nowa grupa „dzwieki”, bez internetu, z podstawionym serwerem.

- Wiatr pod ujęciem 2 ma właściwy czas, głośność i zanikanie i słychać go w wyniku. Projekt zapisany i otwarty ponownie brzmi tak samo.
- Skrócenie, podział, prędkość, przesunięcie i usunięcie ujęcia: dźwięk nie wchodzi na następne ujęcie, muzyka bez zmian.
- Odmowy: brak lub wycofanie zgody, licencja inna niż CC0, obcy adres także po przekierowaniu, za duży plik, plik niebędący dźwiękiem, za krótkie nagranie, wyczerpany limit, zmiana montażu w trakcie pobierania.
- Próba z prawdziwym internetem: „wind in trees” dało 10 nagrań CC0, a wybrane mp3 (4 min 44 s) pobrało się w około 85 s i zagrało pod ujęciem w zmiksowanym montażu.

Niesprawdzone: rozmowa z prawdziwym asystentem i kliknięcie odsłuchu w oknie Zmory. Wygląd panelu sprawdzono na obrazie z przykładowymi wynikami.

## Weryfikacja 0.7.4 • 22 grudnia 2026

Wszystkie wcześniejsze testy oraz grupa „uklad”: każdy panel zatrzymuje się na swojej granicy, podgląd ma zawsze co najmniej 460 × 250, a małe okno nie psuje zapamiętanych rozmiarów. Granice sprawdzone zdarzeniami myszy w prawdziwym oknie. Postęp pobierania sprawdzony na podstawionym źródle: procent nie maleje, spóźnione dane nie cofają gotowego filmu, cisza jest odróżniona od pracy. Do sprawdzenia przez użytkownika zostaje pobieranie z prawdziwego iCloud.

## Weryfikacja rozmycia ruchu • 22 grudnia 2026

Wszystkie wcześniejsze testy oraz grupa „rozmycie”.

- Bez efektów obraz jest identyczny jak wcześniej i film ma tyle samo ścieżek.
- Smuga: pasek 40 px w ruchu 4× z nagrania 60 kl./s ma przy 50% 46 px, przy 100% 54 px. Nieruchomy obraz się nie zmienia, a na cięciach nie widać czerni ani sąsiedniego ujęcia.
- Pęd: środek ostry, brzegi rozmyte, pasy czarne. Działa w obróconym filmie i w 9:16. Podział ujęcia nie daje skoku. Metal i CPU różnią się najwyżej o 6 poziomów z 255.
- Eksport 5 s filmu przy prędkości 4×, nagranie 60 kl./s, iMac: z 1080p 4,9 s bez efektów, 4,4 s z pędem, 11,5 s ze smugą 50%, 21,9 s ze smugą 100%. Z 4K 9,3 s bez efektów i 34,3 s ze smugą 50% i pędem 40%. Inne programy pracowały w tle.

Smuga ma najwyżej 4 próbki w podglądzie i przy nagraniach większych niż 1080p, a 8 w eksporcie z 1080p. Podgląd 4K ze smugą może gubić klatki, wtedy użyj proxy. Punkt pędu stoi w miejscu i nie podąża za osobą. Przy zwykłej prędkości i nagraniu 30 kl./s smugi nie widać. Sprawdzone na filmach sztucznych, nie na jeździe rowerem, i bez klikania w oknie programu.

## Weryfikacja 0.7.3 • 22 grudnia 2026

Wszystkie wcześniejsze testy oraz grupy „kadr”, „wybor” i „predkosc”.

- Kadr: wypełnienie, cały obraz, przesunięcie i powiększenie zgodne w podglądzie na Metal i CPU. Eksport 1080 × 1920 i 1920 × 1080 z jednego projektu. Maska zostaje na swoim miejscu obrazu. Projekt z 0.7.2 się otwiera.
- Wybór ujęć: rozmyty, drżący i ciemny fragment dostaje niższą ocenę niż ostry i spokojny. Równy ruch kamery nie liczy się jako drgania. Film niezaznaczony i nazwy plików nie trafiają do asystenta.
- Prędkość: lot 47,047 s z jednej propozycji ma 34,30 s i sześć części z tym samym kolorem, maską i kadrem. Materiał na stykach biegnie bez przerwy i powtórzeń. Odłączony dźwięk zgadza się z obrazem. Każda odmowa ma test.

Sprawdzone na filmach sztucznych. Ocena ujęć mówi o jakości technicznej, nie o tym, czy ujęcie jest ciekawe. Kadr stoi w miejscu i nie podąża za osobą.

## Weryfikacja 0.7.2 • 22 grudnia 2026

Wszystkie wcześniejsze testy oraz nowa grupa „maski”: kształt, obrót i odwrócenie zgodne ze wzorem na Metal i CPU, w filmie poziomym i pionowym. Podgląd, eksport i proxy zgodne. Zapis, projekty z 0.7.1, podział ujęcia i odmowy błędnych masek. Asystent nie gubi masek użytkownika.

Maski działają przed korekcją całego kadru, więc niebo rozjaśnione ekspozycją całości można nimi odzyskać. LUT działa na końcu. Maska stoi w miejscu i nie podąża za ruchem. Cztery maski naraz mocno obciążają kartę graficzną, a na CPU są za wolne na płynny podgląd. Sprawdzone na filmach sztucznych.

## Weryfikacja 0.7.1 • 22 grudnia 2026

Wszystkie wcześniejsze testy oraz nowa grupa „barwy”: zmiana samego nieba nie rusza skóry, liści, różu ani szarości. Nie ma skoków koloru między sąsiednimi barwami. Wzór, Metal, CPU i eksport są zgodne. Projekt bez pola barw z 0.7.0 się otwiera. Strefy zmierzone w filmie poziomym i pionowym zgadzają się z obrazem.

Barwa obejmuje cały kadr: zmiana niebieskiego ruszy też niebieską koszulkę. Rozdzielenie ich wymaga masek. Sprawdzone na filmach sztucznych, nie na prawdziwym niebie.

## Weryfikacja 0.7.0 • 22 grudnia 2026

Wszystkie wcześniejsze testy oraz nowa grupa „asystent”: brak odrzutów w pomiarach także przy nierównych cięciach i zmianie prędkości, zakres przez cięcie, odmowy błędnych poleceń, zgodność próby z wynikiem, zgoda na klatki, protokół MCP. Przy każdym cięciu pomijane jest 20 ms dźwięku, bo przeliczanie rozmywa go poza granicę.

W oknie testowym zewnętrzny program przeszedł przez połączenie pełną drogę: pomiar, próby koloru, propozycja, zastosowanie, jedno cofnięcie. Claude Code 2.1.354 połączył się i odczytał listę narzędzi. Rozmowy z modelem nie sprawdzono, bo ta kopia nie była zalogowana. Codex nie był sprawdzany.

## Weryfikacja 0.6.1 • 22 grudnia 2026

Wszystkie testy z 0.6.0 uruchomiono ponownie. Nowy test porównuje miernik z dźwiękiem zmiksowanego montażu. W oknie testowym sprawdzono zdarzeniami myszy i klawiatury jedno pokrętło: przeciąganie, wpisanie liczby, Esc, Return i dwuklik. Delete, I, O i spacja nie ruszają montażu podczas wpisywania liczby.

Miernik liczy szczyty z fali plików. Gdy kilka dźwięków gra naraz, sumuje je, więc może pokazać więcej niż prawdziwy miks. Działa tylko podczas odtwarzania montażu, nie źródła z biblioteki.

## Weryfikacja 0.6.0 • 22 grudnia 2026, iMac Intel, Radeon Pro

Testy automatyczne na materiałach syntetycznych:

- 25, 29,97, 30 i 60 kl./s, zmienna liczba klatek, pion, brak dźwięku, HDR HLG.
- 60 sekund z trzech kamer po cięciach i zmianach prędkości: obraz i dźwięk różnią się o mniej niż jedną klatkę.
- Plansza Rec.709: Metal i CPU identyczne, podgląd i eksport różnią się o 1 poziom z 255, oryginał i proxy o 2.
- Klatka 1080p z korekcją: 2,5 ms na Metalu, 23 ms na CPU (przy obciążonym komputerze 5 i 49 ms).
- Działanie okna sprawdzono sterowanym uruchomieniem w osobnym katalogu domowym, bez prawdziwej myszy.

Niesprawdzone: fizyczny M1, prawdziwe nagranie HDR z iPhone'a, prawdziwa biblioteka Zdjęć i iCloud, zysk z proxy na zewnętrznym SSD, przeciąganie myszą i praca z długim montażem.

Ograniczenia tamtej wersji: tor koloru 8 bitów, przebitka zawsze na cały kadr. LUT leży w ~/Library/Application Support/Lumora/LUT. Na inny komputer przenosi go „Spakuj z filmami…”. Zdjęcia pokazują tylko bibliotekę systemową, bo na inne macOS nie pozwala.

## Wyniki weryfikacji (0.1.0–0.1.2)

Skrypt bash ./Zbuduj.command generuje tymczasowy materiał i uruchamia testy przed kompilacją. Na iMacu z Venturą 13.7.1 potwierdzono operacje cięcia, przeliczenie zakresu przez granicę dwóch ujęć, zapis i odczyt projektu. Z trzysekundowego źródła H.264 usunięto zielony środek i połączono końcową niebieską sekundę z początkową czerwoną. Sprawdzono dwie klatki wyniku, rozdzielczość i czas 2 s. Po zawieszeniu asynchronicznego odczytu w pierwszej próbie test używa synchronicznego odczytu klatek i limitu 45 s.

Sprawdzono obie architektury pliku wykonywalnego i podpis oraz start procesu na Intelu. Brak wizualnej kontroli okna z powodu niedostępności usługi obsługi interfejsu. Do weryfikacji zostają interakcje, dźwięk, pionowe materiały, nietypowe kodeki, wydajność i fizyczny M1. Brak proxy, Apple Photos, zewnętrznego AI, gradingu i osobnej muzyki w tej wersji.

## Zgodność i testy 0.1.1

Zamknij poprzednią Zmorę przed otwarciem nowej. Obie wersje używają tej samej kopii roboczej. Zapisz dotychczasowy montaż w osobnym pliku. Dodane wcześniej klipy pozostają na osi. Biblioteka starszych projektów powstaje ze ścieżek źródłowych. Projekt z zapisaną biblioteką ma format 2, którego 0.1.0 nie obsługuje.

Nowe testy sprawdzają pustą oś po imporcie, brak duplikatów, zapis biblioteki, otwarcie starego formatu, dwa fragmenty z jednego źródła, odrzucenie nieprawidłowego zakresu i brak nieużywanego filmu w eksporcie oraz zakresie AI. Podczas testu eksportu celowo dodano do biblioteki niedostępny, niewykorzystany plik. Wynik zawierał wyłącznie oba wybrane odcinki.

Proxy jest przewidziane w 0.3 tylko na żądanie. W 0.1.1 odtwarzanie odbywa się z oryginałów.
