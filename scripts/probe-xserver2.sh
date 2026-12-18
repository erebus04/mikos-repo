#!/usr/bin/env bash
# Probe (18.12.2026), zweiter Teil: X-Server und Eingabetreiber im Archiv von Arch Tag für Tag (15. bis 18.12.) –
# passten sie an jedem Tag zusammen? Wegwerf-Container, ändert nichts.
set -u
for tag in 2026/12/15 2026/12/16 2026/12/17 2026/12/18; do
  d=/tmp/s-${tag//\//}; mkdir -p "$d/db"
  printf '[options]\nArchitecture = auto\nSigLevel = Never\n[core]\nServer = https://archive.archlinux.org/repos/%s/$repo/os/$arch\n[extra]\nServer = https://archive.archlinux.org/repos/%s/$repo/os/$arch\n' "$tag" "$tag" > "$d/pacman.conf"
  echo; echo "### Archiv $tag"
  pacman --config "$d/pacman.conf" --dbpath "$d/db" -Sy > /dev/null 2>&1 || { echo "nicht abrufbar"; continue; }
  for p in xorg-server xf86-input-libinput xorg-xwayland libinput; do
    pacman --config "$d/pacman.conf" --dbpath "$d/db" -Si "$p" 2> /dev/null | awk -F' *: ' '/^Version/ {v=$2} /^Build Date/ {b=$2} /^Provides/ {pr=$2} /^Conflicts With/ {c=$2} END { printf "  %-22s %-12s gebaut %s\n      bietet: %s\n      verträgt sich nicht mit: %s\n", "'"$p"'", v, b, pr, c }'
  done
done
echo; echo "### heute auf dem Spiegel"
pacman -Sy > /dev/null 2>&1; pacman -Si xorg-server xf86-input-libinput | grep -E '^(Name|Version|Build Date)'
echo; echo "### Dateien des Archivs: alle Fassungen seit dem 15.12."
for p in xorg-server xf86-input-libinput; do
  curl -sSL "https://archive.archlinux.org/packages/${p:0:1}/$p/" | grep -oE "$p-[0-9][^\"<]*x86_64\.pkg\.tar\.zst<[^>]*>[^0-9]*[0-9A-Za-z-]+ [0-9:]+" | sed 's/<[^>]*>/ /g' | tail -n 8
done
