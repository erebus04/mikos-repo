#!/usr/bin/env bash
# Probe (18.12.2026), dritter Teil zum Plasma Login Manager: Quelltext der Fassung von Arch lesen – welche
# Einstellungsdateien, Abschnitte und Schlüssel gibt es, was überträgt „Plasma-Einstellungen anwenden“, wie wird
# der Hintergrund abgelegt? Es wird nichts gebaut und nichts gestartet. Wegwerf-Container.
set -u
zeige() { echo; echo "### $*"; }
pacman -Sy --noconfirm --needed git > /dev/null 2>&1
v=$(pacman -Si plasma-login-manager | sed -n 's/^Version *: *\([0-9.]*\).*/\1/p')
cd /tmp && { git clone -q --depth 1 --branch "v$v" https://invent.kde.org/plasma/plasma-login-manager.git plm 2> /dev/null \
  || git clone -q --depth 1 --branch "v$v" https://github.com/KDE/plasma-login-manager.git plm; } || { echo "Quelltext v$v nicht abrufbar"; exit 0; }
cd plm || exit 0
zeige "Fassung $v, Stand: $(git log -1 --format='%h %ad %s' --date=short)"
zeige "README"; grep -vE '^\s*$' README.md | cut -c1-220 | head -90
zeige "Dateien (ohne Übersetzungen)"; git ls-files | grep -vE '^po/|^LICENSES/' | head -200
zeige "Einstellungs-Beschreibungen (kcfg)"; for f in $(git ls-files | grep -E '\.kcfgc?$'); do echo "--- $f"; grep -vE '^\s*$' "$f" | cut -c1-200 | head -80; done
zeige "Mitgelieferte Einstellungsdateien und Vorgaben"; for f in $(git ls-files | grep -E '(\.conf(\.in)?|defaults[^/]*|\.pam|pam\.d/.*)$' | grep -vE '^po/|dbus|tmpfiles|sysusers'); do echo "--- $f"; grep -vE '^\s*$' "$f" | cut -c1-200 | head -60; done
zeige "Abschnitte und Schlüssel des Dienstes (Makros Section/Entry)"
grep -rnE 'Section\s*\(|Entry\s*\(|Config\s*\(' --include='*.h' --include='*.cpp' src | grep -vE '^\S+:[0-9]+:\s*//' | cut -c1-230 | head -90
zeige "Pfade: wo wird gelesen und geschrieben"
grep -rnE '"[^"]*(plasmalogin\.conf|conf\.d|defaults\.conf|state\.conf|/var/lib|wallpapers|\.config|kwinoutputconfig|kdeglobals|plasmarc|kcminputrc|kscreen|fonts|kxkbrc|kwinrc)[^"]*"' --include='*.cpp' --include='*.h' --include='*.qml' --include='CMakeLists.txt' --include='*.cmake' --include='*.in' . | grep -vE '^\./po/|autotests' | cut -c1-240 | head -80
zeige "„Plasma-Einstellungen anwenden“: was übertragen wird"
for f in $(grep -rlE 'synchronizeSettings|syncAttempted|"sync"' --include='*.cpp' . | head -6); do echo "--- $f"; grep -nE 'sync|copy|QStringLiteral\("[^"]*rc"\)|kdeglobals|kwin|kscreen|cursor|font|xkb|plasmarc|kcminput|Group|writeEntry|args\[' "$f" | cut -c1-220 | head -70; done
zeige "Automatische Anmeldung, zuletzt angemeldet, Sitzung"
grep -rnE 'Autologin|Relogin|RememberLast|LastUser|LastSession|PreselectedSession|MinimumUid|HideUsers' --include='*.cpp' --include='*.h' --include='*.kcfg' --include='*.qml' . | grep -vE '^\./po/|autotests' | cut -c1-220 | head -50
zeige "Mehrere Bildschirme, Skalierung, Textkonsole, X11"
grep -rnEi 'screen|scale|hidpi|vt\b|switch.*vt|x11|xorg' --include='*.md' --include='CMakeLists.txt' . | grep -vE '^\./po/' | cut -c1-200 | head -30
grep -rnE 'DisplayServer|X11User|x11-user|XServer|Xorg|"/usr/bin/X"' --include='*.cpp' --include='*.h' src | cut -c1-200 | head -20
