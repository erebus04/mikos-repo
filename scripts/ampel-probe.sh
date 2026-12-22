#!/usr/bin/env bash
# Update-Ampel: eine Probe (installieren, starten, anmelden) und ihr Ergebnis nach /ergebnis. Aufruf in ampel.yml,
# in beiden Anläufen gleich. Eine gescheiterte Probe lässt den Job nicht scheitern: Das Ergebnis ist eine Auskunft,
# und der Lauf wird erst am Ende rot, wenn auch der zweite Anlauf scheitert.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
mkdir -p /ergebnis
export MIKOS_PAKETLISTE=/ergebnis/pakete.txt MIKOS_SCHRITTDATEI=/ergebnis/schritt.txt MIKOS_FEHLERDATEI=/ergebnis/fehler.txt
rc=0; bash scripts/test-installation.sh || rc=$?
date +%s > /ergebnis/ende.txt
if [[ $rc == 0 ]]; then e=bestanden; else e=gescheitert; fi
echo "$e" > /ergebnis/ergebnis.txt
[[ -z ${GITHUB_OUTPUT:-} ]] || echo "ergebnis=$e" >> "$GITHUB_OUTPUT"
echo "==> Probe: $e"
