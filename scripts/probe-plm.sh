#!/usr/bin/env bash
# Probe (18.12.2026): Plasma Login Manager (Paket plasma-login-manager) – was bringt er mit, was verlangt er,
# wie wird er eingestellt, lässt er eigene Oberflächen zu? Wegwerf-Container, ändert nichts.
set -u
zeige() { echo; echo "### $*"; }
pacman -Sy --noconfirm --needed pacman-contrib > /dev/null 2>&1
zeige "Paket"; pacman -Si plasma-login-manager | grep -E '^(Name|Version|Description|Depends On|Optional Deps|Conflicts With|Provides|Replaces|Installed Size|Build Date|Groups)'
zeige "Verlangt der Login-Manager einen X-Server? (alles, was er nach sich zieht, mit x im Namen)"
pactree -s -u plasma-login-manager 2> /dev/null | grep -E '^(xorg|xf86)' | sort | paste -sd' '
echo "zum Vergleich sddm: $(pactree -s -u sddm 2> /dev/null | grep -E '^(xorg|xf86)' | sort | paste -sd' ')"
zeige "Einrichten"; pacman -S --noconfirm --needed plasma-login-manager 2>&1 | tail -3
zeige "Dateien: Dienste, Einstellungen, Programme"
pacman -Ql plasma-login-manager | awk '{print $2}' | grep -vE '/$|/locale/|\.mo$|/doc/' | grep -E 'systemd|/etc/|/usr/bin/|/usr/lib/[^/]*$|libexec|pam|\.conf|\.desktop|sysusers|tmpfiles|kcm|\.qml|wayland|\.json|dbus|polkit' | head -90
zeige "QML-Dateien insgesamt und wo"; pacman -Ql plasma-login-manager | awk '{print $2}' | grep -cE '\.qml$'; pacman -Ql plasma-login-manager | awk '{print $2}' | grep -E '\.qml$' | xargs -r dirname | sort | uniq -c
zeige "Dienst"; for f in $(pacman -Ql plasma-login-manager | awk '{print $2}' | grep -E '\.service$'); do echo "--- $f"; grep -vE '^\s*(#|$)' "$f"; done
zeige "Einstellungen (mitgeliefert)"; for f in $(pacman -Ql plasma-login-manager | awk '{print $2}' | grep -E '\.conf$|plasmalogin.*rc$|/etc/[^/]*$' | grep -v '/$'); do echo "--- $f"; grep -vE '^\s*$' "$f" | head -40; done
zeige "Programme: Hilfe"; for b in $(pacman -Ql plasma-login-manager | awk '{print $2}' | grep -E '^/usr/bin/[^/]+$'); do echo "--- $b"; "$b" --help 2>&1 | head -25; done
zeige "Beispiel-Einstellung"; for b in /usr/bin/plasmalogin /usr/bin/plasma-login-manager; do [[ -x $b ]] && "$b" --example-config 2>&1 | head -80; done
zeige "Zeichenketten zu Themen, Hintergrund, Tastatur, Skalierung im Greeter"
for f in $(pacman -Ql plasma-login-manager | awk '{print $2}' | grep -E 'greeter|plasma-login' | grep -vE '/$|\.mo$|\.qml$|\.svg$|\.png$' | head -8); do [[ -f $f ]] && { echo "--- $f"; strings "$f" 2> /dev/null | grep -iE 'wallpaper|theme|virtualkeyboard|keyboard layout|scale|qml|kwin_wayland|inputmethod|Autologin|session' | sort -u | head -40; }; done
zeige "Vorhandene Einstellungen im Paket (KConfig)"; ls /usr/share/config.kcfg/ 2> /dev/null | grep -i login; for f in /usr/share/config.kcfg/*login*; do [[ -f $f ]] && grep -oE '<entry name="[^"]+"[^>]*>|<group name="[^"]+"' "$f" | head -60; done
