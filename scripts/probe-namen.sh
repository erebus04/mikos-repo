#!/usr/bin/env bash
# Probe (Zweig probe-arch): Unter welchen Namen liefert Breeze seine Symbole und Mauszeiger? Grundlage für
# das eigene Thema von MikOS (welche Namen Plasma abfragt). Ändert nichts.
set -uo pipefail
pacman -Syu --noconfirm --needed breeze-icons breeze kiconthemes > /tmp/p.log 2>&1 || { tail -n 20 /tmp/p.log; exit 1; }
cd /usr/share/icons/breeze-dark || exit 1
sed -n '1,12p' index.theme | cut -c1-300
grep -E '^\[|^(Size|MinSize|MaxSize|Context|Type|Scale)=' index.theme | paste -sd' ' | sed 's/ \[/\n[/g' | head -n 80
for d in status/16 status/22 status/24 status/32 status/64 actions/16 actions/22 actions/32 mimetypes/16 mimetypes/64 emblems/16 emblems/22 devices/16 devices/22 devices/64 preferences/32 places/16 places/22 places/64 categories/32 applets/64; do
  [[ -d $d ]] || { echo "### $d fehlt"; continue; }
  echo "### $d: $(find "$d" -maxdepth 1 -name '*.svg' -type f | wc -l) Dateien, $(find "$d" -maxdepth 1 -name '*.svg' -type l | wc -l) Verweise"
  case $d in
    actions/16|actions/32|status/24|status/32|mimetypes/16|places/16|places/22|devices/16) ;;   # nur zählen
    *) find "$d" -maxdepth 1 -name '*.svg' -printf '%f\n' | sed 's/\.svg$//' | sort | paste -sd' ' ;;
  esac
done
echo "### Beispiel einer Datei"; head -c 900 status/22/network-wireless-connected-50.svg; echo
echo "### Mauszeiger breeze_cursors"
ls /usr/share/icons/breeze_cursors/ | paste -sd' '; cat /usr/share/icons/breeze_cursors/index.theme 2> /dev/null | head -n 8
cd /usr/share/icons/breeze_cursors/cursors && for f in *; do [[ -L $f ]] && echo "$f->$(readlink "$f")" || echo "$f"; done | paste -sd' '
ls /usr/share/icons/breeze_cursors/cursors_scalable 2> /dev/null | head -n 5; ls /usr/share/icons/breeze_cursors/cursors_scalable/default 2> /dev/null; cat /usr/share/icons/breeze_cursors/cursors_scalable/default/metadata.json 2> /dev/null | head -n 20
cat /usr/share/icons/breeze_cursors/cursors_scalable/wait/metadata.json 2> /dev/null | head -c 600
