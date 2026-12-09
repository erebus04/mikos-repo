#!/usr/bin/env bash
# Baut das MikOS-ISO und veröffentlicht es im Release "iso" dieses Repos. Läuft im GitHub-Bau in
# einem Arch-Linux-Container mit erweiterten Rechten (mkarchiso braucht sie), als root.
# Der eigentliche Bau ist iso/build.sh aus dem Quell-Repo – dasselbe Skript wie beim Bau von Hand.
#
# Umgebung: GITHUB_REPOSITORY, GH_TOKEN (Schreibrecht auf Releases), GITHUB_SHA, GITHUB_WORKSPACE
set -euo pipefail

ROOT="$(cd "$(dirname "$(realpath "$0")")/.." && pwd)"
: "${GITHUB_REPOSITORY:?}" "${GH_TOKEN:?}" "${GITHUB_SHA:?}" "${GITHUB_WORKSPACE:?}"
# shellcheck disable=SC1091
. "$ROOT/iso.conf"
TAG=iso
R=(-R "$GITHUB_REPOSITORY")
PART_SIZE=1900M        # GitHub nimmt je Datei eines Release höchstens 2 GiB an
CACHYOS_KEY=F3B607488DB35A47

step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'FEHLER: %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------------------------
step "Platz schaffen"
# Die Bau-Rechner von GitHub bringen viel vorinstallierte Software mit, die hier niemand braucht.
# Ihre Ordner sind unter /hostjunk eingehängt (siehe iso.yml); leeren gibt rund 25 GB frei.
df -h "$GITHUB_WORKSPACE" | sed 's/^/    /'
for d in /hostjunk/*/; do
  [[ -d "$d" ]] && find "$d" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true
done
df -h "$GITHUB_WORKSPACE" | sed 's/^/    /'

# ---------------------------------------------------------------------------------------------
step "CachyOS-Paketquelle und Bauwerkzeuge"
# Wie im Bauablauf von CachyOS selbst: Schlüssel bekannt machen, Paketquelle vor [core] eintragen.
pacman-key --init
ok=0
for try in 1 2 3 4; do
  if pacman-key --recv-keys "$CACHYOS_KEY" --keyserver keyserver.ubuntu.com; then ok=1; break; fi
  echo "    Schlüsselserver antwortet nicht (Versuch $try), neuer Versuch in 20 Sekunden"; sleep 20
done
(( ok )) || die "Der Schlüssel von CachyOS ließ sich nicht laden."
pacman-key --lsign-key "$CACHYOS_KEY"
grep -q '^\[cachyos\]' /etc/pacman.conf \
  || sed -i '/^\[core\]$/i[cachyos]\nServer = https://mirror.cachyos.org/repo/$arch/$repo\n' /etc/pacman.conf
pacman -Syu --noconfirm --needed archiso cachyos-keyring mkinitcpio-archiso squashfs-tools grub \
  git github-cli sudo python-ruamel-yaml curl libarchive

id builder >/dev/null 2>&1 || useradd -m builder
echo "builder ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/builder
chmod 440 /etc/sudoers.d/builder

# ---------------------------------------------------------------------------------------------
step "ISO bauen"
src="$GITHUB_WORKSPACE/MikOS"
install -d -o builder -g builder "$GITHUB_WORKSPACE"
sudo -H -u builder git clone -q --branch "$ISO_SOURCE_BRANCH" "$ISO_SOURCE_URL" "$src"
echo "    Quell-Stand: $(sudo -H -u builder git -C "$src" log -1 --format='%h %s' | cut -c1-90)"
sudo -H -u builder env MIKOS_ISO_NEED_GB=12 bash "$src/iso/build.sh"

out="$src/iso/out"
iso="$(find "$out" -maxdepth 1 -name 'mikos-*.iso' -printf '%f\n' | sort | tail -n 1)"
[[ -n "$iso" ]] || die "Der Bau hat kein ISO erzeugt."
cd "$out"
size=$(stat -c %s "$iso")
sum="$(sha256sum "$iso" | cut -d' ' -f1)"
echo "    $iso: $(( size / 1024 / 1024 )) MiB, sha256 $sum"

# ---------------------------------------------------------------------------------------------
step "Für die Ablage vorbereiten"
files=()
if (( size >= 2000 * 1024 * 1024 )); then
  split -b "$PART_SIZE" -d -a 1 --numeric-suffixes=1 "$iso" "$iso.part"
  mapfile -t files < <(find . -maxdepth 1 -name "$iso.part*" -printf '%f\n' | sort)
  echo "    geteilt in ${#files[@]} Teile: ${files[*]}"
  # Probe: zusammengesetzt muss wieder dieselbe Prüfsumme herauskommen
  [[ "$(cat "${files[@]}" | sha256sum | cut -d' ' -f1)" == "$sum" ]] || die "Die Teile ergeben nicht das ISO."
else
  files=("$iso")
fi
printf '%s  %s\n' "$sum" "$iso" > "$iso.sha256"
pkgs="${iso%.iso}.pkgs.txt"
bash "$ROOT/scripts/iso-state.sh" > iso-state.txt

{
  echo "Live- und Installationsmedium von MikOS, gebaut am $(TZ=Europe/Berlin date '+%d.%m.%Y um %H:%M Uhr')."
  echo
  echo "| | |"
  echo "|---|---|"
  echo "| Datei | \`$iso\` |"
  echo "| Größe | $(( size / 1024 / 1024 )) MiB |"
  echo "| SHA-256 | \`$sum\` |"
  echo
  if (( ${#files[@]} > 1 )); then
    echo "GitHub nimmt je Datei höchstens 2 GiB an, deshalb liegt das ISO in ${#files[@]} Teilen hier."
    echo "Alle Teile in denselben Ordner laden und zusammensetzen:"
    echo
    echo "**Windows** (Eingabeaufforderung im Download-Ordner):"
    echo '```'
    printf 'copy /b %s %s\n' "$(IFS=+; echo "${files[*]}")" "$iso"
    echo "certutil -hashfile $iso SHA256"
    echo '```'
    echo "**Linux:**"
    echo '```'
    echo "cat ${files[*]} > $iso"
    echo "sha256sum -c $iso.sha256"
    echo '```'
    echo "Die Prüfsumme muss mit der oben übereinstimmen. Die Teile können danach gelöscht werden."
  else
    echo "Prüfen unter Linux: \`sha256sum -c $iso.sha256\`, unter Windows: \`certutil -hashfile $iso SHA256\`."
  fi
  echo
  echo "Testen und Installieren: siehe [iso/README.md](https://github.com/erebus04/mikos/blob/main/iso/README.md)."
  echo
  echo "**Lizenzen und Quelltext:** Das ISO besteht aus Paketen von Arch Linux und CachyOS und den MikOS-Paketen,"
  echo "jedes unter seiner eigenen Lizenz; die Liste mit Versionen ist die Datei \`.pkgs.txt\`. Enthalten ist auch"
  echo "unfreie Firmware und Treiberteile für die Unterstützung von Hardware. Wo der Quelltext liegt und wie man"
  echo "ihn anfordert: [Lizenzen, Quellen und Marken](https://github.com/erebus04/mikos/blob/main/docs/LIZENZEN.md)."
  echo "MikOS ist ein privates Projekt, ohne Gewährleistung, und steht in keiner Verbindung zu Arch Linux oder CachyOS."
} > notes.md

# ---------------------------------------------------------------------------------------------
step "Veröffentlichen"
old=()
if gh release view "$TAG" "${R[@]}" >/dev/null 2>&1; then
  mapfile -t old < <(gh release view "$TAG" "${R[@]}" --json assets --jq '.assets[].name')
else
  # Die Marke "iso" gibt es im Repo bereits. Eine neue darf der Bau nicht in jedem Fall anlegen:
  # GitHub verweigert das, wenn sich seit dem Start des Laufs die Bauabläufe geändert haben.
  gh release create "$TAG" "${R[@]}" --latest=false --title "MikOS-ISO" --notes "Wird gerade zum ersten Mal befüllt."
fi
upload=("${files[@]}" "$iso.sha256")
[[ -f "$pkgs" ]] && upload+=("$pkgs")
gh release upload "$TAG" "${R[@]}" --clobber "${upload[@]}"
# Ältere ISOs entfernen: es liegt immer genau eines hier
for a in "${old[@]}"; do
  keep=0
  for u in "${upload[@]}" iso-state.txt; do [[ "$a" == "$u" ]] && keep=1; done
  (( keep )) || { gh release delete-asset "$TAG" "$a" "${R[@]}" --yes; echo "    entfernt: $a"; }
done
gh release upload "$TAG" "${R[@]}" --clobber iso-state.txt
gh release edit "$TAG" "${R[@]}" --title "MikOS-ISO vom $(TZ=Europe/Berlin date '+%d.%m.%Y')" --notes-file notes.md

step "Fertig"
sed 's/^/    /' notes.md
