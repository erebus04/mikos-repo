#!/usr/bin/env bash
# Probe (17.12.2026): Lässt sich eine Flatpak-Datei (.flatpak, „Bundle“) aus dem Release eines Projekts so
# einrichten wie ein AppImage? Fragen: Welche Projekte tragen beides? Was sagt die Datei vor dem Einrichten
# (Kennung, Laufzeit, Rechte)? Was legt flatpak an (Quelle „…-origin“)? Gibt es danach Updates über flatpak?
# Wie kommt eine neuere Datei darüber? Geht es für den Benutzer allein? Wegwerf-Container, ändert nichts.
set -u
zeige() { echo; echo "### $*"; }
pacman -Sy --noconfirm --needed flatpak python python-gobject file > /dev/null 2>&1
zeige "Fassung"; flatpak --version
kopf=(-H "Accept: application/vnd.github+json"); [[ -n ${GH_TOKEN:-} ]] && kopf+=(-H "Authorization: Bearer $GH_TOKEN")
mkdir -p /tmp/p; cd /tmp/p || exit 1

zeige "Was die Releases tragen (AppImage, .flatpak, .flatpakref)"
for r in rustdesk/rustdesk LizardByte/Sunshine OrcaSlicer/OrcaSlicer bambulab/BambuStudio FreeTubeApp/FreeTube Heroic-Games-Launcher/HeroicGamesLauncher zen-browser/desktop moonlight-stream/moonlight-qt localsend/localsend obsidianmd/obsidian-releases Vencord/Vesktop ente-io/photos-desktop; do
  curl -sSL "${kopf[@]}" "https://api.github.com/repos/$r/releases/latest" > "$(tr / _ <<< "$r").json"
  python3 - "$r" "$(tr / _ <<< "$r").json" <<'PY'
import json, sys
r, f = sys.argv[1:]
try: d = json.load(open(f))
except Exception as e: print("==", r, "nicht lesbar", e); raise SystemExit
print("==", r, d.get("tag_name"), d.get("published_at"), d.get("message", ""))
for a in d.get("assets", []):
    n = a["name"].lower()
    if n.endswith((".appimage", ".flatpak", ".flatpakref", ".flatpakrepo")):
        print("   %-70s %5d MiB  %s  %s" % (a["name"], a["size"] >> 20, (a.get("digest") or "ohne Prüfsumme")[:23], a.get("content_type")))
PY
done

# die kleinste .flatpak-Datei für x86_64 nehmen
read -r url name groesse digest < <(python3 - <<'PY'
import json, glob
best = None
for f in glob.glob("*.json"):
    try: d = json.load(open(f))
    except Exception: continue
    for a in d.get("assets", []):
        n = a["name"].lower()
        if n.endswith(".flatpak") and not any(x in n for x in ("aarch64", "arm64", "armv7")):
            if best is None or a["size"] < best["size"]: best = a
if best: print(best["browser_download_url"], best["name"], best["size"], best.get("digest") or "-")
PY
)
[[ -n ${url:-} ]] || { echo "keine .flatpak-Datei gefunden"; exit 0; }
zeige "Datei: $name ($groesse Bytes, $digest)"
curl -sSL -o app.flatpak "$url"; echo "curl ende=$? groesse=$(stat -c %s app.flatpak) sha256=$(sha256sum app.flatpak | cut -c1-64)"
zeige "Woran erkennt man die Datei? (file, erste Bytes)"; file app.flatpak; od -A d -c app.flatpak | head -4

zeige "Vor dem Einrichten lesen (libflatpak über python-gobject)"
python3 - <<'PY'
import gi
gi.require_version("Flatpak", "1.0")
from gi.repository import Flatpak, Gio
b = Flatpak.BundleRef.new(Gio.File.new_for_path("/tmp/p/app.flatpak"))
print("ref:", b.format_ref(), "| Quelle:", b.get_origin(), "| Laufzeit-Quelle:", b.get_runtime_repo_url(), "| Größe eingerichtet:", b.get_installed_size())
m = b.get_metadata(); print("--- metadata"); print(m.get_data().decode(errors="replace")[:1800] if m else "keine")
a = b.get_appstream(); print("--- appstream:", len(a.get_data()) if a else 0, "Bytes (gzip)")
for s in (64, 128):
    i = b.get_icon(s); print("--- Symbol", s, ":", len(i.get_data()) if i else 0, "Bytes")
PY
echo "python ende=$?"

zeige "1) Einrichten für alle, ohne dass Flathub Quelle ist"
flatpak remotes --system --columns=name,url; echo "(Quellen ende=$?)"
flatpak install --system --noninteractive -y --bundle /tmp/p/app.flatpak 2>&1 | tail -6; echo "ende=${PIPESTATUS[0]}"
flatpak remotes --system --columns=name,url,options

zeige "2) mit Flathub als Quelle des Systems (so ist MikOS eingerichtet)"
flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo; echo "remote-add ende=$?"
SECONDS=0
flatpak install --system --noninteractive -y --bundle /tmp/p/app.flatpak 2>&1 | tail -12; echo "ende=${PIPESTATUS[0]} nach ${SECONDS}s"
zeige "Was ist da"; flatpak list --system --columns=application,version,branch,origin,installation,size
zeige "Quellen danach"; flatpak remotes --system --columns=name,title,url,options
app=$(flatpak list --system --app --columns=application | head -1); echo "App: $app"
zeige "info"; flatpak info --system "$app" 2>&1 | head -22
zeige "Rechte"; flatpak info --system --show-permissions "$app" 2>&1 | head -30
zeige "Starter"; ls -la /var/lib/flatpak/exports/share/applications/ 2>&1 | head; grep -E '^(Name|Exec|Icon|X-Flatpak)=' "/var/lib/flatpak/exports/share/applications/$app.desktop" 2>&1 | head -8
zeige "Updates über flatpak?"; flatpak remote-ls --updates --system --columns=application,origin 2>&1 | head -5; echo "ende=${PIPESTATUS[0]}"
flatpak update --system --noninteractive -y 2>&1 | tail -5; echo "update ende=${PIPESTATUS[0]}"

zeige "3) dieselbe Datei noch einmal: ohne Zusatz, --or-update, --reinstall"
flatpak install --system --noninteractive -y --bundle /tmp/p/app.flatpak 2>&1 | tail -3; echo "ohne ende=${PIPESTATUS[0]}"
flatpak install --system --noninteractive -y --or-update --bundle /tmp/p/app.flatpak 2>&1 | tail -3; echo "or-update ende=${PIPESTATUS[0]}"
flatpak install --system --noninteractive -y --reinstall --bundle /tmp/p/app.flatpak 2>&1 | tail -3; echo "reinstall ende=${PIPESTATUS[0]}"
flatpak list --system --app --columns=application,version,origin

zeige "4) für den Benutzer allein (Laufzeit liegt beim System, keine eigene Quelle)"
useradd -m probe 2> /dev/null
cp app.flatpak /home/probe/ && chown probe /home/probe/app.flatpak
su probe -c 'cd; export XDG_RUNTIME_DIR=/tmp/rt; mkdir -p $XDG_RUNTIME_DIR; flatpak install --user --noninteractive -y --bundle ~/app.flatpak 2>&1 | tail -6; echo "ende=${PIPESTATUS[0]}"; flatpak list --columns=application,origin,installation; flatpak remotes --columns=name,url,options; ls ~/.local/share/flatpak/exports/share/applications/ 2>&1'

zeige "5) Entfernen: verschwindet die Quelle …-origin mit?"
flatpak uninstall --system --noninteractive -y "$app" 2>&1 | tail -3; echo "ende=${PIPESTATUS[0]}"
flatpak remotes --system --columns=name,url; flatpak list --system --columns=application,origin
zeige "Platz"; du -sh /var/lib/flatpak 2> /dev/null
