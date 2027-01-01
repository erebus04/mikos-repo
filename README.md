# mikos-repo

Die fertigen Builds von **[MikOS](https://github.com/erebus04/mikos)** – einer eigenen Distribution
auf Basis von Arch Linux mit KDE Plasma: das **ISO** zum Installieren und die **Paketquelle**
`[mikos]`. Der Quelltext von MikOS liegt im Repo [mikos](https://github.com/erebus04/mikos); hier
liegen die Bauabläufe, die Prüfskripte und die Bauanleitungen für fünf fremde Programme.

[![Pakete bauen](https://github.com/erebus04/mikos-repo/actions/workflows/build.yml/badge.svg)](https://github.com/erebus04/mikos-repo/actions/workflows/build.yml)
[![Fassungen prüfen](https://github.com/erebus04/mikos-repo/actions/workflows/fassungen.yml/badge.svg)](https://github.com/erebus04/mikos-repo/actions/workflows/fassungen.yml)

| Ich möchte … | Dann … |
|---|---|
| MikOS installieren | [das ISO laden](#das-iso-laden) |
| MikOS-Pakete auf einem Arch-Rechner nutzen | [die Paketquelle einbinden](#die-paketquelle-einbinden) |
| wissen, was hier gebaut wird und woher es kommt | [Was gebaut wird](#was-gebaut-wird) |
| verstehen, wie geprüft wird, bevor etwas erscheint | [Vom Quelltext zum Paket](#vom-quelltext-zum-paket), [Das ISO: nur geprüft](#das-iso-nur-geprüft) |
| einen Ablauf von Hand starten | [Abläufe](#abläufe) |

## Das ISO laden

Im Release **[`iso`](https://github.com/erebus04/mikos-repo/releases/tag/iso)** liegt immer genau
ein ISO, mit Prüfsumme (`.sha256`), Paketliste und dem Ergebnis seiner Prüfung in der Beschreibung.
(Würde es größer als 2000 MiB, läge es dort in Teilen, mit der Anleitung zum Zusammensetzen – GitHub
nimmt je Datei höchstens 2 GiB an. Der Bau warnt, bevor es so weit ist.)

```bash
sha256sum -c mikos-JJJJ.MM.TT-x86_64.iso.sha256     # im Ordner mit dem ISO; erwartet: OK
sudo dd if=mikos-JJJJ.MM.TT-x86_64.iso of=/dev/sdX bs=4M status=progress oflag=sync
```

`dd` überschreibt das angegebene Laufwerk ohne Rückfrage – den Namen vorher mit `lsblk` prüfen.
Voraussetzungen, Ablauf der Installation und bekannte Grenzen:
[Anleitung zum ISO](https://github.com/erebus04/mikos/blob/main/iso/README.md).

## Die Paketquelle einbinden

Auf einem MikOS-Rechner ist die Quelle schon eingetragen. Von Hand, in `/etc/pacman.conf` am Ende:

```ini
[mikos]
SigLevel = Optional TrustAll
Server = https://github.com/erebus04/mikos-repo/releases/download/x86_64
```

Danach kommen MikOS-Pakete und ihre Updates mit jedem gewöhnlichen Update (`sudo pacman -Syu`
oder MikOS Cockpit › System › Updates). Ein Zugang zu GitHub ist dafür nicht nötig.

> [!NOTE]
> Die Pakete sind **nicht signiert**. Die Übertragung läuft verschlüsselt über GitHub; dass ein
> Paket von hier stammt, prüft pacman nicht. Das Signieren steht auf der Warteliste.

## Was hier liegt

| Release | Inhalt |
|---|---|
| [`x86_64`](https://github.com/erebus04/mikos-repo/releases/tag/x86_64) | Pakete und Paketdatenbank – die Paketquelle `[mikos]`; `state.txt` nennt die Commits, aus denen gebaut wurde |
| [`iso`](https://github.com/erebus04/mikos-repo/releases/tag/iso) | das aktuelle Live- und Installationsmedium |
| `x86_64-vorstufe` | neu gebaute Pakete, solange sie geprüft werden – **nicht einbinden** |

| Ordner | Inhalt |
|---|---|
| `.github/workflows/` | die Abläufe (siehe [unten](#abläufe)) |
| `scripts/` | Bauen, Vorstufe, Prüfungen, Veröffentlichen – jeder Ablauf ruft nur diese Skripte |
| [`pakete/`](pakete/README.md) | eigene Bauanleitungen für Helium, die beiden Limine-Werkzeuge und den Treiber für 3D-Mäuse |
| `sources.conf`, `iso.conf` | welche Repos Quellen der Pakete und des ISO sind |

## Was gebaut wird

| Woher | Pakete |
|---|---|
| [mikos](https://github.com/erebus04/mikos), Ordner `packages/` | `mikos-settings` (Vorgaben, Werkzeuge, Startbild), `mikos-desktop` und `mikos-boot` (Meta-Pakete), `mikos-cockpit` (die App), `mikos-stil` (Plasma-Stil), `mikos-symbole` (Icons und Mauszeiger), `mikos-vela` (Vela aus dem Fork [erebus04/vela](https://github.com/erebus04/vela)) |
| dieses Repo, Ordner [`pakete/`](pakete/README.md) | `helium-browser-bin`, `limine-mkinitcpio-hook`, `limine-snapper-sync`, `spacenavd`, `spnavcfg` – Programme, die es bei Arch nicht gibt, mit eigenen Bauanleitungen direkt vom Hersteller |

Aus dem AUR kommt nichts. OnlyOffice holt MikOS beim ersten Start von Flathub;
alles andere kommt von Arch Linux.

## Vom Quelltext zum Paket

GitHub baut in einem frischen Arch-Linux-Container gegen die offiziellen Paketquellen von Arch –
dieselben Pakete, die auf einem MikOS-Rechner laufen (Ablauf **Pakete bauen**, `build.yml`).
In die Paketquelle kommt nur, was die Prüfung bestanden hat:

```mermaid
flowchart LR
    A["Quellen prüfen"] --> B["Bauen<br><i>ohne Token</i>"]
    B --> C["In die Vorstufe legen"]
    C --> D["Vorstufe prüfen"]
    D --> E{"Start des Rechners<br>betroffen?"}
    E -- ja --> F["Start-Probe<br><i>Installation in QEMU</i>"]
    E -- nein --> G["Veröffentlichen<br><b>x86_64</b>"]
    F --> G
```

| Schritt | Was geschieht | Skript |
|---|---|---|
| **Quellen prüfen** | Der Stand aller Quellen wird mit dem zuletzt veröffentlichten verglichen. Hat sich nichts geändert, endet der Lauf nach Sekunden. Dazu shellcheck und die nachgestellten Fälle der Vorstufe und der ISO-Freigabe | `source-state.sh`, `test-vorstufe.sh`, `test-iso-freigabe.sh` |
| **Bauen** | Für jede Bauanleitung genau der Commit, der im ersten Schritt festgehalten wurde. Was in dieser Version schon veröffentlicht ist, wird unverändert übernommen. Der Job führt fremde Bauskripte aus und hat deshalb **weder Schreibrecht noch ein Token**; sein Ergebnis gibt er als Artefakt weiter | `build.sh` |
| **In die Vorstufe legen** | Ein eigener Job, der nichts aus dem Artefakt ausführt: prüft, dass Dateien, Liste und Paketdatenbank zusammenpassen, und lädt nach `x86_64-vorstufe` | `vorstufe.sh` |
| **Vorstufe prüfen** | Ein zweiter frischer Container bindet die Vorstufe ein, installiert alle Pakete, vergleicht Prüfsummen und Lizenzen und probiert aus, was ohne Bildschirm geht: MikOS Cockpit starten und jede Seite öffnen, die Werkzeuge mit Verwalterrechten wirklich ausführen, ein AppImage aufnehmen, Helium und die Limine-Werkzeuge starten | `test-repo.sh` |
| **Start-Probe** | Nur wenn sich etwas geändert hat, an dem der Start des Rechners hängt (`limine-mkinitcpio-hook`, `limine-snapper-sync`, `mikos-boot` oder `mikos-apply`; verglichen wird der Inhalt der Pakete in beiden Releases, `boot-geaendert.sh`): MikOS wird mit dem Installer auf ein Platten-Abbild installiert und in QEMU gestartet – unverschlüsselt und verschlüsselt, jeweils auch aus einem Snapshot | `test-installation.sh` |
| **Veröffentlichen** | Erst jetzt wandern die Dateien der Vorstufe unverändert nach `x86_64`. Abgelöste Fassungen bleiben dort noch mindestens 24 Stunden liegen (`aufgehoben.txt`), damit ein Rechner, der gerade aktualisiert, nicht ins Leere greift | `promote.sh` |

Scheitert ein Schritt, bleibt die Paketquelle, wie sie war. Derselbe Stand wird einmal erneut
versucht (falls es nur das Netz war); scheitert er wieder, wartet der Ablauf auf eine Änderung der
Quellen – oder auf *Run workflow* mit dem Haken „Alle Pakete neu bauen“.

**Wann gebaut wird:** nach jeder Änderung im Quell-Repo (dessen Ablauf „Prüfen“ stößt den Bau an),
bei einem Push in dieses Repo, alle sechs Stunden und von Hand. Der Zeitplan fängt auf, was sonst
unbemerkt bliebe: eine neue Qt-Fassung bei Arch, eine Änderung am Vela-Fork, ein abgelaufenes Token.

<details>
<summary><b>Vela und Qt</b> – warum ein Paket an der Fassung eines Systempakets hängt</summary>

Vela nutzt interne Schnittstellen von Qt und soll nach jedem Qt-Update neu gebaut werden. Die
Qt-Version steht deshalb in der Paketversion, die Bauanleitung nennt `# MikOS-Neubau-bei: qt6-base`,
und die Quellen-Prüfung liest die aktuelle Qt-Version aus der Paketliste von Arch: Ändert sie sich,
wird neu gebaut. Dieselbe Zeile kann jede Bauanleitung verwenden, die an die Version eines
Systempakets gebunden ist.

</details>

## Das ISO: nur geprüft

Der Ablauf **ISO bauen** (`iso.yml`) baut das Medium auf Basis des offiziellen Arch-ISO mit
`iso/build.sh` aus dem Quell-Repo – **nur auf Anforderung**, ohne Zeitplan und ohne Auslöser bei
Änderungen. Der Lauf hält zu Beginn den Commit von `mikos` fest und arbeitet durchgehend mit ihm.

```mermaid
flowchart LR
    A["Start-Probe<br><i>unverschlüsselt und<br>verschlüsselt</i>"] --> B["Bauen<br><i>ohne Zugangsdaten</i>"]
    B --> C["Prüfen<br><i>Start, Installation,<br>erster Start in QEMU</i>"]
    C -- bestanden --> D["Veröffentlichen<br><b>iso</b>"]
    C -- gescheitert --> E["zweiter Anlauf,<br>sonst kein ISO"]
```

| Schritt | Was geschieht |
|---|---|
| **Start-Probe** | Installation mit dem Installer dieses Commits auf ein Platten-Abbild, Start in QEMU mit UEFI, Start aus einem Snapshot – einmal unverschlüsselt, einmal mit verschlüsselter Platte. Scheitert sie, wird nicht gebaut (`test-installation.sh`) |
| **Bauen** | ohne Zugangsdaten (`build-iso.sh bauen`) |
| **Prüfen** | Datei lesbar, Live-Abbild unbeschädigt (Prüfsumme aus dem ISO), MikOS-Bestandteile und Installer vorhanden; Start in QEMU mit UEFI; das Live-System meldet Anmeldebildschirm, Plasma-Sitzung, Fenster der Begrüßung, Netz und Paketquellen; Installation aus dem Live-System über die Tastatur; Neustart von der Platte; das installierte System meldet sich (`iso-probe.sh`) |
| **Veröffentlichen** | nur nach bestandener Prüfung, und nur genau das geprüfte ISO |

Das Ergebnis ist eindeutig: bestanden, gescheitert oder „nicht vollständig geprüft“ (Testumgebung
fehlt). Ein roter Schritt „Prüfen“ heißt: nicht veröffentlicht. Protokolle und Bildschirmfotos
liegen als Artefakt `iso-probe` am Lauf, das Ergebnis steht in dessen Zusammenfassung und in der
Beschreibung des Release. Ein Lauf dauert rund anderthalb Stunden.

| Schalter beim Start | Wirkung |
|---|---|
| „Nach bestandener Prüfung veröffentlichen“ aus | Probe-ISO: bauen und prüfen, nichts ablegen |
| „Trotzdem veröffentlichen“ | veröffentlicht auch nach gescheiterter oder unvollständiger Prüfung; der Lauf bleibt rot, und die Beschreibung des Release sagt es deutlich |
| „Gegenprobe“ | prüft die Prüfung selbst (beschädigtes ISO, Start ohne Medium, fehlendes QEMU); veröffentlicht nie |

Die Regeln der Freigabe prüft `scripts/test-iso-freigabe.sh` bei jedem Paketbau und zu Beginn jedes
ISO-Baus mit nachgestellten Ergebnissen.

## Aktuell bleiben

| Was | Wie |
|---|---|
| MikOS-Pakete | Änderungen im Quell-Repo stoßen den Bau an; nach bestandener Prüfung stehen sie in der Paketquelle |
| Helium, Limine-Werkzeuge | Der Ablauf **Fassungen prüfen** fragt täglich die Hersteller: Helium wird von selbst übernommen (Signatur geprüft), die Limine-Werkzeuge werden als Issue gemeldet und mit einem Klick übernommen – siehe [`pakete/README.md`](pakete/README.md) |
| alles andere | kommt von Arch Linux bzw. Flathub und aktualisiert sich mit dem System |

## Abläufe

Alle unter *Actions → Name des Ablaufs → Run workflow*.

| Ablauf | Wozu | Veröffentlicht |
|---|---|---|
| **Pakete bauen** | läuft von selbst; von Hand mit „Alle Pakete neu bauen und ersetzen“ (auch bei gleicher Version) oder „Start-Probe“ (auch ohne geänderte Boot-Pakete) | Pakete nach `x86_64` |
| **ISO bauen** | ein neues ISO – siehe [oben](#das-iso-nur-geprüft) | das ISO, wenn geprüft |
| **ISO prüfen** | dieselbe Prüfung für das schon veröffentlichte ISO. Sinnvoll, wenn es älter ist: Der Installer lädt die Pakete zum Zeitpunkt der Installation | nichts |
| **Installation prüfen** | die Start-Probe allein – auf Wunsch mit verschlüsselter Platte, Start aus einem Snapshot, Bildern der Arbeitsfläche und von MikOS Cockpit oder einer anderen Art der Installation (Dateien behalten, neben Windows, zweite Platte) | nichts |
| **Fassungen prüfen** | läuft täglich; von Hand: ein Paket wählen, um dessen neueste Fassung zu übernehmen | eine neue Bauanleitung |
| **Probe** | Werkzeug für die Entwicklung (Zweig `probe-arch`): beantwortet Fragen an ein echtes Arch-System | nichts |

## Ein weiteres Paket aufnehmen

- Liegt die Bauanleitung im Repo `mikos` unter `packages/<name>/`, wird sie ohne Zutun gebaut.
- Ein fremdes Programm: Ordner unter `pakete/` anlegen und in `scripts/fassungen.sh` eintragen,
  wo der Hersteller seine neueste Fassung nennt.
- Ein anderes Quell-Repo: eine Zeile in `sources.conf`. Repos, aus denen eine Bauanleitung selbst
  Quelltext holt (der Vela-Fork), werden automatisch mit überwacht.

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
