# Aufbau und Datenübernahme

Stand: 22. September 2026. Aktueller Auftrag: native Atlas-Fütterung auf Fokus, einmalige Historienübernahme und getrennte Medikamentengaben. Keine laufende Synchronisierung.

## Grenzen mit konkretem Nutzen

- `FeedingDay` berechnet Vorschläge und hält manuell fixierte Mengen. Es kennt weder Dateien noch SwiftUI oder Medikamentengaben.
- `FeedingPlan`, `FeedingSnapshot`, `MealRecord` beschreiben Plan, Tageszustand und abgeschlossene Fütterung. Jede abgeschlossene Portion besitzt eigene Mengen und Energiegehalte; spätere Planänderungen schreiben sie nicht um.
- `MedicationSchedule` und `MedicationAdministration` sind unabhängig. Eine geplante Einnahme kann einen Medikamentenplan referenzieren; eine einzelne Gabe benötigt weder Plan noch Tageszeitkategorie. Tatsächliche Gaben besitzen IDs und Zeitstempel; eine Rücknahme bleibt als solche erhalten.
- `WebFeedingArchive` ist ein Quelladapter. Die vollständigen ursprünglichen JSON-Bytes bleiben erhalten. Bekannte Felder werden für Historie und aktuellen Kalorienplan ausgewertet; unbekannte Tabellen/Spalten werden nicht entfernt.
- `FeedingWorkspace` koordiniert Nutzeraktionen. Neue Daten werden zuerst gespeichert, dann angezeigt. Ein fehlgeschlagener Schreibvorgang bestätigt keine Fütterung.
- `FeedingRepository` trennt Abläufe vom Speicherort. Der erste Adapter schreibt eine lokale, versionierte JSON-Datei atomar und hält die vorherige Datei als `.previous` vor. Der vorherige Stand ersetzt keine unabhängige Sicherung; dafür gibt es Export/Wiederherstellung.

Die gemeinsame lokale Datei ist eine bewusst einfache Transaktionseinheit für diesen ersten Schritt, keine Vorgabe für die endgültige Datenbank. Ein einzelner Benutzer, eine Mac-App, kleine Datenmenge. Keine Datenbank oder kein Swift-Paket je Messwert. Ein späterer Serveradapter benötigt zusätzlich definierte Konfliktregeln, Authentifizierung und Backups; die jetzige Trennung reduziert den Umbau, ersetzt diese Arbeit aber nicht.

## Historienübernahme

Quelle: Rosies Tagebuch, Sites-Projekt `example-project`, D1-Binding `DB`. Nur lesende Sites-Datenbankwerkzeuge verwendet. Elf relevante Tabellen vollständig seitenweise gelesen; keine abgeschnittenen Zellen/Spalten laut Toolprojektion. Zugangstoken und interne Agent-Anfrageprotokolle sind bewusst kein Bestandteil der fachlichen Übernahme.

| Tabelle | Datensätze |
| --- | ---: |
| feed_items | 4 |
| feed_energy_versions | 5 |
| plan_versions | 36 |
| plan_version_items | 108 |
| plan_version_medication_doses | 90 |
| feeding_days | 40 |
| feeding_day_items | 123 |
| meal_records | 129 |
| meal_allocations | 392 |
| medications | 4 |
| meal_medications | 111 |

Die Tabellenabfragen sind **kein transaktionaler Datenbank-Snapshot**. Der Import prüft Pflichtstruktur, IDs, wesentliche Referenzen, doppelte Schlüssel und Zeitstempel. Für einen endgültigen Wechsel ist ein neuer Export bei ruhenden Schreibzugriffen nötig. Diese erste Kopie dient der Erprobung und Historienansicht.

### Medikamente

103 Quellzeilen besitzen `given_at`, acht nicht. Eine bestätigte historische Gabe wird anhand ihres eigenen Zeitstempels dem Tag zugeordnet. `meal_id` bleibt als Herkunftsinformation erhalten, ist keine Voraussetzung für neue Atlas-Gaben. Ohne Zeitstempel bleibt die alte Gabe unbestätigt und beim ursprünglichen Quelltag. Aus Mahlzeit 1/2/3 wird nicht stillschweigend ein medizinisch gültiger Einnahmeplan abgeleitet. Carlos richtet unabhängige Tageszeiten ausdrücklich ein; Name, Menge und Einheit sind Eingaben, keine Dosierungsempfehlungen.

### Fütterung

- Stabile Quell-IDs und ursprüngliche Beträge/Mengen/Zeitstempel bleiben in der unveränderten Importquelle erhalten.
- Für kalorienbasierte Tage werden vorhandene Mengen und der am betreffenden Tag gültige Energiegehalt verwendet. Fehlende oder uneindeutige Energiegehalte werden nicht geraten.
- Historische Gramm-Pläne bleiben lesbar. Es gibt noch keine vollständige Nachbildung ihrer eingeschränkten Ausgleichsregeln und keinen Editor für alle 36 ursprünglichen Planversionen.
- Lokale Korrekturen ändern den Atlas-Arbeitsstand, nicht die ursprünglichen Exportbytes oder die Web-App.

## Speicherung und Wiederherstellung

Das neue Atlas-Dateiformat trägt `schemaVersion: 2`: einzelne Medikamentengaben haben keine Pflichtreferenz auf einen Zeitplan und keine Tageszeitkategorie. Version 1 bleibt lesbar und wird erst beim nächsten erfolgreichen Speichern umgestellt. Alte Planreferenzen, Tageszeiten und Ereignis-IDs bleiben unverändert. Vor der ersten Umstellung sichert der Dateiadapter die ursprünglichen Bytes dauerhaft als `.schema-1-backup`; `.previous` bleibt die rotierende Sicherung des jeweils letzten Schreibstands. Der Dateiname `feeding-v1.json` bleibt unverändert. Alte App-Versionen dürfen Version 2 nicht bearbeiten. Ein Rückweg über die Versionssicherung ist eine bewusste Wiederherstellung und würde spätere Änderungen ausschließen; deshalb niemals automatisch zurücksetzen. Nicht unterstützte Versionen oder unbekannte Felder eines Atlas-Datenstands werden abgewiesen, damit sie beim erneuten Speichern nicht verloren gehen. Die eingebettete Web-App-Quelle bleibt dagegen als vollständige Originaldatei erhalten. Laden beschädigter Dateien erzeugt keinen leeren schreibbaren Ersatzbestand.

- Im geprüften lokalen Build: `~/Library/Application Support/Atlas/feeding-v1.json`. Bei anderer Signierung/Sandbox kann der Benutzer-/Containerpfad abweichen; bei leerer Ansicht niemals den bestehenden Stand ungeprüft ersetzen.
- UI-Prüfung: eigener Speicherort über `ATLAS_TEST_STORE`; nie normale Nutzerdaten für Schreibtests verwenden.
- Unveränderte Quellkopie: `local-data/imports/rosies-tagebuch-2026-09-22.json`, außerhalb von Git und Build-Bereinigung.
- Jede manuell exportierte Atlas-Sicherung enthält Importquelle, lokale Pläne, Tage, Einnahmezeiten und Gaben.
- Wiederherstellung ist in einen leeren oder nicht lesbaren Arbeitsstand möglich. Bestehende lesbare Daten werden nicht beiläufig überschrieben.

## Spätere Zugriffe

Notizen/Links werden ein eigener Baustein mit eigenen Datensätzen und Zugriffsfunktionen. Mac, iPhone, eine mögliche Web-Oberfläche und ChatGPT sollen künftig über fachliche Schnittstellen zugreifen. Keine direkten Datenbankzugänge für die KI, keine pauschale Freigabe sämtlicher Inhalte. Rechte, lesende/schreibende Aktionen und sichere Wiederholbarkeit von Schreibaufrufen werden vor der tatsächlichen Anbindung festgelegt. Noch kein VPS, Authentifizierungsanbieter oder Synchronisierungsdienst ausgewählt.

## Fortsetzung und aktueller Datenstand

Die native Übergabeprüfung ist abgeschlossen. Der normale Atlas-Stand enthält echte Historie und kann inzwischen zusätzliche lokale Änderungen von Carlos enthalten. Er darf nicht mehr als wegwerfbarer Teststand behandelt werden. Entscheidungen, präzise Grenzen, getrennte Testpfade und Wiederaufnahme stehen in [UEBERGABE.md](UEBERGABE.md).

Zum späteren Geräteabgleich: [Arbeitsentwurf, noch nicht beschlossen](SYNC-ENTWURF.md).
