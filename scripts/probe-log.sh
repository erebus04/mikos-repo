#!/usr/bin/env bash
# Probe: das Layout-Protokoll von Mikes Notebook (Anhang an Issue 1) auswerten
set -uo pipefail
mkdir -p /tmp/anhang && cd /tmp/anhang || exit 1
curl -sSL --max-time 120 -o layout.log https://github.com/user-attachments/files/36268509/layout.log || exit 1
echo "== Größe: $(wc -c < layout.log) Bytes, $(wc -l < layout.log) Zeilen; $(file -b layout.log | cut -c1-60)"
echo "== alle Layouts (Art, id, Geometrie), nach Häufigkeit"
grep -a -o 'QQuick[A-Za-z_0-9]*Layout[A-Za-z_0-9]*(0x[0-9a-f]*, [^)]*)' layout.log | sort | uniq -c | sort -rn | head -n 60
echo "== ein ganzer Umlauf"
a=$(grep -a -n 'updatePolish() ENTERING' layout.log | sed -n '3p' | cut -d: -f1)
b=$(grep -a -n 'updatePolish() ENTERING' layout.log | sed -n '7p' | cut -d: -f1)
echo "Zeilen $a bis $b"
sed -n "${a},${b}p" layout.log | grep -a -v 'QQuickGridLayoutItem::invalidate()\|calling QQuickLayout::invalidate\|invalidateItem' | cut -c18-250 | head -n 330
