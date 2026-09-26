# Gassi-Laufzeit auf dem iPhone

`GassiModel.makeDefault()` liefert eine gemeinsame Instanz, registriert den
`GassiWidgetIntentHandler`, beobachtet alle drei Gassi-Tabellen und setzt eine
laufende GPS-Runde mit einem neuen Segment fort. Die App setzt anschließend
`onCommit` für ihren Abgleich. Szenenwechsel gehen an `sceneBecameActive()` und
`sceneEnteredBackground()`. Es braucht keinen zweiten Bootstrap-Aufruf.

## Zuständigkeiten

- `AtlasPhone/Gassi/Runtime/GassiModel.swift`: Oberflächenschnittstelle,
  bestätigte Änderungen, Aktionsprüfung, Karten-/Streckencache und Snapshot.
- `GassiLocation.swift`: ein CoreLocation-Strom, Drei-Sekunden-Batches,
  Hintergrund-/Service-Sitzung; Pausen zeichnen weiter auf.
- `GassiLiveActivity.swift`: private Sitzungsbindung, serialisierte ActivityKit-Aufrufe,
  zehn Sekunden Abstand bei GPS, Aktionen sofort, Stale nach 60 Sekunden.
- `GassiRuntimeFiles.swift`: private Sidecars neben der Gassi-Datenbank, im
  Unterordner `<Datenbankname>.runtime`; normalerweise unter Application Support/Gassi.
- `AtlasPhoneWidgets/Shared/`: kleine Anzeigeverträge und deklarative Intents.
  Kein Fachspeicher, GPS oder Netz. Anzeigestand atomar in der App Group
  `group.org.example.Atlas.gassi`.
- `AtlasPhoneWidgets/Extension/`: Live Activity und Start/Stopp-Control.
- `AtlasGassi/Logic/GassiActionGate.swift`: reine Bindungs- und Drossellogik.
  `Storage/GassiObservation.swift`: Änderungen einschließlich Abgleich und Route.

Eine neue Aktionsmarke folgt jeder lokalen Bedienaktion und jeder beobachteten
Änderung der laufenden Runde. GPS-Proben wechseln die Marke nicht. Ein Intent
prüft den aktuellen Datenbankstand vor dem Schreiben. Die private Aktionsdatei
bindet die Marke an die ganze laufende Runde, damit ein Neustart nach einem
unterbrochenen Schreibablauf keinen alten Befehl legitimiert. Fehlt eine sichere
Bindung, scheitert der Intent ausdrücklich. Schalter und Activity-Tasten verlangen
wie RosieGassi `.requiresAuthentication`.

Ein Activity-Startversuch wird vor dem Request gespeichert. Eine weggewischte,
beendete oder nicht mehr auffindbare Activity wird für diese Runde nicht neu
angefordert. Verwaiste und doppelte Activities werden beendet. Activity-/Snapshot-
Fehler ändern keine Rundendaten und halten den GPS-Strom nicht an. Die App meldet
sie über `error`; ein fehlgeschlagener Fachspeicherzugriff liefert `false` bzw.
einen geworfenen Intent-Fehler.

Standortberechtigung wird ausschließlich durch `start()` bei aktiver App erfragt.
Ein Intent ohne vorhandene Berechtigung speichert trotzdem die Runde und zeigt
„Kein Standortzugriff“. `recordRoute` ist eine gemerkte Gerätepräferenz für die
nächste Runde (Standard an), keine nachträgliche Umdeutung alter Runden.
`CLBackgroundActivitySession` und `CLServiceSession` werden gehalten, solange
aufgezeichnet wird; GPS hängt nicht von einer erfolgreichen Activity ab.

## Prüfung und Anschluss für Claude

Quellprüfung vom 27.09.2026:

- 15 Pakettests mit `CLANG_MODULE_CACHE_PATH=/private/tmp/atlas-gassi-module-cache swift test --disable-sandbox --filter AtlasGassiLogicTests`.
- Swift-6-Typprüfung mit strikter Nebenläufigkeit gegen das installierte
  iOS-27-Simulator-SDK, Target iOS 26.1: Shared + Extension und Laufzeit + echte
  AtlasGassi-/AtlasRosie-Fachquellen und lokal kompiliertes GRDB-Modul.
- Kein Xcode-App-Build, keine Simulator-/Geräte-Bedienprüfung durch diesen Auftragnehmer.

Für Simulatorprüfungen isolierte `ATLAS_GASSI_STORE`, `ATLAS_ROSIE_STORE` und
`ATLAS_NOTES_STORE` setzen, dazu `ATLAS_NOTES_OFFLINE=1` (beim Start über simctl
jeweils `SIMCTL_CHILD_…`). Keine echten Konten. Der Gassi-Sidecar folgt dem
Prüfdatenbankpfad; der Snapshot benutzt weiterhin die App Group des installierten
Simulatorprodukts, damit echte Controls testbar sind. Keine solche Prüfung auf
Carlos' produktiver Geräteinstallation starten.

DEBUG-Startargument `-gassi-intent start|pause|resume|finish|stale-finish` führt
nach dem Bootstrap genau den registrierten Handler aus, auch wenn kein Fenster
aktiv ist. Pro Start genau ein Befehl. Dieselbe Prüfdatenbank über Neustarts nutzen.

Besonders prüfen:

1. Start → Pause → Neustart → Weiter → Ende; nur eine Runde, Zeit läuft in der
   Pause weiter. GPS zeichnet während der Pause weiter, Neustart erzeugt neues Segment.
2. `stale-finish` verändert weder Runde noch Route; veraltete Activity-/Control-Tipps
   beenden keine spätere Runde. Doppelstart erzeugt keine zweite Runde.
3. Berechtigung offen/abgelehnt: Intent startet ohne Dialog und ohne behauptete
   Ortung; App-Start darf fragen. Route aus bleibt ohne GPS.
4. Activity wegwischen, App neu starten: dieselbe Runde läuft weiter ohne neue
   Activity. Ende entfernt die Activity; danach keine Updates. Activities deaktiviert:
   Start, Speicherung und GPS funktionieren unabhängig weiter.
5. CoreLocation-Simulatorroute, Hintergrund, Sperrbildschirm, Controls sowie alle
   Dynamic-Island-Größen. Reale Hintergrundzustellung und System-Wiederanlauf
   zusätzlich auf einem isolierten Testgerät prüfen; Simulator reicht dafür nicht.
6. Abgleich beendet/löscht/ändert eine Runde oder ersetzt nur ihre Route:
   Oberfläche, GPS und Streckencache ziehen nach. Fachabgleich in der App separat
   registrieren; `onCommit` allein registriert noch keinen Sync-Teilnehmer.
7. Speicherfehler: kein falscher Erfolg, kein verlorener Abschlussdialogzustand;
   fehlende App Group/Activity-Berechtigung verhindert keine lokale Runde.

Apple-Referenzen: [Hintergrundstandort](https://developer.apple.com/documentation/corelocation/handling-location-updates-in-the-background),
[Live Activities](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities),
[Controls](https://developer.apple.com/documentation/widgetkit/creating-controls-to-perform-actions-across-the-system).
Die exakten Signaturen wurden zusätzlich gegen die lokal installierten SDK-Schnittstellen geprüft.
