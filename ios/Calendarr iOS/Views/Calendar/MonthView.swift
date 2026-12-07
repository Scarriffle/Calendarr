import SwiftUI

// Cover ~10 years back and ~77 years ahead, so the scrollable range goes well
// past 2100 — enough room for any vacation that's actually getting planned.
private let weeksBack = 520
private let weeksAhead = 4000
// Paged mode uses one page per month over a bounded range (keeps the TabView light).
private let monthsBack = 120
private let monthsAhead = 600
private let weekdayHeaderHeight: CGFloat = 28
private let dayNumberRowHeight: CGFloat = 22
/// A 16pt bar is a fine target under a thumb on a phone, where the cell is
/// barely taller than the bars themselves. On an iPad the same bar sits in a
/// cell three times as tall and is genuinely hard to hit, so it grows with the
/// device. Decided once at launch: this is about the hand holding the device,
/// not about the window's current width.
private let isRegularIdiom: Bool = {
    let idiom = UIDevice.current.userInterfaceIdiom
    return idiom == .pad || idiom == .mac
}()
private let laneHeight: CGFloat = isRegularIdiom ? 22 : 16
private let laneSpacing: CGFloat = isRegularIdiom ? 3 : 2
private let eventBarFontSize: CGFloat = isRegularIdiom ? 12 : 10
private let maxLanesPerWeek = 5

private enum DividerEdge { case none, topHighlight, bottomHighlight }

struct MonthView: View {
    let store: CalendarStore
    let onDayTap: (Date) -> Void
    let onEventTap: (CalEvent) -> Void
    let onCreateEvent: (Date) -> Void
    let onShowWeek: (Date) -> Void
    let onShowDay: (Date) -> Void

    @AppStorage("appLanguage")       private var appLang = "system"
    @AppStorage("monthDividerColor") private var dividerHex = "#7090c0"
    @AppStorage("monthLabelColor")   private var labelHex = "#7090c0"
    @AppStorage("textColor")         private var textHex = "#FFFFFF"
    @AppStorage("lineColor")         private var lineHex = "#3A3A52"
    @AppStorage("textContrast")      private var textContrast = 3
    @AppStorage("monthViewPaged")    private var monthPaged = false

    @State private var scrolledWeek: Date? = nil
    @State private var didInitialScroll = false
    @State private var pagedMonth: Date = Calendar.current.date(
        from: Calendar.current.dateComponents([.year, .month], from: .now)) ?? .now

    private var cal: Calendar { store.userCalendar }

    /// First day of the month containing `date`.
    private func monthStart(for date: Date) -> Date {
        cal.date(from: cal.dateComponents([.year, .month], from: date)) ?? date
    }

    /// One entry per month across the bounded paged range.
    private var monthStarts: [Date] {
        let base = monthStart(for: .now)
        return (-monthsBack...monthsAhead).compactMap {
            cal.date(byAdding: .month, value: $0, to: base)
        }
    }

    private var weekStarts: [Date] {
        let today = cal.startOfDay(for: .now)
        let thisWeek = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: today))!
        return (-weeksBack...weeksAhead).compactMap {
            cal.date(byAdding: .weekOfYear, value: $0, to: thisWeek)
        }
    }

    private var weekdayHeaders: [String] {
        let fmt = DateFormatter(); fmt.locale = L10n.locale(appLang)
        let symbols = fmt.shortWeekdaySymbols ?? cal.shortWeekdaySymbols
        let start = cal.firstWeekday - 1
        return (0..<7).map { i in String(symbols[(start + i) % 7].prefix(2)) }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerRow
            Divider()
            if monthPaged { pagedBody } else { scrollBody }
        }
    }

    // Continuous vertical scroll feed (default).
    private var scrollBody: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(weekStarts, id: \.self) { ws in
                    weekRow(for: ws, fillHeight: false)
                        .id(ws)
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollPosition(id: $scrolledWeek, anchor: .top)
        .onAppear {
            if !didInitialScroll {
                didInitialScroll = true
                scrolledWeek = weekStart(for: store.currentDate)
                publishVisibleMonth(from: scrolledWeek)
            }
        }
        .onChange(of: store.currentDate) { _, newDate in
            let target = weekStart(for: newDate)
            if scrolledWeek != target {
                withAnimation(.easeInOut(duration: 0.25)) {
                    scrolledWeek = target
                }
            }
        }
        .onChange(of: scrolledWeek) { _, newWeek in
            publishVisibleMonth(from: newWeek)
        }
    }

    // One month per page, swipe left/right to change month.
    private var pagedBody: some View {
        TabView(selection: $pagedMonth) {
            ForEach(monthStarts, id: \.self) { m in
                monthGrid(for: m).tag(m)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .onAppear {
            pagedMonth = monthStart(for: store.currentDate)
            if store.visibleMonth != pagedMonth { store.visibleMonth = pagedMonth }
        }
        .onChange(of: pagedMonth) { _, m in
            if store.visibleMonth != m { store.visibleMonth = m }
            // Drive the shared date so events for the new month load; guard the
            // month so we don't fight the reverse onChange below.
            if monthStart(for: store.currentDate) != m { store.currentDate = m }
        }
        .onChange(of: store.currentDate) { _, d in
            let m = monthStart(for: d)
            if pagedMonth != m { withAnimation(.easeInOut(duration: 0.25)) { pagedMonth = m } }
        }
    }

    /// A single month page: six height-filling week rows.
    private func monthGrid(for month: Date) -> some View {
        let firstWeek = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: month)) ?? month
        let weeks = (0..<6).compactMap { cal.date(byAdding: .weekOfYear, value: $0, to: firstWeek) }
        return VStack(spacing: 0) {
            ForEach(weeks, id: \.self) { ws in
                weekRow(for: ws, fillHeight: true)
            }
        }
    }

    private func weekRow(for ws: Date, fillHeight: Bool) -> some View {
        WeekRow(weekStart: ws,
                fillHeight: fillHeight,
                store: store,
                dividerColor: Color(hex: dividerHex),
                labelColor: Color(hex: labelHex),
                textColor: Color(hex: textHex),
                lineColor: Color(hex: lineHex),
                language: appLang,
                onDayTap: onDayTap,
                onEventTap: onEventTap,
                onCreateEvent: onCreateEvent,
                onShowWeek: onShowWeek,
                onShowDay: onShowDay)
    }

    private var headerRow: some View {
        HStack(spacing: 0) {
            ForEach(weekdayHeaders, id: \.self) { d in
                Text(d)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color(hex: textHex).opacity(secondaryTextOpacity(textContrast)))
                    .frame(maxWidth: .infinity, minHeight: weekdayHeaderHeight)
            }
        }
    }

    private func weekStart(for date: Date) -> Date {
        cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date))!
    }

    /// Determine the header month from the currently-scrolled week.
    ///
    /// Rule: the topmost visible row decides, and if a month BEGINS inside that
    /// row, that new month is the one on screen — everything under the row
    /// belongs to it. This is also exactly where the arrows scroll to (the week
    /// holding the 1st), so the header and the next arrow press cannot
    /// disagree.
    ///
    /// Taking the month of the row's first day, as this did, broke every month
    /// that does not start on a Monday: stepping from March to April scrolled
    /// to the row Mar 29 – Apr 4, which that rule called March. The header
    /// stayed on March, April's days were drawn as another month's, and the
    /// next press "moved" to April without scrolling anywhere.
    private func publishVisibleMonth(from week: Date?) {
        guard let w = week else { return }
        let end = cal.date(byAdding: .day, value: 6, to: w) ?? w
        let base = cal.isDate(w, equalTo: end, toGranularity: .month) ? w : end
        let month = cal.date(from: cal.dateComponents([.year, .month], from: base)) ?? base
        if store.visibleMonth != month {
            store.visibleMonth = month
        }
    }
}

// MARK: – Week Row

private struct WeekRow: View {
    let weekStart: Date
    // Scroll mode uses a fixed row height; paged mode fills the page evenly.
    var fillHeight: Bool = false
    let store: CalendarStore
    let dividerColor: Color
    let labelColor: Color
    let textColor: Color
    let lineColor: Color
    let language: String
    let onDayTap: (Date) -> Void
    let onEventTap: (CalEvent) -> Void
    let onCreateEvent: (Date) -> Void
    let onShowWeek: (Date) -> Void
    let onShowDay: (Date) -> Void

    private var cal: Calendar { store.userCalendar }

    private var days: [Date] {
        (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: weekStart) }
    }

    private var weekNumber: Int { cal.component(.weekOfYear, from: weekStart) }

    private func columnRange(for ev: CalEvent) -> (startCol: Int, span: Int) {
        let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
        let evStart = max(cal.startOfDay(for: ev.startDate), weekStart)
        // All-day end is already exclusive; timed end-of-day-on-same-day shouldn't add a column.
        let rawEnd: Date
        if ev.isAllDay {
            rawEnd = ev.endDate
        } else {
            // Treat timed events as occupying days from start up to and including the day of end.
            rawEnd = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: ev.endDate))!
        }
        let evEnd = min(rawEnd, weekEnd)
        let sc = max(0, cal.dateComponents([.day], from: weekStart, to: evStart).day ?? 0)
        let lastIncl = (cal.dateComponents([.day], from: weekStart, to: evEnd).day ?? 0) - 1
        let ec = min(6, lastIncl)
        return (sc, max(1, ec - sc + 1))
    }

    /// Greedy lane packing for events overlapping this week.
    private func packEvents() -> (placed: [(event: CalEvent, lane: Int, startCol: Int, span: Int)],
                                  extraPerCol: [Int]) {
        let weekEndExclusive = cal.date(byAdding: .day, value: 7, to: weekStart)!
        let evs = store.events(in: weekStart, end: weekEndExclusive)
            .sorted { a, b in
                if a.startDate != b.startDate { return a.startDate < b.startDate }
                return a.endDate > b.endDate
            }
        var laneLastEnd: [Int] = []
        var placed: [(CalEvent, Int, Int, Int)] = []
        var overflowPerCol = [Int](repeating: 0, count: 7)

        for ev in evs {
            let (sc, sp) = columnRange(for: ev)
            var assigned: Int? = nil
            for laneIdx in 0..<laneLastEnd.count {
                if laneLastEnd[laneIdx] < sc {
                    laneLastEnd[laneIdx] = sc + sp - 1
                    assigned = laneIdx
                    break
                }
            }
            if assigned == nil {
                if laneLastEnd.count < maxLanesPerWeek {
                    laneLastEnd.append(sc + sp - 1)
                    assigned = laneLastEnd.count - 1
                }
            }
            if let lane = assigned {
                placed.append((ev, lane, sc, sp))
            } else {
                for c in sc...min(6, sc + sp - 1) {
                    overflowPerCol[c] += 1
                }
            }
        }
        return (placed.map { (event: $0.0, lane: $0.1, startCol: $0.2, span: $0.3) },
                overflowPerCol)
    }

    var body: some View {
        let weekEndExclusive = cal.date(byAdding: .day, value: 7, to: weekStart)!
        let (placed, extras) = packEvents()
        let allWeekEvents = store.events(in: weekStart, end: weekEndExclusive)
        let rowHeight = dayNumberRowHeight + CGFloat(maxLanesPerWeek) * (laneHeight + laneSpacing) + 16
        let mondayIdx = days.firstIndex(where: { cal.component(.weekday, from: $0) == 2 }) ?? 0

        // Where in this row does a new month start? (col 1...6 = mid-row step; nil = no step)
        let midRowBoundaryCol: Int? = {
            for idx in 1..<7 where cal.component(.day, from: days[idx]) == 1 { return idx }
            return nil
        }()
        let rowStartsNewMonth = cal.component(.day, from: days[0]) == 1

        GeometryReader { geo in
            let cellW = geo.size.width / 7

            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(Array(days.enumerated()), id: \.offset) { idx, day in
                        let edge: DividerEdge = {
                            if let b = midRowBoundaryCol {
                                return idx < b ? .bottomHighlight : .topHighlight
                            }
                            return rowStartsNewMonth ? .topHighlight : .none
                        }()
                        let dayStart = cal.startOfDay(for: day)
                        let dayEnd   = cal.date(byAdding: .day, value: 1, to: dayStart)!
                        let eventsForDay = allWeekEvents.filter {
                            $0.startDate < dayEnd && $0.endDate > dayStart
                        }
                        DayCell(date: day,
                                isToday: cal.isDateInToday(day),
                                outsideTitleMonth: !cal.isDate(day, equalTo: store.visibleMonth, toGranularity: .month),
                                monthLabelColor: labelColor,
                                dividerColor: dividerColor,
                                textColor: textColor,
                                lineColor: lineColor,
                                language: language,
                                extraCount: extras[idx],
                                weekNumber: idx == mondayIdx ? weekNumber : nil,
                                cwLabel: L10n.t("cal.cw", language),
                                edge: edge,
                                dayEvents: eventsForDay,
                                onTap: { onDayTap(day) },
                                onCreateEvent: { onCreateEvent(day) },
                                onShowWeek: { onShowWeek(day) },
                                onShowDay: { onShowDay(day) })
                            .frame(width: cellW, height: geo.size.height)
                    }
                }

                ForEach(Array(placed.enumerated()), id: \.offset) { _, p in
                    Button { onEventTap(p.event) } label: {
                        EventBar(event: p.event)
                            .frame(width: cellW * CGFloat(p.span) - 2, height: laneHeight)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(x: CGFloat(p.startCol) * cellW + 1,
                            y: dayNumberRowHeight + CGFloat(p.lane) * (laneHeight + laneSpacing))
                }

                // Vertical connector at the month-boundary column – ties the bottom-line
                // of old-month cells to the top-line of new-month cells into a step.
                if let b = midRowBoundaryCol {
                    Rectangle()
                        .fill(dividerColor)
                        .frame(width: 1.5, height: geo.size.height)
                        .offset(x: CGFloat(b) * cellW - 0.75, y: 0)
                }
            }
        }
        .frame(height: fillHeight ? nil : rowHeight)
        .frame(maxHeight: fillHeight ? .infinity : nil)
    }
}

// MARK: – Day Cell

private struct DayCell: View {
    let date: Date
    let isToday: Bool
    /// Day numbers of a month other than the one in the title are dimmed
    /// (docs/DESIGN.md, "Month border"); the events in the cell are not.
    let outsideTitleMonth: Bool
    let monthLabelColor: Color
    let dividerColor: Color
    let textColor: Color
    let lineColor: Color
    let language: String
    let extraCount: Int
    let weekNumber: Int?
    let cwLabel: String
    let edge: DividerEdge
    let dayEvents: [CalEvent]
    let onTap: () -> Void
    let onCreateEvent: () -> Void
    let onShowWeek: () -> Void
    let onShowDay: () -> Void

    @AppStorage("textContrast") private var textContrast = 3
    @AppStorage("lineContrast") private var lineContrast = 3
    @AppStorage("todayColor")   private var todayHex = "#4285F4"

    private var cal: Calendar { Calendar.current }
    private var dayNum: Int { cal.component(.day, from: date) }
    private var isFirstOfMonth: Bool { dayNum == 1 }

    private var monthAbbrev: String {
        let f = DateFormatter()
        f.locale = L10n.locale(language)
        f.dateFormat = "LLL"
        return f.string(from: date).uppercased()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onTap) {
                HStack(spacing: 4) {
                    Text("\(dayNum)")
                        .font(.system(size: 13, weight: isToday ? .bold : .regular))
                        .foregroundStyle(isToday ? Color(hex: Theme.onColor(todayHex))
                                                 : textColor.opacity(outsideTitleMonth ? 0.45 : 1))
                        .frame(width: 22, height: 22)
                        .background(isToday ? Color(hex: todayHex) : Color.clear)
                        .clipShape(Circle())
                    if isFirstOfMonth {
                        Text(monthAbbrev)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(monthLabelColor)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 4)
                .padding(.top, 2)
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                if extraCount > 0 {
                    Text("+\(extraCount)")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(textColor.opacity(secondaryTextOpacity(textContrast)))
                        .padding(.leading, 4)
                }
                Spacer(minLength: 0)
                if let wn = weekNumber {
                    Text("\(cwLabel) \(wn)")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(textColor.opacity(secondaryTextOpacity(textContrast)))
                        .padding(.trailing, 4)
                }
            }
            .padding(.bottom, 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .trailing) {
            Rectangle().fill(lineColor.opacity(gridLineOpacity(lineContrast))).frame(width: 0.5)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(edge == .topHighlight ? dividerColor : lineColor.opacity(gridLineOpacity(lineContrast)))
                .frame(height: edge == .topHighlight ? 1.5 : 0.5)
        }
        .overlay(alignment: .bottom) {
            if edge == .bottomHighlight {
                Rectangle().fill(dividerColor).frame(height: 1.5)
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button { onCreateEvent() } label: {
                Label(L10n.t("cal.new_event", language), systemImage: "plus")
            }
            Button { onShowWeek() } label: {
                Label(L10n.t("cal.show_in_week_view", language),
                      systemImage: "calendar.day.timeline.leading")
            }
            Button { onShowDay() } label: {
                Label(L10n.t("cal.show_in_day_view", language), systemImage: "sun.max")
            }
        } preview: {
            DayContextPreviewView(date: date, events: dayEvents, language: language)
        }
    }
}

// MARK: – Day Context Menu Preview

private struct DayContextPreviewView: View {
    let date: Date
    let events: [CalEvent]
    let language: String

    private var cal: Calendar { .current }

    private var sortedEvents: [CalEvent] {
        events.sorted { a, b in
            if a.isAllDay != b.isAllDay { return a.isAllDay }
            return a.startDate < b.startDate
        }
    }

    private var weekdayAbbr: String {
        let fmt = DateFormatter()
        fmt.locale = L10n.locale(language)
        fmt.dateFormat = "EEE"
        return fmt.string(from: date).uppercased()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(weekdayAbbr)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("\(cal.component(.day, from: date))")
                    .font(.title2.weight(.bold))
            }
            if !sortedEvents.isEmpty {
                Divider()
                ForEach(sortedEvents) { ev in
                    if ev.isAllDay {
                        DayPreviewAllDayBar(event: ev, date: date)
                    } else {
                        DayPreviewTimedRow(event: ev)
                    }
                }
            } else {
                Text("–")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(minWidth: 220, maxWidth: 300)
    }
}

private struct DayPreviewAllDayBar: View {
    let event: CalEvent
    let date: Date

    @AppStorage("backgroundColor") private var bgHex = Theme.dark.bg
    @AppStorage("textColor") private var textHex = Theme.dark.text
    @Environment(\.colorScheme) private var scheme

    private var cal: Calendar { .current }

    var body: some View {
        let color    = Color(hex: event.effectiveColor)
        let dayStart = cal.startOfDay(for: date)
        let dayEnd   = cal.date(byAdding: .day, value: 1, to: dayStart)!
        let cLeft    = event.startDate < dayStart
        let cRight   = event.endDate   > dayEnd   // endDate is exclusive for allDay
        // The chevron shape rules out the shared .eventTile modifier, which
        // clips to a rounded rectangle; the colours are the same.
        HStack(spacing: 4) {
            if !event.isBirthday { EventDot(color: color, size: 6) }
            EventLabel(event: event)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
        }
            .foregroundStyle(Color(hex: textHex))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 3)
            .padding(.leading,  cLeft  ? 14 : 8)
            .padding(.trailing, cRight ? 14 : 8)
            .background(Theme.eventFill(color, over: Color(hex: bgHex), scheme: scheme))
            .clipShape(ChevronBarShape(continuesLeft: cLeft, continuesRight: cRight))
    }
}

private struct ChevronBarShape: Shape {
    var continuesLeft: Bool
    var continuesRight: Bool
    private let tip: CGFloat = 8

    func path(in rect: CGRect) -> Path {
        guard continuesLeft || continuesRight else {
            return RoundedRectangle(cornerRadius: Theme.Radius.event).path(in: rect)
        }
        var p = Path()
        let t = min(tip, rect.width / 2)
        if continuesLeft && continuesRight {
            p.move(to:    CGPoint(x: t,             y: 0))
            p.addLine(to: CGPoint(x: rect.maxX - t, y: 0))
            p.addLine(to: CGPoint(x: rect.maxX,     y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.maxY))
            p.addLine(to: CGPoint(x: t,             y: rect.maxY))
            p.addLine(to: CGPoint(x: 0,             y: rect.midY))
        } else if continuesLeft {
            p.move(to:    CGPoint(x: t,         y: 0))
            p.addLine(to: CGPoint(x: rect.maxX, y: 0))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: t,         y: rect.maxY))
            p.addLine(to: CGPoint(x: 0,         y: rect.midY))
        } else {
            p.move(to:    CGPoint(x: 0,             y: 0))
            p.addLine(to: CGPoint(x: rect.maxX - t, y: 0))
            p.addLine(to: CGPoint(x: rect.maxX,     y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.maxY))
            p.addLine(to: CGPoint(x: 0,             y: rect.maxY))
        }
        p.closeSubpath()
        return p
    }
}

private struct DayPreviewTimedRow: View {
    let event: CalEvent

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(Color(hex: event.effectiveColor))
                .frame(width: 7, height: 7)
            Text(timeString)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .leading)
            EventLabel(event: event)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    private var timeString: String {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: event.startDate)
    }
}

// MARK: – Event Bar

private struct EventBar: View {
    let event: CalEvent
    @AppStorage("dimPastEvents") private var dimPast = false

    private var isPast: Bool { event.endDate < .now }

    var body: some View {
        HStack(spacing: 3) {
            // A birthday carries the cake icon, which is colour enough; the dot
            // next to it only ate the name on a phone-width cell.
            if !event.isBirthday {
                EventDot(color: Color(hex: event.effectiveColor), size: 5)
            }
            EventLabel(event: event)
                .font(.system(size: eventBarFontSize, weight: .medium))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .eventTile(Color(hex: event.effectiveColor))
        .opacity(dimPast && isPast ? 0.5 : 1.0)
    }
}
