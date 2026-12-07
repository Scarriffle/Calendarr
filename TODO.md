# TODO – Calendarr

Stand 06.12.2026. Liste zum Abarbeiten; erledigte Punkte abhaken oder löschen.

## Redesign (entschieden: Look wie im Mockup)

Mockup: https://claude.ai/artifact/1LgyRqrP7Jvr9NryGXfUHw – flach, kein Liquid Glass,
heller warmer Grund, eine Akzentfarbe, getönte Terminkacheln mit Farbpunkt,
gleiche Bausteine auf allen Plattformen. **Schrift ist noch offen.**

- [x] Web: Terminkacheln getönt mit Farbpunkt, Ecken 6 px, heutiger Tag als
      abgerundetes Quadrat; gedämpfte Schrift im hellen Theme stimmt jetzt.
- [ ] Web: Mockup-Farben als helles Instanz-Theme setzen
      (`docs/themes/redesign-light.theme`) und im Browser ansehen.
- [ ] Web: restliche Flächen nach Mockup (Seitenleiste, Wochenraster als Karte,
      Ansichts-Umschalter als Segment).
- [x] Schrift: Manrope überall, in die Apps eingebettet. Akzent: Grün.
      Standard: Web dunkel, Apps folgen dem System. Werte in `docs/design-tokens.json`.
- [x] Web: Manrope, grüne Standardfarben (dunkel + hell), Kacheltönung je Modus,
      lesbare Schrift auf grünen Flächen.
- [x] `Theme.swift` aus `docs/design-tokens.json` abgeleitet: Palette hell/dunkel,
      Radien, Abstände, Schriftgrössen, `theme_mode` (System/Hell/Dunkel/Manuell)
      synchron mit dem Web. `Theme.kt` fehlt noch.
- [x] Manrope in iOS und Android eingebettet (statische TTFs, OFL in beiden
      Bundles). iOS über `Theme.font(...)`, Android über `manropeTypography()`.
- [ ] `Theme.kt` aus `docs/design-tokens.json` ableiten — Android nimmt seine
      Farben noch aus `AppSettings`, ohne Modus und ohne helle Palette.
- [x] Grüne Standardfarben fest im Web-Code (`DEFAULT_COLORS`, `DEFAULT_COLORS_LIGHT`).
- [ ] Instanz-Theme im Admin-Bereich zurücksetzen oder `redesign-*.theme` laden, sonst überdeckt das alte Instanz-Theme die neuen Standardfarben.
- [x] Web: Sonne/Mond-Umschalter neben den Pfeilen.
- [x] Sonne/Mond-Umschalter: nur im Web, die Apps folgen System/Einstellung (entschieden).
- [ ] iOS: Farben und Liquid Glass sind erledigt (`UIDesignRequiresCompatibility`,
      Palette aus den Tokens, neue Kopf-/Titelzeile mit Ansichts-Dropdown). Offen:
      Kachel-Stil und Ecken in den Ansichten, `Color.accentColor` durch die
      Token-Farbe ersetzen, Widgets und Watch mitziehen.
- [ ] Android: neu nach Mockup (bestehender Kotlin-Code ist kein Muss).
      Entscheidung offen: weiter nativ (Compose) oder gemeinsame Handy-App
      (Compose Multiplatform / Flutter); Widgets/Watch bleiben auf iOS nativ.
- [ ] Designsystem einmal festhalten (Tokens als JSON) und daraus Web-CSS,
      Swift-Konstanten und Compose-Theme ableiten, damit es nicht wieder
      auseinanderläuft.
- [ ] THEME.md an die neuen Standardwerte anpassen.

## Sonstiges

- [ ] CalDAV funktioniert noch nicht sauber.
- [x] `ios/…/xcuserdata/…/UserInterfaceState.xcuserstate` aus dem Index genommen und
      `xcuserdata/` ignoriert.
