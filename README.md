# Atlas

Persönliche native App für Carlos mit mehreren unabhängigen Lebens- und Arbeitsbereichen, auch ohne Bezug zu Rosie. Rosie ist der erste Beispielbereich für den Prototyp, nicht die Identität oder fachliche Grenze der App.

## Entschieden

- Name: **Atlas**. Dieses Verzeichnis ist das Projektverzeichnis.
- Die gemeinsame Übersicht und Navigation sollen bereichsübergreifend sein. Rosie-bezogene Funktionen gehören in den Bereich Rosie; weitere konkrete Bereiche werden noch ausgewählt.
- Neutrale Oberflächentexte: Bezeichnungen, Werte, Status und Handlungen. Keine Marketingtexte, gefühligen Füllsätze oder ungefragten Motivationssprüche.
- Gestaltungsrichtung: **Fokus und Kompass weiterverfolgen**. Kompakte, aufklappbare Seitenleiste; Bereichswechsel unten. Inhalte als eigene Seiten, kurze Eingaben dürfen Formulare öffnen. Die tabellenlastige Studio-Übersicht ist nicht die bevorzugte Richtung. Farben sind noch offen.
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

Die weiterentwickelten Varianten Fokus und Kompass mit ihren Unterseiten ausprobieren. Danach die gemeinsame Übersicht und den ersten durchgängigen Alltagsablauf konkretisieren. Die finale Farbgestaltung und weitere Bereichsinhalte bleiben offen.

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

**Fokus startet jetzt standardmäßig.** Fokus und Kompass teilen sich eine neue Navigation: oben links Seitenleiste ein-/ausklappen (auch ⌃⌘S), unten am Bereichssymbol zwischen Rosie, Arbeit und Privat wechseln. Arbeit und Privat sind leere Beispielbereiche, keine ausgearbeiteten Module. Futter, Gassi, Tierarzt, Versicherung und Verlauf öffnen im Hauptfenster; einzelne Verlaufseinträge haben eine Detailseite mit nativer Zurück-Schaltfläche. Die übrigen drei Designstudien bleiben als bisherige Vergleichsentwürfe erhalten und verwenden noch ihre alten Detaildialoge.

Geprüft: erfolgreicher Mac-Build, alle fünf Ansichten im laufenden Fenster, ausgewählte Ansichten bei kleinerer Fensterbreite, Tabellenauswahl, Futteranlage samt aktualisierten Werten über Layoutwechsel hinweg, Versicherungsdetails und Zurücksetzen. Noch keine fertige Fachanwendung oder festgelegte Speicherarchitektur.

Für die neue Navigation zusätzlich geprüft: alle vier Fachseiten in Fokus, Futterseite in Kompass, Eintragsdetail und Zurück, Seitenleiste ausklappen, Bereichswechsel Rosie → Arbeit → Privat → Rosie, verknüpfte Einreichung öffnen, Futteranlage mit Rückkehr zur Seite und korrektem Summenwert, Übernahme der Beispieldaten beim Layoutwechsel, Zurücksetzen sowie Fokus bei kleinerem Fenster.

## Projektstruktur und Build

- `AtlasLayouts/App`: Fenster, Vergleichsauswahl und bereichsübergreifende Navigation mit eigener Seitenleiste.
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
