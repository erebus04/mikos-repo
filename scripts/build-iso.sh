#!/usr/bin/env bash
# Baut das MikOS-ISO (auf Basis des offiziellen Arch-ISO) und veröffentlicht es im Release "iso"
# dieses Repos. Läuft im
# GitHub-Bau in einem Arch-Linux-Container mit erweiterten Rechten (mkarchiso braucht sie), als root.
# Der eigentliche Bau ist iso/build.sh aus dem Quell-Repo – dasselbe Skript wie beim Bau von Hand.
#
# Umgebung: GITHUB_REPOSITORY, GH_TOKEN (Schreibrecht auf Releases), GITHUB_SHA, GITHUB_WORKSPACE
set -euo pipefail

ROOT="$(cd "$(dirname "$(realpath "$0")")/.." && pwd)"
: "${GITHUB_REPOSITORY:?}" "${GH_TOKEN:?}" "${GITHUB_SHA:?}" "${GITHUB_WORKSPACE:?}"
# shellcheck disable=SC1091
. "$ROOT/iso.conf"
TAG="iso"
R=(-R "$GITHUB_REPOSITORY")
PART_SIZE=1900M        # GitHub nimmt je Datei eines Release höchstens 2 GiB an

step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'FEHLER: %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------------------------
step "Platz schaffen"
# Die Bau-Rechner von GitHub bringen viel vorinstallierte Software mit, die hier niemand braucht.
# Ihre Ordner sind unter /hostjunk eingehängt (siehe iso.yml); leeren gibt rund 25 GB frei.
df -h "$GITHUB_WORKSPACE" | sed 's/^/    /'
for d in /hostjunk/*/; do
  [[ -d "$d" ]] && find "$d" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true
done
df -h "$GITHUB_WORKSPACE" | sed 's/^/    /'

# ---------------------------------------------------------------------------------------------
step "Bauwerkzeuge"
pacman-key --init > /dev/null 2>&1 || true
pacman -Syu --noconfirm --needed archiso git github-cli sudo curl libarchive \
  qemu-system-x86 edk2-ovmf python-pillow socat > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
echo "    archiso $(pacman -Q archiso | cut -d' ' -f2)"

id builder >/dev/null 2>&1 || useradd -m builder
echo "builder ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/builder
chmod 440 /etc/sudoers.d/builder

# ---------------------------------------------------------------------------------------------
step "ISO bauen"
src="$GITHUB_WORKSPACE/MikOS"
install -d -o builder -g builder "$GITHUB_WORKSPACE"
# Erst den Commit festhalten, dann genau ihn bauen: Ein Commit, der während des Baus dazukommt, ändert dieses ISO
# nicht, und iso-state.txt nennt den Stand, aus dem es wirklich entstanden ist.
ISO_COMMIT=$(git ls-remote "$ISO_SOURCE_URL" "refs/heads/$ISO_SOURCE_BRANCH" | cut -f1)
[[ $ISO_COMMIT =~ ^[0-9a-f]{40}$ ]] || die "Der Stand von $ISO_SOURCE_URL ($ISO_SOURCE_BRANCH) ließ sich nicht ermitteln."
sudo -H -u builder git clone -q --branch "$ISO_SOURCE_BRANCH" "$ISO_SOURCE_URL" "$src"
sudo -H -u builder git -C "$src" -c advice.detachedHead=false checkout -q --detach "$ISO_COMMIT" 2> /dev/null \
  || die "Der festgehaltene Commit $ISO_COMMIT ist in $ISO_SOURCE_URL nicht mehr zu finden."
[[ $(sudo -H -u builder git -C "$src" rev-parse HEAD) == "$ISO_COMMIT" ]] || die "Ausgecheckt ist nicht der festgehaltene Commit $ISO_COMMIT."
echo "    Quell-Stand: $ISO_COMMIT  $(sudo -H -u builder git -C "$src" log -1 --format='%s' | cut -c1-80)"
sudo -H -u builder env MIKOS_ISO_NEED_GB=12 bash "$src/iso/build.sh"

out="$src/iso/out"
iso="$(find "$out" -maxdepth 1 -name 'mikos-*.iso' -printf '%f\n' | sort | tail -n 1)"
[[ -n "$iso" ]] || die "Der Bau hat kein ISO erzeugt."
cd "$out"
size=$(stat -c %s "$iso")
sum="$(sha256sum "$iso" | cut -d' ' -f1)"
echo "    $iso: $(( size / 1024 / 1024 )) MiB, sha256 $sum"

# ---------------------------------------------------------------------------------------------
step "Probe in QEMU (UEFI): Live-System, Installation, erster Start"
# Startet das ISO wie einen Rechner mit leerer NVMe-Platte und bedient es wie ein Mensch über die
# Tastatur: Bootmenü, Live-System (Plasma mit dem Fenster der Begrüßung), Installation auf die
# Platte mit Eintrag im UEFI, Neustart von der Platte. Bildschirmfotos und das Ende des
# Installer-Protokolls stehen im Protokoll. Nur zum Ansehen; ein Fehler hier hält die
# Veröffentlichung nicht auf. Ohne KVM (zu langsam) nur Bootmenü und Live-System.
shot() {
  python3 -c 'import sys; from PIL import Image; Image.open(sys.argv[1]).save(sys.argv[2])' "$2" "/tmp/$1.png" 2> /dev/null || return 0
  echo "-----BEGIN $1-----"; base64 -w 0 "/tmp/$1.png"; echo; echo "-----END $1-----"
}
mon() { echo "$1" | socat - UNIX-CONNECT:/tmp/iso-mon.sock > /dev/null 2>&1 || true; }
snap() { mon "screendump /tmp/$1.ppm"; sleep 1; shot "$1" "/tmp/$1.ppm"; }
# Tippt eine Zeile (nur Buchstaben und Ziffern; Großbuchstaben mit Umschalt) und drückt Eingabe
type_line() {
  local text="$1" i c
  for ((i = 0; i < ${#text}; i++)); do
    c="${text:i:1}"
    if [[ $c == [A-Z] ]]; then mon "sendkey shift-${c,,}"; else mon "sendkey $c"; fi
    sleep 0.3
  done
  mon "sendkey ret"; sleep 3
}
probe() {
  local kvm=(-cpu max) have_kvm=0 qemu disk=/tmp/probe-platte.img
  [[ -c /dev/kvm ]] && { kvm=(-enable-kvm -cpu host); have_kvm=1; }
  cp /usr/share/edk2/x64/OVMF_VARS.4m.fd /tmp/vars.fd
  truncate -s 40G "$disk"
  qemu-system-x86_64 -machine q35 "${kvm[@]}" -m 4096 -smp 2 \
    -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd \
    -drive if=pflash,format=raw,file=/tmp/vars.fd -cdrom "$out/$iso" \
    -drive file="$disk",format=raw,if=none,id=platte -device nvme,serial=mikosprobe,drive=platte \
    -nic user,model=virtio-net-pci -vga std -display none -monitor unix:/tmp/iso-mon.sock,server,nowait &
  qemu=$!
  sleep 8; snap iso-1-bootmenue
  if (( ! have_kvm )); then
    sleep 500; snap iso-2-live
    kill "$qemu" 2> /dev/null || true; wait "$qemu" 2> /dev/null || true
    echo "    ohne KVM: Installation nicht geprobt"; return 0
  fi
  sleep 130; snap iso-2-live
  # Fenster der Begrüßung: installieren? j – Platte (nur eine: Vorgabe) – Rechnername (Vorgabe) –
  # Benutzer – voller Name (Vorgabe) – Passwort zweimal – Platte verschlüsseln? (Vorgabe: nein; die Frage gibt
  # es seit dem 15.12.2026, die verschlüsselte Installation prüft test-installation.sh) – JA
  type_line j; sleep 15
  type_line ""; type_line ""; type_line test; type_line ""
  type_line mikos1234; type_line mikos1234; type_line ""; snap iso-3-angaben
  type_line JA
  sleep 60; snap iso-4-installation-01
  local n
  for n in 05 09 13 17; do sleep 240; snap "iso-4-installation-$n"; done
  # „Jetzt neu starten?“ – Eingabe. Der UEFI-Eintrag von Limine steht dann vor dem Medium.
  mon "sendkey shift"; sleep 2; mon "sendkey ret"; sleep 150; snap iso-5-erster-start
  sleep 60; snap iso-6-erster-start-spaeter
  kill "$qemu" 2> /dev/null || true; wait "$qemu" 2> /dev/null || true
  # Was auf der Platte liegt
  local loop
  loop=$(losetup --find --show --partscan "$disk") || { echo "    Platte nicht lesbar"; return 0; }
  sleep 2; lsblk -o NAME,SIZE,FSTYPE,PARTLABEL "$loop" | sed 's/^/    /'
  # Im Container legt niemand die Gerätedateien der Partitionen an
  local part major minor
  for part in 1 2; do
    [[ -b ${loop}p$part ]] && continue
    IFS=: read -r major minor < "/sys/class/block/${loop#/dev/}p$part/dev" && mknod "${loop}p$part" b "$major" "$minor"
  done
  mkdir -p /tmp/probe-log /tmp/probe-esp
  if mount -t btrfs -o ro,subvol=@log "${loop}p2" /tmp/probe-log; then
    echo "    --- Ende von /var/log/mikos-installieren.log ---"
    tail -n 45 /tmp/probe-log/mikos-installieren.log 2> /dev/null | sed -E 's/\x1b\[[0-9;]*m//g; s/^/    | /'
    echo "    --- erster Start von der Platte: Journal vorhanden? ---"
    find /tmp/probe-log/journal -name '*.journal' -printf '    %p (%s Bytes)\n' 2> /dev/null | head -n 5
    umount /tmp/probe-log
  else
    echo "    kein Btrfs mit @log auf der Platte – die Installation ist nicht so weit gekommen"
  fi
  if mount -t vfat -o ro "${loop}p1" /tmp/probe-esp; then
    echo "    --- EFI-Partition ---"
    find /tmp/probe-esp -maxdepth 3 \( -iname '*.efi' -o -name 'limine.conf' \) | sed 's|/tmp/probe-esp|    |'
    grep -E '^/|^ */|^\s*//' /tmp/probe-esp/limine.conf 2> /dev/null | head -n 12 | sed 's/^/    | /'
    umount /tmp/probe-esp
  fi
  # Ist auf der Platte, was MikOS braucht? Pakete, Dateien, eingeschaltete Dienste – auch das zuletzt
  # Hinzugekommene (fish mit fastfetch, MikOS Cockpit mit Paketquellen und Hardware-Regeln).
  mkdir -p /tmp/probe-root /tmp/probe-home
  if mount -t btrfs -o ro,subvol=@ "${loop}p2" /tmp/probe-root; then
    mount -t btrfs -o ro,subvol=@home "${loop}p2" /tmp/probe-home 2> /dev/null || true
    echo "    --- Bestand der Installation ---"
    local r=/tmp/probe-root missing=0 p f u
    # die Namen aller installierten Pakete (zweite Zeile jeder desc-Datei der Paketdatenbank)
    awk 'FNR == 2' "$r"/var/lib/pacman/local/*/desc > /tmp/probe-pakete.txt
    have() { grep -qxF -- "$1" /tmp/probe-pakete.txt; }
    for p in linux linux-lts linux-firmware mkinitcpio limine limine-mkinitcpio-hook limine-snapper-sync snapper snap-pac btrfs-assistant \
             plymouth zram-generator networkmanager sudo base-devel git \
             plasma-desktop plasma-workspace kwin systemsettings plasma-nm plasma-pa bluedevil powerdevil xdg-desktop-portal-kde sddm konsole dolphin kate ark \
             pipewire pipewire-pulse wireplumber noto-fonts \
             mikos-settings mikos-desktop mikos-boot mikos-cockpit mikos-sddm mikos-stil mikos-symbole breeze breeze-gtk kde-gtk-config \
             flatpak fish fastfetch pacman-contrib ufw fwupd 7zip fuse2 squashfs-tools \
             helium-browser-bin freecad cups cups-filters ipp-usb nss-mdns print-manager; do
      have "$p" || { echo "    FEHLT (Paket): $p"; missing=$((missing + 1)); }
    done
    for f in usr/bin/mikos-cockpit usr/lib/mikos-cockpit/system-aendern usr/lib/mikos-cockpit/hardware-regeln usr/share/applications/org.mikos.cockpit.desktop usr/share/icons/hicolor/scalable/apps/mikos-cockpit.svg usr/share/polkit-1/actions/org.mikos.cockpit.policy \
             usr/share/fish/vendor_conf.d/mikos.fish etc/xdg/fastfetch/config.jsonc usr/share/mikos/fastfetch/logo.txt \
             usr/bin/mikos-apply usr/share/mikos/defaults.conf etc/default/limine etc/kernel/cmdline \
             etc/mkinitcpio.conf.d/20-mikos-plymouth.conf etc/snapper/configs/root \
             etc/systemd/system/display-manager.service etc/systemd/system/multi-user.target.wants/NetworkManager.service \
             var/lib/mikos/firewall-eingerichtet etc/systemd/system/multi-user.target.wants/ufw.service \
             usr/share/wallpapers/MikOS usr/share/plasma/look-and-feel/org.mikos.desktop; do
      [[ -e $r/$f || -L $r/$f ]] || { echo "    FEHLT (Datei): /$f"; missing=$((missing + 1)); }
    done
    grep -qx 'ENABLED=yes' "$r/etc/ufw/ufw.conf" 2> /dev/null || { echo "    FEHLT: Firewall ist nicht eingeschaltet (/etc/ufw/ufw.conf)"; missing=$((missing + 1)); }
    for p in discover plasma-meta plasma-welcome; do
      if have "$p"; then echo "    UNERWÜNSCHT (Paket): $p"; missing=$((missing + 1)); fi
    done
    grep -q '^NAME="\?MikOS' "$r/etc/os-release" || { echo "    FEHLT: MikOS in /etc/os-release"; missing=$((missing + 1)); }
    grep -q '^\[mikos\]' "$r/etc/pacman.conf" || { echo "    FEHLT: [mikos] in /etc/pacman.conf"; missing=$((missing + 1)); }
    grep -q 'wlan-funkregeln' "$r/usr/lib/mikos-cockpit/hardware-regeln" && grep -q 'notebook-energie' "$r/usr/lib/mikos-cockpit/hardware-regeln" \
      || { echo "    FEHLT: die neuen Hardware-Regeln (WLAN-Funkregeln, Energieprofile)"; missing=$((missing + 1)); }
    grep -q 'quelle-einbinden' "$r/usr/lib/mikos-cockpit/system-aendern" || { echo "    FEHLT: Paketquellen im Werkzeug von MikOS Cockpit"; missing=$((missing + 1)); }
    u=$(awk -F: '$3 == 1000 { print $1 ":" $7 }' "$r/etc/passwd")
    [[ $u == test:/usr/bin/fish ]] || { echo "    FEHLT: Benutzer test mit fish als Shell (gefunden: ${u:-keiner})"; missing=$((missing + 1)); }
    [[ -f /tmp/probe-home/test/.config/autostart/mikos-first-login.desktop || -d /tmp/probe-home/test/.config ]] \
      || { echo "    FEHLT: Einrichtung des Benutzers (~/.config)"; missing=$((missing + 1)); }
    echo "    Fassungen: $(cd "$r/var/lib/pacman/local" && ls -d mikos-cockpit-* fastfetch-* fish-[0-9]* linux-[0-9]* linux-lts-[0-9]* plasma-desktop-* 2> /dev/null | tr '\n' ' ')"
    echo "    Pakete insgesamt: $(wc -l < /tmp/probe-pakete.txt)"
    if (( missing == 0 )); then echo "    Bestand: vollständig (Pakete, Dateien, Dienste, Benutzer)"; else echo "    Bestand: $missing Punkt(e) fehlen – siehe oben"; fi
    umount /tmp/probe-home 2> /dev/null || true
    umount /tmp/probe-root
  else
    echo "    Wurzel (@) nicht lesbar – Bestand nicht geprüft"
  fi
  losetup -d "$loop" || true
  rm -f "$disk"
}
probe || echo "    Probe abgebrochen (hält die Veröffentlichung nicht auf)"

# ---------------------------------------------------------------------------------------------
step "Für die Ablage vorbereiten"
files=()
if (( size >= 2000 * 1024 * 1024 )); then
  split -b "$PART_SIZE" -d -a 1 --numeric-suffixes=1 "$iso" "$iso.part"
  mapfile -t files < <(find . -maxdepth 1 -name "$iso.part*" -printf '%f\n' | sort)
  echo "    geteilt in ${#files[@]} Teile: ${files[*]}"
  # Probe: zusammengesetzt muss wieder dieselbe Prüfsumme herauskommen
  [[ "$(cat "${files[@]}" | sha256sum | cut -d' ' -f1)" == "$sum" ]] || die "Die Teile ergeben nicht das ISO."
else
  files=("$iso")
fi
printf '%s  %s\n' "$sum" "$iso" > "$iso.sha256"
pkgs="${iso%.iso}.pkgs.txt"
ISO_SOURCE_DIR="$src" bash "$ROOT/scripts/iso-state.sh" > iso-state.txt
grep -qxF "quell-commit $ISO_COMMIT" iso-state.txt || die "iso-state.txt nennt nicht den Commit, aus dem gebaut wurde."

{
  echo "Live- und Installationsmedium von MikOS, gebaut am $(TZ=Europe/Berlin date '+%d.%m.%Y um %H:%M Uhr')."
  echo
  echo "| | |"
  echo "|---|---|"
  echo "| Datei | \`$iso\` |"
  echo "| Größe | $(( size / 1024 / 1024 )) MiB |"
  echo "| SHA-256 | \`$sum\` |"
  echo "| Quell-Stand | [\`${ISO_COMMIT:0:12}\`](https://github.com/erebus04/mikos/commit/$ISO_COMMIT) (erebus04/mikos, Zweig $ISO_SOURCE_BRANCH) |"
  echo
  if (( ${#files[@]} > 1 )); then
    echo "GitHub nimmt je Datei höchstens 2 GiB an, deshalb liegt das ISO in ${#files[@]} Teilen hier."
    echo "Alle Teile in denselben Ordner laden und zusammensetzen:"
    echo
    echo "**Windows** (Eingabeaufforderung im Download-Ordner):"
    echo '```'
    printf 'copy /b %s %s\n' "$(IFS=+; echo "${files[*]}")" "$iso"
    echo "certutil -hashfile $iso SHA256"
    echo '```'
    echo "**Linux:**"
    echo '```'
    echo "cat ${files[*]} > $iso"
    echo "sha256sum -c $iso.sha256"
    echo '```'
    echo "Die Prüfsumme muss mit der oben übereinstimmen. Die Teile können danach gelöscht werden."
  else
    echo "Prüfen unter Linux: \`sha256sum -c $iso.sha256\`, unter Windows: \`certutil -hashfile $iso SHA256\`."
  fi
  echo
  echo "Testen und Installieren: siehe [iso/README.md](https://github.com/erebus04/mikos/blob/main/iso/README.md)."
  echo
  echo "**Lizenzen und Quelltext:** Das ISO besteht aus Paketen von Arch Linux (Profil releng von archiso, dazu KDE Plasma) und dem MikOS-Installer,"
  echo "jedes unter seiner eigenen Lizenz; die Liste mit Versionen ist die Datei \`.pkgs.txt\`. Enthalten ist auch"
  echo "unfreie Firmware und Treiberteile für die Unterstützung von Hardware. Wo der Quelltext liegt und wie man"
  echo "ihn anfordert: [Lizenzen, Quellen und Marken](https://github.com/erebus04/mikos/blob/main/docs/LIZENZEN.md)."
  echo "MikOS ist ein privates Projekt auf Basis von Arch Linux, ohne Gewährleistung, und steht in keiner Verbindung zu Arch Linux."
} > notes.md

# ---------------------------------------------------------------------------------------------
step "Veröffentlichen"
old=()
if gh release view "$TAG" "${R[@]}" >/dev/null 2>&1; then
  mapfile -t old < <(gh release view "$TAG" "${R[@]}" --json assets --jq '.assets[].name')
else
  # Die Marke legt normalerweise schon der erste Schritt des Ablaufs an (iso.yml). Eine neue darf
  # der Bau nicht in jedem Fall anlegen: GitHub verweigert das, wenn sich seit dem Start des Laufs
  # die Bauabläufe geändert haben.
  gh release create "$TAG" "${R[@]}" --latest=false --title "MikOS-ISO" --notes "Wird gerade zum ersten Mal befüllt."
fi
upload=("${files[@]}" "$iso.sha256")
[[ -f "$pkgs" ]] && upload+=("$pkgs")
gh release upload "$TAG" "${R[@]}" --clobber "${upload[@]}"
# Ältere ISOs entfernen: es liegt immer genau eines hier
for a in "${old[@]}"; do
  keep=0
  for u in "${upload[@]}" iso-state.txt; do [[ "$a" == "$u" ]] && keep=1; done
  (( keep )) || { gh release delete-asset "$TAG" "$a" "${R[@]}" --yes; echo "    entfernt: $a"; }
done
gh release upload "$TAG" "${R[@]}" --clobber iso-state.txt
gh release edit "$TAG" "${R[@]}" --title "MikOS-ISO vom $(TZ=Europe/Berlin date '+%d.%m.%Y')" --notes-file notes.md

step "Fertig"
sed 's/^/    /' notes.md
