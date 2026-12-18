#!/usr/bin/env bash
# Prüft scripts/ampel.py mit nachgestellten Ergebnissen – ohne Netz, ohne Token, ohne QEMU.
# Läuft im Ablauf „Update-Ampel“ vor jeder Entscheidung und im Paketbau (Job „Quellen prüfen“).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
ampel() { python3 "$here/ampel.py" "$@"; }
ok() { printf '    bestanden: %s\n' "$*"; }
die() { printf 'FEHLER: %s\n' "$*" >&2; exit 1; }
feld() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2], {"d": d}))' "$1" "$2"; }

# Eine Liste der Paketquellen (pacman -Sl) und eine Paketliste der Probe (pacman -Q), 6000 und 900 Pakete.
python3 - "$t" <<'PY'
import sys
t = sys.argv[1]
with open(f"{t}/liste.txt", "w") as f:
    for i in range(6000):
        f.write(f"extra paket{i} 1.{i}-1\n")
    f.write("core linux 7.3.9.arch1-1\nextra xorg-server 21.1.26-1\nmikos mikos-cockpit 0.39.0.r157-1\nmikos linux 9.9-9\n")
with open(f"{t}/pakete.txt", "w") as f:
    for i in range(900):
        f.write(f"paket{i} 1.{i}-1\n")
    f.write("linux 7.3.9.arch1-1\nxorg-server 21.1.26-1\nmikos-cockpit 0.39.0.r157-1\n")
    f.write("kaputt; rm -rf / 1.0-1\nohne-fassung\npaket-mit-böser-fassung 1.0$(id)\n")
PY
probe() {  # <Ordner> <Ergebnis> <Ende> [mit Paketen]
  install -d "$1"; echo "$2" > "$1/ergebnis.txt"; echo "$3" > "$1/ende.txt"
  if [[ ${4:-} == pakete ]]; then cp "$t/pakete.txt" "$1/pakete.txt"; fi
}

echo "==> Update-Ampel prüfen (nachgestellt)"
[[ $(ampel noetig "$t/fehlt.json" "$t/liste.txt") == "ja: noch kein Stand" ]] || die "Ohne Stand muss eine Probe nötig sein."
ok "ohne Stand ist eine Probe nötig"

probe "$t/p1" bestanden 1000000 pakete
ampel stand --ergebnisse "$t/p1" --liste "$t/liste.txt" --lauf 11 --anlaeufe 1 > "$t/stand.json"
[[ $(feld "$t/stand.json" 'd["ergebnis"]') == bestanden && $(feld "$t/stand.json" 'len(d["pakete"])') == 903 ]] || die "Der bestandene Stand ist nicht wie erwartet."
[[ $(feld "$t/stand.json" '"kaputt;" in d["pakete"] or "ohne-fassung" in d["pakete"] or "paket-mit-böser-fassung" in d["pakete"]') == False ]] || die "Unlesbare Zeilen der Paketliste sind im Stand gelandet."
ok "bestandene Probe: 903 Pakete, unlesbare Zeilen fallen weg"

[[ $(AMPEL_JETZT=1000100 ampel noetig "$t/stand.json" "$t/liste.txt") == nein:* ]] || die "Derselbe Stand darf keine neue Probe verlangen."
AMPEL_JETZT=1020000 ampel bestaetigen "$t/stand.json" > "$t/bestaetigt.json"
[[ $(feld "$t/bestaetigt.json" 'd["bestaetigt"]') == 1020000 && $(feld "$t/bestaetigt.json" 'd["zeit"]') == 1000000 ]] || die "Bestätigen setzt die Zeiten falsch."
ok "derselbe Stand: keine Probe, nur bestätigt"
[[ $(AMPEL_JETZT=$((1000000 + 8 * 86400)) ampel noetig "$t/stand.json" "$t/liste.txt") == "ja: die letzte Probe ist älter als sieben Tage" ]] || die "Nach sieben Tagen muss neu geprüft werden."
[[ $(AMPEL_JETZT=1000100 ampel noetig "$t/stand.json" "$t/liste.txt" --erzwingen) == "ja: von Hand verlangt" ]] || die "--erzwingen wirkt nicht."
ok "nach sieben Tagen und auf Verlangen wird neu geprüft"

# Arch bringt einen neuen X-Server: Die Probe ist nötig – und scheitert, bevor es eine Paketliste gibt.
sed 's/^extra xorg-server .*/extra xorg-server 26.1.0-1/' "$t/liste.txt" > "$t/liste2.txt"
[[ $(AMPEL_JETZT=1000100 ampel noetig "$t/stand.json" "$t/liste2.txt") == "ja: 1 Pakete haben sich geändert: xorg-server" ]] || die "Ein geändertes Paket muss eine Probe verlangen."
probe "$t/p2" gescheitert 1030000
echo "Start in QEMU (UEFI)" > "$t/p2/schritt.txt"
printf 'Die Anmeldung über die Tastatur ist nicht gelungen – nimmt der Anmeldebildschirm Eingaben an? (Bilder 2b bis 2d)\x07\n' > "$t/p2/fehler.txt"
ampel stand --ergebnisse "$t/p2" --liste "$t/liste2.txt" --alt "$t/stand.json" --lauf 12 --anlaeufe 2 > "$t/rot.json"
[[ $(feld "$t/rot.json" 'd["ergebnis"]') == gescheitert && $(feld "$t/rot.json" 'd["anlaeufe"]') == 2 ]] || die "Der gescheiterte Stand ist nicht wie erwartet."
[[ $(feld "$t/rot.json" 'd["fehler"]') == "Die Anmeldung über die Tastatur ist nicht gelungen – nimmt der Anmeldebildschirm Eingaben an?" ]] || die "Die Meldung ist nicht bereinigt: $(feld "$t/rot.json" 'd["fehler"]')"
[[ $(feld "$t/rot.json" '[(g["name"], g["von"], g["nach"]) for g in d["geaendert"]]') == "[('xorg-server', '21.1.26-1', '26.1.0-1')]" && $(feld "$t/rot.json" 'd["geaendertAnzahl"]') == 1 ]] \
  || die "Die Änderung seit der letzten bestandenen Probe fehlt: $(feld "$t/rot.json" 'd["geaendert"]')"
[[ $(feld "$t/rot.json" 'd["gut"]["lauf"]') == 11 && $(feld "$t/rot.json" 'd["pakete"]["xorg-server"]') == 26.1.0-1 ]] || die "Der gescheiterte Stand nennt nicht, was geprüft wurde."
[[ $(ampel kurz "$t/rot.json") == "gescheitert: Start in QEMU (UEFI) – Die Anmeldung über die Tastatur ist nicht gelungen – nimmt der Anmeldebildschirm Eingaben an?" && $(ampel kurz "$t/stand.json") == "bestanden, 903 Pakete" ]] || die "Die Kurzfassung stimmt nicht."
ok "gescheiterte Probe ohne Paketliste: Meldung bereinigt, Änderung seit der letzten bestandenen genannt"
[[ $(AMPEL_JETZT=1030100 ampel noetig "$t/rot.json" "$t/liste2.txt") == "ja: die letzte Probe ist gescheitert" ]] || die "Nach einer gescheiterten Probe muss neu geprüft werden."

# Zweite gescheiterte Probe hintereinander: Die letzte bestandene kommt dann aus gut.json.
probe "$t/p3" gescheitert 1040000 pakete
sed -i 's/^xorg-server .*/xorg-server 26.1.0-2/' "$t/p3/pakete.txt"
ampel stand --ergebnisse "$t/p3" --liste "$t/liste2.txt" --alt "$t/rot.json" --gut "$t/stand.json" --lauf 13 --anlaeufe 2 > "$t/rot2.json"
[[ $(feld "$t/rot2.json" 'd["geaendert"][0]["nach"]') == 26.1.0-2 && $(feld "$t/rot2.json" 'd["gut"]["zeit"]') == 1000000 ]] || die "Die zweite gescheiterte Probe vergleicht nicht mit der letzten bestandenen."
ok "zweite gescheiterte Probe: vergleicht weiter mit der letzten bestandenen"

# Unstimmiges wird abgelehnt
probe "$t/p4" bestanden 1050000
if ampel stand --ergebnisse "$t/p4" --liste "$t/liste.txt" --lauf 14 --anlaeufe 1 > /dev/null 2>&1; then die "„bestanden“ ohne Paketliste wird angenommen."; fi
install -d "$t/p5"
if ampel stand --ergebnisse "$t/p5" --liste "$t/liste.txt" --lauf 15 --anlaeufe 1 > /dev/null 2>&1; then die "Eine Probe ohne Ergebnis wird angenommen."; fi
head -n 100 "$t/liste.txt" > "$t/kurz.txt"
if ampel noetig "$t/stand.json" "$t/kurz.txt" > /dev/null 2>&1; then die "Eine unvollständige Liste der Paketquellen wird angenommen."; fi
echo '{"format":1,"ergebnis":"bestanden"}' > "$t/halb.json"
[[ $(ampel noetig "$t/halb.json" "$t/liste.txt") == "ja: noch kein Stand" ]] || die "Ein unvollständiger Stand muss wie kein Stand gelten."
ok "abgelehnt: bestanden ohne Paketliste, Probe ohne Ergebnis, unvollständige Liste; unvollständiger Stand zählt nicht"
echo "==> Update-Ampel: in Ordnung"
