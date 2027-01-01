# Fremde Programme als eigene Pakete

MikOS braucht fünf Programme, die es in den offiziellen Paketquellen von Arch nicht gibt. Für sie
stehen hier **eigene Bauanleitungen von MikOS**. Sie laden direkt beim Hersteller; das AUR ist
nicht beteiligt (weder beim Bau noch auf dem Rechner).

| Paket | Woher | Wie geprüft | Was gebaut wird |
|---|---|---|---|
| `helium-browser-bin` | GitHub-Releases von [imputnet/helium-linux](https://github.com/imputnet/helium-linux) | Prüfsumme **und** Signatur des Herstellers (Schlüssel `BE677C1989D35EAB2C5F26C9351601AD01D6378E`) | nichts – das fertige Programm wird ausgepackt; dazu der Startbefehl `helium-browser` von MikOS |
| `limine-mkinitcpio-hook` | Git-Tag bei [gitlab.com/Zesko/limine-entry-tool](https://gitlab.com/Zesko/limine-entry-tool) | Prüfsumme des Tags | aus dem Quelltext, mit GraalVM zu einem eigenständigen Programm |
| `limine-snapper-sync` | Git-Tag bei [gitlab.com/Zesko/limine-snapper-sync](https://gitlab.com/Zesko/limine-snapper-sync) | Prüfsumme des Tags | aus dem Quelltext, mit GraalVM zu einem eigenständigen Programm |
| `spacenavd` | Archiv zum Git-Tag bei [FreeSpacenav/spacenavd](https://github.com/FreeSpacenav/spacenavd) | Prüfsumme des Archivs | aus dem Quelltext, ohne X11; dazu eine eigene Dienst-Unit und `/etc/spnavrc` |
| `spnavcfg` | Archiv zum Git-Tag bei [FreeSpacenav/spnavcfg](https://github.com/FreeSpacenav/spnavcfg) | Prüfsumme des Archivs | aus dem Quelltext, mit Qt 6 gegen `libspnav` von Arch |

`spacenavd` und `spnavcfg` sind der freie Treiber und das Einstellprogramm für 3D-Mäuse von
3Dconnexion (seit 01.01.2027). Sie gehören zu keinem Meta-Paket: Wer eine 3D-Maus hat, installiert
`spnavcfg` (zieht `spacenavd` mit) – in MikOS Cockpit unter Software als „3D-Maus“. Der Dienst
wird beim Installieren von selbst eingeschaltet und beim Entfernen wieder abgeschaltet (`spacenavd.install`).

GraalVM (nur zum Übersetzen) kommt von den GitHub-Releases von graalvm/graalvm-ce-builds, mit
Prüfsumme, in der Fassung, die der Autor der Limine-Werkzeuge verwendet.

## Aktuell halten

`scripts/fassungen.sh` fragt die Hersteller nach ihrer neuesten Fassung und vergleicht sie mit dem,
was hier steht. Die Aktion **Fassungen prüfen** (`.github/workflows/fassungen.yml`) lässt das jeden
Tag laufen:

- **Helium** wird von selbst übernommen: neue Fassung eintragen, Prüfsummen neu bilden, Signatur
  des Herstellers prüfen, festschreiben, Paketbau anstoßen. Ein Browser soll Sicherheits­updates
  ohne Wartezeit bekommen, und die Signatur stellt sicher, dass das Archiv vom Hersteller stammt.
- **spacenavd und spnavcfg** werden **gemeldet** wie die Limine-Werkzeuge und von Hand übernommen.
- **Limine-Werkzeuge** werden **gemeldet** (ein Issue „Neue Fassung: …“), nicht von selbst
  übernommen: Sie schreiben das Bootmenü. Übernehmen mit einem Klick: *Actions → Fassungen prüfen
  → Run workflow*, Paket auswählen. Danach läuft der Paketbau: Die neue Fassung kommt erst in die
  Vorstufe, wird dort geprüft und mit ihr MikOS zur Probe installiert und gestartet – erst danach
  steht sie in der Paketquelle.

Von Hand: `bash scripts/fassungen.sh` (nur ansehen) bzw.
`bash scripts/fassungen.sh uebernehmen <paket>` in einem Arch-System mit `pacman-contrib`.

## Geschichte

Bis zum 14.12.2026 lagen hier (im Ordner `aur/`) unveränderte, durchgesehene Kopien der
Bauanleitungen aus dem AUR, dazu `onlyoffice-bin` und `shelly-bin`. Die jetzigen Bauanleitungen
sind neu geschrieben; was sie tun, ergibt sich aus dem, was die Hersteller ausliefern (Helium: ein
Archiv mit Startskript und Starter; Limine-Werkzeuge: der Ordner `install/arch-linux` im
Quelltext). OnlyOffice kommt seitdem von Flathub (dort vom Hersteller selbst), Shelly ist entfallen.
