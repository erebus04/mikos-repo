#!/usr/bin/env bash
# Probe (nur zum Klären, Zweig probe-arch): Friert die Seite System von Desktop Studio mit den Daten
# von Mikes Notebook ein? Startet das veröffentlichte Paket im Selbsttest mit nachgestellten Daten
# (testdata/system-notebook.sh) in verschiedenen Fenstergrößen. Rückgabewert 124 = eingefroren.
set -uo pipefail
step() { printf '\n==> %s\n' "$*"; }
printf '\n[mikos]\nSigLevel = Optional TrustAll\nServer = https://github.com/erebus04/mikos-repo/releases/download/x86_64-arch\n' >> /etc/pacman.conf
pacman -Syu --noconfirm > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
pacman -S --noconfirm --needed mikos-desktop-studio mesa xorg-server-xvfb openbox imagemagick noto-fonts git gdb breeze qqc2-desktop-style \
  > /tmp/pacman.log 2>&1 || { tail -n 40 /tmp/pacman.log; exit 1; }
pacman -Q mikos-desktop-studio qt6-base qt6-declarative kirigami qqc2-desktop-style | sed 's/^/    /'
git clone -q --depth 1 -b "${PROBE_BRANCH:-arch}" https://github.com/erebus04/mikos /mikos || exit 1
id tester > /dev/null 2>&1 || useradd -m tester
H=/home/tester
runuser -u tester -- bash -c "mkdir -p $H/run && chmod 700 $H/run"
bash /mikos/apps/desktop-studio/testdata/system-notebook.sh /tmp/nb > /dev/null || exit 1
bash /mikos/apps/desktop-studio/testdata/system-beispiel.sh /tmp/bsp > /dev/null || exit 1
chmod -R a+rX /tmp/nb /tmp/bsp
export DISPLAY=:99
Xvfb :99 -screen 0 2560x1440x24 > /tmp/xvfb.log 2>&1 &
sleep 2; openbox > /tmp/openbox.log 2>&1 & sleep 1

lauf() {  # <Name> <Daten> <zusätzliche Umgebung …>
  local name="$1" data="$2"; shift 2
  runuser -u tester -- mkdir -p "$H/shots-$name"
  runuser -u tester -- env HOME="$H" XDG_RUNTIME_DIR="$H/run" DISPLAY=:99 DESKTOP_STUDIO_DEBUG=1 DESKTOP_STUDIO_SHOTS="$H/shots-$name" \
    DESKTOP_STUDIO_SYSTEM_ROOT="$data/root" PATH="$data/stubs:$PATH" "$@" \
    timeout -k 3 70 desktop-studio --selftest > "/tmp/lauf-$name.log" 2>&1
  local rc=$?
  printf '    %-28s Rückgabe %-4s %s\n' "$name" "$rc" "$(grep -c 'Seite aufgebaut' "/tmp/lauf-$name.log") × aufgebaut; $(grep -m1 'Selbsttest System:' "/tmp/lauf-$name.log" | cut -c1-110)"
  return $rc
}
step "Wie auf einem MikOS-Rechner: Kvantum-Stil, Farbschema"
pacman -S --noconfirm --needed mikos-theme-kde kvantum > /tmp/pacman.log 2>&1 || tail -n 5 /tmp/pacman.log
pacman -Sdd --noconfirm mikos-settings > /tmp/pacman.log 2>&1 || tail -n 5 /tmp/pacman.log
scheme=$(ls /usr/share/color-schemes/*DarkNord*.colors 2> /dev/null | head -n1)
runuser -u tester -- bash -c "mkdir -p $H/.config/Kvantum && cat '$scheme' > $H/.config/kdeglobals && printf '\n[KDE]\nwidgetStyle=kvantum\n' >> $H/.config/kdeglobals && printf '[General]\ntheme=ColloidNordDark\n' > $H/.config/Kvantum/kvantum.kvconfig"
ls -d /usr/share/Kvantum/*/ 2> /dev/null | head -n 4 | sed 's/^/    /'
echo "    Farbschema: ${scheme:-keins}"

step "Reiter Software: Bildschirmfotos (echte App-Daten von Arch und Flathub)"
pacman -Q mikos-desktop-studio archlinux-appstream-data | sed 's/^/    /'
pacman -S --noconfirm --needed flatpak > /dev/null 2>&1
flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo > /dev/null 2>&1 && flatpak update --system --appstream > /dev/null 2>&1
time desktop-studio --software | head -n 12
desktop-studio --software videoschnitt | tail -n 8
desktop-studio --software steam | tail -n 4
ls /usr/lib/qt6/plugins/imageformats/ | tr '\n' ' '; echo
zeige() {  # <Datei> <Name>
  [[ -f $1 ]] || { echo "    fehlt: $1"; return; }
  magick "$1" -resize "${3:-1280x}" -quality 82 /tmp/z.jpg
  echo "-----BEGIN $2-----"; base64 -w 120 /tmp/z.jpg; echo "-----END-----"
}
# AppImages (seit 0.28): zwei aufgenommene Apps hinlegen – eine mit Quelle und angebotenem Update
# (Stand frisch, damit die Probe nicht ins Netz fragt), eine ohne Quelle
runuser -u tester -- bash -c "
  mkdir -p $H/Applications $H/.local/share/applications $H/.cache/mikos-cockpit
  printf x > $H/Applications/LocalSend-1.18.2-linux-x86-64.AppImage; printf x > $H/Applications/KeePassXC-2.7.9-x86_64.AppImage
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=LocalSend' 'Comment=Dateien im lokalen Netz teilen' 'Icon=/usr/share/icons/hicolor/scalable/apps/mikos-cockpit.svg' \
    'X-MikOS-AppImage=$H/Applications/LocalSend-1.18.2-linux-x86-64.AppImage' 'X-MikOS-Source=github:localsend/localsend' 'X-MikOS-Pattern=LocalSend-*-linux-x86-64.AppImage' \
    'X-MikOS-Release=v1.18.2' 'X-MikOS-ReleaseTag=v1.18.2' > $H/.local/share/applications/mikos-appimage-localsend.desktop
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=KeePassXC' 'Comment=Passwortverwaltung' 'X-MikOS-AppImage=$H/Applications/KeePassXC-2.7.9-x86_64.AppImage' \
    'X-MikOS-Version=2.7.9' > $H/.local/share/applications/mikos-appimage-keepassxc.desktop
  printf '{\"checked\":%s,\"apps\":{\"localsend\":{\"marker\":\"v1.19.0\",\"tag\":\"v1.19.0\",\"asset\":\"LocalSend-1.19.0-linux-x86-64.AppImage\",\"size\":66480000}}}' \"\$(date +%s)\" > $H/.cache/mikos-cockpit/appimage-updates.json
"
runuser -u tester -- env HOME="$H" desktop-studio --appimages | sed 's/^/    /'
# echte Daten: kein nachgestelltes System, nur der Selbsttest der Oberfläche
runuser -u tester -- mkdir -p "$H/shots-sw"
runuser -u tester -- env HOME="$H" XDG_RUNTIME_DIR="$H/run" DISPLAY=:99 QT_QPA_PLATFORM=xcb DESKTOP_STUDIO_SHOTS="$H/shots-sw" DESKTOP_STUDIO_SELFTEST_SIZE=1440x900 \
  timeout -k 3 120 desktop-studio --selftest > /tmp/lauf-sw.log 2>&1
echo "    Rückgabe $?"; grep -a 'Selbsttest Software\|Selbsttest:\|Seiten:\|desktopstudio/' /tmp/lauf-sw.log | grep -v 'Created graphical' | cut -c1-400 | head -n 30 | sed 's/^/    /'
ls "$H/shots-sw" | tr '\n' ' '; echo
for f in 12-appimages 0-kopf 1-start 7-software 8-system; do zeige "$H/shots-sw/$f.png" "$f"; done
runuser -u tester -- mkdir -p "$H/shots-sw2"
runuser -u tester -- env HOME="$H" XDG_RUNTIME_DIR="$H/run" DISPLAY=:99 QT_QPA_PLATFORM=xcb DESKTOP_STUDIO_SHOTS="$H/shots-sw2" DESKTOP_STUDIO_SELFTEST_SIZE=700x760 \
  timeout -k 3 90 desktop-studio --selftest > /tmp/lauf-sw2.log 2>&1
echo "    schmal: Rückgabe $?"
for f in 1-start 7-software; do zeige "$H/shots-sw2/$f.png" "schmal-$f" 700x; done

step "System in Zeilen (Notebook-Daten) und sehr breites Fenster"
lauf f-sys /tmp/nb QT_QPA_PLATFORM=xcb DESKTOP_STUDIO_SELFTEST_SIZE=1440x900
grep -a 'desktopstudio/' /tmp/lauf-f-sys.log | grep -v 'Created graphical' | head -n 8 | cut -c1-300
ls "$H/shots-f-sys" | tr '\n' ' '; echo
for f in 8-system 8-system-ende 1-start; do zeige "$H/shots-f-sys/$f.png" "nb-$f"; done
pkill -x Xvfb 2> /dev/null; sleep 1
Xvfb :99 -screen 0 2600x1100x24 > /dev/null 2>&1 &
sleep 2
lauf f-breit /tmp/nb QT_QPA_PLATFORM=xcb DESKTOP_STUDIO_SELFTEST_SIZE=2560x1000
for f in 1-start 7-software 8-system; do zeige "$H/shots-f-breit/$f.png" "breit-$f" 1900x; done
