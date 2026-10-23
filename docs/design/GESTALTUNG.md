# Gestaltung

Mac: abgenommener Stand. iPhone: Entwurf D „Heute mit Erfassen-Leiste“ in den Farben „Papier
mit Bereichsfarben“, gewählt in #66, umgesetzt in
#79 und am 12. Oktober 2026 übernommen; die frühere Tab-Oberfläche ist
entfernt (liegt in Git, Tag `beta-vor-design-d`). App-Symbol: [APP-ICON.md](APP-ICON.md). Entwurfsquelle: `~/Projekte/Atlas-Design/`
(README mit Entscheidungen, Artboards D1–D18). Brief für den Neuentwurf: [claude-design/](claude-design/00-AUFTRAG.md).

## Grundsätze

- Atlas soll wie eine von Apple gebaute App wirken: native Bausteine, semantische Farben, Dark Mode, Tastaturzugang,
  flexible Fenstergrößen. Sachliche Texte, keine Hinweis- oder Werbetexte in der Oberfläche, Farben zurückhaltend.
- Eine App für alle Bereiche, auch auf dem iPhone; keine Begleit-Apps je Bereich (Carlos, 27.09.2026). Eigene App nur
  neu prüfen, falls später eine andere Person einen einzelnen Bereich mit eingeschränkten Rechten nutzt.
- Gestaltungsvorbild für Notizen und ruhige Schreibflächen ist Bear.
- Bereiche stehen gleichrangig nebeneinander (iPhone: Bereichskarten in „Heute“, Mac: Bereichswechsel). Neue Bereiche
  folgen den Bauregeln von D (unten), statt als Abschnitt angehängt zu werden.

## Mac

- Apple-Seitenleiste (`NavigationSplitView`) mit Standard-Ein-/Ausblenden (⌃⌘S, Darstellungsmenü). Eingeklappt bleibt
  eine schmale Symbolleiste mit allen Seiten und dem Bereichswechsel. Bewusste Grenze: Die schmale Leiste gleitet beim
  Umschalten separat herein; eine selbst gebaute, in der Breite animierte Seitenleiste wurde verworfen.
- Bereichswechsel unten als schlichte Seitenleistenzeile: Ein Klick klappt die anderen Bereiche direkt darüber im
  selben Zeilenstil auf; in der schmalen Leiste nur als Symbole.
- Seitentitel und Datum in der Fensterleiste statt eigener Überschriften; Tagesnavigation des Verlaufs in der
  Werkzeugleiste, Medikamentenaktionen in der Seite. Speicher- und Abgleichsstatus oben als Statusanzeige.
- Deutsches App-Menü mit „Einstellungen …“ (⌘,) als eigenes Fenster, Menü „Gehe zu“ mit ⌘1–⌘7. Mindestfenster
  720 × 520.
- Die globale Übersicht (#33) ordnet Bereichskarten nach Fensterbreite an. Stand-Zeilen zeigen höchstens drei
  Werte; darunter stehen fällige Aufgaben, aktuelle Routen und Links zu vorhandenen Notizen. Leere Bereiche und
  erledigte Aufgaben entfallen. Nachträge und Korrekturen liegen auf den Fachseiten bzw. im Verlauf.
- Notizen lassen sich über den Bereichslink der Übersicht oder die Auswahl in der Werkzeugleiste filtern.
- Monatskalender und direkte Uhrzeiteingabe bleiben erhalten. Die Medikamentenseite zeigt weiterhin den ganzen Tag.
- Formulare nutzen die gemeinsame Vorlage `Atlas/Design/FormSheet.swift` (natives gruppiertes Formular, Eingabetaste
  speichert, Esc bricht ab). Zahlenfelder mit Einheit über `Atlas/Design/UnitField.swift`: Einheit neben dem Feld,
  nie darüber. Systemtextstile statt fester Schriftgrößen.
- Notizen und „Zuletzt gelöscht“ oberhalb der Bereichsseiten, ⌘N, Suche.

## iPhone: Entwurf D

Code in `AtlasPhone/DesignD/`, Bausteine in `AtlasPhone/Design/Papier/`; gilt für Atlas und Atlas Beta.
Begleiter für alle Bereiche, kein verkleinerter Mac: erfassen, abhaken, starten/stoppen, nachsehen. Futterplan,
Einnahmezeiten (#84) und Pflegeaufgaben (#87) lassen sich auf beiden Geräten einrichten. Blätter an der ganzen Ansicht anbringen, nicht an
Abschnitten innerhalb einer Liste (baut die Liste neu auf, schließt SwiftUI ein dort angebrachtes Blatt sofort).

### Entscheidungen

- Keine Tab-Leiste. Start ist **Heute** mit ein- und ausklappbaren Bereichskarten (Rosie, Privat; Arbeit nur mit
  Inhalt). Reihenfolge in den Einstellungen änderbar, Einklappen je Bereich gemerkt.
- Leiste unten **Gassi · Erfassen · Suche**; Gassi als runder Play-Knopf ohne Beschriftung, Erfassen breit. Bei
  laufender Runde: Pause, Beenden, Zeit; Tippen öffnet die Runde. Seiten mit eigener Fläche unten (Suchfeld, „Sichern“,
  Notiz bearbeiten) und eingeblendete Tastatur blenden die Leiste aus (`dHidesBottomBar`).
- **Erfassen** ist eine reine Auswahl über alle Bereiche, danach das jeweilige Blatt.
- Linker Daumen: Bedienelement links, Status rechts. Leerer Kreis = ein Tipp erledigt, Plus = öffnet ein Blatt.
- **Stand-Zeile** oben in der Bereichskarte, höchstens drei Werte (Rosie: Gassi, Fütterung, Futter), flach mit
  Haarlinien. Rosie: Gassi öffnet den Verlauf Rosie mit Filter Gassi (immer, auch während einer Runde), Fütterung
  und Futter öffnen die Fütterungs-Übersicht des Futtertags (#106).
- Bereichskarten sind innen flach: eine ruhige Fläche je Karte, Trennlinien statt eingelegter Kapseln oder Flächen.
- Heute zeigt nur Fälliges; „Später“ steht eingeklappt am Ende der Karte. Erledigtes verschwindet aus Heute (nur in
  diesem Besuch Abgehaktes bleibt zum Zurücknehmen stehen) und steht im Verlauf und im Bereich.
- Erfassen: alle Kacheln gleich, keine hervorgehobene Kachel.
- Bereich Privat: „Routinen“ (technisch Tracker; Menge optional), je Routine eine Zeile (Plus trägt ein, Tippen öffnet
  die Routine mit Rhythmus, Erinnerung, Name/Menge, Einträgen, Ausblenden); Wiegen im selben Muster. Kein „…“.
- Erinnerungen aller Bereiche an einer Stelle: Einstellungen → Erinnerungen (Rosie, Routinen).
- Lupe („Nachsehen“): zuerst Notizen und Tags, darunter der Verlauf.
- Bewertung (Lahmheit, Motivation): − und + wirken auch ohne Wert (von 4 aus).
- Einstellungen für alle Bereiche hinter dem Knopf oben rechts in Heute, Einstellungen eines Bereichs hinter „…“ im
  Bereich. Futterplan, Medikamentenzeiten und Pflegeaufgaben sind auch im iPhone-Bereich Rosie erreichbar.
- Verlauf liegt im Bereich und hinter der Suche. Notizen gehören zu einem Bereich.
- Übernommen: Medikamente fällig ab 10:30/13:30/17:30, Distanzformat, Bewertung 1–7 in halben Schritten, Stationen
  mit „OK“, Wiegen „Auf dem Arm“, vorgemerkte Automatengabe, Futtertag mit Wechsel 04:00, Abgleichstatus.

### Bauregeln für neue Module

1. Heute: eine Zeile, nur wenn etwas fällig ist. 2. Erfassen: ein Eintrag. 3. Bereich: eine Kachel mit Status.
4. Verlauf: jeder Eintrag erscheint dort. 5. Einstellungen: im Bereich hinter „…“. 6. Stand: höchstens drei Werte.

Technisch: SF-Systemschrift mit Textstilen (Dynamic Type), Ziffern tabellarisch, Tippflächen ≥ 44 pt, große Schrift
bricht um statt abzuschneiden. Blätter an der ganzen Ansicht anbringen, nicht in Listenabschnitten.

### Farben „Papier mit Bereichsfarben“

Warmes Papier, dunkle Tinte, kein gemeinsames Akzentblau. Bereichsfarbe nur am Symbol, an den Beschriftungen
der Stand-Zeile und am Plus (heller Ton). Kopfzeilen, Kreise und Zeilen neutral; „Erfassen“ und Hauptknöpfe in Tinte; Überfälliges Rostrot.
Dunkel ist eine abgeleitete Papier-Fassung und **vorläufig** (im Entwurf nicht gezeichnet). Quelle: `Paper` in
`AtlasPhone/Design/Papier/PaperColors.swift`.

| Rolle | Hell | Dunkel (vorläufig) |
|---|---|---|
| Hintergrund | `#F3EFE6` | `#1B1916` |
| Karte | `#FBF9F4` | `#26231F` |
| Tinte (Text, dunkle Knöpfe) | `#211E1A` | `#EEE8DD` |
| Nebentext | `#625C52` | `#ABA393` |
| Trennlinie | `#E7E1D5` | `#38332D` |
| Fläche (Kapseln) | `#ECE6DA` | `#34302A` |
| Spur (Umschalter, Balken) / gewählter Abschnitt | `#E3DCCD` / `#FBF9F4` | `#332F29` / `#4A443B` |
| Kreisumriss | `#8C8475` | `#968E7F` |
| Pfeil | `#B3AB9C` | `#6F685D` |
| Leise (Tastaturleiste) | `#F7F3EB` | `#211E1B` |
| Überfällig | `#A23A1E` | `#E07B5C` |
| Läuft, erledigt, Gassi | `#3E6B3A` | `#7DB074` |
| Rosie: Farbe, hell, dunkel | `#9C6B1C`, `#F1E3C6`, `#6B470B` | `#D3A55B`, `#3B2E1B`, `#F0D9AA` |
| Privat: Farbe, hell, dunkel | `#3F6F68`, `#DCE8E3`, `#2B504B` | `#7FB2A9`, `#1E3431`, `#CFE5DE` |
| Arbeit: Farbe, hell, dunkel | `#6B5A86`, `#E6E0EE`, `#4A3D5E` | `#A897C6`, `#2D2740`, `#DED4EE` |

Hell aus dem Entwurf übernommen; hell/dunkel für Arbeit selbst abgeleitet.

### Bausteine (`AtlasPhone/Design/Papier/`)

- `PaperRow`: Zeile mit Kreis (erledigen), Plus (Blatt) oder Symbol links, Titel/Untertitel, Status rechts; Zustände
  offen, erledigt (grüner Haken, Text grau), überfällig (Status Rostrot), läuft.
- `PaperAreaCard`: Bereichskarte mit Symbol, Titel (öffnet den Bereich), „n offen“, Einklappknopf.
- `PaperStandBand`: Stand-Zeile mit höchstens drei Werten, flach mit Haarlinien; bei großer Schrift untereinander.
- `PaperDisclosureRow`: leise einklappbare Zeile, flach (z. B. „Später“, ausgeblendete Einnahmen).
- `PaperStepperCapsule` („− | +“ als eine Kapsel), `PaperPrimaryButton` (Hauptknopf in Tinte).
- Gassi (`AtlasPhone/DesignD/Gassi/`): Kartenkachel der laufenden Runde (D3), Detail (D18), Bewertungsblatt (D9),
  Rundenblatt, Zeitkorrektur, Gassi-Einstellungen. Karte (`WalkMap`), Notiz-Speicherung und Feldbindungen teilen sie
  mit der bisherigen Oberfläche (`AtlasPhone/Gassi/UI/`).
- Routine (`AtlasPhone/DesignD/Routine/`): Rhythmus einer Einnahme bzw. des Wiegens (D11, als Seite statt Blatt) und
  Richtzeiten der Mahlzeiten; Seitenrahmen `DRoutinePage`, Auswahlzeile `DRadioRow`.
- `PaperSheet` (Blatt mit Kopf „Bereich · Art“, Titel, Schließen und Hauptknopf unten), `PaperGroup`, `PaperFieldRow`
  (Beschriftung links, Auswahl rechts; bei großer Schrift darunter), `PaperSegments` (Umschalter in einer Spur),
  `PaperChip`, `PaperDestructiveButton`, `PaperFootnote`.
- `paperList()`/`paperRow()` (Unterseiten als Liste auf Papier), `PaperLinkRow` (Titel, Wert, Pfeil).
- Bereiche (`AtlasPhone/DesignD/Bereiche/`): `DAreaPage` (Kopf, „…“), `DStatusTile`/`DTileGrid` (eine Kachel je Modul,
  Spalten nach Schriftgröße), Unterseiten Fütterung, Medikamente, Pflege, Gewicht, Einnahmen, Notizen (D8).
- Verlauf (`AtlasPhone/DesignD/Suche/`): `DHistorySources` liefert je Quelle eine Eintragsart (`DHistoryEntry.Kind`);
  eine neue Art = ein Fall plus eine Quelle plus ihre Filter-Art in `DHistoryEntry.filterKind` (Switch ohne
  `default`). Suche, ganzer Verlauf und Bereichsverlauf nutzen dieselben Einträge. Artfilter (#105,
  `DHistoryKindFilter`): Chip-Leiste mit Anzahl, „Alle Arten“ fest links, Art als Untertitel („Nur Gassi“), bei
  aktivem Filter Anzahl im Tageskopf; nur Arten des Bereichs, beim Bereichswechsel zurückgesetzt. Gemerkt wird nur der
  Bereich des ganzen Verlaufs, die Art gilt für den Besuch; vorwählbar über `DRoute.areaHistory(_:kind:)`.

### Wo jede heutige Funktion in D liegt

„Papier“ = eigene D-Fassung vorhanden; „alt“ = öffnet in Beta die bisherige Ansicht. Geteilt mit der bisherigen
Oberfläche bleiben Kurve (`WeightCurve`), Zeitraumwahl, Bereichsmenü einer Notiz und der Routenkorrektur-Editor.

| Funktion (frühere App) | Ort in D | Stand |
|---|---|---|
| Gassi starten | Leiste, Play-Knopf | Papier |
| Laufende Runde: Pause, Beenden, Zeit | Leiste (D3) und Kartenkachel in Heute; Tippen öffnet die Runde (D18) | Papier |
| Beobachtungen während und nach der Runde | Detail der laufenden Runde (D18), Bewertungsblatt nach „Beenden“ (D9) | Papier |
| Beendete Runde: Karte, Zeitkorrektur, Routenkorrektur, Verweilorte, Löschen | Rundenblatt aus dem Verlauf (Stand „Gassi“ und Kachel Gassi öffnen Verlauf Rosie mit Filter Gassi) | Papier; Routenkorrektur bisheriger Vollbild-Editor |
| Gassi nachtragen, Route nachzeichnen (#62) | Erfassen → Gassi nachtragen; Zeichnen im Vollbild-Editor der Routenkorrektur | Papier; Editor bisheriger Vollbild-Editor |
| Route aufzeichnen, Startpunkt Zuhause | Bereich Rosie „…“ → Gassi-Aufzeichnung | Papier |
| Nächste Mahlzeit mit Mengenvorschlag | Heute, Rosie-Karte, Plus-Zeile; mit Richtzeit erst ab dieser, vorher unter „Später“ | Papier |
| Richtzeiten der Mahlzeiten (neu, nur dieses iPhone) | Routine `.routine(.mealTimes)`, Einstieg aus Bereich Rosie | Papier |
| Fütterung für heute/gestern/Datum, Automatengabe vormerken | Erfassen → Fütterung (D17) | Papier |
| Vorgemerkte Automatengabe ansehen, ändern, entfernen | Heute, Zeile „vorgemerkt“ (D12) | Papier |
| Fütterung korrigieren, umordnen, entfernen | Bereich Rosie → Fütterung, Verlauf | Papier |
| Medikamente abhaken und zurücknehmen | Heute, Kreis-Zeile; spätere unter „Später“ | Papier |
| Gabe korrigieren (Uhrzeit, Menge), Einzelgaben | Tippen auf gegebene Gabe; Erfassen → Medikament; Bereich Rosie → Medikamente | Papier |
| Pflege abhaken, Notiz, Nachtrag, Verlauf je Aufgabe | Heute (fällig); Bereich Rosie → Pflege → Aufgabe; Erfassen → Pflege | Papier |
| Rosie wiegen, Gewichtsverlauf, Zielgewicht (nur Anzeige, festgelegt am Mac) | Erfassen → Gewicht (D14); Bereich Rosie → Gewicht | Papier |
| Rosie-Erinnerungen (Uhrzeiten, Futter/Medikamente) | Einstellungen → Erinnerungen | Papier |
| Routinen-Erinnerungen (neu, nur dieses iPhone) | Einstellungen → Erinnerungen; Routine bzw. Gewicht → Erinnerung | Papier |
| Privat: Einnahme erfassen und korrigieren | Heute, Privat-Karte; Erfassen → Routine (D13); Bereich Privat → Routine → Einträge | Papier |
| Privat: Routine (Tracker) anlegen, bearbeiten, ausblenden, löschen | Bereich Privat (D5): Zeile „Routine anlegen“; Routine öffnen → Name und Menge, Ausblenden; ohne Tracker auch Erfassen | Papier |
| Privat: Rhythmus für Einnahme und Wiegen (neu, nur dieses iPhone) | Routine (D11) `.routine(.tracker(id))` bzw. `.routine(.privateWeight)`; Einstieg: Routine öffnen → Rhythmus bzw. Gewicht → Rhythmus | Papier |
| Privat: Gewicht, Zielgewicht, Verlauf | Erfassen → Gewicht; Bereich Privat → Gewicht | Papier |
| Verlauf mit Bereichs- und Artfilter und Kalender | Suche (D6) → Ganzer Verlauf; Bereichsseiten → Verlauf (fester Bereich); Stand bzw. Kachel Gassi → Verlauf Rosie (Gassi). Zusätzlich Pflege, Gewichte, Einnahmen | Papier |
| Notizen: Liste, Bereichsfilter, Tags, Suche, Bearbeiten | Bereich → Notizen (D8), umschaltbar auf alle; Suche (D6) nach Text oder `#Tag` | Papier |
| Schnellnotiz | Erfassen → Notiz oder Link (D7) | Papier |
| Zuletzt gelöscht (Notizen) | Einstellungen → Zuletzt gelöschte Notizen; Notizen (D8) unten | Papier |
| Abgleichsstatus | Heute, Zustandszeile bei Problemen (D12); Einstellungen → Abgleich | Papier |
| Abgleich-Details, Anmeldung, Konflikte | Abgleich (D15, Seite), Konflikt (D16, Blatt) | Papier |
| Doppeleintrag-Hinweis, Futtertag bis 04:00 | in den jeweiligen Zeilen | Papier |
| Live Activity, Gassi-Schalter, Erinnerung antippen | öffnen Heute bzw. die Runde | Papier |
| Suche (Prototyp), Tierarzt, Versicherung, Packliste, Finanzen (Platzhalter) | entfallen bis zur echten Funktion (#5, #8) | – |
