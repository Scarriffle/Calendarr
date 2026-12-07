# Übergabe an Claude Code (Stand 07.12.2026)

Zusammenfassung der Arbeit aus dem Claude-Chat, damit Claude Code lokal übernehmen kann.
Arbeitsweise und Build-Befehle stehen in `CLAUDE.md`, das gilt weiter.

## Erledigt (auf `beta`)

- Web v118–v121: Manrope, grünes Standard-Theme (hell + dunkel), Ansichts-Dropdown neben
  „Heute“, neues Kontextmenü am Tag, kompakter Termin-Editor, Ausblend-Verlauf bei
  scrollbaren Dialogen, Admin kann Instanz-Themes auf Standard zurücksetzen.
- Geburtstage aus Kontakten (Server + Web + iOS):
  - Server: `LocalEvent.birthday_state` (`remove`, `set_date`, `hidden`, `memorial`) und
    `birthday_reason`; `LocalCalendar.birthday_delete_in_contact` (Standard aus).
    Endpunkte `POST /api/birthdays/{uid}/action`, `GET /api/birthdays/hidden`.
    Tests: `backend/tests/test_birthday_actions.py`.
  - Web: eigenes Popup, „Warum entfernen?“, „Datum ändern“, ausstehend schraffiert,
    Gedenktag grau, Einstellungen mit Schalter und Liste „Ausgeblendete Geburtstage“.
  - iOS: `BirthdayDetailView.swift`; `BirthdaysImporter.sync` führt `remove`/`set_date`
    im Kontakt aus und meldet `applied`/`failed`.
- Doku: `docs/REDESIGN-APPS.md` (Bauanleitung Apps), `docs/DESIGN.md` Abschnitt
  „Redesign 12/2026“, `docs/design-tokens.json`.

## Offen, in dieser Reihenfolge

1. **Geburtstage auf dem Gerät testen** (macht der Nutzer): im Web entfernen → iPhone-App
   öffnen → Geburtstag im Kontakt und im Kalender weg. Fehler hier zuerst beheben.
2. ~~**Android Geburtstage**~~ — erledigt (`ContactsWriter.kt`, Zustände im Abgleich,
   `BirthdayDetailScreen.kt`). **Noch nicht gebaut**: Android Studio fehlt auf dem Mac
   mini, der Nutzer muss `./gradlew assembleDebug` und `./gradlew test` laufen lassen.
   Ohne `ACTION_EDIT`-Fallback: das Event-Payload trägt die Geräte-ID, aber nicht die
   Kontakt-ID. Reicht bis targetSdk 36, siehe `shortcut:`-Kommentar in `ContactsWriter.kt`.
3. **App-Redesign** nach `docs/REDESIGN-APPS.md`: Oberfläche neu (iOS `Views/`,
   Android `ui/`), Logik bleibt. Vorlage: Canvas „Calendarr Redesign“, Prototypen
   Handy und Web (https://claude.ai/artifact/1LgyRqrP7Jvr9NryGXfUHw).
   Der Offline-Speicher steht noch aus — auf Wunsch des Nutzers kam der Look zuerst.
   - iOS erledigt: Theme aus den Tokens (hell/dunkel/System/Eigene), Manrope,
     kein Liquid Glass, Kopf- und Titelzeile mit ausgeschriebener Ansichtswahl
     (Segmente statt Dropdown — inline ab 700pt, auf dem Handy eigene Zeile), getönte
     Termin-Kacheln mit Punkt, Heute-Marker in Theme-Farbe, gedimmte Tage
     anderer Monate, Termindetails und Editor als Karten, Einstellungen als Karten
     (`Views/Components.swift` hält die Basis-Komponenten).
     Seitenmenü nach dem Artboard „Prototyp – Handy": ein einziges `List` —
     Wortmarke, „Meine Kalender" mit farbigen Kästchen, „Gruppen" als Zeilen,
     unten genau drei Knöpfe (Einstellungen, Synchronisieren, Abmelden).
     Gruppen, Konten, Profil und Server sind Zeilen in den Einstellungen. Umsortieren per langem Druck auf eine Kalenderzeile;
     der Schalter „Sortieren" ist weg.
     Ab 800pt Fensterbreite (iPad, Mac, breite Split View) steht dasselbe Menü
     als feste Seitenleiste neben dem Kalender, mit Mini-Monat wie im Artboard
     „Prototyp – Web"; neue Termine macht überall der Knopf unten rechts.
     Die Kalenderliste lädt ein `CalendarListModel`, das dem Host gehört — als
     `@State` in den Zeilen selbst mit `.task` am wechselnden `Group` hing das
     Laden am Spinner, den es ersetzen sollte, und blieb auf dem iPad hängen.
     Die Seitenleiste lässt sich über den Menüknopf einklappen
     (`sidebarCollapsed`), der Mini-Monat über die Einstellungen abschalten
     (`showMiniMonth`); beides geräte-lokal. Der Mini-Monat markiert nur, was
     die Ansicht daneben wirklich zeigt — Woche in der Wochenansicht, Tag in
     der Tagesansicht, in Monat/Quartal/Terminen nichts.
     Widgets und Watch-App auf Manrope und die Theme-Farben gebracht; die
     Schriftdateien liegen dazu in jedem Bundle (Widget über `UIAppFonts`,
     Watch über Registrierung beim Start, weil deren Plist generiert wird).
   - iOS offen: Wiederholung im Editor. Die Watch-Komplikationen behalten bewusst die Systemschrift —
     die zeichnet das Zifferblatt, und prüfen kann man das nur am Gerät.
   - Android offen: ganze Oberfläche, `Theme.kt` hat noch keinen Modus und keine
     helle Palette.
   - Die Artboards liegen im Design-Canvas „Calendarr Redesign"
     (`project/AppWeb.dc.html`, `project/AppPhone.dc.html`) — dort nachsehen
     statt aus `REDESIGN-APPS.md` zu raten.
4. Web-Reste: Monatskopf/Monatsgrenze wie im Prototyp, Editor als Zeilen
   (Beschriftung links, Wert rechts).
   - Seitenleiste erledigt: Erstellen-Block 44px/Radius 12, Mini-Monat mit
     runden Zellen und getönter Wochenzeile, Kalenderzeilen mit farbigem
     Häkchen-Kästchen (Farbfeld nur noch beim Überfahren, es öffnet die
     Farbwahl), Einstellungen und Profil unten angeheftet.
5. ~~Aufräumen~~ — erledigt: `xcuserdata/` ignoriert und aus dem Index, `.git/stale-*`
   gelöscht. Dabei aufgefallen: die `.gitignore` enthielt ein nicht verankertes `data/`,
   das auch das Android-Quellpaket `.../calendarr/data/` ignoriert hat — neue Dateien
   dort wurden stillschweigend nicht aufgenommen. Jetzt `/data/` und `backend/data/`.

## Bekannt

- `backend/tests/test_invites.py` hat einen Test, der schon vor diesen Änderungen
  fehlschlägt (Helfer liefert ein Tupel statt eines Tokens).
- Neue Web-Texte gibt es nur auf Deutsch und Englisch; andere Sprachen fallen auf Englisch zurück.
