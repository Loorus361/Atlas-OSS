# Entwicklung

Native SwiftUI-Apps; einzige zusätzliche Bibliothek ist GRDB, Version fest in `project.yml`. Xcode 27, Deployment Target macOS 27 und iOS 27 für alle Ziele (App, iPhone, Widget-Extension) und das Swift-Paket (`swift-tools-version: 6.4`); keine Weichen für ältere Systeme. Swift 6 mit strikter Nebenläufigkeitsprüfung. Das Swift-Paket baut dieselbe Fachlogik für Tests, keine zweite App.

## Aufbau

`AtlasCloud/` enthält `Logic/` (Datenvertrag und Konflikthinweise), `Rules/` (Fachregeln), `Storage/` (Mirror, Transaktionen und Erstimport), `Sync/` (CloudKit, Konto, Push-Signal) und `UI/` (gemeinsame Anzeige der Konflikthinweise). `AtlasCloud/Sync/SyncEngine` koordiniert alle Bereiche über `SyncBackend`.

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

Gemeinsam mit dem iPhone: `AtlasRosie/Logic/`: Fachmodelle, Gramm-/Energieberechnung, Planentwurf, Datum und Uhrzeit, Tagesberechnung aus Einzeleinträgen und Doppeleintragserkennung; `AtlasRosie/Storage/`: lokale Rosie-Datenbank (GRDB) mit Abgleichsvermerken. `RosieEdits.swift` enthält die Einzelerfassungen des iPhones. `AtlasGassi/`: Gassi-Kern mit `Logic/`, `Storage/`, `Sync/` und `Display/` (Anzeigeformate); iPhone-Oberfläche und Laufzeit (GPS, Live Activity) unter `AtlasPhone/Gassi/`, nur lesende Mac-Anzeige unter `Atlas/Features/Gassi/`, Extension `AtlasPhoneWidgets/` ([GASSI.md](GASSI.md)). `AtlasCare/`: Pflege- und Gewichtskern mit `Logic/`, `Storage/`, `State/` (`CareModel` für beide Apps), `Sync/` und `Display/` (Anzeigeformate, gemeinsame Gewichtskurve); Oberfläche unter `AtlasPhone/Care/` und `Atlas/Features/Care/` ([PFLEGE-UND-GEWICHT.md](PFLEGE-UND-GEWICHT.md)). `AtlasPrivate/`: Kern des Bereichs Privat (Einnahmen-Tracker, eigenes Gewicht) mit `Logic/`, `Storage/`, `State/` (`PrivateModel`), `Sync/` und `Display/`; Oberfläche unter `Atlas/Features/Private/` und `AtlasPhone/Private/`, Gewichtskurve über den gemeinsamen Baustein `WeightCurve` ([PRIVAT.md](PRIVAT.md)). `AtlasRhythm/`: gemeinsamer Rhythmus und Fälligkeit für Pflege und Privat (im Logikpaket eigenes Ziel `AtlasRhythmLogic`, in den Apps Teil des App-Moduls). `AtlasReminders/`: gemeinsamer Erinnerungskern (`Logic/`, `Storage/`) und Zustellung über `UNUserNotificationCenter` (`Delivery/`), nur in der iPhone-App ([ERINNERUNGEN.md](ERINNERUNGEN.md)). Von beiden Apps kompiliert; iPhone-Oberfläche unter `AtlasPhone/Rosie/` (Modell `RosieModel`, Heute/Rosie, Fütterungsblätter) und `AtlasPhone/History/` (Verlauf).

App-Rahmen und Seitenleiste besitzen keine Demo-Datensätze. Fütterung und Medikamente haben eigene Datensätze in der gemeinsamen Rosie-Datenbank; jeder weitere Bereich (Gassi, Pflege, Privat, Gesundheit) hat einen eigenen Kern mit eigener Datenbank und nimmt am gemeinsamen Abgleich teil.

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
```

Voraussetzungen: Xcode, Swift und XcodeGen. `project.yml` erzeugt `Atlas.xcodeproj`, Scheme `Atlas`. Die Bundle-ID bleibt historisch `org.example.Atlas.Layouts`, weil Speicherort und Systemzuordnung daran hängen. Das Skript baut nach `/private/tmp/Atlas-build-Debug` bzw. `Atlas-build-Beta`, stellt `build/Atlas.app` bereit und schreibt `/private/tmp/Atlas-build.log`. Signiert mit dem Entwicklerzertifikat des Teams (`Apple Development`, Team `YOUR_TEAM`, automatisch verwaltetes iCloud-Profil), damit die Signatur über Builds gleich bleibt und der Schlüsselbund nicht nach jedem Build fragt; ohne Zertifikat (z. B. Agent ohne Schlüsselbund) baut das Skript unsigniert. **Keine App-Sandbox:** Die echten Daten liegen unter `~/Library/Application Support/<Bereich>/`; im Sandbox-Container liegt nur ein veralteter Stand, den eine Sandbox still öffnen würde (Prüfung: `codesign -d --entitlements - build/Atlas.app` zeigt keine `com.apple.security.app-sandbox`-Berechtigung). Keine Notarisierung, nur für diesen Mac. Die vorhandene Codex-Run-Aktion verweist auf dieses Skript.

## iPhone-App

```sh
./script/run_iphone_prototype.sh                      # bauen, im iPhone-17-Simulator installieren und starten
./script/run_iphone_prototype.sh -tab rosie -sheet feed   # mit Startargumenten für Prüfansichten
```

Ziel und Scheme `AtlasPhone` in `project.yml`, iOS 27, Quellen in `AtlasPhone/`. Kleine Tests der iPhone-Oberflächenlogik
(z. B. Verlaufsfilter) liegen im Ziel `AtlasPhoneTests` (`Tests/AtlasPhoneTests/`, App als Wirt, im Simulator; im
Testlauf öffnet die App nur leere Prüfspeicher im temporären Ordner und gleicht nicht ab, `AtlasPhone/PhoneTestHost.swift`):
`xcodebuild test -project Atlas.xcodeproj -scheme AtlasPhone -destination "platform=iOS Simulator,name=<Gerät>" -only-testing:AtlasPhoneTests`. Build nach `/private/tmp/AtlasPhone-build`, Protokoll `/private/tmp/AtlasPhone-build.log`. Einziger Simulator ist iPhone 17 mit iOS 27; Bedienprüfungen dort sind ausgesetzt (AGENTS.md). Startargumente stehen oben in der Quelldatei. Datenbanken liegen im App-Container unter `Application Support/<Bereich>/`.

Auf Carlos' iPhone: `./script/install_iphone.sh` (Gerätebuild mit automatischer Signierung, datenerhaltendes Update über `devicectl`) Die App enthält die Widget-Extension `AtlasPhoneWidgets` (Bundle `…iPhonePrototype.Widgets`) und die App Group `group.org.example.Atlas.gassi`. Signierung automatisch mit dem Team aus `project.yml` (nicht nur in Xcode einstellen, sonst überschreibt XcodeGen es). Seit 16. Oktober 2026 bezahlter Entwickler-Account (gleiche Team-ID, daher keine Neuinstallation): Profile gelten ein Jahr und werden beim Bauen mit `-allowProvisioningUpdates` erneuert; die installierte App läuft bis zum Ablauf ihres eingebetteten Profils (prüfen: `security cms -D -i <App>/embedded.mobileprovision`, Feld `ExpirationDate`).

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
| Abgleich | iCloud Production | iCloud Development (`AtlasPhoneBeta.entitlements`) |

```sh
./script/install_iphone.sh beta        # Atlas Beta auf iPhone bauen und installieren/aktualisieren (Daten bleiben)
./script/beta_daten.sh kopie           # aktuelle Daten von Atlas auf iPhone als Kopie in die Beta übernehmen
./script/beta_daten.sh leer            # Beta-Daten zurücksetzen
```

**Oberfläche:** Design D (#79) in `AtlasPhone/DesignD/` (`App/` Rahmen, Leiste, Router; `Heute/`, `Erfassen/`, `Gassi/`, `Bereiche/`, `Suche/`, `Einstellungen/`, `Routine/`), Papier-Bausteine in `AtlasPhone/Design/Papier/` ([GESTALTUNG.md](design/GESTALTUNG.md)); gilt für alle Konfigurationen. Die frühere Tab-Oberfläche liegt in Git (Tag `beta-vor-design-d`).

`beta_daten.sh` liest die fünf Datenbanken für Rosie, Gassi, Pflege, Privat und Gesundheit nur (`devicectl copy from`), erzeugt saubere Kopien (`VACUUM INTO`, `integrity_check`) unter `/private/tmp`, beendet die Beta und ersetzt deren ganzen Ordner `Application Support`. Nicht übernommen werden die Laufzeitdateien der Gassiaufzeichnung (`gassi.sqlite.runtime`) und Einstellungen wie Erinnerungen. `beta-datenstand.txt` im Beta-Ordner nennt Art und Zeit des letzten Befüllens. Die Beta hat wie Atlas Profile mit einem Jahr Laufzeit.

**Atlas Beta am Mac (#102):** `./script/build_and_run.sh --beta` baut die Konfiguration `Beta` als eigene App „Atlas Beta“ (`org.example.Atlas.Beta`, `Atlas/AtlasBeta.entitlements`) nach `build/Atlas Beta.app`. Sie legt ihre Daten unter `~/Library/Application Support/Atlas Beta/` ab (`Atlas/App/MacBeta.swift` setzt `ATLAS_TEST_STORE`, bevor ein Speicher geöffnet wird) und gleicht wie die iPhone-Beta über die iCloud-Entwicklungsumgebung ab. Mac-Beta und iPhone-Beta sehen also dieselben Testdaten.

**Getrennte Abgleichsprüfung:** Für einen neuen Probelauf keine vorhandene Entwicklungsumgebung löschen. Die Mac-Beta kann mit `ATLAS_TEST_STORE=/private/tmp/<probe>/atlas`, `ATLAS_BETA_CLOUD_TEST=1` (ohne erzwungenen Offline-Modus) und `ATLAS_BETA_CLOUD_ZONE=<neuer-eindeutiger-name>` über das Buildskript gestartet werden. Die Produktionsapp ignoriert die Zonenvariable. Alle Instanzen derselben Probe verwenden dieselbe Zone und getrennte lokale Ordner. Ohne den ausdrücklichen Beta-Prüfschalter bleibt ein übergebener Testspeicher offline. Ältere Beta-Binaries aus der Umsetzung ohne Revisionsprotokoll dürfen nicht gleichzeitig laufen.

`beta_daten.sh kopie` ersetzt den lokalen iPhone-Beta-Bestand einschließlich des bisherigen lokalen iCloud-Abbilds und seiner Kontodatei. Der Entwicklungsbestand in iCloud bleibt erhalten. Beim nächsten Abgleich wird die lokale Abbildung neu aufgebaut. Ein Zurücksetzen bestehender Beta-Daten erfordert eine eigene Sicherung und einen abgestimmten Neustart aller beteiligten Geräte.

## iCloud-Abgleich

Alle Bereiche gleichen über iCloud ab ([SYNC.md](SYNC.md)). Die Fachregeln liegen in `AtlasCloud/Rules/`. Container `iCloud.org.example.Atlas`, Umgebung über die Berechtigung `com.apple.developer.icloud-container-environment` (Atlas: Production, Beta: Development). Die Mac-App braucht dafür ein automatisch verwaltetes Profil (`CODE_SIGN_STYLE: Automatic`, Bauen mit `-allowProvisioningUpdates`).

- Prüfinstanzen mit `ATLAS_TEST_STORE` laufen standardmäßig mit `ATLAS_NOTES_OFFLINE=1` und berühren iCloud nicht; Online-Prüfungen nur in einer eigenen Beta-Zone.
- Abbildung des iCloud-Stands je Umgebung: `Application Support/Atlas iCloud/abgleich.sqlite` (Prüfkopie: `<ATLAS_TEST_STORE>.cloud.sqlite`). Sie enthält Migrations- und Wiederaufnahmestand; die zusätzliche Datei `.account` bindet den lokalen Bestand dauerhaft an das bisherige iCloud-Konto. Beides nicht als entbehrlichen Cache löschen.
- Tägliche Sicherung der aktiven Mac-Datenbanken nach `~/Projekte/Atlas-Backup/Mac-Datenbanken/<Datum>/` (30 Tage). `DailyBackup` prüft beim Start, Aktivieren und stündlich; fehlgeschlagene Kopien werden wiederholt. `DatabaseBackup` erzeugt lesbare SQLite-Snapshots und prüft deren Integrität, bevor der Tagesordner veröffentlicht wird. Die App muss für die Sicherung laufen; Time Machine muss den Zielordner tatsächlich einschließen. Abgleichsdatenbank und vorhandene Kontobindungsdatei mitgesichert. Beta und isolierte Prüfspeicher sind ausgeschlossen. Die alte Notizdatei bleibt unverändert erhalten und ist nicht mehr Teil der täglichen Sicherung.

```sh
swift test --filter AtlasCloudLogicTests   # Abgleich aller Bereiche, Konflikte, Transaktionen und Neustart
```

## Fachlogik prüfen

```sh
CLANG_MODULE_CACHE_PATH=/private/tmp/AtlasModuleCache \
ATLAS_IMPORT_FIXTURE="$PWD/local-data/imports/rosies-tagebuch-2026-09-22.json" \
swift test --disable-sandbox --scratch-path /private/tmp/AtlasLogic-tests
```

Die Rundlauftests aller fünf Bereiche liegen in `Tests/AtlasCloudLogicTests/` und verwenden dieselbe lokale `FakeCloud`. Für die mehrseitige Belegerkennung auf dem Mac läuft `swift test --filter HealthTextReaderTests` mit künstlichen Seiten.

Ohne `ATLAS_IMPORT_FIXTURE` wird der echte Importfall ausgelassen. Übrige Tests nutzen isolierte temporäre Daten. Geprüft werden insbesondere Vorschläge/manuelle Fixierungen, abgeschlossene Snapshots, Planänderungen, Fehler beim Schreiben, Import/Wiederherstellung, Schemawechsel, Medikamentenkorrekturen sowie Kalender-/Uhrzeitgrenzen.

Pflege: `swift test --disable-sandbox --filter AtlasCareLogicTests`; Prüfdaten für die Bedienprüfung erzeugt `CARE_CHECK_SEED=/private/tmp/<Ordner>/pflege.sqlite swift test --disable-sandbox --filter CareCheckSeed` (nur unter `/private/tmp`); Mac-Prüfkopie liest sie als `<ATLAS_TEST_STORE>.pflege.sqlite`, der Simulator über `SIMCTL_CHILD_ATLAS_CARE_STORE`. Startargumente: Mac `-atlas-page pflege|gewicht`, iPhone `-sheet weigh`.

Privat: `swift test --disable-sandbox --filter AtlasPrivateLogicTests`; Prüfpfad `ATLAS_PRIVATE_STORE` (Mac auch `<ATLAS_TEST_STORE>.privat.sqlite`), Startargumente Mac `-atlas-page einnahmen|mein-gewicht`.

Erinnerungen: `swift test --disable-sandbox --filter "ReminderPlannerTests|DailyRemindersTests|RosieReminderCheckTests"`.


Gassi: `swift test --disable-sandbox --filter AtlasGassiLogicTests` ([GASSI.md](GASSI.md#prüfen)).

## Oberfläche prüfen

Einen eigenen Prüfspeicher vorbereiten und über das Startskript öffnen:

```sh
ATLAS_TEST_STORE=/private/tmp/atlas-ui-check/feeding.json ./script/build_and_run.sh --verify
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
- **Simulator** (nur falls nötig): dieselben Variablen als `SIMCTL_CHILD_…`.
- **iPhone vor einem Update sichern:** je Datenbank
  `xcrun devicectl device copy from --device <UDID> --domain-type appDataContainer --domain-identifier org.example.Atlas.iPhonePrototype --source "Library/Application Support/<Bereich>/<datei>.sqlite" --destination local-data/backups/iPhone-vor-update-<Zeit>/`
  (Bereiche Rosie, Gassi, Pflege, Privat, Gesundheit), danach `pragma integrity_check` und `SHA256SUMS`. Absturzberichte:
  `xcrun devicectl device info files --device <UDID> --domain-type systemCrashLogs`.
- Nach größeren Runden Build-Ordner (`/private/tmp/Atlas*-build`, `AtlasLogic-tests*`) löschen; die Platte ist knapp.

## MCP-Server für Claude

Lokaler, rein lesender MCP-Server in der Mac-App (Issues #88, #121), damit KI-Programme am Mac
Atlas-Daten abfragen können. Quelle `AtlasMCP/`, Transport HTTP nach dem MCP-Weg „Streamable HTTP“ (einfache JSON-Antworten).

- **Bedienung:** Einstellungen → KI-Zugriff zeigt Schalter, Status, Adresse und Zugriffsprotokoll und kopiert den
  Einrichtungsbefehl. Einmalig im Terminal ausführen (ersetzt eine frühere Anmeldung; scheitert er, einfach wiederholen, der Schlüssel bleibt gleich); Atlas muss für jede Abfrage laufen. Ist der Port belegt, versucht der Server es alle 5 Sekunden erneut.
- **Erreichbarkeit:** nur `127.0.0.1:47821/mcp`, nicht von anderen Geräten. Jede Anfrage braucht den Zugangsschlüssel;
  Host und Origin werden geprüft, damit Webseiten den Server nicht über den Browser ansprechen können.
- **Ordner:** `~/Library/Application Support/Atlas MCP/`, nur für den Benutzer lesbar: Schlüssel (`zugang`), Schalter
  (`ausgeschaltet`), Protokoll. Das Protokoll hält Werkzeug, Parameter und Ergebnis fest sowie Anfragen ohne gültigen Schlüssel (höchstens eine je Minute), keine Antworten. Lässt es sich
  nicht schreiben, gibt der Server keine Daten heraus. Nach dem Ausschalten gehen auch laufende Abfragen nicht mehr hinaus.
- **Werkzeuge:** `atlas_ueberblick`, `gassi_letzte_runde`, `gassi_runden`, `rosie_fuetterung`, `rosie_medikamente`,
  `rosie_pflege`, `rosie_gewicht`, `privat`. Zeiträume über `tage` (letzte n Tage
  einschließlich heute) oder `von`/`bis`. Feste Abfragen statt freiem SQL.
- **Fachlogik:** über die Kerne: Futtertag 04:00, maßgeblicher Plan,
  aktive Gassidauer, Strecke aus der Route, Fälligkeit der Pflege.
- **Nur lesend:** `<Bereich>Database.openReadOnly` öffnet je Abfrage mit SQLite-Lesemodus, migriert nicht, legt keine
  Datei an und lehnt ein älteres Schema ab (Tests in `GassiReadOnlyTests`). Schreibende Werkzeuge bräuchten Carlos'
  Freigabe.
- **Fütterung:** `rosie_fuetterung` nennt je Fütterung `wasser_gramm`, je Tag `wasser_gegeben_gramm` und
  `plan_wasser_gramm` (Wasser ohne Kalorien, [DATEN-UND-FACHLOGIK.md](DATEN-UND-FACHLOGIK.md#wasser-zum-futter)).
- **Stand:** Die Daten sind so aktuell wie die Mac-App (`stand` = letzte Änderung der Datei); iPhone-Einträge erst nach
  deren Abgleich. Gerätelokale Einstellungen (Richtzeiten, Routinen) fehlen.
- **Prüfen an Kopien:** Mit `ATLAS_TEST_STORE` (auch Atlas Beta), einem `ATLAS_<Bereich>_STORE` oder `ATLAS_MCP_DIR` gilt
  die App als Prüfinstanz: eigener Ordner (`<Speicher>-mcp`), Port 47822 (`ATLAS_MCP_PORT`), eigener Schlüssel, und der
  Server startet erst nach dem Einschalten von Hand. Bereiche ohne eigenen Prüfspeicher antworten dann mit „nicht gefunden“, nie mit echten Daten.

## Quellen und Werkzeuge

- Globale Skills: `swiftui-specialist` und `swiftui-whats-new-27` aus Xcode 27; `swiftui-expert-skill` aus [AvdLee/SwiftUI-Agent-Skill](https://github.com/AvdLee/SwiftUI-Agent-Skill). Kein Bestandteil der App, keine erneute Installation nötig.
- **Xcode-MCP** (#81): `claude mcp add -s user --transport stdio xcode -- xcrun mcpbridge`. Xcode muss laufen; Freigaben für Agent und Ordner (`~/Projekte/Atlas`) sind erteilt. `RenderPreview` rendert `#Preview`-Blöcke als Bild (nur Dummy-Daten, erste Vorlage in `AtlasCare/Display/WeightChart.swift`). Xcode-eigene Skills: `xcrun mcpbridge run-agent skills export --output-dir <Ordner>`.
- [Apple SwiftUI](https://developer.apple.com/documentation/swiftui), [Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines) und installierte SDKs sind die technischen Referenzen. Versionsabhängige Aussagen frisch prüfen.
