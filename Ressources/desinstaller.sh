#!/bin/bash
# Lancé par l'app pour se désinstaller. L'app va dans la corbeille, ses fichiers sont supprimés pour de bon.
# Usage : desinstaller.sh <processus à attendre> <app en place> <tout|garder>
# « garder » laisse les réglages, pour une réinstallation. L'accès à Gmail a déjà été effacé du trousseau par l'app.
set -uo pipefail
pid=$1 app=$2 mode=$3
identifiant="app.dynamicnotifications"
bibliotheque="${HOME:?}/Library"
journal="$bibliotheque/Logs/Dynamic Notifications.log"
renoncer() {
  echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) désinstallation : $1" >> "$journal"
  osascript -e 'on run argv' -e 'display alert "L’app n’a pas été désinstallée" message (item 1 of argv)' -e 'end run' \
    "$1 Tes réglages sont intacts, mais les accès à Gmail et à Messages ont pu être retirés." >/dev/null 2>&1 &
  exit 1
}

case "$mode" in tout|garder) ;; *) echo "Mode inconnu : $mode" >&2; exit 2 ;; esac
# Ne jamais jeter autre chose que cette app.
if [ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist" 2>/dev/null)" != "$identifiant" ]; then
  renoncer "L’app est introuvable."
fi

# Attendre : en quittant, l'app peut encore écrire ses réglages.
for _ in $(seq 60); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
if kill -0 "$pid" 2>/dev/null; then
  renoncer "L’app ne s’est pas fermée."
fi

# Avant la corbeille : macOS ne retrouve plus les autorisations d'une app absente.
tccutil reset All "$identifiant" >/dev/null 2>&1

/usr/bin/trash "$app" >/dev/null 2>&1
if [ -e "$app" ]; then
  open "$app"
  renoncer "macOS a refusé de la mettre à la corbeille."
fi

# Des chemins complets, un par un. « Dynamic Notifications-signature », à côté, contient le certificat de qui publie l'app : ne pas y toucher.
rm -rf "$bibliotheque/Application Support/Dynamic Notifications-mises-a-jour" \
       "$(dirname "$app")/.Dynamic Notifications-nouvelle" \
       "$bibliotheque/Caches/$identifiant" \
       "$bibliotheque/HTTPStorages/$identifiant" \
       "$bibliotheque/Saved Application State/$identifiant.savedState"
if [ "$mode" = tout ]; then
  # Par « defaults » d'abord : macOS garde les réglages en mémoire et réécrirait le fichier.
  defaults delete "$identifiant" >/dev/null 2>&1
  rm -f "$bibliotheque/Preferences/$identifiant.plist"
fi
rm -f "$journal"
suite="Tes réglages sont conservés."
if [ "$mode" = tout ]; then suite="Tes réglages ont été supprimés."; fi
osascript -e 'on run argv' -e 'display alert "Dynamic Notifications est désinstallé" message (item 1 of argv)' -e 'end run' \
  "L’app est dans la corbeille. $suite" >/dev/null 2>&1 &
