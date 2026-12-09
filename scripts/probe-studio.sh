#!/usr/bin/env bash
# Probe: das veröffentlichte Paket mikos-desktop-studio so starten, wie es auf einem MikOS-Rechner
# läuft – dunkles Farbschema, Zeichnen über die Grafikschnittstelle (OpenGL, hier per Software
# nachgebildet) statt über den einfachen Software-Zeichner des Paketbaus – und jede Seite
# fotografieren. Zum Nachstellen von Darstellungsfehlern, die im Paketbau nicht auftreten.
set -uo pipefail
step() { printf '\n==> %s\n' "$*"; }
. "$(dirname "$(realpath "$0")")/lib-cachyos.sh"
add_cachyos_repos
printf '\n[mikos]\nSigLevel = Optional TrustAll\nServer = https://github.com/erebus04/mikos-repo/releases/download/x86_64\n' >> /etc/pacman.conf
pacman -Syu --noconfirm > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
pacman -S --noconfirm --needed mikos-desktop-studio mikos-theme-kde mesa xorg-server-xvfb openbox imagemagick ttf-dejavu git \
  > /tmp/pacman.log 2>&1 || { tail -n 40 /tmp/pacman.log; exit 1; }
pacman -Sdd --noconfirm mikos-settings > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
pacman -Q mikos-desktop-studio mikos-settings qt6-base qt6-declarative kirigami qqc2-desktop-style mesa | sed 's/^/    /'

id tester > /dev/null 2>&1 || useradd -m tester
H=/home/tester; C=$H/.config
scheme=/usr/share/color-schemes/ColloidDarkNord.colors
ls "$scheme" > /dev/null || { echo "Farbschema fehlt"; ls /usr/share/color-schemes; }
runuser -u tester -- bash -c "mkdir -p $C && cat '$scheme' > $C/kdeglobals && mkdir -p $H/run && chmod 700 $H/run"

export DISPLAY=:99
Xvfb :99 -screen 0 2560x1440x24 > /tmp/xvfb.log 2>&1 &
sleep 2
openbox > /tmp/openbox.log 2>&1 &
sleep 1

lauf() {  # <Name> <zusätzliche Umgebung …>
  local name="$1"; shift
  step "Lauf „$name“: $*"
  runuser -u tester -- mkdir -p "$H/shots-$name"
  runuser -u tester -- env HOME="$H" XDG_RUNTIME_DIR="$H/run" DISPLAY=:99 DESKTOP_STUDIO_SHOTS="$H/shots-$name" "$@" \
    timeout 120 desktop-studio --selftest > "/tmp/lauf-$name.log" 2>&1
  echo "    Rückgabewert: $?"
  grep -v 'Created graphical object was not placed' "/tmp/lauf-$name.log" | head -n 40 | sed 's/^/    /'
  local f="$H/shots-$name/3-layout.png"
  if [[ -f $f ]]; then
    magick "$f" -quality 70 "/tmp/$name.jpg"
    echo "-----BEGIN $name.jpg-----"; base64 -w 160 "/tmp/$name.jpg"; echo "-----END $name.jpg-----"
  else
    echo "    kein Bildschirmfoto der Layout-Seite"
  fi
}
lauf gl-dunkel QT_QPA_PLATFORM=xcb
lauf software-dunkel QT_QPA_PLATFORM=xcb QT_QUICK_BACKEND=software
