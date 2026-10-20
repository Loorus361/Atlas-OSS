# Atlas

Persönliche native App für Mac und iPhone für unabhängige Lebens- und Arbeitsbereiche. Rosie ist der erste Bereich, Privat der zweite. Stand: 6. Oktober 2026, seit 26. September produktiv mit echten Daten.

**Leitsatz:** Atlas bündelt Informationen, die sonst an vielen Orten verstreut liegen. Spezial-Apps, die zu aufwendig nachzubauen wären, werden angebunden statt nachgebaut; das Beste einzelner Apps darf übernommen werden. Gestaltungsvorbild für Notizen und ruhige Schreibflächen ist Bear.

## Aktueller Stand

- **iCloud-Umstieg (#102):** Alle sechs Bereiche sind für CloudKit vorbereitet; lokale GRDB-Datenbanken bleiben. Atlas Beta auf Mac und iPhone nutzt die Entwicklungsumgebung. Die regulären Apps bleiben bis zur gesonderten Datenübernahme beim Server ([Abgleich](docs/SYNC.md#icloud-abgleich-issue-102)).

- **Fütterung:** Vorschläge mit manuellen Fixierungen, Bestätigung, Tagesverlauf, Mengen-/Zeitkorrektur und ab heute bearbeitbare Kalorienpläne. Futtertag mit Tageswechsel 04:00: nach Mitternacht zählt eine Fütterung noch für den Vortag; am iPhone für heute, gestern oder ein früheres Datum erfassen und umzuordnen ([Fachregeln](docs/DATEN-UND-FACHLOGIK.md#futtertag-und-tageswechsel-0400-issue-61)). Auf dem iPhone einmalige Automatengaben für eine Uhrzeit heute vormerken; fällige Gaben werden beim nächsten Öffnen automatisch nachgetragen ([Fachregeln](docs/DATEN-UND-FACHLOGIK.md#einmalige-automatengabe-auf-dem-iphone-issue-37)).
- **Medikamente:** unabhängige Einnahmezeiten, Einzelgaben, Korrektur und Rücknahme. Historische Rücknahmevermerke bleiben gespeichert, erscheinen aber nicht im normalen Verlauf.
- **Erinnerungen (iPhone):** tägliche Rosie-Erinnerungen zu mehreren frei wählbaren Uhrzeiten, je mit Auswahl Futter/Medikamente, nur wenn dort etwas offen ist; lokale Mitteilungen, vorab geplant und bei jeder Änderung ersetzt. Gemeinsamer Kern für weitere Bereiche ([ERINNERUNGEN.md](docs/ERINNERUNGEN.md)).
- **Daten:** Fütterung und Medikamente liegen in einer eigenen Datenbank (`Application Support/Rosie/rosie.sqlite`) und werden über den eigenen Server abgeglichen. Seit dem Umstieg am 26. September ist Atlas der Ort für echte Einträge; die Web-App-Historie (14.08.–26.09.) ist übernommen, die Web-App dient nur noch zum Nachlesen. Die frühere Datei `feeding-v1.json` bleibt unangetastet. Sicherungsexport und geschützte Wiederherstellung bleiben.
- **Gestaltung:** abgenommener Stand in docs/design/GESTALTUNG.md](docs/design/GESTALTUNG.md). Wie mehrere Bereiche zusammenwirken (Heute, Bereichswechsel), wird in [#66 neu gedacht, ein Neuentwurf ist möglich.
- **Notizen:** bereichsübergreifende Notizen/Links auf Mac und iPhone, optional einem Bereich zugeordnet. Mehrere freie Tags auf Mac/iPhone, Suche nach Text oder `#Tag`; Servermigration `007-note-tags.sql` seit 1. Oktober 2026 eingespielt. Lokal zuerst (SQLite/GRDB), Abgleich mit dem eigenen Server `https://atlas.example.invalid` inklusive Offline-Erfassung, Konfliktauflösung, Echtzeit und Papierkorb (30 Tage).

- **Gassi (iPhone):** Runden starten, pausieren, beenden, GPS-Route mit Karte und Strecke, Beobachtungen (Lahmheit, Motivation, Stationen, „Futter vor Gassi“, „mit Izzy“, Notiz), Zeitkorrektur, Route auf der Karte korrigieren (Wegpunkte ziehen, an Wege ausrichten, Satellitenansicht, GPS-Filter je Runde; #70/#75/#77), Runde nachtragen mit nachgezeichneter Route (#62, Kennzeichen nachgetragen/korrigiert auch am Mac), fester Startpunkt zu Hause bei ungenauem GPS, Verweilorte auf der Karte (auch am Mac), Live Activity mit Pause/Beenden und Start/Stopp-Schalter für Sperrbildschirm und Kontrollzentrum. Eigene Datenbank und Abgleich über den Server; übernommen aus der App Rosie Gassi ([GASSI.md](docs/GASSI.md)). Die 107 alten Runden sind am 27. September auf den Server übernommen. Der Mac zeigt Runden in Übersicht, Verlauf und auf der Gassi-Seite an, nur lesend.

- **Pflege und Gewicht (Issues #3, #7):** wiederkehrende Pflegeaufgaben (Intervall oder feste Wochentage, Starttag, pausieren) mit Erledigungen, Notiz und Nachtrag; Gewicht mit Zielgewicht nach Gültigkeitsdatum und Verlaufskurve. Eine Aufgabe „Wiegen“ öffnet die Gewichtseingabe, jedes Gewicht hakt sie ab. Einrichten, Abhaken und Wiegen auf beiden Geräten; eigene Datenbank und Abgleich über den Server ([PFLEGE-UND-GEWICHT.md](docs/PFLEGE-UND-GEWICHT.md)).

- **Privat (Issue #47):** eigene Einnahmen-Tracker (Flohsamenschalen vorangelegt, weitere frei anlegbar; Menge, Uhrzeit, Notiz) und eigenes Gewicht mit Verlaufskurve und optionalem Zielgewicht. iPhone: Abschnitt „Privat“ in „Heute“ zum schnellen Erfassen; Mac: Bereich Privat mit „Einnahmen“ und „Gewicht“. Eigene Datenbank, getrennt von Rosie; Serverabgleich seit 6. Oktober ([PRIVAT.md](docs/PRIVAT.md)).

- **iPhone (`AtlasPhone`):** „Heute“, „Rosie“ und „Verlauf“ zeigen echte Fütterungen, Gaben und Notizen aus der lokalen Datenbank; Fütterung eintragen (vorbereitete Mengen bleiben lokal als Entwurf erhalten), korrigieren und entfernen, Einnahmezeiten abhaken und zurücknehmen, gegebene Medikamente in Uhrzeit und Menge korrigieren. Abgleich über denselben Server wie der Mac ([Plan](docs/FUETTERUNG-ABGLEICH.md), [Serververtrag](server/notes-pilot/ROSIE-CONTRACT.md)). Futterpläne, Einnahmezeiten und Pflegeaufgaben lassen sich auf beiden Geräten einrichten.

- **Gesundheit (Issue #82):** eigener Bereich für Arztrechnungen mit Positionen, Einreichungen bei Beihilfe, Barmenia und Ergänzungstarif, Bescheiden je Position, Fristen, Beitragsrückerstattung und einer täglichen Erinnerung. iPhone erfasst (auch per Scan von Foto oder PDF), Mac zeigt nur an. Eigene Datenbank, Serverabgleich ([GESUNDHEIT.md](docs/GESUNDHEIT.md)).

Tierarzt (Rosie) ist noch nicht eingerichtet. Arbeit hat außer Notizen keine Fachfunktionen. KI-Zugriff: lokaler, rein lesender MCP-Server für Claude am Mac (#88, [Entwicklung](docs/ENTWICKLUNG.md#mcp-server-für-claude)); der Server-Weg (#6) bleibt zurückgestellt. Die Web-App wird seit dem Umstieg nur noch gelesen; kein Live-Abgleich.

## Mac-Übersicht

Die globale Übersicht zeigt vorhandene Bereiche in einem an die Fensterbreite angepassten Raster.
Fällige Aufgaben und der Tagesstand stehen in den Bereichskarten; Fachseiten und Verlauf bleiben der Ort
für Erfassung und Korrekturen. Bereichslinks öffnen gefilterte Notizen.

## Starten

`build/Atlas.app` öffnen oder im Projektverzeichnis:

```sh
./script/build_and_run.sh
```

Derselbe Befehl ist im Codex-Run-Knopf hinterlegt. Die iPhone-App startet `./script/run_iphone_prototype.sh` im iPhone-17-Simulator; neue Funktionen werden in der getrennten Variante **Atlas Beta** auf dem iPhone geprüft (siehe [Entwicklung](docs/ENTWICKLUNG.md#atlas-beta-iphone-und-mac)). Für den Notizen-Abgleich braucht der Build `config/AtlasServer.local.xcconfig` (nicht in Git, siehe [Entwicklung](docs/ENTWICKLUNG.md#notizen-abgleich-über-den-server-bis-zur-umstellung)); ohne sie bleiben Notizen lokal. **Einstellungen → Daten & Sicherung** zeigt Speicherort, Importstand und Sicherungsfunktionen. Prüfungen verwenden einen eigenen Datenstand über `ATLAS_TEST_STORE`.

## Nächster Schritt

Reihenfolge und Anschluss stehen in der [Übergabe](docs/UEBERGABE.md#nächste-schritte-carlos-6-oktober-2026): Server-Backup auf den Mac (#31), Beta-App für sichere Prüfung auf dem iPhone (#12), dann Gestaltung (#66).

Roadmap und Ideen werden als [GitHub-Issues](https://github.com/Loorus361/Atlas-OSS/issues) gepflegt und im [Projekt „Atlas“](https://github.com/Loorus361/Atlas-OSS) nach Status, Bereich und Priorität geordnet. Das [Atlas-Board](https://example.invalid/private) in der Claude-App zeigt dieses Projekt live (nur mit den claude.ai-Connectors „github“ und „github-projekte“).

## Orientierung

| Datei / Ordner | Zweck |
| --- | --- |
| [AGENTS.md](AGENTS.md) | Dauerhafte Arbeitsregeln |
| [docs/UEBERGABE.md](docs/UEBERGABE.md) | Nächste Schritte, aktueller Stand, Sicherungen, offene Prüfungen |
| [docs/ENTWICKLUNG.md](docs/ENTWICKLUNG.md) | Aufbau, Build, Tests und Werkzeuge |
| [docs/DATEN-UND-FACHLOGIK.md](docs/DATEN-UND-FACHLOGIK.md) | Speicherformat, Übernahme, Futter-/Medikamentenregeln |
| [docs/SYNC.md](docs/SYNC.md) | Getroffene Sync-Entscheidungen und Pilotkriterien |
| [docs/FUETTERUNG-ABGLEICH.md](docs/FUETTERUNG-ABGLEICH.md) | Plan: Fütterung und Medikamente auf Mac und iPhone abgleichen |
| [docs/GASSI.md](docs/GASSI.md) | Gassi: Umfang, Fachregeln, GPS, Abgleich, Live Activity, Übernahme |
| [docs/PFLEGE-UND-GEWICHT.md](docs/PFLEGE-UND-GEWICHT.md) | Pflegeaufgaben und Gewicht: Regeln, Speicher, Abgleich |
| [docs/ERINNERUNGEN.md](docs/ERINNERUNGEN.md) | Erinnerungen: gemeinsamer Kern, Zustellung, Rosie-Regeln, Grenzen |
| [docs/PRIVAT.md](docs/PRIVAT.md) | Privat: Einnahmen-Tracker und eigenes Gewicht, Regeln, Speicher, Abgleich, Server |
| [docs/GESUNDHEIT.md](docs/GESUNDHEIT.md) | Gesundheit: Rechnungen, Beihilfe, Barmenia, Ergänzung, Fristen, Scan, Abgleich |
| [docs/VPS-STAND.md](docs/VPS-STAND.md) | Serverzugang, letzter geprüfter Stand, Vorbereitung |
| [docs/design/GESTALTUNG.md](docs/design/GESTALTUNG.md) | Abgenommene Gestaltung Mac und iPhone (Grundlage für #66) |
| `Atlas/` | Mac-App: Code und verwendete Assets |
| `AtlasPhone/` | iPhone-App mit Oberfläche D (`DesignD/`, Bausteine `Design/Papier/`, #79): Heute mit Bereichskarten, Leiste Gassi · Erfassen · Suche, Bereiche Rosie und Privat (Routinen), Notizen, Verlauf, Erinnerungen |
| `AtlasRosie/` | Gemeinsamer Fütterungs-/Medikamentenkern für Mac und iPhone: Regeln, lokale Datenbank, Abgleich |
| `AtlasGassi/` | Gassi-Kern: Runden, GPS-Filter, Routenkorrektur (`Logic/Correction/`), lokale Datenbank, Abgleich, Anzeigeformate (iPhone und Mac) |
| `AtlasCare/` | Pflege- und Gewichtskern: Fälligkeit, lokale Datenbank, Abgleich, Anzeigeformate (iPhone und Mac) |
| `AtlasRhythm/` | Gemeinsamer Rhythmus (täglich, alle n Tage/Wochen/Monate, Wochentage) und Fälligkeit für Pflege und Privat |
| `AtlasPrivate/` | Privat-Kern: Einnahmen-Tracker, eigenes Gewicht, lokale Datenbank, Abgleich (iPhone und Mac) |
| `AtlasHealth/` | Gesundheit-Kern: Rechnungen, Einreichungen, Bescheide, Ableitung, Beleg-Auslesen, Abgleich (iPhone und Mac) |
| `AtlasReminders/` | Gemeinsamer Erinnerungskern (Modell, Vorabplanung) und Zustellung über lokale Mitteilungen (nur iPhone) |
| `AtlasPhoneWidgets/` | Live Activity und Gassi-Schalter (Extension) |
| `AtlasCloud/` | CloudKit-Transport, atomarer Abgleich, Altbestand-Übernahme und Fachregeln für alle Bereiche |
| `AtlasNotes/` | Gemeinsamer Notizkern für Mac und iPhone: Regeln, lokale Datenbank, Abgleich; `UI/` enthält die gemeinsame Tags-Eingabe |
| `Tests/AtlasLogicTests/` | Gezielte Fachlogik- und Speicherprüfungen |
| `Tests/AtlasGassiLogicTests/` | Gassi: Zeiten, GPS, Speicher, Abgleich, Serververtrag |
| `Tests/AtlasCareLogicTests/` | Pflege: Fälligkeit, Gewichtsverknüpfung, Speicher, Abgleich |
| `Tests/AtlasRemindersLogicTests/` | Erinnerungen: stabile Kennungen, mehrere Erinnerungen, Ersetzen, Übernahme, Zeitumstellung |
| `Tests/AtlasPrivateLogicTests/` | Privat: Speicher, Seed, Einheit, Konflikte, Serververtrag, Rhythmus |
| `Tests/AtlasRhythmLogicTests/` | Rhythmus: Fälligkeit, Kalender, Texte |
| `Tests/AtlasNotesLogicTests/` | Abgleichs-, Konflikt- und Papierkorbregeln der Notizen |
| `server/notes-pilot/` | Server-Einrichtung und Schnittstellenvertrag (ohne Schlüssel) |
| `config/` | Serverzugang der Apps; echte Werte nur in `*.local.xcconfig`, nicht in Git |
| `script/` | Bauen und Starten, Übernahmen, Abholung der Serversicherung (`server-backup/`), lesender MCP-Server für Claude (`atlas-mcp/`) |
| `local-data/` | Private Importquelle, Sicherungen und getrennte Prüfexporte; nicht in Git |
| `build/` | Lokal gebaute App; nicht in Git |

`project.yml` ist die Quelle des Xcode-Projekts. Projekt, Scheme und Code-Ordner heißen `Atlas`; Produkt: Atlas 0.1.0, Build 2, ausschließlich macOS 27 und iOS 27 (keine älteren Systeme), Swift 6. Die Bundle-ID `org.example.Atlas.Layouts` und der Speicherpfad bleiben aus Kompatibilitätsgründen unverändert. Git: `main`, privates GitHub-Repository `Loorus361/Atlas-OSS`; es ersetzt kein externes Backup der Nutzerdaten.
