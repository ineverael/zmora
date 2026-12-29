# Licencje i źródła

Autor programu: Bartłomiej Misiarz. © 2026.

- **Kod Zmory** jest na licencji GNU GPL w wersji 3 (GPL-3.0-only), pełny tekst w pliku `LICENSE`. Możesz go używać i zmieniać, a jeśli rozpowszechniasz swoją wersję, udostępnij też jej kod na tej samej licencji. Program jest bez gwarancji. Kod powstał dla tego projektu. Nie zawiera bibliotek innych osób.
- **Dodatkowe zezwolenie** (punkt 7 GNU GPL w wersji 3): opis niżej, w części [Dodatkowe zezwolenie](#dodatkowe-zezwolenie).
- **Biblioteki wersji na Maca** pochodzą wyłącznie z macOS: SwiftUI, AppKit, AVFoundation, Core Image, Core Text, VideoToolbox, Vision, Photos, Accelerate, Metal, SoundAnalysis, Security, Core ML, CryptoKit. Obowiązuje dla nich umowa licencyjna macOS. Napisy używają kroju systemowego.
- **Wersja na iPhone'a** (folder `iPhone`) jest na tej samej licencji i korzysta wyłącznie z bibliotek iOS.
- **Pomysły** z programów Palmier Pro (pomiary, wspólny graf filtrów) i Cutlass (organizacja proxy). Nie przejęto z nich kodu.
- **Dane z żyroskopu DJI**: znaczenie pól w pliku ustalono na podstawie [telemetry-parser](https://github.com/AdrianEddy/telemetry-parser) (Adrian Ulrich Eddy i inni, licencja MIT albo Apache 2.0). Sposób działania (prostowanie rzędów obrazu, przybliżenie według brzegów, poprawka żyroskopu z obrazu) wzorowany na programie [Gyroflow](https://github.com/gyroflow/gyroflow) (GPL-3.0). Kod odczytu i stabilizacji napisano od nowa. Model obiektywu to wzór „fisheye” z OpenCV.
- **Profil D-Log** liczony ze wzoru opublikowanego przez DJI („D-Log and D-Gamut”, 29 września 2017). Tabel DJI Zmora nie dołącza. D-Log M nie ma publicznego wzoru.
- **Profile Apple Log i Apple Log 2** liczone z dokumentów Apple.
- **Czat z AI** korzysta z serwerów Anthropic albo OpenAI na Twoim kluczu i według ich warunków.
- **Czat na abonamencie** uruchamia program Claude Code albo Codex, zainstalowany przez Ciebie, na warunkach jego firmy. Zmora go nie dołącza.
- **Model AI do dorysowywania tła** nie jest częścią Zmory. Pobierasz go sam: LaMa („Resolution-robust Large Mask Inpainting with Fourier Convolutions”, R. Suvorov i inni), licencja Apache 2.0, [kod](https://github.com/advimman/lama), wersja dla Core ML: [Dadm-n/lama-dilated-coreml](https://huggingface.co/Dadm-n/lama-dilated-coreml). Według opisu tej wersji licencja jest taka sama.
- **Model AI głębi** (miejsce „Głębia” w zakładce Kolor, wersja na Maca) też nie jest częścią Zmory i pobierasz go sam: Depth Anything V2 Small, Lihe Yang i inni, licencja Apache 2.0, wersja dla Core ML od Apple: [apple/coreml-depth-anything-v2-small](https://huggingface.co/apple/coreml-depth-anything-v2-small). Na Twoim Macu Zmora zmienia w pobranej kopii oznaczenie wersji, żeby model działał też w macOS 13. Wag nie zmienia.
- **Dźwięki otoczenia** pobierane na życzenie z Openverse i Freesound mają licencję CC0. Tytuł, autor i adres strony zapisują się obok pliku w `~/Library/Application Support/Lumora/Dzwieki`.
- **Dźwięki dołączone do wersji na Maca i iPhone'a** (świsty, uderzenia, rower, dron) pochodzą z Freesound i mają licencję CC0. Autorzy i linki: [Baza/AUTORZY.md](Baza/AUTORZY.md).
- **Ikona** powstała dla tego projektu, plik `Ikona/Zmora.icns`.
- **Muzyka, filmy, pliki LUT i napisy SRT** należą do Ciebie albo ich autorów. Zmora nie sprawdza praw do nich.

## Wersja na Windows

Kod w folderze `Windows` jest na tej samej licencji co reszta, z dodatkowym zezwoleniem niżej. Program korzysta z bibliotek innych osób. Pełne teksty ich licencji instalator wkłada do folderu programu, do `Licencje` i `ffmpeg`.

- **FFmpeg**: GNU LGPL w wersji 3. Wersja, źródła i konfiguracja są w [Windows/FFMPEG.md](Windows/FFMPEG.md).
- **FFmpeg.AutoGen**: licencja z jego pliku `LICENSE.txt`.
- **Vortice.Windows, SharpGen, NAudio, .NET**: MIT.
- **Windows App SDK (WinUI), Windows ML z ONNX Runtime i DirectML, Windows SDK dla .NET, WebView2**: licencje Microsoftu.
- **Model do znajdowania osób** nie jest częścią Zmory. Pobierasz go sam, przyciskiem: [Robust Video Matting](https://github.com/PeterL1n/RobustVideoMatting) (Shanchuan Lin i inni), GPL-3.0.
- **Model AI do dorysowywania tła** w wersji ONNX: [Carve/LaMa-ONNX](https://huggingface.co/Carve/LaMa-ONNX), Apache 2.0. Też pobierasz go sam.

## Dodatkowe zezwolenie

Dodatkowe zezwolenie według punktu 7 GNU GPL w wersji 3. Udziela go autor Zmory i dotyczy tylko jego kodu:

> Additional permission under GNU GPL version 3 section 7
>
> If you modify this Program, or any covered work, by linking or combining it with the Microsoft Windows App SDK, Windows ML (including ONNX Runtime and DirectML), the Windows SDK projections for .NET, Microsoft Edge WebView2 or the .NET runtime (or modified versions of those libraries), containing parts covered by the terms of their licenses, the licensor of this Program grants you additional permission to convey the resulting work.

Po polsku: wolno łączyć Zmorę z tymi bibliotekami Microsoftu i rozdawać całość. Rozstrzyga tekst angielski. Zezwolenie nie zmienia licencji bibliotek i modeli innych osób.
