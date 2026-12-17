#!/usr/bin/env bash
# Prüft scripts/vorstufe.sh und die Sperre in scripts/promote.sh mit nachgestellten Ablagen und einem
# nachgestellten „gh“ – ohne Netz und ohne Token. Läuft im Job „Quellen prüfen“ von build.yml vor jedem Bau.
#
# Geprüft wird, dass vorstufe.sh
#   - eine stimmige Ablage annimmt und in der richtigen Reihenfolge hochlädt (Pakete, Datenbank, Altes weg, Stand),
#   - und jede unstimmige ablehnt, ohne etwas hochzuladen: falsche Prüfsumme, fremde Datei, Unterordner,
#     Verknüpfung, soll.txt ungleich Datenbank, Paket fehlt in Ablage und Vorstufe, anderer Inhalt in der Vorstufe;
# dass promote.sh eine veröffentlichte Datei gleichen Namens mit anderem Inhalt nur beim erzwungenen Bau ersetzt,
# und dass promote.sh abgelöste Pakete erst nach der Frist entfernt (aufgehoben.txt).
set -euo pipefail
ROOT="$(cd "$(dirname "$(realpath "$0")")/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fehler=0
ok()   { echo "    in Ordnung: $*"; }
bad()  { echo "    FEHLER: $*" >&2; fehler=$((fehler + 1)); }

# --- nachgestelltes gh: merkt sich die Aufrufe, antwortet aus Dateien ---------------------------------------
mkdir -p "$T/bin"
cat > "$T/bin/gh" <<'GH'
#!/usr/bin/env bash
echo "$*" >> "$GH_PROTOKOLL"
case "$1 $2" in
  "release view")   [[ " $* " == *" --json body "* ]] && { echo "Beschreibung"; exit 0; }; exit 0 ;;
  "api "*)          tag=${2##*/}; cat "$GH_ASSETS/$tag.txt" 2> /dev/null || exit 1 ;;
  "release upload" | "release delete-asset" | "release edit")
    # die hochgeladene aufgehoben.txt festhalten, damit der Test ihren Inhalt ansehen kann
    for a in "$@"; do [[ $a == */aufgehoben.txt && -n ${GH_MERKEN:-} ]] && cp "$a" "$GH_MERKEN"; done
    exit 0 ;;
  "release download") # promote.sh: alle Dateien der Vorstufe in --dir; mit --pattern nur die eine aus der Paketquelle
    dir=""; muster=""; while (( $# )); do [[ $1 == --dir ]] && dir=$2; [[ $1 == --pattern ]] && muster=$2; shift; done
    if [[ -n $muster ]]; then cp "$GH_QUELLE/$muster" "$dir"/; else cp "$GH_VORSTUFE"/* "$dir"/; fi ;;
  *) echo "unerwarteter Aufruf: gh $*" >&2; exit 9 ;;
esac
GH
chmod +x "$T/bin/gh"
export PATH="$T/bin:$PATH" GH_PROTOKOLL="$T/gh.log" GH_ASSETS="$T/assets" GH_VORSTUFE="$T/vorstufe-dateien" GH_QUELLE="$T/quelle-dateien"
# Die geprüften Skripte laufen im Ablauf im schlanken Abbild archlinux:base – dort gibt es zum Beispiel weder cmp
# noch diff (am 16.12.2026 scheiterte daran der erste Lauf). Programme, die dort fehlen, sind hier deshalb durch
# Attrappen ersetzt, die wie „nicht installiert“ enden; ruft ein Skript eines davon, fällt das unten auf.
for c in cmp diff diff3 sdiff file which jq python python3 less patch make gcc cc unzip zip wget rsync xxd bc; do
  printf '#!/bin/sh\necho "%s: command not found (fehlt im Abbild archlinux:base)" >&2\nexit 127\n' "$c" > "$T/bin/$c"
  chmod +x "$T/bin/$c"
done
export GITHUB_REPOSITORY=beispiel/repo GH_TOKEN=keins
mkdir -p "$GH_ASSETS"

# --- eine Ablage bauen: <Ordner> <Paket=Inhalt>… ; die Datenbank nennt alle genannten Pakete ---------------
ablage() {
  local dir=$1; shift
  rm -rf "$dir" "$T/dbtmp"; mkdir -p "$dir" "$T/dbtmp"
  : > "$dir/soll.txt"
  local paar name inhalt
  for paar in "$@"; do
    name=${paar%%=*}; inhalt=${paar#*=}
    printf '%s' "$inhalt" > "$T/dbtmp/$name"
    mkdir -p "$T/dbtmp/db/${name%.pkg.tar.zst}"
    printf '%%FILENAME%%\n%s\n\n%%NAME%%\n%s\n\n%%SHA256SUM%%\n%s\n\n' "$name" "${name%%-[0-9]*}" "$(sha256sum "$T/dbtmp/$name" | cut -d' ' -f1)" \
      > "$T/dbtmp/db/${name%.pkg.tar.zst}/desc"
    echo "$name" >> "$dir/soll.txt"
  done
  ( cd "$T/dbtmp/db" && bsdtar -cf "$dir/mikos.db" -- */ )
  cp "$dir/mikos.db" "$dir/mikos.files"
  echo "quelle x y z" > "$dir/state.txt"; echo "Notizen" > "$dir/notes.md"
}
lege() { cp "$T/dbtmp/$2" "$1/$2"; }   # ein Paket der eben gebauten Ablage wirklich hineinlegen
vorstufe() { : > "$GH_PROTOKOLL"; MIKOS_TAG=x86_64-vorstufe MIKOS_ABLAGE="$1" bash "$ROOT/scripts/vorstufe.sh" > "$T/aus.txt" 2>&1; local rc=$?; cat "$T/aus.txt" >> "$T/aus-alle.txt"; return $rc; }
hochgeladen() { grep -c '^release upload' "$GH_PROTOKOLL" || true; }
abgelehnt() {  # <Beschreibung> <erwarteter Text>
  if vorstufe "$T/a"; then bad "$1: angenommen statt abgelehnt"
  elif [[ $(hochgeladen) != 0 ]]; then bad "$1: abgelehnt, aber vorher schon hochgeladen"
  elif ! grep -q "$2" "$T/aus.txt"; then bad "$1: abgelehnt, aber mit anderer Meldung: $(tail -n 1 "$T/aus.txt")"
  else ok "$1 → abgelehnt"; fi
}
sha() { sha256sum "$T/dbtmp/$1" | cut -d' ' -f1; }

echo "==> vorstufe.sh"
A1=neu-1.0-1-any.pkg.tar.zst; A2=alt-2.0-1-any.pkg.tar.zst; A3=weg-0.9-1-any.pkg.tar.zst
# stimmig: A1 neu in der Ablage, A2 liegt schon in der Vorstufe, A3 liegt dort und gehört nicht mehr dazu
ablage "$T/a" "$A1=eins" "$A2=zwei"; lege "$T/a" "$A1"
printf '%s sha256:%s\n%s sha256:%s\nstate.txt -\ngescheitert.txt -\n' "$A2" "$(sha "$A2")" "$A3" "0000" > "$GH_ASSETS/x86_64-vorstufe.txt"
if vorstufe "$T/a"; then
  soll=$'release upload x86_64-vorstufe -R beispiel/repo --clobber '"$A1"$'\nrelease upload x86_64-vorstufe -R beispiel/repo --clobber '"$T/a/mikos.db $T/a/mikos.files"$'\nrelease delete-asset x86_64-vorstufe '"$A3"$' -R beispiel/repo --yes\nrelease upload x86_64-vorstufe -R beispiel/repo --clobber '"$T/a/state.txt"
  ist=$(grep -E '^release (upload|delete-asset)' "$GH_PROTOKOLL")
  [[ $ist == "$soll" ]] && ok "stimmige Ablage: Pakete, Datenbank, Altes entfernt, Stand – in dieser Reihenfolge" || { bad "stimmige Ablage: unerwartete Aufrufe"; echo "$ist"; }
  grep -q 'gescheitert.txt' <<< "$ist" && bad "gescheitert.txt angefasst" || true
else bad "stimmige Ablage abgelehnt: $(tail -n 1 "$T/aus.txt")"; fi

ablage "$T/a" "$A1=eins" "$A2=zwei"; printf 'anders' > "$T/a/$A1"
abgelehnt "falsche Prüfsumme" "hat nicht die Prüfsumme"
ablage "$T/a" "$A1=eins" "$A2=zwei"; lege "$T/a" "$A1"; echo x > "$T/a/skript.sh"
abgelehnt "fremde Datei" "Unerwartete Datei"
ablage "$T/a" "$A1=eins" "$A2=zwei"; lege "$T/a" "$A1"; mkdir "$T/a/unter"; echo x > "$T/a/unter/x.pkg.tar.zst"
abgelehnt "Unterordner" "keine gewöhnliche Datei"
ablage "$T/a" "$A1=eins" "$A2=zwei"; ln -s /etc/passwd "$T/a/$A1"
abgelehnt "Verknüpfung statt Datei" "keine gewöhnliche Datei"
ablage "$T/a" "$A1=eins" "$A2=zwei"; lege "$T/a" "$A1"; echo "noch-eins-1-1-any.pkg.tar.zst" >> "$T/a/soll.txt"
abgelehnt "soll.txt nennt mehr als die Datenbank" "nicht dieselben Pakete"
ablage "$T/a" "$A1=eins" "$A2=zwei"; lege "$T/a" "$A1"; printf 'unbeteiligt-1-1-any.pkg.tar.zst -\n' > "$GH_ASSETS/x86_64-vorstufe.txt"
abgelehnt "Paket fehlt in Ablage und Vorstufe" "liegt aber weder in der Ablage noch"
ablage "$T/a" "$A1=eins" "$A2=zwei"; lege "$T/a" "$A1"; printf '%s sha256:%s\n' "$A2" "ffff" > "$GH_ASSETS/x86_64-vorstufe.txt"
abgelehnt "anderer Inhalt in der Vorstufe" "mit anderem Inhalt"
ablage "$T/a" "$A1=eins"; lege "$T/a" "$A1"; rm "$T/a/state.txt"
abgelehnt "state.txt fehlt" "fehlt state.txt"

echo "==> promote.sh: veröffentlichte Dateien werden nicht stillschweigend ersetzt"
# lib-arch.sh nennt die Namen der Releases; die Vorstufe enthält A1 (neu) und A2
uebernehmen() { : > "$GH_PROTOKOLL"; MIKOS_ERSETZEN="${1:-false}" bash "$ROOT/scripts/promote.sh" > "$T/aus.txt" 2>&1; local rc=$?; cat "$T/aus.txt" >> "$T/aus-alle.txt"; return $rc; }
ablage "$T/a" "$A1=eins" "$A2=zwei"; lege "$T/a" "$A1"; lege "$T/a" "$A2"
rm -rf "$GH_VORSTUFE"; mkdir "$GH_VORSTUFE"; cp "$T/a"/* "$GH_VORSTUFE"/; rm "$GH_VORSTUFE/soll.txt" "$GH_VORSTUFE/notes.md"
printf '%s sha256:%s\n%s sha256:%s\nmikos.db -\nmikos.files -\nstate.txt -\n' "$A1" "$(sha "$A1")" "$A2" "$(sha "$A2")" > "$GH_ASSETS/x86_64-vorstufe.txt"
# a) A2 liegt schon mit demselben Inhalt in der Paketquelle, A1 ist neu → geht
printf '%s sha256:%s\nmikos.db -\nstate.txt -\n' "$A2" "$(sha "$A2")" > "$GH_ASSETS/x86_64.txt"
if uebernehmen; then
  grep -q "release upload x86_64 -R beispiel/repo --clobber .*$A1" "$GH_PROTOKOLL" && ! grep -q "release upload x86_64 .*$A2" "$GH_PROTOKOLL" \
    && ok "neues Paket übernommen, unverändertes nicht angefasst" || { bad "Übernahme: unerwartete Aufrufe"; cat "$GH_PROTOKOLL"; }
else bad "Übernahme abgelehnt: $(tail -n 1 "$T/aus.txt")"; fi
# b) A2 liegt mit ANDEREM Inhalt in der Paketquelle → abgelehnt, nichts hochgeladen
printf '%s sha256:%s\nmikos.db -\nstate.txt -\n' "$A2" "abcd" > "$GH_ASSETS/x86_64.txt"
if uebernehmen; then bad "gleicher Name, anderer Inhalt: übernommen statt abgelehnt"
elif [[ $(hochgeladen) != 0 ]]; then bad "gleicher Name, anderer Inhalt: abgelehnt, aber vorher hochgeladen"
else grep -q "schon in x86_64, aber mit anderem Inhalt" "$T/aus.txt" && ok "gleicher Name, anderer Inhalt → abgelehnt" || bad "andere Meldung: $(tail -n 1 "$T/aus.txt")"; fi
# c) dasselbe beim erzwungenen Bau → erlaubt
if uebernehmen true; then grep -q "release upload x86_64 .*$A2" "$GH_PROTOKOLL" && ok "erzwungener Bau darf ersetzen" || bad "erzwungener Bau: nicht ersetzt"
else bad "erzwungener Bau abgelehnt: $(tail -n 1 "$T/aus.txt")"; fi

echo "==> promote.sh: abgelöste Pakete bleiben eine Frist lang liegen"
# Die Vorstufe enthält A1 und A2 (wie oben). In der Paketquelle liegen dazu ALT (eben erst abgelöst, steht noch
# nicht in der Liste), JUNG (vor 2 Stunden abgelöst) und REIF (vor 30 Stunden abgelöst).
ALT=alt-1.9-1-any.pkg.tar.zst; JUNG=neu-0.9-1-any.pkg.tar.zst; REIF=neu-0.8-1-any.pkg.tar.zst
jetzt=1800000000
frist() {  # <Zeitpunkt> [Stunden]
  : > "$GH_PROTOKOLL"; rm -f "$T/hochgeladen-aufgehoben.txt"
  MIKOS_JETZT=$1 MIKOS_AUFHEBEN_STUNDEN="${2:-}" GH_MERKEN="$T/hochgeladen-aufgehoben.txt" bash "$ROOT/scripts/promote.sh" > "$T/aus.txt" 2>&1
  local rc=$?; cat "$T/aus.txt" >> "$T/aus-alle.txt"; return $rc
}
geloescht() { grep '^release delete-asset x86_64 ' "$GH_PROTOKOLL" | cut -d' ' -f4 | sort | tr '\n' ' '; }
liste() { grep -v '^#' "$T/hochgeladen-aufgehoben.txt" 2> /dev/null | sort | tr '\n' ';'; }
quelle() {  # legt die Dateiliste der Paketquelle und ihre aufgehoben.txt an: <mit Liste: ja|nein>
  printf '%s sha256:%s\n%s sha256:%s\n%s -\n%s -\n%s -\nmikos.db -\nstate.txt -\n' "$A1" "$(sha "$A1")" "$A2" "$(sha "$A2")" "$ALT" "$JUNG" "$REIF" > "$GH_ASSETS/x86_64.txt"
  rm -rf "$GH_QUELLE"; mkdir "$GH_QUELLE"
  if [[ $1 == ja ]]; then
    echo "aufgehoben.txt -" >> "$GH_ASSETS/x86_64.txt"
    printf '# Kopfzeile\n%s %s\n%s %s\n' "$JUNG" $(( jetzt - 2 * 3600 )) "$REIF" $(( jetzt - 30 * 3600 )) > "$GH_QUELLE/aufgehoben.txt"
  fi
}
# a) mit Liste: REIF wird entfernt, JUNG bleibt mit seinem alten Zeitpunkt, ALT kommt neu in die Liste
quelle ja
if frist "$jetzt"; then
  [[ $(geloescht) == "$REIF " ]] && ok "nach der Frist entfernt: nur das seit 30 Stunden abgelöste Paket" || bad "entfernt wurde: $(geloescht)"
  [[ $(liste) == "$ALT $jetzt;$JUNG $(( jetzt - 2 * 3600 ));" ]] && ok "Liste: eben Abgelöstes neu, das von vor 2 Stunden mit altem Zeitpunkt" || bad "Liste: $(liste)"
  # die Liste wird nach den Paketen und der Datenbank hochgeladen, state.txt zuletzt
  [[ $(grep -n 'aufgehoben.txt$' "$GH_PROTOKOLL" | tail -n 1 | cut -d: -f1) -lt $(grep -n 'state.txt$' "$GH_PROTOKOLL" | tail -n 1 | cut -d: -f1) ]] \
    && ok "Reihenfolge: Liste vor state.txt" || bad "Reihenfolge der Aufrufe stimmt nicht"
else bad "Übernahme mit Liste abgelehnt: $(tail -n 1 "$T/aus.txt")"; fi
# b) ohne Liste (erster Lauf nach der Umstellung): nichts wird entfernt, alle drei kommen in die Liste
quelle nein
if frist "$jetzt"; then
  [[ -z $(geloescht) ]] && ok "ohne Liste: nichts entfernt" || bad "ohne Liste entfernt: $(geloescht)"
  [[ $(liste) == "$ALT $jetzt;$REIF $jetzt;$JUNG $jetzt;" ]] && ok "ohne Liste: alle abgelösten Pakete neu aufgenommen" || bad "Liste: $(liste)"
else bad "Übernahme ohne Liste abgelehnt: $(tail -n 1 "$T/aus.txt")"; fi
# c) Frist 0 Stunden: alles Gelistete wird sofort entfernt, eben Abgelöstes bleibt trotzdem eine Runde
quelle ja
if frist "$jetzt" 0; then
  [[ $(geloescht) == "$REIF $JUNG " || $(geloescht) == "$JUNG $REIF " ]] && ok "Frist 0: Gelistetes entfernt, eben Abgelöstes bleibt eine Runde" || bad "Frist 0 entfernt: $(geloescht)"
else bad "Übernahme mit Frist 0 abgelehnt: $(tail -n 1 "$T/aus.txt")"; fi
# d) ein Eintrag der Liste ohne gültigen Zeitpunkt gilt als eben abgelöst (wird nicht entfernt)
quelle ja; printf '%s kaputt\n' "$REIF" > "$GH_QUELLE/aufgehoben.txt"
if frist "$jetzt"; then
  [[ -z $(geloescht) ]] && ok "unlesbarer Zeitpunkt: nichts entfernt" || bad "unlesbarer Zeitpunkt, entfernt: $(geloescht)"
else bad "Übernahme mit unlesbarer Liste abgelehnt: $(tail -n 1 "$T/aus.txt")"; fi

if grep -q "fehlt im Abbild archlinux:base" "$T/aus-alle.txt" 2> /dev/null; then
  bad "ein Skript ruft ein Programm, das es im schlanken Abbild nicht gibt: $(grep -h 'fehlt im Abbild' "$T/aus-alle.txt" | sort -u | head -n 3 | tr '\n' ' ')"
else
  ok "kein Aufruf eines Programms, das im Abbild archlinux:base fehlt"
fi
(( fehler == 0 )) || { echo "==> $fehler Fehler"; exit 1; }
echo "==> alle Fälle bestanden"
