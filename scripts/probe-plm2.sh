#!/usr/bin/env bash
# Probe (18.12.2026), zweiter Teil zum Plasma Login Manager: Handbuch, Einstellungsdateien, was das Modul der
# Systemeinstellungen und sein Helfer schreiben, PAM, Bildschirmtastatur. Es wird nichts gestartet (der erste
# Teil blieb hängen, weil „plasmalogin --help“ den Dienst startet). Wegwerf-Container, ändert nichts.
set -u
zeige() { echo; echo "### $*"; }
pacman -Sy --noconfirm --needed plasma-login-manager man-db binutils > /dev/null 2>&1
dateien=$(pacman -Ql plasma-login-manager | awk '{print $2}')
zeige "Handbuchseiten"; grep -E '/man/' <<< "$dateien"
for m in $(grep -E '/man/man[0-9]/.*\.gz$' <<< "$dateien"); do
  zeige "Handbuch: $(basename "$m")"; zcat "$m" | sed -e 's/\\f[BIRP]//g' -e 's/\\-/-/g' -e 's/^\.\(TH\|SH\|TP\|PP\|B\|I\|IR\|BR\|RS\|RE\|nf\|fi\|IP\|br\|sp\)\b *//' | grep -vE '^\.\\"|^\s*$' | cut -c1-230 | head -230
done
zeige "PAM"; for f in /usr/lib/pam.d/plasmalogin /usr/lib/pam.d/plasmalogin-greeter /usr/lib/pam.d/plasmalogin-autologin; do echo "--- $f"; grep -vE '^\s*(#|$)' "$f"; done
echo "--- zum Vergleich /etc/pam.d/sddm (falls installiert)"; pacman -S --noconfirm --needed sddm > /dev/null 2>&1; grep -vE '^\s*(#|$)' /etc/pam.d/sddm 2> /dev/null || grep -vE '^\s*(#|$)' /usr/lib/pam.d/sddm 2> /dev/null
zeige "Startskript des Anmeldebildschirms"; cat /usr/bin/startplasma-login-wayland 2> /dev/null | head -40 || true; file /usr/bin/startplasma-login-wayland
zeige "Modul der Systemeinstellungen: Schlüssel und Pfade (Zeichenketten)"
strings -n 5 /usr/lib/qt6/plugins/plasma/kcms/systemsettings/kcm_plasmalogin.so | grep -iE 'plasmalogin|\.conf|wallpaper|Autologin|Relogin|Theme|Cursor|Font|Scale|kscreen|sync|/etc/|/var/lib|kwinoutput|kdeglobals|plasmarc|org\.kde\.' | grep -vE '^_Z|QML|qrc:|\.qml' | sort -u | head -90
zeige "Helfer mit Verwalterrechten: was er anfasst"
strings -n 5 /usr/lib/kf6/kauth/kcmplasmalogin_authhelper | grep -iE 'plasmalogin|\.conf|/etc/|/var/|\.config|kdeglobals|kscreen|kwin|cursor|wallpaper|plasmarc|fonts|save|sync|reset|chown|org\.kde\.' | grep -vE '^_Z' | sort -u | head -80
zeige "Polkit-Regel des Helfers"; grep -E '<action id|<description>|<allow_|<message>' /usr/share/polkit-1/actions/org.kde.kcontrol.kcmplasmalogin.policy | grep -vE 'xml:lang' | head -30
zeige "Anmeldebildschirm (Programm): Einstellungen, die er liest"
strings -n 5 /usr/lib/plasma-login-greeter | grep -iE 'plasmalogin|\.conf|wallpaper|/etc/|/var/|kdeglobals|plasmarc|ShowClock|Clock|Blur|keyboard|layout|session|Autologin|org\.kde\.' | grep -vE '^_Z|^qrc:|\.qml$' | sort -u | head -80
zeige "Hintergrund-Programm"; strings -n 5 /usr/bin/plasma-login-wallpaper | grep -iE 'plasmalogin|\.conf|wallpaper|/etc/|/var/|Image|plugin|org\.kde\.' | grep -vE '^_Z|^qrc:' | sort -u | head -50
zeige "Dienst (Programm): Einstellungsdateien und Abschnitte"
strings -n 4 /usr/bin/plasmalogin | grep -E 'plasmalogin\.conf|conf\.d|state\.conf|^\[?(Autologin|General|Users|Wayland|X11|Theme|Greeter)\]?$|^(User|Session|Relogin|MinimumUid|MaximumUid|HaltCommand|RebootCommand|Numlock|InputMethod|GreeterEnvironment|DisplayServer|CompositorCommand|SessionDir|SessionCommand|EnableHiDPI|RememberLastUser|RememberLastSession|HideUsers|HideShells|ReuseSession|DefaultPath|Namespaces)$' | sort -u | head -70
zeige "Bildschirmtastatur: Paket"; pacman -Si plasma-keyboard 2>&1 | grep -E '^(Name|Version|Description|Depends On|Installed Size)'; pacman -Sii plasma-login-manager 2> /dev/null | grep -E '^Required By|^Optional For'
zeige "Wer verlangt sddm, wer xorg-server (unter den Paketen von Arch)?"
echo "sddm:        $(pactree -s -r -d1 sddm 2> /dev/null | tail -n +2 | paste -sd' ')"
echo "xorg-server: $(pactree -s -r -d1 xorg-server 2> /dev/null | tail -n +2 | paste -sd' ' | cut -c1-600)"
echo "plasma-login-manager: $(pactree -s -r -d1 plasma-login-manager 2> /dev/null | tail -n +2 | paste -sd' ')"
