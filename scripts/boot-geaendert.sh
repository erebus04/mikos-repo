#!/usr/bin/env bash
# Haben sich Pakete geändert, an denen der Start des Rechners hängt? Vergleicht die Vorstufe mit der Paketquelle.
# Aufruf in build.yml, Job „Vorstufe prüfen“. Letzte Zeile der Ausgabe: „boot=ja“ oder „boot=nein“; davor der Grund.
#
# Gelesen wird je Release die Paketdatenbank (mikos.db), nicht die Liste der Dateien: In der Paketquelle bleiben
# abgelöste Pakete noch mindestens einen Tag liegen (promote.sh, seit dem 17.12.2026). Bis zum 22.12.2026 nahm der
# Vergleich die erste passende Datei – das war die älteste –, und die Start-Probe lief bei jeder Veröffentlichung.
#
# Lässt sich etwas nicht lesen, heißt die Antwort „ja“: lieber eine Probe zu viel.
# Umgebung: MIKOS_ABLAGEN (Adresse, unter der x86_64 und x86_64-vorstufe liegen; im Test file://…).
set -euo pipefail
: "${MIKOS_ABLAGEN:?}"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

holen() { curl -fsSL --retry 3 --retry-delay 5 -o "$2" "$MIKOS_ABLAGEN/$1"; }
liste() {  # <Release>: „Paketname Dateiname“ je Zeile, nach der Paketdatenbank
  holen "$1/mikos.db" "$W/$1.db" || return 1
  bsdtar -xOf "$W/$1.db" '*/desc' | awk '/^%FILENAME%$/ { getline f } /^%NAME%$/ { getline n; print n, f }' | LC_ALL=C sort > "$W/$1.txt" || return 1
  [[ -s "$W/$1.txt" ]]
}
datei() { awk -v n="$2" '$1 == n { print $2; exit }' "$W/$1.txt"; }  # <Release> <Paketname>
auspacken() {  # <Release> <Paketname> → Ordner
  local f o="$W/$1-$2"
  f=$(datei "$1" "$2"); [[ -n $f ]] || return 1
  holen "$1/$f" "$o.pkg" || return 1
  mkdir -p "$o" && bsdtar -xf "$o.pkg" -C "$o" || return 1
  printf '%s\n' "$o"
}
inhalt() {  # Prüfsumme über Dateien, Verweise und Rechte eines Pakets (ohne die Angaben zum Bau)
  local o; o=$(auspacken "$1" "$2") || return 1
  rm -f "$o/.BUILDINFO" "$o/.PKGINFO" "$o/.MTREE"
  ( cd "$o" && { find . -type f -exec sha256sum {} +; find . -type l -printf '%p -> %l\n'; find . -printf '%p %m\n'; } \
      | LC_ALL=C sort | sha256sum | cut -d' ' -f1 )
}
apply() {  # Prüfsumme von usr/bin/mikos-apply im Paket mikos-settings
  local o; o=$(auspacken "$1" mikos-settings) || return 1
  [[ -s $o/usr/bin/mikos-apply ]] || return 1
  sha256sum "$o/usr/bin/mikos-apply" | cut -d' ' -f1
}
ja() { echo "=> $*"; echo "boot=ja"; exit 0; }

ALT=x86_64 NEU=x86_64-vorstufe
liste "$NEU" || ja "Die Paketdatenbank der Vorstufe ließ sich nicht lesen: Start-Probe"
liste "$ALT" || ja "Die Paketdatenbank der Paketquelle ließ sich nicht lesen: Start-Probe"

# Die Limine-Werkzeuge: Eine neue Fassung heißt neues Verhalten
for p in limine-mkinitcpio-hook limine-snapper-sync; do
  a=$(datei "$ALT" "$p"); n=$(datei "$NEU" "$p")
  [[ $a == "$n" ]] || ja "$p: ${a:-fehlt bisher} → ${n:-fehlt jetzt}: Start-Probe"
done
echo "   Limine-Werkzeuge unverändert"
# mikos-boot: Eine neue Fassung allein sagt nichts, es zählt der Inhalt
if [[ $(datei "$ALT" mikos-boot) != "$(datei "$NEU" mikos-boot)" ]]; then
  a=$(inhalt "$ALT" mikos-boot) && n=$(inhalt "$NEU" mikos-boot) && [[ $a == "$n" ]] \
    || ja "mikos-boot: Inhalt geändert oder nicht vergleichbar: Start-Probe"
fi
echo "   mikos-boot unverändert"
# mikos-rettung (seit dem 24.12.2026): das Notfallsystem im Bootmenü. Seine Startdatei ist bei jedem Bau eine andere;
# gebaut wird es nur, wenn sich seine Bauanleitung ändert
if [[ $(datei "$ALT" mikos-rettung) != "$(datei "$NEU" mikos-rettung)" ]]; then ja "mikos-rettung: neue Fassung: Start-Probe"; fi
echo "   mikos-rettung unverändert"
# mikos-apply (im Paket mikos-settings) richtet Initramfs und Bootmenü ein; der Rest des Pakets zählt hier nicht
if [[ $(datei "$ALT" mikos-settings) != "$(datei "$NEU" mikos-settings)" ]]; then
  a=$(apply "$ALT") && n=$(apply "$NEU") && [[ $a == "$n" ]] \
    || ja "mikos-apply hat sich geändert oder ließ sich nicht vergleichen: Start-Probe"
fi
echo "   mikos-apply unverändert"
echo "=> Boot-Pakete unverändert, keine Start-Probe"
echo "boot=nein"
