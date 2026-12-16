#!/usr/bin/env bash
# Probe (Zweig probe-arch): Was gibt das aktuelle qmllint von Arch als JSON aus – für eine gültige Datei, eine mit
# Fehler in der Schreibweise und eine Seite von MikOS Cockpit? Grundlage für .github/pruefung/qml-pruefen.py.
set -uo pipefail
pacman -Syu --noconfirm --needed qt6-base qt6-declarative git python > /dev/null 2>&1
Q=/usr/lib/qt6/bin/qmllint; $Q --version
mkdir -p /tmp/q && cd /tmp/q
printf 'import QtQuick\n\nItem {\n    width: 10\n\n    Rectangle {\n        color: "red"\n    }\n}\n' > Gut.qml
printf 'import QtQuick\n\nItem {\n    width: 10\n\n    Rectangle {\n        color: "red"\n\n}\n' > Fehlerhaft.qml
printf 'import QtQuick\nimport org.kde.kirigami as Kirigami\n\nItem {\n    width: nichtda.breite\n    Kirigami.Icon { source: "x" }\n}\n' > Fremd.qml
for f in Gut Fehlerhaft Fremd; do
  echo "### $f"; $Q --json /tmp/q/$f.json $f.qml > /tmp/q/$f.txt 2>&1; echo "Rückgabe $?"; echo "--- Text:"; head -n 12 /tmp/q/$f.txt; echo "--- JSON:"; head -c 2500 /tmp/q/$f.json; echo
done
echo "### Rückgabe ohne --json"; for f in Gut Fehlerhaft Fremd; do $Q $f.qml > /dev/null 2>&1; echo "$f: $?"; done
git clone -q https://github.com/erebus04/mikos /tmp/mikos
cd /tmp/mikos/apps/mikos-cockpit/app/qml
$Q --json /tmp/q/seite.json StartPage.qml > /dev/null 2>&1; echo "StartPage Rückgabe $?"
python3 - <<'P'
import json,collections
d=json.load(open('/tmp/q/seite.json'))
print({k:(v if not isinstance(v,list) else len(v)) for k,v in d.items()})
f=d['files'][0]; print({k:(v if not isinstance(v,list) else len(v)) for k,v in f.items()})
c=collections.Counter((w.get('type'),w.get('id')) for w in f['warnings']); print(c.most_common(20))
P
echo "(Ende)"
