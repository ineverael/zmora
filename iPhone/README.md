<img src="Obrazy/baner.jpg" alt="Zmora na iPhone'a: narzędzia ujęcia i lista stylów przy brzegu ekranu">

<p align="center"><a href="../README.md"><b>Zmora na Maca</b></a> &nbsp;•&nbsp; <a href="#zbuduj-z-kodu"><b>Zbuduj z kodu</b></a> &nbsp;•&nbsp; <a href="README-en.md"><b>English</b></a></p>

Zmora na iPhone'a to osobna aplikacja z tym samym silnikiem montażu co na Macu. Film zajmuje środek ekranu, a wszystkie narzędzia masz przy brzegu, pod kciukiem.

**Na razie tylko przez TestFlight.** Link pojawi się tutaj, gdy testy ruszą. Aplikacji nie ma jeszcze w App Store.

<img src="Obrazy/ekrany.jpg" alt="Cztery ekrany: menu narzędzi, wybór stylu, efekt na próbę i asystent AI">

## Co potrafi

| | |
|---|---|
| **Montaż** | Biblioteka filmów, cięcie, przebitki, przejścia, podział ekranu na 2 albo 3 filmy |
| **Kolor** | Gotowe style, ekspozycja, kontrast, barwy i profile nagrań LOG |
| **Efekty** | Śnieg, deszcz, mgła, glitch i inne. Widać je na filmie, zanim je dodasz |
| **Ruch** | Prędkość, rozmycie, stabilizacja, śledzenie obiektu |
| **Napisy** | Piszesz od razu na filmie i przesuwasz palcem. Są też pliki SRT |
| **Dźwięk** | Muzyka z pliku albo z filmu, cięcia do rytmu |
| **Porządki w kadrze** | Usuwanie zaznaczonego obiektu |
| **AI** | Piszesz, co zmienić, a potem przyjmujesz propozycję albo nie. Potrzebny jest własny klucz API Claude lub OpenAI |
| **Eksport** | Do 4K, z wyborem jakości, prosto do Zdjęć |

Montaż działa bez internetu, a oryginalne filmy zostają nietknięte. Instrukcja jest w aplikacji.

## Sprawdzone

Przetestowana na iPhonie 17 Pro Max, wszystko działa. Wymaga iOS 18 lub nowszego i jest po polsku.

## Zbuduj z kodu

Potrzebny jest Mac z aktualnym Xcode i konto Apple. Wystarczy darmowe, ale wtedy aplikacja działa 7 dni i trzeba ją wgrać ponownie.

1. Pobierz kod: `git clone https://github.com/ineverael/zmora.git`
2. Otwórz `iPhone/Zmora.xcodeproj` w Xcode.
3. W „Signing & Capabilities” wybierz swoje konto i zmień „Bundle Identifier” na własny.
4. Podłącz iPhone'a, wybierz go u góry i naciśnij ⌘R.

---

[Zgłoś uwagę](https://github.com/ineverael/zmora/issues) • © 2026 Bartłomiej Misiarz • [GNU GPL 3.0](../LICENSE) • [Licencje i źródła](../LICENCJE.md) • Krajobrazy na zdjęciach są przykładowe.
