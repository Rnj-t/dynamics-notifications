#!/bin/bash
# Compile l'app et prépare « dist/Dynamic Notifications.app ».
set -euo pipefail
cd "$(dirname "$0")"
app="dist/Dynamic Notifications.app"
binaire="$app/Contents/MacOS/DynamicNotifications"

swift build -c release --arch arm64 --product DynamicNotifications
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --arch arm64 --show-bin-path)/DynamicNotifications" "$app/Contents/MacOS/"
cp Ressources/Info.plist "$app/Contents/"
cp Ressources/Gmail.png Ressources/remplacer.sh Ressources/desinstaller.sh "$app/Contents/Resources/"
# « swift build » de Xcode 27 inscrit la version minimale de macOS à la place de celle du SDK, et macOS donnerait à l'app
# le rendu d'une version plus ancienne : https://github.com/swiftlang/swift-build/issues/1887
lire() { vtool -show-build "$binaire" | awk -v champ="$1" '$1 == champ { print $2; exit }'; }
sdk=$(xcrun --sdk macosx --show-sdk-version)
if [ "$(lire sdk)" != "$sdk" ]; then
  vtool -set-build-version macos "$(lire minos)" "$sdk" -replace -output "$binaire.corrige" "$binaire"
  mv "$binaire.corrige" "$binaire"
  chmod +x "$binaire"
fi
[ "$(lire sdk)" = "$sdk" ]
# Le numéro de compilation distingue deux versions qui portent le même nom.
plutil -replace CFBundleVersion -string "${NUMERO:-1}" "$app/Contents/Info.plist"

# macOS dessine lui-même le verre et les variantes à partir des calques. Chemins complets : actool ne part pas du dossier courant.
xcrun actool "$PWD/Ressources/AppIcon.icon" --compile "$PWD/$app/Contents/Resources" --app-icon AppIcon --platform macosx --target-device mac \
  --minimum-deployment-target 26.0 --output-partial-info-plist "$PWD/dist/icone.plist" --errors --warnings --output-format human-readable-text
[ -f "$app/Contents/Resources/Assets.car" ]

# Avec un certificat, macOS garde les autorisations d'une version à l'autre.
codesign --force --options runtime --sign "${SIGNATURE:--}" "$app"
codesign --verify --strict "$app"
echo "Prêt : $app"
