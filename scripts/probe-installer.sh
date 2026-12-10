#!/usr/bin/env bash
# Probe: den Installer des ISO (Calamares von CachyOS, von mikos-installer-config auf MikOS
# umgestellt) wirklich starten und die ersten Seiten durchklicken – bis die Seite zur
# Partitionierung steht. Fängt Abstürze und Fehler ab, die erst beim Bedienen auftreten
# (so einer steckte im ersten ISO: Absturz nach der Wahl des Bootmanagers).
#
# Läuft in einem Arch-Container mit den Paketquellen von CachyOS, braucht --privileged (für eine
# Übungs-Festplatte als Loop-Gerät). Der Installer läuft auf einem unsichtbaren Bildschirm (Xvfb)
# und wird mit Tastendrücken bedient. Installiert wird nichts.
#
# Zur Gegenprobe läuft der Installer zweimal: zuerst mit der Einstellung, die abstürzt (nur ein
# Dateisystem) – das muss die Probe bemerken –, dann so, wie mikos-installer-config ihn einstellt.
#
# Danach ein dritter und vierter Lauf zum Sprachwechsel: Bleiben die Schritte in der Leiste unten
# englisch, wenn man auf der ersten Seite „Deutsch“ wählt? Einmal mit der Leiste von CachyOS
# (Gegenprobe), einmal mit der von MikOS angepassten.
#
#   PROBE_BRANCH / PROBE_REF   Stand von erebus04/mikos (sonst main)
#   PROBE_SHOTS=0              keine Bildschirmfotos ins Protokoll
set -euo pipefail
BRANCH="${PROBE_BRANCH:-main}"
REF="${PROBE_REF:-}"
SHOTS="${PROBE_SHOTS:-1}"
step() { printf '\n==> %s\n' "$*"; }

step "Paketquellen"
# shellcheck disable=SC1091
. "$(dirname "$(realpath "$0")")/lib-cachyos.sh"
add_cachyos_repos
pacman -Syu --noconfirm > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }

step "Installer und Hilfsmittel installieren"
pacman -S --noconfirm --needed cachyos-calamares python-ruamel-yaml git dbus polkit \
  xorg-server-xvfb xdotool openbox imagemagick ttf-dejavu > /tmp/pacman.log 2>&1 || { tail -n 40 /tmp/pacman.log; exit 1; }
pacman -Q cachyos-calamares kpmcore qt6-base | sed 's/^/    /'

step "MikOS-Umstellung (${REF:-$BRANCH})"
if [[ -n $REF ]]; then
  git clone -q https://github.com/erebus04/mikos.git /tmp/mikos
  git -C /tmp/mikos fetch -q origin "$REF"
  git -C /tmp/mikos -c advice.detachedHead=false checkout -q FETCH_HEAD
else
  git clone -q --depth 1 --branch "$BRANCH" https://github.com/erebus04/mikos.git /tmp/mikos
fi
echo "    Stand: $(git -C /tmp/mikos log -1 --format='%h %s')"
O=/tmp/mikos/iso/overlay/airootfs
install -d /usr/share/mikos/installer
cp -r "$O/usr/share/mikos/installer/." /usr/share/mikos/installer/
python3 "$O/usr/local/bin/mikos-installer-config" --root / | sed 's/^/    /'
P=/etc/calamares/modules/partition.conf
grep -n 'availableFileSystemTypes' "$P" | sed 's/^/    /'
cp "$P" /tmp/partition.conf.mikos

step "Umgebung: Systembus, polkit, Übungs-Festplatte, Bildschirm"
mkdir -p /run/dbus
dbus-uuidgen --ensure
dbus-daemon --system --fork
/usr/lib/polkit-1/polkitd --no-debug > /tmp/polkit.log 2>&1 &
truncate -s 40G /probe-disk.img
dev="$(losetup -f)"
[[ -b $dev ]] || mknod "$dev" b 7 "${dev#/dev/loop}"
losetup "$dev" /probe-disk.img
echo "    Übungs-Festplatte: $dev (40 GiB, leer)"
export DISPLAY=:99
Xvfb :99 -screen 0 1400x900x24 > /tmp/xvfb.log 2>&1 &
sleep 2
openbox > /tmp/openbox.log 2>&1 &
sleep 1

shot() {  # <Name>
  import -window root "/tmp/$1.png" 2>/dev/null || return 0
  [[ $SHOTS != 0 ]] || return 0
  magick "/tmp/$1.png" -resize 60% -quality 60 "/tmp/$1.jpg"
  echo "--- BILD $1 (base64, jpg)"; base64 -w 0 "/tmp/$1.jpg"; echo; echo "--- ENDE BILD"
}

# Startet den Installer, drückt "Weiter", bis der Bootmanager gewählt ist, und wartet dann ab.
# Ausgabe in $ergebnis: "steht" (Seite Partitionierung erreicht, Installer läuft noch),
# "abgestuerzt" oder "haengt" (kam nicht bis zum Bootmanager).
durchlauf() {  # <Name>
  local name="$1" log="/tmp/calamares-$1.log" pid win i
  ergebnis=haengt
  # LANG=C: Schaltflächen englisch, "Next" hat das Kürzel Alt+N. -d: Übungsmodus, zeigt Loop-Geräte.
  LANG=C LC_ALL=C dbus-run-session -- calamares -d -D8 > "$log" 2>&1 &
  pid=$!
  win=""
  for i in $(seq 1 60); do
    win="$(xdotool search --onlyvisible --class calamares 2>/dev/null | head -n 1 || true)"
    [[ -n $win ]] && break
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
  done
  if [[ -z $win ]]; then
    echo "    [$name] kein Fenster erschienen"
    kill -0 "$pid" 2>/dev/null || ergebnis=abgestuerzt
    pkill -x calamares 2>/dev/null || true
    return 0
  fi
  sleep 20   # Voraussetzungen der Begrüßungsseite (Netz, Festplatten) werden geprüft
  shot "$name-1-start"
  for i in $(seq 1 8); do
    grep -q 'packagechooser@bootloader" selected' "$log" && break
    pgrep -x calamares > /dev/null || break
    xdotool windowactivate "$win" 2>/dev/null || true
    xdotool key --clearmodifiers alt+n 2>/dev/null || true
    sleep 4
  done
  if grep -q 'packagechooser@bootloader" selected' "$log"; then
    sleep 12
    if pgrep -x calamares > /dev/null; then ergebnis=steht; else ergebnis=abgestuerzt; fi
  else
    pgrep -x calamares > /dev/null || ergebnis=abgestuerzt
  fi
  shot "$name-2-ende"
  if [[ $ergebnis == steht ]]; then
    # Zum Ansehen: die Liste der Festplatten öffnen und die letzte wählen (die Übungs-Festplatte,
    # falls sie hinten steht). Nur für die Bildschirmfotos, zählt nicht fürs Ergebnis.
    xdotool mousemove --window "$win" 377 22 click 1 2>/dev/null || true
    sleep 2
    shot "$name-3-platten"
    xdotool key End Return 2>/dev/null || true
    sleep 6
    shot "$name-4-platte-gewaehlt"
    # Hat der Rechner, auf dem die Probe läuft, eine zweite, leere Festplatte, steht jetzt
    # "Erase disk" an erster Stelle: anwählen und zwei Seiten weiter (Pakete, Benutzer).
    # Installiert wird dabei nichts – dazu müsste auf der Seite "Summary" eigens "Install"
    # gedrückt und bestätigt werden; so weit geht die Probe nie.
    xdotool mousemove --window "$win" 15 63 click 1 2>/dev/null || true
    sleep 4
    shot "$name-5-loeschen-gewaehlt"
    xdotool key --clearmodifiers alt+n 2>/dev/null || true
    sleep 6
    shot "$name-6-pakete"
    xdotool key --clearmodifiers alt+n 2>/dev/null || true
    sleep 6
    shot "$name-7-benutzer"
    pgrep -x calamares > /dev/null || ergebnis=abgestuerzt
  fi
  echo "    [$name] Ergebnis: $ergebnis   (Weiter gedrückt: $((i > 8 ? 8 : i - 1))x, Zeilen im Protokoll: $(wc -l < "$log"))"
  pkill -x calamares 2>/dev/null || true
  sleep 2
  pkill -9 -x calamares 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
}

# Sprachwechsel: den Installer englisch starten, auf der ersten Seite „Deutsch“ wählen und die
# Leiste mit den Schritten (unten im Fenster) festhalten – gleich danach und eine Seite weiter.
# Ob die Schritte deutsch beschriftet sind, zeigt nur das Bildschirmfoto.
sprachlauf() {  # <Name>
  local name="$1" log="/tmp/calamares-$1.log" pid win i
  LANG=C LC_ALL=C dbus-run-session -- calamares -d -D8 > "$log" 2>&1 &
  pid=$!
  win=""
  for i in $(seq 1 60); do
    win="$(xdotool search --onlyvisible --class calamares 2>/dev/null | head -n 1 || true)"
    [[ -n $win ]] && break
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
  done
  if [[ -z $win ]]; then
    echo "    [$name] kein Fenster erschienen"
    pkill -x calamares 2>/dev/null || true
    return 0
  fi
  sleep 20
  xdotool windowactivate "$win" 2>/dev/null || true
  # Die Sprachauswahl liegt unter dem Bild; anklicken öffnet die Liste, Tippen springt zum Eintrag.
  xdotool mousemove --window "$win" 575 378 click 1 2>/dev/null || true
  sleep 2
  xdotool type --delay 120 Deutsch 2>/dev/null || true
  sleep 1
  xdotool key Return 2>/dev/null || true
  sleep 5
  shot "$name-1-deutsch-gewaehlt"
  xdotool key --clearmodifiers alt+w 2>/dev/null || true   # „Weiter“
  sleep 6
  shot "$name-2-eine-seite-weiter"
  echo "    [$name] Meldungen zur Leiste im Protokoll:"
  grep -n 'calamares-sidebar' "$log" | cut -c1-220 | head -n 8 | sed 's/^/      /' || true
  pkill -x calamares 2>/dev/null || true
  sleep 2
  pkill -9 -x calamares 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
}

zeige_log() {  # <Name>
  echo "--- Warnungen und Fehler im Protokoll des Installers ($1):"
  grep -nE 'WARNING|ERROR|Traceback|Segmentation|terminate|Aborted' "/tmp/calamares-$1.log" | cut -c1-240 | sort -u -t: -k2 | head -n 40 | sed 's/^/    /' || true
  echo "--- letzte Zeilen:"
  tail -n 12 "/tmp/calamares-$1.log" | cut -c1-240 | sed 's/^/    /'
}

rc=0
step "Gegenprobe: mit nur einem Dateisystem muss der Installer abstürzen"
python3 - "$P" <<'PY'
import sys
from ruamel.yaml import YAML
y = YAML(); y.preserve_quotes = True
p = sys.argv[1]
c = y.load(open(p, encoding="utf-8").read())
c["availableFileSystemTypes"] = ["btrfs"]
for o in c.get("bootloaderOverrides", []) or []:
    if o.get("name") == "limine":
        o["availableFileSystemTypes"] = ["btrfs"]
with open(p, "w", encoding="utf-8") as f:
    f.write("---\n"); y.dump(c, f)
PY
grep -n -A2 'availableFileSystemTypes' "$P" | sed 's/^/    /'
durchlauf gegenprobe
zeige_log gegenprobe
if [[ $ergebnis != abgestuerzt ]]; then
  echo "    HINWEIS: Die Gegenprobe ist nicht abgestürzt (Ergebnis: $ergebnis). Entweder hat CachyOS den"
  echo "    Fehler behoben, oder die Probe erreicht die Stelle nicht – dann sagt auch der Hauptlauf wenig."
fi
gegen="$ergebnis"

step "Hauptlauf: Installer so, wie ihn MikOS einstellt"
cp /tmp/partition.conf.mikos "$P"
grep -n -A2 'availableFileSystemTypes' "$P" | sed 's/^/    /'
durchlauf mikos
zeige_log mikos
if [[ $ergebnis != steht ]]; then
  echo "FEHLER: Der Installer erreicht die Seite zur Partitionierung nicht (Ergebnis: $ergebnis)." >&2
  rc=1
fi

step "Sprachwechsel: Leiste der Schritte"
S=/etc/calamares/branding/mikos/calamares-sidebar.qml
orig="$(ls /etc/calamares/branding/cachyos/calamares-sidebar.qml /usr/share/calamares/branding/cachyos/calamares-sidebar.qml 2>/dev/null | head -n 1 || true)"
if [[ -f $S ]]; then
  grep -n 'text: ' "$S" | cut -c1-200 | sed 's/^/    /'
  cp "$S" /tmp/sidebar.mikos
  if [[ -n $orig ]] && ! cmp -s "$orig" "$S"; then
    # Gegenprobe mit der unveränderten Leiste von CachyOS: hier bleiben die Schritte englisch.
    cp "$orig" "$S"
    sprachlauf sprache-original
    cp /tmp/sidebar.mikos "$S"
  fi
  sprachlauf sprache-mikos
  # Meldungen, die schon die Leiste von CachyOS auslöst, zählen nicht – nur solche, die neu dazukommen.
  meldungen() { grep -E 'calamares-sidebar\.qml:[0-9]+' "$1" 2>/dev/null | sed -E 's/^[0-9:]+ \[[0-9]+\]: //; s/\.qml:[0-9]+:[0-9]+/.qml/' | sort -u || true; }
  neu="$(comm -13 <(meldungen /tmp/calamares-sprache-original.log) <(meldungen /tmp/calamares-sprache-mikos.log))"
  if [[ -n $neu ]]; then
    echo "$neu" | cut -c1-220 | sed 's/^/    /'
    echo "FEHLER: Die angepasste Leiste der Schritte meldet Fehler, die die Leiste von CachyOS nicht meldet." >&2
    rc=1
  fi
else
  echo "    keine calamares-sidebar.qml im Branding – übersprungen"
fi

step "Ergebnis"
echo "    Gegenprobe (ein Dateisystem): $gegen"
echo "    MikOS-Einstellung:            $ergebnis"
exit "$rc"
