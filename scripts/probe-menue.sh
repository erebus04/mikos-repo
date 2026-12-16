#!/usr/bin/env bash
# Probe (Zweig probe-arch): Welche Symbole fragt ein installiertes MikOS ab – Startmenü, Systemeinstellungen,
# Kategorien, Plasma-Elemente – und woher kommen sie (MikOS-Dark, Breeze, hicolor)? Grundlage für das vollständige
# Symbol-Thema von MikOS (16.12.2026). Ändert nichts.
set -uo pipefail
cat >> /etc/pacman.conf <<'CONF'

[mikos]
SigLevel = Optional TrustAll
Server = https://github.com/erebus04/mikos-repo/releases/download/x86_64
CONF
# Hooks, die im Container nicht laufen (Snapper, Kernel), stören hier nicht
pacman -Syu --noconfirm --needed mikos-desktop konsole dolphin kate ark spectacle gwenview okular kcalc filelight \
  partitionmanager kwalletmanager python-cbor2 > /tmp/p.log 2>&1 || { grep -iE "error|fehler" /tmp/p.log | head -n 20; }
pacman -Q mikos-desktop mikos-symbole breeze-icons 2>&1

# Woher kommt ein Symbol? M = MikOS-Dark (eigene Datei), V = MikOS-Dark (Verweis -> Ziel), B = Breeze, H = hicolor, P = pixmaps, - = fehlt
woher() {
  local n=$1 f
  [[ $n == /* ]] && { echo "Pfad"; return; }
  f=$(find /usr/share/icons/MikOS-Dark -name "$n.svg" 2>/dev/null | head -n 1)
  if [[ -n $f ]]; then
    if [[ -L $f ]]; then echo "V:$(basename "$(readlink -f "$f")" .svg)"; else echo "M"; fi; return
  fi
  find /usr/share/icons/breeze-dark /usr/share/icons/breeze -name "$n.svg" 2>/dev/null | grep -q . && { echo "B"; return; }
  find /usr/share/icons/hicolor -name "$n.*" 2>/dev/null | grep -q . && { echo "H"; return; }
  ls /usr/share/pixmaps/"$n".* > /dev/null 2>&1 && { echo "P"; return; }
  echo "-"
}
wert() { grep -m1 "^$2=" "$1" | cut -d= -f2-; }

echo "### Programme (Startmenü): Datei | versteckt | Symbol | Herkunft | Name | Kategorien"
for f in /usr/share/applications/*.desktop; do
  i=$(wert "$f" Icon); n=$(wert "$f" 'Name\[de\]'); [[ -z $n ]] && n=$(wert "$f" Name)
  echo "$(basename "$f" .desktop) | $(wert "$f" NoDisplay) | $i | $(woher "$i") | $n | $(wert "$f" Categories)"
done

echo "### Module der Systemeinstellungen: Modul | Symbol | Herkunft | Name | Kategorie"
python3 - <<'PY' > /tmp/kcms.txt
import glob, cbor2, os
for so in sorted(glob.glob('/usr/lib/qt6/plugins/plasma/kcms/**/*.so', recursive=True)):
    b = open(so, 'rb').read()
    i = b.find(b'QTMETADATA !')
    if i < 0: continue
    meta = None
    for off in range(12, 40):
        try:
            d = cbor2.loads(b[i+off:i+off+65536]) if False else None
        except Exception:
            pass
        try:
            from io import BytesIO
            d = cbor2.CBORDecoder(BytesIO(b[i+off:i+off+200000])).decode()
            if isinstance(d, dict) and d:
                meta = d; break
        except Exception:
            continue
    if not meta: print(os.path.basename(so), '| ? | ? | ?'); continue
    j = None
    for v in meta.values():
        if isinstance(v, dict) and 'KPlugin' in v: j = v
    if j is None: print(os.path.basename(so), '| ? |', list(meta.keys())[:5]); continue
    k = j['KPlugin']
    print(os.path.basename(so)[:-3], '|', k.get('Icon', ''), '|', k.get('Name[de]', k.get('Name', '')), '|', j.get('X-KDE-System-Settings-Parent-Category', ''))
PY
while IFS='|' read -r m i rest; do i=${i// /}; echo "$m| $i | $(woher "$i") |$rest"; done < /tmp/kcms.txt

echo "### Kategorien der Systemeinstellungen: Datei | Symbol | Herkunft | Name"
for f in /usr/share/systemsettings/categories/*.desktop; do
  i=$(wert "$f" Icon); n=$(wert "$f" 'Name\[de\]'); [[ -z $n ]] && n=$(wert "$f" Name)
  echo "$(basename "$f" .desktop) | $i | $(woher "$i") | $n"
done
echo "### Kategorien des Startmenüs: Datei | Symbol | Herkunft | Name"
for f in /usr/share/desktop-directories/*.directory; do
  i=$(wert "$f" Icon); n=$(wert "$f" 'Name\[de\]'); [[ -z $n ]] && n=$(wert "$f" Name)
  echo "$(basename "$f" .directory) | $i | $(woher "$i") | $n"
done
echo "### Plasma-Elemente: Kennung | Symbol | Herkunft | Name"
for f in /usr/share/plasma/plasmoids/*/metadata.json; do
  python3 -c "
import json,sys; d=json.load(open('$f'))['KPlugin']; print(d.get('Id',''),'|',d.get('Icon',''),'|',d.get('Name[de]',d.get('Name','')))" 2>/dev/null
done | while IFS='|' read -r k i n; do i=${i// /}; echo "$k| $i | $(woher "$i") |$n"; done
echo "### Namen von Breeze unter apps/48"
ls /usr/share/icons/breeze/apps/48 | sed 's/\.svg$//' | paste -sd' '
echo "### Verzeichnisse von MikOS-Dark"
(cd /usr/share/icons/MikOS-Dark && for d in */*; do echo "$d $(ls "$d" | wc -l)"; done | paste -sd' ')
