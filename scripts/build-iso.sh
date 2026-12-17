#!/usr/bin/env bash
# Baut das MikOS-ISO (auf Basis des offiziellen Arch-ISO) und veröffentlicht es im Release "iso"
# dieses Repos. Läuft im
# GitHub-Bau in einem Arch-Linux-Container mit erweiterten Rechten (mkarchiso braucht sie), als root.
# Der eigentliche Bau ist iso/build.sh aus dem Quell-Repo – dasselbe Skript wie beim Bau von Hand.
#
# Drei Schritte, jeder ein eigener Aufruf (im Ablauf iso.yml je ein Schritt desselben Jobs, die Dateien bleiben
# dazwischen liegen):
#
#   build-iso.sh bauen              baut das ISO – ohne Zugangsdaten
#   build-iso.sh pruefen            prüft es mit scripts/iso-probe.sh, bei einem Fehlschlag ein zweites Mal; endet mit
#                                   0 (bestanden), 1 (gescheitert) oder 2 (nicht vollständig geprüft)
#   build-iso.sh veroeffentlichen   legt es im Release ab – nur wenn die Prüfung bestanden ist. Mit
#                                   MIKOS_TROTZDEM=true auch sonst; das steht dann in der Beschreibung des Release.
#
# Umgebung: GITHUB_WORKSPACE, GITHUB_SHA; zum Veröffentlichen GITHUB_REPOSITORY und GH_TOKEN (Schreibrecht auf
# Releases). MIKOS_ISO_COMMIT: der Commit von erebus04/mikos, aus dem gebaut wird (sonst der Stand des Zweigs zu
# Beginn). MIKOS_PROBE_FALL: Gegenprobe für die Prüfung (siehe iso-probe.sh) – ein solcher Lauf veröffentlicht nie.
set -euo pipefail

ROOT="$(cd "$(dirname "$(realpath "$0")")/.." && pwd)"
SCHRITT="${1:?Aufruf: build-iso.sh bauen|pruefen|veroeffentlichen}"
: "${GITHUB_WORKSPACE:?}"
# shellcheck disable=SC1091
. "$ROOT/iso.conf"
TAG="iso"
PART_SIZE=1900M        # GitHub nimmt je Datei eines Release höchstens 2 GiB an
STAND="$GITHUB_WORKSPACE/iso-stand.env"       # was der Bau den folgenden Schritten mitgibt
PROBE="$GITHUB_WORKSPACE/iso-probe"           # Protokolle der Prüfung; status.txt nennt das Ergebnis

step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'FEHLER: %s\n' "$*" >&2; exit 1; }

case "$SCHRITT" in bauen|pruefen|veroeffentlichen) ;; *) die "Unbekannter Schritt: $SCHRITT (bauen, pruefen, veroeffentlichen)" ;; esac

# =============================================================================================
if [[ $SCHRITT == bauen ]]; then
: "${GITHUB_SHA:?}"
unset GH_TOKEN GITHUB_TOKEN     # der Bau braucht keine Zugangsdaten und soll auch keine sehen
rm -rf "$PROBE" "$STAND"

# ---------------------------------------------------------------------------------------------
step "Platz schaffen"
# Die Bau-Rechner von GitHub bringen viel vorinstallierte Software mit, die hier niemand braucht.
# Ihre Ordner sind unter /hostjunk eingehängt (siehe iso.yml); leeren gibt rund 25 GB frei.
df -h "$GITHUB_WORKSPACE" | sed 's/^/    /'
for d in /hostjunk/*/; do
  [[ -d "$d" ]] && find "$d" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true
done
df -h "$GITHUB_WORKSPACE" | sed 's/^/    /'

# ---------------------------------------------------------------------------------------------
step "Bauwerkzeuge"
pacman-key --init > /dev/null 2>&1 || true
pacman -Syu --noconfirm --needed archiso git github-cli sudo curl libarchive squashfs-tools \
  qemu-system-x86 edk2-ovmf python-pillow socat > /tmp/pacman.log 2>&1 || { tail -n 30 /tmp/pacman.log; exit 1; }
echo "    archiso $(pacman -Q archiso | cut -d' ' -f2)"

id builder >/dev/null 2>&1 || useradd -m builder
echo "builder ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/builder
chmod 440 /etc/sudoers.d/builder

# ---------------------------------------------------------------------------------------------
step "ISO bauen"
src="$GITHUB_WORKSPACE/MikOS"
install -d -o builder -g builder "$GITHUB_WORKSPACE"
# Erst den Commit festhalten, dann genau ihn bauen: Ein Commit, der während des Baus dazukommt, ändert dieses ISO
# nicht, und iso-state.txt nennt den Stand, aus dem es wirklich entstanden ist.
ISO_COMMIT="${MIKOS_ISO_COMMIT:-}"
[[ -n $ISO_COMMIT ]] || ISO_COMMIT=$(git ls-remote "$ISO_SOURCE_URL" "refs/heads/$ISO_SOURCE_BRANCH" | cut -f1)
[[ $ISO_COMMIT =~ ^[0-9a-f]{40}$ ]] || die "Der Stand von $ISO_SOURCE_URL ($ISO_SOURCE_BRANCH) ließ sich nicht ermitteln."
sudo -H -u builder git clone -q --branch "$ISO_SOURCE_BRANCH" "$ISO_SOURCE_URL" "$src"
sudo -H -u builder git -C "$src" -c advice.detachedHead=false checkout -q --detach "$ISO_COMMIT" 2> /dev/null \
  || die "Der festgehaltene Commit $ISO_COMMIT ist in $ISO_SOURCE_URL nicht mehr zu finden."
[[ $(sudo -H -u builder git -C "$src" rev-parse HEAD) == "$ISO_COMMIT" ]] || die "Ausgecheckt ist nicht der festgehaltene Commit $ISO_COMMIT."
echo "    Quell-Stand: $ISO_COMMIT  $(sudo -H -u builder git -C "$src" log -1 --format='%s' | cut -c1-80)"
sudo -H -u builder env MIKOS_ISO_NEED_GB=12 bash "$src/iso/build.sh"

out="$src/iso/out"
iso="$(find "$out" -maxdepth 1 -name 'mikos-*.iso' -printf '%f\n' | sort | tail -n 1)"
[[ -n "$iso" ]] || die "Der Bau hat kein ISO erzeugt."
cd "$out"
size=$(stat -c %s "$iso")
sum="$(sha256sum "$iso" | cut -d' ' -f1)"
echo "    $iso: $(( size / 1024 / 1024 )) MiB, sha256 $sum"
# GitHub nimmt je Datei eines Release höchstens 2 GiB an. Ab 2000 MiB legt „veroeffentlichen“ das ISO deshalb in
# Teilen ab (siehe unten) – wer es lädt, muss sie zusammensetzen. Damit das nicht überrascht, meldet der Lauf es
# vorher: als Warnung in seiner Übersicht, sobald weniger als 50 MiB fehlen.
if (( size >= 2000 * 1024 * 1024 )); then
  echo "::warning title=ISO über 2000 MiB::Das ISO hat $(( size / 1024 / 1024 )) MiB und wird in Teilen abgelegt. Schlanker machen: iso/live-pakete.txt im Quell-Repo."
elif (( size >= 1950 * 1024 * 1024 )); then
  echo "::warning title=ISO fast 2000 MiB::Das ISO hat $(( size / 1024 / 1024 )) MiB. Ab 2000 MiB wird es in Teilen abgelegt (Grenze von GitHub je Datei). Schlanker machen: iso/live-pakete.txt im Quell-Repo."
fi

[[ -f "$out/${iso%.iso}.pkgs.txt" ]] || echo "    Hinweis: keine Paketliste (.pkgs.txt) neben dem ISO"
{
  printf 'src=%q\n' "$src"; printf 'out=%q\n' "$out"; printf 'iso=%q\n' "$iso"
  printf 'size=%q\n' "$size"; printf 'sum=%q\n' "$sum"; printf 'ISO_COMMIT=%q\n' "$ISO_COMMIT"
} > "$STAND"
exit 0
fi

[[ -f $STAND ]] || die "Es gibt kein gebautes ISO (erst: build-iso.sh bauen)."
# shellcheck disable=SC1090
. "$STAND"
[[ -f "$out/$iso" ]] || die "Das gebaute ISO $out/$iso ist nicht mehr da."

# =============================================================================================
if [[ $SCHRITT == pruefen ]]; then
unset GH_TOKEN GITHUB_TOKEN
step "ISO prüfen (scripts/iso-probe.sh)"
# Der Paketbau hat die Werkzeuge der Prüfung schon installiert. Scheitert die Prüfung, läuft sie ein zweites Mal:
# Die Installation wird über die Tastatur bedient und lädt rund 3 GB aus dem Netz – ein einzelner Ausrutscher
# soll kein ISO aufhalten. Zweimal gescheitert ist gescheitert.
rm -rf "$PROBE"; mkdir -p "$PROBE"
anlauf=1; rc=0
bash "$ROOT/scripts/iso-probe.sh" "$out/$iso" "$PROBE/anlauf-1" || rc=$?
if (( rc == 1 )); then
  step "ISO prüfen – zweiter Anlauf (der erste ist gescheitert)"
  anlauf=2; rc=0
  bash "$ROOT/scripts/iso-probe.sh" "$out/$iso" "$PROBE/anlauf-2" || rc=$?
fi
case "$rc" in
  0) status=bestanden ;;
  2) status=ungeprueft ;;
  *) status=gescheitert ;;
esac
{
  echo "status=$status"
  echo "anlaeufe=$anlauf"
  echo "pruefungen=$(grep -c '^bestanden ' "$PROBE/anlauf-$anlauf/ergebnis.txt" 2> /dev/null || true)"
  echo "gegenprobe=${MIKOS_PROBE_FALL:-}"
  echo "sum=$sum"
} > "$PROBE/status.txt"
step "Ergebnis der Prüfung: $status (Anläufe: $anlauf)"
case "$status" in
  bestanden)   exit 0 ;;
  ungeprueft)  echo "    Nicht vollständig geprüft – das ISO gilt nicht als geprüft und wird nicht veröffentlicht."; exit 2 ;;
  *)           echo "    Gescheitert – das ISO wird nicht veröffentlicht."; exit 1 ;;
esac
fi

# =============================================================================================
# veroeffentlichen
: "${GITHUB_REPOSITORY:?}" "${GH_TOKEN:?}"
R=(-R "$GITHUB_REPOSITORY")
cd "$out"
step "Freigabe"
# Veröffentlicht wird nur ein ISO, dessen Prüfung bestanden ist – und zwar genau dieses (Prüfsumme). Ohne Ergebnis
# (Prüfung nicht gelaufen, abgebrochen) gilt es als nicht geprüft.
status=fehlt; anlaeufe=0; pruefungen=0; gegenprobe=""; geprueft_sum=""
if [[ -f $PROBE/status.txt ]]; then
  while IFS='=' read -r k v; do
    case "$k" in status) status=$v ;; anlaeufe) anlaeufe=$v ;; pruefungen) pruefungen=$v ;; gegenprobe) gegenprobe=$v ;; sum) geprueft_sum=$v ;; esac
  done < "$PROBE/status.txt"
fi
[[ "$(sha256sum "$iso" | cut -d' ' -f1)" == "$sum" ]] || die "Das ISO hat sich seit dem Bau verändert."
[[ $status == fehlt || $geprueft_sum == "$sum" ]] || die "Geprüft wurde ein anderes ISO als das gebaute."
# Die Start-Probe davor (Installation mit demselben Installer, Start, Snapshot, verschlüsselte Platte – im Ablauf
# die Jobs vor dem Bau): Der Ablauf nennt ihr Ergebnis. Leer heißt: nicht Teil dieses Aufrufs.
vorab="${MIKOS_START_PROBE:-}"
[[ -z $gegenprobe && -z ${MIKOS_PROBE_FALL:-} ]] || die "Dieser Lauf ist eine Gegenprobe der Prüfung (${gegenprobe:-$MIKOS_PROBE_FALL}) – er veröffentlicht nichts."
trotzdem=0
[[ -z $vorab || $vorab == success ]] || [[ $status != bestanden ]] || status=startprobe
case "$status" in
  bestanden)
    echo "    Prüfung bestanden ($pruefungen Prüfungen, Anläufe: $anlaeufe)${vorab:+; Start-Probe davor bestanden}" ;;
  *)
    case "$status" in
      startprobe)  grund="Die Start-Probe vor dem Bau (Installation, Start, Snapshot, verschlüsselte Platte) ist nicht bestanden ($vorab)." ;;
      gescheitert) grund="Die Prüfung ist gescheitert." ;;
      ungeprueft)  grund="Das ISO ist nicht vollständig geprüft (die Testumgebung fehlte)." ;;
      *)           grund="Für dieses ISO gibt es kein Ergebnis einer Prüfung." ;;
    esac
    [[ ${MIKOS_TROTZDEM:-false} == true ]] || die "$grund Es wird nicht veröffentlicht. (Im Ablauf „ISO bauen“ gibt es dafür den Schalter „trotzdem veröffentlichen“.)"
    trotzdem=1
    echo "    $grund Es wird auf ausdrückliche Anforderung trotzdem veröffentlicht – das steht in der Beschreibung des Release." ;;
esac

# ---------------------------------------------------------------------------------------------
step "Für die Ablage vorbereiten"
files=()
if (( size >= 2000 * 1024 * 1024 )); then
  split -b "$PART_SIZE" -d -a 1 --numeric-suffixes=1 "$iso" "$iso.part"
  mapfile -t files < <(find . -maxdepth 1 -name "$iso.part*" -printf '%f\n' | sort)
  echo "    geteilt in ${#files[@]} Teile: ${files[*]}"
  # Probe: zusammengesetzt muss wieder dieselbe Prüfsumme herauskommen
  [[ "$(cat "${files[@]}" | sha256sum | cut -d' ' -f1)" == "$sum" ]] || die "Die Teile ergeben nicht das ISO."
else
  files=("$iso")
fi
printf '%s  %s\n' "$sum" "$iso" > "$iso.sha256"
pkgs="${iso%.iso}.pkgs.txt"
ISO_SOURCE_DIR="$src" bash "$ROOT/scripts/iso-state.sh" > iso-state.txt
grep -qxF "quell-commit $ISO_COMMIT" iso-state.txt || die "iso-state.txt nennt nicht den Commit, aus dem gebaut wurde."

{
  echo "Live- und Installationsmedium von MikOS, gebaut am $(TZ=Europe/Berlin date '+%d.%m.%Y um %H:%M Uhr')."
  echo
  echo "| | |"
  echo "|---|---|"
  echo "| Datei | \`$iso\` |"
  echo "| Größe | $(( size / 1024 / 1024 )) MiB |"
  echo "| SHA-256 | \`$sum\` |"
  echo "| Quell-Stand | [\`${ISO_COMMIT:0:12}\`](https://github.com/erebus04/mikos/commit/$ISO_COMMIT) (erebus04/mikos, Zweig $ISO_SOURCE_BRANCH) |"
  lauf="${GITHUB_SERVER_URL:-https://github.com}/$GITHUB_REPOSITORY/actions/runs/${GITHUB_RUN_ID:-}"
  if (( trotzdem )); then
    echo "| Prüfung | **nicht bestanden – trotzdem veröffentlicht** (auf ausdrückliche Anforderung; [Lauf]($lauf)) |"
  else
    echo "| Prüfung | bestanden: $pruefungen Prüfungen in QEMU mit UEFI – Live-System, Installation, erster Start$( (( anlaeufe > 1 )) && echo ' (im zweiten Anlauf)')$([[ $vorab == success ]] && echo '; davor Installation mit Snapshot-Start, auch mit verschlüsselter Platte') ([Lauf]($lauf)) |"
  fi
  echo
  if (( ${#files[@]} > 1 )); then
    echo "GitHub nimmt je Datei höchstens 2 GiB an, deshalb liegt das ISO in ${#files[@]} Teilen hier."
    echo "Alle Teile in denselben Ordner laden und zusammensetzen:"
    echo
    echo "**Windows** (Eingabeaufforderung im Download-Ordner):"
    echo '```'
    printf 'copy /b %s %s\n' "$(IFS=+; echo "${files[*]}")" "$iso"
    echo "certutil -hashfile $iso SHA256"
    echo '```'
    echo "**Linux:**"
    echo '```'
    echo "cat ${files[*]} > $iso"
    echo "sha256sum -c $iso.sha256"
    echo '```'
    echo "Die Prüfsumme muss mit der oben übereinstimmen. Die Teile können danach gelöscht werden."
  else
    echo "Prüfen unter Linux: \`sha256sum -c $iso.sha256\`, unter Windows: \`certutil -hashfile $iso SHA256\`."
  fi
  echo
  if (( trotzdem )); then
    echo "> **Achtung:** $grund Dieses ISO wurde trotzdem veröffentlicht. Vor dem Einsatz auf einem echten Rechner in einer virtuellen Maschine ausprobieren."
    echo
  fi
  echo "Testen und Installieren: siehe [iso/README.md](https://github.com/erebus04/mikos/blob/main/iso/README.md)."
  echo
  echo "**Lizenzen und Quelltext:** Das ISO besteht aus Paketen von Arch Linux (Profil releng von archiso, dazu KDE Plasma) und dem MikOS-Installer,"
  echo "jedes unter seiner eigenen Lizenz; die Liste mit Versionen ist die Datei \`.pkgs.txt\`. Enthalten ist auch"
  echo "unfreie Firmware und Treiberteile für die Unterstützung von Hardware. Wo der Quelltext liegt und wie man"
  echo "ihn anfordert: [Lizenzen, Quellen und Marken](https://github.com/erebus04/mikos/blob/main/docs/LIZENZEN.md)."
  echo "MikOS ist ein privates Projekt auf Basis von Arch Linux, ohne Gewährleistung, und steht in keiner Verbindung zu Arch Linux."
} > notes.md

# ---------------------------------------------------------------------------------------------
step "Veröffentlichen"
old=()
if gh release view "$TAG" "${R[@]}" >/dev/null 2>&1; then
  mapfile -t old < <(gh release view "$TAG" "${R[@]}" --json assets --jq '.assets[].name')
else
  # Die Marke legt normalerweise schon der erste Schritt des Ablaufs an (iso.yml). Eine neue darf
  # der Bau nicht in jedem Fall anlegen: GitHub verweigert das, wenn sich seit dem Start des Laufs
  # die Bauabläufe geändert haben.
  gh release create "$TAG" "${R[@]}" --latest=false --title "MikOS-ISO" --notes "Wird gerade zum ersten Mal befüllt."
fi
upload=("${files[@]}" "$iso.sha256")
[[ -f "$pkgs" ]] && upload+=("$pkgs")
gh release upload "$TAG" "${R[@]}" --clobber "${upload[@]}"
# Ältere ISOs entfernen: es liegt immer genau eines hier
for a in "${old[@]}"; do
  keep=0
  for u in "${upload[@]}" iso-state.txt; do [[ "$a" == "$u" ]] && keep=1; done
  (( keep )) || { gh release delete-asset "$TAG" "$a" "${R[@]}" --yes; echo "    entfernt: $a"; }
done
gh release upload "$TAG" "${R[@]}" --clobber iso-state.txt
gh release edit "$TAG" "${R[@]}" --title "MikOS-ISO vom $(TZ=Europe/Berlin date '+%d.%m.%Y')" --notes-file notes.md

step "Fertig"
sed 's/^/    /' notes.md
