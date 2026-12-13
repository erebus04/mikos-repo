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
    timeout -k 3 30 desktop-studio --selftest > "/tmp/lauf-$name.log" 2>&1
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

step "Entwurf D: Bildschirmfotos (Notebook-Daten)"
pacman -Q mikos-desktop-studio | sed 's/^/    /'
zeige() {  # <Datei> <Name>
  [[ -f $1 ]] || { echo "    fehlt: $1"; return; }
  magick "$1" -resize "${3:-1280x}" -quality 82 /tmp/z.jpg
  echo "-----BEGIN $2-----"; base64 -w 120 /tmp/z.jpg; echo "-----END-----"
}
lauf d-breit /tmp/nb QT_QPA_PLATFORM=xcb DESKTOP_STUDIO_SELFTEST_SIZE=1440x900
echo "    Rückgabe $?"; grep -v 'Created graphical\|^\[desktop-studio\]' /tmp/lauf-d-breit.log | grep -iv "kirigami/" | tail -n 25 | cut -c1-230 | sed 's/^/    /'
ls "$H/shots-d-breit" | tr '\n' ' '; echo
for f in 1-start 0-kopf 2-uebersicht-alle 3-wallpaper-ende 7-system-ende 7-system 8-drucker-ende 10-info; do zeige "$H/shots-d-breit/$f.png" "$f"; done
lauf d-schmal /tmp/nb QT_QPA_PLATFORM=xcb DESKTOP_STUDIO_SELFTEST_SIZE=640x700
echo "    Rückgabe $?"; ls "$H/shots-d-schmal" | tr '\n' ' '; echo
for f in 1-start 7-system-ende; do zeige "$H/shots-d-schmal/$f.png" "schmal-$f" 640x; done
