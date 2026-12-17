#!/usr/bin/env bash
# Probe (veröffentlicht nichts): Was bringt limine-mkinitcpio-hook mit, um aus einem nur lesbaren Snapshot zu starten?
set -uo pipefail
printf '\n[mikos]\nSigLevel = Optional TrustAll\nServer = https://github.com/erebus04/mikos-repo/releases/download/x86_64\n' >> /etc/pacman.conf
pacman -Syu --noconfirm --needed limine-mkinitcpio-hook limine-snapper-sync mkinitcpio > /tmp/pacman.log 2>&1 || { tail -n 20 /tmp/pacman.log; exit 1; }
echo "==> Dateien"
pacman -Qlq limine-mkinitcpio-hook limine-snapper-sync | grep -v '/$' | sed 's/^/    /'
for f in /usr/lib/initcpio/install/sd-btrfs-overlayfs /usr/lib/initcpio/install/btrfs-overlayfs /usr/lib/initcpio/hooks/btrfs-overlayfs; do
  echo "==> $f"; [[ -f $f ]] && sed 's/^/    | /' "$f" || echo "    fehlt"
done
echo "==> weitere Dateien mit overlay im Namen oder Inhalt"
grep -rl -i overlay $(pacman -Qlq limine-mkinitcpio-hook limine-snapper-sync | grep -v '/$') 2> /dev/null | sed 's/^/    /'
for f in $(pacman -Qlq limine-mkinitcpio-hook limine-snapper-sync | grep -E 'overlay.*\.(service|sh)$|/systemd/.*overlay'); do
  echo "==> $f"; sed 's/^/    | /' "$f" | head -n 80
done
echo "==> Hinweise in den Einstellungsdateien"
grep -n -i -B2 -A6 'overlay\|read-only\|readonly' /etc/limine-snapper-sync.conf /etc/limine-entry-tool.conf /etc/default/limine 2> /dev/null | head -n 80 | sed 's/^/    /'
echo "==> mkinitcpio -H"
mkinitcpio -H sd-btrfs-overlayfs 2>&1 | sed 's/^/    /'; mkinitcpio -H btrfs-overlayfs 2>&1 | sed 's/^/    /'
echo "==> Sperre von limine-snapper-sync für pacman"
for f in /usr/share/libalpm/hooks/10-limine-snapper-lock.hook /usr/share/libalpm/scripts/limine-snapper-lock; do
  echo "--- $f"; [[ -f $f ]] && sed 's/^/    | /' "$f" || echo "    fehlt"
done
