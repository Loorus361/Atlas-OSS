# Atlas

Persönliche native Mac-App für unabhängige Lebens- und Arbeitsbereiche. Rosie ist der erste Bereich. Stand: 23. September 2026.

**Leitsatz:** Atlas bündelt Informationen, die sonst an vielen Orten verstreut liegen. Spezial-Apps, die zu aufwendig nachzubauen wären, werden angebunden statt nachgebaut; das Beste einzelner Apps darf übernommen werden. Gestaltungsvorbild für Notizen und ruhige Schreibflächen ist Bear.

## Aktueller Stand

- **Fütterung:** Vorschläge mit manuellen Fixierungen, Bestätigung, Tagesverlauf, Mengen-/Zeitkorrektur und ab heute bearbeitbare Kalorienpläne.
- **Medikamente:** unabhängige Einnahmezeiten, Einzelgaben, Korrektur und Rücknahme. Historische Rücknahmevermerke bleiben gespeichert, erscheinen aber nicht im normalen Verlauf.
- **Daten:** lokale Speicherung, einmalig übernommene Web-App-Historie, Sicherungsexport und geschützte Wiederherstellung. Der normale Datenstand enthält echte Daten und eigene Änderungen.
- **Gestaltung:** Fokus, Kalender und direkte Uhrzeiteingabe sind abgenommen. Die alten Designstudien wurden entfernt.

Gassi, Tierarzt und Versicherung sind noch nicht eingerichtet. Arbeit und Privat haben noch keine Fachfunktionen. Für das iPhone gibt es einen abgenommenen Gestaltungsprototyp mit erfundenen Werten (`AtlasPhone`); eine echte iPhone-App, Sync und KI-Zugriff sind noch nicht implementiert. Die Web-App bleibt bis zum ausdrücklich vereinbarten Wechsel unabhängig nutzbar; kein Live-Abgleich.

## Starten

`build/Atlas.app` öffnen oder im Projektverzeichnis:

```sh
./script/build_and_run.sh
```

Derselbe Befehl ist im Codex-Run-Knopf hinterlegt. Den iPhone-Prototyp startet `./script/run_iphone_prototype.sh` im iPhone-17-Simulator. **Einstellungen → Daten & Sicherung** zeigt Speicherort, Importstand und Sicherungsfunktionen. Prüfungen verwenden einen eigenen Datenstand über `ATLAS_TEST_STORE`.

## Nächster Schritt

Den begrenzten **Notizen-Pilot für Mac und iPhone** konkretisieren, ausschließlich mit erfundenen Inhalten. Eigener VPS und lokale Offline-Nutzung sind entschieden; lokal SQLite (GRDB), selbst gehostetes Supabase und ein eigener schlanker Abgleich ohne PowerSync sind die Pilotgrundlage ([SYNC.md](docs/SYNC.md)). Der Notizen-Server ist unter `https://atlas.example.invalid` mit Auth, Konfliktschutz und Realtime geprüft ([Serververtrag](server/notes-pilot/README.md)). Claude prüft den Abgleich zwischen Mac und iPhone. ChatGPT-Anbindung auf Carlos’ Entscheidung zurückgestellt, Custom-GPT-Weg verworfen; auch Plugin/MCP wird derzeit nicht umgesetzt. Der spätere Wechsel mit echten Daten bleibt ein eigener Schritt.

Als späteres Roadmap-Ziel ist **Siri-Zugriff auf alle Atlas-Bereiche** für Lesen, Suchen und Zusammenfassen vorgemerkt, beispielsweise zu Arzt-/Tierarztterminen und deren Notizen. Umfang und Umsetzungshinweise stehen in der [Übergabe](docs/UEBERGABE.md#roadmap-siri-zugriff-auf-alle-atlas-bereiche); noch nicht implementiert. Ebenfalls als spätere Idee vorgemerkt: [Things-Anbindung](docs/UEBERGABE.md#roadmap-things-anbindung) (Aufgaben lesen und anlegen, kein Abgleich in beide Richtungen).

## Orientierung

| Datei / Ordner | Zweck |
| --- | --- |
| [AGENTS.md](AGENTS.md) | Dauerhafte Arbeitsregeln |
| [docs/UEBERGABE.md](docs/UEBERGABE.md) | Aktueller Anschluss und letzte Prüfung |
| [docs/ENTWICKLUNG.md](docs/ENTWICKLUNG.md) | Aufbau, Build, Tests und Werkzeuge |
| [docs/DATEN-UND-FACHLOGIK.md](docs/DATEN-UND-FACHLOGIK.md) | Speicherformat, Übernahme, Futter-/Medikamentenregeln |
| [docs/SYNC.md](docs/SYNC.md) | Getroffene Sync-Entscheidungen und Pilotkriterien |
| [docs/VPS-STAND.md](docs/VPS-STAND.md) | Serverzugang, letzter geprüfter Stand, Vorbereitung |
| [docs/architektur/index.html](docs/architektur/index.html) | Anschauliche Erklärung des aktuellen Aufbaus |
| `Atlas/` | Mac-App: Code und verwendete Assets |
| `AtlasPhone/` | iPhone-Designprototyp, ohne Daten und ohne geteilten Code |
| `Tests/AtlasLogicTests/` | Gezielte Fachlogik- und Speicherprüfungen |
| `script/` | Bauen und Starten |
| `local-data/` | Private Importquelle, Sicherungen und getrennte Prüfexporte; nicht in Git |
| `build/` | Lokal gebaute App; nicht in Git |

`project.yml` ist die Quelle des Xcode-Projekts. Projekt, Scheme und Code-Ordner heißen `Atlas`; Produkt: Atlas 0.1.0, Build 2, macOS 26+, Swift 6. Die Bundle-ID `org.example.Atlas.Layouts` und der Speicherpfad bleiben aus Kompatibilitätsgründen unverändert. Git ist lokal auf `main`, ohne Remote; es ersetzt kein externes Backup.
