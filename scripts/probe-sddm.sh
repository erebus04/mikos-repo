#!/usr/bin/env bash
# Probe: das veröffentlichte Paket mikos-sddm installieren und den Anmeldebildschirm im
# Testmodus von SDDM ohne Bildschirm laden. Zeigt, ob dem Theme im Paket Dateien fehlen.
set -euo pipefail
step() { printf '\n==> %s\n' "$*"; }

step "Paketquellen"
# shellcheck disable=SC1091
. "$(dirname "$(realpath "$0")")/lib-cachyos.sh"
add_cachyos_repos
printf '\n[mikos]\nSigLevel = Optional TrustAll\nServer = https://github.com/erebus04/mikos-repo/releases/download/x86_64\n' >> /etc/pacman.conf
pacman -Syu --noconfirm > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }

step "Installieren"
pacman -S --noconfirm --needed sddm mikos-sddm ttf-dejavu > /tmp/pacman.log 2>&1 || { tail -n 40 /tmp/pacman.log; exit 1; }
pacman -Q sddm mikos-sddm mikos-icons qt6-base | sed 's/^/    /'
T=/usr/share/sddm/themes/silent
echo "    Dateien im Theme: $(find "$T" -type f | wc -l)"
ls "$T" | tr '\n' ' '; echo
ls "$T/backgrounds" "$T/configs" | tr '\n' ' '; echo
grep -n '^ConfigFile' "$T/metadata.desktop"
cat /etc/sddm.conf.d/zz-mikos.conf | sed 's/^/    /'

step "Anmeldebildschirm im Testmodus laden (20 Sekunden)"
id tester >/dev/null 2>&1 || useradd -m tester
rc=0
runuser -u tester -- env QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
  QML2_IMPORT_PATH="$T/components/" QT_IM_MODULE=qtvirtualkeyboard \
  timeout 20 sddm-greeter-qt6 --test-mode --theme "$T" > /tmp/greeter.log 2>&1 || rc=$?
echo "    Rückgabewert: $rc  (124 = lief bis zum Abbruch nach 20 Sekunden, also geladen)"
sed 's/^/    /' /tmp/greeter.log | head -n 80
echo "--- Meldungen mit Fehlern:"
grep -inE 'error|cannot|not found|unavailable|failed|is not a type|no such' /tmp/greeter.log | sed 's/^/    /' | head -n 40 || echo "    keine"
