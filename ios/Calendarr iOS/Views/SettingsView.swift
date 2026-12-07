import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    let api: CalendarrAPI
    @AppStorage("hideMenuButton")    private var hideMenuButton = false
    @AppStorage("showMiniMonth")     private var showMiniMonth = true
    @AppStorage("cacheMonths")       private var cacheMonths = 3
    @AppStorage("appLanguage")       private var appLang = "system"
    @AppStorage("monthDividerColor") private var dividerHex = "#7090C0"
    @AppStorage("monthLabelColor")   private var labelHex = "#7090C0"
    @AppStorage("todayColor")        private var todayHex = "#4285F4"
    @AppStorage("textColor")         private var textHex = "#FFFFFF"
    @AppStorage("backgroundColor")   private var bgHex = "#000000"
    @AppStorage("themeMode")         private var themeModeRaw = Theme.Mode.system.rawValue
    @AppStorage("lineColor")         private var lineHex = "#3A3A52"
    // Device-local top-bar/surface colour. Empty = translucent .bar material.
    @AppStorage("surfaceColor")      private var surfaceHex = ""
    @AppStorage("primaryColor")      private var primaryHex = "#4285F4"
    @AppStorage("accentColor")       private var accentHex = "#EA4335"
    // iOS-only opacity controls (drive secondary text / grid-line opacity in the
    // calendar views); kept device-local, not part of the cross-device sync.
    @AppStorage("textContrast")      private var textContrast = 3
    @AppStorage("lineContrast")      private var lineContrast = 3
    @AppStorage("hourHeight")        private var hourHeight = 60
    @AppStorage("defaultView")       private var defaultView = "month"
    @AppStorage("weekStartDay")      private var weekStartDay = "monday"
    @AppStorage("dimPastEvents")     private var dimPastEvents = false
    @AppStorage("monthViewPaged")    private var monthViewPaged = false
    @AppStorage("defaultReminderMinutes") private var defaultReminderMinutes = -1
    @AppStorage("allDayReminderDays") private var allDayReminderDays = -1
    @AppStorage("allDayReminderTime") private var allDayReminderTime = "09:00"
    @State private var allDayTime = Date()
    @AppStorage("defaultEventDurationMinutes") private var defaultEventDurationMinutes = 60

    // Profile chapter (server-backed; loaded on appear). Account settings are not
    // part of the per-device sync — they are always account-wide.
    @State private var displayName = ""
    @State private var loginName = ""
    @State private var email = ""
    @State private var privateVisibility = "busy"
    @State private var groupVisibleId = 0      // 0 = none
    @State private var ownLocalCals: [LocalCalendar] = []
    @State private var directoryHidden = false
    @State private var profileMsg = ""

    // Per-setting sync flags (account-wide; refreshed from the server on pull).
    @State private var syncFlags: [String: Bool] = SettingsSync.flags()
    @State private var manageDestination: MenuDestination? = nil

    // Canonical default colours (single source for the reset buttons).
    private static let defaultHex: [String: String] = [
        "primaryColor": "#4285F4", "accentColor": "#EA4335", "todayColor": "#4285F4",
        "textColor": "#FFFFFF", "backgroundColor": "#000000", "lineColor": "#3A3A52",
        "monthDividerColor": "#7090C0", "monthLabelColor": "#7090C0",
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.lg) {
                    manageSection
                    globalSyncSection
                    profilSection
                    privatsphaereSection
                    geteilterKalenderSection
                    termineSection
                    ansichtSection
                    farbenSection
                    cacheSection
                    geraetSection
                }
                .padding(Theme.Space.lg)
            }
            .scrollIndicators(.hidden)
        }
        .background(themeColor(bgHex, Theme.dark.bg).ignoresSafeArea())
        .foregroundStyle(themeColor(textHex, Theme.dark.text))
        .tint(themeColor(primaryHex, Theme.dark.accent))
        .sheet(item: $manageDestination) { dest in
            switch dest {
            case .groups:   GroupsView(api: api)
            case .accounts: AccountsView(api: api)
            case .profile:  ProfileView(api: api)
            case .server:   ServerView()
            case .settings: EmptyView()   // this screen
            }
        }
        // Reflect the latest server values (and flag map) when opening the screen.
        .task { await SettingsSync.pull(api: api); syncFlags = SettingsSync.flags() }
        .task { await loadProfile() }
        // Value edits update widgets live; a synced value is also pushed (debounced).
        // `push` decides what actually gets sent based on each key's flag.
        .onChange(of: primaryHex) { _, _ in WidgetStore.republishAppearanceOnly(); SettingsSync.push(api: api) }
        .onChange(of: accentHex)  { _, _ in WidgetStore.republishAppearanceOnly(); SettingsSync.push(api: api) }
        .onChange(of: todayHex)   { _, _ in WidgetStore.republishAppearanceOnly(); SettingsSync.push(api: api) }
        .onChange(of: textHex)    { _, _ in WidgetStore.republishAppearanceOnly(); SettingsSync.push(api: api) }
        .onChange(of: bgHex)      { _, _ in WidgetStore.republishAppearanceOnly(); SettingsSync.push(api: api) }
        .onChange(of: lineHex)    { _, _ in WidgetStore.republishAppearanceOnly(); SettingsSync.push(api: api) }
        .onChange(of: dividerHex) { _, _ in WidgetStore.republishAppearanceOnly(); SettingsSync.push(api: api) }
        .onChange(of: labelHex)   { _, _ in WidgetStore.republishAppearanceOnly(); SettingsSync.push(api: api) }
        .onChange(of: hourHeight)    { _, _ in SettingsSync.push(api: api) }
        .onChange(of: defaultView)   { _, _ in SettingsSync.push(api: api) }
        .onChange(of: weekStartDay)  { _, _ in SettingsSync.push(api: api) }
        .onChange(of: dimPastEvents) { _, _ in SettingsSync.push(api: api) }
        .onChange(of: monthViewPaged){ _, _ in SettingsSync.push(api: api) }
        .onChange(of: cacheMonths)   { _, _ in SettingsSync.push(api: api) }
        .onChange(of: defaultEventDurationMinutes) { _, _ in SettingsSync.push(api: api) }
        .onChange(of: appLang)    { _, _ in WidgetStore.republishAppearanceOnly() }
    }

    /// Groups, accounts, profile and server. The side menu used to list these
    /// next to Settings, so every one of them was a top-level entry of its own;
    /// they belong in here, and the menu is down to three buttons.
    private var manageSection: some View {
        ThemeSection(title: L10n.t("settings.nav.account", appLang)) {
            manageRow(L10n.t("menu.profile", appLang), "person.circle", .profile)
            manageRow(L10n.t("menu.accounts", appLang), "tray.2", .accounts)
            manageRow(L10n.t("groups.title", appLang), "person.2", .groups)
            manageRow(L10n.t("menu.server", appLang), "server.rack", .server)
        }
    }

    /// Label left, the choice as a menu on the right. `Picker(label, …)` on its
    /// own fills the card's width, which made a two-option setting look like
    /// the loudest thing on the screen.
    private func choiceRow<V: Hashable, C: View>(_ label: String,
                                                 selection: Binding<V>,
                                                 @ViewBuilder content: () -> C) -> some View {
        HStack(spacing: Theme.Space.md) {
            Text(label)
            Spacer(minLength: Theme.Space.sm)
            Picker("", selection: selection) { content() }
                .pickerStyle(.menu)
                .labelsHidden()
        }
        .frame(minHeight: 36)
    }

    private func manageRow(_ label: String, _ symbol: String, _ dest: MenuDestination) -> some View {
        Button { manageDestination = dest } label: {
            HStack(spacing: Theme.Space.md) {
                Image(systemName: symbol)
                    .font(.system(size: 15))
                    .frame(width: 22)
                    .foregroundStyle(themeColor(primaryHex, Theme.dark.accent))
                Text(label)
                    .font(Theme.font(Theme.TypeSize.bodyLarge, .medium))
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // Own chrome instead of a navigation bar; this screen is presented as a
    // sheet from the side menu, so it carries its own way out.
    private var header: some View {
        HStack {
            Text(L10n.t("settings.title", appLang))
                .font(Theme.font(Theme.TypeSize.headline, .bold))
            Spacer(minLength: 0)
            Button(L10n.t("common.close", appLang)) { dismiss() }
                .font(Theme.font(Theme.TypeSize.bodyLarge))
                .foregroundStyle(themeColor(primaryHex, Theme.dark.accent))
        }
        .padding(.horizontal, Theme.Space.lg)
        .padding(.vertical, Theme.Space.md)
        .overlay(alignment: .bottom) {
            Rectangle().fill(themeColor(lineHex, Theme.dark.line)).frame(height: 0.5)
        }
    }

    // MARK: – Reusable row builders

    /// Leading per-row sync toggle: linked (accent) = synced across devices.
    @ViewBuilder
    private func syncIcon(_ key: String) -> some View {
        let on = syncFlags[key] == true
        Button {
            SettingsSync.setSynced(key, !on, api: api)
            syncFlags = SettingsSync.flags()
        } label: {
            Image(systemName: on ? "link.circle.fill" : "link.circle")
                .imageScale(.large)
                .foregroundStyle(on ? themeColor(primaryHex, Theme.dark.accent) : Color.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.t("settings.sync_this", appLang))
    }

    private func colorBinding(_ hex: Binding<String>) -> Binding<Color> {
        Binding(get: { Color(hex: hex.wrappedValue) }, set: { hex.wrappedValue = $0.toHex() })
    }

    // Surface colour: empty string means "auto" (translucent .bar); the picker
    // shows a neutral dark until the user chooses a concrete colour.
    private var surfaceBinding: Binding<Color> {
        Binding(
            get: { Color(hex: surfaceHex.isEmpty ? "#1C1C1E" : surfaceHex) },
            set: { surfaceHex = $0.toHex() }
        )
    }

    @ViewBuilder
    private func colorRow(_ syncKey: String, _ defaultsKey: String, _ label: String, _ hex: Binding<String>) -> some View {
        HStack(spacing: 12) {
            syncIcon(syncKey)
            Text(label)
            Spacer()
            ColorPicker("", selection: colorBinding(hex), supportsOpacity: false)
                .labelsHidden()
            Text(hex.wrappedValue.uppercased())
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
            Button {
                hex.wrappedValue = Self.defaultHex[defaultsKey] ?? "#000000"
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel(L10n.t("settings.reset", appLang))
        }
    }

    // MARK: – Global sync

    var globalSyncSection: some View {
        ThemeSection {
            Toggle(isOn: allSyncedBinding) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("settings.sync_all", appLang))
                        Text(L10n.t("settings.sync_all.desc", appLang))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.teal)
                }
            }
            .tint(themeColor(primaryHex, Theme.dark.accent))
        }
    }

    private var allSyncedBinding: Binding<Bool> {
        Binding(
            get: { SettingsSync.syncableKeys.allSatisfy { syncFlags[$0] == true } },
            set: { on in SettingsSync.setAllSynced(on, api: api); syncFlags = SettingsSync.flags() }
        )
    }

    // MARK: – Profil (account identity — not synced)

    var profilSection: some View {
        ThemeSection(title: L10n.t("settings.nav.profile", appLang)) {
            HStack {
                Text(L10n.t("profile.display_name", appLang))
                Spacer()
                TextField(L10n.t("profile.display_name", appLang), text: $displayName)
                    .multilineTextAlignment(.trailing)
            }
            HStack {
                Text(L10n.t("profile.login_name", appLang))
                Spacer()
                Text(loginName).foregroundStyle(.secondary)
            }
            HStack {
                Text(L10n.t("settings.email", appLang))
                Spacer()
                TextField(L10n.t("settings.email", appLang), text: $email)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.emailAddress)
                    .autocapitalization(.none)
            }
            Toggle(isOn: $directoryHidden) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("settings.directory_hidden", appLang))
                    Text(L10n.t("settings.directory_hidden.desc", appLang))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Button(L10n.t("event.save", appLang)) { Task { await saveProfile() } }
            if !profileMsg.isEmpty {
                Text(profileMsg).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: – Privatsphäre (account — not synced)

    var privatsphaereSection: some View {
        ThemeSection(title: L10n.t("settings.privacy", appLang), note: L10n.t("settings.private_visibility.desc", appLang)) {
            choiceRow(L10n.t("settings.private_visibility", appLang), selection: $privateVisibility) {
                Text(L10n.t("settings.private.busy", appLang)).tag("busy")
                Text(L10n.t("settings.private.hidden", appLang)).tag("hidden")
            }
            .onChange(of: privateVisibility) { _, v in
                Task { try? await api.updatePrivateVisibility(v) }
            }
        }
    }

    // MARK: – Geteilter Kalender (account — not synced)


    var geteilterKalenderSection: some View {
        ThemeSection(title: L10n.t("settings.calendars", appLang), note: L10n.t("settings.group_visible.desc", appLang)) {
            choiceRow(L10n.t("settings.group_visible", appLang), selection: $groupVisibleId) {
                Text(L10n.t("group.visible.none", appLang)).tag(0)
                ForEach(ownLocalCals) { cal in
                    Text(cal.name).tag(cal.id)
                }
            }
            .onChange(of: groupVisibleId) { _, id in
                Task { try? await api.updateGroupVisibleCalendar(id == 0 ? nil : id) }
            }
        }
    }

    // MARK: – Termine (synced)


    var termineSection: some View {
        ThemeSection(title: L10n.t("settings.calview", appLang)) {
            HStack(spacing: 12) {
                syncIcon("default_event_duration_minutes")
                Text(L10n.t("settings.default_duration", appLang))
                Spacer()
                Picker("", selection: $defaultEventDurationMinutes) {
                    ForEach([15, 30, 45, 60, 90, 120, 240], id: \.self) { m in
                        Text(ReminderOptions.durationLabel(m, appLang)).tag(m)
                    }
                }
                .pickerStyle(.menu).labelsHidden()
            }
            HStack(spacing: 12) {
                syncIcon("default_reminder_minutes")
                Text(ReminderOptions.defaultTitle(appLang))
                Spacer()
                Picker("", selection: $defaultReminderMinutes) {
                    Text(ReminderOptions.off(appLang)).tag(-1)
                    ForEach(ReminderOptions.all, id: \.self) { m in
                        Text(ReminderOptions.label(m, appLang)).tag(m)
                    }
                }
                .pickerStyle(.menu).labelsHidden()
                .onChange(of: defaultReminderMinutes) { _, _ in
                    SettingsSync.push(api: api)
                    NotificationCenter.default.post(name: .rescheduleReminders, object: nil)
                }
            }
            // All-day events need their own category: their start is midnight,
            // so "30 minutes before" lands at 23:30 the night before.
            HStack(spacing: 12) {
                syncIcon("allday_reminder_days")
                Text(L10n.t("reminder.allday.title", appLang))
                Spacer()
                Picker("", selection: $allDayReminderDays) {
                    Text(ReminderOptions.off(appLang)).tag(-1)
                    ForEach(ReminderOptions.allDayDays, id: \.self) { d in
                        Text(ReminderOptions.allDayLabel(d, appLang)).tag(d)
                    }
                }
                .pickerStyle(.menu).labelsHidden()
                .onChange(of: allDayReminderDays) { _, _ in
                    SettingsSync.push(api: api)
                    NotificationCenter.default.post(name: .rescheduleReminders, object: nil)
                }
            }
            if allDayReminderDays >= 0 {
                HStack(spacing: 12) {
                    syncIcon("allday_reminder_time")
                    Text(L10n.t("reminder.allday.at", appLang))
                    Spacer()
                    DatePicker("", selection: $allDayTime, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .onAppear { allDayTime = Self.date(fromHHMM: allDayReminderTime) }
                        .onChange(of: allDayTime) { _, newValue in
                            allDayReminderTime = Self.hhmm(from: newValue)
                            SettingsSync.push(api: api)
                            NotificationCenter.default.post(name: .rescheduleReminders, object: nil)
                        }
                }
            }
        }
    }

    /// The picker works in Date; the setting is stored as "HH:MM".
    private static func hhmm(from date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 9, c.minute ?? 0)
    }

    private static func date(fromHHMM s: String) -> Date {
        let parts = s.split(separator: ":")
        let h = parts.count == 2 ? (Int(parts[0]) ?? 9) : 9
        let m = parts.count == 2 ? (Int(parts[1]) ?? 0) : 0
        return Calendar.current.date(bySettingHour: min(max(h, 0), 23),
                                     minute: min(max(m, 0), 59), second: 0,
                                     of: Date()) ?? Date()
    }

    // MARK: – Ansicht (synced)

    var ansichtSection: some View {
        ThemeSection(title: L10n.t("settings.appearance", appLang)) {
            HStack(spacing: 12) {
                syncIcon("default_view")
                Text(L10n.t("settings.defaultview", appLang))
                Spacer()
                Picker("", selection: $defaultView) {
                    Text(L10n.t("view.month",   appLang)).tag("month")
                    Text(L10n.t("view.week",    appLang)).tag("week")
                    Text(L10n.t("view.day",     appLang)).tag("day")
                    Text(L10n.t("view.quarter", appLang)).tag("quarter")
                    Text(L10n.t("view.agenda",  appLang)).tag("agenda")
                }
                .pickerStyle(.menu).labelsHidden()
            }
            HStack(spacing: 12) {
                syncIcon("week_start_day")
                Text(L10n.t("settings.firstweekday", appLang))
                Spacer()
                Picker("", selection: $weekStartDay) {
                    Text(L10n.t("settings.monday", appLang)).tag("monday")
                    Text(L10n.t("settings.sunday", appLang)).tag("sunday")
                }
                .pickerStyle(.menu).labelsHidden()
            }
            HStack(spacing: 12) {
                syncIcon("dim_past_events")
                Toggle(L10n.t("settings.dimpast", appLang), isOn: $dimPastEvents).tint(themeColor(primaryHex, Theme.dark.accent))
            }
            HStack(spacing: 12) {
                syncIcon("month_view_paged")
                Text(L10n.t("settings.month_mode", appLang))
                Spacer()
                Picker("", selection: $monthViewPaged) {
                    Text(L10n.t("settings.month_mode.scroll", appLang)).tag(false)
                    Text(L10n.t("settings.month_mode.paged", appLang)).tag(true)
                }
                .pickerStyle(.menu).labelsHidden()
            }
            HStack(spacing: 12) {
                syncIcon("hour_height")
                Text(L10n.t("settings.hourheight", appLang))
                Spacer()
                Picker("", selection: $hourHeight) {
                    Text(L10n.t("settings.hourheight.compact", appLang)).tag(28)
                    Text(L10n.t("settings.hourheight.normal",  appLang)).tag(44)
                    Text(L10n.t("settings.hourheight.comfort", appLang)).tag(60)
                    Text(L10n.t("settings.hourheight.large",   appLang)).tag(80)
                }
                .pickerStyle(.menu).labelsHidden()
            }
        }
    }

    // MARK: – Farben (synced)

    var farbenSection: some View {
        ThemeSection(title: L10n.t("settings.colors", appLang)) {
            HStack(spacing: 12) {
                syncIcon("theme_mode")
                Text(L10n.t("settings.theme_mode", appLang))
                Spacer()
                Picker("", selection: $themeModeRaw) {
                    Text(L10n.t("theme_mode.system", appLang)).tag(Theme.Mode.system.rawValue)
                    Text(L10n.t("theme_mode.light",  appLang)).tag(Theme.Mode.light.rawValue)
                    Text(L10n.t("theme_mode.dark",   appLang)).tag(Theme.Mode.dark.rawValue)
                    Text(L10n.t("theme_mode.manual", appLang)).tag(Theme.Mode.manual.rawValue)
                }
                .pickerStyle(.menu).labelsHidden()
            }
            if !themeMode.colorsEditable {
                Text(L10n.t("settings.colors.managed", appLang))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            colorRow("primary_color",       "primaryColor",      L10n.t("settings.color.primary",    appLang), $primaryHex)
            colorRow("accent_color",        "accentColor",       L10n.t("settings.color.accent",     appLang), $accentHex)
            colorRow("today_color",         "todayColor",        L10n.t("settings.color.today",      appLang), $todayHex)
            colorRow("text_color",          "textColor",         L10n.t("settings.color.text",       appLang), $textHex)
            colorRow("bg_color",            "backgroundColor",   L10n.t("settings.color.background", appLang), $bgHex)
            colorRow("line_color",          "lineColor",         L10n.t("settings.color.line",       appLang), $lineHex)
            colorRow("month_divider_color", "monthDividerColor", L10n.t("settings.color.divider",    appLang), $dividerHex)
            colorRow("month_label_color",   "monthLabelColor",   L10n.t("settings.color.label",      appLang), $labelHex)
        }
        .disabled(!themeMode.colorsEditable)
    }

    private var themeMode: Theme.Mode { Theme.Mode(rawValue: themeModeRaw) ?? .system }

    // MARK: – Cache (synced)

    var cacheSection: some View {
        ThemeSection(title: L10n.t("settings.cache.header", appLang), note: L10n.t("settings.cache.footer", appLang)) {
            HStack(spacing: 12) {
                syncIcon("cache_months")
                Text(L10n.t("settings.cache.range", appLang))
                Spacer()
                Picker("", selection: $cacheMonths) {
                    Text(L10n.t("settings.cache.1m", appLang)).tag(1)
                    Text(L10n.t("settings.cache.3m", appLang)).tag(3)
                    Text(L10n.t("settings.cache.6m", appLang)).tag(6)
                    Text(L10n.t("settings.cache.1y", appLang)).tag(12)
                }
                .pickerStyle(.menu).labelsHidden()
            }
        }
    }

    // MARK: – Gerät (device-local: language, contrast, liquid glass)


    var geraetSection: some View {
        ThemeSection(title: L10n.t("settings.device", appLang), note: L10n.t("settings.device.footer", appLang)) {
            choiceRow(L10n.t("settings.language", appLang), selection: $appLang) {
                Text(L10n.t("lang.system",  appLang)).tag("system")
                Text(L10n.t("lang.german",  appLang)).tag("de")
                Text(L10n.t("lang.english", appLang)).tag("en")
            }
            choiceRow(L10n.t("settings.textcontrast", appLang), selection: $textContrast) {
                Text(L10n.t("settings.contrast.dark",   appLang)).tag(1)
                Text(L10n.t("settings.contrast.medium", appLang)).tag(2)
                Text(L10n.t("settings.contrast.bright", appLang)).tag(3)
                Text(L10n.t("settings.contrast.max",    appLang)).tag(4)
            }
            choiceRow(L10n.t("settings.linecontrast", appLang), selection: $lineContrast) {
                Text(L10n.t("settings.linecontrast.barely", appLang)).tag(1)
                Text(L10n.t("settings.linecontrast.subtle", appLang)).tag(2)
                Text(L10n.t("settings.linecontrast.normal", appLang)).tag(3)
                Text(L10n.t("settings.linecontrast.strong", appLang)).tag(4)
            }
            HStack(spacing: 12) {
                Text(L10n.t("settings.color.surface", appLang))
                Spacer()
                Text(surfaceHex.isEmpty ? L10n.t("settings.surface.auto", appLang) : surfaceHex.uppercased())
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                ColorPicker("", selection: surfaceBinding, supportsOpacity: false)
                    .labelsHidden()
                Button { surfaceHex = "" } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(L10n.t("settings.surface.auto", appLang))
            }
            Toggle(L10n.t("settings.hide_menu_button", appLang), isOn: $hideMenuButton)
            // Only the sidebar has one, so this does nothing on a phone.
            Toggle(L10n.t("settings.mini_month", appLang), isOn: $showMiniMonth)
                .tint(themeColor(primaryHex, Theme.dark.accent))
        }
    }

    // MARK: – Profile load / save

    private func loadProfile() async {
        if let p = try? await api.getProfile() {
            displayName = p.displayName ?? p.username
            loginName = p.username
            email = p.email ?? ""
            directoryHidden = p.directoryHidden
        }
        if let s = try? await api.getSettings() {
            privateVisibility = s.privateEventVisibility
            groupVisibleId = s.groupVisibleCalendarId ?? 0
        }
        if let cals = try? await api.getLocalCalendars() {
            // A birthday calendar may be shared directly, but never stand in as
            // the group-visible personal calendar.
            ownLocalCals = cals.filter { $0.owned && !$0.group && !$0.isBirthday }
        }
    }

    private func saveProfile() async {
        do {
            _ = try await api.updateProfile(displayName: displayName.isEmpty ? nil : displayName,
                                            username: nil,
                                            email: email.isEmpty ? "" : email,
                                            directoryHidden: directoryHidden)
            UserDefaults.standard.set(displayName, forKey: "displayName")
            profileMsg = L10n.t("settings.saved", appLang)
        } catch {
            profileMsg = error.localizedDescription
        }
    }
}


