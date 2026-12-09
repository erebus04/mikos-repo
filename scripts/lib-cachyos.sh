# Gemeinsamer Baustein der Bauskripte (wird mit "." eingelesen, läuft als root in einem
# Arch-Linux-Container): macht aus dem Container ein System mit den Paketquellen von CachyOS in
# der Ausbaustufe x86-64-v3 – dieselben Pakete in denselben Versionen wie auf einem MikOS-Rechner.
#
# Nötig für Pakete, die übersetzt werden und zu den Bibliotheken des Zielsystems passen müssen
# (Vela nutzt interne Qt-Schnittstellen und muss gegen die Qt-Version gebaut sein, die auf dem
# Rechner läuft).

CACHYOS_KEY=F3B607488DB35A47
CACHYOS_MIRROR="${CACHYOS_MIRROR:-https://mirror.cachyos.org/repo}"
CACHYOS_V3_REPOS=(cachyos-v3 cachyos-core-v3 cachyos-extra-v3)

add_cachyos_repos() {
  local levels
  levels="$(/lib64/ld-linux-x86-64.so.2 --help)"
  if [[ "$levels" != *"x86-64-v3 (supported"* ]]; then
    echo "FEHLER: Dieser Bau-Rechner beherrscht x86-64-v3 nicht; die CachyOS-Pakete laufen hier nicht." >&2
    return 1
  fi
  pacman-key --init      # schadet nicht, wenn der Schlüsselbund schon eingerichtet ist
  local ok=0 try
  for try in 1 2 3 4 5; do
    if pacman-key --recv-keys "$CACHYOS_KEY" --keyserver keyserver.ubuntu.com; then ok=1; break; fi
    echo "    Schlüsselserver antwortet nicht (Versuch $try), neuer Versuch in 20 Sekunden"; sleep 20
  done
  (( ok )) || { echo "FEHLER: Der Schlüssel von CachyOS ließ sich nicht laden." >&2; return 1; }
  pacman-key --lsign-key "$CACHYOS_KEY"

  # Das pacman von CachyOS schottet Installationsskripte vom Netz ab. In einem Container ohne
  # Sonderrechte geht das nicht; pacman führt die Skripte dann gar nicht aus. Deshalb abschalten.
  # (Das pacman von Arch kennt die Einstellung noch nicht und meldet sie nur als unbekannt.)
  grep -q '^DisableSandboxNetwork' /etc/pacman.conf || sed -i '/^\[options\]/a DisableSandboxNetwork' /etc/pacman.conf

  if ! grep -q '^\[cachyos-v3\]' /etc/pacman.conf; then
    # Die v3-Pakete tragen die Architektur x86_64_v3; pacman muss beide annehmen.
    sed -i -E 's/^#?[[:space:]]*Architecture[[:space:]]*=.*/Architecture = x86_64 x86_64_v3/' /etc/pacman.conf
    grep -qx 'Architecture = x86_64 x86_64_v3' /etc/pacman.conf \
      || { echo "FEHLER: Architektur in /etc/pacman.conf nicht gefunden." >&2; return 1; }
    local block="" r
    for r in "${CACHYOS_V3_REPOS[@]}"; do
      block+="[$r]\nServer = $CACHYOS_MIRROR/x86_64_v3/\$repo\n\n"
    done
    block+="[cachyos]\nServer = $CACHYOS_MIRROR/x86_64/\$repo\n"
    # wie auf einem CachyOS-Rechner: vor den Arch-Quellen, damit die CachyOS-Fassung gewinnt
    sed -i "/^\[core\]\$/i$block" /etc/pacman.conf
    grep -q '^\[cachyos-v3\]' /etc/pacman.conf \
      || { echo "FEHLER: Die CachyOS-Paketquellen ließen sich nicht eintragen." >&2; return 1; }
  fi
}
