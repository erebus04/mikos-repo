#!/usr/bin/env bash
# Neue Fassungen der fremden Programme (pakete/): beim Hersteller nachsehen und übernehmen.
#
#   fassungen.sh                         vergleichen und ausgeben; schreibt eine Zeile je Paket nach
#                                        $FASSUNGEN_AUS (Vorgabe /tmp/fassungen.txt): paket alt neu
#   fassungen.sh uebernehmen <paket>     die neueste Fassung in pakete/<paket>/PKGBUILD eintragen,
#                                        Prüfsummen neu bilden, Quellen (bei Helium samt Signatur)
#                                        prüfen. Braucht Arch mit pacman-contrib; makepkg läuft als
#                                        Benutzer „builder“ (wird angelegt), nie als root.
#
# Ändert nur Dateien unter pakete/. Festschreiben und Bauen macht die Aktion „Fassungen prüfen“.
set -euo pipefail
ROOT="$(cd "$(dirname "$(realpath "$0")")/.." && pwd)"
AUS="${FASSUNGEN_AUS:-/tmp/fassungen.txt}"
PAKETE=(helium-browser-bin limine-mkinitcpio-hook limine-snapper-sync spacenavd spnavcfg)

die() { echo "FEHLER: $*" >&2; exit 1; }

hole() {  # <Adresse> – mit Anmeldung bei GitHub, wenn ein Schlüssel da ist (sonst 60 Abfragen je Stunde)
  local kopf=()
  [[ $1 == https://api.github.com/* && -n ${GITHUB_TOKEN:-} ]] && kopf=(-H "Authorization: Bearer $GITHUB_TOKEN")
  curl -fsSL --proto '=https' --retry 3 --max-time 60 "${kopf[@]}" "$1" 2> /dev/null
}

# Neueste Fassung beim Hersteller. Nur Zahlen und Punkte gelten als Fassung.
neueste() {  # <paket>
  local v
  case $1 in
    helium-browser-bin)
      v=$(hole https://api.github.com/repos/imputnet/helium-linux/releases/latest | python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])' 2> /dev/null || true) ;;
    limine-mkinitcpio-hook)
      v=$(hole 'https://gitlab.com/api/v4/projects/Zesko%2Flimine-entry-tool/repository/tags?per_page=50' \
            | python3 -c 'import json,sys; print("\n".join(t["name"] for t in json.load(sys.stdin)))' 2> /dev/null | grep -E '^[0-9]+(\.[0-9]+)+$' | sort -V | tail -n 1 || true) ;;
    limine-snapper-sync)
      v=$(hole 'https://gitlab.com/api/v4/projects/Zesko%2Flimine-snapper-sync/repository/tags?per_page=50' \
            | python3 -c 'import json,sys; print("\n".join(t["name"] for t in json.load(sys.stdin)))' 2> /dev/null | grep -E '^[0-9]+(\.[0-9]+)+$' | sort -V | tail -n 1 || true) ;;
    spacenavd | spnavcfg)  # Tags des Spacenav-Projekts heißen v1.4
      v=$(hole "https://api.github.com/repos/FreeSpacenav/$1/tags?per_page=50" \
            | python3 -c 'import json,sys; print("\n".join(t["name"].removeprefix("v") for t in json.load(sys.stdin)))' 2> /dev/null | grep -E '^[0-9]+(\.[0-9]+)+$' | sort -V | tail -n 1 || true) ;;
    *) die "Unbekanntes Paket: $1" ;;
  esac
  [[ $v =~ ^[0-9]+(\.[0-9]+)+$ ]] || die "$1: Der Hersteller nennt keine brauchbare Fassung (${v:-nichts})."
  echo "$v"
}

hier() { sed -n 's/^pkgver=//p' "$ROOT/pakete/$1/PKGBUILD" | head -n 1; }

# Ist $2 neuer als $1?
neuer() { [[ $1 != "$2" && $(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1) == "$2" ]]; }

vergleichen() {
  : > "$AUS"
  local p alt neu offen=0
  for p in "${PAKETE[@]}"; do
    alt=$(hier "$p")
    # Ein Hersteller, der gerade nicht antwortet, soll die anderen nicht verdecken.
    if ! neu=$(neueste "$p" 2> /dev/null); then
      printf '  %-24s %s  (nicht prüfbar – der Hersteller antwortet nicht)\n' "$p" "$alt"
      offen=1
      continue
    fi
    if neuer "$alt" "$neu"; then
      printf '  %-24s %s → %s  (neu)\n' "$p" "$alt" "$neu"
      echo "$p $alt $neu" >> "$AUS"
    else
      printf '  %-24s %s  (aktuell)\n' "$p" "$alt"
    fi
  done
  return $((offen * 2))
}

uebernehmen() {  # <paket>
  local p=$1 alt neu d
  [[ " ${PAKETE[*]} " == *" $p "* ]] || die "Unbekanntes Paket: $p"
  d="$ROOT/pakete/$p"
  alt=$(hier "$p"); neu=$(neueste "$p")
  neuer "$alt" "$neu" || { echo "$p ist aktuell ($alt)."; return 0; }
  command -v updpkgsums > /dev/null || die "updpkgsums fehlt (Paket pacman-contrib)."
  id builder > /dev/null 2>&1 || useradd -m builder
  local arbeit; arbeit=$(mktemp -d /tmp/fassung.XXXXXX)
  cp -R "$d" "$arbeit/"; chown -R builder: "$arbeit"
  sed -i -E "s/^pkgver=.*/pkgver=$neu/; s/^pkgrel=.*/pkgrel=1/" "$arbeit/$p/PKGBUILD"
  # Schlüssel des Herstellers: aus dessen eigenem Repo; makepkg prüft danach gegen den im PKGBUILD
  # festgelegten Fingerabdruck – ein anderer Schlüssel nützte einem Angreifer nichts.
  if grep -q '^validpgpkeys=' "$arbeit/$p/PKGBUILD"; then
    hole https://raw.githubusercontent.com/imputnet/helium-linux/main/pubkey.asc > "$arbeit/schluessel.asc"
    runuser -u builder -- gpg --batch --import "$arbeit/schluessel.asc" 2> /dev/null || die "Der Schlüssel des Herstellers ließ sich nicht einlesen."
  fi
  runuser -u builder -- bash -c 'cd "$1" && updpkgsums' _ "$arbeit/$p" || die "$p: Die Quellen von $neu ließen sich nicht laden."
  # Prüfsummen und – wo vorhanden – Signatur gegen die geladenen Quellen prüfen
  runuser -u builder -- bash -c 'cd "$1" && makepkg --verifysource --nodeps' _ "$arbeit/$p" || die "$p: Die Quellen von $neu bestehen die Prüfung nicht (Signatur?)."
  cp "$arbeit/$p/PKGBUILD" "$d/PKGBUILD"
  rm -rf "$arbeit"
  echo "$p: $alt → $neu eingetragen."
  echo "$p $alt $neu" > "$AUS"
}

case "${1:-}" in
  "") vergleichen ;;
  uebernehmen) [[ $# == 2 ]] || die "fassungen.sh uebernehmen <paket>"; uebernehmen "$2" ;;
  *) die "fassungen.sh [uebernehmen <paket>]" ;;
esac
