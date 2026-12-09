#!/usr/bin/env bash
# Baut alle MikOS-Pakete und veröffentlicht sie als pacman-Paketquelle im Release "x86_64"
# dieses Repos. Läuft im GitHub-Bau in einem frischen Arch-Linux-Container als root.
#
# Umgebung: GITHUB_REPOSITORY, GH_TOKEN (Schreibrecht auf Releases), GITHUB_SHA
#           FORCE=true  ersetzt auch Pakete, deren Version schon veröffentlicht ist
set -euo pipefail

ROOT="$(cd "$(dirname "$(realpath "$0")")/.." && pwd)"
: "${GITHUB_REPOSITORY:?}" "${GH_TOKEN:?}" "${GITHUB_SHA:?}"
TAG=x86_64
DB=mikos
WORK=/build
FORCE="${FORCE:-false}"
R=(-R "$GITHUB_REPOSITORY")

step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'FEHLER: %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------------------------
step "Werkzeuge"
pacman -Syu --noconfirm --needed base-devel git github-cli
id builder >/dev/null 2>&1 || useradd -m builder      # makepkg weigert sich, als root zu laufen
install -d -o builder -g builder "$WORK" "$WORK"/{src,new,old,final,cache,cache/sources,cache/build}
{
  echo 'PACKAGER="MikOS Paketbau <noreply@github.com>"'
  echo "OPTIONS+=('!debug')"
} >> /etc/makepkg.conf
as_builder() { runuser -u builder -- "$@"; }

# ---------------------------------------------------------------------------------------------
step "Quellen holen"
dirs=()
while read -r url branch dir; do
  name="$(basename "$url" .git)"
  # Voller Klon: die Paketversion ist die Zahl der Commits
  as_builder git clone -q --branch "$branch" "$url" "$WORK/src/$name"
  echo "    $name: $(git -C "$WORK/src/$name" -c safe.directory='*' log -1 --format='%h %s' | cut -c1-90)"
  for d in "$WORK/src/$name/$dir"/*/; do
    [[ -f "$d/PKGBUILD" ]] && dirs+=("${d%/}")
  done
done < <(grep -vE '^[[:space:]]*(#|$)' "$ROOT/sources.conf")
(( ${#dirs[@]} )) || die "Keine PKGBUILDs gefunden."

# ---------------------------------------------------------------------------------------------
step "Bauwerkzeuge der Pakete"
# Gebaut wird ohne Abhängigkeitsprüfung (die Meta-Pakete hängen von Paketen aus den CachyOS-Quellen
# ab, die es hier nicht gibt). Was ein Paket zum Bauen braucht, steht in makedepends.
mapfile -t mk < <(
  for d in "${dirs[@]}"; do
    as_builder bash -c 'cd "$1" && makepkg --printsrcinfo' _ "$d" | awk '$1 == "makedepends" { print $3 }'
  done | sed -E 's/[<>=].*//' | sort -u)
if (( ${#mk[@]} )); then
  echo "    ${mk[*]}"
  pacman -S --noconfirm --needed "${mk[@]}"
fi

# ---------------------------------------------------------------------------------------------
step "Pakete bauen"
for d in "${dirs[@]}"; do
  echo "--- $(basename "$d")"
  as_builder env PKGDEST="$WORK/new" SRCDEST="$WORK/cache/sources" BUILDDIR="$WORK/cache/build" \
    bash -c 'cd "$1" && makepkg --force --nodeps --clean --noconfirm' _ "$d"
done
mapfile -t built < <(find "$WORK/new" -maxdepth 1 -name '*.pkg.tar.*' ! -name '*.sig' -printf '%f\n' | sort)
(( ${#built[@]} )) || die "Der Bau hat keine Pakete erzeugt."
for f in "${built[@]}"; do
  # Release-Dateien dürfen nur diese Zeichen enthalten, sonst benennt GitHub sie um und pacman findet sie nicht
  [[ "$f" =~ ^[A-Za-z0-9._-]+$ ]] || die "Paketname mit unzulässigem Zeichen: $f"
done

# ---------------------------------------------------------------------------------------------
step "Mit dem veröffentlichten Stand abgleichen"
assets=()
have_release=0
if gh release view "$TAG" "${R[@]}" >/dev/null 2>&1; then
  have_release=1
  mapfile -t assets < <(gh release view "$TAG" "${R[@]}" --json assets --jq '.assets[].name')
fi
is_asset() { local a; for a in "${assets[@]}"; do [[ "$a" == "$1" ]] && return 0; done; return 1; }

upload=()
for f in "${built[@]}"; do
  if [[ "$FORCE" != true ]] && is_asset "$f"; then
    # Gleiche Version ist schon veröffentlicht: die vorhandene Datei bleibt, damit sich ihre
    # Prüfsumme nicht ändert (Rechner, die sie schon geladen haben, bekämen sonst einen Fehler).
    gh release download "$TAG" "${R[@]}" --pattern "$f" --dir "$WORK/old"
    cp "$WORK/old/$f" "$WORK/final/$f"
    echo "    unverändert: $f"
  else
    cp "$WORK/new/$f" "$WORK/final/$f"
    upload+=("$WORK/final/$f")
    echo "    neu:         $f"
  fi
done

# ---------------------------------------------------------------------------------------------
step "Paketdatenbank"
( cd "$WORK/final" && repo-add -q "$DB.db.tar.zst" ./*.pkg.tar.* )
# Ein Release kann keine Verknüpfungen ablegen: mikos.db und mikos.files als echte Dateien
for x in db files; do
  rm -f "$WORK/final/$DB.$x"
  cp "$WORK/final/$DB.$x.tar.zst" "$WORK/final/$DB.$x"
done

{
  echo "Paketquelle für MikOS. Einbinden und Hintergrund: siehe README dieses Repos."
  echo
  echo "| Paket | Version |"
  echo "|---|---|"
  for f in "${built[@]}"; do pacman -Qp "$WORK/final/$f" | awk '{ printf "| %s | %s |\n", $1, $2 }'; done
  echo
  echo "Gebaut am $(TZ=Europe/Berlin date '+%d.%m.%Y um %H:%M Uhr')."
} > "$WORK/notes.md"
{
  bash "$ROOT/scripts/source-state.sh"
} > "$WORK/state.txt"

# ---------------------------------------------------------------------------------------------
step "Veröffentlichen"
if (( ! have_release )); then
  gh release create "$TAG" "${R[@]}" --target "$GITHUB_SHA" --title "MikOS-Pakete" --notes "Wird gerade zum ersten Mal befüllt."
fi
# Reihenfolge: erst die neuen Pakete, dann die Datenbank, die auf sie verweist, zuletzt Altes entfernen.
if (( ${#upload[@]} )); then
  gh release upload "$TAG" "${R[@]}" --clobber "${upload[@]}"
fi
gh release upload "$TAG" "${R[@]}" --clobber "$WORK/final/$DB.db" "$WORK/final/$DB.files"
for a in "${assets[@]}"; do
  [[ "$a" == *.pkg.tar.* ]] || continue
  [[ -f "$WORK/final/$a" ]] && continue
  gh release delete-asset "$TAG" "$a" "${R[@]}" --yes
  echo "    entfernt: $a"
done
gh release upload "$TAG" "${R[@]}" --clobber "$WORK/state.txt"
gh release edit "$TAG" "${R[@]}" --notes-file "$WORK/notes.md"

step "Fertig"
sed 's/^/    /' "$WORK/notes.md"
