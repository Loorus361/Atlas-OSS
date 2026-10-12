# Privat: Einnahmen und eigenes Gewicht

Stand 6. Oktober 2026 (Issue #47, geschlossen), auf Mac und iPhone umgesetzt und von Carlos abgenommen;
Servertabellen (`009-privat.sql`) seit 6. Oktober live. Erster Fachinhalt des Bereichs Privat; als Nächstes #59
Packliste und #52 Finanzen. Die Einbindung in „Heute“ wird in #66 (Gestaltung) neu gedacht.
Entscheidung Carlos (05.10.2026): iPhone und Mac mit Serverabgleich; Form wie bei Rosies Gewicht; Einnahmen als
generische Tracker, Flohsamenschalen vorangelegt.

## Umfang

- **Einnahmen-Tracker:** Name, optionale Einheit (z. B. „g“, „TL“), optionale Standardmenge. Anlegen, bearbeiten,
  ausblenden/einblenden auf beiden Geräten; löschen nur, solange es keine Einnahmen gibt. Kein Sonderfall im Modell:
  „Flohsamenschalen“ ist ein gewöhnlicher Tracker, vorangelegt ohne Einheit und Standardmenge.
- **Einnahme:** Tracker, Zeitpunkt (auch nachtragen), optionale Menge, Notiz. Korrigieren und entfernen.
- **Eigenes Gewicht:** Einträge mit Zeitpunkt, kg und Notiz; korrigieren, entfernen. Optionales Zielgewicht mit
  „gültig ab“; Verlaufskurve mit gestrichelter Ziellinie, Abstand zum Ziel, Veränderung zum vorigen Eintrag.
  Gleiche Bausteine wie bei Rosie (`WeightCurve`, `WeightRangePicker`, `WeightText`), eigene Daten.
- **iPhone:** Abschnitt „Privat“ in „Heute“: jeder aktive Tracker als Zeile, Tippen öffnet Menge (Standardmenge
  vorgeschlagen) und Uhrzeit; darunter „Gewicht“ (Kurve, Ziel, Einträge) und „Einnahmen verwalten“ (Tracker,
  ausgeblendete Tracker, Verlauf). Zielgewicht auch auf dem iPhone festlegbar.
- **Mac:** Bereich „Privat“ in der Seitenleiste mit den Seiten „Einnahmen“ und „Gewicht“ (keine Übersicht).
  Prüfargumente `-atlas-page einnahmen|mein-gewicht`.
- Nicht umgesetzt: Erinnerungen, Tagesziele/Summen je Tracker, Auswertungen, eigener Bereichswechsel auf dem
  iPhone (in #66).

## Fachregeln

- Tage in `Europe/Berlin` wie die übrige App, als `JJJJ-MM-TT`; Tag und Zeitpunkt eines Eintrags stimmen überein.
- Fehlende Menge ist „ohne Menge“, nie 0. Menge wenn vorhanden > 0, höchstens 100 000, bis drei Nachkommastellen.
- Eine Einnahme speichert die Einheit, die der Tracker beim Erfassen hatte. Spätere Änderungen an Einheit oder
  Standardmenge deuten frühere Einnahmen nicht um; eine Korrektur ändert Zeitpunkt, Menge und Notiz, nicht die Einheit.
  Wurde die Einheit auf einem anderen Gerät geändert, während das Erfassungsblatt offen war, wird nicht gespeichert,
  sondern um erneute Eingabe gebeten (sonst stünde die Menge unter der falschen Einheit).
- Ausgeblendete Tracker erscheinen nicht beim Erfassen; ihre Einnahmen bleiben im Verlauf, korrigierbar.
- Gewicht: 0 < kg ≤ 300, bis zwei Nachkommastellen, dezimal gespeichert (nie über `Double`). Fehlendes Ziel ist
  „kein Ziel“, nicht 0. Abstand zum Ziel nutzt das am Messtag gültige Ziel. Ein Ziel für denselben Gültigkeitstag
  ersetzt das dortige (gleiche Kennung); ein anderer Tag legt eine neue Fassung an, ältere Einträge bleiben unberührt.
  Entfernen eines Ziels lässt ab diesem Tag wieder das vorherige gelten.
- Logisch getrennt von Rosie: eigene Datenbank, eigene Servertabellen, keine Verweise auf Rosie-Daten.

## Rhythmus (Entwurf D, Issue #79)

- Tracker und eigenes Wiegen bekommen optional einen Rhythmus: täglich, alle n Tage (2–365) oder Wochentage
  (gemeinsamer Baustein `AtlasRhythm/`, dieselbe Fälligkeitsregel wie Pflege). Starttag ist der Tag der ersten
  Einrichtung; eine Regeländerung behält ihn. Fällig ab Starttag bzw. ab letztem Eintrag + Intervall; jeder Eintrag
  zählt (auch ohne Menge oder vor der Einrichtung) und deckt alle zurückliegenden Termine ab.
- Heute (Atlas Beta): Mit Rhythmus steht der Eintrag nur, wenn er fällig ist (Bauregel 1); Kreis = Standardmenge (oder
  ohne Menge) jetzt eintragen, erneutes Tippen im selben Besuch nimmt genau diese Einnahme zurück; Zeile = Einnahme mit
  eigener Menge. Wiegen mit Rhythmus als Plus-Zeile. Ohne Rhythmus („Bei Bedarf“, #86): Tracker als Plus-Zeile, bis
  heute einmal erfasst; Plus trägt die Standardmenge (oder ohne Menge) sofort ein, jede Betätigung eine neue Einnahme.
  Im selben Besuch bleibt die Zeile mit „Heute n× · zuletzt hh:mm“ stehen, Tippen auf die Zeile korrigiert oder entfernt
  die letzte Einnahme; vorher öffnet sie das Blatt mit eigener Menge. Im Bereich Privat trägt Plus ohne Rhythmus ebenso
  sofort ein. Wiegen ohne Rhythmus nur über Erfassen und den Bereich.
- **Vorläufig nur auf dem jeweiligen Gerät**, nicht abgeglichen: lokale Tabelle `private_routine` (Migration
  `v2-local-routines`, Schlüssel `tracker.<uuid>` bzw. `weight`, `format`, JSON mit ausdrücklichen Feldern). Unbekanntes
  Format wird gemeldet, nicht gezeigt und nicht überschrieben. Ältere App-Stände übergehen die Migration.
- In Entwurf D heißen Tracker „Routinen“ (Carlos, 12.10.2026): alles Wiederkehrende, Menge optional (z. B. auch
  Haare schneiden). Die Daten bleiben unverändert (`private_trackers`). Je Routine optional eine Erinnerung um eine
  Uhrzeit, wenn sie fällig und noch nicht eingetragen ist ([ERINNERUNGEN.md](ERINNERUNGEN.md#routinen-was-gilt-als-offen)).
- Für den Abgleich wäre eine Servermigration nötig, z. B. Spalten `rhythm_kind`, `rhythm_count`, `rhythm_weekdays`,
  `rhythm_start` in `private_trackers` (samt `push_private_tracker`-Parametern und Prüfung wie `care_schedule_valid`)
  und eine kleine Tabelle für den Rhythmus des eigenen Wiegens.

## Speicher und Abgleich

- Eigener Kern `AtlasPrivate/` (`Logic/`, `Storage/`, `State/` mit `PrivateModel`, `Sync/`, `Display/`) für Mac und
  iPhone. Alle Typen tragen das Präfix `Private`, weil AtlasCare in dieselbe App kompiliert wird.
- Datenbank `Application Support/Privat/privat.sqlite` (GRDB, versionierte Migrationen). Prüfpfad
  `ATLAS_PRIVATE_STORE`; mit `ATLAS_TEST_STORE` daneben als `<Pfad>.privat.sqlite`. Spätere Privat-Module (#59, #52)
  ergänzen ihre Tabellen über neue Migrationen derselben Datenbank und eigene Servermigrationen.
- Tabellen lokal/Server: `private_tracker`/`private_trackers`, `private_intake`/`private_intakes`,
  `private_weight`/`private_weights`, `private_weight_target`/`private_weight_targets`; gleiche Abgleichsspalten wie
  Pflege (stabile UUID, Format, Serverversion, Bearbeitungszeit, Löschvermerk, „noch hochzuladen“), Cursor je Tabelle.
- Konfliktregeln: Tracker und Zielgewichte versionsgeprüft (bei Konflikt gilt die Serverfassung, die App meldet es);
  Einnahmen und Gewichtseinträge Last-Write-Wins. Trackerlöschung mit aktiven Einnahmen weist der Server ab; trifft
  umgekehrt eine offline erfasste Einnahme auf einen inzwischen gelöschten Tracker, wird dieser wieder aktiv (einzige
  Wiederbelebung, damit keine Einnahme ohne Tracker bleibt).
- Vorangelegter Tracker: feste Kennung `5c8f3e2a-1b7d-4f60-9a4e-0d1f2c3b4a01`, lokal per Migration angelegt und als
  bereits abgeglichen markiert. Er wird erst bei einer echten Änderung hochgeladen; so entsteht auf Mac und iPhone
  derselbe Datensatz ohne Doppel. Einnahmen setzen deshalb serverseitig keinen vorhandenen Tracker voraus.
- `PrivateSync` läuft im gemeinsamen Abgleich (gleiche Anmeldung, Anstöße, Statuspunkt) und ist zuletzt registriert.
- **Ohne Servertabellen** (z. B. ein Server ohne 009): Lokal läuft alles normal; Änderungen bleiben ausstehend, der
  Abgleich meldet „Privat: Servertabellen fehlen noch …“, die übrigen Bereiche gleichen trotzdem ab. Echtzeit für die
  Privat-Tabellen wird erst nach einem erfolgreichen Privat-Abgleich abonniert; der gemeinsame Kanal wird auch nach
  Teilfehlern wieder aufgebaut.
- Ein offenes Tracker-Formular überschreibt keine inzwischen (z. B. vom anderen Gerät) geänderte Fassung; Hinweis
  „Bitte erneut öffnen“.

## Server

Migration `server/notes-pilot/009-privat.sql` (008 ist für #62 reserviert), Vertrag
[PRIVAT-CONTRACT.md](../server/notes-pilot/PRIVAT-CONTRACT.md), Prüfskript `verify-private.py` (Testnutzer,
`--cleanup` entfernt nur eigene Prüfzeilen). **Eingespielt** am 6. Oktober 2026 nach Carlos' Freigabe live eingespielt (Sicherung `~/atlas-maintenance-backups/vor-privat-20261006T064927Z`, vorher in einer aus dem Dump wiederhergestellten Prüfdatenbank getestet; Zeilenzahlen aller bestehenden Tabellen vor/nach identisch; `verify-private.py --cleanup` bestanden, keine Prüfzeilen übrig).

## Prüfen

```sh
CLANG_MODULE_CACHE_PATH=/private/tmp/atlas-private-module-cache \
swift test --disable-sandbox --scratch-path /private/tmp/atlas-private-tests --filter AtlasPrivateLogicTests
```

Bedienprüfung nur mit Prüfdatenbank und offline: Mac `ATLAS_TEST_STORE=…` bzw. `ATLAS_PRIVATE_STORE=…` mit
`ATLAS_NOTES_OFFLINE=1`; Simulator `SIMCTL_CHILD_ATLAS_PRIVATE_STORE=…` und `SIMCTL_CHILD_ATLAS_NOTES_OFFLINE=1`.
