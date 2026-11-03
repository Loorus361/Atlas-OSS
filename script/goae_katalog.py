#!/usr/bin/env python3
"""Erzeugt den GOÄ-Katalog der Mac-App aus dem amtlichen Gebührenverzeichnis (docs/GESUNDHEIT.md).

Quelle: https://www.gesetze-im-internet.de/go__1982/xml.zip (Anlage zur GOÄ, amtliches Werk nach § 5 UrhG).
Aufruf: script/goae_katalog.py <Pfad zur entpackten XML-Datei> [Zieldatei]
Bricht ab, wenn die Struktur nicht zu den Prüfwerten unten passt, statt einen lückenhaften Katalog zu schreiben.
"""
import json
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

DEFAULT_OUTPUT = Path(__file__).resolve().parent.parent / "AtlasHealth/Resources/goae-katalog.json"
CODE = re.compile(r"^(\d{1,4}[a-z]?(\.H\d?)?|[A-K]|K ?[12])$")
POINTS = re.compile(r"^\d[\d.]*$")
RANGE = re.compile(r"^(\w+(?: \d)?) bis (\w+(?: \d)?)$")
# Abschnitt A der Anlage: Leistungen nur bis 2,5-fach (§ 5 Abs. 3). Ändert sich der amtliche Wortlaut, bricht das Skript ab.
REDUCED_TEXT = ("Nummern 2 und 56 in Abschnitt B, Nummern 250, 250a, 402 und 403 in Abschnitt C, Nummern 602, 605 bis 617, "
                "620 bis 624, 635 bis 647, 650, 651, 653, 654, 657 bis 661, 665 bis 666, 725, 726, 759 bis 761 in Abschnitt F, "
                "Nummern 855 bis 857 in Abschnitt G, Nummern 1001 und 1002 in Abschnitt H, Nummern 1255 bis 1257, 1259, 1260, "
                "1262, 1263, 1268 bis 1270 in Abschnitt I, Nummern 1401, 1403 bis 1406, 1558 bis 1560 in Abschnitt J, "
                "Nummern 4850 bis 4873 in Abschnitt N.")
# „Nur mit dem einfachen Gebührensatz“ ohne Bedingung, von Hand aus den 22 Sätzen des amtlichen Textes gelesen. Bedingte
# Fälle (355–357, 5306–5308, nur „im Zusammenhang mit …“) bleiben im normalen Rahmen; der Hinweis steht bei der Ziffer.
SINGLE_RATE = {"52", "95", "96", "100", "101", "102", "401", "404", "405", "406", *map(str, range(440, 450)), "5328", "5335", "5377",
               *map(str, range(5480, 5486)), "5732", "5733", "5803", "5832", "5833", "5841", "5852", "5853", "5854"}
SINGLE_RATE_SENTENCES = 22
# Stichproben aus dem amtlichen Text: Ziffer -> (Abschnitt, Punkte, Gebührenrahmen).
SAMPLES = {"1": ("B", 80, "standard"), "2": ("B", 30, "reduced"), "3": ("B", 150, "standard"), "A": ("B", 70, "single"),
           "K 1": ("B", 120, "single"), "250": ("C", 40, "reduced"), "437": ("C", None, "lab"), "3501": ("M", 60, "lab"),
           "4020": ("M", 250, "lab"), "5000": ("O", 50, "reduced"), "52": ("B", 100, "single"), "5733": ("O", 800, "single"), "500": ("E", 38, "reduced")}


def text(element):
    return " ".join("".join(element.itertext()).split())


def annex(root):
    for norm in root.findall("norm"):
        if norm.find("metadaten").findtext("enbez") == "Anlage":
            return norm.find(".//Content")
    raise SystemExit("Anlage nicht gefunden")


def number(code):
    return int(re.match(r"\d+", code)[0]) if code[0].isdigit() else None


def overview(paragraph):
    """Abschnitte und Unterabschnitte mit ihren Nummernbereichen aus der amtlichen Übersicht."""
    sections, current = [], None
    for row in paragraph.find(".//table").iter("row"):
        cells = [text(entry) for entry in row.findall("entry")]
        if len(cells) == 4 and re.fullmatch(r"[A-P]\.", cells[1]):
            current = {"letter": cells[1][0], "title": cells[2], "range": cells[0], "subs": []}
            sections.append(current)
        elif len(cells) == 5 and current:
            current["subs"].append({"range": cells[0], "title": f"{cells[2]} {cells[3]}"})
    return [s for s in sections if s["letter"] != "A"]


def in_range(code, spec):
    match = RANGE.match(spec)
    if not match:
        raise SystemExit(f"Nummernbereich nicht lesbar: {spec}")
    low, high = match[1], match[2]
    if number(code) is None:
        return not low[0].isdigit() and low[0] <= code[0] <= high[0] and (not code.startswith("K ") or code == high)
    return low[0].isdigit() and number(low) <= number(code) <= number(high)


def locate(code, sections):
    for section in sections:
        if number(code) is None and section["letter"] != "B":
            continue
        if section["letter"] == "B" and number(code) is None or in_range(code, section["range"]):
            subsection = next((sub["title"] for sub in section["subs"] if in_range(code, sub["range"])), None)
            return section, subsection
    raise SystemExit(f"Ziffer {code} liegt in keinem Abschnitt")


def reduced_numbers(paragraph):
    if not text(paragraph).endswith(REDUCED_TEXT):
        raise SystemExit("Wortlaut von Abschnitt A hat sich geändert; REDUCED_TEXT und die Liste prüfen")
    numbers = set()
    for part in re.findall(r"\d+[a-z]?(?: bis \d+)?", REDUCED_TEXT):
        if " bis " in part:
            low, high = part.split(" bis ")
            numbers.update(str(n) for n in range(int(low), int(high) + 1))
        else:
            numbers.add(part)
    return numbers


def rate(code, section, reduced):
    """Gebührenrahmen nach § 5 und Abschnitt A; Zuschläge laut Allgemeinen Bestimmungen nur einfach."""
    if number(code) is None or code in SINGLE_RATE:
        return "single"
    if section == "M" or code == "437":
        return "lab"
    if section in ("E", "O") or code in reduced:
        return "reduced"
    return "standard"


def parse(content):
    paragraphs = list(content)
    sections, reduced = overview(paragraphs[0]), reduced_numbers(paragraphs[1])
    if text(content).count("nur mit dem einfachen Gebührensatz") != SINGLE_RATE_SENTENCES:
        raise SystemExit("Sätze zum einfachen Gebührensatz haben sich geändert; SINGLE_RATE prüfen")
    entries, current, group = {}, None, None

    for paragraph in paragraphs[2:]:
        for table in paragraph.findall(".//table"):
            for row in table.iter("row"):
                cells = [text(entry) for entry in row.findall("entry")]
                if len(cells) < 3 or cells[0] == "Nummer":
                    continue
                if len(cells) == 3:
                    if POINTS.match(cells[1]):  # Gruppenkopf: die folgenden Katalogziffern teilen sich die Punktzahl.
                        group, current = {"text": cells[0], "points": int(cells[1].replace(".", "")), "prefix": None}, None
                    elif cells[0].endswith(".") and current:
                        current["notes"].append(cells[0])  # Bestimmung über die ganze Zeilenbreite
                    elif cells[0] and cells[0] != "Katalog":
                        group, current = None, None  # Zwischenüberschrift
                    continue
                code, body, points = cells[-4], cells[-3], cells[-2]
                has_points = bool(POINTS.match(points))
                if CODE.match(code):
                    code = re.sub(r"^K ?([12])$", r"K \1", code)
                    limit = re.fullmatch(r"(\d+[a-z]?)\.(H\d)", code)
                    plain = limit[1] if limit else code
                    if plain in entries:
                        raise SystemExit(f"Ziffer {plain} doppelt")
                    section, subsection = locate(plain, sections)
                    if has_points:
                        group = None
                    leading = f"{group['prefix']} {body}" if group and group["prefix"] else body
                    current = {"code": plain, "text": leading,
                               "points": int(points.replace(".", "")) if has_points else group["points"] if group else None,
                               "section": section["letter"], "sectionTitle": section["title"], "subsection": subsection,
                               "rate": rate(plain, section["letter"], reduced), "notes": []}
                    if group:
                        current["notes"].append(group["text"])
                    if limit:
                        current["notes"].append(f"Fällt unter den Höchstwert {limit[2]}.")
                    entries[plain] = current
                elif code or not body:
                    current = None if code else current  # Überschrift in Tabellenform
                elif current and current["points"] is None and has_points:
                    current["text"] += " " + body  # Leistungstext über zwei Tabellenzeilen, Punkte in der letzten
                    current["points"] = int(points.replace(".", ""))
                elif has_points:  # Gruppenkopf in vierspaltiger Tabelle
                    group, current = {"text": body, "points": int(points.replace(".", "")), "prefix": None}, None
                elif group and len(body) < 60 and not body.endswith("."):
                    group["prefix"] = body  # z. B. „Antikörper gegen“ vor Katalogziffern
                elif current:
                    current["notes"].append(body)
    for entry in entries.values():
        entry["text"] = re.sub(r"\s*\.{2,}\s*$", "", entry["text"])
    return list(entries.values())


def main():
    source = Path(sys.argv[1])
    output = Path(sys.argv[2]) if len(sys.argv) > 2 else DEFAULT_OUTPUT
    entries = parse(annex(ET.parse(source).getroot()))
    by_code = {entry["code"]: entry for entry in entries}
    for code, (section, points, frame) in SAMPLES.items():
        entry = by_code.get(code)
        if not entry or entry["section"] != section or (points and entry["points"] != points) or entry["rate"] != frame:
            raise SystemExit(f"Prüfwert {code} passt nicht: {entry}")
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(entries, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"{len(entries)} Ziffern, {sum(e['points'] is None for e in entries)} ohne Punktzahl -> {output}")


if __name__ == "__main__":
    main()
