#!/usr/bin/env bash
# Probe (nur zum Klären, Zweig probe-arch): Kernel- und Treiberpakete in den Arch-Paketquellen –
# für die Seite „System“ von Desktop Studio auf reinem Arch (Zweig arch).
set -uo pipefail
step() { printf '\n==> %s\n' "$*"; }

step "Reines Arch Linux"
pacman -Syu --noconfirm --needed base-devel git jq pacman-contrib > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }

step "Kernel und Kopfdateien"
pacman -Sl core extra | awk '$2 ~ /^linux(-[a-z]+)?(-headers)?$/ { print "    " $1 "/" $2 " " $3 }'

step "NVIDIA"
pacman -Sl core extra multilib 2>/dev/null | awk '$2 ~ /nvidia/ { print "    " $1 "/" $2 " " $3 }'
for p in nvidia-open nvidia-open-lts nvidia-open-dkms nvidia nvidia-lts nvidia-dkms nvidia-utils; do
  if info=$(LC_ALL=C pacman -Si "$p" 2>/dev/null); then
    echo "--- $p"
    grep -E '^(Version|Depends On|Provides|Conflicts With|Replaces|Description)' <<< "$info" | sed 's/^/    /'
  else
    echo "--- $p: nicht in den Paketquellen"
  fi
done

step "Grafik und Hilfsprogramme (Treiberprofile von chwd ohne chwd)"
for p in mesa vulkan-radeon vulkan-intel vulkan-nouveau vulkan-swrast vulkan-virtio lib32-mesa \
         virtualbox-guest-utils open-vm-tools spice-vdagent qemu-guest-agent xf86-video-amdgpu \
         intel-media-driver libva-intel-driver libva-mesa-driver vulkan-mesa-layers; do
  v=$(LC_ALL=C pacman -Si "$p" 2>/dev/null | sed -n 's/^Version *: //p' | head -n 1)
  printf '    %-26s %s\n' "$p" "${v:-FEHLT}"
done

step "Liquorix"
grep -A3 '^\[liquorix\]' /etc/pacman.conf || echo "    nicht eingetragen (wie erwartet)"
curl -fsS --max-time 30 https://liquorix.net/linux-liquorix.sh -o /tmp/lqx.sh && grep -nE 'pacman|keyserver|recv|Server|SigLevel|archlinux|repo' /tmp/lqx.sh | head -30

step "Fertig"
