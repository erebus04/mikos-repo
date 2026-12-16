#!/usr/bin/env bash
# Probe (Zweig probe-arch): Firmware-Suche von MikOS Cockpit mit dem echten fwupdmgr – im Container läuft kein
# fwupd-Dienst und kein Systembus. Geprüft wird, dass die Suche dann zügig mit einem Satz endet (kein Hängen,
# kein Absturz), und was fwupdmgr selbst dazu ausgibt. Dazu die Firewall-Zeile mit installiertem ufw. Ändert nichts.
set -uo pipefail
cat >> /etc/pacman.conf <<'CONF'

[mikos]
SigLevel = Optional TrustAll
Server = https://github.com/erebus04/mikos-repo/releases/download/x86_64
CONF
pacman -Syu --noconfirm --needed mikos-cockpit fwupd ufw > /tmp/p.log 2>&1 || grep -iE "error|fehler" /tmp/p.log | head
pacman -Q mikos-cockpit fwupd ufw
useradd -m mike
echo "### fwupdmgr selbst (als Benutzer)"
for c in "refresh" "get-updates --json" "get-updates"; do
  t0=$(date +%s%N); out=$(su mike -c "timeout 120 fwupdmgr $c" 2>&1); rc=$?; t1=$(date +%s%N)
  echo "fwupdmgr $c → Rückgabe $rc nach $(( (t1 - t0) / 1000000 )) ms"; echo "$out" | head -n 12 | sed 's/^/    /'
done
echo "### mikos-cockpit --firmware"
t0=$(date +%s%N); out=$(su mike -c "timeout 240 mikos-cockpit --firmware" 2>&1); rc=$?; t1=$(date +%s%N)
echo "Rückgabe $rc nach $(( (t1 - t0) / 1000000 )) ms"; echo "$out" | sed 's/^/    /'
echo "### Firewall-Zeile"
su mike -c "mikos-cockpit --system" 2> /dev/null | grep '^Firewall'
sed -i 's/^ENABLED=.*/ENABLED=yes/' /etc/ufw/ufw.conf; mkdir -p /etc/systemd/system/multi-user.target.wants
ln -sf /usr/lib/systemd/system/ufw.service /etc/systemd/system/multi-user.target.wants/ufw.service
su mike -c "mikos-cockpit --system" 2> /dev/null | grep '^Firewall'
ls -la /etc/ufw/ufw.conf
echo "(Ende)"
