#!/usr/bin/env bash
# Probe: das veröffentlichte Paket mikos-sddm installieren und den Anmeldebildschirm im
# Testmodus von SDDM ohne Bildschirm laden. Zeigt, ob dem Theme im Paket Dateien fehlen.
set -euo pipefail
step() { printf '\n==> %s\n' "$*"; }

step "Paketquellen"
# shellcheck disable=SC1091
. "$(dirname "$(realpath "$0")")/lib-cachyos.sh"
add_cachyos_repos
printf '\n[mikos]\nSigLevel = Optional TrustAll\nServer = https://github.com/erebus04/mikos-repo/releases/download/x86_64\n' >> /etc/pacman.conf
pacman -Syu --noconfirm > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }

step "Installieren"
pacman -S --noconfirm --needed sddm mikos-sddm ttf-dejavu > /tmp/pacman.log 2>&1 || { tail -n 40 /tmp/pacman.log; exit 1; }
pacman -Q sddm mikos-sddm mikos-icons qt6-base | sed 's/^/    /'
T=/usr/share/sddm/themes/silent
echo "    Dateien im Theme: $(find "$T" -type f | wc -l)"
ls "$T" | tr '\n' ' '; echo
ls "$T/backgrounds" "$T/configs" | tr '\n' ' '; echo
grep -n '^ConfigFile' "$T/metadata.desktop"
cat /etc/sddm.conf.d/zz-mikos.conf | sed 's/^/    /'

step "Anmeldebildschirm im Testmodus laden (20 Sekunden)"
id tester >/dev/null 2>&1 || useradd -m tester
rc=0
runuser -u tester -- env QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
  QML2_IMPORT_PATH="$T/components/" QT_IM_MODULE=qtvirtualkeyboard \
  timeout 20 sddm-greeter-qt6 --test-mode --theme "$T" > /tmp/greeter.log 2>&1 || rc=$?
echo "    Rückgabewert: $rc  (124 = lief bis zum Abbruch nach 20 Sekunden, also geladen)"
sed 's/^/    /' /tmp/greeter.log | head -n 80
echo "--- Meldungen mit Fehlern:"
grep -inE 'error|cannot|not found|unavailable|failed|is not a type|no such' /tmp/greeter.log | sed 's/^/    /' | head -n 40 || echo "    keine"

# Werkzeug für den Hintergrund (seit 10.12.2026): ein eigenes Bild setzen, den Anmeldebildschirm
# damit laden, zurücksetzen. Die Dateien des Pakets bleiben dabei unverändert.
if [[ -x /usr/lib/mikos/sddm-hintergrund ]]; then
  step "Eigener Hintergrund über das Werkzeug von mikos-sddm"
  install -d /tmp/bilder && cp "$T/backgrounds/mikos.png" "/tmp/bilder/mein bild.png"
  /usr/lib/mikos/sddm-hintergrund setzen "/tmp/bilder/mein bild.png" | sed 's/^/    gesetzt: /'
  sed 's/^/    /' "$T/configs/mikos.conf.user"
  ls -la /var/lib/mikos-sddm | sed 's/^/    /'
  if /usr/lib/mikos/sddm-hintergrund setzen /etc/passwd 2> /tmp/helfer.log; then
    echo "    FEHLER: /etc/passwd wurde als Bild angenommen"; exit 1
  fi
  sed 's/^/    abgelehnt (richtig): /' /tmp/helfer.log
  # Über pkexec aufgerufen (PKEXEC_UID gesetzt) liest der Helfer mit den Rechten des Aufrufers:
  # ein Bild, das nur root lesen darf, lehnt er ab; eines, das der Aufrufer lesen darf, nimmt er.
  install -d -m700 /root/nur-root && cp "/tmp/bilder/mein bild.png" /root/nur-root/bild.png
  if PKEXEC_UID=$(id -u tester) /usr/lib/mikos/sddm-hintergrund setzen /root/nur-root/bild.png 2> /tmp/helfer.log; then
    echo "    FEHLER: Bild, das nur root lesen darf, wurde für einen Benutzer übernommen"; exit 1
  fi
  sed 's/^/    abgelehnt (richtig): /' /tmp/helfer.log
  PKEXEC_UID=$(id -u tester) /usr/lib/mikos/sddm-hintergrund setzen "/tmp/bilder/mein bild.png" > /dev/null \
    || { echo "    FEHLER: Bild, das der Aufrufer lesen darf, wurde abgelehnt"; exit 1; }
  echo "    mit den Rechten des Aufrufers gelesen: ja"
  rc=0
  runuser -u tester -- env QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
    QML2_IMPORT_PATH="$T/components/" QT_IM_MODULE=qtvirtualkeyboard \
    timeout 20 sddm-greeter-qt6 --test-mode --theme "$T" > /tmp/greeter2.log 2>&1 || rc=$?
  echo "    Rückgabewert mit eigenem Hintergrund: $rc"
  grep -inE 'error|cannot|not found|failed|hintergrund' /tmp/greeter2.log | sed 's/^/    /' | head -n 20 || echo "    keine Meldungen mit Fehlern"
  { pacman -Qkk mikos-sddm 2>&1 || true; } | tail -n 2 | sed 's/^/    /'
  /usr/lib/mikos/sddm-hintergrund zuruecksetzen
  [[ ! -e $T/configs/mikos.conf.user && -z $(ls /var/lib/mikos-sddm) ]] && echo "    zurückgesetzt: .user-Datei und Bild sind weg" \
    || { echo "    FEHLER: Zurücksetzen hat Reste hinterlassen"; exit 1; }
  # Beim Entfernen des Pakets räumt es auf, was der Helfer angelegt hat
  /usr/lib/mikos/sddm-hintergrund setzen "/tmp/bilder/mein bild.png" > /dev/null
  pacman -Rdd --noconfirm mikos-sddm > /dev/null
  [[ ! -e $T && ! -e /var/lib/mikos-sddm ]] && echo "    entfernt: keine Reste unter $T und /var/lib/mikos-sddm" \
    || { echo "    FEHLER: Nach dem Entfernen liegen noch Reste:"; ls -laR "$T" /var/lib/mikos-sddm 2>&1 | head -n 20; exit 1; }
fi
