#!/usr/bin/env bash
# Prüft den MikOS-Installer wie bei einer echten Installation: Er installiert MikOS
# auf ein leeres Platten-Abbild (40 GB, sparse), danach startet das Abbild in QEMU mit UEFI (OVMF).
# Geprüft wird, dass Limine startet, der Kernel bis zur Anmeldung kommt und der Anmeldebildschirm läuft
# (Plasma Login Manager; bis zum 18.12.2026 SDDM); dazu ein
# Bildschirmfoto des Anmeldebildschirms und die Fehler aus dem Journal des ersten Starts.
#
# Läuft im GitHub-Bau in einem Arch-Linux-Container mit erweiterten Rechten (Loop-Geräte,
# Einhängen, pacstrap), als root. Umgebung: MIKOS_ZWEIG (Zweig von erebus04/mikos, Vorgabe main) oder
# MIKOS_COMMIT (ein bestimmter Commit – der ISO-Bau prüft so genau den Stand, aus dem er baut);
# MIKOS_PAKETQUELLE (Adresse einer anderen Paketquelle als der veröffentlichten – der Paketbau
# prüft so die Vorstufe, bevor er Boot-Pakete übernimmt); MIKOS_VERSCHLUESSELT=1 (mit
# verschlüsselter Platte installieren; beim Start tippt die Probe das Kennwort über die Tastatur
# von QEMU – mit Tasten, die nur bei deutscher Tastaturbelegung das richtige Kennwort ergeben).
set -euo pipefail
CRYPT="${MIKOS_VERSCHLUESSELT:-0}"; [[ $CRYPT == 1 ]] || CRYPT=0
# MIKOS_DESKTOP=1: Die Probe meldet den Benutzer selbst an (automatische Anmeldung über /etc/plasmalogin.conf, nur im Abbild der Probe eingetragen)
# und fotografiert die Arbeitsfläche: Leiste, Startmenü, Dolphin, dazu die helle Darstellung. So lässt sich das
# Aussehen ansehen, ohne einen Rechner zu brauchen. Nicht zusammen mit der verschlüsselten Platte.
DESKTOP="${MIKOS_DESKTOP:-0}"; [[ $DESKTOP == 1 && $CRYPT == 0 ]] || DESKTOP=0
# MIKOS_SNAPSHOT=1: Danach wird wirklich aus einem Snapshot gestartet (Umsetzungsauftrag P1-004): Snapshot A,
# eine erkennbare Änderung, Snapshot B; Start, dann im Bootmenü Snapshot A wählen (über die Tastatur von QEMU)
# und prüfen, dass der ältere Stand läuft; danach wieder ein gewöhnlicher Start. Mit und ohne Verschlüsselung.
SNAP="${MIKOS_SNAPSHOT:-0}"; [[ $SNAP == 1 && $DESKTOP == 0 ]] || SNAP=0
# MIKOS_RUHEZUSTAND=1: Die Probe setzt im Abbild Wartezeit und Snapshot-Zahl des Bootmenüs (system-aendern
# bootmenue-wartezeit, bootmenue-snapshots). Danach richtet sie im laufenden System den Ruhezustand ein (ruhezustand an),
# schickt es in den Ruhezustand (QEMU endet), startet es wieder und prüft, dass es aufwacht – dieselbe Sitzung, nicht
# ein neuer Start. Dann entfernt sie den Ruhezustand wieder (ruhezustand aus). Mit und ohne Verschlüsselung; nicht
# zusammen mit der Snapshot-Probe oder den Bildern der Arbeitsfläche. Zwischen Einschlafen und Aufwachen fasst die
# Probe das Abbild nicht an: Ein eingehängtes Dateisystem, das ein schlafendes System noch für seines hält, ginge kaputt.
RUHE="${MIKOS_RUHEZUSTAND:-0}"; [[ $RUHE == 1 && $DESKTOP == 0 && $SNAP == 0 ]] || RUHE=0
# Kennwort der Probe: Z, y und - liegen deutsch und amerikanisch auf verschiedenen Tasten
CRYPT_PASS='Zy-Probe-2026'
CRYPT_KEYS=(shift-y z slash shift-p r o b e slash 2 0 2 6 ret)
# Kennwort des Benutzers (MikOS-Test-123, siehe PASSWORT) als Tasten für den Anmeldebildschirm: Der Bindestrich
# liegt deutsch auf der Taste, die amerikanisch „/“ ist – das Anmelden gelingt nur mit deutscher Belegung.
# Seit dem 18.12.2026: Die Probe meldet sich wirklich über die Tastatur an. Anlass: Nach einem Update des X-Servers
# bei Arch nahm der Anmeldebildschirm bei Mike weder Maus noch Tastatur an – das hatte keine Probe bemerkt.
USER_KEYS=(shift-m i k shift-o shift-s slash shift-t e s t slash 1 2 3 ret)
# MIKOS_ANMELDUNG=hintergrund (nur für die Probe): setzt im Abbild mit dem Werkzeug von mikos-settings
# (anmeldung-hintergrund) ein eigenes Bild für den Anmeldebildschirm – das Nordlicht-Wallpaper. Die Bilder des
# Anmeldebildschirms zeigen dann, ob der Plasma Login Manager annimmt, was das Werkzeug schreibt.
# Geschichte (18.12.2026): Die Auswahl kannte wayland, x11, plm und plm-umbau – damit wurde SDDM unter Wayland und
# der Umstieg auf den Plasma Login Manager geprüft, bevor die Pakete geändert wurden (mikos: docs/berichte/ANMELDUNG-2026-12-18.md).
ANMELDUNG="${MIKOS_ANMELDUNG:-}"
# MIKOS_VARIANTE (seit dem 20.12.2026, Erweiterung des Installers): Wie installiert wird.
#   behalten       erst gewöhnlich installieren, eine Datei in /home und eine Marke im System anlegen, dann mit
#                  MODUS=behalten neu installieren (Tastatur at, Zeitzone Europe/Vienna; verschlüsselt mit dem
#                  bisherigen Kennwort und einem neuen Wiederherstellungsschlüssel). Davor ein Versuch mit einem
#                  Benutzer, den es nicht gibt: Er muss scheitern, ohne etwas zu ändern.
#   neben-windows  vor der Installation eine Windows-Attrappe auf dem Abbild (EFI-Partition mit
#                  EFI/Microsoft/Boot/bootmgfw.efi, „Microsoft reserved“, Datenpartition); MODUS=frei. Danach:
#                  die drei Partitionen unverändert (Prüfsummen), MikOS auf den Partitionen 4 und 5, Windows im
#                  Bootmenü – auch nach einem Neuschreiben der Kernel-Einträge (limine-mkinitcpio).
#   zweite-platte  ein zweites Abbild (20 GB) als ZWEITE; MIKOS_ZWEITE_ART: daten (Vorgabe), home (mit
#                  verschlüsselter Platte: entsperrt mit Schlüsseldatei) oder einbinden (eine ext4-Partition mit einer
#                  Datei, die bleiben muss). QEMU bekommt das zweite Abbild mit; der erste Start muss es einhängen.
#   behalten-zweite  beides (seit dem 22.12.2026): erst mit zweiter Platte installieren (MIKOS_ZWEITE_ART: daten oder
#                  home), dann mit MODUS=behalten neu, ohne die zweite Platte zu nennen. Sie muss von selbst wieder
#                  dabei sein, mit ihrer Datei, und beim Start eingehängt (und entsperrt) werden.
#   rettung        (seit dem 24.12.2026) die Snapshot-Probe, danach zweimal die MikOS Rettung aus dem Bootmenü: Erst holt
#                  sie Snapshot A zurück, dann repariert sie einen zerstörten Start (Kernel und Initramfs von der
#                  Startpartition gelöscht). Nach beidem muss das System gewöhnlich starten.
VARIANTE="${MIKOS_VARIANTE:-}"
RETTUNG=0; if [[ $VARIANTE == rettung ]]; then RETTUNG=1; VARIANTE=""; SNAP=1; DESKTOP=0; RUHE=0; fi
case "$VARIANTE" in ""|behalten|neben-windows|zweite-platte|behalten-zweite) ;; *) echo "MIKOS_VARIANTE: unbekannt ($VARIANTE)" >&2; exit 1 ;; esac
BEHALTEN=0; [[ $VARIANTE == behalten || $VARIANTE == behalten-zweite ]] && BEHALTEN=1
MIT_ZWEITER=0; [[ $VARIANTE == zweite-platte || $VARIANTE == behalten-zweite ]] && MIT_ZWEITER=1
ZWEITE_ART="${MIKOS_ZWEITE_ART:-daten}"
# Die Varianten laufen für sich (mit oder ohne Verschlüsselung), nicht zusammen mit den Proben oben
if [[ -n $VARIANTE ]]; then DESKTOP=0; SNAP=0; RUHE=0; fi
case "$ZWEITE_ART" in daten|home|einbinden) ;; *) echo "MIKOS_ZWEITE_ART: daten, home oder einbinden" >&2; exit 1 ;; esac
# Nummern der Partitionen von MikOS (neben Windows: 4 und 5)
ESP_N=1; ROOT_N=2
# im Container läuft kein udev: Die Geräteverwaltung legt /dev/mapper/… dann selbst an
export DM_DISABLE_UDEV=1
BRANCH="${MIKOS_ZWEIG:-main}"
WORK=/work
IMG="$WORK/platte.img"
IMG2="$WORK/platte2.img"; loop2=""
# Für die Update-Ampel (.github/workflows/ampel.yml) hält die Probe fest, wie weit sie kam: den laufenden Schritt
# (MIKOS_SCHRITTDATEI), die Meldung, mit der sie abbricht (MIKOS_FEHLERDATEI), und die Pakete des installierten
# Systems (MIKOS_PAKETLISTE, „Name Fassung“ je Zeile). Ohne diese Angaben schreibt sie nichts davon.
step() { printf '\n==> %s\n' "$*"; [[ -z ${MIKOS_SCHRITTDATEI:-} ]] || printf '%s\n' "$*" > "$MIKOS_SCHRITTDATEI"; }
note() { printf '    %s\n' "$*"; }
die()  { printf 'FEHLER: %s\n' "$*" >&2; [[ -z ${MIKOS_FEHLERDATEI:-} ]] || printf '%s\n' "$*" > "$MIKOS_FEHLERDATEI"; exit 1; }
# Ohne udev (Container) legt niemand die Gerätedateien der Partitionen an – und eine vorhandene kann von einem
# früheren Einhängen stammen und auf ein anderes Gerät zeigen (die Nummern vergibt der Kernel jedes Mal neu;
# am 16.12.2026 scheiterte daran ein Lauf: „not a valid block device“). Deshalb jedes Mal mit dem Kernel
# abgleichen und prüfen, dass sich beide Partitionen ansprechen lassen.
partitionen() {  # <Loop-Gerät>
  local l=$1 n p soll ist v
  for v in 1 2 3 4 5 6 7 8 9 10; do
    for n in "$ESP_N" "$ROOT_N"; do
      p="${l}p$n"
      soll=$(cat "/sys/class/block/${p#/dev/}/dev" 2> /dev/null) || { sleep 1; continue 2; }
      ist=""; [[ -b $p ]] && ist=$(printf '%d:%d' "0x$(stat -c %t "$p")" "0x$(stat -c %T "$p")")
      if [[ $ist != "$soll" ]]; then rm -f "$p"; mknod "$p" b "${soll%:*}" "${soll#*:}"; fi
    done
    blockdev --getsize64 "${l}p$ESP_N" > /dev/null 2>&1 && blockdev --getsize64 "${l}p$ROOT_N" > /dev/null 2>&1 && return 0
    sleep 1
  done
  return 1
}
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
pacman -Syu --noconfirm --needed arch-install-scripts btrfs-progs dosfstools gptfdisk parted git file \
  qemu-system-x86 qemu-img edk2-ovmf python-pillow socat cryptsetup > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
# Das Abbild archlinux:base-devel lässt beim Installieren Übersetzungen, Sprachdaten und Handbuchseiten weg
# (NoExtract in /etc/pacman.conf). Der Installer übernimmt diese Datei für pacstrap – wie im Live-System, wo sie
# solche Zeilen nicht hat. Ohne das Löschen hier war das installierte System der Probe ein anderes als eines vom
# ISO: locale-gen fand de_DE nicht, Plasma war englisch (bemerkt am 17.12.2026 an den Bildern der Arbeitsfläche).
if grep -qE '^[[:space:]]*NoExtract' /etc/pacman.conf; then
  sed -i -E '/^[[:space:]]*NoExtract/d' /etc/pacman.conf
  note "pacman.conf des Containers: NoExtract entfernt (installiert wird vollständig, wie vom ISO)"
fi
# Ein früherer Lauf im selben Container hat das Projekt schon geholt (die Start-Probe des Paketbaus fährt erst
# unverschlüsselt, dann verschlüsselt): wegräumen, sonst scheitert das Holen (so am 18.12.2026, Lauf 50258821454).
rm -rf /mikos
if [[ -n ${MIKOS_COMMIT:-} ]]; then
  # der ISO-Bau gibt den Commit vor, aus dem er auch das ISO baut
  [[ $MIKOS_COMMIT =~ ^[0-9a-f]{40}$ ]] || die "MIKOS_COMMIT ist kein vollständiger Commit: $MIKOS_COMMIT"
  git init -q /mikos
  git -C /mikos fetch -q --depth 1 https://github.com/erebus04/mikos.git "$MIKOS_COMMIT" || die "Der Commit $MIKOS_COMMIT ist in erebus04/mikos nicht zu finden."
  git -C /mikos -c advice.detachedHead=false checkout -q FETCH_HEAD
  [[ $(git -C /mikos rev-parse HEAD) == "$MIKOS_COMMIT" ]] || die "Ausgecheckt ist nicht der verlangte Commit."
  note "mikos, Commit $(git -C /mikos log -1 --format='%h %s' | cut -c1-80)"
else
  git clone -q --depth 1 --branch "$BRANCH" https://github.com/erebus04/mikos.git /mikos
  note "mikos $BRANCH: $(git -C /mikos log -1 --format='%h %s' | cut -c1-80)"
fi
installer=/mikos/iso/overlay/airootfs/usr/local/bin/mikos-installieren
bash -n "$installer"
if [[ -c /dev/kvm ]]; then kvm=(-enable-kvm -cpu host); note "KVM: ja"; else kvm=(-cpu max); note "KVM: nein (langsamer)"; fi

step "Platten-Abbild"
rm -f "$IMG" "$IMG2"
# neben Windows: Platz für die Attrappe (gut 8 GB) und den freien Bereich, den MikOS braucht (32 GB)
truncate -s "$([[ $VARIANTE == neben-windows ]] && echo 48G || echo 40G)" "$IMG"
loop=$(losetup -fP --show "$IMG")
note "$IMG an $loop"
cleanup() {
  umount -R /mnt 2> /dev/null || true
  for m in mikos mikos-probe mikos-probe2 mikos-zweite; do [[ ! -e /dev/mapper/$m ]] || cryptsetup close "$m" 2> /dev/null || true; done
  losetup -d "$loop" 2> /dev/null || true
  [[ -z $loop2 ]] || losetup -d "$loop2" 2> /dev/null || true
}
trap cleanup EXIT
# Einen entsperrten Behälter schließen; nach dem Aushängen hält ihn manchmal noch etwas fest. Bleibt er offen, sagt die
# Ausgabe, wer: Prozesse, in deren Einhängungen er steht, und Behälter darauf.
schliessen() {  # <Name>
  local i p
  [[ -e /dev/mapper/$1 ]] || return 0
  for i in 1 2 3 4 5 6 7 8 9 10; do cryptsetup close "$1" 2> /dev/null && return 0; sleep 2; done
  note "Der Behälter $1 bleibt offen (nach $((i * 2)) Sekunden). Wer ihn festhält:"
  grep -E "/dev/mapper/" /proc/self/mountinfo | sed 's/^/      eingehängt: /' | cut -c1-200 || true
  for p in /proc/[0-9]*; do
    if grep -q "/dev/mapper/$1 " "$p/mountinfo" 2> /dev/null \
       || grep -q '^/mnt' < <(find "$p/fd" "$p/cwd" "$p/root" -maxdepth 1 -type l -printf '%l\n' 2> /dev/null || true); then
      printf '      Prozess %s: %s\n' "${p#/proc/}" "$(tr '\0' ' ' < "$p/cmdline" 2> /dev/null | cut -c1-120)"
    fi
  done | head -n 20
  ls /sys/class/block/dm-*/holders 2> /dev/null | sed 's/^/      /' | head -n 10 || true
  return 1
}
# Ohne udev legt niemand die Geräte von Partitionen an (siehe partitionen)
knoten() {  # <Gerät> …
  local p soll
  for p; do
    soll=$(cat "/sys/class/block/${p#/dev/}/dev" 2> /dev/null) || continue
    rm -f "$p"; mknod "$p" b "${soll%:*}" "${soll#*:}"
  done
}
if [[ $VARIANTE == neben-windows ]]; then
  # Windows-Attrappe: EFI-Partition (260 MiB) mit dem Bootmanager von Windows (eine Datei, die nur so heißt),
  # „Microsoft reserved“ und eine Datenpartition (8 GiB) mit erkennbarem Inhalt. Der Rest bleibt frei.
  sgdisk -n 1:0:+260M -t 1:ef00 -c "1:EFI system partition" -n 2:0:+16M -t 2:0c01 -c "2:Microsoft reserved partition" \
         -n 3:0:+8G -t 3:0700 -c "3:Basic data partition" "$loop" > /dev/null
  partprobe "$loop" 2> /dev/null || true
  sleep 1; knoten "${loop}p1" "${loop}p2" "${loop}p3"
  mkfs.fat -F 32 -n WINESP "${loop}p1" > /dev/null
  install -d /tmp/winesp; mount "${loop}p1" /tmp/winesp
  install -d /tmp/winesp/EFI/Microsoft/Boot
  printf 'MikOS-Probe: kein echter Bootmanager\n' > /tmp/winesp/EFI/Microsoft/Boot/bootmgfw.efi
  umount /tmp/winesp
  dd if=/dev/urandom of="${loop}p3" bs=1M count=16 status=none
  win_vorher="$(sha256sum "${loop}p1" "${loop}p2" | awk '{ print $1 }' | paste -sd' ')"
  win_daten="$(head -c 16777216 "${loop}p3" | sha256sum | awk '{ print $1 }')"
  win_uuid=$(blkid -p -o value -s PART_ENTRY_UUID "${loop}p1")
  note "Windows-Attrappe: ${loop}p1 (EFI, $win_uuid), ${loop}p2 (MSR), ${loop}p3 (Daten); frei: $(sgdisk -E "$loop" | tail -n 1) − $(sgdisk -F "$loop" | tail -n 1) Sektoren"
fi
if (( MIT_ZWEITER )); then
  truncate -s 20G "$IMG2"
  loop2=$(losetup -fP --show "$IMG2")
  note "zweite Platte: $IMG2 an $loop2 (als $ZWEITE_ART)"
  if [[ $ZWEITE_ART == einbinden ]]; then
    # vorhandene Daten: eine ext4-Partition mit einer Datei, die die Installation nicht anfassen darf
    sgdisk -n 1:0:0 -t 1:8300 -c 1:Archiv "$loop2" > /dev/null
    partprobe "$loop2" 2> /dev/null || true
    sleep 1; knoten "${loop2}p1"
    mkfs.ext4 -q -L Archiv "${loop2}p1"
    install -d /tmp/archiv; mount "${loop2}p1" /tmp/archiv
    echo "MikOS-Probe: vorhandene Daten" > /tmp/archiv/bleibt.txt
    umount /tmp/archiv
  fi
fi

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
  # seit dem 20.12.2026 mit Wiederherstellungsschlüssel (die Datei muss neu sein)
  rm -f "$WORK/schluessel"
  printf 'VERSCHLUESSELN=j\nPLATTENKENNWORT=%s\nWIEDERHERSTELLUNG=j\nSCHLUESSELDATEI=%s\n' "$CRYPT_PASS" "$WORK/schluessel" >> "$WORK/antworten"
  note "mit verschlüsselter Platte (LUKS2) und Wiederherstellungsschlüssel"
fi
case "$VARIANTE" in
  neben-windows) echo "MODUS=frei" >> "$WORK/antworten" ;;
  zweite-platte | behalten-zweite)
    printf 'ZWEITE=%s\nZWEITE_ART=%s\n' "$loop2" "$ZWEITE_ART" >> "$WORK/antworten"
    [[ $ZWEITE_ART != einbinden ]] || echo "ZWEITE_PARTITION=${loop2}p1" >> "$WORK/antworten" ;;
esac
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
  /^==> MikOS einrichten/ { exit }
  !quiet { print }' | sed -n '1,200p'
# ab „MikOS einrichten“ alles außer den Zeilen von mkinitcpio – dort stehen Aussehen, Windows, Prüfen und Fertig
quiet_log "$WORK/installation.log" | sed -n '/^==> MikOS einrichten/,$p' \
  | grep -vE '^\s*(==> (Using|Starting|Generating|Creating|Initcpio|Building|Running|Image)|->|Copied:|Updated:)' | tail -n 80
note "Dauer: $(( (SECONDS - t0) / 60 )) Minuten"
grep -qE '^.{0,12}==> Zusätzliche Programme' "$WORK/installation.log" || note "Hinweis: Dieser Installer kennt den Schritt „Zusätzliche Programme“ noch nicht (älterer Stand)."

# Wiederherstellungsschlüssel (seit dem 20.12.2026): liegt in der genannten Datei, steht nicht im Protokoll und
# öffnet die Platte
schluessel_pruefen() {  # <Datei> <Protokoll>
  local key
  [[ -s $1 ]] || die "Der Installer hat keinen Wiederherstellungsschlüssel abgelegt ($1)."
  key=$(tr -d '\n' < "$1")
  [[ $key =~ ^[cbdefghijklnrtuv]{8}(-[cbdefghijklnrtuv]{8}){7}$ ]] || die "Der Wiederherstellungsschlüssel hat nicht die Form von systemd."
  ! grep -qF "$key" "$2" /var/log/mikos-installieren.log 2> /dev/null || die "Der Wiederherstellungsschlüssel steht im Protokoll."
  printf '%s' "$key" | cryptsetup open --test-passphrase --key-file - "${loop}p$ROOT_N" || die "Der Wiederherstellungsschlüssel öffnet die Platte nicht."
  note "Wiederherstellungsschlüssel: abgelegt, nicht im Protokoll, öffnet die Platte"
}

if [[ $VARIANTE == neben-windows ]]; then
  step "Neben Windows: Attrappe unberührt, MikOS im freien Bereich"
  knoten "${loop}p1" "${loop}p2" "${loop}p3" "${loop}p4" "${loop}p5"
  [[ "$(sha256sum "${loop}p1" "${loop}p2" | awk '{ print $1 }' | paste -sd' ')" == "$win_vorher" ]] || die "Die EFI- oder MSR-Partition von Windows hat sich verändert."
  [[ "$(head -c 16777216 "${loop}p3" | sha256sum | awk '{ print $1 }')" == "$win_daten" ]] || die "Die Datenpartition von Windows hat sich verändert."
  [[ $(blkid -p -o value -s PART_ENTRY_NAME "${loop}p4") == MikOS-EFI && $(blkid -p -o value -s PART_ENTRY_NAME "${loop}p5") == MikOS ]] \
    || die "MikOS liegt nicht auf den Partitionen 4 und 5 ($(blkid -p -o value -s PART_ENTRY_NAME "${loop}p4"), $(blkid -p -o value -s PART_ENTRY_NAME "${loop}p5"))."
  ESP_N=4; ROOT_N=5
  note "Windows-Attrappe unverändert (Prüfsummen); MikOS: ${loop}p4 (EFI) und ${loop}p5"
fi

if (( CRYPT )) && grep -q 'SCHLUESSELDATEI' "$installer"; then
  partitionen "$loop" || die "Die Partitionen des Abbilds lassen sich nicht ansprechen."
  schluessel_pruefen "$WORK/schluessel" "$WORK/installation.log"
fi

if (( BEHALTEN )); then
  step "Neu installieren, Dateien behalten (MODUS=behalten)"
  partitionen "$loop" || die "Die Partitionen des Abbilds lassen sich nicht ansprechen."
  dev="${loop}p$ROOT_N"
  if (( CRYPT )); then
    schliessen mikos-zweite || true
    schliessen mikos || die "Der Installer hat die Platte nicht losgelassen."
    printf '%s' "$CRYPT_PASS" | cryptsetup open --key-file - "${loop}p$ROOT_N" mikos-probe || die "Die Platte lässt sich mit dem Kennwort nicht öffnen."
    dev=/dev/mapper/mikos-probe
  fi
  # Die zweite Platte (behalten-zweite): öffnen, und die Datei darauf, die bleiben muss
  zweite_auf() {  # setzt dev2
    dev2=""; (( MIT_ZWEITER )) || return 0
    knoten "${loop2}p1"; dev2="${loop2}p1"
    if (( CRYPT )); then
      schliessen mikos-zweite || die "Der Installer hat die zweite Platte nicht losgelassen."
      printf '%s' "$CRYPT_PASS" | cryptsetup open --key-file - "${loop2}p1" mikos-probe2 || die "Die zweite Platte lässt sich mit dem Kennwort nicht öffnen."
      dev2=/dev/mapper/mikos-probe2
    fi
  }
  zweite_zu() { if (( MIT_ZWEITER && CRYPT )); then cryptsetup close mikos-probe2; fi; }
  zweite_auf
  # wo /home liegt: auf der ersten oder der zweiten Platte
  homedev="$dev"; (( MIT_ZWEITER )) && [[ $ZWEITE_ART == home ]] && homedev="$dev2"
  if (( MIT_ZWEITER )) && [[ $ZWEITE_ART == daten ]]; then
    mount -o subvol=@daten "$dev2" /mnt; echo "MikOS-Probe: auf der Datenplatte" > /mnt/daten-bleiben.txt; umount /mnt
  fi
  # was bleiben muss (eine Datei und eine Einstellung in /home) und was verschwinden muss (eine Marke im System)
  mount -o subvol=@home "$homedev" /mnt
  echo "MikOS-Probe: bleibt beim Neuinstallieren" > /mnt/mike/behalten.txt
  install -d /mnt/mike/.config
  echo "[Probe]\nbleibt=ja" > /mnt/mike/.config/mikos-probe-einstellung
  chown -R "$(stat -c %u:%g /mnt/mike)" /mnt/mike/behalten.txt /mnt/mike/.config/mikos-probe-einstellung
  umount /mnt
  mount -o subvol=@ "$dev" /mnt
  echo "MikOS-Probe: altes System" > /mnt/etc/mikos-probe-alt
  umount /mnt
  zweite_zu
  (( CRYPT )) && cryptsetup close mikos-probe
  sync
  base=(ZIEL="$loop" MODUS=behalten RECHNER=mikos-test NAME="Mike Test" PASSWORT=MikOS-Test-123 TASTATUR=at ZEITZONE=Europe/Vienna LOESCHEN=JA)
  # 1. ein Benutzer, den es dort nicht gibt: scheitert vor jeder Änderung
  printf '%s\n' "${base[@]}" BENUTZER=niemand > "$WORK/antworten-falsch"
  (( CRYPT )) && printf 'PLATTENKENNWORT=%s\n' "$CRYPT_PASS" >> "$WORK/antworten-falsch"
  if bash "$installer" --antworten "$WORK/antworten-falsch" --ohne-uefi --alle-treiber > "$WORK/installation-falsch.log" 2>&1; then
    die "Neu installieren mit einem unbekannten Benutzer ist nicht gescheitert."
  fi
  grep -q 'keinen Benutzer „niemand“' "$WORK/installation-falsch.log" && ! grep -q 'Ab hier wird die Platte verändert' "$WORK/installation-falsch.log" \
    || { tail -n 20 "$WORK/installation-falsch.log"; die "Mit einem unbekannten Benutzer hätte der Installer vor jeder Änderung abbrechen müssen."; }
  note "unbekannter Benutzer: abgelehnt, bevor sich etwas änderte ($(grep -o 'gefunden: [^)]*' "$WORK/installation-falsch.log" | head -n 1))"
  # 2. richtig: derselbe Benutzer
  printf '%s\n' "${base[@]}" BENUTZER=mike > "$WORK/antworten2"
  if (( CRYPT )); then
    rm -f "$WORK/schluessel2"
    printf 'PLATTENKENNWORT=%s\nWIEDERHERSTELLUNG=j\nSCHLUESSELDATEI=%s\n' "$CRYPT_PASS" "$WORK/schluessel2" >> "$WORK/antworten2"
  fi
  t1=$SECONDS
  if ! bash "$installer" --antworten "$WORK/antworten2" --ohne-uefi "${konsole[@]}" --alle-treiber > "$WORK/installation2.log" 2>&1; then
    quiet_log "$WORK/installation2.log" | tail -n 120
    die "Neu installieren mit „Dateien behalten“ ist fehlgeschlagen (siehe oben)."
  fi
  quiet_log "$WORK/installation2.log" | grep -E '^==> |Snapshot von /home|Neu angelegt|Behalten|Aussehen|Tastatur|wie bisher|zweite|Datenplatte' | sed -n '1,40p'
  note "Dauer: $(( (SECONDS - t1) / 60 )) Minuten"
  partitionen "$loop" || die "Die Partitionen des Abbilds lassen sich nicht ansprechen."
  if (( CRYPT )); then schliessen mikos-zweite || true; schliessen mikos || die "Der Installer hat die Platte nicht losgelassen."; fi
  (( CRYPT )) && schluessel_pruefen "$WORK/schluessel2" "$WORK/installation2.log"
  dev="${loop}p$ROOT_N"
  if (( CRYPT )); then
    printf '%s' "$CRYPT_PASS" | cryptsetup open --key-file - "${loop}p$ROOT_N" mikos-probe || die "Nach dem Neuinstallieren öffnet das bisherige Kennwort die Platte nicht."
    dev=/dev/mapper/mikos-probe
  fi
  zweite_auf
  mount -o subvolid=5 "$dev" /mnt
  if (( MIT_ZWEITER )) && [[ $ZWEITE_ART == home ]]; then
    # /home liegt auf der zweiten Platte: Auf der ersten darf keines entstanden sein; geprüft wird das echte
    [[ ! -e /mnt/@home ]] || die "Auf der ersten Platte ist ein zweites /home entstanden."
    grep -qE '^UUID=[^[:space:]]+[[:space:]]+/home[[:space:]]' /mnt/@/etc/fstab || die "/etc/fstab nennt /home nicht."
    install -d /tmp/zweite-home; mount -o subvolid=5 "$dev2" /tmp/zweite-home
    mkdir /mnt/@home /mnt/@home-vor-neuinstallation-probe 2> /dev/null || true
    mount --bind /tmp/zweite-home/@home /mnt/@home
    ls -d /tmp/zweite-home/@home-vor-neuinstallation-* > /dev/null 2>&1 || die "Auf der zweiten Platte wurde kein Snapshot von @home angelegt."
  fi
  if (( MIT_ZWEITER )) && [[ $ZWEITE_ART == daten ]]; then
    grep -qE '^UUID=[^[:space:]]+[[:space:]]+/daten[[:space:]].*nofail' /mnt/@/etc/fstab || die "/etc/fstab nennt die Datenplatte nicht mehr."
    install -d /tmp/zweite-daten; mount -o ro,subvol=@daten "$dev2" /tmp/zweite-daten
    [[ $(cat /tmp/zweite-daten/daten-bleiben.txt 2> /dev/null) == "MikOS-Probe: auf der Datenplatte" ]] || die "Die Datei auf der Datenplatte ist nicht mehr da."
    [[ $(stat -c %u /tmp/zweite-daten) == "$(stat -c %u /mnt/@home/mike)" ]] || die "Die Datenplatte gehört nicht mehr dem Benutzer."
    umount /tmp/zweite-daten
    note "Datenplatte: wieder eingetragen, Datei darauf unverändert"
  fi
  if (( MIT_ZWEITER && CRYPT )); then
    grep -q '^mikos-zweite UUID=' /mnt/@/etc/crypttab && [[ $(stat -c %a /mnt/@/etc/cryptsetup-keys.d/mikos-zweite.key) == 400 ]] || die "crypttab oder Schlüsseldatei der zweiten Platte fehlen."
  fi
  ls -d /mnt/@home-vor-neuinstallation-* > /dev/null 2>&1 || die "Vor dem Neuinstallieren wurde kein Snapshot von @home angelegt."
  [[ -f /mnt/@home/mike/behalten.txt && -f /mnt/@home/mike/.config/mikos-probe-einstellung ]] || die "Datei oder Einstellung in /home ist nicht mehr da."
  [[ $(stat -c %u /mnt/@home/mike/behalten.txt) == "$(stat -c %u /mnt/@home/mike)" ]] || die "Die Datei in /home gehört nicht mehr dem Benutzer."
  [[ ! -e /mnt/@/etc/mikos-probe-alt ]] || die "Das alte System ist noch da (/etc/mikos-probe-alt)."
  [[ ! -e /mnt/@home/mike/.config/autostart/mikos-first-login.desktop ]] || die "Die Einstellungen sollten bleiben – trotzdem steht das Theme für die erste Anmeldung bereit."
  grep -qx 'XKBLAYOUT=at' /mnt/@/etc/vconsole.conf && [[ $(readlink /mnt/@/etc/localtime) == /usr/share/zoneinfo/Europe/Vienna ]] \
    || die "Tastatur oder Zeitzone sind nicht die gewählten (at, Europe/Vienna)."
  uid=$(awk -F: '$1 == "mike" { print $3 }' /mnt/@/etc/passwd)
  [[ $uid == "$(stat -c %u /mnt/@home/mike)" ]] || die "Der neue Benutzer mike hat nicht die Nummer seines Ordners ($uid)."
  note "behalten: Datei und Einstellung in /home da (Besitzer $uid), Snapshot $(basename /mnt/@home-vor-neuinstallation-*), altes System ersetzt; Tastatur at, Zeitzone Europe/Vienna"
  if mountpoint -q /mnt/@home; then
    umount /mnt/@home; rmdir /mnt/@home /mnt/@home-vor-neuinstallation-probe; umount /tmp/zweite-home
    note "/home: auf der zweiten Platte geblieben, dort mit Snapshot"
  fi
  umount /mnt
  zweite_zu
  (( CRYPT )) && cryptsetup close mikos-probe
fi

# Snapshots von Hand (MikOS Cockpit ab 0.30): im installierten System wirklich anlegen und löschen –
# echtes Btrfs, echtes snapper; das Werkzeug läuft hier als root in der chroot-Umgebung.
step "Snapshots anlegen und löschen (system-aendern)"
rootdev="${loop}p$ROOT_N"; probe_map=""
if (( CRYPT )); then
  if [[ -e /dev/mapper/mikos ]]; then
    # der Installer konnte den Behälter nicht schließen (Hinweis im Protokoll) – dann ist er noch offen
    rootdev=/dev/mapper/mikos; probe_map=mikos
  else
    printf '%s' "$CRYPT_PASS" | cryptsetup open --key-file - "${loop}p$ROOT_N" mikos-probe || die "Die Platte lässt sich mit dem Kennwort nicht öffnen."
    rootdev=/dev/mapper/mikos-probe; probe_map=mikos-probe
  fi
fi
mount -o subvol=@ "$rootdev" /mnt
mount "${loop}p$ESP_N" /mnt/boot
if [[ $VARIANTE == neben-windows ]]; then
  # Bleibt Windows im Bootmenü, wenn die Kernel-Einträge neu geschrieben werden (wie bei jedem Kernel-Update)?
  grep -qi "guid($win_uuid)" /mnt/boot/limine.conf || die "Windows fehlt im Bootmenü (guid($win_uuid))."
  if arch-chroot /mnt limine-mkinitcpio > "$WORK/limine-neu.log" 2>&1; then
    grep -qi "guid($win_uuid)" /mnt/boot/limine.conf || die "Nach dem Neuschreiben der Kernel-Einträge fehlt Windows im Bootmenü."
    note "Bootmenü: Windows bleibt, auch nachdem limine-mkinitcpio die Kernel-Einträge neu geschrieben hat"
  else
    tail -n 8 "$WORK/limine-neu.log" | sed 's/^/    /'
    note "Hinweis: limine-mkinitcpio lief in der Probe nicht durch – ob Windows ein Kernel-Update übersteht, ist offen"
  fi
fi

if [[ -n ${MIKOS_PAKETLISTE:-} ]]; then
  pacman --root /mnt -Q > "$MIKOS_PAKETLISTE" 2> /dev/null || die "Die Pakete des installierten Systems lassen sich nicht auflisten."
  note "Paketliste für die Update-Ampel: $(wc -l < "$MIKOS_PAKETLISTE") Pakete"
fi
# Ist das System deutsch, wie der Installer es zusagt? Die Sprache muss erzeugt sein, und die Übersetzungen der
# Programme müssen auf der Platte liegen (siehe oben: NoExtract). Hier, weil das System erst jetzt wieder
# eingehängt ist – der Installer hängt es am Ende aus.
sprachen=$(arch-chroot /mnt locale -a 2> /dev/null || true)
grep -qiE '^de_DE\.utf-?8$' <<< "$sprachen" \
  || die "Im installierten System fehlt die Sprache de_DE.UTF-8 (locale-gen gescheitert?). Vorhanden: $(tr '\n' ' ' <<< "$sprachen")"
uebersetzungen=$(find /mnt/usr/share/locale/de/LC_MESSAGES -name '*.mo' 2> /dev/null | wc -l)
(( uebersetzungen >= 200 )) \
  || die "Im installierten System liegen nur $uebersetzungen deutsche Übersetzungsdateien – Plasma wäre englisch."
note "Sprache: de_DE.UTF-8 erzeugt, $uebersetzungen deutsche Übersetzungsdateien"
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
  if nummern | grep -x "$neu" > /dev/null; then cat "$WORK/snap2.txt"; die "snapper führt den Snapshot $neu nach dem Löschen noch."; fi
  [[ $(nummern | wc -l) -eq $vor ]] || die "Nach dem Löschen stimmt die Zahl der Snapshots nicht ($(nummern | wc -l) statt $vor)."
  # der Ordner darf noch kurz liegen bleiben (Btrfs räumt gelöschte Subvolumes im Hintergrund ab)
  [[ ! -e /mnt/.snapshots/$neu/snapshot ]] || { ls -la "/mnt/.snapshots/$neu"; cat "$WORK/snap2.txt"; die "Das Subvolume des Snapshots $neu ist nach dem Löschen noch da."; }
  arch-chroot /mnt "$sa" snapshots-aufraeumen > "$WORK/snap3.txt" 2>&1 || { cat "$WORK/snap3.txt"; die "snapshots-aufraeumen scheitert."; }
  note "angelegt ($neu: $zeile), Unzulässiges abgelehnt, gelöscht; $(grep '^Aufgeräumt' "$WORK/snap3.txt" || tail -n 1 "$WORK/snap3.txt")"
else
  note "übersprungen: Das installierte MikOS Cockpit kennt die Snapshot-Befehle noch nicht."
fi
# Wie beim Installieren vom ISO (seit MikOS Cockpit 0.51.1): arch-chroot reicht /run des Live-Systems durch, dort liegt
# der Socket des Systembus – dahinter antwortet aber nicht das snapper des installierten Systems. Bis 0.51.0 schloss
# das Werkzeug aus dem Socket auf einen brauchbaren Bus, snapper meldete „ServiceUnknown“, und die Hardware wurde beim
# Installieren nicht eingerichtet (Mikes Installation vom 22.12.2026; im Container der Probe gibt es keinen Systembus,
# deshalb fiel es hier nie auf). Die Probe legt deshalb einen Socket hin, hinter dem niemand antwortet.
if grep -q '^snapper_ueber_bus()' "/mnt$sa" 2> /dev/null; then
  bus_pid=""
  if [[ ! -e /run/dbus/system_bus_socket ]]; then
    install -d /run/dbus
    socat UNIX-LISTEN:/run/dbus/system_bus_socket,fork /dev/null > /dev/null 2>&1 &
    bus_pid=$!
    for _ in $(seq 1 25); do [[ -S /run/dbus/system_bus_socket ]] && break; sleep 0.2; done
  fi
  bus_weg() { if [[ -n $bus_pid ]]; then kill "$bus_pid" 2> /dev/null || true; wait "$bus_pid" 2> /dev/null || true; rm -f /run/dbus/system_bus_socket; fi; }
  [[ -S /run/dbus/system_bus_socket ]] || { bus_weg; die "Der Socket für die Probe mit dem Systembus ließ sich nicht anlegen."; }
  arch-chroot /mnt test -S /run/dbus/system_bus_socket \
    || { bus_weg; die "arch-chroot reicht /run nicht durch – die Probe mit dem Systembus des Live-Systems prüft so nichts."; }
  arch-chroot /mnt "$sa" snapshot-anlegen "Probe: mit dem Systembus des Live-Systems" > "$WORK/snap4.txt" 2>&1 \
    || { cat "$WORK/snap4.txt"; bus_weg; die "snapshot-anlegen scheitert in der chroot-Umgebung, sobald der Systembus des Live-Systems sichtbar ist – so richtet der Installer die Hardware nicht ein."; }
  neu=$(sed -nE 's/^Snapshot ([0-9]+) angelegt: .*/\1/p' "$WORK/snap4.txt")
  [[ -n $neu ]] || { cat "$WORK/snap4.txt"; bus_weg; die "snapshot-anlegen nennt keine Nummer (Probe mit dem Systembus)."; }
  arch-chroot /mnt "$sa" snapshots-loeschen "$neu" > "$WORK/snap5.txt" 2>&1 || { cat "$WORK/snap5.txt"; bus_weg; die "snapshots-loeschen scheitert (Probe mit dem Systembus)."; }
  bus_weg
  note "mit sichtbarem Systembus des Live-Systems: Snapshot $neu angelegt und gelöscht (snapper ohne Bus)"
else
  note "übersprungen: Das installierte MikOS Cockpit unterscheidet den Systembus des Live-Systems noch nicht (vor 0.51.1)."
fi
# Der Installer darf die Hardware nicht mehr deshalb auslassen. Sein Protokoll liegt im Subvolume @log, das hier
# nicht eingehängt ist – eigens dazuholen, nur lesend.
logs=$(mktemp -d)
if mount -o subvol=@log,ro "$rootdev" "$logs" 2> /dev/null; then
  if [[ -f $logs/mikos-install.log ]]; then
    if grep -q 'Ohne Snapshot ändere ich nichts' "$logs/mikos-install.log"; then
      grep -n -B2 -A2 'Ohne Snapshot ändere ich nichts' "$logs/mikos-install.log" | sed 's/^/    > /'
      umount "$logs"
      die "Der Installer hat die Hardware nicht eingerichtet: Vor dem Einrichten ließ sich kein Snapshot anlegen (/var/log/mikos-install.log)."
    fi
    note "Protokoll der Einrichtung: kein gescheiterter Snapshot ($(grep -c '' "$logs/mikos-install.log") Zeilen)"
  else
    note "Hinweis: /var/log/mikos-install.log liegt nicht im Subvolume @log – nicht geprüft"
  fi
  umount "$logs"
else
  note "Hinweis: Das Subvolume @log ließ sich nicht einhängen – das Protokoll der Einrichtung ist nicht geprüft"
fi
rmdir "$logs" 2> /dev/null || true
# Start-Einstellungen (MikOS Cockpit 0.41, zusammen mit der Ruhezustand-Probe): Wartezeit des Bootmenüs und Zahl der
# Snapshots im Bootmenü, mit dem Werkzeug im Abbild. Die Wartezeit muss stehen bleiben, wenn die Limine-Werkzeuge
# das Menü neu schreiben (das tun sie bei jedem Kernel-Update).
if (( RUHE )); then
  se=$sa
  if ! grep -q '^bootmenue_wartezeit()' "/mnt$se" 2> /dev/null; then
    grep -q '^bootmenue_wartezeit()' /mikos/apps/mikos-cockpit/helper/system-aendern || die "Weder das installierte MikOS Cockpit noch der Zweig $BRANCH kennt „bootmenue-wartezeit“."
    install -d /mnt/usr/local/lib/mikos-probe
    install -m 755 /mikos/apps/mikos-cockpit/helper/system-aendern /mnt/usr/local/lib/mikos-probe/system-aendern
    install -m 644 /mikos/apps/mikos-cockpit/helper/hardware-regeln /mnt/usr/local/lib/mikos-probe/hardware-regeln
    se=/usr/local/lib/mikos-probe/system-aendern
  fi
  echo "--- Start-Einstellungen"
  zeit=$(sed -nE 's/^timeout:[[:space:]]*//p' /mnt/boot/limine.conf | tail -n 1)
  ziel=10; [[ $zeit == 10 ]] && ziel=8
  arch-chroot /mnt "$se" bootmenue-wartezeit "$ziel" > "$WORK/start1.txt" 2>&1 || { cat "$WORK/start1.txt"; die "bootmenue-wartezeit scheitert."; }
  [[ $(grep -c '^timeout:' /mnt/boot/limine.conf) == 1 ]] && grep -qx "timeout: $ziel" /mnt/boot/limine.conf || die "Die Wartezeit steht nicht in limine.conf."
  arch-chroot /mnt limine-update > "$WORK/start2.txt" 2>&1 || { tail -n 12 "$WORK/start2.txt" | sed 's/^/    > /'; die "limine-update scheitert im Abbild."; }
  grep -qx "timeout: $ziel" /mnt/boot/limine.conf || die "Nach limine-update steht die Wartezeit nicht mehr auf $ziel – die Limine-Werkzeuge überschreiben sie."
  for bad in 0 4 31 -1 zehn '10; id'; do
    arch-chroot /mnt "$se" bootmenue-wartezeit "$bad" > /dev/null 2>&1 && die "bootmenue-wartezeit nimmt an: $bad"
  done
  grep -qx "timeout: $ziel" /mnt/boot/limine.conf || die "Ein abgelehnter Aufruf hat die Wartezeit geändert."
  case $zeit in
    1|2|3|5|8|10|15|30)
      arch-chroot /mnt "$se" bootmenue-wartezeit "$zeit" > /dev/null 2>&1 || die "Die Wartezeit ließ sich nicht zurückstellen."
      grep -qx "timeout: $zeit" /mnt/boot/limine.conf || die "Die Wartezeit steht nicht wieder auf $zeit." ;;
  esac
  note "Wartezeit: ${zeit:-nicht gesetzt} -> $ziel, bleibt nach limine-update, Unzulässiges abgelehnt, zurück auf ${zeit:-$ziel}"
  lss=/mnt/etc/limine-snapper-sync.conf
  cp "$lss" "$WORK/lss.vorher"
  arch-chroot /mnt "$se" bootmenue-snapshots 7 > "$WORK/start3.txt" 2>&1 || { cat "$WORK/start3.txt"; die "bootmenue-snapshots scheitert."; }
  grep -qx 'MAX_SNAPSHOT_ENTRIES=7' "$lss" && grep -qxF '# MikOS Cockpit: MAX_SNAPSHOT_ENTRIES von Hand gewählt' "$lss" && [[ $(grep -c '^MAX_SNAPSHOT_ENTRIES=' "$lss") == 1 ]] \
    || { grep -n 'SNAPSHOT' "$lss"; die "Die Zahl der Snapshots steht nicht wie erwartet in $lss."; }
  arch-chroot /mnt "$se" bootmenue-snapshots 4 > /dev/null 2>&1 || die "bootmenue-snapshots scheitert beim zweiten Mal."
  grep -qx 'MAX_SNAPSHOT_ENTRIES=4' "$lss" && [[ $(grep -cF '# MikOS Cockpit: MAX_SNAPSHOT_ENTRIES von Hand gewählt' "$lss") == 1 ]] || die "Nach dem zweiten Setzen steht die Markierung doppelt oder die Zahl stimmt nicht."
  for bad in 2 11 0 acht; do
    arch-chroot /mnt "$se" bootmenue-snapshots "$bad" > /dev/null 2>&1 && die "bootmenue-snapshots nimmt an: $bad"
  done
  if grep -qF 'MAX_SNAPSHOT_ENTRIES von Hand gewählt' /mnt/usr/bin/mikos-apply 2> /dev/null; then merkt="mikos-apply lässt die gewählte Zahl stehen"; else merkt="(das installierte mikos-apply kennt die Markierung noch nicht)"; fi
  cp "$WORK/lss.vorher" "$lss"
  note "Snapshots im Bootmenü: 5 -> 7 -> 4 mit Markierung, Unzulässiges abgelehnt, zurück auf den Stand von vorher; $merkt"
fi
snap_a=""; snap_b=""
if (( SNAP )); then
  step "Snapshot-Probe vorbereiten: Meldedienst, Snapshot A, Änderung, Snapshot B"
  grep -q 'snapshot-anlegen' "/mnt$sa" 2> /dev/null || die "Das installierte MikOS Cockpit kennt snapshot-anlegen nicht – die Snapshot-Probe braucht es."
  # Ein kleiner Dienst meldet bei jedem Start ins Journal, welcher Stand läuft. Er wird vor Snapshot A
  # eingerichtet und steckt deshalb in jedem der Stände. Das Journal liegt auf einem eigenen Subvolume
  # (@log) und bleibt, gleich aus welchem Snapshot gestartet wird.
  install -d /mnt/usr/local/bin /mnt/etc/systemd/system/multi-user.target.wants
  cat > /mnt/usr/local/bin/mikos-probe-stand <<'PROBE'
#!/bin/sh
# Nur im Abbild der Start-Probe (scripts/test-installation.sh in mikos-repo).
marke=nein; [ -e /etc/mikos-probe-marke ] && marke=ja
heim=nein; [ -e /home/mike/mikos-probe-heim ] && heim=ja
# Lässt sich im System schreiben? (Aus einem nur lesbaren Snapshot gestartet nur mit der Schicht im Arbeitsspeicher.)
schreibbar=nein; echo "beim Start geschrieben" > /etc/mikos-probe-schreibtest 2> /dev/null && schreibbar=ja
echo "MIKOS-PROBE-STAND marke=$marke heim=$heim schreibbar=$schreibbar wurzel=$(findmnt -no FSTYPE,SOURCE / | tr -s ' ' ':') kernel=$(uname -r) module=$([ -d "/usr/lib/modules/$(uname -r)" ] && echo da || echo fehlen)"
PROBE
  chmod 755 /mnt/usr/local/bin/mikos-probe-stand
  printf '[Unit]\nDescription=MikOS-Probe: meldet, welcher Stand laeuft\nAfter=local-fs.target\n\n[Service]\nType=oneshot\nExecStart=/usr/local/bin/mikos-probe-stand\n\n[Install]\nWantedBy=multi-user.target\n' \
    > /mnt/etc/systemd/system/mikos-probe-stand.service
  ln -sf ../mikos-probe-stand.service /mnt/etc/systemd/system/multi-user.target.wants/mikos-probe-stand.service
  anlegen() {  # <Beschreibung>: legt einen Snapshot an und nennt seine Nummer
    arch-chroot /mnt "$sa" snapshot-anlegen "$1" > "$WORK/snap-probe.txt" 2>&1 || { cat "$WORK/snap-probe.txt" >&2; die "snapshot-anlegen scheitert ($1)."; }
    sed -nE 's/^Snapshot ([0-9]+) angelegt: .*/\1/p' "$WORK/snap-probe.txt"
  }
  # Im laufenden System trägt der Dienst limine-snapper-sync jeden neuen Snapshot gleich ins Bootmenü ein. Im
  # Abbild läuft kein Dienst – deshalb hier nach jedem Snapshot von Hand. (Am 16.12.2026 gemessen: Ein Abgleich
  # erst nach beiden Snapshots trägt nur den neuesten ein; ältere holt das Werkzeug nicht nach.)
  abgleichen() {
    arch-chroot /mnt limine-snapper-sync > "$WORK/snap-sync.txt" 2>&1 < /dev/null \
      || { tail -n 8 "$WORK/snap-sync.txt" | sed 's/^/    > /'; die "limine-snapper-sync scheitert im Abbild."; }
  }
  if (( RETTUNG )); then
    # Die Paketquelle hat mikos-rettung vielleicht noch nicht (Probe eines Zweigs): dann aus dem Zweig bauen
    if ! pacman --root /mnt -Q mikos-rettung > /dev/null 2>&1; then
      note "mikos-rettung kommt aus dem Zweig, nicht aus der Paketquelle"
      mapfile -t brauchen < <(cd /mikos/packages/mikos-rettung && startdir=$PWD bash -c '. ./PKGBUILD; printf "%s\n" "${makedepends[@]}"')
      pacman -S --noconfirm --needed "${brauchen[@]}" > /tmp/pacman.log 2>&1 || { tail -n 20 /tmp/pacman.log; die "Die Bauwerkzeuge der Rettung fehlen."; }
      id bau > /dev/null 2>&1 || useradd -m bau
      install -d -o bau /paket-rettung; chown -R bau /mikos
      ( cd /mikos/packages/mikos-rettung && runuser -u bau -- env PKGDEST=/paket-rettung makepkg --noconfirm --nodeps ) > "$WORK/rettung-bau.log" 2>&1 \
        || { tail -n 30 "$WORK/rettung-bau.log"; die "mikos-rettung lässt sich nicht bauen."; }
      cp /paket-rettung/mikos-rettung-*.pkg.tar.* /mnt/root/
      arch-chroot /mnt bash -c 'pacman -U --noconfirm /root/mikos-rettung-*.pkg.tar.*; rm -f /root/mikos-rettung-*' > "$WORK/rettung-einbau.log" 2>&1 \
        || { tail -n 30 "$WORK/rettung-einbau.log"; die "mikos-rettung lässt sich nicht installieren."; }
      grep 'MikOS Rettung' "$WORK/rettung-einbau.log" | sed 's/^/    /' || true
    fi
    [[ -s /mnt/boot/EFI/MikOS/rettung.efi ]] || die "Die Rettung liegt nicht auf der Startpartition."
    grep -qE '^/\+?MikOS Rettung$' /mnt/boot/limine.conf || { cat /mnt/boot/limine.conf; die "Im Bootmenü fehlt der Eintrag „MikOS Rettung“."; }
    sed 's/^/    rettung.conf: /' /mnt/boot/EFI/MikOS/rettung.conf
    grep -qx "WURZEL=$(blkid -p -o value -s UUID "$rootdev")" /mnt/boot/EFI/MikOS/rettung.conf || die "rettung.conf nennt nicht das Dateisystem von MikOS."
    if (( CRYPT )); then grep -qx "LUKS=$(cryptsetup luksUUID "${loop}p$ROOT_N")" /mnt/boot/EFI/MikOS/rettung.conf || die "rettung.conf nennt nicht die verschlüsselte Platte."; fi
    grep -qx 'KEYMAP=de-latin1.*' /mnt/boot/EFI/MikOS/rettung.conf || die "rettung.conf nennt nicht die deutsche Tastatur."
    note "Startpartition: $(df -h --output=used,avail,pcent /mnt/boot | tail -n 1 | tr -s ' ') (belegt, frei)"
  fi
  snap_a=$(anlegen "Probe A vor der Aenderung")
  [[ $snap_a =~ ^[0-9]+$ ]] || die "Snapshot A hat keine Nummer bekommen."
  abgleichen
  # die Änderung: eine Datei im System (wird von Snapshots erfasst) und eine im Benutzerordner (eigenes
  # Subvolume @home – bleibt, gleich aus welchem Snapshot gestartet wird)
  echo "nach Snapshot A angelegt" > /mnt/etc/mikos-probe-marke
  mount -o subvol=@home "$rootdev" /mnt/home
  [[ -d /mnt/home/mike ]] || die "Der Benutzerordner /home/mike fehlt im Abbild."
  echo "nach Snapshot A angelegt" > /mnt/home/mike/mikos-probe-heim
  umount /mnt/home
  snap_b=$(anlegen "Probe B nach der Aenderung")
  [[ $snap_b =~ ^[0-9]+$ && $snap_b -gt $snap_a ]] || die "Snapshot B hat keine gültige Nummer bekommen ($snap_b)."
  abgleichen
  [[ ! -e /mnt/.snapshots/$snap_a/snapshot/etc/mikos-probe-marke && -e /mnt/.snapshots/$snap_b/snapshot/etc/mikos-probe-marke ]] \
    || die "Die Änderung steckt nicht so in den Snapshots wie erwartet (A ohne, B mit)."
  [[ -x /mnt/.snapshots/$snap_a/snapshot/usr/local/bin/mikos-probe-stand ]] || die "Der Meldedienst fehlt in Snapshot A."
  note "Snapshot A = $snap_a (ohne die Änderung), Snapshot B = $snap_b (mit); Änderung: /etc/mikos-probe-marke und /home/mike/mikos-probe-heim"
  # Das Werkzeug zum Zurückgehen: was ist es, was kann es ohne Bedienung? (nur zur Auskunft)
  echo "--- limine-snapper-restore"
  { file /mnt/usr/bin/limine-snapper-restore 2> /dev/null || ls -la /mnt/usr/bin/limine-snapper-restore; } | sed 's/^/    /' || true
  head -c 1500 /mnt/usr/bin/limine-snapper-restore 2> /dev/null | grep -a . | head -n 40 | sed 's/^/    | /' || true
  echo "--- Snapshots im Bootmenü nach dem Abgleich"
  grep -E '^ *///[0-9]+ ' /mnt/boot/limine.conf | sed 's/^/    /' || true
  grep -qE "^ *///$snap_a( |\$)" /mnt/boot/limine.conf && grep -qE "^ *///$snap_b( |\$)" /mnt/boot/limine.conf \
    || die "Nach dem Abgleich stehen nicht beide Snapshots ($snap_a, $snap_b) im Bootmenü."
fi
# Der Anmeldebildschirm ist der Plasma Login Manager (seit dem 18.12.2026): eingeschaltet, und vom alten – SDDM mit
# eigenem Theme unter X11 – ist nichts mehr im Abbild, auch der X-Server nicht.
[[ $(readlink /mnt/etc/systemd/system/display-manager.service 2> /dev/null) == */plasmalogin.service ]] \
  || die "Der Anmeldebildschirm ist nicht eingeschaltet: display-manager.service zeigt auf „$(readlink /mnt/etc/systemd/system/display-manager.service 2> /dev/null)“ statt auf plasmalogin.service."
for p in sddm mikos-sddm xorg-server; do
  if compgen -G "/mnt/var/lib/pacman/local/$p-[0-9]*" > /dev/null; then die "Im Abbild ist noch $p installiert."; fi
done
[[ ! -e /mnt/usr/bin/Xorg && ! -e /mnt/usr/bin/sddm ]] || die "Xorg oder sddm liegen noch im Abbild."
[[ -x /mnt/usr/lib/mikos/anmeldung-hintergrund ]] || die "Das Werkzeug anmeldung-hintergrund fehlt im Abbild."
note "Anmeldebildschirm: Plasma Login Manager eingeschaltet; kein SDDM, kein X-Server. Übrig mit xorg/xf86 im Namen: $(find /mnt/var/lib/pacman/local -maxdepth 1 -type d \( -name 'xorg*' -o -name 'xf86*' \) -printf '%f\n' | sed -E 's/-[0-9][^-]*-[0-9]+$//' | sort | paste -sd' ')"
# Der Prüflauf von Btrfs ist ab Werk monatlich eingeplant (seit MikOS Cockpit 0.42) – wenn der Installer des Zweigs das
# schon vorsieht
if grep -q 'btrfs-scrub@-.timer' "$installer"; then
  [[ -L /mnt/etc/systemd/system/timers.target.wants/btrfs-scrub@-.timer ]] || die "Der Prüflauf von Btrfs (btrfs-scrub@-.timer) ist nicht eingeschaltet."
  note "Prüflauf von Btrfs: monatlich eingeplant (btrfs-scrub@-.timer)"
fi
# Snapshots (seit dem 26.12.2026, Abschnitt „Snapshots: aufräumen, keine stündlichen“ in mikos-apply): „snapper
# create-config“ schaltet den stündlichen Zeitplan samt snapper-timeline.timer von selbst ein, das Aufräumen aber
# niemand – auf Mikes Rechner standen nach vier Tagen 103 Snapshots. Geprüft wird, sobald das installierte mikos-apply
# den Abschnitt hat.
if grep -q 'snapper-cleanup.timer' /mnt/usr/bin/mikos-apply 2> /dev/null; then
  wants=/mnt/etc/systemd/system/timers.target.wants
  [[ -L $wants/snapper-cleanup.timer ]] || die "Das tägliche Aufräumen der Snapshots (snapper-cleanup.timer) ist nicht eingeschaltet."
  [[ ! -e $wants/snapper-timeline.timer && ! -L $wants/snapper-timeline.timer ]] || die "Der stündliche Zeitplan (snapper-timeline.timer) ist noch eingeschaltet."
  grep -qx 'TIMELINE_CREATE="no"' /mnt/etc/snapper/configs/root || die "In /etc/snapper/configs/root steht nicht TIMELINE_CREATE=\"no\": $(grep '^TIMELINE_CREATE' /mnt/etc/snapper/configs/root | tr '\n' ' ')"
  grep -qx 'NUMBER_LIMIT="20"' /mnt/etc/snapper/configs/root || die "In /etc/snapper/configs/root steht nicht NUMBER_LIMIT=\"20\": $(grep '^NUMBER_LIMIT=' /mnt/etc/snapper/configs/root | tr '\n' ' ')"
  note "Snapshots: keine stündlichen, tägliches Aufräumen eingeschaltet, höchstens 20 Update-Snapshots"
else
  note "Snapshots: Das installierte mikos-apply richtet das Aufräumen noch nicht ein – nicht geprüft."
fi
if [[ $ANMELDUNG == hintergrund ]]; then
  # im Abbild selbst, mit eingehängtem /proc – so läuft das Werkzeug wie auf dem installierten System (als root)
  bild_probe=/usr/share/wallpapers/MikOS-Nordlicht/contents/images/3840x2160.png
  arch-chroot /mnt /usr/lib/mikos/anmeldung-hintergrund setzen "$bild_probe" > "$WORK/hintergrund.log" 2>&1 \
    || { cat "$WORK/hintergrund.log"; die "anmeldung-hintergrund scheitert im Abbild."; }
  grep -qxF 'Image=file:///var/lib/mikos/anmeldung/hintergrund.png' /mnt/etc/plasmalogin.conf \
    && [[ $(stat -c %a /mnt/etc/plasmalogin.conf) == 644 && -f /mnt/var/lib/mikos/anmeldung/hintergrund.png ]] \
    || { cat /mnt/etc/plasmalogin.conf 2> /dev/null; die "anmeldung-hintergrund hat den Hintergrund nicht wie erwartet eingetragen."; }
  note "Probe: eigener Hintergrund (Nordlicht) mit dem Werkzeug gesetzt – $(tr '\n' ' ' < /mnt/etc/plasmalogin.conf)"
fi
# Der Anmeldebildschirm liegt auf der ersten Konsole – dorthin kehrt die Probe nach dem Abstecher auf die
# Textkonsole zurück.
greeter_vt=1
if (( DESKTOP )); then
  # (anhängen: Hat die Probe oben einen Hintergrund gesetzt, steht in der Datei schon der Abschnitt dazu)
  printf '[Autologin]\nUser=mike\nSession=plasma\nRelogin=false\n' >> /mnt/etc/plasmalogin.conf
  chmod 644 /mnt/etc/plasmalogin.conf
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
if (( RUHE )); then
  # Das Werkzeug: das des installierten MikOS Cockpit, wenn es den Ruhezustand schon kennt – sonst (nur für die Probe)
  # das aus dem Zweig von erebus04/mikos, den die Probe geholt hat.
  ruhe_werkzeug=/usr/lib/mikos-cockpit/system-aendern
  if ! grep -q '^ruhezustand()' "/mnt$ruhe_werkzeug" 2> /dev/null; then
    grep -q '^ruhezustand()' /mikos/apps/mikos-cockpit/helper/system-aendern || die "Weder das installierte MikOS Cockpit noch der Zweig $BRANCH kennt „ruhezustand“."
    install -d /mnt/usr/local/lib/mikos-probe
    install -m 755 /mikos/apps/mikos-cockpit/helper/system-aendern /mnt/usr/local/lib/mikos-probe/system-aendern
    install -m 644 /mikos/apps/mikos-cockpit/helper/hardware-regeln /mnt/usr/local/lib/mikos-probe/hardware-regeln
    ruhe_werkzeug=/usr/local/lib/mikos-probe/system-aendern
    note "Ruhezustand: Werkzeug aus dem Zweig $BRANCH (das installierte kennt den Befehl noch nicht)"
  fi
  install -d /mnt/usr/local/bin /mnt/etc/systemd/system/graphical.target.wants
  sed "s|@WERKZEUG@|$ruhe_werkzeug|g" > /mnt/usr/local/bin/mikos-probe-ruhezustand <<'PROBE'
#!/bin/bash
# Nur im Abbild der Start-Probe (scripts/test-installation.sh in mikos-repo). Steht in der Merkdatei „bereit“,
# richtet der Dienst den Ruhezustand ein, schickt das System schlafen und meldet nach dem Aufwachen ins Journal.
export LC_ALL=C
s=/var/lib/mikos-probe-ruhezustand
[[ -e $s ]] || exit 0
melde() { echo "MIKOS-PROBE-RUHE $*"; }
stand() {
  echo "swap=$(swapon --noheadings --show=NAME,PRIO | tr -s ' ' ':' | paste -sd,) fstab=$(grep -c 'MikOS Cockpit: Ruhezustand' /etc/fstab) datei=$([[ -e /swap/swapfile ]] && echo da || echo weg) ordner=$([[ -e /swap ]] && echo da || echo weg) subvol=$(btrfs subvolume list / | grep -c 'path @swap$') kann=$(busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager CanHibernate | tr -d '"' | cut -d' ' -f2)"
}
# Nach dem Aufwachen: jede Sekunde ein Lebenszeichen auf die Platte (mit sync) – stirbt das System kurz danach,
# zeigt die Datei, wie lange es lebte und was der Kernel zuletzt sagte.
puls() {  # <Sekunden> <Kennzeichen>
  local i
  for i in $(seq 1 "$1"); do
    {
      echo "puls $2 $i up=$(cut -d' ' -f1 /proc/uptime) last=$(cut -d' ' -f1-3 /proc/loadavg) frei=$(awk '/^MemAvailable:/ { print $2 }' /proc/meminfo)kB swap=$(awk 'NR > 1 { printf "%s:%s:%s ", $1, $4, $5 }' /proc/swaps) boot=$(cut -c1-8 /proc/sys/kernel/random/boot_id)"
      dmesg 2> /dev/null | tail -n 3 | cut -c1-200 | sed 's/^/    k: /'
    } >> /var/log/mikos-probe-ruhe-puls.txt
    sync
    sleep 1
  done
}
davor() {  # was der vorige Start zuletzt ins Journal schrieb – ungefiltert ab dem Einschlafen
  journalctl -b -1 --no-pager -o short-monotonic 2> /dev/null | awk '/hibernate requested/ { an = 1 } an' | tail -n 70 | while read -r zeile; do melde "davor: ${zeile:0:220}"; done
}
case $(cat "$s") in
  bereit)
    echo eingerichtet > "$s"
    melde "vorher $(stand)"
    out=$(@WERKZEUG@ ruhezustand an 2>&1); rc=$?
    melde "an rc=$rc | $(tail -n 3 <<< "$out" | paste -sd'|')"
    melde "nach-an $(stand) groesse=$(stat -c %s /swap/swapfile 2> /dev/null || echo 0) speicher=$(awk '/^MemTotal:/ { print $2 * 1024 }' /proc/meminfo)"
    # ein zweites Mal einrichten muss ablehnen
    @WERKZEUG@ ruhezustand an > /dev/null 2>&1 && melde "FEHLER zweites Einrichten angenommen"
    if (( rc != 0 )); then echo fertig > "$s"; exit 0; fi
    echo vorher > /run/mikos-probe-ruhe-marke
    sync
    melde "schlafe boot=$(cat /proc/sys/kernel/random/boot_id)"
    systemctl hibernate; hrc=$?
    puls 20 erster
    melde "aufgewacht rc=$hrc marke=$(cat /run/mikos-probe-ruhe-marke 2> /dev/null || echo fehlt) boot=$(cat /proc/sys/kernel/random/boot_id)"
    out=$(@WERKZEUG@ ruhezustand aus 2>&1); rc=$?
    melde "aus rc=$rc | $(tail -n 2 <<< "$out" | paste -sd'|')"
    melde "nach-aus $(stand)"
    @WERKZEUG@ ruhezustand aus > /dev/null 2>&1 && melde "FEHLER zweites Entfernen angenommen"
    # Reste, wie sie nach dem Zurückgehen auf einen Snapshot bleiben können:
    # (a) @swap mit einer Auslagerungsdatei liegt noch da, /etc/fstab weiß nichts davon – Einrichten muss es übernehmen
    dev=$(findmnt -no SOURCE / | sed 's/\[.*//'); top=$(mktemp -d)
    mount -o subvolid=5 "$dev" "$top" && btrfs subvolume create "$top/@swap" > /dev/null && btrfs filesystem mkswapfile --size 1g --uuid clear "$top/@swap/swapfile" > /dev/null 2>&1
    umount "$top"
    out=$(@WERKZEUG@ ruhezustand an 2>&1); rc=$?
    melde "rest-an rc=$rc uebrig=$(grep -c 'früheren Einrichten' <<< "$out") $(stand) groesse=$(stat -c %s /swap/swapfile 2> /dev/null || echo 0) fstab-nofail=$(grep -c '^[^#].*swap.*nofail' /etc/fstab)"
    # (b) /etc/fstab nennt die Auslagerung noch, Subvolume und Datei sind weg – der nächste Start muss trotzdem bis zum
    #     Desktop kommen, und Entfernen muss aufräumen (das prüft der Zweig „verwaist“ nach dem nächsten Start)
    swapoff /swap/swapfile; umount /swap
    mount -o subvolid=5 "$dev" "$top" && { rm -f "$top/@swap/swapfile"; btrfs subvolume delete "$top/@swap" > /dev/null; umount "$top"; }
    rmdir "$top"
    echo verwaist > "$s"
    melde "verwaist-vorbereitet $(stand)"
    sync
    ;;
  verwaist)
    echo fertig > "$s"
    melde "verwaist-gestartet zustand=$(systemctl is-system-running 2> /dev/null) gescheitert=$(systemctl list-units --failed --no-legend --plain 2> /dev/null | awk '{ print $1 }' | paste -sd,) $(stand)"
    out=$(@WERKZEUG@ ruhezustand aus 2>&1); rc=$?
    melde "verwaist-aus rc=$rc | $(tail -n 1 <<< "$out")"
    melde "verwaist-danach $(stand)"
    sync
    ;;
  eingerichtet)
    # ein neuer Start, obwohl das System schlafen gegangen war: Es ist nicht aufgewacht – oder aufgewacht und
    # gleich danach neu gestartet. Zur Klärung ein zweiter Versuch aus diesem frischen Start (Auslagerung aus fstab).
    echo zweiter > "$s"
    melde "NEUSTART statt Aufwachen boot=$(cat /proc/sys/kernel/random/boot_id) $(stand) kernel=$(uname -r)"
    davor
    journalctl -b --no-pager -o short-monotonic 2> /dev/null | grep -iE 'hibernat|PM: Image|resume' | grep -v 'nosave memory' | head -n 12 | while read -r zeile; do melde "jetzt: ${zeile:0:220}"; done
    echo vorher2 > /run/mikos-probe-ruhe-marke
    sync
    melde "zweiter-versuch schlafe boot=$(cat /proc/sys/kernel/random/boot_id) resume=$(cat /sys/power/resume):$(cat /sys/power/resume_offset)"
    systemctl hibernate; hrc=$?
    puls 20 zweiter
    melde "zweiter-versuch aufgewacht rc=$hrc marke=$(cat /run/mikos-probe-ruhe-marke 2> /dev/null || echo fehlt) boot=$(cat /proc/sys/kernel/random/boot_id)"
    echo fertig > "$s"
    ;;
  zweiter)
    echo fertig > "$s"
    melde "ZWEITER NEUSTART statt Aufwachen boot=$(cat /proc/sys/kernel/random/boot_id) $(stand)"
    davor
    ;;
esac
exit 0
PROBE
  chmod 755 /mnt/usr/local/bin/mikos-probe-ruhezustand
  printf '[Unit]\nDescription=MikOS-Probe: Ruhezustand\nAfter=plasmalogin.service multi-user.target\n\n[Service]\nType=oneshot\nTimeoutStartSec=900\nExecStartPre=/usr/bin/sleep 20\nExecStart=/usr/local/bin/mikos-probe-ruhezustand\n\n[Install]\nWantedBy=graphical.target\n' \
    > /mnt/etc/systemd/system/mikos-probe-ruhezustand.service
  ln -sf ../mikos-probe-ruhezustand.service /mnt/etc/systemd/system/graphical.target.wants/mikos-probe-ruhezustand.service
  note "Ruhezustand: Probe-Dienst ins Abbild gelegt (wartet auf die Merkdatei)"
  # Auskunft für die Seite Zustand von MikOS Cockpit: Unter welchen Namen legt Kup seine Einstellungen ab?
  # (Qt legt solche Namen als UTF-16 ins Programm, deshalb beide Lesarten)
  echo "--- Kup: $(pacman --root /mnt -Q kup 2> /dev/null || echo 'nicht installiert') – Namen der Einstellungen, aus dem Programm gelesen"
  # (pacman nennt die Pfade mit der Wurzel davor: /mnt/usr/…)
  kup_dateien=$(pacman --root /mnt -Qlq kup 2> /dev/null | sed 's|^/mnt/|/|' | grep -E '\.so(\.[0-9.]+)?$|/bin/[^/]+$' || true)
  [[ -n $kup_dateien ]] || echo "    keine Programmdateien gefunden"
  for f in $kup_dateien; do
    [[ -f /mnt$f && ! -L /mnt$f ]] || continue
    { strings -e l "/mnt$f"; strings "/mnt$f"; } 2> /dev/null > "$WORK/kup-zeichen.txt" || true
    echo "    $f: $(wc -l < "$WORK/kup-zeichen.txt") Zeichenketten"
    grep -iE '^(kup settings|plan/.*|plan [a-z ]+|[a-z ]*plans?|[a-z ]*backups? [a-z ]+|[a-z ]+ backups?)$' "$WORK/kup-zeichen.txt" | awk 'length($0) <= 40' | sort -u | head -n 40 | sed 's/^/      /' || true
  done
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
zweite=(); [[ -f $IMG2 ]] && zweite=(-drive "file=$IMG2,format=raw,if=virtio")
# Für die Bilder der Arbeitsfläche ohne die VMware-Maus von QEMU (vmport): Der Gast schaltet sie sonst als
# Zeigegerät mit festen Koordinaten ein, und „mouse_move“ der Steuerung (bewegt um ein Stück) bleibt ohne
# Wirkung – der Mauszeiger stand in jedem Bild in der Mitte und löste dort Kurzinfos aus.
# Seit dem 18.12.2026 immer: Auch am Anmeldebildschirm bewegt die Probe den Mauszeiger.
maschine=q35,vmport=off
cp /usr/share/edk2/x64/OVMF_VARS.4m.fd "$WORK/vars.fd"
qemu-system-x86_64 -machine "$maschine" "${kvm[@]}" -m 4096 -smp 2 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd \
  -drive if=pflash,format=raw,file="$WORK/vars.fd" \
  -drive file="$IMG",format=raw,if=virtio "${zweite[@]}" \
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
  kill -0 "$qemu" 2> /dev/null && ok=1     # vorläufig: Das Journal entscheidet unten (Anmeldebildschirm gestartet?)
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
# Tasten wie auf einer deutschen Tastatur: y und z liegen vertauscht, der Bindestrich auf der Taste rechts vom Punkt
tippe() {
  local c k i
  for (( i = 0; i < ${#1}; i++ )); do
    c="${1:i:1}"
    case "$c" in
      y) k=z ;; z) k=y ;; Y) k='shift-z' ;; Z) k='shift-y' ;; -) k=slash ;; ' ') k=spc ;; .) k='dot' ;; /) k='shift-7' ;; =) k='shift-0' ;;
      [A-Z]) k="shift-${c,,}" ;; *) k="$c" ;;
    esac
    mon "sendkey $k"; sleep 0.25
  done
}
# Zeigen zwei Bilder des Bildschirms dieselbe Leiste am unteren Rand? Verglichen werden die untersten 60 Zeilen
# (mittlere Abweichung je Farbwert unter 4 von 255): Arbeitsfläche und Anmeldebildschirm haben dasselbe Wallpaper,
# aber nur die Arbeitsfläche hat die Leiste. Eine weiterlaufende Uhr ändert das Ergebnis nicht.
gleich() {
  python3 -c 'import sys; from PIL import Image, ImageChops, ImageStat
a = Image.open(sys.argv[1]).convert("RGB"); b = Image.open(sys.argv[2]).convert("RGB")
k = (0, a.size[1] - 60, a.size[0], a.size[1])
sys.exit(0 if a.size == b.size and sum(ImageStat.Stat(ImageChops.difference(a.crop(k), b.crop(k))).mean) / 3 < 4 else 1)' "$1" "$2" 2> /dev/null
}
if (( ok && CRYPT )); then
  mon "screendump $WORK/s2.ppm"; sleep 2
  shot 2-anmeldung "$WORK/s2.ppm"
elif (( ok && DESKTOP )); then
  note "Anmeldung erreicht nach $i Sekunden; die Probe meldet mike an und fotografiert die Arbeitsfläche"
  bild() { mon "screendump $WORK/$1.ppm"; sleep 2; shot "$1" "$WORK/$1.ppm"; }
  sleep 240    # Anmeldung, erster Start von Plasma, mikos-look richtet das Design ein
  bild 3-arbeitsflaeche
  mon "mouse_move 400 300"; sleep 1; mon "mouse_move 300 200"; sleep 8
  bild 4-zeiger-an-der-leiste
  # für alle weiteren Bilder: Zeiger an den rechten Rand, über das Wallpaper
  mon "mouse_move 3000 -300"; sleep 2
  mon "sendkey meta_l"; sleep 12
  bild 5-startmenue
  mon "sendkey esc"; sleep 3
  mon "sendkey meta_l-e"; sleep 40
  bild 6-dolphin
  mon "sendkey alt-f4"; sleep 4
  mon "sendkey alt-spc"; sleep 8; tippe "systemsettings"; sleep 6; mon "sendkey ret"; sleep 40
  bild 7-systemeinstellungen
  mon "sendkey alt-f4"; sleep 4
  mon "sendkey alt-spc"; sleep 8; tippe "mikos-cockpit"; sleep 6; mon "sendkey ret"; sleep 45
  bild 7b-cockpit
  starte() { mon "sendkey alt-spc"; sleep 8; tippe "$1"; sleep 6; mon "sendkey ret"; sleep "${2:-25}"; }
  schliesse() { mon "sendkey alt-f4"; sleep 4; }
  # MikOS Cockpit Seite für Seite, Fenster maximiert – die Bilder der Einstiegsseiten der Repos stammen von hier:
  # ein wirklich installiertes MikOS, keine Nachstellung. Maximiert wird einmal (Meta+Bild-auf schaltet um); die
  # App merkt sich das und öffnet danach maximiert.
  mon "sendkey meta_l-pgup"; sleep 6; bild c1-cockpit-start; schliesse
  seite() { starte "mikos-cockpit --seite $1" "${3:-35}"; bild "$2"; schliesse; }
  seite aussehen c2-cockpit-aussehen
  seite aussehen/theme c3-cockpit-theme
  seite software c4-cockpit-software 60
  seite system c5-cockpit-system 45
  seite system/updates c6-cockpit-updates
  # (seit MikOS Cockpit 0.41) Zustand; Hardware mit dem Abschnitt Ruhezustand. Eine ältere App zeigt dafür die
  # Seite System, wie sie sie kennt.
  seite system/zustand c8-cockpit-zustand 45
  seite system/hardware c9-cockpit-hardware 45
  seite drucker c7-cockpit-drucker 45
  # GTK: dunkel, dann hell (Programme bleiben offen; Plasma schreibt die Farben neu, GTK 3 lädt sie nach)
  starte gtk3-widget-factory; bild 9-gtk3-dunkel; schliesse
  starte gtk4-widget-factory; bild 10-gtk4-dunkel; schliesse
  starte adwaita-1-demo; bild 11-libadwaita-dunkel; schliesse
  # Helle Darstellung über den Schalter von MikOS Cockpit (seit 0.35.5 auch als Befehl) – nicht nur das
  # Farbschema: auch Plasma-Stil, Icons und GTK ziehen mit, wie beim Knopf auf der Seite Aussehen › Theme.
  starte "mikos-cockpit --darstellung hell" 45
  bild 8-helle-darstellung
  mon "sendkey meta_l"; sleep 12; bild 8b-hell-startmenue; mon "sendkey esc"; sleep 3
  mon "sendkey meta_l-e"; sleep 30; bild 8c-hell-dolphin; schliesse
  starte "mikos-cockpit --seite aussehen/theme" 40; bild 8d-hell-cockpit; schliesse
  starte gtk3-widget-factory; bild 12-gtk3-hell; schliesse
  starte gtk4-widget-factory; bild 13-gtk4-hell; schliesse
  starte adwaita-1-demo; bild 14-libadwaita-hell; schliesse
  # Farbtöne und Wallpaper (seit dem 17.12.2026, MikOS Cockpit 0.37). Erst ein Wallpaper mit heller und dunkler
  # Fassung in der hellen Darstellung, dann der Farbton Mitternacht: Plasma muss dabei von selbst auf die dunkle
  # Fassung wechseln. Danach Fjord mit eigenem Akzent, und die übrigen Wallpaper.
  starte "plasma-apply-wallpaperimage /usr/share/wallpapers/MikOS-Gipfel-Tag-und-Nacht/" 20
  bild w1-gipfel-in-hell
  starte "mikos-cockpit --darstellung farbton=MikOSMitternacht" 50
  bild w2-gipfel-in-mitternacht
  mon "sendkey meta_l-e"; sleep 30; bild f1-mitternacht-dolphin; schliesse
  starte "mikos-cockpit --seite aussehen/theme" 40; bild f2-mitternacht-cockpit; schliesse
  starte "plasma-apply-wallpaperimage /usr/share/wallpapers/MikOS-Nordlicht/" 20
  starte "mikos-cockpit --darstellung farbton=MikOSFjord" 45
  bild f3-fjord-nordlicht
  mon "sendkey meta_l"; sleep 12; bild f4-fjord-startmenue; mon "sendkey esc"; sleep 3
  mon "sendkey meta_l-e"; sleep 30; bild f5-fjord-dolphin; schliesse
  starte "plasma-apply-wallpaperimage /usr/share/wallpapers/MikOS-Hoehenlinien/" 20; bild w3-hoehenlinien
  starte "plasma-apply-wallpaperimage /usr/share/wallpapers/MikOS-Grat/" 20; bild w4-grat
  starte "mikos-cockpit --seite aussehen/wallpaper" 45; bild w5-cockpit-wallpaper; schliesse
  # Icon-Themes (MikOS Cockpit 0.43, seit dem 19.12.2026), erst dunkel mit dem Farbton Fjord: Nordlicht in Dolphin
  # und im Startmenü; Kontur zeigt die Ordner in der Akzentfarbe des Farbschemas – unter Fjord Gletschergrün, nicht
  # das Eisblau seiner Ersatzfarben (so ist zu sehen, dass Plasma das Stylesheet ersetzt). Dann Alpenglühen und
  # die helle Darstellung: Die Wahl bleibt beim Wechsel (MikOS-Alpengluehen-Light). Zum Schluss MikOS und dunkel.
  starte "mikos-cockpit --darstellung icons=nordlicht" 30
  mon "sendkey meta_l-e"; sleep 30; bild i1-nordlicht-dolphin; schliesse
  mon "sendkey meta_l"; sleep 12; bild i2-nordlicht-startmenue; mon "sendkey esc"; sleep 3
  starte "mikos-cockpit --darstellung icons=kontur" 30
  mon "sendkey meta_l-e"; sleep 30; bild i3-kontur-fjord-dolphin; schliesse
  starte "mikos-cockpit --darstellung icons=alpengluehen" 30
  starte "mikos-cockpit --darstellung hell" 45
  mon "sendkey meta_l-e"; sleep 30; bild i4-alpengluehen-hell-dolphin; schliesse
  starte "mikos-cockpit --seite aussehen/theme" 40; bild i5-alpengluehen-hell-cockpit; schliesse
  starte "mikos-cockpit --darstellung icons=mikos" 30
  starte "mikos-cockpit --darstellung dunkel" 45
  # Startseite noch einmal, jetzt lange nach der ersten Suche des Update-Hinweises (drei Minuten nach der Anmeldung):
  # Die Kachel „Updates“ zeigt dessen Stand und nicht „Unbekannt“ (MikOS Cockpit 0.38.3, von Mike am 17.12.2026 bemerkt).
  seite start z1-cockpit-start-nach-hinweis
  # Zum Schluss abmelden: Der Anmeldebildschirm erscheint (die automatische Anmeldung der Probe gilt nur für den
  # ersten Start, Relogin=false). Mit MIKOS_ANMELDUNG=hintergrund zeigt er das Bild, das das Werkzeug
  # anmeldung-hintergrund eingetragen hat – so ist zu sehen, dass der Plasma Login Manager es annimmt.
  mon "sendkey alt-spc"; sleep 8; tippe "abmelden"; sleep 6; mon "sendkey ret"; sleep 6; mon "sendkey ret"
  sleep 50; bild z2-anmeldebildschirm-nach-dem-abmelden
  mon "sendkey shift"; sleep 6; bild z3-anmeldung-nach-dem-abmelden
elif (( ok )); then
  note "Anmeldung erreicht nach $i Sekunden"
  sleep 60     # Anmeldebildschirm und Plasma-Dienste starten lassen
  mon "screendump $WORK/s2.ppm"; sleep 2
  shot 2-anmeldung "$WORK/s2.ppm"
  # eine Taste: vom Bild mit der Uhr zur Anmeldung selbst. Umschalt, kein Zeichen – der Plasma Login Manager
  # reicht die Taste ins Kennwortfeld weiter.
  wecktaste='shift'
  mon "sendkey $wecktaste"; sleep 6
  mon "screendump $WORK/s2b.ppm"; sleep 2
  shot 2b-anmeldung-eingabe "$WORK/s2b.ppm"
  # die Maus: Der Zeiger muss im nächsten Bild woanders stehen (nur fürs Bild)
  mon "mouse_move 180 120"; sleep 2
  mon "screendump $WORK/s2b1.ppm"; sleep 1
  shot 2b1-zeiger-bewegt "$WORK/s2b1.ppm"
  # MIKOS_KONSOLE=anmeldung (nur für die Probe): vom Anmeldebildschirm mit Strg+Alt+F3 auf eine Textkonsole und
  # zurück. Mit SDDM unter Wayland blieb der Bildschirm danach schwarz (Lauf 50235803221), mit dem Plasma Login
  # Manager kommt er wieder (Lauf 50246526583). Nicht im gewöhnlichen Lauf: Scheitert die Rückkehr, scheitert auch
  # die Anmeldung danach.
  if [[ ${MIKOS_KONSOLE:-} == anmeldung ]]; then
    mon "sendkey ctrl-alt-f3"; sleep 4
    mon "screendump $WORK/s2b2.ppm"; sleep 1
    shot 2b2-textkonsole "$WORK/s2b2.ppm"
    mon "sendkey ctrl-alt-f$greeter_vt"; sleep 6
    mon "mouse_move 20 20"; mon "sendkey shift"; sleep 2     # eine Eingabe; hält auch den Anmeldebildschirm wach
    mon "screendump $WORK/s2b3.ppm"; sleep 1
    shot 2b3-zurueck "$WORK/s2b3.ppm"
  fi
  # das Kennwort tippen und anmelden – ob es gelang, sagt unten das Journal
  for k in "${USER_KEYS[@]}"; do mon "sendkey $k"; sleep 0.3; done
  sleep 4; mon "screendump $WORK/s2c.ppm"; sleep 2
  shot 2c-anmeldung-getippt "$WORK/s2c.ppm"
  if [[ -c /dev/kvm ]]; then sleep 100; else sleep 300; fi
  mon "screendump $WORK/s2d.ppm"; sleep 2
  shot 2d-nach-der-anmeldung "$WORK/s2d.ppm"
  getippt=1
  # Abmelden und ein zweites Mal anmelden (seit dem 18.12.2026, mit dem Anmeldebildschirm unter Wayland): Kommt der
  # Anmeldebildschirm nach dem Abmelden wieder? Zu SDDM unter Wayland gab es Berichte über einen schwarzen
  # Bildschirm an genau dieser Stelle. Abgemeldet wird mit dem Kurzbefehl von Plasma „Abmelden ohne Rückfrage“
  # (Strg+Alt+Umschalt+Entf) – gleich nach der Anmeldung, solange die Sitzung sicher vorn ist (auf einer
  # Textkonsole könnte die Tastenfolge einen Neustart auslösen). Im Lauf 50239004347 bewirkte der Kurzbefehl
  # nichts; deshalb danach zwei weitere Wege, jeweils nur, wenn der Bildschirm noch die Arbeitsfläche zeigt:
  # über die Suche („abmelden“, dann bestätigen) und über den Abmeldedialog (Strg+Alt+Entf, Eingabetaste).
  abgemeldet=""
  for weg in kurzbefehl suche dialog; do
    case $weg in
      kurzbefehl) mon "sendkey ctrl-alt-shift-delete" ;;
      suche)      mon "sendkey alt-spc"; sleep 8; tippe "abmelden"; sleep 6
                  mon "screendump $WORK/s2g0.ppm"; sleep 1; shot 2g-suche-abmelden "$WORK/s2g0.ppm"
                  mon "sendkey ret"; sleep 6; mon "screendump $WORK/s2g1.ppm"; sleep 1; shot 2g-suche-danach "$WORK/s2g1.ppm"
                  mon "sendkey ret" ;;
      dialog)     mon "sendkey esc"; sleep 2; mon "sendkey ctrl-alt-delete"; sleep 6
                  mon "screendump $WORK/s2g2.ppm"; sleep 1; shot 2g-abmeldedialog "$WORK/s2g2.ppm"
                  mon "sendkey ret" ;;
    esac
    if [[ -c /dev/kvm ]]; then sleep 40; else sleep 150; fi
    mon "screendump $WORK/s2g.ppm"; sleep 1
    if ! gleich "$WORK/s2d.ppm" "$WORK/s2g.ppm"; then abgemeldet=$weg; break; fi
  done
  note "Abmelden: ${abgemeldet:-nicht gelungen (der Bildschirm zeigt weiter die Arbeitsfläche)}"
  shot 2g-nach-dem-abmelden "$WORK/s2g.ppm"
  mon "sendkey $wecktaste"; sleep 6
  mon "screendump $WORK/s2h.ppm"; sleep 1; shot 2h-zweite-anmeldung-eingabe "$WORK/s2h.ppm"
  for k in "${USER_KEYS[@]}"; do mon "sendkey $k"; sleep 0.3; done
  if [[ -c /dev/kvm ]]; then sleep 60; else sleep 240; fi
  mon "screendump $WORK/s2i.ppm"; sleep 1; shot 2i-nach-der-zweiten-anmeldung "$WORK/s2i.ppm"
  # Gegenprobe aus der zweiten Sitzung (nur Bilder): auf die Textkonsole und zurück – kommt KWin in dieser Maschine wieder?
  # Auf welcher Konsole die Sitzung liegt, hängt vom Anmeldebildschirm ab; deshalb beide ansehen.
  mon "sendkey ctrl-alt-f3"; sleep 4
  mon "screendump $WORK/s2e.ppm"; sleep 1; shot 2e-sitzung-textkonsole "$WORK/s2e.ppm"
  for n in 1 2; do
    mon "sendkey ctrl-alt-f$n"; sleep 6
    mon "mouse_move 20 20"; sleep 2
    mon "screendump $WORK/s2f$n.ppm"; sleep 1; shot "2f-konsole-$n" "$WORK/s2f$n.ppm"
  done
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
partitionen "$loop" || die "Die Partitionen des Abbilds lassen sich nicht ansprechen."
rootdev="${loop}p$ROOT_N"
if (( CRYPT )); then
  [[ $(blkid -s TYPE -o value "${loop}p$ROOT_N") == crypto_LUKS ]] || die "Die zweite Partition ist nicht verschlüsselt."
  printf '%s' "$CRYPT_PASS" | cryptsetup open --readonly --key-file - "${loop}p$ROOT_N" mikos-probe || die "Die Platte lässt sich mit dem Kennwort nicht öffnen."
  rootdev=/dev/mapper/mikos-probe
  note "Platte: LUKS2, mit dem Kennwort geöffnet"
fi
mount -o ro,subvol=@ "$rootdev" /mnt
mount -o ro,subvol=@log "$rootdev" /mnt/var/log
j=(journalctl --directory=/mnt/var/log/journal -b 0 --no-pager -q)
note "Boot: $("${j[@]}" -o short-monotonic | tail -n 1 | cut -c1-120)"
if (( MIT_ZWEITER )); then
  # Die zweite Platte muss beim ersten Start eingehängt worden sein (verschlüsselt: vorher mit der Schlüsseldatei
  # entsperrt, ohne Kennwortabfrage)
  ziel=$([[ $ZWEITE_ART == home ]] && echo home || echo daten)
  # erst in eine Datei: „grep -q“ hört beim ersten Treffer auf, journalctl bekäme SIGPIPE – mit pipefail hieße das
  # „nicht gefunden“ (Lauf 50587685261: „Mounted /home.“ stand da, die Probe meldete das Gegenteil)
  "${j[@]}" -o cat > "$WORK/journal-zweite.txt" 2> /dev/null || true
  grep -E "Mounted ($ziel\.mount|/$ziel)" "$WORK/journal-zweite.txt" | head -n 2 | sed 's/^/    /' || true
  grep -qE "Mounted ($ziel\.mount|/$ziel)" "$WORK/journal-zweite.txt" || { grep -iE "$ziel|zweite|cryptsetup" "$WORK/journal-zweite.txt" | head -n 20 | sed 's/^/    /'; die "Die zweite Platte (/$ziel) wurde beim ersten Start nicht eingehängt."; }
  if (( CRYPT )) && [[ $ZWEITE_ART != einbinden ]]; then
    grep -qiE 'Cryptography Setup for mikos-zweite|mikos.x2dzweite' "$WORK/journal-zweite.txt" || die "Die verschlüsselte zweite Platte wurde beim Start nicht entsperrt."
    note "zweite Platte: beim Start mit der Schlüsseldatei entsperrt"
  fi
  note "zweite Platte: /$ziel beim ersten Start eingehängt"
  grep -E "[[:space:]]/${ziel}[[:space:]]" /mnt/etc/fstab | sed 's/^/    fstab: /'
fi
echo "--- Fehler (Priorität err)"
"${j[@]}" -p err -o cat | sort | uniq -c | sort -rn | head -n 30 | sed 's/^/    /' || true
echo "--- gescheiterte Dienste"
"${j[@]}" -o cat | grep -E 'Failed to start|failed with result' | sort -u | head -n 30 | sed 's/^/    /' || true
echo "--- Anmeldedienst (Plasma Login Manager)"
dienst_zeilen=$("${j[@]}" -u plasmalogin.service -o cat | head -n 40 || true)
head -n 25 <<< "$dienst_zeilen" | cut -c1-200 | sed 's/^/    /'
dienst=0
grep -qE 'Started Plasma Login Manager|Display server started|Greeter starting' <<< "$dienst_zeilen" && dienst=1
"${j[@]}" -o cat | grep -iE 'plasma-login|plasmalogin' | grep -iE 'error|fail|warn|cannot|not found' | sort | uniq -c | sort -rn | head -n 15 | cut -c1-200 | sed 's/^/    /' || true
echo "--- Plasma Login Manager: Dateien seines Benutzers und Einstellungen nach dem Lauf"
find /mnt/var/lib/plasmalogin -maxdepth 3 -type f -not -path '*/.cache/*' 2> /dev/null | sed 's|^/mnt||' | head -n 20 | sed 's/^/    /' || true
if [[ -f /mnt/etc/plasmalogin.conf ]]; then echo "    /etc/plasmalogin.conf:"; head -n 20 /mnt/etc/plasmalogin.conf | sed 's/^/      /'; else note "/etc/plasmalogin.conf gibt es nicht (nichts eingestellt)"; fi
echo "--- Anmeldebildschirm: Pakete"
for d in /mnt/var/lib/pacman/local/{plasma-login-manager,plasma-keyboard,kwin,libinput,xorg-xwayland,mikos-settings}-[0-9r]*/; do [[ -d $d ]] && note "$(basename "$d")"; done || true
echo "--- Sitzungen und Konsolen (Anmeldedienst, KWin)"
"${j[@]}" -o cat | grep -E 'New session|Removed session|Session .* logged out|VT|kwin_wayland.*(drm|session|pause|resume|activ|master)|Failed to (take|open|restore)' | grep -vE 'kwin_wayland_wrapper|QML|qt\.' | head -n 40 | cut -c1-220 | sed 's/^/    /' || true
angemeldet=1
if (( ${getippt:-0} )); then
  echo "--- Anmeldung über die Tastatur"
  # (erst einsammeln, dann suchen: In einer Leitung beendet „grep -q“ sich beim ersten Treffer, und mit pipefail
  # gälte das abgebrochene journalctl dann als Fehler – so meldete der erste Lauf eine gelungene Anmeldung als gescheitert)
  zeilen=$("${j[@]}" -o cat | grep -E 'session opened for user mike|session closed for user mike|Authentication for user|authentication failure|Starting.*wayland-session|Session started' | sort -u | head -n 14 || true)
  sed 's/^/    /' <<< "$zeilen"
  grep -qE 'plasmalogin[a-z-]*.*session opened for user mike' <<< "$zeilen" || angemeldet=0
  # wie oft über den Anmeldebildschirm angemeldet und wie oft abgemeldet wurde (erwartet: zweimal an, einmal ab)
  an=$("${j[@]}" -o cat | grep -cE 'pam_unix\(plasmalogin(-autologin)?:session\): session opened for user mike' || true)
  ab=$("${j[@]}" -o cat | grep -cE 'pam_unix\(plasmalogin(-autologin)?:session\): session closed for user mike' || true)
  note "Anmeldungen über den Anmeldebildschirm: $an, Abmeldungen: $ab"
  echo "--- Anmeldedienst nach der ersten Anmeldung (Abmelden, neuer Anmeldebildschirm)"
  "${j[@]}" -u plasmalogin.service -o cat | awk '/Session started/ {f=1} f' | grep -vE '^\s*$' | head -n 45 | cut -c1-200 | sed 's/^/    /' || true
  (( an >= 2 )) || zweimal=0
fi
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
mount -o ro "${loop}p$ESP_N" /mnt/boot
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
  "${j[@]}" -o cat | grep -iE 'cryptsetup|Set up encrypted|mikos\.device' | head -n 3 | sed 's/^/    /' || true
  grep -qE '^ *////linux$' /mnt/boot/limine.conf && sn=$(grep -cE 'rd\.luks\.name=' /mnt/boot/limine.conf || true) && note "Einträge mit rd.luks.name (Kernel und Snapshots): $sn"
fi
echo "--- Systemkennung"; grep -E '^(NAME|ID|ID_LIKE)=' /mnt/etc/os-release | sed 's/^/    /'
if (( MIT_ZWEITER )) && [[ $ZWEITE_ART == einbinden ]]; then
  loop2=$(losetup -fP --show "$IMG2"); sleep 1; knoten "${loop2}p1"
  install -d /tmp/archiv; mount -o ro "${loop2}p1" /tmp/archiv
  [[ $(cat /tmp/archiv/bleibt.txt 2> /dev/null) == "MikOS-Probe: vorhandene Daten" ]] || die "Die vorhandenen Daten der zweiten Platte sind nicht mehr da."
  umount /tmp/archiv; losetup -d "$loop2"; loop2=""
  note "eingebunden: Die Datei auf der zweiten Platte ist unverändert da."
fi
if [[ $VARIANTE == neben-windows ]]; then
  grep -A3 '^/Windows' /mnt/boot/limine.conf | sed 's/^/    /'
  grep -qi "guid($win_uuid)" /mnt/boot/limine.conf || die "Windows fehlt im Bootmenü (guid($win_uuid))."
  note "Bootmenü: Windows über die Kennung seiner EFI-Partition"
fi
umount -R /mnt
(( CRYPT )) && { cryptsetup close mikos-probe || true; }
losetup -d "$loop"
(( dienst )) || die "Der Anmeldebildschirm (Plasma Login Manager) ist beim ersten Start nicht angelaufen$( (( CRYPT )) && echo ' – kam das Kennwort an? (Bilder 1b und 1c)')."
(( ${zweimal:-1} )) || die "Nach dem Abmelden ist die zweite Anmeldung nicht gelungen – kam der Anmeldebildschirm wieder? (Bilder 2g bis 2i)"
(( angemeldet )) || die "Die Anmeldung über die Tastatur ist nicht gelungen – nimmt der Anmeldebildschirm Eingaben an? (Bilder 2b bis 2d)"
(( menu )) || die "Das Bootmenü ist unvollständig (Kernel oder Snapshots fehlen)."

# =============================================================================================
# Ruhezustand (MIKOS_RUHEZUSTAND=1): einrichten, einschlafen, aufwachen, wieder entfernen
# =============================================================================================
if (( RUHE )); then
  ruhe_auf() {  # <ro|rw>
    loop=$(losetup -fP --show "$IMG")
    partitionen "$loop" || die "Die Partitionen des Abbilds lassen sich nicht ansprechen."
    rootdev="${loop}p$ROOT_N"
    if (( CRYPT )); then
      printf '%s' "$CRYPT_PASS" | cryptsetup open --key-file - "${loop}p$ROOT_N" mikos-probe || die "Die Platte lässt sich mit dem Kennwort nicht öffnen."
      rootdev=/dev/mapper/mikos-probe
    fi
    mount -o "$1,subvol=@" "$rootdev" /mnt
    mount -o "$1,subvol=@log" "$rootdev" /mnt/var/log
  }
  ruhe_zu() {
    sync; umount -R /mnt
    if (( CRYPT )); then for _ in 1 2 3 4 5 6 7 8 9 10; do cryptsetup close mikos-probe 2> /dev/null && break; sleep 2; done; fi
    losetup -d "$loop"
  }
  # Der Wachhund der virtuellen Hauptplatine (iTCO, q35) ist für diese Phasen abgeklemmt (ICH9-LPC.noreboot=true, wie
  # auf vielen echten Rechnern, wo die Firmware ihn sperrt): Er läuft in jeder neu gestarteten QEMU-Maschine an, das
  # aufgeweckte System weiß davon nichts, und 13 Sekunden nach dem Aufwachen setzte er die Maschine zurück (Lauf
  # 50360052983: QEMU meldete WATCHDOG/reset, das System war bis dahin in derselben Sitzung wach). Das ist eine
  # Eigenheit von QEMU, kein Fehler der Einrichtung; MikOS Cockpit nennt sie in solchen Maschinen auf der Seite.
  ruhe_qemu() {  # <Kennzeichen>: startet das Abbild; bei verschlüsselter Platte tippt die Probe das Kennwort
    rm -f "$WORK/monitor.sock"
    qemu-system-x86_64 -machine "$maschine" "${kvm[@]}" -m 4096 -smp 2 \
      -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd \
      -drive if=pflash,format=raw,file="$WORK/vars.fd" \
      -drive file="$IMG",format=raw,if=virtio "${zweite[@]}" \
      -nic user,model=virtio-net-pci -vga std -display none -no-reboot -global ICH9-LPC.noreboot=true \
      -d cpu_reset,guest_errors -D "$WORK/qemu-$1.log" -qmp unix:"$WORK/qmp.sock",server,nowait \
      -serial file:"$WORK/serial-$1.log" -monitor unix:"$WORK/monitor.sock",server,nowait 2> "$WORK/qemu-$1.err" &
    qemu=$!
    # Ereignisse von QEMU mitschreiben (warum es endet: guest-shutdown, guest-reset, Wachhund …) – nur zur Auskunft
    ( for _ in 1 2 3 4 5 6 7 8 9 10; do [[ -S $WORK/qmp.sock ]] && break; sleep 0.5; done
      echo '{"execute":"qmp_capabilities"}' | socat -,ignoreeof "UNIX-CONNECT:$WORK/qmp.sock" > "$WORK/qmp-$1.log" 2>&1 || true ) &
    if (( CRYPT )); then
      sleep 5; sleep "$wait_prompt"
      kill -0 "$qemu" 2> /dev/null || die "QEMU läuft nicht mehr ($1)."
      mon "screendump $WORK/$1-kennwort.ppm"; sleep 1
      for k in "${CRYPT_KEYS[@]}"; do mon "sendkey $k"; sleep 0.3; done
    fi
  }
  step "Ruhezustand: einrichten und einschlafen"
  ruhe_auf rw
  starts_vorher=$(journalctl --directory=/mnt/var/log/journal --list-boots --no-pager -q 2> /dev/null | wc -l)
  echo bereit > /mnt/var/lib/mikos-probe-ruhezustand
  ruhe_zu
  ruhe_qemu ruhe-a
  if [[ -c /dev/kvm ]]; then ruhe_grenze=420; ruhe_wach=150; else ruhe_grenze=1800; ruhe_wach=900; fi
  aus=0
  for (( i = 0; i < ruhe_grenze; i += 5 )); do sleep 5; kill -0 "$qemu" 2> /dev/null || { aus=1; break; }; done
  if (( ! aus )); then
    mon "screendump $WORK/ruhe-a-wach.ppm"; sleep 2; shot ruhe-a-nicht-eingeschlafen "$WORK/ruhe-a-wach.ppm"
    mon "system_powerdown"; for _ in $(seq 1 60); do kill -0 "$qemu" 2> /dev/null || break; sleep 2; done
    kill "$qemu" 2> /dev/null || true; wait "$qemu" 2> /dev/null || true
    ruhe_auf ro
    journalctl --directory=/mnt/var/log/journal -b 0 --no-pager -q -o cat | grep 'MIKOS-PROBE-RUHE' | sed 's/^/    /' || true
    ruhe_zu
    die "Das System ist nicht in den Ruhezustand gegangen (QEMU lief nach $ruhe_grenze Sekunden noch)."
  fi
  wait "$qemu" 2> /dev/null || true
  note "eingeschlafen: QEMU hat sich nach $i Sekunden selbst beendet"
  [[ -f $WORK/ruhe-a-kennwort.ppm ]] && shot ruhe-a-kennwort "$WORK/ruhe-a-kennwort.ppm"

  ruhe_auskunft() {  # <Kennzeichen>: wie QEMU endete und was die serielle Konsole zuletzt zeigte
    echo "--- QEMU-Ereignisse ($1)"
    grep -oE '"event": *"[A-Z_]+"(, *"data": *\{[^}]*\})?|"data": *\{[^}]*\}, *"event": *"[A-Z_]+"' "$WORK/qmp-$1.log" 2> /dev/null | tail -n 12 | sed 's/^/    /' || true
    [[ -s $WORK/qemu-$1.err ]] && { echo "--- QEMU-Meldungen ($1)"; tail -n 8 "$WORK/qemu-$1.err" | cut -c1-200 | sed 's/^/    /'; }
    echo "--- Rücksetzen der Prozessoren ($1): $(grep -c '^CPU Reset' "$WORK/qemu-$1.log" 2> /dev/null || true) Einträge"
    echo "--- serielle Konsole ($1), Ende"
    tr -d '\000-\010\013-\037' < "$WORK/serial-$1.log" 2> /dev/null | sed -E 's/\[[0-9;?]*[A-Za-z]//g' | grep -v '^[[:space:]]*$' | tail -n 25 | cut -c1-200 | sed 's/^/    /' || true
  }
  ruhe_wachphase() {  # <Kennzeichen>: lässt das System $ruhe_wach Sekunden laufen; meldet, wenn QEMU vorher endet
    local i
    vorzeitig=0
    for (( i = 0; i < ruhe_wach; i += 5 )); do sleep 5; kill -0 "$qemu" 2> /dev/null || { vorzeitig=1; break; }; done
    if (( vorzeitig )); then
      wait "$qemu" 2> /dev/null || true
      note "QEMU hat sich in dieser Phase nach $i Sekunden beendet – der Gast hat neu gestartet oder ausgeschaltet"
    else
      mon "screendump $WORK/$1.ppm"; sleep 2
      mon "system_powerdown"
      for _ in $(seq 1 60); do kill -0 "$qemu" 2> /dev/null || break; sleep 2; done
      kill "$qemu" 2> /dev/null || true; wait "$qemu" 2> /dev/null || true
    fi
    [[ -f $WORK/$1-kennwort.ppm ]] && shot "$1-kennwort" "$WORK/$1-kennwort.ppm"
    [[ -f $WORK/$1.ppm ]] && shot "$1-am-ende" "$WORK/$1.ppm"
    ruhe_auskunft "$1"
  }
  ruhe_auskunft ruhe-a

  step "Ruhezustand: wieder einschalten – wacht das System auf?"
  # (das Abbild bleibt bis nach diesem Start unberührt; startet der Gast neu, endet QEMU: -no-reboot)
  ruhe_qemu ruhe-b
  ruhe_wachphase ruhe-b
  if (( vorzeitig )); then
    # Nicht aufgewacht geblieben. Zur Klärung: frischer Start, aus dem der Probe-Dienst es ein zweites Mal versucht.
    step "Ruhezustand, zweiter Versuch: frischer Start und noch einmal einschlafen"
    ruhe_qemu ruhe-c
    aus=0
    for (( i = 0; i < ruhe_grenze; i += 5 )); do sleep 5; kill -0 "$qemu" 2> /dev/null || { aus=1; break; }; done
    if (( aus )); then
      wait "$qemu" 2> /dev/null || true
      note "zweiter Versuch: QEMU hat sich nach $i Sekunden beendet"
      ruhe_auskunft ruhe-c
      step "Ruhezustand, zweiter Versuch: wieder einschalten"
      ruhe_qemu ruhe-d
      ruhe_wachphase ruhe-d
    else
      note "zweiter Versuch: nicht eingeschlafen"
      mon "system_powerdown"; for _ in $(seq 1 60); do kill -0 "$qemu" 2> /dev/null || break; sleep 2; done
      kill "$qemu" 2> /dev/null || true; wait "$qemu" 2> /dev/null || true
      ruhe_auskunft ruhe-c
    fi
  fi

  if (( ! vorzeitig )); then
    # Der Probe-Dienst hat nach dem Aufwachen einen verwaisten Eintrag hinterlassen (in /etc/fstab steht die Auslagerung,
    # Subvolume und Datei fehlen – wie nach dem Zurückgehen auf einen älteren Snapshot). Startet das System damit?
    step "Ruhezustand: Start mit verwaistem Eintrag in /etc/fstab"
    ruhe_qemu ruhe-e
    ruhe_wachphase ruhe-e
    (( ! vorzeitig )) || note "Hinweis: In diesem Start hat sich QEMU von selbst beendet."
  fi

  step "Ruhezustand: Auswertung"
  ruhe_auf ro
  starts_nachher=$(journalctl --directory=/mnt/var/log/journal --list-boots --no-pager -q 2> /dev/null | wc -l)
  meld=$(journalctl --directory=/mnt/var/log/journal --no-pager -q -o cat | grep 'MIKOS-PROBE-RUHE' || true)
  sed 's/^/    /' <<< "$meld"
  echo "--- Starts"
  journalctl --directory=/mnt/var/log/journal --list-boots --no-pager -q 2> /dev/null | tail -n 6 | sed 's/^/    /' || true
  echo "--- Lebenszeichen nach dem Aufwachen"
  if [[ -s /mnt/var/log/mikos-probe-ruhe-puls.txt ]]; then
    grep -c '^puls erster' /mnt/var/log/mikos-probe-ruhe-puls.txt | sed 's/^/    erster Versuch, Sekunden: /' || true
    grep -c '^puls zweiter' /mnt/var/log/mikos-probe-ruhe-puls.txt | sed 's/^/    zweiter Versuch, Sekunden: /' || true
    for v in erster zweiter; do awk -v v="$v" '$1 == "puls" { an = ($2 == v) } an' /mnt/var/log/mikos-probe-ruhe-puls.txt | tail -n 14 | cut -c1-220 | sed 's/^/    /'; done
  else
    echo "    keine – der Dienst hat nach dem Einschlafen nichts mehr geschrieben"
  fi
  echo "--- Kernel: Ruhezustand"
  journalctl --directory=/mnt/var/log/journal --no-pager -q -k -o short-monotonic | grep -E 'PM: hibernation: (hibernation entry|hibernation exit|Allocated)|PM: Image|BTRFS (error|critical)' | tail -n 12 | sed 's/^/    /' || true
  fstab_danach=$(grep -c 'MikOS Cockpit: Ruhezustand' /mnt/etc/fstab || true)
  ruhe_zu
  zeile() { grep -m1 "MIKOS-PROBE-RUHE $1 " <<< "$meld" || true; }
  [[ $(zeile vorher) == *"swap=/dev/zram0:100 fstab=0 datei=weg ordner=weg subvol=0 kann=na"* ]] || die "Vor dem Einrichten sah das System anders aus als erwartet (nur zram, kein Ruhezustand)."
  [[ $(zeile an) == *"an rc=0 "* ]] || die "„ruhezustand an“ ist gescheitert."
  an=$(zeile nach-an)
  # (die Auslagerungsdatei muss hinter zram stehen: Rang unter 100 – gleich nach dem Einrichten -1, ab dem nächsten Start 1)
  rang=$(sed -nE 's|.*/swap/swapfile:(-?[0-9]+).*|\1|p' <<< "$an")
  [[ $an == *"fstab=2 datei=da ordner=da subvol=1 kann=yes"* && -n $rang && $an == *"/dev/zram0:100"* ]] && (( rang < 100 )) || die "Nach dem Einrichten stimmt der Stand nicht: $an"
  gr=$(sed -nE 's/.* groesse=([0-9]+) .*/\1/p' <<< "$an"); sp=$(sed -nE 's/.* speicher=([0-9]+).*/\1/p' <<< "$an")
  [[ -n $gr && -n $sp ]] && (( gr >= sp )) || die "Die Auslagerungsdatei ist kleiner als der Arbeitsspeicher ($gr < $sp)."
  ! grep -q 'MIKOS-PROBE-RUHE FEHLER' <<< "$meld" || die "Ein zweites Einrichten oder Entfernen wurde angenommen."
  if grep -q 'MIKOS-PROBE-RUHE NEUSTART' <<< "$meld"; then
    zweit=$(zeile "zweiter-versuch aufgewacht")
    die "Das System ist nach dem Einschlafen nicht wach geblieben, sondern neu gestartet. Zweiter Versuch aus einem frischen Start: ${zweit:-nicht aufgewacht}"
  fi
  boot_davor=$(sed -nE 's/.* boot=([0-9a-f-]+).*/\1/p' <<< "$(zeile schlafe)")
  wach=$(zeile aufgewacht)
  [[ -n $boot_davor && $wach == *"rc=0 marke=vorher boot=$boot_davor"* ]] || die "Das System ist nicht aus dem Ruhezustand aufgewacht (erwartet: dieselbe Sitzung, Marke im Arbeitsspeicher noch da): ${wach:-keine Meldung}"
  # zwei Starts: der, aus dem das System einschlief und in dem es wieder aufwachte, und der mit dem verwaisten Eintrag
  (( starts_nachher == starts_vorher + 2 )) || die "Zwischen Einschlafen und Aufwachen liegt ein weiterer Start ($starts_vorher Starts vorher, $starts_nachher nachher; erwartet zwei mehr) – das System ist nicht einfach aufgewacht."
  [[ $(zeile aus) == *"aus rc=0 "* ]] || die "„ruhezustand aus“ ist gescheitert."
  [[ $(zeile nach-aus) == *"swap=/dev/zram0:100 fstab=0 datei=weg ordner=weg subvol=0 kann=na"* ]] || die "Nach dem Entfernen ist nicht alles wie vorher: $(zeile nach-aus)"
  # Reste nach dem Zurückgehen auf einen Snapshot
  rest=$(zeile rest-an)
  [[ $rest == *"rc=0 uebrig=1 "* && $rest == *"fstab=2 datei=da ordner=da subvol=1 kann=yes"* && $rest == *"fstab-nofail=2"* ]] || die "Ein übrig gebliebenes @swap wurde beim Einrichten nicht übernommen: ${rest:-keine Meldung}"
  gr2=$(sed -nE 's/.* groesse=([0-9]+) .*/\1/p' <<< "$rest")
  [[ -n $gr2 ]] && (( gr2 >= sp )) || die "Die übrig gebliebene Auslagerungsdatei (1 GiB) wurde nicht neu angelegt: $gr2 Bytes."
  [[ $(zeile verwaist-vorbereitet) == *"fstab=2 datei=weg ordner=da subvol=0"* ]] || die "Der verwaiste Eintrag ließ sich nicht herstellen: $(zeile verwaist-vorbereitet)"
  [[ -n $(zeile verwaist-gestartet) ]] || die "Mit einem verwaisten Eintrag in /etc/fstab ist das System nicht bis zum Desktop gestartet."
  note "Start mit verwaistem Eintrag: $(sed -E 's/.*(zustand=[^ ]+ gescheitert=[^ ]*).*/\1/' <<< "$(zeile verwaist-gestartet)")"
  [[ $(zeile verwaist-aus) == *"rc=0 "* ]] || die "„ruhezustand aus“ räumt den verwaisten Eintrag nicht auf: $(zeile verwaist-aus)"
  [[ $(zeile verwaist-danach) == *"swap=/dev/zram0:100 fstab=0 datei=weg ordner=weg subvol=0 kann=na"* ]] || die "Nach dem Aufräumen des verwaisten Eintrags ist nicht alles wie vorher: $(zeile verwaist-danach)"
  (( fstab_danach == 0 )) || die "In /etc/fstab stehen nach dem Entfernen noch Zeilen des Ruhezustands."
  note "Ruhezustand: eingerichtet (Auslagerungsdatei $((gr / 1048576)) MiB in @swap), eingeschlafen, in derselben Sitzung aufgewacht, wieder entfernt; Reste übernommen; Start mit verwaistem Eintrag gelingt, Entfernen räumt auf"
  step "Ruhezustand: Dateisystem prüfen (btrfs check)"
  loop=$(losetup -fP --show "$IMG")
  partitionen "$loop" || die "Die Partitionen des Abbilds lassen sich nicht ansprechen."
  rootdev="${loop}p$ROOT_N"
  if (( CRYPT )); then
    printf '%s' "$CRYPT_PASS" | cryptsetup open --readonly --key-file - "${loop}p$ROOT_N" mikos-probe || die "Die Platte lässt sich mit dem Kennwort nicht öffnen."
    rootdev=/dev/mapper/mikos-probe
  fi
  if ! btrfs check --readonly "$rootdev" > "$WORK/btrfs-check.txt" 2>&1; then
    tail -n 20 "$WORK/btrfs-check.txt" | sed 's/^/    /'
    (( CRYPT )) && { cryptsetup close mikos-probe || true; }
    losetup -d "$loop"
    die "btrfs check meldet Fehler im Dateisystem."
  fi
  note "$(tail -n 1 "$WORK/btrfs-check.txt")"
  (( CRYPT )) && { cryptsetup close mikos-probe || true; }
  losetup -d "$loop"
  step "Ruhezustand bestanden"
fi

# =============================================================================================
# Snapshot-Probe (MIKOS_SNAPSHOT=1): wirklich aus Snapshot A starten, dann wieder gewöhnlich
# =============================================================================================
if (( SNAP )); then
  auf() {  # Abbild einhängen: /mnt (Wurzel @, nur lesend), /mnt/var/log (@log), /mnt/boot (EFI, beschreibbar)
    loop=$(losetup -fP --show "$IMG")
    partitionen "$loop" || die "Die Partitionen des Abbilds lassen sich nicht ansprechen."
    rootdev="${loop}p$ROOT_N"
    if (( CRYPT )); then
      printf '%s' "$CRYPT_PASS" | cryptsetup open --key-file - "${loop}p$ROOT_N" mikos-probe || die "Die Platte lässt sich mit dem Kennwort nicht öffnen."
      rootdev=/dev/mapper/mikos-probe
    fi
    mount -o ro,subvol=@ "$rootdev" /mnt
    mount -o ro,subvol=@log "$rootdev" /mnt/var/log
    mount "${loop}p$ESP_N" /mnt/boot
  }
  zu() {
    sync; umount -R /mnt
    if (( CRYPT )); then for _ in 1 2 3 4 5 6 7 8 9 10; do cryptsetup close mikos-probe 2> /dev/null && break; sleep 2; done; fi
    losetup -d "$loop"
  }
  # Startet das Abbild. <Kennzeichen> <Tasten fürs Bootmenü, leer = nichts drücken>. Setzt gestartet=1,
  # wenn das System bis zur Anmeldung kam (unverschlüsselt: an der seriellen Konsole; verschlüsselt: QEMU
  # läuft nach der Wartezeit noch – ob wirklich gestartet wurde, sagt danach das Journal).
  starte() {
    local kz=$1 tasten=$2 k i warte_menue=25
    [[ -c /dev/kvm ]] || warte_menue=150
    gestartet=0
    rm -f "$WORK/monitor.sock"
    qemu-system-x86_64 -machine "$maschine" "${kvm[@]}" -m 4096 -smp 2 \
      -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd \
      -drive if=pflash,format=raw,file="$WORK/vars.fd" \
      -drive file="$IMG",format=raw,if=virtio "${zweite[@]}" \
      -nic user,model=virtio-net-pci -vga std -display none \
      -serial file:"$WORK/serial-$kz.log" -monitor unix:"$WORK/monitor.sock",server,nowait &
    qemu=$!
    if [[ -n $tasten ]]; then
      sleep "$warte_menue"
      kill -0 "$qemu" 2> /dev/null || die "QEMU läuft nicht mehr ($kz)."
      mon "screendump $WORK/$kz-menue.ppm"; sleep 1
      i=0
      for k in $tasten; do
        if [[ $k == ret ]]; then i=$((i + 1)); mon "screendump $WORK/$kz-vor-eingabe-$i.ppm"; sleep 1; fi
        mon "sendkey $k"; sleep 1.5
      done
      note "$kz: im Bootmenü gedrückt: $tasten"
    fi
    if (( CRYPT )); then
      [[ -n $tasten ]] || sleep 5
      sleep "$wait_prompt"
      kill -0 "$qemu" 2> /dev/null || die "QEMU läuft nicht mehr ($kz)."
      mon "screendump $WORK/$kz-kennwort.ppm"; sleep 1
      for k in "${CRYPT_KEYS[@]}"; do mon "sendkey $k"; sleep 0.3; done
      sleep 20; sleep "$wait_boot"
      kill -0 "$qemu" 2> /dev/null && gestartet=1
    else
      for (( i = 0; i < limit; i += 5 )); do
        sleep 5
        if grep -q 'login:' "$WORK/serial-$kz.log" 2> /dev/null; then gestartet=1; break; fi
        kill -0 "$qemu" 2> /dev/null || break
      done
      (( gestartet )) && sleep 30   # Dienste starten lassen (Meldedienst, Anmeldebildschirm)
    fi
    mon "screendump $WORK/$kz-ende.ppm"; sleep 2
    mon "system_powerdown"
    for _ in $(seq 1 60); do kill -0 "$qemu" 2> /dev/null || break; sleep 2; done
    kill "$qemu" 2> /dev/null || true
    wait "$qemu" 2> /dev/null || true
    for k in "$WORK/$kz"-*.ppm; do [[ -f $k ]] && shot "$(basename "$k" .ppm)" "$k"; done
    return 0
  }
  # Was der letzte Start ins Journal schrieb: Kernel-Zeile und Meldung des Probe-Dienstes
  letzter_start() {
    j=(journalctl --directory=/mnt/var/log/journal -b 0 --no-pager -q)
    zeile=$("${j[@]}" -k -o cat | grep -E 'Command line:' | head -n 1 || true)
    stand=$("${j[@]}" -o cat | grep 'MIKOS-PROBE-STAND' | tail -n 1 || true)
    fehl=$("${j[@]}" -o cat | grep -E 'Failed to start' | sed -E 's/^.*Failed to start //' | sort -u || true)
    note "Kernel-Zeile: ${zeile:0:260}"
    note "Meldung:      $stand"
  }

  step "Snapshot-Probe: erster Start (gewöhnlich) – Stand und Bootmenü"
  auf
  letzter_start
  [[ $stand == *"marke=ja"* && $stand == *"heim=ja"* ]] || die "Der gewöhnliche Start meldet nicht den Stand mit der Änderung."
  [[ $zeile != *".snapshots/"* ]] || die "Der gewöhnliche Start lief aus einem Snapshot."
  fehl_normal=$fehl
  kernel_normal=$(sed -nE 's/.* kernel=([^ ]+).*/\1/p' <<< "$stand")
  grep -qE "^ *///$snap_a( |\$)" /mnt/boot/limine.conf || { grep -E '^ */' /mnt/boot/limine.conf | sed 's/^/    /'; die "Snapshot A ($snap_a) steht nicht im Bootmenü."; }
  # Die Tasten bis zum Eintrag „linux“ von Snapshot A: aus dem Aufbau des Menüs berechnet (welche Einträge
  # sichtbar sind, wo die Auswahl steht, was aufzuklappen ist).
  tasten=$(python3 - /mnt/boot/limine.conf "$snap_a" <<'PY'
import re, sys
conf, snap = open(sys.argv[1], encoding="utf-8", errors="replace").read(), sys.argv[2]
eintraege, vorgabe = [], 1
for zeile in conf.splitlines():
    m = re.match(r"^\s*(/+)(\+?)(.*)$", zeile)
    if m:
        eintraege.append({"tiefe": len(m.group(1)), "offen": m.group(2) == "+", "name": m.group(3).strip()})
    m = re.match(r"^\s*default_entry:\s*(\d+)", zeile)
    if m:
        vorgabe = int(m.group(1))
def kinder(i):
    out, t = [], eintraege[i]["tiefe"]
    for k in range(i + 1, len(eintraege)):
        if eintraege[k]["tiefe"] <= t:
            break
        if eintraege[k]["tiefe"] == t + 1:
            out.append(k)
    return out
def sichtbar():
    out = []
    def lauf(i):
        out.append(i)
        if eintraege[i]["offen"]:
            for k in kinder(i):
                lauf(k)
    for i, e in enumerate(eintraege):
        if e["tiefe"] == 1:
            lauf(i)
    return out
def finde(pruefe, unter=None):
    kandidaten = kinder(unter) if unter is not None else range(len(eintraege))
    for i in kandidaten:
        if pruefe(eintraege[i]):
            return i
    sys.exit("nicht gefunden")
snapshots = finde(lambda e: e["name"] == "Snapshots")
ziel_snap = finde(lambda e: re.match(rf"^{snap}(\D|$)", e["name"]), snapshots)
ks = kinder(ziel_snap)
blatt = next((k for k in ks if eintraege[k]["name"] == "linux"), ks[0])
# Weg von oben: Eltern des Ordners „Snapshots“ müssen offen sein (sonst erst aufklappen)
weg = []
i = snapshots
while eintraege[i]["tiefe"] > 1:
    for k in range(i - 1, -1, -1):
        if eintraege[k]["tiefe"] == eintraege[i]["tiefe"] - 1:
            i = k
            break
    weg.insert(0, i)
weg += [snapshots, ziel_snap]
pos = sichtbar()[min(vorgabe, len(sichtbar())) - 1]
tasten = []
def gehe(zu):
    global pos
    s = sichtbar()
    d = s.index(zu) - s.index(pos)
    tasten.extend(["down"] * d if d > 0 else ["up"] * -d)
    pos = zu
for ordner in weg:
    if not eintraege[ordner]["offen"]:
        gehe(ordner)
        tasten.append("ret")
        eintraege[ordner]["offen"] = True
gehe(blatt)
tasten.append("ret")
print(" ".join(tasten))
PY
  ) || die "Der Weg zum Eintrag von Snapshot A ließ sich aus limine.conf nicht berechnen."
  note "Tasten zum Eintrag „linux“ von Snapshot $snap_a: $tasten"
  # Für diesen einen Start wartet das Menü, bis eine Taste kommt (sonst startet es nach wenigen Sekunden die
  # Vorgabe, und die Probe müsste die Tasten auf die Sekunde treffen). Die Zeile wird danach zurückgestellt.
  zeit_vorher=$(grep -m1 -E '^timeout:' /mnt/boot/limine.conf || true)
  if [[ -n $zeit_vorher ]]; then sed -i -E '0,/^timeout:.*/s//timeout: no/' /mnt/boot/limine.conf; else sed -i '1i timeout: no' /mnt/boot/limine.conf; fi
  zu

  step "Snapshot-Probe: Start aus Snapshot A ($snap_a), im Bootmenü gewählt"
  starte snap "$tasten"
  (( gestartet )) || { tail -n 40 "$WORK/serial-snap.log" 2> /dev/null || true; die "Aus Snapshot A kam das System nicht bis zur Anmeldung."; }
  auf
  if [[ -n $zeit_vorher ]]; then sed -i -E "0,/^timeout:.*/s//$zeit_vorher/" /mnt/boot/limine.conf; else sed -i '1{/^timeout: no$/d}' /mnt/boot/limine.conf; fi
  letzter_start
  [[ $zeile == *".snapshots/$snap_a/snapshot"* ]] || die "Gestartet wurde nicht aus Snapshot A (Kernel-Zeile ohne .snapshots/$snap_a/snapshot) – kamen die Tasten an? (Bilder snap-…)"
  [[ $stand == *"marke=nein"* ]] || die "Aus Snapshot A gestartet, aber die spätere Änderung ist da – es läuft nicht der ältere Stand."
  [[ $stand == *"heim=ja"* ]] || die "Die Datei im Benutzerordner fehlt beim Start aus Snapshot A – der Benutzerordner (@home) darf von Snapshots nicht zurückgesetzt werden."
  [[ $stand == *"module=da"* ]] || die "Im Snapshot fehlen die Module zum gestarteten Kernel – Kernel und Snapshot passen nicht zusammen."
  { "${j[@]}" -u plasmalogin.service -o cat | head -n 40 || true; } | grep -E 'Starting|Started|Display server|Greeter' > /dev/null || die "Aus Snapshot A gestartet, aber der Anmeldebildschirm ist nicht angelaufen."
  # Ein Snapshot ist nur lesbar. Brauchbar ist das System daraus erst mit der beschreibbaren Schicht im
  # Arbeitsspeicher (Hook sd-btrfs-overlayfs, den mikos-apply einträgt): Ohne sie scheitern Dienste, die
  # schreiben müssen – am 16.12.2026 gemessen: Anmeldeverwaltung, Benutzer anlegen, Zeitabgleich.
  [[ -z $fehl ]] || sed 's/^/    gescheitert: /' <<< "$fehl"
  [[ $stand == *"schreibbar=ja"* ]] || die "Aus Snapshot A gestartet, aber das System ist nicht beschreibbar – die Schicht im Arbeitsspeicher fehlt (Hook sd-btrfs-overlayfs in der Initramfs?)."
  # Erwartet und harmlos ist dabei genau eine Meldung: „Remount Root and Kernel File Systems“ – der Dienst will
  # die Wurzel mit den Optionen aus der fstab (Btrfs, subvol=/@) neu einhängen, die Wurzel ist jetzt aber die
  # Schicht im Arbeitsspeicher. Sie bleibt beschreibbar eingehängt (oben geprüft). Alles andere ist ein Fehler.
  mehr=$(comm -23 <(printf '%s\n' "$fehl" | grep . || true) <(printf '%s\n' "$fehl_normal" | grep . || true) \
           | grep -vxF 'Remount Root and Kernel File Systems.' || true)
  [[ -z $mehr ]] || die "Beim Start aus Snapshot A scheitern Dienste, die beim gewöhnlichen Start laufen: $(tr '\n' ';' <<< "$mehr")"
  # der Snapshot selbst bleibt unverändert: Was beim Start geschrieben wird, landet nicht in ihm
  [[ ! -e /mnt/.snapshots/$snap_a/snapshot/etc/mikos-probe-marke && ! -e /mnt/.snapshots/$snap_a/snapshot/etc/mikos-probe-schreibtest ]] \
    || die "Snapshot A wurde beim Start verändert."
  note "Aus Snapshot $snap_a gestartet: älterer Stand (ohne die Änderung), beschreibbar über die Schicht im Arbeitsspeicher, kein Dienst mehr gescheitert als sonst (bis auf das erwartete Neu-Einhängen der Wurzel), Snapshot unverändert, Benutzerordner unberührt, Module zum Kernel da, SDDM läuft"
  zu

  step "Snapshot-Probe: danach wieder gewöhnlich starten"
  starte normal ""
  (( gestartet )) || { tail -n 40 "$WORK/serial-normal.log" 2> /dev/null || true; die "Nach dem Start aus dem Snapshot kam das gewöhnliche System nicht mehr bis zur Anmeldung."; }
  auf
  letzter_start
  [[ $zeile != *".snapshots/"* ]] || die "Der gewöhnliche Start lief aus einem Snapshot."
  [[ $stand == *"marke=ja"* && $stand == *"heim=ja"* ]] || die "Nach dem Start aus dem Snapshot fehlt im gewöhnlichen System die Änderung – es wurde zurückgesetzt."
  [[ $(sed -nE 's/.* kernel=([^ ]+).*/\1/p' <<< "$stand") == "$kernel_normal" ]] || die "Der gewöhnliche Start läuft mit einem anderen Kernel als vorher."
  { "${j[@]}" -u plasmalogin.service -o cat | head -n 40 || true; } | grep -E 'Starting|Started|Display server|Greeter' > /dev/null || die "Nach dem Start aus dem Snapshot läuft der Anmeldebildschirm im gewöhnlichen System nicht an."
  for want in '^ *//linux$' '^ *//linux-lts$' '^ *//Snapshots$' "^ *///$snap_a( |\$)" "^ *///$snap_b( |\$)"; do
    grep -qE "$want" /mnt/boot/limine.conf || die "Im Bootmenü fehlt nach der Probe: $want"
  done
  [[ -z $zeit_vorher ]] || grep -qxF "$zeit_vorher" /mnt/boot/limine.conf || die "Die Wartezeit des Bootmenüs steht nicht wieder auf dem Wert von vorher."
  note "Gewöhnlicher Start: Stand mit der Änderung, derselbe Kernel ($kernel_normal), der Anmeldebildschirm läuft, Bootmenü vollständig"
  pruef=$rootdev
  zu
  if (( RETTUNG )); then
    # Startet das Abbild, wählt im Bootmenü die Rettung und bedient sie. <Kennzeichen> <Eingabe|Sekunden danach> …
    # Eine Eingabe „@kennwort“ tippt das Kennwort der Platte (nur verschlüsselt).
    rettung() {
      local kz=$1 e k n=0 i; shift
      rm -f "$WORK/monitor.sock"
      qemu-system-x86_64 -machine "$maschine" "${kvm[@]}" -m 4096 -smp 2 -no-reboot \
        -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd \
        -drive if=pflash,format=raw,file="$WORK/vars.fd" \
        -drive file="$IMG",format=raw,if=virtio -nic none -vga std -display none \
        -monitor unix:"$WORK/monitor.sock",server,nowait &
      qemu=$!
      if [[ -c /dev/kvm ]]; then sleep 25; else sleep 150; fi
      for k in $menue_tasten; do mon "sendkey $k"; sleep 1.5; done
      if [[ -c /dev/kvm ]]; then sleep 25; else sleep 150; fi
      for e; do
        n=$((n + 1)); mon "screendump $WORK/$kz-$n.ppm"; sleep 1
        kill -0 "$qemu" 2> /dev/null || die "QEMU läuft nicht mehr ($kz, Eingabe $n)."
        if [[ ${e%%|*} == @kennwort ]]; then
          (( CRYPT )) || { sleep "${e#*|}"; continue; }   # dieselbe Wartezeit: danach arbeitet die Rettung
          for k in "${CRYPT_KEYS[@]}"; do mon "sendkey $k"; sleep 0.3; done
        else
          tippe "${e%%|*}"; mon "sendkey ret"
        fi
        sleep "${e#*|}"
      done
      for i in $(seq 60); do kill -0 "$qemu" 2> /dev/null || break; sleep 1; done
      if kill -0 "$qemu" 2> /dev/null; then
        mon "screendump $WORK/$kz-ende.ppm"; sleep 1; kill "$qemu"; wait "$qemu" 2> /dev/null || true
        for k in "$WORK/$kz"-*.ppm; do shot "$(basename "$k" .ppm)" "$k"; done
        die "Die Rettung hat den Rechner nicht neu gestartet ($kz)."
      fi
      wait "$qemu" 2> /dev/null || true
      for k in "$WORK/$kz"-*.ppm; do shot "$(basename "$k" .ppm)" "$k"; done
    }
    # Der Weg zum Eintrag: von der Vorgabe nach unten; das Menü wartet für diese Starts
    menue_vorbereiten() {
      menue_tasten=$(python3 - /mnt/boot/limine.conf <<'PY'
import re, sys
e, vorgabe = [], 1
for z in open(sys.argv[1], encoding="utf-8", errors="replace"):
    m = re.match(r"^\s*(/+)(\+?)(.*)$", z)
    if m: e.append((len(m[1]), m[2] == "+", m[3].strip()))
    m = re.match(r"^\s*default_entry:\s*(\d+)", z)
    if m: vorgabe = int(m[1])
sichtbar, zu = [], None
for tiefe, offen, name in e:
    if zu is not None and tiefe > zu: continue
    zu = None if offen else tiefe
    sichtbar.append(name)
print(" ".join(["down"] * (sichtbar.index("MikOS Rettung") - (min(vorgabe, len(sichtbar)) - 1)) + ["ret"]))
PY
      ) || die "Der Weg zum Eintrag der Rettung ließ sich nicht berechnen."
      if grep -qE '^timeout:' /mnt/boot/limine.conf; then sed -i -E '0,/^timeout:.*/s//timeout: no/' /mnt/boot/limine.conf; else sed -i '1i timeout: no' /mnt/boot/limine.conf; fi
      note "Tasten bis zur Rettung: $menue_tasten"
    }
    menue_zurueck() { if [[ -n $zeit_vorher ]]; then sed -i -E "0,/^timeout:.*/s//$zeit_vorher/" /mnt/boot/limine.conf; else sed -i '1{/^timeout: no$/d}' /mnt/boot/limine.conf; fi; }
    if [[ -c /dev/kvm ]]; then bauen=300; else bauen=1500; fi
    haupt_start() {  # <Kennzeichen> <marke: ja|nein> <was davor geschah>
      starte "$1" ""
      (( gestartet )) || { tail -n 40 "$WORK/serial-$1.log" 2> /dev/null || true; die "$3 kam das System nicht bis zur Anmeldung."; }
      auf; letzter_start
      [[ $zeile != *".snapshots/"* && $stand == *"marke=$2"* && $stand == *"heim=ja"* && $stand == *"schreibbar=ja"* && $stand == *"module=da"* ]] || die "$3 läuft nicht der erwartete Stand."
      { "${j[@]}" -u plasmalogin.service -o cat | head -n 40 || true; } | grep -E 'Starting|Started|Greeter' > /dev/null || die "$3 läuft der Anmeldebildschirm nicht an."
      mehr=$(comm -23 <(printf '%s\n' "$fehl" | grep . || true) <(printf '%s\n' "$fehl_normal" | grep . || true))
      [[ -z $mehr ]] || die "$3 scheitern Dienste, die vorher liefen: $(tr '\n' ';' <<< "$mehr")"
    }

    step "Rettung: Snapshot A ($snap_a) zurückholen"
    auf; menue_vorbereiten
    # Stelle in der Liste (neueste zuerst)
    stelle=$(find /mnt/.snapshots -mindepth 1 -maxdepth 1 -printf '%f\n' | awk -v a="$snap_a" '$1 ~ /^[0-9]+$/ && $1 + 0 >= a' | wc -l)
    zu
    rettung zurueck "1|8" "@kennwort|15" "$stelle|5" "ja|$bauen" "|3" "5|1"
    auf; menue_zurueck
    alt=$(mktemp -d); mount -o ro,subvolid=5 "$rootdev" "$alt"
    note "Subvolumes: $(find "$alt" -mindepth 1 -maxdepth 1 -printf '%f ' | sort)"
    compgen -G "$alt/@vor-rettung-*/etc/mikos-probe-marke" > /dev/null || die "Der bisherige Stand ist nicht aufgehoben."
    umount "$alt"; rmdir "$alt"
    [[ ! -e /mnt/etc/mikos-probe-marke && -d /mnt/.snapshots/$snap_b/snapshot/etc ]] || die "Das System steht nicht auf Snapshot A, oder die Snapshots sind nicht mit umgezogen."
    ! grep -q 'subvolid' /mnt/etc/fstab || die "In /etc/fstab steht noch die Nummer des alten Subvolumes."
    grep -qE '^/\+?MikOS Rettung$' /mnt/boot/limine.conf && grep -qE 'kernel-id=linux([[:space:]]|$)' /mnt/boot/limine.conf || die "Das Bootmenü ist nach dem Zurückholen nicht vollständig."
    zu
    haupt_start rettung1 nein "Nach dem Zurückholen mit der Rettung"
    note "Zurückgeholt: Das System läuft auf dem Stand von Snapshot A, /home ist unberührt, der bisherige Stand aufgehoben"

    step "Rettung: zerstörten Start reparieren"
    menue_vorbereiten
    weg=$(find /mnt/boot -type f \( -iname 'vmlinuz*' -o -iname 'initramfs*' \) -not -path '*limine_history*' | wc -l)
    (( weg >= 4 )) || { find /mnt/boot -type f | head -n 40; die "Kernel und Initramfs liegen nicht dort, wo die Probe sie erwartet ($weg)."; }
    find /mnt/boot -type f \( -iname 'vmlinuz*' -o -iname 'initramfs*' \) -not -path '*limine_history*' -delete
    mount -o remount,rw /mnt; install -d /mnt/var/lib/pacman; : > /mnt/var/lib/pacman/db.lck; mount -o remount,ro /mnt || true
    note "$weg Startdateien gelöscht, dazu die Sperre eines abgebrochenen Updates angelegt"
    zu
    rettung reparieren "2|4" "ja|10" "@kennwort|$bauen" "|3" "5|1"
    auf; menue_zurueck
    [[ ! -e /mnt/var/lib/pacman/db.lck ]] || die "Die Sperre des abgebrochenen Updates ist noch da."
    zu
    haupt_start rettung2 nein "Nach dem Reparieren mit der Rettung"
    zu
    step "Rettung bestanden: zurückgeholt und repariert, beide Male startet das System gewöhnlich"
  fi
  # Dateisystem: nach drei Starts und dem Start aus einem Snapshot ohne Befund?
  step "Snapshot-Probe: Dateisystem prüfen (btrfs check)"
  loop=$(losetup -fP --show "$IMG")
  partitionen "$loop" || die "Die Partitionen des Abbilds lassen sich nicht ansprechen."
  pruef="${loop}p$ROOT_N"
  if (( CRYPT )); then
    printf '%s' "$CRYPT_PASS" | cryptsetup open --readonly --key-file - "${loop}p$ROOT_N" mikos-probe || die "Die Platte lässt sich mit dem Kennwort nicht öffnen."
    pruef=/dev/mapper/mikos-probe
  fi
  if btrfs check --readonly "$pruef" > "$WORK/btrfs-check.log" 2>&1; then
    note "btrfs check: ohne Befund ($(grep -m1 -E 'found [0-9]+ bytes used' "$WORK/btrfs-check.log" || echo 'kein Fehler'))"
  else
    tail -n 30 "$WORK/btrfs-check.log" | sed 's/^/    /'
    die "btrfs check meldet Fehler im Dateisystem."
  fi
  fsck.fat -n "${loop}p$ESP_N" > "$WORK/fsck-efi.log" 2>&1 && note "EFI-Partition: ohne Befund" || { tail -n 8 "$WORK/fsck-efi.log" | sed 's/^/    /'; note "Hinweis: fsck.fat meldet etwas auf der EFI-Partition (siehe oben)"; }
  (( CRYPT )) && { cryptsetup close mikos-probe || true; }
  losetup -d "$loop"
  step "Snapshot-Probe bestanden"
fi
step "Installation in Ordnung"
