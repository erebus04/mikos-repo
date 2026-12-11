#!/usr/bin/env bash
# Probe: Einrichten eines Netzwerkdruckers ohne Treiber, wie Desktop Studio es tut – mit einem
# nachgestellten Drucker (ippeveprinter) im Container. Zum Klären des Testaufbaus.
set -uo pipefail
step() { printf '\n==> %s\n' "$*"; }
. "$(dirname "$(realpath "$0")")/lib-cachyos.sh"
add_cachyos_repos
pacman -Syu --noconfirm > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
pacman -S --noconfirm --needed cups cups-filters avahi nss-mdns dbus iproute2 > /tmp/pacman.log 2>&1 || { tail -n 20 /tmp/pacman.log; exit 1; }
sed -i -E '/^hosts:/ { /mdns/! s/ resolve / mdns4_minimal [NOTFOUND=return] resolve / }' /etc/nsswitch.conf
grep '^hosts:' /etc/nsswitch.conf
cat /etc/hosts; cat /etc/hostname
install -d /run/dbus /run/cups
dbus-daemon --system --fork
avahi-daemon --daemonize --no-chroot
/usr/bin/cupsd -f > /tmp/cupsd.log 2>&1 &
for _ in $(seq 1 20); do lpstat -r 2> /dev/null | grep -q 'is running' && break; sleep 1; done
install -d -m 777 /tmp/ippeve
step "ippeveprinter"
ippeveprinter -vvv -M Brother -m "MFC-L8690CDW series" -f application/pdf,image/pwg-raster,image/urf,image/jpeg \
  -d /tmp/ippeve -k -p 8631 "Brother MFC-L8690CDW series" > /tmp/ippeve.log 2>&1 &
sleep 5
ss -ltnp | grep -E '8631|631' | sed 's/^/    /'
host=$(ippfind -T 2 _ipp._tcp --exec /usr/bin/printf '%s\n' '{service_hostname}' \; | head -n 1)
uuid=$(ippfind -T 2 _ipp._tcp --exec /usr/bin/printf '%s\n' '{txt_uuid}' \; | head -n 1 | sed 's/^urn:uuid://')
echo "    host=$host uuid=$uuid"
getent ahosts "$host" | sed 's/^/    ahosts: /'
getent hosts "$host" | sed 's/^/    hosts: /'
ip -br addr | sed 's/^/    /'
step "ipptool"
ls /usr/share/cups/ipptool/get-printer-attributes.test
for u in "ipp://localhost:8631/ipp/print" "ipp://$host:8631/ipp/print" "ipp://172.18.0.2:8631/ipp/print"; do
  echo "  $u"
  timeout 20 ipptool -4 -T 8 -t "$u" /usr/share/cups/ipptool/get-printer-attributes.test 2>&1 | tail -n 2 | sed 's/^/    /'
done
curl -s -m 5 -o /dev/null -w '    curl http: %{http_code}\n' "http://$host:8631/" || echo "    curl: kein Ergebnis"
step "lpadmin mit dnssd-Adresse"
uri="dnssd://Brother%20MFC-L8690CDW%20series._ipp._tcp.local/?uuid=$uuid"
time timeout 90 lpadmin -p Brother -E -v "$uri" -m everywhere; echo "    rc=$?"
lpstat -v; lpoptions -p Brother 2>/dev/null | tr ' ' '\n' | grep -E 'make-and-model|device-uri'
step "lp"
lp -d Brother /usr/share/cups/data/testprint
for _ in $(seq 1 30); do [[ -z $(lpstat -o Brother 2> /dev/null) ]] && break; sleep 1; done
lpstat -W completed -o Brother
ls -la /tmp/ippeve
step "Protokolle"
tail -n 40 /tmp/ippeve.log | sed 's/^/    ippeve: /'
grep -E '^[EW] ' /var/log/cups/error_log | tail -n 15 | sed 's/^/    cups: /'
