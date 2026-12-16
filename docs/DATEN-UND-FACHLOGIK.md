# Daten und Fachlogik

Fütterung und Medikamente liegen in der Rosie-Datenbank und werden zwischen Mac und iPhone abgeglichen ([SYNC.md](SYNC.md)); die Web-Historie ist seit 26. September 2026 übernommen. Weitere Bereiche haben eigene Datenbanken und Fachdateien.

## Speicher und Sicherung

- Die Mac-App speichert in `~/Library/Application Support/Rosie/rosie.sqlite` (einzelne Datensätze; Tabellen `feeding_plan`, `feeding_meal`, `medication_schedule`, `medication_dose`). Die bisherige Nutzerdatei `~/Library/Application Support/Atlas/feeding-v1.json` wird nicht mehr beschrieben und bleibt als Quelle/Rückweg erhalten; die Regeln unten zu Schema, `.previous` und Backup gelten für sie und für Sicherungsexporte. Bei anderer Signierung/Sandbox kann der Pfad abweichen; eine leere Ansicht rechtfertigt kein Ersetzen vorhandener Daten.
- **Schema 2**, trotz beibehaltenem Dateinamen. Schema 1 bleibt lesbar und wird erst beim erfolgreichen Speichern umgestellt. Ursprüngliche Bytes bleiben vorher dauerhaft als `.schema-1-backup` erhalten.
- `FileFeedingRepository` validiert und ersetzt atomar die gesamte Datei. `.previous` bewahrt den vorigen Schreibstand, ersetzt aber kein unabhängiges Backup.
- Unbekannte Atlas-Felder/-Versionen und beschädigte Dateien werden abgewiesen. Es entsteht kein leerer schreibbarer Ersatzbestand. Die eingebettete Web-Quelle bleibt dagegen vollständig und bytegetreu einschließlich unbekannter Felder erhalten.
- Sicherungsexport enthält Importquelle, Pläne, Tage, Einnahmezeiten und Gaben. Wiederherstellung ist nur in einen leeren oder nicht lesbaren Arbeitsstand möglich.
- Alte App-Versionen dürfen Schema 2 nicht bearbeiten. Wiederherstellung einer alten Sicherung würde spätere Änderungen ausschließen und darf nie automatisch erfolgen.
- `FeedingWorkspace` übernimmt Änderungen erst nach erfolgreichem Speichern in den sichtbaren Zustand. Medikamentengaben sind eigene Ereignisse und liegen in eigenen Tabellen derselben Rosie-Datenbank.

Die [tägliche Mac-Sicherung](ENTWICKLUNG.md#icloud-abgleich) umfasst die fünf aktiven Datenbanken,
das lokale iCloud-Abbild und die vorhandene Kontodatei. Für iPhone gibt es einen eigenen
[Sicherungsweg vor dem Update](ENTWICKLUNG.md#prüfwege-und-sicherungen).

Private Projektdateien außerhalb von Git

| Ort | Bedeutung |
| --- | --- |
| `local-data/backups/iPhone-vor-update-*/` | Geprüfte Datenbankkopien von iPhone mit Prüfsummen |
| `local-data/backups/vor-icloud-umstellung-20261021-112947/` | Sicherung von Mac und iPhone vor dem iCloud-Umstieg |
| `local-data/backups/server-final-20261025T110857Z/` | Letzter Datenbankexport des früheren Servers. Ältere Serversicherungen unter `~/Projekte/Atlas-Backup/` |
| `local-data/imports/rosies-tagebuch-2026-09-22.json` | Unveränderte Importquelle |
| `local-data/backups/2026-09-22_22-12-35-atlas-feierabend.json` | Sicherung des damaligen echten Nutzerstands, kein aktueller Ersatz |
| `local-data/imports/Rosie-Gassi-Backup-2026-09-26-233627.json` | Unveränderte Rosie-Gassi-Quelle (107 Runden), dauerhaft aufbewahren |
| `local-data/imports/gassi-import-*/` | Umwandlung und Vergleichsexporte je Übernahmelauf |
| `local-data/test-exports/atlas-ui-2026-09-22.json` | Alter Prüfexport mit Teständerungen, niemals als Nutzerstand übernehmen |

## Herkunft und Wechsel

Der ältere Import verwendet einen JSON-Export aus einer persönlichen Tagebuch-App. In der öffentlichen Version erwartet der Importer die Beispielkennung `example-project`. Private Exportdateien sind nicht enthalten.

## Übernahme der Web-Historie (26. September)

Einmalig mit dem Übernahmeprogramm `RosieWebImport` (inzwischen entfernt, liegt in Git). Regeln:

- Pläne: je Datum die zuletzt angelegte Planfassung mit Original-ID; ersetzte Fassungen desselben Datums entfallen (galten nie). Jeder Tag erhält so den Plan, den die Web-App damals verwendet hat.
- Energiegehalte: Web-Regel nach Datum. Die Web-App erfasste sie erst ab 05.09. (Strayz ab 08.09., vorher nicht gefüttert); für frühere Tage gilt der erste bekannte Wert derselben Sorte (Carlos: dieselben Produkte). Betrifft 198 Portionen.
- Gramm-Pläne (bis 15.09.) als gleichwertige Kalorienpläne: Tagesziel = Summe aus Plangramm × Energiegehalt, Anteile entsprechend.
- Fütterungen: nur abgeschlossene, mit Original-ID, Zeitpunkt und tatsächlichen Gramm. Mahlzeitnummer wie in der Web-App = Rang unter den regulären Mahlzeiten des Tages; zusätzliche Fütterungen ohne Nummer.
- Gaben: nur mit Zeitstempel (8 ohne entfallen), als Einzelgabe ohne Einnahmezeit; feste ID aus Mahlzeit + Medikament, weil die Web-App keine eigene hat. Einnahmezeiten legt eigene Daten an.

## Fütterung

- Ein Tag wird nicht gespeichert, sondern aus Plan und Fütterungen abgeleitet: maßgeblich ist der jüngste Plan mit `gültig ab ≤ Tag`; offen sind die Mahlzeitnummern 1…n ohne gespeicherte Fütterung. Jede Fütterung erhält beim Speichern eine eigene neue ID. Eine entfernte Fütterung macht die Mahlzeit wieder offen. Zwei Pläne mit demselben Datum: alle Geräte verwenden den mit der größeren ID.
- Vorschläge nutzen Tagesziel, Energieanteile, tatsächliche abgeschlossene Mengen und verbleibende Mahlzeiten. Automatische Vorschläge werden in 5-g-Schritten gerundet; manuelle Eingaben bleiben exakt fixiert. Nur offene, nicht fixierte Mengen werden ausgeglichen.
- iPhone-Fütterungsentwurf (Issue #51): Manuelle Mengen und Fixierungen werden sofort in `local_meta.feeding_draft_v1` der Rosie-Datenbank gespeichert, ohne Upload und ohne als Fütterung zu zählen. Schließen und Neustart behalten sie. Beim Öffnen wird die Uhrzeit neu gesetzt. „Mengen zurücksetzen“ entfernt den Entwurf und stellt die Vorschläge wieder her; erfolgreiches Eintragen speichert die Fütterung und entfernt den Entwurf in derselben Transaktion. Fehlgeschlagenes Eintragen erhält ihn.
- Entwürfe gelten nur für denselben Futtertag, dieselben Futtersorten, dasselbe Tagesziel und denselben Stand abgeschlossener/offener Mahlzeiten (einschließlich zusätzlicher Fütterungen). Nicht mehr passende Entwürfe werden beim Öffnen verworfen. Das Blatt wählt immer den laufenden Futtertag vor. Ein Entwurf für einen früheren Futtertag wird beim Öffnen verworfen (Carlos, 05.10.2026): nach 04:00 startet das Blatt leer mit „Heute“; zwischen 0 und 4 Uhr ist der laufende Futtertag noch gestern, ein Entwurf dafür bleibt (`FeedingDraft.isExpired`). Ein zwischenzeitlich geänderter Stand wird auch beim Eintragen innerhalb der Schreibtransaktion geprüft; keine automatische Fütterung. Keine Entwurfsfunktion auf dem Mac und kein Entwurfsabgleich zwischen Geräten.
- Abgeschlossene Mahlzeiten bewahren Mengen, damalige Energiegehalte und IDs. Eine Planänderung ab heute verändert nur offene Mahlzeiten. Explizite Mengenkorrekturen gleichen andere Mengen nicht automatisch aus.
- Energieversionen gelten nach Datum. Fehlende oder uneindeutige Werte werden nicht geraten. Alte Gramm-Pläne bleiben lesbar, sind aber nicht vollständig nachgerechnet oder bearbeitbar.
- Der Planeditor verteilt Anteile proportional auf 100 % mit Hundertstelprozent-Rundung. Entfernen einer Sorte erhält die übrigen Identitäten. Diese Funktion wurde für Atlas ergänzt.
- Derselbe Mahlzeitabschluss darf nicht zweimal gespeichert werden. Zusätzliche Fütterungen sind nach den geplanten möglich. Am Mac gilt die Erfassungskarte dem laufenden Futtertag. Im Verlauf sind auch Nachträge für frühere Tage möglich. Korrekturen bearbeiten einen bestehenden Eintrag.
- iPhone „Heute“ zeigt nach allen geplanten Mahlzeiten die zusätzliche Fütterung samt „X von Y kcal gefüttert“ nur bei mehr als 10 % offenem Tagesziel (Issue #50). Der zentrale Schwellenwert liegt in `FeedingRemainder.threshold` (`AtlasRosie/Logic/FeedingRemainder.swift`) und gilt auch für die Futtererinnerung (#58); gerechnet wird mit ungerundeten Kalorien. Offene geplante Mahlzeiten und der Zugang im Bereich Rosie bleiben unabhängig davon erreichbar.
- Tageszuordnung `Europe/Berlin`. Uhrzeiteingabe prüft Wertebereiche und Sommerzeitlücken; unverändert eingegebene doppelte Herbst-Uhrzeiten behalten ihren ursprünglichen Zeitpunkt.

### Futterplan am iPhone (#87)

Rosie → „…“ → Futterplan erlaubt Tagesziel, Mahlzeitenzahl, Futtersorten, Energie und Anteile sowie
Gültigkeit ab heute oder einem späteren Datum. Geplante zukünftige Stände sind auswählbar. Der gleiche
Entwurfsbaustein wie am Mac berechnet Anteile und Vorschläge. Ein Plan desselben Datums behält seine ID;
abgeschlossene Fütterungen behalten ihre Portionen und Energiewerte. Ein seit dem Öffnen veränderter
Planbestand wird atomar abgewiesen. Richtzeiten bleiben in ihrer bisherigen, gerätelokalen Einstellung.

### Wasser zum Futter

Zusätzlich zum Futter eine Tagesmenge Wasser in Gramm (Carlos, 28.10.2026): im Futterplan „Wasser pro Tag“
(Mac und iPhone), leer oder 0 = kein Wasser. Ohne Plan-Wasser bleibt alles wie bisher.

- Ohne Kalorien: zählt nicht zu Tagesziel, Anteilen, Kalorienbilanz, Restschwelle (#50) oder Futtererinnerung.
- Vorschlag je Mahlzeit: offener Tagesrest (Plan minus am Futtertag gegebenes Wasser) in 5-g-Schritten auf die
  offenen Mahlzeiten verteilt, frühere bekommen den Rest (wie beim Futter). Eine geänderte Wassermenge gleicht kein
  Futter aus und bleibt im Fütterungsentwurf (#51, Felder `waterTarget`/`water`).
- Gespeichert je Fütterung (`feeding_meal.water_grams`, leer = keines) und im Plan (`feeding_plan.water_grams`),
  Migration `v5-feeding-water`; bisherige Pläne und Fütterungen bleiben ohne Wasser. Erfassen, Nachtragen, Korrektur,
  Umzuordnen und Vormerkung (#37) behandeln Wasser wie eine Menge (0–2.000 g).
- Abgleich: `water_grams` in den Regeln für Plan und Fütterung. Ältere App-Stände kennen die Spalte nicht, zeigen
  kein Wasser und lassen es in iCloud beim Ändern unberührt. Die Migration liest Pläne und Fütterungen danach
  einmal neu aus dem Abgleich und merkt alle vorhandenen als „Wasser unbekannt“ vor (`local_meta.water_unknown_v1`):
  Bis ihre iCloud-Fassung übernommen ist, behält das Hochladen leeren Wassers das Wasser in iCloud
  (`p_water_unknown`), damit eine vor dem Update ausstehende Änderung es nicht löscht. Lokal gesetztes oder
  entferntes Wasser gilt als bekannt. Wie am iPhone prüft auch das Mac-Planformular den beim Öffnen gelesenen
  Planbestand in der Schreibtransaktion; Entwurf und Vergleichsstand stammen beide aus der Datenbank (heute gültiger
  bzw. gewählter künftiger Plan, ein entfallener künftiger wird abgewiesen). Eine Korrektur mit unverändertem Wasserfeld behält das inzwischen
  gespeicherte Wasser; Mac-Korrekturen am selben Futtertag laufen dafür über denselben Speicherweg wie am iPhone.
- Sicherungsexport (JSON) enthält `waterGrams`; ältere App-Stände lehnen solche Sicherungen ab.

### Futtertag und Tageswechsel 04:00 (Issue #61)

- Jede Fütterung speichert ihren Futtertag (`feeding_meal.day`) getrennt vom tatsächlichen Zeitpunkt (`recorded_at`). Zulässig ist der Kalendertag des Zeitpunkts oder dessen Vortag; der Zeitpunkt wird nie zurückdatiert. Der Abgleich prüft keinen Zusammenhang.
- Tageswechsel fest 04:00 Uhr Berlin (Carlos, 03.10.2026; noch nicht einstellbar). Bis dahin schlagen Mac und iPhone den Vortag vor; Kalorienbilanz, Restmenge, offene Mahlzeiten und Vorschläge bleiben beim Vortag und sind gekennzeichnet („Zählt bis 4 Uhr für gestern, …“). Gerechnet über die Uhrzeit, daher unabhängig von Sommer-/Winterzeit.
- Gespeicherte Zuordnungen werden nie neu berechnet; eine spätere andere Grenze deutet historische oder manuell zugeordnete Einträge nicht um.
- iPhone-Erfassung: „Zählt für Heute / Gestern / Datum“. Heute/Gestern behalten „jetzt“ als Zeitpunkt, sofern zulässig; ein früheres Datum ist ein echter Nachtrag mit Uhrzeit nur an jenem Datum (Auswahl entsprechend begrenzt). Vorschlag, offene Mahlzeit und Entwurf gehören zum gewählten Tag; die Schreibprüfung gegen den Stand des Tages verhindert Doppelzählung.
- Umzuordnen in der iPhone-Korrektur: Kalendertag oder Vortag. Am bisherigen Tag wird die Mahlzeit wieder offen; am Zieltag belegt sie die erste offene geplante Mahlzeit (gespeicherte Fütterungen einschließlich neuerer Formate und Vormerkungen zählen), sonst zählt sie als zusätzliche Fütterung.
- Vormerkungen (#37) gelten für den laufenden Futtertag bis zu dessen Ende (03:59 am Folgetag). Beim Umschalten von „Jetzt“ auf „Automatisch um …“ gilt 13:30 Uhr am Futtertag, ab dann wie bisher eine Stunde voraus, höchstens bis zum Futtertagsende. Medikamente bleiben beim Kalendertag. Verlauf ordnet Fütterungen nach Futtertag und zeigt bei abweichendem Kalendertag das tatsächliche Datum (Rosie-Liste und Mac „03.10., 00:30“, iPhone-Verlauf „am 03.10.“).
- Mac: eigene Erfassungskarte für den Futtertag (`FeedingWorkspace.activeDay`), unabhängig vom gewählten Tag; Tagesauswahl und Umordnen im Verlauf. Zwischen 0 und 4 Uhr zeigt auch der Tagesverlauf für heute (Seiten Futter und Verlauf) den laufenden Futtertag, gekennzeichnet wie die Karte, darunter nur falls vorhanden die für den Kalendertag gezählten Fütterungen (`historyFeedingDays`; Carlos, 05.10.2026). Korrigieren und Zurücknehmen wirken auf den angezeigten Futtertag; Medikamente und Gassi bleiben beim Kalendertag. Die Karte wechselt um 04:00 über die Minutenprüfung in `AtlasRoot`; eine Bestätigung auf der noch alten Karte wird abgewiesen und gemeldet, die Karte neu berechnet. Futter-Erinnerungen (#58) verwenden `FeedingDayBoundary` ([ERINNERUNGEN.md](ERINNERUNGEN.md)).

Zuständigkeiten: `AtlasRosie/Logic/FeedingDayBoundary.swift` (Grenze und Zulässigkeit), `RosieEdits.swift` (Erfassen/Umzuordnen), `RosieModel.swift` und `FeedingSheets.swift` (iPhone), `FeedingWorkspace.swift` (Mac).

Referenz: `lib/feeding-energy.ts`, `lib/feeding-types.ts`, `db/schema.ts`, `db/feeding.ts`, `lib/feeding-time.ts` und `app/FeedingApp.tsx` im Web-Projekt. Vergleichsfall aus Version 19: 270 kcal Restbudget bei 350/110 kcal je 100 g und 118/152 kcal Defizit ergeben 35 g trocken / 135 g nass; fixierte 37,5 g trocken ergeben 125 g nass und 268,75 kcal. Diese Ergebnisse stehen in den Swift-Tests. Speicherung behält volle Genauigkeit; Anzeigeformatierung ist davon getrennt.

### Einmalige Automatengabe auf dem iPhone (Issue #37)

Vormerken und der Zeitvorschlag 13:30 Uhr stehen nur auf dem iPhone zur Verfügung. Am Mac bleibt die normale Fütterungserfassung.

Im Fütterungsblatt wählt Carlos „Jetzt“ oder „Automatisch um …“ mit einer Uhrzeit am heutigen Berliner Kalendertag.
Die Mengen lassen sich wie bisher ändern. Keine Wochentagsregeln, keine Verbindung zum Automaten.

- Vormerkungen (`ScheduledFeeding`) liegen ausschließlich in der lokalen Rosie-Datenbank des jeweiligen iPhones,
  Tabelle `scheduled_feeding` (Migration v2). Sie erscheinen in Heute und Rosie unter „Vorgemerkt“ und lassen sich
  vor Fälligkeit ändern oder entfernen. Sie sind noch keine gegebenen Fütterungen: im Verlauf als Vormerkung gekennzeichnet,
  keine verbrauchten Kalorien und keine Änderung von „Letzte Fütterung“ oder Gassi-Ableitungen.
- Für den nächsten Mengenvorschlag werden ihre Mahlzeitnummer und Kalorien bereits reserviert. Planänderungen
  verändern vorgemerkte Mengen und damalige Energiedichten nicht. Ein veraltetes Erfassungsblatt darf eine
  reservierte Mahlzeit nicht erneut erfassen.
- Beim Start und beim Aktivieren verarbeitet das iPhone fällige Vormerkungen. Während der Nutzung läuft die Prüfung alle 30 Sekunden, solange Vormerkungen vorliegen. Sonst genügt der Minutentakt für Medikamente und Tageswechsel.
  Maßgeblich bleiben vorgemerkter Tag und Uhrzeit, auch nach Mitternacht oder mehreren Tagen ohne App-Nutzung.
  Erst diese normale Fütterung wird über den vorhandenen Abgleich übertragen. Keine garantierte Ausführung bei
  geschlossener App; automatisches Nachtragen beim nächsten Öffnen ist von Carlos ausdrücklich akzeptiert.
- Das Anlegen der Fütterung mit derselben ID und das Entfernen der Vormerkung geschehen in einer Transaktion.
  Wiederholungen erzeugen keinen zweiten Eintrag; vorhandene IDs einschließlich Löschvermerken werden nicht
  überschrieben oder wiederbelebt. Schreibfehler lassen die Vormerkung erhalten. Ist dieselbe Mahlzeitnummer
  inzwischen lokal bekannt erfasst, bleibt die Vormerkung zur Prüfung sichtbar. Gleichzeitige Offline-Erfassungen
  auf verschiedenen Geräten können wie bisher erst beim Abgleich als möglicher Doppeleintrag erkannt werden.
- Eine ausgefallene Automatengabe erkennt Atlas nicht. Vorher Vormerkung entfernen, nachher normale Fütterung im
  Verlauf korrigieren/entfernen. Vormerkungen werden nicht abgeglichen und sind nicht Bestandteil
  des bisherigen JSON-Sicherungsexports; eine vollständige Sicherung der iPhone-Rosie-Datenbank enthält sie.

Zuständigkeiten: `AtlasRosie/Logic/ScheduledFeeding.swift` (Snapshot und Regeln),
`AtlasRosie/Storage/ScheduledFeedingStore.swift` (reservieren/nachtragen), `AtlasPhone/Rosie/RosieModel.swift`
(Aktivierung und Vorschläge), `ScheduledFeedingViews.swift` (Anzeige und Bearbeitung).

### Richtzeiten (Entwurf D, Issue #79)

- Je Mahlzeitnummer (1–8) optional eine Uhrzeit, planübergreifend (Planfassungen wechseln häufig). Fehlt sie, ist sie
  unbekannt, nie 00:00; alle bisherigen Pläne haben keine. Uhrzeiten vor 04:00 gehören wie der Futtertag zur Nacht danach.
- Heute (Atlas Beta, Entwurf D): Die nächste offene Mahlzeit steht erst ab ihrer Richtzeit oben, vorher unter „Später“
  mit „ab hh:mm“ (dort weiter eintragbar). Ohne Richtzeit wie bisher (`showsTodayFeeding`). Vorschläge, Vormerkungen,
  Erinnerungen und Mac bleiben unverändert.
- **Vorläufig nur auf dem iPhone**, eingerichtet im Bereich Rosie (Routine „Richtzeiten“), nicht abgeglichen und nicht im
  Sicherungsexport: Der abgeglichene Plan hat kein Feld dafür, `foods` lässt keine Zusatzfelder zu. Lokale
  Tabelle `meal_target_time` (Migration `v3-local-meal-target-times`, Spalten `meal_number`, `format`, `minute`);
  unbekanntes Format gilt als ohne Richtzeit und wird nicht überschrieben. Ältere App-Stände übergehen die Migration.
- Für Einrichten am Mac und Abgleich wäre eine neue abgeglichene Datenart nötig (`meal_number` 1–8, `minute`
  0–1439 oder null, versionsgeprüft wie Pläne, Regel in `AtlasCloud/Rules/`); danach die lokale Tabelle übernehmen.

Zuständigkeiten: `AtlasRosie/Logic/MealTargetTime.swift`, `AtlasRosie/Storage/MealTargetTimeStore.swift`,
`AtlasPhone/Rosie/RosieMealTargetTimes.swift`.

### Fütterungen am Mac nachtragen und umordnen

Im Fütterungsverlauf öffnet „Fütterung nachtragen“ die Auswahl von Futtertag, tatsächlichem Zeitpunkt und
Mengen. Der SQLite-Weg verwendet dieselben atomaren Regeln und Vormerkungen wie das iPhone; ein inzwischen
veränderter Entwurf wird abgewiesen. „Korrigieren“ kann den Futtertag ändern: ID und damalige Futtersorten/
Energiedichten bleiben erhalten, am Zieltag zählt die erste freie Mahlzeit, andernfalls eine zusätzliche.
Zulässig bleiben der Kalendertag des Zeitpunkts oder sein Vortag; zukünftige Einträge werden abgewiesen.

## Medikamente

- Einheiten aus fester Auswahl (`AtlasRosie/Logic/MedicationUnit.swift`): Tablette, Kapsel, Teelöffel, Esslöffel, Messlöffel (Packungslöffel), Tropfen, ml, g, mg, Stück, Beutel; bei Löffeln Füllung ohne Angabe/gestrichen/gehäuft. Gespeichert als Text in der Einzahl (z. B. „gestrichener Messlöffel“), Plural nur in der Anzeige. Die Einheit gehört zum Medikament; Korrekturen ändern nur Uhrzeit und Menge. Ältere Freitexte bleiben lesbar. Am 26. September auf Carlos' Freigabe bereinigt: Magenschonpulver „Löffel“/„Löfflchen“ → „Messlöffel“ (5 Gaben), Phosphatbinder „gestrichene Löffel“ → „gestrichener Messlöffel“ (13 Gaben); Sicherung davor in `local-data/backups/2026-09-26-vor-einheiten-bereinigung/`.
- iPhone: „Enddatum“ bezeichnet den letzten Einnahmetag einschließlich. Gespeichert wird wie bisher der erste Tag ohne Gabe (Berliner Kalender). „Dosierung wechseln“ erzeugt in derselben lokalen Transaktion einen zweiten Abschnitt ab dem Wechseltag. Beide sind danach separat bearbeitbar. Beenden gilt nur für den gewählten Abschnitt. Überlappungen zur gleichen Uhrzeit werden abgewiesen.
- Bei Tabletten bleibt der Anteil in der Menge und die optionale Stärke in der Einheit („Tablette à 10 mg“). Keine automatische Umrechnung. Auf dem Mac sind mg auswählbar und die Abschnitte am jeweiligen Tag lesbar. Das gemeinsame Planen beider Abschnitte, Enddatum und eigene Stärkefelder gibt es nur am iPhone.
- Auf dem iPhone gilt „Mit Mahlzeit“ unter Rosie → Medikamente → Einnahmezeiten lokal je Medikament für alle seine Zeiten (standardmäßig an). Im laufenden Futtertag für heute zeigt jede reguläre Mahlzeit die zeitlich nächsten Gaben. Bei Gleichstand gewinnt die kleinere Mahlzeitnummer. Fehlende Richtzeiten werden zwischen bekannten Zeiten geschätzt, ohne Vorgaben gleichmäßig von 07 bis 19 Uhr. Bei fehlenden Randzeiten wird dieser Zeitraum soweit möglich auf eine Stunde Abstand je Lücke innerhalb des Futtertags erweitert. Zusätzliche Fütterungen, Nachträge für andere Tage und Vormerkungen bieten keine Haken an.
- Nur der Kreis speichert die Gabe sofort zur aktuellen Uhrzeit, auch beim Abbrechen der Fütterung. Erfasste Gaben sind im Fütterungsblatt nur lesbar. Prüfstände halten die Schalter im Arbeitsspeicher. „Heute“ zeigt offene Gaben ab Fälligkeit oder bereits nach der zugeordneten Fütterung. Die Zuordnung verändert weder Erinnerungszeiten noch den Kalendertag der Gabe. Am Mac bleibt die Erfassung separat.
- Medikamente sind unabhängig von Mahlzeiten. Einnahmeplanung, tatsächliche Gabe, Korrektur und Rücknahme bleiben getrennt. Einzelgaben brauchen weder Zeitplan noch Tageszeitkategorie.
- Einnahmezeiten haben eine **Uhrzeit** (Issue #84, Carlos 12.10.2026; `MedicationSchedule.dueMinute`, Minuten nach Mitternacht Berlin, Abgleichsfeld `due_minute`). Ab ihr gilt die Einnahme als anstehend. Die Tageszeit (`slot`) wird daraus abgeleitet (`MedicationSlot.containing`) und weiter gespeichert, weil Abgleichsregeln und Gaben sie verlangen; maßgeblich ist die Uhrzeit. Einrichten, Ändern, Beenden und Löschen am Mac und am iPhone (Rosie → Medikamente → Einnahmezeiten) über dieselben Regeln (`AtlasRosie/Logic/MedicationScheduleRules.swift`).
- Ältere Einnahmezeiten ohne Uhrzeit bleiben lesbar und gelten ab der Grenze ihrer Tageszeit (Issue #10): Morgens ab Tagesbeginn, Mittags ab 10:30, Nachmittags ab 13:30, Abends und „Zur Nacht“ ab 17:30 (`MedicationSlot.dueMinute`). Beim Bearbeiten bekommen sie eine Uhrzeit.
- „Heute“ (iPhone) zeigt offene Einnahmezeiten, die anstehen oder deren zugeordnete Mahlzeit erfasst ist; frühere, noch nicht gegebene bleiben stehen (vergessen ist nicht erledigt), darunter ein Hinweis auf die nächste spätere. Die globale Mac-Übersicht zeigt fällige offene Gaben. Zeitgesteuert aktualisiert sie die Anzeige nur zu den ausstehenden Einnahmezeiten. Die Medikamentenseite zeigt den ganzen Tag nach Uhrzeit (Issue #18): anstehende offene mit „Gegeben“, gegebene mit Uhrzeit, spätere grau mit „ab …“.
- Doppelprüfung: dasselbe Medikament zur selben Uhrzeit (ältere: zur selben Tageszeit) nicht zweimal im selben Zeitraum; zwei Uhrzeiten in derselben Tageszeit sind erlaubt.
- Importierte `given_at` bestimmen bestätigte Gaben; `meal_id` bleibt Herkunft. Ohne Zeitstempel keine Bestätigung und aus Mahlzeitnummern keinen Einnahmeplan erfinden.
- Importierte Namen und eindeutige Plandosierungen dienen als Formularvorgabe, nicht als medizinische Empfehlung. Tageszeiten legt eigene Daten fest.
- Korrektur ersetzt die sichtbare Gabe und bewahrt das zurückgenommene Original. Rücknahmen erscheinen nicht im normalen Verlauf. Bereits bestätigte Tagesgaben verschieben eine Planänderung frühestens auf morgen.
- Planung löschen nur ohne lokale Gabe-Referenzen, auch zurückgenommene Gaben schützen vor Löschen. Sonst „Beenden“ (ab morgen; eine erst künftig beginnende Einnahmezeit entfällt dabei ganz). Importkatalog und Originalquelle werden nie dadurch gelöscht.

Offen bleiben historischer Planeditor, freie rückwirkende Neuanlage fehlender Einträge, direkte Wiederaufnahme beendeter Einnahmezeiten. Erinnerungen an offene Gaben: [ERINNERUNGEN.md](ERINNERUNGEN.md). Für künftige Versicherungsfunktionen Rechnung, Einreichung, Entscheidung und tatsächlichen Zahlungseingang getrennt halten. [Sync-Entscheidungen](SYNC.md) ersetzen diese fachlichen Regeln nicht.
