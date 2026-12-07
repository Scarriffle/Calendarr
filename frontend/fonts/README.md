# Fonts

Self-hosted so a Calendarr instance makes no third-party request and works
offline. Fetched from Google Fonts; see `LICENSE.txt` for the full licence text.

| File | Font | Version | Weights | Subset |
|---|---|---|---|---|
| `manrope-latin.woff2` | Manrope | 5.3.2 (@fontsource-variable) | 200–800 (variable) | latin |
| `manrope-latin-ext.woff2` | Manrope | 5.3.2 (@fontsource-variable) | 200–800 (variable) | latin-ext |
| `roboto-mono-latin.woff2` | Roboto Mono | v31 | 400 | latin |
| `roboto-mono-latin-ext.woff2` | Roboto Mono | v31 | 400 | latin-ext |

Manrope is the app font since the redesign (docs/DESIGN.md) and is licensed
under the **SIL Open Font License 1.1** (`MANROPE-OFL.txt`,
https://github.com/googlefonts/manrope). Roboto Mono is licensed under the
**Apache License 2.0** (https://github.com/googlefonts/roboto). Only the latin and latin-ext subsets
are shipped: every language Calendarr translates into (de, ch, en, fr, it, nl,
da, no, sv, fi) uses Latin script. Glyphs outside those ranges — Cyrillic in an
event title, say — fall back to the system font, which is what `unicode-range`
in `../css/app.css` is for.

Roboto Mono ships as the static 400 instance, not the variable file: it is used
only for hex values and the TOTP secret, never bold, so the variable file would
cost 32 KB for nothing.

`Google Sans` is deliberately **not** used. It is Google-internal and not
licensed for third parties; it was named in the font stack but never loaded.
