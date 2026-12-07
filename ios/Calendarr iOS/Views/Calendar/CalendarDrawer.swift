import SwiftUI

/// Where a drawer entry leads. The drawer is an overlay, not a navigation
/// stack, so the host presents these as sheets.
enum MenuDestination: String, Identifiable {
    case groups, accounts, profile, settings, server
    var id: String { rawValue }
}

/// The side menu (☰). REDESIGN-APPS.md lists its contents: my calendars with
/// check marks, groups, accounts, profile, settings. The old gear that opened a
/// separate menu sheet is gone — the entries live here.
struct CalendarDrawer: View {
    let api: CalendarrAPI
    let store: CalendarStore
    let groups: [CalGroup]
    let onSwitchGroup: (CalGroup?) -> Void
    let onOpen: (MenuDestination) -> Void
    let onSync: () -> Void
    let onClose: () -> Void

    @Environment(AppState.self) private var appState
    @AppStorage("appLanguage")     private var appLang = "system"
    @AppStorage("backgroundColor") private var bgHex = ""
    @AppStorage("surfaceColor")    private var surfaceHex = ""
    @AppStorage("textColor")       private var textHex = ""
    @AppStorage("lineColor")       private var lineHex = ""
    @AppStorage("primaryColor")    private var primaryHex = ""
    @AppStorage("textContrast")    private var textContrast = 3

    private var textColor: Color { themeColor(textHex, Theme.dark.text) }
    private var mutedColor: Color { textColor.opacity(secondaryTextOpacity(textContrast)) }
    private var accentColor: Color { themeColor(primaryHex, Theme.dark.accent) }
    private var lineColor: Color { themeColor(lineHex, Theme.dark.line) }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !groups.isEmpty {
                rule
                groupSwitcher
            }
            rule
            // The calendar list keeps its own List: the rows are drag-sortable,
            // which only works inside one.
            CalendarFilterContent(api: api, store: store)
            rule
            menuEntries
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(themeColor(bgHex, Theme.dark.bg))
        .foregroundStyle(textColor)
    }

    private var rule: some View {
        Rectangle().fill(lineColor).frame(height: 0.5)
    }

    // MARK: – Header

    private var header: some View {
        HStack(spacing: 14) {
            Circle()
                .fill(accentColor)
                .frame(width: 44, height: 44)
                .overlay {
                    Text(appState.username.prefix(1).uppercased())
                        .font(Theme.font(Theme.TypeSize.title, .bold))
                        .foregroundStyle(Color(hex: Theme.onColor(primaryHex.isEmpty ? Theme.dark.accent : primaryHex)))
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(appState.username)
                    .font(Theme.font(Theme.TypeSize.bodyLarge, .semibold))
                    .lineLimit(1)
                Text(appState.serverURL
                    .replacingOccurrences(of: "https://", with: "")
                    .replacingOccurrences(of: "http://", with: ""))
                    .font(Theme.font(Theme.TypeSize.caption))
                    .foregroundStyle(mutedColor)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { onClose() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(mutedColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.t("common.close", appLang))
        }
        .padding(.horizontal, Theme.Space.lg)
        .padding(.top, Theme.Space.xl)
        .padding(.bottom, Theme.Space.lg)
    }

    private var groupSwitcher: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Space.sm) {
                chip(label: L10n.t("groups.personal", appLang),
                     systemImage: "person",
                     selected: store.activeGroup == nil) { onSwitchGroup(nil) }
                ForEach(groups) { g in
                    chip(label: g.name,
                         systemImage: GroupIcons.symbol(g.icon),
                         selected: store.activeGroup?.id == g.id) { onSwitchGroup(g) }
                }
            }
            .padding(.horizontal, Theme.Space.lg)
            .padding(.vertical, Theme.Space.md)
        }
        .scrollIndicators(.hidden)
    }

    private func chip(label: String, systemImage: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: systemImage)
                .font(Theme.font(Theme.TypeSize.label, .medium))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(
                    Capsule().fill(selected ? accentColor : themeColor(surfaceHex, Theme.dark.surface))
                )
                .foregroundStyle(selected
                    ? Color(hex: Theme.onColor(primaryHex.isEmpty ? Theme.dark.accent : primaryHex))
                    : textColor)
        }
        .buttonStyle(.plain)
    }

    // MARK: – Entries

    private var menuEntries: some View {
        VStack(spacing: 0) {
            entry(L10n.t("groups.title", appLang), "person.2") { onOpen(.groups) }
            entry(L10n.t("menu.accounts", appLang), "tray.2") { onOpen(.accounts) }
            entry(L10n.t("menu.profile", appLang), "person.circle") { onOpen(.profile) }
            entry(L10n.t("menu.section.settings", appLang), "gearshape") { onOpen(.settings) }
            entry(L10n.t("menu.server", appLang), "server.rack") { onOpen(.server) }
            entry(L10n.t("menu.sync", appLang), "arrow.triangle.2.circlepath", action: onSync)
            entry(L10n.t("menu.logout", appLang), "rectangle.portrait.and.arrow.right",
                  danger: true) {
                onClose()
                // Let the drawer finish closing before the root view swaps.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { appState.logout() }
            }
        }
        .padding(.vertical, Theme.Space.sm)
    }

    private func entry(_ label: String, _ symbol: String,
                       danger: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.md) {
                Image(systemName: symbol)
                    .font(.system(size: 15))
                    .frame(width: 22)
                Text(label)
                    .font(Theme.font(Theme.TypeSize.body, .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(danger ? Color.red : textColor)
            .padding(.horizontal, Theme.Space.lg)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
