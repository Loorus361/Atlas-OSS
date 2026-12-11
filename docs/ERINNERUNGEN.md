# Erinnerungen

Gemeinsame Grundlage (Issue #57) und erste Anwendung: Rosies Erinnerungen an offenes Futter und
Medikamente (Issue #58), mehrere frei wählbare Uhrzeiten (Carlos, 05.10.2026). Auch Routinen in Privat und fällige Gesundheitsaufgaben verwenden diese Planung. Alle Erinnerungen stehen in den Einstellungen. Fachregeln für Futter und Medikamente bleiben in [DATEN-UND-FACHLOGIK.md](DATEN-UND-FACHLOGIK.md).

## Aufbau

| Schicht | Ort | Aufgabe |
| --- | --- | --- |
| Kern (bereichsunabhängig) | `AtlasReminders/Logic/`, `Storage/` | Modell (`ReminderDefinition`: Bereich, Quelle, Regel täglich/einmalig, Aktivierung, stabile ID), mehrere tägliche Erinnerungen eines Bereichs mit bereichseigenen Optionen (`DailyReminder`, `DailyReminderSettings`), Vorabplanung (`ReminderPlanner`), lokale Einstellungsablage samt Übernahme der früheren Einzel-Einstellung |
| Zustellung | `AtlasReminders/Delivery/ReminderCenter.swift` | `UNUserNotificationCenter`: Berechtigung, Ersetzen wartender Meldungen, Antippen → Ziel (`route`) |
| Rosie-Fachlogik | `AtlasRosie/Logic/RosieReminderCheck.swift`, `FeedingRemainder.swift` | Reine Funktion „was ist zum Zeitpunkt X offen?“ und Meldungstext |
| Rosie-Anbindung | `AtlasPhone/Rosie/RosieReminders.swift` | Einstellungen und Neuplanung bei Änderungen |
| Routinen-Fachlogik | `AtlasPrivate/Logic/PrivateReminderCheck.swift` | Reine Funktion „ist die Routine zum Zeitpunkt X offen?“ und Meldungstext |
| Routinen-Anbindung | `AtlasPhone/Private/PrivateReminders.swift` | Je Routine eine Uhrzeit, Neuplanung bei jeder Änderung des Privat-Stands |
| Gesundheit | `AtlasPhone/Health/HealthReminders.swift` | Eine tägliche Uhrzeit für fällige Aufgaben im Bereich Gesundheit |
| Oberfläche D | `AtlasPhone/DesignD/Einstellungen/DRemindersView.swift` | Einstellungen → Erinnerungen: Abschnitte Rosie, Routinen und Gesundheit |

Ein weiterer Bereich (Pflege #3, Kündigungsalarm #52) braucht nur eine eigene Offen-Funktion, eigene Optionen bzw.
`ReminderDefinition`s mit Kennungen „<bereich>.…“ und eine kleine Anbindung wie `RosieReminders`; Planung und Zustellung
bleiben gemeinsam. Weitere
Regeln (alle n Tage, Wochentage, Frist) kommen als Fälle von `ReminderRule` hinzu.

## Technische Entscheidung

- **Lokale Systembenachrichtigungen.** iOS stellt die vorab geplanten Erinnerungen ohne Netz zu.
  Stille iCloud-Mitteilungen dienen dem Geräteabgleich und können dadurch die lokale Planung aktualisieren.
- **Nur das iPhone stellt zu.** Der Mac plant keine Erinnerungen, damit nichts doppelt erscheint; eine Einstellung
  am Mac gibt es deshalb nicht.
- **Mehrere Erinnerungen, je eigene Kennung.** Jede Erinnerung hat eine stabile, von der Uhrzeit unabhängige Kennung
  (`rosie.<zufällig>`; die frühere einzige Erinnerung behält `rosie.daily`) und eigene Schalter Futter und
  Medikamente; ein gemeinsamer Schalter schaltet alle aus. Uhrzeit ändern ersetzt die Meldungen derselben Erinnerung;
  Löschen entfernt ihre wartenden Meldungen (Abgleich über den Bereichsanfang `atlas.reminder.rosie.`).
- **Vorab planen statt zur Erinnerungszeit rechnen.** iOS führt bei geschlossener App keinen Code zuverlässig zu
  einer bestimmten Uhrzeit aus. Deshalb plant die App je Erinnerung heute (falls noch nicht vorbei) und die folgenden
  Tage, bis zu 7 Termine, mit stabilen Kennungen `atlas.reminder.<Erinnerung>/<Kalendertag>`. Der Inhalt jedes Termins entsteht aus
  dem bekannten Stand: heute aus den erfassten Fütterungen und Gaben, für künftige Tage der vorhergesagte Stand (noch
  nichts erfasst). Ist zu einem Termin nichts offen, wird für ihn keine Meldung geplant.
- **Neu planen und ersetzen** bei: App-Start und Rückkehr in den Vordergrund, jeder Änderung des lokalen Rosie-Stands
  (Fütterung/Gabe erfasst, korrigiert, entfernt; Vormerkung; Pläne/Einnahmezeiten oder Erledigungen vom Mac über den
  Abgleich), Einstellungsänderung und Tageswechsel (Kalendertag und Futtertag). Gleiche Kennung ersetzt, nicht mehr
  gewünschte eigene Kennungen werden entfernt; dadurch keine Doppelten.
- **iOS-Grenze 64 wartende Meldungen je App.** Rosie und Routinen teilen sich 56 (`ReminderPlanner.areaBudget`) in festen
  Anteilen, damit die Reihenfolge der Neuplanung keinen Bereich verdrängt: Rosie 36 (`rosieShare`), Routinen 20
  (`privateShare`), jeweils verringert um bereits wartende fremde Meldungen (andere Bereiche, Prüfinstanz im
  Simulator). Gesundheit nutzt bis zu sieben weitere Plätze aus der Reserve. Rosie: bis 5 aktive Erinnerungen je 7 Tage Vorlauf, darüber weniger (12, die Höchstzahl, je 3 Tage);
  Routinen: bis 2 je 7 Tage, darüber weniger. Kürzerer
  Vorlauf heißt: Die App muss entsprechend öfter geöffnet werden oder im Hintergrund laufen.
- **Höchstens eine Meldung je Erinnerung und Tag.** Ein Protokoll für Rosies Erinnerungen (`ReminderLedger`, lokal
  gespeichert, Kennungen eindeutig je Erinnerung) merkt sich geplante Meldungen; ist ihr Zeitpunkt vorbei, gilt sie als zugestellt (iOS meldet Zustellungen bei geschlossener App
  nicht). Wird danach die Uhrzeit später gestellt, plant Atlas für diesen Tag nicht erneut. Ist eine zugestellte Meldung
  inzwischen erledigt (geprüft mit ihrem damaligen Zeitpunkt), wird sie aus der Mitteilungszentrale entfernt.
- **Unbekannter Stand plant nicht neu.** Kann die Rosie-Datenbank nicht gelesen werden oder enthält sie Fütterungen,
  Pläne, Einnahmezeiten oder Gaben in neuerem Format, bleibt die bisherige Planung stehen (unbekannt ist nicht
  „nichts offen“). Wartende Meldungen gelöschter oder ausgeschalteter Erinnerungen werden trotzdem entfernt.
- **Hintergrundaktualisierung (`BGAppRefreshTask`, Info.plist-Modus „fetch“, keine Entitlement-Änderung).** Verlängert
  das Planungsfenster, wenn die App länger nicht geöffnet wird; liest nur den lokalen Stand, startet keinen
  iCloud-Abgleich. iOS entscheidet selbst, ob und wann sie läuft; die Erinnerung hängt nicht davon ab.

## Verhalten

- **Geschlossene App:** Geplante Meldungen erscheinen zur Uhrzeit mit dem Inhalt der letzten Planung.
- **Offline:** Unabhängig vom Netz. Fehlen Erledigungen anderer Geräte, weil noch nicht abgeglichen wurde, erinnert die
  Meldung an bereits Erledigtes (siehe Grenzen).
- **Neustart des iPhones:** iOS behält geplante Meldungen. Einstellungen liegen in den UserDefaults des Geräts und
  bleiben nach App- und Geräteneustart erhalten; sie werden nicht abgeglichen.
- **Übernahme:** Die frühere Einstellung mit einer Erinnerung (`reminders.rosie.daily`) wird beim ersten Start als Liste
  (`reminders.rosie.reminders`) übernommen: Schalter, Uhrzeit, Futter/Medikamente und Kennung `rosie.daily`; das
  Protokoll ebenso. Die alte Einstellung bleibt unverändert liegen. Ohne frühere Einstellung: aus, eine Erinnerung um 20:00.
- **Einstellungen (Entwurf D):** Heute → Einstellungen → „Erinnerungen“ mit den Abschnitten Rosie (Schalter „Futter und
  Medikamente“ und Uhrzeiten wie unten) sowie Routinen (je Routine Schalter und Uhrzeit, Standard 20:00) und Gesundheit. Die Seite einer
  Routine und die Gewichtsseite zeigen die Uhrzeit und führen dorthin.
- **Rosie-Abschnitt:** Schalter „Futter und Medikamente“, darunter die Uhrzeiten
  (nach Uhrzeit sortiert, mit Auswahl als Text), Wischen zum Löschen, „Erinnerung hinzufügen“ (erste freie Uhrzeit aus
  20:00, 14:00, 08:00). Antippen öffnet eine Seite mit Uhrzeit, Futter, Medikamente und „Erinnerung löschen“.
- **Verweigerte Berechtigung:** Es wird nichts zugestellt. Die Seite Erinnerungen zeigt „Mitteilungen für Atlas sind
  ausgeschaltet“ und einen Link zu den Mitteilungseinstellungen. Die Abfrage erscheint einmalig beim Einschalten.
- **Antippen:** öffnet Atlas auf „Heute“ (offene Fütterung, fällige Medikamente, Routinen und Gesundheitsaufgaben).
- **Tageswechsel, Zeitzone, Sommerzeit:** Uhrzeit und Tage gelten in Berliner Zeit wie alle Rosie-Regeln, auch wenn das
  iPhone in einer anderen Zeitzone ist. Die Meldung wird als absoluter Zeitpunkt geplant. Bei Zeitumstellung bleibt die
  Wanduhrzeit (20:00 bleibt 20:00); eine Uhrzeit in der Frühjahrslücke (02:00–02:59) gilt an diesem Tag zur nächsten
  gültigen Uhrzeit, die doppelte Herbststunde zur ersten. Futter zählt nach Futtertag (`FeedingDayBoundary`,
  Tageswechsel 04:00): eine Erinnerung um 01:00 betrifft den Futtertag des Vortags. Medikamente zählen nach Kalendertag.

## Routinen: was gilt als offen

- Je Routine (Tracker oder Wiegen) eine tägliche Uhrzeit; Kennung `privat.<schlüssel>` mit dem Schlüssel des Rhythmus
  (`tracker.<uuid>` bzw. `weight`). Ausgeblendete oder entfernte Routinen erinnern nicht mehr.
- **Offen** heißt: an diesem Tag fällig und an diesem Tag noch nichts eingetragen. Mit Rhythmus wie „Heute“ (fällig oder
  überfällig – eine überfällige Routine erinnert täglich weiter, bis sie eingetragen ist); ohne Rhythmus täglich, bis an
  dem Tag eingetragen ist. Künftige Tage nach heutigem Wissen; jede Änderung plant neu.
- Unbekannt ist nicht „nichts offen“ und nicht „Routine entfernt“: Ist der Privat-Stand unlesbar oder unvollständig
  oder die Regel nicht berechenbar, bleibt die bisherige Planung aller eingeschalteten Erinnerungen stehen. Nur bei
  lesbarem Stand entfallen Erinnerungen entfernter oder ausgeblendeter Routinen.
- Höchstens 10 Routinen-Erinnerungen gleichzeitig (`PrivateReminders.maximumCount`); mit dem Anteil von 20 Plätzen
  bleiben so mindestens 2 Tage Vorlauf je Erinnerung, keine fällt beim Kürzen still heraus.
- Meldung: Titel „Privat“, Text z. B. „Flohsamenschalen: 2 TL, heute noch offen.“ Tage in Berliner Zeit (`PrivateDay`).

## Rosie: was gilt als offen

- **Futter:** offene geplante Mahlzeiten des Futtertags nach `FeedingDayDerivation`. Sind alle geplanten Mahlzeiten
  erfasst, erinnert ein Rest über der zentralen Schwelle aus #50 (`FeedingRemainder.threshold`, mehr als 10 % des
  Tagesziels); dieselbe Schwelle nutzt „Heute“. Ohne Plan kein erfundener Rest. Ein Fütterungsentwurf (#51) zählt nicht.
- **Vormerkungen (#37)** zählen wie in „Heute“ als gedeckt (`RosieContent.mealsWithReservations`), auch wenn ihre
  Uhrzeit nach der Erinnerung liegt: Die Automatengabe ist eingeplant, eine Erinnerung zum Füttern wäre irreführend.
- **Mahlzeiten haben im Plan keine Uhrzeit.** Deshalb zählt jede noch offene geplante Mahlzeit des Futtertags, wie die
  Karte in „Heute“, auch bei einer frühen Erinnerungszeit (Carlos, 05.10.2026: keine Planuhrzeiten). Wer mittags nur an
  Medikamente erinnert werden will, schaltet für diese Erinnerung Futter aus.
- **Medikamente:** jede geplante Einnahmezeit des Kalendertags, deren Grenze (`MedicationSlot.dueMinute`) zur
  Erinnerungszeit erreicht ist und für die keine gültige Gabe vorliegt. Eine versäumte Morgengabe bleibt offen; spätere
  Einnahmezeiten, beendete Pläne und Einzelgaben ohne Plan erinnern nicht.
- **Meldung:** Titel „Rosie“, eine Meldung je Erinnerung und Tag, nur mit den dort gewählten Bereichen, mehrere Punkte gebündelt: „Eine Fütterung steht noch aus.“,
  „Noch 100 kcal bis zum Tagesziel.“, „Zwei Medikamentengaben stehen noch aus.“, „Futter und Medikamente stehen noch
  aus: eine Fütterung, eine Medikamentengabe.“ Keine Wiederholung oder Eskalation.

## Grenzen

- **Nicht synchronisierte Daten:** Erledigt Carlos etwas am Mac, kennt das iPhone es erst nach dem nächsten Abgleich
  bei geöffneter App. Bis dahin kann eine geplante Meldung an Erledigtes erinnern. Der Hintergrundlauf gleicht bewusst
  nicht ab. Bereits zugestellte Meldungen verschwinden erst, wenn die App den neuen Stand kennt.
- **Künftige Tage** werden ohne Erfassungen vorhergesagt. Wird die App an einem Tag gar nicht geöffnet, erinnert die
  Meldung an alles bis dahin Fällige.
- **Länger nicht geöffnet:** Nach 7 Tagen (bei mehr als 8 Erinnerungen entsprechend früher) ohne Öffnen und ohne
  Hintergrundlauf sind keine Termine mehr geplant.
- **Vormerkungen** liegen nur auf dem iPhone, das sie angelegt hat; das passt, weil nur das iPhone erinnert.

## Prüf- und Produktivtrennung

Eine Prüfinstanz (`ATLAS_ROSIE_STORE` oder `ATLAS_TEST_STORE` gesetzt) darf planen, verwendet aber eigene Einstellungen
(UserDefaults-Suite `AtlasReminders.Check.<Kennung>`) und eigene Meldungskennungen
(`atlas.check-<Kennung>.reminder.…`); sie entfernt nie Meldungen des normalen Stands und umgekehrt. Ihre Meldungen
tragen den Titel „Rosie (Prüfdaten)“. Prüfungen nur im Simulator; auf iPhone laufen keine Prüfinstanzen.
