#!/usr/bin/env bash
# Probe (Zweig probe-arch): Welche Symbolnamen benutzen die Programme eines installierten MikOS wirklich? Sucht die
# Namen von Breeze in Programmen, Bibliotheken, QML- und Beschreibungsdateien und nennt, woher das Symbol heute kommt.
# Dazu die Module der Systemeinstellungen mit ihren Symbolen. Grundlage für das vollständige Symbol-Thema (16.12.2026).
set -uo pipefail
cat >> /etc/pacman.conf <<'CONF'

[mikos]
SigLevel = Optional TrustAll
Server = https://github.com/erebus04/mikos-repo/releases/download/x86_64
CONF
pacman -Syu --noconfirm --needed mikos-desktop konsole dolphin kate ark spectacle gwenview okular kcalc filelight \
  partitionmanager kwalletmanager python-cbor2 binutils > /tmp/p.log 2>&1 || { grep -iE "error|fehler" /tmp/p.log | head -n 20; }
ls -d /usr/lib/qt6/plugins/plasma/kcms/* 2>&1 | paste -sd' '
python3 - <<'PY'
import glob, os, io, re, subprocess, collections
import cbor2

# --- Module der Systemeinstellungen ---
print("### Module der Systemeinstellungen: Modul | Symbol | Name | Kategorie")
for so in sorted(glob.glob('/usr/lib/qt6/plugins/plasma/kcms/**/*.so', recursive=True)):
    b = open(so, 'rb').read()
    i = b.find(b'QTMETADATA !')
    meta = None
    for off in range(12, 24):
        try:
            d = cbor2.CBORDecoder(io.BytesIO(b[i + off:i + off + 400000])).decode()
        except Exception:
            continue
        if isinstance(d, dict) and d:
            meta = d
            break
    j = None
    if meta:
        for v in meta.values():
            if isinstance(v, dict) and 'KPlugin' in v:
                j = v
    if not j:
        print(os.path.basename(so), '| ? | ? | ?')
        continue
    k = j['KPlugin']
    print(os.path.basename(so)[:-3], '|', k.get('Icon', ''), '|', k.get('Name[de]', k.get('Name', '')), '|', j.get('X-KDE-System-Settings-Parent-Category', ''))

# --- Namen von Breeze mit Bereich ---
bereich = collections.defaultdict(set)
for theme in ('breeze', 'breeze-dark'):
    for p in glob.glob(f'/usr/share/icons/{theme}/*/*/*.svg'):
        ctx = p.split('/')[5]
        bereich[os.path.basename(p)[:-4]].add(ctx)
namen = set(bereich)

# --- MikOS-Dark ---
mikos = {}
for p in glob.glob('/usr/share/icons/MikOS-Dark/*/*/*.svg'):
    n = os.path.basename(p)[:-4]
    mikos[n] = os.path.basename(os.path.realpath(p))[:-4] if os.path.islink(p) else '='

# --- Dateien aller Pakete durchsuchen ---
dateien = subprocess.run(['pacman', '-Qlq'], capture_output=True, text=True).stdout.split('\n')
weg = re.compile(r'^/usr/share/(icons|locale|doc|man|help|i18n|zoneinfo|X11/locale|fonts|kf6/locale|qt6/translations|qt6/phrasebooks|hwdata|misc|terminfo|perl5|vim|gtk-doc|info)/|^/usr/include/|^/usr/lib/(python|perl|gcc|go|firmware|modules|ruby|node)|\.(a|h|hpp|png|jpg|svgz?|gz|xz|zst|ttf|otf|wav|ogg|pyc|mo|qm|gpg)$')
token = re.compile(rb'[a-z0-9][a-z0-9.+_-]{1,80}')
gefunden = collections.Counter()
gelesen = 0
for f in dateien:
    if not f or f.endswith('/') or weg.search(f) or not os.path.isfile(f) or os.path.islink(f):
        continue
    try:
        if os.path.getsize(f) > 300_000_000:
            continue
        b = open(f, 'rb').read()
    except Exception:
        continue
    gelesen += 1
    for t in set(token.findall(b)):
        try:
            s = t.decode()
        except Exception:
            continue
        for kand in (s, s.removesuffix('-symbolic')):
            if kand in namen:
                gefunden[kand] += 1
print(f"### Durchsucht: {gelesen} Dateien; gefunden: {len(gefunden)} von {len(namen)} Namen von Breeze")
print("### Name | Bereiche | Dateien | MikOS (= eigene Datei, sonst Ziel des Verweises, - = von Breeze)")
for n, c in sorted(gefunden.items(), key=lambda x: (-x[1], x[0])):
    print(n, '|', ','.join(sorted(bereich[n])), '|', c, '|', mikos.get(n, '-'))
PY
