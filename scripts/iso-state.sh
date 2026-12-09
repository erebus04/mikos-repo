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
git clone -q --depth 1 --branch "$ISO_SOURCE_BRANCH" "$ISO_SOURCE_URL" "$tmp/src"
echo "iso-profil $ISO_SOURCE_URL $ISO_SOURCE_BRANCH $(git -C "$tmp/src" rev-parse HEAD:iso)"
echo "bauskripte $(cat "$root/scripts/build-iso.sh" "$root/scripts/iso-state.sh" "$root/iso.conf" "$root/.github/workflows/iso.yml" | sha256sum | cut -c1-16)"
echo "monat $(date -u +%Y-%m)"
