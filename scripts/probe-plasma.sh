#!/usr/bin/env bash
# Probe: Wie sind die App-Daten (AppStream) von Arch und Flathub aufgebaut?
set -uo pipefail
pacman -Sy --noconfirm --needed archlinux-appstream-data flatpak > /tmp/p.log 2>&1 || tail -5 /tmp/p.log
echo "== Paket"; pacman -Q archlinux-appstream-data flatpak
echo "== Dateien (ohne Symbole)"; pacman -Qlq archlinux-appstream-data | grep -v '\.png$\|\.svg' | head -40
echo "== Symbole: Ordner und Beispiele"; pacman -Qlq archlinux-appstream-data | grep '/$' | grep -i icon | head -20
pacman -Qlq archlinux-appstream-data | grep -i 'kdenlive\|gimp' | head -10
for f in $(pacman -Qlq archlinux-appstream-data | grep 'xml.gz$'); do
  echo "== $f: $(zcat "$f" | wc -c) Bytes, $(zcat "$f" | grep -c '<component') Komponenten; Typen:"
  zcat "$f" | grep -o '<component[^>]*>' | sort | uniq -c | sort -rn | head -6
  zcat "$f" | head -c 300; echo
done
X=$(pacman -Qlq archlinux-appstream-data | grep 'extra.*xml.gz$' | head -1)
echo "== Beispiel kdenlive (gekürzt)"
zcat "$X" | awk '/<component/{buf=""} {buf=buf $0 "\n"} /<\/component>/{ if (buf ~ /<pkgname>kdenlive<\/pkgname>/) { print buf; exit } }' | grep -v 'xml:lang="\(ar\|bg\|ca\|cs\|da\|el\|en-GB\|eo\|es\|et\|eu\|fi\|fr\|gl\|he\|hi\|hu\|ia\|id\|is\|it\|ja\|ka\|ko\|lt\|lv\|nb\|nl\|nn\|pl\|pt\|pt-BR\|ro\|ru\|sa\|sk\|sl\|sv\|ta\|tr\|uk\|vi\|zh-CN\|zh-TW\|ast\|az\|bs\|ca-valencia\|x-test\|oc\|sr.*\|ug\|uz.*\|pa\|ml\|si\|be\|ie\|mr\|th\|te\|km\|lo\|hr\|cy\|ga\|gd\|kk\|nds\|tg\|se\|hsb\|fa\|bn\|my\|af\|sq\|mk\|kn\|or\|gu\|ne\|ku\|wa\|zu\|xh\|fy\|br\|mn\|rw\|hy\|as\|mai\|ckb\|kab\|ms\|fur\|dz\|bo\|am\|ks\|tok\|an\|nqo\|ur\|sc\|szl\|ab\|io\|crh\|tt\|ber\|pms\|ps\|lb\|li\|ht\|ig\|yo\|sw\|so\|om\|ti\|ha\|ff\|wo\|bm\|ln\|kg\|rn\|ny\|sn\|st\|tn\|ts\|ve\|ss\|nr\|nso\|en-CA\|en_GB\|de-CH\|es-MX\|fr-CA\|zh-HK\|pt-PT\|es-419\|peo\|fil\|ro-MD\|ba\|cv\|ky\|tk\|mi\|haw\|sm\|to\|fj\|ty\|eo\|jbo\|vo\|la\|grc\|ang\|enm\|got\|non\|sga\|cu\|chr\|iu\|oj\|cr\|nv\|ik\|kl\|qu\|ay\|gn\|arn\|nah\|yua\|hil\|ceb\|war\|pam\|ilo\|bcl\|pag\|tl\|jv\|su\|mad\|min\|ban\|bug\|ace\|gor\|bjn\|tet\|tpi\|bi\|ho\|mh\|na\|gil\|tvl\|rar\|niu\|tkl\|pih\|sco\|kw\|gv\|ia\|vec\|lij\|nap\|scn\|co\|rm\|lad\|mwl\|ext\|wae\|gsw\|bar\|ksh\|pfl\|nds-NL\|stq\|frr\|zea\|vls\|csb\|dsb\|rue\|sah\|tyv\|xal\|bua\|ce\|os\|av\|lez\|kbd\|ady\|krc\|inh\|udm\|kv\|mhr\|mrj\|myv\|mdf\|chm\|koi\|vep\|olo\|krl\|liv\|vro\|fiu-vro\|sma\|smj\|smn\|sms\|ain\|ryu\)"' | head -90
echo "== Flathub"
flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo 2>&1 | tail -2
flatpak update --system --appstream 2>&1 | tail -3
find /var/lib/flatpak/appstream -maxdepth 4 | head -20
A=$(find /var/lib/flatpak/appstream -name 'appstream.xml.gz' | head -1)
[[ -n $A ]] && { echo "$A: $(zcat "$A" | wc -c) Bytes"; zcat "$A" | grep -o '<component[^>]*>' | sort | uniq -c | sort -rn | head -5; zcat "$A" | head -c 300; echo; ls "$(dirname "$A")/icons" 2>/dev/null; ls "$(dirname "$A")/icons/64x64" 2>/dev/null | head -3; ls "$(dirname "$A")/icons/64x64" | wc -l
  echo "== Beispiel Flathub kdenlive"; zcat "$A" | awk '/<component/{buf=""} {buf=buf $0 "\n"} /<\/component>/{ if (buf ~ /<id>org.kde.kdenlive<\/id>/ || buf ~ /<id>org.kde.kdenlive.desktop<\/id>/) { print buf; exit } }' | grep -v 'xml:lang="[^d]\|xml:lang="d[^e]' | head -80; }
echo "== flatpak remote-ls"; flatpak remote-ls --system --app --columns=application,name,version,branch flathub 2>&1 | head -5; flatpak remote-ls --system --app flathub 2>/dev/null | wc -l
