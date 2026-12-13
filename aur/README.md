# Bauanleitungen aus dem AUR

MikOS braucht einige Pakete, die es in den offiziellen Paketquellen von Arch nicht gibt. Ihre
Bauanleitungen (PKGBUILD samt Patches) stammen aus dem AUR und liegen hier **unverändert** als
geprüfte, festgehaltene Kopie. Der Paketbau (`scripts/build.sh`) baut sie wie die MikOS-Pakete und
legt sie in dieselbe Paketquelle.

Warum Kopien statt des AUR selbst oder einer fertigen Paketquelle wie Chaotic-AUR:

- **Nachvollziehbar:** Gebaut wird nur, was hier steht. Eine Änderung im AUR kommt erst nach einer
  Durchsicht hierher (Commit in diesem Repo). Das AUR war 2026 mehrfach Ziel von Angriffen über
  übernommene oder geänderte Pakete.
- **Weitergabe geklärt:** Für eine fertige fremde Paketquelle in einer eigenen Distribution braucht
  es die Zustimmung ihrer Betreiber; bei eigenen Bauten aus freien Quellen genügen die Lizenzen der
  Programme.
- **Wenige Pakete:** Es sind nur diese fünf.

| Paket | Version | Lizenz | AUR-Stand (Commit im Spiegel github.com/archlinux/aur) | übernommen |
|---|---|---|---|---|
| limine-mkinitcpio-hook | 1.41.0 | GPL-3.0 | `6b3bca12270e19262ea509f0cde4cede6cf2e255` (15.11.2026) | 12.12.2026 |
| limine-snapper-sync | 1.33.1 | GPL-3.0 | `9bb3e76aef7315cf45d20176b74a6c43d2afd567` (28.11.2026) | 12.12.2026 |
| onlyoffice-bin | 10.0.0 | AGPL-3.0-only | `35b7d85bf49e5a89c089115b49c92ef8d6daea35` (13.10.2026) | 12.12.2026 |
| helium-browser-bin | 0.23.1.1 | GPL-3.0-only AND BSD-3-Clause | `6b7877f26311eaf74e08c1d741d90e87d7b31e07` (10.12.2026) | 12.12.2026 |
| shelly-bin (mit shelly-flatpak-backend-bin) | 3.4.3 | GPL-3.0-only | `9768d893bf9a6052817bc030443fcdc8b2281980` (07.12.2026) | 13.12.2026 |

Durchgesehen am 12.12.2026:

- **limine-mkinitcpio-hook, limine-snapper-sync** (Zesko, Autor der Werkzeuge selbst): Quelltext
  per Git-Marke von gitlab.com/Zesko mit Prüfsumme; übersetzt mit GraalVM (Download von
  github.com/graalvm, Prüfsumme) und Gradle aus Arch. `limine-mkinitcpio-hook` enthält
  `limine-entry-tool` mit; das gleichnamige eigene Paket ist deshalb nicht nötig.
- **onlyoffice-bin** (Betreuer: Arch-Paketbetreuer Daniel Bermond, Robin Candau): `.deb` von den
  GitHub-Releases von ONLYOFFICE mit Prüfsumme, ein Patch an der `.desktop`-Datei (`%U` → `%F`).
- **helium-browser-bin**: Archiv von den GitHub-Releases von imputnet mit Prüfsumme **und**
  Signatur (Schlüssel `BE677C1989D35EAB2C5F26C9351601AD01D6378E`, Helium <helium@imput.net>); zwei
  Patches: Startskript liest Schalter aus `helium-browser-flags.conf`, `.desktop`-Datei ruft
  `helium-browser` auf. Der PKGBUILD steht unter 0BSD (Datei `LICENSE`).

Durchgesehen am 13.12.2026:

- **shelly-bin** (Betreuerin: Zoey Bauer, die Autorin von Shelly, und Caroline Snyder): die
  fertigen Programme von den GitHub-Releases von Seafoam-Labs/Shelly-ALPM, jede Datei mit
  Prüfsumme; zwei Symbole von derselben Versionsmarke. Beigaben: Starter, Einstellungsdatei für
  AUR-Bauten (`/etc/shellybuild.conf`), ein Skript, das Flatpak-Startern des Benutzers den Punkt
  „Manage in Shelly“ gibt (schreibt nur nach `~/.local/share/applications`), und die Polkit-Regel:
  `/usr/bin/shelly` über pkexec nur mit dem Passwort eines Verwalters (`auth_admin_keep`).
  Beim Paketbau wird das geladene Programm einmal gestartet (`shelly utility --docs` für die
  Handbuchseite). Dieselben Beigaben wie im Quellpaket `shelly` (verglichen). Die fertige Fassung
  statt des Baus aus dem Quelltext, weil der Zig ab 0.17.1 und beim Bau weitere Quellen aus dem
  Netz braucht; MikOS hält es damit wie bei OnlyOffice und Helium.

Nicht übernommen sind die `.gitignore`-Dateien der AUR-Repos (sie schließen dort alle Dateien aus
und spielen für den Bau keine Rolle).

Aktualisieren: neuen Stand aus dem AUR holen (`git clone --branch <paket> --single-branch
https://github.com/archlinux/aur.git`), Unterschiede zum Ordner hier durchsehen, Dateien ersetzen,
Tabelle oben nachtragen.
