import SwiftUI

/// The redesign's base components (REDESIGN-APPS.md, "Grundlagen"): card, row,
/// icon button, chip. They read the live theme colours out of AppStorage, the
/// same keys the calendar views use, so a mode switch or a server pull moves
/// them along with everything else.

/// A stored colour, falling back to the palette when the key holds nothing —
/// older installs wrote "" for "use the system material".
func themeColor(_ hex: String, _ fallback: String) -> Color {
    Color(hex: hex.isEmpty ? fallback : hex)
}

/// A surface card with the sheet's corner radius. Holds one group of rows.
struct ThemeCard<Content: View>: View {
    var spacing: CGFloat = Theme.Space.md
    var padding: CGFloat = Theme.Space.lg
    @ViewBuilder var content: Content

    @AppStorage("surfaceColor") private var surfaceHex = ""

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.card)
                    .fill(themeColor(surfaceHex, Theme.dark.surface))
            )
    }
}

/// Icon on the left, content on the right — the detail row of the mockup.
struct ThemeRow<Content: View>: View {
    let symbol: String
    @ViewBuilder var content: Content

    @AppStorage("textColor")    private var textHex = ""
    @AppStorage("textContrast") private var textContrast = 3

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.md) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .frame(width: 20)
                .foregroundStyle(themeColor(textHex, Theme.dark.text)
                    .opacity(secondaryTextOpacity(textContrast)))
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A round icon button for the sheet header. No label — the symbol carries it,
/// so it gets an accessibility label of its own.
struct ThemeIconButton: View {
    let symbol: String
    let label: String
    var danger = false
    let action: () -> Void

    @AppStorage("segmentColor") private var segmentHex = ""
    @AppStorage("textColor")    private var textHex = ""

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 32, height: 32)
                .foregroundStyle(danger ? Color.red : themeColor(textHex, Theme.dark.text))
                .background(
                    Circle().fill(themeColor(segmentHex, Theme.dark.segment))
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Calendar name with its colour dot, as in the popup header on the web.
struct CalendarChip: View {
    let name: String
    let color: Color

    @AppStorage("segmentColor") private var segmentHex = ""
    @AppStorage("textColor")    private var textHex = ""
    @AppStorage("textContrast") private var textContrast = 3

    var body: some View {
        HStack(spacing: 7) {
            EventDot(color: color)
            if !name.isEmpty {
                Text(name)
                    .font(Theme.font(Theme.TypeSize.label, .medium))
                    .lineLimit(1)
                    .foregroundStyle(themeColor(textHex, Theme.dark.text)
                        .opacity(secondaryTextOpacity(textContrast)))
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, name.isEmpty ? 8 : 10)
        .padding(.vertical, 5)
        .background(
            Capsule().fill(themeColor(segmentHex, Theme.dark.segment))
        )
    }
}

/// The box around an input inside a card. Cards are the surface colour, so a
/// field needs the segment fill to read as editable.
private struct ThemeFieldBox: ViewModifier {
    @AppStorage("segmentColor") private var segmentHex = ""

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, Theme.Space.md)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.field)
                    .fill(themeColor(segmentHex, Theme.dark.segment))
            )
    }
}

extension View {
    func themeField() -> some View { modifier(ThemeFieldBox()) }
}

/// The small muted caption above a group of inputs.
struct ThemeFieldLabel: View {
    let text: String

    @AppStorage("textColor")    private var textHex = ""
    @AppStorage("textContrast") private var textContrast = 3

    var body: some View {
        Text(text)
            .font(Theme.font(Theme.TypeSize.label, .semibold))
            .foregroundStyle(themeColor(textHex, Theme.dark.text)
                .opacity(secondaryTextOpacity(textContrast)))
    }
}

/// A selectable calendar badge — the editor's calendar picker
/// (REDESIGN-APPS.md: "Kalender als farbige Auswahl-Plaketten").
struct CalendarBadge: View {
    let name: String
    let color: Color
    let selected: Bool
    let action: () -> Void

    @AppStorage("segmentColor") private var segmentHex = ""
    @Environment(\.colorScheme) private var scheme
    @AppStorage("backgroundColor") private var bgHex = ""

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                EventDot(color: color)
                Text(name)
                    .font(Theme.font(Theme.TypeSize.body, selected ? .semibold : .regular))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                Capsule().fill(selected
                    ? Theme.eventFill(color, over: themeColor(bgHex, Theme.dark.bg), scheme: scheme)
                    : themeColor(segmentHex, Theme.dark.segment))
            )
            .overlay(
                Capsule().strokeBorder(color, lineWidth: selected ? 1.5 : 0)
            )
        }
        .buttonStyle(.plain)
    }
}

/// A settings group: caption above, the rows in a card, an optional note under
/// it. Replaces `Section(header:footer:)` outside a Form.
struct ThemeSection<Content: View>: View {
    var title: String? = nil
    var note: String? = nil
    // Settings rows are mostly one line of text, and 12pt between them read as
    // one squeezed block. 16 gives each row its own line.
    var spacing: CGFloat = Theme.Space.lg
    @ViewBuilder var content: Content

    @AppStorage("textColor")    private var textHex = ""
    @AppStorage("textContrast") private var textContrast = 3

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            if let title { ThemeFieldLabel(text: title) }
            ThemeCard(spacing: spacing) { content }
            if let note {
                Text(note)
                    .font(Theme.font(Theme.TypeSize.caption))
                    .foregroundStyle(themeColor(textHex, Theme.dark.text)
                        .opacity(secondaryTextOpacity(textContrast)))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The check box in front of a calendar name (prototype "Prototyp – Handy",
/// side menu): the calendar's own colour with a tick while it is shown, an
/// empty outline while it is hidden. The tick picks dark or white by contrast,
/// so a pale calendar colour keeps a readable mark.
struct CalendarCheckBox: View {
    let colorHex: String
    let checked: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(checked ? Color(hex: colorHex) : .clear)
            .frame(width: 20, height: 20)
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color(hex: colorHex).opacity(checked ? 0 : 0.7), lineWidth: 1.5)
            }
            .overlay {
                if checked {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(hex: Theme.onColor(colorHex)))
                }
            }
    }
}

/// A section label in the side menu: small, upper case, wide-tracked — the
/// prototype's "MEINE KALENDER" / "GRUPPEN".
struct DrawerSectionHeader: View {
    let title: String
    @AppStorage("textColor")    private var textHex = ""
    @AppStorage("textContrast") private var textContrast = 3

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title.uppercased())
            .font(Theme.font(Theme.TypeSize.label, .semibold))
            .tracking(0.7)
            .foregroundStyle(themeColor(textHex, Theme.dark.text)
                .opacity(secondaryTextOpacity(textContrast)))
            .textCase(nil)
    }
}

/// Row chrome for the side menu's single list: no cell background, no hairline,
/// the prototype's 12pt gutter. Applied to every row of the menu — including
/// the calendar rows, which the filter sheet shows with the same chrome.
extension View {
    func drawerRow(vertical: CGFloat = 3) -> some View {
        self.listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: vertical, leading: Theme.Space.md,
                                      bottom: vertical, trailing: Theme.Space.md))
    }
}
