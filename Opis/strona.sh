#!/bin/bash
# Składa stronę internetową z tych samych plików, które pokazuje program. $1: folder na wynik.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p "$1/obrazy"
cp obrazy/*.jpg obrazy/*.png "$1/obrazy/"
repo="https://github.com/ineverael/zmora"
style="display:flex;flex-wrap:wrap;justify-content:flex-end;gap:8px 22px;padding:12px max(16px,4vw);background:#0d0d0d;font-size:15px"
page() { # plik, etykiety i adresy odnośników
    local file="$1" bar="" out; shift
    while (($#)); do bar+="<a style=\"color:#d98a5c\" href=\"$2\">$1</a>"; shift 2; done
    out="$dest/$file.html"
    # Bez czcionki z Google, żeby strona nie wysyłała tam adresów odwiedzających.
    sed -e '/fonts\.googleapis\.com/d' -e "s|<body>|<body><div style=\"$style\">$bar</div>|" "$file.html" > "$out"
    grep -q "$repo" "$out"
}
dest="$1"
page index "Instrukcja" instrukcja.html "English" index-en.html "GitHub" "$repo"
page index-en "User guide" instrukcja-en.html "Polski" index.html "GitHub" "$repo"
page instrukcja "O programie" index.html "English" instrukcja-en.html "GitHub" "$repo"
page instrukcja-en "About Zmora" index-en.html "Polski" instrukcja.html "GitHub" "$repo"
