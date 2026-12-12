#!/usr/bin/env bash
# Probe (nur zum Klären, Zweig probe-arch): Was chwd unter CachyOS einrichtet – gibt es die Pakete
# in den Arch-Paketquellen (core, extra, multilib) oder im AUR?
set -uo pipefail
step() { printf '\n==> %s\n' "$*"; }
step "Reines Arch Linux, multilib nur zum Nachsehen"
pacman -Syu --noconfirm --needed jq > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
grep -q '^\[multilib\]' /etc/pacman.conf || printf '\n[multilib]\nInclude = /etc/pacman.d/mirrorlist\n' >> /etc/pacman.conf
pacman -Sy > /dev/null 2>&1
grep -E '^\[' /etc/pacman.conf | sed 's/^/    /'

step "linux-firmware"
LC_ALL=C pacman -Si linux-firmware | grep -E '^(Version|Depends On|Optional Deps)' -A12 | sed 's/^/    /' | head -30

step "Pakete aus den Grafik-, Netz- und Energieprofilen von chwd"
for p in mesa lib32-mesa vulkan-radeon lib32-vulkan-radeon xf86-video-amdgpu gst-plugin-va linux-firmware-amdgpu \
         vulkan-intel lib32-vulkan-intel linux-firmware-intel intel-media-driver libva-intel-driver libva-intel-driver-irql intel-media-sdk vpl-gpu-rt opencl-mesa lib32-opencl-mesa \
         nvidia-utils egl-wayland nvidia-settings opencl-nvidia lib32-opencl-nvidia lib32-nvidia-utils libva-nvidia-driver vulkan-icd-loader lib32-vulkan-icd-loader \
         nvidia-prime switcheroo-control nvidia-580xx-utils nouveau-fw vulkan-nouveau linux-firmware-nvidia \
         vulkan-swrast xf86-video-vesa virtualbox-guest-utils open-vm-tools xf86-input-vmmouse spice-vdagent qemu-guest-agent vulkan-virtio gtkmm3 \
         broadcom-wl-dkms broadcom-wl linux-firmware-broadcom linux-firmware-marvell intel-lpmd iio-sensor-proxy cachyos-drm-awaiter chwd; do
  if info=$(LC_ALL=C pacman -Si "$p" 2>/dev/null); then
    printf '    %-26s Arch %-9s %s\n' "$p" "$(sed -n 's/^Repository *: //p' <<< "$info" | head -n1)" "$(sed -n 's/^Version *: //p' <<< "$info" | head -n1)"
  else
    aur=$(curl -fsS --retry 2 "https://aur.archlinux.org/rpc/v5/info?arg[]=$p" 2>/dev/null | jq -r '.results[0] // empty | "\(.Version) · Pfleger \(.Maintainer // "keiner") · geändert \(.LastModified | todate[:10])"')
    printf '    %-26s %s\n' "$p" "${aur:+AUR  $aur}${aur:-FEHLT}"
  fi
done

step "nvidia-utils: Sperre für nouveau, Dienste"
pacman -Sw --noconfirm nvidia-utils > /dev/null 2>&1
f=$(ls /var/cache/pacman/pkg/nvidia-utils-*.pkg.tar.zst | head -n1)
bsdtar -tf "$f" | grep -E 'modprobe.d|systemd/system/.*\.service|udev/rules' | sed 's/^/    /'
bsdtar -xOf "$f" usr/lib/modprobe.d/nvidia-utils.conf 2>/dev/null | sed 's/^/    | /'
step "Fertig"
