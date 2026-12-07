import SwiftUI
import EventKit

/// A single calendar row in the flat, reorderable list.
private struct CalRow: Identifiable {
    let id: String        // "source:id" key
    let name: String
    let colorHex: String
    let readOnly: Bool
}

/// The calendar-visibility rows, extracted so both the modal `CalendarFilterSheet`
/// and the side menu render the same rows/logic. This view is List *content* —
/// sections, not a List — so the side menu can hold it inside its own single
/// scroll instead of nesting a second one. A flat, drag-reorderable list (no
/// per-source grouping); a long press on a row picks it up, which is why there
/// is no sort button. Visibility is client-side (`CalendarStore`), order is
/// device-local (`CalendarStore.calendarOrder`, mirrors the web).
struct CalendarFilterContent: View {
    let api: CalendarrAPI
    let store: CalendarStore
    @AppStorage("appLanguage") private var appLang = "system"

    @State private var caldavAccounts: [CalDAVAccount] = []
    @State private var localCalendars: [LocalCalendar] = []
    @State private var icalSubs: [ICalSubscription] = []
    @State private var googleAccounts: [GoogleAccount] = []
    @State private var haAccounts: [HomeAssistantAccount] = []
    @State private var isLoading = true
    @State private var hidden: Set<String> = []
    @State private var banished: Set<String> = []
    @State private var reminderDisabled: Set<String> = []
    @State private var allKeys: Set<String> = []
    @State private var rows: [CalRow] = []
    @State private var groupDetail: CalGroup? = nil
    @State private var hiddenGroup: Set<String> = []

    var body: some View {
        Group {
            if isLoading {
                ProgressView(L10n.t("filter.loading", appLang)).drawerRow()
            } else if store.activeGroup != nil {
                groupFilterList
            } else if allKeys.isEmpty {
                Text(L10n.t("filter.empty", appLang)).foregroundStyle(.secondary).drawerRow()
            } else {
                Section {
                    ForEach(rows) { cal in row(cal) }
                        .onMove(perform: move)
                    if !banished.isEmpty {
                        Text(L10n.t("filter.banished_footer", appLang))
                            .font(Theme.font(Theme.TypeSize.caption))
                            .foregroundStyle(.secondary)
                            .drawerRow()
                    }
                } header: {
                    DrawerSectionHeader(L10n.t("filter.title", appLang)).drawerRow()
                }
            }
        }
        .task { await load() }
    }

    private func move(from source: IndexSet, to destination: Int) {
        rows.move(fromOffsets: source, toOffset: destination)
        store.setCalendarOrder(rows.map(\.id))
    }

    @ViewBuilder
    private func row(_ cal: CalRow) -> some View {
        let isVisible = !hidden.contains(cal.id)
        let muted = reminderDisabled.contains(cal.id)
        HStack(spacing: Theme.Space.sm) {
            Button {
                if isVisible { hidden.insert(cal.id) } else { hidden.remove(cal.id) }
                store.setCalendarHidden(cal.id, hidden: isVisible)
            } label: {
                HStack(spacing: Theme.Space.md) {
                    // The prototype's check box: the calendar's own colour, with
                    // a tick while it is shown. It replaces the colour dot plus
                    // eye icon — two controls that said the same thing.
                    CalendarCheckBox(colorHex: cal.colorHex, checked: isVisible)
                    Text(cal.name)
                        .font(Theme.font(Theme.TypeSize.bodyLarge, .medium))
                        .foregroundStyle(isVisible ? .primary : .secondary)
                    if cal.readOnly {
                        Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // A visible control, the way Android already does it. The mute used
            // to live only behind a long press, with no hint it existed until
            // after it had been switched on.
            Button {
                toggleReminders(forKey: cal.id)
            } label: {
                Image(systemName: muted ? "bell.slash" : "bell")
                    .foregroundStyle(muted ? .secondary : Color.accentColor)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(L10n.t(muted ? "filter.reminders_on" : "filter.reminders_off", appLang))
        }
        .frame(minHeight: 40)
        .drawerRow(vertical: 1)
        .contextMenu {
            Button(role: .destructive) {
                hidden.remove(cal.id)
                banished.insert(cal.id)
                store.setCalendarBanished(cal.id, banished: true)
                pushBanishToServer(key: cal.id, hidden: true)
                rows.removeAll { $0.id == cal.id }
            } label: {
                Label(L10n.t("filter.banish", appLang), systemImage: "archivebox")
            }
        }
    }

    private func toggleReminders(forKey key: String) {
        let nowDisabled = !reminderDisabled.contains(key)
        if nowDisabled { reminderDisabled.insert(key) } else { reminderDisabled.remove(key) }
        store.setReminderDisabled(key, disabled: nowDisabled)
        if let parsed = CalendarStore.parseCalendarKey(key) {
            Task { try? await api.setCalendarRemindersEnabled(
                source: parsed.source, calendarId: parsed.id, enabled: !nowDisabled) }
        }
    }

    // MARK: – Group overlay (unchanged: hide individual members / group calendar)

    @ViewBuilder
    private var groupFilterList: some View {
        if let g = groupDetail {
            Section(header: Label(g.name, systemImage: GroupIcons.symbol(g.icon))) {
                ForEach((g.members ?? []).filter { $0.sharesCalendar }) { m in
                    groupRow(name: m.displayName ?? "—",
                             colorHex: m.color ?? "#4285f4",
                             key: CalendarStore.groupMemberKey(m.id))
                }
                groupRow(name: L10n.t("group.calendar", appLang),
                         colorHex: g.groupCalendarColor ?? "#4285f4",
                         key: CalendarStore.groupCalendarKey)
            }
        } else {
            Text(L10n.t("filter.empty", appLang)).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func groupRow(name: String, colorHex: String, key: String) -> some View {
        let isVisible = !hiddenGroup.contains(key)
        Button {
            if isVisible { hiddenGroup.insert(key) } else { hiddenGroup.remove(key) }
            store.setGroupKeyHidden(key, hidden: isVisible)
        } label: {
            HStack(spacing: Theme.Space.md) {
                CalendarCheckBox(colorHex: colorHex, checked: isVisible)
                Text(name)
                    .font(Theme.font(Theme.TypeSize.bodyLarge, .medium))
                    .foregroundStyle(isVisible ? .primary : .secondary)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(minHeight: 40)
        .drawerRow(vertical: 1)
    }

    private func load() async {
        isLoading = true
        if let g = store.activeGroup {
            hiddenGroup = store.hiddenGroupKeys
            groupDetail = try? await api.getGroup(id: g.id)
            isLoading = false
            return
        }
        hidden = store.hiddenCalendarKeys
        banished = store.banishedCalendarKeys
        async let c = (try? await api.getCalDAVAccounts()) ?? []
        async let l = (try? await api.getLocalCalendars()) ?? []
        async let i = (try? await api.getICalSubscriptions()) ?? []
        async let g = (try? await api.getGoogleAccounts()) ?? []
        async let h = (try? await api.getHomeAssistantAccounts()) ?? []
        (caldavAccounts, localCalendars, icalSubs, googleAccounts, haAccounts) = await (c, l, i, g, h)

        var b = store.banishedCalendarKeys
        func applyServerHidden(_ source: String, _ id: Int, _ hidden: Bool) {
            let key = CalendarStore.calendarKey(source: source, calendarId: "\(id)")
            if hidden { b.insert(key) } else { b.remove(key) }
        }
        for acc in caldavAccounts { for cal in acc.calendars ?? [] { applyServerHidden("caldav", cal.id, cal.sidebarHidden) } }
        for acc in googleAccounts { for cal in acc.calendars ?? [] { applyServerHidden("google", cal.id, cal.sidebarHidden) } }
        for acc in haAccounts     { for cal in acc.calendars ?? [] { applyServerHidden("homeassistant", cal.id, cal.sidebarHidden) } }
        for sub in icalSubs       { applyServerHidden("ical", sub.id, sub.sidebarHidden) }
        store.setBanishedCalendars(b)
        banished = b

        var rd = Set<String>()
        func applyReminders(_ source: String, _ id: Int, _ enabled: Bool) {
            if !enabled { rd.insert(CalendarStore.calendarKey(source: source, calendarId: "\(id)")) }
        }
        for cal in localCalendars { applyReminders("local", cal.id, cal.remindersEnabled) }
        for acc in caldavAccounts { for cal in acc.calendars ?? [] { applyReminders("caldav", cal.id, cal.remindersEnabled ?? true) } }
        for sub in icalSubs       { applyReminders("ical", sub.id, sub.remindersEnabled ?? true) }
        for acc in googleAccounts { for cal in acc.calendars ?? [] { applyReminders("google", cal.id, cal.remindersEnabled ?? true) } }
        for acc in haAccounts     { for cal in acc.calendars ?? [] { applyReminders("homeassistant", cal.id, cal.remindersEnabled) } }
        // Only server-backed sources are reconciled here. Replacing the whole
        // set would drop every device-calendar mute — and the mute of any
        // calendar the server happened not to return on this call.
        let serverSources: Set<String> = ["local", "caldav", "ical", "google", "homeassistant"]
        let keptLocally = store.reminderDisabledKeys.filter { key in
            !serverSources.contains(key.split(separator: ":").first.map(String.init) ?? "")
        }
        let merged = rd.union(keptLocally)
        store.setReminderDisabledKeys(merged)
        reminderDisabled = merged

        // Build the flat row list (banished excluded), then sort by stored order.
        var combined: [CalRow] = []
        func add(_ source: String, _ id: Int, _ name: String, _ colorHex: String, readOnly: Bool = false) {
            let key = CalendarStore.calendarKey(source: source, calendarId: "\(id)")
            if b.contains(key) { return }
            combined.append(CalRow(id: key, name: name, colorHex: colorHex, readOnly: readOnly))
        }
        for cal in localCalendars {
            add("local", cal.id, cal.owned ? cal.name : (cal.sharedBy ?? cal.name), cal.color,
                readOnly: !cal.owned && cal.permission != "read_write")
        }
        for acc in caldavAccounts { for cal in acc.calendars ?? [] { add("caldav", cal.id, cal.name, cal.color ?? acc.color) } }
        for sub in icalSubs { add("ical", sub.id, sub.name, sub.color) }
        for acc in googleAccounts { for cal in acc.calendars ?? [] { add("google", cal.id, cal.name, cal.color ?? "#4285f4") } }
        for acc in haAccounts { for cal in acc.calendars ?? [] { add("homeassistant", cal.id, cal.name, cal.color ?? "#46bdc6") } }
        // Device calendars key on an EventKit identifier, not a server row id.
        for cal in DeviceCalendarService.shared.calendars() {
            let key = CalendarStore.calendarKey(source: DeviceCalendarService.source,
                                                calendarId: cal.calendarIdentifier)
            if b.contains(key) { continue }
            combined.append(CalRow(id: key, name: cal.title, colorHex: "#8E8E93",
                                   readOnly: !cal.allowsContentModifications))
        }

        allKeys = Set(combined.map(\.id))
        let orderedKeys = store.ordered(combined.map(\.id))
        let byKey = Dictionary(uniqueKeysWithValues: combined.map { ($0.id, $0) })
        rows = orderedKeys.compactMap { byKey[$0] }
        isLoading = false
    }

    private func pushBanishToServer(key: String, hidden: Bool) {
        guard let parsed = CalendarStore.parseCalendarKey(key),
              CalendarStore.serverManagedSources.contains(parsed.source) else { return }
        Task { try? await api.setCalendarSidebarHidden(source: parsed.source, calendarId: parsed.id, hidden: hidden) }
    }
}
