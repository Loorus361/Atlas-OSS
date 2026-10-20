# Entwicklung

Stand: 27. September 2026. Native SwiftUI-Apps; einzige zusätzliche Bibliotheken sind GRDB und supabase-swift für die Notizen (Versionen fest in `project.yml`). Xcode 27.0 / 27A266a, Deployment Target macOS 27 und iOS 27 für alle Ziele (App, iPhone, Widget-Extension) und das Swift-Paket (`swift-tools-version: 6.4`); keine Weichen für ältere Systeme. Swift 6 mit strikter Nebenläufigkeitsprüfung. Das Swift-Paket baut dieselbe Fachlogik für Tests, keine zweite App.

## Aufbau

`AtlasCloud/` enthält `Logic/` (Daten-/Schreibvertrag), `Rules/` (Fachregeln), `Storage/` (Mirror, Transaktionen und Erstimport) und `Sync/` (CloudKit, Konto, Push-Signal). `AtlasNotes/Sync/SyncEngine` koordiniert alle Bereiche über `SyncBackend`; der Serverweg bleibt bis zur Produktivumstellung erhalten.

| Ort unter `Atlas/` | Verantwortung |
| --- | --- |
| `App/` | Hauptfenster, Einstellungsfenster, Menübefehle, allgemeiner Rahmen (`NavigationSplitView`), Seitenleiste mit Bereichswechsel und Navigation |
| `Features/Rosie/` | Zusammenstellung von Übersicht und Rosie-Seiten; Platzhalter ohne Beispieldaten |
| `Features/Feeding/` | Futterkarte, Plan, Tagesverlauf, Korrektur, Daten-/Sicherungsoberfläche |
| `Features/Medications/` | Einnahmezeiten, Bestätigung, Einzelgabe und Korrektur |
| `Design/` | Farben mit Hell/Dunkel-Varianten, Flächen, native Schaltflächen, Formularvorlage für Bearbeitungsfenster, Kalender, Uhrzeiteingabe und Anzeigeformatierung; Akzentfarbe im Asset-Katalog |
| `State/` | Nutzeraktionen und Speichern; Medikamentenaktionen erweitern aktuell `FeedingWorkspace` |
| `Infrastructure/` | Repository, SQLite-Anschluss an die Rosie-Datenbank (Standard), JSON-Dateiadapter (Sicherungen, alte Datei) und Web-Import |
| `Assets.xcassets/` | Verwendetes App-Icon; Master und Herkunft unter [design/](design/APP-ICON.md) |
| `Features/Notes/` | Mac-Seiten „Notizen“ und „Zuletzt gelöscht“, Konfliktvergleich, Abgleichsanzeige |

Gemeinsam mit dem iPhone: `AtlasNotes/` (`Logic/` Regeln ohne Abhängigkeiten, `Storage/` GRDB, `Sync/` Server und Abgleich, `State/` Modell für die Oberfläche). iPhone-Oberfläche der Notizen unter `AtlasPhone/Notes/UI/`. `AtlasRosie/Logic/`: Fachmodelle, Gramm-/Energieberechnung, Planentwurf, Datum und Uhrzeit, Tagesberechnung aus Einzeleinträgen und Doppeleintragserkennung; `AtlasRosie/Storage/`: lokale Rosie-Datenbank (GRDB) mit Abgleichsvermerken. `RosieEdits.swift` enthält die Einzelerfassungen des iPhones. `AtlasGassi/`: Gassi-Kern mit `Logic/`, `Storage/`, `Sync/` und `Display/` (Anzeigeformate); iPhone-Oberfläche und Laufzeit (GPS, Live Activity) unter `AtlasPhone/Gassi/`, nur lesende Mac-Anzeige unter `Atlas/Features/Gassi/`, Extension `AtlasPhoneWidgets/` ([GASSI.md](GASSI.md)). `AtlasCare/`: Pflege- und Gewichtskern mit `Logic/`, `Storage/`, `State/` (`CareModel` für beide Apps), `Sync/` und `Display/` (Anzeigeformate, gemeinsame Gewichtskurve); Oberfläche unter `AtlasPhone/Care/` und `Atlas/Features/Care/` ([PFLEGE-UND-GEWICHT.md](PFLEGE-UND-GEWICHT.md)). `AtlasPrivate/`: Kern des Bereichs Privat (Einnahmen-Tracker, eigenes Gewicht) mit `Logic/`, `Storage/`, `State/` (`PrivateModel`), `Sync/` und `Display/`; Oberfläche unter `Atlas/Features/Private/` und `AtlasPhone/Private/`, Gewichtskurve über den gemeinsamen Baustein `WeightCurve` ([PRIVAT.md](PRIVAT.md)). `AtlasRhythm/`: gemeinsamer Rhythmus und Fälligkeit für Pflege und Privat (im Logikpaket eigenes Ziel `AtlasRhythmLogic`, in den Apps Teil des App-Moduls). `AtlasReminders/`: gemeinsamer Erinnerungskern (`Logic/`, `Storage/`) und Zustellung über `UNUserNotificationCenter` (`Delivery/`), nur in der iPhone-App ([ERINNERUNGEN.md](ERINNERUNGEN.md)). Von beiden Apps kompiliert ([Plan](FUETTERUNG-ABGLEICH.md)); iPhone-Oberfläche unter `AtlasPhone/Rosie/` (Modell `RosieModel`, Heute/Rosie, Fütterungsblätter) und `AtlasPhone/History/` (Verlauf).

App-Rahmen und Seitenleiste besitzen keine Demo-Datensätze. Fütterung und Medikamente haben eigene Datensätze in der gemeinsamen Rosie-Datenbank; jeder weitere Bereich (Gassi, Pflege, Notizen, Privat) hat einen eigenen Kern mit eigener Datenbank und nimmt am gemeinsamen Abgleich teil.

## Bauen und starten

Linux-/Cloud-Arbeit: [Einrichtung und isolierte Prüfungen](CLOUD.md) mit `script/cloud_setup.sh` und
`script/cloud_check.sh`; App-Builds bleiben auf dem Mac.

```sh
./script/build_and_run.sh              # bauen, vorhandene App beenden, bereitstellen, starten
./script/build_and_run.sh --build-only # bauen und bereitstellen, kein Start
./script/build_and_run.sh --verify     # zusätzlich laufenden Prozess prüfen
```

Voraussetzungen: Xcode, Swift und XcodeGen. `project.yml` erzeugt `Atlas.xcodeproj`, Scheme `Atlas`. Die Bundle-ID bleibt historisch `org.example.Atlas.Layouts`, weil Speicherort und Systemzuordnung daran hängen. Das Skript baut nach `/private/tmp/Atlas-build-Debug` bzw. `Atlas-build-Beta`, stellt `build/Atlas.app` bereit und schreibt `/private/tmp/Atlas-build.log`. Signiert mit dem Entwicklerzertifikat des Teams (`Apple Development`, Team `YOUR_TEAM`, automatisch verwaltetes iCloud-Profil), damit die Signatur über Builds gleich bleibt und der Schlüsselbund nicht nach jedem Build fragt; ohne Zertifikat (z. B. Agent ohne Schlüsselbund) baut das Skript unsigniert. **Keine App-Sandbox:** Die echten Daten liegen unter `~/Library/Application Support/<Bereich>/`; im Sandbox-Container liegt nur ein veralteter Stand, den eine Sandbox still öffnen würde (Prüfung: `codesign -d --entitlements - build/Atlas.app` zeigt keine `com.apple.security.app-sandbox`-Berechtigung). Keine Notarisierung, nur für diesen Mac. Die vorhandene Codex-Run-Aktion verweist auf dieses Skript.

## iPhone-App

```sh
./script/run_iphone_prototype.sh                      # bauen, im iPhone-17-Simulator installieren und starten
./script/run_iphone_prototype.sh -tab rosie -sheet feed   # mit Startargumenten für Prüfansichten
```

Ziel und Scheme `AtlasPhone` in `project.yml`, iOS 27, Quellen in `AtlasPhone/`. Build nach `/private/tmp/AtlasPhone-build`, Protokoll `/private/tmp/AtlasPhone-build.log`. Einziger Simulator ist iPhone 17 mit iOS 27 (einzige installierte Laufzeit); `ATLAS_SIMULATOR` bleibt nur als technische Möglichkeit. Unter Xcode 27 gibt es kein eigenständiges Simulator-Fenster mehr; Anzeige über Xcode bzw. Device Hub. Startargumente stehen oben in der Quelldatei. Notizen, Fütterung und Medikamente werden lokal gespeichert und über den Server abgeglichen (eigene Datenbanken im App-Container, `Application Support/Rosie/rosie.sqlite`).

Auf Carlos' iPhone: `./script/install_iphone.sh` (Gerätebuild mit automatischer Signierung, datenerhaltendes Update über `devicectl`) oder in Xcode Scheme `AtlasPhone` und das Gerät wählen, Run. Die App enthält die Widget-Extension `AtlasPhoneWidgets` (Bundle `…iPhonePrototype.Widgets`) und die App Group `group.org.example.Atlas.gassi`. Signierung automatisch mit dem Team aus `project.yml` (nicht nur in Xcode einstellen, sonst überschreibt XcodeGen es). Seit 16. Oktober 2026 bezahlter Entwickler-Account (gleiche Team-ID, daher keine Neuinstallation): Profile gelten ein Jahr und werden beim Bauen mit `-allowProvisioningUpdates` erneuert; die installierte App läuft bis zum Ablauf ihres eingebetteten Profils (prüfen: `security cms -D -i <App>/embedded.mobileprovision`, Feld `ExpirationDate`). Alte 7-Tage-Profile des persönlichen Teams liegen in `local-data/backups/provisioning-persoenliches-team-20261016/`. iPhone mit iOS 27 und aktivem Entwicklermodus am 25. September geprüft.

## Atlas Beta (iPhone und Mac)

Am 16. Oktober 2026 aus den tatsächlich eingebetteten Profilen gelesen (`ExpirationDate`, UTC):

| Profil | Ablauf |
|---|---|
| Atlas iPhone | 16.10.2027, 12:53:25 UTC |
| Atlas Widgets | 16.10.2027, 12:53:27 UTC |
| Atlas Beta | 16.10.2027, 12:51:08 UTC |
| Atlas Beta Widgets | 16.10.2027, 12:51:10 UTC |

Diese Daten gelten für diese Profile; nach einer Erneuerung das eingebettete Profil erneut auslesen.

Zweite Bauvariante derselben iPhone-App für sichere Prüfungen auf iPhone (#12); kein eigener Projektordner, kein doppelter Code. Build-Konfiguration `Beta` in `project.yml`:

| | Atlas | Atlas Beta |
|---|---|---|
| Bundle-ID | `…Atlas.iPhonePrototype` | `…Atlas.iPhonePrototype.beta` (Widgets `….beta.Widgets`) |
| Name, Icon | Atlas, `AppIcon` | Atlas Beta, `AppIconBeta` (orange, „BETA“; Erzeugung `script/beta-icon.swift`) |
| Daten | eigener App-Container | eigener App-Container, nie gemeinsam mit Atlas |
| App Group | `group.org.example.Atlas.gassi` | `group.org.example.Atlas.beta.gassi` (`AtlasPhoneBeta.entitlements`) |
| Abgleich | bis zur Umstellung eigener Server, danach iCloud-Produktionsumgebung | iCloud-Entwicklungsumgebung (`config/AtlasBeta.xcconfig`, `AtlasPhoneBeta.entitlements`), nie der Server |

```sh
./script/install_iphone.sh beta        # Atlas Beta auf iPhone bauen und installieren/aktualisieren (Daten bleiben)
./script/beta_daten.sh kopie           # aktuelle Daten von Atlas auf iPhone als Kopie in die Beta übernehmen
./script/beta_daten.sh leer            # Beta-Daten zurücksetzen
```

**Oberfläche:** Design D (#79) in `AtlasPhone/DesignD/` (`App/` Rahmen, Leiste, Router; `Heute/`, `Erfassen/`, `Gassi/`, `Bereiche/`, `Suche/`, `Einstellungen/`, `Routine/`), Papier-Bausteine in `AtlasPhone/Design/Papier/` ([GESTALTUNG.md](design/GESTALTUNG.md)); gilt für alle Konfigurationen. Die frühere Tab-Oberfläche liegt in Git (Tag `beta-vor-design-d`).

`beta_daten.sh` liest Atlas nur (`devicectl copy from`), erzeugt saubere Kopien (`VACUUM INTO`, `integrity_check`) unter `/private/tmp`, beendet die Beta und ersetzt deren ganzen Ordner `Application Support`. Nicht übernommen: laufende Gassirunde (`gassi.sqlite.runtime`) und Einstellungen wie Erinnerungen. `beta-datenstand.txt` im Beta-Ordner nennt Art und Zeit des letzten Befüllens. Die Beta hat wie Atlas Profile mit einem Jahr Laufzeit.

**Atlas Beta am Mac (#102):** `./script/build_and_run.sh --beta` baut die Konfiguration `Beta` als eigene App „Atlas Beta“ (`org.example.Atlas.Beta`, `Atlas/AtlasBeta.entitlements`) nach `build/Atlas Beta.app`. Sie legt ihre Daten unter `~/Library/Application Support/Atlas Beta/` ab (`Atlas/App/MacBeta.swift` setzt `ATLAS_TEST_STORE`, bevor ein Speicher geöffnet wird) und gleicht wie die iPhone-Beta über die iCloud-Entwicklungsumgebung ab. Mac-Beta und iPhone-Beta sehen also dieselben Testdaten.

**Getrennte Abgleichsprüfung:** Für einen neuen Probelauf keine vorhandene Entwicklungsumgebung löschen. Die Mac-Beta kann mit `ATLAS_TEST_STORE=/private/tmp/<probe>/atlas`, `ATLAS_BETA_CLOUD_TEST=1` und `ATLAS_BETA_CLOUD_ZONE=<neuer-eindeutiger-name>` über das Buildskript gestartet werden. Die Produktionsapp ignoriert die Zonenvariable. Alle Instanzen derselben Probe verwenden dieselbe Zone und getrennte lokale Ordner. Ohne den ausdrücklichen Beta-Prüfschalter bleibt ein übergebener Testspeicher offline. Ältere Beta-Binaries aus der Umsetzung ohne Revisionsprotokoll dürfen nicht gleichzeitig laufen.

`beta_daten.sh kopie` ersetzt nur den iPhone-Beta-Bestand; vorhandene iCloud-Daten und Kontobindung werden dadurch nicht zurückgesetzt. Ein Zurücksetzen bestehender Beta-Daten erfordert eine eigene Sicherung und einen abgestimmten Neustart aller beteiligten Geräte.

## iCloud-Abgleich

Mit #102 können alle Bereiche über iCloud abgleichen; die reguläre App bleibt bis zur gesonderten Umstellung beim Server (Aufbau und Regeln: [SYNC.md](SYNC.md#icloud-abgleich-issue-102)). Gegenstelle laut Build-Einstellung `ATLAS_SYNC_BACKEND` (`icloud` oder `server`; Atlas: `config/AtlasServer.xcconfig`, Beta: `config/AtlasBeta.xcconfig`). Container `iCloud.org.example.Atlas`, Umgebung über die Berechtigung `com.apple.developer.icloud-container-environment` (Atlas: Production, Beta: Development). Die Mac-App braucht dafür ein automatisch verwaltetes Profil (`CODE_SIGN_STYLE: Automatic`, Bauen mit `-allowProvisioningUpdates`).

- Prüfinstanzen mit `ATLAS_TEST_STORE` laufen weiterhin mit `ATLAS_NOTES_OFFLINE=1` und berühren iCloud nicht; Abgleichsprüfungen nur mit der Beta.
- Abbildung des iCloud-Stands je Umgebung: `Application Support/Atlas iCloud/abgleich.sqlite` (Prüfkopie: `<ATLAS_TEST_STORE>.cloud.sqlite`). Sie enthält Migrations- und Wiederaufnahmestand; die zusätzliche Datei `.account` bindet den lokalen Bestand dauerhaft an das bisherige iCloud-Konto. Beides nicht als entbehrlichen Cache löschen.
- Tägliche Sicherung der Mac-Datenbanken nach `~/Projekte/Atlas-Backup/Mac-Datenbanken/<Datum>/` (30 Tage). `DailyBackup` prüft beim Start, Aktivieren und stündlich; fehlgeschlagene Kopien werden wiederholt. `DatabaseBackup` erzeugt lesbare SQLite-Snapshots und prüft deren Integrität, bevor der Tagesordner veröffentlicht wird. Die App muss für die Sicherung laufen; Time Machine muss den Zielordner tatsächlich einschließen. Bei iCloud-Betrieb werden Abgleichsdatenbank und vorhandene Kontobindungsdatei mitgesichert. Beta und isolierte Prüfspeicher sind ausgeschlossen.

```sh
swift test --filter AtlasCloudLogicTests   # Nachbildung der Serverfunktionen, Konflikte, Signaturen gegen die SQL-Migrationen
```

### Bedienprüfung vor der echten Umstellung

Die Liveprobe verwendet ausschließlich erfundene Daten in einer eigenen Development-Zone. Start über
`ATLAS_TEST_STORE=<Präfix> ATLAS_BETA_CLOUD_TEST=1 ATLAS_BETA_CLOUD_ZONE=<Testzone> ./script/build_and_run.sh --beta`.
Die Testzone ist nur in der Mac-Beta umschaltbar; reguläres Atlas ignoriert diese Variable.

Auf Mac und iPhone vor Freigabe prüfen: Notiz anlegen → auf dem zweiten Gerät bearbeiten → auf dem ersten Gerät
löschen und wiederherstellen; eine Änderung ohne Netz erfassen und nach Rückkehr abgleichen. Anschließend je
Bereich einen Eintrag vergleichen, einschließlich abgeschlossener Fütterung, Medikamentengabe, Gassi-Route,
Pflege, privater Routine und Gesundheitsbeleg. Eine Beta mit vorhandenen echten Kopien darf erst nach konkreter
Freigabe dieses Bestands und der iCloud-Zielumgebung online starten. Die historische Kopierfreigabe ersetzt diese
Uploadfreigabe nicht. Produktionsschema und Serverabschaltung gehören zur gesonderten Umstellung.

## Notizen-Abgleich über den Server (bis zur Umstellung)

Serverzugang in `config/AtlasServer.local.xcconfig` (nicht in Git), gelesen von beiden Apps:

```
ATLAS_SERVER_HOST = atlas.example.invalid
ATLAS_ANON_KEY = <Inhalt von /home/carlos/atlas-pilot/anon.key auf example-host>
```

Der anon-Schlüssel ist öffentlich-vorgesehen (Rolle `anon`), trotzdem nicht in Git. Ohne Datei bleiben Notizen lokal („Nur lokal“). Lokale Notizdatenbank: `Application Support/Notes/notes.sqlite`; mit `ATLAS_TEST_STORE` liegt sie neben der Prüfdatei, `ATLAS_NOTES_STORE` setzt einen eigenen Pfad. `ATLAS_NOTES_OFFLINE=1` täuscht fehlendes Netz vor (Offline- und Konflikttests; im Simulator als `SIMCTL_CHILD_ATLAS_NOTES_OFFLINE=1`). Serverstand lesend prüfen: `psql` auf example-host mit `~/atlas-pilot/pgpass`.

```sh
swift test --filter AtlasNotesLogicTests   # Abgleichs-, Konflikt- und Papierkorbregeln
```

## Fachlogik prüfen

```sh
CLANG_MODULE_CACHE_PATH=/private/tmp/AtlasModuleCache \
ATLAS_IMPORT_FIXTURE="$PWD/local-data/imports/rosies-tagebuch-2026-09-22.json" \
swift test --disable-sandbox --scratch-path /private/tmp/AtlasLogic-tests
```

Ohne `ATLAS_IMPORT_FIXTURE` wird der echte Importfall ausgelassen. Übrige Tests nutzen isolierte temporäre Daten. Geprüft werden insbesondere Vorschläge/manuelle Fixierungen, abgeschlossene Snapshots, Planänderungen, Fehler beim Schreiben, Import/Wiederherstellung, Schemawechsel, Medikamentenkorrekturen sowie Kalender-/Uhrzeitgrenzen. Die zwei Tests ausschließlich für entfernte Termin-/Versicherungsstudien entfallen.

Pflege: `swift test --disable-sandbox --filter AtlasCareLogicTests`; Prüfdaten für die Bedienprüfung erzeugt `CARE_CHECK_SEED=/private/tmp/<Ordner>/pflege.sqlite swift test --disable-sandbox --filter CareCheckSeed` (nur unter `/private/tmp`); Mac-Prüfkopie liest sie als `<ATLAS_TEST_STORE>.pflege.sqlite`, der Simulator über `SIMCTL_CHILD_ATLAS_CARE_STORE`. Startargumente: Mac `-atlas-page pflege|gewicht`, iPhone `-sheet weigh`.

Privat: `swift test --disable-sandbox --filter AtlasPrivateLogicTests`; Prüfpfad `ATLAS_PRIVATE_STORE` (Mac auch `<ATLAS_TEST_STORE>.privat.sqlite`), Startargumente Mac `-atlas-page einnahmen|mein-gewicht`.

Erinnerungen: `swift test --disable-sandbox --filter "ReminderPlannerTests|DailyRemindersTests|RosieReminderCheckTests"`.

Gassi: `swift test --disable-sandbox --filter AtlasGassiLogicTests` (Vertragstest mit echten Serverzeilen und Simulator-Prüfweg in [GASSI.md](GASSI.md#prüfen)); Übernahmeskript: `python3 -m unittest` in `script/gassi-import/`.

## Oberfläche prüfen

Eine separate Prüfdatei vorbereiten, dann über denselben Startweg öffnen:

```sh
ATLAS_TEST_STORE=/private/tmp/atlas-ui-check/feeding.json ./script/build_and_run.sh --verify
```

Ein noch nicht vorhandener Pfad startet leer. Für historische Abläufe eine Kopie der Nutzerdatei verwenden; die Kopfzeile muss „Prüfkopie“ zeigen. Vorher/nachher Prüfsummen des Originals vergleichen. Anschließend Test-App beenden und `build/Atlas.app` regulär ohne Testvariable öffnen. Native Bedienung über Computer Use, nicht AppleScript. Shell-Sandboxfehler bei Xcode-Makros oder App-Start nicht als Codefehler deuten.

## Prüfwege und Sicherungen

- **Mac-Prüfinstanz:** `build/Atlas.app/Contents/MacOS/Atlas` mit `ATLAS_TEST_STORE` bzw. `ATLAS_{ROSIE,NOTES,GASSI,CARE,PRIVATE}_STORE`
  auf Kopien unter `/private/tmp/` und `ATLAS_NOTES_OFFLINE=1`; Variablen am Prozess prüfen
  (`ps eww -p <pid> | tr ' ' '\n' | grep ATLAS_`). Kopien echter Datenbanken nur lesend: `sqlite3 -readonly … "VACUUM INTO '…'"`.
  Echte Dateien vorher/nachher per SHA-256 vergleichen. Prüfkopien danach löschen.
- **Simulator:** dieselben Variablen als `SIMCTL_CHILD_…`. `simctl install/launch` mit Wächter aufrufen (Hintergrundprozess,
  nach 60–90 s abbrechen); hängt er, nicht lange weiterversuchen (Stand 6. Oktober: unzuverlässig, siehe #12).
- **iPhone vor einem Update sichern:** je Datenbank
  `xcrun devicectl device copy from --device <UDID> --domain-type appDataContainer --domain-identifier org.example.Atlas.iPhonePrototype --source "Library/Application Support/<Bereich>/<datei>.sqlite" --destination local-data/backups/iPhone-vor-update-<Zeit>/`
  (Bereiche Rosie, Gassi, Notes, Pflege, Privat), danach `pragma integrity_check` und `SHA256SUMS`. Absturzberichte:
  `xcrun devicectl device info files --device <UDID> --domain-type systemCrashLogs`.
- **Servermigration:** nur nach Carlos' Freigabe. Vorher `pg_dump -Fc` nach `~/atlas-maintenance-backups/vor-<thema>-<Zeit>/`
  (mit `SHA256SUMS`), Migration in einer aus diesem Dump wiederhergestellten Prüfdatenbank testen, dann live einspielen,
  Zeilenzahlen aller bestehenden Tabellen vor/nach vergleichen und das zugehörige `verify-*.py --cleanup` ausführen.
- **Serversicherung auf dem Mac:** `~/Projekte/Atlas-Backup/` (Stand in `Stand.txt`), Dienst und Probe in
  [VPS-STAND.md](VPS-STAND.md#sicherung-auf-dem-mac).
- Nach größeren Runden Build-Ordner (`/private/tmp/Atlas*-build`, `AtlasLogic-tests*`) löschen; die Platte ist knapp.

## MCP-Server für Claude

Lokaler, rein lesender MCP-Server (Issue #88), damit Claude am Mac
Atlas-Daten abfragen kann. Quelle `script/atlas-mcp/` (Paketziel `AtlasMCP`), Einrichtung mit
`./script/install_atlas_mcp.sh`: baut, legt `~/.local/bin/atlas-mcp` ab und meldet ihn einmalig als `atlas` in
Claude Code an (Bereich „user“, alle Projekte). Nach Änderungen am Server das Skript erneut ausführen.

- **Werkzeuge:** `atlas_ueberblick`, `gassi_letzte_runde`, `gassi_runden`, `rosie_fuetterung`, `rosie_medikamente`,
  `rosie_pflege`, `rosie_gewicht`, `privat`, `notizen` (Suche Text oder `#Tag`). Zeiträume über `tage` (letzte n Tage
  einschließlich heute) oder `von`/`bis`. Feste Abfragen statt freiem SQL.
- **Fachlogik:** über die Kerne (`@testable import`, deshalb nur Debug-Build): Futtertag 04:00, maßgeblicher Plan,
  aktive Gassidauer, Strecke aus der Route, Fälligkeit der Pflege, Notizsuche wie in der App.
- **Nur lesend:** `<Bereich>Database.openReadOnly` öffnet je Abfrage mit SQLite-Lesemodus, migriert nicht, legt keine
  Datei an und lehnt ein älteres Schema ab (Tests in `GassiReadOnlyTests`). Schreibende Werkzeuge bräuchten Carlos'
  Freigabe.
- **Stand:** Die Daten sind so aktuell wie die Mac-App (`stand` = letzte Änderung der Datei); iPhone-Einträge erst nach
  deren Abgleich. Gerätelokale Einstellungen (Richtzeiten, Routinen) fehlen.
- **Prüfen an Kopien:** `ATLAS_ROSIE_STORE`, `ATLAS_GASSI_STORE`, `ATLAS_CARE_STORE`, `ATLAS_PRIVATE_STORE`,
  `ATLAS_NOTES_STORE` auf Kopien in `/private/tmp/` setzen (z. B. `claude mcp add … -e ATLAS_GASSI_STORE=…`).

## Quellen und Werkzeuge

- Globale Skills: `swiftui-specialist` und `swiftui-whats-new-27` aus Xcode 27; `swiftui-expert-skill` aus [AvdLee/SwiftUI-Agent-Skill](https://github.com/AvdLee/SwiftUI-Agent-Skill). Kein Bestandteil der App, keine erneute Installation nötig.
- macOS-Build-/UI-Skills bei Bedarf verwenden. Einziger Simulator: iPhone 17 mit iOS 27.
- **Xcode-MCP** (#81): `claude mcp add -s user --transport stdio xcode -- xcrun mcpbridge`. Xcode muss laufen; Freigaben für Agent und Ordner (`~/Projekte/Atlas`) sind erteilt. `RenderPreview` rendert `#Preview`-Blöcke als Bild (nur Dummy-Daten, erste Vorlage in `AtlasCare/Display/WeightChart.swift`). Durchklicken im Simulator (`DeviceInteraction*`, Xcode-Skill `device-interaction`) scheitert derzeit an der Simulator-Verbindung. Xcode-eigene Skills: `xcrun mcpbridge run-agent skills export --output-dir <Ordner>`.
- [Apple SwiftUI](https://developer.apple.com/documentation/swiftui), [Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines) und installierte SDKs sind die technischen Referenzen. Versionsabhängige Aussagen frisch prüfen.
- Quellen der Futterübernahme stehen in [Daten und Fachlogik](DATEN-UND-FACHLOGIK.md), Server-/Sync-Quellen in [SYNC.md](SYNC.md). Frühere Linksammlungen und Sitzungsverläufe sind über Git auffindbar.
