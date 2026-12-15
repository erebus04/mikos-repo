#!/usr/bin/env bash
# Probe (Zweig probe-arch): Wie folgen GTK-Programme auf Arch den Plasma-Farben? Inhalt von breeze-gtk und
# kde-gtk-config, Zeichenketten des kded-Moduls (welche Dateien es schreibt). Grundlage für den Abschied von
# Colloid-gtk-theme. Ändert nichts.
set -uo pipefail
pacman -Syu --noconfirm --needed breeze-gtk kde-gtk-config binutils xsettingsd > /tmp/p.log 2>&1 || { tail -n 20 /tmp/p.log; exit 1; }
pacman -Q breeze-gtk kde-gtk-config gtk3 gtk4 libadwaita 2>&1
echo "### Abhängigkeiten"; pacman -Qi breeze-gtk kde-gtk-config | grep -E '^(Name|Depends On|Optional Deps|Required By)'
echo "### Dateien breeze-gtk"; pacman -Ql breeze-gtk | awk '{print $2}' | grep -v '/$' | sed 's|/usr/share/themes/||' | awk -F/ '{print $1"/"$2}' | sort | uniq -c
echo "### Dateien kde-gtk-config"; pacman -Ql kde-gtk-config | awk '{print $2}' | grep -v '/$'
for t in /usr/share/themes/Breeze*; do
  echo "### $t"; ls "$t"; cat "$t/index.theme" 2> /dev/null
  for v in gtk-3.0 gtk-4.0; do
    [[ -d $t/$v ]] || continue
    echo "--- $v: $(ls "$t/$v" | paste -sd' ')"
    for f in "$t/$v"/gtk*.css; do echo "    $(basename "$f"): $(wc -c < "$f") Zeichen; import: $(grep -o '@import[^;]*' "$f" | paste -sd' ' | cut -c1-300); define-color: $(grep -c '@define-color' "$f")"; done
    grep -o '@define-color [a-z_]*' "$t/$v/gtk.css" | head -n 12 | paste -sd' '
  done
done
so=$(pacman -Ql kde-gtk-config | awk '{print $2}' | grep -E 'gtkconfig.*\.so$' | head -n 1)
echo "### Zeichenketten aus $so"
strings -n 5 "$so" | grep -iE 'css|gtk-3|gtk-4|settings\.ini|prefer-dark|color-scheme|import|xsettingsd|define-color|window_decorations|gtk-theme|ColorScheme|accent' | sort -u | head -n 120
echo "### gsettings-Schema (color-scheme)"; ls /usr/share/glib-2.0/schemas/ | grep -i 'desktop.interface\|gnome' | head
