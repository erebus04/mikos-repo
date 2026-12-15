#!/usr/bin/env bash
# Gemeinsame Teile für den Bau auf reinem Arch Linux (seit 12.12.2026). Wird von
# build.sh, source-state.sh und den Proben eingebunden. Gebaut wird gegen
# die offiziellen Paketquellen von Arch (core, extra), ohne die Paketquellen von CachyOS.

# Spiegel, von dem source-state.sh die Paketlisten liest (pacman im Container nutzt seine eigene Liste)
ARCH_MIRROR="${ARCH_MIRROR:-https://geo.mirror.pkgbuild.com}"
# shellcheck disable=SC2034  # benutzt von source-state.sh
ARCH_REPOS=(core extra)
# Release dieses Repos, in dem die Paketquelle liegt, und die Vorstufe, in die gebaut und in der
# geprüft wird, bevor etwas dorthin übernommen wird (build.yml, promote.sh)
MIKOS_TAG="${MIKOS_TAG:-x86_64}"
# shellcheck disable=SC2034  # benutzt von promote.sh
MIKOS_VORSTUFE="x86_64-vorstufe"

prepare_arch() {
  pacman-key --init > /dev/null 2>&1 || true
  # (Anders als bei CachyOS kennt pacman von Arch keine Einstellung DisableSandboxNetwork; sie ist
  # hier auch nicht nötig.)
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
