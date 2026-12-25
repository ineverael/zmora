# Zmora na Windows

Osobny program w C#, na gałęzi `windows`. Wersji na Maca nie zmienia.

Okno ma ten sam układ co na Macu: biblioteka z lewej, podgląd w środku, panel ujęcia z prawej, oś na dole.

**Umie:**

- Biblioteka: filmy i muzyka, przeglądanie filmu przez najechanie myszą, zaznaczanie fragmentu (I, O) i dodawanie go do osi (E albo przeciągnięcie).
- Oś: dzielenie, przycinanie, przestawianie, zamiana i podmiana ujęć, znaczniki, przyciąganie do krawędzi, powiększenie, blokowanie i wyłączanie ścieżek. Narzędzia: zwykłe, żyletka, zawartość ujęcia, cięcie między ujęciami.
- Przebitki na kilku ścieżkach, mały obraz w rogu, obrót, krycie, odbicie, uchwyty na podglądzie, podział ekranu na 2 albo 3 pola.
- Kadrowanie osobne dla każdego formatu, ruch kadru, powolny najazd i odjazd.
- Osiem przejść, pasy kinowe, rozmycie ruchu i pęd.
- Prędkość od 0,1 do 8 razy, także krzywą, bez zmiany wysokości dźwięku.
- Stabilizacja z samego obrazu, dla każdego nagrania.
- Stabilizacja z żyroskopu kamery DJI, prostowanie obiektywu, trzymanie poziomu, poprawianie złego żyroskopu z obrazu.
- Dźwięk: muzyka na osobnych ścieżkach, głośność, narastanie, zanikanie, wyciszanie, odłączanie dźwięku od ujęcia, miernik.
- Napisy: trzy wyglądy, położenie, wielkość, czas, kolor, łagodne pojawianie, wczytanie pliku SRT.
- Kolor każdego ujęcia według tych samych wzorów co na Macu, LUT, Apple Log, D-Log, winieta, ziarno, wyostrzenie. Koła, krzywe, wybrane barwy, maski, zmiana koloru w czasie, style, wersje koloru, histogram.
- 20 efektów: śnieg, deszcz, mgła, błyski i inne. Rozmyte tło i kolorowa osoba same znajdują człowieka w kadrze, a śnieg, deszcz, mgła i napis mogą schować się za nim.
- Śledzenie obiektu: wskaż go na podglądzie albo weź największą osobę, a kadr, środek pędu i owalne maski pójdą za nim. Działa też w stabilizowanym ujęciu.
- Rytm: „Uderzenia” mierzą muzykę na osi i pokazują kreski, do których przyciągają się krawędzie ujęć. „Rytm…” pozwala wystukać rytm (J uderzenie, K mocne), posłuchać utworu z telefonu przez mikrofon, włączyć metronom i dostać propozycję cięć do rytmu. Muzykę da się dopasować do długości filmu, a błysk, uderzenie i glitch ustawić w rytm.
- Asystent AI: czat, propozycje do przyjęcia w całości albo w części, porównanie przed i po, historia zmian, zapamiętane zasady.
- Projekty `.lumora` i eksport w 1080p lub 4K.

**Czego jeszcze brakuje** w porównaniu z Makiem: pełna lista jest w [README.md](README.md#czego-jeszcze-brakuje). Asystent też tego nie zaproponuje. Projekt z Maca, który ich używa, da się otworzyć: program powie, czego nie pokazuje, i zostawi to w pliku.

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

Ustawienia, zasady, style i tabele LUT leżą w `%APPDATA%\Zmora`.

## Budowanie

Potrzebne: Windows 10 2004 lub nowszy, .NET 10 SDK, karta graficzna z DirectX 11.

1. `Windows\Przygotuj.ps1` pobiera biblioteki FFmpeg i model do znajdowania osób (raz).
2. `dotnet publish Windows\Zrodla\Zmora.csproj -c Release -o Wydania\Windows` tworzy `Wydania\Windows\Zmora.exe`.
3. `Windows\Instalator\Zrob.ps1` robi `Wydania\Zmora-instalator.exe`, jeden plik na inny komputer.
4. `dotnet run -c Release --project Windows\Testy` uruchamia testy. Potrzebują `ffmpeg.exe` w PATH i karty NVIDIA.

## Skróty

- Spacja: odtwarzanie. Strzałki: o klatkę, z Shift o 10 klatek. K: stop. L: odtwórz. J: sekunda w tył.
- I albo Q: ustaw początek. O albo W: ustaw koniec. Ctrl+B: podziel. M: znacznik. Ctrl+T: napis. Delete: usuń zaznaczony element.
- B: żyletka. A albo Esc: zwykłe narzędzie. Alt i przeciągnięcie: w środku ujęcia przesuwa nagranie, na brzegu przesuwa cięcie.
- Przy otwartym filmie z biblioteki: I początek, O koniec, E dodaj do osi, Esc wróć do montażu.
- Ctrl+Z: cofnij. Ctrl+Shift+Z albo Ctrl+Y: ponów.
- Ctrl+N, Ctrl+O, Ctrl+S, Ctrl+Shift+S: nowy montaż, otwórz, zapisz, zapisz jako. Ctrl+I: importuj. Ctrl+E: eksport.
- Pokrętła: przeciągnij w górę lub w dół, Shift spowalnia, dwuklik przywraca, kliknięcie w liczbę pozwala ją wpisać.

## Pliki

- `Zrodla/Rdzen`: silnik bez okien. `Kolor` wzory, `Montaz` i `Warstwy` cięcie i ścieżki, `Obraz` kadr, prędkość, przejścia i pasy, `Projekt` pliki `.lumora`, `Karta` i `Pokaz` rysowanie, `Rolka` kolejka klatek, `Zyroskop`, `Wygladzanie`, `Poprawka` i `Stabilizacja` (z obrazu) stabilizacja, `Osoba` człowiek w kadrze, `Cel` i `Sledzenie` śledzenie obiektu, `Pismo` napisy i SRT, `Nagranie` odczyt, `Dzwiek`, `Odtwarzacz`, `Eksport`, `Miniatury` obrazki i fale dźwięku, `Rytm` uderzenia w muzyce, `Takt` stukanie, metronom i cięcia do rytmu, `DlugoscMuzyki` dopasowanie utworu do filmu. Asystent: `Narzedzia` i `Asystent` narzędzia, `Propozycja`, `Pomiar`, `Historia`, `Pamiec` zasady, `Roznice` znaki na osi, `Most` połączenie z zewnątrz, `Rozmowa` czat, `Abonament` programy Claude i Codex, `Klucze`.
- `Zrodla`: `Okno` okno programu, `Biblioteka` filmy i ich podgląd, `Os` oś czasu, `Inspektor` i `Panele` panel z prawej, `Uchwyty` przesuwanie obrazu na podglądzie, `Podzial` podział ekranu, `Pokretla` pokrętła i miernik, `KolorPanel` i `Efekty`, `SledzeniePanel` śledzenie obiektu, `RytmOkno` rytm, `AsystentOkno`, `AsystentPanel` i `CzatPanel` zakładka AI, `Porownanie` przed i po, `Start` początek programu.
- `Instalator`: `Instalator.cs` instaluje i usuwa program, `Zrob.ps1` składa go w jeden plik.

## Biblioteki

FFmpeg 9.1 w wersji gyan.dev (GPL-3.0), FFmpeg.AutoGen (MIT), Vortice.Windows (MIT), NAudio (MIT), ONNX Runtime i DirectML (Microsoft), model Robust Video Matting (GPL-3.0), Windows App SDK (Microsoft).
