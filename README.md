# mikos-repo

Fertige Builds von **MikOS** (einer eigenen Distribution auf Basis von Arch Linux mit KDE Plasma):
die Pakete als pacman-Paketquelle und das ISO. Der Quelltext von MikOS liegt in
[mikos](https://github.com/erebus04/mikos); hier liegen die Bauabläufe, die eigenen Bauanleitungen
für drei fremde Programme und – in den Releases – die Ergebnisse:

| Release | Inhalt |
|---|---|
| [`x86_64`](../../releases/tag/x86_64) | Pakete und Paketdatenbank – die Paketquelle `[mikos]` |
| [`iso`](../../releases/tag/iso) | das aktuelle Live- und Installationsmedium, mit Prüfsumme und Anleitung |
| `x86_64-vorstufe` | neu gebaute Pakete, solange sie geprüft werden – **nicht einbinden** |

Bis zum 14.12.2026 gab es daneben eine Fassung auf CachyOS-Basis (und die Arch-Fassung hieß
`x86_64-arch` bzw. `iso-arch`). Sie ist entfallen; ihr Stand steht in der Git-Geschichte.

## Einbinden

Auf einem MikOS-Rechner ist die Quelle schon eingetragen. Von Hand, in `/etc/pacman.conf` am Ende:

```ini
[mikos]
SigLevel = Optional TrustAll
Server = https://github.com/erebus04/mikos-repo/releases/download/x86_64
```

Danach kommen MikOS-Pakete und ihre Updates mit der normalen Systemaktualisierung
(`sudo pacman -Syu` oder MikOS Cockpit › System › Aktualisierungen). Ein Zugang zu GitHub ist dafür
nicht nötig. Die Pakete sind nicht signiert; die Übertragung läuft verschlüsselt über GitHub.

## Was gebaut wird

| Woher | Pakete |
|---|---|
| [mikos](https://github.com/erebus04/mikos), Ordner `packages/` | `mikos-settings`, `mikos-desktop`, `mikos-boot`, `mikos-cockpit` (die App MikOS Cockpit), `mikos-vela` (Vela aus dem Fork [erebus04/vela](https://github.com/erebus04/vela)), `mikos-sddm` (eigener Anmeldebildschirm), der eigene Plasma-Stil `mikos-stil`, die eigenen Symbole und Mauszeiger `mikos-symbole` |
| dieses Repo, Ordner [`pakete/`](pakete/README.md) | `helium-browser-bin`, `limine-mkinitcpio-hook`, `limine-snapper-sync` – Programme, die es bei Arch nicht gibt, mit eigenen Bauanleitungen direkt vom Hersteller |

Aus dem AUR kommt nichts. OnlyOffice und Orca Slicer holt MikOS beim ersten Start von Flathub.

## Wie die Pakete entstehen

GitHub baut in einem frischen Arch-Linux-Container gegen die offiziellen Paketquellen von Arch –
dieselben Pakete, die auf einem MikOS-Rechner laufen (`.github/workflows/build.yml`):

1. **Quellen prüfen** – nach jeder Änderung im Quell-Repo (angestoßen von dessen Ablauf „Prüfen“), alle sechs Stunden, bei jedem Push in dieses Repo und auf Anforderung wird
   der Stand aller Quellen mit dem zuletzt veröffentlichten verglichen
   (`scripts/source-state.sh`). Hat sich nichts geändert, endet der Lauf nach Sekunden.
2. **Bauen** – für jede Bauanleitung wird der Quelltext geholt (genau der Commit, der in Schritt 1
   festgehalten wurde) und die Version bestimmt. Ist genau diese Version schon veröffentlicht, wird
   die Datei unverändert übernommen; sonst wird gebaut (`scripts/build.sh`). Dieser Job führt fremde
   Bauskripte aus und hat deshalb **weder Schreibrecht noch ein Token**; sein Ergebnis gibt er als
   Artefakt weiter.
   **In die Vorstufe legen** – ein eigener Job, der nichts aus dem Artefakt ausführt, prüft, dass
   Dateien, Liste und Paketdatenbank zusammenpassen, und lädt sie in das Release `x86_64-vorstufe`
   – noch nicht in die Paketquelle (`scripts/vorstufe.sh`; nachgestellte Fälle: `scripts/test-vorstufe.sh`).
3. **Vorstufe prüfen** – ein zweiter frischer Container bindet die Vorstufe ein, lädt alle Pakete,
   vergleicht Prüfsummen und Lizenzen und probiert aus, was sich ohne Bildschirm ausprobieren
   lässt: MikOS Cockpit starten und jede Seite öffnen, die Werkzeuge mit Verwalterrechten wirklich
   ausführen (Paketquellen, Energieverwaltung, Software installieren und entfernen), ein AppImage
   aufnehmen, Helium und die Limine-Werkzeuge starten (`scripts/test-repo.sh`).
4. **Start-Probe** – nur wenn sich ein Paket geändert hat, an dem der Start des Rechners hängt
   (`limine-mkinitcpio-hook`, `limine-snapper-sync`, `mikos-boot`): MikOS wird mit den Paketen der
   Vorstufe auf ein Platten-Abbild installiert und in QEMU gestartet; Bootmenü (beide Kernel,
   Snapshots) und Anmeldebildschirm müssen da sein (`scripts/test-installation.sh`).
5. **Veröffentlichen** – erst jetzt werden die Dateien der Vorstufe unverändert nach `x86_64`
   kopiert (`scripts/promote.sh`).

Scheitert ein Schritt, bleibt die Paketquelle, wie sie war. Derselbe Stand wird einmal erneut
versucht (falls es nur das Netz war); scheitert er wieder, wartet der Ablauf auf eine Änderung der
Quellen – oder auf *Run workflow* mit dem Haken „Alle Pakete neu bauen“.

Welche Repos Quellen sind, steht in `sources.conf`. Repos, aus denen eine Bauanleitung selbst
Quelltext holt (die Theme-Forks, der Vela-Fork), werden automatisch mit überwacht.

**Vela und Qt:** Vela nutzt interne Schnittstellen von Qt und soll nach jedem Qt-Update neu gebaut
werden. Die Qt-Version steht deshalb in der Paketversion, die Bauanleitung nennt
`# MikOS-Neubau-bei: qt6-base`, und die Quellen-Prüfung liest die aktuelle Qt-Version aus der
Paketliste von Arch: Ändert sie sich, wird neu gebaut. Dieselbe Zeile kann jede Bauanleitung
verwenden, die an die Version eines Systempakets gebunden ist.

## Aktuell bleiben

| Was | Wie |
|---|---|
| MikOS-Pakete | der Zeitplan oben: Änderungen im Quell-Repo sind nach spätestens einer halben Stunde gebaut |
| Helium, Limine-Werkzeuge | die Aktion **Fassungen prüfen** fragt täglich die Hersteller (`scripts/fassungen.sh`): Helium wird von selbst übernommen (Signatur geprüft), die Limine-Werkzeuge werden als Issue gemeldet und mit einem Klick übernommen – siehe [`pakete/README.md`](pakete/README.md) |
| alles andere | kommt von Arch bzw. Flathub und aktualisiert sich mit dem System |

## Das ISO

Die Aktion **ISO bauen** (`.github/workflows/iso.yml`, `scripts/build-iso.sh`) baut das Medium auf
Basis des offiziellen Arch-ISO mit `iso/build.sh` aus dem Quell-Repo. Gebaut wird **nur auf
Anforderung** (*Actions → ISO bauen → Run workflow*) – kein Zeitplan, kein Auslöser bei Änderungen.
Im Release liegt immer genau ein ISO, mit Prüfsumme und Paketliste.

**Veröffentlicht wird nur ein geprüftes ISO.** Der Lauf hält zu Beginn den Commit von `mikos` fest
und arbeitet durchgehend mit ihm:

1. **Start-Probe** (`scripts/test-installation.sh`): Installation mit dem Installer dieses Commits
   auf ein Platten-Abbild, Start in QEMU mit UEFI, Start aus einem Snapshot – einmal unverschlüsselt,
   einmal mit verschlüsselter Platte. Scheitert sie, wird nicht gebaut.
2. **Bauen** – ohne Zugangsdaten.
3. **Prüfen** (`scripts/iso-probe.sh`): Datei lesbar, Live-Abbild unbeschädigt (Prüfsumme aus dem
   ISO), MikOS-Bestandteile und Installer vorhanden; Start in QEMU mit UEFI; das Live-System meldet
   SDDM, Plasma-Sitzung, Fenster der Begrüßung, Netz und Paketquellen; Installation aus dem
   Live-System über die Tastatur; Neustart von der Platte; das installierte System meldet sich;
   Bestand der Platte. Das Ergebnis ist eindeutig: bestanden, gescheitert oder „nicht vollständig
   geprüft“ (Testumgebung fehlt). Scheitert die Prüfung, läuft sie ein zweites Mal.
4. **Veröffentlichen** – nur nach bestandener Prüfung, und nur genau das geprüfte ISO.

Ein roter Schritt „Prüfen“ heißt: nicht veröffentlicht. Protokolle und Bildschirmfotos liegen als
Artefakt `iso-probe` am Lauf, das Ergebnis steht in dessen Zusammenfassung und in der Beschreibung
des Release. Die Schalter beim Start:

| Schalter | Wirkung |
|---|---|
| „Nach bestandener Prüfung veröffentlichen“ aus | Probe-ISO: bauen und prüfen, nichts ablegen |
| „Trotzdem veröffentlichen“ | veröffentlicht auch nach gescheiterter oder unvollständiger Prüfung; der Lauf bleibt rot, und die Beschreibung des Release sagt es deutlich |
| „Gegenprobe“ | prüft die Prüfung selbst (beschädigtes ISO, Start ohne Medium, fehlendes QEMU); veröffentlicht nie |

Die Regeln der Freigabe prüft `scripts/test-iso-freigabe.sh` bei jedem Paketbau und zu Beginn jedes
ISO-Baus mit nachgestellten Ergebnissen. Die Aktion **ISO prüfen** (`iso-pruefen.yml`) wendet
dieselbe Prüfung auf das schon veröffentlichte ISO an – sinnvoll, wenn es älter ist: Der Installer
lädt die Pakete zum Zeitpunkt der Installation. Ein Lauf von „ISO bauen“ dauert rund anderthalb
Stunden.

## Von Hand

- **Actions → Pakete bauen → Run workflow** – mit dem Haken „Alle Pakete neu bauen und ersetzen“
  auch Pakete, deren Version sich nicht geändert hat; mit dem Haken „Start-Probe“ die
  Probe-Installation auch ohne geänderte Boot-Pakete.
- **Actions → ISO bauen → Run workflow** – siehe oben.
- **Actions → ISO prüfen → Run workflow** – prüft das veröffentlichte ISO, verändert nichts.
- **Actions → Installation prüfen → Run workflow** – die Start-Probe allein (auf Wunsch mit
  verschlüsselter Platte, Snapshot-Start oder Bildern der Arbeitsfläche).
- **Actions → Fassungen prüfen → Run workflow** – ein Paket wählen, um dessen neueste Fassung zu
  übernehmen.
- **Actions → Probe** – Werkzeug für die Entwicklung (Zweig `probe-arch`): beantwortet Fragen an ein
  echtes Arch-System und veröffentlicht nichts.

## Ein weiteres Paket aufnehmen

- Liegt die Bauanleitung im Repo `mikos` unter `packages/<name>/`, wird sie ohne Zutun gebaut.
- Ein fremdes Programm: Ordner unter `pakete/` anlegen und in `scripts/fassungen.sh` eintragen,
  wo der Hersteller seine neueste Fassung nennt.
- Ein anderes Quell-Repo: eine Zeile in `sources.conf`.

Was ein Paket zum Bauen braucht, muss in `makedepends` stehen. Bei Paketen, die übersetzt werden
(`arch` ist nicht `any`), installiert der Bau zusätzlich die Abhängigkeiten aus `depends`.

## Lizenzen und Quelltext

Die Skripte, Abläufe und Bauanleitungen in diesem Repo stehen unter der
[GPL-3.0-or-later](LICENSE). Die Pakete und das ISO stehen unter den Lizenzen ihrer Quellen; was
von wem stammt und wo der Quelltext zu jeder verteilten Fassung liegt, steht in
[Lizenzen, Quellen und Marken](https://github.com/erebus04/mikos/blob/main/docs/LIZENZEN.md).
Jedes Paket nennt seine Lizenz (`pacman -Qip <Datei>`); `state.txt` im Release nennt die Commits,
aus denen gebaut wurde. Das ISO enthält auch unfreie Firmware.

MikOS ist ein privates Projekt ohne Gewährleistung und steht in keiner Verbindung zu Arch Linux
oder den Projekten, deren Software hier paketiert ist.
