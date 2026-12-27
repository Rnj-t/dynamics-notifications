#!/bin/bash
# Essaie le .dmg comme un utilisateur : glisser l'app dans Applications, l'ouvrir, puis l'ouvrir sans l'avoir glissée.
set -euo pipefail
cd "$(dirname "$0")/.."
# Le script installe et supprime l'app dans Applications, et change l'apparence du Mac.
if [ "${GITHUB_ACTIONS:-}" != true ]; then echo "À lancer sur GitHub seulement." >&2; exit 1; fi
nom="Dynamic Notifications"
image="dist/Dynamic-Notifications.dmg"
volume="/Volumes/$nom"
installee="/Applications/$nom.app"
travail=$(mktemp -d)
fermer() { pkill -x DynamicNotifications || true; while pgrep -x DynamicNotifications >/dev/null; do sleep 0.1; done; }
trap 'fermer; hdiutil detach "$volume" -force >/dev/null 2>&1 || true; rm -rf "${travail:?}"' EXIT
echouer() { echo "Échec : $1" >&2; ps -axww -o pid=,command= | grep "[D]ynamicsNotifications" >&2 || true; screencapture -x dist/echec-image.png; exit 1; }
patienter() { local quoi=$1; shift; for _ in $(seq 60); do "$@" >/dev/null 2>&1 && return; sleep 0.25; done; echouer "$quoi"; }
tourne() { ps -axww -o command= | programme="$1/Contents/MacOS/DynamicNotifications" awk 'index($0, ENVIRON["programme"]) == 1 { vu = 1 } END { exit !vu }'; }
[ ! -e "$installee" ]

swift Outils/ecran.swift >/dev/null
swiftc -O Outils/glisser.swift -o "$travail/glisser"
swiftc -O Outils/accepter.swift -o "$travail/accepter"

echo "— Contenu"
hdiutil attach "$image" -noautoopen >/dev/null
codesign --verify --strict "$volume/$nom.app"
[ "$(readlink "$volume/Applications")" = /Applications ]
[ "$(ls "$volume" | wc -l | tr -d ' ')" = 2 ]

ouvrir_fenetre() { open "$volume"; sleep 2; osascript -e "tell application \"Finder\" to activate" -e "tell application \"Finder\" to get bounds of container window of disk \"$nom\""; sleep 0.5; }
echo "— Fenêtre"
ouvrir_fenetre
screencapture -x dist/image-clair.png

echo "— Glisser l'app dans Applications"
bords=$(osascript -e "tell application \"Finder\" to get bounds of container window of disk \"$nom\"" | tr -d ' ')
IFS=, read -r gauche haut _ bas <<< "$bords"
# La barre de titre est au-dessus du contenu, haut de 260 points.
haut=$((bas - 260))
"$travail/glisser" $((gauche + 126)) $((haut + 100)) $((gauche + 394)) $((haut + 100))
patienter "l'app n'est pas dans Applications" codesign --verify --strict "$installee"
open "$installee"
patienter "l'app installée ne démarre pas" tourne "$installee"
sleep 3
screencapture -x dist/image-installee.png
[ "$(defaults read app.dynamicnotifications connexionVue)" = 1 ] || echouer "la fenêtre de connexion ne s'est pas ouverte"
fermer
rm -rf "${installee:?}"

# Plusieurs fois : la réouverture dépend du moment où macOS oublie la copie qui vient de se fermer.
for tour in 1 2 3 4 5; do
  echo "— Ouverte sans la glisser ($tour)"
  if [ -e "$installee" ]; then fermer; rm -rf "${installee:?}"; fi
  open "$volume/$nom.app"
  patienter "l'app de l'image ne démarre pas" tourne "$volume/$nom.app"
  sleep 2
  screencapture -x dist/image-proposition.png
  "$travail/accepter" || echouer "alerte absente ou cachée"
  patienter "l'app n'est pas copiée" codesign --verify --strict "$installee"
  patienter "l'app copiée ne s'ouvre pas" tourne "$installee"
  sleep 2
  tourne "$installee" || echouer "l'app copiée s'est refermée"
  if tourne "$volume/$nom.app"; then echouer "l'app de l'image tourne encore"; fi
done

echo "— Remplace une version ouverte, sans toucher aux réglages"
defaults write app.dynamicnotifications essai -string garde
touch "$installee/Contents/Resources/ancienne"
open -n "$volume/$nom.app"
patienter "l'app de l'image ne démarre pas" tourne "$volume/$nom.app"
sleep 2
screencapture -x dist/image-remplacer.png
"$travail/accepter" || echouer "alerte absente ou cachée"
patienter "l'ancienne version est toujours là" test ! -e "$installee/Contents/Resources/ancienne"
patienter "la nouvelle version ne démarre pas" tourne "$installee"
codesign --verify --strict "$installee"
[ "$(defaults read app.dynamicnotifications essai)" = garde ]
[ -z "$(ls -A /Applications | grep '^\.Dynamic' || true)" ] || echouer "une copie provisoire est restée"
defaults delete app.dynamicnotifications essai
fermer
rm -rf "${installee:?}"

echo "— Fenêtre en sombre"
osascript -e "tell application \"Finder\" to close every window"
sombre() { osascript -e "tell application \"System Events\" to tell appearance preferences to set dark mode to $1"; }
sombre true
[ "$(defaults read -g AppleInterfaceStyle)" = Dark ]
sleep 2
ouvrir_fenetre
screencapture -x dist/image-sombre.png
sombre false
echo "Tout est bon"
