# Geräteabgleich – Entscheidungen

## iCloud-Abgleich (Issue #102)

**Entscheidung (Carlos, 20. Oktober 2026):** Der Abgleich zieht vom eigenen Server auf iCloud um. Das ersetzt die frühere
Entscheidung „eigener VPS statt CloudKit“ vom 23. September. Zugang von außen (KI, andere Dienste) nur noch über den
lokalen MCP-Server am Mac; er sieht den zuletzt abgeglichenen Mac-Stand. Abwägung und Freigaben im Issue.

**Aufbau:** Die lokalen GRDB-Datenbanken bleiben unverändert (kein SwiftData). Die früheren Serverfunktionen `push_*`
werden auf dem Gerät nachgebildet (`AtlasCloud/Rules/`, je Bereich eine Datei): gleiche Antworten (`ok`, `stale`,
`conflict`), gleiche Versions-, Lösch- und Konfliktregeln, gleiche Fehlercodes. iCloud (CloudKit, private Datenbank,
Zone „Atlas“, je Zeile ein Datensatz `AtlasRow`) ersetzt nur den Speicher. Damit gelten alle Fachregeln unten weiter.

- Schreiben: Entscheidung auf einem vollständig eingelesenen Stand mit gemeinsamer Revisionszeile.
  Hauptänderung, abhängige Änderungen und neue Revision werden in einem atomaren CloudKit-Batch bestätigt
  (`ifServerRecordUnchanged`). Bei einem konkurrierenden Gerät wird der gesamte Stand nachgeladen und die
  Entscheidung wiederholt. Damit gelten Regeln über mehrere Zeilen auch zwischen zwei Geräten.
- Lesen: Jeder Durchlauf holt die iCloud-Änderungen in eine lokale Abbildung (`CloudMirror`, eigene Nummernfolge
  `change_seq`); die Bereiche lesen daraus wie früher „alles seit meinem Cursor“.
- Anstöße wie bisher, dazu ein stilles iCloud-Signal statt der Server-Echtzeit.
- Erstübernahme: Ein eigener, wiederholbarer Import erhält historische Zeitstempel, bestätigte Altversionen und
  Löschvermerke. Ungelöste Notizkonflikte behalten beide Fassungen. Erst danach starten normale Uploads.
  Ein später hinzukommendes Altgerät darf gelöschte Einträge nicht wiederbeleben und keine inzwischen in iCloud
  bearbeitete Fassung durch seinen alten Stand ersetzen.
- Papierkorb der Notizen: Die tägliche Leerung des Servers übernimmt einmal am Tag irgendein Gerät.
- Ein anderes iCloud-Konto auf dem Gerät stoppt den Abgleich (rote Anzeige), statt Daten zu vermischen. Fehlt die Zone
  (iCloud-Daten der App gelöscht), lädt das Gerät seinen bekannten Stand über eine dauerhafte Wiederaufnahmeliste
  neu hoch. Ein Abbruch oder Neustart verliert den noch fehlenden Bestand nicht.
- Gültigkeitsprüfungen der Parameter und Fachbedingungen bleiben erhalten. Eine einzelne atomare Operation
  ist auf 199 Fachzeilen plus Revisionszeile begrenzt; darüber bricht sie vor dem Schreiben mit Fehler ab.
- Sicherung: iCloud ist kein Backup. Die Mac-App sichert täglich alle Datenbanken ([Entwicklung](ENTWICKLUNG.md#icloud-abgleich)).
- Umgebungen: Atlas nutzt die Produktions-, Atlas Beta (iPhone und Mac) die Entwicklungsumgebung. Prüfinstanzen mit
  `ATLAS_TEST_STORE` bleiben offline.

**Umstellung der echten Daten (nach Prüfung in der Beta, eigene Freigabe):** Schema in der CloudKit-Konsole in die
Produktionsumgebung übernehmen → Mac, iPhone und Server sichern → `ATLAS_SYNC_BACKEND = icloud` in
`config/AtlasServer.xcconfig` → Mac bauen und starten (lädt zuerst hoch) → iPhone aktualisieren → Zahl der Einträge je
Bereich vergleichen. Der Server bleibt bis zu Carlos' Freigabe lesbar; danach Abschaltung, Entfernen von Supabase aus
dem Projekt und Abschluss von #31.

## Bisheriger Abgleich über den eigenen Server (bis zur Umstellung)

Stand 6. Oktober 2026. Ein gemeinsamer Abgleich über den eigenen Server `https://atlas.example.invalid` (Supabase auf example-host, HTTP und Realtime über Cloudflare) für alle Bereiche, auf Mac und iPhone produktiv: Notizen (seit 26. September), Fütterung und Medikamente (Umstieg 26. September, [Plan](FUETTERUNG-ABGLEICH.md)), Gassi (27. September, [GASSI-CONTRACT.md](../server/notes-pilot/GASSI-CONTRACT.md)), Pflege und Gewicht (27. September, [CARE-CONTRACT.md](../server/notes-pilot/CARE-CONTRACT.md)), Privat (6. Oktober, [PRIVAT-CONTRACT.md](../server/notes-pilot/PRIVAT-CONTRACT.md)). Richtung aus dem Entscheidungsinterview vom 23. September, technische Umsetzung am 25./26. September mit Carlos präzisiert. ChatGPT-Anbindung zurückgestellt (#6, #63), Custom-GPT-Weg verworfen. Externes Backup offen (#31).

## Freigegebene Servervorbereitung vom 26. September

Offizielles Supabase-Self-Hosting per Docker Compose mit gepinnten Versionen: Postgres, PostgREST, Auth, Kong, Realtime, Studio und Meta. Storage/imgproxy aus; Analytics, Edge Functions und Pooler für diesen Pilot nicht benötigt. Öffentlich ausschließlich die benötigten API-Routen unter `https://atlas.example.invalid` über Cloudflare Tunnel; keine neuen eingehenden Ports. Studio, Postgres und Kong-Admin bleiben privat. Bestehende SSH-, ufw-, Tailscale-, fail2ban- und SimpleLogin-MX-Konfiguration erhalten.

Notizen sind bereichsübergreifend, optional zugeordnet über `area = rosie | arbeit | privat | null`. Bereichsänderungen einschließlich Zuordnung durch ChatGPT sowie Tag-Änderungen unterliegen derselben Versions- und Konfliktregel wie Textänderungen. Tags sind mehrere freie Bezeichnungen, der Bereich bleibt einzeln. Die Migration `007-note-tags.sql` (seit 1. Oktober 2026 auf dem Server) ergänzt `tags text[]` und `push_note_v2`; alte Clients erhalten Tags bei ihren Änderungen. Neue Clients setzen diese Migration voraus: gegen einen Server ohne sie schlägt der gemeinsame Abgleich (auch Rosie/Gassi/Pflege) sichtbar fehl, lokale Änderungen bleiben ausstehend.

`#Tag` im Text (iPhone Design D, ohne Schemaänderung): Das Tag-Feld bleibt die gespeicherte und abgeglichene Wahrheit; der Text ergänzt es nur. Als Tag gilt `#` am Wortanfang (Textanfang, nach Leerraum, Klammer oder Anführungszeichen) gefolgt von Buchstaben (auch Umlaute), Ziffern, `_` und `-` zwischen diesen, mit mindestens einem Buchstaben; `#` in Links und Wörtern, `#1` und Überschriften wie `# Titel` zählen nicht. Doppelte Tags werden ohne Rücksicht auf Groß-/Kleinschreibung zusammengefasst (erste Schreibweise; vorhandene Schreibweise im Feld bleibt). Übernommen werden nur neu getippte Tags (beim Sichern bzw. kurz nach dem Tippen); Öffnen oder anderes Bearbeiten einer älteren Notiz gibt ihr keine Tags. Löschen eines `#Tag` aus dem Text entfernt ihn aus dem Feld nur, wenn er beim Öffnen in Text und Feld stand oder im Text getippt wurde; Tags nur im Feld bleiben und sind einzeln entfernbar. Regeln und Tests: `NoteTextTags` in `AtlasNotes/Logic/NoteTags.swift`.

Ein Auth-Konto für Carlos, öffentliche Registrierung aus. ChatGPT erhält einen eigenen widerrufbaren Schlüssel zum Lesen, Anlegen und versionsgeprüften Ändern, ohne Löschrecht. ChatGPT-Anbindung auf Carlos’ Entscheidung zurückgestellt, Custom-GPT-Weg verworfen; Plugin/MCP wird derzeit nicht umgesetzt. Die vorbereitete Serverrolle ist keine fertige ChatGPT-Integration. Secrets ausschließlich serverseitig in geschützten Dateien; `service_role` bleibt auf dem Server. Täglicher lokaler `pg_dump` reicht für den heutigen Testpilot, externes Backup bleibt offen.

[Servervorbereitung und Schnittstellenvertrag](../server/notes-pilot/README.md) enthalten den tatsächlichen Stand und die noch ausstehenden Prüfungen. SSH aktuell erfolgreich geprüft; sudo benötigt Carlos' Passwort. Carlos hat Docker/Compose installiert; Installation und laufender Docker-Dienst geprüft. cloudflared installiert. Alle Container gesund; lokale API samt Auth-Testkonto, Konflikten, Bereichszuordnung, Schlüsselwiderruf und Realtime-WebSocket erfolgreich geprüft. Täglicher lokaler Dump aktiv, Notizen daraus separat wiederhergestellt und verglichen. Carlos hat sein Konto angelegt. Öffentliche API einschließlich Rechte-/Konflikttests und Realtime geprüft, Cloudflare-Cache-Bypass aktiv. Die tatsächliche ChatGPT-Verbindung ist zurückgestellt.

## Entschieden

- Gemeinsame Datenbasis auf dem eigenen VPS, keine zusätzlichen SaaS-Abos. CloudKit ist nicht die bevorzugte Basis. Externe Geräte/Services sollen unabhängig von eingeschalteten Apple-Geräten zugreifen können.
- Konkrete Ziele: Notizen/Leselinks suchen und zusammenfassen; Tierarzttermine und frühere Beobachtungen zusammen mit Gassidaten aufbereiten. Lesende und schreibende ChatGPT-Zugriffe auf erfundene Notizen sind zurückgestellt; spätere Zugriffe auf echte Fachbereiche (z. B. diktierte Fütterung oder Tierarztnotiz) bleiben separat.
- Begrenzte Rechte je Service/Fachbereich. Eine Prüfliste für KI-Schreibvorschläge ist eine spätere Gestaltungsentscheidung, kein bereits beschlossenes Freigabeschema.
- Technische Grundlage für den Pilot (25. September): lokal SQLite über GRDB auf jedem Gerät, Server selbst gehostetes Supabase (Postgres, PostgREST, Auth) auf dem VPS, dazwischen ein eigener schlanker Abgleich über die REST-Schnittstelle. Kein PowerSync im Pilot: Für einen einzelnen Nutzer ist ein zusätzlicher Dienst mit eigener Regelsprache mehr Betrieb als Nutzen. PowerSync bleibt später nachrüstbar, ohne Server- oder lokale Datenbank zu wechseln.
- GRDB statt SwiftData: explizite, versionierte Schemamigrationen, volle Kontrolle für den eigenen Abgleich, direkt prüfbare Datenbankdatei. Die bisherige JSON-Datei ist kein Zielformat; sie bleibt nur bis zur geprüften Übernahme der Fütterungsdaten.
- ChatGPT im Web erreicht den Server nicht über Tailscale. Für die ChatGPT-Anbindung braucht der Pilot eine öffentliche HTTPS-Adresse mit echter Anmeldung und begrenzten Rechten; Tailscale bleibt für eigene Geräte und Administration.
- Jedes Gerät hält eine vollständige lokale Kopie aller Atlas-Daten, nicht nur die für seine Ansichten nötigen (26. September 2026). Grundlage für Suche ohne Netz sowie Siri/Apple Intelligence und KI-Fragen zu Inhalten, die gerade nicht angezeigt werden. Ob große Anhänge (Fotos, PDFs) später erst bei Bedarf geladen werden, ist offen.
- Wartungsziel: etwa 30 Minuten pro Woche im Normalbetrieb, keine Garantie bei Störungen. Regelmäßige Reparaturabende sind nicht akzeptabel. Lokale Erfassung funktioniert bei Serverausfall weiter; Abgleich darf bis zur Reparatur warten.
- Apple-Developer-Mitgliedschaft/Bereitstellung bleibt separat offen; kein Kauf erfolgt.

## Status und Bedienung

- Eigene Ansicht „System & Synchronisation“: letzter erfolgreicher Abgleich, ausstehende Änderungen, Konflikte, Servererreichbarkeit mit Messzeitpunkt, CPU/RAM/Speicher, Dienststatus, Backupstand und Wartungsbedarf.
- Dauerhaft kleine farbige Anzeige mit Text oben in Mac und iPhone; Tippen/Klicken öffnet die Detailansicht.
- Grün nur bei ausreichend aktueller Bestätigung des übernommenen Serverstands und ohne ausstehende Änderungen/ungelöste Konflikte. Leere lokale Versandliste allein genügt nicht. Gelb bei ausstehendem/unbekanntem Abgleich, Offlinezustand oder Konflikt; Rot bei anhaltendem Fehler/erforderlicher Anmeldung.
- Laufender Empfang von Serveränderungen; ergänzende Prüfung etwa jede Minute während aktiver Nutzung. Sofortige Prüfung bei Öffnen, Aufwecken und Netzwechsel. Nicht nur einen HTTP-Ping prüfen, sondern Fortschritt/Aktualität des tatsächlichen Sync-Pfads. Genaue Fristen und technische Umsetzung im Pilot festlegen.
- Keine garantierten Sekundentakte im iOS-Hintergrund; bei Wiederaufnahme zunächst prüfen statt altes Grün anzeigen. Eine Sekunde Übertragungszeit ist kein Versprechen.
- Beszel als Kandidat für Ressourcen-/Dienstmessung; native Atlas-Zusammenfassung noch zu bauen. Update-/Backupstatus zusätzlich anbinden. Keine Installation erfolgt.

## Ziel

Mac und iPhone können unabhängig vom Netz speichern. Beim nächsten Kontakt werden Änderungen abgeglichen. Die bestehende lokale JSON-Datei wird nicht als gemeinsam beschreibbare Datei in einen Cloud-Ordner gelegt: Zwei Geräte könnten sich dabei unbemerkt überschreiben.

## Ablauf des eigenen Abgleichs

1. Die App schreibt immer zuerst lokal. Jeder Datensatz hat eine stabile UUID; geänderte Zeilen tragen eine Markierung „noch hochzuladen“ (`synced`-Flag), bis der Server sie bestätigt. Offline-Erfassung ist damit auf beiden Geräten jederzeit möglich.
2. Hochladen ist wiederholungssicher (Upsert über die UUID). Ein erneuter Versuch darf dieselbe Fütterung, Gabe oder Notiz nicht doppelt erzeugen.
3. Der Server vergibt jeder Änderung einen eigenen Änderungszeitpunkt bzw. eine fortlaufende Nummer. Jedes Gerät holt alles seit seinem zuletzt bestätigten Stand und übernimmt es lokal in einer Transaktion. Das `synced`-Flag allein regelt nur das Hochladen, nicht das Herunterladen.
4. Löschungen sind technisch Löschvermerke (`deleted_at`), auch wenn die Oberfläche einfach „löschen“ zeigt. Ein länger offline gewesenes Gerät darf gelöschte Einträge nicht wiederbeleben.

## Fachliche Konfliktregeln vor Implementierung

- Fütterungen und Medikamentengaben: Bei Änderungen desselben Eintrags gewinnt die zuletzt gespeicherte Fassung (Last-Write-Wins). Bei einem einzelnen Nutzer sind echte Konflikte hier praktisch ausgeschlossen.
- Notizen: Jede Notiz trägt eine Versionsnummer. Trifft eine Änderung auf eine inzwischen geänderte Fassung (z. B. ChatGPT-Änderung während Offline-Bearbeitung), bleiben beide Fassungen erhalten und werden zur Auflösung angeboten. Kein stilles Überschreiben.
- Verschiedene neu erfasste Ereignisse werden zusammengeführt. Zwei selbständig erfasste Ereignisse für dieselbe geplante Mahlzeit/Gabe sind ein möglicher Doppelteintrag und müssen sichtbar geprüft werden; Zeitnähe allein erlaubt kein stilles Löschen.
- Zwei Änderungen am selben Plan benötigen einen Vergleich mit der gemeinsamen Ausgangsversion. Kein pauschales „letzter Zeitstempel gewinnt“.
- Abgeschlossene Fütterungen behalten Menge und damalige Energiedichte. Planänderungen wirken auf offene Mahlzeiten. Eine Korrektur darf den Eintrag für Carlos sichtbar direkt überschreiben; eine Korrekturhistorie ist nicht gefordert.
- Medikamentengaben sind eigenständige Ereignisse. Plan, tatsächliche Gabe, Korrektur und Rücknahme bleiben unterscheidbar.
- Uhrzeit des Ereignisses und Zeitpunkt der Übertragung bleiben getrennt. Die Tageszeitzone ist fachlich festzulegen; aktuell verwendet Atlas Europe/Berlin.
- Unbekannte Datenversionen dürfen nicht mit einer älteren App überschrieben werden.

## Noch zu entscheiden

Geräteentzug, dauerhafte iPhone-Bereitstellung (seit 16.10.2026 bezahlter Entwickler-Account, Profile ein Jahr), externes Backupziel und Wiederherstellung (später regelmäßiger `pg_dump` auf ein zweites Ziel, z. B. Hetzner Storage Box; nicht derselbe VPS), Statusfristen. Serverumfang, öffentlicher Zugang und Rollen sind oben eingegrenzt; ihre Serverimplementierung und öffentliche API-Prüfung sind erfolgt; der Mac-/iPhone-Abgleich der Notizen ist umgesetzt. Versionen im Client: GRDB 7.11.1, supabase-swift 2.55.2 (`project.yml`). ChatGPT-Anbindung zurückgestellt, Custom-GPT-Weg verworfen. Bestehende Repository-Grenzen und IDs helfen, sind aber kein fertiges Sync-System. VPS-Inventur und Bereinigung sind erledigt; siehe [VPS-STAND.md](VPS-STAND.md).

## Erster Pilot vor echter Datenübernahme

Eine kleine unabhängige Notizenfunktion auf Mac und normalem iPhone-17-Simulator bzw. später Gerät, ausschließlich erfundene Inhalte. Keine echte Fütterung migrieren.

- ChatGPT-Anbindung: am 26. September von Carlos zurückgestellt, Custom-GPT-Weg verworfen. Bei späterer Wiederaufnahme erfundene Notizen lesen, anlegen und ändern sowie die Übernahme auf Mac und iPhone prüfen; keine Integration eingerichtet.
- Bei späterer Wiederaufnahme der ChatGPT-Anbindung: Konflikt zwischen einer Offline-Bearbeitung auf Mac/iPhone und einer gleichzeitigen Änderung derselben Notiz über ChatGPT prüfen. Beide Fassungen erhalten und zur Auflösung anbieten.
- ✓ Offline auf beiden Geräten anlegen/ändern; App-Neustart übersteht ausstehende Änderungen (26. September, echter Flugmodus auf Carlos' iPhone).
- Server-Neustart und Verbindungsabbruch überstehen; danach vollständig abgleichen, ohne Duplikate. (Verbindungsabbruch geprüft, Server-Neustart während des Abgleichs noch nicht.)
- ✓ Unterschiedliche Notizen zusammen übernehmen. Gleichzeitige widersprüchliche Änderungen derselben Notiz als Konflikt erhalten; beide Fassungen zeigen, eine übernehmen oder gemeinsamen Text bearbeiten. Kein stilles Überschreiben. Der Konflikt erscheint nur auf dem Gerät mit der Offline-Änderung, weil nur dort die abgelehnte Fassung liegt; von Carlos am 26. September so bestätigt (kein Hochladen abgelehnter Fassungen).
- Löschungen nach längerer Offlinezeit nicht wiederbeleben. (Regel umgesetzt und per Test abgedeckt; Papierkorb 30 Tage; tägliche Serverleerung von Text/URL aktiviert, mit Versionserhöhung und neuer Änderungsnummer bei erhaltenem Löschvermerk.)
- Serveränderungen bei leerer lokaler Versandliste zuverlässig erkennen; unterbrochene Verbindung und festgefahrenen Abgleich in der Anzeige unterscheiden.
- Backup tatsächlich wiederherstellen, Dateninhalte vergleichen. Erst danach separate Entscheidung zur echten Datenübernahme.

## Recherchequellen

Bei der Recherche am 23. September blieb Supabase bevorzugt; PowerSync wurde am 25. September aus dem Pilot genommen und bleibt spätere Option; PocketBase wegen Reifewarnung/fehlendem offiziellem Swift-SDK und Appwrite wegen Betriebsumfang ohne fertigen nativen Offline-Sync nicht bevorzugt.

- https://supabase.com/docs/guides/self-hosting/docker
- https://github.com/groue/GRDB.swift
- https://docs.powersync.com/client-sdks/reference/swift
- https://docs.powersync.com/architecture/client-architecture
- https://docs.powersync.com/configuration/app-backend/setup
- https://powersync.com/legal/licensing-terms
- https://beszel.dev/guide/what-is-beszel
- https://beszel.dev/guide/rest-api (API kann sich bei Minor-Releases ändern)
