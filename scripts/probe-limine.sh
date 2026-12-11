#!/usr/bin/env bash
# Probe (nur zum Klären, Zweig probe-limine): Wie verhalten sich limine-mkinitcpio-hook und
# limine-entry-tool in einem System wie MikOS? Kernel installieren, Reihenfolge über BOOT_ORDER
# ändern, einzelnen Kernel neu eintragen, Kernel entfernen. Ändert nichts außerhalb des Containers.
set -uo pipefail
step() { printf '\n==> %s\n' "$*"; }
# shellcheck disable=SC1091
. "$(dirname "$(realpath "$0")")/lib-cachyos.sh"
add_cachyos_repos > /tmp/repos.log 2>&1 || { tail -n 20 /tmp/repos.log; exit 1; }
pacman -Syu --noconfirm > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }

step "Pakete: limine, limine-mkinitcpio-hook, mkinitcpio"
pacman -S --noconfirm --needed limine limine-mkinitcpio-hook mkinitcpio > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
pacman -Q limine limine-mkinitcpio-hook mkinitcpio
echo "--- Dateien des Pakets limine-mkinitcpio-hook:"; pacman -Ql limine-mkinitcpio-hook | grep -v '/$' | sed 's/^/    /'
echo "--- pacman-Hooks:"; for h in /usr/share/libalpm/hooks/*limine*; do echo "    # $h"; sed 's/^/      /' "$h"; done
echo "--- /etc/limine-entry-tool.conf (Vorlage):"; sed 's/^/    /' /etc/limine-entry-tool.conf
ls /etc/limine-entry-tool.d 2>/dev/null && for f in /etc/limine-entry-tool.d/*; do echo "    # $f"; sed 's/^/      /' "$f"; done
echo "--- limine-entry-tool --help:"; limine-entry-tool --help 2>&1 | sed 's/^/    /' | head -n 80
echo "--- limine-update --help:"; limine-update --help 2>&1 | sed 's/^/    /' | head -n 30
echo "--- limine-mkinitcpio --help:"; limine-mkinitcpio --help 2>&1 | sed 's/^/    /' | head -n 30

step "Wie prüft das Werkzeug die ESP?"
file /usr/bin/limine-entry-tool /usr/lib/limine/limine-entry-tool /usr/bin/limine-mkinitcpio /usr/bin/limine-update /usr/bin/limine-enroll-config 2>&1 | sed 's/^/    /'
grep -rn -iE "FAT32|findmnt|vfat|/proc/mounts|mountpoint|stat -f" /usr/lib/limine/limine-common-functions /usr/bin/limine-* /usr/lib/limine/limine-entry-tool 2>/dev/null | grep -v '^Binary' | head -n 40 | sed 's/^/    /'
echo "--- limine-enroll-config:"; head -n 60 /usr/bin/limine-enroll-config | sed 's/^/    /'
echo "--- /etc/boot/hooks:"; ls -la /etc/boot/hooks/*/ | sed 's/^/    /'
echo "--- README (Abschnitte zu BOOT_ORDER, default_entry, enroll):"
grep -n -iE -B2 -A8 "BOOT_ORDER|default_entry|remember_last|limine-mkinitcpio <|limine-mkinitcpio \[" /usr/share/doc/limine-entry-tool/README.md | head -n 120 | sed 's/^/    /'
echo "--- CHANGELOG (Stichworte):"
grep -n -iE "BOOT_ORDER|default_entry|remember_last|order" /usr/share/doc/limine-entry-tool/CHANGELOG.md | head -n 40 | sed 's/^/    /'
echo "--- limine-common-functions, Zeilen 90-220 und 300-360:"
sed -n '90,220p;300,360p' /usr/lib/limine/limine-common-functions | sed 's/^/    /'
# Eine echte FAT32-Partition unter /boot (nur im Container mit Sonderrechten möglich)
pacman -S --noconfirm --needed dosfstools util-linux > /dev/null 2>&1
install -d /boot
truncate -s 600M /esp.img && mkfs.fat -F 32 -n ESP /esp.img > /dev/null
if mount -o loop /esp.img /boot; then
  echo "    /boot: $(findmnt -no SOURCE,FSTYPE /boot)"
else
  echo "    FEHLER: /boot ließ sich nicht einhängen (Container ohne Sonderrechte?)"; exit 1
fi

step "Grundlage wie auf MikOS: /boot als ESP, limine.conf mit Vorgaben von CachyOS, /etc/default/limine"
install -d /boot
[[ -s /etc/machine-id ]] || systemd-machine-id-setup > /dev/null 2>&1 || dbus-uuidgen > /etc/machine-id
id=$(cat /etc/machine-id); echo "    machine-id: $id"
cat > /boot/limine.conf <<CONF
timeout: 5
default_entry: 2
remember_last_entry: yes
CONF
cat > /etc/default/limine <<CONF
TARGET_OS_NAME="MikOS"
ESP_PATH="/boot"
SKIP_UEFI=yes
KERNEL_CMDLINE[default]+="quiet nowatchdog splash rw rootflags=subvol=/@ root=UUID=11111111-2222-3333-4444-555555555555"
CONF
sed 's/^/    /' /etc/default/limine

step "Kernel installieren: linux-cachyos und linux-cachyos-lts"
t0=$SECONDS
pacman -S --noconfirm --needed linux-cachyos linux-cachyos-lts > /tmp/kernel.log 2>&1; rc=$?
echo "    Rückgabe $rc nach $(( SECONDS - t0 )) s"; grep -iE 'limine|entry|error|warn|fehl' /tmp/kernel.log | sed 's/^/    /' | head -n 60
show() {
  echo "--- limine.conf (ohne cmdline-Inhalt):"
  sed -E 's/^( *(kernel_)?cmdline:).*/\1 …/' /boot/limine.conf | sed 's/^/    /'
  echo "--- limine-entry-tool --tree:"; limine-entry-tool --tree 2>&1 | sed 's/^/    /' | head -n 40
  echo "--- Dateien auf der ESP:"; find /boot -type f | sort | sed 's/^/    /'
}
show
echo "--- cmdline-Zeilen:"; grep -nE '^ *(kernel_)?cmdline:' /boot/limine.conf | sed 's/^/    /'

step "Standard-Kernel auf linux-cachyos-lts: BOOT_ORDER vorne, remember_last_entry: no, limine-mkinitcpio linux-cachyos-lts"
echo "    BOOT_ORDER vorher (wirksam): $(limine-entry-tool --get-boot-order 2>&1 | head -n 3)"
echo 'BOOT_ORDER="linux-cachyos-lts, *, *lts, *fallback, Snapshots"' >> /etc/default/limine
sed -i 's/^remember_last_entry: yes$/remember_last_entry: no/' /boot/limine.conf
t0=$SECONDS
limine-mkinitcpio linux-cachyos-lts > /tmp/eins.log 2>&1; rc=$?
echo "    limine-mkinitcpio linux-cachyos-lts: Rückgabe $rc nach $(( SECONDS - t0 )) s"; tail -n 25 /tmp/eins.log | sed 's/^/      /'
show

step "Zurück auf linux-cachyos: BOOT_ORDER ersetzen, limine-update (alles)"
sed -i 's/^BOOT_ORDER=.*/BOOT_ORDER="linux-cachyos, *, *lts, *fallback, Snapshots"/' /etc/default/limine
t0=$SECONDS
limine-update > /tmp/upd.log 2>&1; rc=$?
echo "    limine-update: Rückgabe $rc nach $(( SECONDS - t0 )) s"; tail -n 25 /tmp/upd.log | sed 's/^/      /'
show
grep -nE '^(timeout|default_entry|remember_last_entry):' /boot/limine.conf | sed 's/^/    globale Zeile: /'

step "Ein Kernel fehlt im Bootmenü: Eintrag von Hand entfernen, dann limine-mkinitcpio linux-cachyos-lts"
limine-entry-tool --remove linux-cachyos-lts > /tmp/rm.log 2>&1; echo "    --remove: Rückgabe $?"; tail -n 5 /tmp/rm.log | sed 's/^/      /'
grep -nE '^ */' /boot/limine.conf | sed 's/^/    /'
limine-mkinitcpio linux-cachyos-lts > /tmp/eins.log 2>&1; echo "    wieder eingetragen: Rückgabe $?"
grep -nE '^ */' /boot/limine.conf | sed 's/^/    /'

step "Kernel entfernen: linux-cachyos-lts (BOOT_ORDER nennt ihn noch)"
sed -i 's/^BOOT_ORDER=.*/BOOT_ORDER="linux-cachyos-lts, *, *lts, *fallback, Snapshots"/' /etc/default/limine
pacman -R --noconfirm linux-cachyos-lts > /tmp/rmk.log 2>&1; echo "    Rückgabe $?"; grep -iE 'limine|entry|error|warn' /tmp/rmk.log | sed 's/^/    /' | head -n 20
grep -nE '^ */|^default_entry' /boot/limine.conf | sed 's/^/    /'
echo "--- Ende"
