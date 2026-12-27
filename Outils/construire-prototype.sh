#!/bin/bash
# Compile l'app de mesure et prépare « dist/Codes (prototype).app ».
set -euo pipefail
cd "$(dirname "$0")/.."
app="dist/Codes (prototype).app"
swift build -c release --arch arm64 --product Prototype
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --arch arm64 --show-bin-path)/Prototype" "$app/Contents/MacOS/"
cp Ressources/Prototype-Info.plist "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "${NUMERO:-1}" "$app/Contents/Info.plist"
# Sans certificat : à chaque nouvelle compilation, macOS redemandera l'accès à Messages et au trousseau.
codesign --force --options runtime --sign - "$app"
codesign --verify --strict "$app"
echo "Prêt : $app"
