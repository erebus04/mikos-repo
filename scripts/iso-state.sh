#!/usr/bin/env bash
# Gibt aus, wovon das ISO abhängt: den Stand des Ordners iso/ im Quell-Repo, einen Fingerabdruck
# der Bauskripte hier und den laufenden Monat. Ändert sich eine dieser Zeilen gegenüber dem
# veröffentlichten Stand (iso-state.txt im Release "iso"), wird ein neues ISO gebaut – also bei
# Änderungen am ISO-Profil und sonst einmal im Monat, damit das ISO nicht veraltet.
# Die MikOS-Pakete gehören nicht dazu: Der Installer holt sie bei der Installation aus dem Netz.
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
