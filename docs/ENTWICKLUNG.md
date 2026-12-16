# Entwicklung

Native SwiftUI-Apps; einzige zusätzliche Bibliothek ist GRDB, Version fest in `project.yml`. Xcode 27, Deployment Target macOS 27 und iOS 27 für alle Ziele (App, iPhone, Widget-Extension) und das Swift-Paket (`swift-tools-version: 6.4`); keine Weichen für ältere Systeme. Swift 6 mit strikter Nebenläufigkeitsprüfung. Das Swift-Paket baut dieselbe Fachlogik für Tests, keine zweite App.

## Aufbau

`AtlasCloud/` enthält `Logic/` (Datenvertrag und Konflikthinweise), `Rules/` (Fachregeln), `Storage/` (Mirror, Transaktionen und Erstimport), `Sync/` (CloudKit, Konto, Push-Signal) und `UI/` (gemeinsame Anzeige der Konflikthinweise). `AtlasCloud/Sync/SyncEngine` koordiniert alle Bereiche über `SyncBackend`.

| Ort unter `Atlas/` | Verantwortung |
| --- | --- |
| `App/` | Hauptfenster, Einstellungsfenster, Menübefehle, allgemeiner Rahmen (`NavigationSplitView`), Seitenleiste mit Bereichswechsel und Navigation |
| `Features/Rosie/` | Rosie-Übersicht und Navigation zu den Fachseiten |
| `Features/Feeding/` | Futterkarte, Plan, Tagesverlauf, Korrektur, Daten-/Sicherungsoberfläche |
| `Features/Medications/` | Einnahmezeiten, Bestätigung, Einzelgabe und Korrektur |
| `Design/` | Farben mit Hell/Dunkel-Varianten, Flächen, native Schaltflächen, Formularvorlage für Bearbeitungsfenster, Kalender, Uhrzeiteingabe und Anzeigeformatierung; Akzentfarbe im Asset-Katalog |
| `State/` | Nutzeraktionen und Speichern; Medikamentenaktionen erweitern aktuell `FeedingWorkspace` |
| `Infrastructure/` | Repository, SQLite-Anschluss an die Rosie-Datenbank (Standard), JSON-Dateiadapter (Sicherungen, alte Datei) und Web-Import |
| `Assets.xcassets/` | Verwendetes App-Icon; Master und Herkunft unter [design/](design/APP-ICON.md) |

Mac und iPhone verwenden dieselben Fachkerne. Jeder Kern besitzt eine lokale Datenbank und nimmt am [Abgleich](SYNC.md) teil.

| Kern | Fachlogik | Oberfläche |
| --- | --- | --- |
| `AtlasRosie/` | [Fütterung und Medikamente](DATEN-UND-FACHLOGIK.md) | Mac unter `Features/Feeding/` und `Features/Medications/`, iPhone unter `DesignD/Heute/`, `DesignD/Erfassen/` und `DesignD/Routine/` |
| `AtlasGassi/` | [Runden, Routen und Auswertung](GASSI.md) | Mac unter `Features/Gassi/`, iPhone unter `DesignD/Gassi/`. Aufzeichnung unter `AtlasPhone/Gassi/Runtime/`, Live-Anzeige in `AtlasPhoneWidgets/` |
| `AtlasCare/` | [Pflege und Gewicht](PFLEGE-UND-GEWICHT.md) | Mac unter `Features/Care/`, iPhone unter `DesignD/Bereiche/` und `DesignD/Erfassen/` |
| `AtlasPrivate/` | [Einnahmen, Gewicht und Routinen](PRIVAT.md) | Mac unter `Features/Private/`, iPhone unter `DesignD/Bereiche/` und `DesignD/Routine/` |
| `AtlasHealth/` | [Rechnungen, Belegerkennung und Erstattung](GESUNDHEIT.md) | Mac unter `Features/Health/`, iPhone unter `DesignD/Gesundheit/`, Kamera unter `AtlasPhone/Health/` |

Die Oberflächenpfade beziehen sich auf `Atlas/` bzw. `AtlasPhone/`. Verlauf und Suche liegen in
`AtlasPhone/DesignD/Suche/`. `AtlasRhythm/` berechnet Fälligkeiten für Pflege und Privat.
`AtlasReminders/` bündelt die [Erinnerungen](ERINNERUNGEN.md). Die iPhone-App stellt sie über `UNUserNotificationCenter` zu.

Die schreibenden Datenbankverbindungen für Rosie, Gassi, Pflege, Privat, Gesundheit und das
iCloud-Abbild warten bei einer vorübergehenden SQLite-Sperre bis zu fünf Sekunden. Längere Sperren
können weiterhin zu einem Fehler führen.

## Bauen und starten

Das Mac-Skript kopiert die App zuerst in einen leeren Ordner, prüft bei signierten Builds die Signatur und ersetzt anschließend nur das jeweilige App-Paket. Andere Dateien in `build/` bleiben erhalten.

Linux-/Cloud-Arbeit: [Einrichtung und isolierte Prüfungen](CLOUD.md) mit `script/cloud_setup.sh` und
`script/cloud_check.sh`; App-Builds bleiben auf dem Mac.

```sh
./script/build_and_run.sh              # bauen, vorhandene App beenden, bereitstellen, starten
./script/build_and_run.sh --build-only # bauen und bereitstellen, kein Start
./script/build_and_run.sh --verify     # zusätzlich laufenden Prozess prüfen
./script/build_and_run.sh --beta --check # Beta unsigniert kompilieren, kein Kopieren oder Start
```

XcodeGen erzeugt das Projekt aus `project.yml`. Ersetze die Platzhalter für die App-Kennungen und trage dein Apple-Team ein. Der unsignierte Prüfmodus `--check` startet die App nicht. Für den iCloud-Abgleich sind passende Signierungsprofile nötig. Die Mac-App verwendet ohne Testvariablen Daten unter `~/Library/Application Support/`.

## iPhone-App

Auf Carlos’ 8-GB-Mac standardmäßig ohne Gerätestart bauen. Carlos prüft die Bedienung in Atlas Beta auf dem iPhone. Alle Simulator-Anleitungen in der Atlas-Doku einschließlich `AtlasPhoneTests` und iOS-Vorschauen gelten auf diesem Mac nur bei ausdrücklichem Simulatorauftrag. Simulatorgebundene Prüfungen nicht auf dem iPhone verlagern.

### Nur bei ausdrücklichem Simulatorauftrag

```sh
./script/run_iphone_prototype.sh                      # bauen, im iPhone-17-Simulator installieren und starten
./script/run_iphone_prototype.sh -tab rosie -sheet feed   # mit Startargumenten für Prüfansichten
```

Ziel und Scheme `AtlasPhone` in `project.yml`, iOS 27, Quellen in `AtlasPhone/`. Kleine Tests der iPhone-Oberflächenlogik
(z. B. Verlaufsfilter) liegen im Ziel `AtlasPhoneTests` (`Tests/AtlasPhoneTests/`, App als Wirt, im Simulator; im
Testlauf öffnet die App nur leere Prüfspeicher im temporären Ordner und gleicht nicht ab, `AtlasPhone/PhoneTestHost.swift`):
`xcodebuild test -project Atlas.xcodeproj -scheme AtlasPhone -destination "platform=iOS Simulator,name=<Gerät>" -only-testing:AtlasPhoneTests`. Build nach `/private/tmp/AtlasPhone-build`, Protokoll `/private/tmp/AtlasPhone-build.log`. Startargumente stehen oben in der Quelldatei. Datenbanken liegen im App-Container unter `Application Support/<Bereich>/`.

### Geräteinstallation

Vor dem Update der regulären App [iPhone sichern](#prüfwege-und-sicherungen).
`./script/install_iphone.sh` baut Atlas für das in `ATLAS_DEVICE` ausgewählte iPhone und aktualisiert die vorhandene App über `devicectl`.
Die Daten bleiben erhalten. Die App nie deinstallieren. Das Skript baut die Beta nur mit dem Argument `beta`.

App und Widget besitzen eigene Signierungsprofile. Die App Group der regulären App heißt
`group.org.example.Atlas.gassi`. Konfiguriere Team und automatische Signierung in `project.yml`.
Der Build kann Profile mit `-allowProvisioningUpdates` erneuern. Für den Ablauf zählt deshalb
`ExpirationDate` im tatsächlich eingebetteten Profil der jeweiligen App bzw. Erweiterung.
Das Profil lässt sich mit `security cms -D -i <Paket>/embedded.mobileprovision` auslesen.

## Belegerkennung (#126)

Atlas und Atlas Beta benötigen am Mac und auf dem iPhone für die optionale
[Cloud-Auswertung](GESUNDHEIT.md#scannen) Profile mit `com.apple.developer.private-cloud-compute`.
Beide Mac-Apps verwenden Hardened Runtime und bleiben ohne App-Sandbox. `AtlasIntelligence/` kapselt
den Zugriff auf PCC. `ATLAS_NOTES_OFFLINE=1` sperrt PCC auch bei eingeschaltetem Schalter.
Nur für die Beta erzeugt `ATLAS_LOCAL_SCAN=1` vor dem jeweiligen Beta-Befehl eine Variante
für die Handeingabe ohne PCC-Berechtigung und ohne Schalter. Das Skript entfernt den Schlüssel nur in einer temporären
Kopie. Bundle-ID, iCloud-Umgebung und Widget bleiben dabei gleich.

## Atlas Beta (iPhone und Mac)

Zweite Bauvariante derselben iPhone-App für sichere Prüfungen auf dem iPhone (#12); kein eigener Projektordner, kein doppelter Code. Build-Konfiguration `Beta` in `project.yml`:

| | Atlas | Atlas Beta |
|---|---|---|
| Bundle-ID | `…Atlas.iPhonePrototype` | `…Atlas.iPhonePrototype.beta` (Widgets `….beta.Widgets`) |
| Name, Icon | Atlas, `AppIcon` | Atlas Beta, `AppIconBeta` (orange, „BETA“; Erzeugung `script/beta-icon.swift`) |
| Daten | eigener App-Container | eigener App-Container, nie gemeinsam mit Atlas |
| App Group | `group.org.example.Atlas.gassi` | `group.org.example.Atlas.beta.gassi` (`AtlasPhoneBeta.entitlements`) |
| Abgleich | iCloud Production | iCloud Development (`AtlasPhoneBeta.entitlements`) |

```sh
./script/install_iphone.sh beta        # Atlas Beta auf dem iPhone bauen und installieren/aktualisieren (Daten bleiben)
./script/beta_daten.sh kopie           # aktuelle Daten von Atlas auf dem iPhone als Kopie in die Beta übernehmen
./script/beta_daten.sh leer            # Beta-Daten zurücksetzen
```

**Oberfläche:** Design D (#79) in `AtlasPhone/DesignD/` (`App/` Rahmen, Leiste, Router; `Heute/`, `Erfassen/`, `Gassi/`, `Bereiche/`, `Gesundheit/`, `Suche/`, `Einstellungen/`, `Routine/`), Papier-Bausteine in `AtlasPhone/Design/Papier/` ([GESTALTUNG.md](design/GESTALTUNG.md)); gilt für alle Konfigurationen. Die frühere Tab-Oberfläche liegt in Git (Tag `beta-vor-design-d`).

`beta_daten.sh` liest die fünf Datenbanken für Rosie, Gassi, Pflege, Privat und Gesundheit nur (`devicectl copy from`), erzeugt saubere Kopien (`VACUUM INTO`, `integrity_check`) unter `/private/tmp`, beendet die Beta und ersetzt deren ganzen Ordner `Application Support`. Nicht übernommen werden die Laufzeitdateien der Gassiaufzeichnung (`gassi.sqlite.runtime`) und Einstellungen wie Erinnerungen. `beta-datenstand.txt` im Beta-Ordner nennt Art und Zeit des letzten Befüllens. Das Installationsskript allein kopiert keine Daten aus der regulären App.

**Atlas Beta am Mac (#102):** `./script/build_and_run.sh --beta` baut die Konfiguration `Beta` als eigene App „Atlas Beta“ (`org.example.Atlas.Beta`, `Atlas/AtlasBeta.entitlements`) nach `build/Atlas Beta.app`. Sie legt ihre Daten unter `~/Library/Application Support/Atlas Beta/` ab (`Atlas/App/MacBeta.swift` setzt `ATLAS_TEST_STORE`, bevor ein Speicher geöffnet wird) und gleicht wie die iPhone-Beta über die iCloud-Entwicklungsumgebung ab. Mac-Beta und iPhone-Beta sehen also dieselben Testdaten.

**Getrennte Abgleichsprüfung:** Für einen neuen Probelauf keine vorhandene Entwicklungsumgebung löschen. Die Mac-Beta kann mit `ATLAS_TEST_STORE=/private/tmp/<probe>/atlas`, `ATLAS_BETA_CLOUD_TEST=1` (ohne erzwungenen Offline-Modus) und `ATLAS_BETA_CLOUD_ZONE=<neuer-eindeutiger-name>` über das Buildskript gestartet werden. Die Produktionsapp ignoriert die Zonenvariable. Alle Instanzen derselben Probe verwenden dieselbe Zone und getrennte lokale Ordner. Ohne den ausdrücklichen Beta-Prüfschalter bleibt ein übergebener Testspeicher offline. Ältere Beta-Binaries aus der Umsetzung ohne Revisionsprotokoll dürfen nicht gleichzeitig laufen.

`beta_daten.sh kopie` ersetzt den lokalen iPhone-Beta-Bestand einschließlich des bisherigen lokalen iCloud-Abbilds und seiner Kontodatei. Der Entwicklungsbestand in iCloud bleibt erhalten. Beim nächsten Abgleich wird die lokale Abbildung neu aufgebaut. Ein Zurücksetzen bestehender Beta-Daten erfordert eine eigene Sicherung und einen abgestimmten Neustart aller beteiligten Geräte.

## iCloud-Abgleich

Alle Bereiche gleichen über iCloud ab ([SYNC.md](SYNC.md)). Die Fachregeln liegen in `AtlasCloud/Rules/`. Container `iCloud.org.example.Atlas`, Umgebung über die Berechtigung `com.apple.developer.icloud-container-environment` (Atlas: Production, Beta: Development). Die Mac-App braucht dafür ein automatisch verwaltetes Profil (`CODE_SIGN_STYLE: Automatic`, Bauen mit `-allowProvisioningUpdates`).

- Prüfinstanzen mit `ATLAS_TEST_STORE` laufen standardmäßig mit `ATLAS_NOTES_OFFLINE=1` und berühren iCloud nicht; Online-Prüfungen nur in einer eigenen Beta-Zone.
- Abbildung des iCloud-Stands je Umgebung: `Application Support/Atlas iCloud/abgleich.sqlite` (Prüfkopie: `<ATLAS_TEST_STORE>.cloud.sqlite`). Sie enthält Migrations- und Wiederaufnahmestand; die zusätzliche Datei `.account` bindet den lokalen Bestand dauerhaft an das bisherige iCloud-Konto. Beides nicht als entbehrlichen Cache löschen.
- Tägliche Sicherung der aktiven Mac-Datenbanken nach `~/Projekte/Atlas-Backup/Mac-Datenbanken/<Datum>/` (30 Tage). `DailyBackup` prüft beim Start, Aktivieren und stündlich; fehlgeschlagene Kopien werden wiederholt. `DatabaseBackup` erzeugt lesbare SQLite-Snapshots und prüft deren Integrität, bevor der Tagesordner veröffentlicht wird. Die App muss für die Sicherung laufen; Time Machine muss den Zielordner tatsächlich einschließen. Abgleichsdatenbank und vorhandene Kontobindungsdatei mitgesichert. Beta und isolierte Prüfspeicher sind ausgeschlossen. Die alte Notizdatei bleibt unverändert erhalten und ist nicht mehr Teil der täglichen Sicherung.

```sh
ATLAS_NOTES_OFFLINE=1 swift test --filter AtlasCloudLogicTests   # Abgleich aller Bereiche, Konflikte, Transaktionen und Neustart
```

## Fachlogik prüfen

```sh
# In einer eigenen Shell mit einem leeren Prüfordner arbeiten.
export ATLAS_NOTES_OFFLINE=1
export ATLAS_TEST_STORE="$(mktemp -d /private/tmp/Atlas-Tests.XXXXXX)/atlas"
unset ATLAS_IMPORT_FIXTURE
swift test --filter 'SyncEngineTests|HealthDocumentReaderTests'
```

Die Abgleichstests aller fünf Bereiche nutzen eine gemeinsame lokale `FakeCloud`.
`HealthDocumentReaderTests` prüft künstliche PDF-Seiten, leere Rückseiten, Kamerabilder und ein gedrehtes Foto.
Ohne `ATLAS_IMPORT_FIXTURE` bleibt der optionale Importtest deaktiviert. Für Importtests nur künstliche
Exporte oder ausdrücklich freigegebene Prüfkopien unter `/private/tmp/` verwenden.

Pflege: `swift test --disable-sandbox --filter AtlasCareLogicTests`; Prüfdaten für die Bedienprüfung erzeugt `CARE_CHECK_SEED=/private/tmp/<Ordner>/pflege.sqlite swift test --disable-sandbox --filter CareCheckSeed` (nur unter `/private/tmp`); Mac-Prüfkopie liest sie als `<ATLAS_TEST_STORE>.pflege.sqlite`, der Simulator über `SIMCTL_CHILD_ATLAS_CARE_STORE`. Startargumente: Mac `-atlas-page pflege|gewicht`, iPhone `-sheet weigh`.

Privat: `swift test --disable-sandbox --filter AtlasPrivateLogicTests`; Prüfpfad `ATLAS_PRIVATE_STORE` (Mac auch `<ATLAS_TEST_STORE>.privat.sqlite`), Startargumente Mac `-atlas-page einnahmen|mein-gewicht`.

Erinnerungen: `swift test --disable-sandbox --filter "ReminderPlannerTests|DailyRemindersTests|RosieReminderCheckTests"`.


Gassi: `swift test --disable-sandbox --filter AtlasGassiLogicTests` ([GASSI.md](GASSI.md#prüfen)).

## Oberfläche prüfen

Einen eigenen Prüfspeicher vorbereiten und über das Startskript öffnen:

```sh
ATLAS_NOTES_OFFLINE=1 ATLAS_TEST_STORE="$(mktemp -d /private/tmp/Atlas-UI.XXXXXX)/feeding.json" ./script/build_and_run.sh --verify
```

Ein noch nicht vorhandener Pfad startet leer. Für historische Abläufe eine Kopie der Nutzerdatei verwenden; die Kopfzeile muss „Prüfkopie“ zeigen. Vorher/nachher Prüfsummen des Originals vergleichen. Anschließend Test-App beenden und `build/Atlas.app` regulär ohne Testvariable öffnen. Native Bedienung über Computer Use, nicht AppleScript. Shell-Sandboxfehler bei Xcode-Makros oder App-Start nicht als Codefehler deuten.

## Prüfwege und Sicherungen

- **Mac-Prüfinstanz:** `build/Atlas.app/Contents/MacOS/Atlas` mit `ATLAS_TEST_STORE` bzw. `ATLAS_{ROSIE,GASSI,CARE,PRIVATE,HEALTH,CLOUD}_STORE`
  auf Kopien unter `/private/tmp/` und `ATLAS_NOTES_OFFLINE=1`; Variablen am Prozess prüfen
  (`ps eww -p <pid> | tr ' ' '\n' | grep ATLAS_`). Kopien echter Datenbanken nur lesend: `sqlite3 -readonly … "VACUUM INTO '…'"`.
  Echte Dateien vorher/nachher per SHA-256 vergleichen. Prüfkopien danach löschen. `ATLAS_NOTES_OFFLINE=1` täuscht
  fehlendes Netz vor. `ATLAS_CLOUD_STORE` benennt eine eigene Abgleichsdatei. Bei einem gesetzten
  `ATLAS_*_STORE` unterbleibt bereits das Öffnen des iCloud-Zugangs. Ausgenommen sind nur der von der
  Mac-Beta selbst gesetzte Standardpfad und eine ausdrücklich aktivierte, separat benannte Beta-Prüfzone.
- **Simulator** (nur auf ausdrücklichen Wunsch): dieselben Variablen als `SIMCTL_CHILD_…`.
- **iPhone vor einem Update sichern:** je Datenbank
  `xcrun devicectl device copy from --device <UDID> --domain-type appDataContainer --domain-identifier org.example.Atlas.iPhonePrototype --source "Library/Application Support/<Bereich>/<datei>.sqlite" --destination local-data/backups/iPhone-vor-update-<Zeit>/`
  (Bereiche Rosie, Gassi, Pflege, Privat, Gesundheit), danach `pragma integrity_check` und `SHA256SUMS`. Absturzberichte:
  `xcrun devicectl device info files --device <UDID> --domain-type systemCrashLogs`.
- Nach größeren Arbeiten nur die selbst erzeugten temporären Build- und Testordner unter `/private/tmp/` entfernen. Zuvor laufende Builds und fremde Änderungen prüfen. In `build/` können neben den Apps Exporte liegen. `local-data/` immer erhalten.

## MCP-Server

Lokaler, rein lesender MCP-Server in der Mac-App (Issues #88, #121), damit KI-Programme am Mac (z. B. T3 Code, Claude Code, Codex) Atlas-Daten abfragen können. Quelle `AtlasMCP/`, Transport Streamable HTTP (Protokollversionen `2025-11-25`, `2025-06-18`, `2025-03-26`, JSON-Antworten inkl. `structuredContent` und `readOnlyHint`-Annotations).

- **Bedienung:** Einstellungen → KI-Zugriff zeigt Schalter, Status, Adresse, **Verbindung testen**, **Autorisierte Clients** und Zugriffsprotokoll. Neue Clients erhalten jeweils einen eigenen Schlüssel (einmalig angezeigt) mit kopierbaren Vorlagen für T3 Code, Claude Code, Codex und allgemeines JSON. Jeder Client lässt sich einzeln pausieren, umbenennen, auf einzelne Bereiche begrenzen oder widerrufen. Atlas muss für Abfragen laufen; ist der Port belegt, versucht der Server es alle 5 Sekunden erneut.
- **Erreichbarkeit:** lokal über IPv4 (`127.0.0.1:47821/mcp`) und IPv6 (`[::1]:47821/mcp`, damit `localhost` auf macOS zuverlässig verbindet), nicht von anderen Geräten. `Host` und `Origin` werden vor jedem Routing geprüft (DNS-Rebinding-/Browser-Schutz). Unterstützt auch `Transfer-Encoding: chunked` und gefaltete Listen-Header nach RFC 9110.
- **Ordner:** `~/Library/Application Support/Atlas MCP/`, nur für den Benutzer lesbar: `clients.json` (nur SHA-256-Hashes der Schlüssel, nie Klartext; ein vorhandener Alt-Schlüssel `zugang` wird einmalig als „Bisheriger Zugang“ ohne Gesundheit übernommen), Schalter (`ausgeschaltet`), Protokoll (`zugriffe.jsonl`). Das Protokoll hält Client, Werkzeug, Parameter, Dauer und Ergebnis fest sowie Anfragen ohne gültigen Schlüssel (höchstens eine je Minute), keine Antworten. Lässt es sich nicht schreiben, gibt der Server keine Daten heraus. Nach dem Ausschalten, Pausieren oder Widerrufen gehen auch laufende Abfragen nicht mehr hinaus.
- **Werkzeuge (12, alle rein lesend):** `atlas_ueberblick`, `atlas_heute`, `atlas_suche`, `gassi_letzte_runde`, `gassi_runden`, `rosie_fuetterung`, `rosie_medikamente`, `rosie_pflege`, `rosie_gewicht`, `privat`, `gesundheit_ueberblick`, `gesundheit_rechnungen`. Bereichsübergreifende Werkzeuge (`atlas_ueberblick`, `atlas_heute`, `atlas_suche`) filtern strikt nach den freigegebenen Bereichen des jeweiligen Clients. Gesundheit ist bei neuen Clients standardmäßig aus und lässt sich je Client zuschalten.
- **Fachlogik:** über die Kerne: Futtertag 04:00, maßgeblicher Plan inkl. Futtersorten und Wasser, aktive Gassidauer inkl. markierter Pausen (`restMarks`) und Wetter, Strecke aus der Route, Fälligkeit der Pflege, gerätelokale Privat-Routinen sowie abgeleitete Erstattungsstände, Aufgaben und Beitragsrückerstattung aus `HealthLedger`.
- **Nur lesend:** `<Bereich>Database.openReadOnly` (alle fünf Bereiche inkl. `HealthDatabase`) öffnet je Abfrage mit SQLite-Lesemodus, migriert nicht, legt keine Datei an und lehnt ein älteres Schema ab (`GassiReadOnlyTests`, `HealthReadOnlyTests`). Schreibende Werkzeuge bräuchten Carlos' Freigabe.
- **Stand:** Die Daten sind so aktuell wie die Mac-App (`stand` = letzte Änderung der Datei); iPhone-Einträge erst nach deren Abgleich. Privat-Routinen sind Mac-lokal.
- **Prüfen an Kopien:** Mit `ATLAS_TEST_STORE` (auch Atlas Beta), einem `ATLAS_<Bereich>_STORE` oder `ATLAS_MCP_DIR` gilt die App als Prüfinstanz: eigener Ordner (`<Speicher>-mcp`), Port 47822 (`ATLAS_MCP_PORT`), eigene `clients.json`, und der Server startet erst nach dem Einschalten von Hand. Bereiche ohne eigenen Prüfspeicher antworten dann mit „nicht gefunden“, nie mit echten Daten.

## Quellen und Werkzeuge

- Globale Skills: `swiftui-specialist` und `swiftui-whats-new-27` aus Xcode 27; `swiftui-expert-skill` aus [AvdLee/SwiftUI-Agent-Skill](https://github.com/AvdLee/SwiftUI-Agent-Skill). Kein Bestandteil der App, keine erneute Installation nötig.
- **Xcode-MCP** (#81): `claude mcp add -s user --transport stdio xcode -- xcrun mcpbridge`. Xcode muss laufen; Freigaben für Agent und Ordner (`~/Projekte/Atlas`) sind erteilt. `RenderPreview` rendert `#Preview`-Blöcke als Bild (nur Dummy-Daten, erste Vorlage in `AtlasCare/Display/WeightChart.swift`). Bei iOS kann das einen Simulator starten und erfordert auf Carlos’ Mac einen ausdrücklichen Auftrag. Xcode-eigene Skills: `xcrun mcpbridge run-agent skills export --output-dir <Ordner>`.
- [Apple SwiftUI](https://developer.apple.com/documentation/swiftui), [Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines) und installierte SDKs sind die technischen Referenzen. Versionsabhängige Aussagen frisch prüfen.
