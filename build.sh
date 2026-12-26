#!/bin/bash
# Compila en release y deja la app en .build/Instant.app, con firma ad hoc. No instala ni borra nada.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
BIN="$(swift build -c release --show-bin-path)"
APP=".build/Instant.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/es.lproj"
cp -f "$BIN/Instant" "$APP/Contents/MacOS/"
cp -f Info.plist "$APP/Contents/"
echo '"CFBundleDisplayName" = "Instant";' > "$APP/Contents/Resources/es.lproj/InfoPlist.strings"
[ -f "$APP/Contents/Resources/Icono.icns" ] || "$BIN/Pruebas" --icono "$APP/Contents/Resources/Icono.icns"
codesign --force --options runtime --entitlements Instant.entitlements -s - "$APP"
echo "Lista: $(pwd)/$APP"
