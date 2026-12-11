# Atlas

Atlas bündelt Rosie, Privat und Gesundheit auf Mac und iPhone. Einträge lassen sich offline erfassen und später über iCloud abgleichen.

**Bereiche:** Rosie (Fütterung, Medikamente, Gassi, Pflege, Gewicht, Erinnerungen), Privat (Einnahmen-Tracker,
eigenes Gewicht, Routinen), Gesundheit (Arztrechnungen, Beihilfe, Barmenia). Die fünf lokalen Datenbanken für Rosie, Gassi, Pflege, Privat und Gesundheit nutzen SQLite mit GRDB. [So funktioniert der Geräteabgleich](docs/SYNC.md).
Ein rein lesender MCP-Server in der Mac-App gibt KI-Programmen auf demselben Mac Zugriff ([Entwicklung](docs/ENTWICKLUNG.md#mcp-server-für-claude)); Status, Schalter und Protokoll stehen in den Einstellungen der Mac-App.

Aufgaben, Ideen und offene Entscheidungen stehen als [Issues](https://github.com/Loorus361/Atlas-OSS/issues), geordnet im
[Projekt „Atlas“](https://github.com/Loorus361/Atlas-OSS). Offene Prüfungen in der [Übergabe](docs/UEBERGABE.md).

## Bauen und starten

```sh
./script/build_and_run.sh               # Mac-App bauen und starten
./script/build_and_run.sh --build-only  # Mac-App aktualisieren, ohne sie zu starten
./script/install_iphone.sh beta         # Atlas Beta auf iPhone aktualisieren
```

Die [Entwicklungsanleitung](docs/ENTWICKLUNG.md) beschreibt die Prüfwege und die Sicherung vor einem Update der regulären iPhone-App.

## Orientierung

| Datei / Ordner | Zweck |
| --- | --- |
| [AGENTS.md](AGENTS.md) | Arbeitsregeln |
| [docs/UEBERGABE.md](docs/UEBERGABE.md) | Offene Prüfungen und Entscheidungen |
| [docs/ENTWICKLUNG.md](docs/ENTWICKLUNG.md) | Aufbau, Build, Beta, Tests, Prüfwege, Werkzeuge |
| [docs/SYNC.md](docs/SYNC.md) | Geräteabgleich über iCloud: Aufbau und Regeln |
| [docs/DATEN-UND-FACHLOGIK.md](docs/DATEN-UND-FACHLOGIK.md) | Speicher, Sicherungen, Übernahmen, Fütterung, Medikamente |
| [docs/GASSI.md](docs/GASSI.md) | Gassi: Fachregeln, GPS, Routenkorrektur, Live Activity |
| [docs/PFLEGE-UND-GEWICHT.md](docs/PFLEGE-UND-GEWICHT.md) | Pflegeaufgaben und Gewicht (Rosie) |
| [docs/PRIVAT.md](docs/PRIVAT.md) | Privat: Einnahmen-Tracker, eigenes Gewicht, Rhythmus |
| [docs/GESUNDHEIT.md](docs/GESUNDHEIT.md) | Gesundheit: Rechnungen, Einreichungen, Bescheide, Scan |
| [docs/ERINNERUNGEN.md](docs/ERINNERUNGEN.md) | Erinnerungen: gemeinsamer Kern, Rosie, Routinen |
| [docs/CLOUD.md](docs/CLOUD.md) | Arbeit in der Linux-Cloud ohne Xcode |
| [docs/design/GESTALTUNG.md](docs/design/GESTALTUNG.md) | Abgenommene Gestaltung Mac und iPhone |
| `Atlas/` | Mac-App |
| `AtlasPhone/` | iPhone-App (Oberfläche D in `DesignD/`, Bausteine `Design/Papier/`) |
| `AtlasRosie/`, `AtlasGassi/`, `AtlasCare/`, `AtlasPrivate/`, `AtlasHealth/` | Fachkerne je Bereich (Regeln, lokale Datenbank, Abgleich) für Mac und iPhone |
| `AtlasRhythm/`, `AtlasReminders/` | Gemeinsamer Rhythmus/Fälligkeit und Erinnerungskern |
| `AtlasCloud/` | iCloud-Transport, atomarer Abgleich, Fachregeln aller Bereiche |
| `AtlasPhoneWidgets/` | Live Activity und Gassi-Schalter |
| `Tests/` | Gezielte Logik- und Speichertests je Kern |
| `script/` | Bauen, Installieren, Beta-Daten |
| `local-data/` | Private Importquellen und Sicherungen; nicht in Git |

`project.yml` ist die Quelle des Xcode-Projekts. Die Bundle-ID `org.example.Atlas.Layouts` bleibt aus
Kompatibilitätsgründen unverändert. Git ersetzt kein Backup der Nutzerdaten.
