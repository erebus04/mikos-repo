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
echo "==> Paketquelle in Ordnung"
