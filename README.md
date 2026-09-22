# Atlas

Persönliche native Mac-App für unabhängige Lebens- und Arbeitsbereiche. Rosie ist der erste Bereich; Atlas ist keine reine Hunde-App.

**Neuer Chat: zuerst [AGENTS.md](AGENTS.md) und [die Übergabe](docs/UEBERGABE.md) lesen.** Dort stehen Entscheidungen, Datenpfade, Prüfungen, Grenzen und der konkrete Wiedereinstieg.

## Entschieden

- **Fokus ist die Grundlage:** aufgeräumte Startseite, klappbare Seitenleiste, Bereichswechsel unten und richtige Unterseiten. Neutrale Texte ohne Werbesprache.
- **Fütterung zuerst:** direkt auf der Startseite Gramm-Mengen bearbeiten und „Gefüttert“ bestätigen. Keine Liste letzter Einträge.
- **Medikamente unabhängig:** eigene Einnahmezeiten und tatsächliche Gabe-Zeitstempel, nicht an einzelne Mahlzeiten gebunden.
- **Einmalige Historienübernahme, kein Live-Abgleich.** Carlos nutzt die Web-App bis zum endgültigen Wechsel weiter. Atlas ist derzeit zur lokalen Erprobung bereitgestellt; lokale Änderungen bleiben erhalten.
- **Feine Modularität:** klare Zuständigkeiten auch innerhalb eines Fachbereichs; Fachmodelle, Berechnung, Speicherung, Import und Darstellung getrennt. Keine Pflicht zu einer Datenbank oder einem Paket je Einzelwert.

## Stand am 22. September 2026

Das echte Xcode-Projekt `AtlasLayouts.xcodeproj` baut **Atlas.app**. Die App startet mit Fokus; ältere Entwürfe bleiben im separaten Fenster „Atlas · Designstudien“. Carlos hat Fokus gewählt, die neue funktionale Umsetzung aber noch nicht im Detail abgenommen.

Vorhanden: lokal gespeicherte Fütterungen, bearbeitbare Vorschläge mit manuellen Fixierungen, Tagesauswahl und Verlauf, zusätzliche Fütterung, explizite Mengen-/Zeitkorrektur, neue Kalorienpläne ab einem noch nicht angelegten Tag; unabhängige Medikamenten-Einnahmezeiten, Bestätigung und Rücknahme von Gaben; Historienimport, Sicherungsexport und geschützte Wiederherstellung.

Übernommen wurden **40 Tage, 129 Mahlzeit-Datensätze, 392 Futterpositionen und 111 Medikamenten-Einträge**, davon 103 mit Gabe-Zeitstempel. Die Web-App wurde nicht verändert. Der normale Atlas-Datenstand enthält die Originalhistorie und den übernommenen aktuellen Plan; die Schreibprüfungen erfolgten separat. Inzwischen können darin eigene lokale Änderungen von Carlos liegen: nicht auf den Auslieferungszustand zurücksetzen.

## Ausprobieren

Im Finder **`build/Atlas.app`** öffnen.

- **Übersicht:** heutige Fütterung; nach dem Tagesplan bei Bedarf eine zusätzliche Portion erfassen.
- **Futter:** Tag auswählen, editierbare Einträge korrigieren oder neuen Plan anlegen.
- **Medikamente:** unabhängige Einnahmezeiten einrichten, Gaben bestätigen und importierte Historie ansehen.
- **Daten & Sicherung:** Importstand prüfen, vollständige Sicherung exportieren oder in einen leeren/nicht lesbaren Stand zurückspielen.

Normale Daten: `~/Library/Application Support/Atlas/feeding-v1.json`. Die unveränderte Importquelle liegt zusätzlich in `local-data/imports/rosies-tagebuch-2026-09-22.json` und ist in jeder Atlas-Sicherung eingebettet. Daten und Teststände sind von Git ausgeschlossen.

## Geprüft und offen

Mac-Build und neun gezielte Logik-/Integrationsprüfungen erfolgreich. In der laufenden App geprüft: Import, manueller Mengenausgleich, Speichern, Korrektur, alte Tage ohne erfundene Energiewerte, neuer Plan, unabhängige Medikamentengabe, Neustart, erster Sicherungsexport nach Neustart und Inhalt der Sicherung. Danach normale App mit Originalhistorie ohne Testeinträge erneut geöffnet. Die vorübergehende Mac-Sperre ist erledigt; keine ausstehende Entsperrung oder technische Abschlussprüfung aus diesem Chat.

Noch offen: Carlos' Bedienfeedback und der endgültige Wechsel. Ein erneuter Import darf bestehende lokale Änderungen nicht überschreiben; ein sicherer Wechselablauf muss dafür vorbereitet werden. Alte Gramm-Pläne sind lesbar, nicht vollständig bearbeitbar. Kein Editor aller historischen Planversionen, keine freie rückwirkende Neuanlage fehlender Gaben/Mahlzeiten, keine Erinnerungsfunktion. Weitere Einschränkungen stehen in der Übergabe.

Gassi, Tierarzt und Versicherung sind in der normalen App noch nicht eingerichtet; Beispielabläufe liegen in den Designstudien. Später vorgesehen: Gassi-Tageszusammenfassung, nur offene Versicherungsfälle sowie nächster Tierarzttermin mit Notizvorschau. Gassi-Tracking gehört in den iPhone-Begleiter, Nachträge/Korrekturen in den Verlauf.

Notizen/Links für Mac und mobil, ChatGPT-/KI-Zugriff und eventuell eine kleine Web-Oberfläche bleiben vorgemerkt. Kein Server, Sync, Mehrgerätebetrieb oder entsprechende Anbindung umgesetzt. Die konkrete nächste Arbeit ergibt sich aus Carlos' neuer Nachricht; Zukunftsideen sind keine pauschale Bauanweisung.

## Technik und Dokumentation

- `project.yml` ist die XcodeGen-Quelle; Projekt/Scheme heißen intern weiterhin `AtlasLayouts`. Produkt: Atlas 0.1.0, Build 1; macOS 26+, Swift 6.
- Fachlogik liegt unter `AtlasLayouts/Domain`, Abläufe unter `State`, Datei-/Importadapter unter `Infrastructure`, Oberflächen unter `Features` und `App`.
- Lokale versionierte JSON-Datei hinter einer Repository-Schnittstelle; endgültige Datenbankarchitektur offen. Keine zusätzlichen App-Bibliotheken.
- Git: `main`, kein Remote. `build/`, `.build/` und `local-data/` werden nicht eingecheckt.

[Übergabe mit Build-/Testbefehlen](docs/UEBERGABE.md) · [Aufbau und Datenübernahme](docs/AUFBAU-UND-DATENUEBERNAHME.md) · [Futterlogik](docs/FUTTERLOGIK-REFERENZ.md) · [Quellen und Werkzeuge](docs/QUELLEN-UND-WERKZEUGE.md)
