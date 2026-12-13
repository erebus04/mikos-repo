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

step "Absturz am Ende mancher Läufe (Rückgabe 139)?"
pacman -Q mikos-desktop-studio | sed 's/^/    /'
for combo in "1:1700x1000" "1.5:0" "1.5:1300x800" "2:0" "1:0"; do
  scale=${combo%%:*}; size=${combo##*:}
  extra=(); [[ $size != 0 ]] && extra=(DESKTOP_STUDIO_SELFTEST_SIZE="$size")
  for n in 1 2; do
    lauf "x$scale-$size-$n" /tmp/nb QT_QPA_PLATFORM=xcb QT_SCALE_FACTOR="$scale" "${extra[@]}"
    rc=$?
    if [[ $rc != 0 ]]; then
      echo "      --- Ende des Protokolls (Rückgabe $rc) ---"
      grep -v 'Created graphical\|^\[desktop-studio\] \(Start\|Ende\)' "/tmp/lauf-x$scale-$size-$n.log" | tail -n 12 | cut -c1-220 | sed 's/^/      /'
    fi
  done
done
step "Wo stürzt es ab? (gdb, bis zu drei Versuche)"
for n in 1 2 3; do
  runuser -u tester -- env HOME="$H" XDG_RUNTIME_DIR="$H/run" DISPLAY=:99 QT_QPA_PLATFORM=xcb QT_SCALE_FACTOR=1.5 DEBUGINFOD_URLS= \
    DESKTOP_STUDIO_SYSTEM_ROOT=/tmp/nb/root PATH="/tmp/nb/stubs:$PATH" \
    timeout -k 5 150 gdb -q -batch -ex run -ex 'bt 40' -ex 'info threads' --args /usr/bin/desktop-studio --selftest > /tmp/gdb.log 2>&1
  if grep -q 'SIGSEGV\|SIGABRT\|Program received' /tmp/gdb.log; then
    echo "    Versuch $n: abgestürzt"
    sed -n '/Program received/,$p' /tmp/gdb.log | grep -v '^\[New\|^\[Thread\|debuginfod\|^warning: ' | cut -c1-240 | head -n 70 | sed 's/^/    gdb: /'
    break
  else
    echo "    Versuch $n: kein Absturz ($(grep -c 'Selbsttest:' /tmp/gdb.log) Selbsttest-Zeilen; $(tail -n 1 /tmp/gdb.log | cut -c1-100))"
  fi
done
