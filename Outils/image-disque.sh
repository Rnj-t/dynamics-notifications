#!/bin/bash
# Prépare « dist/Dynamics-Notifications.dmg » à partir de l'app compilée : une fenêtre où glisser l'app dans Applications.
set -euo pipefail
cd "$(dirname "$0")/.."
# Le script pilote le Finder.
if [ "${GITHUB_ACTIONS:-}" != true ]; then echo "À lancer sur GitHub seulement." >&2; exit 1; fi
nom="Dynamics Notifications"
image="dist/Dynamics-Notifications.dmg"
travail=$(mktemp -d)
volume="/Volumes/$nom"
detacher() { for _ in 1 2 3 4 5; do [ -d "$volume" ] || return 0; hdiutil detach "$volume" >/dev/null 2>&1 || sleep 1; done; [ ! -d "$volume" ]; }
trap 'detacher || true; rm -rf "${travail:?}"' EXIT
[ ! -d "$volume" ]

mkdir -p "$travail/contenu/.fond"
ditto "dist/$nom.app" "$travail/contenu/$nom.app"
ln -s /Applications "$travail/contenu/Applications"
swift Outils/fond-image-disque.swift "$travail"
# Les deux tailles dans un seul fichier : le Finder choisit la bonne selon l'écran.
tiffutil -cathidpicheck "$travail/fond.png" "$travail/fond@2x.png" -out "$travail/contenu/.fond/fond.tiff" >/dev/null 2>&1

hdiutil create -volname "$nom" -srcfolder "$travail/contenu" -fs HFS+ -format UDRW "$travail/brouillon.dmg" >/dev/null
hdiutil attach "$travail/brouillon.dmg" -noautoopen >/dev/null
# Le Finder garde la place des icônes dans « .DS_Store ».
osascript - "$nom" <<'FIN'
on run {nom}
  with timeout of 60 seconds
    tell application "Finder"
      tell disk nom
        open
        set fenetre to container window
        set current view of fenetre to icon view
        set toolbar visible of fenetre to false
        set statusbar visible of fenetre to false
        set pathbar visible of fenetre to false
        set bounds of fenetre to {300, 160, 820, 448}
        set vue to icon view options of fenetre
        set arrangement of vue to not arranged
        set icon size of vue to 128
        set text size of vue to 13
        set background picture of vue to file ".fond:fond.tiff"
        set position of item (nom & ".app") to {126, 100}
        set position of item "Applications" to {394, 100}
        update without registering applications
        delay 2
        close
      end tell
    end tell
  end timeout
end run
FIN
sync
for _ in $(seq 20); do [ -s "$volume/.DS_Store" ] && break; sleep 0.5; done
[ -s "$volume/.DS_Store" ]
rm -rf "${volume:?}/.fseventsd" "${volume:?}/.Trashes"
detacher
rm -f "$image"
hdiutil convert "$travail/brouillon.dmg" -format UDZO -imagekey zlib-level=9 -o "$image" >/dev/null
# Signée comme l'app. Sans certificat, macOS vérifie seulement l'app.
if [ -n "${SIGNATURE:-}" ]; then codesign --force --sign "$SIGNATURE" "$image"; fi
hdiutil verify "$image" >/dev/null 2>&1
echo "Prêt : $image ($(du -h "$image" | cut -f1 | tr -d ' '))"
