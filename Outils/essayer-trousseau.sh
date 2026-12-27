#!/bin/bash
# Vérifie qu'une nouvelle version signée par le même certificat relit un secret du trousseau sans rien demander.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "${GITHUB_ACTIONS:-}" != true ]; then echo "À lancer sur GitHub seulement." >&2; exit 1; fi
travail=$(mktemp -d)
trap 'security delete-generic-password -s essai.trousseau >/dev/null 2>&1 || true; rm -rf "${travail:?}"' EXIT
swiftc Outils/trousseau.swift -o "$travail/une" & swiftc -D DEUX Outils/trousseau.swift -o "$travail/deux" & wait
for v in une deux; do codesign --force --options runtime --identifier essai.trousseau --sign "$SIGNATURE" "$travail/$v"; done
"$travail/une" ecrire
"$travail/une" lire
security dump-keychain -a 2>/dev/null | grep -A60 'essai.trousseau' | head -70 || true
"$travail/deux" lire || echo "REFUS DE LECTURE"
"$travail/deux" effacer || echo "REFUS D'EFFACEMENT"
"$travail/deux" ecrire || echo "REFUS D'ECRITURE"
"$travail/deux" lire
