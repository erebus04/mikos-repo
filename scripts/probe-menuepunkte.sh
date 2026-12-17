#!/usr/bin/env bash
# Probe (17.12.2026): Mike sieht im Startmenü „Vulkan Cube“ und „Vulkan Cube PP“ und in Dolphin im Rechtsklick-Menü
# einen englischen Punkt „Open folder with“. Woher kommen sie, wie heißen die Dateien, gibt es eine Übersetzung?
# Installiert nur in diesem Wegwerf-Container; NoExtract fällt weg, damit die Übersetzungen da sind.
set -u
zeige() { echo; echo "### $*"; }
sed -i '/^NoExtract/d' /etc/pacman.conf
pacman -Sy --noconfirm --needed vulkan-tools dolphin kio kio-extras gettext > /dev/null 2>&1 || { echo "Pakete ließen sich nicht installieren"; exit 1; }
zeige "Menüeinträge von vulkan-tools"
pacman -Ql vulkan-tools | grep -E 'applications|/usr/bin/'
for f in $(pacman -Qlq vulkan-tools | grep '\.desktop$'); do echo "--- $f"; grep -E '^(Name|Exec|NoDisplay|Categories|Icon)' "$f"; done
zeige "Fassungen"
pacman -Q dolphin kio kio-extras kservice kcoreaddons 2> /dev/null
zeige "Wo steht „Open Folder With“ (ohne Rücksicht auf Groß- und Kleinschreibung)?"
grep -rlia 'open folder with' /usr/lib/libKF6* /usr/lib/libdolphin* /usr/bin/dolphin /usr/lib/qt6/plugins /usr/share/kio /usr/share/applications /usr/share/kservices6 /usr/share/dolphin 2> /dev/null | head -20
zeige "Die Stellen im Wortlaut"
for f in $(grep -rlia 'open folder with' /usr/lib/libKF6* /usr/lib/libdolphin* /usr/bin/dolphin /usr/lib/qt6/plugins 2> /dev/null | head -6); do
  echo "--- $f ($(pacman -Qoq "$f" 2> /dev/null))"; strings -a "$f" | grep -i -B1 -A1 'open folder with' | head -12
done
zeige "Deutsche Übersetzung: Kataloge, die die Zeichenkette kennen"
for mo in /usr/share/locale/de/LC_MESSAGES/*.mo; do
  if msgunfmt "$mo" 2> /dev/null | grep -qi 'open folder with'; then
    echo "--- $mo ($(pacman -Qoq "$mo" 2> /dev/null))"; msgunfmt "$mo" 2> /dev/null | grep -i -B2 -A3 'open folder with' | head -24
  fi
done
zeige "Kataloge von Dolphin und KIO: vorhanden?"
ls -la /usr/share/locale/de/LC_MESSAGES/ | grep -E 'dolphin|kio6|kfileitem|kio' | head
zeige "Servicemenüs und Aktionen für Ordner (Name ohne deutsche Fassung)"
for f in /usr/share/kio/servicemenus/*.desktop /usr/share/applications/*.desktop; do
  [ -f "$f" ] || continue
  if grep -qi 'inode/directory' "$f" && grep -qi '^Name=.*open' "$f"; then echo "--- $f ($(pacman -Qoq "$f" 2> /dev/null))"; grep -E '^(Name=|Name\[de\]=|X-KDE-Submenu|MimeType)' "$f" | head -6; fi
done
echo; echo "Probe beendet."
