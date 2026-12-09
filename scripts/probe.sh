#!/usr/bin/env bash
# Probe: Vela aus dem Entwicklungs-Branch des Quell-Repos bauen, so wie es der Paketbau tun soll
# (gegen die Pakete von CachyOS), und das Ergebnis untersuchen. Veröffentlicht nichts.
set -euo pipefail
BRANCH="${PROBE_BRANCH:-vela-paket}"
CACHYOS_KEY=F3B607488DB35A47
step() { printf '\n==> %s\n' "$*"; }

step "Rechner"
nproc; free -g | sed -n 2p; df -h / | tail -1
/lib/ld-linux-x86-64.so.2 --help | grep -E 'x86-64-v[234]' || true

step "CachyOS-Paketquellen (x86-64-v3)"
pacman-key --init
for try in 1 2 3 4; do
  pacman-key --recv-keys "$CACHYOS_KEY" --keyserver keyserver.ubuntu.com && break
  sleep 20
done
pacman-key --lsign-key "$CACHYOS_KEY"
sed -i 's/^Architecture = auto$/Architecture = x86_64 x86_64_v3/' /etc/pacman.conf
grep -n '^Architecture' /etc/pacman.conf
sed -i '/^\[core\]$/i[cachyos-v3]\nServer = https://mirror.cachyos.org/repo/x86_64_v3/$repo\n\n[cachyos-core-v3]\nServer = https://mirror.cachyos.org/repo/x86_64_v3/$repo\n\n[cachyos-extra-v3]\nServer = https://mirror.cachyos.org/repo/x86_64_v3/$repo\n\n[cachyos]\nServer = https://mirror.cachyos.org/repo/x86_64/$repo\n' /etc/pacman.conf
pacman -Syu --noconfirm --needed base-devel git
pacman -Q pacman glibc gcc

step "Woher kommen die Abhängigkeiten"
for p in qt6-base qt6-declarative wlroots0.20 layer-shell-qt xdg-terminal-exec shaderc mesa; do
  pacman -Si "$p" 2>/dev/null | awk -F': ' '/^Repository/ {r=$2} /^Version/ {v=$2} END {printf "    %-20s %-22s %s\n", "'"$p"'", v, r}' || echo "    $p FEHLT"
done

step "Qt-Stand ohne pacman ermitteln (so wie es die Quellen-Prüfung tun soll)"
for r in cachyos-v3 cachyos-core-v3 cachyos-extra-v3; do
  curl -fsSL "https://mirror.cachyos.org/repo/x86_64_v3/$r/$r.db" -o "/tmp/$r.db"
  printf '    %-18s %s  %s\n' "$r" "$(file -b "/tmp/$r.db" | cut -c1-40)" "$(tar -tf "/tmp/$r.db" | grep -E '^qt6-base-[0-9][^/]*/$' | tr -d / || true)"
done

step "Quell-Repo ($BRANCH)"
id builder >/dev/null 2>&1 || useradd -m builder
install -d -o builder -g builder /build /build/out
{ echo 'PACKAGER="MikOS Paketbau <noreply@github.com>"'; echo "OPTIONS+=('!debug')"; echo 'MAKEFLAGS="-j'"$(nproc)"'"'; } >> /etc/makepkg.conf
as_builder() { runuser -u builder -- "$@"; }
as_builder git clone -q --branch "$BRANCH" https://github.com/erebus04/mikos.git /build/mikos
d=/build/mikos/packages/mikos-vela
as_builder bash -c 'cd "$1" && makepkg --printsrcinfo' _ "$d" > /tmp/srcinfo
mapfile -t deps < <(awk '$1 == "depends" || $1 == "makedepends" { print $3 }' /tmp/srcinfo | sed -E 's/[<>=].*//' | sort -u)
echo "    ${deps[*]}"
pacman -S --noconfirm --needed "${deps[@]}"

step "Bauen"
t0=$SECONDS
as_builder env PKGDEST=/build/out bash -c 'cd "$1" && makepkg --force --nodeps --noconfirm' _ "$d" 2>&1 | tee /tmp/build.log | grep -vE '^\[ *[0-9]+%\]|^\[[0-9]+/[0-9]+\]' | tail -n 150
echo "    Bauzeit: $(( (SECONDS - t0) / 60 )) Minuten"
grep -ciE 'warning' /tmp/build.log | sed 's/^/    Warnungen im Bau: /' || true

step "Paket"
pkg="$(find /build/out -name '*.pkg.tar.*' | head -n 1)"
ls -la /build/out
pacman -Qip "$pkg"
pacman -Qlp "$pkg" | awk '{print $2}' | sed 's|^/||' | grep -vE '/$' > /tmp/files
echo "    Besitzer der Dateien im Paket (soll nur root/root sein):"; bsdtar -tvf "$pkg" | awk '{print $3"/"$4}' | sort | uniq -c | sed 's/^/    /'
echo "    Übersetzungen im Bau:"; find "$d/src/build" -name '*.qm' -printf '    %8s  %f\n' | sort -k2
grep -iE "translation\(s\)" /tmp/build.log | grep -i "_de" | sed 's/^/    /' | head -n 10 || true
wc -l < /tmp/files | sed 's/^/    Dateien: /'
grep -E '^(usr/bin/|usr/lib/vela/[^/]*$|usr/share/(wayland-sessions|libalpm|doc|applications|xdg-desktop-portal)/|usr/lib/systemd/|usr/lib/udev|usr/lib/modules-load|etc/)' /tmp/files | sed 's/^/    /' || true
echo "    sonstige Ordner:"; sed -E 's|^((usr/share/[^/]+)\|(usr/[^/]+)\|([^/]+))/.*|\1|' /tmp/files | sort | uniq -c | sed 's/^/    /'

step "Installieren und prüfen"
pacman -U --noconfirm "$pkg"
cat /usr/share/doc/mikos-vela/STAND
cat /usr/share/wayland-sessions/vela.desktop
tail -n 4 /usr/bin/vela-session
/usr/lib/vela/vela-cpu-check && echo "    CPU-Prüfung: in Ordnung"
for b in vela-compositor vela-shell vela-settings vela-files; do
  f="/usr/bin/$b"; [[ -x "$f" ]] || { echo "    $b fehlt in /usr/bin"; continue; }
  miss="$(ldd "$f" | grep -c 'not found' || true)"
  priv="$(objdump -p "$f" | grep -oE 'Qt_[0-9._]+PRIVATE_API' | sort -u | tr '\n' ' ' || true)"
  de="$( { strings -a "$f"; strings -a -eb "$f"; strings -a -el "$f"; } | grep -c '_de\.qm' || true)"
  printf '    %-16s fehlende Bibliotheken: %s   Qt intern: %s   de.qm-Verweise: %s\n' "$b" "$miss" "${priv:--}" "$de"
done
echo "--- Programme unter /usr/lib/vela:"
for f in /usr/lib/vela/vela-*; do
  file -b "$f" | grep -q ELF || continue
  printf '    %-24s fehlende Bibliotheken: %s\n' "$(basename "$f")" "$(ldd "$f" | grep -c 'not found' || true)"
done
echo "--- Qt installiert: $(pacman -Q qt6-base)  aus: $(pacman -Qi qt6-base | awk -F': ' '/^Packager/ {print $2}')"
echo "--- Hinweis-Skript (Qt gleich):"; /usr/lib/vela/mikos-vela-qt-hinweis; echo "    rc=$?"
echo "--- Sprache der Einstellungen (ohne Bildschirm):"
LANG=de_DE.UTF-8 QT_QPA_PLATFORM=offscreen timeout 20 /usr/bin/vela-settings --help 2>&1 | head -n 15 || true
echo "--- namcap:"
pacman -S --noconfirm --needed namcap >/dev/null 2>&1 && namcap "$pkg" 2>&1 | head -n 40 || true
