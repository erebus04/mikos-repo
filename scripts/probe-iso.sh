#!/usr/bin/env bash
# Probe (Zweig probe-arch): Wo piepen die Bootmenüs des Profils releng von archiso, und wie sind sie aufgebaut?
# Grundlage für das MikOS-ISO (Piepton aus). Ändert nichts.
set -uo pipefail
pacman -Syu --noconfirm --needed archiso > /tmp/p.log 2>&1 || { tail -n 20 /tmp/p.log; exit 1; }
pacman -Q archiso
r=/usr/share/archiso/configs/releng
grep -n "bootmodes" "$r/profiledef.sh"
echo "### Fundstellen beep/play/Ton"
grep -rniE "beep|^\s*play|speaker|tone" "$r/efiboot" "$r/grub" "$r/syslinux" 2>/dev/null
echo "### Dateien"; find "$r/efiboot" "$r/grub" "$r/syslinux" -type f | sort
for f in "$r"/efiboot/loader/loader.conf "$r"/grub/grub.cfg; do echo "### $f"; sed -n 1,40p "$f"; done
echo "### pacman.conf (Ende)"; tail -n 25 "$r/pacman.conf"
