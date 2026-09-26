# Geräteabgleich – Entscheidungen und Pilot

Stand 25. September 2026. Richtung aus dem Entscheidungsinterview vom 23. September, technische Umsetzung am 25. September mit Carlos präzisiert; noch keine implementierte Synchronisierung. VPS-Bereinigung ausdrücklich beauftragt und abgeschlossen, Installation und Pilot noch nicht begonnen.

## Entschieden

- Gemeinsame Datenbasis auf dem eigenen VPS, keine zusätzlichen SaaS-Abos. CloudKit ist nicht die bevorzugte Basis. Externe Geräte/Services sollen unabhängig von eingeschalteten Apple-Geräten zugreifen können.
- Konkrete Ziele: Notizen/Leselinks suchen und zusammenfassen; Tierarzttermine und frühere Beobachtungen zusammen mit Gassidaten aufbereiten. Bereits im ersten Notizen-Pilot lesende und schreibende ChatGPT-Zugriffe auf erfundene Notizen; spätere Zugriffe auf echte Fachbereiche (z. B. diktierte Fütterung oder Tierarztnotiz) bleiben separat.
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

Konkrete Supabase-/GRDB-Versionen, minimierter Dienstumfang (welche Supabase-Dienste tatsächlich laufen), öffentliche Erreichbarkeit für ChatGPT, Anmeldung und Geräteentzug, konkrete ChatGPT-Anbindung und deren begrenzte Zugriffsrechte, Rechte und Schema, Pilot-iPhone-Bereitstellung, Backupziel und Wiederherstellung (regelmäßiger `pg_dump` auf ein zweites Ziel, z. B. Hetzner Storage Box; nicht derselbe VPS), Statusfristen. Bestehende Repository-Grenzen und IDs helfen, sind aber kein fertiges Sync-System. VPS-Inventur und Bereinigung sind erledigt; siehe [VPS-STAND.md](VPS-STAND.md).

## Erster Pilot vor echter Datenübernahme

Eine kleine unabhängige Notizenfunktion auf Mac und normalem iPhone-17-Simulator bzw. später Gerät, ausschließlich erfundene Inhalte. Keine echte Fütterung migrieren.

- ChatGPT-Anbindung gehört auf Carlos’ Wunsch vom 23. September 2026 bereits zum ersten Pilot: erfundene Notizen über ChatGPT lesen, anlegen und ändern; anschließend die korrekte Übernahme auf Mac und iPhone prüfen. Technischen Anbindungsweg und Rechte vor Umsetzung festlegen; noch keine Integration eingerichtet.
- Konflikt zwischen einer Offline-Bearbeitung auf Mac/iPhone und einer gleichzeitigen Änderung derselben Notiz über ChatGPT prüfen. Beide Fassungen erhalten und zur Auflösung anbieten.
- Offline auf beiden Geräten anlegen/ändern; App- und Geräte-Neustarts überstehen.
- Server-Neustart und Verbindungsabbruch überstehen; danach vollständig abgleichen, ohne Duplikate.
- Unterschiedliche Notizen zusammen übernehmen. Gleichzeitige widersprüchliche Änderungen derselben Notiz als Konflikt erhalten; beide Fassungen zeigen, eine übernehmen oder gemeinsamen Text bearbeiten. Kein stilles Überschreiben.
- Löschungen nach längerer Offlinezeit nicht wiederbeleben.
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
