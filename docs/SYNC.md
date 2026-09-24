# Geräteabgleich – Entscheidungen und Pilot

Stand 23. September 2026. Im Entscheidungsinterview abgestimmte Richtung; noch keine implementierte Synchronisierung. VPS-Bereinigung ausdrücklich beauftragt und abgeschlossen, Installation und Pilot noch nicht begonnen.

## Entschieden

- Gemeinsame Datenbasis auf dem eigenen VPS, keine zusätzlichen SaaS-Abos. CloudKit ist nicht die bevorzugte Basis. Externe Geräte/Services sollen unabhängig von eingeschalteten Apple-Geräten zugreifen können.
- Konkrete Ziele: Notizen/Leselinks suchen und zusammenfassen; Tierarzttermine und frühere Beobachtungen zusammen mit Gassidaten aufbereiten. Bereits im ersten Notizen-Pilot lesende und schreibende ChatGPT-Zugriffe auf erfundene Notizen; spätere Zugriffe auf echte Fachbereiche (z. B. diktierte Fütterung oder Tierarztnotiz) bleiben separat.
- Begrenzte Rechte je Service/Fachbereich. Eine Prüfliste für KI-Schreibvorschläge ist eine spätere Gestaltungsentscheidung, kein bereits beschlossenes Freigabeschema.
- Selbst gehostetes Supabase plus PowerSync ist der bevorzugte technische Kandidat, vorbehaltlich Pilot und überschaubarem Betrieb. PowerSync Open Edition ist kostenlos source-available (FSL), die SDKs Apache-2.0; nicht pauschal als vollständig OSS bezeichnen.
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

## Vorgeschlagener Ablauf

1. Jede fachliche Änderung erhält eine stabile Vorgangs-ID und wird lokal zusammen mit dem Datensatz gespeichert. Bis zur Bestätigung bleibt sie in einer lokalen Versandliste.
2. Ein gemeinsamer Dienst nimmt Änderungen wiederholungssicher entgegen. Ein erneuter Übertragungsversuch darf dieselbe Fütterung oder Gabe nicht doppelt erzeugen.
3. Jedes Gerät lädt Änderungen seit seinem zuletzt bestätigten Stand, prüft sie und übernimmt sie lokal in einer Transaktion. Die Bedienung bleibt auch ohne Netz möglich; ausstehender Abgleich ist sichtbar.
4. Löschungen werden zunächst als Löschvermerke übertragen. Sie dürfen durch ein länger offline gewesenes Gerät nicht wieder zum Leben erweckt werden.

## Fachliche Konfliktregeln vor Implementierung

- Verschiedene neu erfasste Ereignisse werden zusammengeführt. Zwei selbständig erfasste Ereignisse für dieselbe geplante Mahlzeit/Gabe sind ein möglicher Doppelteintrag und müssen sichtbar geprüft werden; Zeitnähe allein erlaubt kein stilles Löschen.
- Zwei Änderungen am selben Plan benötigen einen Vergleich mit der gemeinsamen Ausgangsversion. Kein pauschales „letzter Zeitstempel gewinnt“.
- Abgeschlossene Fütterungen behalten Menge und damalige Energiedichte. Planänderungen wirken auf offene Mahlzeiten. Eine tatsächliche Korrektur bleibt als solche nachvollziehbar.
- Medikamentengaben sind eigenständige Ereignisse. Plan, tatsächliche Gabe, Korrektur und Rücknahme bleiben unterscheidbar.
- Uhrzeit des Ereignisses und Zeitpunkt der Übertragung bleiben getrennt. Die Tageszeitzone ist fachlich festzulegen; aktuell verwendet Atlas Europe/Berlin.
- Unbekannte Datenversionen dürfen nicht mit einer älteren App überschrieben werden.

## Noch zu entscheiden

Konkrete Server-/SDK-Versionen, minimierter Dienstumfang, Anmeldung und Geräteentzug, konkrete ChatGPT-Anbindung und deren begrenzte Zugriffsrechte, Rechte und Schema, Pilot-iPhone-Bereitstellung, Backupziel und Wiederherstellung, Statusfristen. Bestehende Repository-Grenzen und IDs helfen, sind aber kein fertiges Sync-System. VPS-Inventur und Bereinigung sind erledigt; siehe [VPS-STAND.md](VPS-STAND.md).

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

Bei der Recherche am 23. September blieb Supabase bevorzugt; PocketBase wegen Reifewarnung/fehlendem offiziellem Swift-SDK und Appwrite wegen Betriebsumfang ohne fertigen nativen Offline-Sync nicht bevorzugt.

- https://supabase.com/docs/guides/self-hosting/docker
- https://docs.powersync.com/client-sdks/reference/swift
- https://docs.powersync.com/architecture/client-architecture
- https://docs.powersync.com/configuration/app-backend/setup
- https://powersync.com/legal/licensing-terms
- https://beszel.dev/guide/what-is-beszel
- https://beszel.dev/guide/rest-api (API kann sich bei Minor-Releases ändern)
