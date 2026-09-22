# Atlas

Persönliche native Mac-App für unabhängige Lebens- und Arbeitsbereiche. Rosie ist der erste Bereich; Atlas ist keine reine Hunde-App.

## Entschieden

- **Fokus ist die Grundlage.** Aufgeräumte Startseite, klappbare Seitenleiste, Bereichswechsel unten und eigene Unterseiten. Neutrale Texte ohne Werbesprache.
- **Fütterung ist das erste nutzbare Feature.** Die Historie wird einmalig aus Rosies Tagebuch übernommen. Kein Live-Abgleich zwischen Web-App und Atlas.
- Carlos nutzt die Web-App bis zum endgültigen Wechsel weiter. Der aktuelle Atlas-Stand ist zum Erproben; beim Wechsel wird ein aktueller Export benötigt. Lokale Testeinträge werden nicht automatisch mit der Web-App zusammengeführt.
- Medikamentenplan und tatsächliche Gabe sind von Mahlzeiten getrennt. Morgens, mittags, abends und zur Nacht sind eigenständige Einnahmezeiten. Historische Gabe-Zeitstempel bleiben erhalten; fehlende Zeitstempel gelten nicht als bestätigte Gabe.
- Feine Modularität auch innerhalb eines Fachbereichs: Fachmodelle, Berechnung, Speicherung, Import und Darstellung sind getrennt. Zusätzliche Abhängigkeiten brauchen einen konkreten Nutzen.

## Stand am 22. September 2026

Das vorhandene Xcode-Projekt `AtlasLayouts.xcodeproj` baut jetzt **Atlas.app**. Atlas startet direkt mit Fokus. Die älteren Entwürfe bleiben im separaten Fenster „Atlas · Designstudien“ zum Vergleich verfügbar. Carlos hat Fokus gewählt, die neue funktionale Umsetzung aber noch nicht im Detail geprüft.

Umgesetzt:

- Fütterung auf der Startseite mit bearbeitbaren Gramm-Mengen, manuellem Mengenausgleich und „Gefüttert“; zusätzliche Fütterungen nach dem Tagesplan.
- Lokale Speicherung mit tatsächlichem Datum und Zeitstempel, Tagesauswahl, Verlauf und expliziter Mengenkorrektur ohne automatischen Ausgleich anderer Mengen.
- Neue Kalorienpläne ab einem noch nicht angelegten Tag: Tagesziel, Mahlzeiten, Futtersorten, Energiegehalte und Anteile. Gespeicherte Tages- und Mahlzeitwerte bleiben erhalten.
- Unabhängige Medikamenten-Einnahmezeiten, einzelne Bestätigung „Gegeben“, Zeitstempel und Rücknahme einer irrtümlich erfassten Gabe. Importierte Gaben erscheinen im Verlauf; neue Einnahmezeiten werden bewusst eingerichtet, nicht aus alten Mahlzeitnummern geraten.
- Einmaliger Historienimport, Sicherungsexport und Wiederherstellung in einen leeren oder nicht lesbaren Arbeitsstand. Ein zweiter Import überschreibt bestehende Daten nicht.

Die gelesene Web-App-Quelle umfasst **40 Tage, 129 Mahlzeit-Datensätze, 392 Futterpositionen und 111 Medikamenten-Einträge**. Davon besitzen 103 einen Gabe-Zeitstempel. Das sind Datensätze einschließlich unbestätigter/geplanter Einträge, nicht pauschal 129 bestätigte Fütterungen. Export und lokale Arbeitsstände werden nicht in Git aufgenommen. Die Web-App und ihre Daten wurden nicht verändert.

## Ausprobieren

Im Finder **`build/Atlas.app`** öffnen. Die normale App speichert im Benutzerverzeichnis unter Application Support/Atlas. Bedienprüfungen laufen mit einem getrennten Teststand unter `/private/tmp/atlas-ui-check-20260922`.

- **Übersicht:** heutiger Futterstand; nächste Portion bearbeiten und bestätigen. Nach allen Mahlzeiten bei Bedarf eine zusätzliche Fütterung öffnen.
- **Futter:** Tag auswählen, Mengen/Zeit korrigieren oder einen neuen Plan anlegen. Historische Tage ohne vollständigen Kalorienplan bleiben als unveränderte Importhistorie lesbar.
- **Medikamente:** eigene Einnahmezeiten festlegen und Gaben unabhängig bestätigen. Importierte Gabe-Zeitstempel sind sichtbar; Dosierungen werden nicht automatisch geändert oder medizinisch bewertet.
- **Daten & Sicherung:** Importstand prüfen, eine vollständige Sicherung exportieren oder in einen leeren Stand zurückspielen.

Der ursprüngliche Export liegt zusätzlich in `local-data/imports/rosies-tagebuch-2026-09-22.json`. Er ist vollständig in der Atlas-Sicherung enthalten, einschließlich noch nicht ausgewerteter Quellfelder.

## Prüfung und Grenzen

Erfolgreicher Mac-Build und neun gezielte Logik-/Integrationsprüfungen: Futterberechnung, manuelle Mengen, einmaliges Speichern, Neustart, Korrektur, unabhängige Medikamentengabe, Sicherung/Wiederherstellung, beschädigte Datei, Schreibfehler und verlustfreier Export-Rundlauf mit der echten Importquelle. Vorhandene Termin-/Versicherungsprüfungen bleiben Teil dieser neun Prüfungen. Keine Routine-UI-Testsuite.

In der laufenden Oberfläche geprüft: Dateiimport mit tatsächlichen Daten, Menge 37,5 g mit automatischem Ausgleich, Speichern, Korrektur auf 40 g ohne Änderung der anderen Menge, alter Tag ohne erfundene Energiewerte, neuer Plan ab morgen, separate Medikamentengabe, Sicherungsexport und kompakte/ausgeklappte Seitenleiste. Technische Prüfung ist keine Abnahme durch Carlos. Abschließend geprüft: Neustart mit erhaltener Korrektur und Medikamentengabe sowie der erste Sicherungsexport nach Neustart. Die exportierte Datei enthält die unveränderten Quellbytes und die erwarteten lokalen Daten. Anschließend wurde die Originalhistorie in den normalen Atlas-Datenstand übernommen und erneut geöffnet. Dort liegen der übernommene Futterplan und die Historie, ohne lokale Testmahlzeiten, Testpläne oder Test-Medikamentengaben.

**Grenzen:** lokale Erprobung, noch kein produktiver Wechsel. Kein Mehrgerätebetrieb oder Live-Abgleich, keine iPhone-Companion-App, Web- oder ChatGPT-Anbindung. Alte Gramm-Pläne werden nicht neu berechnet oder bearbeitet; aktuelle Kalorienpläne werden unterstützt. Die 36 ursprünglichen Planversionen bleiben vollständig in der Importquelle erhalten, sind aber noch kein eigener Planhistorien-Editor. Gassi, Tierarzt und Versicherung zeigen in der neuen App „Noch nicht eingerichtet“; die vorhandenen Beispielabläufe bleiben in den Designstudien. Der nächste Ausbauschritt darf deren vereinbarte Startseitenkarten wieder anbinden, sobald echte Fachabläufe entstehen.

## Vorgemerkt und nächster Schritt

Carlos probiert die Fütterung aus. Danach Bedienkorrekturen und den konkreten Wechselzeitpunkt festlegen. Vor dem Wechsel den neuesten Web-App-Stand vollständig exportieren und prüfen; lokale Erprobungsdaten vorher sichern und nicht ungefragt überschreiben.

Später: Notizen und Links für unterschiedliche Themen, Erfassung am Mac und mobil; gezielte ChatGPT-/KI-Anbindung sowie gegebenenfalls eine kleine Web-Oberfläche. Diese Oberflächen sollen über dieselben Fachfunktionen auf Daten zugreifen, nicht unmittelbar auf fremde Speicherdateien. Authentifizierung, Serverbetrieb und Synchronisierung sind noch nicht umgesetzt oder ausgewählt. [Aufbau und Datenübernahme](docs/AUFBAU-UND-DATENUEBERNAHME.md).

Weitere vereinbarte Rosie-Abläufe: Gassi-Tracking in der Companion-App; Korrekturen im Verlauf. Startseite zeigt später nur offene Versicherungsfälle und den nächsten Tierarzttermin mit Notizvorschau, keine Liste letzter Einträge oder leeren Karten.

## Struktur und Build

- `AtlasLayouts/App`: App-Einstieg, Fokus-Navigation und separates Designfenster.
- `AtlasLayouts/Features`: Fütterungs-, Medikamenten- und Import-/Sicherungsoberflächen; frühere Beispieloberflächen für Termine und Fälle.
- `AtlasLayouts/Domain`: Futterberechnung, versionierbare Datensätze und unabhängige Medikamentenmodelle.
- `AtlasLayouts/State`: Fütterungsabläufe; schreibt erst nach erfolgreicher Speicherung sichtbaren Zustand fort.
- `AtlasLayouts/Infrastructure`: Dateispeicherung hinter einer Repository-Schnittstelle und Web-App-Importadapter.
- `AtlasLayouts/PreviewData`, `Layouts`, `Design`: synthetische Designstudien und gemeinsame Darstellung.
- `project.yml`: XcodeGen-Quelle; `Package.swift` testet dieselben Fach-/Speicherquellen ohne externe Bibliothek.

Voraussetzungen: Xcode, XcodeGen, macOS 26 oder neuer.

```sh
xcodegen generate
xcodebuild -project AtlasLayouts.xcodeproj -scheme AtlasLayouts \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build
ditto 'build/DerivedData/Build/Products/Debug/Atlas.app' 'build/Atlas.app'
swift test
```

`build/`, `.build/` und `local-data/` sind von Git ausgeschlossen. Ein lokales Git-Repository auf `main` ist vorhanden; kein Remote.

- [Arbeitsvereinbarung](AGENTS.md)
- [Quellen und Werkzeuge](docs/QUELLEN-UND-WERKZEUGE.md)
- [Futterlogik der Web-App](docs/FUTTERLOGIK-REFERENZ.md)
