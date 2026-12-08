import SwiftUI
import EventKit

/// `.sheet(item:)` needs Identifiable and URL is not. A retroactive conformance
/// on a stdlib type would be visible module-wide, so wrap it instead.
private struct SharedFile: Identifiable {
    let id = UUID()
    let url: URL
}

struct EventDetailSheet: View {
    let event: CalEvent
    let api: CalendarrAPI
    let store: CalendarStore
    /// Called when the sheet should close.
    /// - `editEvent`: non-nil when the user wants to edit this event
    /// - `forceReload`: true when server data changed (create/copy) and the
    ///   caller must bypass the cache to fetch fresh events
    let onDone: (_ editEvent: CalEvent?, _ forceReload: Bool) async -> Void

    @Environment(\.dismiss) var dismiss
    @AppStorage("appLanguage")     private var appLang = "system"
    @AppStorage("backgroundColor") private var bgHex = ""
    @AppStorage("textColor")       private var textHex = ""
    @AppStorage("primaryColor")    private var primaryHex = ""
    @AppStorage("textContrast")    private var textContrast = 3
    @AppStorage("defaultReminderMinutes") private var defaultReminderMinutes = -1
    @State private var showDeleteConfirm = false
    @State private var isDeleting = false
    @State private var showCopySheet = false
    @State private var attachments: [EventAttachment] = []
    @State private var thumbnails: [Int: UIImage] = [:]
    @State private var loadingAttachments = false
    @State private var sharedFile: SharedFile?

    // Computed, not stored: a stored formatter cannot see appLang, and the
    // dates were formatted in the system locale while the rest of the screen
    // followed the app language.
    private func formatter(date: DateFormatter.Style, time: DateFormatter.Style) -> DateFormatter {
        let f = DateFormatter()
        f.locale = L10n.locale(appLang)
        f.dateStyle = date
        f.timeStyle = time
        return f
    }
    private var timeFmt: DateFormatter { formatter(date: .medium, time: .short) }
    private var dateFmt: DateFormatter { formatter(date: .medium, time: .none) }

    private var textColor: Color { themeColor(textHex, Theme.dark.text) }
    private var mutedColor: Color { textColor.opacity(secondaryTextOpacity(textContrast)) }

    private var weekdayFmt: DateFormatter {
        let f = DateFormatter()
        f.locale = L10n.locale(appLang)
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMMy")
        return f
    }

    /// The time is the headline of the "when" block: a detail view of an
    /// appointment should say the hour first and the calendar date second.
    private var timeHeadline: String {
        if event.isAllDay { return L10n.t("event.allday", appLang) }
        if Calendar.current.isDate(event.startDate, inSameDayAs: event.endDate) {
            let f = formatter(date: .none, time: .short)
            return "\(f.string(from: event.startDate)) – \(f.string(from: event.endDate))"
        }
        return "\(timeFmt.string(from: event.startDate)) – \(timeFmt.string(from: event.endDate))"
    }

    /// Weekday and date under the time; the span for a multi-day all-day event.
    /// Empty when the headline already carries both dates.
    private var dateSubline: String {
        let cal = Calendar.current
        if event.isAllDay {
            // All-day end is exclusive, so the last day is the one before it.
            let end = cal.date(byAdding: .day, value: -1, to: event.endDate) ?? event.endDate
            if event.endDate <= event.startDate || cal.isDate(event.startDate, inSameDayAs: end) {
                return weekdayFmt.string(from: event.startDate)
            }
            return "\(weekdayFmt.string(from: event.startDate)) – \(weekdayFmt.string(from: end))"
        }
        guard cal.isDate(event.startDate, inSameDayAs: event.endDate) else { return "" }
        return weekdayFmt.string(from: event.startDate)
    }

    private func reminderLabel(_ minutes: Int) -> String {
        if event.isAllDay && minutes % 1440 == 0 {
            return ReminderOptions.allDayLabel(minutes / 1440, appLang)
        }
        return ReminderOptions.label(minutes, appLang)
    }

    /// Local events carry their own reminders; without any, the app-wide default
    /// fires — so the row names it instead of staying silent. Other sources
    /// schedule their reminders elsewhere, hence nil.
    private var reminderLine: String? {
        guard event.source == "local" else { return nil }
        if !event.reminders.isEmpty {
            return event.reminders.sorted().map(reminderLabel).joined(separator: " · ")
        }
        if defaultReminderMinutes >= 0 {
            return reminderLabel(defaultReminderMinutes)
                + " (" + L10n.t("detail.reminder_default", appLang) + ")"
        }
        return L10n.t("detail.no_reminder", appLang)
    }

    private var canEdit: Bool {
        event.source == "local" || event.source == "caldav" || event.source == "homeassistant"
    }

    private var canDelete: Bool { canEdit }

    private var currentUserId: Int? {
        let id = UserDefaults.standard.integer(forKey: "userId")
        return id == 0 ? nil : id
    }

    var body: some View {
        if event.isBirthday && event.birthdaySource == "contact" {
            BirthdayDetailView(event: event, api: api, onDone: onDone)
        } else {
            eventBody
        }
    }

    /// Apple Maps for the location. The field holds free text, not coordinates,
    /// so the map searches for it; nil when nothing survives encoding.
    private func mapsURL(for location: String) -> URL? {
        guard let q = location.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              !q.isEmpty else { return nil }
        return URL(string: "https://maps.apple.com/?q=\(q)")
    }

    // The redesign's detail screen: own chrome, cards, theme colours — no
    // system navigation bar (REDESIGN-APPS.md, "Kein Liquid Glass"). The rows
    // follow the web popup, which is the prototype for this screen.
    private var eventBody: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.lg) {
                    Text(event.renderTitle)
                        .font(Theme.font(Theme.TypeSize.headline, .bold))
                        .foregroundStyle(textColor)
                        .fixedSize(horizontal: false, vertical: true)
                        // A title is the one thing worth copying out of here.
                        .textSelection(.enabled)

                    ThemeCard {
                        ThemeRow(symbol: "clock") {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(timeHeadline)
                                    .font(Theme.font(Theme.TypeSize.title, .bold))
                                    .fixedSize(horizontal: false, vertical: true)
                                if !dateSubline.isEmpty {
                                    Text(dateSubline)
                                        .font(Theme.font(Theme.TypeSize.bodyLarge))
                                        .foregroundStyle(mutedColor)
                                }
                            }
                        }
                        if !event.location.isEmpty {
                            ThemeRow(symbol: "mappin.and.ellipse") {
                                if let mapURL = mapsURL(for: event.location) {
                                    Link(event.location, destination: mapURL)
                                        .font(Theme.font(Theme.TypeSize.body))
                                        .tint(Color(hex: primaryHex.isEmpty ? Theme.dark.accent : primaryHex))
                                } else {
                                    Text(event.location).font(Theme.font(Theme.TypeSize.body))
                                }
                            }
                        }
                        if let reminderLine {
                            ThemeRow(symbol: "bell") {
                                Text(reminderLine)
                                    .font(Theme.font(Theme.TypeSize.body))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if let creator = event.creator, creator.id != currentUserId {
                            ThemeRow(symbol: "person") {
                                Text(L10n.t("detail.created_by", appLang) + ": " + creator.displayName)
                                    .font(Theme.font(Theme.TypeSize.body))
                                    .foregroundStyle(mutedColor)
                            }
                        }
                        if event.isPrivate {
                            ThemeRow(symbol: "lock") {
                                Text(L10n.t("event.private", appLang))
                                    .font(Theme.font(Theme.TypeSize.body))
                                    .foregroundStyle(mutedColor)
                            }
                        }
                    }
                    .foregroundStyle(textColor)

                    // The note field stays visible when empty: an empty card is
                    // the only place that invites one. Writing happens in the
                    // editor, which owns the per-source save.
                    if canEdit || !event.notes.isEmpty {
                        ThemeCard(spacing: Theme.Space.sm) {
                            Text(L10n.t("detail.notes", appLang))
                                .font(Theme.font(Theme.TypeSize.label, .semibold))
                                .foregroundStyle(mutedColor)
                            if event.notes.isEmpty {
                                Button {
                                    Task { await onDone(event, false) }
                                } label: {
                                    HStack(spacing: Theme.Space.sm) {
                                        Image(systemName: "square.and.pencil")
                                        Text(L10n.t("detail.notes_empty", appLang))
                                        Spacer(minLength: 0)
                                    }
                                    .font(Theme.font(Theme.TypeSize.body))
                                    .foregroundStyle(mutedColor)
                                    .frame(minHeight: 44, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            } else {
                                Text(event.notes)
                                    .font(Theme.font(Theme.TypeSize.body))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                        }
                        .foregroundStyle(textColor)
                    }

                    // Attachments exist on local events only; the payload carries
                    // just the count, so the list is fetched when the sheet opens.
                    if event.source == "local" && event.attachmentCount > 0 {
                        ThemeCard(spacing: Theme.Space.sm) {
                            Text(L10n.t("event.attachments", appLang))
                                .font(Theme.font(Theme.TypeSize.label, .semibold))
                                .foregroundStyle(mutedColor)
                            if loadingAttachments && attachments.isEmpty {
                                ProgressView()
                            }
                            ForEach(attachments) { att in
                                Button {
                                    Task { await shareAttachment(att) }
                                } label: {
                                    attachmentRow(att)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .foregroundStyle(textColor)
                    }
                }
                .padding(Theme.Space.lg)
            }
            .scrollIndicators(.hidden)
        }
        .background(themeColor(bgHex, Theme.dark.bg).ignoresSafeArea())
        .alert(L10n.t("detail.delete_confirm_title", appLang), isPresented: $showDeleteConfirm) {
            Button(L10n.t("common.delete", appLang), role: .destructive) {
                Task { await deleteEvent() }
            }
            Button(L10n.t("common.cancel", appLang), role: .cancel) {}
        } message: {
            Text("\"\(event.renderTitle)\" \(L10n.t("detail.delete_msg_suffix", appLang))")
        }
        .sheet(isPresented: $showCopySheet) {
            EventEditorSheet(
                api: api,
                store: store,
                initialDate: event.startDate,
                editingEvent: nil,
                copyFrom: event
            ) {
                // Copy created a new server-side event → force reload so it appears
                await onDone(nil, true)
            }
        }
        .task(id: event.id) { await loadAttachments() }
        .sheet(item: $sharedFile) { shared in
            ActivityView(items: [shared.url])
        }
    }

    private var header: some View {
        HStack(spacing: Theme.Space.sm) {
            CalendarChip(name: event.calendarName, color: Color(hex: event.effectiveColor))
            Spacer(minLength: 0)
            if canEdit {
                ThemeIconButton(symbol: "pencil", label: L10n.t("detail.edit", appLang)) {
                    Task { await onDone(event, false) }
                }
            }
            if !store.writableCalendars.isEmpty {
                ThemeIconButton(symbol: "doc.on.doc", label: L10n.t("event.copy_title", appLang)) {
                    showCopySheet = true
                }
            }
            if canDelete {
                ThemeIconButton(symbol: "trash", label: L10n.t("detail.delete", appLang), danger: true) {
                    showDeleteConfirm = true
                }
                .disabled(isDeleting)
            }
            ThemeIconButton(symbol: "xmark", label: L10n.t("common.close", appLang)) {
                Task { await onDone(nil, false) }
            }
        }
        .padding(.horizontal, Theme.Space.lg)
        .padding(.vertical, Theme.Space.md)
    }

    private func attachmentRow(_ att: EventAttachment) -> some View {
        HStack(spacing: 10) {
            if let image = thumbnails[att.id] {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.event))
            } else {
                Image(systemName: att.symbolName)
                    .frame(width: 32)
                    .foregroundStyle(mutedColor)
            }
            Text(att.filename)
                .font(Theme.font(Theme.TypeSize.body))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Text(att.displaySize)
                .font(Theme.font(Theme.TypeSize.caption))
                .foregroundStyle(mutedColor)
        }
    }

    private func loadAttachments() async {
        guard event.source == "local", event.attachmentCount > 0 else {
            attachments = []
            return
        }
        loadingAttachments = true
        defer { loadingAttachments = false }
        guard let loaded = try? await api.listAttachments(eventUid: event.id) else { return }
        attachments = loaded
        // Thumbnails are small server-rendered JPEGs, so decoding them here is
        // cheap and needs no image-loading dependency.
        for att in loaded where att.hasThumbnail {
            if let data = await api.attachmentThumbnail(id: att.id),
               let image = UIImage(data: data) {
                thumbnails[att.id] = image
            }
        }
    }

    /// Download to a temporary file and hand it to the share sheet, so the user
    /// can save it to Files or open it in another app.
    private func shareAttachment(_ att: EventAttachment) async {
        guard let data = try? await api.downloadAttachment(id: att.id) else { return }
        let name = att.filename.isEmpty ? "anhang" : att.filename
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        guard (try? data.write(to: url)) != nil else { return }
        sharedFile = SharedFile(url: url)
    }

    private func deleteEvent() async {
        isDeleting = true
        do {
            switch event.source {
            case "local":
                try await api.deleteLocalEvent(uid: event.id)
            case "homeassistant":
                // calendarId looks like "homeassistant-42" → numeric DB id 42
                let calId = Int(event.calendarId.replacingOccurrences(of: "homeassistant-", with: "")) ?? 0
                try await api.deleteHAEvent(calendarId: calId, uid: event.id)
            case DeviceCalendarService.source:
                try DeviceCalendarService.shared.delete(eventId: event.id)
            default:
                let calId = Int(event.calendarId)
                try await api.deleteCalDAVEvent(uid: event.id, url: event.url, calendarId: calId)
            }
            // Optimistically drop it from the cache so it vanishes immediately,
            // regardless of how long the source takes to propagate the delete.
            store.removeCachedEvent(id: event.id)
            await onDone(nil, false)
        } catch {
            isDeleting = false
        }
    }
}
