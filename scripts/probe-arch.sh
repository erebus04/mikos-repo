#!/usr/bin/env bash
# Probe (nur zum Klären, Zweig probe-arch): Was hätte MikOS auf reinem Arch Linux? In einem
# Container ohne CachyOS-Paketquellen: Welche Pakete gibt es in den Arch-Paketquellen, welche nur
# im AUR (mit Pflegezustand), was fehlt ganz? Dazu: Was können archinstall und archiso, und lassen
# sich die MikOS-Pakete (Desktop Studio samt Selbsttest, Vela) gegen Arch bauen?
set -uo pipefail
step() { printf '\n==> %s\n' "$*"; }
BRANCH="${PROBE_BRANCH:-main}"

step "Reines Arch Linux"
pacman -Syu --noconfirm --needed base-devel git jq > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
grep -E '^\[|^Architecture' /etc/pacman.conf | sed 's/^/    /'
echo "    Rechner kann: $(/usr/lib/ld-linux-x86-64.so.2 --help 2>/dev/null | grep -E 'x86-64-v[234] \(supported' | sed 's/ (.*//' | xargs)"

check() {  # <Überschrift> <Paket …>
  echo "--- $1"; shift
  local p info repo ver aur
  for p in "$@"; do
    if info=$(LC_ALL=C pacman -Si "$p" 2>/dev/null); then
      repo=$(sed -n 's/^Repository *: //p' <<< "$info" | head -n 1); ver=$(sed -n 's/^Version *: //p' <<< "$info" | head -n 1)
      printf '    %-30s Arch %-8s %s\n' "$p" "$repo" "$ver"
    else
      aur=$(curl -fsS --retry 2 "https://aur.archlinux.org/rpc/v5/info?arg[]=$p" 2>/dev/null \
        | jq -r '.results[0] // empty | "\(.Version) · \(.NumVotes) Stimmen · Pfleger \(.Maintainer // "keiner") · geändert \(.LastModified | todate[:10])\(if .OutOfDate then " · als veraltet markiert" else "" end)"')
      if [[ -n $aur ]]; then printf '    %-30s AUR  %s\n' "$p" "$aur"
      else
        # vielleicht stellt ein anderes Paket es bereit
        local prov; prov=$(LC_ALL=C pacman -Ssq "^$p\$" 2>/dev/null | head -n 1)
        printf '    %-30s FEHLT%s\n' "$p" "${prov:+ (Suche findet: $prov)}"
      fi
    fi
  done
}

step "Was MikOS braucht – in Arch, im AUR oder nirgends"
check "Start, Bootmenü, Snapshots" limine limine-mkinitcpio-hook limine-entry-tool limine-snapper-sync snapper snap-pac btrfs-assistant btrfs-progs mkinitcpio plymouth efibootmgr
check "Kernel" linux linux-lts linux-zen linux-hardened linux-cachyos linux-cachyos-lts linux-cachyos-bore linux-lqx linux-xanmod
check "Grafik und Treiber" mesa vulkan-radeon vulkan-intel nvidia-open nvidia-open-dkms nvidia-open-lts nvidia-utils chwd
check "Plasma und Drucken" plasma-meta plasma-workspace plasma-login-manager sddm kvantum aurorae layer-shell-qt kirigami qqc2-desktop-style breeze konsole dolphin discover flatpak print-manager system-config-printer cups cups-filters ipp-usb nss-mdns
check "Programme von MikOS" onlyoffice-bin helium-browser-bin freecad orca-slicer orca-slicer-bin
check "Vela" wlroots0.20 xdg-terminal-exec xdg-desktop-portal-wlr shaderc qt6-wayland
check "Werkzeuge" pacman-contrib paru yay vulkan-tools fastfetch zram-generator ananicy-cpp scx-scheds power-profiles-daemon reflector rate-mirrors arch-update shelly octopi
check "Installer und ISO" archiso archinstall calamares calamares-git
check "Eigene Pakete von CachyOS (zum Vergleich)" cachyos-settings cachyos-hooks cachyos-kernel-manager cachyos-packageinstaller cachy-update cachyos-hello

step "archinstall: Bootloader, Dateisystem, Snapshots"
pacman -S --noconfirm --needed archinstall archiso > /dev/null 2>&1
pacman -Q archinstall archiso | sed 's/^/    /'
lib=$(python -c 'import archinstall, os; print(os.path.dirname(archinstall.__file__))' 2>/dev/null)
echo "    Ort: $lib"
grep -rhoE '^\s+(Systemd|Grub|Efistub|Limine|Refind)\s*=\s*.*' "$lib/lib/models/bootloader.py" 2>/dev/null | sed 's/^ */    Bootloader: /'
grep -rlE 'snapper|Snapper' "$lib" 2>/dev/null | sed "s|$lib/|    Snapper erwähnt in: |" | head -n 5
grep -rhoE 'class SnapshotType[^:]*:|^\s+(Snapper|Timeshift)\s*=.*' "$lib" 2>/dev/null | sed 's/^ */    /' | head -n 6
grep -rhoE 'limine-(mkinitcpio-hook|snapper-sync|entry-tool)' "$lib" 2>/dev/null | sort -u | sed 's/^/    nennt: /'
echo "--- archiso: Profile"; ls /usr/share/archiso/configs/ | sed 's/^/    /'
grep -E 'bootmodes|^arch=' /usr/share/archiso/configs/releng/profiledef.sh | sed 's/^/    releng: /'

step "MikOS-Pakete gegen Arch bauen (Zweig $BRANCH)"
id builder > /dev/null 2>&1 || useradd -m builder
echo 'builder ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/builder
install -d -o builder -g builder /build /build/out
{ echo 'PACKAGER="MikOS Probe <noreply@github.com>"'; echo "OPTIONS+=('!debug')"; echo 'MAKEFLAGS="-j'"$(nproc)"'"'; } >> /etc/makepkg.conf
as_builder() { runuser -u builder -- "$@"; }
as_builder git clone -q --branch "$BRANCH" https://github.com/erebus04/mikos.git /build/mikos
echo "    Stand: $(as_builder git -C /build/mikos log -1 --format='%h %s')"
deps_of() {  # <Paket> – Abhängigkeiten laut .SRCINFO, je mit Herkunft
  local d=/build/mikos/packages/$1
  as_builder bash -c 'cd "$1" && makepkg --printsrcinfo' _ "$d" 2> /dev/null \
    | awk '$1 == "depends" || $1 == "makedepends" { print $3 }' | sed -E 's/[<>=].*//' | sort -u
}
for pkg in mikos-settings mikos-boot mikos-desktop mikos-sddm mikos-theme-kde mikos-theme-gtk mikos-icons mikos-desktop-studio mikos-vela; do
  mapfile -t deps < <(deps_of "$pkg")
  missing=()
  for p in "${deps[@]}"; do
    [[ $p == mikos-* ]] && continue
    pacman -Si "$p" > /dev/null 2>&1 || pacman -Ssq "^$p\$" > /dev/null 2>&1 || missing+=("$p")
  done
  echo "    $pkg: ${#deps[@]} Abhängigkeiten${missing[*]:+, nicht in Arch: ${missing[*]}}"
done
build() {  # <Paket>
  local d=/build/mikos/packages/$1 t0=$SECONDS
  mapfile -t deps < <(deps_of "$1")
  pacman -S --noconfirm --needed "${deps[@]}" > /tmp/deps.log 2>&1 || { echo "    $1: Abhängigkeiten nicht installierbar"; tail -n 8 /tmp/deps.log | sed 's/^/      /'; return 1; }
  if as_builder env PKGDEST=/build/out bash -c 'cd "$1" && makepkg --force --nodeps --noconfirm' _ "$d" > "/tmp/build-$1.log" 2>&1; then
    echo "    $1: gebaut in $(( SECONDS - t0 )) s – $(cd /build/out && ls "$1"-[0-9r]*.pkg.tar.zst 2>/dev/null | head -n 1)"
    grep -E 'test result|Selbsttest: [0-9]+ Seiten' "/tmp/build-$1.log" | sed 's/^/      /' | head -n 6
  else
    echo "    $1: BAU FEHLGESCHLAGEN nach $(( SECONDS - t0 )) s"; tail -n 40 "/tmp/build-$1.log" | sed 's/^/      /'
  fi
}
pacman -Q qt6-base kirigami rust | sed 's/^/    /'
build mikos-desktop-studio
build mikos-vela
echo "--- Ende"
