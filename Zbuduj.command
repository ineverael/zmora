#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
work="$(mktemp -d "${TMPDIR:-/tmp}/ZmoraBuild.XXXXXX")"
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)"
dest="$PWD/Wydania/$version/Zmora.app"
app="$work/Zmora.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$PWD/Wydania/$version"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
plutil -lint Info.plist
cp -X Info.plist "$app/Contents/"
cp -X Ikona/Zmora.icns LICENCJE.md LICENSE "$app/Contents/Resources/"
# Prawdziwe nagrania na cięcia, z listą autorów.
mkdir -p "$app/Contents/Resources/Baza"
cp -X Baza/*.m4a Baza/AUTORZY.md "$app/Contents/Resources/Baza/"
# Opis w programie działa bez internetu: bez zewnętrznej czcionki, przycisków pobierania i linków, z zakazem łączenia się z siecią.
mkdir -p "$app/Contents/Resources/Opis/obrazy"
cp -X Opis/obrazy/*.jpg Opis/obrazy/*.png "$app/Contents/Resources/Opis/obrazy/"
rm -f "$app/Contents/Resources/Opis/obrazy/"ip-*.jpg   # zrzuty z iPhone'a są tylko na stronie projektu
for page in index index-en instrukcja instrukcja-en; do
    out="$app/Contents/Resources/Opis/$page.html"
    sed -E -e '/fonts\.googleapis\.com/d' -e '/releases\/latest/d' -e 's#<a href="https://[^"]*">([^<]*)</a>#\1#g' -e "s#<meta charset=\"utf-8\">#&<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; img-src file:; style-src 'unsafe-inline'; script-src 'unsafe-inline'\">#" "Opis/$page.html" > "$out"
    grep -q "Content-Security-Policy" "$out"
    if grep -q "https\{0,1\}://" "$out"; then echo "Opis łączy się z siecią: $page"; exit 1; fi
    # Brak obrazka widać dopiero w oknie, więc sprawdzam go tutaj.
    grep -o 'obrazy/[A-Za-z0-9-]*\.[a-z]*' "$out" | sort -u | while read -r pic; do [[ -f "Opis/$pic" ]] || { echo "Brakuje $pic"; exit 1; }; done
done
# Teksty okien macOS z pytaniem o zgodę, w obu językach.
for l in pl en; do plutil -lint "Jezyki/$l.lproj/InfoPlist.strings"; ditto "Jezyki/$l.lproj" "$app/Contents/Resources/$l.lproj"; done
# Niezależne części działają równolegle. Błąd dowolnej przerywa budowę.
pids=()
finish() {
    local bad=0
    for pid in "${pids[@]}"; do wait "$pid" || bad=1; done
    pids=()
    return $bad
}
xcrun swiftc -swift-version 5 -parse-as-library -O -wmo Zrodla/Rdzen/*.swift Testy/Regresja.swift -o "$work/regresja" & pids+=($!)
xcrun swiftc -swift-version 5 -parse-as-library -O -wmo Zrodla/Rdzen/*.swift $(ls Testy/*.swift | grep -v Regresja) -o "$work/etapy" & pids+=($!)
finish
groups=(predkosc eksport rozmycie wykonczenie montaz miks media proxy kolor barwy kadr wybor asystent muzyka napisy podzial dzwieki rytm sprzatanie zdjecia uklad klatki sledzenie hdr zmiany stabilizacja zyroskop wiatr style dlog dodatki czat abonament pasy usuwanie usuwanie2 usuwanie3 usuwanie4 usuwanie6 glosnosc kontrola czesci obraz pamiec pamiecprojektu mozliwosci aimontaz jezyk grupykoloru warstwy sciezki przesuwanie dlugosc dodatkios efekty osoba efektyai posluchaj kolko presety wspolne hdr27 dlog27)
# Najwyżej 5 grup naraz. Przy większej liczbie grupy zabierają sobie procesor i przekraczają limit czasu.
"$work/regresja" > "$work/regresja.log" 2>&1 & pids+=($!)
# xargs nie zgłasza błędu grupy, dlatego każda udana zostawia plik .ok, a brak pliku przerywa budowę.
printf '%s\n' "${groups[@]}" | xargs -P 4 -I{} sh -c '"$1/etapy" "$2" > "$1/$2.log" 2>&1 && touch "$1/$2.ok"; true' _ "$work" {} & pids+=($!)
ok=0; finish || ok=1
for g in "${groups[@]}"; do [[ -f "$work/$g.ok" ]] || { echo "Nie przeszła grupa: $g"; ok=1; }; done
# Maski, kształty, ślady, kafelki, krajobraz, odszumianie, osoby i płynne zwolnienie mocno obciążają kartę graficzną, więc działają same, po pozostałych grupach.
"$work/etapy" maski > "$work/maski.log" 2>&1 || ok=1
"$work/etapy" kafelki > "$work/kafelki.log" 2>&1 || ok=1
"$work/etapy" ksztalt > "$work/ksztalt.log" 2>&1 || ok=1
"$work/etapy" slady > "$work/slady.log" 2>&1 || ok=1
"$work/etapy" kolejnosc > "$work/kolejnosc.log" 2>&1 || ok=1
"$work/etapy" jasnosci > "$work/jasnosci.log" 2>&1 || ok=1
"$work/etapy" swobodaai > "$work/swobodaai.log" 2>&1 || ok=1
"$work/etapy" krajobraz > "$work/krajobraz.log" 2>&1 || ok=1
"$work/etapy" zamglenie > "$work/zamglenie.log" 2>&1 || ok=1
"$work/etapy" odszumianie > "$work/odszumianie.log" 2>&1 || ok=1
"$work/etapy" dopasowanie > "$work/dopasowanie.log" 2>&1 || ok=1
"$work/etapy" razem > "$work/razem.log" 2>&1 || ok=1
"$work/etapy" sylwetki > "$work/sylwetki.log" 2>&1 || ok=1
"$work/etapy" wskazane > "$work/wskazane.log" 2>&1 || ok=1
"$work/etapy" krzywebarw > "$work/krzywebarw.log" 2>&1 || ok=1
"$work/etapy" kolor_ai > "$work/kolor_ai.log" 2>&1 || ok=1
"$work/etapy" nowe_niebo > "$work/nowe_niebo.log" 2>&1 || ok=1
"$work/etapy" szukane > "$work/szukane.log" 2>&1 || ok=1
"$work/etapy" wskazanemiara > "$work/wskazanemiara.log" 2>&1 || ok=1
"$work/etapy" plynnie > "$work/plynnie.log" 2>&1 || ok=1
for g in regresja "${groups[@]}" maski kafelki ksztalt slady kolejnosc jasnosci swobodaai krajobraz zamglenie odszumianie dopasowanie razem sylwetki wskazane szukane kolor_ai nowe_niebo krzywebarw wskazanemiara plynnie; do echo "— $g"; cat "$work/$g.log"; done
[[ $ok == 0 ]] || { echo "Testy nie przeszły."; exit 1; }
for arch in x86_64 arm64; do
    echo "Zmora $version — $arch"
    xcrun swiftc -swift-version 5 -sdk "$sdk" -target "$arch-apple-macos13.0" -parse-as-library -O -wmo Zrodla/Rdzen/*.swift Zrodla/*.swift -o "$work/$arch" & pids+=($!)
done
finish
bin="$app/Contents/MacOS/Zmora"
xcrun lipo -create "$work/x86_64" "$work/arm64" -output "$bin"
xcrun lipo -archs "$bin"
codesign --force --sign - "$app"
codesign --verify --strict --all-architectures "$app"
if [[ -e "$dest" ]]; then
    [[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$dest/Contents/Info.plist")" == local.lumora.editor ]] || exit 1
    mv "$dest" "$work/Poprzednia.app"
fi
mv "$app" "$dest"
# Obraz dysku do przeniesienia na drugi Mac.
mkdir "$work/dmg"
ditto "$dest" "$work/dmg/Zmora.app"
ln -s /Applications "$work/dmg/Aplikacje"
cp -X START.md LICENCJE.md LICENSE "$work/dmg/"
hdiutil create -quiet -ov -volname "Zmora $version" -srcfolder "$work/dmg" -fs HFS+ -format UDZO "$work/Zmora.dmg"
hdiutil verify -quiet "$work/Zmora.dmg"
mv -f "$work/Zmora.dmg" "$PWD/Wydania/$version/Zmora-$version.dmg"
echo "$dest"
