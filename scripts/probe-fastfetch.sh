#!/usr/bin/env bash
# Probe: die Terminal-Begrüßung (fastfetch) mit der MikOS-Einstellung in mehreren Spielarten
# ausgeben, Farbcodes sichtbar. Zum Nachsehen, wenn die Prüfung in test-repo.sh etwas meldet.
set -uo pipefail
step() { printf '\n==> %s\n' "$*"; }
. "$(dirname "$(realpath "$0")")/lib-cachyos.sh"
add_cachyos_repos
printf '\n[mikos]\nSigLevel = Optional TrustAll\nServer = https://github.com/erebus04/mikos-repo/releases/download/x86_64\n' >> /etc/pacman.conf
pacman -Syu --noconfirm > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
pacman -S --noconfirm --needed fastfetch > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
pacman -Sdd --noconfirm mikos-settings > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
pacman -Q fastfetch mikos-settings | sed 's/^/    /'
cat /etc/xdg/fastfetch/config.jsonc | sed 's/^/    /'
zeige() { cat -v | cut -c1-260 | head -n "${1:-45}" | sed 's/^/    /'; }

step "1. im Pseudo-Terminal, wie in einer Konsole"
timeout 60 script -qec "fastfetch --show-errors" /dev/null 2>&1 | tr -d '\r' | zeige 60; echo "    Rückgabewert: ${PIPESTATUS[0]}"
step "2. ohne Terminal, Farben erzwungen"
timeout 60 fastfetch --pipe false --show-errors 2>&1 | zeige 60; echo "    Rückgabewert: ${PIPESTATUS[0]}"
step "3. ohne Logo, Farben erzwungen"
timeout 60 fastfetch --pipe false --logo none 2>&1 | zeige 12; echo "    Rückgabewert: ${PIPESTATUS[0]}"
step "4. Vergleich: ohne Einstellung, eingebautes CachyOS-Logo"
timeout 60 fastfetch --pipe false --config none --logo cachyos 2>&1 | zeige 30; echo "    Rückgabewert: ${PIPESTATUS[0]}"
step "5. Vergleich: ohne Einstellung, MikOS-Logo aus der Datei"
timeout 60 fastfetch --pipe false --config none --logo /usr/share/mikos/fastfetch/logo.txt 2>&1 | zeige 30; echo "    Rückgabewert: ${PIPESTATUS[0]}"
step "6. nur Text"
timeout 60 fastfetch --pipe 2>&1 | zeige 40
