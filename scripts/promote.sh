#!/usr/bin/env bash
# Übernimmt die geprüfte Vorstufe in die Paketquelle: kopiert die Dateien des Release
# "x86_64-vorstufe" unverändert nach "x86_64". Läuft im Bau (build.yml) erst, wenn die Prüfung der
# Vorstufe (test-repo.sh) und – bei geänderten Boot-Paketen – die Start-Probe
# (test-installation.sh) bestanden sind.
#
# Reihenfolge wie beim Bauen: erst die Pakete, dann die Datenbank, die auf sie verweist, dann Altes
# entfernen, zuletzt state.txt (daran erkennt der nächste Lauf, dass nichts zu tun ist). Dateien,
# die in der Paketquelle schon mit derselben Prüfsumme liegen, werden nicht angefasst.
#
# Abgelöste Pakete bleiben eine Frist lang liegen (seit dem 17.12.2026). Ein Rechner, der die Paketliste
# kurz vor dem Veröffentlichen geholt hat, verlangt noch die alten Dateien; wären sie sofort weg, endete
# sein Update mit „404“ (in den Proben am 16.12.2026 einmal gesehen). Welche Dateien seit wann abgelöst
# sind, steht in aufgehoben.txt in der Paketquelle (Name und Zeitpunkt). Entfernt wird eine Datei erst
# bei einem Veröffentlichen, das mindestens MIKOS_AUFHEBEN_STUNDEN (Vorgabe 24) nach ihrer Ablösung läuft.
#
# Umgebung: GITHUB_REPOSITORY, GH_TOKEN (Schreibrecht auf Releases). Braucht gh und bsdtar.
# Für den nachgestellten Test: MIKOS_JETZT (Zeitpunkt in Sekunden statt der Uhr).
set -euo pipefail
: "${GITHUB_REPOSITORY:?}" "${GH_TOKEN:?}"
unset MIKOS_TAG
# shellcheck disable=SC1091
. "$(dirname "$(realpath "$0")")/lib-arch.sh"
VON="$MIKOS_VORSTUFE"
NACH="$MIKOS_TAG"
R=(-R "$GITHUB_REPOSITORY")
W="$(mktemp -d)"
die() { printf 'FEHLER: %s\n' "$*" >&2; exit 1; }

# Name und Prüfsumme der Dateien eines Release
listing() { gh api "repos/${GITHUB_REPOSITORY}/releases/tags/$1" --jq '.assets[] | "\(.name) \(.digest // "-")"'; }

echo "==> Vorstufe $VON"
listing "$VON" > "$W/von.txt" || die "Die Vorstufe gibt es nicht."
listing "$NACH" > "$W/nach.txt" || die "Die Paketquelle $NACH gibt es nicht."
grep -q '^mikos\.db ' "$W/von.txt" && grep -q '^state\.txt ' "$W/von.txt" || die "Die Vorstufe ist unvollständig (Datenbank oder state.txt fehlen)."
mkdir "$W/d"
gh release download "$VON" "${R[@]}" --dir "$W/d" --clobber
# Jede Datei, die die Datenbank nennt, muss da sein – und nur solche Pakete gehen hinüber
bsdtar -xOf "$W/d/mikos.db" '*/desc' | awk '/^%FILENAME%$/ { getline f; print f }' | sort > "$W/soll.txt"
[[ -s "$W/soll.txt" ]] || die "Die Datenbank der Vorstufe nennt keine Pakete."
while read -r f; do
  [[ -f "$W/d/$f" ]] || die "Die Datenbank nennt $f, die Datei fehlt in der Vorstufe."
done < "$W/soll.txt"
echo "    $(wc -l < "$W/soll.txt") Pakete, alle vorhanden"

echo "==> Übernehmen nach $NACH"
same() { local a b; a=$(grep -m1 "^$1 " "$W/von.txt" | cut -d' ' -f2); b=$(grep -m1 "^$1 " "$W/nach.txt" | cut -d' ' -f2 || true); [[ -n $a && $a != - && $a == "$b" ]]; }
# Eine Datei, die unter demselben Namen schon in der Paketquelle liegt, aber mit anderem Inhalt, wird nicht
# stillschweigend ersetzt: Rechner, die sie schon geladen haben, bekämen bei gleicher Version einen anderen
# Inhalt (und pacman einen Prüfsummenfehler im Zwischenspeicher). Das darf nur der erzwungene Bau
# („Alle Pakete neu bauen“, MIKOS_ERSETZEN=true) – sonst ist es ein Fehler in der Versionslogik eines Pakets.
vorhanden() { grep -q "^$1 " "$W/nach.txt"; }
neu=()
ersetzt=()
while read -r f; do
  if same "$f"; then echo "    unverändert: $f"
  elif vorhanden "$f"; then ersetzt+=("$f"); neu+=("$W/d/$f"); echo "    ERSETZT:     $f (gleicher Name, anderer Inhalt)"
  else neu+=("$W/d/$f"); echo "    neu:         $f"; fi
done < "$W/soll.txt"
if (( ${#ersetzt[@]} )) && [[ ${MIKOS_ERSETZEN:-false} != true ]]; then
  die "${#ersetzt[@]} Paketdatei(en) gibt es unter demselben Namen schon in $NACH, aber mit anderem Inhalt: ${ersetzt[*]}. Nichts übernommen. Entweder fehlt eine neue Version (pkgver/pkgrel) – oder gewollt neu bauen: Run workflow mit „Alle Pakete neu bauen“."
fi
(( ${#neu[@]} == 0 )) || gh release upload "$NACH" "${R[@]}" --clobber "${neu[@]}"
gh release upload "$NACH" "${R[@]}" --clobber "$W/d/mikos.db" "$W/d/mikos.files"
# Abgelöstes: erst nach der Frist entfernen (siehe oben). aufgehoben.txt: je Zeile „Dateiname Zeitpunkt“.
FRIST=$(( ${MIKOS_AUFHEBEN_STUNDEN:-24} * 3600 ))
JETZT=${MIKOS_JETZT:-$(date +%s)}
: > "$W/aufgehoben-alt.txt"
if grep -q '^aufgehoben\.txt ' "$W/nach.txt"; then
  mkdir "$W/h"
  gh release download "$NACH" "${R[@]}" --pattern aufgehoben.txt --dir "$W/h" --clobber
  [[ ! -f "$W/h/aufgehoben.txt" ]] || cp "$W/h/aufgehoben.txt" "$W/aufgehoben-alt.txt"
fi
echo "# Abgelöste Pakete, die noch liegen bleiben: Dateiname und Zeitpunkt der Ablösung (Sekunden seit 1970)" > "$W/aufgehoben.txt"
while read -r name _; do
  [[ $name == *.pkg.tar.* ]] || continue
  grep -qxF "$name" "$W/soll.txt" && continue
  seit=$(awk -v n="$name" '$1 == n && $2 ~ /^[0-9]+$/ { print $2; exit }' "$W/aufgehoben-alt.txt")
  if [[ -z $seit ]]; then
    echo "$name $JETZT" >> "$W/aufgehoben.txt"
    echo "    abgelöst:    $name (bleibt noch mindestens $(( FRIST / 3600 )) Stunden liegen)"
  elif (( JETZT - seit >= FRIST )); then
    gh release delete-asset "$NACH" "$name" "${R[@]}" --yes
    echo "    entfernt:    $name (abgelöst seit $(( (JETZT - seit) / 3600 )) Stunden)"
  else
    echo "$name $seit" >> "$W/aufgehoben.txt"
    echo "    liegt noch:  $name (abgelöst seit $(( (JETZT - seit) / 3600 )) Stunden)"
  fi
done < "$W/nach.txt"
gh release upload "$NACH" "${R[@]}" --clobber "$W/aufgehoben.txt"
gh release upload "$NACH" "${R[@]}" --clobber "$W/d/state.txt"
gh release view "$VON" "${R[@]}" --json body --jq .body > "$W/notes.md"
[[ ! -s "$W/notes.md" ]] || gh release edit "$NACH" "${R[@]}" --notes-file "$W/notes.md"
# Die Vorstufe gilt nicht mehr als gescheitert
! grep -q '^gescheitert\.txt ' "$W/von.txt" || gh release delete-asset "$VON" gescheitert.txt "${R[@]}" --yes
echo "==> Übernommen: $(( ${#neu[@]} )) neue Datei(en)"
