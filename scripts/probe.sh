#!/usr/bin/env bash
# Probe: ein Paket aus dem Quell-Repo so bauen, wie es der Paketbau tut (gegen die Pakete von
# CachyOS), und das Ergebnis untersuchen. Veröffentlicht nichts.
#   PROBE_BRANCH  Branch des Quell-Repos (sonst main)
#   PROBE_PKG     Ordner unter packages/ (sonst mikos-desktop-studio)
set -euo pipefail
BRANCH="${PROBE_BRANCH:-desktop-studio}"
PKG="${PROBE_PKG:-mikos-desktop-studio}"
step() { printf '\n==> %s\n' "$*"; }

step "CachyOS-Paketquellen (x86-64-v3)"
# shellcheck disable=SC1091
. "$(dirname "$(realpath "$0")")/lib-cachyos.sh"
add_cachyos_repos
pacman -Syu --noconfirm --needed base-devel git > /tmp/pacman.log 2>&1 || { tail -n 40 /tmp/pacman.log; exit 1; }
pacman -Q pacman rust 2>/dev/null || true

step "Quell-Repo ($BRANCH), Paket $PKG"
id builder >/dev/null 2>&1 || useradd -m builder
install -d -o builder -g builder /build /build/out
{ echo 'PACKAGER="MikOS Paketbau <noreply@github.com>"'; echo "OPTIONS+=('!debug')"; echo 'MAKEFLAGS="-j'"$(nproc)"'"'; } >> /etc/makepkg.conf
as_builder() { runuser -u builder -- "$@"; }
as_builder git clone -q --branch "$BRANCH" https://github.com/erebus04/mikos.git /build/mikos
d="/build/mikos/packages/$PKG"
as_builder bash -c 'cd "$1" && makepkg --printsrcinfo' _ "$d" > /tmp/srcinfo
mapfile -t deps < <(awk '$1 == "depends" || $1 == "makedepends" { print $3 }' /tmp/srcinfo | sed -E 's/[<>=].*//' | sort -u)
echo "    ${deps[*]}"
pacman -S --noconfirm --needed "${deps[@]}" > /tmp/pacman.log 2>&1 || { tail -n 40 /tmp/pacman.log; exit 1; }
pacman -Q rust qt6-base qt6-declarative kirigami qqc2-desktop-style 2>/dev/null | sed 's/^/    /'

step "Bauen"
t0=$SECONDS
if ! as_builder env PKGDEST=/build/out bash -c 'cd "$1" && makepkg --force --nodeps --noconfirm' _ "$d" > /tmp/build.log 2>&1; then
  tail -n 150 /tmp/build.log; echo "    BAU FEHLGESCHLAGEN nach $(( SECONDS - t0 )) s"; exit 1
fi
grep -E '^(==>|  ->)|test result|running [0-9]+ test|Selbsttest|warning: unused|^error' /tmp/build.log | tail -n 40 | sed 's/^/    /'
echo "    Bauzeit: $(( SECONDS - t0 )) s"
echo "--- Selbsttest im Bau:"; sed 's/^/    /' "$d/src/selftest.log" 2>/dev/null | head -n 40 || true

step "Paket"
pkg="$(find /build/out -name '*.pkg.tar.*' | head -n 1)"
ls -la /build/out | sed 's/^/    /'
pacman -Qip "$pkg" | grep -E '^(Name|Version|Depends On|Installed Size)' | sed 's/^/    /'
pacman -Qlp "$pkg" | awk '{print $2}' | grep -v '/$' | sed 's/^/    /'

step "Installieren, Oberfläche ohne Bildschirm starten, Bildschirmfotos"
pacman -U --noconfirm "$pkg" > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
pacman -S --noconfirm --needed ttf-dejavu > /dev/null 2>&1 || true
ldd /usr/bin/desktop-studio | grep -c 'not found' | sed 's/^/    fehlende Bibliotheken: /' || true
ldd /usr/bin/desktop-studio | grep -iE 'Qt6|KF6|kirigami' | awk '{print "    " $1}' | sort | tr '\n' ' '; echo
desktop-studio --version
# Ein nachgestelltes MikOS-System mit einer Abweichung (Farbschema), damit die Übersicht etwas zeigt
T=/build/sys; install -d -o builder -g builder "$T" "$T/shots" "$T/run"; chmod 700 "$T/run"
as_builder bash -c '
  T=$1; C=$T/home/.config; mkdir -p $C/kdedefaults $C/Kvantum $C/gtk-3.0
  printf "[KDE]\nLookAndFeelPackage=org.mikos.desktop\n[General]\nColorScheme=BreezeLight\n" > $C/kdeglobals
  printf "[General]\nColorScheme=ColloidDarkNord\n[Icons]\nTheme=Colloid-Nord-Dark\n[KDE]\nwidgetStyle=kvantum\n" > $C/kdedefaults/kdeglobals
  printf "[Theme]\nname=Colloid-dark-nord\n" > $C/kdedefaults/plasmarc
  printf "[Mouse]\ncursorTheme=Colloid-cursors\n" > $C/kdedefaults/kcminputrc
  printf "[org.kde.kdecoration2]\nlibrary=org.kde.kwin.aurorae\ntheme=kwin4_decoration_qml_plastik\n" > $C/kdedefaults/kwinrc
  printf "[General]\ntheme=ColloidNordDark\n" > $C/Kvantum/kvantum.kvconfig
' _ "$T"
run_app() { as_builder env HOME="$T/home" XDG_RUNTIME_DIR="$T/run" DESKTOP_STUDIO_DEFAULTS=/build/mikos/branding/defaults.conf "$@"; }
echo "--- desktop-studio --print:"
run_app desktop-studio --print | sed 's/^/    /'
echo "--- desktop-studio --selftest (mit Bildschirmfotos):"
rc=0
run_app env QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software DESKTOP_STUDIO_SHOTS="$T/shots" \
  timeout 120 desktop-studio --selftest > /tmp/selftest.log 2>&1 || rc=$?
sed 's/^/    /' /tmp/selftest.log | head -n 60
echo "    Rückgabewert: $rc"
ls -la "$T/shots" | sed 's/^/    /'
for f in "$T"/shots/*.png; do
  [[ -f "$f" ]] || continue
  echo "-----BEGIN $(basename "$f")-----"
  base64 -w 160 "$f"
  echo "-----END $(basename "$f")-----"
done
exit "$rc"
