# Gesundheit: Arztrechnungen, Beihilfe und Barmenia

Issue #82. Eigener Bereich „Gesundheit“ neben Rosie und Privat. Erfasst wird am iPhone oder am Mac, Abgleich
zwischen den Geräten.

## Entscheidungen (Carlos, 13.10.2026)

- In Atlas, eigener Bereich, keine eigene App; Arztrechnungen dürfen in der eigenen iCloud liegen.
- Mac und iPhone erfassen Rechnungen, Einreichungen und Bescheide. Nur am iPhone: Kamera und Beitragsrückerstattung
  eintragen, Rechnung löschen. Nur am Mac: GOÄ-Ziffern nachschlagen.
- Im Formular (beide Geräte) bringt die GOÄ-Ziffer Leistung, üblichen Faktor und daraus berechneten Betrag mit; „Zahlbar
  bis“ schlägt einen Monat nach dem Rechnungsdatum vor. Vorschläge bleiben änderbar, eigene Eingaben werden nicht
  überschrieben, Laden und Einlesen eines Belegs lösen nichts aus. Faktor: Mac mit Pfeilen, iPhone mit Rad, bis 10,0, von
  Hand mehr.
- Scannen mit Vorbefüllung; Belege werden nicht abgelegt.
- Beitragsrückerstattung einfach: möglicher Betrag je Jahr von Hand, Vergleich mit den zurückgehaltenen Anteilen.
- Kein Selbstbehalt. Aufteilung fest 50/50 (kein Eingabefeld), je Rechnung gespeichert.
- Markierung „schadet der Rückerstattung nicht“ (Vorsorge, Schutzimpfung, Zahnprophylaxe, Entbindungspauschale).
- Abweichung vom Plan: Löschen mit Bestätigung statt Papierkorb; nur möglich, solange die Rechnung in keiner
  Einreichung und keinem Bescheid steht.

## Fachmodell

- **Rechnung** mit Positionen (GOÄ-Ziffer und Faktor optional, Betrag in Euro, negativ nur für Minderungen),
  Rechnungs-, Behandlungs-, Zahlungs- und Bezahltdatum, Zurückhalten bei Barmenia, „schadet nicht“, Notiz. Der
  Rechnungsbetrag ist die Summe der Positionen; die Erfassung prüft ihn gegen den Betrag laut Beleg.
- **Einreichung**: Kostenträger (Beihilfe, Barmenia, Ergänzung), Tag, mehrere Rechnungen. „Beide“ legt zwei an.
- **Bescheid**: Kostenträger, Tag, Zeichen, Ergebnis **je Position** (erstatteter Betrag, Grund), bei der Beihilfe
  „Rest an die Ergänzung“ (aus bei Rückfrage, wenn stattdessen erneut eingereicht wird).
- **Stände werden abgeleitet, nie gespeichert** (`HealthLedger`): je Position und Kostenträger nicht eingereicht,
  zurückgehalten, eingereicht, beschieden (erstattet, gekürzt, abgelehnt). Der letzte Bescheid gilt, außer die Rechnung
  wurde danach (späterer Tag) erneut eingereicht. Ergänzung: weitergegebener Fehlbetrag der Beihilfe („nachreichen“).
- Erwartet: Beihilfe = Betrag × Satz, auf Cent gerundet; Barmenia = Rest. Eigenanteil = Betrag − erstattet − alles,
  was noch zurückkommen kann.

## Regeln und Quellen

| Regel | Wert | Quelle |
|---|---|---|
| Beihilfe-Antragsfrist | 3 Jahre ab Rechnungsdatum | § 54 LBhVO Berlin (seit 01.03.2026) |
| Barmenia-Frist | **Annahme:** Verjährung, 3 Jahre ab Ende des Rechnungsjahres | Tarifbedingungen (MB/KK 09, TB/KK 13) lagen nicht vor |
| Ergänzung Plus | zahlt Restkosten nach Beihilfe voll, auch ohne Beihilfe-Leistung; Beleg: Beihilfebescheid; **nur bei fristgerechter Beihilfe-Einreichung** | GfS Ergänzung Plus S. 2, 3, 13 |
| GOÄ-Faktor | Beihilfe meist nur bis 3,5-fach (Hinweis an der Position) | GfS Highlights S. 3 |
| Beitragsrückerstattung | keine Leistung im Kalenderjahr; Vorsorge/Impfung/Prophylaxe unschädlich, wenn auf der Rechnung erkennbar; Auszahlung im Folgejahr | GfS Highlights S. 4 |
| Annahme | Leistungen der Ergänzung (eigener Tarif GEP) zählen nicht gegen die Rückerstattung | nicht belegt |

Aufgaben (Heute, Bereich): Bezahlen ab 7 Tage vor Zahlungsfrist, Ergänzung nachreichen, Fristwarnung 90 Tage vor
Ablauf (Beihilfe bzw. Barmenia, auch für Zurückgehaltenes), Bescheid seit 6 Wochen offen, Beitragsrückerstattung
eines Vorjahres mit zurückgehaltenen Rechnungen prüfen. Die Werte stehen fest in `HealthRules` (keine Einstellungen).

## Scannen

Atlas bietet zwei Wege für Rechnungen und neue Bescheide von Beihilfe oder Barmenia. Von Hand
erfassen geht jederzeit. Das Scannen verwendet ausschließlich [Apple Private Cloud Compute](https://developer.apple.com/documentation/foundationmodels/adding-server-side-intelligence-with-private-cloud-compute).
Die Freigabe „Private Cloud Compute nutzen“ steht am iPhone unter Einstellungen → Gesundheit · Belege,
am Mac unter Einstellungen → Belege. Sie ist pro Gerät und App zunächst aus.

- Am iPhone Kamera (VisionKit) oder PDF/Bild aus Dateien, am Mac PDF/Bild. Atlas übergibt die Seiten
  in Reihenfolge als Bilder direkt an PCC. Alle Bilder zusammen beanspruchen höchstens etwa 64 MiB
  (bis 2048 Pixel Kantenlänge, höchstens 16 Seiten). Bei längeren Belegen oder einem Lesefehler
  wird kein Teilbeleg gesendet. Atlas speichert die Belege nicht.
- Bei ausgeschaltetem oder nicht verfügbarem PCC, erreichtem Tageslimit, Abbruch oder unbrauchbarer
  Antwort bleibt das Formular für die Handeingabe erhalten. Es gibt keine lokale Erkennung.
- **Rechnung** schlägt Praxis, Rechnungs- und Behandlungstag, Nummer und Zahlungsziel vor. Bekannte Praxen
  behalten ihre Schreibweise. Bei „im Auftrag von“ oder „im Namen von“ hat die dort genannte Praxis
  oder behandelnde Person Vorrang vor dem Briefkopf. Erkennt Atlas nur eine Abrechnungsstelle wie
  die PVS, bleibt das Praxisfeld unverändert und ein Hinweis bittet um Prüfung.
  Der abgedruckte Rechnungsendbetrag dient zum Vergleich mit der Positionssumme.
  PCC füllt einen vorläufigen Entwurf über fünf Werkzeuge für Praxis, Rechnungsdaten, GOÄ-Einzelleistung,
  Sonderposten und Abschlusskontrolle. Pro Leistungszeile übermittelt ein Aufruf die zusammengehörigen
  Angaben mit Behandlungstag und einer über alle Seiten fortlaufenden Zeilennummer. Die gleiche Ziffer
  darf mehrfach vorkommen. Identische Wiederholungen derselben Zeile zählen einmal. Bei Widersprüchen
  oder Lücken gegenüber der gemeldeten Zeilenzahl bleibt das Formular unverändert.
  Das iPhone zeigt die Zeilen schon während des Einlesens. Ein Abbruch verwirft den Entwurf.
  Bei berechenbaren GOÄ-Einzelleistungen hat das Werkzeug kein Betragsfeld. Atlas verwendet für
  Titel und Betrag nur Ziffer und Faktor. Der Katalog liefert die Leistung und berechnet die Gebühr
  aus der Punktzahl mit dem Faktor genau einmal.
  Wie bei der Handeingabe folgt der Vorschlag einer Korrektur von Ziffer oder Faktor, solange der Betrag
  nicht von Hand geändert wurde. GOZ-Positionen, Auslagen, Minderungen, Mehrfachleistungen und Posten
  ohne berechenbare Einzelgebühr behalten den abgelesenen Zeilenbetrag. Eine unlesbare Zeile bleibt
  zum Ergänzen im Formular. Der Hinweis nennt unvollständige Positionen. Fehlt die Rechnungssumme,
  muss zum Sichern ein positiver Vergleichsbetrag eingetragen sein.
  Nur am iPhone weist Atlas auf Abweichungen von der GOÄ-Einzelgebühr hin, etwa bei Mehrfachleistungen.
- **Bescheid** → zugehörige Rechnungen auswählen, unpassende abwählen → „Bescheid mit PCC einlesen“.
  Zum Vergleich erhält PCC Praxis, Rechnungsnummer, Datum und Positionen der ausgewählten Rechnungen.
  Interne Kennungen und Notizen bleiben auf dem Gerät. Wenn der gemeldete Absender nicht zur Auswahl
  passt oder unklar ist, übernimmt Atlas nichts. Die Zuordnung liefert Datum, Zeichen, Erstattung und
  Kürzungsgrund je Position sowie ggf. „Rest an die Ergänzung“. Fehlende Positionen bleiben ausgeschlossen.
  Mit Plus und Minus lassen sich Positionen aufnehmen oder herausnehmen. „Alles wie erwartet“ übernimmt
  für die betreffende Rechnung alle erwarteten Beträge.

Die Vorschläge einschließlich der Beträge und der Zuordnung prüfen und ggf. korrigieren. Erst „Sichern“
schreibt die Formulardaten. Ein neuer Scan kann vorherige Eingaben ersetzen.

## GOÄ-Ziffern (Mac)

Seite „GOÄ-Ziffern“: Suche nach Ziffer oder Stichwort, je Ziffer Leistungstext, Abschnitt, Punkte, Beträge und die
amtlichen Abrechnungsbestimmungen zu dieser Ziffer. Allgemeine Bestimmungen eines Abschnitts und Analogziffern fehlen.

- Quelle ist nur das amtliche Gebührenverzeichnis (`gesetze-im-internet.de/go__1982/xml.zip`). Texte kommerzieller
  Seiten werden nicht übernommen.
- `AtlasHealth/Resources/goae-katalog.json` wird von `script/goae_katalog.py <entpackte XML>` erzeugt und mitgeliefert, die
  Suche braucht kein Netz. Das Skript bricht ab, wenn sich der amtliche Wortlaut der Rahmenregeln ändert.
- Beträge: Punktzahl × 5,82873 Cent × Faktor. Rahmen nach § 5 GOÄ: üblich bis 2,3 (höchstens 3,5); Abschnitte A, E, O
  bis 1,8 (2,5); Abschnitt M und Nummer 437 bis 1,15 (1,3); Zuschläge laut Bestimmungen nur einfach.

## Speicher und Abgleich

- Kern `AtlasHealth/` (`Logic/`, `Storage/`, `State/HealthModel`, `Sync/`, `Display/HealthText`), Präfix `Health`.
- Datenbank `Application Support/Gesundheit/gesundheit.sqlite`; Prüfpfad `ATLAS_HEALTH_STORE`, mit `ATLAS_TEST_STORE`
  daneben als `<Pfad>.gesundheit.sqlite`.
- Positionen, Rechnungskennungen einer Einreichung und Ergebnisse eines Bescheids als JSON-Liste (Beträge als Text,
  nie `Double`); unbekannte Felder werden abgewiesen statt verworfen.
- Alle vier Tabellen versionsgeprüft (bei Konflikt gilt die gespeicherte Fassung, Hinweis „Gesundheit“). Der Abgleich erzwingt
  keine Verweise zwischen den Tabellen; die App verhindert Löschen von Rechnungen mit Einreichung oder Bescheid und
  das Entfernen beschiedener Positionen.
- Regeln in `AtlasCloud/Rules/`.

## Noch nicht umgesetzt

Tierarztrechnungen für Rosie (#36), Steuer-Jahresauswertung, Belege ablegen, MCP-Zugriff.

## Prüfen

```sh
ATLAS_NOTES_OFFLINE=1 ATLAS_TEST_STORE="$(mktemp -d /private/tmp/Atlas-Health.XXXXXX)/test.sqlite" \
CLANG_MODULE_CACHE_PATH=/private/tmp/atlas-health-module-cache \
swift test --disable-sandbox --scratch-path /private/tmp/atlas-health-tests --filter "AtlasHealthLogicTests|HealthCloudTests"
```
