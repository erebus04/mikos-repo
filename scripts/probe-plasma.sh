#!/usr/bin/env bash
# Probe (14.12.2026): Gibt es die Pakete, die MikOS aus AUR-Bauanleitungen selbst baut, auch in
# den offiziellen Quellen von Arch, im Chaotic-AUR oder bei Flathub? Nur lesend.
set -u
names=(onlyoffice-bin helium-browser-bin limine-mkinitcpio-hook limine-snapper-sync limine-entry-tool limine-snapper-cli onlyoffice helium helium-browser)
echo "== Arch (core, extra, multilib)"
sed -i 's/^#\[multilib\]/[multilib]/; /^\[multilib\]/{n;s/^#Include/Include/}' /etc/pacman.conf
pacman -Sy > /dev/null 2>&1
for n in "${names[@]}"; do
  if v=$(pacman -Si "$n" 2> /dev/null | sed -n 's/^\(Repository\|Version\) *: //p' | tr '\n' ' '); [[ -n $v ]]; then echo "  $n: $v"; else echo "  $n: nicht vorhanden"; fi
done
pacman -Ss '^limine' 2> /dev/null | sed 's/^/  /'
echo "== Chaotic-AUR (Paketverzeichnis, ohne die Quelle einzubinden)"
mkdir -p /tmp/ch && cd /tmp/ch
if curl -fsSL --max-time 120 -o chaotic.db https://geo-mirror.chaotic.cx/chaotic-aur/x86_64/chaotic-aur.db || curl -fsSL --max-time 120 -o chaotic.db https://cdn-mirror.chaotic.cx/chaotic-aur/x86_64/chaotic-aur.db; then
  bsdtar -tf chaotic.db | grep '/$' | sed 's|/$||' > list.txt
  echo "  $(wc -l < list.txt) Pakete im Verzeichnis"
  for n in "${names[@]}"; do
    hit=$(grep -E "^${n}-[0-9][^-]*-[0-9.]+$" list.txt | tr '\n' ' ')
    echo "  $n: ${hit:-nicht vorhanden}"
  done
  echo "  ähnlich: $(grep -E '^(limine|onlyoffice|helium)' list.txt | tr '\n' ' ')"
  for n in onlyoffice-bin helium-browser-bin limine-mkinitcpio-hook limine-snapper-sync; do
    d=$(grep -E "^${n}-[0-9][^-]*-[0-9.]+$" list.txt | head -n 1)
    [[ -n $d ]] && bsdtar -xOf chaotic.db "$d/desc" | awk '/^%(BUILDDATE|PACKAGER)%$/{getline v; printf "    %s %s", $0, v} END{print ""}' | sed "s/^/  $n:/"
  done
else
  echo "  Verzeichnis nicht erreichbar"
fi
echo "== Flathub"
for id in org.onlyoffice.desktopeditors computer.helium.Helium net.imput.helium io.github.imputnet.helium; do
  code=$(curl -s -o /tmp/fh.json -w '%{http_code}' --max-time 30 "https://flathub.org/api/v2/appstream/$id")
  if [[ $code == 200 ]]; then
    echo "  $id: $(python3 -c "import json;d=json.load(open('/tmp/fh.json'));print(d.get('name'),'|',(d.get('releases') or [{}])[0].get('version'),'| Entwickler:',d.get('developer_name'),'| geprüft:',(d.get('metadata') or {}).get('flathub::verification::verified'))" 2> /dev/null || head -c 200 /tmp/fh.json)"
  else
    echo "  $id: nicht vorhanden ($code)"
  fi
done
echo "  Suche „helium“: $(curl -s --max-time 30 -X POST -H 'Content-Type: application/json' -d '{"query":"helium"}' https://flathub.org/api/v2/search | python3 -c "import json,sys;print(', '.join(h.get('app_id','?')+' ('+h.get('name','?')+')' for h in json.load(sys.stdin).get('hits',[])[:8]))" 2>&1 | cut -c1-400)"
verify=$(curl -s --max-time 30 https://flathub.org/api/v2/verification/org.onlyoffice.desktopeditors/status); echo "  OnlyOffice geprüft: $verify" | cut -c1-200
