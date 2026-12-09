#!/usr/bin/env bash
# Inhalt wechselt je nach Frage; siehe .github/workflows/probe.yml.
set -uo pipefail
sec() { printf '\n######## %s\n' "$*"; }

pacman-key --init >/dev/null 2>&1
for try in 1 2 3; do pacman-key --recv-keys F3B607488DB35A47 --keyserver keyserver.ubuntu.com >/dev/null 2>&1 && break; sleep 15; done
pacman-key --lsign-key F3B607488DB35A47 >/dev/null 2>&1
sed -i '/^\[core\]$/i[cachyos]\nServer = https://mirror.cachyos.org/repo/$arch/$repo\n' /etc/pacman.conf
pacman -Syu --noconfirm --needed fastfetch imagemagick libarchive >/dev/null 2>&1

mkdir -p /p/cache && cd /p
pacman -Sddw --noconfirm --cachedir /p/cache limine-mkinitcpio-hook limine-snapper-sync cachyos-wallpapers cachyos-kde-settings cachyos-hello cachyos-settings 2>&1 | tail -3
ls -la /p/cache | awk '{print $5, $9}'
for f in /p/cache/*.pkg.tar.zst; do n="$(basename "$f" | sed -E 's/-[^-]+-[^-]+-[^-]+\.pkg\.tar\.zst$//')"; mkdir -p "/p/x/$n"; bsdtar -xf "$f" -C "/p/x/$n"; done

sec "limine-mkinitcpio-hook: Dateien"
(cd /p/x/limine-mkinitcpio-hook && find . -type f | grep -v '^./\.' | sort)
sec "limine-mkinitcpio-hook: Konfigurations-Vorlage(n) – Zeilen zu OS-Name, machine-id, ESP"
grep -rn -i -B3 -A6 "TARGET_OS_NAME\|machine-id\|machine_id\|OS_NAME\|os-release" /p/x/limine-mkinitcpio-hook/etc /p/x/limine-mkinitcpio-hook/usr/share/doc 2>/dev/null | cut -c1-220 | head -150
sec "limine-mkinitcpio-hook: Skripte – Umgang mit OS-Name"
grep -rn -I "TARGET_OS_NAME\|os-release\|PRETTY_NAME\|machine-id" /p/x/limine-mkinitcpio-hook/usr/bin /p/x/limine-mkinitcpio-hook/usr/lib /p/x/limine-mkinitcpio-hook/usr/share 2>/dev/null | cut -c1-220 | head -60
sec "limine-mkinitcpio-hook: Texte im Java-Programm (OS-Name)"
for j in $(find /p/x/limine-mkinitcpio-hook -name '*.jar'); do echo "jar: $j"; mkdir -p /p/jar && (cd /p/jar && bsdtar -xf "$j"); done
grep -rl -a "TARGET_OS_NAME" /p/jar 2>/dev/null | head
grep -rh -a -o "[ -~]\{12,160\}" /p/jar 2>/dev/null | grep -i "os name\|os-release\|TARGET_OS_NAME\|machine-id\|PRETTY_NAME\|not found in" | sort -u | head -60

sec "limine-snapper-sync: Konfigurations-Vorlage"
(cd /p/x/limine-snapper-sync && find . -type f | grep -v '^./\.' | sort | head -40)
grep -n -B2 -A8 "TARGET_OS_NAME\|machine" /p/x/limine-snapper-sync/etc/limine-snapper-sync.conf 2>/dev/null | cut -c1-220 | head -80

sec "fastfetch: Suchpfade der Konfiguration"
fastfetch --version; fastfetch --list-config-paths; echo; fastfetch --list-data-paths

sec "cachyos-wallpapers: Limine-Hintergrund"
(cd /p/x/cachyos-wallpapers && find . -iname '*limine*' -exec ls -la {} \;)
s="$(find /p/x/cachyos-wallpapers -iname 'limine-splash*' | head -n1)"
[[ -n "$s" ]] && { magick identify "$s"; echo "BASE64-JPG-ANFANG"; magick "$s" -resize 480x -quality 55 jpg:- | base64 -w 120; echo "BASE64-JPG-ENDE"; }

sec "cachyos-kde-settings: Dateien"
(cd /p/x/cachyos-kde-settings && find . -type f | grep -v '^./\.' | sort | head -80)
sec "cachyos-hello: Autostart und Abhängigkeiten"
(cd /p/x/cachyos-hello && find . -type f | grep -v '^./\.' | grep -v "locale\|/i18n/\|icons" | sort | head -30)
sec "Wer braucht diese Pakete (Required By)"
for p in cachyos-kde-settings cachyos-hello cachyos-wallpapers cachyos-fish-config; do echo "$p: $(pacman -Sii "$p" 2>/dev/null | awk -F': ' '/^Required By/{print $2}') | hängt ab von: $(pacman -Si "$p" 2>/dev/null | awk -F': ' '/^Depends On/{print $2}' | cut -c1-200)"; done
sec "cachyos-settings: Dateien unter /etc/skel, fastfetch"
(cd /p/x/cachyos-settings && find . -type f | grep -i "skel\|fastfetch\|issue\|motd" | head -20)
echo "PROBE-ENDE"
