# Zmora na Windows

Osobny program w C#, na gałęzi `windows`. Wersji na Maca nie zmienia.

Okno ma ten sam układ co na Macu: biblioteka z lewej, podgląd w środku, panel ujęcia z prawej, oś na dole.

**Umie:**

- Biblioteka: filmy i muzyka, przeglądanie filmu przez najechanie myszą, zaznaczanie fragmentu (I, O) i dodawanie go do osi (E albo przeciągnięcie).
- Zdjęcia na osi: importuj je jak filmy, wybierz czas (3, 4, 6 lub 10 s) i kliknij „Dodaj do osi”. Zdjęcie samo lekko się rusza; w zakładce Ujęcie zmienisz czas, kierunek i siłę ruchu. Live Photo z iPhone'a (zdjęcie i film `.MOV` o tej samej nazwie) dodasz jako zdjęcie albo jako film. Zmora robi ze zdjęcia nieruchomy film w `%APPDATA%\Zmora\Obrazy`, a samego zdjęcia nie zmienia. Najdłuższy bok to 4096 pikseli. Zdjęcia HEIC z iPhone'a wymagają rozszerzeń HEIF i HEVC ze sklepu Microsoft Store.
- Oś: dzielenie, przycinanie, przestawianie, zamiana i podmiana ujęć, znaczniki, przyciąganie do krawędzi, powiększenie, blokowanie i wyłączanie ścieżek. Narzędzia: zwykłe, żyletka, zawartość ujęcia, cięcie między ujęciami.
- Presety: 19 gotowych i własne. Zmora ocenia nagrania na komputerze, wybiera najlepsze miejsca, tnie je do muzyki i dodaje wygląd. Długość od 5 sekund do 10 minut, przesuwane wejście w presecie „Drop”, „Inne ujęcia” jednym przyciskiem.
- Przebitki na kilku ścieżkach, mały obraz w rogu, obrót, krycie, odbicie, uchwyty na podglądzie, podział ekranu na 2 albo 3 pola.
- Kadrowanie osobne dla każdego formatu, ruch kadru, powolny najazd i odjazd.
- Osiem przejść, pasy kinowe, rozmycie ruchu i pęd.
- Prędkość od 0,1 do 8 razy, także krzywą, bez zmiany wysokości dźwięku.
- „Płynne zwolnienie” pod prędkością dorabia klatki, których brakuje w zwolnieniu. Karta graficzna liczy je w tle, bez internetu. Eksport sam dorobi te, których jeszcze nie ma. Szprychy, śmigła i gałęzie tuż przy kamerze mogą falować.
- „Na osobę” ustawia kadr na człowieku w jednym albo we wszystkich ujęciach. „Ustaw środek na osobie” robi to samo ze środkiem pędu.
- Stabilizacja z samego obrazu, dla każdego nagrania.
- Stabilizacja z żyroskopu kamery DJI, prostowanie obiektywu, trzymanie poziomu, poprawianie złego żyroskopu z obrazu. Gdy podgląd takich ujęć się zacina, włącz w „Więcej…” „Renderuj do płynnego podglądu”.
- Dźwięk: muzyka na osobnych ścieżkach, głośność, narastanie, zanikanie, wyciszanie, odłączanie dźwięku od ujęcia, miernik.
- „Usuń wiatr” ścisza szum wiatru w mikrofonie. „Ścisz pod mową” przy muzyce: muzyka cichnie, gdy ktoś mówi w ujęciu, i wraca po ostatnim słowie. Mowę Zmora znajduje sama, na tym komputerze.
- Dźwięki otoczenia z internetu: napisz w czacie na przykład „dodaj cichy wiatr w drzewach do ujęcia 2”. Najpierw włącz w zakładce AI „Pozwól szukać dźwięków w internecie”, domyślnie jest wyłączone. Do Openverse wychodzi tylko hasło, a wybrane nagranie pobiera się z `cdn.freesound.org`. Oba serwery widzą adres internetowy komputera, jak każda strona. Zmora bierze tylko nagrania na licencji CC0, do 60 MB, i sprawdza każdy plik. Inne wyniki odsłuchasz na liście „Znalezione dźwięki”. Openverse pozwala na 10 wyszukiwań na dobę, powtórzone hasło nie zużywa limitu. Nagrania leżą w `%APPDATA%\Zmora\Dzwieki`.
- Gotowy film ma równą głośność, około −14 LUFS, jak na Instagramie i YouTube. Można to wyłączyć w oknie eksportu.
- Napisy: trzy wyglądy, położenie, wielkość, czas, kolor, łagodne pojawianie, wczytanie pliku SRT.
- Kolor każdego ujęcia według tych samych wzorów co na Macu, LUT, Apple Log, D-Log, winieta, ziarno, wyostrzenie. Koła, krzywe, wybrane barwy, maski, zmiana koloru w czasie, style, wersje koloru, histogram.
- 20 efektów: śnieg, deszcz, mgła, błyski i inne. Rozmyte tło i kolorowa osoba same znajdują człowieka w kadrze, a śnieg, deszcz, mgła i napis mogą schować się za nim.
- Śledzenie obiektu: wskaż go na podglądzie albo weź największą osobę, a kadr, środek pędu i owalne maski pójdą za nim. Działa też w stabilizowanym ujęciu.
- Usuwanie obiektu: w zakładce Ujęcie kliknij „Zaznacz obiekt” i obrysuj go razem z cieniem. „Pokaż próbę” robi krótki film przed i po i mówi wprost, czy wynik jest dobry. Dopiero „Usuń obiekt” liczy całe ujęcie w pełnej jakości, w tle. Są trzy sposoby: prawdziwe tło z innych chwil, łatka z czystego miejsca obok i dorysowanie przez AI. Działa w ujęciach do 2 minut nagrania. Woda i gałęzie tuż przy kamerze zwykle się nie udają. Na płaskiej grafice i gładkich, jednolitych ścianach tło może się rozjechać, nawet gdy próba mówi, że jest dobrze, więc obejrzyj ją w ruchu.
- Znajdowanie osób wymaga małego modelu: Robust Video Matting, 15 MB, licencja GPL-3.0, z github.com. Zmora proponuje pobranie przy pierwszym użyciu i sprawdza sumę kontrolną. Bez niego podgląd pokazuje taki efekt bez osoby, a eksport mówi, czego brakuje.
- Dorysowanie przez AI wymaga modelu LaMa: 208 MB, licencja Apache 2.0, z huggingface.co. Pobiera go przycisk „Pobierz model”, a Zmora sprawdza sumę kontrolną pliku. Potem model działa bez internetu, na procesorze, około 2 sekund na obraz. Leży w `%LOCALAPPDATA%\Zmora\Modele`, a usuniesz go w „Projekty i miejsce na dysku”.
- Rytm: „Uderzenia” mierzą muzykę na osi i pokazują kreski, do których przyciągają się krawędzie ujęć. „Rytm…” pozwala wystukać rytm (J uderzenie, K mocne), posłuchać utworu z telefonu przez mikrofon, włączyć metronom i dostać propozycję cięć do rytmu. Muzykę da się dopasować do długości filmu, a błysk, uderzenie i glitch ustawić w rytm.
- Asystent AI: czat, propozycje do przyjęcia w całości albo w części, porównanie przed i po, historia zmian, zapamiętane zasady.
- Kopie robocze: montaż wraca po ponownym uruchomieniu, także po awarii. Wcześniejsze stany są w „Projekt → Przywróć kopię roboczą”.
- Projekty `.lumora` takie same jak na Macu.
- Proxy, czyli lekkie kopie filmów 540p albo 720p, gdy podgląd oryginałów się zacina. „Utwórz proxy…” jest na dole okna i nic nie robi bez kliknięcia „Rozpocznij”. Obok wybierasz, czy podgląd ma czytać oryginał, czy proxy. Eksport i dźwięk zawsze korzystają z oryginałów.
- „Projekt → Spakuj z filmami…” tworzy folder z projektem i kopiami filmów, muzyki i LUT. Otworzy go Zmora na innym komputerze, także na Macu.
- „Projekt → Projekty i miejsce na dysku…” pokazuje, co ile zajmuje, i przenosi wybrane rzeczy do Kosza. Twoich filmów ani plików używanych przez inny projekt nie rusza. Szukanie projektów na dyskach może potrwać kilkanaście sekund.
- Eksport: gotowe ustawienia „Film 1080p”, „Instagram” i „4K” albo własne: wielkość, kodek, jakość, 10 bitów i HDR (HLG). Widać przewidywany rozmiar pliku, a w trakcie pozostały czas. Można zapisać tylko fragment osi. Film zapisuje karta NVIDIA lub AMD, a bez niej Windows. HEVC bez karty, która je zapisuje, trwa dużo dłużej, a 10 bitów i HDR wymagają karty NVIDIA lub AMD.
- Przed eksportem Zmora sama szuka błędów: czarnych klatek, urwanego albo za głośnego dźwięku, mocno powiększonego obrazu, brakujących plików i napisów pod przyciskami Instagrama. „Pokaż” prowadzi do tego miejsca.
- Język polski albo angielski: „Projekt → Ustawienia…” (Ctrl+przecinek). Zmiana działa od razu. Za pierwszym razem Zmora bierze polski, gdy masz go w Windows, a inaczej angielski. Asystent też wtedy odpowiada po angielsku.
- Instrukcja obsługi w programie: F1 albo „Projekt → Instrukcja obsługi”. Działa bez internetu.

**Czego jeszcze brakuje** w porównaniu z Makiem: pełna lista jest w [README.md](README.md#czego-jeszcze-brakuje).

## Instalacja na innym komputerze

Potrzebne: 64-bitowy Windows 10 2004 lub nowszy, karta graficzna z DirectX 11, około 500 MB miejsca. Niczego więcej nie trzeba doinstalować.

1. Skopiuj `Zmora-instalator.exe` na drugi komputer i uruchom.
2. Program nie ma płatnego podpisu, więc Windows może pokazać niebieskie okno „System Windows ochronił ten komputer”. Kliknij „Więcej informacji”, a potem „Uruchom mimo to”.
3. Kliknij „Zainstaluj”. Hasło administratora nie jest potrzebne, program trafia do `%LOCALAPPDATA%\Programs\Zmora`.

Nową wersję instaluje się tak samo, na starą. Usuwanie: Ustawienia, Aplikacje, Zmora. Filmy, projekty i ustawienia zostają.

## Asystent AI

Zakładka **AI** w panelu z prawej. Można ją otworzyć w osobnym oknie.

- **Abonament Claude albo ChatGPT:** Zmora korzysta z programu Claude Code albo Codex na tym komputerze i prowadzi przez instalację i logowanie. Hasła nie widzi.
- **Klucz API:** leży w magazynie poświadczeń Windows. Za pytania płaci się osobno.
- **Claude lub Codex z zewnątrz:** włącz „Połączenie z asystentem”, skopiuj ustawienia i wklej je w swoim programie. Uruchamia on `Zmora.exe --mcp`, a Zmora musi być otwarta.

Asystent niczego sam nie zmienia. Pokazuje propozycję, a na osi widać kolorami, co się zmieni. Klatki filmu dostaje tylko po włączeniu „Pozwól wysyłać klatki”. Wiadomość można podyktować przez Win+H.

Ustawienia, zasady, style i tabele LUT leżą w `%APPDATA%\Zmora`, a dorobione klatki i pliki do podglądu w `%LOCALAPPDATA%\Zmora\Pomocnicze`. Te drugie można usunąć, Zmora zrobi je od nowa.

## Budowanie

Potrzebne: Windows 10 2004 lub nowszy, .NET 10 SDK, karta graficzna z DirectX 11.

1. `Windows\Przygotuj.ps1` pobiera biblioteki FFmpeg i model, którego używają testy (raz).
2. `dotnet publish Windows\Zrodla\Zmora.csproj -c Release -o Wydania\Windows` tworzy `Wydania\Windows\Zmora.exe`.
3. `Windows\Instalator\Zrob.ps1` robi `Wydania\Zmora-instalator.exe`, jeden plik na inny komputer.
4. `dotnet run -c Release --project Windows\Testy` uruchamia testy. Potrzebują `ffmpeg.exe` w PATH i karty NVIDIA.

## Skróty

- Spacja: odtwarzanie. Strzałki: o klatkę, z Shift o 10 klatek. K: stop. L: odtwórz. J: sekunda w tył.
- I albo Q: ustaw początek. O albo W: ustaw koniec. Ctrl+B: podziel. M: znacznik. Ctrl+T: napis. Delete: usuń zaznaczony element.
- Ctrl i kliknięcie: zaznacz kilka elementów. Shift i kliknięcie: wszystkie ujęcia aż do klikniętego. Ctrl+A: wszystko. Ctrl+X, Ctrl+C, Ctrl+V, Ctrl+D: wytnij, kopiuj, wklej, powiel.
- B: żyletka. A albo Esc: zwykłe narzędzie. Alt i przeciągnięcie: w środku ujęcia przesuwa nagranie, na brzegu przesuwa cięcie.
- Przy otwartym filmie z biblioteki: I początek, O koniec, E dodaj do osi, Q dodaj jako przebitkę, Esc wróć do montażu.
- Ctrl+Z: cofnij. Ctrl+Shift+Z albo Ctrl+Y: ponów.
- Ctrl+N, Ctrl+O, Ctrl+S, Ctrl+Shift+S: nowy montaż, otwórz, zapisz, zapisz jako. Ctrl+I: importuj. Ctrl+E: eksport. Ctrl+przecinek: ustawienia. F1: instrukcja.
- Pokrętła: przeciągnij w górę lub w dół, Shift spowalnia, dwuklik przywraca, kliknięcie w liczbę pozwala ją wpisać.

## Pliki

- `Zrodla/Rdzen`: silnik bez okien. `Kolor` wzory, `Montaz` i `Warstwy` cięcie i ścieżki, `Obraz` kadr, prędkość, przejścia i pasy, `Projekt` pliki `.lumora`, `Eksport` zapis filmu, `Kontrola` szukanie błędów przed zapisem, `Karta` i `Pokaz` rysowanie, `Rolka` kolejka klatek, `Zyroskop`, `Wygladzanie`, `Poprawka` i `Stabilizacja` (z obrazu) stabilizacja, `Osoba` człowiek w kadrze, `Cel` i `Sledzenie` śledzenie obiektu, `Usuwanie`, `Wypelnianie` i `Malarz` usuwanie obiektów, `Pismo` napisy i SRT, `Nagranie` odczyt, `Zdjecie` zdjęcie jako ujęcie, `Dzwiek`, `Wiatr` szum wiatru, mowa i ściszanie muzyki, `Glosnosc` głośność w LUFS, `Dzwieki` nagrania CC0 z internetu, `Odtwarzacz`, `Eksport`, `Miniatury` obrazki i fale dźwięku, `Rytm` uderzenia w muzyce, `Takt` stukanie, metronom i cięcia do rytmu, `DlugoscMuzyki` dopasowanie utworu do filmu. Asystent: `Narzedzia` i `Asystent` narzędzia, `Propozycja`, `Pomiar`, `Historia`, `Pamiec` zasady, `Roznice` znaki na osi, `Most` połączenie z zewnątrz, `Rozmowa` czat, `Abonament` programy Claude i Codex, `Klucze`.
- `Zrodla`: `Okno` okno programu, `Biblioteka` filmy i ich podgląd, `Os` oś czasu, `Inspektor` i `Panele` panel z prawej, `Uchwyty` przesuwanie obrazu na podglądzie, `Podzial` podział ekranu, `Pokretla` pokrętła i miernik, `KolorPanel` i `Efekty`, `SledzeniePanel` śledzenie obiektu, `UsuwaniePanel` usuwanie, `RytmOkno` rytm, `AsystentOkno`, `AsystentPanel` i `CzatPanel` zakładka AI, `Porownanie` przed i po, `Jezyk` język, ustawienia i okno instrukcji, `Start` początek programu. Teksty są w kodzie po polsku w `Tr("…")`, a angielskie w `Rdzen/Angielski.cs`. `dotnet run … jezyk` w testach mówi, czego brakuje.
- `Zrodla/Opis`: strony instrukcji.
- `Instalator`: `Instalator.cs` instaluje i usuwa program, `Zrob.ps1` składa go w jeden plik.

## Biblioteki

Zmora korzysta z bibliotek [FFmpeg](https://ffmpeg.org) na licencji LGPL w wersji 3. Wersja, źródła i konfiguracja: `FFMPEG.md`. Do tego FFmpeg.AutoGen, Vortice.Windows, SharpGen, NAudio i .NET (MIT), a od Microsoftu Windows App SDK, ONNX Runtime z DirectML i WebView2.

Teksty licencji leżą w folderze programu, w `Licencje` i `ffmpeg`. Zmora jest na GPL-3.0 z dodatkowym zezwoleniem na łączenie jej z bibliotekami Microsoftu, opisanym w `LICENCJE.md`.
