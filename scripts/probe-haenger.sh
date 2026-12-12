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
    timeout 90 desktop-studio --selftest > "/tmp/lauf-$name.log" 2>&1
  local rc=$?
  printf '    %-28s Rückgabe %-4s %s\n' "$name" "$rc" "$(grep -c 'Seite aufgebaut' "/tmp/lauf-$name.log") × aufgebaut; $(grep -m1 'Selbsttest System:' "/tmp/lauf-$name.log" | cut -c1-110)"
  return $rc
}
step "Läufe (124 = eingefroren)"
lauf notebook-offscreen /tmp/nb QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software
lauf notebook-xcb /tmp/nb QT_QPA_PLATFORM=xcb
# wie auf einem MikOS-Rechner: Farbschema und Schrift des Designs, dazu gebrochene Skalierung
pacman -S --noconfirm --needed mikos-theme-kde > /tmp/pacman.log 2>&1 || tail -n 5 /tmp/pacman.log
pacman -Sdd --noconfirm mikos-settings > /tmp/pacman.log 2>&1 || tail -n 5 /tmp/pacman.log
scheme=$(ls /usr/share/color-schemes/*Nord*.colors 2> /dev/null | head -n1)
[[ -n $scheme ]] && runuser -u tester -- bash -c "mkdir -p $H/.config && cat '$scheme' > $H/.config/kdeglobals"
echo "    Farbschema: ${scheme:-keins}; Schriften: $(fc-list : family | sort -u | wc -l)"
for scale in 1 1.25 1.5 1.75 2; do
  for size in 0 900x600 1300x800 1700x1000; do
    extra=(); [[ $size != 0 ]] && extra=(DESKTOP_STUDIO_SELFTEST_SIZE="$size")
    lauf "nb-x$scale-$size" /tmp/nb QT_QPA_PLATFORM=xcb QT_SCALE_FACTOR="$scale" "${extra[@]}" &
    (( $(jobs -r | wc -l) >= 3 )) && wait -n
  done
done
wait
step "Protokoll notebook-xcb (Ende)"
grep -v 'Created graphical' /tmp/lauf-notebook-xcb.log | tail -n 25 | cut -c1-220 | sed 's/^/    /'
