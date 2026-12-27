#!/bin/bash
# Lance l'app de mesure sur une fausse base de Messages, y écrit un SMS, et vérifie que le code est trouvé et mesuré.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "${GITHUB_ACTIONS:-}" != true ]; then echo "À lancer sur GitHub seulement." >&2; exit 1; fi
app="dist/Codes (prototype).app"
travail=$(mktemp -d)
base="$travail/chat.db"
mesures="$travail/mesures.csv"
trap 'pkill -x Prototype || true; exec 3>&- || true; rm -rf "${travail:?}"' EXIT

# Une connexion reste ouverte, comme celle de Messages : sinon SQLite supprime « chat.db-wal ».
mkfifo "$travail/sql"
sqlite3 "$base" < "$travail/sql" >/dev/null &
exec 3> "$travail/sql"
cat >&3 <<'FIN'
PRAGMA journal_mode = WAL;
CREATE TABLE handle (ROWID INTEGER PRIMARY KEY, id TEXT);
CREATE TABLE message (ROWID INTEGER PRIMARY KEY AUTOINCREMENT, guid TEXT, text TEXT, attributedBody BLOB, handle_id INTEGER, date INTEGER, is_from_me INTEGER);
INSERT INTO handle VALUES (1, 'Exemple');
INSERT INTO message (guid, text, handle_id, date, is_from_me) VALUES ('avant', 'Votre code est 111111', 1, 0, 0);
FIN
sleep 1
open "$app" --args --base "$base" --mesures "$mesures"
sleep 4
pgrep -x Prototype >/dev/null
[ "$(wc -l < "$mesures")" -eq 1 ]

# Trois fois : macOS peut signaler l'écriture avant qu'elle soit terminée, et l'app ne doit pas compter sur la vérification de secours.
for numero in 1 2 3; do
  echo "INSERT INTO message (guid, text, handle_id, date, is_from_me) VALUES ('sms$numero', 'Votre code est 48291$numero', 1, CAST((julianday('now') - 2451910.5) * 86400000000000.0 AS INTEGER), 0);" >&3
  sleep 1.3
done
cat "$mesures"
[ "$(grep -c ';messages;signal;' "$mesures")" -eq 3 ]
[ "$(wc -l < "$mesures")" -eq 4 ]
if grep -q '48291' "$mesures"; then echo "Le code a été écrit dans les mesures." >&2; exit 1; fi

osascript -e 'tell application "System Events" to tell process "Prototype" to click menu bar item 1 of menu bar 2' &
sleep 2
screencapture -x dist/prototype-menu.png || echo "Capture refusée"
osascript -e 'tell application "System Events" to key code 53' || true
pgrep -x Prototype >/dev/null
echo "Code reçu, mesuré, et absent du fichier"
