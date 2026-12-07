import SwiftUI
import UIKit

// Local copy of the Color(hex:) initializer, since the widget extension
// is a separate target and cannot import the main app's Color extension.
extension Color {
    init(widgetHex hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (0, 0, 0)
        }
        self.init(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
    }
}

/// The redesign's look inside the widget extension. A separate target cannot
/// import the app's `Theme`, so the few pieces the widgets need live here:
/// Manrope, the readable-text pick and the event tile's tint. Values must match
/// `Theme` in the app and `design-tokens.json`.
enum WidgetTheme {
    /// How much of the event colour is mixed over the background, as in the
    /// tokens (dark 0.22, light 0.16). The snapshot carries no mode, so the
    /// background's own brightness decides.
    static func eventTint(background hex: String) -> Double {
        luminance(hex) > 0.5 ? 0.16 : 0.22
    }

    /// Event tile fill: a tint of the event colour over the app background,
    /// the same mix the app and the web make.
    static func eventFill(_ event: String, over background: String) -> Color {
        Color(widgetHex: event)
            .mix(with: Color(widgetHex: background), by: 1 - eventTint(background: background), in: .device)
    }

    /// Dark or white text on a filled swatch, by WCAG contrast — the same pick
    /// `Theme.onColor` and the web's `utils.js` make.
    static func onColor(_ hex: String) -> String {
        contrastRatio("#111111", hex) > contrastRatio("#FFFFFF", hex) ? "#111111" : "#FFFFFF"
    }

    /// Same pick, for the views that pass a `Color` around instead of a hex.
    static func onColor(_ color: Color) -> Color {
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        let l = luminance(Double(r), Double(g), Double(b))
        // #111111 against white: whichever side has more contrast wins.
        return contrast(l, luminance(of: "#111111")) > contrast(l, 1.0)
            ? Color(widgetHex: "#111111") : .white
    }

    private static func contrastRatio(_ a: String, _ b: String) -> Double {
        contrast(luminance(of: a), luminance(of: b))
    }

    private static func contrast(_ a: Double, _ b: Double) -> Double {
        (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    private static func luminance(_ hex: String) -> Double { luminance(of: hex) }

    private static func luminance(of hex: String) -> Double {
        let t = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard t.count == 6, let v = UInt32(t, radix: 16) else { return 0 }
        return luminance(Double((v >> 16) & 0xFF) / 255,
                         Double((v >> 8) & 0xFF) / 255,
                         Double(v & 0xFF) / 255)
    }

    private static func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
        let f = { (c: Double) -> Double in
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
    }

    /// Manrope, registered through this extension's own `UIAppFonts`. Falls
    /// back to the system font and says so once, rather than looking wrong in
    /// silence.
    static let hasManrope: Bool = {
        let present = UIFont(name: "Manrope-Regular", size: 12) != nil
        if !present {
            print("[WidgetTheme] Manrope is not in the widget bundle — falling back to the system font.")
        }
        return present
    }()

    /// Fixed size, as the widgets' tight grids need. `relativeTo` is for the
    /// labels that used a semantic font and scaled with Dynamic Type: keeping
    /// that is the point of the parameter.
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular,
                     relativeTo style: Font.TextStyle? = nil) -> Font {
        guard hasManrope else {
            guard let style else { return .system(size: size, weight: weight) }
            return .system(style, design: .default).weight(weight)
        }
        let name = postScriptName(for: weight)
        guard let style else { return .custom(name, size: size) }
        return .custom(name, size: size, relativeTo: style).weight(weight)
    }

    private static func postScriptName(for weight: Font.Weight) -> String {
        switch weight {
        case .medium:        return "Manrope-Medium"
        case .semibold:      return "Manrope-SemiBold"
        case .bold:          return "Manrope-Bold"
        case .heavy, .black: return "Manrope-ExtraBold"
        default:             return "Manrope-Regular"
        }
    }
}

/// Shared event time formatting for all widgets: "start – end", or the
/// localized all-day label. Keeps every widget's event row consistent.
enum WidgetTime {
    static func range(_ ev: WidgetEvent, lang: String) -> String {
        if ev.isAllDay { return WidgetL10n.t("widget.allday", lang) }
        let f = DateFormatter()
        f.locale = WidgetL10n.locale(lang)
        f.dateFormat = "HH:mm"
        let start = f.string(from: ev.start)
        // Hide a redundant identical end time (zero-length events).
        if ev.end <= ev.start { return start }
        return "\(start) – \(f.string(from: ev.end))"
    }
}

enum WidgetL10n {
    static func t(_ key: String, _ stored: String) -> String {
        let lang: String
        if stored == "de" || stored == "en" { lang = stored }
        else {
            let pref = Locale.preferredLanguages.first ?? "en"
            lang = pref.lowercased().hasPrefix("de") ? "de" : "en"
        }
        return strings[lang]?[key] ?? strings["en"]?[key] ?? key
    }

    static func locale(_ stored: String) -> Locale {
        let lang: String
        if stored == "de" || stored == "en" { lang = stored }
        else {
            let pref = Locale.preferredLanguages.first ?? "en"
            lang = pref.lowercased().hasPrefix("de") ? "de" : "en"
        }
        return Locale(identifier: lang)
    }

    private static let strings: [String: [String: String]] = [
        "de": [
            "widget.today":         "Heute",
            "widget.tomorrow":      "Morgen",
            "widget.no_events":     "Keine Termine",
            "widget.allday":        "Ganztägig",
            "widget.more":          "+%d weitere",
            "widget.upcoming":      "Nächste 7 Tage",
            "widget.no_data":       "Keine Daten – App einmal öffnen",
            "widget.display.today_title":       "Heute",
            "widget.display.today_desc":        "Heutige Termine auf einen Blick.",
            "widget.display.days_title":        "Heute & Morgen",
            "widget.display.days_desc":         "Termine der nächsten zwei Tage.",
            "widget.display.upcoming_title":    "Nächste 7 Tage",
            "widget.display.upcoming_desc":     "Termine der nächsten 7 Tage.",
            "widget.display.thisweek_title":    "Diese Woche",
            "widget.display.thisweek_desc":     "Wochenraster mit Terminen.",
            "widget.display.twoweeks_title":    "Zwei Wochen",
            "widget.display.twoweeks_desc":     "Zwei-Wochen-Raster mit Terminen.",
            "widget.display.threedays_title":   "Drei Tage",
            "widget.display.threedays_desc":    "Drei-Tages-Ansicht mit Terminen.",
            "widget.display.upnext_title":      "Up Next + Kalender",
            "widget.display.upnext_desc":       "Nächste Termine mit Monatsübersicht.",
            "widget.display.calday_title":      "Tag & Termine",
            "widget.display.calday_desc":       "Datum, Wochenübersicht und nächste Termine.",
            "widget.display.lockscreen_title":  "Datum",
            "widget.display.lockscreen_desc":   "Aktuelles Datum und nächster Termin.",
            "widget.display.twomonth_title":    "Zwei Monate",
            "widget.display.twomonth_desc":     "Aktueller und nächster Monat auf einen Blick.",
            "widget.display.nownext_title":     "Jetzt & Nächstes",
            "widget.display.nownext_desc":      "Aktueller Termin und nächste Ereignisse.",
            "widget.cw":                        "KW",
            "widget.running":                   "Läuft",
            "widget.events_count":              "Termine",
            "widget.display.lockscreen_count_title":    "Termine heute",
            "widget.display.lockscreen_count_desc":     "Anzahl und Liste heutiger Termine.",
            "widget.display.lockscreen_countdown_title": "Countdown",
            "widget.display.lockscreen_countdown_desc":  "Zeit bis zum nächsten Termin."
        ],
        "en": [
            "widget.today":         "Today",
            "widget.tomorrow":      "Tomorrow",
            "widget.no_events":     "No events",
            "widget.allday":        "All-day",
            "widget.more":          "+%d more",
            "widget.upcoming":      "Next 7 days",
            "widget.no_data":       "No data – open the app once",
            "widget.display.today_title":       "Today",
            "widget.display.today_desc":        "Today's events at a glance.",
            "widget.display.days_title":        "Today & tomorrow",
            "widget.display.days_desc":         "Events for the next two days.",
            "widget.display.upcoming_title":    "Next 7 days",
            "widget.display.upcoming_desc":     "Events for the next 7 days.",
            "widget.display.thisweek_title":    "This Week",
            "widget.display.thisweek_desc":     "Week grid with events.",
            "widget.display.twoweeks_title":    "Two Weeks",
            "widget.display.twoweeks_desc":     "Two-week grid with events.",
            "widget.display.threedays_title":   "Three Days",
            "widget.display.threedays_desc":    "Three-day view with events.",
            "widget.display.upnext_title":      "Up Next + Calendar",
            "widget.display.upnext_desc":       "Next events with month overview.",
            "widget.display.calday_title":      "Day & Events",
            "widget.display.calday_desc":       "Date, week overview and upcoming events.",
            "widget.display.lockscreen_title":  "Date",
            "widget.display.lockscreen_desc":   "Current date and next event.",
            "widget.display.twomonth_title":    "Two Months",
            "widget.display.twomonth_desc":     "Current and next month at a glance.",
            "widget.display.nownext_title":     "Now & Next",
            "widget.display.nownext_desc":      "Current event and upcoming events.",
            "widget.cw":                        "W",
            "widget.running":                   "Running",
            "widget.events_count":              "Events",
            "widget.display.lockscreen_count_title":    "Today's Events",
            "widget.display.lockscreen_count_desc":     "Count and list of today's events.",
            "widget.display.lockscreen_countdown_title": "Countdown",
            "widget.display.lockscreen_countdown_desc":  "Time until your next event."
        ]
    ]
}
