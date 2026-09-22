# Geräteabgleich – Arbeitsentwurf

Stand 22. September 2026. Antwort auf Carlos' Frage nach dem späteren iPhone-Abgleich. Dies ist ein Vorschlag, keine freigegebene Umsetzung oder bereits vorhandene Funktion. Ein Dienst/Anbieter wurde noch nicht gewählt.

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

Speicheradapter auf den Geräten, Betreiber und Dienst für den Abgleich, Anmeldung, Geräteentzug, Zugriffsschutz und unabhängige Wiederherstellung. Dabei spätere Web-/KI-Zugriffe und Carlos' Wunsch nach möglichst anbieterunabhängigen Daten berücksichtigen. Die bestehenden Repository-Grenzen und IDs helfen, sind aber noch kein fertiges Sync-System.

## Bounded nächster Schritt nach Freigabe

Zwei isolierte Testgeräte/-bestände mit einer Fütterung und einer unabhängigen Medikamentengabe: offline anlegen, doppelt übertragen, gleichzeitig korrigieren, ein Gerät länger offline lassen, danach Abgleich und Wiederherstellung prüfen. Erst nach diesem Nachweis bestehende Daten anbinden. Kein Produktivwechsel und kein Server werden durch dieses Dokument freigegeben.
