#!/usr/bin/env bash
# Probe: ein Paket aus dem Quell-Repo so bauen, wie es der Paketbau tut (gegen die Pakete von
# CachyOS), und das Ergebnis untersuchen. Veröffentlicht nichts.
#   PROBE_BRANCH  Branch des Quell-Repos (sonst main)
#   PROBE_REF     statt eines Branch: beliebiger Verweis im Quell-Repo, etwa refs/pull/12/merge
#                 (so prüft das Quell-Repo seine Pull Requests, Ablauf „Desktop Studio prüfen“)
#   PROBE_PKG     Ordner unter packages/ (sonst mikos-desktop-studio)
#   PROBE_SHOTS   0 = die Bildschirmfotos nicht ins Protokoll schreiben
set -euo pipefail
BRANCH="${PROBE_BRANCH:-main}"
REF="${PROBE_REF:-}"
PKG="${PROBE_PKG:-mikos-desktop-studio}"
SHOTS="${PROBE_SHOTS:-1}"
step() { printf '\n==> %s\n' "$*"; }

step "CachyOS-Paketquellen (x86-64-v3)"
# shellcheck disable=SC1091
. "$(dirname "$(realpath "$0")")/lib-cachyos.sh"
add_cachyos_repos
pacman -Syu --noconfirm --needed base-devel git > /tmp/pacman.log 2>&1 || { tail -n 40 /tmp/pacman.log; exit 1; }
pacman -Q pacman rust 2>/dev/null || true
check_build_flags

step "Quell-Repo (${REF:-$BRANCH}), Paket $PKG"
id builder >/dev/null 2>&1 || useradd -m builder
install -d -o builder -g builder /build /build/out
{ echo 'PACKAGER="MikOS Paketbau <noreply@github.com>"'; echo "OPTIONS+=('!debug')"; echo 'MAKEFLAGS="-j'"$(nproc)"'"'; } >> /etc/makepkg.conf
as_builder() { runuser -u builder -- "$@"; }
if [[ -n $REF ]]; then
  # vollständiger Klon: Die Paketversion zählt Commits
  as_builder git clone -q https://github.com/erebus04/mikos.git /build/mikos
  as_builder git -C /build/mikos fetch -q origin "$REF"
  as_builder git -C /build/mikos -c advice.detachedHead=false checkout -q FETCH_HEAD
else
  as_builder git clone -q --branch "$BRANCH" https://github.com/erebus04/mikos.git /build/mikos
fi
echo "    Stand: $(as_builder git -C /build/mikos log -1 --format="%h %s")"
d="/build/mikos/packages/$PKG"
as_builder bash -c 'cd "$1" && makepkg --printsrcinfo' _ "$d" > /tmp/srcinfo
mapfile -t deps < <(awk '$1 == "depends" || $1 == "makedepends" { print $3 }' /tmp/srcinfo | sed -E 's/[<>=].*//' | sort -u)
echo "    ${deps[*]}"
pacman -S --noconfirm --needed "${deps[@]}" > /tmp/pacman.log 2>&1 || { tail -n 40 /tmp/pacman.log; exit 1; }
pacman -Q rust qt6-base qt6-declarative kirigami qqc2-desktop-style 2>/dev/null | sed 's/^/    /'

step "Bauen"
t0=$SECONDS
if ! as_builder env PKGDEST=/build/out bash -c 'cd "$1" && makepkg --force --nodeps --noconfirm' _ "$d" > /tmp/build.log 2>&1; then
  tail -n 150 /tmp/build.log; echo "    BAU FEHLGESCHLAGEN nach $(( SECONDS - t0 )) s"; exit 1
fi
grep -E '^(==>|  ->)|test result|running [0-9]+ test|Selbsttest|warning: unused|^error' /tmp/build.log | tail -n 40 | sed 's/^/    /'
echo "    Bauzeit: $(( SECONDS - t0 )) s"
echo "--- Selbsttest im Bau:"; sed 's/^/    /' "$d/src/selftest.log" 2>/dev/null | head -n 40 || true

step "Paket"
pkg="$(find /build/out -name '*.pkg.tar.*' | head -n 1)"
ls -la /build/out | sed 's/^/    /'
pacman -Qip "$pkg" | grep -E '^(Name|Version|Depends On|Installed Size)' | sed 's/^/    /'
pacman -Qlp "$pkg" | awk '{print $2}' | grep -v '/$' | sed 's/^/    /'

step "Installieren, Oberfläche ohne Bildschirm starten, Bildschirmfotos"
pacman -U --noconfirm "$pkg" > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
pacman -S --noconfirm --needed ttf-dejavu > /dev/null 2>&1 || true
ldd /usr/bin/desktop-studio | grep -c 'not found' | sed 's/^/    fehlende Bibliotheken: /' || true
ldd /usr/bin/desktop-studio | grep -iE 'Qt6|KF6|kirigami' | awk '{print "    " $1}' | sort | tr '\n' ' '; echo
desktop-studio --version
# Ein nachgestelltes MikOS-System mit einer Abweichung (Farbschema), damit die Übersicht etwas zeigt;
# dazu das MikOS-Wallpaper, die Arch-Hintergründe und zwei Bildschirme (Ultrawide und Notebook).
T=/build/sys; install -d -o builder -g builder "$T" "$T/shots" "$T/run" "$T/stubs"; chmod 700 "$T/run"
install -d /usr/share/wallpapers && cp -r /build/mikos/branding/wallpaper/MikOS /usr/share/wallpapers/MikOS
pacman -S --noconfirm --needed archlinux-wallpaper > /dev/null 2>&1 || echo "    (archlinux-wallpaper ließ sich nicht installieren)"
ls /usr/share/backgrounds/archlinux 2>/dev/null | wc -l | sed 's/^/    Bilder in archlinux-wallpaper: /'
as_builder bash -c '
  T=$1; C=$T/home/.config; mkdir -p $C/kdedefaults $C/Kvantum $C/gtk-3.0 $T/home/Bilder
  printf "[KDE]\nLookAndFeelPackage=org.mikos.desktop\n[General]\nColorScheme=BreezeLight\n" > $C/kdeglobals
  printf "[General]\nColorScheme=ColloidDarkNord\n[Icons]\nTheme=Colloid-Nord-Dark\n[KDE]\nwidgetStyle=kvantum\n" > $C/kdedefaults/kdeglobals
  printf "[Theme]\nname=Colloid-dark-nord\n" > $C/kdedefaults/plasmarc
  printf "[Mouse]\ncursorTheme=Colloid-cursors\n" > $C/kdedefaults/kcminputrc
  printf "[org.kde.kdecoration2]\nlibrary=org.kde.kwin.aurorae\ntheme=kwin4_decoration_qml_plastik\n" > $C/kdedefaults/kwinrc
  printf "[General]\ntheme=ColloidNordDark\n" > $C/Kvantum/kvantum.kvconfig
  # Wallpaper und eine Leiste unten, wie Plasma sie ablegt: daraus zeichnet die Übersicht ihre Vorschau.
  printf "[Containments][1]\nactivityId=probe\nlastScreen=0\nplugin=org.kde.plasma.folder\nlocation=0\n[Containments][1][Wallpaper][org.kde.image][General]\nImage=/usr/share/wallpapers/MikOS/\n[Containments][2]\nplugin=org.kde.panel\nlocation=4\nlastScreen=0\n[Containments][2][General]\nAppletOrder=3;4;5;6;7;8\n[Containments][2][Applets][3]\nplugin=org.kde.plasma.kickoff\n[Containments][2][Applets][4]\nplugin=org.kde.plasma.pager\n[Containments][2][Applets][5]\nplugin=org.kde.plasma.icontasks\n[Containments][2][Applets][6]\nplugin=org.kde.plasma.marginsseparator\n[Containments][2][Applets][7]\nplugin=org.kde.plasma.systemtray\n[Containments][2][Applets][8]\nplugin=org.kde.plasma.digitalclock\n" > $C/plasma-org.kde.plasma.desktop-appletsrc
  printf "[PlasmaViews][Panel 2]\nfloating=1\npanelVisibility=0\n[PlasmaViews][Panel 2][Defaults]\nthickness=44\n" > $C/plasmashellrc
  cp /build/mikos/branding/wallpaper/MikOS/contents/images/3840x2160.png "$T/home/Bilder/Mein Testbild.png"
  for tool in plasma-apply-wallpaperimage kwriteconfig6 plasma-apply-colorscheme plasma-apply-desktoptheme plasma-apply-cursortheme plasma-apply-lookandfeel plasma-changeicons mikos-look pkexec gsettings flatpak; do
    printf "#!/bin/sh\necho \"%s \$*\" >> %s/stubs.log\n" "$tool" "$T" > "$T/stubs/$tool"; chmod 755 "$T/stubs/$tool"
  done
  printf "{\"screens\":[{\"name\":\"DP-1\",\"x\":0,\"y\":0,\"width\":5120,\"height\":1440,\"logicalDpi\":96,\"logicalBaseDpi\":96,\"dpr\":1},{\"name\":\"eDP-1\",\"x\":5120,\"y\":0,\"width\":1920,\"height\":1200,\"logicalDpi\":96,\"logicalBaseDpi\":96,\"dpr\":1}]}" > $T/screens.json
' _ "$T"
# Layout-Seite: Plasma und systemd spielen (wie im Paketbau). busctl legt das Skript ab, tut, als
# habe Plasma die Leisten neu geschrieben, und antwortet wie Plasma ohne Meldung; systemctl
# schreibt nur mit.
cat > "$T/stubs/busctl" <<STUB
#!/bin/sh
echo "busctl \$1 \$2 \$3 \$4 \$5 \$6 \$7" >> "$T/stubs.log"
if [ "\$6" = evaluateScript ]; then
  case "\$8" in
    "var vorher"*) printf '%s' "\$8" > "$T/wallpaper-undo.js" ;;
    "var modul"*) printf '%s' "\$8" > "$T/wallpaper-script.js" ;;
    *) printf '%s' "\$8" > "$T/layout-script.js"
       echo "# vom Layout geändert" >> "$T/home/.config/plasma-org.kde.plasma.desktop-appletsrc" ;;
  esac
  echo 's ""'
fi
STUB
printf '#!/bin/sh\necho "systemctl $*" >> "%s/stubs.log"\n' "$T" > "$T/stubs/systemctl"
chmod 755 "$T/stubs/busctl" "$T/stubs/systemctl"
# Theme-Seite: Designs und Farbschemata, wie sie auf einem MikOS-Rechner installiert sind
# (ohne ihre Abhängigkeiten – gebraucht werden nur die Dateien).
if grep -q '^\[mikos\]' /etc/pacman.conf || printf '\n[mikos]\nSigLevel = Optional TrustAll\nServer = https://github.com/erebus04/mikos-repo/releases/download/x86_64\n' >> /etc/pacman.conf; then
  pacman -Sy > /tmp/pacman.log 2>&1 || tail -n 5 /tmp/pacman.log
  # --overwrite: Das MikOS-Wallpaper liegt oben schon als Kopie da. plasma-workspace bringt die
  # Breeze-Designs mit, an denen sich die Karten mit Vorschaubild zeigen.
  for p in mikos-settings mikos-theme-kde mikos-theme-gtk mikos-icons breeze plasma-workspace; do
    pacman -Sdd --noconfirm --needed --overwrite '*' "$p" > /tmp/pacman.log 2>&1 \
      || { echo "    ($p ließ sich nicht installieren – die Theme-Seite zeigt dann weniger)"; tail -n 4 /tmp/pacman.log | sed 's/^/      /'; }
  done
fi
echo "    Designs: $(ls /usr/share/plasma/look-and-feel 2>/dev/null | tr '\n' ' ' || true)"
# Profil-Seite: ein vorbereitetes Profil „Abend“ (helle Darstellung, Akzent Grün, Leiste oben, anderer
# Sperrbildschirm); der Selbsttest wendet es an und nimmt den Wechsel zurück.
as_builder bash -c '
  P=$1/home/.local/share/desktop-studio/profiles/abend; mkdir -p "$P"
  printf "{\"format\":1,\"name\":\"Abend\",\"created\":1700000000,\"components\":{\"color-scheme\":\"ColloidLightNord\",\"plasma-theme\":\"Colloid-light-nord\",\"icons\":\"Colloid-Nord-Light\",\"kvantum\":\"MikOSAkzent\",\"gtk-theme\":\"Colloid-Light-Nord\",\"widget-style\":\"kvantum\"},\"accent\":\"#a3be8c\",\"lock\":{\"plugin\":\"org.kde.image\",\"image\":\"file:///abend.png\"},\"layout\":\"\"}\n" > "$P/profil.json"
  sed "s/^location=4$/location=3/; s#^Image=.*#Image=/usr/share/backgrounds/archlinux/simple.png#" "$1/home/.config/plasma-org.kde.plasma.desktop-appletsrc" > "$P/plasma-org.kde.plasma.desktop-appletsrc"
  cp "$1/home/.config/plasmashellrc" "$P/plasmashellrc"
' _ "$T"
# XDG_CURRENT_DESKTOP=KDE: wie in einer Plasma-Sitzung. Der Lauf ohne Zusatzpaket weiter unten setzt es
# anders und hält so auch den Hinweis fest, den die App außerhalb von Plasma zeigt.
run_app() { as_builder env HOME="$T/home" XDG_RUNTIME_DIR="$T/run" PATH="$T/stubs:$PATH" XDG_CURRENT_DESKTOP="${PROBE_DESKTOP:-KDE}" XDG_SESSION_TYPE=wayland DESKTOP_STUDIO_DEFAULTS=/build/mikos/branding/defaults.conf DESKTOP_STUDIO_CHANGE_ICONS="$T/stubs/plasma-changeicons" "$@"; }
echo "--- desktop-studio --print:"
run_app desktop-studio --print | sed 's/^/    /'
echo "--- desktop-studio --selftest (mit Bildschirmfotos; Wallpaper setzen, Layout anwenden und zurücknehmen mit Attrappen):"
rc=0
run_app env QT_QPA_PLATFORM="offscreen:configfile=$T/screens.json" QT_QUICK_BACKEND=software DESKTOP_STUDIO_SHOTS="$T/shots" \
  DESKTOP_STUDIO_SELFTEST_APPLY="$T/home/Bilder/Mein Testbild.png" DESKTOP_STUDIO_SELFTEST_LAYOUT=fokus \
  DESKTOP_STUDIO_SELFTEST_THEME="$T/home/export/selbsttest.json" DESKTOP_STUDIO_SELFTEST_RESET="${PROBE_RESET:-color-scheme}" DESKTOP_STUDIO_SELFTEST_INSTALL=1 DESKTOP_STUDIO_SELFTEST_ACCENT="${PROBE_ACCENT:-#bf616a}" DESKTOP_STUDIO_SELFTEST_APPEARANCE="${PROBE_APPEARANCE:-light}" \
  DESKTOP_STUDIO_SELFTEST_PROFILE=abend \
  timeout 240 desktop-studio --selftest > /tmp/selftest.log 2>&1 || rc=$?
sed 's/^/    /' /tmp/selftest.log | head -n 80
echo "    Rückgabewert: $rc"
echo "--- Aufrufe der Attrappen:"; sed 's/^/    /' "$T/stubs.log" 2>/dev/null || echo "    keine"
echo "--- Skript, das an Plasma ging (Anfang):"; head -n 16 "$T/layout-script.js" 2>/dev/null | sed 's/^/    /' || echo "    keines"
echo "--- Skript für „Rückgängig“ der Wallpaper-Seite:"; sed 's/^/    /' "$T/wallpaper-undo.js" 2>/dev/null || echo "    keines"
echo "--- Skript für Bild je Bildschirm oder Diashow (Anfang):"; head -n 4 "$T/wallpaper-script.js" 2>/dev/null | sed 's/^/    /' || echo "    keines"
echo "--- Profile und eigene Layouts:"; (cd "$T/home/.local/share/desktop-studio" && ls -R profiles layouts 2>&1 | sed 's/^/    /')
echo "--- desktop-studio --print nach dem Selbsttest (eigenes Layout erkannt?):"; run_app desktop-studio --print | sed 's/^/    /' 
echo "--- Leisten-Datei nach Anwenden und Rückgängig:"; sed 's/^/    /' "$T/home/.config/plasma-org.kde.plasma.desktop-appletsrc"
echo "--- Zuschnitte:"; for f in "$T"/home/.local/share/wallpapers/desktop-studio/*; do [[ -f "$f" ]] && echo "    $(file -b "$f" | cut -c1-45)  $(basename "$f")"; done
ls -la "$T/shots" | sed 's/^/    /'
# Dieselben Seiten noch einmal in einem breiten Fenster (wie auf einem Ultrawide-Monitor);
# festgehalten werden davon die Übersicht, die Layout- und die Theme-Seite.
echo "--- erzeugtes Kvantum-Theme (Akzentfarbe):"
ls "$T/home/.config/Kvantum/MikOSAkzent" 2>/dev/null | sed 's/^/    /' || echo "    keines"
for f in "$T/home/.config/Kvantum/MikOSAkzent/"*.kvconfig; do
  [[ -f $f ]] && echo "    $(basename "$f"): $(grep -E '^(highlight\.color|highlight\.text\.color)=' "$f" | tr '\n' ' ')  Vorlagenfarbe noch enthalten: $(grep -ci '6cb4ee' "$f" "${f%.kvconfig}.svg" | tr '\n' ' ')"
done
# Für die weiteren Läufe steht die eigene Akzentfarbe in kdeglobals, so wie Plasma sie nach dem
# Setzen hinterlässt (die Attrappen schreiben nichts): Die Bilder zeigen dann den gewählten Stand.
as_builder sed -i 's/^\[General\]$/[General]\nAccentColor=191,97,106/' "$T/home/.config/kdeglobals"
echo "--- desktop-studio --selftest im breiten Fenster (${PROBE_WIDE:-2600x1000}):"
as_builder mkdir -p "$T/shots-breit"
run_app env QT_QPA_PLATFORM="offscreen:configfile=$T/screens.json" QT_QUICK_BACKEND=software DESKTOP_STUDIO_SHOTS="$T/shots-breit" \
  DESKTOP_STUDIO_SELFTEST_SIZE="${PROBE_WIDE:-2600x1000}" timeout 240 desktop-studio --selftest 2>&1 | grep -v 'Created graphical object' | tail -n 4 | sed 's/^/    /'
[[ -f "$T/shots-breit/1-uebersicht.png" ]] && cp "$T/shots-breit/1-uebersicht.png" "$T/shots/1-uebersicht-breit.png"
[[ -f "$T/shots-breit/3-layout.png" ]] && cp "$T/shots-breit/3-layout.png" "$T/shots/3-layout-breit.png"
[[ -f "$T/shots-breit/4-theme.png" ]] && cp "$T/shots-breit/4-theme.png" "$T/shots/4-theme-breit.png"
[[ -f "$T/shots-breit/5-profile.png" ]] && cp "$T/shots-breit/5-profile.png" "$T/shots/5-profile-breit.png"
# … und in einem schmalen Fenster, in dem die Kacheln der Übersicht untereinander stehen.
as_builder mkdir -p "$T/shots-schmal"
run_app env QT_QPA_PLATFORM="offscreen:configfile=$T/screens.json" QT_QUICK_BACKEND=software DESKTOP_STUDIO_SHOTS="$T/shots-schmal" \
  DESKTOP_STUDIO_SELFTEST_SIZE="${PROBE_NARROW:-640x900}" timeout 240 desktop-studio --selftest 2>&1 | grep -v 'Created graphical object' | tail -n 4 | sed 's/^/    /'
[[ -f "$T/shots-schmal/1-uebersicht.png" ]] && cp "$T/shots-schmal/1-uebersicht.png" "$T/shots/1-uebersicht-schmal.png"
# … und einmal ohne das Zusatzpaket archlinux-wallpaper: Dann bietet die Wallpaper-Seite an ihrem
# Ende „Mehr Hintergründe“ mit dem Knopf „Installieren“ an.
if pacman -Rdd --noconfirm archlinux-wallpaper > /dev/null 2>&1; then
  as_builder mkdir -p "$T/shots-ohne"
  PROBE_DESKTOP=Vela run_app env QT_QPA_PLATFORM="offscreen:configfile=$T/screens.json" QT_QUICK_BACKEND=software DESKTOP_STUDIO_SHOTS="$T/shots-ohne" \
    timeout 240 desktop-studio --selftest 2>&1 | grep -v 'Created graphical object' | tail -n 3 | sed 's/^/    /'
  [[ -f "$T/shots-ohne/2-wallpaper-ende.png" ]] && cp "$T/shots-ohne/2-wallpaper-ende.png" "$T/shots/2-wallpaper-ohne-zusatzpaket.png"
  [[ -f "$T/shots-ohne/0-hinweis.png" ]] && cp "$T/shots-ohne/0-hinweis.png" "$T/shots/0-hinweis-keine-plasma-sitzung.png"
fi
echo "--- desktop-studio --report:"; run_app desktop-studio --report 2>&1 | sed 's/^/    /'
# System-Seite (seit 0.12, nur lesend): was der Container hergibt, dann mit Beispieldaten und
# Attrappen für pacman, snapper und checkupdates – Bildschirmfotos der Seite mit Inhalt.
echo "--- desktop-studio --system (Container):"; run_app desktop-studio --system 2>&1 | sed 's/^/    /'
# Die Werkzeuge der System-Seite (seit 0.13), echt als root – so, wie pkexec sie startet, nur ohne
# Passwortabfrage. Was sie ablehnen müssen, lehnen sie ab; ein verwaistes Paket entfernen sie.
if [[ -x /usr/lib/desktop-studio/system-aendern ]]; then
  echo "--- Werkzeuge der System-Seite (als root):"
  stat -c '    %a %U:%G %n' /usr/lib/desktop-studio/* /usr/share/polkit-1/actions/org.mikos.desktop-studio.policy
  H=/usr/lib/desktop-studio/system-aendern
  refuse() {  # <Beschreibung> <Argumente…>
    local what=$1; shift
    if out=$("$H" "$@" 2>&1); then echo "    FEHLER: angenommen: $what ($*)"; echo "$out" | tail -n 5; exit 1; fi
    echo "    abgelehnt (richtig): $what – $(tail -n 1 <<< "$out")"
  }
  pacman -S --noconfirm --needed --asdeps tree > /dev/null 2>&1 || echo "    (tree ließ sich nicht installieren)"
  refuse "kein verwaistes Paket" verwaiste bash
  refuse "Option statt Paket" verwaiste --dbonly
  refuse "unbekannter Kernel" kernel-installieren mainline
  refuse "Kernel, der nicht installiert ist" kernel-entfernen lts
  refuse "Paket, das kein Grafikpaket ist" treiber-pakete bash
  refuse "unbekannter Befehl" quatsch
  refuse "Timer ohne an/aus" aufraeumen-timer vielleicht
  if pacman -Qdtq 2> /dev/null | grep -qx tree; then
    # Im Container gibt es weder Btrfs noch snapper: der Testschalter (wirkt nur ohne pkexec)
    DESKTOP_STUDIO_OHNE_SNAPSHOT=1 "$H" verwaiste tree 2>&1 | tail -n 2 | sed 's/^/    /'
    pacman -Q tree > /dev/null 2>&1 && { echo "    FEHLER: tree ist noch installiert"; exit 1; }
    echo "    verwaistes Paket entfernt: tree"
  fi
  pacman -S --noconfirm --needed --asdeps tree > /dev/null 2>&1 || true
  if PKEXEC_UID=1000 DESKTOP_STUDIO_OHNE_SNAPSHOT=1 "$H" verwaiste tree > /tmp/werkzeug.log 2>&1; then
    echo "    FEHLER: Ohne Snapshot entfernt, obwohl über pkexec aufgerufen"; cat /tmp/werkzeug.log; exit 1
  fi
  echo "    über pkexec ohne snapper: abgelehnt (richtig) – $(tail -n 1 /tmp/werkzeug.log)"
  # Liquorix (seit 0.14): Quelle und Schlüssel eintragen, Paketliste nur dieser Quelle laden, wieder austragen
  cp /etc/pacman.conf /tmp/pacman.conf.vorher
  # pacman übernimmt die Zeit des Servers als Änderungszeit; verglichen wird deshalb Zeit und Größe vorher/nachher
  stat -c '%n %Y %s' /var/lib/pacman/sync/*.db > /tmp/sync.vorher
  if "$H" liquorix-einbinden > /tmp/lqx.log 2>&1; then
    grep -E 'vertraut|eingetragen' /tmp/lqx.log | sed 's/^/    Liquorix: /'
    pacman-key --list-keys C5ADB4F3FEBBCE27A3E54D7D9AE4078033F8024D 2>/dev/null | grep -E '^uid' | sed 's/^/    Schlüssel: /'
    pacman -Si linux-lqx 2>/dev/null | grep -E '^(Repository|Version)' | sed 's/^/    linux-lqx: /' \
      || { echo "    FEHLER: linux-lqx steht nicht in der Paketliste"; exit 1; }
    stat -c '%n %Y %s' /var/lib/pacman/sync/*.db | grep -v '/liquorix\.db ' > /tmp/sync.nachher
    if [[ -f /var/lib/pacman/sync/liquorix.db ]] && cmp -s /tmp/sync.vorher /tmp/sync.nachher; then
      echo "    nur die Paketliste von liquorix.net geladen (keine halbe Aktualisierung)"
    else
      echo "    FEHLER: andere Paketlisten wurden neu geladen:"; diff /tmp/sync.vorher /tmp/sync.nachher; exit 1
    fi
    "$H" liquorix-entfernen 2>&1 | sed 's/^/    Liquorix: /'
    cmp -s /etc/pacman.conf /tmp/pacman.conf.vorher && echo "    pacman.conf wieder wie vorher" \
      || { echo "    FEHLER: pacman.conf nicht wie vorher"; diff /tmp/pacman.conf.vorher /etc/pacman.conf; exit 1; }
    pacman-key --list-keys C5ADB4F3FEBBCE27A3E54D7D9AE4078033F8024D > /dev/null 2>&1 \
      && { echo "    FEHLER: Schlüssel noch da"; exit 1; } || echo "    Schlüssel wieder entfernt"
  else
    echo "    FEHLER: Liquorix ließ sich nicht einbinden:"; tail -n 8 /tmp/lqx.log | sed 's/^/      /'; exit 1
  fi
  "$H" zwischenspeicher 2>&1 | tail -n 2 | sed 's/^/    Zwischenspeicher: /'
  # Drucker (seit 0.15): was abzulehnen ist
  refuse "Drucker-Adresse ohne dnssd" drucker-einrichten ipp://192.168.1.2/ipp/print Drucker
  refuse "Drucker-Adresse ohne UUID" drucker-einrichten 'dnssd://Brother._ipp._tcp.local/' Drucker
  refuse "Druckername wie eine Option" drucker-entfernen -x
  refuse "Drucker, den es nicht gibt" drucker-entfernen Gibt_es_nicht
  /usr/lib/desktop-studio/snapshots-lesen > /dev/null 2>&1 && echo "    snapshots-lesen: lief (unerwartet ohne snapper)" \
    || echo "    snapshots-lesen ohne snapper: Fehler gemeldet (richtig)"
fi
# Drucker echt (seit 0.15): Avahi, CUPS und ein nachgestellter Netzwerkdrucker (ippeveprinter, der
# sich wie Mikes Brother meldet). Desktop Studio findet ihn, das Werkzeug richtet ihn ohne Treiber
# ein, eine Testseite kommt beim Drucker an, das Werkzeug entfernt ihn wieder.
if [[ -x /usr/lib/desktop-studio/system-aendern ]] && grep -q drucker-einrichten /usr/lib/desktop-studio/system-aendern; then
  echo "--- Drucker echt (Avahi, CUPS, ippeveprinter als Brother MFC-L8690CDW):"
  H=/usr/lib/desktop-studio/system-aendern
  pacman -S --noconfirm --needed cups cups-filters avahi nss-mdns dbus > /tmp/pacman.log 2>&1 || { tail -n 10 /tmp/pacman.log; exit 1; }
  pacman -Q cups cups-filters avahi nss-mdns | sed 's/^/    /'
  grep '^hosts:' /etc/nsswitch.conf | sed 's/^/    nsswitch vorher:  /'
  # Dieselbe Einfügeregel im Werkzeug (drucken-einrichten), an einer Kopie
  cp /etc/nsswitch.conf /tmp/nsswitch.probe
  # shellcheck disable=SC2034  # gelesen in der eingelesenen Funktion
  ( NSSWITCH=/tmp/nsswitch.probe; eval "$(sed -n '/^nsswitch_mdns()/,/^}/p' "$H")"; nsswitch_mdns )
  grep '^hosts:' /tmp/nsswitch.probe | sed 's/^/    Werkzeug ergäbe: /'
  # mikos-apply, Abschnitt „Drucken“, wie im Installer (chroot): Dienste vormerken, nss-mdns eintragen
  awk '/^step "Drucken/{on=1} on && /^# ------/{exit} on' /build/mikos/bin/mikos-apply > /tmp/apply-drucken.sh
  ( step() { printf '    ==> %s\n' "$*"; }; ok() { printf '      %s\n' "$*"; }; warn() { printf '      WARNUNG: %s\n' "$*"; }
    # shellcheck disable=SC2034  # gelesen im eingelesenen Abschnitt
    IN_CHROOT=1; . /tmp/apply-drucken.sh )
  ls -l /etc/systemd/system/sockets.target.wants/cups.socket /etc/systemd/system/multi-user.target.wants/avahi-daemon.service 2>&1 \
    | awk '{print "      " $(NF-2), $(NF-1), $NF}'
  grep '^hosts:' /etc/nsswitch.conf | sed 's/^/    nsswitch nachher: /'
  cmp -s <(grep '^hosts:' /etc/nsswitch.conf) <(grep '^hosts:' /tmp/nsswitch.probe) && echo "    Werkzeug und mikos-apply tragen gleich ein" \
    || { echo "    FEHLER: Werkzeug und mikos-apply tragen verschieden ein"; exit 1; }
  install -d /run/dbus /run/cups
  dbus-daemon --system --fork > /tmp/dbus.log 2>&1 || cat /tmp/dbus.log
  avahi-daemon --daemonize --no-chroot > /tmp/avahi.log 2>&1 || cat /tmp/avahi.log
  /usr/bin/cupsd -f > /tmp/cupsd.log 2>&1 &
  for _ in $(seq 1 20); do lpstat -r 2> /dev/null | grep -q 'is running' && break; sleep 1; done
  lpstat -r | sed 's/^/    /'
  command -v ippeveprinter > /dev/null || { echo "    FEHLER: ippeveprinter fehlt"; exit 1; }
  install -d -m 777 /tmp/ippeve
  ippeveprinter -M Brother -m "MFC-L8690CDW series" -f application/pdf,image/pwg-raster,image/urf,image/jpeg \
    -d /tmp/ippeve -k -p 8631 "Brother MFC-L8690CDW series" > /tmp/ippeve.log 2>&1 &
  ippeve_pid=$!
  sleep 4
  ippfind -T 2 _ipp._tcp _ipps._tcp --exec /usr/bin/printf '%s|%s|%s|%s|%s|ty=%s|urf=%s|uuid=%s|hwid=%s\n' \
    '{service_name}' '{service_scheme}' '{service_domain}' '{service_hostname}' '{service_port}' '{txt_ty}' '{txt_urf}' '{txt_uuid}' '{txt_usb_hwid}' \; \
    | sed 's/^/    ippfind: /'
  printer_host=$(ippfind -T 2 _ipp._tcp --exec /usr/bin/printf '%s\n' '{service_hostname}' \; | head -n 1)
  echo "    Rechnername des Druckers: $printer_host – auflösbar: $(getent hosts "$printer_host" || echo nein)"
  grep '^hosts:' /etc/nsswitch.conf | sed 's/^/    nsswitch: /'
  echo "    desktop-studio --drucker (als Benutzer, vorher):"
  start=$(date +%s%N)
  as_builder env HOME="$T/home" desktop-studio --drucker 2>&1 | sed 's/^/      /'
  echo "      (Dauer: $(( ($(date +%s%N) - start) / 1000000 )) ms)"
  uuid=$(ippfind -T 2 _ipp._tcp --exec /usr/bin/printf '%s\n' '{txt_uuid}' \; | head -n 1 | sed 's/^urn:uuid://' | tr 'A-F' 'a-f')
  uri="dnssd://Brother%20MFC-L8690CDW%20series._ipp._tcp.local/?uuid=$uuid"
  name=Brother_MFC-L8690CDW_series
  echo "    Adresse: $uri"
  setup() {
    if "$H" drucker-einrichten "$uri" "$name" > /tmp/einrichten.log 2>&1; then
      sed 's/^/    eingerichtet: /' /tmp/einrichten.log; return 0
    fi
    sed 's/^/    FEHLER beim Einrichten: /' /tmp/einrichten.log | tail -n 5; return 1
  }
  if ! setup; then
    echo "    Fehlersuche:"
    getent ahosts "$printer_host" | sed 's/^/      getent: /'
    command -v avahi-resolve > /dev/null && avahi-resolve -n "$printer_host" 2>&1 | sed 's/^/      avahi-resolve: /'
    timeout 20 ipptool -T 10 -t "ipp://$printer_host:8631/ipp/print" /usr/share/cups/ipptool/get-printer-attributes.test 2>&1 | tail -n 3 | sed 's/^/      ipptool: /'
    tail -n 12 /var/log/cups/error_log 2>/dev/null | sed 's/^/      cups: /'
    grep -v -E 'Accepted connection|Client closed|Closing connection' /tmp/ippeve.log | tail -n 12 | sed 's/^/      ippeve: /'
    lpstat -v 2>&1 | sed 's/^/      danach (halbe Warteschlange aufgeräumt?): /'
    exit 1
  fi
  lpstat -v | sed 's/^/    lpstat: /'
  lpstat -d | sed 's/^/    lpstat: /'
  lpoptions -p "$name" | tr ' ' '\n' | grep -E '^printer-make-and-model|^printer-state=' | sed 's/^/    /'
  echo "    desktop-studio --drucker (als Benutzer, nachher):"
  as_builder env HOME="$T/home" desktop-studio --drucker 2>&1 | grep -E 'Eingerichtet|Gefunden|Hinweis' | sed 's/^/      /'
  ls -l /usr/share/cups/data/testprint | sed 's/^/    /'
  as_builder lp -d "$name" /usr/share/cups/data/testprint 2>&1 | sed 's/^/    lp: /'
  for _ in $(seq 1 40); do [[ -z $(lpstat -o "$name" 2> /dev/null) ]] && break; sleep 1; done
  lpstat -W completed -o "$name" 2> /dev/null | sed 's/^/    erledigt: /'
  ls -la /tmp/ippeve | sed 's/^/    beim Drucker: /'
  if find /tmp/ippeve -type f -name '*.*' | grep -q .; then echo "    Testseite kam beim Drucker an"; else echo "    FEHLER: beim Drucker ist nichts angekommen"; tail -n 20 /var/log/cups/error_log | sed 's/^/      /'; exit 1; fi
  "$H" drucker-entfernen "$name" 2>&1 | sed 's/^/    /'
  lpstat -v 2>&1 | sed 's/^/    danach: /' || true   # „No destinations added.“ mit Rückgabewert 1
  kill "$ippeve_pid" 2> /dev/null || true
fi
# Vela echt (seit 0.16): Das Werkzeug installiert mikos-vela aus der MikOS-Paketquelle und entfernt
# es samt den Abhängigkeiten, die nur Vela braucht. Im Container gibt es weder Btrfs noch snapper
# (Testschalter wie oben) und keine Grafikkarte: desktop-studio --vela sperrt das Installieren
# deshalb hier – das Werkzeug selbst prüft die Voraussetzungen nicht, das tut die Seite.
if [[ -x /usr/lib/desktop-studio/system-aendern ]] && grep -q vela-installieren /usr/lib/desktop-studio/system-aendern; then
  echo "--- Vela echt (mikos-vela aus der MikOS-Paketquelle):"
  H=/usr/lib/desktop-studio/system-aendern
  refuse "Vela mit Argument" vela-installieren firefox
  refuse "Vela entfernen mit Argument" vela-entfernen linux
  refuse "Vela entfernen, obwohl nicht installiert" vela-entfernen
  echo "    desktop-studio --vela (als Benutzer, vorher):"
  run_app desktop-studio --vela 2>&1 | sed 's/^/      /'
  pacman -Q > /tmp/vela.vorher
  if DESKTOP_STUDIO_OHNE_SNAPSHOT=1 "$H" vela-installieren > /tmp/vela.log 2>&1; then
    tail -n 2 /tmp/vela.log | sed 's/^/    /'
  else
    echo "    FEHLER: Vela ließ sich nicht installieren:"; tail -n 20 /tmp/vela.log | sed 's/^/      /'; exit 1
  fi
  pacman -Q mikos-vela | sed 's/^/    installiert: /'
  echo "    dazugekommen: $(pacman -Q | diff /tmp/vela.vorher - | grep -c '^>') Pakete"
  if [[ -f /usr/share/wayland-sessions/vela.desktop ]]; then
    grep -E '^(Name|Exec|DesktopNames)=' /usr/share/wayland-sessions/vela.desktop | sed 's/^/    Sitzung: /'
  else
    echo "    FEHLER: keine Sitzung /usr/share/wayland-sessions/vela.desktop"; exit 1
  fi
  refuse "Vela zweimal installieren" vela-installieren
  echo "    desktop-studio --vela (als Benutzer, nachher):"
  run_app desktop-studio --vela 2>&1 | grep -E '^(Installiert|Läuft|Hinweis)' | sed 's/^/      /'
  # Das Abbild von Arch lässt /usr/share/doc beim Installieren weg – dann fehlt der Stand aus STAND
  grep -E '^NoExtract.*usr/share/doc' /etc/pacman.conf | sed 's/^/    (pacman.conf: /; s/$/)/' || true
  if DESKTOP_STUDIO_OHNE_SNAPSHOT=1 "$H" vela-entfernen > /tmp/vela.log 2>&1; then
    tail -n 1 /tmp/vela.log | sed 's/^/    /'
  else
    echo "    FEHLER: Vela ließ sich nicht entfernen:"; tail -n 20 /tmp/vela.log | sed 's/^/      /'; exit 1
  fi
  pacman -Q mikos-vela > /dev/null 2>&1 && { echo "    FEHLER: mikos-vela ist noch installiert"; exit 1; }
  [[ -e /usr/share/wayland-sessions/vela.desktop ]] && { echo "    FEHLER: Sitzung noch da"; exit 1; }
  pacman -Q > /tmp/vela.nachher
  if cmp -s /tmp/vela.vorher /tmp/vela.nachher; then
    echo "    wieder genau die Pakete von vorher"
  else
    diff /tmp/vela.vorher /tmp/vela.nachher > /tmp/vela.diff || true
    if grep -q '^<' /tmp/vela.diff; then
      echo "    FEHLER: Pakete von vorher fehlen oder sind verändert:"; grep '^<' /tmp/vela.diff | sed 's/^/      /'; exit 1
    fi
    # Was bleibt, darf nur bleiben, weil ein anderes Paket es braucht – hier die Pakete, die die Probe
    # oben ohne ihre Abhängigkeiten installiert hat (pacman -Sdd); auf einem MikOS sind die längst da.
    mapfile -t left < <(sed -n 's/^> \([^ ]*\) .*/\1/p' /tmp/vela.diff)
    echo "    geblieben: ${#left[@]} Pakete, jeweils gebraucht von:"
    for p in "${left[@]}"; do
      printf '      %s ← %s\n' "$p" "$(LC_ALL=C pacman -Qi "$p" | sed -n 's/^Required By *: //p')"
    done
    orphans=$(pacman -Qdtq 2> /dev/null | grep -xF -f <(printf '%s\n' "${left[@]}") || true)
    if [[ -n $orphans ]]; then
      echo "    FEHLER: verwaist zurückgeblieben:"; sed 's/^/      /' <<< "$orphans"; exit 1
    fi
    echo "    keines davon verwaist"
  fi
fi
# Aktualisieren echt (seit 0.17): Ein kleines Paket steht in Fassung 1 da, eine eigene Paketquelle
# hat Fassung 2. Das Werkzeug aktualisiert das ganze System (pacman -Syu) und damit auch dieses.
if [[ -x /usr/lib/desktop-studio/system-aendern ]] && grep -q '^aktualisieren()' /usr/lib/desktop-studio/system-aendern; then
  echo "--- Aktualisieren echt (pacman -Syu über das Werkzeug):"
  H=/usr/lib/desktop-studio/system-aendern
  refuse "Argument" aktualisieren --dbonly
  install -d -o builder -g builder /build/upd /srv/probe-repo
  for v in 1 2; do
    as_builder bash -c 'cd /build/upd && printf "%s\n" "pkgname=probe-update" "pkgver=$1" "pkgrel=1" "pkgdesc=Probe" "arch=(any)" "license=(MIT)" \
      "package() { install -Dm644 /dev/null \"\$pkgdir/usr/share/probe-update/fassung-$1\"; }" > PKGBUILD && makepkg -f --noconfirm > /dev/null 2>&1' _ "$v" \
      || { echo "    FEHLER: Probe-Paket $v ließ sich nicht bauen"; exit 1; }
  done
  pacman -U --noconfirm /build/upd/probe-update-1-1-any.pkg.tar.zst > /dev/null 2>&1
  cp /build/upd/probe-update-2-1-any.pkg.tar.zst /srv/probe-repo/ && repo-add -q /srv/probe-repo/probe.db.tar.zst /srv/probe-repo/probe-update-2-1-any.pkg.tar.zst
  printf '\n[probe]\nSigLevel = Optional TrustAll\nServer = file:///srv/probe-repo\n' >> /etc/pacman.conf
  echo "    vorher: $(pacman -Q probe-update)"
  if DESKTOP_STUDIO_OHNE_SNAPSHOT=1 "$H" aktualisieren > /tmp/akt.log 2>&1; then
    grep -E '^(==>|Snapshot|Aktualisierung|Hinweis)|upgrading probe-update' /tmp/akt.log | sed 's/^/    /'
  else
    echo "    FEHLER: aktualisieren:"; tail -n 20 /tmp/akt.log | sed 's/^/      /'; exit 1
  fi
  [[ $(pacman -Q probe-update) == "probe-update 2-1" ]] && echo "    nachher: probe-update 2-1" \
    || { echo "    FEHLER: probe-update nicht aktualisiert ($(pacman -Q probe-update))"; exit 1; }
  pacman -Rdd --noconfirm probe-update > /dev/null 2>&1
  sed -i '/^\[probe\]$/,/^Server = file:\/\/\/srv\/probe-repo$/d' /etc/pacman.conf
fi
# Bootmenü echt (seit 0.17, nur im Container mit Sonderrechten – Ablauf „Probe“ mit „privilegiert“):
# eine FAT32-Partition unter /boot, Limine und seine Werkzeuge (limine-mkinitcpio-hook) und zwei
# Kernel, eingerichtet wie auf Mikes Rechner (BOOT_ORDER "*, *lts, …", zuletzt gewählten merken).
# Das Werkzeug legt den Standard-Kernel fest, trägt einen fehlenden Kernel ein, stellt nach einem
# Fehlschlag den vorherigen Stand her und lehnt eine eingetragene Prüfsumme ab.
if [[ -x /usr/lib/desktop-studio/system-aendern ]] && grep -q standard-kernel /usr/lib/desktop-studio/system-aendern; then
  echo "--- Bootmenü echt (Limine, limine-mkinitcpio-hook, FAT32 unter /boot):"
  H=/usr/lib/desktop-studio/system-aendern
  pacman -S --noconfirm --needed dosfstools > /dev/null 2>&1 || true
  install -d /boot
  truncate -s 700M /esp.img && mkfs.fat -F 32 -n ESP /esp.img > /dev/null
  if ! mount -o loop /esp.img /boot 2> /dev/null; then
    echo "    übersprungen: /boot lässt sich hier nicht einhängen (Probe ohne Sonderrechte)"
  else
    echo "    /boot: $(findmnt -no SOURCE,FSTYPE /boot)"
    [[ -s /etc/machine-id ]] || systemd-machine-id-setup > /dev/null 2>&1 || true
    printf 'timeout: 5\ndefault_entry: 2\nremember_last_entry: yes\n' > /boot/limine.conf
    install -d /etc/default
    printf '%s\n' 'ESP_PATH="/boot"' 'SKIP_UEFI=yes' \
      'KERNEL_CMDLINE[default]+="quiet nowatchdog splash rw rootflags=subvol=/@ root=UUID=11111111-2222-3333-4444-555555555555"' \
      'BOOT_ORDER="*, *lts, *fallback, Snapshots"' 'TARGET_OS_NAME="MikOS"' > /etc/default/limine
    t0=$SECONDS
    pacman -S --noconfirm --needed limine limine-mkinitcpio-hook mkinitcpio linux-cachyos linux-cachyos-lts > /tmp/limine.log 2>&1 \
      || { tail -n 30 /tmp/limine.log; echo "    FEHLER: Limine und Kernel ließen sich nicht installieren"; exit 1; }
    echo "    $(pacman -Q limine limine-mkinitcpio-hook linux-cachyos linux-cachyos-lts | paste -sd' ' | sed 's/ \([a-z]\)/, \1/g') ($(( SECONDS - t0 )) s)"
    menu() { limine-entry-tool --tree 2>/dev/null | sed -n 's/^[├└]─ //p' | paste -sd' '; }
    globals() { grep -E '^(default_entry|remember_last_entry):' /boot/limine.conf | paste -sd' '; }
    expect() {  # <Beschreibung> <erwartet> <tatsächlich>
      if [[ $2 == "$3" ]]; then echo "    $1: $3"; else echo "    FEHLER: $1: erwartet „$2“, ist „$3“"; exit 1; fi
    }
    expect "Bootmenü nach dem Installieren" "linux-cachyos linux-cachyos-lts" "$(menu)"
    echo "    desktop-studio --system (Ausschnitt):"
    run_app desktop-studio --system 2>&1 | grep -A3 '^Bootmenü' | sed 's/^/      /'
    cp /etc/default/limine /tmp/limine-default.anfang
    # 1. LTS als Standard
    t0=$SECONDS
    DESKTOP_STUDIO_OHNE_SNAPSHOT=1 "$H" standard-kernel lts > /tmp/std.log 2>&1 \
      || { tail -n 20 /tmp/std.log | sed 's/^/      /'; echo "    FEHLER: standard-kernel lts"; exit 1; }
    grep -E '^(BOOT_ORDER|Reihenfolge|Standard-Kernel)' /tmp/std.log | sed 's/^/    /'
    echo "    ($(( SECONDS - t0 )) s)"
    expect "Reihenfolge" "linux-cachyos-lts linux-cachyos" "$(menu)"
    expect "Einstellungen oben" "default_entry: 2 remember_last_entry: no" "$(globals)"
    expect "BOOT_ORDER" 'BOOT_ORDER="linux-cachyos-lts, *, *fallback, Snapshots"' "$(grep '^BOOT_ORDER=' /etc/default/limine)"
    [[ $(grep -c 'cmdline: quiet nowatchdog splash rw rootflags=subvol=/@ root=UUID=11111111-2222-3333-4444-555555555555' /boot/limine.conf) -ge 2 ]] \
      && echo "    Kernel-Parameter unverändert" || { echo "    FEHLER: Kernel-Parameter verändert"; grep cmdline /boot/limine.conf; exit 1; }
    ls /var/lib/desktop-studio/limine-default.vorher /var/lib/desktop-studio/limine.conf.vorher > /dev/null && echo "    Sicherungen unter /var/lib/desktop-studio"
    echo "    desktop-studio --system danach:"
    run_app desktop-studio --system 2>&1 | grep -A2 '^Bootmenü' | sed 's/^/      /'
    # 2. Ein weiterer Kernel kommt dazu: Der Standard bleibt vorne
    DESKTOP_STUDIO_OHNE_SNAPSHOT=1 "$H" kernel-installieren bore > /tmp/bore.log 2>&1 \
      || { tail -n 20 /tmp/bore.log | sed 's/^/      /'; echo "    FEHLER: kernel-installieren bore"; exit 1; }
    grep '^Hinweis' /tmp/bore.log | sed 's/^/    /' || true
    echo "    Bootmenü nach dem Installieren von BORE: $(menu)"
    expect "Standard bleibt vorne" "linux-cachyos-lts" "$(menu | cut -d' ' -f1)"
    menu | grep -qw linux-cachyos-bore || { echo "    FEHLER: linux-cachyos-bore fehlt im Bootmenü"; exit 1; }
    # 3. Zurück auf den Standard-Kernel von CachyOS
    DESKTOP_STUDIO_OHNE_SNAPSHOT=1 "$H" standard-kernel standard > /tmp/std.log 2>&1 \
      || { tail -n 20 /tmp/std.log | sed 's/^/      /'; echo "    FEHLER: standard-kernel standard"; exit 1; }
    expect "Standard wieder linux-cachyos" "linux-cachyos" "$(menu | cut -d' ' -f1)"
    expect "BOOT_ORDER" 'BOOT_ORDER="linux-cachyos, *, *fallback, Snapshots"' "$(grep '^BOOT_ORDER=' /etc/default/limine)"
    # 4. Ein Kernel fehlt im Bootmenü: eintragen; zweimal geht nicht
    limine-entry-tool --remove linux-cachyos-lts > /dev/null 2>&1
    run_app desktop-studio --system 2>&1 | grep '^  fehlt:' | sed 's/^/    vorher /'
    DESKTOP_STUDIO_OHNE_SNAPSHOT=1 "$H" bootmenue-eintragen lts > /tmp/ein.log 2>&1 \
      || { tail -n 20 /tmp/ein.log | sed 's/^/      /'; echo "    FEHLER: bootmenue-eintragen lts"; exit 1; }
    grep '^Im Bootmenü' /tmp/ein.log | sed 's/^/    /'
    menu | grep -qw linux-cachyos-lts && echo "    linux-cachyos-lts wieder im Bootmenü" || { echo "    FEHLER: nicht eingetragen"; exit 1; }
    refuse "Kernel, der schon im Bootmenü steht" bootmenue-eintragen lts
    refuse "Kernel, der nicht installiert ist" standard-kernel lqx
    # 5. limine-mkinitcpio schlägt fehl: alles wie vorher
    cp /etc/default/limine /tmp/limine-default.vorher; before_menu=$(menu); before_globals=$(globals)
    mv /usr/bin/limine-mkinitcpio /usr/bin/limine-mkinitcpio.echt
    printf '#!/bin/sh\necho "limine-mkinitcpio: Probe-Fehlschlag" >&2\nexit 1\n' > /usr/bin/limine-mkinitcpio; chmod 755 /usr/bin/limine-mkinitcpio
    if DESKTOP_STUDIO_OHNE_SNAPSHOT=1 "$H" standard-kernel lts > /tmp/std.log 2>&1; then
      echo "    FEHLER: trotz Fehlschlag gemeldet, es habe geklappt"; exit 1
    fi
    mv /usr/bin/limine-mkinitcpio.echt /usr/bin/limine-mkinitcpio
    tail -n 1 /tmp/std.log | sed 's/^/    Meldung: /'
    cmp -s /tmp/limine-default.vorher /etc/default/limine && echo "    /etc/default/limine wie vorher" || { echo "    FEHLER: /etc/default/limine verändert"; diff /tmp/limine-default.vorher /etc/default/limine; exit 1; }
    expect "Einstellungen oben wie vorher" "$before_globals" "$(globals)"
    expect "Reihenfolge wie vorher" "$before_menu" "$(menu)"
    # 6. eingetragene Prüfsumme: nichts ändern
    echo 'ENABLE_ENROLL_LIMINE_CONFIG=yes' >> /etc/default/limine
    refuse "eingetragene Prüfsumme der limine.conf" standard-kernel lts
    sed -i '/^ENABLE_ENROLL_LIMINE_CONFIG=yes$/d' /etc/default/limine
    echo "    Bootmenü am Ende: $(menu); $(globals)"
  fi
fi
if [[ -f /build/mikos/apps/desktop-studio/testdata/system-beispiel.sh ]]; then
  as_builder bash /build/mikos/apps/desktop-studio/testdata/system-beispiel.sh "$T/system-beispiel"
  echo "--- desktop-studio --vela (Beispieldaten):"
  run_app env DESKTOP_STUDIO_SYSTEM_ROOT="$T/system-beispiel/root" PATH="$T/system-beispiel/stubs:$T/stubs:$PATH" \
    desktop-studio --vela 2>&1 | sed 's/^/    /'
  echo "--- desktop-studio --drucker (Beispieldaten):"
  run_app env DESKTOP_STUDIO_SYSTEM_ROOT="$T/system-beispiel/root" PATH="$T/system-beispiel/stubs:$T/stubs:$PATH" \
    desktop-studio --drucker 2>&1 | sed 's/^/    /'
  echo "--- desktop-studio --system (Beispieldaten):"
  run_app env DESKTOP_STUDIO_SYSTEM_ROOT="$T/system-beispiel/root" PATH="$T/system-beispiel/stubs:$T/stubs:$PATH" \
    desktop-studio --system 2>&1 | sed 's/^/    /'
  as_builder mkdir -p "$T/shots-system"
  run_app env DESKTOP_STUDIO_SYSTEM_ROOT="$T/system-beispiel/root" PATH="$T/system-beispiel/stubs:$T/stubs:$PATH" \
    QT_QPA_PLATFORM="offscreen:configfile=$T/screens.json" QT_QUICK_BACKEND=software DESKTOP_STUDIO_SHOTS="$T/shots-system" \
    timeout 240 desktop-studio --selftest 2>&1 | grep -E 'Selbsttest( System| Updates| Rückfragen?| Ändern| Bootmenü| Standard[^:]*| Drucker[^:]*| Testseite| Vela[^:]*|: )' | sed 's/^/    /'
  [[ -f "$T/shots-system/6-system.png" ]] && cp "$T/shots-system/6-system.png" "$T/shots/6-system-beispiel.png"
  [[ -f "$T/shots-system/6-system-rueckfrage.png" ]] && cp "$T/shots-system/6-system-rueckfrage.png" "$T/shots/6-system-beispiel-rueckfrage.png"
  [[ -f "$T/shots-system/6-system-standard.png" ]] && cp "$T/shots-system/6-system-standard.png" "$T/shots/6-system-beispiel-standard.png"
  grep -F 'system-aendern' "$T/stubs.log" | tail -n 3 | sed 's/^/    über pkexec (Attrappe): /' || true
  [[ -f "$T/shots-system/6-system-ende.png" ]] && cp "$T/shots-system/6-system-ende.png" "$T/shots/6-system-beispiel-ende.png"
  for f in 7-drucker 7-drucker-rueckfrage 7-drucker-ende; do
    [[ -f "$T/shots-system/$f.png" ]] && cp "$T/shots-system/$f.png" "$T/shots/${f/drucker/drucker-beispiel}.png"
  done
  for f in 8-vela 8-vela-rueckfrage 8-vela-ende; do
    [[ -f "$T/shots-system/$f.png" ]] && cp "$T/shots-system/$f.png" "$T/shots/${f/vela/vela-beispiel}.png"
  done
  as_builder mkdir -p "$T/shots-system-schmal"
  run_app env DESKTOP_STUDIO_SYSTEM_ROOT="$T/system-beispiel/root" PATH="$T/system-beispiel/stubs:$T/stubs:$PATH" \
    QT_QPA_PLATFORM="offscreen:configfile=$T/screens.json" QT_QUICK_BACKEND=software DESKTOP_STUDIO_SHOTS="$T/shots-system-schmal" \
    DESKTOP_STUDIO_SELFTEST_SIZE="${PROBE_NARROW:-640x900}" timeout 240 desktop-studio --selftest > /dev/null 2>&1 || true
  [[ -f "$T/shots-system-schmal/6-system.png" ]] && cp "$T/shots-system-schmal/6-system.png" "$T/shots/6-system-beispiel-schmal.png"
  [[ -f "$T/shots-system-schmal/7-drucker.png" ]] && cp "$T/shots-system-schmal/7-drucker.png" "$T/shots/7-drucker-beispiel-schmal.png"
  [[ -f "$T/shots-system-schmal/8-vela.png" ]] && cp "$T/shots-system-schmal/8-vela.png" "$T/shots/8-vela-beispiel-schmal.png"
fi
echo "--- Kopien im Benutzerordner nach dem Umstellen auf hell:"
ls "$T/home/.config/gtk-4.0" "$T/home/.themes" 2>&1 | sed 's/^/    /'
echo "--- desktop-studio --print in der hellen Darstellung (Farbschema und Icons von Hand umgestellt):"
as_builder sed -i 's/^ColorScheme=.*/ColorScheme=ColloidLightNord/; s/^Theme=Colloid-Nord-Dark$/Theme=Colloid-Nord-Light/' "$T/home/.config/kdeglobals"
run_app desktop-studio --print | sed 's/^/    /'
echo "--- exportierte Theme-Datei:"; sed 's/^/    /' "$T/home/export/selbsttest.json" 2>/dev/null || echo "    keine"
for f in "$T"/shots/*.png; do
  [[ -f "$f" && $SHOTS != 0 ]] || continue
  echo "-----BEGIN $(basename "$f")-----"
  base64 -w 160 "$f"
  echo "-----END $(basename "$f")-----"
done
exit "$rc"
