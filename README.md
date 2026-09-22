# Atlas

Persönliche native App für Carlos. Erster Anwendungsbereich: Rosie. Ziel ist eine ansprechende gemeinsame Übersicht und weniger Reibung zwischen Gassi, Futter und administrativen Einträgen.

## Entschieden

- Name: **Atlas**. Dieses Verzeichnis ist das Projektverzeichnis.
- Zuerst ein nativer **Mac-Prototyp mit SwiftUI und Beispieldaten**. Die Gestaltung und die Bedienung sollen echten Nutzen erkennen lassen.
- Einstieg mit **Futter und Gassi** sowie einer ersten Anlage von **Tierarztrechnungen und Versicherungseinreichungen**.
- Perspektivisch ein schlanker iPhone-Begleiter für schnelle Erfassung und letzte Einträge.
- Feine Modularität auch innerhalb der Fachbereiche: kleiner Kern, stabile IDs, ergänzbare Daten- und Funktionsbausteine. Konkrete Paket- und Speichergrenzen werden am Anwendungsfall begründet.
- Kleine Iterationen: der Agent implementiert und prüft; Carlos beurteilt und bedient die laufende App.

## Offen

- Erster konkreter Klickablauf, Umfang der einzelnen Ansichten und Beispielszenarien.
- Welche Teile vorhandener Gassi- und Futterlogik später übernommen werden.
- Dauerhafte Speicherung, Synchronisierung, Migration und Backup-Konzept.
- Detailliertes Schema für optionale Beobachtungen; Granularität von Swift-Paketen und Datenbanken.
- Weitere Lebensbereiche, Dokumentenablage, VPS und KI-Anbindung.

## Nächster Schritt

Die fünf Layouts gemeinsam vergleichen, eine Designrichtung wählen oder Elemente kombinieren. Danach den ersten durchgängigen Alltagsablauf konkretisieren.

## Stand am 22. September 2026

Projektanweisungen, Quellenübersicht, drei globale SwiftUI-Skills und ein lokales Git-Repository auf `main` sind eingerichtet. **Atlas Layouts** ist eine laufende native SwiftUI-Mac-App mit fünf umschaltbaren Designstudien. Ein Remote oder GitHub-Repository ist nicht eingerichtet.

## Layouts ausprobieren

Im Finder **`build/Atlas Layouts.app`** öffnen. Oben zwischen den fünf Richtungen wechseln:

| Richtung | Schwerpunkt |
| --- | --- |
| Kompass | Klassische Seitenleiste und gemeinsame Tagesübersicht |
| Tagesbuch | Warme Gestaltung und chronologischer Tagesverlauf |
| Studio | Diagramm, native Tabelle und Detailspalte |
| Fokus | Wenige Informationen und eine hervorgehobene nächste Aktion |
| Mosaik | Große farbige Themenflächen und visuelle Schwerpunkte |

Alle verwenden dieselben synthetischen Rosie-Daten. Futter und Gassi lassen sich probeweise ergänzen; Tierarzt und Versicherung bieten eine erste Entwurfsanlage. Die Studio-Tabelle zeigt Details zur ausgewählten Zeile. **Beispiele zurücksetzen** stellt den Ausgangszustand wieder her. Eingaben bleiben nur bis zum Beenden der App erhalten. Karten sind schematisch; es gibt keine echte Ortung, Dokumentenübernahme oder Versicherungseinreichung.

Geprüft: erfolgreicher Mac-Build, alle fünf Ansichten im laufenden Fenster, ausgewählte Ansichten bei kleinerer Fensterbreite, Tabellenauswahl, Futteranlage samt aktualisierten Werten über Layoutwechsel hinweg, Versicherungsdetails und Zurücksetzen. Noch keine fertige Fachanwendung oder festgelegte Speicherarchitektur.

## Projektstruktur und Build

- `AtlasLayouts/App`: Fenster und Vergleichsauswahl.
- `AtlasLayouts/Layouts`: fünf unabhängige Ansichten.
- `AtlasLayouts/Design`: gemeinsame Darstellungselemente und Farben.
- `AtlasLayouts/PreviewData`: flüchtige Beispieldaten und Demo-Formulare; keine spätere Facharchitektur.
- `project.yml`: XcodeGen-Projektdefinition; generiertes Xcode-Projekt liegt daneben.

Voraussetzung: Xcode und XcodeGen, macOS 26 oder neuer. Lokal ohne zusätzliche Bibliotheken bauen:

```sh
xcodegen generate
xcodebuild -project AtlasLayouts.xcodeproj -scheme AtlasLayouts \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build
ditto 'build/DerivedData/Build/Products/Debug/Atlas Layouts.app' 'build/Atlas Layouts.app'
```

`build/` wird nicht in Git aufgenommen.

- [Arbeitsvereinbarung](AGENTS.md)
- [Quellen, Werkzeuge und installierte Skills](docs/QUELLEN-UND-WERKZEUGE.md)
