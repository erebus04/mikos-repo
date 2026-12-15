#!/usr/bin/env bash
# Probe (Zweig probe-arch): bereitet das ISO-Profil von MikOS vor (iso/lib/prepare-profile.sh) und prüft es, ohne
# ein ISO zu bauen: Signalton weg, Paketquelle [mikos] eingebunden, alle Pakete auflösbar, Zuwachs an Größe.
set -uo pipefail
pacman -Syu --noconfirm --needed archiso git > /tmp/p.log 2>&1 || { tail -n 20 /tmp/p.log; exit 1; }
git clone -q --depth 1 -b "${PROBE_BRANCH:-main}" https://github.com/erebus04/mikos.git /mikos || exit 1
git -C /mikos log --oneline -1
bash /mikos/iso/lib/prepare-profile.sh /usr/share/archiso/configs/releng /tmp/profil /mikos || exit 1
echo "### Signalton"; grep -rnE 'beep|play|Signalton' /tmp/profil/efiboot/loader/loader.conf /tmp/profil/grub/grub.cfg
echo "### pacman.conf (Ende)"; tail -n 5 /tmp/profil/pacman.conf
echo "### Autostart liveuser"; ls /tmp/profil/airootfs/home/liveuser/.config/autostart/
mapfile -t pk < <(grep -v '^#' /tmp/profil/packages.x86_64 | sed 's/#.*//' | tr -d ' ' | grep .)
echo "### Pakete: ${#pk[@]}"
pacman --config /tmp/profil/pacman.conf -Sy > /dev/null 2>&1
pacman --config /tmp/profil/pacman.conf -Sp --print-format '%n %s' "${pk[@]}" > /tmp/alle.txt 2> /tmp/fehler.txt || { cat /tmp/fehler.txt; exit 1; }
alt=( $(grep -v '^mikos-\|^breeze-gtk$\|^kde-gtk-config$' <<< "$(printf '%s\n' "${pk[@]}")") )
pacman --config /tmp/profil/pacman.conf -Sp --print-format '%n %s' "${alt[@]}" > /tmp/ohne.txt 2>/dev/null
awk '{s+=$2} END {printf "Installationsgröße mit MikOS-Paketen: %d Pakete, %.0f MiB (Download)\n", NR, s/1048576}' /tmp/alle.txt
awk '{s+=$2} END {printf "ohne:                                 %d Pakete, %.0f MiB (Download)\n", NR, s/1048576}' /tmp/ohne.txt
echo "### neu hinzu"; comm -13 <(cut -d' ' -f1 /tmp/ohne.txt | sort) <(sort /tmp/alle.txt | awk '{print $1, int($2/1024) " KiB"}' | sort) | sort -k2 -n -r | head -n 40
