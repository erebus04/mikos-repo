#!/usr/bin/env python3
"""Update-Ampel: der Stand, den MikOS Cockpit vor einem Update zeigt.

Der Ablauf „Update-Ampel“ (.github/workflows/ampel.yml) installiert MikOS mehrmals am Tag mit dem
aktuellen Stand von Arch Linux in eine VM, startet sie und meldet sich über die Tastatur an
(scripts/test-installation.sh). Dieses Werkzeug entscheidet, ob eine neue Probe nötig ist, und
schreibt das Ergebnis als kleine Datei (stand.json), die im Zweig „ampel“ dieses Repos liegt. MikOS
Cockpit lädt sie bei der Update-Suche und vergleicht die anstehenden Pakete mit den geprüften.

  ampel.py noetig STAND LISTE [--erzwingen]      „ja: <Grund>“ oder „nein“ (STAND darf fehlen)
  ampel.py bestaetigen STAND                     derselbe Stand, „bestaetigt“ auf jetzt
  ampel.py stand --ergebnisse ORDNER --liste LISTE [--alt STAND] [--gut GUT] --lauf NR --anlaeufe N
                                                 der neue Stand aus dem Ergebnis einer Probe
  ampel.py kurz STAND                            der Stand in einer Zeile (für das Protokoll)

LISTE ist die Ausgabe von „pacman -Sl“ (Paketquelle, Name, Fassung). Der ORDNER einer Probe enthält
ergebnis.txt (bestanden|gescheitert), ende.txt (Sekunden seit 1970), pakete.txt („Name Fassung“ je
Zeile, wenn die Installation so weit kam), schritt.txt und fehler.txt.

Alles, was aus der Probe kommt, ist hier nur Text: Paketnamen und Fassungen müssen dem üblichen
Muster folgen, Meldungen werden gekürzt und von Steuerzeichen befreit. Ausgeführt wird davon nichts.
"""
import argparse
import json
import os
import re
import sys
import time

FORMAT = 1
NAME = re.compile(r"^[a-z0-9@_+][a-z0-9@._+-]{0,127}$")
VERSION = re.compile(r"^[A-Za-z0-9.:_+~-]{1,96}$")
MAX_PAKETE = 6000
MAX_GEAENDERT = 80
# Auch ohne geänderte Pakete: nach so vielen Tagen neu prüfen (Spiegel, Bau-Rechner, QEMU ändern sich auch).
HOECHSTALTER = 7 * 86400


def jetzt():
    return int(os.environ.get("AMPEL_JETZT") or time.time())


def text(path, limit):
    """Eine Meldung aus der Probe: eine Zeile, ohne Steuerzeichen, gekürzt."""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            raw = f.read(4096)
    except OSError:
        return ""
    cleaned = "".join(" " if (ord(c) < 32 or ord(c) == 127) else c for c in raw)
    # Verweise auf die Bilder im Protokoll des Laufs sagen dem Leser in MikOS Cockpit nichts
    cleaned = re.sub(r"\s*\(Bild(er)? [^)]*\)", "", cleaned)
    cleaned = " ".join(cleaned.split())
    return cleaned if len(cleaned) <= limit else cleaned[: limit - 1] + "…"


def lies_pakete(path):
    """„Name Fassung“ je Zeile (pacman -Q). Zeilen, die nicht so aussehen, fallen weg."""
    found = {}
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                parts = line.split()
                if len(parts) == 2 and NAME.match(parts[0]) and VERSION.match(parts[1]):
                    found[parts[0]] = parts[1]
                if len(found) >= MAX_PAKETE:
                    break
    except OSError:
        pass
    return found


def lies_liste(path):
    """„Paketquelle Name Fassung“ je Zeile (pacman -Sl). Bei gleichem Namen gilt die erste Quelle, wie bei pacman."""
    found = {}
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            parts = line.split()
            if len(parts) >= 3 and NAME.match(parts[1]) and VERSION.match(parts[2]):
                found.setdefault(parts[1], parts[2])
    return found


def lies_stand(path):
    """Ein früherer Stand – oder None, wenn es keinen gibt oder er nicht lesbar ist."""
    if not path:
        return None
    try:
        with open(path, encoding="utf-8") as f:
            stand = json.load(f)
    except (OSError, ValueError):
        return None
    if not isinstance(stand, dict) or stand.get("format") != FORMAT:
        return None
    if stand.get("ergebnis") not in ("bestanden", "gescheitert") or not isinstance(stand.get("zeit"), int):
        return None
    pakete = stand.get("pakete")
    if not isinstance(pakete, dict):
        return None
    stand["pakete"] = {n: v for n, v in pakete.items() if isinstance(n, str) and isinstance(v, str) and NAME.match(n) and VERSION.match(v)}
    return stand


def unterschiede(alt, neu):
    """Was sich von „alt“ nach „neu“ geändert hat: geänderte, neue und weggefallene Pakete."""
    rows = []
    for name in sorted(set(alt) | set(neu)):
        von, nach = alt.get(name, ""), neu.get(name, "")
        if von != nach:
            rows.append({"name": name, "von": von, "nach": nach})
    return rows


def noetig(stand, liste, erzwingen):
    """Braucht es eine neue Probe? Antwort als (bool, Grund)."""
    if erzwingen:
        return True, "von Hand verlangt"
    if stand is None:
        return True, "noch kein Stand"
    if stand["ergebnis"] != "bestanden":
        return True, "die letzte Probe ist gescheitert"
    if not stand["pakete"]:
        return True, "der letzte Stand nennt keine Pakete"
    anders = [n for n, v in stand["pakete"].items() if liste.get(n) != v]
    if anders:
        return True, f"{len(anders)} Pakete haben sich geändert: " + ", ".join(sorted(anders)[:12]) + (" …" if len(anders) > 12 else "")
    if jetzt() - stand["zeit"] > HOECHSTALTER:
        return True, "die letzte Probe ist älter als sieben Tage"
    return False, "derselbe Stand wie bei der letzten Probe"


def neuer_stand(ordner, liste, alt, gut, lauf, anlaeufe):
    ergebnis = text(os.path.join(ordner, "ergebnis.txt"), 20)
    if ergebnis not in ("bestanden", "gescheitert"):
        raise SystemExit(f"ampel: {ordner}/ergebnis.txt nennt kein Ergebnis – die Probe ist nicht zu Ende gelaufen.")
    ende = text(os.path.join(ordner, "ende.txt"), 20)
    zeit = int(ende) if ende.isdigit() else jetzt()
    pakete = lies_pakete(os.path.join(ordner, "pakete.txt"))
    stand = {"format": FORMAT, "zeit": zeit, "bestaetigt": zeit, "ergebnis": ergebnis, "lauf": lauf, "anlaeufe": anlaeufe}
    if ergebnis == "bestanden":
        if len(pakete) < 300:
            raise SystemExit(f"ampel: Die Probe meldet „bestanden“, nennt aber nur {len(pakete)} Pakete – das passt nicht zusammen.")
        stand["pakete"] = pakete
        return stand
    stand["schritt"] = text(os.path.join(ordner, "schritt.txt"), 120)
    stand["fehler"] = text(os.path.join(ordner, "fehler.txt"), 400)
    # Die letzte bestandene Probe: der Stand davor, wenn er bestanden war, sonst der gemerkte.
    basis = alt if (alt and alt["ergebnis"] == "bestanden") else gut
    if not pakete and basis:
        # Die Installation kam nicht bis zur Paketliste: Dann gilt, was die Paketquellen für die Pakete der
        # letzten bestandenen Probe gerade anbieten.
        pakete = {n: liste[n] for n in basis["pakete"] if n in liste}
    stand["pakete"] = pakete
    if basis:
        rows = unterschiede(basis["pakete"], pakete)
        stand["gut"] = {"zeit": basis["zeit"], "lauf": basis.get("lauf", 0)}
        stand["geaendertAnzahl"] = len(rows)
        stand["geaendert"] = rows[:MAX_GEAENDERT]
    return stand


def main():
    parser = argparse.ArgumentParser(description="Update-Ampel")
    sub = parser.add_subparsers(dest="befehl", required=True)
    p = sub.add_parser("noetig")
    p.add_argument("stand")
    p.add_argument("liste")
    p.add_argument("--erzwingen", action="store_true")
    p = sub.add_parser("bestaetigen")
    p.add_argument("stand")
    p = sub.add_parser("kurz")
    p.add_argument("stand")
    p = sub.add_parser("stand")
    p.add_argument("--ergebnisse", required=True)
    p.add_argument("--liste", required=True)
    p.add_argument("--alt", default="")
    p.add_argument("--gut", default="")
    p.add_argument("--lauf", type=int, required=True)
    p.add_argument("--anlaeufe", type=int, required=True)
    args = parser.parse_args()

    if args.befehl == "noetig":
        liste = lies_liste(args.liste)
        if len(liste) < 5000:
            raise SystemExit(f"ampel: Die Liste der Paketquellen nennt nur {len(liste)} Pakete – unvollständig geladen?")
        ja, grund = noetig(lies_stand(args.stand), liste, args.erzwingen)
        print(("ja: " if ja else "nein: ") + grund)
        return
    if args.befehl == "kurz":
        stand = lies_stand(args.stand)
        if stand is None:
            raise SystemExit("ampel: Der Stand ist nicht lesbar.")
        if stand["ergebnis"] == "bestanden":
            print(f"bestanden, {len(stand['pakete'])} Pakete")
        else:
            print("gescheitert: " + " – ".join(t for t in (stand.get("schritt", ""), stand.get("fehler", "")) if t))
        return
    if args.befehl == "bestaetigen":
        stand = lies_stand(args.stand)
        if stand is None:
            raise SystemExit("ampel: Es gibt keinen lesbaren Stand, der sich bestätigen ließe.")
        stand["bestaetigt"] = max(jetzt(), stand["zeit"])
        out = stand
    else:
        out = neuer_stand(args.ergebnisse, lies_liste(args.liste), lies_stand(args.alt), lies_stand(args.gut), args.lauf, args.anlaeufe)
    json.dump(out, sys.stdout, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
