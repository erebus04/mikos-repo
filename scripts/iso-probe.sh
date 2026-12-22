#!/usr/bin/env bash
# Prüft ein MikOS-ISO, bevor es veröffentlicht wird (Umsetzungsauftrag P1-002). Das Ergebnis ist eindeutig:
#
#   Rückgabe 0   alle Prüfungen bestanden
#   Rückgabe 1   mindestens eine Prüfung gescheitert – nicht veröffentlichen
#   Rückgabe 2   nicht vollständig geprüft, weil die Testumgebung fehlt (kein QEMU, keine UEFI-Firmware, kein
#                KVM) – gilt nicht als geprüft; gescheitert ist dabei nichts
#
# Aufruf: iso-probe.sh <ISO-Datei> [Ordner für die Protokolle]   (als root, im Arch-Container mit erweiterten Rechten)
#
# Pflicht:   Datei vorhanden und lesbar; Abbild des Live-Systems unbeschädigt (Prüfsumme aus dem ISO);
#            MikOS-Bestandteile und Installer im Live-System; Start in QEMU mit UEFI; das Live-System meldet sich:
#            Anmeldedienst (Plasma Login Manager), Plasma-Sitzung, Fenster der Begrüßung, Netz, Paketquellen.
# Erweitert: Installation aus dem Live-System auf eine leere Platte (über die Tastatur, wie ein Mensch), Neustart
#            von der Platte, das installierte System meldet sich (Anmeldebildschirm, Netz, Paketquellen), Bestand der Platte.
#            Auch diese Prüfungen halten die Veröffentlichung auf. Verschlüsselte Platte, Snapshot-Start und die
#            Anmeldung am installierten System prüft scripts/test-installation.sh (im Ablauf „ISO bauen“ davor).
#
# Wie sich das System meldet: Die Probe gibt der virtuellen Maschine über SMBIOS einen systemd-Dienst mit
# (Credentials systemd.extra-unit.* – das ISO selbst bleibt unverändert). Er schreibt Zeilen „MIKOS-PROBE …“ auf
# die serielle Schnittstelle; im Live-System beobachtet er danach den Installer und meldet dessen Ende.
#
# Umgebung: MIKOS_PROBE_FALL – nur zum Prüfen der Prüfung selbst (Ablauf „ISO prüfen“):
#             beschaedigt   prüft eine beschädigte Kopie des ISO            → muss scheitern (1)
#             kein-uefi     startet QEMU ohne das ISO                       → muss scheitern (1)
#             ohne-qemu     tut, als gäbe es kein QEMU                      → nicht vollständig geprüft (2)
#           MIKOS_PROBE_NUR_PFLICHT=1 – ohne die Installation (endet dann höchstens mit 2)
#           MIKOS_PROBE_WEITER=1 – auch nach einem Fehler weiterprüfen, um alle Befunde zu sehen (das Ergebnis
#             bleibt gescheitert)
set -uo pipefail

ISO="${1:?Aufruf: iso-probe.sh <ISO-Datei> [Protokollordner]}"
LOG="${2:-/tmp/iso-probe}"
FALL="${MIKOS_PROBE_FALL:-}"
NUR_PFLICHT="${MIKOS_PROBE_NUR_PFLICHT:-0}"
REPO_URL="${MIKOS_PAKETQUELLE:-https://github.com/erebus04/mikos-repo/releases/download/x86_64}"
W="$(mktemp -d /tmp/iso-probe.XXXXXX)"
mkdir -p "$LOG"
SER="$LOG/seriell.log"; SOCK="$W/monitor.sock"; DISK="$W/platte.img"
qemu=""; loop=""

step() { printf '\n==> %s\n' "$*"; }
note() { printf '    %s\n' "$*"; }

# --- Ergebnisliste ------------------------------------------------------------------------------
declare -a ERG=()
gescheitert=0; ungeprueft=0
gut()   { ERG+=("bestanden|$1|${2:-}"); note "bestanden: $1${2:+ – $2}"; }
schlecht() { ERG+=("GESCHEITERT|$1|${2:-}"); gescheitert=$((gescheitert + 1)); printf '    GESCHEITERT: %s%s\n' "$1" "${2:+ – $2}"; }
offen() { ERG+=("nicht geprüft|$1|${2:-}"); ungeprueft=$((ungeprueft + 1)); note "nicht geprüft: $1${2:+ – $2}"; }
pruefe() {  # <Name> <Befehl …>: bestanden, wenn der Befehl gelingt
  local name="$1"; shift
  if "$@" > /dev/null 2>&1; then gut "$name"; else schlecht "$name"; fi
}

aufraeumen() {
  [[ -n $qemu ]] && { kill "$qemu" 2> /dev/null; wait "$qemu" 2> /dev/null; }
  local m
  for m in "$W/home" "$W/root" "$W/esp" "$W/log"; do mountpoint -q "$m" 2> /dev/null && umount "$m" 2> /dev/null; done
  [[ -n $loop ]] && losetup -d "$loop" 2> /dev/null
  [[ $W == /tmp/iso-probe.* ]] && find "$W" -mindepth 1 -delete 2> /dev/null
  rmdir "$W" 2> /dev/null
  return 0
}
abschluss() {
  local rc=0 z status name mehr
  step "Ergebnis"
  {
    echo "ISO: $(basename "$ISO")"
    for z in "${ERG[@]}"; do
      IFS='|' read -r status name mehr <<< "$z"
      printf '%-14s %s%s\n' "$status" "$name" "${mehr:+ – $mehr}"
    done
    if (( gescheitert )); then echo "GESAMT: GESCHEITERT ($gescheitert Prüfung(en)) – nicht veröffentlichen"
    elif (( ungeprueft )); then echo "GESAMT: NICHT VOLLSTÄNDIG GEPRÜFT ($ungeprueft Prüfung(en) ohne Ergebnis) – gilt nicht als geprüft"
    else echo "GESAMT: BESTANDEN (${#ERG[@]} Prüfungen)"; fi
  } | tee "$LOG/ergebnis.txt" | sed 's/^/    /'
  if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then
    { echo "### ISO-Probe: $(tail -n 1 "$LOG/ergebnis.txt")"; echo; echo '```'; cat "$LOG/ergebnis.txt"; echo '```'; } >> "$GITHUB_STEP_SUMMARY"
  fi
  if (( gescheitert )); then rc=1; elif (( ungeprueft )); then rc=2; fi
  aufraeumen
  exit "$rc"
}
trap 'aufraeumen' EXIT

# Ohne udev (Container) legt niemand die Gerätedateien der Partitionen an – und eine vorhandene kann von einem
# früheren Einhängen stammen und auf ein anderes Gerät zeigen (die Nummern vergibt der Kernel jedes Mal neu;
# am 16.12.2026 scheiterte daran ein Lauf: „not a valid block device“). Deshalb jedes Mal mit dem Kernel
# abgleichen und prüfen, dass sich beide Partitionen ansprechen lassen.
partitionen() {  # <Loop-Gerät>
  local l=$1 n p soll ist v
  for v in 1 2 3 4 5 6 7 8 9 10; do
    for n in 1 2; do
      p="${l}p$n"
      soll=$(cat "/sys/class/block/${p#/dev/}/dev" 2> /dev/null) || { sleep 1; continue 2; }
      ist=""; [[ -b $p ]] && ist=$(printf '%d:%d' "0x$(stat -c %t "$p")" "0x$(stat -c %T "$p")")
      if [[ $ist != "$soll" ]]; then rm -f "$p"; mknod "$p" b "${soll%:*}" "${soll#*:}"; fi
    done
    blockdev --getsize64 "${l}p1" > /dev/null 2>&1 && blockdev --getsize64 "${l}p2" > /dev/null 2>&1 && return 0
    sleep 1
  done
  return 1
}
# Bildschirmfoto: als PNG in den Protokollordner; die wichtigsten zusätzlich ins Protokoll (Base64, zum Ansehen)
mon() { echo "$1" | socat - UNIX-CONNECT:"$SOCK" > /dev/null 2>&1 || true; }
bild() {  # <Name> [zeigen]
  mon "screendump $W/$1.ppm"; sleep 1
  python3 -c 'import sys; from PIL import Image; Image.open(sys.argv[1]).save(sys.argv[2])' "$W/$1.ppm" "$LOG/$1.png" 2> /dev/null || return 0
  [[ ${2:-} == zeigen ]] && { echo "-----BEGIN $1-----"; base64 -w 0 "$LOG/$1.png"; echo; echo "-----END $1-----"; }
  return 0
}
schreibe() {  # Zeichen ohne Eingabetaste. Buchstaben, Ziffern und „ - / . _“ – so, wie sie auf der deutschen Tastatur liegen
  local text="$1" i c
  for ((i = 0; i < ${#text}; i++)); do
    c="${text:i:1}"
    case "$c" in
      [A-Z]) mon "sendkey shift-${c,,}" ;;
      z)     mon "sendkey y" ;;
      y)     mon "sendkey z" ;;
      " ")   mon "sendkey spc" ;;
      -)     mon "sendkey slash" ;;
      /)     mon "sendkey shift-7" ;;
      .)     mon "sendkey dot" ;;
      _)     mon "sendkey shift-slash" ;;
      *)     mon "sendkey $c" ;;
    esac
    sleep 0.3
  done
}
tippe() { schreibe "$1"; mon "sendkey ret"; sleep 3; }   # eine Zeile, dann Eingabe
taste() { mon "sendkey $1"; sleep 1; }                      # eine einzelne Taste: tab, spc, ret …
# Meldungen der seriellen Schnittstelle: wartet auf eine Zeile (Muster), höchstens so viele Sekunden
# Die Firmware schreibt vorher Zeichen ohne Zeilenende auf dieselbe Schnittstelle – eine Meldung steht deshalb
# nicht immer am Zeilenanfang (am 16.12.2026 gemessen). meldungen() liefert die Meldungen selbst, je eine Zeile.
meldungen() { tr -d '\r' < "$SER" 2> /dev/null | grep -ao 'MIKOS-PROBE .*' || true; }
gemeldet() { meldungen | grep -E -- "$1" > /dev/null; }
warte_auf() {  # <Muster> <Sekunden>
  local i
  for ((i = 0; i < $2; i += 5)); do
    gemeldet "$1" && return 0
    kill -0 "$qemu" 2> /dev/null || return 1
    sleep 5
  done
  gemeldet "$1"
}
wert() {  # <Abschnitt live|platte> <Schlüssel>: der gemeldete Wert
  meldungen | grep "^MIKOS-PROBE $1 $2=" | tail -n 1 | cut -d= -f2-
}
melde_pruefung() {  # <Abschnitt> <Schlüssel> <Name der Prüfung>
  local v; v=$(wert "$1" "$2")
  if [[ $v == ja ]]; then gut "$3"; else schlecht "$3" "gemeldet: ${v:-nichts}"; fi
}

# =================================================================================================
step "Datei"
if [[ ! -f $ISO || ! -r $ISO ]]; then
  schlecht "ISO-Datei vorhanden" "$ISO fehlt oder ist nicht lesbar"; abschluss
fi
groesse=$(stat -c %s "$ISO")
if (( groesse < 300 * 1024 * 1024 )); then
  schlecht "ISO-Datei vorhanden" "nur $(( groesse / 1024 / 1024 )) MiB"; abschluss
fi
gut "ISO-Datei vorhanden" "$(( groesse / 1024 / 1024 )) MiB"
if [[ -f $ISO.sha256 ]]; then
  if [[ $(sha256sum "$ISO" | cut -d' ' -f1) == "$(cut -d' ' -f1 "$ISO.sha256")" ]]; then gut "Prüfsumme der ISO-Datei (.sha256)"; else schlecht "Prüfsumme der ISO-Datei (.sha256)"; fi
fi

if [[ $FALL == beschaedigt ]]; then
  # Gegenprobe: eine Kopie, in der an drei Stellen je 4 MiB überschrieben sind
  note "Gegenprobe „beschaedigt“: geprüft wird eine beschädigte Kopie"
  cp --reflink=auto "$ISO" "$W/beschaedigt.iso"
  for anteil in 20 50 80; do
    dd if=/dev/urandom of="$W/beschaedigt.iso" bs=1M count=4 seek=$(( groesse / 1024 / 1024 * anteil / 100 )) conv=notrunc status=none
  done
  ISO="$W/beschaedigt.iso"
fi

# =================================================================================================
step "Inhalt des ISO"
if bsdtar -tf "$ISO" > "$W/inhalt.txt" 2> "$W/inhalt.err" && [[ -s $W/inhalt.txt ]]; then
  gut "ISO lesbar" "$(wc -l < "$W/inhalt.txt") Einträge"
else
  schlecht "ISO lesbar" "$(head -n 2 "$W/inhalt.err" | tr '\n' ' ')"; abschluss
fi
fehlt=""
for muster in '^arch/x86_64/airootfs\.(sfs|erofs)$' '^arch/boot/x86_64/vmlinuz-' '^arch/boot/x86_64/initramfs-' '^EFI/BOOT/BOOTx64\.EFI$'; do
  grep -qiE "$muster" "$W/inhalt.txt" || fehlt+=" $muster"
done
if [[ -z $fehlt ]]; then gut "Kernel, Initramfs, Live-Abbild und UEFI-Starter im ISO"; else schlecht "Kernel, Initramfs, Live-Abbild und UEFI-Starter im ISO" "fehlt:$fehlt"; fi
abbild=$(grep -E '^arch/x86_64/airootfs\.(sfs|erofs)$' "$W/inhalt.txt" | head -n 1)
if [[ -z $abbild ]]; then abschluss; fi
if ! bsdtar -xOf "$ISO" "$abbild" > "$W/airootfs" 2> "$W/abbild.err"; then
  schlecht "Live-Abbild unbeschädigt" "ließ sich nicht aus dem ISO lesen: $(head -n 1 "$W/abbild.err")"; abschluss
fi
soll=$(bsdtar -xOf "$ISO" arch/x86_64/airootfs.sha512 2> /dev/null | cut -d' ' -f1)
ist=$(sha512sum "$W/airootfs" | cut -d' ' -f1)
if [[ -z $soll ]]; then
  schlecht "Live-Abbild unbeschädigt" "im ISO fehlt die Prüfsumme airootfs.sha512"
elif [[ $soll == "$ist" ]]; then
  gut "Live-Abbild unbeschädigt" "SHA-512 wie im ISO vermerkt"
else
  schlecht "Live-Abbild unbeschädigt" "SHA-512 weicht ab (das ISO ist beschädigt)"; abschluss
fi

step "Bestandteile des Live-Systems"
if [[ $abbild == *.sfs ]] && unsquashfs -n -no-xattrs -d "$W/live" "$W/airootfs" \
     usr/local/bin var/lib/pacman/local etc/plasmalogin.conf home/liveuser/Desktop home/liveuser/.config/autostart \
     usr/share/applications/org.mikos.cockpit.desktop > "$W/unsquashfs.log" 2>&1; then
  awk 'FNR == 2' "$W"/live/var/lib/pacman/local/*/desc > "$W/live-pakete.txt"
  fehlt=""
  for p in mikos-settings mikos-symbole mikos-stil mikos-cockpit plasma-desktop plasma-login-manager konsole networkmanager \
           arch-install-scripts gptfdisk btrfs-progs dosfstools cryptsetup; do
    grep -qxF -- "$p" "$W/live-pakete.txt" || fehlt+=" $p"
  done
  if [[ -z $fehlt ]]; then gut "MikOS-Bestandteile im Live-System" "$(grep -c . "$W/live-pakete.txt") Pakete, darunter $(cd "$W/live/var/lib/pacman/local" && ls -d mikos-* | tr '\n' ' ')"
  else schlecht "MikOS-Bestandteile im Live-System" "fehlt:$fehlt"; fi
  inst="$W/live/usr/local/bin/mikos-installieren"
  if [[ -x $inst ]] && bash -n "$inst" 2> /dev/null && [[ -x $W/live/usr/local/bin/mikos-live-willkommen ]] \
     && [[ -f $W/live/home/liveuser/Desktop/mikos-installieren.desktop && -f $W/live/home/liveuser/.config/autostart/mikos-willkommen.desktop ]]; then
    gut "Installer verfügbar" "mikos-installieren (ausführbar, ohne Syntaxfehler), Begrüßung, Icon auf dem Desktop"
  else
    schlecht "Installer verfügbar" "mikos-installieren, die Begrüßung oder das Icon fehlt oder ist fehlerhaft"
  fi
  # (seit dem 18.12.2026 über den Plasma Login Manager: /etc/plasmalogin.conf, Abschnitt [Autologin])
  grep -q '^User=liveuser' "$W/live/etc/plasmalogin.conf" 2> /dev/null && gut "Anmeldung ohne Passwort als liveuser eingerichtet" \
    || schlecht "Anmeldung ohne Passwort als liveuser eingerichtet"
else
  tail -n 3 "$W/unsquashfs.log" 2> /dev/null | sed 's/^/    | /'
  schlecht "MikOS-Bestandteile im Live-System" "das Live-Abbild ließ sich nicht auspacken"
fi
find "$W/live" "$W/airootfs" -delete 2> /dev/null

# =================================================================================================
step "Testumgebung"
ovmf=/usr/share/edk2/x64
if [[ $FALL == ohne-qemu ]] || ! command -v qemu-system-x86_64 > /dev/null || [[ ! -f $ovmf/OVMF_CODE.4m.fd ]]; then
  [[ $FALL == ohne-qemu ]] && note "Gegenprobe „ohne-qemu“: die Probe tut, als gäbe es kein QEMU"
  offen "Start in QEMU mit UEFI" "QEMU oder die UEFI-Firmware ist nicht verfügbar"
  offen "Live-System erreicht den erwarteten Zustand" "ohne QEMU nicht prüfbar"
  offen "Installation, erster Start von der Platte" "ohne QEMU nicht prüfbar"
  abschluss
fi
if [[ -c /dev/kvm ]]; then kvm=(-enable-kvm -cpu host); hat_kvm=1; faktor=1; note "KVM: ja"
else kvm=(-cpu max); hat_kvm=0; faktor=6; note "KVM: nein – der Start wird ohne Beschleunigung geprüft (langsam), die Installation nicht"; fi

# Der Dienst, den die virtuelle Maschine mitbekommt
cat > "$W/melder.sh" <<MELDER
#!/bin/bash
exec > /dev/ttyS0 2>&1
echo
if [[ -d /run/archiso ]]; then a=live; else a=platte; fi
m() { printf 'MIKOS-PROBE %s %s\n' "\$a" "\$*"; }
w() { local n=\$1 i; shift; for ((i = 0; i < n; i += 3)); do "\$@" > /dev/null 2>&1 && return 0; sleep 3; done; return 1; }
p() { local k=\$1; shift; if "\$@" > /dev/null 2>&1; then m "\$k=ja"; else m "\$k=nein"; fi; }
spiegel() { local s; s=\$(sed -nE 's/^Server *= *//p' /etc/pacman.d/mirrorlist | head -n 1); s=\${s//\\\$repo/core}; s=\${s//\\\$arch/x86_64}; curl -fsSL --max-time 20 -o /dev/null "\$s/core.db"; }
quelle() { curl -fsSL --max-time 20 -o /dev/null "$REPO_URL/mikos.db"; }
m "beginn=\$(uname -r)"
w 240 systemctl is-active --quiet display-manager.service; p anmeldedienst systemctl is-active --quiet plasmalogin.service
if [[ \$a == live ]]; then
  w 240 pgrep -u liveuser -x plasmashell; p plasma pgrep -u liveuser -x plasmashell
  w 120 pgrep -u liveuser -f mikos-live-willkommen; p begruessung pgrep -u liveuser -f mikos-live-willkommen
  p installer test -x /usr/local/bin/mikos-installieren
  p cockpit test -x /usr/bin/mikos-cockpit
  # seit dem 17.12.2026 (MikOS Cockpit 0.38): Die Begrüßung öffnet MikOS Cockpit auf der Seite „Installieren“,
  # und der Installer nennt der Seite die Platten, die zur Wahl stehen (hier: die leere Platte der Probe)
  w 90 pgrep -u liveuser -f 'mikos-cockpit --seite installieren'; p installseite pgrep -u liveuser -f 'mikos-cockpit --seite installieren'
  # seit dem 22.12.2026: die Leiste von MikOS (nicht die von Plasma, die ein fehlendes Discover anheftet), und MikOS
  # Cockpit beurteilt das Live-System nicht wie einen eingerichteten Rechner
  leiste=/home/liveuser/.config/plasma-org.kde.plasma.desktop-appletsrc
  w 60 grep -q '^launchers=' \$leiste
  p leiste sh -c "grep -q '^launchers=.*org.kde.konsole' \$leiste && ! grep -qi discover \$leiste"
  p urteil sh -c "runuser -u liveuser -- mikos-cockpit --zustand | grep -q 'Zustand: *Live-System'"
  p platten sh -c "/usr/local/bin/mikos-installieren --platten | grep -q ^/dev/"
else
  w 120 pgrep -f plasma-login-greeter; p anmeldebild pgrep -f plasma-login-greeter
  p mikos grep -q '^NAME="MikOS"' /etc/os-release
  m "wurzel=\$(findmnt -no FSTYPE /)"
fi
w 120 quelle; p paketquelle quelle
w 60 spiegel; p archspiegel spiegel
m "gescheitert=\$(systemctl --failed --no-legend --plain | awk '{print \$1}' | paste -sd,)"
m "ende"
[[ \$a == live ]] || exit 0
l=/var/log/mikos-installieren.log; g=0; n=0
while sleep 10; do
  if pgrep -f /usr/local/bin/mikos-installieren > /dev/null; then
    g=1; n=\$((n + 1)); (( n % 6 == 1 )) && m "installer laeuft: \$(grep -a '==>' \$l 2> /dev/null | tail -n 1 | cut -c1-90)"
  elif (( g )); then
    if grep -aq 'MikOS ist auf .* installiert' \$l 2> /dev/null; then m "installation=fertig"; else m "installation=gescheitert"; tail -n 12 \$l | cut -c1-160 | while IFS= read -r z; do m "log: \$z"; done; fi
    break
  fi
done
MELDER
cat > "$W/melder.service" <<'UNIT'
[Unit]
Description=MikOS: Meldungen für die ISO-Probe
[Service]
Type=simple
LoadCredential=mikos.probe
ExecStart=/bin/bash %d/mikos.probe
UNIT
printf '[Unit]\nWants=mikos-iso-probe.service\n' > "$W/melder.dropin"
b64() { base64 -w 0 "$1"; }
smbios=(
  -smbios "type=11,value=io.systemd.credential.binary:mikos.probe=$(b64 "$W/melder.sh")"
  -smbios "type=11,value=io.systemd.credential.binary:systemd.extra-unit.mikos-iso-probe.service=$(b64 "$W/melder.service")"
  -smbios "type=11,value=io.systemd.credential.binary:systemd.unit-dropin.multi-user.target=$(b64 "$W/melder.dropin")"
)

# =================================================================================================
step "Start in QEMU (UEFI)"
cp "$ovmf/OVMF_VARS.4m.fd" "$W/vars.fd"
truncate -s 40G "$DISK"
medium=(-cdrom "$ISO")
[[ $FALL == kein-uefi ]] && { medium=(); note "Gegenprobe „kein-uefi“: QEMU startet ohne das ISO"; }
: > "$SER"
qemu-system-x86_64 -machine q35 "${kvm[@]}" -m 4096 -smp 2 \
  -drive if=pflash,format=raw,readonly=on,file="$ovmf/OVMF_CODE.4m.fd" \
  -drive if=pflash,format=raw,file="$W/vars.fd" "${medium[@]}" \
  -drive file="$DISK",format=raw,if=none,id=platte -device nvme,serial=mikosprobe,drive=platte \
  "${smbios[@]}" -serial file:"$SER" \
  -nic user,model=virtio-net-pci -vga std -display none -monitor unix:"$SOCK",server,nowait > "$LOG/qemu.log" 2>&1 &
qemu=$!
sleep 8
if ! kill -0 "$qemu" 2> /dev/null; then
  qemu=""; head -n 5 "$LOG/qemu.log" | sed 's/^/    | /'
  offen "Start in QEMU mit UEFI" "QEMU ließ sich nicht starten"
  offen "Live-System erreicht den erwarteten Zustand" "ohne QEMU nicht prüfbar"
  offen "Installation, erster Start von der Platte" "ohne QEMU nicht prüfbar"
  abschluss
fi
bild iso-1-bootmenue
grenze=$(( 420 * faktor )); [[ $FALL == kein-uefi ]] && grenze=120
if warte_auf '^MIKOS-PROBE live beginn' "$grenze"; then
  gut "Start in QEMU mit UEFI" "Kernel $(wert live beginn)"
else
  bild iso-2-kein-start zeigen
  note "serielle Schnittstelle: $(wc -c < "$SER") Bytes$( [[ -s $SER ]] && echo '; Ende:')"
  tail -c 600 "$SER" 2> /dev/null | tr -d '\r' | grep -a . | tail -n 8 | sed 's/^/    | /'
  if [[ $FALL != kein-uefi ]]; then
    # Läuft das Live-System, ohne sich zu melden? Dann im Fenster der Begrüßung nachsehen (nur zur Auskunft):
    # „n“ beendet die Frage und lässt eine Eingabezeile offen.
    note "Auskunft über die Tastatur (Bilder iso-2-auskunft-…): Dienst, Credentials, SMBIOS"
    tippe n; sleep 3
    tippe "systemctl status mikos-iso-probe --no-pager"; sleep 4; bild iso-2-auskunft-1 zeigen
    tippe "clear"; tippe "sudo find /run/credentials /run/systemd/generator.early -maxdepth 2"; sleep 3; bild iso-2-auskunft-2 zeigen
    tippe "clear"; tippe "ls /sys/firmware/dmi/entries"; tippe "systemctl --version"; sleep 3; bild iso-2-auskunft-3 zeigen
  fi
  schlecht "Start in QEMU mit UEFI" "das Live-System hat sich in $grenze Sekunden nicht gemeldet"
  offen "Live-System erreicht den erwarteten Zustand" "nicht gestartet"
  offen "Installation, erster Start von der Platte" "nicht gestartet"
  abschluss
fi
warte_auf '^MIKOS-PROBE live ende' $(( 600 * faktor )) || note "Die Meldung des Live-Systems ist unvollständig."
sleep 10; bild iso-2-live zeigen
meldungen | grep '^MIKOS-PROBE live ' | sed 's/^/    | /'
melde_pruefung live anmeldedienst "Live-System: Anmeldedienst läuft (Plasma Login Manager)"
melde_pruefung live plasma      "Live-System: Plasma-Sitzung von liveuser"
melde_pruefung live begruessung "Live-System: Fenster der Begrüßung"
melde_pruefung live installer   "Live-System: Installer vorhanden"
melde_pruefung live cockpit     "Live-System: MikOS Cockpit vorhanden"
melde_pruefung live installseite "Live-System: MikOS Cockpit ist auf der Seite „Installieren“ geöffnet"
melde_pruefung live leiste      "Live-System: Leiste von MikOS, nichts Fehlendes angeheftet"
melde_pruefung live urteil      "Live-System: MikOS Cockpit zählt keine Hinweise"
melde_pruefung live platten     "Live-System: Der Installer nennt eine Platte zur Wahl"
melde_pruefung live paketquelle "Live-System: Netz, MikOS-Paketquelle erreichbar"
melde_pruefung live archspiegel "Live-System: Paketquellen von Arch erreichbar"
live_fehler=$(wert live gescheitert)
[[ -z $live_fehler ]] || note "Hinweis: gescheiterte Dienste im Live-System: $live_fehler"

# =================================================================================================
if (( NUR_PFLICHT )); then
  offen "Installation, erster Start von der Platte" "nur die Pflichtprüfungen verlangt"
  abschluss
fi
if (( ! hat_kvm )); then
  offen "Installation, erster Start von der Platte" "ohne KVM zu langsam"
  abschluss
fi
if (( gescheitert )) && [[ ${MIKOS_PROBE_WEITER:-0} != 1 ]]; then
  offen "Installation, erster Start von der Platte" "das Live-System ist nicht in Ordnung"
  abschluss
fi

step "Installation aus dem Live-System (über die Tastatur)"
# Seit dem 17.12.2026 (MikOS Cockpit 0.38) öffnet die Begrüßung MikOS Cockpit auf der Seite „Installieren“; die
# Schreibmarke steht im Feld „Voller Name“, die einzige Platte ist gewählt. Mit der Tabulatortaste durch die Angaben:
# voller Name – Benutzer – Passwort zweimal – Rechnername (Vorgabe) – Tastatur und Zeitzone (Vorgaben; seit MikOS
# Cockpit 0.44) – Schalter „verschlüsseln“ (bleibt aus) – „darf gelöscht werden“ (Leertaste) – „MikOS installieren“
# (Leertaste). Aussehen, Programme und eine zweite Platte stehen seit 0.44 über den persönlichen Angaben und liegen
# deshalb nicht auf diesem Weg. Den Weg ohne Oberfläche (mikos-installieren --antworten) fahren weiterhin die beiden
# Start-Proben.
sleep 20
schreibe "Probe Test"; taste tab; schreibe test; taste tab; schreibe mikos1234; taste tab; schreibe mikos1234
taste tab; taste tab; taste tab; taste tab; taste tab; taste spc; sleep 2; bild iso-3-angaben zeigen
taste tab; taste spc
if warte_auf '^MIKOS-PROBE live installer laeuft' 180; then
  note "Der Installer läuft."
else
  bild iso-3-kein-installer zeigen
  schlecht "Installation aus dem Live-System" "der Installer ist nach den Eingaben nicht angelaufen (Bild iso-3-…)"; abschluss
fi
n=0
until gemeldet '^MIKOS-PROBE live installation=' || (( n >= 60 )) || ! kill -0 "$qemu" 2> /dev/null; do
  sleep 60; n=$((n + 1))
  (( n % 5 == 0 )) && { bild "iso-4-installation-$(printf '%02d' "$n")"; note "Minute $n: $(meldungen | grep 'installer laeuft' | tail -n 1 | sed 's/^.*laeuft: //')"; }
done
bild iso-4-installation-ende zeigen
if [[ $(wert live installation) == fertig ]]; then
  gut "Installation aus dem Live-System" "nach rund $n Minuten"
else
  meldungen | grep '^MIKOS-PROBE live log: ' | sed 's/^MIKOS-PROBE live log: /    | /'
  schlecht "Installation aus dem Live-System" "gemeldet: $(wert live installation | grep . || echo 'kein Ende in 60 Minuten')"; abschluss
fi

step "Neustart von der Platte"
# Die Seite hat den Fokus auf „Neu starten“ gelegt – Eingabe. Der UEFI-Eintrag von Limine steht dann vor dem Medium.
sleep 5; mon "sendkey ret"
if warte_auf '^MIKOS-PROBE platte beginn' 420; then
  gut "Erster Start von der Platte" "Kernel $(wert platte beginn)"
  warte_auf '^MIKOS-PROBE platte ende' 600 || note "Die Meldung des installierten Systems ist unvollständig."
  sleep 20; bild iso-5-erster-start zeigen
  meldungen | grep '^MIKOS-PROBE platte ' | sed 's/^/    | /'
  melde_pruefung platte anmeldedienst "Installiertes System: Anmeldedienst läuft (Plasma Login Manager)"
  melde_pruefung platte anmeldebild "Installiertes System: Anmeldebildschirm"
  melde_pruefung platte mikos       "Installiertes System: Systemkennung MikOS"
  melde_pruefung platte paketquelle "Installiertes System: Netz, MikOS-Paketquelle erreichbar"
  melde_pruefung platte archspiegel "Installiertes System: Paketquellen von Arch erreichbar"
  [[ $(wert platte wurzel) == btrfs ]] && gut "Installiertes System: Wurzel auf Btrfs" || schlecht "Installiertes System: Wurzel auf Btrfs" "gemeldet: $(wert platte wurzel)"
  platte_fehler=$(wert platte gescheitert)
  [[ -z $platte_fehler ]] || note "Hinweis: gescheiterte Dienste im installierten System: $platte_fehler"
else
  bild iso-5-kein-start zeigen
  schlecht "Erster Start von der Platte" "das installierte System hat sich in 420 Sekunden nicht gemeldet"
fi
mon "system_powerdown"
for _ in $(seq 1 45); do kill -0 "$qemu" 2> /dev/null || break; sleep 2; done
kill "$qemu" 2> /dev/null; wait "$qemu" 2> /dev/null; qemu=""

# =================================================================================================
step "Bestand der Platte"
if loop=$(losetup --find --show --partscan "$DISK"); then
  sleep 2; lsblk -o NAME,SIZE,FSTYPE,PARTLABEL "$loop" | sed 's/^/    /'
  partitionen "$loop" || note "Die Partitionen der Platte lassen sich nicht ansprechen."
  mkdir -p "$W/log" "$W/esp" "$W/root" "$W/home"
  if mount -t btrfs -o ro,subvol=@log "${loop}p2" "$W/log" 2> /dev/null; then
    sed -E 's/\x1b\[[0-9;]*m//g' "$W/log/mikos-installieren.log" > "$LOG/mikos-installieren.log" 2> /dev/null || true
    note "Protokoll des Installers gesichert ($(wc -l < "$LOG/mikos-installieren.log") Zeilen)"
    umount "$W/log"
  fi
  if mount -t vfat -o ro "${loop}p1" "$W/esp" 2> /dev/null; then
    menue=""
    for want in '^ *//linux$' '^ *//linux-lts$'; do grep -qE "$want" "$W/esp/limine.conf" 2> /dev/null || menue+=" $want"; done
    [[ -f $W/esp/EFI/BOOT/BOOTX64.EFI ]] || menue+=" EFI/BOOT/BOOTX64.EFI"
    grep -E '^ */' "$W/esp/limine.conf" 2> /dev/null | head -n 12 | sed 's/^/    | /'
    if [[ -z $menue ]]; then gut "Bootmenü: Limine mit beiden Kerneln"; else schlecht "Bootmenü: Limine mit beiden Kerneln" "fehlt:$menue"; fi
    umount "$W/esp"
  else
    schlecht "Bootmenü: Limine mit beiden Kerneln" "die EFI-Partition ist nicht lesbar"
  fi
  if mount -t btrfs -o ro,subvol=@ "${loop}p2" "$W/root" 2> /dev/null; then
    mount -t btrfs -o ro,subvol=@home "${loop}p2" "$W/home" 2> /dev/null || true
    r="$W/root"; missing=0
    awk 'FNR == 2' "$r"/var/lib/pacman/local/*/desc > "$W/platte-pakete.txt"
    have() { grep -qxF -- "$1" "$W/platte-pakete.txt"; }
    for p in linux linux-lts linux-firmware mkinitcpio limine limine-mkinitcpio-hook limine-snapper-sync snapper snap-pac btrfs-assistant \
             plymouth zram-generator networkmanager sudo base-devel git \
             plasma-desktop plasma-workspace kwin systemsettings plasma-nm plasma-pa bluedevil powerdevil xdg-desktop-portal-kde plasma-login-manager konsole dolphin kate ark \
             pipewire pipewire-pulse wireplumber noto-fonts \
             mikos-settings mikos-desktop mikos-boot mikos-cockpit mikos-stil mikos-symbole breeze breeze-gtk kde-gtk-config \
             flatpak fish fastfetch pacman-contrib ufw fwupd 7zip fuse2 squashfs-tools \
             helium-browser-bin cups cups-filters ipp-usb nss-mdns print-manager; do
      have "$p" || { note "FEHLT (Paket): $p"; missing=$((missing + 1)); }
    done
    # Seit dem 22.12.2026 nur noch auf Wunsch (Mike)
    if have freecad; then note "UNERWARTET (Paket): freecad"; missing=$((missing + 1)); fi
    for f in usr/bin/mikos-cockpit usr/lib/mikos-cockpit/system-aendern usr/lib/mikos-cockpit/hardware-regeln usr/share/applications/org.mikos.cockpit.desktop usr/share/icons/hicolor/scalable/apps/mikos-cockpit.svg usr/share/polkit-1/actions/org.mikos.cockpit.policy \
             usr/share/fish/vendor_conf.d/mikos.fish etc/xdg/fastfetch/config.jsonc usr/share/mikos/fastfetch/logo.txt \
             usr/bin/mikos-apply usr/share/mikos/defaults.conf etc/default/limine etc/kernel/cmdline \
             etc/mkinitcpio.conf.d/20-mikos-plymouth.conf etc/snapper/configs/root \
             etc/systemd/system/display-manager.service etc/systemd/system/multi-user.target.wants/NetworkManager.service \
             var/lib/mikos/firewall-eingerichtet etc/systemd/system/multi-user.target.wants/ufw.service \
             usr/share/wallpapers/MikOS usr/share/plasma/look-and-feel/org.mikos.desktop; do
      [[ -e $r/$f || -L $r/$f ]] || { note "FEHLT (Datei): /$f"; missing=$((missing + 1)); }
    done
    grep -qx 'ENABLED=yes' "$r/etc/ufw/ufw.conf" 2> /dev/null || { note "FEHLT: Firewall ist nicht eingeschaltet (/etc/ufw/ufw.conf)"; missing=$((missing + 1)); }
    # sddm, mikos-sddm, xorg-server: seit dem 18.12.2026 meldet der Plasma Login Manager an (Wayland) – der alte
    # Anmeldebildschirm und der X-Server gehören nicht mehr ins System
    for p in discover plasma-meta plasma-welcome sddm mikos-sddm xorg-server; do
      if have "$p"; then note "UNERWÜNSCHT (Paket): $p"; missing=$((missing + 1)); fi
    done
    [[ $(readlink "$r/etc/systemd/system/display-manager.service" 2> /dev/null) == */plasmalogin.service ]] \
      || { note "FEHLT: display-manager.service zeigt nicht auf plasmalogin.service"; missing=$((missing + 1)); }
    [[ -x $r/usr/lib/mikos/anmeldung-hintergrund && -f $r/usr/share/polkit-1/actions/org.mikos.anmeldung-hintergrund.policy ]] \
      || { note "FEHLT: Werkzeug und Polkit-Regel für den Hintergrund des Anmeldebildschirms"; missing=$((missing + 1)); }
    grep -q '^NAME="\?MikOS' "$r/etc/os-release" || { note "FEHLT: MikOS in /etc/os-release"; missing=$((missing + 1)); }
    grep -q '^\[mikos\]' "$r/etc/pacman.conf" || { note "FEHLT: [mikos] in /etc/pacman.conf"; missing=$((missing + 1)); }
    { grep -q 'wlan-funkregeln' "$r/usr/lib/mikos-cockpit/hardware-regeln" && grep -q 'notebook-energie' "$r/usr/lib/mikos-cockpit/hardware-regeln"; } 2> /dev/null \
      || { note "FEHLT: die Hardware-Regeln (WLAN-Funkregeln, Energieprofile)"; missing=$((missing + 1)); }
    grep -q 'quelle-einbinden' "$r/usr/lib/mikos-cockpit/system-aendern" 2> /dev/null || { note "FEHLT: Paketquellen im Werkzeug von MikOS Cockpit"; missing=$((missing + 1)); }
    u=$(awk -F: '$3 == 1000 { print $1 ":" $7 }' "$r/etc/passwd")
    [[ $u == test:/usr/bin/fish ]] || { note "FEHLT: Benutzer test mit fish als Shell (gefunden: ${u:-keiner})"; missing=$((missing + 1)); }
    [[ -d $W/home/test/.config ]] || { note "FEHLT: Einrichtung des Benutzers (~/.config)"; missing=$((missing + 1)); }
    note "Fassungen: $(cd "$r/var/lib/pacman/local" && ls -d mikos-cockpit-* linux-[0-9]* linux-lts-[0-9]* plasma-desktop-* 2> /dev/null | tr '\n' ' ')"
    if (( missing == 0 )); then gut "Bestand der Installation" "$(wc -l < "$W/platte-pakete.txt") Pakete; Pakete, Dateien, Dienste und Benutzer vollständig"
    else schlecht "Bestand der Installation" "$missing Punkt(e) fehlen – siehe oben"; fi
    umount "$W/home" 2> /dev/null || true
    umount "$W/root"
  else
    schlecht "Bestand der Installation" "die Wurzel (@) ist nicht lesbar"
  fi
  losetup -d "$loop" 2> /dev/null; loop=""
else
  loop=""
  schlecht "Bestand der Installation" "die Platte ist nicht lesbar"
fi
abschluss
