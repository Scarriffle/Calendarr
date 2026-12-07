import SwiftUI

/// The small month grid in the sidebar, as the "Prototyp – Web" artboard draws
/// it: month name with prev/next, weekday initials, six rows of days. What the
/// calendar beside it is showing is tinted, today is filled, days outside the
/// month are dimmed. Tapping a day moves the calendar there.
///
/// No event dots: the prototype has none, and the grid is 28pt a cell — a dot
/// per calendar would not survive at that size.
struct MiniMonthView: View {
    let store: CalendarStore

    @AppStorage("appLanguage")   private var appLang = "system"
    @AppStorage("textColor")     private var textHex = ""
    @AppStorage("primaryColor")  private var primaryHex = ""
    @AppStorage("todayColor")    private var todayHex = ""
    @AppStorage("textContrast")  private var textContrast = 3

    /// Which month the grid shows. Follows the calendar, and the arrows page it
    /// on its own without moving the calendar with them.
    @State private var month: Date? = nil

    private var cal: Calendar { store.userCalendar }
    private var shownMonth: Date { month ?? store.currentDate }
    private var textColor: Color { themeColor(textHex, Theme.dark.text) }
    private var mutedColor: Color { textColor.opacity(secondaryTextOpacity(textContrast)) }
    private var accentColor: Color { themeColor(primaryHex, Theme.dark.accent) }
    private var todayColor: Color { themeColor(todayHex, Theme.dark.accent) }

    private var monthStart: Date {
        cal.date(from: cal.dateComponents([.year, .month], from: shownMonth)) ?? shownMonth
    }

    private var days: [Date] {
        let weekday = cal.component(.weekday, from: monthStart)
        let offset = ((weekday - cal.firstWeekday) + 7) % 7
        let start = cal.date(byAdding: .day, value: -offset, to: monthStart) ?? monthStart
        return (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    private var weekdayInitials: [String] {
        let f = DateFormatter()
        f.locale = L10n.locale(appLang)
        let symbols = f.veryShortWeekdaySymbols ?? cal.veryShortWeekdaySymbols
        let first = cal.firstWeekday - 1
        return (0..<7).map { symbols[(first + $0) % 7] }
    }

    private var monthTitle: String {
        let f = DateFormatter()
        f.locale = L10n.locale(appLang)
        f.dateFormat = "LLLL yyyy"
        return f.string(from: shownMonth).capitalized(with: L10n.locale(appLang))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            HStack(spacing: 0) {
                Text(monthTitle)
                    .font(Theme.font(Theme.TypeSize.bodyLarge, .semibold))
                    .lineLimit(1)
                Spacer(minLength: Theme.Space.xs)
                arrow("chevron.left", key: "nav.prev", step: -1)
                arrow("chevron.right", key: "nav.next", step: 1)
            }
            HStack(spacing: 0) {
                ForEach(Array(weekdayInitials.enumerated()), id: \.offset) { _, s in
                    Text(s)
                        .font(Theme.font(Theme.TypeSize.caption, .medium))
                        .foregroundStyle(mutedColor)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 2) {
                    ForEach(0..<7, id: \.self) { col in
                        dayCell(days[row * 7 + col])
                    }
                }
            }
        }
        .onChange(of: store.currentDate) { _, new in
            // Keep the grid on the calendar's month unless the user paged it.
            if let m = month, !cal.isDate(m, equalTo: new, toGranularity: .month) { month = new }
        }
    }

    private func arrow(_ symbol: String, key: String, step: Int) -> some View {
        Button {
            month = cal.date(byAdding: .month, value: step, to: shownMonth)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(mutedColor)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.t(key, appLang))
    }

    /// What the calendar beside the grid actually has on screen. A week view
    /// marks its week and a day view its day; a month, a quarter or the agenda
    /// mark nothing — tinting one week while a whole month is on screen says
    /// something that is not true.
    private func isShown(_ day: Date) -> Bool {
        switch store.viewType {
        case .day:  return cal.isDate(day, inSameDayAs: store.currentDate)
        case .week: return cal.isDate(day, equalTo: store.currentDate, toGranularity: .weekOfYear)
        default:    return false
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let isToday = cal.isDateInToday(day)
        let inMonth = cal.isDate(day, equalTo: monthStart, toGranularity: .month)
        let inShownWeek = isShown(day)
        return Button {
            store.currentDate = day
            store.visibleMonth = day
            month = day
        } label: {
            Text("\(cal.component(.day, from: day))")
                .font(Theme.font(Theme.TypeSize.label, isToday ? .bold : .regular))
                .monospacedDigit()
                .foregroundStyle(isToday ? Color(hex: Theme.onColor(todayHex.isEmpty ? Theme.dark.accent : todayHex))
                                         : (inMonth ? textColor : mutedColor.opacity(0.6)))
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isToday ? todayColor
                              : (inShownWeek ? accentColor.opacity(0.14) : .clear))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
