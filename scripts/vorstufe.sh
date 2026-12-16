#!/usr/bin/env bash
# Legt das Ergebnis des Paketbaus in die Vorstufe (Release "x86_64-vorstufe"). Läuft in einem eigenen Job von
# build.yml – dem einzigen zwischen Bau und Prüfung, der Schreibrecht auf die Releases hat. Hier wird kein
# fremder Code ausgeführt: Das Skript prüft die Ablage des Baus (Artefakt) und lädt Dateien hoch, sonst nichts.
# Nichts aus der Ablage wird gestartet, eingelesen als Skript oder ausgepackt – außer der Paketdatenbank, aus
# der nur Namen und Prüfsummen gelesen werden.
#
# Geprüft wird vor dem ersten Hochladen:
#   - In der Ablage liegen nur Paketdateien, die Datenbank (mikos.db, mikos.files), state.txt, notes.md und
#     soll.txt; jeder Name besteht nur aus Zeichen, die ein Release unverändert annimmt.
#   - soll.txt nennt genau die Pakete, die die Datenbank nennt.
#   - Jede Paketdatei der Ablage steht in der Datenbank, mit derselben Prüfsumme.
#   - Jedes Paket, das nicht in der Ablage liegt, liegt schon in der Vorstufe – mit der Prüfsumme aus der
#     Datenbank (soweit GitHub sie nennt).
#
# Reihenfolge beim Hochladen: erst die Pakete, dann die Datenbank, die auf sie verweist, dann Altes entfernen,
# zuletzt state.txt und die Beschreibung.
#
# Umgebung: GITHUB_REPOSITORY, GH_TOKEN (Schreibrecht auf Releases), MIKOS_TAG (die Vorstufe),
#           MIKOS_ABLAGE (Ordner mit dem Artefakt des Baus). Braucht gh und bsdtar.
set -euo pipefail
: "${GITHUB_REPOSITORY:?}" "${GH_TOKEN:?}" "${MIKOS_TAG:?}" "${MIKOS_ABLAGE:?}"
TAG="$MIKOS_TAG"
A="$MIKOS_ABLAGE"
DB=mikos
R=(-R "$GITHUB_REPOSITORY")
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
die() { printf 'FEHLER: %s\n' "$*" >&2; exit 1; }

echo "==> Ablage prüfen"
[[ -d $A ]] || die "Die Ablage $A gibt es nicht."
for f in "$DB.db" "$DB.files" state.txt notes.md soll.txt; do
  [[ -f "$A/$f" && ! -L "$A/$f" ]] || die "In der Ablage fehlt $f."
done
pakete=()
while IFS= read -r -d '' pfad; do
  name=${pfad#"$A"/}
  [[ $name != */* ]] || die "Die Ablage enthält einen Unterordner: $name"
  [[ -f $pfad && ! -L $pfad ]] || die "Die Ablage enthält etwas, das keine gewöhnliche Datei ist: $name"
  case "$name" in
    "$DB.db" | "$DB.files" | state.txt | notes.md | soll.txt) continue ;;
  esac
  [[ $name =~ ^[A-Za-z0-9._-]+\.pkg\.tar\.zst$ ]] || die "Unerwartete Datei in der Ablage: $name"
  pakete+=("$name")
done < <(find "$A" -mindepth 1 -print0)

# Namen und Prüfsummen laut Datenbank
bsdtar -xOf "$A/$DB.db" '*/desc' | awk '/^%FILENAME%$/ { getline f } /^%SHA256SUM%$/ { getline s; print f, s }' | LC_ALL=C sort > "$W/db.txt" \
  || die "Die Paketdatenbank der Ablage ließ sich nicht lesen."
[[ -s "$W/db.txt" ]] || die "Die Paketdatenbank der Ablage nennt keine Pakete."
while read -r f s; do
  [[ $f =~ ^[A-Za-z0-9._-]+\.pkg\.tar\.zst$ && $s =~ ^[0-9a-f]{64}$ ]] || die "Unerwarteter Eintrag in der Paketdatenbank: $f"
done < "$W/db.txt"
cut -d' ' -f1 "$W/db.txt" > "$W/db-namen.txt"
LC_ALL=C sort "$A/soll.txt" > "$W/soll.txt"
# (ohne cmp und diff: Das Abbild archlinux:base bringt diffutils nicht mit; comm gehört zu coreutils)
if [[ "$(cat "$W/soll.txt")" != "$(cat "$W/db-namen.txt")" ]]; then
  LC_ALL=C comm -3 "$W/soll.txt" "$W/db-namen.txt" | head -n 20 | sed 's/^/    nur in einer der beiden Listen: /' || true
  die "soll.txt und die Paketdatenbank nennen nicht dieselben Pakete."
fi
for name in "${pakete[@]}"; do
  soll=$(awk -v f="$name" '$1 == f { print $2; exit }' "$W/db.txt")
  [[ -n $soll ]] || die "$name liegt in der Ablage, steht aber nicht in der Paketdatenbank."
  [[ $(sha256sum "$A/$name" | cut -d' ' -f1) == "$soll" ]] || die "$name hat nicht die Prüfsumme, die die Paketdatenbank nennt."
done
echo "    ${#pakete[@]} neue Paketdatei(en), $(wc -l < "$W/soll.txt") Pakete in der Datenbank – Namen und Prüfsummen stimmen"

echo "==> Vorstufe $TAG"
gh release view "$TAG" "${R[@]}" > /dev/null 2>&1 || die "Das Release $TAG gibt es nicht (es wird im Job „Quellen prüfen“ angelegt)."
gh api "repos/${GITHUB_REPOSITORY}/releases/tags/$TAG" --jq '.assets[] | "\(.name) \(.digest // "-")"' > "$W/da.txt"
in_ablage() { local n; for n in "${pakete[@]}"; do [[ $n == "$1" ]] && return 0; done; return 1; }
while read -r f s; do
  in_ablage "$f" && continue
  ist=$(awk -v f="$f" '$1 == f { print $2; exit }' "$W/da.txt")
  [[ -n $ist ]] || die "$f steht in der Paketdatenbank, liegt aber weder in der Ablage noch in $TAG."
  # GitHub nennt die Prüfsumme als „sha256:…“; ältere Dateien haben keine („-“)
  [[ $ist == - || $ist == "sha256:$s" ]] || die "$f liegt in $TAG mit anderem Inhalt, als die Paketdatenbank erwartet."
done < "$W/db.txt"
echo "    alles, was nicht neu ist, liegt dort schon"

echo "==> Hochladen"
if (( ${#pakete[@]} )); then
  ( cd "$A" && gh release upload "$TAG" "${R[@]}" --clobber "${pakete[@]}" )
  printf '    neu: %s\n' "${pakete[@]}"
fi
gh release upload "$TAG" "${R[@]}" --clobber "$A/$DB.db" "$A/$DB.files"
while read -r name _; do
  [[ $name == *.pkg.tar.* ]] || continue
  grep -qxF "$name" "$W/soll.txt" && continue
  gh release delete-asset "$TAG" "$name" "${R[@]}" --yes
  echo "    entfernt: $name"
done < "$W/da.txt"
gh release upload "$TAG" "${R[@]}" --clobber "$A/state.txt"
gh release edit "$TAG" "${R[@]}" --notes-file "$A/notes.md" > /dev/null
echo "==> In der Vorstufe: $(wc -l < "$W/soll.txt") Pakete"
