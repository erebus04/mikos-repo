#!/usr/bin/env bash
# Probe (Zweig probe-arch): Bildschirmfotos aller Seiten von MikOS Cockpit aus dem veröffentlichten Paket,
# mit dem Symbol-Thema und dem Farbschema von MikOS – für die Durchsicht der Anzeigen (Gesamtprüfung
# 16.12.2026). Dazu die Zeit bis zum ersten Fenster. Ändert nichts.
set -uo pipefail
cat >> /etc/pacman.conf <<'CONF'

[mikos]
SigLevel = Optional TrustAll
Server = https://github.com/erebus04/mikos-repo/releases/download/x86_64
CONF
pacman -Syu --noconfirm --needed mikos-desktop flatpak xorg-server-xvfb xorg-xwininfo xdotool imagemagick inter-font > /tmp/p.log 2>&1 || grep -iE "error|fehler" /tmp/p.log | head
flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo > /dev/null 2>&1
flatpak update --appstream --system > /dev/null 2>&1
useradd -m mike; install -d -o mike -m 700 /tmp/run-mike /tmp/shots; chown mike /tmp/shots
install -d -o mike /home/mike/.config
printf '[General]\nColorScheme=MikOSDark\n[Icons]\nTheme=MikOS-Dark\n[KDE]\nwidgetStyle=Breeze\n' > /home/mike/.config/kdeglobals
cp /usr/share/color-schemes/MikOSDark.colors /tmp/farben && sed -n '/^\[Colors/,$p' /tmp/farben >> /home/mike/.config/kdeglobals; chown mike /home/mike/.config/kdeglobals
Xvfb :7 -screen 0 1500x980x24 > /dev/null 2>&1 & sleep 2
lauf() { su mike -c "export DISPLAY=:7 QT_QPA_PLATFORM=xcb XDG_RUNTIME_DIR=/tmp/run-mike QT_QPA_PLATFORMTHEME=kde LANG=de_DE.UTF-8 XDG_CURRENT_DESKTOP=KDE; $*"; }
sed -i 's/^#de_DE.UTF-8/de_DE.UTF-8/' /etc/locale.gen; locale-gen > /dev/null
echo "### Zeit bis zum ersten Fenster (dreimal)"
for i in 1 2 3; do
  t0=$(date +%s%N); lauf "mikos-cockpit > /tmp/gui.txt 2>&1 &"
  for j in $(seq 1 400); do DISPLAY=:7 xdotool search --onlyvisible --name "MikOS Cockpit" > /dev/null 2>&1 && break; sleep 0.025; done
  t1=$(date +%s%N); echo "Fenster sichtbar nach $(( (t1 - t0) / 1000000 )) ms"
  sleep 3; pkill -x mikos-cockpit; sleep 1
done
echo "### Ladezeiten je Seite (mikos-cockpit --zeiten, dreimal; der erste Lauf liest von der Platte)"
pacman -Q mikos-cockpit
for i in 1 2 3; do lauf "mikos-cockpit --zeiten" 2>&1; echo "--"; done
ls /usr/share/wallpapers | wc -l; ls -la /home/mike/.cache/mikos-cockpit/software/ 2> /dev/null
echo "### Selbsttest mit Bildschirmfotos"
lauf "MIKOS_COCKPIT_SHOTS=/tmp/shots timeout 170 mikos-cockpit --selftest > /tmp/self.txt 2>&1"; echo "rc=$?"
grep -iE "warn|error|fehler|qml|less than" /tmp/self.txt | sort | uniq -c | head -n 20
ls -la /tmp/shots | head -n 40
for f in /tmp/shots/*.png; do
  n=$(basename "$f" .png)
  magick "$f" -resize 1100x -quality 82 "/tmp/$n.jpg" 2> /dev/null || convert "$f" -resize 1100x -quality 82 "/tmp/$n.jpg"
  echo "-----BEGIN $n-----"; base64 -w 0 "/tmp/$n.jpg"; echo; echo "-----END $n-----"
done
echo "(Ende)"
