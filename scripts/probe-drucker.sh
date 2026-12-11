#!/usr/bin/env bash
# Probe: Wie steht es um Drucker und Druckertreiber auf CachyOS? Welche Treiberpakete gibt es in den
# Paketquellen, welche Treiber bringen sie mit, und welche Treiber schlagen CUPS und
# system-config-printer (das auch KDE nutzt) für typische Geräte-Kennungen vor? Ändert nichts.
set -uo pipefail
step() { printf '\n==> %s\n' "$*"; }
. "$(dirname "$(realpath "$0")")/lib-cachyos.sh"
add_cachyos_repos
pacman -Syu --noconfirm > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }

step "1. Pakete in den Paketquellen"
kandidaten=(cups libcups cups-filters libcupsfilters libppd cups-browsed cups-pk-helper cups-pdf
  system-config-printer print-manager ipp-usb avahi nss-mdns sane-airscan
  hplip hplip-plugin gutenprint foomatic-db foomatic-db-engine foomatic-db-ppds foomatic-db-nonfree
  foomatic-db-nonfree-ppds foomatic-db-gutenprint-ppds splix brlaser epson-inkjet-printer-escpr
  epson-inkjet-printer-escpr2 foo2zjs foo2zjs-nightly cnijfilter2 cnrdrvcups-lb capt-src
  pappl pappl-retrofit lprint ps-printer-app hplip-printer-app gutenprint-printer-app
  ghostscript-printer-app ptouch-driver c2esp min12xxw rastertokpsl-re pantum-driver
  brother-hll2350dw samsung-unified-driver)
for p in "${kandidaten[@]}"; do
  info=$(LC_ALL=C pacman -Si "$p" 2>/dev/null)
  if [[ -n $info ]]; then
    repo=$(awk -F': ' '/^Repository/ {print $2; exit}' <<< "$info")
    ver=$(awk -F': ' '/^Version/ {print $2; exit}' <<< "$info")
    size=$(awk -F': ' '/^Installed Size/ {print $2; exit}' <<< "$info")
    desc=$(awk -F': ' '/^Description/ {print $2; exit}' <<< "$info")
    printf '    %-32s %-18s %-28s %-12s %s\n' "$p" "$repo" "$ver" "$size" "${desc:0:70}"
  else
    printf '    %-32s —\n' "$p"
  fi
done

step "2. Weitere Pakete rund ums Drucken (Namen)"
pacman -Sl 2>/dev/null | awk '{print $1"/"$2}' \
  | grep -i -E 'print|cups|ppd|escpr|brlaser|splix|foo2|gutenprint|hplip|ipp|ptouch|lprint|brother|canon|epson|kyocera|ricoh|xerox|lexmark|pantum|samsung|oki' \
  | grep -v -i -E 'fingerprint|footprint|blueprint|imprint|libinput|pprint|printf|^.*/python-(rich|pretty)' | sed 's/^/    /' | head -n 80

step "3. Abhängigkeiten der Oberflächen"
for p in print-manager system-config-printer cups ipp-usb; do
  LC_ALL=C pacman -Si "$p" 2>/dev/null | grep -E '^(Name|Depends On|Optional Deps)' | sed 's/^/    /'
done

step "4. Installation: CUPS, Treiberpakete aus den Paketquellen, system-config-printer"
inst=(cups cups-filters system-config-printer python-pycups ipp-usb)
for p in hplip gutenprint foomatic-db foomatic-db-engine foomatic-db-ppds foomatic-db-nonfree \
         foomatic-db-nonfree-ppds foomatic-db-gutenprint-ppds splix brlaser epson-inkjet-printer-escpr \
         epson-inkjet-printer-escpr2 foo2zjs foo2zjs-nightly ptouch-driver c2esp cups-browsed; do
  pacman -Si "$p" > /dev/null 2>&1 && inst+=("$p")
done
printf '    %s\n' "${inst[*]}"
pacman -S --noconfirm --needed "${inst[@]}" > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
pacman -Q cups cups-filters libppd libcupsfilters system-config-printer ipp-usb 2>/dev/null | sed 's/^/    /'
for b in driverless lpinfo lpadmin ippfind; do
  w=$(command -v "$b" 2>/dev/null) && printf '    %-11s %s (%s)\n' "$b" "$w" "$(pacman -Qoq "$w" 2>/dev/null)" || printf '    %-11s fehlt\n' "$b"
done
ls /usr/lib/udev/rules.d 2>/dev/null | grep -i -E 'ipp|hplip|print' | sed 's/^/    udev: /'
ls /usr/lib/systemd/system 2>/dev/null | grep -i -E 'ipp-usb|cups' | sed 's/^/    systemd: /'

step "5. CUPS starten und Treiberliste lesen"
mkdir -p /run/cups
/usr/bin/cupsd -f > /tmp/cupsd.log 2>&1 &
for _ in $(seq 1 20); do lpstat -r 2>/dev/null | grep -q 'is running' && break; sleep 1; done
lpstat -r | sed 's/^/    /'
lpinfo -m > /tmp/ppds.txt 2>/tmp/lpinfo.err
printf '    Treiber insgesamt: %s\n' "$(wc -l < /tmp/ppds.txt)"
awk '{print $1}' /tmp/ppds.txt | sed -E 's#^(drv:///[^/]+)/.*#\1#; s#^(gutenprint[^:]*://)[^/].*#\1#; s#^(foomatic[^:]*:).*#\1#; s#^(lsb/usr/[^/]+)/.*#\1#; s#^(driverless):.*#\1#' \
  | sort | uniq -c | sort -rn | head -n 25 | sed 's/^/    /'
grep -i -E '^everywhere|driverless' /tmp/ppds.txt | head -n 3 | sed 's/^/    /'

ids=(
  'MFG:HP;MDL:HP LaserJet Pro M404-M405;CMD:PJL,PCL,PCLXL,POSTSCRIPT,PDF,URF,PWGRaster;CLS:PRINTER;'
  'MFG:HP;MDL:DeskJet 2700 series;CMD:PCL3GUI,PJL,Automatic,JPEG,PCLM,AppleRaster,PWGRaster,DW-PCL,802.11,DESKJET,DYN;CLS:PRINTER;'
  'MFG:Brother;CMD:PJL,PCL,PCLXL,URF;MDL:HL-L2350DW series;CLS:PRINTER;'
  'MFG:Brother;CMD:HBP;MDL:HL-2030 series;CLS:PRINTER;'
  'MFG:EPSON;CMD:ESCPL2,BDC,D4,D4PX,ESCPR7,END4,GENEP,URF;MDL:ET-2750 Series;CLS:PRINTER;'
  'MFG:Canon;CMD:URF,CNMCP,BJL,BJRaster3,BSCCe,IVEC,IVECPLI,PCLm,PWGRaster;MDL:TS5100 series;CLS:PRINTER;'
  'MFG:Samsung;CMD:SPL,FWV,PIC,BDN,EXT;MDL:ML-2160 Series;CLS:PRINTER;'
  'MFG:Kyocera;CMD:PCLXL,PCL5E,PJL,POSTSCRIPT;MDL:ECOSYS P2040dn;CLS:PRINTER;'
)

step "6. Vorschläge von CUPS (lpinfo --device-id)"
for id in "${ids[@]}"; do
  printf '    %s\n' "$id"
  lpinfo --device-id "$id" -m 2>/dev/null > /tmp/m.txt
  printf '      Treffer: %s\n' "$(wc -l < /tmp/m.txt)"
  head -n 6 /tmp/m.txt | cut -c1-150 | sed 's/^/        /'
done

step "7. Reihenfolge von system-config-printer (wie KDE und GNOME sie zeigen)"
cat > /tmp/rang.py <<'PY'
import sys, cups, cupshelpers
from cupshelpers import ppds as P
c = cups.Connection()
ppds = P.PPDs(c.getPPDs2(), language="de_DE")
for line in sys.argv[1:]:
    d = cupshelpers.parseDeviceID(line)
    print("    %s %s" % (d["MFG"], d["MDL"]))
    try:
        fit = ppds.getPPDNamesFromDeviceID(d["MFG"], d["MDL"], d["DES"], d["CMD"], "usb://x/y", "")
        order = ppds.orderPPDNamesByPreference(list(fit.keys()), [], None, d, fit)
        for name in order[:4]:
            info = ppds.getInfoFromPPDName(name)
            print("      %-6s %s  [%s]" % (fit.get(name), info.get("ppd-make-and-model"), name[:90]))
        if not order:
            print("      (nichts)")
    except Exception as e:
        print("      Fehler: %r" % (e,))
PY
python3 /tmp/rang.py "${ids[@]}"

step "8. CUPS-Protokoll (Fehler)"
grep -E '^E ' /var/log/cups/error_log 2>/dev/null | head -n 10 | sed 's/^/    /'
cut -c1-200 /tmp/lpinfo.err | head -n 5 | sed 's/^/    /'
