<img src="Obrazy/baner.jpg" alt="Zmora na iPhone'a: menu narzędzi przy brzegu ekranu, pod kciukiem">

<p align="center"><a href="../README.md"><b>Zmora na Maca</b></a> &nbsp;•&nbsp; <a href="#zbuduj-z-kodu"><b>Zbuduj z kodu</b></a> &nbsp;•&nbsp; <a href="README-en.md"><b>English</b></a></p>

**Nakręć, zmontuj i wrzuć, bez siadania do komputera.** Wybierasz najlepsze kawałki, układasz je do muzyki, dodajesz styl i napis, a gotowa rolka trafia do Zdjęć. Wszystko robisz jednym kciukiem, z filmem na środku ekranu.

Nie masz czasu na cięcie? Napisz: *„zrób z tego krótką rolkę”*. Asystent AI przygotuje propozycję, Ty obejrzysz ją przed i po, a potem zdecydujesz.

Montaż działa bez internetu. Twoje oryginalne filmy zostają nietknięte.

> **Na razie tylko przez TestFlight.** Link pojawi się tutaj, gdy testy ruszą.

<br>

## Wszystko pod kciukiem

Film zajmuje środek ekranu, a narzędzia są przy jego brzegu. Przytrzymaj kciuk, żeby zobaczyć nazwy, zjedź na wybraną i puść. Wartości zmieniasz na podziałce, jednym palcem. Menu przeniesiesz też na lewą stronę.

<br>

## Powiedz, co zmienić

Asystent AI leży nad montażem, więc cały czas widzisz film. Pokazuje, co chce zmienić, a Ty to przyjmujesz albo odrzucasz. Jedno cofnięcie przywraca wszystko.

<img src="Obrazy/ai.jpg" alt="Asystent AI nad osią czasu i jego propozycja z przyciskami Odrzuć i Zastosuj">

> „Wyrównaj kolory wszystkich ujęć” &nbsp;•&nbsp; „Zrób z tego krótką rolkę” &nbsp;•&nbsp; „Przyspiesz początek”

Potrzebny jest własny klucz API Claude albo OpenAI. Reszta aplikacji działa bez niego.

<br>

## Nadaj filmowi klimat

Styl, efekt i czcionkę widać na filmie od razu, zanim je wybierzesz. Napis piszesz prosto na obrazie i przesuwasz palcem.

<img src="Obrazy/klimat.jpg" alt="Wybór stylu, śnieg na próbę i wybór czcionki napisu">

<br>

## Od nagrań do gotowego filmu

W bibliotece wybierasz najlepsze kawałki, na osi układasz je do muzyki, a gotowy film zapisujesz w Zdjęciach.

<img src="Obrazy/droga.jpg" alt="Biblioteka filmów, montaż z muzyką i eksport w 4K">

| | |
|---|---|
| **Montaż** | Przeciąganie, przebitki, podział ekranu, przejścia, napisy i pliki SRT |
| **Ruch** | Prędkość, rozmycie, stabilizacja, śledzenie obiektu |
| **Kolor** | Gotowe style, ekspozycja, kontrast, barwy i profile nagrań LOG |
| **Efekty** | Śnieg, deszcz, mgła, błyskawica, glitch i inne |
| **Porządki w kadrze** | Usuwanie zaznaczonego obiektu |
| **Dźwięk** | Muzyka z pliku albo z filmu, cięcia do uderzeń, ściszanie pod mową |
| **Eksport** | Instagram, 1080p i 4K z wyborem jakości, równa głośność |

<br>

## Sprawdzone

- **Telefon:** iPhone 17 Pro Max, wszystko działa
- **System:** iOS 18 lub nowszy
- **Język:** polski, z instrukcją w aplikacji

<br>

## Zbuduj z kodu

Potrzebny jest Mac z aktualnym Xcode i konto Apple. Wystarczy darmowe, ale wtedy aplikacja działa 7 dni i trzeba ją wgrać ponownie.

1. Pobierz kod: `git clone https://github.com/ineverael/zmora.git`
2. Otwórz `iPhone/Zmora.xcodeproj` w Xcode.
3. W „Signing & Capabilities” wybierz swoje konto i zmień „Bundle Identifier” na własny.
4. Podłącz iPhone'a, wybierz go u góry i naciśnij ⌘R.

---

[Zgłoś uwagę](https://github.com/ineverael/zmora/issues) • © 2026 Bartłomiej Misiarz • [GNU GPL 3.0](../LICENSE) • [Licencje i źródła](../LICENCJE.md) • Krajobrazy na zdjęciach są przykładowe.
