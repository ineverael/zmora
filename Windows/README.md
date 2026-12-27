<img src="Opis/w-okno.jpg" alt="Okno Zmory na Windows: biblioteka, podgląd, narzędzia i oś czasu">

<p align="center">
<a href="https://github.com/ineverael/zmora/releases/tag/windows-2.2"><b>Pobierz</b></a> &nbsp;•&nbsp;
<a href="CZYTAJ.md"><b>Funkcje i skróty</b></a> &nbsp;•&nbsp;
<a href="../README.md"><b>Wersja na Maca</b></a> &nbsp;•&nbsp;
<a href="README-en.md"><b>English</b></a>
</p>

# Zmora na Windows

Ten sam układ okna, te same nazwy i te same projekty `.lumora` co na Macu. Montujesz ręcznie albo piszesz do asystenta AI, co ma zrobić. Montaż działa bez internetu, a Twoje oryginalne filmy zostają nietknięte.

Wersja 2.2 ma prawie wszystko, co jest na Macu. [Co nowego](#historia-zmian) • [Czego brakuje](#czego-jeszcze-brakuje)

<br>

## Powiedz, co zmienić

Asystent AI mierzy obraz, dźwięk i rytm, po czym pokazuje na osi, co chce zmienić. Możesz przyjąć wszystko, tylko część albo nic. Jedno Ctrl+Z cofa całość.

<img src="Opis/w-propozycja.jpg" alt="Propozycja asystenta zaznaczona kolorem na osi czasu">

Używasz swojego abonamentu Claude lub ChatGPT albo własnego klucza API. Klatki filmu AI zobaczy tylko wtedy, gdy na to pozwolisz.

<br>

## Gotowy film jednym kliknięciem

Wybierz preset, a Zmora znajdzie najlepsze miejsca w nagraniach, potnie je do muzyki i doda wygląd. Potem zmienisz każde ujęcie ręcznie. Udany montaż zapiszesz gwiazdką jako własny preset.

<img src="Opis/w-presety.jpg" alt="Okno presetów: lista po lewej, podgląd filmu, ustawienia po prawej i pasek cięć na dole">

<br>

## Zmontuj po swojemu

<img src="Opis/w-efekty.jpg" alt="Zakładka Efekty z miniaturami na klatce filmu">

| | |
|---|---|
| **Montaż** | Przeciąganie, przebitki, podział ekranu, przejścia, żyletka, napisy i pliki SRT |
| **Presety** | 19 gotowych i własne, z filmów i zdjęć, długość od 5 sekund do 10 minut, wejście w mocny moment muzyki |
| **Zdjęcia** | Ruch w wybranym kierunku i z wybraną siłą, Live Photos jako zdjęcie albo film |
| **Ruch** | Zmienna prędkość, płynne zwolnienie, stabilizacja z obrazu i z żyroskopu DJI, śledzenie obiektu, rozmycie ruchu |
| **Usuwanie** | Obrysuj zbędną rzecz, a Zmora wypełni to miejsce prawdziwym tłem z innych chwil, łatką z miejsca obok albo obrazem dorysowanym przez AI |
| **Kolor** | Style, koła barw, krzywe, maski, LUT, Apple Log i D-Log |
| **Efekty** | 20 efektów, m.in. śnieg, deszcz, glitch, stary film, rozmyte tło za osobą |
| **Dźwięk** | Muzyka na ścieżkach, ściszanie pod mową, usuwanie wiatru, równa głośność, darmowe dźwięki otoczenia z internetu, cięcia do uderzeń, rytm wystukany albo z mikrofonu |
| **Formaty** | Poziomo, na telefon, 4:5 i kwadrat w jednym projekcie |
| **Płynny podgląd** | Lekkie kopie filmów (proxy) 540p i 720p dla słabszych komputerów |
| **Porządek** | Pakowanie projektu razem z filmami, usuwanie zbędnych plików do Kosza |
| **Język** | Polski i angielski, przełączane od razu, z instrukcją w programie |
| **Eksport** | 1080p i 4K, 30 lub 60 kl./s, H.264 i HEVC, HDR na karcie NVIDIA lub AMD, ustawienie Instagram, sam fragment, kontrola błędów przed zapisem |

<br>

## Usuń to, co przeszkadza

Obrysuj obiekt, a Zmora wypełni to miejsce prawdziwym tłem z innych chwil ujęcia. Wszystko liczy Twój komputer.

<img src="Opis/w-usuwanie.jpg" alt="Przed i po: balon zniknął, góry i niebo zostały">

<br>

## Sprawdzone przed zapisem

Zmora szuka czarnych klatek, urwanego dźwięku i napisów schowanych pod przyciskami Instagrama, a głośność wyrównuje.

<img src="Opis/w-eksport.jpg" width="540" alt="Okno eksportu z gotowymi ustawieniami, głośnością i wynikiem kontroli">

<br>

## Uruchom u siebie

**[Pobierz Zmorę na Windows](https://github.com/ineverael/zmora/releases/tag/windows-2.2)**. Potrzebny jest Windows 11 albo Windows 10 w wersji 2004 lub nowszej, 64-bitowy, karta graficzna z DirectX 11 i około 500 MB miejsca.

1. Uruchom pobrany plik `Zmora-instalator.exe`.
2. Program nie ma płatnego podpisu, więc Windows może pokazać okno „System Windows ochronił ten komputer”. Kliknij „Więcej informacji”, a potem „Uruchom mimo to”.
3. Kliknij „Zainstaluj”. Hasło administratora nie jest potrzebne.

Budowanie z kodu opisuje [CZYTAJ.md](CZYTAJ.md#budowanie).

<br>

## Czego jeszcze brakuje

W porównaniu z wersją 2.1 na Maca nie ma jeszcze:

- **Obraz:** kadr „Na osobę” znajduje tylko ludzi, a na Macu także inny główny obiekt
- **Asystent:** rozpoznawania, co jest w nagraniu, i dyktowania w samej Zmorze. Zamiast tego działa dyktowanie Windows, Win+H
- **Zdjęcia Apple:** importu i zapisu do biblioteki Zdjęć

<br>

## Co jest sprawdzone

- **Na prawdziwych filmach:** pliki 4K z kamer DJI, stabilizacja z żyroskopu i śledzenie obiektu
- **Na filmach testowych:** pozostałe funkcje, w automatycznych testach
- **Na jednym komputerze:** Windows 11 z kartą NVIDIA RTX 4060

- **HEVC:** działa na każdym komputerze, ale bez karty, która je zapisuje, trwa dużo dłużej. 10 bitów i HDR potrzebują karty NVIDIA lub AMD
- **Znajdowanie osób:** przy pierwszym użyciu Zmora prosi o pobranie małego modelu, 15 MB

Jeszcze niesprawdzone: Windows 10, karty AMD i Intel, rytm z prawdziwego mikrofonu, prawdziwa rozmowa z asystentem AI w programie.

<br>

## Historia zmian

- **2.2** (27 grudnia 2026) Presety: 19 gotowych układa film z nagrań i zdjęć, w rytm muzyki, także kilka zdjęć na ekranie oraz „Przed i po”. Zmora ocenia nagrania na komputerze i wybiera najlepsze miejsca. Własne presety pod gwiazdką, przesuwane wejście w presecie „Drop”, dowolna długość od 5 sekund do 10 minut. Live Photos z iPhone'a jako zdjęcie albo film. Ruch zdjęcia do wyboru: kierunek i siła. Rozdział o presetach w instrukcji.
- **2.0** (26 grudnia 2026) Usuwanie obiektów, płynne zwolnienie, kadr na osobę, zdjęcia na osi, kopiowanie wielu ujęć, automatyczne kopie robocze. Ściszanie muzyki pod mową, usuwanie wiatru, równa głośność, darmowe dźwięki otoczenia. Eksport HDR i kontrola błędów. Język angielski i instrukcja w programie. FFmpeg na licencji LGPL.
- **1.0** (25 grudnia 2026) Pierwsza wersja na Windows.

<br>

---

[Zgłoś uwagę](https://github.com/ineverael/zmora/issues) • © 2026 Bartłomiej Misiarz • [GNU GPL 3.0](../LICENSE) • [Biblioteki i licencje](CZYTAJ.md#biblioteki) • Krajobrazy i propozycja AI na obrazkach są przykładowe.
