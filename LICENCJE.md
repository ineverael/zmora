# Licencje i źródła

Autor programu: Bartłomiej Misiarz. © 2026.

- **Kod Zmory** jest na licencji GNU GPL w wersji 3 (GPL-3.0-only), pełny tekst w pliku `LICENSE`. Możesz go używać i zmieniać, a jeśli rozpowszechniasz swoją wersję, udostępnij też jej kod na tej samej licencji. Program jest bez gwarancji. Kod powstał dla tego projektu. Nie zawiera bibliotek innych osób.
- **Biblioteki** pochodzą wyłącznie z macOS: SwiftUI, AppKit, AVFoundation, Core Image, Core Text, VideoToolbox, Vision, Photos, Accelerate, Metal, SoundAnalysis, Security, Core ML, CryptoKit. Obowiązuje dla nich umowa licencyjna macOS. Napisy używają kroju systemowego.
- **Wersja na iPhone'a** (folder `iPhone`) jest na tej samej licencji i korzysta wyłącznie z bibliotek iOS.
- **Pomysły** z programów Palmier Pro (pomiary, wspólny graf filtrów) i Cutlass (organizacja proxy). Nie przejęto z nich kodu.
- **Dane z żyroskopu DJI**: znaczenie pól w pliku ustalono na podstawie [telemetry-parser](https://github.com/AdrianEddy/telemetry-parser) (Adrian Ulrich Eddy i inni, licencja MIT albo Apache 2.0). Sposób działania (prostowanie rzędów obrazu, przybliżenie według brzegów, poprawka żyroskopu z obrazu) wzorowany na programie [Gyroflow](https://github.com/gyroflow/gyroflow) (GPL-3.0). Kod odczytu i stabilizacji napisano od nowa. Model obiektywu to wzór „fisheye” z OpenCV.
- **Profil D-Log** liczony ze wzoru opublikowanego przez DJI („D-Log and D-Gamut”, 29 września 2017). Tabel DJI Zmora nie dołącza. D-Log M nie ma publicznego wzoru.
- **Profile Apple Log i Apple Log 2** liczone z dokumentów Apple.
- **Czat z AI** korzysta z serwerów Anthropic albo OpenAI na Twoim kluczu i według ich warunków.
- **Czat na abonamencie** uruchamia program Claude Code albo Codex, zainstalowany przez Ciebie, na warunkach jego firmy. Zmora go nie dołącza.
- **Model AI do dorysowywania tła** nie jest częścią Zmory. Pobierasz go sam: LaMa („Resolution-robust Large Mask Inpainting with Fourier Convolutions”, R. Suvorov i inni), licencja Apache 2.0, [kod](https://github.com/advimman/lama), wersja dla Core ML: [Dadm-n/lama-dilated-coreml](https://huggingface.co/Dadm-n/lama-dilated-coreml). Według opisu tej wersji licencja jest taka sama.
- **Dźwięki otoczenia** pobierane na życzenie z Openverse i Freesound mają licencję CC0. Tytuł, autor i adres strony zapisują się obok pliku w `~/Library/Application Support/Lumora/Dzwieki`.
- **Ikona** powstała dla tego projektu, plik `Ikona/Zmora.icns`.
- **Muzyka, filmy, pliki LUT i napisy SRT** należą do Ciebie albo ich autorów. Zmora nie sprawdza praw do nich.
