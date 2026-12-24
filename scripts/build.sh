#!/usr/bin/env bash
# Baut alle MikOS-Pakete und die pacman-Paketdatenbank dazu (MikOS auf reinem Arch Linux). Läuft im
# GitHub-Bau in einem frischen Arch-Linux-Container als root.
#
# Dieses Skript baut nur – es schreibt nichts in ein Release und bekommt kein Token (seit dem 16.12.2026).
# Was es liest, holt es über die öffentlichen Adressen der Releases. Das Ergebnis legt es im Ordner
# $WORK/ablage ab; der Ablauf (build.yml) reicht ihn als Artefakt an einen eigenen Job weiter, der allein
# Schreibrecht hat und ihn in die VORSTUFE legt (scripts/vorstufe.sh). Dort wird geprüft und erst danach
# nach "x86_64" übernommen (scripts/promote.sh).
#
# Umgebung: GITHUB_REPOSITORY, GITHUB_SHA
#           MIKOS_TAG      Release, für das gebaut wird (die Vorstufe)
#           MIKOS_BESTAND  Release, aus dem schon veröffentlichte Pakete gleicher Version
#                          unverändert übernommen werden dürfen (leer: keines)
#           FORCE=true     baut auch Pakete neu, deren Version schon veröffentlicht ist
set -euo pipefail

ROOT="$(cd "$(dirname "$(realpath "$0")")/.." && pwd)"
: "${GITHUB_REPOSITORY:?}" "${GITHUB_SHA:?}"
# Ein Token hat hier nichts zu suchen: Wer es doch hereinreicht, bekommt es nicht weiter als bis hierher.
unset GH_TOKEN GITHUB_TOKEN
# shellcheck disable=SC1091
. "$ROOT/scripts/lib-arch.sh"
TAG="$MIKOS_TAG"
DB=mikos
WORK=/build
FORCE="${FORCE:-false}"
BASE="https://github.com/${GITHUB_REPOSITORY}/releases/download"

step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'FEHLER: %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------------------------
step "Werkzeuge"
# Gebaut wird gegen die offiziellen Paketquellen von Arch, also gegen das, was auf einem
# MikOS-Rechner läuft.
prepare_arch
pacman -Syu --noconfirm --needed base-devel git curl libarchive
echo "    Schalter für den Bau:"
check_build_flags
id builder >/dev/null 2>&1 || useradd -m builder      # makepkg weigert sich, als root zu laufen
install -d -o builder -g builder "$WORK" "$WORK"/{src,new,old,final,cache,cache/sources,cache/build}
install -d "$WORK/ablage"
{
  echo 'PACKAGER="MikOS Paketbau <noreply@github.com>"'
  echo "OPTIONS+=('!debug')"
  echo "MAKEFLAGS=\"-j$(nproc)\""
} >> /etc/makepkg.conf
# Bauskripte fremder Quellen (Vela, Helium, Limine-Werkzeuge) laufen als eigener Benutzer; ein Token gibt es in
# diesem Job nicht (und käme eines herein, bekäme der Bau-Benutzer es nicht mit).
as_builder() { runuser -u builder -- env -u GH_TOKEN -u GITHUB_TOKEN "$@"; }

# ---------------------------------------------------------------------------------------------
# Den Stand der Quellen festhalten, bevor sie geholt werden. Ändert sich eine Quelle während des
# Baus, steht so der ältere Stand in state.txt, und der nächste Lauf baut den neueren. (Bis zum
# 10.12.2026 wurde der Stand erst am Ende ermittelt: Dann stand der neuere Commit in state.txt,
# gebaut war aber der ältere – und der neuere wurde nie gebaut.)
step "Stand der Quellen"
bash "$ROOT/scripts/source-state.sh" > "$WORK/state.txt"
grep '^quelle' "$WORK/state.txt" | sed 's/^/    /'

# ---------------------------------------------------------------------------------------------
step "Quellen holen"
dirs=()
while read -r url branch dir; do
  name="$(basename "$url" .git)"
  # Voller Klon: die Paketversion ist die Zahl der Commits
  as_builder git clone -q --branch "$branch" "$url" "$WORK/src/$name"
  # Gebaut wird genau der Commit, der oben festgehalten wurde – nicht, was inzwischen im Zweig dazugekommen ist.
  # Ein neuer Commit während des Laufs ändert diesen Bau nicht; der nächste Lauf baut ihn.
  sha=$(awk -v u="$url" -v b="$branch" '$1 == "quelle" && $2 == u && $3 == b { print $4; exit }' "$WORK/state.txt")
  [[ $sha =~ ^[0-9a-f]{40}$ ]] || die "$name: Für $url ($branch) steht kein Commit im festgehaltenen Stand."
  as_builder git -C "$WORK/src/$name" -c advice.detachedHead=false checkout -q --detach "$sha" 2> /dev/null \
    || die "$name: Der festgehaltene Commit $sha ist in $url nicht mehr zu finden (Zweig $branch neu geschrieben?). Nichts gebaut."
  [[ $(git -C "$WORK/src/$name" -c safe.directory='*' rev-parse HEAD) == "$sha" ]] || die "$name: ausgecheckt ist nicht der festgehaltene Commit $sha."
  echo "    $name: $(git -C "$WORK/src/$name" -c safe.directory='*' log -1 --format='%h %s' | cut -c1-90)"
  for d in "$WORK/src/$name/$dir"/*/; do
    [[ -f "$d/PKGBUILD" ]] && dirs+=("${d%/}")
  done
done < <(grep -vE '^[[:space:]]*(#|$)' "$ROOT/sources.conf")
# Eigene Bauanleitungen für fremde Programme (pakete/README.md); makepkg braucht einen Ordner, der dem Bau-Benutzer gehört
install -d -o builder -g builder "$WORK/src/pakete"
for d in "$ROOT"/pakete/*/; do
  [[ -f "$d/PKGBUILD" ]] || continue
  cp -R "${d%/}" "$WORK/src/pakete/"
  dirs+=("$WORK/src/pakete/$(basename "$d")")
done
chown -R builder:builder "$WORK/src/pakete"
echo "    pakete: $(find "$WORK/src/pakete" -mindepth 1 -maxdepth 1 -type d -printf '%f ' )"
(( ${#dirs[@]} )) || die "Keine PKGBUILDs gefunden."

# ---------------------------------------------------------------------------------------------
step "Veröffentlichter Stand"
# Was schon da ist, steht in der Paketdatenbank des jeweiligen Release (mikos.db): Dateiname und Prüfsumme
# jedes Pakets. Gelesen wird über die öffentliche Adresse – ohne Token und ohne die Schnittstelle von GitHub.
# 404 heißt: Das Release oder seine Datenbank gibt es noch nicht (erster Lauf). Jede andere Störung bricht ab –
# sonst sähe ein Netzfehler aus wie „nichts veröffentlicht“, und alles würde neu gebaut.
stand_von() {  # <Release> <Zieldatei>: schreibt „Dateiname Prüfsumme“ je Paket
  local tag=$1 ziel=$2 code
  : > "$ziel"
  code=$(curl -sSL --retry 3 --retry-delay 5 --max-time 300 -o "$WORK/db-$tag" -w '%{http_code}' "$BASE/$tag/$DB.db") || code="${code:-000}"
  case "$code" in
    200) bsdtar -xOf "$WORK/db-$tag" '*/desc' | awk '/^%FILENAME%$/ { getline f } /^%SHA256SUM%$/ { getline s; print f, s }' > "$ziel" \
           || die "Die Paketdatenbank von $tag ließ sich nicht lesen." ;;
    404) echo "    $tag: noch keine Paketdatenbank" ;;
    *)   die "Die Paketdatenbank von $tag ließ sich nicht laden (Antwort $code)." ;;
  esac
}
stand_von "$TAG" "$WORK/stand-tag.txt"
# Der Bestand: das veröffentlichte Release. Was dort in genau dieser Version liegt, wird nicht neu
# gebaut, sondern unverändert geholt – die Prüfsumme einer veröffentlichten Datei bleibt, wie sie ist.
BESTAND="${MIKOS_BESTAND:-}"
[[ "$BESTAND" != "$TAG" ]] || BESTAND=""
: > "$WORK/stand-bestand.txt"
[[ -z "$BESTAND" ]] || stand_von "$BESTAND" "$WORK/stand-bestand.txt"
in_tag()     { grep -q "^$1 " "$WORK/stand-tag.txt"; }
in_bestand() { grep -q "^$1 " "$WORK/stand-bestand.txt"; }
is_asset()   { in_tag "$1" || in_bestand "$1"; }
# Lädt eine schon veröffentlichte Paketdatei und prüft sie gegen die Prüfsumme aus der Datenbank
holen() {  # <Release> <Standdatei> <Dateiname>
  local soll ist
  soll=$(awk -v f="$3" '$1 == f { print $2; exit }' "$2")
  curl -fsSL --retry 3 --retry-delay 5 --max-time 1800 -o "$WORK/old/$3" "$BASE/$1/$3" || die "$3 ließ sich nicht aus $1 laden."
  ist=$(sha256sum "$WORK/old/$3" | cut -d' ' -f1)
  [[ -n $soll && $ist == "$soll" ]] || die "$3 aus $1 hat nicht die Prüfsumme, die die Paketdatenbank nennt."
}
echo "    $(wc -l < "$WORK/stand-tag.txt") Pakete in $TAG${BESTAND:+, $(wc -l < "$WORK/stand-bestand.txt") im Bestand $BESTAND}"

# ---------------------------------------------------------------------------------------------
step "Pakete bauen"
# Je Paket: Quelltext holen und die Version bestimmen. Ist genau diese Version schon veröffentlicht,
# bleibt die vorhandene Datei (ihre Prüfsumme darf sich nicht ändern: Rechner, die sie schon geladen
# haben, bekämen sonst einen Fehler) und der Bau entfällt – wichtig bei Paketen, die lange übersetzen.
mk_env=(env PKGDEST="$WORK/new" SRCDEST="$WORK/cache/sources" BUILDDIR="$WORK/cache/build")
# Zwischenspeicher für Rust-Bausteine (MikOS Cockpit): Der Ablauf stellt ihn vor dem Bau wieder her und sichert
# ihn danach. Wird er zu groß (alte Fassungen der Bausteine sammeln sich an), beginnt er neu.
CARGO_SPEICHER=${MIKOS_CARGO_SPEICHER:-}
if [[ -n $CARGO_SPEICHER ]]; then
  install -d "$CARGO_SPEICHER"
  if (( $(du -sm "$CARGO_SPEICHER" | cut -f1) > 4000 )); then
    echo "    Zwischenspeicher für Cargo über 4 GB – wird geleert."
    find "$CARGO_SPEICHER" -mindepth 1 -delete
  fi
  chown -R builder:builder "$CARGO_SPEICHER"
  mk_env+=(MIKOS_CARGO_SPEICHER="$CARGO_SPEICHER")
fi
srcinfo_field() { awk -v k="$2" '$1 == k { print $3 }' "$1" | sed -E 's/[<>=].*//' | sort -u; }
built=()
upload=()
for d in "${dirs[@]}"; do
  name="$(basename "$d")"
  echo "--- $name"
  as_builder bash -c 'cd "$1" && makepkg --printsrcinfo' _ "$d" > "$WORK/srcinfo"
  # Bauwerkzeuge. Pakete, die übersetzt werden, brauchen außerdem ihre Laufzeit-Abhängigkeiten
  # (Bibliotheken); bei den übrigen wäre das nur Ballast (die Meta-Pakete hängen am ganzen Desktop).
  # Pakete aus fertigen Programmen (…-bin) übersetzen nichts.
  mapfile -t need < <(srcinfo_field "$WORK/srcinfo" makedepends)
  if ! grep -qE '^[[:space:]]*arch = any$' "$WORK/srcinfo" && [[ "$name" != *-bin ]]; then
    # ohne die eigenen Pakete (mikos-rettung braucht limine-mkinitcpio-hook): Die kennt Arch nicht, und gebaut wird
    # gegen keines von ihnen – ob alles zusammenpasst, zeigt die Prüfung der Vorstufe
    mapfile -t -O "${#need[@]}" need < <(srcinfo_field "$WORK/srcinfo" depends | grep -vxFf <(printf '%s\n' "${dirs[@]##*/}") || true)
  fi
  if (( ${#need[@]} )); then
    pacman -S --noconfirm --needed "${need[@]}" > "$WORK/pacman.log" 2>&1 \
      || { cat "$WORK/pacman.log"; die "Abhängigkeiten von $name ließen sich nicht installieren."; }
  fi

  # Signaturen der Quellen: die im PKGBUILD festgelegten Schlüssel holen (die Prüfung gegen deren
  # Fingerabdruck macht makepkg; woher der Schlüssel kommt, spielt dafür keine Rolle)
  while read -r key; do
    [[ -n "$key" ]] || continue
    as_builder gpg --list-keys "$key" >/dev/null 2>&1 && continue
    for ks in hkps://keys.openpgp.org hkps://keyserver.ubuntu.com hkps://keys.openpgp.org; do
      as_builder gpg --batch --keyserver "$ks" --recv-keys "$key" >/dev/null 2>&1 && break
      sleep 10
    done
    as_builder gpg --list-keys "$key" >/dev/null 2>&1 || die "$name: Schlüssel $key nicht ladbar."
  done < <(awk '$1 == "validpgpkeys" { print $3 }' "$WORK/srcinfo")

  # Feste Version (kein pkgver() im PKGBUILD): Die Paketdateien stehen schon fest, und ist alles
  # veröffentlicht, muss der Quelltext gar nicht erst geladen werden (die fertigen Programme der
  # …-bin-Pakete sind mehrere hundert MB groß).
  files=()
  if ! grep -qE '^pkgver\(\)' "$d/PKGBUILD"; then
    mapfile -t files < <(as_builder "${mk_env[@]}" bash -c 'cd "$1" && makepkg --packagelist' _ "$d" | xargs -r -n1 basename)
  fi
  fixed_published=0
  if [[ "$FORCE" != true ]] && (( ${#files[@]} )); then
    fixed_published=1
    for f in "${files[@]}"; do is_asset "$f" || fixed_published=0; done
  fi

  # Quelltext holen, vorbereiten, Version bestimmen (schreibt pkgver in den PKGBUILD)
  if (( ! fixed_published )); then
    as_builder "${mk_env[@]}" bash -c 'cd "$1" && makepkg --nobuild --nodeps --noconfirm' _ "$d" > "$WORK/makepkg.log" 2>&1 \
      || { cat "$WORK/makepkg.log"; die "Quelltext von $name ließ sich nicht vorbereiten."; }
    mapfile -t files < <(as_builder "${mk_env[@]}" bash -c 'cd "$1" && makepkg --packagelist' _ "$d" | xargs -r -n1 basename)
  fi
  (( ${#files[@]} )) || die "$name: keine Paketdatei ermittelt."

  all_published=1
  for f in "${files[@]}"; do
    # Release-Dateien dürfen nur diese Zeichen enthalten, sonst benennt GitHub sie um und pacman findet sie nicht
    [[ "$f" =~ ^[A-Za-z0-9._-]+$ ]] || die "Paketname mit unzulässigem Zeichen: $f"
    is_asset "$f" || all_published=0
  done

  if [[ "$FORCE" != true ]] && (( all_published )); then
    for f in "${files[@]}"; do
      if in_tag "$f"; then
        holen "$TAG" "$WORK/stand-tag.txt" "$f"
        echo "    unverändert: $f"
      else
        holen "$BESTAND" "$WORK/stand-bestand.txt" "$f"
        upload+=("$WORK/final/$f")
        echo "    unverändert (aus $BESTAND): $f"
      fi
      cp "$WORK/old/$f" "$WORK/final/$f"
    done
  else
    t0=$SECONDS
    # --noextract: mit dem eben vorbereiteten Quelltext weiterbauen
    as_builder "${mk_env[@]}" bash -c 'cd "$1" && makepkg --noextract --force --nodeps --clean --noconfirm' _ "$d" > "$WORK/makepkg.log" 2>&1 \
      || { tail -n 200 "$WORK/makepkg.log"; die "Bau von $name fehlgeschlagen."; }
    grep -E '^(==>|  ->)' "$WORK/makepkg.log" | tail -n 12 | sed 's/^/    /'
    for f in "${files[@]}"; do
      [[ -f "$WORK/new/$f" ]] || die "$name: erwartete Paketdatei fehlt nach dem Bau: $f"
      cp "$WORK/new/$f" "$WORK/final/$f"
      upload+=("$WORK/final/$f")
      echo "    neu:         $f   ($(( SECONDS - t0 )) s)"
    done
    if [[ $name == mikos-cockpit && -n ${GITHUB_OUTPUT:-} ]]; then echo "cockpit=ja" >> "$GITHUB_OUTPUT"; fi
  fi
  built+=("${files[@]}")
done
(( ${#built[@]} )) || die "Der Bau hat keine Pakete erzeugt."

# ---------------------------------------------------------------------------------------------
step "Stand der Quellen abgleichen"
# Quelltext, den ein PKGBUILD selbst holt (Vela, Limine-Werkzeuge), lädt makepkg zum Zeitpunkt des Baus. Kam dort
# zwischen dem Festhalten und dem Laden ein Commit dazu, ist der neuere gebaut worden – dann muss auch der neuere
# in state.txt stehen (sonst nennt die Ablage einen Commit, aus dem nicht gebaut wurde). Die Quellen aus
# sources.conf sind oben auf ihren Commit festgelegt und stimmen schon.
abgleich=0
verglichen=0
for bare in "$WORK"/cache/sources/*/; do
  [[ -f "${bare}HEAD" ]] || continue
  origin=$(git -C "$bare" -c safe.directory='*' config --get remote.origin.url 2> /dev/null || true)
  [[ -n $origin ]] || continue
  while read -r _ u b alt; do
    [[ ${u%.git} == "${origin%.git}" ]] || continue
    if [[ $b == - ]]; then ref=HEAD; else ref=""; fi
    neu=""
    for kandidat in ${ref:-"refs/heads/$b" "refs/tags/$b"}; do
      neu=$(git -C "$bare" -c safe.directory='*' rev-parse --verify -q "$kandidat" 2> /dev/null || true)
      [[ -n $neu ]] && break
    done
    [[ -n $neu ]] || { echo "    $u ($b): im geladenen Quelltext nicht gefunden – Eintrag bleibt"; continue; }
    verglichen=$((verglichen + 1))
    if [[ $neu != "$alt" ]]; then
      # nur diese eine Zeile ersetzen (Adresse, Zweig und alter Commit stehen fest und enthalten keine Sonderzeichen für sed)
      sed -i "s|^quelle $u $b $alt\$|quelle $u $b $neu|" "$WORK/state.txt"
      echo "    $u ($b): gebaut aus $neu (festgehalten war $alt) – Stand berichtigt"
      abgleich=1
    fi
  done < <(grep '^quelle ' "$WORK/state.txt")
done
(( abgleich )) || echo "    gebaut aus den festgehaltenen Commits ($verglichen von makepkg geladene Quelle(n) verglichen)"
grep '^quelle' "$WORK/state.txt" | sed 's/^/    /'

# ---------------------------------------------------------------------------------------------
step "Paketdatenbank"
( cd "$WORK/final" && repo-add -q "$DB.db.tar.zst" ./*.pkg.tar.* )
# Ein Release kann keine Verknüpfungen ablegen: mikos.db und mikos.files als echte Dateien
for x in db files; do
  rm -f "$WORK/final/$DB.$x"
  cp "$WORK/final/$DB.$x.tar.zst" "$WORK/final/$DB.$x"
done

{
  echo "Paketquelle für MikOS (auf Arch Linux). Einbinden und Hintergrund: siehe README dieses Repos."
  echo
  echo "Die Pakete unter \`pakete/\` dieses Repos (Helium, Limine-Werkzeuge) baut MikOS mit eigenen Bauanleitungen direkt aus den"
  echo "Veröffentlichungen der Hersteller; Näheres in \`pakete/README.md\`."
  echo
  echo "| Paket | Version |"
  echo "|---|---|"
  for f in "${built[@]}"; do pacman -Qp "$WORK/final/$f" | awk '{ printf "| %s | %s |\n", $1, $2 }'; done
  echo
  echo "Gebaut am $(TZ=Europe/Berlin date '+%d.%m.%Y um %H:%M Uhr')."
  echo
  echo "Lizenzen und Quelltext: Jedes Paket steht unter der Lizenz, die \`pacman -Qip <Datei>\` nennt, und bringt"
  echo "ihren Text unter \`/usr/share/licenses/<Paket>\` mit. Aus welchen Commits gebaut wurde, steht in \`state.txt\`."
  echo "Übersicht: [Lizenzen, Quellen und Marken](https://github.com/erebus04/mikos/blob/main/docs/LIZENZEN.md)."
} > "$WORK/notes.md"

# ---------------------------------------------------------------------------------------------
step "Ablage für die Vorstufe"
# Nur was in der Vorstufe neu ist, die Datenbank dazu und die Liste aller Pakete, die dort liegen sollen.
# Hochgeladen wird hier nichts: Das tut der Job mit Schreibrecht (scripts/vorstufe.sh), der vorher prüft,
# dass Dateien, Liste und Datenbank zusammenpassen.
for f in "${upload[@]}"; do cp "$f" "$WORK/ablage/"; done
cp "$WORK/final/$DB.db" "$WORK/final/$DB.files" "$WORK/state.txt" "$WORK/notes.md" "$WORK/ablage/"
( cd "$WORK/final" && find . -maxdepth 1 -name '*.pkg.tar.*' -printf '%f\n' | LC_ALL=C sort ) > "$WORK/ablage/soll.txt"
echo "    $(wc -l < "$WORK/ablage/soll.txt") Pakete sollen in $TAG liegen, ${#upload[@]} davon sind neu dort"
du -sh "$WORK/ablage" | sed 's/^/    /'
if [[ -n ${GITHUB_OUTPUT:-} ]]; then echo "ablage=$WORK/ablage" >> "$GITHUB_OUTPUT"; fi

step "Fertig"
sed 's/^/    /' "$WORK/notes.md"
