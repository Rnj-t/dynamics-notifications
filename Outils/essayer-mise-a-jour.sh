#!/bin/bash
# Essaie la mise à jour de l'app par elle-même, sur GitHub seulement : le script écrit dans /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "${GITHUB_ACTIONS:-}" != true ]; then echo "À lancer sur GitHub seulement." >&2; exit 1; fi
nom="Dynamic Notifications"
app="/Applications/$nom.app"
notes="$HOME/Library/Application Support/$nom-mises-a-jour"
journal="$HOME/Library/Logs/$nom.log"
essai=$(mktemp -d)
base="$essai/chat.db"
[ ! -e "$app" ]
trap '[ $? = 0 ] || { screencapture -x dist/echec-mise-a-jour.png; tail -30 "$journal"; ls -la "$notes"; } || true; pkill -x DynamicNotifications || true; rm -rf "${essai:?}"' EXIT
exigence() { codesign -d -r- "$app" 2>/dev/null; }
numero() { plutil -extract CFBundleVersion raw "$app/Contents/Info.plist" 2>/dev/null; }
processus() { pgrep -f "^$app/Contents/MacOS/DynamicNotifications"; }
attendre() { # secondes, message, commande
  local fin=$((SECONDS + $1)) message=$2; shift 2
  until "$@" >/dev/null 2>&1; do if [ $SECONDS -ge $fin ]; then echo "Échec : $message" >&2; return 1; fi; sleep 0.3; done
}
est() { [ "$(numero)" = "$1" ]; }
arrete() { ! processus; }
fermer() { kill -TERM "$(processus)"; attendre 10 "l'app ne se ferme pas" arrete; }
# Copie l'app compilée sous un autre numéro. « casse » : elle s'arrête dès le lancement. « autre » : elle n'a pas notre certificat.
preparer() {
  local copie="$essai/$1/$nom.app"
  mkdir "$essai/$1"
  ditto "dist/$nom.app" "$copie"
  plutil -replace CFBundleVersion -string "$1" "$copie/Contents/Info.plist"
  if [ "${2:-}" = casse ]; then cp /usr/bin/false "$copie/Contents/MacOS/DynamicNotifications"; fi
  codesign --force --options runtime --sign "$([ "${2:-}" = autre ] && echo - || echo "$SIGNATURE")" "$copie"
  ditto -c -k --keepParent "$copie" "$essai/$1.zip"
  annoncer "$1" "$(shasum -a 256 "$essai/$1.zip" | cut -d' ' -f1)" > "$essai/$1.json"
}
# La même réponse que GitHub, mais le fichier est sur cette machine.
annoncer() {
  printf '{"tag_name":"v1.0-%s","body":"- Essai.","assets":[{"name":"Dynamic-Notifications.zip","size":%s,"browser_download_url":"file://%s","digest":"sha256:%s"}]}' \
    "$1" "$(stat -f %z "$essai/$1.zip")" "$essai/$1.zip" "$2"
}
# Dans le journal, macOS écrit parfois les accents en deux signes : chercher un texte sans accent quand il vient du script.
remplacer() {
  local pid
  pid=$(processus)
  kill -TERM "$pid"
  Ressources/remplacer.sh "$pid" "$app" "$essai/$1/$nom.app" "$notes" "$1"
}

preparer 1001; preparer 1002; preparer 1003 casse; preparer 1004; preparer 1005 autre; preparer 1006
swiftc -O Outils/survoler.swift -o "$essai/survoler" & swiftc Outils/cliquer.swift -o "$essai/cliquer" & wait
defaults write app.dynamicnotifications connexionVue -bool true
defaults write app.dynamicnotifications essai -string garde
ditto "$essai/1001/$nom.app" "$app"
avant=$(exigence)
grep -q certificate <<< "$avant"

# Un accès inventé, rangé par la version 1001 elle-même.
secret() { printf %s "$1" | base64; }
comptes() { security dump-keychain 2>/dev/null | grep -oE '"acct"<blob>="(gmail|cle)-[0-9a-f]+"' | cut -d'"' -f4 | sort || true; }
ancien=$(comptes)
[ -z "$ancien" ]
printf '{"gmail":"%s","cle":"%s"}' "$(secret '{"clientID":"essai.apps.googleusercontent.com","clientSecret":"essai","email":"essai@exemple.fr","refreshToken":"essai"}')" "$(secret '{}')" \
  | "$app/Contents/MacOS/DynamicNotifications" --recevoir-acces
ancien=$(comptes)
[ "$(wc -l <<< "$ancien")" -eq 2 ]
# L'accès a changé de version : les deux secrets sont là, sous une autre empreinte, et la copie d'avant est effacée.
transmis() { local n; n=$(comptes); [ "$(wc -l <<< "$n")" -eq 2 ] && [ -z "$(comm -12 <(echo "$n") <(echo "$ancien"))" ]; }

echo "— Un code affiché retient la mise à jour"
sqlite3 "$base" "CREATE TABLE handle (ROWID INTEGER PRIMARY KEY, id TEXT); CREATE TABLE message (ROWID INTEGER PRIMARY KEY AUTOINCREMENT, guid TEXT, text TEXT, attributedBody BLOB, handle_id INTEGER, date INTEGER, is_from_me INTEGER); INSERT INTO handle VALUES (1, 'Exemple');"
"$essai/survoler" 20 500
open "$app" --args --maj "$essai/1002.json" --base "$base"
sleep 5
sqlite3 "$base" "INSERT INTO message (guid, text, handle_id, date, is_from_me) VALUES ('a', 'Votre code est 482911. Il expire dans 1 minute.', 1, CAST((julianday('now') - 2451910.5) * 86400000000000.0 AS INTEGER), 0);"
attendre 60 "la mise à jour n'est pas prête" grep -q 'mise à jour prête : 1.0 (1002)' "$journal"
sleep 25
screencapture -x dist/mise-a-jour-retenue.png
est 1001 && processus >/dev/null

echo "— Une fois le code expiré, l'app se met à jour seule"
attendre 150 "l'app ne s'est pas mise à jour" est 1002
attendre 20 "la nouvelle version ne démarre pas" processus
attendre 20 "le remplacement n'est pas terminé" grep -q 'version 1002 install' "$journal"
# Même identité : macOS garde les autorisations, et la prochaine mise à jour sera acceptée.
[ "$(exigence)" = "$avant" ]
codesign --verify --strict -R="${avant#*=> }" "$app"
[ "$(defaults read app.dynamicnotifications essai)" = garde ]
[ ! -e "$notes/refusee" ]
[ ! -e "$notes/precedente" ]
[ ! -e "$notes/installation.json" ]
if grep -q 482911 "$journal"; then echo "Le journal contient un code" >&2; exit 1; fi

echo "— L'accès à Gmail passe à la nouvelle version, sans mot de passe"
attendre 60 "l'accès n'a pas été transmis" transmis
if grep -q "pas été transmis" "$journal"; then exit 1; fi
screencapture -x dist/mise-a-jour-seule.png
ancien=$(comptes)

echo "— Une autre signature et un fichier abîmé sont refusés"
fermer
open "$app" --args --maj "$essai/1005.json"
attendre 60 "l'autre signature n'est pas refusée" grep -q 'pas la même signature' "$journal"
est 1002
fermer
annoncer 1006 "$(printf '0%.0s' $(seq 64))" > "$essai/abime.json"
open "$app" --args --maj "$essai/abime.json"
attendre 60 "le fichier abîmé n'est pas refusé" grep -q 'fichier téléchargé est abîmé' "$journal"
est 1002

echo "— Une version qui ne démarre pas : l'ancienne revient"
if remplacer 1003; then echo "La version cassée aurait dû être refusée." >&2; exit 1; fi
attendre 20 "l'ancienne version ne revient pas" processus
est 1002
[ "$(cat "$notes/refusee")" = 1003 ]
sleep 1

echo "— Disque plein : rien ne change"
mkdir "$essai/faux"
printf '#!/bin/bash\nmkdir -p "$2"\nexit 1\n' > "$essai/faux/ditto"
chmod +x "$essai/faux/ditto"
if PATH="$essai/faux:$PATH" remplacer 1004; then echo "La copie incomplète aurait dû être refusée." >&2; exit 1; fi
attendre 20 "l'app ne revient pas" processus
est 1002
codesign --verify --strict "$app"
[ ! -e "/Applications/.$nom-nouvelle" ]

echo "— À la demande, avec la fenêtre"
fermer
rm "$notes/refusee"
defaults write app.dynamicnotifications majAuto -bool false
open "$app" --args --maj "$essai/1006.json" --base "$base"
sleep 2
open "$app" # Rouvrir l'app montre les réglages.
"$essai/cliquer" "$(processus)" 'Rechercher une mise à jour…'
attendre 30 "la mise à jour n'est pas prête" grep -q 'mise à jour prête : 1.0 (1006)' "$journal"
sleep 1
screencapture -x dist/mise-a-jour-prete.png
# Sans mise à jour automatique, rien ne s'installe seul.
est 1002
"$essai/cliquer" "$(processus)" 'Redémarrer l’app'
attendre 30 "l'app ne s'est pas mise à jour" est 1006
attendre 20 "la nouvelle version ne démarre pas" processus
attendre 20 "le remplacement n'est pas terminé" grep -q 'version 1006 install' "$journal"
screencapture -x dist/mise-a-jour-installee.png
"$essai/cliquer" "$(processus)" 'Terminé'
# La version 1002 a pu relire ce qu'elle avait reçu, puis le transmettre à son tour.
attendre 60 "l'accès n'a pas été transmis" transmis

fermer
for compte in $(comptes); do security delete-generic-password -s app.dynamicnotifications.gmail -a "$compte" >/dev/null; done
rm -rf "${app:?}" "${notes:?}" "$journal"
defaults delete app.dynamicnotifications
echo "Tout est bon"
