#!/usr/bin/env bash
# Probe (Zweig probe-arch): Wie lange brauchen die Lese-Vorgänge von MikOS Cockpit, die die Ladezeit der
# Seiten bestimmen? Messung im Container (ohne Btrfs/Snapper, ohne Sitzung) – Vergleichswerte, keine
# Absolutwerte für ein Notebook. Dazu Größen der Pakete. Ändert nichts. (Gesamtprüfung 16.12.2026)
set -uo pipefail
cat >> /etc/pacman.conf <<'CONF'

[mikos]
SigLevel = Optional TrustAll
Server = https://github.com/erebus04/mikos-repo/releases/download/x86_64
CONF
pacman -Syu --noconfirm --needed mikos-desktop flatpak time xorg-server-xvfb xorg-xwininfo strace > /tmp/p.log 2>&1 || grep -iE "error|fehler" /tmp/p.log | head
flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo > /dev/null 2>&1
flatpak update --appstream --system > /dev/null 2>&1
echo "### Größen"
pacman -Qi mikos-cockpit mikos-symbole mikos-stil mikos-sddm mikos-settings mikos-desktop | grep -E "^(Name|Installed Size)" | paste - - | sed 's/  */ /g'
ls -la /usr/bin/mikos-cockpit
find /usr/share/icons/MikOS-Dark | wc -l
mess() { local t0 t1; t0=$(date +%s%N); "$@" > /tmp/out.txt 2>/tmp/err.txt; local rc=$?; t1=$(date +%s%N); printf '%6d ms  rc=%s  %s  (%s Zeilen)\n' $(( (t1 - t0) / 1000000 )) "$rc" "$*" "$(wc -l < /tmp/out.txt)"; }
export XDG_RUNTIME_DIR=/tmp/run; mkdir -p $XDG_RUNTIME_DIR; chmod 700 $XDG_RUNTIME_DIR
useradd -m mike 2> /dev/null
echo "### Lese-Vorgänge (je zweimal: kalt, warm)"
for i in 1 2; do
  mess mikos-cockpit --version
  mess mikos-cockpit --print
  mess mikos-cockpit --system
  mess mikos-cockpit --drucker
  mess mikos-cockpit --vela
  mess mikos-cockpit --hardware-fehlt
  mess mikos-cockpit --hinweis-stand
  mess mikos-cockpit --software firefox
  mess mikos-cockpit --software ""
done
mikos-cockpit --help | head -n 40
echo "### Welche Programme ruft --system auf (Anzahl, Dauer)?"
strace -f -e trace=execve -ttt -o /tmp/st.txt mikos-cockpit --system > /dev/null 2>&1
grep -c 'execve(' /tmp/st.txt
grep -oE 'execve\("[^"]+", \[[^]]*\]' /tmp/st.txt | cut -c1-150 | sort | uniq -c | sort -rn | head -n 50
echo "### Start der Oberfläche (Selbsttest: jede Seite einmal öffnen)"
Xvfb :7 -screen 0 1600x1000x24 > /dev/null 2>&1 & sleep 2
export DISPLAY=:7 QT_QPA_PLATFORM=xcb
t0=$(date +%s%N); timeout 120 mikos-cockpit --selftest > /tmp/self.txt 2>&1; rc=$?; t1=$(date +%s%N)
echo "Selbsttest: $(( (t1 - t0) / 1000000 )) ms, rc=$rc"
grep -vE '^\s*$' /tmp/self.txt | sort | uniq -c | sort -rn | head -n 40
echo "### Zeit bis zum ersten Fenster"
t0=$(date +%s%N); mikos-cockpit > /tmp/gui.txt 2>&1 & pid=$!
for i in $(seq 1 200); do xwininfo -root -tree 2> /dev/null | grep -qi "cockpit" && break; sleep 0.05; done
t1=$(date +%s%N); echo "Fenster nach $(( (t1 - t0) / 1000000 )) ms"
sleep 6; ps -o rss=,nlwp=,etime= -p $pid | awk '{printf "Speicher %d MiB, %s Fäden, läuft %s\n", $1/1024, $2, $3}'
kill $pid 2> /dev/null; grep -vE '^\s*$' /tmp/gui.txt | sort | uniq -c | sort -rn | head -n 25
echo "(Ende)"
