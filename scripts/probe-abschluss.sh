#!/usr/bin/env bash
# Probe für die Abschlussprüfung des Umsetzungsauftrags vom 16.12.2026 (veröffentlicht nichts):
#   1. Lizenzangaben von Arch Linux zu den Paketen, auf denen die MikOS-Pakete aufbauen (für docs/LIZENZEN.md)
#   2. namcap über die veröffentlichten MikOS-Pakete (nur als Bericht)
set -uo pipefail
REPO_URL="https://github.com/erebus04/mikos-repo/releases/download/x86_64"
pacman -Syu --noconfirm --needed namcap curl libarchive > /tmp/pacman.log 2>&1 || { tail -n 20 /tmp/pacman.log; exit 1; }
# multilib braucht es nicht; die MikOS-Quelle für die eigenen Pakete
printf '\n[mikos]\nSigLevel = Optional TrustAll\nServer = %s\n' "$REPO_URL" >> /etc/pacman.conf
pacman -Sy > /dev/null 2>&1

echo "==> 1. Lizenzen laut Arch (pacman -Si)"
for p in qt6-base qt6-declarative qt6-svg qt6-wayland qt6-virtualkeyboard kirigami qqc2-desktop-style breeze breeze-icons breeze-gtk \
         kimageformats libjxl libplasma plasma-workspace plasma-desktop kwin sddm layer-shell-qt inter-font hicolor-icon-theme \
         pacman pacman-contrib fakeroot polkit vulkan-tools archlinux-appstream-data squashfs-tools curl coreutils util-linux \
         snapper snap-pac btrfs-progs btrfs-assistant limine plymouth zram-generator flatpak fwupd ufw cups cups-filters ipp-usb nss-mdns avahi \
         tlp power-profiles-daemon fish fastfetch networkmanager pipewire wireplumber wlroots0.20 wayland mesa xorg-xwayland \
         linux linux-lts linux-firmware archlinux-wallpaper freecad archiso systemd cryptsetup \
         helium-browser-bin limine-mkinitcpio-hook limine-snapper-sync \
         mikos-settings mikos-desktop mikos-boot mikos-cockpit mikos-sddm mikos-stil mikos-symbole mikos-vela; do
  info=$(LC_ALL=C pacman -Si "$p" 2> /dev/null) || { printf 'LIZENZ\t%s\t(nicht in den Paketquellen)\n' "$p"; continue; }
  printf 'LIZENZ\t%s\t%s\t%s\t%s\n' "$p" \
    "$(sed -n 's/^Repository *: //p' <<< "$info" | head -n 1)" \
    "$(sed -n 's/^Licenses *: //p' <<< "$info" | head -n 1)" \
    "$(sed -n 's/^URL *: //p' <<< "$info" | head -n 1)"
done

echo
echo "==> 2. namcap über die veröffentlichten MikOS-Pakete (Bericht)"
mkdir -p /tmp/pk && cd /tmp/pk
curl -fsSL -o mikos.db "$REPO_URL/mikos.db" || { echo "mikos.db nicht ladbar"; exit 1; }
bsdtar -xOf mikos.db '*/desc' | awk '/^%FILENAME%$/ { getline; print }' | sort > namen.txt
while IFS= read -r f; do
  curl -fsSL -o "$f" "$REPO_URL/$f" || { echo "NAMCAP	$f	(nicht ladbar)"; continue; }
  echo "--- $f"
  namcap "$f" 2>&1 | sed 's/^/NAMCAP\t/' | head -n 60
done < namen.txt
echo "==> fertig"
