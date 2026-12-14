# mikos-repo

Fertige Builds von **MikOS**: die Pakete als pacman-Paketquelle und das ISO. Dieses Repo enthält
keinen Quelltext von MikOS (der liegt in [mikos](https://github.com/erebus04/mikos)), nur die
Bauabläufe; die Ergebnisse liegen in zwei Releases:

| Release | Inhalt |
|---|---|
| [`x86_64`](../../releases/tag/x86_64) | Pakete und Paketdatenbank – die Paketquelle `[mikos]` (MikOS auf CachyOS, Zweig `main`) |
| [`x86_64-arch`](../../releases/tag/x86_64-arch) | dasselbe für MikOS auf reinem Arch Linux (Zweig `arch`, im Aufbau) |
| [`iso`](../../releases/tag/iso) | das aktuelle Live- und Installationsmedium, mit Prüfsumme und Anleitung |

**Zweig `arch` (seit 12.12.2026):** MikOS wird auf reines Arch Linux umgestellt. Bis alles läuft,
baut dieser Zweig in sein eigenes Release `x86_64-arch`; die Pakete für CachyOS in `x86_64` bleiben
unberührt. Gebaut wird gegen `core`/`extra` von Arch. Programme, die es bei Arch nicht gibt (Helium,
die Limine-Werkzeuge), baut MikOS mit eigenen Bauanleitungen in [`pakete/`](pakete/README.md). Zeitpläne laufen bei GitHub nur im
Hauptzweig: Den Bau für Arch stößt *Actions → Pakete bauen → Run workflow* mit Zweig `arch` an.

## Einbinden

In `/etc/pacman.conf`, am Ende:

```ini
[mikos]
SigLevel = Optional TrustAll
Server = https://github.com/erebus04/mikos-repo/releases/download/x86_64
```

Danach kommen MikOS-Pakete und ihre Updates mit der normalen Systemaktualisierung:

```bash
sudo pacman -Syu
```

Ein Zugang zu GitHub (Konto, SSH-Schlüssel) ist dafür nicht nötig. Die Pakete sind nicht signiert;
die Übertragung läuft verschlüsselt über GitHub.

## Wie die Pakete entstehen

GitHub baut sie automatisch in einem frischen Arch-Linux-Container – im Zweig `arch` gegen die
offiziellen Paketquellen von Arch, also gegen dieselben Pakete, die auf einem MikOS-Rechner laufen
(`.github/workflows/build.yml`):

1. **Quellen prüfen** – zweimal je Stunde und bei jedem Push in dieses Repo wird der Stand aller
   Quellen mit dem zuletzt veröffentlichten verglichen (`scripts/source-state.sh`). Hat sich
   nichts geändert, endet der Lauf nach wenigen Sekunden.
2. **Bauen und veröffentlichen** – für jeden PKGBUILD der Quellen wird der Quelltext geholt und
   die Version bestimmt. Ist genau diese Version schon veröffentlicht, bleibt die vorhandene Datei
   liegen und der Bau entfällt; sonst wird gebaut. Danach wird die Paketdatenbank neu erzeugt und
   alles ins Release gelegt (`scripts/build.sh`).
3. **Paketquelle prüfen** – ein zweiter frischer Container bindet die Quelle ein, lädt alle Pakete,
   vergleicht ihre Prüfsummen, installiert die Theme-Pakete und prüft, dass MikOS als Name des
   Systems eingetragen wird und ein Update der Kennung übersteht. Danach wird der Container auf
   die CachyOS-Pakete umgestellt und Vela samt Abhängigkeiten installiert: Alle Programme müssen
   ihre Bibliotheken finden, und die Qt-Version muss passen. MikOS Cockpit wird installiert
   und ohne Bildschirm gestartet; es muss die MikOS-Vorgaben lesen und jede Seite öffnen können
   (`scripts/test-repo.sh`).

Welche Repos Quellen sind, steht in `sources.conf`. Repos, aus denen ein PKGBUILD seinen Quelltext
holt (die Colloid- und SilentSDDM-Forks, der Vela-Fork), werden automatisch mit überwacht.

### Vela und Qt

Das Paket `mikos-vela` (Vela aus dem Fork [erebus04/vela](https://github.com/erebus04/vela), Stand
`main` plus eigene Branches) wird übersetzt; ein Bau dauert rund zehn Minuten. Vela nutzt interne
Schnittstellen von Qt, die sich mit jeder Qt-Version ändern können; es soll deshalb nach jedem
Qt-Update neu gebaut werden (so empfiehlt es Vela selbst). Deshalb

- steht die Qt-Version in der Paketversion (`….qt6.12.1.m5`; die Zahl hinter `m` zählt die
  Änderungen am Paket selbst),
- nennt der PKGBUILD das Paket in einer Zeile `# MikOS-Neubau-bei: qt6-base`, und
- die Quellen-Prüfung liest die aktuelle Qt-Version aus der Paketliste von CachyOS. Ändert sie
  sich, wird neu gebaut – ohne dass sich am Quelltext etwas geändert hat.

Dieselbe Zeile kann jeder PKGBUILD verwenden, der an die Version eines Systempakets gebunden ist.

### MikOS Cockpit

Das Paket `mikos-cockpit` (Rust, Oberfläche mit Kirigami) baut aus `apps/desktop-studio` im
Quell-Repo; ein Bau dauert rund sechs Minuten. Im Bau laufen die Tests der Programmlogik und ein
Selbsttest der Oberfläche. Seine Version zählt nur die Commits, die die App oder ihr Paket ändern –
andere Änderungen im Quell-Repo bauen es nicht neu.

Der aktuelle Stand steht im Release: die Tabelle der Pakete mit Versionen und die Datei
`state.txt` mit den Commits, aus denen gebaut wurde.

## Das ISO

Der Ablauf „ISO bauen“ (`.github/workflows/iso.yml`, `scripts/build-iso.sh`) baut das Medium in
einem Arch-Container mit der Paketquelle von CachyOS, so wie CachyOS seine eigenen ISOs baut, und
ruft dafür `iso/build.sh` aus dem Quell-Repo auf. Gebaut wird **nur auf Anforderung**: unter
*Actions → ISO bauen → Run workflow*. Änderungen im Quell-Repo lösen keinen Bau aus, und es gibt
keinen Zeitplan. Ein Bau dauert rund 25 Minuten. Es liegt immer genau ein ISO
im Release; weil GitHub je Datei höchstens 2 GiB annimmt, in zwei Teilen – die Seite des Release
nennt die Befehle zum Zusammensetzen.

## Probe

Der Ablauf „Probe“ führt `scripts/probe.sh` in einem Arch-Container mit den CachyOS-Paketquellen
aus. Er ist ein Werkzeug für die Entwicklung, um Fragen an ein echtes System zu klären (Inhalt von
Paketen, Verhalten von Befehlen) oder ein neues Paket zur Probe zu bauen, und veröffentlicht nichts.

## Von Hand bauen lassen

Unter **Actions → Pakete bauen → Run workflow** bzw. **Actions → ISO bauen → Run workflow**.
Bei den Paketen: mit dem Haken „Alle Pakete neu bauen und
ersetzen“ werden auch Pakete ersetzt, deren Version sich nicht geändert hat.

## Ein weiteres Paket aufnehmen

- Liegt der PKGBUILD im Repo `mikos` unter `packages/<name>/`, wird er ohne weiteres Zutun gebaut.
- Für ein anderes Quell-Repo eine Zeile in `sources.conf` ergänzen.

Was ein Paket zum Bauen braucht, muss in seinem `makedepends` stehen. Bei Paketen, die übersetzt
werden (`arch` ist nicht `any`), installiert der Bau zusätzlich die Laufzeit-Abhängigkeiten aus
`depends` – das sind die Bibliotheken, gegen die gebaut wird.

## Lizenzen und Quelltext

Die Skripte und Abläufe in diesem Repo stehen unter der [GPL-3.0-or-later](LICENSE).

Die Pakete und das ISO in den Releases stehen unter den Lizenzen ihrer jeweiligen Quellen. Welche
das sind, was von wem stammt, wo der Quelltext zu jeder verteilten Fassung liegt und wie man ihn
anfordert, steht in
[Lizenzen, Quellen und Marken](https://github.com/erebus04/mikos/blob/main/docs/LIZENZEN.md) im
Repo `mikos`. Kurz:

- Jedes Paket nennt seine Lizenz (`pacman -Qip <Datei>`) und bringt ihren Text unter
  `/usr/share/licenses/<Paket>` mit. `state.txt` im Release nennt die Commits, aus denen gebaut wurde.
- Das ISO besteht aus Paketen von Arch Linux und CachyOS und den MikOS-Paketen; die Liste mit
  Versionen liegt als `.pkgs.txt` daneben. Es enthält auch unfreie Firmware und Treiberteile.

MikOS ist ein privates Projekt ohne Gewährleistung und steht in keiner Verbindung zu Arch Linux,
CachyOS oder den Projekten, deren Software hier paketiert ist.
