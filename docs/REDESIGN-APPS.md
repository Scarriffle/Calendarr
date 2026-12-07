# Redesign der Apps (iOS / iPadOS / macOS, Android)

Bauanleitung für die neue Oberfläche. Das Aussehen ist im Canvas „Calendarr Redesign“
festgelegt (Prototypen **Handy** und **Web**, beide klickbar). Werte stehen in
[design-tokens.json](design-tokens.json), Regeln in [DESIGN.md](DESIGN.md) (Abschnitt
„Redesign 12/2026“). Bei Widerspruch gilt: Prototyp > DESIGN.md > alter Code.

## Vorgehen: Oberfläche neu, Logik bleibt

| | Neu schreiben | Behalten |
|---|---|---|
| Android | `app/src/main/java/com/scarriffle/calendarr/ui/` | `data/`, `domain/`, `notifications/`, `di/`, `util/` |
| iOS | `Calendarr iOS/Views/` | `Models/`, `Services/`, `CalendarrKit`, Widgets, Watch, Complications |

Neue Screens sprechen nur mit den bestehenden ViewModels/Services. Wenn ein Screen etwas
braucht, das die Logik nicht liefert, die Logik minimal erweitern statt im UI nachzubauen.
Alte Views erst löschen, wenn der Ersatz läuft.

## Grundlagen

- **Schrift Manrope** in beiden Apps eingebettet — erledigt. Statische TTFs aus
  github.com/googlefonts/manrope (400/500/600/700/800) liegen in
  `ios/Calendarr iOS/Fonts/` (dazu `UIAppFonts` in `ios/Calendarr-Info.plist`) und
  in `android/app/src/main/res/font/`; die OFL-Lizenz liegt in beiden Bundles.
  iOS geht über `Theme.font(...)`, Android über `manropeTypography()`.
- **Farben** aus den Server-Einstellungen wie bisher; Standard ist das grüne Theme
  (`docs/themes/redesign-*.theme`). Modus: System (Standard) / Hell / Dunkel / Eigene.
- **Kein Liquid Glass:** Kopfzeile, Menüs, Listen und Sheets sind eigene Views, keine
  System-Navigation- oder Tab-Bars. Mit Xcode 26 `UIDesignRequiresCompatibility = YES`.
- **Kein Sonne/Mond-Knopf** in den Apps (nur im Web).
- **Keine sichtbaren Scrollleisten**, nur der dünne Plattform-Indikator beim Scrollen.

## Offline-Speicher (alle Apps)

Heute hält keine App die Termine auf dem Gerät: iOS (auch iPad/Mac Catalyst) nur im
Arbeitsspeicher, Android gar nicht. Neu: jede App speichert die geladenen Termine und
Kalender auf dem Gerät, zeigt sie sofort beim Start und offline an und gleicht im
Hintergrund ab. Gilt ausdrücklich auch für iPad und Mac, sonst bringt die App dort
nichts gegenüber dem Web.

## Handy

1. **Kopfzeile:** ☰ links · rechts „Heute“ und das Ansichts-**Dropdown** (aktuelle Ansicht +
   Pfeil; Menü mit Tag / Woche / Monat / Agenda, Häkchen an der aktiven).
2. **Titelzeile** darunter über die volle Breite (z. B. „Dezember 2026“), rechts ‹ ›.
   Bei Agenda ohne ‹ ›.
3. **Seitenmenü (☰):** Meine Kalender (mit Häkchen), Gruppen, Konten & Abos, Profil,
   Einstellungen. Kein Zahnrad in der Kopfzeile. Keine untere Tab-Leiste.
4. **Plus-Knopf** unten rechts öffnet „Neuer Termin“.
5. **Monatsansicht:** Fortlaufend oder seitenweise ist eine **Einstellung**. In beiden Modi
   ‹ › und „Heute“; keine Seitenpunkte. Fortlaufend: Monatsgrenze als Treppe, Titelwechsel
   und gedimmte Tage wie in DESIGN.md beschrieben.
6. **Termin-Kachel:** Tönung der Kalenderfarbe + Punkt, Text in Theme-Farbe.
7. **Termindetails** als eigener Screen; „Bearbeiten“ öffnet den Editor.

## iPad / Mac

Layout wie das Web: Seitenleiste mit Mini-Kalender und Kalenderliste, rechts der Kalender.
Zusätzlich die **Quartalsansicht** (nur hier und im Web). Termindetails und Editor als Fenster.

## Editor (Neu / Bearbeiten)

Karten wie in den Einstellungen, von oben nach unten:

1. Titel gross
2. Ganztägig-Schalter
3. **Beginn** und **Ende**, jeweils Datum + Uhrzeit; bei ganztägig nur das Datum.
   Beide haben ein eigenes Datum (mehrtägig, über Mitternacht).
4. Kalender als farbige Auswahl-Plaketten
5. Wiederholung, Erinnerung
6. Ort, Notiz

Kopf: Abbrechen · Titel · Sichern. Datum immer im gleichen Kurzformat („So, 6. Dez.“).

## Reihenfolge

1. Grundlagen (Schrift, Theme-Ableitung, Basis-Komponenten: Knopf, Karte, Zeile, Menü)
2. Hauptscreen mit Kopf-/Titelzeile, Dropdown, Seitenmenü
3. Ansichten Tag, Woche, Monat (beide Modi), Agenda; auf iPad/Mac Quartal
4. Termindetails
5. Editor
6. Einstellungen
7. Widgets und Watch an die neuen Farben/Schrift angleichen

## Fertig, wenn

- Handy-Screens nebeneinander mit dem Prototyp gleich aussehen (Hell und Dunkel).
- Kein System-Glas in eigenen Teilen sichtbar ist.
- Alle bestehenden Tests grün sind; Widgets und Watch laufen wie vorher.
