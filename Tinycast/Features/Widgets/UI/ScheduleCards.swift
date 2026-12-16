import SwiftUI

struct WidgetColumns<Element: Identifiable, Content: View>: View {
    @Environment(\.metrics) private var metrics
    let items: ArraySlice<Element>
    let rows: Int
    @ViewBuilder let content: (Element) -> Content

    var body: some View {
        HStack(spacing: metrics.spacing.md) {
            let starts = stride(from: items.startIndex, to: items.endIndex, by: rows)
            ForEach(Array(starts), id: \.self) { start in
                if start > items.startIndex { Divider() }
                VStack(spacing: metrics.spacing.xxs) {
                    ForEach(items[start...].prefix(rows)) { item in
                        content(item)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(.plain)
    }
}

struct AgendaCard: View {
    @Environment(\.metrics) private var metrics
    @Environment(WidgetCoordinator.self) private var widgets

    var body: some View {
        let meetings = widgets.visible(widgets.agenda, for: .agenda)
        if meetings.isEmpty {
            WidgetPlaceholder(kind: .agenda, detail: widgets.agendaEmptyTitle)
        } else {
            let narrow = widgets.capacity(.agenda) == 1
            WidgetColumns(items: meetings, rows: 2) { meeting in
                Button {
                    widgets.showMeeting(meeting)
                } label: {
                    HStack(spacing: metrics.spacing.sm) {
                        CalendarBar(color: meeting.calendarColor)
                        if narrow {
                            VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                                timing(meeting)
                                Text(meeting.title).fontWeight(.medium)
                            }
                        } else {
                            timing(meeting)
                            Text(meeting.title)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .floatingTooltip(meeting.title, edge: .bottom)
            }
        }
    }

    private func timing(_ meeting: MeetingEvent) -> some View {
        let pill = UpcomingWindow.rowPill(
            for: meeting, now: widgets.now, calendar: .current, locale: .current)
        return HStack(spacing: metrics.spacing.xs) {
            Text(meeting.start, style: .time).monospacedDigit()
            if let pill {
                Text(pill.text).foregroundStyle(pill.isImminent ? .primary : .secondary)
            }
        }
        .font(metrics.typography.keyCap)
        .foregroundStyle(.secondary)
        .fixedSize()
    }
}

struct ClockCard: View {
    @Environment(\.metrics) private var metrics
    @Environment(WidgetCoordinator.self) private var widgets
    let active: Bool

    private struct City: Identifiable {
        let zone: TimeZone
        var id: String { zone.identifier }
    }

    var body: some View {
        if active {
            TimelineView(.everyMinute) { context in clocks(at: context.date) }
        } else {
            clocks(at: Date())
        }
    }

    private func clocks(at now: Date) -> some View {
        let cities = widgets.visible(widgets.layout.zones, for: .worldClocks)
            .compactMap { TimeZone(identifier: $0).map(City.init) }
        return WidgetColumns(items: cities[...], rows: 3) { city in
            let time = CalcTimeZone.clockString(now, zone: city.zone, calendar: .current)
            let name = CalcTimeZone.label(for: city.zone)
            let offset = CalcTimeZone.dayOffsetNote(
                .init(date: now, zone: .current), target: city.zone, calendar: .current)
            Button {
                widgets.copyTime(city.zone)
            } label: {
                HStack(spacing: metrics.spacing.xs) {
                    Text(name).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if offset?.isEmpty == false {
                        Text(now, format: Date.FormatStyle(timeZone: city.zone).weekday(.abbreviated))
                            .font(metrics.typography.compactKeyCap).foregroundStyle(.secondary)
                    }
                    Text(time).monospacedDigit().fontWeight(.medium).fixedSize()
                }
                .font(metrics.typography.rowTrailing)
                .contentShape(Rectangle())
            }
            .floatingTooltip(
                [name, time, offset].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
                edge: .bottom)
        }
    }
}

struct RecentItemsCard: View {
    @Environment(\.metrics) private var metrics
    @Environment(WidgetCoordinator.self) private var widgets
    let kind: LauncherWidget
    let span: Int

    var body: some View {
        if kind == .notes {
            let items = widgets.notes
            let folder = widgets.notesFolder
            if widgets.notesLoading {
                WidgetPlaceholder(kind: kind, detail: String(localized: "Loading…"))
            } else if widgets.notesFailed {
                WidgetPlaceholder(kind: kind, detail: String(localized: "Retry"))
            } else if items.isEmpty || widgets.layout.hideTitles {
                WidgetPlaceholder(
                    kind: kind,
                    detail: items.isEmpty ? String(localized: "No notes") : items.count.formatted())
            } else {
                WidgetColumns(items: widgets.visible(items, for: kind), rows: 2) { note in
                    Button {
                        widgets.showNote(note.id, in: folder)
                    } label: {
                        row(note.displayTitle, date: note.modifiedAt, replying: false)
                    }
                }
            }
        } else {
            let items = widgets.chats
            if items.isEmpty || widgets.layout.hideTitles {
                WidgetPlaceholder(
                    kind: kind,
                    detail: items.isEmpty ? String(localized: "No conversations") : items.count.formatted())
            } else {
                WidgetColumns(items: widgets.visible(items, for: kind), rows: 2) { chat in
                    Button {
                        widgets.showChat(chat.id)
                    } label: {
                        row(
                            chat.displayTitle, date: chat.updatedAt,
                            replying: widgets.replying.contains(chat.id))
                    }
                }
            }
        }
    }

    private func row(_ title: String, date: Date, replying: Bool) -> some View {
        HStack(spacing: metrics.spacing.sm) {
            SymbolImage(name: replying ? "ellipsis.bubble.fill" : kind.symbol, size: metrics.scaled(13))
                .foregroundStyle(kind == .notes ? Color.orange : Color.accentColor)
                .accessibilityLabel(replying ? String(localized: "Replying") : kind.title)
            Text(title)
            Spacer(minLength: 0)
            if [4, 8].contains(span) {
                Text(date, style: .relative)
                    .font(metrics.typography.keyCap).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .floatingTooltip(title, edge: .bottom)
    }
}
