# Geräteabgleich

Mac und iPhone gleichen über iCloud ab (Carlos, 20. Oktober 2026, #102; ersetzt den früheren eigenen Server). Zugang von
außen (KI, andere Dienste) nur über den MCP-Server in der Mac-App; er sieht den zuletzt abgeglichenen Mac-Stand.

## Grundsätze

- Jedes Gerät schreibt zuerst lokal und hält eine vollständige Kopie aller Atlas-Daten (Suche ohne Netz, spätere
  Siri-/KI-Fragen). Erfassung funktioniert immer offline; der Abgleich darf warten.
- Jeder Datensatz hat eine stabile UUID. Hochladen ist wiederholungssicher; ein erneuter Versuch erzeugt keinen
  zweiten Eintrag. Löschungen sind Löschvermerke; ein länger offline gewesenes Gerät belebt nichts wieder.
- Unbekannte Datenformate werden nicht angezeigt und nicht überschrieben.
- GRDB statt SwiftData: versionierte Migrationen, volle Kontrolle über den Abgleich, direkt prüfbare Datenbankdateien.
- Wartungsziel etwa 30 Minuten pro Woche; keine regelmäßigen Reparaturabende.

## Aufbau

Die früheren Serverfunktionen `push_*` sind auf dem Gerät nachgebildet (`AtlasCloud/Rules/`, je Bereich eine Datei):
gleiche Antworten (`ok`, `stale`, `conflict`), gleiche Versions-, Lösch- und Konfliktregeln, gleiche Fehlercodes.
Die Regeln sind seit der Serverabschaltung die einzige Fassung (frühere SQL-Migrationen in der Git-Historie); Rundlauftests je Bereich prüfen Parameter und Antworten. iCloud (CloudKit,
private Datenbank, Zone „Atlas“, je Zeile ein Datensatz `AtlasRow`) ist nur der Speicher.

- **Schreiben:** Entscheidung auf einem vollständig eingelesenen Stand mit gemeinsamer Revisionszeile. Hauptänderung,
  abhängige Änderungen und neue Revision gehen in einem atomaren Batch (`ifServerRecordUnchanged`). Schreibt ein anderes
  Gerät gleichzeitig, wird der Stand nachgeladen und die Entscheidung wiederholt. Eine Operation ist auf 199 Fachzeilen
  plus Revisionszeile begrenzt und bricht darüber vor dem Schreiben ab.
- **Lesen:** Jeder Durchlauf holt die iCloud-Änderungen in eine lokale Abbildung (`CloudMirror`, eigene Folge
  `change_seq`); die Bereiche lesen daraus „alles seit meinem Cursor“.
- **Anstöße:** Mac und iPhone registrieren alle verfügbaren Bereiche vor dem ersten Abgleich. Beim Aktivieren,
  nach lokalen Änderungen, bei Netzwechsel und auf ein stilles iCloud-Signal wird abgeglichen. Der regelmäßige
  Abgleich pausiert im Hintergrund. Ein Wechsel zu `.inactive` allein löst keinen Abgleich aus.
- **Erstübernahme:** Ein wiederholbarer Import erhält Zeitstempel, bestätigte Versionen und Löschvermerke. Ein später hinzukommendes Altgerät belebt nichts wieder und ersetzt keine
  in iCloud bearbeitete Fassung.
- **Konto:** Ein anderes iCloud-Konto stoppt den Abgleich (rote Anzeige), statt Daten zu vermischen. Fehlt die Zone,
  lädt das Gerät seinen Stand über eine dauerhafte Wiederaufnahmeliste neu hoch.
- **Umgebungen** – Atlas nutzt Production, Atlas Beta (iPhone und Mac) Development. Eigene Prüfspeicher
  bleiben offline. Für eine getrennte Mac-Beta-Prüfung übergibt das Startskript sowohl die Freigabe
  `ATLAS_BETA_CLOUD_TEST=1` als auch einen eigenen Zonennamen ungleich `Atlas` an die App.
  `ATLAS_NOTES_OFFLINE=1` hat immer Vorrang. Siehe [Entwicklungsanleitung](ENTWICKLUNG.md).
- **Umstieg** – Der Abgleich in `AtlasCloud/Sync/` koordiniert Rosie, Gassi, Pflege, Privat und Gesundheit.
  Jeder Bereich behält seine IDs, Lesestände und offenen Änderungen. Die Abgleichsdatei, ihre Kontobindung
  und die Wiederaufnahmeliste bleiben am selben Ort. Die frühere Notizdatenbank und vorhandene iCloud-Notizen
  werden nicht gelöscht. Es gibt keine Notizbearbeitung oder automatische Papierkorbleerung mehr.
  Anmerkungen an einzelnen Einträgen bleiben Bestandteil des jeweiligen Bereichs.
- **Abgelehnte Einträge** – Bei ungültigen Werten (`22023`) laufen die übrigen Bereiche weiter.
  Der Gesamtabgleich bleibt gestört. Konto-, Netz- und Revisionsfehler stoppen den Durchlauf.
- **Sicherung:** iCloud ist kein Backup; die Mac-App sichert täglich alle Datenbanken ([Entwicklung](ENTWICKLUNG.md#icloud-abgleich)).

Gerätelokal, nicht abgeglichen: geplante Fütterungen (Vormerkungen), Richtzeiten, private Routinen-Einstellungen,
Erinnerungen.

## Konfliktregeln

- **Ereignisse** (Fütterungen, Gaben, Erledigungen, Gewichte, Einnahmen): Die zuletzt bearbeitete Fassung gewinnt,
  maßgeblich ist der Bearbeitungszeitpunkt auf dem Gerät, nicht die Ankunft. Eine verspätet hochgeladene ältere
  Änderung überschreibt keine neuere.
- **Pläne, Einnahmezeiten, Aufgaben, Zielgewichte, Tracker, Gesundheit:** versionsgeprüft gegen die Ausgangsversion.
  Bei Konflikt gilt die gespeicherte Fassung; die App meldet, dass die Änderung nicht übernommen wurde.
  Das gilt auch, wenn eine bearbeitete Pflegeaufgabe, ein Tracker oder ein Zielgewicht auf dem anderen Gerät
  gelöscht wurde. Haben beide Geräte gelöscht, entfällt dieser Hinweis.
  Mac und iPhone bündeln die Hinweise nach dem Abgleich. Weitere Hinweise warten in der laufenden App,
  bis die sichtbare Meldung bestätigt ist.
- **Doppeleinträge:** Zwei selbständig erfasste Ereignisse für dieselbe geplante Mahlzeit oder Einnahmezeit werden nicht
  zusammengeführt, sondern sichtbar als möglicher Doppeleintrag markiert; Zeitnähe allein erlaubt kein stilles Löschen.
- Abgeschlossene Fütterungen behalten Menge und damalige Energiedichte; Planänderungen wirken nur auf Offenes.
- Ereigniszeit und Übertragungszeit bleiben getrennt; Tageszuordnung `Europe/Berlin`.

## Anzeige

Grün setzt einen bestätigten Abgleich aller fünf Bereiche innerhalb der letzten drei Minuten und
null ausstehende Änderungen voraus. Fehlt ein Speicher oder schlägt das Zählen fehl, steht bei
„Ausstehend“ der Wert „Unbekannt“. Erst ein erfolgreicher Abgleich kann wieder Grün ergeben.
Scheitern zugleich der iCloud-Start und das Lesen eines Bereichs, zeigen die Details beide Ursachen.
Nach der Rückkehr aus dem Hintergrund prüft die App den Stand erneut.

Gelb steht für einen offenen, ungeklärten oder unterbrochenen Abgleich. Ein anhaltender Fehler
wird nach zehn Minuten rot. Fehlende Anmeldung, ein anderes iCloud-Konto und voller iCloud-Speicher
werden sofort rot mit eigenem Hinweis angezeigt.

Während einer [Gassirunde](GASSI.md#speicher-und-abgleich) kann die Anzeige grün sein. Die Runde selbst
und ihr Startwetter zählen zum Abgleich. Die laufende GPS-Route bleibt bis zum Ende lokal und zählt erst
dann als ausstehend. Löschungen zählen sofort.
