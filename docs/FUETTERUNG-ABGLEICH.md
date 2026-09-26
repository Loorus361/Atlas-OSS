# Fütterung und Medikamente: Abgleich Mac ↔ iPhone

Stand: 26. September 2026. Schritte 1–3 umgesetzt und mit Testdaten geprüft; Schritt 4 (Umstieg) folgt auf Carlos' Startsignal. Fachregeln: [DATEN-UND-FACHLOGIK.md](DATEN-UND-FACHLOGIK.md), Sync-Grundsätze: [SYNC.md](SYNC.md).

## Ausgangslage

- Die Rechenlogik der Web-App (Version 19, Commit `7a2966b`) ist in der Mac-App übernommen und durch Tests abgesichert. Die lokale Kopie der Web-App steht unverändert auf diesem Commit; die veröffentlichte Sites-Version 19 ist laut aktuellem Versions- und Deploymentnachweis genau diesem Commit zugeordnet (erfolgreiches Deployment, lesend geprüft am 26. September).
- Die Mac-App speichert alles in einer JSON-Datei (`feeding-v1.json`) ohne Abgleich; sie wird noch nicht produktiv genutzt. Echte Einträge macht Carlos weiter in der Web-App.
- Der MCP-Zugang der Web-App (für Hermes Agent) ist derzeit nicht in Nutzung; beim Umstieg entfällt er ersatzlos.

## Ziel und Schritte

1. **Gemeinsamer Kern** (erledigt auf Branch `rosie-kern`): Fachmodelle und Rechenlogik von `Atlas/Domain` nach `AtlasRosie/Logic` verschoben, unverändert; beide Apps kompilieren den Kern. Neu: Tagesberechnung aus Plan und Fütterungen (`FeedingDayDerivation`) und Doppeleintragserkennung (`DuplicateCheck`), noch nicht in der Mac-App verwendet.
2. **Lokale Datenbank und Abgleich:** Einträge als einzelne Datensätze in SQLite (GRDB), Abgleich über den eigenen Server wie bei den Notizen. Mac-Oberfläche bleibt unverändert, liest aber aus der neuen Datenbank. *Auf Branch `rosie-kern` umgesetzt:* lokale Datenbank (`AtlasRosie/Storage`, Mac-Anschluss `SQLiteFeedingRepository`) und Abgleich (`AtlasRosie/Sync/RosieSync`) nach Astras [Serververtrag](../server/notes-pilot/ROSIE-CONTRACT.md); am 26. September mit zwei Mac-Prüfinstanzen gegen den Server geprüft (siehe Prüfung).
3. **iPhone mit echten Daten** (umgesetzt 26. September): „Heute“, „Rosie“ und „Verlauf“ zeigen und erfassen echte Fütterungen und Gaben. Erfassung direkt auf den Datensätzen (`AtlasRosie/Storage/RosieEdits.swift`), Oberfläche `AtlasPhone/Rosie/`; Pläne und Einnahmezeiten nur am Mac.
4. **Umstieg:** Testdatensätze auf dem Server und in den Apps entfernen (vorher sichern), Web-App-Daten frisch exportieren, einmalig übernehmen, Web-App danach nur noch lesen.

Bis Schritt 4 laufen ausschließlich Testdaten über den Server. Die bestehende JSON-Datei bleibt unverändert liegen (spätere Quelle bzw. Rückweg), wird nie überschrieben.

## Datenmodell

Statt eines Gesamtdokuments einzelne Datensätze mit stabiler UUID, auf dem Server je Art eine eigene Tabelle. Ein Tag wird nicht mehr gespeichert, sondern aus Plan und Ereignissen abgeleitet.

| Art | Inhalt | Änderung auf | Konfliktregel |
| --- | --- | --- | --- |
| `feeding_plan` | gültig ab Datum, Tagesziel kcal, Mahlzeiten pro Tag, Futtersorten (Name, Art, kcal/100 g, Anteil) | Mac | Versionsvergleich wie Notizen |
| `feeding_meal` | Tag, Mahlzeitnummer (leer = zusätzlich), Zeitpunkt, Portionen mit Gramm und damaliger Energiedichte | Mac, iPhone | zuletzt gespeichert gewinnt |
| `medication_schedule` | Medikament, Menge, Einheit, Tageszeit, Start, Ende | Mac | Versionsvergleich wie Notizen |
| `medication_dose` | Tag, Einnahmezeit oder Einzelgabe, Menge, Einheit, Zeitpunkt, Rücknahme | Mac, iPhone | zuletzt gespeichert gewinnt |

- **Tag ableiten:** Plan = jüngster Plan mit `gültig ab ≤ Tag`. Offene Mahlzeiten = Mahlzeitnummern 1…n ohne gespeicherte Fütterung. Abgeschlossene Mahlzeiten behalten ihre eigenen Mengen und Energiedichten; eine Planänderung wirkt so automatisch nur auf offene Mahlzeiten.
- **Löschen/Zurücknehmen:** Löschvermerk statt Entfernen. Eine entfernte Fütterung macht die Mahlzeit wieder offen; eine zurückgenommene Gabe bleibt mit `voidedAt` erhalten.
- **Möglicher Doppeleintrag:** Zwei Fütterungen mit derselben Mahlzeitnummer am selben Tag bzw. zwei nicht zurückgenommene Gaben derselben Einnahmezeit am selben Tag (z. B. offline auf zwei Geräten erfasst) werden nicht still zusammengeführt, sondern sichtbar markiert; Carlos entfernt einen davon.
- **Zuletzt gespeichert gewinnt:** maßgeblich ist der Bearbeitungszeitpunkt auf dem Gerät, nicht die Ankunft am Server. Eine verspätet hochgeladene ältere Änderung überschreibt keine neuere.
- **Unbekannte Datenversionen:** Jeder Datensatz trägt eine Formatversion. Eine App, die sie nicht kennt, zeigt den Datensatz nicht an und überschreibt ihn nicht.
- **Konflikt bei Plänen/Einnahmezeiten:** Der Server lehnt eine Änderung auf veralteter Grundlage ab; der Mac zeigt den neueren Stand und die Meldung, dass die Änderung nicht übernommen wurde. Da nur der Mac plant, ist das praktisch nur bei zwei Macs denkbar.

## Server (umgesetzt)

Migration `server/notes-pilot/003-rosie.sql` auf example-host installiert. Endgültige Parameter, Validierung, Konfliktregeln, Rechte, Sequenz und Sicherung stehen im [Serververtrag](../server/notes-pilot/ROSIE-CONTRACT.md), Nachweise in [Prüfergebnisse](../server/notes-pilot/ROSIE-VERIFICATION.md). Eigener Branch `codex/rosie-server-tables`; keine Übernahme nach `main` ohne Carlos.

Eigene Tabelle je Art mit festen Spalten (Carlos' Entscheidung vom 26. September), keine allgemeine Sammeltabelle. Der Server prüft Pflichtfelder und Wertebereiche selbst; Daten bleiben direkt lesbar und später für Siri/ChatGPT einfach abfragbar. Alle Tabellen folgen demselben Muster wie `notes`, damit spätere Bereiche (Gassi, Tierarzt) nur dieses Muster übernehmen.

Gemeinsame Spalten jeder Tabelle: `id uuid`, `format int`, `version int`, `edited_at timestamptz` (Bearbeitungszeitpunkt vom Gerät), `created_at`, `updated_at`, `deleted_at`, `change_seq bigint`, `updated_by text`.

| Tabelle | Eigene Spalten |
| --- | --- |
| `feeding_plans` | `effective_date date`, `target_kcal numeric` (> 0, ≤ 10.000), `meal_count int` (1–8), `foods jsonb` |
| `feeding_meals` | `day date`, `meal_number int?` (leer = zusätzliche Fütterung), `name text`, `recorded_at timestamptz`, `portions jsonb` |
| `medication_schedules` | `medication_id text`, `name text`, `amount text`, `unit text`, `slot text`, `start_date date`, `end_date date?` |
| `medication_doses` | `day date`, `schedule_id uuid?`, `medication_id text?`, `name text`, `amount text`, `unit text`, `slot text?`, `given_at timestamptz`, `voided_at timestamptz?` |

- `foods` und `portions` bleiben als Liste im Datensatz, weil Plan bzw. Fütterung immer als Ganzes gespeichert und abgeglichen werden. Der Server prüft ihren Aufbau: Futtersorte mit ID, Name, Art, kcal/100 g (> 0; bei Planfutter zusätzlich ≤ 1.000) und Anteil bzw. Gramm (0–2.000); Anteile eines Plans ergeben 100 % ±0,01 Prozentpunkte. Je Liste maximal 16.384 Bytes in JSONB-Textdarstellung.
- Je Tabelle ein Schreibaufruf (`push_feeding_plan`, `push_feeding_meal`, `push_medication_schedule`, `push_medication_dose`) mit Antwort `{status: ok|conflict|stale, …}`.
  - Pläne und Einnahmezeiten: Regeln wie `push_note` mit Basisversion.
  - Fütterungen und Gaben: übernehmen, wenn `edited_at` neuer ist als gespeichert; sonst `stale` mit der gespeicherten Fassung. Neuanlage ohne Basisversion.
  - Identischer Inhalt: `ok` ohne neue Version/Sequenznummer. Ungültige Werte: HTTP 400.
- Lesen wie bei Notizen über `change_seq`-Cursor je Tabelle, Realtime als Wecksignal, dieselbe globale Schreibsperre, dieselben Rechte (nur freigeschalteter Nutzer, kein direktes Schreiben in die Tabellen, keine ChatGPT-Rolle).
- Tägliches Backup umfasst die neuen Tabellen; Wiederherstellung mit Testdaten prüfen.

## Apps

- `AtlasRosie/Logic`: Modelle, `FeedingMath`, Tagesableitung, Doppeleintragserkennung. `Storage`: GRDB-Datenbank mit Migrationen. `Sync`: Hochladen/Lesen der vier Tabellen.
- Anmeldung, Verbindung, Realtime und Statuspunkt teilen sich Notizen und Rosie: `RosieSync` hängt sich als `SyncParticipant` in den Notizabgleich (eine Serververbindung, damit sich zwei Anmeldungen beim Erneuern nicht gegenseitig abmelden). Ausstehende Rosie-Einträge zählen im Statuspunkt mit. Das Notizverhalten bleibt unverändert.
- Futterlisten liegen lokal bereits in Serverform (`PlanFood`, `MealPortion`); der Planteil einer Futtersorte gehört nicht zur Fütterung und wird dort nicht gespeichert.
- Hochladen: Serverantwort `ok`, `stale` oder `conflict` übernimmt die Serverfassung, sofern lokal seit dem Senden nichts geändert wurde. Ein nie hochgeladener, lokal gelöschter Plan bzw. eine Einnahmezeit wird nur lokal erledigt. Lesen: je Tabelle eigener Cursor; lokal ausstehende Einträge werden nicht überschrieben.
- Zwei Pläne mit demselben Datum (gleichzeitig auf zwei Geräten angelegt): Alle Geräte verwenden denselben (größere ID).
- Hinweis am Mac, wenn eine Plan- oder Einnahmezeitänderung wegen Konflikt nicht übernommen wurde (`RosieSync.onRejectedChange`); Markierung „möglicher Doppeleintrag“ auf Mac und iPhone (`DuplicateCheck`).
- Mac: `FeedingWorkspace`/`MedicationWorkspace` lesen und schreiben über `SQLiteFeedingRepository`; abgenommene Oberfläche unverändert. Der Anschluss schreibt nur, was sich gegenüber dem zuletzt geladenen Stand geändert hat, damit ein veralteter Stand im Arbeitsspeicher keine abgeglichenen Einträge überschreibt. Sicherungsexport und Wiederherstellung behalten das bisherige JSON-Format.
- Neue Datenbank: `Application Support/Rosie/rosie.sqlite` (Prüfkopie: `<ATLAS_TEST_STORE>.rosie.sqlite`). Sie startet leer; die bisherige Datei `Application Support/Atlas/feeding-v1.json` bleibt unangetastet und lässt sich bei Bedarf über „Sicherung wiederherstellen“ einspielen (nur in eine leere Datenbank). Mit Abgleich würden diese Daten dann auf den Server gehen; bis zum Umstieg nicht vorgesehen.
- Jede Fütterung erhält beim Speichern eine eigene neue ID (nicht mehr die der geplanten Mahlzeit), damit zwei Geräte dieselbe Mahlzeit unterscheidbar erfassen.
- Historie aus der Web-App wird erst in Schritt 4 übernommen (als Datensätze mit den Original-IDs); bis dahin zeigen neue Datenbanken nur Atlas-Einträge.

## Prüfung

- Unit-Tests nur für folgenreiche Logik: Tagesableitung gegen die bestehenden Rechenbeispiele, zuletzt-gespeichert-gewinnt, Doppeleintragserkennung, Formatversion, später Übernahme der Web-Historie (Anzahlen, IDs, Energiedichten).
- Ende-zu-Ende mit Testkonto bzw. Testdaten: Mac, Simulator und Carlos' iPhone; Fütterung und Gabe erfassen, korrigieren, entfernen; Flugmodus auf beiden Geräten mit anschließendem Doppeleintrag; Planänderung am Mac erscheint auf dem iPhone.

**iPhone geprüft am 26. September** (Branch `iphone-rosie`, Simulator gegen den echten Server, Carlos' Konto, nur Testdaten): Mac-Testdaten erscheinen, zusätzliche Fütterung eintragen und hochladen, einen von zwei Doppeleinträgen entfernen (Mahlzeit bleibt erledigt), Einnahmezeit abhaken und zurücknehmen; Übernahme in einer Mac-Prüfinstanz per Datenbank bestätigt. Codex-Review (3 Befunde) eingearbeitet: keine zweite Erfassung einer lokal schon erfassten Mahlzeit, Tageswechsel auch bei geöffneter App (keine Rücknahme gestriger Gaben), Konflikthinweis auch bei verworfener Löschung. 32 Logiktests. Die Prüfsummenkontrolle der Mac-Daten erfasste versehentlich die veraltete Container-Kopie statt `~/Library/Application Support/`; die Mac-Prüfinstanz schrieb nachweislich nur in ihren eigenen Speicher (`ATLAS_TEST_STORE`).

**Geprüft am 26. September** (Branch `rosie-kern`, zwei Mac-Instanzen mit getrennten Prüfspeichern, Carlos' Konto, nur Testdaten „TEST Abgleichfutter“): Erstabgleich lädt Astras Prüf-Löschvermerke; Plan und Fütterung von A erscheinen in B, Fütterung von B erscheint in A; beide offline (`ATLAS_NOTES_OFFLINE=1`) dieselbe Mahlzeit 3 mit unterschiedlicher Menge erfasst, danach online: beide Einträge erhalten, nichts überschrieben. Echte Mac-Daten per Prüfsumme unverändert. 23 Logiktests. Nicht geprüft: iPhone (noch nicht angeschlossen), Plan-/Einnahmezeitkonflikt, Realtime-Anstoß ohne Neustart.

**Review Astra (26. September) eingearbeitet:** Gabe zu anderswo gelöschter Einnahmezeit blockiert nichts mehr; gelöschter Plan bzw. Einnahmezeit ohne bestätigte Version wird vor lokalem Erledigen beim Server nachgefragt; Oberfläche lädt auch nach Teilfehlern neu; Entfernen eines Doppeleintrags öffnet die Mahlzeit nicht erneut; abgewiesene Zeilen blockieren die übrigen nicht, Bearbeiten erzeugt keine Einnahmezeit mit Ende = Beginn mehr; Sicherung enthält alle Pläne und liest, ohne den Vergleichsstand der Mac-App zu verändern (Nachprüfung); die Löschung eines Plans bzw. einer Einnahmezeit ohne bestätigte Version geht direkt an den Server, damit ein gesperrtes Konto nicht mit einem fehlenden Eintrag verwechselt wird. Grenze: Fütterungen an Tagen ohne lesbaren Plan und Datensätze unbekannter Formatversion enthält die JSON-Sicherung nicht (bleiben in Datenbank und auf dem Server). 28 Logiktests; Abgleich danach erneut gegen den Server geprüft (Einzelgabe hochgeladen).
