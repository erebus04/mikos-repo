#!/usr/bin/env bash
# Prüft den MikOS-Installer wie bei einer echten Installation: Er installiert MikOS
# auf ein leeres Platten-Abbild (40 GB, sparse), danach startet das Abbild in QEMU mit UEFI (OVMF).
# Geprüft wird, dass Limine startet, der Kernel bis zur Anmeldung kommt und SDDM läuft; dazu ein
# Bildschirmfoto des Anmeldebildschirms und die Fehler aus dem Journal des ersten Starts.
#
# Läuft im GitHub-Bau in einem Arch-Linux-Container mit erweiterten Rechten (Loop-Geräte,
# Einhängen, pacstrap), als root. Umgebung: MIKOS_ZWEIG (Zweig von erebus04/mikos, Vorgabe main);
# MIKOS_PAKETQUELLE (Adresse einer anderen Paketquelle als der veröffentlichten – der Paketbau
# prüft so die Vorstufe, bevor er Boot-Pakete übernimmt).
set -euo pipefail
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
  qemu-system-x86 qemu-img edk2-ovmf python-pillow socat > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
git clone -q --depth 1 --branch "$BRANCH" https://github.com/erebus04/mikos.git /mikos
note "mikos $BRANCH: $(git -C /mikos log -1 --format='%h %s' | cut -c1-80)"
installer=/mikos/iso/overlay/airootfs/usr/local/bin/mikos-installieren
bash -n "$installer"
if [[ -c /dev/kvm ]]; then kvm=(-enable-kvm -cpu host); note "KVM: ja"; else kvm=(-cpu max); note "KVM: nein (langsamer)"; fi

step "Platten-Abbild"
truncate -s 40G "$IMG"
loop=$(losetup -fP --show "$IMG")
note "$IMG an $loop"
cleanup() { umount -R /mnt 2> /dev/null || true; losetup -d "$loop" 2> /dev/null || true; }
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
t0=$SECONDS
# Protokoll ohne den Lärm von pacman (Fortschritt, Listen) und mkinitcpio (Firmware-Hinweise)
quiet_log() {
  sed -E 's/\x1b\[[0-9;]*m//g' "$1" \
    | grep -vE '^\s*(downloading|installing|upgrading|reinstalling|checking|loading|resolving|looking|Packages \(|Total |Net Upgrade|Retrieving|:: |\()|Possibly missing firmware|Optional dependencies|^\s+[a-z0-9.+_-]+: .*\[installed\]$|^\s*$'
}
[[ -z ${MIKOS_PAKETQUELLE:-} ]] || note "Paketquelle: $MIKOS_PAKETQUELLE"
if ! bash "$installer" --antworten "$WORK/antworten" --ohne-uefi --konsole ttyS0 --alle-treiber > "$WORK/installation.log" 2>&1; then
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
ok=0
for (( i = 0; i < limit; i += 5 )); do
  sleep 5
  if grep -q 'login:' "$WORK/serial.log" 2> /dev/null; then ok=1; break; fi
  kill -0 "$qemu" 2> /dev/null || break
  (( i == 0 )) && { mon "screendump $WORK/s1.ppm"; }
done
note "serielle Konsole: $(grep -c . "$WORK/serial.log" 2> /dev/null || echo 0) Zeilen"
[[ -f $WORK/s1.ppm ]] && shot 1-bootmenue "$WORK/s1.ppm"
if (( ok )); then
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
mount -o ro,subvol=@ "${loop}p2" /mnt
mount -o ro,subvol=@log "${loop}p2" /mnt/var/log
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
echo "--- Bootmenü"
mount -o ro "${loop}p1" /mnt/boot
grep -E '^ */|kernel-id|^(timeout|default_entry|remember_last_entry):' /mnt/boot/limine.conf | sed -n '1,40s/^/    /p'
# Was im Bootmenü stehen muss: beide Kernel und – nach dem ersten Start – mindestens ein Snapshot
menu=1
for want in '^ *//linux$' '^ *//linux-lts$' '^ *//Snapshots$' '^ *///[0-9]+ '; do
  grep -qE "$want" /mnt/boot/limine.conf || { note "FEHLT im Bootmenü: $want"; menu=0; }
done
echo "--- Boot-Pakete"; for d in /mnt/var/lib/pacman/local/{limine,limine-mkinitcpio-hook,limine-snapper-sync,mikos-boot,snapper}-[0-9r]*/; do [[ -d $d ]] && note "$(basename "$d")"; done || true
echo "--- Systemkennung"; grep -E '^(NAME|ID|ID_LIKE)=' /mnt/etc/os-release | sed 's/^/    /'
umount -R /mnt; losetup -d "$loop"
(( sddm )) || die "SDDM ist beim ersten Start nicht angelaufen."
(( menu )) || die "Das Bootmenü ist unvollständig (Kernel oder Snapshots fehlen)."
step "Installation in Ordnung"
