#!/usr/bin/env bash
# Prüft die Freigabe in scripts/build-iso.sh (Umsetzungsauftrag P1-002) mit einem nachgestellten „gh“, einem
# winzigen Stellvertreter für das ISO und einer nachgestellten Prüfung – ohne Netz, ohne Token, ohne QEMU.
# Läuft im Job „Quellen prüfen“ von build.yml und zu Beginn des Ablaufs „ISO bauen“.
#
# Geprüft wird, dass „build-iso.sh veroeffentlichen“
#   - ein ISO mit bestandener Prüfung hochlädt und die Prüfung in der Beschreibung nennt,
#   - nichts hochlädt, wenn die Prüfung gescheitert ist, unvollständig war, fehlt, ein anderes ISO betraf oder
#     der Lauf eine Gegenprobe war,
#   - mit MIKOS_TROTZDEM=true auch ein nicht bestandenes ISO hochlädt und das deutlich vermerkt – eine Gegenprobe
#     aber auch dann nicht;
# und dass „build-iso.sh pruefen“ das Ergebnis von iso-probe.sh richtig weitergibt (0, 1, 2) und einen
# gescheiterten Anlauf genau einmal wiederholt.
set -euo pipefail
ROOT="$(cd "$(dirname "$(realpath "$0")")/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fehler=0
ok()   { echo "    in Ordnung: $*"; }
bad()  { echo "    FEHLER: $*" >&2; fehler=$((fehler + 1)); }

mkdir -p "$T/bin" "$T/ws" "$T/hoch"
cat > "$T/bin/gh" <<'GH'
#!/usr/bin/env bash
echo "$*" >> "$GH_PROTOKOLL"
case "$1 $2" in
  "release view")   [[ " $* " == *" --json assets "* ]] && echo "mikos-alt-x86_64.iso"; exit 0 ;;
  "release upload") for a in "$@"; do [[ -f $a ]] && cp "$a" "$GH_HOCH/"; done; exit 0 ;;
  "release delete-asset") exit 0 ;;
  "release edit")   while (( $# )); do [[ $1 == --notes-file ]] && cp "$2" "$GH_HOCH/beschreibung.md"; shift; done; exit 0 ;;
  *) echo "unerwarteter Aufruf: gh $*" >&2; exit 9 ;;
esac
GH
chmod +x "$T/bin/gh"
export PATH="$T/bin:$PATH" GH_PROTOKOLL="$T/gh.log" GH_HOCH="$T/hoch"
export GITHUB_REPOSITORY=beispiel/repo GH_TOKEN=keins GITHUB_WORKSPACE="$T/ws" GITHUB_SHA=0 GITHUB_RUN_ID=1

# Stellvertreter: ein Quell-Klon mit dem Ordner iso/ und ein „ISO“ darin
src="$T/ws/MikOS"; out="$src/iso/out"; iso=mikos-2026.12.16-x86_64.iso
mkdir -p "$out"
git -C "$src" init -q
echo "Profil" > "$src/iso/README.md"
git -C "$src" add iso/README.md
git -C "$src" -c user.name=Test -c user.email=test@example.org commit -q -m "Stand"
commit=$(git -C "$src" rev-parse HEAD)
head -c 4096 /dev/urandom > "$out/$iso"
sum=$(sha256sum "$out/$iso" | cut -d' ' -f1)
{
  printf 'src=%q\n' "$src"; printf 'out=%q\n' "$out"; printf 'iso=%q\n' "$iso"
  printf 'size=%q\n' 4096; printf 'sum=%q\n' "$sum"; printf 'ISO_COMMIT=%q\n' "$commit"
} > "$T/ws/iso-stand.env"

status() {  # <status> [anlaeufe] [gegenprobe] [sum]; „keins“ = keine Datei
  rm -rf "$T/ws/iso-probe"
  [[ $1 == keins ]] && return 0
  mkdir -p "$T/ws/iso-probe"
  printf 'status=%s\nanlaeufe=%s\npruefungen=21\ngegenprobe=%s\nsum=%s\n' "$1" "${2:-1}" "${3:-}" "${4:-$sum}" > "$T/ws/iso-probe/status.txt"
}
freigabe() {  # [Umgebung …]: ruft veroeffentlichen; Ausgabe in aus.txt
  : > "$GH_PROTOKOLL"; rm -f "${GH_HOCH:?}"/*
  env "$@" bash "$ROOT/scripts/build-iso.sh" veroeffentlichen > "$T/aus.txt" 2>&1
}
hochgeladen() { grep -c '^release upload' "$GH_PROTOKOLL" || true; }
abgelehnt() {  # <Beschreibung> <erwarteter Text> [Umgebung …]
  local was=$1 text=$2; shift 2
  if freigabe "$@"; then bad "$was: veröffentlicht statt abgelehnt"
  elif [[ $(hochgeladen) != 0 ]]; then bad "$was: abgelehnt, aber vorher schon hochgeladen"
  elif ! grep -q "$text" "$T/aus.txt"; then bad "$was: abgelehnt, aber mit anderer Meldung: $(tail -n 1 "$T/aus.txt")"
  else ok "$was → nicht veröffentlicht"; fi
}

echo "==> build-iso.sh veroeffentlichen: nur ein geprüftes ISO"
status bestanden
if freigabe MIKOS_TROTZDEM=false && [[ -f $GH_HOCH/$iso && -f $GH_HOCH/$iso.sha256 && -f $GH_HOCH/iso-state.txt ]]; then
  ok "bestandene Prüfung → ISO, Prüfsumme und Stand hochgeladen"
else
  bad "bestandene Prüfung abgelehnt: $(tail -n 2 "$T/aus.txt" | tr '\n' ' ')"
fi
grep -q '| Prüfung | bestanden: 21 Prüfungen' "$GH_HOCH/beschreibung.md" 2> /dev/null && ! grep -q 'trotzdem' "$GH_HOCH/beschreibung.md" \
  && ok "Beschreibung nennt die bestandene Prüfung" || bad "Beschreibung nennt die bestandene Prüfung nicht"
grep -qxF "quell-commit $commit" "$GH_HOCH/iso-state.txt" 2> /dev/null && ok "iso-state.txt nennt den gebauten Commit" || bad "iso-state.txt nennt den gebauten Commit nicht"
status bestanden 2
freigabe && grep -q 'im zweiten Anlauf' "$GH_HOCH/beschreibung.md" && ok "zweiter Anlauf steht in der Beschreibung" || bad "zweiter Anlauf steht nicht in der Beschreibung"

status gescheitert 2;                 abgelehnt "gescheiterte Prüfung" "Die Prüfung ist gescheitert"
status ungeprueft;                    abgelehnt "nicht vollständig geprüft" "nicht vollständig geprüft"
status keins;                         abgelehnt "kein Ergebnis einer Prüfung" "kein Ergebnis einer Prüfung"
status bestanden 1 "" "${sum//[0-9]/a}"; abgelehnt "anderes ISO geprüft als gebaut" "anderes ISO"
status bestanden 1 beschaedigt;       abgelehnt "Gegenprobe (im Ergebnis vermerkt)" "Gegenprobe"
status bestanden;                     abgelehnt "Gegenprobe (in der Umgebung)" "Gegenprobe" MIKOS_PROBE_FALL=kein-uefi
status gescheitert 2 kein-uefi;       abgelehnt "Gegenprobe, trotz „trotzdem“" "Gegenprobe" MIKOS_TROTZDEM=true
status bestanden;                     abgelehnt "Start-Probe davor gescheitert" "Start-Probe vor dem Bau" MIKOS_START_PROBE=failure
status bestanden;                     abgelehnt "Start-Probe davor übersprungen" "Start-Probe vor dem Bau" MIKOS_START_PROBE=skipped
status bestanden
freigabe MIKOS_START_PROBE=success && grep -q 'auch mit verschlüsselter Platte' "$GH_HOCH/beschreibung.md" && ok "Start-Probe davor bestanden → veröffentlicht und vermerkt" || bad "Start-Probe davor bestanden: nicht veröffentlicht oder nicht vermerkt"
status bestanden
echo "verändert" >> "$out/$iso";      abgelehnt "ISO nach dem Bau verändert" "seit dem Bau verändert"
head -c 4096 "$out/$iso" > "$T/zurueck" && mv "$T/zurueck" "$out/$iso"

echo "==> build-iso.sh veroeffentlichen: Schalter „trotzdem veröffentlichen“"
status bestanden
if freigabe MIKOS_TROTZDEM=true MIKOS_START_PROBE=failure && [[ -f $GH_HOCH/$iso ]] && grep -q 'Start-Probe vor dem Bau' "$GH_HOCH/beschreibung.md"; then
  ok "Start-Probe gescheitert + trotzdem → veröffentlicht, mit Vermerk"
else
  bad "Start-Probe gescheitert + trotzdem: nicht veröffentlicht oder ohne Vermerk"
fi
for s in gescheitert ungeprueft keins; do
  status "$s" 2
  if freigabe MIKOS_TROTZDEM=true && [[ -f $GH_HOCH/$iso ]] \
     && grep -q 'nicht bestanden – trotzdem veröffentlicht' "$GH_HOCH/beschreibung.md" && grep -q '^> \*\*Achtung:\*\*' "$GH_HOCH/beschreibung.md"; then
    ok "$s + trotzdem → veröffentlicht, in der Beschreibung deutlich vermerkt"
  else
    bad "$s + trotzdem: nicht veröffentlicht oder ohne Vermerk: $(tail -n 2 "$T/aus.txt" | tr '\n' ' ')"
  fi
done

echo "==> build-iso.sh pruefen: Ergebnis und Wiederholung"
# nachgestellte Prüfung: gibt der Reihe nach die Rückgaben aus PROBE_FOLGE zurück und zählt die Aufrufe
mkdir -p "$T/skripte/scripts"
cp "$ROOT/scripts/build-iso.sh" "$T/skripte/scripts/"; cp "$ROOT/iso.conf" "$T/skripte/"
cat > "$T/skripte/scripts/iso-probe.sh" <<'PROBE'
#!/usr/bin/env bash
n=$(cat "$PROBE_ZAEHLER" 2> /dev/null || echo 0); n=$((n + 1)); echo "$n" > "$PROBE_ZAEHLER"
mkdir -p "$2"; printf 'bestanden      eins\nbestanden      zwei\n' > "$2/ergebnis.txt"
exit "$(cut -d' ' -f"$n" <<< "$PROBE_FOLGE")"
PROBE
pruefen() {  # <Folge der Rückgaben>: setzt rc, aufrufe, st
  rm -f "$T/zaehler"; rc=0
  PROBE_FOLGE="$1" PROBE_ZAEHLER="$T/zaehler" bash "$T/skripte/scripts/build-iso.sh" pruefen > "$T/aus.txt" 2>&1 || rc=$?
  aufrufe=$(cat "$T/zaehler"); st=$(sed -n 's/^status=//p' "$T/ws/iso-probe/status.txt")
}
erwarte() {  # <Beschreibung> <Folge> <rc> <Aufrufe> <Status>
  pruefen "$2"
  if [[ $rc == "$3" && $aufrufe == "$4" && $st == "$5" ]] && grep -qx "sum=$sum" "$T/ws/iso-probe/status.txt"; then ok "$1 → Rückgabe $rc, $aufrufe Anlauf/Anläufe, Status $st"
  else bad "$1: Rückgabe $rc (erwartet $3), Anläufe $aufrufe (erwartet $4), Status $st (erwartet $5)"; fi
}
erwarte "bestanden"                        "0"   0 1 bestanden
erwarte "gescheitert, dann bestanden"      "1 0" 0 2 bestanden
erwarte "zweimal gescheitert"              "1 1" 1 2 gescheitert
erwarte "Testumgebung fehlt"               "2"   2 1 ungeprueft
erwarte "gescheitert, dann unvollständig"  "1 2" 2 2 ungeprueft
erwarte "Prüfung bricht ab (Rückgabe 137)" "137" 1 1 gescheitert
grep -qx 'pruefungen=2' "$T/ws/iso-probe/status.txt" && ok "Zahl der bestandenen Prüfungen vermerkt" || bad "Zahl der bestandenen Prüfungen fehlt"

if grep -q "unerwarteter Aufruf" "$T/aus.txt" "$GH_PROTOKOLL" 2> /dev/null; then bad "unerwarteter Aufruf von gh"; fi
if (( fehler )); then echo "==> $fehler Fehler"; exit 1; fi
echo "==> alle Fälle bestanden"
