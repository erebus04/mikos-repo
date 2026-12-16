#!/usr/bin/env bash
# Lädt das veröffentlichte ISO aus dem Release "iso" in einen Ordner, setzt die Teile zusammen und prüft die
# Prüfsumme. Schreibt den Pfad des ISO nach <Ordner>/name.txt. Ohne Token (öffentliche Adressen).
# Aufruf: iso-laden.sh <Ordner>      Umgebung: GITHUB_REPOSITORY (Vorgabe erebus04/mikos-repo)
set -euo pipefail
ZIEL="${1:?Aufruf: iso-laden.sh <Ordner>}"
REPO="${GITHUB_REPOSITORY:-erebus04/mikos-repo}"
BASE="https://github.com/$REPO/releases/download/iso"
die() { printf 'FEHLER: %s\n' "$*" >&2; exit 1; }
mkdir -p "$ZIEL"; cd "$ZIEL"
# Welche Dateien es gibt, steht auf der Seite des Release (ohne Anmeldung lesbar)
curl -fsSL --retry 3 --max-time 60 "https://github.com/$REPO/releases/expanded_assets/iso" -o seite.html \
  || die "Die Liste der Dateien des Release iso ließ sich nicht laden."
mapfile -t dateien < <(grep -oE "/$REPO/releases/download/iso/[^\"]+" seite.html | sed 's|.*/||' | sort -u)
sha=""; teile=()
for d in "${dateien[@]}"; do
  case "$d" in
    mikos-*.iso.sha256) sha=$d ;;
    mikos-*.iso|mikos-*.iso.part*) teile+=("$d") ;;
  esac
done
[[ -n $sha && ${#teile[@]} -gt 0 ]] || die "Im Release iso liegt kein ISO mit Prüfsumme (gefunden: ${dateien[*]:-nichts})."
iso="${sha%.sha256}"
echo "==> Laden: ${teile[*]}"
curl -fsSL --retry 3 --max-time 60 -o "$sha" "$BASE/$sha"
for t in "${teile[@]}"; do
  curl -fSL --retry 3 --retry-delay 5 -o "$t" "$BASE/$t" 2> laden.err || { tail -n 2 laden.err; die "$t ließ sich nicht laden."; }
done
if [[ ${teile[0]} != "$iso" ]]; then
  cat "${teile[@]}" > "$iso"
  for t in "${teile[@]}"; do rm -f -- "$t"; done
fi
sha256sum -c "$sha" > /dev/null || die "Die Prüfsumme des geladenen ISO stimmt nicht."
echo "    $iso: $(( $(stat -c %s "$iso") / 1024 / 1024 )) MiB, Prüfsumme stimmt"
printf '%s\n' "$ZIEL/$iso" > name.txt
