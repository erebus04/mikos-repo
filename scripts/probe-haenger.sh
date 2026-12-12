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

step "Vergleich bei Breiten, die einfrieren (124 = eingefroren)"
# ohne Hardware-Regeln: ein Ordner ohne die Regeldatei als „Werkzeug“
mkdir -p /tmp/leer && printf 'SYSTEM_TOOL_DIR="/tmp/leer"\n' > /tmp/ohne-regeln.conf && chmod -R a+rX /tmp/leer /tmp/ohne-regeln.conf
for w in 716 800 1136 1148 1196; do
  lauf "notebook-$w" /tmp/nb QT_QPA_PLATFORM=xcb QT_STYLE_OVERRIDE=Breeze DESKTOP_STUDIO_SELFTEST_SIZE="${w}x684"
  lauf "beispiel-$w" /tmp/bsp QT_QPA_PLATFORM=xcb QT_STYLE_OVERRIDE=Breeze DESKTOP_STUDIO_SELFTEST_SIZE="${w}x684"
  lauf "nb-ohne-regeln-$w" /tmp/nb QT_QPA_PLATFORM=xcb QT_STYLE_OVERRIDE=Breeze DESKTOP_STUDIO_SELFTEST_SIZE="${w}x684" DESKTOP_STUDIO_DEFAULTS=/tmp/ohne-regeln.conf
  lauf "nb-hoch-$w" /tmp/nb QT_QPA_PLATFORM=xcb QT_STYLE_OVERRIDE=Breeze DESKTOP_STUDIO_SELFTEST_SIZE="${w}x4000"
done

step "Was die Layouts in der Schleife tun (qt.quick.layouts)"
runuser -u tester -- env HOME="$H" XDG_RUNTIME_DIR="$H/run" DISPLAY=:99 QT_QPA_PLATFORM=xcb QT_STYLE_OVERRIDE=Breeze \
  DESKTOP_STUDIO_SELFTEST_SIZE=1136x684 DESKTOP_STUDIO_DEBUG=1 QT_LOGGING_RULES='qt.quick.layouts.debug=true' \
  DESKTOP_STUDIO_SYSTEM_ROOT=/tmp/nb/root PATH="/tmp/nb/stubs:$PATH" timeout -k 2 25 desktop-studio --selftest > /tmp/layouts.log 2>&1
echo "    Rückgabe $?, $(wc -l < /tmp/layouts.log) Zeilen"
n=$(grep -n 'Seite aufgebaut' /tmp/layouts.log | head -n1 | cut -d: -f1)
echo "    --- die ersten Zeilen nach „Seite aufgebaut“ (Zeile ${n:-?}) ---"
tail -n +"${n:-1}" /tmp/layouts.log | head -n 12 | cut -c1-300 | sed 's/^/    /'
echo "    --- häufigste Zeilen der letzten 20000 ---"
tail -n 20000 /tmp/layouts.log | cut -c1-260 | sort | uniq -c | sort -rn | head -n 40 | sed 's/^/    /'
echo "    --- die letzten 60 Zeilen ---"
tail -n 60 /tmp/layouts.log | cut -c1-300 | sed 's/^/    /'
