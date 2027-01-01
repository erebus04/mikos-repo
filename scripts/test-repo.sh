#!/usr/bin/env bash
# Prüft die veröffentlichte Paketquelle so, wie ein MikOS-Rechner sie benutzt: in einem frischen
# Arch-Linux-Container einbinden, alle Pakete laden und gegen die Datenbank prüfen, die
# Theme-Pakete vollständig installieren. Welche Quelle: $MIKOS_TAG (der Paketbau prüft so die
# Vorstufe "x86_64-vorstufe", bevor er sie nach "x86_64" übernimmt).
set -euo pipefail
: "${GITHUB_REPOSITORY:?}"
# shellcheck disable=SC1091
. "$(dirname "$(realpath "$0")")/lib-arch.sh"

printf '\n[mikos]\nSigLevel = Optional TrustAll\nServer = https://github.com/%s/releases/download/%s\n' \
  "$GITHUB_REPOSITORY" "$MIKOS_TAG" >> /etc/pacman.conf
pacman -Syu --noconfirm

echo "==> Pakete in der Quelle"
pacman -Sl mikos
mapfile -t all < <(pacman -Slq mikos)
(( ${#all[@]} )) || { echo "FEHLER: Die Paketquelle ist leer." >&2; exit 1; }

echo "==> Alle Pakete laden und Prüfsummen vergleichen"
pacman -Sddw --noconfirm "${all[@]}"

echo "==> mikos-desktop: Abhängigkeiten auflösbar, ohne Discover"
# Der Desktop nennt die Plasma-Pakete selbst (statt plasma-meta). Jeder Name muss es in den
# Paketquellen geben, und Discover darf über keinen Umweg hereinkommen.
if pacman -Si mikos-desktop > /dev/null 2>&1; then
  pacman -Sp --print-format '%n' mikos-desktop > /tmp/desktop-pakete.txt 2> /tmp/desktop-fehler.txt \
    || { cat /tmp/desktop-fehler.txt; echo "FEHLER: Die Abhängigkeiten von mikos-desktop lassen sich nicht auflösen." >&2; exit 1; }
  # sddm, mikos-sddm, xorg-server (seit dem 18.12.2026): Der Anmeldebildschirm ist der Plasma Login Manager, er
  # läuft unter Wayland – über keinen Umweg darf der alte Anmeldebildschirm oder der X-Server hereinkommen.
  for p in discover plasma-meta plasma-welcome sddm mikos-sddm xorg-server; do
    grep -qxF "$p" /tmp/desktop-pakete.txt && { echo "FEHLER: mikos-desktop zieht $p nach." >&2; exit 1; }
  done
  for p in plasma-desktop plasma-workspace kwin plasma-nm plasma-pa powerdevil bluedevil systemsettings xdg-desktop-portal-kde \
           plasma-login-manager fish fastfetch flatpak fuse2 mikos-cockpit; do
    grep -qxF "$p" /tmp/desktop-pakete.txt || pacman -Q "$p" > /dev/null 2>&1 || { echo "FEHLER: mikos-desktop bringt $p nicht mit." >&2; exit 1; }
  done
  echo "    $(wc -l < /tmp/desktop-pakete.txt) Pakete, Plasma und Plasma Login Manager dabei; Discover, plasma-meta, plasma-welcome, SDDM und X-Server nicht"
fi

echo "==> Lizenzen und Inhalt der Pakete"
# Jedes Paket mit eigenem Inhalt bringt seine Lizenz mit; die Themes dazu die Liste der
# MikOS-Änderungen. Geprüft wird die Paketdatei selbst (der Container lässt beim Installieren
# manche Ordner weg).
pkg_file() {  # <Paket> -> Pfad der geladenen Paketdatei
  pacman -Spdd "$1" | sed 's|.*/|/var/cache/pacman/pkg/|' | head -n 1
}
# Fremde Programme (pakete/ dieses Repos) stehen unter den gängigen Lizenzen, deren Text das
# Arch-Paket "licenses" mitbringt; bei ihnen genügt die Angabe im Paket.
# Eine Bauanleitung kann mehrere Pakete liefern (pkgname=('a' 'b')): die Namen aus den PKGBUILDs.
aur_dir="$(dirname "$(realpath "$0")")/../pakete"
aur_pkgs=" $(find "$aur_dir" -mindepth 1 -maxdepth 1 -type d -printf '%f ') $(sed -nE "s/^pkgname=\((.*)\)[[:space:]]*$/\1/p" "$aur_dir"/*/PKGBUILD | tr -d "'\"" | tr '\n' ' ') "
for p in "${all[@]}"; do
  case "$p" in mikos-desktop|mikos-boot) continue ;; esac     # Meta-Pakete ohne Dateien
  if [[ "$aur_pkgs" == *" $p "* ]]; then
    lic="$(pacman -Si "$p" | awk -F': ' '/^Licenses/ {print $2}')"
    [[ -n "$lic" && "$lic" != None ]] || { echo "FEHLER: $p (pakete/) nennt keine Lizenz." >&2; exit 1; }
    printf '    %-24s %-34s (fremdes Programm, pakete/README.md)\n' "$p" "$lic"
    continue
  fi
  f="$(pkg_file "$p")"
  bsdtar -tf "$f" > /tmp/files.txt
  grep -qx "usr/share/licenses/$p/LICENSE" /tmp/files.txt \
    || { echo "FEHLER: $p enthält keine Lizenzdatei (usr/share/licenses/$p/LICENSE)." >&2; exit 1; }
  printf '    %-24s %-34s Lizenzdateien: %s\n' "$p" "$(pacman -Si "$p" | awk -F': ' '/^Licenses/ {print $2}')" \
    "$(grep -c "^usr/share/licenses/$p/." /tmp/files.txt)"
done
# Der Anmeldebildschirm: seit dem 18.12.2026 der Plasma Login Manager von KDE (davor SDDM mit eigenem Theme im Paket
# mikos-sddm). Das alte Paket gehört nicht mehr in die Paketquelle; das Werkzeug für den Hintergrund steckt jetzt in
# mikos-settings, ausführbar und mit seiner Polkit-Regel.
! printf '%s\n' "${all[@]}" | grep -x mikos-sddm > /dev/null || { echo "FEHLER: mikos-sddm ist noch in der Paketquelle." >&2; exit 1; }
if printf '%s\n' "${all[@]}" | grep -x mikos-settings > /dev/null; then
  einst="$(pkg_file mikos-settings)"
  bsdtar -tvf "$einst" | grep -E '^-rwxr-xr-x .* usr/lib/mikos/anmeldung-hintergrund$' > /dev/null \
    || { echo "FEHLER: mikos-settings bringt das Werkzeug anmeldung-hintergrund nicht ausführbar mit." >&2; exit 1; }
  bsdtar -xOf "$einst" usr/share/polkit-1/actions/org.mikos.anmeldung-hintergrund.policy \
    | grep -F '<annotate key="org.freedesktop.policykit.exec.path">/usr/lib/mikos/anmeldung-hintergrund</annotate>' > /dev/null \
    || { echo "FEHLER: mikos-settings bringt das Werkzeug ohne passende Polkit-Regel." >&2; exit 1; }
  bsdtar -xOf "$einst" usr/share/mikos/defaults.conf | grep -x 'LOGIN_BACKGROUND_TOOL="/usr/lib/mikos/anmeldung-hintergrund"' > /dev/null \
    || { echo "FEHLER: Die Vorgaben nennen das Werkzeug für den Anmelde-Hintergrund nicht." >&2; exit 1; }
  ! bsdtar -tf "$einst" | grep -E '^(etc/plasmalogin\.conf|usr/share/sddm/|etc/sddm\.conf\.d/)' > /dev/null \
    || { echo "FEHLER: mikos-settings enthält Einstellungen des Anmeldebildschirms – die gehören dem Benutzer oder KDE." >&2; exit 1; }
  echo "    mikos-settings: Werkzeug für den Anmelde-Hintergrund mit Polkit-Regel; mikos-sddm ist nicht mehr dabei"
  # Das Werkzeug wirklich laufen lassen – hier als root in einem frischen Container, mit den echten Pfaden:
  # Bild übernehmen (Eintrag in /etc/plasmalogin.conf, für alle lesbar), Unsinn abweisen, zurücksetzen.
  if [[ ! -e /etc/plasmalogin.conf && ! -e /var/lib/mikos/anmeldung ]]; then
    pacman -S --noconfirm --needed kconfig > /dev/null
    bsdtar -xOf "$einst" usr/lib/mikos/anmeldung-hintergrund > /tmp/anmeldung-hintergrund
    bsdtar -xOf "$einst" usr/share/wallpapers/MikOS-Nordlicht/contents/images/3440x1440.png > /tmp/anmeldung-bild.png
    echo "kein Bild" > /tmp/anmeldung-falsch.png
    printf '[Autologin]\nUser=probe\n' > /etc/plasmalogin.conf
    # (ohne cmp: Das Paket diffutils fehlt in diesem Container – daran scheiterte der erste Lauf, 50255442516)
    selbes() { [[ $(sha256sum < "$1") == "$(sha256sum < "$2")" ]]; }
    bash /tmp/anmeldung-hintergrund setzen /tmp/anmeldung-bild.png > /dev/null \
      && grep -qxF '[Greeter][Wallpaper][org.kde.image][General]' /etc/plasmalogin.conf \
      && grep -qxF 'Image=file:///var/lib/mikos/anmeldung/hintergrund.png' /etc/plasmalogin.conf \
      && grep -qxF 'User=probe' /etc/plasmalogin.conf && [[ $(stat -c %a /etc/plasmalogin.conf) == 644 ]] \
      && selbes /var/lib/mikos/anmeldung/hintergrund.png /tmp/anmeldung-bild.png \
      && [[ $(stat -c '%a %U' /var/lib/mikos/anmeldung/hintergrund.png) == "644 root" ]] \
      && ! bash /tmp/anmeldung-hintergrund setzen /tmp/anmeldung-falsch.png > /dev/null 2>&1 \
      && selbes /var/lib/mikos/anmeldung/hintergrund.png /tmp/anmeldung-bild.png \
      && bash /tmp/anmeldung-hintergrund zuruecksetzen && ! grep -q '^Image=' /etc/plasmalogin.conf \
      && grep -qxF 'User=probe' /etc/plasmalogin.conf && [[ -z $(ls /var/lib/mikos/anmeldung) ]] \
      || { cat /etc/plasmalogin.conf 2> /dev/null; echo "FEHLER: anmeldung-hintergrund setzt den Hintergrund nicht wie erwartet." >&2; exit 1; }
    rm -rf /etc/plasmalogin.conf /var/lib/mikos/anmeldung /tmp/anmeldung-hintergrund /tmp/anmeldung-bild.png /tmp/anmeldung-falsch.png
    echo "    mikos-settings: Hintergrund übernehmen, Unsinn abweisen, zurücksetzen"
  fi
fi

echo "==> Theme-Pakete installieren"
pacman -S --noconfirm --needed mikos-stil breeze-gtk kde-gtk-config
for p in /usr/share/themes/Breeze/gtk-3.0/gtk.css /usr/share/themes/Breeze/gtk-4.0/gtk.css /usr/share/plasma/desktoptheme/MikOS/metadata.json \
         /usr/lib/qt6/plugins/kf6/kded/gtkconfig.so \
         /usr/share/plasma/desktoptheme/default/metadata.json; do
  [[ -e "$p" ]] || { echo "FEHLER: $p fehlt nach der Installation." >&2; exit 1; }
done
# Plasma-Stil MikOS (seit 15.12.2026, statt Colloid): heißt MikOS, bringt nur die deckenden Flächen mit (Leiste,
# Dialoge, Kurzinfo – jeweils auch für die Lage mit Unschärfe), keine eigenen Farben und keine Symbole; die Flächen
# tragen die Farbe des Farbschemas und sind nicht die durchscheinenden von Breeze. Colloid und Kvantum sind weg.
s=/usr/share/plasma/desktoptheme/MikOS
grep -q '"Id": "MikOS"' "$s/metadata.json" || { echo "FEHLER: Der Plasma-Stil heißt nicht MikOS." >&2; exit 1; }
grep -qx 'enabled=false' "$s/plasmarc" || { echo "FEHLER: Der Plasma-Stil schaltet die angepasste Deckkraft nicht ab." >&2; exit 1; }
gleich() { sha256sum < "$1" | cut -d' ' -f1; }   # (cmp und diff gibt es in diesem Container nicht)
for f in widgets/panel-background dialogs/background widgets/tooltip; do
  for lage in "" translucent/ solid/; do
    [[ -s $s/$lage$f.svgz ]] || { echo "FEHLER: Plasma-Stil MikOS: $lage$f.svgz fehlt." >&2; exit 1; }
  done
  zcat "$s/$f.svgz" | grep 'ColorScheme-Background' > /dev/null || { echo "FEHLER: $f folgt dem Farbschema nicht." >&2; exit 1; }
  [[ $(gleich "$s/$f.svgz") == "$(gleich "$s/translucent/$f.svgz")" ]] || { echo "FEHLER: $f: mit Unschärfe wäre die Fläche eine andere." >&2; exit 1; }
  [[ $(gleich "$s/$f.svgz") != "$(gleich /usr/share/plasma/desktoptheme/default/translucent/$f.svgz)" ]] || { echo "FEHLER: $f ist die durchscheinende Fläche von Breeze." >&2; exit 1; }
  # die deckende Fläche enthält keine halb durchsichtigen Teile (Breeze durchscheinend: 0.85)
  ! zcat "$s/$f.svgz" | grep 'opacity:0\.85\|opacity:0\.5[^0-9]' > /dev/null || { echo "FEHLER: $f hat durchscheinende Teile." >&2; exit 1; }
done
[[ ! -e $s/colors && ! -d $s/icons ]] || { echo "FEHLER: Der Plasma-Stil MikOS bringt eigene Farben oder Symbole mit." >&2; exit 1; }
for weg in /usr/share/themes/Colloid-Dark-Nord /usr/share/themes/Colloid-Light-Nord /usr/share/Kvantum/ColloidNord /usr/share/plasma/desktoptheme/Colloid-dark-nord /usr/share/color-schemes/ColloidDarkNord.colors /usr/share/aurorae/themes/Colloid-dark-nord; do
  [[ ! -e $weg ]] || { echo "FEHLER: $weg ist noch da (Colloid sollte abgelöst sein)." >&2; exit 1; }
done
for alt in mikos-theme-kde mikos-theme-gtk mikos-icons; do
  ! pacman -Si "$alt" > /dev/null 2>&1 || { echo "FEHLER: $alt liegt noch in der Paketquelle." >&2; exit 1; }
done
echo "    Plasma-Stil MikOS: $(find "$s" -name '*.svgz' | wc -l) Flächen aus libplasma $(pacman -Q libplasma | cut -d' ' -f2), deckend, ohne eigene Farben"
# Eigenes Symbol-Thema und Mauszeiger (mikos-symbole, seit 15.12.2026): beide Themen da, erben von Breeze,
# kein Verweis ins Leere; die Linien folgen dem Farbschema; KDE findet die eigenen Symbole unter den Namen,
# nach denen Plasma fragt, und die geerbten bei Breeze; die Zeiger lassen sich mit libXcursor laden.
pacman -S --noconfirm --needed mikos-symbole kiconthemes libxcursor python > /tmp/sym.log 2>&1 || { tail -n 20 /tmp/sym.log; echo "FEHLER: mikos-symbole lässt sich nicht installieren." >&2; exit 1; }
for t in MikOS-Dark MikOS-Light; do
  d=/usr/share/icons/$t
  grep -qx "Name=$t" "$d/index.theme" || { echo "FEHLER: $d/index.theme fehlt." >&2; exit 1; }
  grep -qx "FollowsColorScheme=true" "$d/index.theme" || { echo "FEHLER: $t folgt dem Farbschema nicht." >&2; exit 1; }
  for parent in $(sed -n 's/^Inherits=//p' "$d/index.theme" | tr ',' ' '); do
    [[ -f /usr/share/icons/$parent/index.theme ]] || { echo "FEHLER: $t erbt von $parent, das nicht installiert ist." >&2; exit 1; }
    [[ $parent != Colloid* ]] || { echo "FEHLER: $t erbt noch von Colloid." >&2; exit 1; }
  done
  for dir in $(sed -n 's/^Directories=//p' "$d/index.theme" | tr ',' ' '); do
    [[ -d $d/$dir ]] || { echo "FEHLER: $t nennt den Ordner $dir, den es nicht gibt." >&2; exit 1; }
  done
  for f in scalable/places/folder scalable/places/user-home scalable/places/folder-documents scalable/places/folder-download scalable/places/user-trash-full \
           scalable/places/folder-mikos-3ddruck scalable/places/folder-mikos-rechnung-rot scalable/apps/helium-browser scalable/apps/utilities-terminal \
           scalable/apps/org.kde.dolphin scalable/apps/systemsettings scalable/devices/computer scalable/devices/drive-removable-media-usb \
           scalable/mimetypes/text-plain scalable/mimetypes/application-pdf scalable/mimetypes/image-png scalable/mimetypes/application-x-shellscript \
           scalable/emblems/emblem-symbolic-link scalable/status/dialog-warning symbolic/status/battery-050-charging symbolic/status/battery-100-profile-powersave \
           symbolic/status/network-wireless-connected-75 symbolic/status/audio-volume-muted-symbolic symbolic/status/notification-inactive \
           symbolic/actions/edit-copy symbolic/actions/go-previous-symbolic symbolic/actions/application-menu symbolic/categories/preferences-desktop-display; do
    [[ -s $d/$f.svg ]] || { echo "FEHLER: $t: Symbol $f fehlt." >&2; exit 1; }
  done
done
lose=$(find /usr/share/icons/MikOS-Dark /usr/share/icons/MikOS-Light /usr/share/icons/MikOS-Schnee /usr/share/icons/MikOS-Nacht -xtype l | head -n 3)
[[ -z $lose ]] || { echo "FEHLER: Verweise ins Leere: $lose" >&2; exit 1; }
# hell und dunkel unterscheiden sich in der eingetragenen Textfarbe (für Programme, die das Farbschema nicht ersetzen)
grep -q 'ColorScheme-Text { color: #ECEFF4; }' /usr/share/icons/MikOS-Dark/symbolic/actions/edit-copy.svg \
  && grep -q 'ColorScheme-Text { color: #2E3440; }' /usr/share/icons/MikOS-Light/symbolic/actions/edit-copy.svg \
  || { echo "FEHLER: Die Linien-Symbole tragen nicht die Farben ihres Themas." >&2; exit 1; }
[[ ! -f /usr/share/plasma/look-and-feel/org.mikos.desktop/contents/defaults ]] || grep -q '^Theme=MikOS-Dark$' /usr/share/plasma/look-and-feel/org.mikos.desktop/contents/defaults \
  || echo "    Hinweis: Das Global Theme nennt MikOS-Dark (noch) nicht – mikos-settings ist älter als mikos-symbole."
echo "    mikos-symbole: $(find /usr/share/icons/MikOS-Dark/scalable /usr/share/icons/MikOS-Dark/symbolic -type f | wc -l) Symbole, $(find /usr/share/icons/MikOS-Dark/scalable /usr/share/icons/MikOS-Dark/symbolic -type l | wc -l) Verweise"
if command -v kiconfinder6 > /dev/null; then
  install -d /tmp/symcfg
  printf '[Icons]\nTheme=MikOS-Dark\n' > /tmp/symcfg/kdeglobals
  finde() { XDG_CONFIG_HOME=/tmp/symcfg QT_QPA_PLATFORM=offscreen kiconfinder6 "$1" 2> /dev/null | head -n 1; }
  geerbt=$(finde draw-brush)
  if [[ $geerbt == /usr/share/icons/* ]]; then
    for n in folder user-home folder-documents user-trash utilities-terminal kate helium-browser computer folder-mikos-3ddruck \
             edit-copy edit-copy-symbolic go-previous document-save configure application-menu-symbolic view-refresh window-close \
             battery-080 battery-040-charging battery-100-charging-profile-balanced network-wireless-connected-50 network-wireless-80-locked network-wired-activated \
             audio-volume-high audio-volume-muted-symbolic notification-inactive klipper-symbolic network-bluetooth-activated \
             text-plain application-pdf image-jpeg application-zip text-x-python application-x-shellscript application-vnd.appimage \
             dialog-warning dialog-information emblem-symbolic-link drive-removable-media-usb preferences-desktop-display; do
      [[ $(finde "$n") == /usr/share/icons/MikOS-Dark/* ]] || { echo "FEHLER: KDE findet „$n“ nicht im Thema MikOS-Dark, sondern: $(finde "$n")" >&2; exit 1; }
    done
    [[ $geerbt == /usr/share/icons/breeze* ]] || { echo "FEHLER: draw-brush sollte von Breeze geerbt sein: $geerbt" >&2; exit 1; }
    echo "    KDE (kiconfinder6): 38 Namen aus Leiste, Menüs, Dateitypen und Geräten kommen aus MikOS-Dark; geerbt z. B. draw-brush aus ${geerbt#/usr/share/icons/}"
    # Ergänzung vom 16.12.2026: Was ein installiertes MikOS sichtbar abfragt, kommt aus MikOS-Dark, und
    # verschiedene Themen zeigen verschiedene Zeichen (vorher teilten sich z. B. CUPS und Druckeinstellungen eines).
    for n in cups system-config-printer preferences-devices-printer preferences-security preferences-security-firewall preferences-desktop-locale \
             preferences-online-accounts applications-internet preferences-desktop preferences-desktop-theme-global preferences-desktop-keyboard-shortcut \
             preferences-desktop-user-password preferences-system-users kwrite hwinfo kmenuedit tools-report-bug org.freecad.FreeCAD \
             org.onlyoffice.desktopeditors com.orcaslicer.OrcaSlicer start-here-kde memory video-display folder-root applications-games-board \
             format-text-bold view-pages-single object-rotate-left sidebar-collapse-left device-notifier rating-half folder-music-symbolic value-increase; do
      [[ $(finde "$n") == /usr/share/icons/MikOS-Dark/* ]] || { echo "FEHLER: KDE findet „$n“ nicht im Thema MikOS-Dark, sondern: $(finde "$n")" >&2; exit 1; }
    done
    ziel() { readlink -f "$(finde "$1")"; }
    for paar in "cups system-config-printer" "preferences-security network-vpn" "preferences-desktop-locale applications-internet" "kwrite kate" \
                "memory cpu" "video-display tv" "preferences-desktop-user-password object-locked" "applications-all preferences-desktop-icons"; do
      read -r eins zwei <<< "$paar"
      [[ $(ziel "$eins") != "$(ziel "$zwei")" ]] || { echo "FEHLER: $eins und $zwei zeigen dasselbe Symbol ($(ziel "$eins"))." >&2; exit 1; }
    done
    echo "    Ergänzung (Teil 1 und 2): 34 weitere Namen aus MikOS-Dark, 8 früher geteilte Zeichen sind jetzt verschieden"
  else
    echo "    Hinweis: kiconfinder6 antwortet hier nicht mit Pfaden (${geerbt:-leer}) – Suche über KDE nicht geprüft."
  fi
fi
for t in MikOS-Schnee MikOS-Nacht; do
  d=/usr/share/icons/$t
  grep -q '^Inherits=breeze_cursors$' "$d/index.theme" || { echo "FEHLER: $t: index.theme fehlt oder erbt nicht von breeze_cursors." >&2; exit 1; }
  [[ -f /usr/share/icons/breeze_cursors/index.theme ]] || { echo "FEHLER: breeze_cursors (Paket breeze) ist nicht installiert." >&2; exit 1; }
  for c in default left_ptr pointer hand2 text xterm wait watch progress size_hor size_ver size_bdiag size_fdiag not-allowed crosshair openhand closedhand help fleur; do
    [[ -s $d/cursors/$c ]] || { echo "FEHLER: $t: der Zeiger $c fehlt." >&2; exit 1; }
  done
done
# Laden wie ein Programm: libXcursor sucht den Zeiger über den Namen des Themas, in zwei Größen; "wait" ist bewegt
XCURSOR_PATH=/usr/share/icons python - <<'PY' || { echo "FEHLER: libXcursor lädt die MikOS-Zeiger nicht." >&2; exit 1; }
import ctypes, sys
x = ctypes.CDLL("libXcursor.so.1")
class Bild(ctypes.Structure):
    _fields_ = [("version", ctypes.c_uint), ("size", ctypes.c_uint), ("width", ctypes.c_uint), ("height", ctypes.c_uint),
                ("xhot", ctypes.c_uint), ("yhot", ctypes.c_uint), ("delay", ctypes.c_uint), ("pixels", ctypes.c_void_p)]
class Bilder(ctypes.Structure):
    _fields_ = [("nimage", ctypes.c_int), ("images", ctypes.POINTER(ctypes.POINTER(Bild))), ("name", ctypes.c_char_p)]
x.XcursorLibraryLoadImages.restype = ctypes.POINTER(Bilder)
x.XcursorLibraryLoadImages.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_int]
for thema in (b"MikOS-Schnee", b"MikOS-Nacht"):
    for name, groesse, bewegt in ((b"left_ptr", 24, False), (b"pointer", 48, False), (b"xterm", 36, False), (b"watch", 24, True), (b"grabbing", 96, False)):
        b = x.XcursorLibraryLoadImages(name, thema, groesse)
        if not b or b.contents.nimage < 1:
            sys.exit(f"{thema.decode()}: {name.decode()} in {groesse} lässt sich nicht laden")
        erstes = b.contents.images[0].contents
        if erstes.size != groesse or (b.contents.nimage > 1) != bewegt or erstes.xhot >= erstes.width:
            sys.exit(f"{thema.decode()}: {name.decode()} in {groesse}: Größe {erstes.size}, {b.contents.nimage} Bilder")
print("    Mauszeiger: MikOS-Schnee und MikOS-Nacht laden über libXcursor (Pfeil, Hand, Text, bewegter Ring, greifende Hand)")
PY
for f in /usr/share/mikos/defaults.conf /usr/share/plasma/look-and-feel/org.mikos.desktop/contents/defaults; do
  [[ ! -f $f ]] || grep -q 'MikOS-Schnee' "$f" || echo "    Hinweis: $f nennt MikOS-Schnee (noch) nicht – mikos-settings ist älter als die Zeiger."
done
# GTK (seit 15.12.2026 Breeze statt Colloid): Breeze nimmt die Farben auf, die kde-gtk-config aus dem
# Farbschema schreibt – dafür muss das Theme sie über die Namen *_breeze beziehen, und das kded-Modul muss
# die Zeile schreiben können, die sie einbindet. Die helle Darstellung braucht dann nur noch ihre Symbole.
grep -q '@define-color theme_bg_color_breeze' /usr/share/themes/Breeze/gtk-3.0/gtk.css \
  && grep -q '@define-color theme_bg_color_breeze' /usr/share/themes/Breeze/gtk-4.0/gtk.css \
  || { echo "FEHLER: Breeze-GTK definiert seine Farben nicht mehr über theme_bg_color_breeze." >&2; exit 1; }
grep -qa "@import 'colors.css';" /usr/lib/qt6/plugins/kf6/kded/gtkconfig.so \
  || { echo "FEHLER: kde-gtk-config bindet colors.css nicht mehr ein (gtkconfig.so)." >&2; exit 1; }
[[ -e /usr/share/icons/MikOS-Light/index.theme ]] || { echo "FEHLER: Symbole der hellen Darstellung fehlen." >&2; exit 1; }
echo "    GTK: Breeze $(pacman -Q breeze-gtk | cut -d' ' -f2) folgt dem Farbschema über kde-gtk-config $(pacman -Q kde-gtk-config | cut -d' ' -f2)"
echo "==> Systemkennung: Hook von mikos-settings"
# mikos-settings ohne seine (großen) Abhängigkeiten installieren: Der Hook muss MikOS eintragen,
# und er muss es wieder tun, nachdem ein Update von "filesystem" die Kennung zurückgesetzt hat.
pacman -S --noconfirm --needed fastfetch
pacman -Sdd --noconfirm mikos-settings
# Vorgaben seit dem 15.12.2026: eigene Farbschemas, Plasma-Stil MikOS, Anwendungsstil Breeze, kein Kvantum.
# Jeder Name, den Vorgaben und Global Theme nennen, ist auch installiert; hell und dunkel tragen die MikOS-Farben.
(
  . /usr/share/mikos/defaults.conf
  lnf=/usr/share/plasma/look-and-feel/org.mikos.desktop/contents/defaults
  [[ $COLOR_SCHEME == MikOSDark && $LIGHT_COLOR_SCHEME == MikOSLight && $PLASMA_THEME == MikOS && $LIGHT_PLASMA_THEME == MikOS && $WIDGET_STYLE == Breeze \
     && $GTK_THEME == Breeze && $LIGHT_GTK_THEME == Breeze ]] \
    || { echo "FEHLER: Die Vorgaben nennen nicht die eigenen Farbschemas, den Plasma-Stil MikOS und Breeze." >&2; exit 1; }
  [[ -z ${KVANTUM_THEME:-}${KVANTUM_DIR:-}${LIGHT_KVANTUM_THEME:-} ]] || { echo "FEHLER: Die Vorgaben nennen noch ein Kvantum-Theme." >&2; exit 1; }
  ! grep -qi 'colloid\|kvantum\|aurorae' "$lnf" || { echo "FEHLER: Das Global Theme nennt noch Colloid, Kvantum oder Aurorae." >&2; exit 1; }
  for v in "ColorScheme=$COLOR_SCHEME" "name=$PLASMA_THEME" "widgetStyle=$WIDGET_STYLE" "library=$DECORATION_LIBRARY" "theme=$DECORATION_THEME"; do
    grep -qxF "$v" "$lnf" || { echo "FEHLER: Das Global Theme nennt $v nicht." >&2; exit 1; }
  done
  for c in "$COLOR_SCHEME" "$LIGHT_COLOR_SCHEME"; do
    f=/usr/share/color-schemes/$c.colors
    grep -qxF "ColorScheme=$c" "$f" || { echo "FEHLER: Farbschema $c fehlt oder heißt innen anders." >&2; exit 1; }
    for abschnitt in Button Complementary Header 'Header][Inactive' Selection Tooltip View Window; do
      grep -qxF "[Colors:$abschnitt]" "$f" || { echo "FEHLER: $c: Abschnitt $abschnitt fehlt." >&2; exit 1; }
    done
    grep -qxF '[WM]' "$f" || { echo "FEHLER: $c: Farben der Titelleiste fehlen." >&2; exit 1; }
  done
  # Fensterfarbe und Akzent wie in den Vorgaben (WINDOW_COLOR #242932, Eisblau; hell: MikOS-Blau)
  awk '/^\[Colors:Window\]/{w=1;next} /^\[/{w=0} w&&/^BackgroundNormal=36,41,50$/{ok=1} END{exit !ok}' /usr/share/color-schemes/MikOSDark.colors \
    && awk '/^\[Colors:Selection\]/{w=1;next} /^\[/{w=0} w&&/^BackgroundNormal=108,180,238$/{ok=1} END{exit !ok}' /usr/share/color-schemes/MikOSDark.colors \
    && awk '/^\[Colors:Selection\]/{w=1;next} /^\[/{w=0} w&&/^BackgroundNormal=63,111,181$/{ok=1} END{exit !ok}' /usr/share/color-schemes/MikOSLight.colors \
    || { echo "FEHLER: Die Farbschemas tragen nicht die Farben der Vorgaben." >&2; exit 1; }
  [[ -d /usr/share/plasma/desktoptheme/$PLASMA_THEME ]] || { echo "FEHLER: Plasma-Stil $PLASMA_THEME ist nicht installiert." >&2; exit 1; }
  [[ ! -e /usr/share/color-schemes/MikOSNord.colors ]] || { echo "FEHLER: Das alte Farbschema MikOSNord liegt noch bei." >&2; exit 1; }
  echo "    Vorgaben: Farbschemas $COLOR_SCHEME/$LIGHT_COLOR_SCHEME, Plasma-Stil $PLASMA_THEME, Anwendungsstil $WIDGET_STYLE, Fensterrahmen $DECORATION_THEME; kein Kvantum"
) || exit 1
grep -qx 'NAME="MikOS"' /etc/os-release || { echo "FEHLER: Hook hat MikOS nicht eingetragen:" >&2; cat /etc/os-release >&2; exit 1; }
pacman -S --noconfirm filesystem
grep -qx 'NAME="MikOS"' /etc/os-release || { echo "FEHLER: Nach dem Update von filesystem steht MikOS nicht mehr in os-release:" >&2; cat /etc/os-release >&2; exit 1; }
grep -qx 'ID=mikos' /etc/os-release && grep -q '^ID_LIKE=.*arch' /etc/os-release || { echo "FEHLER: ID/ID_LIKE stimmen nicht" >&2; exit 1; }
cat /etc/os-release
echo "==> Startmenü: Entwicklerwerkzeuge ausgeblendet (Hook von mikos-settings)"
# qt6-tools bringt Assistant, Designer, Linguist und D-Bus Viewer mit; nach der Installation müssen sie
# NoDisplay=true tragen, ohne dass ihre Aktionen oder anderen Abschnitte leiden.
pacman -S --noconfirm --needed qt6-tools > /dev/null
for n in assistant designer linguist qdbusviewer; do
  f=/usr/share/applications/$n.desktop
  [[ -f $f ]] || { echo "    Hinweis: $f gibt es nicht (mehr)"; continue; }
  awk '/^\[Desktop Entry\]/{h=1;next} /^\[/{h=0} h&&/^NoDisplay=true$/{ok=1} END{exit !ok}' "$f" \
    || { echo "FEHLER: $n ist im Startmenü nicht ausgeblendet." >&2; cat "$f" >&2; exit 1; }
  [[ $(grep -c '^\[Desktop Entry\]' "$f") == 1 ]] || { echo "FEHLER: $f ist beschädigt." >&2; exit 1; }
done
echo "    Qt Assistant, Designer, Linguist, D-Bus Viewer: im Startmenü ausgeblendet"
echo "--- Terminal-Begrüßung:"
[[ -f /etc/xdg/fastfetch/config.jsonc ]] || { echo "FEHLER: fastfetch-Einstellung fehlt" >&2; exit 1; }
# Ohne --structure: geprüft wird, was jemand sieht, der einfach "fastfetch" eingibt. (Mit einer
# Einstellungsdatei zeigt fastfetch nur die Zeilen, die darin unter "modules" stehen.)
fastfetch --pipe | tee /tmp/ff.txt
grep -q '^.*OS: MikOS' /tmp/ff.txt || { echo "FEHLER: fastfetch zeigt die Zeile 'OS: MikOS' nicht" >&2; exit 1; }
grep -q 'Kernel: ' /tmp/ff.txt || { echo "FEHLER: fastfetch zeigt keine Systemangaben (Zeile 'Kernel' fehlt)" >&2; exit 1; }
# fish: Die Begrüßung ist fastfetch (vendor_conf.d von mikos-settings), abschaltbar über fish_greeting
pacman -S --noconfirm --needed fish > /dev/null
[[ -f /usr/share/fish/vendor_conf.d/mikos.fish ]] || { echo "FEHLER: fish-Begrüßung von MikOS fehlt" >&2; exit 1; }
HOME=/tmp/fish-home fish -i -c 'fish_greeting' > /tmp/fish.txt 2>&1 || true
grep -q 'OS: MikOS' /tmp/fish.txt || { cat /tmp/fish.txt; echo "FEHLER: die fish-Begrüßung zeigt fastfetch nicht" >&2; exit 1; }
[[ -z $(HOME=/tmp/fish-home fish -i -c 'set -g fish_greeting ""; fish_greeting' 2>&1) ]] || { echo "FEHLER: fish_greeting \"\" schaltet die Begrüßung nicht ab" >&2; exit 1; }
[[ $(HOME=/tmp/fish-home fish -i -c 'set -g fish_greeting Hallo; fish_greeting' 2>&1) == Hallo ]] || { echo "FEHLER: eigener Begrüßungstext kommt nicht an" >&2; exit 1; }
echo "    fish: Begrüßung mit fastfetch, abschaltbar und ersetzbar über fish_greeting"
grep -q 'MikOS' /tmp/ff.txt || { echo "FEHLER: fastfetch nennt MikOS nicht" >&2; exit 1; }
grep -q '/____________' /tmp/ff.txt || { echo "FEHLER: fastfetch zeigt das MikOS-Logo nicht" >&2; exit 1; }
# Bis auf das Logo soll die Begrüßung aussehen wie bei CachyOS. CachyOS hat keine eigene
# Einstellung; Maßstab ist deshalb fastfetch ohne Einstellung mit dem eingebauten CachyOS-Logo:
# dieselben Zeilen in derselben Reihenfolge, dieselben Farben für Titel und Schlüssel.
# Über ein Pseudo-Terminal (script), damit fastfetch sich verhält wie in einer Konsole: Ein Logo
# aus einer Datei setzt es mit Cursor-Befehlen neben den Text, und ohne Terminal bricht es danach ab.
ff_lauf() { { timeout 60 script -qec "$1" /dev/null 2>/dev/null || true; } | tr -d '\r'; }
ff_mikos=$(ff_lauf "fastfetch")
ff_cachy=$(ff_lauf "fastfetch --config none --logo cachyos")
ff_zeigen() {  # die Zeilen mit Titel und "OS", Farbcodes sichtbar
  echo "--- fastfetch mit MikOS-Einstellung:"; { grep -a -m2 -e "$(id -un)" -e 'OS' <<<"$ff_mikos" || true; } | cat -v | cut -c1-300
  echo "--- fastfetch mit CachyOS-Logo:"; { grep -a -m2 -e "$(id -un)" -e 'OS' <<<"$ff_cachy" || true; } | cat -v | cut -c1-300
}
# Farbcode unmittelbar vor einem Wort (erste Zeile, in der es vorkommt), lesbar gemacht
ff_farbe() { { grep -a -m1 -- "$2" <<<"$1" || true; } | sed "s/$2.*//" | { grep -ao $'\e\\[[0-9;]*m' || true; } | tail -n 1 | cat -v; }
# Namen der Zeilen: was vor dem ersten Doppelpunkt steht, ohne Farbcodes und ohne Logo davor
ff_zeilen() { sed -E $'s/\e\\[[0-9;]*[A-Za-z]//g' <<<"$1" | { grep -aoE '[A-Za-z][A-Za-z0-9 ()/._-]*: ' || true; } | sed -E 's/ *\(.*\)//; s/: $//' | tr '\n' ',' ; }
for wort in "$(id -un)" "OS"; do
  a=$(ff_farbe "$ff_mikos" "$wort"); b=$(ff_farbe "$ff_cachy" "$wort")
  echo "    Farbe vor \"$wort\": MikOS $a, CachyOS $b"
  [[ -n $a && $a == "$b" ]] || { ff_zeigen; echo "FEHLER: fastfetch färbt \"$wort\" anders als bei CachyOS" >&2; exit 1; }
done
a=$(ff_zeilen "$ff_mikos"); b=$(ff_zeilen "$ff_cachy")
echo "    Zeilen: $a"
[[ -n $a && $a == "$b" ]] || { ff_zeigen; echo "FEHLER: fastfetch zeigt andere Zeilen als bei CachyOS: $b" >&2; exit 1; }

# ---------------------------------------------------------------------------------------------
# Übersetzte Pakete müssen zu den Bibliotheken eines MikOS-Rechners passen: Der Container ist ein
# reines Arch Linux wie MikOS; die Pakete werden samt Abhängigkeiten installiert.
fail() { echo "FEHLER: $*" >&2; exit 1; }
has_pkg() { pacman -Si "$1" >/dev/null 2>&1; }
pacman -S --noconfirm --needed binutils file > /dev/null

# Programme ohne Bildschirm laden: alle Bibliotheken und Symbole da? (Kein Ladefehler; dass sie ohne
# Bildschirm oder Rechte mit einer Meldung enden, ist in Ordnung.)
loads() {  # <Programm> [Argumente]
  local out
  out="$(LD_BIND_NOW=1 timeout 20 "$@" 2>&1 < /dev/null || true)"
  if grep -qiE 'symbol lookup error|error while loading shared libraries|version .* not found|cannot execute' <<< "$out"; then
    head -n 5 <<< "$out"; fail "$1 lässt sich nicht laden."
  fi
}

if has_pkg limine-mkinitcpio-hook; then
  echo "==> Limine-Werkzeuge (aus dem AUR)"
  pacman -S --noconfirm --needed limine-mkinitcpio-hook limine-snapper-sync > /tmp/limine.log 2>&1 \
    || { tail -n 30 /tmp/limine.log; fail "Die Limine-Werkzeuge lassen sich nicht installieren."; }
  for f in /usr/bin/limine-mkinitcpio /usr/bin/limine-update /usr/bin/limine-entry-tool \
           /usr/lib/limine/limine-entry-tool /usr/lib/limine/limine-snapper-sync /etc/limine-entry-tool.conf; do
    [[ -e "$f" ]] || fail "$f fehlt nach der Installation."
  done
  # Die Einstellungen: /etc/limine-entry-tool.conf aus dem Paket; /etc/default/limine (überschreibt
  # sie) legt erst der Installer bzw. mikos-apply an.
  echo "    /etc/limine-entry-tool.conf:"
  grep -E '^[A-Z_]+(\[[a-z]+\])?\+?=' /etc/limine-entry-tool.conf | sed 's/^/      /'
  [[ -e /etc/default/limine ]] && { echo "    /etc/default/limine:"; sed 's/^/      /' /etc/default/limine; }
  for f in /usr/lib/limine/limine-entry-tool /usr/lib/limine/limine-snapper-sync; do
    file -b "$f" | grep '^ELF 64-bit' > /dev/null || fail "$f ist kein Programm."
    if ldd "$f" 2>&1 | grep 'not found' > /dev/null; then ldd "$f" | grep 'not found'; fail "$f findet Bibliotheken nicht."; fi
    loads "$f" --help
  done
  grep -qE '^#?BOOT_ORDER=' /etc/limine-entry-tool.conf || fail "/etc/limine-entry-tool.conf kennt BOOT_ORDER nicht."
  echo "    limine-mkinitcpio-hook $(pacman -Q limine-mkinitcpio-hook | cut -d' ' -f2), limine-snapper-sync $(pacman -Q limine-snapper-sync | cut -d' ' -f2): installiert, Programme laden"
fi

for p in helium-browser-bin:/usr/bin/helium-browser spacenavd:/usr/bin/spacenavd spnavcfg:/usr/bin/spnavcfg; do
  has_pkg "${p%%:*}" || continue
  echo "==> ${p%%:*} (eigene Bauanleitung, pakete/)"
  pacman -S --noconfirm --needed "${p%%:*}" > /tmp/bin.log 2>&1 \
    || { tail -n 30 /tmp/bin.log; fail "${p%%:*} lässt sich nicht installieren."; }
  [[ -x "${p##*:}" ]] || fail "${p##*:} fehlt nach der Installation."
  echo "    installiert: $(pacman -Q "${p%%:*}")"
done
if has_pkg spacenavd; then
  # Treiber für 3D-Mäuse: Programm startet, Dienst-Unit ist gültig, Einstellprogramm findet seine Bibliotheken
  v=$(spacenavd -V 2>&1 | head -n 1); [[ $v == *spacenavd* ]] || fail "spacenavd -V liefert: $v"
  [[ -f /usr/lib/systemd/system/spacenavd.service && -f /etc/spnavrc ]] || fail "Dienst-Unit oder /etc/spnavrc von spacenavd fehlen."
  grep -qx 'ExecStart=/usr/bin/spacenavd -d -l syslog' /usr/lib/systemd/system/spacenavd.service || fail "Die Dienst-Unit von spacenavd ruft nicht /usr/bin/spacenavd auf."
  systemctl is-enabled spacenavd.service > /dev/null 2>&1 || fail "spacenavd ist nach der Installation nicht eingeschaltet."
  if ldd /usr/bin/spnavcfg 2>&1 | grep 'not found' > /dev/null; then ldd /usr/bin/spnavcfg | grep 'not found'; fail "spnavcfg findet Bibliotheken nicht."; fi
  echo "    $v; spnavcfg $(pacman -Q spnavcfg | cut -d' ' -f2): Programme laden"
fi
if has_pkg helium-browser-bin; then
  # eigener Startbefehl und umgestellter Starter (seit pkgrel 2, eigene Bauanleitung)
  grep -qx 'Exec=helium-browser %U' /usr/share/applications/helium.desktop || fail "Der Starter von Helium ruft nicht helium-browser auf."
  grep -qx 'Icon=helium-browser' /usr/share/applications/helium.desktop && [[ -f /usr/share/icons/hicolor/256x256/apps/helium-browser.png ]] || fail "Symbol von Helium fehlt."
  if ldd /opt/helium-browser-bin/helium 2>&1 | grep 'not found' > /dev/null; then ldd /opt/helium-browser-bin/helium | grep 'not found'; fail "Helium findet Bibliotheken nicht."; fi
  # der Startbefehl reicht Schalter aus der Datei und von der Befehlszeile weiter (ohne Bildschirm: nur die Fassung)
  printf '%s\n' '# Probe' '--ozone-platform-hint=auto --enable-features=Probe' > /etc/helium-browser-flags.conf
  v=$(runuser -u nobody -- env HOME=/tmp helium-browser --version 2>&1 | head -n 1); rm -f /etc/helium-browser-flags.conf
  [[ $v == Helium* || $v == Chromium* ]] || fail "helium-browser --version liefert: $v"
  echo "    Helium: Starter und Symbol stimmen, Startbefehl läuft ($v)"
fi

if has_pkg mikos-cockpit; then
  echo "==> MikOS Cockpit: installieren und ohne Bildschirm starten"
  pacman -S --noconfirm --needed mikos-cockpit
  [[ -f /usr/share/applications/org.mikos.cockpit.desktop ]] || fail "Der Eintrag fürs Startmenü fehlt."
  if ldd /usr/bin/mikos-cockpit 2>&1 | grep 'not found' > /dev/null; then ldd /usr/bin/mikos-cockpit | grep 'not found'; fail "mikos-cockpit findet Bibliotheken nicht."; fi
  mikos-cockpit --version
  # Werkzeuge der Seite „System“ (seit 0.13): root gehörend, nur für root schreibbar, mit Polkit-Regel
  if [[ -e /usr/lib/mikos-cockpit/system-aendern ]]; then
    for f in /usr/lib/mikos-cockpit/system-aendern /usr/lib/mikos-cockpit/snapshots-lesen; do
      [[ $(stat -c '%a %U' "$f") == "755 root" ]] || fail "$f: Rechte $(stat -c '%a %U' "$f") statt 755 root."
    done
    grep -q '/usr/lib/mikos-cockpit/system-aendern' /usr/share/polkit-1/actions/org.mikos.cockpit.policy \
      || fail "Die Polkit-Regel der System-Seite fehlt."
    /usr/lib/mikos-cockpit/system-aendern quatsch > /dev/null 2>&1 && fail "system-aendern nimmt unbekannte Befehle an."
    echo "    Werkzeuge der System-Seite: 755 root, Polkit-Regel da, Unbekanntes abgelehnt"
  fi
  # Hardware-Regeln (seit 0.18, statt chwd): root gehörend, nur für root schreibbar; die App liest
  # sie; das Werkzeug richtet eine Regel wirklich ein (Bluetooth: Pakete und Dienst)
  if [[ -e /usr/lib/mikos-cockpit/hardware-regeln ]]; then
    [[ $(stat -c '%a %U' /usr/lib/mikos-cockpit/hardware-regeln) == "644 root" ]] \
      || fail "hardware-regeln: Rechte $(stat -c '%a %U' /usr/lib/mikos-cockpit/hardware-regeln) statt 644 root."
    mikos-cockpit --hardware-fehlt > /tmp/hw.txt 2>&1 || { cat /tmp/hw.txt; fail "mikos-cockpit --hardware-fehlt schlägt fehl."; }
    echo "    Hardware-Regeln, die auf den Bau-Rechner zuträfen und etwas brauchten: $(cat /tmp/hw.txt)"
    /usr/lib/mikos-cockpit/system-aendern hardware-einrichten gibtsnicht > /dev/null 2>&1 && fail "system-aendern nimmt eine unbekannte Regel an."
    MIKOS_COCKPIT_OHNE_SNAPSHOT=1 /usr/lib/mikos-cockpit/system-aendern hardware-einrichten bluetooth > /tmp/hw.txt 2>&1 \
      || { tail -n 20 /tmp/hw.txt; fail "hardware-einrichten bluetooth schlägt fehl."; }
    pacman -Q bluez bluez-utils > /dev/null || fail "hardware-einrichten bluetooth hat bluez nicht installiert."
    [[ -L /etc/systemd/system/bluetooth.target.wants/bluetooth.service || -L /etc/systemd/system/dbus-org.bluez.service ]] \
      || { ls -la /etc/systemd/system; fail "hardware-einrichten bluetooth hat bluetooth.service nicht eingeschaltet."; }
    echo "    Hardware-Regel bluetooth eingerichtet: $(pacman -Q bluez), bluetooth.service eingeschaltet"
  fi
  # Zusätzliche Paketquelle (seit 0.19): Chaotic-AUR wirklich einbinden und wieder austragen –
  # prüft den fest eingetragenen Fingerabdruck, die Signatur der beiden Pakete und pacman.conf.
  if grep -q 'quelle-einbinden' /usr/lib/mikos-cockpit/system-aendern; then
    cp /etc/pacman.conf /tmp/pacman.conf.vorher
    /usr/lib/mikos-cockpit/system-aendern quelle-einbinden gibtsnicht > /dev/null 2>&1 && fail "system-aendern nimmt eine unbekannte Paketquelle an."
    MIKOS_COCKPIT_OHNE_SNAPSHOT=1 /usr/lib/mikos-cockpit/system-aendern quelle-einbinden chaotic-aur > /tmp/quelle.txt 2>&1 \
      || { tail -n 30 /tmp/quelle.txt; pacman-key --list-keys 3056513887B78AEB 2>&1 | head -n 6; fail "quelle-einbinden chaotic-aur schlägt fehl."; }
    pacman -Q chaotic-keyring chaotic-mirrorlist > /dev/null || fail "chaotic-keyring/chaotic-mirrorlist fehlen nach dem Einbinden."
    [[ $(tail -n 4 /etc/pacman.conf | sed -n '2,3p' | tr '\n' '|') == "[chaotic-aur]|Include = /etc/pacman.d/chaotic-mirrorlist|" ]] \
      || { tail -n 6 /etc/pacman.conf; fail "Der Abschnitt [chaotic-aur] steht nicht wie erwartet am Ende von pacman.conf."; }
    n=$(pacman -Sl chaotic-aur | wc -l)
    (( n > 500 )) || fail "Chaotic-AUR liefert nur $n Pakete."
    mikos-cockpit --system 2> /dev/null | grep -xF '  zusätzlich:    Chaotic-AUR – eingebunden (von MikOS Cockpit)' > /dev/null \
      || { mikos-cockpit --system 2>&1 | grep -A2 Paketquellen; fail "MikOS Cockpit zeigt Chaotic-AUR nicht als eingebunden."; }
    MIKOS_COCKPIT_OHNE_SNAPSHOT=1 /usr/lib/mikos-cockpit/system-aendern quelle-einbinden chaotic-aur > /dev/null 2>&1 && fail "quelle-einbinden trägt die Quelle ein zweites Mal ein."
    pacman -Sy > /dev/null 2>&1 || fail "pacman -Sy scheitert mit eingebundener Quelle."
    /usr/lib/mikos-cockpit/system-aendern quelle-entfernen chaotic-aur > /tmp/quelle2.txt 2>&1 || { cat /tmp/quelle2.txt; fail "quelle-entfernen chaotic-aur schlägt fehl."; }
    cmp -s /etc/pacman.conf /tmp/pacman.conf.vorher || { diff /tmp/pacman.conf.vorher /etc/pacman.conf; fail "pacman.conf ist nach dem Austragen nicht wie vorher."; }
    pacman -Q chaotic-keyring > /dev/null 2>&1 && fail "chaotic-keyring ist nach dem Austragen noch installiert."
    pacman-key --list-keys EF925EA60F33D0CB85C44AD13056513887B78AEB > /dev/null 2>&1 && fail "Der Schlüssel von Chaotic-AUR ist nach dem Austragen noch da."
    echo "    Chaotic-AUR: eingebunden ($n Pakete), von der App erkannt, sauber wieder ausgetragen"
    # multilib (seit 0.20): die 32-Bit-Quelle von Arch – ebenso wirklich einbinden und austragen
    if grep -qxF '[multilib]' /etc/pacman.conf; then
      echo "    multilib: steht hier schon in pacman.conf – Test übersprungen"
    else
      mikos-cockpit --system 2> /dev/null | grep -xF '  zusätzlich:    multilib – nicht eingebunden' > /dev/null \
        || { mikos-cockpit --system 2>&1 | grep -A3 Paketquellen; fail "MikOS Cockpit bietet multilib nicht an."; }
      MIKOS_COCKPIT_OHNE_SNAPSHOT=1 /usr/lib/mikos-cockpit/system-aendern quelle-einbinden multilib > /tmp/quelle3.txt 2>&1 \
        || { tail -n 30 /tmp/quelle3.txt; fail "quelle-einbinden multilib schlägt fehl."; }
      [[ $(tail -n 3 /etc/pacman.conf | head -n 2 | tr '\n' '|') == "[multilib]|Include = /etc/pacman.d/mirrorlist|" ]] \
        || { tail -n 6 /etc/pacman.conf; fail "Der Abschnitt [multilib] steht nicht wie erwartet am Ende von pacman.conf."; }
      m=$(pacman -Sl multilib | wc -l)
      (( m > 100 )) || fail "multilib liefert nur $m Pakete."
      mikos-cockpit --system 2> /dev/null | grep -xF '  zusätzlich:    multilib – eingebunden (von MikOS Cockpit)' > /dev/null \
        || fail "MikOS Cockpit zeigt multilib nicht als eingebunden."
      pacman -Sy > /dev/null 2>&1 || fail "pacman -Sy scheitert mit eingebundenem multilib."
      /usr/lib/mikos-cockpit/system-aendern quelle-entfernen multilib > /tmp/quelle4.txt 2>&1 || { cat /tmp/quelle4.txt; fail "quelle-entfernen multilib schlägt fehl."; }
      cmp -s /etc/pacman.conf /tmp/pacman.conf.vorher || { diff /tmp/pacman.conf.vorher /etc/pacman.conf; fail "pacman.conf ist nach dem Austragen von multilib nicht wie vorher."; }
      echo "    multilib: eingebunden ($m Pakete), von der App erkannt, sauber wieder ausgetragen"
    fi
  fi
  # Energie und Akku (seit 0.27): wirklich auf TLP umstellen und zurück. Einen Akku gibt es hier
  # nicht – die Ladegrenze muss deshalb mit einer klaren Meldung ablehnen.
  # Nacharbeiten nach einem Update (MikOS Cockpit 0.40): abgelegte Einstellungsdateien verwerfen und übernehmen,
  # Dienste neu starten. Echt ausgeführt, als root; im Container läuft kein systemd – beim Neustarten von Diensten
  # zählen deshalb nur die Ablehnungen.
  if grep -q '^vorlage_verwerfen()' /usr/lib/mikos-cockpit/system-aendern; then
    t=/usr/lib/mikos-cockpit/system-aendern
    printf 'a=1\n' > /etc/mikos-probe.conf; printf 'a=2\n' > /etc/mikos-probe.conf.pacnew
    printf 'rest\n' > /etc/mikos-rest.conf.pacsave
    install -d /etc/mikos-echt; printf 'x\n' > /etc/mikos-echt/a.conf.pacnew; ln -sfn mikos-echt /etc/mikos-verweis
    cp /etc/pacman.conf /etc/pacman.conf.pacnew
    for bad in /tmp/x.pacnew /etc/mikos-probe.conf /etc/../etc/mikos-probe.conf.pacnew /etc/gibtsnicht.pacnew \
               /etc/mikos-verweis/a.conf.pacnew '/etc/mikos probe.conf.pacnew' /etc//mikos-probe.conf.pacnew; do
      "$t" vorlage-verwerfen "$bad" > /dev/null 2>&1 && fail "vorlage-verwerfen nimmt an: $bad"
      "$t" vorlage-uebernehmen "$bad" > /dev/null 2>&1 && fail "vorlage-uebernehmen nimmt an: $bad"
    done
    [[ -f /etc/mikos-echt/a.conf.pacnew && $(cat /etc/mikos-probe.conf) == a=1 ]] || fail "Ein abgelehnter Aufruf hat doch etwas geändert."
    # geschützt: Die Paketquellen lassen sich nicht durch die Vorlage ersetzen – verwerfen geht
    vorher=$(sha256sum < /etc/pacman.conf)
    "$t" vorlage-uebernehmen /etc/pacman.conf.pacnew > /dev/null 2>&1 && fail "vorlage-uebernehmen ersetzt /etc/pacman.conf."
    "$t" vorlage-uebernehmen /etc/mikos-rest.conf.pacsave > /dev/null 2>&1 && fail "vorlage-uebernehmen nimmt eine .pacsave an."
    "$t" vorlage-verwerfen /etc/pacman.conf.pacnew > /tmp/vorlage1.txt 2>&1 || { cat /tmp/vorlage1.txt; fail "vorlage-verwerfen scheitert."; }
    [[ ! -e /etc/pacman.conf.pacnew && $(sha256sum < /etc/pacman.conf) == "$vorher" ]] || fail "Nach dem Verwerfen stimmt /etc/pacman.conf nicht mehr."
    # übernehmen: Die Vorlage steht an der Stelle der Datei, die bisherige liegt als Kopie in der Ablage
    "$t" vorlage-uebernehmen /etc/mikos-probe.conf.pacnew > /tmp/vorlage2.txt 2>&1 || { cat /tmp/vorlage2.txt; fail "vorlage-uebernehmen scheitert."; }
    [[ $(cat /etc/mikos-probe.conf) == a=2 && ! -e /etc/mikos-probe.conf.pacnew ]] || fail "Nach dem Übernehmen steht die Vorlage nicht an der Stelle der Datei."
    kopie=$(sed -n 's/^Kopie: //p' /tmp/vorlage2.txt)
    [[ $kopie == /var/lib/mikos-cockpit/abgelegt/*_etc_mikos-probe.conf && $(cat "$kopie") == a=1 ]] || fail "Die Kopie der bisherigen Datei fehlt: $kopie"
    [[ $(stat -c %a /var/lib/mikos-cockpit/abgelegt) == 700 ]] || fail "Die Ablage ist nicht nur für root lesbar."
    "$t" vorlage-verwerfen /etc/mikos-rest.conf.pacsave > /tmp/vorlage3.txt 2>&1 || { cat /tmp/vorlage3.txt; fail "vorlage-verwerfen (.pacsave) scheitert."; }
    [[ ! -e /etc/mikos-rest.conf.pacsave && $(cat "$(sed -n 's/^Kopie: //p' /tmp/vorlage3.txt)") == rest ]] || fail "Die aufgehobene Datei ist nicht entfernt oder ihre Kopie fehlt."
    rm -rf /etc/mikos-probe.conf /etc/mikos-echt /etc/mikos-verweis
    for bad in plasmalogin.service systemd-logind.service dbus-broker.service NetworkManager.service 'x;y.service' gibtsnicht.service cups.socket 'cups-lpd@.service' ../cups.service; do
      "$t" dienste-neustarten "$bad" > /dev/null 2>&1 && fail "dienste-neustarten nimmt an: $bad"
    done
    "$t" dienste-neustarten > /dev/null 2>&1 && fail "dienste-neustarten läuft ohne Angabe."
    echo "    Nacharbeiten: abgelegte Einstellungsdateien verworfen und übernommen (Kopie in der Ablage), Geschütztes und Fremdes abgelehnt"
  fi
  # Start-Einstellungen, Prüflauf und Ruhezustand (MikOS Cockpit 0.41). Im Container gibt es weder Limine noch Btrfs
  # noch systemd: Die Wartezeit wird an einer nachgestellten limine.conf wirklich gesetzt; beim Prüflauf und beim
  # Ruhezustand zählen die Ablehnungen (echt laufen sie in der Probe „Installation prüfen“ mit ruhezustand).
  if grep -q '^bootmenue_wartezeit()' /usr/lib/mikos-cockpit/system-aendern; then
    t=/usr/lib/mikos-cockpit/system-aendern
    hatte_default=0; [[ -f /etc/default/limine ]] && { cp /etc/default/limine /tmp/limine-default.vorher; hatte_default=1; }
    install -d /boot
    [[ ! -e /boot/limine.conf ]] || fail "Im Container liegt schon eine /boot/limine.conf – die Prüfung will ihre eigene anlegen."
    printf 'timeout: 5\ndefault_entry: 2\n\n/+MikOS\n  //linux\n' > /boot/limine.conf
    printf 'ESP_PATH="/boot"\n' > /etc/default/limine
    "$t" bootmenue-wartezeit 10 > /tmp/start1.txt 2>&1 || { cat /tmp/start1.txt; fail "bootmenue-wartezeit scheitert."; }
    [[ $(head -n 1 /boot/limine.conf) == 'timeout: 10' && $(grep -c '^timeout:' /boot/limine.conf) == 1 && $(sed -n 2p /boot/limine.conf) == 'default_entry: 2' ]] \
      || { cat /boot/limine.conf; fail "bootmenue-wartezeit hat limine.conf nicht wie erwartet geändert."; }
    [[ $(head -n 1 /var/lib/mikos-cockpit/limine.conf.vorher) == 'timeout: 5' ]] || fail "Die Kopie der limine.conf fehlt."
    for bad in 0 4 31 -1 zehn '10; id' ''; do
      "$t" bootmenue-wartezeit "$bad" > /dev/null 2>&1 && fail "bootmenue-wartezeit nimmt an: „$bad“"
    done
    # ohne die Zeile: Sie kommt nach oben
    printf '/+MikOS\n  //linux\n' > /boot/limine.conf
    "$t" bootmenue-wartezeit 3 > /dev/null 2>&1 && [[ $(head -n 1 /boot/limine.conf) == 'timeout: 3' ]] || fail "bootmenue-wartezeit trägt eine fehlende Wartezeit nicht ein."
    # Prüfsumme der limine.conf im Startprogramm eingetragen: nichts ändern
    printf 'ESP_PATH="/boot"\nENABLE_ENROLL_LIMINE_CONFIG=yes\n' > /etc/default/limine
    "$t" bootmenue-wartezeit 10 > /dev/null 2>&1 && fail "bootmenue-wartezeit ändert eine limine.conf, deren Prüfsumme eingetragen ist."
    [[ $(head -n 1 /boot/limine.conf) == 'timeout: 3' ]] || fail "Ein abgelehnter Aufruf hat limine.conf geändert."
    rm -f /boot/limine.conf /etc/default/limine
    (( hatte_default )) && cp /tmp/limine-default.vorher /etc/default/limine
    for bad in 2 11 0 acht ''; do
      "$t" bootmenue-snapshots "$bad" > /dev/null 2>&1 && fail "bootmenue-snapshots nimmt an: „$bad“"
    done
    "$t" pruefung-timer vielleicht > /dev/null 2>&1 && fail "pruefung-timer nimmt „vielleicht“ an."
    "$t" pruefung-timer an > /tmp/pruef.txt 2>&1 && fail "pruefung-timer läuft auf einem System ohne Btrfs."
    grep -Eq 'nicht auf Btrfs|btrfs-progs' /tmp/pruef.txt || { cat /tmp/pruef.txt; fail "pruefung-timer nennt den Grund nicht."; }
    "$t" pruefung-starten > /dev/null 2>&1 && fail "pruefung-starten läuft auf einem System ohne Btrfs."
    "$t" pruefung-starten jetzt > /dev/null 2>&1 && fail "pruefung-starten nimmt Argumente an."
    "$t" ruhezustand an > /tmp/ruhe.txt 2>&1 && fail "ruhezustand an läuft auf einem System ohne Btrfs."
    grep -q 'nicht auf Btrfs' /tmp/ruhe.txt || { cat /tmp/ruhe.txt; fail "ruhezustand an nennt den Grund nicht."; }
    "$t" ruhezustand aus > /tmp/ruhe.txt 2>&1 && fail "ruhezustand aus entfernt etwas, das nicht eingerichtet ist."
    grep -q 'nicht über MikOS Cockpit eingerichtet' /tmp/ruhe.txt || { cat /tmp/ruhe.txt; fail "ruhezustand aus nennt den Grund nicht."; }
    "$t" ruhezustand vielleicht > /dev/null 2>&1 && fail "ruhezustand nimmt „vielleicht“ an."
    [[ ! -e /swap ]] && ! grep -qs 'MikOS Cockpit: Ruhezustand' /etc/fstab || fail "Ein abgelehnter Aufruf hat /swap oder /etc/fstab angefasst."
    echo "    Start-Einstellungen: Wartezeit gesetzt (mit Kopie), Unzulässiges und eingetragene Prüfsumme abgelehnt; Prüflauf und Ruhezustand lehnen ohne Btrfs mit Grund ab"
  fi
  if grep -q '^energie()' /usr/lib/mikos-cockpit/system-aendern; then
    en=/usr/lib/mikos-cockpit/system-aendern
    mikos-cockpit --system 2> /dev/null | grep -xF 'Energie und Akku:' > /dev/null || fail "MikOS Cockpit zeigt den Abschnitt Energie und Akku nicht."
    # Firewall (nur lesend) und Firmware (seit 0.35). Im Container läuft kein fwupd: Die Suche muss das sagen,
    # ohne hängen zu bleiben – mit einem Satz, nicht mit einem Absturz.
    # (ufw ist an dieser Stelle der Prüfung nicht installiert – es kommt erst mit mikos-desktop; dann heißt es „keine“)
    mikos-cockpit --system 2> /dev/null | grep '^Firewall:        \(eingeschaltet\|aus\|unvollständig\|keine\)' > /dev/null \
      || { mikos-cockpit --system 2>&1 | grep -i firewall; fail "MikOS Cockpit zeigt den Stand der Firewall nicht."; }
    fw=$(timeout 90 mikos-cockpit --firmware 2> /dev/null); fw_rc=$?
    { [[ $fw_rc -eq 0 && $fw == Firmware:* ]] || [[ $fw_rc -eq 1 && $fw == "Die Suche nach Firmware-Updates ging nicht:"* ]]; } \
      || { echo "$fw"; fail "mikos-cockpit --firmware endet unerwartet (Rückgabe $fw_rc)."; }
    echo "    Firewall: $(mikos-cockpit --system 2> /dev/null | sed -n 's/^Firewall: *//p'); Firmware: ${fw%%$'\n'*}"
    pacman -S --noconfirm --needed power-profiles-daemon > /dev/null 2>&1 || fail "power-profiles-daemon lässt sich nicht installieren."
    "$en" energie tuned > /dev/null 2>&1 && fail "system-aendern nimmt eine unbekannte Energieverwaltung an."
    "$en" energie standard > /dev/null 2>&1 && fail "energie standard läuft, obwohl TLP nicht installiert ist."
    "$en" ladegrenze 75 80 > /dev/null 2>&1 && fail "ladegrenze läuft ohne TLP."
    MIKOS_COCKPIT_OHNE_SNAPSHOT=1 "$en" energie tlp > /tmp/energie.txt 2>&1 || { tail -n 30 /tmp/energie.txt; fail "energie tlp schlägt fehl."; }
    pacman -Q tlp tlp-pd > /dev/null 2>&1 || { tail -n 30 /tmp/energie.txt; fail "Nach energie tlp fehlen tlp oder tlp-pd."; }
    # „pacman -Q power-profiles-daemon“ nennt jetzt tlp-pd (stellt den Namen bereit) – das Paket selbst muss weg sein
    [[ $(pacman -Qq power-profiles-daemon 2> /dev/null) != power-profiles-daemon ]] || fail "Nach energie tlp ist power-profiles-daemon noch installiert."
    for u in tlp.service tlp-pd.service; do
      systemctl is-enabled "$u" > /dev/null 2>&1 || { tail -n 30 /tmp/energie.txt; systemctl is-enabled "$u" 2>&1 | head -n 3; fail "Nach energie tlp ist $u nicht eingeschaltet."; }
    done
    tlpv=$(pacman -Q tlp | cut -d' ' -f2)
    command -v tlp > /dev/null || fail "Der Befehl tlp fehlt."
    MIKOS_COCKPIT_OHNE_SNAPSHOT=1 "$en" energie tlp > /dev/null 2>&1 && fail "energie tlp läuft ein zweites Mal."
    MIKOS_COCKPIT_OHNE_SNAPSHOT=1 "$en" ladegrenze 75 80 > /tmp/grenze.txt 2>&1 && fail "ladegrenze läuft ohne Akku mit Ladegrenze."
    grep -q 'keine Ladegrenze' /tmp/grenze.txt || { cat /tmp/grenze.txt; fail "ladegrenze lehnt ohne Akku nicht mit der erwarteten Meldung ab."; }
    [[ ! -e /etc/tlp.d/50-mikos-cockpit.conf ]] || fail "ladegrenze hat trotz Ablehnung eine Datei geschrieben."
    "$en" ladegrenze 75 180 > /dev/null 2>&1 && fail "ladegrenze nimmt unsinnige Werte an."
    "$en" vollladen > /dev/null 2>&1 && fail "vollladen läuft ohne Akku mit Ladegrenze."
    MIKOS_COCKPIT_OHNE_SNAPSHOT=1 "$en" energie standard > /tmp/energie2.txt 2>&1 || { tail -n 30 /tmp/energie2.txt; fail "energie standard schlägt fehl."; }
    pacman -Q tlp > /dev/null 2>&1 && fail "Nach energie standard ist tlp noch installiert."
    [[ $(pacman -Qq power-profiles-daemon 2> /dev/null) == power-profiles-daemon ]] || fail "Nach energie standard fehlt power-profiles-daemon."
    systemctl is-enabled power-profiles-daemon.service > /dev/null 2>&1 || fail "Nach energie standard ist power-profiles-daemon.service nicht eingeschaltet."
    echo "    Energie: auf TLP $tlpv umgestellt (tlp-pd statt power-profiles-daemon, Dienste an) und zurück; Ladegrenze ohne passenden Akku abgelehnt"
  fi
  # AppImages (seit 0.28): ein echtes AppImage bauen (ELF-Kopf mit Kennung und eingebetteter
  # Quelle, dahinter ein SquashFS), ansehen, aufnehmen, entfernen – als gewöhnlicher Benutzer und
  # ohne dass es je gestartet wird. Danach, wenn GitHub antwortet, ein echtes Projekt holen.
  if mikos-cockpit --help | grep -- '--appimage-aufnehmen' > /dev/null; then
    pacman -Q squashfs-tools curl > /dev/null || fail "squashfs-tools oder curl fehlen (Abhängigkeiten von mikos-cockpit)."
    pacman -S --noconfirm --needed binutils desktop-file-utils > /dev/null 2>&1 || fail "binutils oder desktop-file-utils lassen sich nicht installieren."
    id aitest > /dev/null 2>&1 || useradd -m aitest
    w=/home/aitest/bau
    rm -rf "$w" /home/aitest/Applications /home/aitest/.local /home/aitest/.cache
    mkdir -p "$w/AppDir/usr/share/icons/hicolor/256x256/apps"
    printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Probe App' 'Name[de]=Probe-Programm' 'Comment=Zum Testen' 'Exec=probe %U' \
      'Icon=probe' 'Categories=Utility;' 'X-AppImage-Version=1.2.3' > "$w/AppDir/probe.desktop"
    cp /usr/share/icons/hicolor/scalable/apps/mikos-cockpit.svg "$w/AppDir/usr/share/icons/hicolor/256x256/apps/probe.svg"
    ln -s usr/share/icons/hicolor/256x256/apps/probe.svg "$w/AppDir/.DirIcon"
    printf '#!/bin/sh\ntouch /home/aitest/GESTARTET\n' > "$w/AppDir/AppRun"; chmod +x "$w/AppDir/AppRun"
    mksquashfs "$w/AppDir" "$w/fs.sqfs" -noappend -quiet > /dev/null || fail "mksquashfs scheitert."
    printf 'gh-releases-zsync|demo|app|latest|Probe_App-*x86_64.AppImage.zsync' > "$w/upd"; truncate -s 1024 "$w/upd"
    objcopy --add-section .upd_info="$w/upd" --set-section-flags .upd_info=noload,readonly /usr/bin/true "$w/kopf" || fail "objcopy scheitert."
    printf 'AI\x02' | dd of="$w/kopf" bs=1 seek=8 conv=notrunc 2> /dev/null
    cat "$w/kopf" "$w/fs.sqfs" > "$w/Probe App-1.2.3-x86_64.AppImage"
    chown -R aitest: /home/aitest
    ai() { runuser -u aitest -- env HOME=/home/aitest XDG_DATA_HOME=/home/aitest/.local/share XDG_CACHE_HOME=/home/aitest/.cache mikos-cockpit "$@"; }
    ai --appimage "$w/Probe App-1.2.3-x86_64.AppImage" > /tmp/ai1.txt 2>&1 || { cat /tmp/ai1.txt; fail "Das AppImage lässt sich nicht ansehen."; }
    grep -qxF 'Name:      Probe-Programm' /tmp/ai1.txt && grep -qxF 'Fassung:   1.2.3' /tmp/ai1.txt && grep -qxE '(Symbol:    |Icon:      )ja' /tmp/ai1.txt \
      && grep -qxF 'Quelle:    github:demo/app' /tmp/ai1.txt && grep -q 'nicht gestartet' /tmp/ai1.txt \
      || { cat /tmp/ai1.txt; fail "Ansehen liefert nicht Name, Fassung, Symbol und eingebettete Quelle."; }
    ai --appimage-aufnehmen "$w/Probe App-1.2.3-x86_64.AppImage" > /tmp/ai2.txt 2>&1 || { cat /tmp/ai2.txt; fail "Das AppImage lässt sich nicht aufnehmen."; }
    d=/home/aitest/.local/share/applications/mikos-appimage-probe-programm.desktop
    [[ -x "/home/aitest/Applications/Probe_App-1.2.3-x86_64.AppImage" && -f $d && -s /home/aitest/.local/share/mikos-cockpit/appimage-icons/probe-programm.svg ]] \
      || { cat /tmp/ai2.txt; ls -laR /home/aitest/Applications /home/aitest/.local/share 2>&1 | head -n 30; fail "Nach dem Aufnehmen fehlen Datei, Starter oder Symbol."; }
    grep -qxF 'Exec="/home/aitest/Applications/Probe_App-1.2.3-x86_64.AppImage" %U' "$d" && grep -qxF 'X-MikOS-Source=github:demo/app' "$d" \
      || { cat "$d"; fail "Der Starter stimmt nicht."; }
    if command -v desktop-file-validate > /dev/null; then
      desktop-file-validate "$d" > /tmp/ai-dfv.txt 2>&1 || { cat /tmp/ai-dfv.txt; fail "desktop-file-validate beanstandet den Starter."; }
    fi
    ai --appimages | grep -F 'Probe-Programm [probe-programm] – Quelle github:demo/app' > /dev/null || { ai --appimages; fail "Die Liste zeigt die aufgenommene App nicht."; }
    [[ ! -e /home/aitest/GESTARTET ]] || fail "Das AppImage wurde beim Ansehen oder Aufnehmen gestartet."
    ai --appimage /usr/bin/true > /dev/null 2>&1 && fail "Eine gewöhnliche ELF-Datei gilt als AppImage."
    ai --appimage /etc/os-release > /dev/null 2>&1 && fail "Eine Textdatei gilt als AppImage."
    ai --appimage-entfernen probe-programm > /dev/null 2>&1 || fail "Entfernen scheitert."
    [[ ! -e $d && -z $(ls -A /home/aitest/Applications) ]] || fail "Nach dem Entfernen liegt noch etwas."
    [[ -f "$w/Probe App-1.2.3-x86_64.AppImage" ]] || fail "Entfernen hat die Vorlage außerhalb von ~/Applications gelöscht."
    echo "    AppImage: angesehen ohne Start (Name, Fassung, Symbol, eingebettete Quelle), aufgenommen, Starter gültig, entfernt"
    # echtes Projekt – nur wenn GitHub von hier aus antwortet (ohne Anmeldung 60 Abfragen je Stunde und Anschluss)
    if ai --appimage-projekt https://github.com/localsend/localsend > /tmp/ai3.txt 2>&1; then
      grep -qi 'appimage' /tmp/ai3.txt || { cat /tmp/ai3.txt; fail "Das Nachschlagen von localsend/localsend nennt kein AppImage."; }
      ai --appimage-holen localsend/localsend > /tmp/ai4.txt 2>&1 || { cat /tmp/ai4.txt; fail "Das AppImage von localsend/localsend lässt sich nicht holen."; }
      got=$(ls /home/aitest/Applications/*.AppImage 2> /dev/null | head -n 1)
      [[ -x $got ]] || { cat /tmp/ai4.txt; fail "Nach dem Holen fehlt die Datei."; }
      ai --appimages > /tmp/ai5.txt 2>&1
      grep -q 'Quelle github:localsend/localsend, Stand v' /tmp/ai5.txt || { cat /tmp/ai4.txt /tmp/ai5.txt; fail "Die geholte App steht nicht mit Quelle und Stand in der Liste."; }
      ai --appimages prüfen | grep 'Update:' > /dev/null && { ai --appimages; fail "Gleich nach dem Holen wird ein Update angeboten."; }
      echo "    echtes Projekt: $(sed -n 1p /tmp/ai3.txt); $(sed -n 1p /tmp/ai4.txt | cut -c1-110); $(sed -n 2p /tmp/ai4.txt)"
      echo "    Starter: $(grep -m1 '^Name=' /home/aitest/.local/share/applications/mikos-appimage-*.desktop); Symbol: $(ls /home/aitest/.local/share/mikos-cockpit/appimage-icons/ 2> /dev/null | tr '\n' ' ')"
      # Neovim trägt seine Quelle in sich – nur nachschlagen (kleines Protokoll)
      ai --appimage-projekt neovim/neovim 2>&1 | sed -n '1,3p' | sed 's/^/    /'
    else
      echo "    Hinweis: GitHub antwortet hier nicht ($(head -n 1 /tmp/ai3.txt | cut -c1-140)) – das Holen eines echten Projekts ist nicht geprüft."
    fi
  fi
  # AppImage-Quellen, zweite Stufe (seit 0.31): echte Abfragen bei GitLab und Codeberg. Die Projekte
  # gehören anderen und können sich ändern – deshalb nur als Bericht, ohne den Bau scheitern zu
  # lassen. Was MikOS Cockpit ablehnen muss, wird dagegen hart geprüft.
  if mikos-cockpit --help | grep 'gitlab:host/gruppe/projekt' > /dev/null; then
    id aitest > /dev/null 2>&1 || useradd -m aitest
    q() { runuser -u aitest -- env HOME=/home/aitest XDG_DATA_HOME=/home/aitest/.local/share XDG_CACHE_HOME=/home/aitest/.cache mikos-cockpit --appimage-projekt "$1" 2>&1 || true; }
    for bad in 'http://example.org/a.AppImage' 'url:https://user@example.org/a.AppImage' 'https://git.example.org/a/b' 'gitea:a/b' 'zsync:https://example.org/a.AppImage'; do
      runuser -u aitest -- env HOME=/home/aitest mikos-cockpit --appimage-projekt "$bad" > /dev/null 2>&1 && fail "AppImage-Quelle angenommen, die abgelehnt werden muss: $bad"
    done
    echo "    AppImage-Quellen (Bericht, echte Abfragen):"
    for quelle in https://codeberg.org/pkgforge-dev/Citron-AppImage https://codeberg.org/OpenRGB/OpenRGB https://gitlab.com/inkscape/inkscape https://gitlab.com/cipres/gemgemgem gitlab:gitlab.com/gibt-es-nicht-mikos/nichts; do
      echo "      $quelle"; q "$quelle" | sed -n '1,3p' | cut -c1-170 | sed 's/^/        /'
    done
    # einmal wirklich laden und aufnehmen (Codeberg; ebenfalls nur als Bericht)
    echo "      laden und aufnehmen: https://codeberg.org/OpenRGB/OpenRGB"
    runuser -u aitest -- env HOME=/home/aitest XDG_DATA_HOME=/home/aitest/.local/share XDG_CACHE_HOME=/home/aitest/.cache timeout 300 mikos-cockpit --appimage-holen https://codeberg.org/OpenRGB/OpenRGB 2>&1 | sed -n '1,3p' | cut -c1-200 | sed 's/^/        /' || true
    grep -h '^X-MikOS-Source=gitea:' /home/aitest/.local/share/applications/mikos-appimage-*.desktop 2> /dev/null | sed 's/^/        Starter: /' || true
  fi
  # Update-Hinweis (seit 0.29): Autostart-Datei, echte Suche als Benutzer, höchstens einmal je Sitzung
  if mikos-cockpit --help | grep -- '--hinweis-stand' > /dev/null; then
    hs=/etc/xdg/autostart/org.mikos.cockpit.hinweis.desktop
    grep -qxF 'Exec=mikos-cockpit --hinweis' "$hs" 2> /dev/null && grep -qxF 'OnlyShowIn=KDE;' "$hs" || fail "Der Autostart des Update-Hinweises fehlt oder ist unvollständig."
    if command -v desktop-file-validate > /dev/null; then
      desktop-file-validate "$hs" > /tmp/hin-dfv.txt 2>&1 || { cat /tmp/hin-dfv.txt; fail "desktop-file-validate beanstandet den Autostart des Hinweises."; }
    fi
    [[ -d /usr/lib/qt6/qml/Qt/labs/platform ]] || fail "Das Qt-Modul für das Symbol in der Taskleiste (Qt.labs.platform) fehlt."
    id aitest > /dev/null 2>&1 || useradd -m aitest
    install -d -m 700 -o aitest /tmp/hin-run
    hin() { runuser -u aitest -- env HOME=/home/aitest XDG_RUNTIME_DIR=/tmp/hin-run XDG_DATA_HOME=/home/aitest/.local/share XDG_CACHE_HOME=/home/aitest/.cache QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software "$@"; }
    hrc=0; hin mikos-cockpit --hinweis-stand > /tmp/hin1.txt 2>&1 || hrc=$?
    grep -qE '^System: [0-9]+, Flatpak: [0-9]+, AppImages: [0-9]+$' /tmp/hin1.txt || { cat /tmp/hin1.txt; fail "Der Update-Hinweis liefert keinen Stand."; }
    [[ $hrc -eq 0 ]] || { cat /tmp/hin1.txt; fail "Die Suche des Update-Hinweises meldet einen Fehler."; }
    # derselbe Stand wie checkupdates selbst. Zwischen den beiden Suchen kann Arch neue Pakete veröffentlichen (so am
    # 24.12.2026: erst 1, dann 5) – deshalb bis zu dreimal, jedes Mal beide neu
    for versuch in 1 2 3; do
      soll=$(runuser -u aitest -- checkupdates 2> /dev/null | grep -c . || true)
      grep -q "^System: $soll," /tmp/hin1.txt && break
      [[ $versuch != 3 ]] || { cat /tmp/hin1.txt; fail "Der Hinweis zählt andere Systempakete als checkupdates ($soll)."; }
      hin mikos-cockpit --hinweis-stand > /tmp/hin1.txt 2>&1 || true
    done
    hin mikos-cockpit --hinweis > /tmp/hin2.txt 2>&1 &
    hpid=$!
    sleep 4
    kill -0 "$hpid" 2> /dev/null || { cat /tmp/hin2.txt; fail "Der Update-Hinweis bleibt nicht im Hintergrund."; }
    hin timeout 10 mikos-cockpit --hinweis > /tmp/hin3.txt 2>&1 || { cat /tmp/hin3.txt; fail "Ein zweiter Update-Hinweis beendet sich nicht von selbst."; }
    # nach 4 Sekunden ohne Arbeit: kaum Rechenzeit, überschaubarer Speicher
    hkind=$(pgrep -u aitest -f 'mikos-cockpit --hinweis' | head -n 1)
    echo "    Update-Hinweis: $(sed -n 1p /tmp/hin1.txt) | $(sed -n 2p /tmp/hin1.txt) | läuft einmal; Speicher $(awk '/VmRSS/ {printf "%d MiB", $2/1024}' "/proc/$hkind/status" 2> /dev/null)"
    if [[ -n $hkind ]]; then kill "$hkind" 2> /dev/null || true; fi
    wait "$hpid" 2> /dev/null || true
    if grep -F 'qrc:/qt/qml/io/github/erebus04/mikoscockpit/' /tmp/hin2.txt; then fail "Der Update-Hinweis meldet QML-Fehler."; fi
  fi
  # Umbenennung (0.25): neuer Befehl, alter Befehl und alter Werkzeugordner als Verweise
  # Seit dem 16.12.2026 gibt es die Verweise unter dem früheren Namen (desktop-studio) nicht mehr.
  [[ -x /usr/bin/mikos-cockpit && ! -e /usr/bin/desktop-studio && ! -e /usr/lib/desktop-studio && -x /usr/lib/mikos-cockpit/system-aendern ]] \
    || fail "mikos-cockpit: Befehl fehlt oder der frühere Name (desktop-studio) ist noch da."
  [[ $(mikos-cockpit --version 2> /dev/null) == "mikos-cockpit "* ]] || fail "mikos-cockpit --version nennt nicht den neuen Namen: $(mikos-cockpit --version 2>&1 | head -n 1)"
  pacman -Qi mikos-cockpit | grep '^Replaces *: mikos-desktop-studio' > /dev/null || fail "mikos-cockpit ersetzt mikos-desktop-studio nicht (replaces fehlt)."
  echo "    mikos-cockpit installiert, kein früherer Name mehr, ersetzt das frühere Paket"
  # Reiter Software (seit 0.22): mit den echten App-Daten von Arch und Flathub lesen und suchen;
  # ein Paket über das Werkzeug installieren und entfernen; Unbekanntes und Systemteile ablehnen.
  if grep -q 'software-installieren' /usr/lib/mikos-cockpit/system-aendern; then
    pacman -Q archlinux-appstream-data kimageformats libjxl > /dev/null || fail "Die Pakete für die App-Daten fehlen (Abhängigkeiten von mikos-cockpit)."
    sw=$(mikos-cockpit --software 2> /dev/null)
    n=$(sed -n 's/^Apps: *\([0-9]*\) .*/\1/p' <<< "$sw")
    (( ${n:-0} > 1000 )) && grep -q '^App-Daten:       Arch Linux: ja' <<< "$sw" || { echo "$sw" | head -n 8; fail "Der Reiter Software liest die App-Daten von Arch nicht."; }
    mikos-cockpit --software videoschnitt 2> /dev/null | grep '^  Kdenlive – ' > /dev/null || { mikos-cockpit --software videoschnitt | tail -n 6; fail "Die Suche „videoschnitt“ findet Kdenlive nicht."; }
    mikos-cockpit --software firefox 2> /dev/null | grep '^  Firefox' > /dev/null || fail "Die Suche „firefox“ findet Firefox nicht."
    empf=$(sed -n 's/^Empfohlen: *//p' <<< "$sw")
    (( ${empf:-0} >= 25 )) || { echo "$sw" | tail -n 50; fail "Von den Empfehlungen sind nur ${empf:-0} in den Paketquellen zu finden – Liste prüfen (core/data/software-empfohlen.txt)."; }
    echo "    Software: $n Apps aus den App-Daten von Arch, $empf Empfehlungen verfügbar, Suche nach Aufgabe findet Kdenlive"
    pacman -S --noconfirm --needed flatpak > /dev/null 2>&1
    if flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo > /dev/null 2>&1 && flatpak update --system --appstream > /dev/null 2>&1; then
      sw=$(mikos-cockpit --software 2> /dev/null)
      m=$(sed -n 's/^Apps: *\([0-9]*\) .*/\1/p' <<< "$sw")
      grep -q 'Flathub: ja' <<< "$sw" && (( m > n + 1000 )) || { echo "$sw" | head -n 6; fail "Der Reiter Software liest die App-Daten von Flathub nicht."; }
      mikos-cockpit --software bottles 2> /dev/null | grep 'Bottles .*\[Flathub\]' > /dev/null || { mikos-cockpit --software bottles | tail -n 5; fail "Die Suche findet Bottles bei Flathub nicht."; }
      mikos-cockpit --software kdenlive 2> /dev/null | grep '^  Kdenlive – .*\[Arch, Flathub\]' > /dev/null || { mikos-cockpit --software kdenlive | tail -n 5; fail "Kdenlive erscheint nicht mit beiden Quellen (Arch, Flathub)."; }
      echo "    Software: mit Flathub $m Apps; Kdenlive mit beiden Quellen"
    else
      echo "    Software: Flathub hier nicht erreichbar – Teil übersprungen"
    fi
    t=/usr/lib/mikos-cockpit/system-aendern
    $t software-installieren paket:gibtsnicht-xyz > /dev/null 2>&1 && fail "software-installieren nimmt ein unbekanntes Paket an."
    $t software-installieren 'paket:tree;id' > /dev/null 2>&1 && fail "software-installieren nimmt einen ungültigen Namen an."
    $t software-installieren aur:yay > /dev/null 2>&1 && fail "software-installieren nimmt eine unbekannte Art an."
    pacman -Q tree > /dev/null 2>&1 && pacman -R --noconfirm tree > /dev/null
    MIKOS_COCKPIT_OHNE_SNAPSHOT=1 $t software-installieren paket:tree > /tmp/sw.txt 2>&1 || { tail -n 20 /tmp/sw.txt; fail "software-installieren paket:tree schlägt fehl."; }
    pacman -Q tree > /dev/null || fail "tree ist nach software-installieren nicht installiert."
    mikos-cockpit --software 2> /dev/null > /dev/null
    MIKOS_COCKPIT_OHNE_SNAPSHOT=1 $t software-entfernen paket:tree > /tmp/sw.txt 2>&1 || { tail -n 20 /tmp/sw.txt; fail "software-entfernen paket:tree schlägt fehl."; }
    pacman -Q tree > /dev/null 2>&1 && fail "tree ist nach software-entfernen noch installiert."
    MIKOS_COCKPIT_OHNE_SNAPSHOT=1 $t software-entfernen paket:pacman > /tmp/sw.txt 2>&1 && fail "software-entfernen entfernt pacman."
    MIKOS_COCKPIT_OHNE_SNAPSHOT=1 $t software-entfernen paket:mikos-cockpit > /tmp/sw.txt 2>&1 && fail "software-entfernen entfernt mikos-cockpit."
    pacman -Q pacman mikos-cockpit > /dev/null || fail "Ein geschütztes Paket ist weg."
    echo "    Software: Paket über das Werkzeug installiert und entfernt; Unbekanntes und Systemteile abgelehnt"
  fi
  # Das Paket muss auf jedem Rechner der Stufe x86-64-v3 laufen, nicht nur auf dem Prozessor des
  # Bau-Rechners. Befehle mit 512-Bit-Registern (AVX-512) gehören nicht zu dieser Stufe; stehen
  # welche im Programm, wurde für den Bau-Rechner übersetzt (siehe portable_build_flags).
  pacman -Q binutils > /dev/null 2>&1 || pacman -S --noconfirm --needed binutils > /dev/null
  zmm=$(objdump -d /usr/bin/mikos-cockpit | grep -c '%zmm' || true)
  echo "    AVX-512-Befehle in mikos-cockpit: $zmm"
  [[ $zmm == 0 ]] || fail "mikos-cockpit enthält AVX-512-Befehle und liefe nur auf Prozessoren wie dem des Bau-Rechners."
  # mikos-settings ist oben installiert worden: Die App muss die echte Vorgaben-Datei lesen.
  mikos-cockpit --print | tee /tmp/ds.txt
  grep -q '^MikOS-Vorgaben: Fassung [0-9]' /tmp/ds.txt || fail "MikOS Cockpit liest die MikOS-Vorgaben nicht."
  # Oberfläche: jede Seite einmal öffnen
  rc=0
  QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software timeout 120 mikos-cockpit --selftest > /tmp/ds-selftest.txt 2>&1 || rc=$?
  if (( rc != 0 )) || ! grep -qE 'Selbsttest: [0-9]+ Seiten geöffnet' /tmp/ds-selftest.txt; then
    cat /tmp/ds-selftest.txt; fail "Die Oberfläche von MikOS Cockpit lässt sich nicht laden (Rückgabewert $rc)."
  fi
  echo "    MikOS Cockpit startet, alle Seiten lassen sich öffnen."
fi

if has_pkg mikos-vela; then
  echo "==> Vela: Installation auf einem reinen Arch Linux"
  pacman -S --noconfirm --needed mikos-vela
  # Aus welchem Stand gebaut wurde. (Aus der Paketdatei gelesen: Der Container lässt Dateien unter
  # /usr/share/doc beim Installieren weg.)
  bsdtar -xOf "$(pacman -Sp mikos-vela | sed 's|^file://||; s|.*/|/var/cache/pacman/pkg/|')" usr/share/doc/mikos-vela/STAND \
    || fail "Die Datei STAND fehlt im Paket."
  [[ -f /usr/share/wayland-sessions/vela.desktop ]] || fail "Die Sitzung fehlt (vela.desktop): Vela wäre an der Anmeldung nicht wählbar."
  for b in vela-session vela-compositor vela-shell vela-settings vela-files; do
    [[ -x "/usr/bin/$b" ]] || fail "/usr/bin/$b fehlt."
  done
  grep -q '^export VELA_UPDATE_DAEMON=' /usr/bin/vela-session || fail "Velas eigener Update-Dienst ist nicht abgeschaltet."
  [[ ! -e /usr/bin/vela-update ]] || fail "vela-update gehört nicht ins MikOS-Paket."
  /usr/lib/vela/vela-cpu-check || fail "Velas CPU-Prüfung schlägt fehl."
  # Alle Programme müssen ihre Bibliotheken finden.
  while read -r f; do
    file -b "$f" | grep '^ELF' > /dev/null || continue
    if ldd "$f" 2>&1 | grep 'not found' > /dev/null; then ldd "$f" | grep 'not found'; fail "$f findet Bibliotheken nicht."; fi
  done < <(pacman -Qlq mikos-vela | grep -E '^/usr/(bin|lib/vela)/[^/]+$')
  # Wie bei MikOS Cockpit: nicht für den Prozessor des Bau-Rechners übersetzt?
  pacman -Q binutils > /dev/null 2>&1 || pacman -S --noconfirm --needed binutils > /dev/null
  zmm=0
  while read -r f; do
    file -b "$f" | grep '^ELF' > /dev/null || continue
    n=$(objdump -d "$f" | grep -c '%zmm' || true)
    (( n == 0 )) || { echo "    AVX-512-Befehle in $f: $n"; zmm=$(( zmm + n )); }
  done < <(pacman -Qlq mikos-vela | grep -E '^/usr/(bin|lib/vela)/[^/]+$')
  echo "    AVX-512-Befehle in den Programmen von Vela: $zmm"
  [[ $zmm == 0 ]] || fail "Vela enthält AVX-512-Befehle und liefe nur auf Prozessoren wie dem des Bau-Rechners."
  # Vela nutzt interne Qt-Schnittstellen, die sich mit jeder Qt-Version ändern können. Das Paket
  # muss deshalb für die Qt-Version gebaut sein, die die Paketquellen gerade liefern.
  qt_now="$(pacman -Q qt6-base | awk '{ print $2 }' | sed -E 's/^[0-9]+://; s/-[^-]*$//')"
  # Welche Qt-Fassungen verlangt das Programm beim Laden? (Zeilen der Art "Qt_6.12.1_PRIVATE_API")
  qt_tags="$(objdump -p /usr/bin/vela-shell | grep -oE 'Qt_[0-9._]+(PRIVATE_API)?' | sort -u | tr '\n' ' ' || true)"
  qt_need="$(tr ' ' '\n' <<< "$qt_tags" | sed -nE 's/^Qt_([0-9]+\.[0-9]+\.[0-9]+)_PRIVATE_API$/\1/p' | tr '\n' ' ')"
  qt_pkg="$(pacman -Q mikos-vela | sed -nE 's/.*\.qt([0-9]+(\.[0-9]+)*)(\.m[0-9]+)?-[0-9]+$/\1/p')"
  echo "    Qt installiert: $qt_now   laut Paketversion gebaut für: ${qt_pkg:-?}"
  echo "    vela-shell verlangt beim Laden: ${qt_tags:-nichts Erkennbares}"
  [[ "$qt_pkg" == "$qt_now" ]] || fail "Vela ist für Qt $qt_pkg gebaut, die Paketquellen liefern Qt $qt_now."
  if [[ -n "${qt_need// /}" && "${qt_need% }" != "$qt_now" ]]; then fail "vela-shell verlangt Qt ${qt_need% }, installiert ist $qt_now."; fi
  # Die Programme müssen sich laden lassen (alle Bibliotheken und Symbole da): ohne Bildschirm
  # endet der Start mit einer Fehlermeldung, aber nicht mit einem Ladefehler.
  for b in vela-shell vela-settings vela-files; do
    out="$(LD_BIND_NOW=1 QT_QPA_PLATFORM=offscreen timeout 15 "/usr/bin/$b" --version 2>&1 || true)"
    if grep -qiE 'symbol lookup error|error while loading shared libraries|version .* not found' <<< "$out"; then
      head -n 5 <<< "$out"; fail "$b lässt sich nicht laden."
    fi
    echo "    $b lädt: $(head -n 1 <<< "$out" | cut -c1-100)"
  done
  # Die deutsche Übersetzung steckt in den Programmen selbst (als eingebettete Datei …_de.qm).
  for b in /usr/bin/vela-shell:vela-shell /usr/bin/vela-settings:vela-settings /usr/bin/vela-files:vela-files \
           /usr/bin/vela-lock:vela-lock /usr/lib/vela/vela-polkit-prompt:vela-polkit-prompt; do
    n="$( { strings -a "${b%%:*}"; strings -a -eb "${b%%:*}"; strings -a -el "${b%%:*}"; } | grep -c "${b##*:}_de" || true)"
    (( n > 0 )) || fail "${b##*:} enthält die deutsche Übersetzung nicht."
  done
  echo "    Deutsche Übersetzung: in allen fünf Programmen enthalten."
  /usr/lib/vela/mikos-vela-qt-hinweis
  echo "    Vela ist installierbar."
fi

echo "==> Paketquelle in Ordnung"
