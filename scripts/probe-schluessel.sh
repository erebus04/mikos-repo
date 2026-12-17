#!/usr/bin/env bash
# Probe (17.12.2026): Ist der Schlüsselbund von pacman in einem frisch mit „pacstrap -K“ angelegten System
# vollständig? Anlass: In der Start-Probe meldete „pacman-key --verify“ im installierten Abbild für manche
# Pakete von Arch „No public key“ (Warteliste in STAND.md). Nur Ansehen in einem Wegwerf-Container.
set -u
zeige() { echo; echo "### $*"; }
pacman -Sy --noconfirm --needed arch-install-scripts > /dev/null 2>&1
sed -i -E '/^[[:space:]]*NoExtract/d' /etc/pacman.conf
mkdir -p /ziel
zeige "pacstrap -K /ziel base"
pacstrap -K /ziel base > /tmp/ps.log 2>&1; echo "ende=$?"
grep -iE "keyring|populat|gpg|locally sign|trust|error|warn|key" /tmp/ps.log | head -25
zeige "Zahl der Schlüssel: Container gegen Ziel"
echo "Container: $(pacman-key --list-keys 2> /dev/null | grep -c '^pub') Hauptschlüssel, $(pacman-key --list-keys 2> /dev/null | grep -c '^sub') Unterschlüssel"
echo "Ziel:      $(arch-chroot /ziel pacman-key --list-keys 2> /dev/null | grep -c '^pub') Hauptschlüssel, $(arch-chroot /ziel pacman-key --list-keys 2> /dev/null | grep -c '^sub') Unterschlüssel"
echo "Paket archlinux-keyring: Container $(pacman -Q archlinux-keyring), Ziel $(pacman --root /ziel -Q archlinux-keyring 2>&1)"
zeige "die beiden Schlüssel aus dem Protokoll der Start-Probe, im Ziel"
for k in 83BC8889351B5DEBBB68416EB8AC08600F108CDF F00B96D15228013FFC9C9D0393B11DAA4C197E3D; do
  arch-chroot /ziel pacman-key --list-keys "$k" 2>&1 | head -8; echo "ende=${PIPESTATUS[0]}"
done
zeige "im Ziel: ein Paket laden (pacman prüft dabei die Signatur) und danach mit pacman-key --verify"
arch-chroot /ziel bash -c '
  pacman -Sw --noconfirm gtk3-demos gssdp > /tmp/sw.log 2>&1; echo "pacman -Sw ende=$?"; grep -iE "error|signature|key" /tmp/sw.log | head -8
  ls /var/cache/pacman/pkg/ | grep -c "\.sig$" | sed "s/^/Signaturdateien im Zwischenspeicher: /"
  for s in /var/cache/pacman/pkg/gtk3-demos*.sig /var/cache/pacman/pkg/gssdp*.sig; do
    [ -e "$s" ] || continue
    echo "--- $s"; pacman-key --verify "$s" 2>&1 | head -6
  done
  echo "--- gpg-Einstellungen"; cat /etc/pacman.d/gnupg/gpg.conf 2> /dev/null | head -8; ls -la /etc/pacman.d/gnupg | head -14
  gpg --version | head -2'
zeige "dasselbe Paket im Ziel installieren (so wie es ein Benutzer täte)"
arch-chroot /ziel pacman -S --noconfirm gtk3-demos > /tmp/inst.log 2>&1; echo "pacman -S ende=$?"; grep -iE "error|signature|key|corrupt" /tmp/inst.log | head -8; tail -2 /tmp/inst.log
