#!/usr/bin/env bash
# Probe: Wovon hängt plasma-meta ab, und wer braucht Discover?
set -uo pipefail
pacman -Sy > /dev/null 2>&1
echo "== plasma-meta: $(pacman -Si plasma-meta | awk -F': ' '/^Version/ {print $2}')"
echo "== Abhängigkeiten"
pacman -Si plasma-meta | sed -n '/^Depends On/,/^Optional Deps/p' | sed 's/^Depends On *: //; /^Optional Deps/d' | tr -s ' \n' '\n' | grep -v '^$' | tr '\n' ' '; echo
echo "== Wer braucht discover (in den Paketquellen)?"
pacman -Sii discover | sed -n '/^Required By/,/^Optional For/p' | tr -s ' ' | head -5
echo "== discover hängt ab von"
pacman -Si discover | sed -n '/^Depends On/,/^Optional Deps/p' | tr -s ' ' | head -8
echo "== Gruppe plasma"
pacman -Sgq plasma | tr '\n' ' '; echo
