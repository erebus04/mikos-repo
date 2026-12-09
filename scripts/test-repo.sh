#!/usr/bin/env bash
# Prüft die veröffentlichte Paketquelle so, wie ein MikOS-Rechner sie benutzt: in einem frischen
# Arch-Linux-Container einbinden, alle Pakete laden und gegen die Datenbank prüfen, die
# Theme-Pakete vollständig installieren.
set -euo pipefail
: "${GITHUB_REPOSITORY:?}"

printf '\n[mikos]\nSigLevel = Optional TrustAll\nServer = https://github.com/%s/releases/download/x86_64\n' \
  "$GITHUB_REPOSITORY" >> /etc/pacman.conf
pacman -Syu --noconfirm

echo "==> Pakete in der Quelle"
pacman -Sl mikos
mapfile -t all < <(pacman -Slq mikos)
(( ${#all[@]} )) || { echo "FEHLER: Die Paketquelle ist leer." >&2; exit 1; }

echo "==> Alle Pakete laden und Prüfsummen vergleichen"
pacman -Sddw --noconfirm "${all[@]}"

echo "==> Theme-Pakete installieren"
pacman -S --noconfirm --needed mikos-theme-kde mikos-theme-gtk mikos-icons
for p in /usr/share/themes/Colloid-Dark-Nord/gtk-3.0/gtk.css /usr/share/Kvantum/ColloidNord \
         /usr/share/icons/Colloid-Nord-Dark/index.theme /usr/share/color-schemes/ColloidDarkNord.colors; do
  [[ -e "$p" ]] || { echo "FEHLER: $p fehlt nach der Installation." >&2; exit 1; }
done
echo "==> Systemkennung: Hook von mikos-settings"
# mikos-settings ohne seine (großen) Abhängigkeiten installieren: Der Hook muss MikOS eintragen,
# und er muss es wieder tun, nachdem ein Update von "filesystem" die Kennung zurückgesetzt hat.
pacman -S --noconfirm --needed fastfetch
pacman -Sdd --noconfirm mikos-settings
grep -qx 'NAME="MikOS"' /etc/os-release || { echo "FEHLER: Hook hat MikOS nicht eingetragen:" >&2; cat /etc/os-release >&2; exit 1; }
pacman -S --noconfirm filesystem
grep -qx 'NAME="MikOS"' /etc/os-release || { echo "FEHLER: Nach dem Update von filesystem steht MikOS nicht mehr in os-release:" >&2; cat /etc/os-release >&2; exit 1; }
grep -qx 'ID=mikos' /etc/os-release && grep -q '^ID_LIKE=.*arch' /etc/os-release || { echo "FEHLER: ID/ID_LIKE stimmen nicht" >&2; exit 1; }
cat /etc/os-release
echo "--- Terminal-Begrüßung:"
[[ -f /etc/xdg/fastfetch/config.jsonc ]] || { echo "FEHLER: fastfetch-Einstellung fehlt" >&2; exit 1; }
fastfetch --pipe --structure title:os:kernel | tee /tmp/ff.txt
grep -q 'MikOS' /tmp/ff.txt || { echo "FEHLER: fastfetch nennt MikOS nicht" >&2; exit 1; }
grep -q '/____________' /tmp/ff.txt || { echo "FEHLER: fastfetch zeigt das MikOS-Logo nicht" >&2; exit 1; }

echo "==> Paketquelle in Ordnung"
