#!/usr/bin/env bash
# Probe (Zweig probe-arch): Wie sind der Plasma-Stil "default" (Breeze), das Global Theme Breeze Dunkel und das
# Farbschema BreezeDark auf Arch aufgebaut? Grundlage für den eigenen Plasma-Stil und die Farbschemas von MikOS. Ändert nichts.
set -uo pipefail
pacman -Syu --noconfirm --needed libplasma breeze plasma-workspace kwin > /tmp/p.log 2>&1 || { tail -n 20 /tmp/p.log; exit 1; }
d=/usr/share/plasma/desktoptheme/default
echo "### Paket"; pacman -Qo "$d" 2>&1; pacman -Q libplasma breeze plasma-workspace kwin qt6-base
echo "### Dateien"; (cd "$d" && find . -type f -printf '%p %s\n' | sort | paste -sd' ')
echo "### andere Stile"; ls /usr/share/plasma/desktoptheme/
for f in metadata.json plasmarc colors; do echo "### $f"; cat "$d/$f" 2> /dev/null | head -n 60; done
for f in widgets/panel-background opaque/widgets/panel-background translucent/widgets/panel-background solid/widgets/panel-background \
         dialogs/background opaque/dialogs/background translucent/dialogs/background solid/dialogs/background widgets/tooltip opaque/widgets/tooltip translucent/widgets/tooltip widgets/background translucent/widgets/background; do
  for e in svgz svg; do
    [[ -f $d/$f.$e ]] || continue
    if [[ $e == svgz ]]; then zcat "$d/$f.$e" > /tmp/x.svg; else cp "$d/$f.$e" /tmp/x.svg; fi
    echo "### $f.$e: $(wc -c < /tmp/x.svg) Zeichen; Klassen: $(grep -o 'ColorScheme-[A-Za-z]*' /tmp/x.svg | sort | uniq -c | paste -sd' '); Deckkraft: $(grep -o 'opacity[:=]"\?[0-9.]*' /tmp/x.svg | sort | uniq -c | paste -sd' '); Kennungen: $(grep -o 'id="[a-z-]*"' /tmp/x.svg | sort -u | paste -sd' ' | cut -c1-600)"
  done
done
echo "### opaque/widgets/panel-background ganz"; zcat "$d/opaque/widgets/panel-background.svgz" 2> /dev/null | head -c 6000; echo
echo "### Global Theme Breeze Dunkel"; cat /usr/share/plasma/look-and-feel/org.kde.breezedark.desktop/contents/defaults
echo "### Global Theme Breeze"; cat /usr/share/plasma/look-and-feel/org.kde.breeze.desktop/contents/defaults
echo "### Stile"; ls /usr/lib/qt6/plugins/styles/ /usr/lib/qt6/plugins/org.kde.kdecoration* 2>&1
echo "### BreezeDark.colors"; cat /usr/share/color-schemes/BreezeDark.colors
echo "### BreezeLight.colors (Abschnitte)"; grep -c . /usr/share/color-schemes/BreezeLight.colors; grep '^\[' /usr/share/color-schemes/BreezeLight.colors | paste -sd' '
echo "### Werkzeuge"; ls /usr/bin/plasma-apply-* /usr/bin/kvantummanager 2>&1 | paste -sd' '
