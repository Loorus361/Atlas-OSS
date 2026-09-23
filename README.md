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

Vorhanden: lokal gespeicherte Fütterungen, bearbeitbare Vorschläge mit manuellen Fixierungen, Tagesauswahl im Verlauf, zusätzliche Fütterung, explizite Mengen-/Zeitkorrektur, direkt bearbeitbare Kalorienpläne ab heute mit automatischem Prozentausgleich; unabhängige Medikamenten-Einnahmezeiten, Bestätigung und Rücknahme von Gaben; Historienimport, Sicherungsexport und geschützte Wiederherstellung.

Übernommen wurden **40 Tage, 129 Mahlzeit-Datensätze, 392 Futterpositionen und 111 Medikamenten-Einträge**, davon 103 mit Gabe-Zeitstempel. Die Web-App wurde nicht verändert. Der normale Atlas-Datenstand enthält die Originalhistorie und den übernommenen aktuellen Plan; die Schreibprüfungen erfolgten separat. Inzwischen können darin eigene lokale Änderungen von Carlos liegen: nicht auf den Auslieferungszustand zurücksetzen.

## Ausprobieren

Im Finder **`build/Atlas.app`** öffnen. Neu bauen und starten: `./script/build_and_run.sh` (auch als lokaler Codex-Run-Knopf hinterlegt).

- **Übersicht:** Gramm-Empfehlung je Sorte; Schnellkorrektur −10/−1/+1/+10 g, manueller Kalorienausgleich und „Gefüttert“. Medikamente direkt bestätigen oder eine einzelne Gabe erfassen.
- **Futter:** immer heute, Datumsauswahl im Verlauf. Bestehenden Plan bearbeiten, Anteile automatisch auf 100 % ausgleichen, Tagesmengen vorab sehen. Änderungen ab heute erhalten bereits gefütterte Werte. Einträge korrigieren oder nach Bestätigung wieder öffnen.
- **Medikamente:** Einnahmezeiten einrichten/bearbeiten, einzelne Gaben erfassen, tatsächliche Menge und Uhrzeit korrigieren oder irrtümliche Gaben zurücknehmen. Importierte Namen und eindeutige Plandosierungen stehen im Formular bereit; bei Einzelgaben genügt die tatsächliche Uhrzeit. Tageszeiten werden nur für regelmäßige Einnahmepläne festgelegt.
- **Einstellungen** unten in der Seitenleiste bzw. **⌘,**: Daten & Sicherung mit sichtbarem Speicherpfad, Finder-Verknüpfung, Importstand, Export und geschützter Wiederherstellung.

Normale Daten: `~/Library/Application Support/Atlas/feeding-v1.json`. Die unveränderte Importquelle liegt zusätzlich in `local-data/imports/rosies-tagebuch-2026-09-22.json` und ist in jeder Atlas-Sicherung eingebettet. Daten und Teststände sind von Git ausgeschlossen. Dateiname bleibt aus Kompatibilitätsgründen `feeding-v1.json`; das neue interne Schema ist Version 2. Vor dem ersten Umschreiben von Version 1 bleibt zusätzlich eine dauerhafte `.schema-1-backup`-Datei erhalten.

## Geprüft und offen

Mac-Build und 15 gezielte Logik-/Integrationsprüfungen erfolgreich. Sie prüfen Berechnungen, Import, Speichern, Korrekturen und Wiederherstellung; sie sind kein Nachweis für Gestaltungsqualität. Zusätzlich geprüft: ältere Datenversion unverändert laden, erst beim Speichern auf Version 2 wechseln, ursprüngliche Bytes dauerhaft sichern und einzelne Gaben ohne erfundenen Zeitplan speichern. UI mit separater Prüfkopie geprüft: Planeditor, 60/40-Ausgleich, Futterdetails, Speichern mit erhaltenen abgeschlossenen Mahlzeiten, einzelne Gabe mit Uhrzeit, Verlaufskalender, Rückkehr zu heute, Einstellungen und zwei Fenstergrößen. Originaldaten per Prüfsumme unverändert. Die von Carlos geöffnete Web-App wurde nun auch direkt lesend angesehen; keine Web-Daten geändert.

Eigenes Dock-Icon integriert; [Asset und Entstehung](docs/design/APP-ICON.md). Die Formulare wurden nach Carlos' erneutem Gestaltungsfeedback überarbeitet. Sein Abschlussfeedback: Richtung verbessert, Datumsauswahlen weiterhin gestalterisch unbefriedigend; die Tagesnavigation im Verlauf springt beim Wechsel von heute auf gestern. Beides bleibt offen.

Überarbeitung am 23. September auf `codex/review-bedienung`: stabile Tagesnavigation mit dauerhaftem Heute-Knopf; gemeinsame aufklappbare Uhrzeitauswahl für Futterkorrektur, Einzelgabe und Gabenkorrektur. Der Tag bleibt bei Korrekturen fest. Beenden von Einnahmezeiten verlangt eine Bestätigung; Fütterungsrücknahme erklärt ausdrücklich den Verlust von Mengen und Uhrzeit. Die Futterseite verlinkt nicht mehr auf sich selbst. Die Futterkarte zeigt weniger doppelte Kalorienangaben und unterscheidet bestätigten Tagesstand, Entwurf und manuelle Fixierung; Gramm-Empfehlungen und ±1/±10 bleiben erhalten. Nur die Anzeige wird gerundet, Berechnung und gespeicherte Werte bleiben unverändert.

Prüfung: Mac-Build, 15 bestehende Tests sowie UI-Abläufe mit separater Prüfkopie erfolgreich; Übersicht/Futter und Verlauf bei etwa 1470 × 923 und 1107 × 777 Punkten geprüft, einschließlich beider Sidebarbreiten. Originaldaten per Prüfsumme unverändert. Nächster Schritt: Carlos beurteilt die überarbeitete Bedienung. Der Kalender wurde anschließend durch ein größeres Atlas-Monatsraster mit direkter Tagesauswahl ersetzt; die Uhrzeitauswahl bleibt nativ im Popover. Eine direkte Wiederaufnahme beendeter Einnahmezeiten und die Trennung des App-Rahmens von Rosie bleiben offen.

Der endgültige Wechsel von der Web-App bleibt offen. Ein erneuter Import darf lokale Änderungen nicht überschreiben. Alte Gramm-Pläne sind lesbar, nicht vollständig bearbeitbar; kein allgemeiner historischer Planeditor, keine freie rückwirkende Neuanlage fehlender Gaben/Mahlzeiten und keine Erinnerungsfunktion.

Gassi, Tierarzt und Versicherung sind in der normalen App noch nicht eingerichtet; Beispielabläufe liegen in den Designstudien. Später vorgesehen: Gassi-Tageszusammenfassung, nur offene Versicherungsfälle sowie nächster Tierarzttermin mit Notizvorschau. Gassi-Tracking gehört in den iPhone-Begleiter, Nachträge/Korrekturen in den Verlauf.

Notizen/Links für Mac und mobil, ChatGPT-/KI-Zugriff und eventuell eine kleine Web-Oberfläche bleiben vorgemerkt. Kein Server, Sync, Mehrgerätebetrieb oder entsprechende Anbindung umgesetzt. Die vorgeschlagene Richtung ist im [Sync-Arbeitsentwurf](docs/SYNC-ENTWURF.md) beschrieben; Dienst und Umsetzung sind nicht beschlossen. Die konkrete nächste Arbeit ergibt sich aus Carlos' neuer Nachricht; Zukunftsideen sind keine pauschale Bauanweisung.

## Uhrzeitprobe · noch nicht abgenommen

Der freigegebene Stand liegt auf `main` bei `8b3727c`. Branch `codex/inline-uhrzeit` erprobt direkte Stunden-/Minutenfelder statt Zeit-Popover in Korrekturen und Einzelgaben. Tab und Pfeiltasten werden unterstützt, ungültige Eingaben sperren Speichern. 18 Tests erfolgreich; Medikamentenkorrektur (99 gesperrt, Tab, Pfeil auf 09:16, Speichern) und Einzelgabeformular visuell geprüft. Nutzerdatei unverändert. Die Futterkorrektur nutzt denselben Baustein, wurde in diesem Schritt nicht separat durchgeklickt.

Rückweg auf Wunsch: Arbeitsstand sichern, `git switch main`, `./script/build_and_run.sh --verify`. Dabei keine Datenkopie zurückspielen; Schema und gespeicherte Datumswerte sind unverändert kompatibel. Die Probe nicht ohne Carlos' Gestaltungsfreigabe auf main übernehmen.

## Freigabe · 23. September

Carlos hat den bisherigen Stand einschließlich Kalender, Übersicht, Medikamentenbedienung und Verlauf für Commit und Merge auf `main` freigegeben. Die alternative direkte Uhrzeiteingabe wird separat erprobt; sie ist noch nicht abgenommen.

## Abgenommenes Kalenderdesign und Verlauf

Carlos hat den neuen Kalender ausdrücklich als gewünschte Gestaltungsrichtung bestätigt. Dieses Design beibehalten. Zurückgenommene Medikamentengaben erscheinen nicht mehr im sichtbaren Verlauf; nach Korrekturen wird nur die gültige Fassung gezeigt. Interne Rücknahmedaten bleiben erhalten. Build und Ablauf „gegeben → im Verlauf sichtbar → zurücknehmen → leerer Verlauf“ mit Prüfkopie erfolgreich; echte Daten unverändert.

## Ergänzendes Bedienfeedback · 23. September

- Neuer Kalender in allen Datumsschaltflächen: größere Tagesflächen, Monatsnavigation, Heute, direkte Auswahl ohne Fertig-Knopf; Datumsgrenzen bleiben wirksam.
- Neue Einnahmezeiten: Morgens, Mittags, Nachmittags, Abends. Historische „Zur Nacht“-Werte bleiben unverändert lesbar.
- „Medikament löschen“ entfernt nach Rückfrage die lokale Planung eines Medikaments ohne lokale Gaben. Auch zurückgenommene lokale Gaben verhindern das Löschen; dafür bleibt „Beenden“. Importquelle und importierte Historie werden nie gelöscht. Bei einem importierten Katalognamen bleibt der Name deshalb im Auswahlmenü verfügbar.
- Keine Navigationslinks mehr in den Fütterungs-/Medikamentenkarten der Übersicht; Navigation über die Seitenleiste.

Geprüft: Build, 17 Tests, Kalender bei zwei Fenstergrößen, Datumsauswahl und Monatswechsel, Datumsgrenzen im Einnahmeformular, Phosphatbinder aus Prüfplanung löschen und Nachmittags speichern. Quelle, Fütterungen und Gaben in der Prüfkopie unverändert; echter Datenstand per Prüfsumme unverändert. Carlos' echter Phosphatbinder-Eintrag wurde nicht gelöscht.

## Technik und Dokumentation

- `project.yml` ist die XcodeGen-Quelle; Projekt/Scheme heißen intern weiterhin `AtlasLayouts`. Produkt: Atlas 0.1.0, Build 2; macOS 26+, Swift 6.
- Fachlogik liegt unter `AtlasLayouts/Domain`, Abläufe unter `State`, Datei-/Importadapter unter `Infrastructure`, Oberflächen unter `Features` und `App`.
- Lokale versionierte JSON-Datei hinter einer Repository-Schnittstelle; endgültige Datenbankarchitektur offen. Keine zusätzlichen App-Bibliotheken.
- Git: `main`, kein Remote. `build/`, `.build/` und `local-data/` werden nicht eingecheckt.

[Übergabe mit Build-/Testbefehlen](docs/UEBERGABE.md) · [Aufbau und Datenübernahme](docs/AUFBAU-UND-DATENUEBERNAHME.md) · [Futterlogik](docs/FUTTERLOGIK-REFERENZ.md) · [Quellen und Werkzeuge](docs/QUELLEN-UND-WERKZEUGE.md)
