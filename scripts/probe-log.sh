#!/usr/bin/env bash
# Probe: das Layout-Protokoll von Mikes Notebook (Anhang an Issue 1) auswerten
set -uo pipefail
mkdir -p /tmp/anhang && cd /tmp/anhang || exit 1
curl -sSL --max-time 120 -o layout.log https://github.com/user-attachments/files/36268509/layout.log || exit 1
echo "== Größe: $(wc -c < layout.log) Bytes, $(wc -l < layout.log) Zeilen; $(file -b layout.log | cut -c1-60)"
echo "== desktop-studio-Zeilen"; grep -n -a 'desktop-studio\]' layout.log | cut -c1-200 | tail -n 30
echo "== Zeilen ohne qt.quick.layouts"; grep -a -v '^qt.quick.layouts' layout.log | sort | uniq -c | sort -rn | cut -c1-260 | head -n 40
echo "== geometryChange"; grep -a -o 'geometryChange QRectF.*' layout.log | sort | uniq -c | sort -rn | head -n 50
echo "== rearrange"; grep -a -o 'rearrange() QSizeF.*' layout.log | sort | uniq -c | sort -rn | head -n 30
echo "== häufigste Zeilen"; cut -c1-230 layout.log | sort | uniq -c | sort -rn | head -n 70
echo "== die letzten 260 Zeilen"; tail -n 260 layout.log | cut -c1-250
