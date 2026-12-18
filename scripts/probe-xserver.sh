#!/usr/bin/env bash
# Probe (18.12.2026): Was hat sich bei Arch am X-Server geändert, wozu braucht MikOS ihn, und passen X-Server und
# Eingabetreiber zusammen? Vergleich des heutigen Stands mit dem Archiv vom 15.12. Wegwerf-Container, ändert nichts.
set -u
zeige() { echo; echo "### $*"; }
pacman -Sy --noconfirm --needed pacman-contrib > /dev/null 2>&1
huelle() { # $1 = Name, $2 = Serverzeile → Liste „paket fassung“ für alles, was sddm und xorg-server mitbringen
  local d=/tmp/stand-$1; mkdir -p "$d/db" "$d/cache"
  printf '[options]\nArchitecture = auto\nSigLevel = Never\n[core]\nServer = %s\n[extra]\nServer = %s\n' "$2" "$2" > "$d/pacman.conf"
  pacman --config "$d/pacman.conf" --dbpath "$d/db" --cachedir "$d/cache" -Sy > /dev/null 2>&1 || echo "Abgleich $1 gescheitert"
  pacman --config "$d/pacman.conf" --dbpath "$d/db" --cachedir "$d/cache" -Sp --print-format '%n %v' sddm xorg-server xorg-xwayland libinput kwin plasma-workspace layer-shell-qt 2> /dev/null | sort > "$d/liste"
  wc -l < "$d/liste"
}
zeige "Pakete je Stand"
echo "15.12.: $(huelle alt 'https://archive.archlinux.org/repos/2026/12/15/$repo/os/$arch')"
echo "heute:  $(huelle neu 'https://geo.mirror.pkgbuild.com/$repo/os/$arch')"
zeige "Was sich seit dem 15.12. geändert hat (alles, was Anmeldebildschirm, X-Server, Eingabe und KWin mitbringen)"
join -a1 -a2 -e fehlt -o 0,1.2,2.2 /tmp/stand-alt/liste /tmp/stand-neu/liste | awk '$2 != $3 { printf "  %-34s %-26s -> %s\n", $1, $2, $3 }'
si() { pacman --config "/tmp/stand-$1/pacman.conf" --dbpath "/tmp/stand-$1/db" -Si "$2" 2> /dev/null | grep -E '^(Name|Version|Depends On|Provides|Conflicts With|Build Date|Optional Deps)' ; }
for p in xorg-server xorg-server-common xf86-input-libinput sddm xorg-xwayland libinput; do
  zeige "$p – am 15.12."; si alt "$p"; echo "--- heute"; si neu "$p"
done
zeige "Wer verlangt xorg-server? (heutiger Stand, unter dem, was MikOS einrichtet)"
for p in sddm plasma-workspace kwin plasma-desktop xorg-xwayland kscreenlocker; do
  printf '%-18s %s\n' "$p" "$(pacman -Si "$p" | sed -n 's/^Depends On *: //p' | tr ' ' '\n' | grep -E '^(xorg|xf86|libx11|xcb)' | paste -sd' ')"
done
zeige "Einrichten und nachsehen: X-Server, Treiber, ABI"
pacman -S --noconfirm --needed xorg-server sddm 2>&1 | tail -4
pacman -Q xorg-server xorg-server-common xf86-input-libinput libinput sddm 2>&1
ls -la /usr/lib/xorg/modules/input/ 2>&1
Xorg -version 2>&1 | head -8
pacman -Qi xorg-server | grep -E '^(Provides|Depends)'; pacman -Qi xf86-input-libinput 2>&1 | grep -E '^(Conflicts|Depends|Build Date)'
zeige "Lädt der X-Server den Eingabetreiber? (ohne Bildschirm: Xorg mit dummy geht hier nicht – nur die Abhängigkeiten der Bibliothek)"
ldd /usr/lib/xorg/modules/input/libinput_drv.so 2>&1 | grep -E 'not found|libinput' ; echo "ldd ende=$?"
zeige "sddm: Vorgaben"; sddm --example-config 2> /dev/null | grep -E '^\[|DisplayServer|CompositorCommand|GreeterEnvironment|InputMethod' | head -30
