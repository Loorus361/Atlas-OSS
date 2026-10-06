# Gestaltung: abgenommener Stand

Stand 6. Oktober 2026. Sammelt die von Carlos abgenommenen Gestaltungsentscheidungen für Mac und iPhone. Grundlage für
die Designsitzung in #66 (Atlas als Master-App); ein kompletter
Neuentwurf ist dort ausdrücklich möglich. Bis dahin gilt dieser Stand. App-Symbol: [APP-ICON.md](APP-ICON.md).
Brief für den freien iPhone-Neuentwurf mit Claude Design (bewusst ohne diesen Stand): [claude-design/](claude-design/00-AUFTRAG.md).

## Grundsätze

- Atlas soll wie eine von Apple gebaute App wirken: native Bausteine, semantische Farben, Dark Mode, Tastaturzugang,
  flexible Fenstergrößen. Sachliche Texte, keine Hinweis- oder Werbetexte in der Oberfläche, Farben zurückhaltend.
- Eine App für alle Bereiche, auch auf dem iPhone; keine Begleit-Apps je Bereich (Carlos, 27.09.2026). Eigene App nur
  neu prüfen, falls später eine andere Person einen einzelnen Bereich mit eingeschränkten Rechten nutzt.
- Gestaltungsvorbild für Notizen und ruhige Schreibflächen ist Bear.
- Bekannte Schwäche (Carlos, 06.10.2026): Neue Bereiche wirken angehängt, z. B. Privat als Abschnitt unten in „Heute“.
  Klärung in #66, vorher keine weiteren Bereiche in „Heute“ einhängen.

## Mac

- Apple-Seitenleiste (`NavigationSplitView`) mit Standard-Ein-/Ausblenden (⌃⌘S, Darstellungsmenü). Eingeklappt bleibt
  eine schmale Symbolleiste mit allen Seiten und dem Bereichswechsel. Bewusste Grenze: Die schmale Leiste gleitet beim
  Umschalten separat herein; eine selbst gebaute, in der Breite animierte Seitenleiste wurde verworfen.
- Bereichswechsel unten als schlichte Seitenleistenzeile: Ein Klick klappt die anderen Bereiche direkt darüber im
  selben Zeilenstil auf; in der schmalen Leiste nur als Symbole.
- Seitentitel und Datum in der Fensterleiste statt eigener Überschriften; Tagesnavigation des Verlaufs in der
  Werkzeugleiste, Medikamentenaktionen in der Seite. Speicher- und Abgleichsstatus oben als Statusanzeige.
- Deutsches App-Menü mit „Einstellungen …“ (⌘,) als eigenes Fenster, Menü „Gehe zu“ mit ⌘1–⌘7. Mindestfenster
  720 × 520.
- Fokus-Übersicht, Monatskalender und direkte Uhrzeiteingabe sind abgenommen. Die Medikamentenkarte der Übersicht zeigt
  bewusst den ganzen Tag (#18): nach Tageszeit, gegebene und Einzelgaben als ruhige Zeile mit Uhrzeit, spätere
  Tageszeiten grau mit „ab …“.
- Formulare nutzen die gemeinsame Vorlage `Atlas/Design/FormSheet.swift` (natives gruppiertes Formular, Eingabetaste
  speichert, Esc bricht ab). Zahlenfelder mit Einheit über `Atlas/Design/UnitField.swift`: Einheit neben dem Feld,
  nie darüber. Systemtextstile statt fester Schriftgrößen.
- Notizen und „Zuletzt gelöscht“ oberhalb der Bereichsseiten, ⌘N, Suche.

## iPhone

- Begleiter für alle Bereiche, kein verkleinerter Mac: erfassen, abhaken, starten/stoppen, nachsehen. Planen und
  Einrichten (z. B. Futterplan, Einnahmezeiten, Pflegeaufgaben) bleibt auf dem Mac. Einhandbedienung mit dem linken
  Daumen mitdenken.
- Leiste Heute · Verlauf · Rosie · Notizen, Suche als eigener Knopf rechts; klappt beim Scrollen ein. „Heute“ und
  „Verlauf“ gelten bereichsübergreifend; Verlauf mit Bereichsfilter (pro Gerät gemerkt) und Kalender zum Springen.
- Heute: ganz oben grüner Knopf „Gassi starten“ (nur ohne laufende Runde, #22), dann „Jetzt“ mit nächster Mahlzeit
  (Zeit seit der letzten Fütterung, Mengenvorschlag) und jetzt anstehenden offenen Medikamenten, darunter
  „Später: … ab … Uhr“; dann Gassi-Runden und der Abschnitt „Privat“. Erledigtes steht nur im Verlauf (#16).
  Stift oben rechts für eine Schnellnotiz; Abgleichsstatus als Farbpunkt oben links, Text nur bei echten Problemen.
- Medikamente: abhaken über den Kreis links; Abgehakte bleiben während des Besuchs sichtbar und lassen sich durch
  erneutes Tippen zurücknehmen.
- Fütterungsblatt: Mahlzeit und Uhrzeit vorausgefüllt, „Für heute/gestern/Datum“, Mengen per −/+ (Tippen ±5, Halten in
  Einern), Kalorien danach; großer „Eintragen“-Knopf unten, oben nur Schließen. Tippen auf eine Fütterung oder Gabe
  öffnet die Korrektur.
- Gassi: im Rosie-Tab ruhiger grauer Startknopf; Runden als Zeile Start · dünne grüne Zeitlinie mit Dauer · Ende · km;
  laufende Runde als Leiste über den Tabs, Tippen öffnet die Rundenseite mit Karte. Details in [GASSI.md](../GASSI.md).
- Blätter (Sheets) an der ganzen Ansicht anbringen, nicht an Abschnitten innerhalb einer Liste: Baut die Liste neu auf
  (z. B. nach dem ersten Abgleich), schließt SwiftUI ein dort angebrachtes Blatt sofort wieder (06.10.2026 auf iPhone).
