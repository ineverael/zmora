<img src="Opis/w-okno.jpg" alt="Okno Zmory na Windows: biblioteka, podgląd, narzędzia i oś czasu">

<p align="center">
<a href="https://github.com/ineverael/zmora/releases/tag/windows-1.0"><b>Pobierz</b></a> &nbsp;•&nbsp;
<a href="CZYTAJ.md"><b>Funkcje i skróty</b></a> &nbsp;•&nbsp;
<a href="../README.md"><b>Wersja na Maca</b></a> &nbsp;•&nbsp;
<a href="README-en.md"><b>English</b></a>
</p>

# Zmora na Windows

Ten sam układ okna, te same nazwy i te same projekty `.lumora` co na Macu. Montujesz ręcznie albo piszesz do asystenta AI, co ma zrobić. Montaż działa bez internetu, a Twoje oryginalne filmy zostają nietknięte.

To pierwsza wersja. Nie ma jeszcze wszystkiego, co jest na Macu. [Zobacz, czego brakuje](#czego-jeszcze-brakuje).

<br>

## Powiedz, co zmienić

Asystent AI mierzy obraz, dźwięk i rytm, po czym pokazuje na osi, co chce zmienić. Możesz przyjąć wszystko, tylko część albo nic. Jedno Ctrl+Z cofa całość.

<img src="Opis/w-propozycja.jpg" alt="Propozycja asystenta zaznaczona kolorem na osi czasu">

Używasz swojego abonamentu Claude lub ChatGPT albo własnego klucza API. Klatki filmu AI zobaczy tylko wtedy, gdy na to pozwolisz.

<br>

## Zmontuj po swojemu

<img src="Opis/w-efekty.jpg" alt="Zakładka Efekty z miniaturami na klatce filmu">

| | |
|---|---|
| **Montaż** | Przeciąganie, przebitki, podział ekranu, przejścia, żyletka, napisy i pliki SRT |
| **Ruch** | Zmienna prędkość, stabilizacja z obrazu i z żyroskopu DJI, śledzenie obiektu, rozmycie ruchu |
| **Kolor** | Style, koła barw, krzywe, maski, LUT, Apple Log i D-Log |
| **Efekty** | 20 efektów, m.in. śnieg, deszcz, glitch, stary film, rozmyte tło za osobą |
| **Dźwięk** | Muzyka na ścieżkach, cięcia do uderzeń, rytm wystukany albo z mikrofonu |
| **Formaty** | Poziomo, na telefon, 4:5 i kwadrat w jednym projekcie |
| **Eksport** | 1080p i 4K, 30 lub 60 kl./s, H.264 i HEVC |

<br>

## Uruchom u siebie

**[Pobierz Zmorę na Windows](https://github.com/ineverael/zmora/releases/tag/windows-1.0)**. Potrzebny jest Windows 11 albo Windows 10 w wersji 2004 lub nowszej, 64-bitowy, karta graficzna z DirectX 11 i około 500 MB miejsca.

1. Uruchom pobrany plik `Zmora-instalator.exe`.
2. Program nie ma płatnego podpisu, więc Windows może pokazać okno „System Windows ochronił ten komputer”. Kliknij „Więcej informacji”, a potem „Uruchom mimo to”.
3. Kliknij „Zainstaluj”. Hasło administratora nie jest potrzebne.

Budowanie z kodu opisuje [CZYTAJ.md](CZYTAJ.md#budowanie).

<br>

## Czego jeszcze brakuje

W porównaniu z wersją 2.1 na Maca nie ma jeszcze:

- **Obraz:** usuwania obiektów, płynnego zwolnienia z dorabianiem klatek, zdjęć na osi, kadru „Na osobę”, renderowania ujęć z żyroskopem do podglądu
- **Dźwięk:** ściszania muzyki pod mową, usuwania wiatru, szukania dźwięków CC0, równej głośności całego filmu
- **Montaż:** zaznaczania, kopiowania i powielania wielu ujęć, automatycznych kopii roboczych. Zapisuj projekt przez Ctrl+S.
- **Eksport:** HDR, gotowego ustawienia Instagram, wyboru jakości, eksportu fragmentu, przewidywanego rozmiaru, kontroli błędów przed eksportem
- **Słabszy komputer i porządki:** lekkich kopii do podglądu (proxy), „Spakuj z filmami…”, usuwania zbędnych plików
- **Program:** języka angielskiego i instrukcji w programie

Projekt z Maca, który używa tych funkcji, otworzy się. Zmora powie, czego nie pokazuje, i zostawi to w pliku.

<br>

## Co jest sprawdzone

- **Na prawdziwych filmach:** pliki 4K z kamer DJI, stabilizacja z żyroskopu i śledzenie obiektu
- **Na filmach testowych:** pozostałe funkcje, w automatycznych testach
- **Na jednym komputerze:** Windows 11 z kartą NVIDIA RTX 4060

Jeszcze niesprawdzone: Windows 10, karty AMD i Intel, rytm z prawdziwego mikrofonu, prawdziwa rozmowa z asystentem AI w programie.

<br>

---

[Zgłoś uwagę](https://github.com/ineverael/zmora/issues) • © 2026 Bartłomiej Misiarz • [GNU GPL 3.0](../LICENSE) • [Biblioteki i licencje](CZYTAJ.md#biblioteki) • Krajobrazy i propozycja AI na obrazkach są przykładowe.
