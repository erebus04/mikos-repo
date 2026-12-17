#!/usr/bin/env bash
# Probe (17.12.2026): Welche Pakete installiert MikOS, woher kommt jedes, und was hängt woran?
# Anlass: Mike sah bei der Installation tesseract. Nur Lesen der Paketlisten von Arch und MikOS; installiert
# wird in diesem Wegwerf-Container nur das Werkzeug zum Auswerten.
set -u
zeige() { echo; echo "### $*"; }
printf '\n[mikos]\nSigLevel = Optional TrustAll\nServer = https://github.com/erebus04/mikos-repo/releases/download/x86_64\n' >> /etc/pacman.conf
pacman -Sy --noconfirm --needed expac pacman-contrib python git archiso > /dev/null 2>&1 || { echo "Werkzeuge ließen sich nicht installieren"; exit 1; }
git clone -q --depth 1 -b "${PROBE_BRANCH:-main}" https://github.com/erebus04/mikos.git /mikos || exit 1
inst=/mikos/iso/overlay/airootfs/usr/local/bin/mikos-installieren
# die Listen des Installers, wie sie im Skript stehen
# shellcheck disable=SC1090
source <(sed -n '/^BASE_PACKAGES=/p; /^DESKTOP_PACKAGES=(/,/^)/p' "$inst")
printf '%s\n' "${BASE_PACKAGES[@]}" "${DESKTOP_PACKAGES[@]}" intel-ucode amd-ucode > /tmp/gewollt.txt
zeige "Vom Installer verlangt: $(wc -l < /tmp/gewollt.txt) Pakete"
tr '\n' ' ' < /tmp/gewollt.txt; echo
# was pacman daraus macht, in ein leeres System gerechnet
mkdir -p /leer/var/lib/pacman
pacman --root /leer --dbpath /leer/var/lib/pacman -Sy > /dev/null 2>&1
pacman --root /leer --dbpath /leer/var/lib/pacman -Sp --noconfirm --print-format '%n' $(cat /tmp/gewollt.txt) > /tmp/alles.txt 2> /tmp/alles.err \
  || { echo "pacman konnte die Liste nicht auflösen:"; head -20 /tmp/alles.err; }
zeige "pacman installiert daraus: $(wc -l < /tmp/alles.txt) Pakete"
# Angaben zu allen Paketen der Quellen: Name, installierte Größe, Größe zum Laden, hängt ab von, stellt bereit, wahlweise
expac -S '%n\t%m\t%k\t%E\t%P\t%o\t%r\t%d' > /tmp/quellen.tsv
# Live-System: Paketliste des veröffentlichten ISO und die beiden Listen, aus denen es gebaut ist
curl -fsSL -o /tmp/live.txt "$(curl -fsSL https://api.github.com/repos/erebus04/mikos-repo/releases/tags/iso | python3 -c "
import json,sys
print([a['browser_download_url'] for a in json.load(sys.stdin)['assets'] if a['name'].endswith('.pkgs.txt')][0])")" || echo "Paketliste des ISO nicht geladen"
grep -v '^#' /usr/share/archiso/configs/releng/packages.x86_64 | grep . > /tmp/releng.txt
grep -v '^#' /mikos/iso/live-pakete.txt | sed 's/#.*//' | grep -o '[^ ]\+' > /tmp/livepakete.txt
python3 - <<'PY'
import collections, re
def lies(p): return [l.strip() for l in open(p) if l.strip()]
info = {}
for l in open('/tmp/quellen.tsv', encoding='utf-8', errors='replace'):
    f = l.rstrip('\n').split('\t')
    if len(f) < 8 or f[0] in info: continue
    name = lambda s: re.split(r'[<>=:]', s)[0]
    info[f[0]] = dict(m=int(f[1] or 0), k=int(f[2] or 0), dep=[name(x) for x in f[3].split()], prov=[name(x) for x in f[4].split()],
                      opt=[name(x) for x in f[5].split('  ') if x], repo=f[6], desc=f[7])
MB = lambda b: f"{b/1048576:7.1f}"
META = ('mikos-desktop', 'mikos-boot')
def auswerten(titel, menge, wurzeln, verdacht, szenarien=()):
    menge = [p for p in menge if p in info]; drin = set(menge)
    wer = {}
    for p in menge:
        wer[p] = p
        for v in info[p]['prov']: wer.setdefault(v, p)
    # Meta-Pakete sind Listen: ihre Einträge zählen als ausdrücklich verlangt, sie selbst halten nichts fest
    kinder = {p: ([] if p in META else sorted({wer[d] for d in info[p]['dep'] if d in wer and wer[d] != p})) for p in menge}
    eltern = collections.defaultdict(list)
    for p, ks in kinder.items():
        for k in ks: eltern[k].append(p)
    wurzeln = [w for w in wurzeln if w in drin]
    def huelle(ws):
        seen, st = set(), list(ws)
        while st:
            x = st.pop()
            if x in seen: continue
            seen.add(x); st.extend(kinder.get(x, []))
        return seen
    voll = huelle(wurzeln)
    print(f"\n=== {titel}: {len(menge)} Pakete, installiert {MB(sum(info[p]['m'] for p in menge))} MiB, zu laden {MB(sum(info[p]['k'] for p in menge))} MiB; ausdrücklich verlangt: {len(wurzeln)}; über Abhängigkeiten erreicht: {len(voll)}")
    nicht = sorted(drin - voll)
    if nicht: print(f"  nicht über die Abhängigkeiten erklärt ({len(nicht)}; Gruppen, Auswahl von pacman): {' '.join(nicht[:40])}")
    print("\n  -- die 45 größten (MiB installiert | Paket | direkt verlangt von)")
    for p in sorted(menge, key=lambda p: -info[p]['m'])[:45]:
        e = eltern.get(p, []); print(f"  {MB(info[p]['m'])}  {p:34s} {'(ausdrücklich) ' if p in wurzeln else ''}{', '.join(e[:6])}{' …' if len(e) > 6 else ''}")
    print("\n  -- was jedes ausdrücklich verlangte Paket allein mitbringt (fiele weg, wenn man es wegließe; MiB | Zahl | Paket | Beispiele)")
    zeilen = []
    for w in wurzeln:
        ohne = huelle([x for x in wurzeln if x != w]); weg = voll - ohne
        zeilen.append((sum(info[p]['m'] for p in weg), len(weg), w, sorted(weg - {w}, key=lambda p: -info[p]['m'])[:6]))
    for g, n, w, bsp in sorted(zeilen, reverse=True)[:90]:
        if g >= 524288: print(f"  {MB(g)}  {n:3d}  {w:30s} {', '.join(bsp)}")
    for name, weg_w in szenarien:
        weg_w = [x for x in weg_w if x in wurzeln]
        ohne = huelle([x for x in wurzeln if x not in weg_w]); weg = voll - ohne
        print(f"\n  -- Wenn wegfiele: {name} ({' '.join(weg_w)})\n     {len(weg)} Pakete, {MB(sum(info[p]['m'] for p in weg)).strip()} MiB installiert, {MB(sum(info[p]['k'] for p in weg)).strip()} MiB weniger zu laden")
        print('     ' + ', '.join(f"{p} ({info[p]['m']/1048576:.0f})" for p in sorted(weg, key=lambda p: -info[p]['m'])[:28]))
    print("\n  -- Verdächtige: kürzester Weg von einem verlangten Paket")
    for v in verdacht:
        treffer = [p for p in menge if re.fullmatch(v, p)]
        for t in treffer:
            # Breitensuche rückwärts bis zu einer Wurzel
            weg, q = {t: None}, collections.deque([t]); ziel = None
            while q:
                x = q.popleft()
                if x in wurzeln and x != t: ziel = x; break
                for e in eltern.get(x, []):
                    if e not in weg: weg[e] = x; q.append(e)
            pfad = []
            x = ziel
            while x: pfad.append(x); x = weg[x]
            alle = sorted(eltern.get(t, []))
            print(f"  {t} ({MB(info[t]['m']).strip()} MiB): {' -> '.join(pfad) if pfad else ('selbst verlangt' if t in wurzeln else 'kein Weg gefunden')}   | direkt verlangt von: {', '.join(alle) or '-'}")
    return drin, wurzeln, kinder, eltern
verdacht = [r'tesseract.*', r'leptonica', r'qt6-webengine', r'qt5-.*', r'kf5-.*|k.*5$', r'gtk[234]', r'webkit.*', r'llvm-libs|llvm', r'python', r'java-.*|jdk.*|jre.*',
            r'ghostscript', r'texlive.*', r'opencv.*', r'vlc.*|libvlc', r'ffmpeg', r'mesa', r'noto-fonts-cjk|noto-fonts-extra', r'gst-plugins-bad.*', r'samba|smbclient', r'cups',
            r'plasma-login-manager', r'oxygen.*', r'krdp|freerdp.*', r'kup|bup', r'plasma-vault', r'drkonqi', r'gdb', r'qt6-webview|qt6-pdf', r'breeze5|plasma5.*', r'discover', r'plasma-welcome',
            r'btrfs-assistant', r'xorg-server|xorg-xwayland', r'qt6-tools|qt6-doc|qt6-examples', r'boost-libs', r'mariadb.*|postgresql.*', r'nodejs', r'rust', r'gcc', r'kdeconnect|kio-extras']
gewollt = lies('/tmp/gewollt.txt'); alles = lies('/tmp/alles.txt')
# mikos-desktop und mikos-boot sind selbst Listen: ihre Abhängigkeiten als „ausdrücklich“ mitzählen
wurzeln = list(gewollt)
for meta in ('mikos-desktop', 'mikos-boot', 'mikos-settings', 'mikos-sddm'):
    wurzeln += [d for d in info.get(meta, {}).get('dep', [])]
wurzeln = list(dict.fromkeys(wurzeln))
wurzeln = [x for x in wurzeln if x not in META]
szen = [('Oxygen (alter Stil, Icons, Mauszeiger, Klänge)', ['oxygen', 'oxygen-sounds']),
        ('Werkzeuge zum Paketbau', ['base-devel']),
        ('Werkzeuge zum Paketbau und git', ['base-devel', 'git']),
        ('Absturzmelder von KDE', ['drkonqi']),
        ('Fernzugriff RDP', ['krdp']),
        ('Plasma Login Manager (MikOS nimmt SDDM)', ['plasma-login-manager']),
        ('Tresore und Sicherungen', ['plasma-vault', 'kup']),
        ('Bildschirmfoto-Programm', ['spectacle']),
        ('Okular, Gwenview, Spectacle zusammen', ['okular', 'gwenview', 'spectacle']),
        ('alles, was Freigeben-Menü und Online-Konten verlangt', ['spectacle', 'gwenview', 'okular', 'dolphin', 'kate', 'ark', 'kdeplasma-addons', 'plasma-workspace', 'plasma-desktop']),
        ('kleine Liste: Oxygen, Login Manager, RDP, Absturzmelder', ['oxygen', 'oxygen-sounds', 'plasma-login-manager', 'krdp', 'drkonqi']),
        ('FreeCAD', ['freecad']),
        ('LTS-Kernel', ['linux-lts'])]
drin, w, kinder, eltern = auswerten('Installiertes System', alles, wurzeln, verdacht, szen)
print("\n  -- wer verlangt direkt: purpose, kaccounts-integration, signon-ui, qt6-webengine, gdb, guile, python, tesseract")
for p in ('purpose', 'kaccounts-integration', 'signon-ui', 'qt6-webengine', 'gdb', 'guile', 'tesseract', 'kio-extras', 'smbclient', 'qt6-virtualkeyboard', 'plasma-keyboard', 'union'):
    if p in drin: print(f"  {p} ({info[p]['m']/1048576:.1f} MiB): {', '.join(sorted(eltern.get(p, []))) or '-'}   | {info[p]['desc']}")
print("\n  -- ausdrücklich verlangt, mit Beschreibung (zum Durchsehen)")
for x in sorted(w): print(f"  {x:34s} {info[x]['m']/1048576:7.1f}  {info[x]['desc'][:90]}")
print("\n  -- alle Pakete, die tesseract direkt oder indirekt verlangen (im installierten System)")
if 'tesseract' in drin:
    seen, st = set(), ['tesseract']
    while st:
        x = st.pop()
        for e in eltern.get(x, []):
            if e not in seen: seen.add(e); st.append(e)
    print('  ' + ', '.join(sorted(seen)))
    for p in sorted(drin):
        if p.startswith('tesseract'): print(f"  {p}: {info[p]['desc']}  | wahlweise bei: {', '.join(sorted(q for q in drin if any(o == p or o.startswith('tesseract') for o in info[q]['opt'])))}")
else: print('  tesseract ist nicht in der Liste')
print("\n  -- Gruppen: woraus besteht base-devel, und was davon ist drin?")
try:
    live = [l.split()[0] for l in lies('/tmp/live.txt')]
    releng = lies('/tmp/releng.txt'); lp = lies('/tmp/livepakete.txt')
    lszen = [('Sichern und Klonen', ['clonezilla', 'partclone', 'partimage', 'ddrescue', 'testdisk', 'fsarchiver']),
             ('der Installer von Arch und Cloud-Einrichtung', ['archinstall', 'cloud-init']),
             ('Editoren und Konsolenprogramme', ['vim', 'mc', 'lynx', 'irssi', 'tmux', 'screen', 'lftp', 'grml-zsh-config']),
             ('Netzwerk-Diagnose und VPN', ['nmap', 'tcpdump', 'bind', 'ldns', 'openconnect', 'openvpn', 'vpnc', 'pptpclient', 'xl2tpd', 'wireguard-tools', 'rp-pppoe', 'ppp', 'wvdial', 'usb_modeswitch', 'dnsmasq', 'ndisc6', 'darkhttpd', 'openssh', 'sshfs']),
             ('Netzwerk-Start und fremde Dateisysteme', ['mkinitcpio-nfs-utils', 'nbd', 'nfs-utils', 'open-iscsi', 'bcachefs-tools', 'jfsutils', 'udftools', 'xfsprogs', 'f2fs-tools', 'nilfs-utils', 'lvm2', 'mdadm', 'dmraid']),
             ('Schlüssel und Smartcards', ['sequoia-sq', 'openpgp-card-tools', 'tpm2-tools', 'tpm2-tss', 'pcsclite']),
             ('weitere Bootmanager', ['grub', 'refind', 'syslinux', 'edk2-shell', 'memtest86+', 'memtest86+-efi']),
             ('Bedienhilfen der Konsole', ['brltty', 'espeakup', 'terminus-font']),
             ('alles zusammen (ohne Bootmanager und Bedienhilfen)', ['clonezilla', 'partclone', 'partimage', 'ddrescue', 'testdisk', 'fsarchiver', 'archinstall', 'cloud-init', 'vim', 'mc', 'lynx', 'irssi', 'tmux', 'screen', 'lftp', 'grml-zsh-config', 'nmap', 'tcpdump', 'bind', 'ldns', 'openconnect', 'openvpn', 'vpnc', 'pptpclient', 'xl2tpd', 'rp-pppoe', 'wvdial', 'usb_modeswitch', 'dnsmasq', 'ndisc6', 'darkhttpd', 'mkinitcpio-nfs-utils', 'nbd', 'nfs-utils', 'open-iscsi', 'bcachefs-tools', 'jfsutils', 'udftools', 'sequoia-sq', 'openpgp-card-tools', 'tpm2-tools'])]
    print("  releng: " + ' '.join(releng))
    auswerten('Live-System des ISO vom 17.12.', live, list(dict.fromkeys(releng + lp)), [r'tesseract.*', r'python', r'qt6-webengine', r'llvm-libs', r'mesa', r'linux-firmware.*', r'gcc|gcc-libs', r'perl', r'git', r'vim.*|nano', r'grml-zsh-config|zsh', r'lynx|irssi|tmux|screen', r'nmap|tcpdump', r'open-vm-tools|hyperv|qemu-guest-agent|virtualbox-guest-utils-nox', r'clonezilla|partclone|partimage|ddrescue|testdisk', r'broadcom-wl|b43-fwcutter', r'cloud-init', r'pv|rsync', r'espeakup|brltty|edk2-shell', r'memtest86\+.*', r'mkinitcpio-nfs-utils|nbd|nfs-utils', r'openconnect|openvpn|vpnc|wireguard-tools|ppp|pptpclient|xl2tpd|rp-pppoe', r'xfsprogs|jfsutils|f2fs-tools|nilfs-utils|udftools|exfatprogs|ntfs-3g|reiserfsprogs|bcachefs-tools', r'modemmanager|usb_modeswitch|wvdial', r'sof-firmware|alsa-utils', r'foot-terminfo|kitty-terminfo|rxvt-unicode-terminfo|tmux'], lszen)
    print(f"\n  Listen des Live-Systems: releng {len(releng)} Pakete, iso/live-pakete.txt {len(lp)} Pakete")
    print("  live-pakete.txt: " + ' '.join(lp))
except Exception as e: print('Live-System nicht ausgewertet:', e)
PY
zeige "tesseract laut pacman: wer verlangt es (alle Quellen)?"
pactree -s -r -d 1 tesseract 2>&1 | head -30
zeige "Sprachdaten von tesseract: was würde installiert (pacman wählt bei einer Auswahl das erste)?"
grep -i '^tesseract' /tmp/alles.txt
expac -S '%n: stellt bereit %P' tesseract-data-afr tesseract-data-eng tesseract-data-deu tesseract-data-osd 2>&1 | head -5
zeige "base-devel (Abhängigkeiten)"; expac -S '%E' base-devel
