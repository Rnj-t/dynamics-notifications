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
barre=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); const e = $.NSScreen.mainScreen, v = e.visibleFrame; Math.round(e.frame.size.height - v.origin.y - v.size.height)')
# La première goutte : douze points sous la barre des menus, et soixante de haut.
goutte=$((barre + 12 + 30))
bouton=$((milieu + 105))

capturer() { # nom, puis options de la démonstration
  local nom=$1; shift
  "$travail/survoler" 20 500
  open -n "$app" --args --demo --fond "$PWD/Outils/${fond:-fond}.svg" "$@"
  sleep 2.5
  pgrep -x DynamicNotifications >/dev/null
  screencapture -x -R "$((milieu - 300)),0,600,300" "dist/$nom.png"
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
"$travail/survoler" $bouton $goutte clic
attendre 482911
sleep 0.6
screencapture -x -R "$((milieu - 300)),0,600,240" dist/apres-clic.png

echo "— Au survol, le panneau réduit se rouvre"
"$travail/survoler" 20 500
sms 482922
sleep 8
screencapture -x -R "$((milieu - 300)),0,600,240" dist/avant-survol.png
"$travail/survoler" $milieu $((barre + 12 + 18))
sleep 1
screencapture -x -R "$((milieu - 300)),0,600,240" dist/survol.png
"$travail/survoler" $bouton $goutte clic
attendre 482922
fermer

echo "— Deux codes copiés à la suite"
"$travail/survoler" 20 500
open "$app" --args --base "$base"
sleep 3
sms 482944
sleep 1.2
sms 482955
sleep 1.5
"$travail/survoler" $bouton $goutte clic
attendre 482955
sleep 2.2
screencapture -x -R "$((milieu - 300)),0,600,240" dist/apres-premiere-copie.png
"$travail/survoler" $bouton $goutte clic
attendre 482944
sleep 3
screencapture -x -R "$((milieu - 300)),0,600,240" dist/apres-deux-copies.png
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
# Elle réduit aussi les animations : les rétablir pour les filmer.
mouvement() { osascript -l JavaScript -e 'ObjC.import("AppKit"); "Animations réduites : " + $.NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion'; }
mouvement
defaults write com.apple.universalaccess reduceMotion -bool false || echo "Réglage refusé : rien ne sera animé"
sleep 1
mouvement
filmer() { screencapture -v -V "${2:-6}" -x -R "$((milieu - 300)),0,600,300" "dist/$1.mov" & film=$!; duree=${2:-6}; sleep 1.5; }
finir() { # un film bloqué ne doit pas bloquer tout l'essai
  for _ in $(seq $((duree + 20))); do kill -0 $film 2>/dev/null || { wait $film; return; }; sleep 1; done
  echo "Film bloqué. Processeur de l'app : $(ps -axo %cpu=,comm= | grep DynamicNotifications || true)" >&2
  screencapture -x dist/echec.png
  exit 1
}
for forme in encoche noir verre; do
  echo "— Arrivée, réduction et départ : $forme"
  "$travail/survoler" 20 500
  open -n "$app" --args --demo --$forme --etape parcours --fond "$PWD/Outils/fond.svg"
  filmer parcours-$forme 18
  finir
  screencapture -x -R "$((milieu - 300)),0,600,200" "dist/parcours-$forme-fin.png"
  echo "Processeur de l'app, sans code affiché : $(ps -axo %cpu=,comm= | grep DynamicNotifications)"
  fermer
done
echo "— Autour de l'encoche : copier, puis rouvrir au survol"
"$travail/survoler" 20 500
open -n "$app" --args --demo --encoche --etape joue --fond "$PWD/Outils/fond.svg"
sleep 2.5
filmer film-encoche
"$travail/survoler" $((milieu + 135)) 58 clic
attendre 482913
finir
"$travail/survoler" $milieu 100
"$travail/survoler" $((milieu + 120)) 16
sleep 1
"$travail/survoler" $((milieu + 135)) 58 clic
attendre 730164
sleep 3.5
screencapture -x -R "$((milieu - 300)),0,600,200" dist/film-fin.png
fermer
echo "— Gouttes : copier, puis laisser la suivante remonter"
"$travail/survoler" 20 500
open -n "$app" --args --demo --noir --etape joue --fond "$PWD/Outils/fond.svg"
sleep 2.5
filmer film-gouttes
"$travail/survoler" $bouton $goutte clic
attendre 482913
finir
fermer
capturer encoche-sms --encoche --etape sms
capturer encoche-mail --encoche --etape mail
capturer encoche-deux --encoche --etape deux
capturer encoche-auto --encoche --etape auto
capturer encoche-trois --encoche --etape trois
capturer encoche-sans-duree --encoche --etape sans-duree
for etape in reduit reduit-deux reduit-long reduit-sans-duree reduit-copie copie retour coche; do capturer encoche-$etape --encoche --etape $etape; done
capturer encoche-initiale --encoche --etape initiale
capturer encoche-auto-long --encoche --etape auto-long
capturer verre-auto-long --etape auto-long --verre
capturer encoche-gmail-plein --encoche --etape gmail-plein
capturer verre-gmail-plein --etape gmail-plein --verre
capturer verre-gmail-plein-sombre --etape gmail-plein --verre --sombre
capturer noir-gmail-plein --etape gmail-plein --noir
capturer verre-initiale-sombre --etape initiale --verre --sombre
capturer encoche-reduit-mail --encoche --etape reduit-mail
capturer verre-initiale --etape initiale --verre
capturer verre-reduit-mail --etape reduit-mail --verre
capturer encoche-icones --encoche --etape icones
capturer verre-icones --etape icones --verre
capturer encoche-panne --encoche --etape panne
# Un ancien choix du verre : l'encoche reste en noir.
capturer encoche-verre --encoche --etape sms --verre
capturer verre-copie --etape copie --verre
capturer verre-sms --etape sms --verre
capturer verre-sms-sombre --etape sms --verre --sombre
capturer verre-deux --etape deux --verre
capturer verre-auto --etape auto --verre
capturer verre-trois --etape trois --verre
capturer verre-deux-sombre --etape deux --verre --sombre
capturer verre-copie-sombre --etape copie --verre --sombre
capturer verre-sans-duree --etape sans-duree --verre
capturer verre-panne --etape panne --verre
for etape in reduit reduit-deux reduit-long reduit-sans-duree reduit-copie; do capturer verre-$etape --etape $etape --verre; done
capturer verre-reduit-deux-sombre --etape reduit-deux --verre --sombre
# Sur un fond presque blanc, le bord du verre se voit le moins.
fond=fond-clair capturer verre-fond-clair --etape sms --verre
fond=fond-clair capturer verre-fond-clair-sombre --etape sms --verre --sombre
fond=fond-clair capturer verre-reduit-fond-clair --etape reduit-deux --verre
for etape in sms trois copie reduit-deux; do capturer noir-$etape --etape $etape --noir; done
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
