# mikos-repo

Fertig gebaute Pakete für **MikOS** als pacman-Paketquelle. Dieses Repo enthält keinen Quelltext
der Pakete, nur den Bauablauf; die Pakete selbst liegen im Release
[`x86_64`](../../releases/tag/x86_64).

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

GitHub baut sie automatisch in einem frischen Arch-Linux-Container (`.github/workflows/build.yml`):

1. **Quellen prüfen** – zweimal je Stunde und bei jedem Push in dieses Repo wird der Stand aller
   Quellen mit dem zuletzt veröffentlichten verglichen (`scripts/source-state.sh`). Hat sich
   nichts geändert, endet der Lauf nach wenigen Sekunden.
2. **Bauen und veröffentlichen** – alle PKGBUILDs der Quellen werden gebaut, die Paketdatenbank
   neu erzeugt und beides ins Release gelegt (`scripts/build.sh`). Pakete, deren Version schon
   veröffentlicht ist, bleiben unverändert liegen.
3. **Paketquelle prüfen** – ein zweiter frischer Container bindet die Quelle ein, lädt alle Pakete,
   vergleicht ihre Prüfsummen und installiert die Theme-Pakete (`scripts/test-repo.sh`).

Welche Repos Quellen sind, steht in `sources.conf`. Repos, aus denen ein PKGBUILD seinen Quelltext
holt (die Colloid- und SilentSDDM-Forks), werden automatisch mit überwacht.

Der aktuelle Stand steht im Release: die Tabelle der Pakete mit Versionen und die Datei
`state.txt` mit den Commits, aus denen gebaut wurde.

## Von Hand bauen lassen

Unter **Actions → Pakete bauen → Run workflow**. Mit dem Haken „Alle Pakete neu bauen und
ersetzen“ werden auch Pakete ersetzt, deren Version sich nicht geändert hat.

## Ein weiteres Paket aufnehmen

- Liegt der PKGBUILD im Repo `mikos` unter `packages/<name>/`, wird er ohne weiteres Zutun gebaut.
- Für ein anderes Quell-Repo eine Zeile in `sources.conf` ergänzen.

Was ein Paket zum Bauen braucht, muss in seinem `makedepends` stehen; der Bau installiert genau das.
