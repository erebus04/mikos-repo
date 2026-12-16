#!/usr/bin/env bash
# Prüft den MikOS-Installer wie bei einer echten Installation: Er installiert MikOS
# auf ein leeres Platten-Abbild (40 GB, sparse), danach startet das Abbild in QEMU mit UEFI (OVMF).
# Geprüft wird, dass Limine startet, der Kernel bis zur Anmeldung kommt und SDDM läuft; dazu ein
# Bildschirmfoto des Anmeldebildschirms und die Fehler aus dem Journal des ersten Starts.
#
# Läuft im GitHub-Bau in einem Arch-Linux-Container mit erweiterten Rechten (Loop-Geräte,
# Einhängen, pacstrap), als root. Umgebung: MIKOS_ZWEIG (Zweig von erebus04/mikos, Vorgabe main);
# MIKOS_PAKETQUELLE (Adresse einer anderen Paketquelle als der veröffentlichten – der Paketbau
# prüft so die Vorstufe, bevor er Boot-Pakete übernimmt); MIKOS_VERSCHLUESSELT=1 (mit
# verschlüsselter Platte installieren; beim Start tippt die Probe das Kennwort über die Tastatur
# von QEMU – mit Tasten, die nur bei deutscher Tastaturbelegung das richtige Kennwort ergeben).
set -euo pipefail
CRYPT="${MIKOS_VERSCHLUESSELT:-0}"; [[ $CRYPT == 1 ]] || CRYPT=0
# MIKOS_DESKTOP=1: Die Probe meldet den Benutzer selbst an (SDDM-Autologin, nur im Abbild der Probe eingetragen)
# und fotografiert die Arbeitsfläche: Leiste, Startmenü, Dolphin, dazu die helle Darstellung. So lässt sich das
# Aussehen ansehen, ohne einen Rechner zu brauchen. Nicht zusammen mit der verschlüsselten Platte.
DESKTOP="${MIKOS_DESKTOP:-0}"; [[ $DESKTOP == 1 && $CRYPT == 0 ]] || DESKTOP=0
# Kennwort der Probe: Z, y und - liegen deutsch und amerikanisch auf verschiedenen Tasten
CRYPT_PASS='Zy-Probe-2026'
CRYPT_KEYS=(shift-y z slash shift-p r o b e slash 2 0 2 6 ret)
# im Container läuft kein udev: Die Geräteverwaltung legt /dev/mapper/… dann selbst an
export DM_DISABLE_UDEV=1
BRANCH="${MIKOS_ZWEIG:-main}"
WORK=/work
IMG="$WORK/platte.img"
step() { printf '\n==> %s\n' "$*"; }
note() { printf '    %s\n' "$*"; }
die()  { printf 'FEHLER: %s\n' "$*" >&2; exit 1; }
shot() {  # <Name> <PPM-Datei>: als PNG ins Protokoll (Base64), zum Ansehen danach
  python3 -c 'import sys; from PIL import Image; Image.open(sys.argv[1]).save(sys.argv[2])' "$2" "$WORK/$1.png" 2> /dev/null || return 0
  echo "-----BEGIN $1-----"; base64 -w 0 "$WORK/$1.png"; echo; echo "-----END $1-----"
}

step "Platz schaffen"
for d in /hostjunk/*/; do
  [[ -d "$d" ]] && find "$d" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2> /dev/null || true
done
install -d "$WORK"
df -h "$WORK" | sed 's/^/    /'

step "Werkzeuge"
pacman -Syu --noconfirm --needed arch-install-scripts btrfs-progs dosfstools gptfdisk parted git \
  qemu-system-x86 qemu-img edk2-ovmf python-pillow socat cryptsetup > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
git clone -q --depth 1 --branch "$BRANCH" https://github.com/erebus04/mikos.git /mikos
note "mikos $BRANCH: $(git -C /mikos log -1 --format='%h %s' | cut -c1-80)"
installer=/mikos/iso/overlay/airootfs/usr/local/bin/mikos-installieren
bash -n "$installer"
if [[ -c /dev/kvm ]]; then kvm=(-enable-kvm -cpu host); note "KVM: ja"; else kvm=(-cpu max); note "KVM: nein (langsamer)"; fi

step "Platten-Abbild"
rm -f "$IMG"
truncate -s 40G "$IMG"
loop=$(losetup -fP --show "$IMG")
note "$IMG an $loop"
cleanup() {
  umount -R /mnt 2> /dev/null || true
  for m in mikos mikos-probe; do [[ ! -e /dev/mapper/$m ]] || cryptsetup close "$m" 2> /dev/null || true; done
  losetup -d "$loop" 2> /dev/null || true
}
trap cleanup EXIT

step "Installation (mikos-installieren)"
cat > "$WORK/antworten" <<EOF
ZIEL=$loop
RECHNER=mikos-test
BENUTZER=mike
NAME=Mike Test
PASSWORT=MikOS-Test-123
LOESCHEN=JA
EOF
if (( CRYPT )); then
  printf 'VERSCHLUESSELN=j\nPLATTENKENNWORT=%s\n' "$CRYPT_PASS" >> "$WORK/antworten"
  note "mit verschlüsselter Platte (LUKS2)"
fi
t0=$SECONDS
# Protokoll ohne den Lärm von pacman (Fortschritt, Listen) und mkinitcpio (Firmware-Hinweise)
quiet_log() {
  sed -E 's/\x1b\[[0-9;]*m//g' "$1" \
    | grep -vE '^\s*(downloading|installing|upgrading|reinstalling|checking|loading|resolving|looking|Packages \(|Total |Net Upgrade|Retrieving|:: |\()|Possibly missing firmware|Optional dependencies|^\s+[a-z0-9.+_-]+: .*\[installed\]$|^\s*$'
}
[[ -z ${MIKOS_PAKETQUELLE:-} ]] || note "Paketquelle: $MIKOS_PAKETQUELLE"
# Verschlüsselt: ohne serielle Konsole – nur dann zeigt das Startbild (Plymouth) die Kennwortabfrage
# grafisch, wie auf einem echten Rechner. Ob der Start gelang, sagt danach das Journal.
konsole=(--konsole ttyS0); (( CRYPT )) && konsole=()
if ! bash "$installer" --antworten "$WORK/antworten" --ohne-uefi "${konsole[@]}" --alle-treiber > "$WORK/installation.log" 2>&1; then
  quiet_log "$WORK/installation.log" | tail -n 250
  die "Die Installation ist fehlgeschlagen (siehe oben)."
fi
# die Schritte des Installers; aus den pacstrap-Schritten nur Fehler (sonst Paketlisten)
quiet_log "$WORK/installation.log" | awk '
  /^==> (Grundsystem|Bootmanager|Kernel, Desktop)/ { print; quiet = 1; next }
  /^==> (Creating|Generating|Updating|Installing)/ { next }
  /^==> / { print; quiet = 0; next }
  quiet && /ERROR|FEHLER|error:/ { print; next }
  !quiet { print }' | sed -n '1,200p'
note "Dauer: $(( (SECONDS - t0) / 60 )) Minuten"

# Snapshots von Hand (MikOS Cockpit ab 0.30): im installierten System wirklich anlegen und löschen –
# echtes Btrfs, echtes snapper; das Werkzeug läuft hier als root in der chroot-Umgebung.
step "Snapshots anlegen und löschen (system-aendern)"
rootdev="${loop}p2"; probe_map=""
if (( CRYPT )); then
  if [[ -e /dev/mapper/mikos ]]; then
    # der Installer konnte den Behälter nicht schließen (Hinweis im Protokoll) – dann ist er noch offen
    rootdev=/dev/mapper/mikos; probe_map=mikos
  else
    printf '%s' "$CRYPT_PASS" | cryptsetup open --key-file - "${loop}p2" mikos-probe || die "Die Platte lässt sich mit dem Kennwort nicht öffnen."
    rootdev=/dev/mapper/mikos-probe; probe_map=mikos-probe
  fi
fi
mount -o subvol=@ "$rootdev" /mnt
mount "${loop}p1" /mnt/boot
sa=/usr/lib/mikos-cockpit/system-aendern
if grep -q 'snapshot-anlegen' "/mnt$sa" 2> /dev/null; then
  nummern() { arch-chroot /mnt snapper --no-dbus --csvout -c root list --columns number 2> /dev/null | grep -E '^[1-9][0-9]*$' || true; }
  vor=$(nummern | wc -l)
  arch-chroot /mnt "$sa" snapshot-anlegen "Probe: von Hand (Größe 1/2)" > "$WORK/snap1.txt" 2>&1 || { cat "$WORK/snap1.txt"; die "snapshot-anlegen scheitert."; }
  neu=$(sed -nE 's/^Snapshot ([0-9]+) angelegt: .*/\1/p' "$WORK/snap1.txt")
  [[ -n $neu ]] || { cat "$WORK/snap1.txt"; die "snapshot-anlegen nennt keine Nummer."; }
  zeile=$(arch-chroot /mnt snapper --no-dbus --csvout --separator '|' -c root list --columns number,type,cleanup,description,userdata | grep "^$neu|" || true)
  [[ $zeile == "$neu|single||Probe: von Hand (Größe 1/2)|mikos=von-hand" ]] || die "Der neue Snapshot sieht anders aus als erwartet: $zeile"
  [[ -d /mnt/.snapshots/$neu/snapshot ]] || die "Der Snapshot $neu liegt nicht unter /.snapshots."
  # was das Werkzeug ablehnen muss
  for bad in 'a$(id)' '-x' 'a"b'; do
    arch-chroot /mnt "$sa" snapshot-anlegen "$bad" > /dev/null 2>&1 && die "snapshot-anlegen nimmt eine unzulässige Beschreibung an: $bad"
  done
  arch-chroot /mnt "$sa" snapshots-loeschen 0 > /dev/null 2>&1 && die "snapshots-loeschen nimmt die Nummer 0 an."
  arch-chroot /mnt "$sa" snapshots-loeschen 99999 > /dev/null 2>&1 && die "snapshots-loeschen nimmt eine unbekannte Nummer an."
  [[ $(nummern | wc -l) -eq $((vor + 1)) ]] || die "Nach den abgelehnten Aufrufen stimmt die Zahl der Snapshots nicht."
  arch-chroot /mnt "$sa" snapshots-loeschen "$neu" > "$WORK/snap2.txt" 2>&1 || { cat "$WORK/snap2.txt"; die "snapshots-loeschen scheitert."; }
  if nummern | grep -qx "$neu"; then cat "$WORK/snap2.txt"; die "snapper führt den Snapshot $neu nach dem Löschen noch."; fi
  [[ $(nummern | wc -l) -eq $vor ]] || die "Nach dem Löschen stimmt die Zahl der Snapshots nicht ($(nummern | wc -l) statt $vor)."
  # der Ordner darf noch kurz liegen bleiben (Btrfs räumt gelöschte Subvolumes im Hintergrund ab)
  [[ ! -e /mnt/.snapshots/$neu/snapshot ]] || { ls -la "/mnt/.snapshots/$neu"; cat "$WORK/snap2.txt"; die "Das Subvolume des Snapshots $neu ist nach dem Löschen noch da."; }
  arch-chroot /mnt "$sa" snapshots-aufraeumen > "$WORK/snap3.txt" 2>&1 || { cat "$WORK/snap3.txt"; die "snapshots-aufraeumen scheitert."; }
  note "angelegt ($neu: $zeile), Unzulässiges abgelehnt, gelöscht; $(grep '^Aufgeräumt' "$WORK/snap3.txt" || tail -n 1 "$WORK/snap3.txt")"
else
  note "übersprungen: Das installierte MikOS Cockpit kennt die Snapshot-Befehle noch nicht."
fi
if (( DESKTOP )); then
  install -d /mnt/etc/sddm.conf.d
  printf '[Autologin]\nUser=mike\nSession=plasma\n' > /mnt/etc/sddm.conf.d/00-probe-autologin.conf
  # Je ein Programm mit GTK 3, GTK 4 und libadwaita zum Ansehen (nur im Abbild der Probe)
  # (die Pakete heißen bei Arch nicht immer wie das Programm: über die Dateiliste der Paketquellen suchen)
  # (set -e: nichts davon darf die Probe abbrechen – es geht nur um Bilder). Gesucht und installiert wird mit
  # dem pacman dieses Containers (dessen Paketquellen sind eingerichtet), installiert wird ins Abbild.
  install -d "$WORK/demos-cache"
  pacman -Fy --noconfirm > "$WORK/demos.log" 2>&1 || true
  demos=()
  for b in gtk3-widget-factory gtk4-widget-factory adwaita-1-demo; do
    p=$(pacman -Fq "usr/bin/$b" 2>> "$WORK/demos.log" | head -n 1 || true)
    if [[ -n $p ]]; then demos+=("${p##*/}"); fi
  done
  note "Probe: Pakete der GTK-Beispielprogramme: ${demos[*]:-keine gefunden}"
  # Laden mit dem pacman des Containers (samt fehlender Abhängigkeiten des Abbilds; er prüft dabei die Signaturen),
  # installieren im Abbild selbst – dort laufen die Hooks (Snapper) mit /proc. Die lokalen Dateien prüft das Abbild
  # nicht noch einmal (Signaturdateien weg, LocalFileSigLevel = Never); das gilt nur für diesen Aufruf der Probe.
  (( ${#demos[@]} )) && install -d /mnt/var/cache/probe-demos \
    && pacman --root /mnt --config /etc/pacman.conf --cachedir /mnt/var/cache/probe-demos -Sw --noconfirm --needed "${demos[@]}" >> "$WORK/demos.log" 2>&1 \
    && { arch-chroot /mnt bash -c 'cd /var/cache/probe-demos; for s in *.sig; do pacman-key --verify "$s" > /tmp/v.log 2>&1 || { echo "    Signatur im Abbild nicht prüfbar: ${s%.pkg.tar.zst.sig}"; grep -iE "key|signat" /tmp/v.log | head -n 3 | sed "s/^/      /"; }; done; pacman -Q archlinux-keyring' 2>&1 | head -n 20 | sed 's/^/    /' || true; } \
    && arch-chroot /mnt bash -c 'rm -f /var/cache/probe-demos/*.sig; sed -e "s/^[[:space:]]*SigLevel.*/SigLevel = Never/" -e "s/^[[:space:]]*LocalFileSigLevel.*/LocalFileSigLevel = Never/" /etc/pacman.conf > /tmp/probe-pacman.conf
         pacman --config /tmp/probe-pacman.conf -U --noconfirm --needed /var/cache/probe-demos/*.pkg.tar.zst' >> "$WORK/demos.log" 2>&1 \
    && note "Probe: GTK-Beispielprogramme installiert" || { grep -v '^ \|downloading\|^::' "$WORK/demos.log" | tail -n 8 | sed 's/^/    /'; note "Probe: GTK-Beispielprogramme ließen sich nicht installieren"; }
  note "Probe: Autologin für mike eingetragen (Sitzung: $(ls /mnt/usr/share/wayland-sessions/ 2> /dev/null | paste -sd' '))"
fi
sync
umount -R /mnt
if [[ -n $probe_map ]]; then
  for _ in 1 2 3 4 5 6 7 8 9 10; do cryptsetup close "$probe_map" 2> /dev/null && break; sleep 2; done
  [[ ! -e /dev/mapper/$probe_map ]] || note "Hinweis: Der Behälter $probe_map ließ sich nicht schließen (geschrieben ist alles; QEMU liest das Abbild)."
fi
cleanup
trap - EXIT

step "Start in QEMU (UEFI)"
cp /usr/share/edk2/x64/OVMF_VARS.4m.fd "$WORK/vars.fd"
qemu-system-x86_64 -machine q35 "${kvm[@]}" -m 4096 -smp 2 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd \
  -drive if=pflash,format=raw,file="$WORK/vars.fd" \
  -drive file="$IMG",format=raw,if=virtio \
  -nic user,model=virtio-net-pci -vga std -display none \
  -serial file:"$WORK/serial.log" -monitor unix:"$WORK/monitor.sock",server,nowait &
qemu=$!
mon() { echo "$1" | socat - UNIX-CONNECT:"$WORK/monitor.sock" > /dev/null 2>&1 || true; }
if [[ -c /dev/kvm ]]; then limit=300; else limit=1200; fi
# Kennwort tippen (verschlüsselte Platte): über die Tastatur von QEMU, nach fester Zeit – die
# Abfrage wartet. Davor ein Bild der Abfrage, 20 Sekunden danach eines vom weiteren Start.
type_pass() {
  mon "screendump $WORK/k$1.ppm"; sleep 1
  for k in "${CRYPT_KEYS[@]}"; do mon "sendkey $k"; sleep 0.3; done
}
if [[ -c /dev/kvm ]]; then wait_prompt=45; wait_boot=150; else wait_prompt=300; wait_boot=900; fi
ok=0
if (( CRYPT )); then
  sleep 5; mon "screendump $WORK/s1.ppm"
  sleep "$wait_prompt"
  kill -0 "$qemu" 2> /dev/null || die "QEMU läuft nicht mehr."
  type_pass 1
  note "Kennwort getippt nach $((wait_prompt + 5)) Sekunden"
  sleep 20; mon "screendump $WORK/k2.ppm"
  sleep "$wait_boot"
  i=$((wait_prompt + wait_boot + 25))
  kill -0 "$qemu" 2> /dev/null && ok=1     # vorläufig: Das Journal entscheidet unten (SDDM gestartet?)
else
  for (( i = 0; i < limit; i += 5 )); do
    sleep 5
    if grep -q 'login:' "$WORK/serial.log" 2> /dev/null; then ok=1; break; fi
    kill -0 "$qemu" 2> /dev/null || break
    (( i == 0 )) && { mon "screendump $WORK/s1.ppm"; }
  done
fi
if (( CRYPT )); then
  [[ -f $WORK/k1.ppm ]] && shot 1b-kennwortabfrage "$WORK/k1.ppm"
  [[ -f $WORK/k2.ppm ]] && shot 1c-nach-dem-kennwort "$WORK/k2.ppm"
fi
note "serielle Konsole: $(grep -c . "$WORK/serial.log" 2> /dev/null || echo 0) Zeilen"
[[ -f $WORK/s1.ppm ]] && shot 1-bootmenue "$WORK/s1.ppm"
if (( ok && CRYPT )); then
  mon "screendump $WORK/s2.ppm"; sleep 2
  shot 2-anmeldung "$WORK/s2.ppm"
elif (( ok && DESKTOP )); then
  note "Anmeldung erreicht nach $i Sekunden; die Probe meldet mike an und fotografiert die Arbeitsfläche"
  # Tasten wie auf einer deutschen Tastatur: y und z liegen vertauscht, der Bindestrich auf der Taste rechts vom Punkt
  tippe() {
    local c k i
    for (( i = 0; i < ${#1}; i++ )); do
      c="${1:i:1}"
      case "$c" in
        y) k=z ;; z) k=y ;; Y) k='shift-z' ;; Z) k='shift-y' ;; -) k=slash ;; ' ') k=spc ;; .) k='dot' ;;
        [A-Z]) k="shift-${c,,}" ;; *) k="$c" ;;
      esac
      mon "sendkey $k"; sleep 0.25
    done
  }
  bild() { mon "screendump $WORK/$1.ppm"; sleep 2; shot "$1" "$WORK/$1.ppm"; }
  sleep 240    # Anmeldung, erster Start von Plasma, mikos-look richtet das Design ein
  bild 3-arbeitsflaeche
  mon "mouse_move 400 300"; sleep 1; mon "mouse_move 300 200"; sleep 8
  bild 4-zeiger-an-der-leiste
  mon "sendkey meta_l"; sleep 12
  bild 5-startmenue
  mon "sendkey esc"; sleep 3
  mon "sendkey meta_l-e"; sleep 40
  bild 6-dolphin
  mon "sendkey alt-spc"; sleep 8; tippe "systemsettings"; sleep 6; mon "sendkey ret"; sleep 40
  bild 7-systemeinstellungen
  mon "sendkey alt-spc"; sleep 8; tippe "mikos-cockpit"; sleep 6; mon "sendkey ret"; sleep 45
  bild 7b-cockpit
  # GTK: dunkel, dann hell (Programme bleiben offen; Plasma schreibt die Farben neu, GTK 3 lädt sie nach)
  starte() { mon "sendkey alt-spc"; sleep 8; tippe "$1"; sleep 6; mon "sendkey ret"; sleep "${2:-25}"; }
  schliesse() { mon "sendkey alt-f4"; sleep 4; }
  starte gtk3-widget-factory; bild 9-gtk3-dunkel; schliesse
  starte gtk4-widget-factory; bild 10-gtk4-dunkel; schliesse
  starte adwaita-1-demo; bild 11-libadwaita-dunkel; schliesse
  starte "plasma-apply-colorscheme MikOSLight" 30
  bild 8-helles-farbschema
  starte gtk3-widget-factory; bild 12-gtk3-hell; schliesse
  starte gtk4-widget-factory; bild 13-gtk4-hell; schliesse
  starte adwaita-1-demo; bild 14-libadwaita-hell; schliesse
elif (( ok )); then
  note "Anmeldung erreicht nach $i Sekunden"
  sleep 60     # SDDM und Plasma-Dienste starten lassen
  mon "screendump $WORK/s2.ppm"; sleep 2
  shot 2-anmeldung "$WORK/s2.ppm"
else
  tail -n 60 "$WORK/serial.log" 2> /dev/null || true
  mon "screendump $WORK/s2.ppm"; sleep 2; shot 2-haengt "$WORK/s2.ppm"
fi
mon "system_powerdown"
for _ in $(seq 1 60); do kill -0 "$qemu" 2> /dev/null || break; sleep 2; done
kill "$qemu" 2> /dev/null || true
wait "$qemu" 2> /dev/null || true
echo "--- serielle Konsole (Auszug)"
grep -aE 'Limine|MikOS|Welcome|login:|Failed|FAILED|emergency|panic' "$WORK/serial.log" | head -n 40 | sed 's/^/    /' || true
(( ok )) || die "Das installierte System kam nicht bis zur Anmeldung."

step "Erster Start: Journal"
loop=$(losetup -fP --show "$IMG")
for p in "${loop}p1" "${loop}p2"; do   # ohne udev legt niemand die Geräte der Partitionen an
  if [[ ! -b $p ]]; then IFS=: read -r ma mi < "/sys/class/block/${p#/dev/}/dev"; mknod "$p" b "$ma" "$mi"; fi
done
rootdev="${loop}p2"
if (( CRYPT )); then
  [[ $(blkid -s TYPE -o value "${loop}p2") == crypto_LUKS ]] || die "Die zweite Partition ist nicht verschlüsselt."
  printf '%s' "$CRYPT_PASS" | cryptsetup open --readonly --key-file - "${loop}p2" mikos-probe || die "Die Platte lässt sich mit dem Kennwort nicht öffnen."
  rootdev=/dev/mapper/mikos-probe
  note "Platte: LUKS2, mit dem Kennwort geöffnet"
fi
mount -o ro,subvol=@ "$rootdev" /mnt
mount -o ro,subvol=@log "$rootdev" /mnt/var/log
j=(journalctl --directory=/mnt/var/log/journal -b 0 --no-pager -q)
note "Boot: $("${j[@]}" -o short-monotonic | tail -n 1 | cut -c1-120)"
echo "--- Fehler (Priorität err)"
"${j[@]}" -p err -o cat | sort | uniq -c | sort -rn | head -n 30 | sed 's/^/    /' || true
echo "--- gescheiterte Dienste"
"${j[@]}" -o cat | grep -E 'Failed to start|failed with result' | sort -u | head -n 30 | sed 's/^/    /' || true
echo "--- SDDM"
"${j[@]}" -u sddm.service -o cat | head -n 15 | sed 's/^/    /' || true
sddm=0
"${j[@]}" -u sddm.service -o cat | grep -qE 'Starting|Started|Display server|Greeter' && sddm=1
if (( DESKTOP )); then
  echo "--- Sitzung (Probe mit Anmeldung)"
  "${j[@]}" -o cat | grep -iE 'kwin_wayland|plasmashell|mikos-look|startplasma' | grep -iE 'error|fail|warn|MikOS-(Design|Theme)|angewendet|no such|not found|cannot' | sort | uniq -c | sort -rn | head -n 25 | sed 's/^/    /' || true
  mount -o ro,subvol=@home "$rootdev" /mnt/home 2> /dev/null || note "@home ließ sich nicht einhängen"
  for v in gtk-3.0 gtk-4.0; do
    d=$(ls -d /mnt/home/*/.config/$v 2> /dev/null | head -n 1)
    [[ -n $d ]] || { note "$v: kein Ordner im Benutzerprofil"; continue; }
    note "$v: $(ls -A "$d" | paste -sd' ')"
    [[ -f $d/gtk.css ]] && note "  gtk.css: $(head -c 300 "$d/gtk.css" | tr '\n' ' ')"
    [[ -f $d/settings.ini ]] && note "  settings.ini: $(grep -E 'theme-name|prefer-dark|icon-theme|cursor-theme' "$d/settings.ini" | paste -sd' ')"
    [[ -f $d/colors.css ]] && note "  colors.css: $(grep -c '@define-color' "$d/colors.css") Farben; $(grep -E 'theme_bg_color_breeze|theme_selected_bg_color_breeze|accent_bg_color|window_bg_color' "$d/colors.css" | head -n 4 | paste -sd' ')"
  done
  note ".themes im Benutzerordner: $(ls -A /mnt/home/*/.themes 2> /dev/null | paste -sd' ' || true) (erwartet: leer – eine Kopie von Breeze hätte Vorrang vor dem System)"
  for f in /mnt/home/*/.config/kdeglobals /mnt/home/*/.config/kdedefaults/kdeglobals /mnt/home/*/.config/kdedefaults/plasmarc /mnt/home/*/.config/plasmarc; do
    [[ -f $f ]] && { echo "    ${f#/mnt}:"; grep -E '^\[|ColorScheme=|widgetStyle=|^Theme=|^name=|LookAndFeelPackage=|AccentColor' "$f" | paste -sd' ' | sed 's/^/      /'; }
  done
fi
echo "--- Bootmenü"
mount -o ro "${loop}p1" /mnt/boot
grep -E '^ */|kernel-id|^(timeout|default_entry|remember_last_entry):' /mnt/boot/limine.conf | sed -n '1,40s/^/    /p'
# Was im Bootmenü stehen muss: beide Kernel und – nach dem ersten Start – mindestens ein Snapshot
menu=1
for want in '^ *//linux$' '^ *//linux-lts$' '^ *//Snapshots$' '^ *///[0-9]+ '; do
  grep -qE "$want" /mnt/boot/limine.conf || { note "FEHLT im Bootmenü: $want"; menu=0; }
done
echo "--- Boot-Pakete"; for d in /mnt/var/lib/pacman/local/{limine,limine-mkinitcpio-hook,limine-snapper-sync,mikos-boot,snapper}-[0-9r]*/; do [[ -d $d ]] && note "$(basename "$d")"; done || true
if (( CRYPT )); then
  echo "--- Verschlüsselung"
  grep -m1 -oE 'rd\.luks\.name=[^ ]+' /mnt/boot/limine.conf | sed 's/^/    Bootmenü: /' || { note "FEHLT im Bootmenü: rd.luks.name"; menu=0; }
  "${j[@]}" -o cat | grep -m3 -iE 'cryptsetup|Set up encrypted|mikos\.device' | sed 's/^/    /' || true
  grep -qE '^ *////linux$' /mnt/boot/limine.conf && sn=$(grep -cE 'rd\.luks\.name=' /mnt/boot/limine.conf || true) && note "Einträge mit rd.luks.name (Kernel und Snapshots): $sn"
fi
echo "--- Systemkennung"; grep -E '^(NAME|ID|ID_LIKE)=' /mnt/etc/os-release | sed 's/^/    /'
umount -R /mnt
(( CRYPT )) && { cryptsetup close mikos-probe || true; }
losetup -d "$loop"
(( sddm )) || die "SDDM ist beim ersten Start nicht angelaufen$( (( CRYPT )) && echo ' – kam das Kennwort an? (Bilder 1b und 1c)')."
(( menu )) || die "Das Bootmenü ist unvollständig (Kernel oder Snapshots fehlen)."
step "Installation in Ordnung"
