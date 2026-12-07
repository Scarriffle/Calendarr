import SwiftUI

/// The redesign's event tile: a tint of the event colour over the app
/// background, a dot in the full colour, text in the theme colour — never white
/// on a solid block (docs/DESIGN.md, "Redesign 12/2026"). Same mix as the web's
/// `color-mix(in srgb, var(--ev) var(--ev-tint), var(--bg-app))` in app.css, so
/// both platforms land on the same colour.
///
/// Reads the live colours out of AppStorage instead of the palette: in Manual
/// mode those are the user's own, and the tint has to sit on the background
/// that is actually drawn.
struct EventTileStyle: ViewModifier {
    let eventColor: Color
    var radius: CGFloat = Theme.Radius.event

    @AppStorage("backgroundColor") private var bgHex = Theme.dark.bg
    @AppStorage("textColor") private var textHex = Theme.dark.text
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .foregroundStyle(Color(hex: textHex))
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(Theme.eventFill(eventColor, over: Color(hex: bgHex), scheme: scheme))
            )
    }
}

extension View {
    func eventTile(_ eventColor: Color, radius: CGFloat = Theme.Radius.event) -> some View {
        modifier(EventTileStyle(eventColor: eventColor, radius: radius))
    }
}

extension Theme {
    /// `color-mix(in srgb, event tint%, background)` — `.device` is sRGB, which
    /// is what the web's `in srgb` does; `.perceptual` would drift from it.
    static func eventFill(_ event: Color, over background: Color, scheme: ColorScheme) -> Color {
        event.mix(with: background, by: 1 - palette(scheme).eventTint, in: .device)
    }
}

/// The dot that carries the full event colour next to the title.
struct EventDot: View {
    let color: Color
    var size: CGFloat = 7

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
    }
}
