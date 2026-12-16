#!/usr/bin/env bash
# Gibt aus, woraus ein ISO gebaut wurde: den Stand des Ordners iso/ im Quell-Repo, einen
# Fingerabdruck der Bauskripte hier und den Monat. Die Ausgabe liegt als iso-state.txt neben dem
# ISO im Release und dient nur zum Nachlesen. Gebaut wird ausschließlich auf Anforderung
# (siehe .github/workflows/iso.yml); verglichen wird damit nichts mehr.
set -euo pipefail
root="$(cd "$(dirname "$(realpath "$0")")/.." && pwd)"
# shellcheck disable=SC1091
. "$root/iso.conf"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# Der ISO-Bau nennt den Ordner, aus dem er gebaut hat (ISO_SOURCE_DIR) – dann steht hier genau dessen Commit.
# Ohne die Angabe (Aufruf von Hand): der jetzige Stand des Zweigs.
if [[ -n ${ISO_SOURCE_DIR:-} ]]; then
  src="$ISO_SOURCE_DIR"
else
  git clone -q --depth 1 --branch "$ISO_SOURCE_BRANCH" "$ISO_SOURCE_URL" "$tmp/src"
  src="$tmp/src"
fi
g() { git -C "$src" -c safe.directory='*' "$@"; }
echo "quell-commit $(g rev-parse HEAD)"
echo "iso-profil $ISO_SOURCE_URL $ISO_SOURCE_BRANCH $(g rev-parse HEAD:iso)"
echo "bauskripte $(cat "$root/scripts/build-iso.sh" "$root/scripts/iso-probe.sh" "$root/scripts/iso-state.sh" "$root/iso.conf" "$root/.github/workflows/iso.yml" | sha256sum | cut -c1-16)"
echo "monat $(date -u +%Y-%m)"
