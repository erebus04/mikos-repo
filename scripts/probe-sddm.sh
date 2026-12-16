#!/usr/bin/env bash
# Probe (Zweig probe-arch): Anmeldebildschirm von MikOS (branding/sddm/mikos) im echten SDDM-Greeter
# (Testmodus, virtueller Bildschirm 1280×800): Sperrbild, Anmeldung, Fehlermeldung, Auswahl der Sitzung,
# Ein/Aus, Bildschirmtastatur. Bilder als PNG im Protokoll, dazu die Meldungen von QML. Ändert nichts.
set -uo pipefail
pacman -Syu --noconfirm --needed sddm qt6-svg qt6-virtualkeyboard qt6-declarative xorg-server-xvfb xorg-server xorg-setxkbmap xdotool imagemagick git python > /tmp/p.log 2>&1 || { tail -n 20 /tmp/p.log; exit 1; }
pacman -Si inter-font > /dev/null 2>&1 && { pacman -S --noconfirm --needed inter-font > /dev/null 2>&1; echo "Schrift: inter-font $(pacman -Q inter-font | cut -d' ' -f2)"; } || echo "Schrift: inter-font gibt es nicht"
pacman -Q sddm qt6-base
git clone -q --depth 1 -b "${PROBE_BRANCH:-main}" https://github.com/erebus04/mikos.git /mikos || exit 1
git -C /mikos log --oneline -1
cp -r /mikos/branding/sddm/mikos /usr/share/sddm/themes/mikos
# Nur in der Probe: Der Testmodus des Greeters hat keinen SDDM-Dienst dahinter – keine Antwort auf die Anmeldung,
# kein Ein/Aus. Darum hier eine abgelehnte Anmeldung nach 2 s und ein sichtbarer Ein/Aus-Knopf.
python - <<'PY'
p='/usr/share/sddm/themes/mikos/Main.qml'; t=open(p).read()
a='sddm.login(aktuell.name, passwort.text, sitzungIndex)'
assert a in t; t=t.replace(a,'probeAntwort.start()')
a='visible: sddm.canPowerOff || sddm.canReboot || sddm.canSuspend'
assert a in t; t=t.replace(a,'visible: true')
a='    // Nach einer Minute ohne Eingabe'
t=t.replace(a,'    Timer { id: probeAntwort; interval: 2000; onTriggered: sddmVerbindung.onLoginFailed() }\n'+a,1)
# Zahlen für die Probe oben links: Sitzungen, Belegungen, Ein/Aus
# alle vier Knöpfe zeigen (der Testmodus kennt hier nur eine Sitzung und eine Belegung) und Ein/Aus füllen
for a,b in (('visible: sitzungen.count > 1','visible: true'),('visible: keyboard.layouts.length > 1','visible: true'),('if (sddm.can','if (true || sddm.can')):
    assert a in t,a; t=t.replace(a,b)
a='    // --- Hintergrund'
t=t.replace(a,'    Text { z: 99; x: 8; y: 8; color: "yellow"; font.pixelSize: 13; text: "Probe – Sitzungen: " + sessionModel.count + " / " + sitzungen.count + ", Belegungen: " + keyboard.layouts.length + ", Ein/Aus: " + sddm.canPowerOff + " " + sddm.canReboot + " " + sddm.canSuspend + " " + sddm.canHibernate + ", dpi: " + Math.round(root.dpi) + ", Faktor: " + root.s.toFixed(2) }\n'+a,1)
open(p,'w').write(t)
PY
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
setxkbmap -layout de,us || echo "setxkbmap ging nicht"
sddm-greeter-qt6 --test-mode --theme /usr/share/sddm/themes/mikos > /tmp/greeter.log 2>&1 &
g=$!
sleep 10
bild() { magick import -window root "/tmp/$1.png" 2>/dev/null || import -window root "/tmp/$1.png"; echo "-----BEGIN $1-----"; base64 -w 0 "/tmp/$1.png"; echo; echo "-----END $1-----"; }
bild s1-sperrbild
xdotool key a; sleep 2; bild s2-anmeldung
xdotool type --delay 80 falsch; sleep 1; bild s3-passwort
xdotool key Return; sleep 1; bild s4-anmeldung-laeuft
sleep 3; bild s4b-abgelehnt
# Leiste unten: Knöpfe (38 px, Abstand 14) um die Mitte 640, Höhe 800-64-19. Escape würde sperren – Auswahlen
# daher mit einem Klick daneben schließen.
zu() { xdotool mousemove 1100 120 click 1; sleep 1; }
xdotool mousemove 562 717 click 1; sleep 2; bild s5-sitzung; zu
xdotool mousemove 614 717 click 1; sleep 2; bild s5b-belegung; zu
xdotool mousemove 718 717 click 1; sleep 2; bild s6-ein-aus; zu
xdotool mousemove 666 717 click 1; sleep 3; bild s7-bildschirmtastatur
xdotool type --delay 60 abc; sleep 1; bild s7a-getippt
# Tastatur ausblenden: ihr Knopf sitzt jetzt über ihr (16 px Abstand, Tastatur ab y=500)
xdotool mousemove 666 465 click 1; sleep 2; bild s7x-tastatur-aus
# anderen Benutzer wählen (klein unter der Anmeldung)
xdotool mousemove 640 560; sleep 1; bild s7b-zeiger-auf-benutzer
xdotool click 1; sleep 2; bild s7c-anderer-benutzer
xdotool mousemove 666 717; sleep 2; bild s7d-kurzinfo
xdotool mousemove 900 100 click 1; sleep 1; xdotool key Escape; sleep 2; bild s8-wieder-gesperrt
kill $g 2>/dev/null
sleep 1
# Weitere Bildschirme: großer Monitor (49 Zoll, 5120×1440, 109 dpi) und Notebook (14 Zoll, 1920×1200, 162 dpi).
# Bilder auf halbe Größe verkleinert.
n=2
for b in "5120x1440 109 gross" "1920x1200 162 notebook"; do
  set -- $b
  Xvfb :$n -screen 0 ${1}x24 -dpi $2 > /dev/null 2>&1 &
  x=$!; sleep 2
  export DISPLAY=:$n
  sddm-greeter-qt6 --test-mode --theme /usr/share/sddm/themes/mikos >> /tmp/greeter.log 2>&1 &
  g=$!; sleep 10
  klein() { magick import -window root -resize 50% "/tmp/$1.png" 2>/dev/null || import -window root -resize 50% "/tmp/$1.png"; echo "-----BEGIN $1-----"; base64 -w 0 "/tmp/$1.png"; echo; echo "-----END $1-----"; }
  klein t-$3-sperrbild
  xdotool key a; sleep 2; xdotool key BackSpace; sleep 1
  klein t-$3-anmeldung
  kill $g $x 2>/dev/null; sleep 1
  n=$((n + 1))
done
echo "### Meldungen des Greeters (ohne Wiederholungen)"
for f in $(find / -xdev \( -name '*greeter*.log*' -o -name 'sddm*.log' \) -newer /tmp/p.log 2>/dev/null); do echo "== $f"; cat "$f" >> /tmp/greeter.log; done
grep -vE '^\s*$' /tmp/greeter.log | sort | uniq -c | sort -rn | head -n 60 || true
echo "(Ende)"
