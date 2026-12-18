# Update-Ampel von MikOS

Dieser Zweig enthält keine Quellen, nur das Ergebnis der letzten Probe:

- `stand.json` – der Stand, den MikOS Cockpit bei der Update-Suche lädt.
- `gut.json` – die letzte bestandene Probe (zum Vergleich, wenn eine Probe scheitert).

Geschrieben werden beide vom Ablauf „Update-Ampel“ im Hauptzweig (`.github/workflows/ampel.yml`,
`scripts/ampel.py`). Er installiert MikOS mehrmals am Tag mit dem aktuellen Stand von Arch Linux in
eine VM, startet sie und meldet sich über die Tastatur an.

Bitte hier nichts von Hand ändern.
