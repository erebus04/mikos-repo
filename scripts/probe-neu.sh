#!/usr/bin/env bash
# Probe (Zweig probe-arch): Bilder der Seiten, die am 15.12.2026 dazukamen oder umgebaut wurden –
# System (nach dem Aufteilen der Seite), Reiter Snapshots, Aktualisierungen über „--seite“.
# Startet das veröffentlichte Paket im Selbsttest mit nachgestellten Daten und zeigt die Bilder.
set -uo pipefail
step() { printf '\n==> %s\n' "$*"; }
printf '\n[mikos]\nSigLevel = Optional TrustAll\nServer = https://github.com/erebus04/mikos-repo/releases/download/x86_64\n' >> /etc/pacman.conf
pacman -Syu --noconfirm > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
pacman -S --noconfirm --needed mikos-cockpit mesa xorg-server-xvfb openbox imagemagick noto-fonts git breeze qqc2-desktop-style mikos-theme-kde kvantum \
  > /tmp/pacman.log 2>&1 || { tail -n 40 /tmp/pacman.log; exit 1; }
pacman -Sdd --noconfirm mikos-settings > /tmp/pacman.log 2>&1 || tail -n 5 /tmp/pacman.log
pacman -Q mikos-cockpit qt6-declarative | sed 's/^/    /'
git clone -q --depth 1 -b "${PROBE_BRANCH:-main}" https://github.com/erebus04/mikos /mikos || exit 1
id tester > /dev/null 2>&1 || useradd -m tester
H=/home/tester
runuser -u tester -- bash -c "mkdir -p $H/run && chmod 700 $H/run"
bash /mikos/apps/desktop-studio/testdata/system-beispiel.sh /tmp/bsp > /dev/null || exit 1
chmod -R a+rX /tmp/bsp
scheme=$(ls /usr/share/color-schemes/*DarkNord*.colors 2> /dev/null | head -n1)
runuser -u tester -- bash -c "mkdir -p $H/.config/Kvantum && cat '$scheme' > $H/.config/kdeglobals && printf '\n[KDE]\nwidgetStyle=kvantum\n' >> $H/.config/kdeglobals && printf '[General]\ntheme=ColloidNordDark\n' > $H/.config/Kvantum/kvantum.kvconfig"
export DISPLAY=:99
Xvfb :99 -screen 0 1600x1000x24 > /tmp/xvfb.log 2>&1 &
sleep 2; openbox > /tmp/openbox.log 2>&1 & sleep 1
zeige() {  # <Datei> <Name>
  [[ -f $1 ]] || { echo "    fehlt: $1"; return; }
  magick "$1" -resize "${3:-1280x}" -quality 84 /tmp/z.jpg
  echo "-----BEGIN $2-----"; base64 -w 120 /tmp/z.jpg; echo "-----END $2-----"
}

step "Selbsttest mit Beispieldaten (1440×900)"
runuser -u tester -- mkdir -p "$H/shots"
runuser -u tester -- env HOME="$H" XDG_RUNTIME_DIR="$H/run" DISPLAY=:99 QT_QPA_PLATFORM=xcb DESKTOP_STUDIO_SHOTS="$H/shots" DESKTOP_STUDIO_SELFTEST_SIZE=1440x900 \
  DESKTOP_STUDIO_SYSTEM_ROOT=/tmp/bsp/root PATH="/tmp/bsp/stubs:$PATH" timeout -k 3 150 mikos-cockpit --selftest > /tmp/lauf.log 2>&1
echo "    Rückgabe $?"
grep -a 'Selbsttest:\|Selbsttest System\|Selbsttest Snapshots\|Seiten:' /tmp/lauf.log | cut -c1-400
echo "--- QML-Meldungen aus eigenen Dateien"
grep -a 'desktopstudio/' /tmp/lauf.log | grep -v 'Created graphical' | head -n 12 | cut -c1-300
ls "$H/shots" | tr '\n' ' '; echo
for f in 8-system 8-system-snapshots 8-system-ende; do zeige "$H/shots/$f.png" "$f"; done

step "Update-Hinweis: läuft er unter X mit einer Taskleiste? (nur ob er lädt und was er meldet)"
runuser -u tester -- env HOME="$H" XDG_RUNTIME_DIR="$H/run" DISPLAY=:99 QT_QPA_PLATFORM=xcb PATH="/tmp/bsp/stubs:$PATH" timeout 20 mikos-cockpit --hinweis --selftest 2>&1 | tail -n 3 | cut -c1-200
runuser -u tester -- env HOME="$H" PATH="/tmp/bsp/stubs:$PATH" mikos-cockpit --hinweis-stand 2>&1 | cut -c1-200
