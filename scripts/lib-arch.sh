#!/usr/bin/env bash
# Gemeinsame Teile für den Bau auf reinem Arch Linux (Zweig arch, seit 12.12.2026). Wird von
# build.sh, source-state.sh und den Proben eingebunden. Ersetzt lib-cachyos.sh: Gebaut wird gegen
# die offiziellen Paketquellen von Arch (core, extra), ohne die Paketquellen von CachyOS.

# Spiegel, von dem source-state.sh die Paketlisten liest (pacman im Container nutzt seine eigene Liste)
ARCH_MIRROR="${ARCH_MIRROR:-https://geo.mirror.pkgbuild.com}"
ARCH_REPOS=(core extra)
# Release dieses Repos, in dem die Paketquelle des Zweigs liegt
MIKOS_TAG="${MIKOS_TAG:-x86_64-arch}"

prepare_arch() {
  pacman-key --init > /dev/null 2>&1 || true
  # pacman 7 lädt in einer abgeschotteten Umgebung; im Container fehlt ihr das Netz
  grep -q '^DisableSandboxNetwork' /etc/pacman.conf || sed -i '/^\[options\]/a DisableSandboxNetwork' /etc/pacman.conf
  portable_build_flags
}

# Für jeden Rechner bauen, nie für den Prozessor des Bau-Rechners. Arch baut für x86-64 (ohne
# Stufe); Pakete, die mehr brauchen (Vela: x86-64-v3), legen das in ihrem PKGBUILD selbst fest.
portable_build_flags() {
  install -d /etc/makepkg.conf.d
  cat > /etc/makepkg.conf.d/zz-mikos.conf <<'CONF'
CFLAGS="${CFLAGS//-march=native/-march=x86-64 -mtune=generic}"
CXXFLAGS="${CXXFLAGS//-march=native/-march=x86-64 -mtune=generic}"
RUSTFLAGS="${RUSTFLAGS//-C target-cpu=native/}"
CONF
}

check_build_flags() {
  local flags
  flags="$(bash -c 'set -e; . /etc/makepkg.conf; for f in /etc/makepkg.conf.d/*.conf; do . "$f"; done
                    printf "CFLAGS=%s\nCXXFLAGS=%s\nRUSTFLAGS=%s\n" "$CFLAGS" "$CXXFLAGS" "$RUSTFLAGS"' | tr -s ' ')" \
    || { echo "FEHLER: Die Einstellungen von makepkg ließen sich nicht lesen." >&2; return 1; }
  printf '%s\n' "$flags" | sed 's/^/    /'
  if [[ $flags == *native* ]]; then
    echo "FEHLER: makepkg würde für den Prozessor dieses Bau-Rechners übersetzen (native)." >&2
    return 1
  fi
}
