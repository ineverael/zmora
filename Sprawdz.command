#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
work="$(mktemp -d "${TMPDIR:-/tmp}/Zmora.XXXXXX")"
trap 'rm -f "$work/intel" "$work/arm" "$work/Sprzet"; rmdir "$work"' EXIT
for pair in x86_64:intel arm64:arm; do
  xcrun swiftc -swift-version 5 -target "${pair%:*}-apple-macos13.0" -sdk "$(xcrun --sdk macosx --show-sdk-path)" Sprzet.swift -o "$work/${pair#*:}"
done
xcrun lipo -create "$work/intel" "$work/arm" -output "$work/Sprzet"
codesign --force --sign - "$work/Sprzet"
codesign --verify --strict "$work/Sprzet"
xcrun lipo -archs "$work/Sprzet"
"$work/Sprzet"
