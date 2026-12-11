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

Am iPhone Kamera (VisionKit) oder PDF/Bild aus Dateien, am Mac PDF/Bild; Texterkennung auf dem Gerät (Vision, Deutsch). Alle PDF- und Kameraseiten werden einzeln und in Reihenfolge verarbeitet. Nach jeder Seite
bleibt für die weitere Auswertung nur der Text. PDF-Seiten und importierte Fotos werden auf höchstens 4096 Pixel an der längsten
Kante begrenzt. Bei Fotos aus Dateien berücksichtigt Atlas die gespeicherte Ausrichtung.
Auf dem iPhone beginnt die Auswertung nach dem Schließen der Kamera. Lesefehler erscheinen direkt am Scan-Knopf. Seiten ohne erkannten Text nennt Atlas im Hinweis und liest die übrigen Seiten weiter.
Bei einem technischen Lesefehler nennt die Meldung die betroffene Seite. Bei einem solchen Fehler,
einem vollständig textlosen Beleg oder einem Abbruch bleibt das Formular unverändert. Textstücke gleicher Höhe ergeben eine Zeile; `HealthInvoiceParser` schlägt Praxis,
Datum, Nummer, Zahlungsziel („innerhalb von n Tagen“), Positionen und Rechnungsbetrag vor. Bekannte Praxen werden in
ihrer bisherigen Schreibweise übernommen. Nichts wird gespeichert, bevor Carlos sichert.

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

Tierarztrechnungen für Rosie (#36), Steuer-Jahresauswertung, Belege ablegen, Bescheide scannen, MCP-Zugriff.

## Prüfen

```sh
CLANG_MODULE_CACHE_PATH=/private/tmp/atlas-health-module-cache \
swift test --disable-sandbox --scratch-path /private/tmp/atlas-health-tests --filter "AtlasHealthLogicTests|HealthCloudTests"
```
