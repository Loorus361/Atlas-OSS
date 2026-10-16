# Pflege und Gewicht

Stand 27. September 2026 (Issues #3 und #7), auf Mac und iPhone umgesetzt; Servertabellen eingespielt. Wiederkehrende Pflegeaufgaben für Rosie sowie Gewicht
und Zielgewicht. Beides liegt in Atlas, weil es Teil von Rosies Verlauf ist (Things bleibt Ort für allgemeine
Aufgaben). Tagesform ist vorerst nicht Teil des Umfangs (#7); Motivation/Lahmheit bleiben beim Gassi.

## Umfang

- **Pflegeaufgaben:** anlegen, bearbeiten, pausieren (nicht löschen, sobald Erledigungen existieren). Regel
  entweder Intervall „täglich/wöchentlich/monatlich“ bzw. „alle N Tage/Wochen/Monate“ (N ≥ 1) oder feste
  Wochentage (z. B. Mo, Mi, Fr); jeweils mit Starttag „ab“ (Carlos, 27.09.). Erledigen mit Datum/Uhrzeit
  (auch nachtragen) und optionaler Notiz; Erledigung zurücknehmen. Nächste Fälligkeit aus der letzten Erledigung. Beispiele: Krallen schneiden, Zähne putzen.
- **Gewicht:** Einträge mit Zeitpunkt, kg und optionaler Notiz; korrigieren und entfernen. Zielgewicht mit
  „gültig ab“; eine Änderung legt eine neue Fassung an und deutet ältere Einträge nicht um. Verlauf als Diagramm
  mit Ziellinie, Abstand zum Ziel.
- **Wiegen auf dem Arm (iPhone, #24):** Umschaltung „Rosie allein“ / „Auf dem Arm“ im Wiegen-Blatt. Auf dem Arm
  werden „Ich allein“ und „Ich mit Rosie“ eingetragen; nur die Differenz wird als gewöhnlicher Gewichtseintrag
  gespeichert (muss positiv sein und die Gewichtsregeln erfüllen), Carlos' eigenes Gewicht nicht. Korrigieren nur
  direkt. Die zuletzt gewählte Art merkt sich das Gerät. Der Mac bleibt bei direkter Eingabe.
- **Verbindung:** Eine Pflegeaufgabe kann „Wiegen“ sein (`records_weight`). Ihr Abhaken öffnet die
  Gewichtseingabe; jeder gespeicherte Gewichtseintrag erledigt alle aktiven Wiegen-Aufgaben am selben Tag mit
  (Erledigung verweist auf den Eintrag), sofern der Gewichtstag nicht vor dem Starttag der Aufgabe liegt. Entfernen des Eintrags nimmt diese Erledigungen zurück. Keine doppelte
  Eingabe.
- Einrichten (Aufgaben, Intervalle, Zielgewicht) am Mac; iPhone zum Abhaken, Wiegen und Nachsehen.
- Nicht umgesetzt: Erinnerungen/Mitteilungen (Carlos, 27.09.: vorerst nicht), Tagesform.

## Wiegen am Mac

Neue Gewichtseinträge bieten wie am iPhone „Rosie allein“ und „Auf dem Arm“. Bei der zweiten Art wird nur
die mit `WeighingDifference` validierte Differenz gespeichert; Korrekturen bearbeiten das gespeicherte
Rosie-Gewicht direkt. Die gewählte Art bleibt auf dem jeweiligen Gerät.

## Fachregeln

Die Regel ist der gemeinsame Rhythmus (`AtlasRhythm/`, auch für Einnahmen und Wiegen in Privat); `CareSchedule` ist
derselbe Typ. Speicherung, Abgleich und Fälligkeit der Pflegeaufgaben sind dadurch unverändert.

- Tage in `Europe/Berlin` wie die übrige App; Tage als `JJJJ-MM-TT`.
- Fälligkeit (Intervall): ohne Erledigung der Starttag; sonst Tag der letzten nicht zurückgenommenen Erledigung
  + Intervall, frühestens der Starttag.
  Monate kalendarisch mit Kürzung aufs Monatsende (31.01. + 1 Monat = 28./29.02.), Wochen = 7 Tage.
  Frühes Erledigen zählt ab dem tatsächlichen Tag.
- Fälligkeit (Wochentage): erster gewählter Wochentag nach dem Tag der letzten Erledigung, frühestens der
  Starttag; ohne Erledigung der erste gewählte Wochentag ab dem Starttag. Verpasste Tage stapeln sich nicht: eine
  Erledigung deckt alle zurückliegenden Termine ab. Bald-Fenster bei Wochentagen 0.
- Eine Regeländerung wirkt ab der letzten Erledigung; die Historie bleibt unverändert.
- Fortsetzen einer pausierten Aufgabe setzt die Fälligkeit nicht neu. Sie ergibt sich weiterhin aus Starttag,
  Regel und letzter Erledigung; ein bestehender Rückstand wird wieder als überfällig angezeigt.
- Erledigungen durch Gewichtseinträge zählen für die Fälligkeit genauso wie manuelle Erledigungen, auch bei
  Wochentagsregeln. Wird ein Gewicht vor den Starttag einer verknüpften Aufgabe verschoben, wird deren
  Erledigung zurückgenommen statt mitverschoben. Andere Verknüpfungen werden normal verschoben. Späteres
  Zurückverschieben des Gewichts stellt zurückgenommene Erledigungen nicht automatisch wieder her.
- Zustand je aktiver Aufgabe gegenüber heute: überfällig (Fälligkeit vor heute, mit Anzahl Tagen), heute fällig,
  bald fällig (Intervall: innerhalb von min(7, ⌊Intervalltage / 4⌋) Tagen; Monat ≈ 30 Tage), später.
  Tägliche Aufgaben sind also nie „bald“. Pausierte Aufgaben haben keinen Zustand.
- Mehrere Erledigungen am selben Tag sind erlaubt (Nachträge), zählen für die Fälligkeit aber als ein Tag.
- Gewicht: 0 < kg ≤ 100, gespeichert mit bis zu zwei Nachkommastellen, nie gerundet angezeigt über die
  gespeicherte Genauigkeit hinaus. Fehlendes Ziel ist „kein Ziel“, nicht 0. Abstand zum Ziel eines Eintrags nutzt
  das an dessen Tag gültige Ziel.

## Einrichten am iPhone (#87)

Rosie → Pflege bietet Anlegen, Bearbeiten und Pausieren, einschließlich Intervallen, Wochentagen, Starttag und
Wiegen-Aufgaben. Pausierte Aufgaben bleiben auffindbar. Vor dem Speichern prüft der Speicher atomar den
beim Öffnen gelesenen Stand. IDs und Erledigungen bleiben erhalten. Rosie → Gewicht bietet Zielgewicht ab
einem Gültigkeitstag. Die vorhandenen Pflege-/Gewichtstabellen und der bestehende Abgleich werden verwendet.

## Speicher und Abgleich

- Eigener Kern `AtlasCare/` (Logic, Storage, State, Sync) für Mac und iPhone, eigene Datenbank
  `Application Support/Pflege/pflege.sqlite` (GRDB, versionierte Migrationen), Prüfpfad `ATLAS_CARE_STORE`, mit
  `ATLAS_TEST_STORE` daneben als `<Pfad>.pflege.sqlite`.
- Vier Tabellen: `care_task`, `care_completion`, `weight_entry`, `weight_target`; gleiche Abgleichsspalten wie
  Rosie (stabile UUID, Format, Serverversion, Bearbeitungszeit, Löschvermerk, „noch hochzuladen“), eigener Cursor
  je Tabelle.
- Konfliktregeln: Aufgaben und Zielgewichte versionsgeprüft (wie Pläne: bei Konflikt gilt die Serverfassung, die
  App meldet es); Erledigungen und Gewichtseinträge Last-Write-Wins (wie Gaben).
- Server: Migration `server/notes-pilot/006-pflege.sql`, Vertrag
  [CARE-CONTRACT.md](../server/notes-pilot/CARE-CONTRACT.md). Am 27.09. nach Sicherung eingespielt ([VPS-STAND.md](VPS-STAND.md#pflege-und-gewicht)).
