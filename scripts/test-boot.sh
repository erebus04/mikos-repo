#!/usr/bin/env bash
# Prüft boot-geaendert.sh mit nachgestellten Ablagen (file://). Ohne Netz, ohne Token.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fehler=0

paket() {  # <Release> <Name> <Fassung> <Inhalt> [nur-datei]: legt ein Paket ab und trägt es in die Datenbank ein
  local rel=$1 name=$2 v=$3 text=$4 f="$2-$3-x86_64.pkg.tar.gz" o
  o=$(mktemp -d "$T/p.XXXX"); mkdir -p "$o/usr/bin" "$T/$rel"
  printf '%s\n' "$text" > "$o/usr/bin/mikos-apply"; printf 'pkgver = %s\n' "$v" > "$o/.PKGINFO"
  bsdtar -czf "$T/$rel/$f" -C "$o" .PKGINFO usr
  [[ ${5:-} == nur-datei ]] && return 0
  rm -rf "${T:?}/db-$rel/$name"-*; mkdir -p "$T/db-$rel/$name-$v"
  printf '%%FILENAME%%\n%s\n\n%%NAME%%\n%s\n\n%%VERSION%%\n%s\n' "$f" "$name" "$v" > "$T/db-$rel/$name-$v/desc"
}
grund() {  # derselbe Stand in beiden Ablagen
  rm -rf "$T"/x86_64* "$T"/db-*
  local r
  for r in x86_64 x86_64-vorstufe; do
    paket $r limine-mkinitcpio-hook 1-1 a; paket $r limine-snapper-sync 1-1 a
    paket $r mikos-boot 2.r5-1 boot; paket $r mikos-settings 2.r5-1 apply; paket $r mikos-cockpit 1-1 x
  done
}
erwarte() {  # <boot=…> <Fall>
  local r ist
  for r in x86_64 x86_64-vorstufe; do [[ -d $T/db-$r ]] && ( cd "$T/db-$r" && bsdtar -czf "$T/$r/mikos.db" -- */ ); done
  ist=$(MIKOS_ABLAGEN="file://$T" bash "$ROOT/scripts/boot-geaendert.sh" 2> /dev/null) || ist="Abbruch"
  if [[ ${ist##*$'\n'} == "$1" ]]; then echo "    ok: $2"; else echo "    FALSCH: $2 – erwartet $1:"; echo "$ist"; fehler=1; fi
}
grund; erwarte boot=nein "nichts geändert"
grund; paket x86_64-vorstufe mikos-cockpit 2-1 y; erwarte boot=nein "nur MikOS Cockpit neu"
grund; paket x86_64-vorstufe mikos-boot 2.r6-1 boot; paket x86_64-vorstufe mikos-settings 2.r6-1 apply
erwarte boot=nein "neue Fassung, gleicher Inhalt"
# der Fall vom 22.12.2026: Ein abgelöstes Paket mit anderem mikos-apply liegt noch in der Paketquelle
grund; paket x86_64 mikos-settings 2.r1-1 "apply von früher" nur-datei; paket x86_64 mikos-boot 2.r1-1 "früher" nur-datei
paket x86_64-vorstufe mikos-settings 2.r6-1 apply; erwarte boot=nein "abgelöstes Paket liegt noch da"
grund; paket x86_64-vorstufe mikos-settings 2.r6-1 "apply neu"; erwarte boot=ja "mikos-apply geändert"
grund; paket x86_64-vorstufe mikos-boot 2.r6-1 "boot neu"; erwarte boot=ja "mikos-boot geändert"
grund; paket x86_64-vorstufe limine-snapper-sync 2-1 a; erwarte boot=ja "Limine-Werkzeug neu"
grund; rm -rf "$T/db-x86_64"; erwarte boot=ja "Paketquelle nicht lesbar"
(( fehler == 0 )) || exit 1
echo "==> boot-geaendert.sh: alle Fälle richtig"
