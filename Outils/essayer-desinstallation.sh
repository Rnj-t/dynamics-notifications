#!/bin/bash
# Essaie la désinstallation depuis l'app, sur GitHub seulement : le script efface les réglages.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "${GITHUB_ACTIONS:-}" != true ]; then echo "À lancer sur GitHub seulement." >&2; exit 1; fi
nom="Dynamic Notifications"
app="/Applications/$nom.app"
support="$HOME/Library/Application Support"
journal="$HOME/Library/Logs/$nom.log"
corbeille="$HOME/.Trash"
logos="$HOME/Library/Caches/app.dynamicnotifications/logos"
certificat="$support/$nom-signature/original"
voisin="$support/Presse-papiers/historique"
service=app.dynamicnotifications.gmail
essai=$(mktemp -d)
[ ! -e "$app" ]
trap '[ $? = 0 ] || { screencapture -x dist/echec-desinstallation.png; cat "$journal"; ls -la "$support" "$corbeille"; } || true; pkill -x DynamicNotifications || true; pkill -x osascript || true; rm -rf "${essai:?}"' EXIT
processus() { pgrep -f "^$app/Contents/MacOS/DynamicNotifications"; }
attendre() { # secondes, message, commande
  local fin=$((SECONDS + $1)) message=$2; shift 2
  until "$@" >/dev/null 2>&1; do if [ $SECONDS -ge $fin ]; then echo "Échec : $message" >&2; return 1; fi; sleep 0.3; done
}
cliquer() { "$essai/cliquer" "$(processus)" "$1"; }
installer() {
  ditto "dist/$nom.app" "$app"
  defaults write app.dynamicnotifications connexionVue -bool true
  defaults write app.dynamicnotifications essai -string garde
  # Rangés par un autre programme que l'app : elle doit pouvoir les effacer quand même.
  security add-generic-password -s $service -a gmail -w essai
  security add-generic-password -s $service -a cle -w essai
  mkdir -p "$support/$nom-mises-a-jour" "$(dirname "$certificat")" "$(dirname "$voisin")"
  mkdir -p "$logos"
  touch "$journal" "$logos/exemple.fr.json"
  echo essai > "$certificat"
  echo essai > "$voisin"
  # Une base absente : l'app ne lit ni Messages, ni le trousseau au lancement.
  open "$app" --args --base "$essai/absente.db" "$@"
  attendre 10 "l'app ne démarre pas" processus
  sleep 2
  open "$app" # Rouvrir l'app montre les réglages.
  sleep 1
  cliquer 'Désinstaller…'
  sleep 1
}
absente() { [ ! -e "$app" ] && ! processus && [ ! -e "$journal" ]; }
verifier() {
  attendre 30 "l'app n'est pas retirée" absente
  compgen -G "$corbeille/$nom*" >/dev/null
  [ ! -e "$support/$nom-mises-a-jour" ]
  [ ! -e "$logos" ]
  for compte in gmail cle; do
    if security find-generic-password -s $service -a $compte >/dev/null 2>&1; then echo "Il reste un secret : $compte" >&2; exit 1; fi
  done
  # Le certificat de qui publie l'app, et les données d'une autre app.
  [ -s "$certificat" ]
  [ -s "$voisin" ]
  sleep 1
  screencapture -x "dist/desinstallation-$1.png"
  pkill -x osascript
}

swiftc Outils/cliquer.swift -o "$essai/cliquer"

echo "— Annuler ne change rien"
installer
screencapture -x dist/desinstallation.png
cliquer 'Annuler'
sleep 1
processus >/dev/null
security find-generic-password -s $service -a gmail >/dev/null

echo "— Désinstaller en gardant les réglages"
cliquer 'Désinstaller…'
sleep 1
cliquer 'Désinstaller'
verifier gardes
[ "$(defaults read app.dynamicnotifications essai)" = garde ]
# Réinstallée, l'app doit de nouveau proposer de connecter Gmail et Messages.
if defaults read app.dynamicnotifications connexionVue >/dev/null 2>&1; then echo "La connexion ne serait plus proposée." >&2; exit 1; fi

echo "— Tout supprimer"
installer --tout
cliquer 'Tout supprimer'
verifier tout
if defaults read app.dynamicnotifications >/dev/null 2>&1; then echo "Il reste des réglages." >&2; exit 1; fi

echo "— Une autre app n'est jamais jetée, même sur une erreur de chemin"
autre="$essai/Autre.app"
mkdir -p "$autre/Contents"
plutil -create xml1 "$autre/Contents/Info.plist"
plutil -insert CFBundleIdentifier -string essai.autre "$autre/Contents/Info.plist"
if Ressources/desinstaller.sh 999999 "$autre" tout; then echo "Une autre app aurait dû être refusée." >&2; exit 1; fi
[ -e "$autre" ]
rm -rf "${support:?}/$nom-signature" "${support:?}/Presse-papiers" "$journal"
echo "Tout est bon"
