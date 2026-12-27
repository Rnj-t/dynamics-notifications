#!/bin/bash
# Essaie l'app compilée : un SMS arrive, le code s'affiche, un clic le copie. Puis fait les captures dans « dist ».
set -euo pipefail
cd "$(dirname "$0")"
# Le script déplace le pointeur et change le presse-papiers.
if [ "${GITHUB_ACTIONS:-}" != true ]; then echo "À lancer sur GitHub seulement." >&2; exit 1; fi
app="dist/Dynamic Notifications.app"
travail=$(mktemp -d)
base="$travail/chat.db"
fermer() { pkill -x DynamicNotifications || true; while pgrep -x DynamicNotifications >/dev/null; do sleep 0.1; done; }
trap 'fermer; exec 3>&- || true; rm -rf "${travail:?}"' EXIT

swift Outils/ecran.swift
swiftc -O Outils/survoler.swift -o "$travail/survoler"
sleep 1
largeur=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSScreen.mainScreen.frame.size.width')
milieu=$((largeur / 2))

capturer() { # nom, puis options de la démonstration
  local nom=$1; shift
  "$travail/survoler" 20 500
  open -n "$app" --args --demo --fond "$PWD/Outils/fond.svg" "$@"
  sleep 2.5
  pgrep -x DynamicNotifications >/dev/null
  screencapture -x -R "$((milieu - 300)),0,600,240" "dist/$nom.png"
  fermer
}

# Une connexion reste ouverte, comme celle de Messages : sinon SQLite supprime « chat.db-wal ».
mkfifo "$travail/sql"
sqlite3 "$base" < "$travail/sql" >/dev/null &
exec 3> "$travail/sql"
cat >&3 <<'FIN'
PRAGMA journal_mode = WAL;
CREATE TABLE handle (ROWID INTEGER PRIMARY KEY, id TEXT);
CREATE TABLE message (ROWID INTEGER PRIMARY KEY AUTOINCREMENT, guid TEXT, text TEXT, attributedBody BLOB, handle_id INTEGER, date INTEGER, is_from_me INTEGER);
INSERT INTO handle VALUES (1, 'Exemple');
FIN
sms() { echo "INSERT INTO message (guid, text, handle_id, date, is_from_me) VALUES ('$1', 'Votre code est $1', 1, CAST((julianday('now') - 2451910.5) * 86400000000000.0 AS INTEGER), 0);" >&3; }
attendre() { # le presse-papiers doit contenir $1
  for _ in $(seq 30); do [ "$(pbpaste)" = "$1" ] && return; sleep 0.1; done
  echo "Presse-papiers : « $(pbpaste) » au lieu de « $1 »" >&2
  screencapture -x dist/echec.png
  exit 1
}
sleep 1

echo "— Un clic copie le code"
printf rien | pbcopy
"$travail/survoler" 20 500
open "$app" --args --base "$base"
sleep 3
sms 482911
sleep 1.5
screencapture -x -R "$((milieu - 300)),0,600,240" dist/arrivee.png
[ "$(pbpaste)" = rien ] # Rien n'est copié sans qu'on l'ait demandé.
# Au centre du bouton « Copier » du panneau.
"$travail/survoler" $((milieu + 135)) 44 clic
attendre 482911
sleep 0.4
screencapture -x -R "$((milieu - 300)),0,600,240" dist/apres-clic.png

echo "— Au survol, le panneau réduit se rouvre"
"$travail/survoler" 20 500
sms 482922
sleep 8
"$travail/survoler" $milieu 20
sleep 1
screencapture -x -R "$((milieu - 300)),0,600,240" dist/survol.png
"$travail/survoler" $((milieu + 135)) 44 clic
attendre 482922
fermer

echo "— Copie automatique"
"$travail/survoler" 20 500
open "$app" --args --base "$base" -copieAuto YES
sleep 3
sms 482933
attendre 482933
fermer

echo "— L'accès à Messages reprend après une relance, puis avance seul"
chmod 000 "$base"
defaults write app.dynamicnotifications connexionMessages -bool true
open "$app" --args --base "$base"
sleep 3
screencapture -x dist/acces-attendu.png
defaults read app.dynamicnotifications connexionMessages >/dev/null
chmod 600 "$base"
sleep 4
screencapture -x dist/acces-donne.png
if defaults read app.dynamicnotifications connexionMessages >/dev/null 2>&1; then echo "L'accès donné n'a pas été vu" >&2; exit 1; fi
fermer

echo "— Premier lancement"
open "$app"
sleep 3
screencapture -x dist/premier-lancement.png
[ "$(defaults read app.dynamicnotifications connexionVue)" = 1 ]
fermer

echo "— Captures"
transparence() { osascript -l JavaScript -e 'ObjC.import("AppKit"); "Transparence réduite : " + $.NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency'; }
# La machine de GitHub réduit la transparence : une capture du verre opaque, puis les autres avec le vrai verre.
transparence
capturer verre-opaque --etape sms --verre
defaults write com.apple.universalaccess reduceTransparency -bool false || echo "Réglage refusé : le verre restera opaque"
sleep 1
transparence
capturer encoche-sms --encoche --etape sms
capturer encoche-mail --encoche --etape mail
capturer encoche-deux --encoche --etape deux
capturer encoche-auto --encoche --etape auto
capturer encoche-reduit --encoche --etape reduit
capturer encoche-copie --encoche --etape copie
capturer encoche-panne --encoche --etape panne
capturer encoche-verre --encoche --etape sms --verre
capturer encoche-verre-reduit --encoche --etape reduit --verre
capturer verre-copie --etape copie --verre
capturer verre-sms --etape sms --verre
capturer verre-sms-sombre --etape sms --verre --sombre
capturer verre-deux --etape deux --verre
capturer verre-auto --etape auto --verre
capturer verre-reduit --etape reduit --verre
capturer verre-reduit-sombre --etape reduit --verre --sombre
capturer noir-sms --etape sms --noir
for mode in clair sombre; do
  open -n "$app" --args --demo --encoche --etape reglages --fond "$PWD/Outils/fond.svg" $([ $mode = sombre ] && echo --sombre)
  sleep 3
  screencapture -x "dist/reglages-$mode.png"
  fermer
done
for etape in depart gmail-1 gmail-2 gmail-main gmail-fichier gmail-3 gmail-4 gmail-aide gmail-refus gmail-echec gmail-5 messages-1 messages-2 messages-vide messages-3 messages-4 \
  maj-repos maj-cherche maj-tele maj-prete maj-faite maj-echec maj-retour desinstaller; do
  # En sombre, les étapes qui montrent chaque élément au moins une fois.
  case $etape in depart|gmail-1|gmail-2|gmail-main|gmail-3|messages-2|maj-tele|maj-repos|desinstaller) modes="clair sombre" ;; *) modes=clair ;; esac
  for mode in $modes; do
    open -n "$app" --args --demo --etape $etape --fond "$PWD/Outils/fond.svg" $([ $mode = sombre ] && echo --sombre)
    sleep 1.2
    # Un clic dans la marge gauche rend la fenêtre active : sinon, macOS grise le bouton principal.
    "$travail/survoler" $((milieu - 235)) 350 clic
    sleep 0.4
    pgrep -x DynamicNotifications >/dev/null
    case $etape in maj-*|desinstaller) image="$etape-$mode" ;; *) image="connexion-$etape-$mode" ;; esac
    screencapture -x "dist/$image.png"
    fermer
  done
done

# L'icône, telle que macOS la dessine.
outil="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
if [ -x "$outil" ]; then
  for rendu in Default Dark ClearLight TintedDark; do
    "$outil" "$PWD/Ressources/AppIcon.icon" --export-image --output-file "$PWD/dist/icone-$rendu.png" --platform macOS --rendition "$rendu" --width 512 --height 512 --scale 1 || echo "Icône $rendu : rendu refusé"
  done
else echo "Icon Composer absent"; fi
echo "Tout est bon"
