import SwiftUI

/// The redesign's look, derived from `docs/design-tokens.json`.
///
/// That file is the source of truth for web, iOS and Android — change a value
/// there and here, never only here. See `docs/DESIGN.md`, section
/// "Redesign 12/2026".
///
/// The app has no sun/moon button (web only): it follows the system unless the
/// user picks Light, Dark or Manual in settings.
enum Theme {

    // MARK: – Mode

    /// Mirrors the web's `theme_mode` so a mode chosen on one client means the
    /// same on the next.
    enum Mode: String, CaseIterable {
        case system, light, dark, manual

        /// The scheme a mode resolves to. Manual sits on the dark base, which is
        /// what `resolvedScheme()` in settings-sync.js does.
        func scheme(system: ColorScheme) -> ColorScheme {
            switch self {
            case .light: return .light
            case .dark, .manual: return .dark
            case .system: return system
            }
        }

        /// What SwiftUI should force; nil leaves the system in charge.
        var preferredColorScheme: ColorScheme? {
            switch self {
            case .light: return .light
            case .dark, .manual: return .dark
            case .system: return nil
            }
        }

        /// True while the per-colour settings apply at all (web: `colorsEditable`).
        var colorsEditable: Bool { self == .manual }
    }

    // MARK: – Palette

    struct Palette {
        let bg: String
        let surface: String
        let raised: String
        let line: String
        let lineSubtle: String
        let text: String
        let textMuted: String
        let textFaint: String
        let accent: String
        let accentText: String
        let onAccent: String
        let segment: String
        let now: String
        /// How much of the event colour is mixed over the background.
        let eventTint: Double
    }

    static let dark = Palette(
        bg: "#121315", surface: "#1A1B1E", raised: "#232428",
        line: "#25262A", lineSubtle: "#202124",
        text: "#ECEBE7", textMuted: "#A2A3A8", textFaint: "#7C7D82",
        accent: "#27A05A", accentText: "#5BC98A", onAccent: "#0B1A11",
        segment: "#232428", now: "#FF6B6B", eventTint: 0.22
    )

    static let light = Palette(
        bg: "#F6F5F1", surface: "#FFFFFF", raised: "#FFFFFF",
        line: "#EAE8E3", lineSubtle: "#F0EEE9",
        text: "#1C1D1F", textMuted: "#5E6066", textFaint: "#8A8C91",
        accent: "#1F8A4C", accentText: "#15683A", onAccent: "#FFFFFF",
        segment: "#ECEAE4", now: "#D93A3A", eventTint: 0.16
    )

    static func palette(_ scheme: ColorScheme) -> Palette {
        scheme == .light ? light : dark
    }

    /// Readable text on a filled swatch of `hex` — the same WCAG contrast pick
    /// the web makes in `utils.js` (`onColour`), so a custom today or accent
    /// colour gets dark text on both platforms instead of unreadable white.
    static func onColor(_ hex: String) -> String {
        contrastRatio("#111111", hex) > contrastRatio("#FFFFFF", hex) ? "#111111" : "#FFFFFF"
    }

    private static func contrastRatio(_ a: String, _ b: String) -> Double {
        let (l1, l2) = (luminance(a), luminance(b))
        let (hi, lo) = (max(l1, l2), min(l1, l2))
        return (hi + 0.05) / (lo + 0.05)
    }

    private static func luminance(_ hex: String) -> Double {
        let t = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard t.count == 6, let v = UInt32(t, radix: 16) else { return 0 }
        let parts = [Double((v >> 16) & 0xFF), Double((v >> 8) & 0xFF), Double(v & 0xFF)].map { c -> Double in
            let s = c / 255
            return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }

    // MARK: – Shape and spacing

    enum Radius {
        static let event: CGFloat = 6
        static let eventLarge: CGFloat = 8
        static let field: CGFloat = 10
        static let card: CGFloat = 16
        static let sheet: CGFloat = 20
        static let full: CGFloat = 999
    }

    enum Space {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    enum TypeSize {
        static let caption: CGFloat = 11
        static let label: CGFloat = 12
        static let body: CGFloat = 13
        static let bodyLarge: CGFloat = 14
        static let title: CGFloat = 18
        static let headline: CGFloat = 22
        static let display: CGFloat = 28
    }

    // MARK: – Font

    /// Manrope, bundled, on every client — the apps should look alike, not
    /// native. `Font.custom` falls back to the system font without a word when
    /// the family is missing, so the check is explicit: a build without the
    /// font files says so once instead of quietly looking wrong.
    static let hasManrope: Bool = {
        let present = UIFont(name: "Manrope-Regular", size: 12) != nil
        if !present {
            print("[Theme] Manrope is not in the bundle — falling back to the system font.")
        }
        return present
    }()

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        guard hasManrope else { return .system(size: size, weight: weight) }
        return .custom(postScriptName(for: weight), size: size)
    }

    private static func postScriptName(for weight: Font.Weight) -> String {
        switch weight {
        case .medium:               return "Manrope-Medium"
        case .semibold:             return "Manrope-SemiBold"
        case .bold:                 return "Manrope-Bold"
        case .heavy, .black:        return "Manrope-ExtraBold"
        default:                    return "Manrope-Regular"
        }
    }

    // MARK: – Applying a palette

    /// The UserDefaults keys the views read their colours from, paired with the
    /// palette value each one takes.
    private static func colorDefaults(_ p: Palette) -> [String: String] {
        [
            "backgroundColor":   p.bg,
            "surfaceColor":      p.surface,
            "segmentColor":      p.segment,
            "textColor":         p.text,
            "lineColor":         p.line,
            "primaryColor":      p.accent,
            "todayColor":        p.accent,
            "accentColor":       p.now,
            "monthDividerColor": p.accent,
            "monthLabelColor":   p.accentText,
        ]
    }

    /// Writes the palette into the keys the views already read, so the whole app
    /// follows the mode without every view learning about `Theme`.
    ///
    /// In Manual mode nothing is written — those are the user's own colours.
    /// Unlike the web this does not consider an admin instance theme; the app
    /// does not read instance branding yet.
    static func apply(mode: Mode, system: ColorScheme) {
        guard mode != .manual else { return }
        let d = UserDefaults.standard
        for (key, value) in colorDefaults(palette(mode.scheme(system: system))) {
            d.set(value, forKey: key)
        }
    }

    // MARK: – Migration

    /// Colours the app shipped with before the redesign. Someone still running
    /// exactly these had never changed them, so the new palette may take over;
    /// anyone else keeps what they picked and is moved to Manual.
    private static let preRedesign: [String: String] = [
        "primaryColor": "#4285F4", "accentColor": "#EA4335", "todayColor": "#4285F4",
        "textColor": "#FFFFFF", "backgroundColor": "#000000", "lineColor": "#3A3A52",
        "monthDividerColor": "#7090C0", "monthLabelColor": "#7090C0",
    ]

    /// Picks the starting mode once, the first time this build runs.
    static func migrateModeIfNeeded() {
        let d = UserDefaults.standard
        guard d.string(forKey: "themeMode") == nil else { return }
        let customised = preRedesign.contains { key, old in
            guard let have = d.string(forKey: key), !have.isEmpty else { return false }
            return have.caseInsensitiveCompare(old) != .orderedSame
        }
        d.set(customised ? Mode.manual.rawValue : Mode.system.rawValue, forKey: "themeMode")
    }
}
