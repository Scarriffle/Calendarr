import SwiftUI
import UniformTypeIdentifiers
import EventKit

struct EventEditorSheet: View {
    let api: CalendarrAPI
    let store: CalendarStore
    let initialDate: Date
    let editingEvent: CalEvent?
    var copyFrom: CalEvent? = nil
    let onSaved: () async -> Void

    @Environment(\.dismiss) var dismiss
    @AppStorage("appLanguage")     private var appLang = "system"
    @AppStorage("backgroundColor") private var bgHex = ""
    @AppStorage("textColor")       private var textHex = ""
    @AppStorage("lineColor")       private var lineHex = ""
    @AppStorage("primaryColor")    private var primaryHex = ""
    @AppStorage("textContrast")    private var textContrast = 3
    @AppStorage("defaultReminderMinutes") private var defaultReminderMinutes = -1
    @AppStorage("defaultEventDurationMinutes") private var defaultEventDurationMinutes = 60
    @State private var title = ""
    @State private var isAllDay = false
    @State private var startDate = Date()
    @State private var endDate = Date().addingTimeInterval(3600)
    @State private var location = ""
    // Address suggestions for the location field. The field itself stays free
    // text; the list only helps filling it in. `settledLocation` is whatever was
    // loaded or last picked — typing it back must not start a new lookup.
    @State private var locationSuggestions: [GeoSuggestion] = []
    @State private var locationLookupFailed = false
    @State private var locationTask: Task<Void, Never>? = nil
    @State private var settledLocation = ""
    @State private var notes = ""
    @State private var selectedCalendarId: String = ""
    @State private var color = ""
    @State private var isPrivate = false
    /// Reminder rows carry their own identity.
    ///
    /// The list was keyed on the array index, which SwiftUI reuses: deleting a
    /// row made the one below inherit its identity, so the delete animated as
    /// "this row changed value" and the binding briefly addressed a stale
    /// index. A minute count is not unique either — two rows may both say 30.
    private struct ReminderDraft: Identifiable, Equatable {
        let id = UUID()
        var minutes: Int
    }

    @State private var reminders: [ReminderDraft] = []
    @State private var isSaving = false
    // Files picked before the event exists are staged and uploaded after it is
    // created; existing ones are removed only on save, so Cancel really cancels.
    @State private var stagedFiles: [URL] = []
    @State private var existingAttachments: [EventAttachment] = []
    @State private var removedAttachmentIds: Set<Int> = []
    @State private var showFileImporter = false
    @State private var error = ""

    private var textColor: Color { themeColor(textHex, Theme.dark.text) }
    private var mutedColor: Color { textColor.opacity(secondaryTextOpacity(textContrast)) }
    private var accentColor: Color { themeColor(primaryHex, Theme.dark.accent) }

    private var isEditing: Bool { editingEvent != nil }
    private var isCopying: Bool { copyFrom != nil && editingEvent == nil }

    /// Sources that failed to answer, named instead of silently leaving their
    /// calendars out of the picker.
    @ViewBuilder
    private var sourceErrorRows: some View {
        let failures = store.writableCalendarErrors.sorted { $0.key < $1.key }
        ForEach(failures, id: \.key) { failure in
            Label("\(failure.key): \(failure.value)", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
                .font(.caption)
        }
    }

    private var selectedCal: WritableCalendar? {
        store.writableCalendars.first { $0.id == selectedCalendarId }
    }

    /// True when the selected calendar has its reminders muted: we keep any
    /// existing reminders on the event (never delete them) but grey out the
    /// controls and explain that they won't fire.
    private var remindersDisabled: Bool {
        guard let cal = selectedCal else { return false }
        let key = CalendarStore.calendarKey(source: cal.source, calendarId: cal.calendarIdString)
        return store.reminderDisabledKeys.contains(key)
    }

    // Cards from top to bottom, as REDESIGN-APPS.md lays the editor out. Own
    // header instead of a navigation bar; the date and time pickers stay
    // system-drawn, which DESIGN.md explicitly allows.
    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.lg) {
                    titleCard
                    whenCard
                    calendarCard
                    if selectedCal?.source == "local" {
                        privateCard
                        reminderCard
                    }
                    placeCard
                    if selectedCal?.source == "local" { attachmentCard }
                    colorCard
                    if !error.isEmpty {
                        Text(error)
                            .font(Theme.font(Theme.TypeSize.body))
                            .foregroundStyle(.red)
                    }
                }
                .padding(Theme.Space.lg)
            }
            .scrollIndicators(.hidden)
        }
        .background(themeColor(bgHex, Theme.dark.bg).ignoresSafeArea())
        .tint(accentColor)
        .onAppear { setup() }
        .task { await loadExistingAttachments() }
        .fileImporter(isPresented: $showFileImporter,
                      allowedContentTypes: Self.allowedAttachmentTypes,
                      allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            for url in urls where attachmentSlotsUsed < 10 {
                stagedFiles.append(url)
            }
        }
        .onChange(of: startDate) { oldStart, newStart in
            guard newStart >= endDate else { return }
            let duration = endDate.timeIntervalSince(oldStart)
            let minDuration: TimeInterval = isAllDay ? 86400 : 3600
            endDate = newStart.addingTimeInterval(max(duration, minDuration))
        }
    }

    // MARK: – Chrome

    private var screenTitle: String {
        isEditing ? L10n.t("event.edit_title", appLang) :
        isCopying ? L10n.t("event.copy_title", appLang) :
                    L10n.t("event.new_title",  appLang)
    }

    private var header: some View {
        HStack(spacing: Theme.Space.md) {
            Button(L10n.t("common.cancel", appLang)) { dismiss() }
                .font(Theme.font(Theme.TypeSize.bodyLarge))
                .foregroundStyle(accentColor)
            Spacer(minLength: 0)
            Text(screenTitle)
                .font(Theme.font(Theme.TypeSize.bodyLarge, .semibold))
                .foregroundStyle(textColor)
                .lineLimit(1)
            Spacer(minLength: 0)
            Button(isEditing ? L10n.t("event.save", appLang) : L10n.t("event.add", appLang)) {
                Task { await save() }
            }
            .font(Theme.font(Theme.TypeSize.bodyLarge, .bold))
            .foregroundStyle(canSave ? accentColor : mutedColor)
            .disabled(!canSave)
        }
        .padding(.horizontal, Theme.Space.lg)
        .padding(.vertical, Theme.Space.md)
        .overlay(alignment: .bottom) {
            Rectangle().fill(themeColor(lineHex, Theme.dark.line)).frame(height: 0.5)
        }
    }

    private var canSave: Bool { !title.isEmpty && !selectedCalendarId.isEmpty && !isSaving }

    // MARK: – Cards

    private var titleCard: some View {
        ThemeCard {
            TextField(L10n.t("event.title_placeholder", appLang), text: $title)
                .font(Theme.font(Theme.TypeSize.title, .semibold))
                .foregroundStyle(textColor)
        }
    }

    private var whenCard: some View {
        ThemeCard {
            Toggle(L10n.t("event.allday", appLang), isOn: $isAllDay.animation())
                .font(Theme.font(Theme.TypeSize.bodyLarge))
                .foregroundStyle(textColor)
                .tint(accentColor)
            Divider().overlay(themeColor(lineHex, Theme.dark.line))
            // Both ends carry their own date, so an event can run over midnight
            // or across days.
            DatePicker(L10n.t("event.start", appLang), selection: $startDate,
                       displayedComponents: isAllDay ? .date : [.date, .hourAndMinute])
                .font(Theme.font(Theme.TypeSize.bodyLarge))
                .foregroundStyle(textColor)
            DatePicker(L10n.t("event.end", appLang), selection: $endDate,
                       displayedComponents: isAllDay ? .date : [.date, .hourAndMinute])
                .font(Theme.font(Theme.TypeSize.bodyLarge))
                .foregroundStyle(textColor)
        }
    }

    private var calendarCard: some View {
        ThemeCard(spacing: Theme.Space.sm) {
            ThemeFieldLabel(text: L10n.t("event.calendar_section", appLang))
            if store.writableCalendars.isEmpty {
                Text(L10n.t("event.no_writable", appLang))
                    .font(Theme.font(Theme.TypeSize.body))
                    .foregroundStyle(mutedColor)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: Theme.Space.sm) {
                        ForEach(store.writableCalendars) { cal in
                            CalendarBadge(name: cal.name,
                                          color: Color(hex: cal.color),
                                          selected: cal.id == selectedCalendarId) {
                                selectedCalendarId = cal.id
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .foregroundStyle(textColor)
            }
            sourceErrorRows
        }
    }

    private var privateCard: some View {
        ThemeCard {
            Toggle(L10n.t("event.private", appLang), isOn: $isPrivate)
                .font(Theme.font(Theme.TypeSize.bodyLarge))
                .foregroundStyle(textColor)
                .tint(accentColor)
        }
    }

    private var reminderCard: some View {
        ThemeCard(spacing: Theme.Space.sm) {
            ThemeFieldLabel(text: ReminderOptions.sectionTitle(appLang))
            // No swipe-to-delete outside a List, so every row carries its own
            // remove button.
            ForEach($reminders) { $row in
                HStack(spacing: Theme.Space.sm) {
                    ReminderEditRow(minutes: $row.minutes, appLang: appLang)
                    Spacer(minLength: 0)
                    Button {
                        reminders.removeAll { $0.id == row.id }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.t("common.delete", appLang))
                }
            }
            Button {
                let used = Set(reminders.map(\.minutes))
                let next = ReminderOptions.presets.first { !used.contains($0) }
                    ?? ReminderOptions.customDefault
                reminders.append(ReminderDraft(minutes: next))
            } label: {
                Label(ReminderOptions.addLabel(appLang), systemImage: "bell.badge.plus")
                    .font(Theme.font(Theme.TypeSize.body, .medium))
                    .foregroundStyle(accentColor)
            }
            .buttonStyle(.plain)
            if remindersDisabled {
                Text(ReminderOptions.disabledNote(appLang))
                    .font(Theme.font(Theme.TypeSize.caption))
                    .foregroundStyle(.orange)
            }
        }
        .foregroundStyle(textColor)
        .disabled(remindersDisabled)
    }

    private var placeCard: some View {
        ThemeCard(spacing: Theme.Space.sm) {
            ThemeFieldLabel(text: L10n.t("event.location", appLang))
            TextField(L10n.t("event.location", appLang), text: $location)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .font(Theme.font(Theme.TypeSize.body))
                .themeField()
                .onChange(of: location) { _, newValue in
                    scheduleLocationLookup(newValue)
                }
            ForEach(locationSuggestions) { suggestion in
                Button {
                    locationTask?.cancel()
                    settledLocation = suggestion.label
                    location = suggestion.label
                    locationSuggestions = []
                } label: {
                    Label(suggestion.label, systemImage: "mappin.and.ellipse")
                        .font(Theme.font(Theme.TypeSize.body))
                        .foregroundStyle(textColor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
            if locationLookupFailed {
                Label(L10n.t("event.location_failed", appLang), systemImage: "exclamationmark.triangle")
                    .font(Theme.font(Theme.TypeSize.caption))
                    .foregroundStyle(mutedColor)
            }
            ThemeFieldLabel(text: L10n.t("event.description", appLang))
                .padding(.top, Theme.Space.xs)
            TextField(L10n.t("event.description", appLang), text: $notes, axis: .vertical)
                .lineLimit(3...6)
                .font(Theme.font(Theme.TypeSize.body))
                .themeField()
        }
        .foregroundStyle(textColor)
    }

    private var attachmentCard: some View {
        ThemeCard(spacing: Theme.Space.sm) {
            ThemeFieldLabel(text: L10n.t("event.attachments", appLang))
            ForEach(existingAttachments.filter { !removedAttachmentIds.contains($0.id) }) { att in
                HStack {
                    Image(systemName: att.symbolName).foregroundStyle(mutedColor)
                    Text(att.filename).font(Theme.font(Theme.TypeSize.body))
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(att.displaySize).font(Theme.font(Theme.TypeSize.caption))
                        .foregroundStyle(mutedColor)
                    Button {
                        removedAttachmentIds.insert(att.id)
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                }
            }
            ForEach(stagedFiles, id: \.self) { url in
                HStack {
                    Image(systemName: "doc.badge.plus").foregroundStyle(accentColor)
                    Text(url.lastPathComponent).font(Theme.font(Theme.TypeSize.body))
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button {
                        stagedFiles.removeAll { $0 == url }
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                }
            }
            Button {
                showFileImporter = true
            } label: {
                Label(L10n.t("event.attachment_add", appLang), systemImage: "paperclip")
                    .font(Theme.font(Theme.TypeSize.body, .medium))
                    .foregroundStyle(accentColor)
            }
            .buttonStyle(.plain)
            .disabled(attachmentSlotsUsed >= 10)
            Text(L10n.t("event.attachment_hint", appLang))
                .font(Theme.font(Theme.TypeSize.caption))
                .foregroundStyle(mutedColor)
        }
        .foregroundStyle(textColor)
    }

    private var colorCard: some View {
        ThemeCard {
            HStack {
                Text(L10n.t("event.color", appLang))
                    .font(Theme.font(Theme.TypeSize.bodyLarge))
                    .foregroundStyle(textColor)
                Spacer()
                if !color.isEmpty {
                    Button(L10n.t("event.reset_color", appLang)) { color = "" }
                        .font(Theme.font(Theme.TypeSize.caption))
                        .foregroundStyle(mutedColor)
                }
                ColorPicker("", selection: Binding(
                    get: { Color(hex: color.isEmpty ? (selectedCal?.color ?? "#4285f4") : color) },
                    set: { color = $0.toHex() }
                ), supportsOpacity: false)
                .labelsHidden()
            }
        }
    }

    /// Mirrors the server allowlist. `.webP` needs iOS 14, which is well below
    /// the deployment target; markdown has no system-provided type.
    private static var allowedAttachmentTypes: [UTType] {
        var types: [UTType] = [.pdf, .png, .jpeg, .gif, .plainText, .commaSeparatedText]
        if let webp = UTType("org.webmproject.webp") { types.append(webp) }
        if let md = UTType("net.daringfireball.markdown") { types.append(md) }
        return types
    }

    private var attachmentSlotsUsed: Int {
        existingAttachments.filter { !removedAttachmentIds.contains($0.id) }.count + stagedFiles.count
    }

    private func loadExistingAttachments() async {
        guard let ev = editingEvent, ev.source == "local", ev.attachmentCount > 0 else { return }
        existingAttachments = (try? await api.listAttachments(eventUid: ev.id)) ?? []
    }

    /// Applied after the event itself was saved. A failure here leaves the
    /// event in place — report it rather than claiming everything worked.
    private func applyAttachmentChanges(uid: String) async {
        var failed = 0
        for id in removedAttachmentIds {
            do { try await api.deleteAttachment(id: id) } catch { failed += 1 }
        }
        for url in stagedFiles {
            do { _ = try await api.uploadAttachment(eventUid: uid, fileURL: url) }
            catch { failed += 1 }
        }
        if failed > 0 {
            error = L10n.t("event.attachment_failed", appLang)
        }
        stagedFiles = []
        removedAttachmentIds = []
    }

    /// Debounced address lookup. Cancelling the previous task is what keeps the
    /// typed text from going out on every keystroke, and what makes a late
    /// answer lose against a newer one.
    private func scheduleLocationLookup(_ raw: String) {
        locationTask?.cancel()
        let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 3, query != settledLocation else {
            locationSuggestions = []
            locationLookupFailed = false
            return
        }
        locationTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            if Task.isCancelled { return }
            do {
                let found = try await api.geocode(query: query, lang: L10n.resolved(appLang))
                if Task.isCancelled { return }
                locationSuggestions = found
                locationLookupFailed = false
            } catch {
                if Task.isCancelled { return }
                // Say the lookup failed; an empty list reads as "no such address".
                locationSuggestions = []
                locationLookupFailed = true
            }
        }
    }

    private func setup() {
        if let ev = editingEvent {
            title = ev.title
            isAllDay = ev.isAllDay
            startDate = ev.startDate
            // All-day end dates are stored as exclusive (day after last); subtract 1 for the picker.
            endDate = ev.isAllDay
                ? Calendar.current.date(byAdding: .day, value: -1, to: ev.endDate) ?? ev.endDate
                : ev.endDate
            location = ev.location
            settledLocation = ev.location
            notes = ev.notes
            color = ev.color ?? ""
            isPrivate = ev.isPrivate
            reminders = ev.reminders.map { ReminderDraft(minutes: $0) }
            // HA events use "homeassistant-42" in CalEvent but "ha-42" in WritableCalendar
            if ev.source == "homeassistant" {
                let num = ev.calendarId.replacingOccurrences(of: "homeassistant-", with: "")
                selectedCalendarId = "ha-\(num)"
            } else if ev.source == DeviceCalendarService.source {
                selectedCalendarId = "device-\(ev.calendarId)"
            } else {
                selectedCalendarId = ev.calendarId
            }
        } else if let ev = copyFrom {
            title = ev.title
            isAllDay = ev.isAllDay
            startDate = ev.startDate
            endDate = ev.isAllDay
                ? Calendar.current.date(byAdding: .day, value: -1, to: ev.endDate) ?? ev.endDate
                : ev.endDate
            location = ev.location
            settledLocation = ev.location
            notes = ev.notes
            color = ev.color ?? ""
            isPrivate = ev.isPrivate
            reminders = ev.reminders.map { ReminderDraft(minutes: $0) }
            selectedCalendarId = store.writableCalendars.first?.id ?? ""
        } else {
            let cal = Calendar.current
            startDate = cal.date(bySettingHour: cal.component(.hour, from: initialDate),
                                 minute: 0, second: 0, of: initialDate) ?? initialDate
            let durMin = defaultEventDurationMinutes > 0 ? defaultEventDurationMinutes : 60
            endDate = startDate.addingTimeInterval(Double(durMin) * 60)
            selectedCalendarId = store.writableCalendars.first?.id ?? ""
            // New events inherit the user's default reminder (editable).
            if defaultReminderMinutes >= 0 { reminders = [ReminderDraft(minutes: defaultReminderMinutes)] }
        }
    }

    private func save() async {
        guard let cal = selectedCal else { return }
        isSaving = true
        error = ""
        defer { isSaving = false }

        let colorVal: String? = color.isEmpty ? nil : color
        let start = isAllDay ? Calendar.current.startOfDay(for: startDate) : startDate
        let end = isAllDay ? Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: 1, to: endDate)!) : endDate

        do {
            if let ev = editingEvent {
                switch ev.source {
                case "local":
                    try await api.updateLocalEvent(uid: ev.id, title: title, start: start, end: end,
                                                   isAllDay: isAllDay, location: location, description: notes, color: colorVal,
                                                   isPrivate: isPrivate, reminders: reminders.map(\.minutes))
                    await applyAttachmentChanges(uid: ev.id)
                case "homeassistant":
                    // No update API exists – delete the old event and recreate with new data.
                    let rawId = ev.calendarId.replacingOccurrences(of: "homeassistant-", with: "")
                    let haCalId = Int(rawId) ?? 0
                    try await api.deleteHAEvent(calendarId: haCalId, uid: ev.id)
                    try await api.createHAEvent(calendarId: haCalId, title: title,
                                                start: start, end: end, isAllDay: isAllDay,
                                                location: location, description: notes)
                case DeviceCalendarService.source:
                    try DeviceCalendarService.shared.update(
                        eventId: ev.id, title: title, start: start, end: end,
                        isAllDay: isAllDay, location: location, notes: notes)
                default: // caldav
                    let calId = Int(ev.calendarId)
                    try await api.updateCalDAVEvent(uid: ev.id, url: ev.url, calendarId: calId,
                                                    title: title, start: start, end: end, isAllDay: isAllDay,
                                                    location: location, description: notes, color: colorVal)
                }
            } else {
                switch cal.source {
                case "local":
                    let created = try await api.createLocalEvent(calendarId: cal.numericId, title: title,
                                                       start: start, end: end, isAllDay: isAllDay,
                                                       location: location, description: notes, color: colorVal,
                                                       isPrivate: isPrivate, reminders: reminders.map(\.minutes))
                    // Only now does a uid exist to attach the staged files to.
                    await applyAttachmentChanges(uid: created.id)
                case "google":
                    try await api.createGoogleEvent(calendarDbId: cal.numericId, title: title,
                                                    start: start, end: end, isAllDay: isAllDay,
                                                    location: location, description: notes)
                case "homeassistant":
                    try await api.createHAEvent(calendarId: cal.numericId, title: title,
                                                start: start, end: end, isAllDay: isAllDay,
                                                location: location, description: notes)
                case DeviceCalendarService.source:
                    try DeviceCalendarService.shared.create(
                        calendarId: cal.calendarIdString, title: title, start: start, end: end,
                        isAllDay: isAllDay, location: location, notes: notes)
                default: // caldav
                    try await api.createCalDAVEvent(calendarId: cal.numericId, title: title,
                                                    start: start, end: end, isAllDay: isAllDay,
                                                    location: location, description: notes, color: colorVal)
                }
            }
            await onSaved()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// One reminder row: a preset picker plus, when "Custom" is chosen, a number
/// stepper and a unit picker. The value is always stored as minutes-before-start.
private struct ReminderEditRow: View {
    @Binding var minutes: Int
    let appLang: String
    private let customTag = -1

    private var isPreset: Bool { ReminderOptions.presets.contains(minutes) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("", selection: Binding(
                get: { isPreset ? minutes : customTag },
                set: { newVal in
                    if newVal == customTag {
                        if ReminderOptions.presets.contains(minutes) { minutes = ReminderOptions.customDefault }
                    } else {
                        minutes = newVal
                    }
                }
            )) {
                ForEach(ReminderOptions.presets, id: \.self) { Text(ReminderOptions.label($0, appLang)).tag($0) }
                Text(ReminderOptions.customLabel(appLang)).tag(customTag)
            }
            .labelsHidden()

            if !isPreset {
                HStack {
                    Stepper(value: Binding(
                        get: { ReminderOptions.split(minutes).value },
                        set: { minutes = max(1, $0) * ReminderOptions.split(minutes).unit.mult }
                    ), in: 1...999) {
                        Text("\(ReminderOptions.split(minutes).value)")
                            .monospacedDigit()
                    }
                    Picker("", selection: Binding(
                        get: { ReminderOptions.split(minutes).unit },
                        set: { newUnit in minutes = ReminderOptions.split(minutes).value * newUnit.mult }
                    )) {
                        ForEach(ReminderOptions.Unit.allCases) { u in
                            Text(ReminderOptions.unitLabel(u, appLang)).tag(u)
                        }
                    }
                    .labelsHidden()
                    Text(ReminderOptions.beforeLabel(appLang)).foregroundStyle(.secondary)
                }
            }
        }
    }
}
