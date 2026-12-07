import SwiftUI

/// Where a drawer entry leads. The drawer is an overlay, not a navigation
/// stack, so the host presents these as sheets.
enum MenuDestination: String, Identifiable {
    case groups, accounts, profile, settings, server
    var id: String { rawValue }
}

/// The side menu (☰), as the "Prototyp – Handy" artboard draws it: the wordmark,
/// "Meine Kalender" with coloured check boxes, "Gruppen", and the account
/// entries pinned to the bottom. It is ONE list, so the whole menu scrolls
/// together — the old split (fixed header, scrolling middle, fixed footer) is
/// what made it read as three stacked panes. The calendar rows reorder by long
/// press, the same list that holds everything else.
struct CalendarDrawer: View {
    let api: CalendarrAPI
    let store: CalendarStore
    let groups: [CalGroup]
    let onSwitchGroup: (CalGroup?) -> Void
    let onOpen: (MenuDestination) -> Void
    let onSync: () -> Void
    let onClose: () -> Void
    /// Loaded by the host, so switching between the overlay menu and the
    /// sidebar does not throw the calendar list away and fetch it again.
    let calendars: CalendarListModel
    /// Pinned beside the calendar instead of sliding over it (iPad, Mac, a wide
    /// Split View). The sidebar adds the mini month; creating an event stays on
    /// the floating button, which keeps the sidebar for calendars.
    var isSidebar: Bool = false

    @Environment(AppState.self) private var appState
    @AppStorage("appLanguage")     private var appLang = "system"
    @AppStorage("surfaceColor")    private var surfaceHex = ""
    @AppStorage("textColor")       private var textHex = ""
    @AppStorage("lineColor")       private var lineHex = ""
    @AppStorage("primaryColor")    private var primaryHex = ""
    @AppStorage("textContrast")    private var textContrast = 3
    @AppStorage("showMiniMonth")   private var showMiniMonth = true

    private var textColor: Color { themeColor(textHex, Theme.dark.text) }
    private var mutedColor: Color { textColor.opacity(secondaryTextOpacity(textContrast)) }
    private var accentColor: Color { themeColor(primaryHex, Theme.dark.accent) }
    private var lineColor: Color { themeColor(lineHex, Theme.dark.line) }

    var body: some View {
        List {
            brandRow
            if isSidebar && showMiniMonth {
                MiniMonthView(store: store)
                    .padding(.vertical, Theme.Space.sm)
                    .drawerRow()
            }
            CalendarFilterContent(api: api, store: store, model: calendars)
            groupSection
            footerSection
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(themeColor(surfaceHex, Theme.dark.surface))
        .foregroundStyle(textColor)
        .overlay(alignment: .trailing) {
            Rectangle().fill(lineColor).frame(width: 0.5)
        }
    }

    // MARK: – Wordmark

    private var brandRow: some View {
        HStack(spacing: Theme.Space.sm) {
            Image(systemName: "calendar")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(hex: Theme.onColor(primaryHex.isEmpty ? Theme.dark.accent : primaryHex)))
                .frame(width: 28, height: 28)
                .background(accentColor, in: RoundedRectangle(cornerRadius: 8))
            Text("Calendarr")
                .font(Theme.font(Theme.TypeSize.headline, .bold))
            Spacer(minLength: 0)
            Text(appState.username)
                .font(Theme.font(Theme.TypeSize.caption))
                .foregroundStyle(mutedColor)
                .lineLimit(1)
        }
        .padding(.top, Theme.Space.lg)
        .padding(.bottom, Theme.Space.sm)
        .drawerRow()
    }

    // MARK: – Groups

    /// Groups as rows, not chips in a sideways scroll: the prototype lists them,
    /// and "Persönlich" is the row that leaves a group again.
    @ViewBuilder private var groupSection: some View {
        if !groups.isEmpty {
            Section {
                groupRow(label: L10n.t("groups.personal", appLang),
                         symbol: "person",
                         selected: store.activeGroup == nil) { onSwitchGroup(nil) }
                ForEach(groups) { g in
                    groupRow(label: g.name,
                             symbol: GroupIcons.symbol(g.icon),
                             selected: store.activeGroup?.id == g.id) { onSwitchGroup(g) }
                }
            } header: {
                DrawerSectionHeader(L10n.t("groups.title", appLang)).drawerRow()
            }
        }
    }

    private func groupRow(label: String, symbol: String, selected: Bool,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.md) {
                Image(systemName: symbol)
                    .font(.system(size: 15))
                    .foregroundStyle(selected ? accentColor : mutedColor)
                    .frame(width: 22)
                Text(label)
                    .font(Theme.font(Theme.TypeSize.bodyLarge, selected ? .semibold : .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Space.sm)
            .frame(minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.field)
                    .fill(selected ? accentColor.opacity(0.18) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .drawerRow(vertical: 1)
    }

    // MARK: – Account entries

    private var footerSection: some View {
        Section {
            // Three, and no more: groups, accounts, profile and server are rows
            // inside Settings now, so the menu does not list a screen twice.
            entry(L10n.t("menu.section.settings", appLang), "gearshape") { onOpen(.settings) }
            entry(L10n.t("menu.sync", appLang), "arrow.triangle.2.circlepath", action: onSync)
            entry(L10n.t("menu.logout", appLang), "rectangle.portrait.and.arrow.right",
                  danger: true) {
                onClose()
                // Let the drawer finish closing before the root view swaps.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { appState.logout() }
            }
        } header: {
            Rectangle()
                .fill(lineColor)
                .frame(height: 0.5)
                .padding(.vertical, Theme.Space.sm)
                .drawerRow(vertical: 0)
        }
    }

    private func entry(_ label: String, _ symbol: String,
                       danger: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.md) {
                Image(systemName: symbol)
                    .font(.system(size: 15))
                    .foregroundStyle(danger ? Color.red : mutedColor)
                    .frame(width: 22)
                Text(label)
                    .font(Theme.font(Theme.TypeSize.bodyLarge, .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(danger ? Color.red : textColor)
            .padding(.horizontal, Theme.Space.sm)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .drawerRow(vertical: 1)
    }
}
