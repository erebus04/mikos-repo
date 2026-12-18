#!/usr/bin/env bash
# Probe (18.12.2026): Lizenzangabe von Arch für den Plasma Login Manager und seine Bildschirmtastatur; dazu, ob die
# Abhängigkeiten von mikos-desktop (Stand der Paketquelle) noch einen X-Server oder SDDM nachziehen.
set -u
pacman -Sy > /dev/null 2>&1
for p in plasma-login-manager plasma-keyboard kconfig; do pacman -Si "$p" | grep -E '^(Name|Version|Licenses)'; done
echo "### kwriteconfig6: neue Datei, Rechte, geschachtelte Gruppen"
pacman -S --noconfirm --needed kconfig > /dev/null 2>&1
cd /tmp && rm -f k.conf && kwriteconfig6 --file /tmp/k.conf --group Greeter --group Wallpaper --group org.kde.image --group General --key Image "file:///var/lib/mikos/anmeldung/hintergrund.png"; echo "ende=$?"
kwriteconfig6 --file /tmp/k.conf --group Greeter --key WallpaperPluginId org.kde.image; stat -c '%a %U' /tmp/k.conf; cat /tmp/k.conf
printf '[Autologin]\nUser=mike\n' > /tmp/k2.conf; chmod 600 /tmp/k2.conf
kwriteconfig6 --file /tmp/k2.conf --group Greeter --group Wallpaper --group org.kde.image --group General --key Image "file:///x.png"; stat -c '%a' /tmp/k2.conf; cat /tmp/k2.conf
kwriteconfig6 --file /tmp/k2.conf --group Greeter --group Wallpaper --group org.kde.image --group General --key Image --delete; echo "löschen ende=$?"; cat /tmp/k2.conf; ls -la /tmp/k2.conf
