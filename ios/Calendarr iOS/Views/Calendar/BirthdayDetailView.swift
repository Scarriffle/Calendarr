import SwiftUI

/// Detail view for a birthday that comes from the address book. It cannot be
/// edited or deleted like an event (the next sync would bring it back): only the
/// date can change, and removing asks why. The server keeps the decision and the
/// device the birthday came from applies it to the contact (BirthdaysImporter).
struct BirthdayDetailView: View {
    let event: CalEvent
    let api: CalendarrAPI
    let onDone: (_ editEvent: CalEvent?, _ forceReload: Bool) async -> Void

    @AppStorage("appLanguage") private var appLang = "system"
    @State private var showReasons = false
    @State private var showDeceased = false
    @State private var showDate = false
    @State private var busy = false
    @State private var error: String?

    private func t(_ k: String) -> String { L10n.t(k, appLang) }
    private var state: String? { event.birthdayState }
    private var pending: Bool { state == "remove" || state == "set_date" }
    private var accent: Color { Color(hex: event.effectiveColor) }
    private var fromThisDevice: Bool { event.birthdayDeviceId == BirthdaysImporter.deviceId }

    private var subtitle: String {
        let day = event.startDate.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(L10n.locale(appLang)))
        if state == "memorial" { return "\(t("bday.memorial")) · \(day)" }
        if let y = event.birthYear {
            let age = Calendar.current.component(.year, from: event.startDate) - y
            if age >= 0 { return "\(String(format: t("bday.turns"), age)) · \(day)" }
        }
        return day
    }

    private var bornText: String {
        let cal = Calendar.current
        var c = cal.dateComponents([.month, .day], from: event.startDate)
        c.year = event.birthYear ?? 2000
        let d = cal.date(from: c) ?? event.startDate
        let loc = L10n.locale(appLang)
        return event.birthYear == nil
            ? d.formatted(.dateTime.day().month(.wide).locale(loc))
            : d.formatted(.dateTime.day().month(.wide).year().locale(loc))
    }

    private var initials: String {
        event.title.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Label(t("bday.label"), systemImage: "birthday.cake.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(accent.opacity(0.18), in: Capsule())

                    HStack(spacing: 14) {
                        Text(initials)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(accent)
                            .frame(width: 56, height: 56)
                            .background(accent.opacity(0.22), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.title)
                                .font(.title2.weight(.bold))
                                .strikethrough(state == "remove")
                                .foregroundStyle(state == "remove" ? .secondary : .primary)
                                .textSelection(.enabled)
                            Text(subtitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(pending ? .secondary : accent)
                        }
                    }

                    if pending {
                        Label(t(state == "remove" ? "bday.pending_remove" : "bday.pending_date"), systemImage: "clock")
                            .font(.footnote)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                    }

                    VStack(spacing: 0) {
                        row("calendar", bornText, t(event.birthYear == nil ? "bday.born_noyear" : "bday.born"))
                        Divider()
                        row("person", String(format: t("bday.contact"), event.title),
                            t(fromThisDevice ? "bday.from_this_device" : "bday.from_other_device"))
                    }
                    .padding(.horizontal, 14)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))

                    Label(t("bday.lock_note"), systemImage: "lock")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    if let error {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }

                    VStack(spacing: 8) {
                        if pending {
                            actionButton(t("bday.undo"), "arrow.uturn.backward") { await run("undo") }
                        } else {
                            actionButton(t("bday.change_date"), "pencil") { showDate = true }
                            actionButton(t("bday.remove"), "trash", destructive: true) { showReasons = true }
                        }
                    }
                    .padding(.top, 8)
                }
                .padding(20)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(t("common.close")) { Task { await onDone(nil, false) } }
                }
            }
            .confirmationDialog(t("bday.reason_title"), isPresented: $showReasons, titleVisibility: .visible) {
                Button(t("bday.reason_deceased")) { showDeceased = true }
                Button(t("bday.reason_no_contact"), role: .destructive) { Task { await run("remove", reason: "no_contact") } }
                Button(t("bday.reason_wrong_date")) { showDate = true }
                Button(t("common.cancel"), role: .cancel) {}
            }
            .confirmationDialog(t("bday.reason_deceased"), isPresented: $showDeceased, titleVisibility: .visible) {
                Button(t("bday.keep_memorial")) { Task { await run("memorial") } }
                Button(t("bday.remove_fully"), role: .destructive) { Task { await run("remove", reason: "deceased") } }
                Button(t("common.cancel"), role: .cancel) {}
            }
            .sheet(isPresented: $showDate) {
                BirthdayDateSheet(event: event) { m, d, y in
                    showDate = false
                    Task { await run("set_date", month: m, day: d, year: y) }
                }
                .presentationDetents([.medium])
            }
            .disabled(busy)
        }
    }

    private func row(_ icon: String, _ main: String, _ sub: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(main).font(.subheadline.weight(.medium))
                Text(sub).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, 12)
    }

    private func actionButton(_ title: String, _ icon: String, destructive: Bool = false,
                              _ action: @escaping () async -> Void) -> some View {
        Button { Task { await action() } } label: {
            Label(title, systemImage: icon)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .foregroundStyle(destructive ? Color.red : Color.primary)
        .background((destructive ? Color.red.opacity(0.12) : Color(.secondarySystemBackground)),
                    in: RoundedRectangle(cornerRadius: 12))
    }

    private func run(_ action: String, reason: String? = nil, month: Int? = nil, day: Int? = nil, year: Int? = nil) async {
        busy = true
        defer { busy = false }
        do {
            try await api.birthdayAction(uid: event.id, action: action, reason: reason, month: month, day: day, year: year)
            // The contact lives on this phone: apply it now instead of at the next sync.
            if fromThisDevice { await BirthdaysImporter.sync(api: api) }
            await onDone(nil, true)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Day / month wheels and an optional year. The name is shown locked.
private struct BirthdayDateSheet: View {
    let event: CalEvent
    let onSave: (_ month: Int, _ day: Int, _ year: Int?) -> Void

    @AppStorage("appLanguage") private var appLang = "system"
    @State private var month = 1
    @State private var day = 1
    @State private var yearKnown = true
    @State private var year = 1990

    private func t(_ k: String) -> String { L10n.t(k, appLang) }

    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    Text(event.title).font(.headline)
                    Spacer()
                    Image(systemName: "lock").foregroundStyle(.secondary)
                }
                HStack(spacing: 0) {
                    Picker("", selection: $day) {
                        ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .pickerStyle(.wheel)
                    Picker("", selection: $month) {
                        ForEach(1...12, id: \.self) { m in
                            Text(Calendar.current.monthSymbols[m - 1]).tag(m)
                        }
                    }
                    .pickerStyle(.wheel)
                }
                .frame(height: 140)
                Toggle(t("bday.year_known"), isOn: $yearKnown)
                if yearKnown {
                    Stepper(value: $year, in: 1900...Calendar.current.component(.year, from: Date())) {
                        Text(String(year))
                    }
                }
                Section { Text(t("bday.date_hint")).font(.footnote).foregroundStyle(.secondary) }
            }
            .navigationTitle(t("bday.date_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(t("event.save")) { onSave(month, day, yearKnown ? year : nil) }
                }
            }
            .onAppear {
                let c = Calendar.current.dateComponents([.month, .day], from: event.startDate)
                month = c.month ?? 1
                day = c.day ?? 1
                yearKnown = event.birthYear != nil
                year = event.birthYear ?? 1990
            }
        }
    }
}
