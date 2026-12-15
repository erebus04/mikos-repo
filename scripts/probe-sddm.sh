#!/usr/bin/env bash
# Probe (Zweig probe-arch): Anmeldebildschirm von MikOS (branding/sddm/mikos) im echten SDDM-Greeter
# (Testmodus, virtueller Bildschirm 1280×800): Sperrbild, Anmeldung, Fehlermeldung, Auswahl der Sitzung,
# Ein/Aus, Bildschirmtastatur. Bilder als PNG im Protokoll, dazu die Meldungen von QML. Ändert nichts.
set -uo pipefail
pacman -Syu --noconfirm --needed sddm qt6-svg qt6-virtualkeyboard qt6-declarative xorg-server-xvfb xdotool imagemagick git python > /tmp/p.log 2>&1 || { tail -n 20 /tmp/p.log; exit 1; }
pacman -Si inter-font > /dev/null 2>&1 && { pacman -S --noconfirm --needed inter-font > /dev/null 2>&1; echo "Schrift: inter-font $(pacman -Q inter-font | cut -d' ' -f2)"; } || echo "Schrift: inter-font gibt es nicht"
pacman -Q sddm qt6-base
git clone -q --depth 1 -b "${PROBE_BRANCH:-main}" https://github.com/erebus04/mikos.git /mikos || exit 1
git -C /mikos log --oneline -1
cp -r /mikos/branding/sddm/mikos /usr/share/sddm/themes/mikos
# Benutzer wie auf einem Rechner: zwei, einer mit Bild
useradd -m -u 1000 -c "Mike Birkler" mike; useradd -m -u 1001 -c "Anna" anna
install -d /usr/share/sddm/faces
magick -size 256x256 gradient:'#6cb4ee-#3f6fb5' /usr/share/sddm/faces/anna.face.icon 2>/dev/null || convert -size 256x256 gradient:'#6cb4ee-#3f6fb5' png:/usr/share/sddm/faces/anna.face.icon
# zwei Sitzungen, damit die Auswahl erscheint
install -d /usr/share/wayland-sessions /usr/share/xsessions
printf '[Desktop Entry]\nName=Plasma (Wayland)\nExec=true\nType=Application\n' > /usr/share/wayland-sessions/plasma.desktop
printf '[Desktop Entry]\nName=Plasma (X11)\nExec=true\nType=Application\n' > /usr/share/xsessions/plasmax11.desktop
Xvfb :1 -screen 0 1280x800x24 > /dev/null 2>&1 &
sleep 2
export DISPLAY=:1 QT_QPA_PLATFORM=xcb QT_IM_MODULE=qtvirtualkeyboard
sddm-greeter-qt6 --test-mode --theme /usr/share/sddm/themes/mikos > /tmp/greeter.log 2>&1 &
g=$!
sleep 10
bild() { magick import -window root "/tmp/$1.png" 2>/dev/null || import -window root "/tmp/$1.png"; echo "-----BEGIN $1-----"; base64 -w 0 "/tmp/$1.png"; echo; echo "-----END $1-----"; }
bild s1-sperrbild
xdotool key a; sleep 2; bild s2-anmeldung
xdotool type --delay 80 falsch; sleep 1; bild s3-passwort
xdotool key Return; sleep 4; bild s4-nach-dem-versuch
xdotool key Return; sleep 4
# Leiste unten: Knöpfe der Reihe nach (Mitte 640, Höhe 800-64-19); erst Sitzung, dann Ein/Aus
for x in 571 617 663 709; do xdotool mousemove $x 717; sleep 1; done
xdotool mousemove 594 717 click 1; sleep 2; bild s5-sitzung
xdotool key Escape; sleep 1
xdotool mousemove 686 717 click 1; sleep 2; bild s6-ein-aus
xdotool key Escape; sleep 1
xdotool mousemove 640 717 click 1; sleep 3; bild s7-bildschirmtastatur
xdotool mousemove 900 100 click 1; sleep 1; xdotool key Escape; sleep 2; bild s8-wieder-gesperrt
kill $g 2>/dev/null
echo "### Meldungen des Greeters (ohne Wiederholungen)"
grep -vE '^\s*$' /tmp/greeter.log | sort | uniq -c | sort -rn | head -n 60 || true
echo "(Ende)"
