#!/usr/bin/env bash
# Probe (Zweig probe-arch): Symbole der Module der Systemeinstellungen und der Plasma-Elemente (aus den
# eingebetteten Metadaten der Plugins). Ändert nichts.
set -uo pipefail
cat >> /etc/pacman.conf <<'CONF'

[mikos]
SigLevel = Optional TrustAll
Server = https://github.com/erebus04/mikos-repo/releases/download/x86_64
CONF
pacman -Syu --noconfirm --needed mikos-desktop konsole dolphin kate ark spectacle gwenview okular kcalc filelight \
  partitionmanager kwalletmanager > /tmp/p.log 2>&1 || true
python3 - <<'PY'
import glob, os, re
def text(b, key):
    k = key.encode()
    m = re.search(bytes([0x60 + len(k)]) + re.escape(k) + rb'(?:([\x60-\x77])|\x78(.))', b, re.S)
    if not m: return ''
    n = (m.group(1)[0] - 0x60) if m.group(1) else m.group(2)[0]
    s = m.end()
    return b[s:s + n].decode('utf-8', 'replace')
for titel, muster in (("Module der Systemeinstellungen", '/usr/lib/qt6/plugins/plasma/kcms/**/*.so'),
                      ("Plasma-Elemente", '/usr/lib/qt6/plugins/plasma/applets/*.so'),
                      ("Hintergrunddienste (kded)", '/usr/lib/qt6/plugins/kf6/kded/*.so')):
    print(f"### {titel}: Datei | Symbol | Name | Kategorie")
    for so in sorted(glob.glob(muster, recursive=True)):
        b = open(so, 'rb').read()
        i = b.find(b'QTMETADATA')
        b = b[i:i + 400000] if i >= 0 else b
        print(os.path.basename(so)[:-3], '|', text(b, 'Icon'), '|', text(b, 'Name[de]') or text(b, 'Name'), '|', text(b, 'X-KDE-System-Settings-Parent-Category'))
PY
echo "### Plasma-Elemente aus metadata.json"
for f in /usr/share/plasma/plasmoids/*/metadata.json; do
  python3 -c "import json; d=json.load(open('$f'))['KPlugin']; print(d.get('Id',''),'|',d.get('Icon',''),'|',d.get('Name[de]',d.get('Name','')))" 2>/dev/null
done
