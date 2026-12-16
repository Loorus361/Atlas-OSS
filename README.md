# Atlas

Atlas verbindet die Versorgung eines Hundes mit persönlichen Routinen und der Verwaltung von Arztrechnungen auf iPhone und Mac. Einträge landen zuerst auf dem Gerät. Wenn iCloud eingerichtet ist, gleichen die Geräte spätere Änderungen ab.

- **Rosie** berechnet aus dem Futterplan und den bereits erfassten Mahlzeiten die verbleibende Tagesmenge. Weitere Funktionen erfassen Medikamente, Spaziergänge, Pflege und Gewicht.
- **Privat** organisiert wiederkehrende Aufgaben und zeigt den Verlauf eigener Messungen.
- **Gesundheit** verfolgt pro Rechnungsposition, was eingereicht und erstattet wurde und was noch offen ist. Der Ablauf ist auf deutsche Beihilfe und private Krankenversicherung zugeschnitten.

Die fünf lokalen SQLite-Datenbanken nutzen GRDB. [Der Geräteabgleich](docs/SYNC.md) läuft über CloudKit. Ein optionaler [lokaler MCP-Server](docs/ENTWICKLUNG.md#mcp-server-für-claude) kann ausgewählte Daten für KI-Programme lesbar machen. Aktiviere ihn nur für Programme, denen du diese Daten anvertrauen möchtest.

## Einstieg

Du brauchst Xcode 27, Swift 6.4 und für den App-Build XcodeGen. Die Apps setzen macOS 27 beziehungsweise iOS 27 voraus. Eine erste Prüfung auf dem Mac mit einem leeren Testordner ist ohne Installation möglich.

```sh
export ATLAS_NOTES_OFFLINE=1
export ATLAS_TEST_STORE="$(mktemp -d)/atlas"
unset ATLAS_IMPORT_FIXTURE
swift test --filter RhythmTests
```

Für eine reine Kompilierprüfung der Mac-App im Projektordner `./script/build_and_run.sh --check` ausführen. Für Installation und iCloud ersetze `org.example` projektweit durch eigene Kennungen, richte dein Apple-Team in `project.yml` ein und registriere die passenden App-Gruppen und iCloud-Container. Das Installationsskript für das iPhone verlangt die Umgebungsvariable `ATLAS_DEVICE`.

Beginne mit Beispieldaten. Die Mac-App kann lokale Dateien im Benutzerordner lesen und schreiben. Für den älteren Tagebuch-Import ist die ursprüngliche Projektkennung durch `example-project` ersetzt. In der [Entwicklungsanleitung](docs/ENTWICKLUNG.md) stehen Details zu Aufbau, isolierten Tests und Sicherungen.

## Orientierung

| Datei / Ordner | Zweck |
| --- | --- |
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

## Mitarbeit und Lizenz

Fehlerberichte und kleine Änderungen sind willkommen. Bitte beschreibe den Ablauf, die erwartete Wirkung und die verwendete Systemversion. Nutze erfundene Beispiele und entferne persönliche Daten aus Protokollen und Bildern.

Der Quellcode steht unter der [MIT-Lizenz](LICENSE). Abhängigkeiten behalten ihre jeweiligen Lizenzen. Diese öffentliche Fassung enthält die bereinigte Entwicklungsgeschichte von Atlas. Private Konfigurationen und interne Unterlagen wurden entfernt. Frühere Aufgaben- und PR-Nummern beziehen sich auf das ursprüngliche Projekt.

Der GOÄ-Katalog basiert auf dem [amtlichen Gebührenverzeichnis](https://www.gesetze-im-internet.de/go__1982/). Die Aufbereitung ist im [Erzeugungsskript](script/goae_katalog.py) dokumentiert.
