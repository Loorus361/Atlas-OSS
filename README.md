# Atlas

Persönliche native App für Mac und iPhone, die Informationen aus mehreren Lebens- und Arbeitsbereichen bündelt.
Spezial-Apps, die zu aufwendig nachzubauen wären, werden angebunden statt nachgebaut. Gestaltungsvorbild für Notizen
und ruhige Schreibflächen ist Bear. Seit 26. September 2026 produktiv mit echten Daten.

**Bereiche:** Rosie (Fütterung, Medikamente, Gassi, Pflege, Gewicht, Erinnerungen), Privat (Einnahmen-Tracker,
eigenes Gewicht, Routinen), Gesundheit (Arztrechnungen, Beihilfe, Barmenia), Notizen bereichsübergreifend. Jeder
Bereich hat eine eigene lokale Datenbank (SQLite/GRDB); Mac und iPhone gleichen über iCloud ab ([SYNC.md](docs/SYNC.md)).
Ein lokaler, rein lesender MCP-Server gibt Claude am Mac Zugriff ([Entwicklung](docs/ENTWICKLUNG.md#mcp-server-für-claude)).

Aufgaben, Ideen und offene Entscheidungen stehen als [Issues](https://github.com/Loorus361/Atlas-OSS/issues), geordnet im
[Projekt „Atlas“](https://github.com/Loorus361/Atlas-OSS). Anschluss und offene Prüfungen: [Übergabe](docs/UEBERGABE.md).

## Starten

```sh
./script/build_and_run.sh          # Mac-App bauen und starten
./script/install_iphone.sh beta    # Atlas Beta auf iPhone
```

Details, Prüfwege und Beta: [ENTWICKLUNG.md](docs/ENTWICKLUNG.md).

## Orientierung

| Datei / Ordner | Zweck |
| --- | --- |
| [AGENTS.md](AGENTS.md) | Arbeitsregeln |
| [docs/UEBERGABE.md](docs/UEBERGABE.md) | Aktueller Anschluss, Offenes, Sicherungen |
| [docs/ENTWICKLUNG.md](docs/ENTWICKLUNG.md) | Aufbau, Build, Beta, Tests, Prüfwege, Werkzeuge |
| [docs/SYNC.md](docs/SYNC.md) | Geräteabgleich über iCloud: Aufbau und Regeln |
| [docs/DATEN-UND-FACHLOGIK.md](docs/DATEN-UND-FACHLOGIK.md) | Speicher, Übernahmen, Fütterung, Medikamente |
| [docs/GASSI.md](docs/GASSI.md) | Gassi: Fachregeln, GPS, Routenkorrektur, Live Activity |
| [docs/PFLEGE-UND-GEWICHT.md](docs/PFLEGE-UND-GEWICHT.md) | Pflegeaufgaben und Gewicht (Rosie) |
| [docs/PRIVAT.md](docs/PRIVAT.md) | Privat: Einnahmen-Tracker, eigenes Gewicht, Rhythmus |
| [docs/GESUNDHEIT.md](docs/GESUNDHEIT.md) | Gesundheit: Rechnungen, Einreichungen, Bescheide, Scan |
| [docs/ERINNERUNGEN.md](docs/ERINNERUNGEN.md) | Erinnerungen: gemeinsamer Kern, Rosie, Routinen |
| [docs/CLOUD.md](docs/CLOUD.md) | Arbeit in der Linux-Cloud ohne Xcode |
| [docs/VPS-STAND.md](docs/VPS-STAND.md) | Früherer Server (bis zur Abschaltung nur lesbar) |
| [docs/design/GESTALTUNG.md](docs/design/GESTALTUNG.md) | Abgenommene Gestaltung Mac und iPhone |
| `Atlas/` | Mac-App |
| `AtlasPhone/` | iPhone-App (Oberfläche D in `DesignD/`, Bausteine `Design/Papier/`) |
| `AtlasRosie/`, `AtlasGassi/`, `AtlasCare/`, `AtlasPrivate/`, `AtlasHealth/`, `AtlasNotes/` | Fachkerne je Bereich (Regeln, lokale Datenbank, Abgleich) für Mac und iPhone |
| `AtlasRhythm/`, `AtlasReminders/` | Gemeinsamer Rhythmus/Fälligkeit und Erinnerungskern |
| `AtlasCloud/` | iCloud-Transport, atomarer Abgleich, Fachregeln aller Bereiche |
| `AtlasPhoneWidgets/` | Live Activity und Gassi-Schalter |
| `Tests/` | Gezielte Logik- und Speichertests je Kern |
| `server/notes-pilot/` | Früherer Server: Migrationen und Verträge (Grundlage der Regeln in `AtlasCloud/Rules/`) |
| `config/`, `script/` | Build-Einstellungen; Bauen, Installieren, Beta-Daten, MCP-Server |
| `local-data/` | Private Importquellen und Sicherungen; nicht in Git |

`project.yml` ist die Quelle des Xcode-Projekts. Die Bundle-ID `org.example.Atlas.Layouts` bleibt aus
Kompatibilitätsgründen unverändert. Git ersetzt kein Backup der Nutzerdaten.
