# Atlas

Persönliche native App für Carlos mit unabhängigen Lebens- und Arbeitsbereichen. Rosie ist der erste Beispielbereich, nicht die Identität oder fachliche Grenze der App.

## Entschieden

- Native SwiftUI-Mac-App; zunächst ein Prototyp mit synthetischen Daten.
- **Fokus ist die Arbeitsgrundlage.** Aufgeräumte Startseite, klappbare Seitenleiste, Bereichswechsel unten und richtige Unterseiten. Kompass bleibt zum Vergleich erhalten; Farben sind noch offen.
- Startseite im Bereich Rosie: nächste Fütterung mit bearbeitbaren Gramm-Mengen und **„Gefüttert“**, heutige Gassi-Zusammenfassung, nur offene Versicherungsfälle sowie der nächste Tierarzttermin mit kurzer Notizvorschau. Keine letzten Einträge oder leeren Karten.
- Der nächste Termin erscheint sofort nach dem Eintragen, auch wenn er erst nächste Woche stattfindet. Vollständige Notizen gehören zur Terminseite.
- Gassi-Tracking später in der iPhone-Companion-App; Nachträge und Korrekturen gehören in den Verlauf. Kein Gassi-Start auf der Mac-Startseite.
- Neutrale Texte, keine Werbung, gefühligen Füllsätze oder ungefragten Motivationssprüche.
- Feine Modularität mit klaren Zuständigkeiten, auch innerhalb eines Fachbereichs. Zusätzliche Pakete und Abhängigkeiten brauchen einen konkreten Nutzen.

## Stand am 22. September 2026

Die Fokus-Startseite ist umgesetzt und geöffnet. Die drei Bereiche Fütterung, Termine und Versicherungsfälle besitzen getrennte Zustände und Logik. Kurze Eingaben dürfen als Formular erscheinen; Bereiche und Details öffnen im Hauptfenster.

Die Fütterung übernimmt die Rundung und den manuellen Mengenausgleich aus **Rosies Tagebuch, Sites-Version 19**. Abgeschlossene Mahlzeiten behalten ihre Mengen und Energiewerte; offene Vorschläge werden aus tatsächlichen Einträgen neu berechnet. Manuelle Gramm-Mengen bleiben exakt erhalten, auch wenn die Anzeige Energie auf eine Nachkommastelle rundet. Herkunft und Grenzen: [Futterlogik](docs/FUTTERLOGIK-REFERENZ.md).

Ein lokales Git-Repository auf `main` ist eingerichtet; kein Remote. Projektregeln, Quellenübersicht und drei globale SwiftUI-Skills sind vorhanden.

## Ausprobieren

Im Finder **`build/Atlas Layouts.app`** öffnen. Fokus startet standardmäßig.

- Gramm-Mengen direkt bearbeiten, bei Bedarf das Schloss lösen und mit „Gefüttert“ speichern. Leere, negative oder ungültige Mengen blockieren die Speicherung. Nach der letzten geplanten Mahlzeit bleibt die Tageszusammenfassung.
- Unter Tierarzt einen Termin mit Datum, Uhrzeit und Notizen anlegen; von der Startseite öffnen, bearbeiten oder absagen. Abgesagte oder vergangene Termine erscheinen nicht als nächster Termin.
- Versicherungsfälle auf der Versicherungsseite abschließen oder wieder öffnen. Abschließen blendet sie auf der Startseite aus; es erfindet keine Bewilligung oder Zahlung.
- Seitenleiste oben links ein-/ausklappen, auch mit ⌃⌘S. Unten zwischen Rosie, Arbeit und Privat wechseln. Arbeit und Privat sind leere Beispielbereiche.
- **Beispiele zurücksetzen** stellt den Ausgangszustand wieder her. Die anderen Designstudien bleiben als ältere Vergleiche vorhanden; ihre Übersichtskarten sind nicht der aktuelle Produktentwurf.

**Grenzen:** Alle Eingaben bleiben ausschließlich für diese App-Sitzung erhalten. Der Beispieltag ist der 22. September 2026, die Beispiel-Fütterungszeit 13:00. Die zwei Futtersorten und Energiegehalte sind synthetisch. Keine echten Rosie-Daten, keine produktive Speicherung, Ortung, Synchronisierung, Dokumentenübernahme oder Versicherungsübermittlung. Planverwaltung, frühere Planformate und Datenmigration aus der Web-App sind noch nicht portiert. Die fünf UI-Varianten sind keine vollständigen Fachanwendungen.

## Prüfung

Erfolgreicher Mac-Build und fünf gezielte Logikprüfungen: Referenzwerte gegen tatsächlich ausgeführte TypeScript-Funktionen der Web-App, manuelle Fixierung, ungültige/überhöhte Mengen, einmaliges Speichern und unveränderte Mahlzeit-Snapshots, Terminwahl sowie Fallabschluss ohne veränderte Zahlungswerte.

In der laufenden Oberfläche geprüft: Gramm-Änderung mit Ausgleich, Speichern und aktualisierte Tagesmenge, blockierte leere Eingabe, Ende des Mahlzeitplans, Fallabschluss und ausgeblendete Karte, abgesagter Termin ohne Platzhalter, neuer Termin für nächste Woche mit sofortiger Startseitenvorschau, Bearbeiten der Notiz und aktualisierte Vorschau. Kompakte Fensterdarstellung mit geschlossener und geöffneter Seitenleiste geprüft. Keine zusätzliche automatisierte UI-Suite.

## Nächster Schritt und offene Entscheidungen

Carlos probiert die neue Startseite und die Eingaben aus. Danach die noch fehlenden Futterplan- und Korrekturabläufe konkretisieren. Produktive Speicherung, Sync, echte Datenübernahme, Backup, weitere Bereichsinhalte, VPS und KI-Anbindung bleiben eigene Entscheidungen.

## Struktur und Build

- `AtlasLayouts/App`: Fenster, Vergleichsauswahl und bereichsübergreifende Navigation.
- `AtlasLayouts/Layouts`: Übersichten und Unterseiten.
- `AtlasLayouts/Features`: Oberflächen für Fütterung, Termine und Versicherungsfälle.
- `AtlasLayouts/Domain`: getrennte Fachzustände und Rechenlogik ohne SwiftUI.
- `AtlasLayouts/PreviewData`: synthetische Ausgangsdaten und Adapter für die Designstudien.
- `project.yml`: XcodeGen-Projektdefinition. `Package.swift` kompiliert dieselben Domain-Quellen für gezielte Tests; keine externe Bibliothek.

Voraussetzung: Xcode, XcodeGen und macOS 26 oder neuer.

```sh
xcodegen generate
xcodebuild -project AtlasLayouts.xcodeproj -scheme AtlasLayouts \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build
ditto 'build/DerivedData/Build/Products/Debug/Atlas Layouts.app' 'build/Atlas Layouts.app'
swift test
```

`build/` und `.build/` werden nicht in Git aufgenommen.

- [Arbeitsvereinbarung](AGENTS.md)
- [Quellen und Werkzeuge](docs/QUELLEN-UND-WERKZEUGE.md)
