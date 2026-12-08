import SwiftUI

/// Search across every calendar the user can see.
///
/// The matching is the server's (`/api/caldav/events/search`): title, location
/// and notes, a year back and two years ahead, under the same sharing and
/// privacy rules as the calendar itself. The app only renders what comes back,
/// so web and app find the same events.
struct EventSearchSheet: View {
    let api: CalendarrAPI
    /// Called with the picked event; the host jumps to its day and closes this.
    let onPick: (CalEvent) -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("appLanguage")     private var appLang = "system"
    @AppStorage("backgroundColor") private var bgHex = ""
    @AppStorage("textColor")       private var textHex = ""
    @AppStorage("textContrast")    private var textContrast = 3

    @State private var query = ""
    @State private var results: [CalEvent] = []
    @State private var searching = false
    @State private var error: String?
    @FocusState private var focused: Bool

    private var textColor: Color { themeColor(textHex, Theme.dark.text) }
    private var mutedColor: Color { textColor.opacity(secondaryTextOpacity(textContrast)) }
    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(mutedColor.opacity(0.3))
            content
            Text(L10n.t("search.window", appLang))
                .font(Theme.font(Theme.TypeSize.caption))
                .foregroundStyle(mutedColor)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.Space.lg)
                .padding(.vertical, Theme.Space.sm)
        }
        .background(themeColor(bgHex, Theme.dark.bg).ignoresSafeArea())
        // One request per pause in the typing, not one per keystroke: each
        // search reads the remote sources. A new keystroke cancels this task.
        .task(id: trimmed) {
            guard trimmed.count >= 2 else {
                results = []; error = nil; searching = false
                return
            }
            try? await Task.sleep(for: .milliseconds(400))
            if Task.isCancelled { return }
            searching = true
            do {
                results = try await api.searchEvents(query: trimmed)
                error = nil
            } catch {
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                    results = []
                }
            }
            searching = false
        }
        .onAppear { focused = true }
    }

    private var header: some View {
        HStack(spacing: Theme.Space.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15))
                .foregroundStyle(mutedColor)
            TextField(L10n.t("search.placeholder", appLang), text: $query)
                .textFieldStyle(.plain)
                .font(Theme.font(Theme.TypeSize.bodyLarge))
                .foregroundStyle(textColor)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($focused)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(mutedColor)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.t("common.clear", appLang))
            }
            ThemeIconButton(symbol: "xmark", label: L10n.t("common.close", appLang)) { dismiss() }
        }
        .padding(.horizontal, Theme.Space.lg)
        .padding(.vertical, Theme.Space.md)
    }

    @ViewBuilder private var content: some View {
        if let error {
            message(error)
        } else if searching && results.isEmpty {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if results.isEmpty {
            message(trimmed.count >= 2
                    ? L10n.t("search.none", appLang)
                    : L10n.t("search.hint", appLang))
        } else {
            List(results) { ev in
                Button { onPick(ev) } label: { row(ev) }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(Theme.font(Theme.TypeSize.body))
            .foregroundStyle(mutedColor)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(Theme.Space.lg)
    }

    private func row(_ ev: CalEvent) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.md) {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color(hex: ev.effectiveColor))
                .frame(width: 4)
                .frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 2) {
                Text(ev.renderTitle)
                    .font(Theme.font(Theme.TypeSize.bodyLarge, .medium))
                    .foregroundStyle(textColor)
                    .lineLimit(2)
                Text(whenLine(ev))
                    .font(Theme.font(Theme.TypeSize.body))
                    .foregroundStyle(mutedColor)
                Text(ev.location.isEmpty ? ev.calendarName : "\(ev.calendarName) · \(ev.location)")
                    .font(Theme.font(Theme.TypeSize.caption))
                    .foregroundStyle(mutedColor)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func whenLine(_ ev: CalEvent) -> String {
        let f = DateFormatter()
        f.locale = L10n.locale(appLang)
        if ev.isAllDay {
            f.setLocalizedDateFormatFromTemplate("EEEdMMMy")
            return "\(f.string(from: ev.startDate)) · \(L10n.t("event.allday", appLang))"
        }
        f.setLocalizedDateFormatFromTemplate("EEEdMMMy")
        let day = f.string(from: ev.startDate)
        let t = DateFormatter()
        t.locale = L10n.locale(appLang)
        t.dateStyle = .none
        t.timeStyle = .short
        return "\(day) · \(t.string(from: ev.startDate))"
    }
}
