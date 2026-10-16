# Gassi

Stand 16. Oktober 2026. Gassirunden mit Rosie auf dem iPhone: starten, pausieren, beenden, nachtragen, GPS-Route,
Beobachtungen, Live Activity und Start/Stopp-Schalter auf Sperrbildschirm und Kontrollzentrum. Abgleich über den
eigenen Server; der Mac empfängt die Runden und zeigt sie nur an (siehe „Mac“). Übernommen aus der eigenständigen App
Rosie Gassi (`~/Projekte/RosieGassi`), deren Regeln hier weitergelten, soweit unten nichts
anderes steht.

## Umfang

- **Übernommen:** Runde mit Start, manuellen Pausen, Ende und Zeitkorrektur; GPS-Route mit Karte und geschätzter
  Strecke; Lahmheit und Motivation (1–7, halbe Schritte), Stationen Fahrstuhl/Flur/Hof (OK/Zögerlich/Schlecht),
  Notiz; die bisherigen Ja/Nein-Felder „Futter vor Gassi“ (nur noch historisch, siehe unten) und „mit Izzy“ als feste
  Felder; Live Activity mit Pause/Weiter und Beenden; Schalter „Gassi“.
- **Nicht übernommen (vorerst):** frei definierbare eigene Felder und Schnellvermerk, Auswertung,
  großes Heute-Widget, rundes Sperrbildschirm-Widget, Backup/CSV-Export der App (Server und Serverbackup ersetzen ihn),
  Bearbeitungsfreigabe fünf Minuten nach Rundenende (Atlas bearbeitet im eigenen Blatt; bewusste Handlung genügt).
  Historische Wetterdaten und eigene Felder bleiben unverändert in `extra` erhalten.
- **Wetter (Issue #76):** historische und neue Snapshots aus `extra.weather` erscheinen im Verlauf und in den
  Rundendetails auf beiden Geräten (Temperatur, Wetterlage; darunter Niederschlag, Wind, Datenstand, Quelle; keine
  Koordinaten). Das Modell, Open-Meteo-Parsing, Ortsregeln und der Zuhause-Cache stammen aus
  RosieGassi (`RosieCore/Weather.swift`, `WeatherHomePreview.swift`); die Start-Erfassung verwendet Atlas-Speicher
  und den vorhandenen GPS-Strom. Keine weitere Servermigration oder Wetterkopie.
  Unter Einstellungen → Gassi ist eine eigene ausdrückliche Wetterfreigabe nötig, unabhängig von GPS.
  Sie gilt lokal für neue Runden und die Zuhause-Zeile innerhalb der Rosie-Karte auf Heute. Übertragen wird nur
  die benötigte Koordinate an Open-Meteo, keine Route. Abschalten beendet laufende Abfragen; alte Snapshots bleiben.
  Startabruf einmalig, höchstens 30 Sekunden; bei Routenaufzeichnung nur frische GPS-Proben, sonst Zuhause.
  Ohne genauen Fix greifen die bisherigen verlässlichen 10-km-Ortsregeln, niemals blind Zuhause.
  Zuhause nutzt den bereits hinterlegten Startpunkt; die Heute-Abfrage läuft nur bei sichtbarer Seite im
  Vordergrund (15 Sekunden Frist, 15 Minuten Cache, manuelles Auffrischen). Wetterfehler blockieren keine Runde.
  Der Mac liest nur gespeicherte Daten. Unbekannte Wetterobjekte und weitere Zusatzfelder werden nicht überschrieben.
- **Neu in Atlas (Issue #23):** Ja/Nein-Merkmal „mit anderem Hund“ unter „mit Izzy“. Ohne eigene Serverspalte als
  Schlüssel `with_other_dog` (true/false) im JSON-Objekt `extra` der Runde (`GassiWalkFlag`); fehlt der Schlüssel, ist
  der Wert unbekannt (ältere Runden); neue Runden starten mit „Nein“. Setzen/Zurücksetzen ändert nur diesen Schlüssel, alle übrigen
  bleiben erhalten; ein fremder Werttyp darunter wird nicht überschrieben. Weitere Merkmale: neuer Fall in
  `GassiWalkFlag` plus eine Zeile in Erfassung und Mac-Anzeige.
- **Genauigkeitsgrenze je Runde (Issue #77):** Zahl `route_max_accuracy_m` (5–100, 5-m-Schritte) in `extra`
  (`GassiRouteAccuracy`); fehlt sie oder liegt außerhalb des Bereichs, gilt der Standard 25 m. Gesetzt nur über die
  Routenkorrektur; der Standard entfernt den Schlüssel. Kartenlinie und Strecke auf iPhone und Mac rechnen mit dieser
  Grenze, Rohpunkte und ihre Genauigkeitswerte bleiben unverändert. Die „Verweilt“-Erkennung behält 25 m.

## Fachregeln

- Pause ist seit Issue #67 eine **Markierung „Pause gemacht“**: Zeit und GPS laufen weiter, der Knopf (App, Leiste,
  Live Activity) schaltet sie an und aus. Die angezeigte Zeit („Dauer“, Uhr in Leiste und Live Activity) ist die
  Gehzeit ohne Pausen und steht während einer Pause. Pausenzeit und Gehzeit entstehen aus Zeitstempeln; die
  Pausenzeit steht separat. Tempo (min/km) nutzt ebenfalls die Gehzeit. Kein Hintergrundtimer (Systemtimer mit
  Pausenzeitpunkt). Markierungen liegen in `extra.rest_marks` (`GassiRest.swift`, Format wie `pauses`); ältere
  App-Stände geben sie unverändert weiter und zeigen solche Runden ohne Pause. Beendet oder korrigiert ein älterer
  Stand die Runde, gelten Markierungen nur innerhalb der Runde. Markierungen mit unbekannten Feldern werden nicht
  bearbeitet (neueres Format).
- Erkannte Aufenthalte lassen sich im iPhone-Rundenblatt nachträglich als „Pause gemacht“ markieren (Antippen, erneut
  Antippen nimmt nur diesen Aufenthalt zurück), falls der Knopf vergessen wurde. Markierte Aufenthalte heißen „Pause gemacht: 8 min“,
  nicht markierte bleiben „Verweilt: 8 min“ (z. B. Rosie wollte nicht weiter) und zählen zur Gehzeit.
- Frühere harte Pausen (`pauses`, Issue #13, vor #67) behalten ihre Bedeutung: Zeit und GPS standen. Eine beim
  Aktualisieren noch offene harte Pause beendet „Weiter“ wie bisher. Neue Runden legen keine harten Pausen mehr an.
- Zeitkorrektur kürzt Markierungen auf die Runde; ganz außerhalb liegende entfallen.
- Fehlende Bewertungen, Stationen und Ja/Nein-Werte bleiben leer, nie 0, „OK“ oder „Nein“. Vorbelegung nur für neue
  Runden: Stationen „OK“ (wie Rosie Gassi) und „mit Izzy“ und „mit anderem Hund“ „Nein“ (Carlos, 27.09.). Bewertungen
  mit Regler und Plus/Minus in halben Schritten. Historische Dezimalwerte werden nicht gerundet.
- Höchstens eine laufende Runde: Ein zweiter Start (App, Schalter, doppelter Tipp) liefert die laufende Runde zurück.
- Zeitkorrektur: Ende nie vor Start, laufende Runden bleiben offen, abgeschlossene werden nicht wieder geöffnet.
  Beim Verengen fallen GPS-Punkte außerhalb weg, beim Erweitern bleiben alle.
- Tag einer Runde = Kalendertag des Starts (Europe/Berlin wie die übrige App).
- Fütterung vor der Runde (Issue #15): kein Schalter mehr. iPhone-Blatt und Mac-Seite zeigen „Letzte Fütterung
  07:30 · 45 min vor Start“, abgeleitet zur Anzeigezeit aus den gespeicherten Fütterungen (`GassiFeedingStatus`,
  reiner Zeitpunktvergleich, Fütterung genau zum Start zählt). Nichts wird gespeichert, deshalb wirken Korrekturen und
  Löschungen sofort. Letzte Fütterung älter als 24 Std. → „Keine in 24 Std. davor“; keine Fütterung bis zum Start
  oder Rosie-Speicher nicht (vollständig) lesbar → „–“ (unbekannt, nicht „nein“). Medikamente zählen nicht. Das Feld `food_before`
  bleibt in Speicher und Serververtrag unverändert: Neue Runden lassen es leer, gespeicherte Werte alter Runden stehen
  weiter als „Futter vor Gassi (erfasst)“ (nur lesend). Runden, die mit der kurzzeitigen Vorbelegung (ab 27.09.)
  angelegt wurden, zeigen dort „Nein“, auch ohne bewusste Angabe; unterscheiden lässt sich das nicht. Keine
  Rückrechnung: alte Werte bleiben, wie sie sind (Carlos, 27.09.).

## GPS

- Aufzeichnung nur während einer gestarteten Runde und nicht in harten Pausen älterer Runden („Pause gemacht“
  zeichnet weiter auf): Harte Pause speicherte ausstehende Proben und stoppt
  den Sensor, Fortsetzen startet ihn mit neuem Segment; Ende stoppt. Der Store verwirft zusätzlich jeden Punkt, dessen
  Messzeit in einer Pause liegt, und beginnt nach einer Pause immer ein neues Segment. So entsteht über eine Pause
  hinweg weder Strecke noch Kartenlinie, auch wenn man sich währenddessen bewegt. Alte Routen mit Punkten aus Pausen
  bleiben unverändert. Geräteeinstellung „Route aufzeichnen“
  im Bereich Rosie „…“ → Gassi-Aufzeichnung (Standard an). Die Standortfreigabe fragt nur ein Start in der App ab; Start über Schalter/Live
  Activity fragt nie und startet ohne GPS, wenn keine Freigabe besteht.
- Startphase (Issue #44): Die Rundenzeit läuft ab Tastendruck, die Route übernimmt aber erst eine Position mit
  höchstens 20 m Genauigkeit. Ungenauere Positionen davor werden gepuffert; nach 15 s ohne solchen Fix beginnt die
  Route mit dem genauesten gepufferten Punkt (davor Liegendes entfällt, Späteres bleibt). Ohne jeden Punkt verhält
  sich alles wie ohne Startphase. Gilt für jeden Sensorstart (Start, Fortsetzen, Neustart der App während einer Runde);
  Pause und Ende beenden eine offene Startphase mit ihrem besten Punkt, der Wechsel in den Hintergrund nicht. Anzeige
  währenddessen „GPS wird bestimmt …“ (Leiste, Rundenblatt, Live Activity). Logik `GassiStartFix`, Laufzeit
  `GassiLocation`. Core Location bleibt bei `.fitness` (kein eigener Genauigkeitsschalter je Strom).
- Startpunkt zu Hause (Issue #48): Im Bereich Rosie „…“ → Gassi-Aufzeichnung (nur bei „Route aufzeichnen“) „Aktuellen Standort als
  Startpunkt übernehmen“ (nur mit höchstens 20 m Genauigkeit, sonst Hinweis mit erreichter Genauigkeit; Suche bis
  20 s) und „Startpunkt entfernen“. Nur auf dem Gerät (`UserDefaults`, Prüf-Store mit eigener Suite), kein Abgleich,
  keine Server- oder Schemaänderung. Regeln (`GassiStartPhase`/`GassiHomeStart`, Konstanten dort):
  - Gilt nur für den ersten Sensorstart einer Runde: noch keine gespeicherten Punkte, keine Pause und Sensorstart
    höchstens 10 s nach Rundenstart (nicht nach Fortsetzen oder einem späteren Neustart der App).
  - Ein genauer Fix (≤ 20 m) schlägt den festen Punkt immer: Die Route beginnt dann wie in #44 mit diesem echten
    Punkt. So erzeugt ein zufälliger Start in der Nähe bei gutem GPS keine künstliche Strecke.
  - Zuhause gilt, wenn vor Ablauf der 15-s-Startphase ein ungenauer Punkt (> 20 m) samt Ungenauigkeitskreis ganz in
    der Zone liegt: Abstand + Genauigkeit ≤ 75 m. Der Radius ist groß genug, dass typische Innenhof-Fixe (30–50 m)
    mit Mitte nahe am Startpunkt zählen, und bleibt durch die Kreisregel streng: ein 65-m-Fix nur bis 10 m Abstand.
    Sonst unverändert die #44-Startlogik.
  - Dann wird der feste Punkt erster Routenpunkt mit der Rundenstartzeit und der Genauigkeit, die beim Festlegen
    gemessen wurde (ehrliche Unsicherheit des Punkts im vorhandenen Format `[t, lat, lon, acc]`). Danach verwirft
    die Aufzeichnung ungenaue Punkte in der Zone, bis ein genauer Fix kommt oder ein Punkt mit Mitte außerhalb von
    75 m; ab da normales GPS. Damit über eine längere Wartezeit (Fahrstuhl, Flur) kein neues Segment entsteht
    (> 60 s ohne Punkt), wird solange höchstens alle 25 s ein Haltepunkt auf dem festen Punkt gespeichert (0 m
    Strecke). Er trägt die Messzeit minus 10 s (nie älter als 25 s beim Speichern, wird sofort gespeichert), damit
    der erste echte Punkt danach nicht am 12-m/s-Speicherfilter scheitert. Kommen in der Zone länger als etwa 35 s
    keine Meldungen, kann der feste Punkt trotzdem ohne Linie zum Rest stehen (neues Segment).
  - Grenzen: Der feste Punkt und Haltepunkte sind in der Route nicht von Messpunkten unterscheidbar (eine Kennzeichnung
    wäre ohne Schemaänderung nur über `extra` der Runde möglich, nicht umgesetzt). Ein Start mit ungenauem GPS bis
    etwa 75 m vom Startpunkt entfernt gilt als „zu Hause“. Haltepunkte während längeren Wartens können als
    Aufenthalt am Startpunkt erscheinen (siehe unten).
- Aufenthalte (Issue #49, `GassiDwellDetection`): reine Anzeigeableitung aus den gespeicherten Punkten, nichts wird
  gespeichert; Strecke und Dauer bleiben unverändert, alte Runden zeigen Aufenthalte ohne Datenänderung. Ein
  Aufenthalt entsteht, wenn Punkte (≤ 25 m Genauigkeit wie Kartenlinie/Strecke) mindestens 3 min innerhalb von
  25 m um ihren mitwandernden Mittelpunkt bleiben; Abweichungen nach außen bis 30 s gelten als Ausreißer. Getrennt
  wird nur an Pausen: Punkte in Pausen zählen nicht, Pausenzeit ist nie Verweilen. Lücken und Segmentwechsel ohne
  Pause trennen bewusst nicht, weil iOS im Stillstand Standortmeldungen aussetzen kann; liegt der nächste Punkt am
  selben Ort, zählt die Zeit dazwischen mit, sonst endet der Aufenthalt.
  Karte im iPhone-Rundenblatt und auf der Mac-Gassi-Seite: orangefarbener Kreis (25 m) mit „Verweilt: 8 min“
  (Format wie die übrige Dauer); iPhone: Antippen zeigt die Uhrzeit von–bis, Mac: Hinweis beim Darüberfahren.
- Läuft im Hintergrund weiter (Hintergrundmodus Standort, Hintergrund-Standortsitzung). Nach Neustart der App während
  einer Runde setzt die Aufzeichnung mit neuem Segment fort.
- Speicherfilter wie Rosie Gassi: Genauigkeit 0–100 m, höchstens 30 s alt, streng steigende Zeiten, > 60 s Lücke =
  neues Segment, > 12 m/s verworfen, höchstens 10.000 Punkte. Kartenlinie und Strecke aus derselben Ableitung
  (≤ 25 m Genauigkeit bzw. Grenze der Runde, ≤ 3 m/s, Glättung 10 m). Keine brauchbare Strecke bleibt leer („–“), keine erfundene 0.
- Streckenformat überall (iPhone, Mac, Live Activity) aus `GassiText.distance`: unter 1.000 m ganze Meter
  („740 m“), sonst Kilometer mit zwei Nachkommastellen („1,24 km“); die Grenze gilt nach dem Runden (999,6 m →
  „1,00 km“). Tempo bleibt min/km. Die Widget-Extension kompiliert dafür `AtlasGassi/Display/GassiText.swift` mit.
- Lokal werden Punkte einzeln angehängt (`gassi_route_point`), nicht die ganze Route neu geschrieben. Mindestabstand
  zweier Punkte 1 ms: Ein erneut gelieferter Messpunkt weicht nach dem Lesen nur um Rundungsreste ab und wurde sonst
  doppelt gespeichert (Server lehnte die Route ab, 27.09.). Migration `v2-doppelte-routenpunkte` entfernt einmalig
  nur Punkte, die ihrem Vorgänger in Zeit, Ort, Genauigkeit und Segment exakt gleichen (verstandene Formate), und
  stellt die Route zum Hochladen an.
- Anzeige: Strecke und Karte werden nur neu berechnet, wenn sich der Stempel der Route ändert (Punktzahl,
  Bearbeitungszeit, Löschvermerk); die Notiz speichert nach 0,7 s Tipppause statt bei jedem Buchstaben.

## Routenkorrektur (Issue #70, iPhone)

Eine aufgezeichnete Route nachträglich auf der Karte ausbessern (ungenaues GPS, Linie quer durchs Haus). Nur iPhone;
der Mac zeigt korrigierte Routen unverändert an, die Mac-Korrektur folgt in #72. Keine Server- oder Schemaänderung.

- **Bedienung:** Rundenblatt einer beendeten Runde mit Kartenlinie → „Route korrigieren“ (Vollbild mit großer Karte).
  Die App schlägt höchstens 50 Wegpunkte aus der Kartenlinie vor (bei sehr vielen Teilstücken je Teilstück
  mindestens Anfang und Ende) (gleiche Filter wie Karte/Strecke, Douglas-Peucker
  ab 10 m, größte Abweichung zuerst). Punkt ziehen verschiebt ihn, Antippen der Linie ergänzt einen, ein ausgewählter
  Punkt lässt sich löschen (Anfang und Ende einer Linie nur verschieben). „An Wege ausrichten“ sucht für jeden
  Abschnitt einen Apple-Karten-Fußweg (Internet nötig, nacheinander, abbrechbar). Rückgängig/Wiederholen mehrstufig,
  jede Aktion (auch das ganze Ausrichten) ist ein Schritt. Leiste: Strecke neu, Strecke vorher, Dauer (unverändert).
  „Abbrechen“ mit Änderungen fragt nach; „Sichern“ speichert als neue Routenfassung. Die Linie im Editor ist
  ungeglättet (jeder brauchbare Punkt, Glättung erst im Rundenblatt), damit Wegpunkte und kleine Korrekturen sichtbar
  auf ihr liegen; Antippen trifft genau diese Linie. Kartenstil Karte/Hybrid/Satellit oben rechts (Issue #75, Wahl
  bleibt gemerkt), Linie mit hellem Rand für Luftbilder.
- **GPS-Filter (Issue #77):** Regler „Maximale GPS-Ungenauigkeit“ (5–100 m, Start mit der Grenze der Runde) wirkt sofort
  auf Linie, Strecke und Zählung „x berücksichtigt · y ausgeschlossen“ (Punkte der Route, die gesichert würde;
  umgelegte gelten als genau); ausgeschlossene Punkte orange auf der Karte. Eine neue Grenze schlägt die Wegpunkte neu
  vor; nach Bearbeitungen fragt die App vorher, „Rückgängig“ holt sie zurück. Eine Reglerbewegung ist ein
  Rückgängig-Schritt. Gesichert wird die Grenze zusammen mit der Route (Runde und ggf. Route gehen hoch); „Original
  wiederherstellen“ bringt auch die damalige Grenze zurück. Ohne Linie bei 25 m lässt sich der Editor trotzdem öffnen
  (ab zwei GPS-Punkten), um die Grenze zu erhöhen.
- **Rohpunkte nie löschen, nur umlegen** (`GassiRouteCorrection`): Abschnitte zwischen zwei Wegpunkten sind
  „unverändert“, „gerade“ (nach Ziehen/Löschen) oder „Weg“ (nach Ausrichten). Rohpunkte veränderter Abschnitte liegen auf
  der neuen Linie, ihre Messzeit bleibt. Lage auf der Linie nach dem Lot auf die alte Verbindung der Endpunkte, nur
  vorwärts und nur aus genauen Punkten (≤ 25 m; ungenaue liegen zeitlich dazwischen): Stehende Punkte bleiben
  beieinander, „Verweilt“ wird weiter erkannt. Entstünde über 2,5 m/s zwischen zwei
  Punkten, wird der Schritt begrenzt und der Rest auf die übrigen Bewegungsschritte verteilt (sonst verwirft die
  Kartenlinie Punkte als zu schnell). Umgelegte Punkte bekommen 5 m Genauigkeit (gelten als genau). Ein Wegpunkt lässt
  sich nicht so weit ziehen, dass ein angrenzender Abschnitt in seiner gemessenen Zeit nur mit mehr als 3 m/s zu
  schaffen wäre: Beim Ziehen werden Punkt und Hilfslinie rot, nach dem Loslassen erscheint ein Hinweis oben auf der
  Karte. Dasselbe gilt für gefundene Fußwege.
- **Neue Punkte:** Ergänzte Wegpunkte und die Ecken eines Fußwegs werden neue Rohpunkte im Segment ihres Abschnitts,
  Zeit zwischen den Nachbarn interpoliert, auf Millisekunden gerundet, mindestens 1 ms (+1 µs Reserve) Abstand; ohne
  Platz entfällt der Punkt. Ein gelöschter ergänzter Wegpunkt nimmt seinen neuen Rohpunkt mit.
- **Ausrichten:** Wegpunkte rücken auf Anfang/Ende des gefundenen Wegs, wenn er höchstens 40 m entfernt beginnt.
  Abschnitte unter 10 m bleiben gerade. Ohne Weg oder bei einem Umweg (länger als 2,5 × Luftlinie + 50 m) bleibt der
  Abschnitt, wie er ist; ebenso, wenn die Ecken nicht mehr in die Grenze von 10.000 Punkten passen. Schnittstelle `GassiWalkingRouter` (`AtlasPhone/Gassi/Runtime/`), Logik ohne MapKit.
- **Sichern** (`GassiCorrectionStore`): nur beendete Runden; die beim Öffnen gelesene Route muss noch gespeichert sein
  (sonst „inzwischen geändert“). Geprüft wie der Serververtrag plus: alle Messzeiten vorhanden, Punkte innerhalb der
  Runde. Route wird `pending` mit neuem Bearbeitungszeitpunkt und geht über `push_gassi_route` hoch; die Runde (Zeiten,
  Pausen, Beobachtungen) bleibt unverändert. Strecke ergibt sich aus der vorhandenen Ableitung neu.
- **Original:** beim ersten Sichern als `local_meta/correction-original.<id>` (Routenformat wie Server) nur auf diesem
  Gerät, 7 Tage ab dieser ersten Korrektur; weitere Korrekturen ersetzen es nicht. „Original wiederherstellen“ im
  Rundenblatt (nur solange vorhanden) legt es als neue Fassung zurück (Punkte außerhalb heutiger Rundenzeiten entfallen)
  und entfernt die Aufbewahrung. Abgelaufene Originale löscht der Start der Gassi-Laufzeit. Spätere Korrekturen älterer
  Runden bleiben möglich (dann mit neuem Original).
- **Grenzen:** Runden ganz ohne GPS-Punkte lassen sich nachzeichnen (#62, oben), Routen mit Punkten nur korrigieren.
  Ziehen auf der Karte ist eigene Umsetzung (`MapReader`, Gesten an den
  Wegpunkten).

## Runde nachtragen und Route nachzeichnen (Issue #62)

- **Nachtragen (iPhone):** Erfassen → „Gassi nachtragen“: Start, Ende, optional „Route nachzeichnen“. „Eintragen“ legt
  eine beendete Runde an (keine Pausen, „Futter vor Gassi“ leer) und öffnet das Bewertungsblatt wie nach einer
  aufgezeichneten Runde. Beobachtungen starten leer, nicht mit „OK“/„Nein“ (ein Nachtrag soll nichts unterstellen).
  Ende nach Start, nichts in der Zukunft, keine Überschneidung mit der laufenden Runde.
- **Nachzeichnen:** derselbe Vollbild-Editor wie die Routenkorrektur, im Zeichenmodus auf leerer Karte (Start am
  Startpunkt zu Hause bzw. am eigenen Standort): Antippen setzt den nächsten Punkt, auf der Linie einen Zwischenpunkt;
  Punkte ziehen und löschen (auch Anfang/Ende), Rückgängig/Wiederholen, Kartenstil, „An Wege ausrichten“. Keine
  3-m/s-Grenze und kein GPS-Filter (keine Messzeiten), höchstens 1.000 Punkte, mindestens zwei.
- **Gezeichnete Route** (`GassiDrawnRoute`): Punkte mit Genauigkeit 0, Zeiten nach Strecke gleichmäßig über die Runde
  verteilt. Kartenlinie und Strecke ohne GPS-Filter und Glättung, Strecke mit „ca.“, keine Verweilorte. Eine
  Zeitkorrektur verteilt die Punkte neu, statt welche zu verlieren. Rundenblatt: „Route bearbeiten“; Runden ohne
  GPS-Punkte (Aufzeichnung aus, geladene Route ohne Punkte oder vom Server ausdrücklich bestätigte fehlende Route)
  bekommen „Route nachzeichnen“. Ohne lokale Routenzeile prüft der Abgleich gezielt deren Abwesenheit auf dem Server;
  die Bestätigung gilt nur für die gelesene Rundenversion. Bis dahin wartet das Nachzeichnen. GPS-Routen werden nie
  ersetzt, nur korrigiert.
- **Kennzeichen:** `entry_kind` (live/manual) und `route_source` (gps/drawn/corrected) an der Runde, lokal Migration
  `v3-gassi-herkunft`, Server `008-gassi-nachtrag.sql` (seit 16. Oktober 2026 live; [Vertrag](../server/notes-pilot/GASSI-CONTRACT.md)). Neue
  Runden: `live`, mit Aufzeichnung `gps`. Korrektur (#70) setzt `corrected`, „Original wiederherstellen“ die Herkunft
  von vorher. Ältere Runden bleiben NULL = nicht erfasst, ohne Symbol, nie als „aufgezeichnet“ gedeutet. Symbol an
  der Runde (iPhone: Verlauf und Rundenblatt; Mac: Tageszeile und Gassi-Seite): nachgetragen, Route nachgezeichnet
  oder Route korrigiert; je Runde höchstens eins.
- **Nicht still überschreiben:** Nachzeichnen und Korrigieren sichern nur, wenn Runde und Route noch dem Stand beim
  Öffnen entsprechen (sonst „inzwischen geändert“). Zwischen Geräten gilt weiter Last-Write-Wins nach Bearbeitungszeit
  (siehe Bekannte Grenzen).
- **Ungeklärte Herkunft nach App-Update:** Bis ein Server mit 008 die Herkunft geliefert hat, sind Zeitkorrekturen
  abgeschlossener Runden und Routenbearbeitungen gesperrt. Notizen bleiben bearbeitbar, laufende Aufnahmen lassen sich
  weiter beenden. So werden Zeichnungen nicht versehentlich als GPS beschnitten.
- **Server ohne 008:** siehe Vertrag; aufgezeichnete Runden laufen weiter, markierte warten lokal. Zeitkorrekturen
  nachgetragener Runden prüfen dieselben Regeln wie das Nachtragen.

## Speicher und Abgleich

- Eigene Datenbank `Application Support/Gassi/gassi.sqlite` (GRDB, versionierte Migrationen), getrennt von Rosie und
  Notizen. Prüfpfad `ATLAS_GASSI_STORE`, mit `ATLAS_TEST_STORE` daneben.
- Abgleich wie Fütterung: stabile UUIDs, lokal zuerst, „noch hochzuladen“, wiederholungssicherer Upsert,
  Last-Write-Wins, Löschvermerke, Cursor je Tabelle. Routen werden erst nach Ende ihrer Runde hochgeladen.
  Serververtrag: [GASSI-CONTRACT.md](../server/notes-pilot/GASSI-CONTRACT.md).
- `extra` zählt beim Server zum Inhalt (`IS NOT DISTINCT FROM`): Ein geändertes Merkmal macht die Runde lokal
  ausstehend, erzeugt eine neue Serverversion und unterliegt denselben Konfliktregeln (`stale`, Löschvermerk).
- Neu gesetzte Runden- und Pausenzeiten werden im Store auf Mikrosekunden normalisiert; Start wird abgerundet,
  Folgezeiten bleiben geordnet. Unveränderte historische Serverzeiten bleiben erhalten. Pausen- und Punktzeiten
  werden als Sekunden seit 1970 übertragen.
- `GassiSync` lädt erst Runden, dann abgeschlossene Routen hoch und liest anschließend beide Tabellen in Seiten
  von 500 Zeilen mit jeweils atomarem Cursor. Realtime auf `gassi_walks` stößt beide Tabellen an. `stale` übernimmt
  die Serverfassung, sofern während des Uploads lokal nichts geändert wurde; Fehler 22023 lassen die Zeile
  ausstehend und werden erst nach dem übrigen Abgleich gemeldet.
- Serverrouten werden strukturell geprüft, unabhängig von lokalen Rundenzeiten und Aufnahmefiltern. Nicht lesbare
  Serverrunden im bekannten Format werden übersprungen und samt Originalzeile und Fehler unter
  `local_meta/rejected.gassi_walks.<id>` aufbewahrt; eine spätere gültige Fassung entfernt den Vermerk.
  Beim Beenden/Korrigieren werden Routenpunkte außerhalb der Runde entfernt, ohne Aufnahmefilter erneut anzuwenden.

Serverseitig (`005-gassi-schutz.sql`): Ein Löschvermerk bleibt auch gegen eine neuere Inhaltsänderung einer älteren
Offline-Kopie bestehen, eine beendete Runde wird nicht wieder geöffnet, und eine Löschung setzt nur den Löschvermerk
ohne Inhaltsänderung; das Gerät übernimmt die Serverfassung. Verwirft der Server eine lokale Löschung, nimmt die App
Runde und Route gemeinsam zurück (Punkte bleiben); die Route erhält ihren Abgleichsstand von vor der Löschung (`local_meta/route-before-deletion.<id>`), eine noch ausstehende geht also mit ihrem eigenen Bearbeitungszeitpunkt hoch. Eine fehlende oder gelöschte Route blockiert das Beenden nie.

**Bekannte Grenzen (bewusst offen, weil heute nur das iPhone Runden aufzeichnet und bearbeitet):** Bearbeiten zwei
Geräte dieselbe Runde, kann eine verworfene Zeitkorrektur trotzdem ihre gekürzte Route hochladen, und ein auf einem
anderen Gerät gesetztes Rundenende kürzt die lokal weiter aufgezeichnete Route nicht. Vor einem Mac-Abgleich mit
Bearbeitung lösen (Route an die Rundenfassung koppeln, beim Übernehmen fremder Zeiten lokal kürzen).

## Mac

Nur lesend: `GassiSync` läuft im gemeinsamen Abgleich und holt Runden und Routen; der Mac legt keine Runden an und
ändert keine, deshalb betreffen ihn die Grenzen oben nicht. `Atlas/Features/Gassi/`: `GassiArchive` (Runden aus dem
lokalen Speicher, folgt der Datenbankbeobachtung, Strecke/Kartenlinie je Runde zwischengespeichert), Übersichtskarte
„Gassi“ mit den heutigen Runden, Abschnitt im Verlauf des gewählten Tags (Klick öffnet die Gassi-Seite), Gassi-Seite
mit Tagesnavigation: je Runde Karte (ohne Scroll-Übernahme), Dauer, Strecke, Tempo, Pausen und Beobachtungen; in
schmalen Fenstern Karte über den Angaben. Tagessumme nennt die Strecke nur, wenn sie für jede beendete Runde bekannt
ist. Die Route einer laufenden Runde erscheint erst nach ihrem Ende (so lädt das iPhone hoch).

## Laufzeit auf dem iPhone

- `AtlasPhone/Gassi/Runtime/`: `GassiModel` (Schnittstelle für die Oberfläche, Aktionsprüfung, Strecken-/Kartencache,
  Anzeigestand), `GassiLocation` (ein CoreLocation-Strom, Drei-Sekunden-Batches, Hintergrund-/Service-Sitzung),
  `GassiLiveActivity` (private Sitzungsbindung, serialisierte ActivityKit-Aufrufe), `GassiRuntimeFiles` (private
  Nebendateien neben der Datenbank in `<Datenbank>.runtime/`). `GassiModel.makeDefault()` registriert den
  Aktionshandler und setzt eine laufende Runde fort; die App registriert zusätzlich `GassiSync` im gemeinsamen Abgleich.
- `AtlasPhoneWidgets/Shared/` (App und Extension): Attribute, Anzeigestand, Aktionen und die Ansichten der Live
  Activity. `AtlasPhoneWidgets/Extension/`: WidgetBundle, Live Activity, Schalter.
- Eine neue Aktionsmarke folgt jeder Bedienaktion und jeder beobachteten Änderung der laufenden Runde, nicht einzelnen
  GPS-Proben. Die Marke ist an die ganze laufende Runde gebunden; ohne sichere Bindung scheitert eine Aktion
  ausdrücklich. Eine weggewischte Activity wird für dieselbe Runde nicht neu angefordert, verwaiste werden beendet.

## Prüfen

- Paket-Tests: `swift test --disable-sandbox --filter AtlasGassiLogicTests` (Zeiten, GPS-Filter und Startphase,
  Startpunkt zu Hause, Aufenthalte, Routenkorrektur, Speicher, Abgleich, Aktionsmarken, Vertrag mit dem Server).
- Vertrag mit echten Serverdaten, ohne App-Anmeldung: `GASSI_CONTRACT_PULL=<Export>` (Serverzeilen übernehmen) bzw.
  `GASSI_CONTRACT_OUT=<Ordner>` (App-RPC-Körper erzeugen, dann `verify-gassi.py … --cleanup --bodies <Ordner>` auf
  example-host). Exporte echter Daten nur unter `/private/tmp` oder `local-data/`. Mit `GASSI_CONTRACT_STORE=<Pfad>` bleibt
  die gefüllte Datenbank erhalten, z. B. als `<ATLAS_TEST_STORE>.gassi.sqlite` einer Mac-Prüfkopie.
- Mac (DEBUG, Prüfkopie offline): Startargumente `-atlas-page gassi|verlauf`, `-atlas-day JJJJ-MM-TT`,
  `-atlas-size BREITExHÖHE`, `-atlas-dark` öffnen Seite, Tag, Fenstergröße und Darstellung ohne Klicken.
- Simulator: eigener Prüfsimulator „Atlas Gassi Test“ (leer, nicht angemeldet), nicht der normale iPhone-17-Simulator
  mit echten Daten – das System kann die App für GPS oder Aktionen ohne Prüfvariablen starten. Startargumente (DEBUG):
  `-gassi-intent start|pause|resume|finish|stale-finish` (Aktionsweg von Schalter/Live Activity),
  `-gassi-sheet 1|ende` (Rundenblatt), `-gassi-activity-preview` (Live-Activity-Ansichten; der Simulator zeigt die
  echte Activity nicht in Bildschirmfotos). Simulierte Strecke: `xcrun simctl location <Gerät> start …`; Startphase:
  ohne simulierten Ort bleibt „GPS wird bestimmt …“ stehen; nach `xcrun simctl location <Gerät> set <lat>,<lon>`
  (simulierte Orte sind in der Regel genau) verschwindet der Hinweis mit dem ersten Punkt. Startpunkt zu Hause:
  simulierte Orte sind genau, deshalb greift dort die #44-Regel „genauer Fix schlägt festen Punkt“; mit
  `-gassi-imprecise-start <Sekunden>` (DEBUG) meldet die Aufzeichnung in den ersten Sekunden 45 m Genauigkeit.
  Aufenthalte: simulierten Ort einige Minuten fest stehen lassen. Den Zeitablauf mit
  ungenauen Punkten zeigt der Simulator nicht, ihn deckt der Paket-Test ab.

## Live Activity und Schalter

- Leiste über den Tabs: ausgeklappt mit Startzeit, Strecke und Stopp; beim Scrollen eingeklappt nur „Gassi“ bzw.
  „Pause“ und die Zeit.
- Live Activity startet mit der Runde (Sperrbildschirm durchscheinend getönt, nicht tiefschwarz): Zeit ohne Pausen (Systemtimer, steht in Pausen), Pausenzustand, Strecke, GPS-Status; Knöpfe
  Pause/Weiter und Beenden. Updates nur bei Aktionen sofort, bei reinen GPS-Änderungen höchstens alle 10 s. Fehler der
  Activity blockieren nie Runde, Speicherung oder GPS.
- Schalter „Gassi“ (Sperrbildschirm unten, Kontrollzentrum): aus = Runde starten, an = beenden und speichern, ohne
  Abschlussdialog. iOS verlangt dafür Entsperren.
- Beide laufen im App-Prozess über denselben Pfad. Aktionsmarken binden jeden Tipp an den angezeigten Stand;
  veraltete Tipps verändern keine andere Runde. Die Extension liest nur einen kleinen Anzeigestand aus der App Group
  `group.org.example.Atlas.gassi`, nie die Datenbank.

## Übernahme aus Rosie Gassi

Einmalig mit `script/gassi-import/uebernahme.sh <Backup>` (Probelauf in frischer Serverkopie mit unabhängigem
Vergleich; `--echt` sichert danach und übernimmt; Ablauf und Rückweg im README dort). Quelle: Vollbackup
`local-data/imports/Rosie-Gassi-Backup-2026-09-26-233627.json` (Schema 3, SHA-256 `bfb5711e…a7a8`): 107 Runden
(23.08.–26.09.2026), 62 mit Route (25.136 Punkte), 57 mit Wetter; „Futter vor Gassi“ 12 ja / 27 nein, „mit Izzy“
2 ja / 32 nein, sonst leer. IDs, Zeiten, Pausen, Bewertungen, Stationen, Notizen und Punkte bleiben erhalten;
Wetter, alle eigenen Felder, Routen-Metadaten und Quellangaben liegen unverändert in `extra`. Stationen alter Runden
ohne Angabe bleiben leer. Punkt- und Pausenzeiten werden auf Mikrosekunden gerundet (Genauigkeit der App-Zahlen);
Start/Ende hat der Server ohnehin in Mikrosekunden. Probelauf in frischer Serverkopie: alle Vergleichskategorien bestanden, ein zweiter Lauf
bricht ab; derselbe Export wird von der App-Logik fehlerfrei übernommen (107/62/25.136, keine Ablehnung). Das Originalbackup bleibt dauerhaft aufbewahrt (enthält auch den Feldkatalog).
