#!/usr/bin/env bash
# Probe (17.12.2026): Wie antwortet „flatpak remote-ls --updates“ je Installation (--system, --user) mit
# den Spalten application,name,version? MikOS Cockpit 0.35.3 liest das für die Seite System › Updates.
# Nur Ansehen in einem Wegwerf-Container; installiert dort eine kleine Laufzeit (ein GTK-Theme) für den Benutzer.
set -u
zeige() { echo; echo "### $*"; }
pacman -Sy --noconfirm --needed flatpak > /dev/null 2>&1
zeige "Fassung"; flatpak --version
zeige "Quellen des Systems (liefert das Arch-Paket eine mit?)"; flatpak remotes --system --columns=name,url; echo "ende=$?"
zeige "remote-ls --updates --system, nichts installiert"; flatpak remote-ls --updates --system --columns=application,name,version | od -c | head -5; echo "ende=${PIPESTATUS[0]}"
zeige "remote-ls --updates --user, noch keine eigene Installation"; flatpak remote-ls --updates --user --columns=application,name,version | od -c | head -5; echo "ende=${PIPESTATUS[0]}"
flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo; echo "remote-add ende=$?"
zeige "Form der Zeilen (ohne --updates): Trenner, leere Fassung bei Laufzeiten"
flatpak remote-ls --user --columns=application,name,version flathub > /tmp/alle.txt 2> /tmp/alle.err; echo "ende=$? zeilen=$(wc -l < /tmp/alle.txt)"; head -c 300 /tmp/alle.err
grep -m3 -P '^org\.(mozilla\.firefox|freedesktop\.Platform\.GL\.default|gtk\.Gtk3theme\.Breeze)\t' /tmp/alle.txt | od -c | head -12
echo "Zeilen ohne Tabulator: $(grep -cvP '\t' /tmp/alle.txt)   Kennungen außerhalb [A-Za-z0-9._-]: $(cut -f1 /tmp/alle.txt | grep -cvP '^[A-Za-z0-9_][A-Za-z0-9._-]*$')"
cut -f1 /tmp/alle.txt | grep -vP '^[A-Za-z0-9_][A-Za-z0-9._-]*$' | head -5
echo "Kennungen ohne Punkt: $(cut -f1 /tmp/alle.txt | grep -cv '\.')"
ref=runtime/org.gtk.Gtk3theme.Breeze/x86_64/3.22
zeige "kleine Laufzeit installieren und auf den vorigen Stand setzen"
flatpak install --user -y --noninteractive flathub "$ref" 2>&1 | tail -3; echo "ende=${PIPESTATUS[0]}"
flatpak remote-info --user --log flathub "$ref" 2>&1 | grep -iE '^ *(commit|date|subject)' | head -9
alt=$(flatpak remote-info --user --log flathub "$ref" 2> /dev/null | sed -n 's/^ *Commit: *//p' | sed -n 2p)
echo "voriger Stand: ${alt:-keiner}"
if [[ -n $alt ]]; then
  flatpak update --user -y --noninteractive --commit="$alt" "$ref" 2>&1 | tail -3; echo "ende=${PIPESTATUS[0]}"
fi
zeige "list --user (mit und ohne --app)"; flatpak --user list --columns=application; echo "--"; flatpak --user list --app --columns=application; echo "ende=$?"
zeige "remote-ls --updates --user: jetzt steht eines an"; flatpak remote-ls --updates --user --columns=application,name,version | od -c | head -6; echo "ende=${PIPESTATUS[0]}"
zeige "dasselbe mit -a (zeigt die Abfrage ohne -a alles?)"; flatpak remote-ls --updates --user -a --columns=application,name,version | od -c | head -6
zeige "ohne Angabe der Installation (so fragt der Update-Hinweis)"; flatpak remote-ls --updates --columns=application | head -5
zeige "update --user"; flatpak --user update --noninteractive 2>&1 | tail -4; echo "ende=${PIPESTATUS[0]}"
zeige "danach"; flatpak remote-ls --updates --user --columns=application,name,version | od -c | head -3; echo "ende=${PIPESTATUS[0]}"
