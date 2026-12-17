#!/usr/bin/env bash
# Probe (17.12.2026), zweiter Teil zu probe-flatpakpaket.sh: (A) Einrichten nur für den Benutzer, wenn die Laufzeit
# noch nirgends liegt – reicht die Quelle Flathub des Systems? (B) Ältere Datei, dann die neuere: Welcher Aufruf
# bringt die neuere Fassung? Wegwerf-Container, ändert nichts.
set -u
zeige() { echo; echo "### $*"; }
pacman -Sy --noconfirm --needed flatpak python > /dev/null 2>&1
kopf=(-H "Accept: application/vnd.github+json"); [[ -n ${GH_TOKEN:-} ]] && kopf+=(-H "Authorization: Bearer $GH_TOKEN")
mkdir -p /tmp/p; cd /tmp/p || exit 1
curl -sSL "${kopf[@]}" "https://api.github.com/repos/rustdesk/rustdesk/releases?per_page=6" > r.json
python3 - <<'PY' > dateien.txt
import json
n = 0
for r in json.load(open("r.json")):
    if r.get("prerelease") or r.get("draft"): continue
    for a in r.get("assets", []):
        if a["name"].endswith("x86_64.flatpak"):
            print(r["tag_name"], a["browser_download_url"]); n += 1
    if n >= 2: break
PY
cat dateien.txt
read -r neu_tag neu_url < <(sed -n 1p dateien.txt); read -r alt_tag alt_url < <(sed -n 2p dateien.txt)
[[ -n ${alt_url:-} ]] || { echo "keine zwei Releases mit .flatpak"; exit 0; }
curl -sSL -o neu.flatpak "$neu_url"; curl -sSL -o alt.flatpak "$alt_url"; ls -l ./*.flatpak
useradd -m probe 2> /dev/null; cp ./*.flatpak /home/probe/; chown probe /home/probe/*.flatpak
als() { su probe -c "cd; export XDG_RUNTIME_DIR=/tmp/rt; mkdir -p \$XDG_RUNTIME_DIR; $1"; }

zeige "A) nur für den Benutzer, Laufzeit liegt nirgends; Quellen: $(flatpak remotes --columns=name,installation | tr '\n\t' ' :')"
als 'flatpak install --user --noninteractive -y --bundle ~/alt.flatpak 2>&1 | grep -v end-of-life | tail -8; echo "ende=${PIPESTATUS[0]}"; flatpak list --columns=application,branch,origin,installation; flatpak remotes --columns=name,url,installation'
if ! als 'flatpak info --user com.rustdesk.RustDesk' > /dev/null 2>&1; then
  zeige "A2) mit Flathub als Quelle des Benutzers"
  als 'flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo; echo "remote-add ende=$?"; flatpak install --user --noninteractive -y --bundle ~/alt.flatpak 2>&1 | grep -v end-of-life | tail -8; echo "ende=${PIPESTATUS[0]}"; flatpak list --columns=application,branch,origin,installation; du -sh ~/.local/share/flatpak'
fi
stand() { als 'flatpak info --user com.rustdesk.RustDesk 2>&1 | grep -E "^ *(Commit|Date|Version)"'; }
zeige "B) Stand mit der älteren Datei ($alt_tag)"; stand
zeige "B1) neuere Datei ($neu_tag) ohne Zusatz"; als 'flatpak install --user --noninteractive -y --bundle ~/neu.flatpak 2>&1 | grep -v end-of-life | tail -3; echo "ende=${PIPESTATUS[0]}"'; stand
zeige "B2) neuere Datei mit --or-update"; als 'flatpak install --user --noninteractive -y --or-update --bundle ~/neu.flatpak 2>&1 | grep -v end-of-life | tail -3; echo "ende=${PIPESTATUS[0]}"'; stand
zeige "B3) Daten der App anlegen, dann neuere Datei mit --reinstall"
als 'mkdir -p ~/.var/app/com.rustdesk.RustDesk/config && echo bleibt > ~/.var/app/com.rustdesk.RustDesk/config/probe.txt'
als 'flatpak install --user --noninteractive -y --reinstall --bundle ~/neu.flatpak 2>&1 | grep -v end-of-life | tail -4; echo "ende=${PIPESTATUS[0]}"'; stand
als 'cat ~/.var/app/com.rustdesk.RustDesk/config/probe.txt 2>&1; flatpak list --columns=application,branch,origin,installation'
zeige "B4) zurück auf die ältere Datei mit --reinstall (geht ein Rückschritt?)"
als 'flatpak install --user --noninteractive -y --reinstall --bundle ~/alt.flatpak 2>&1 | grep -v end-of-life | tail -3; echo "ende=${PIPESTATUS[0]}"'; stand
zeige "C) für alle als gewöhnlicher Benutzer ohne Anmeldedialog (im Container gibt es keinen)"
als 'flatpak install --system --noninteractive -y --bundle ~/neu.flatpak 2>&1 | grep -v end-of-life | tail -3; echo "ende=${PIPESTATUS[0]}"'
zeige "D) keine Flatpak-Datei"; echo "nur Text" > /home/probe/falsch.flatpak; als 'flatpak install --user --noninteractive -y --bundle ~/falsch.flatpak 2>&1 | tail -2; echo "ende=${PIPESTATUS[0]}"'
