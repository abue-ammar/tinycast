import Foundation

nonisolated extension ExtensionWire.PowerSchedule {
    var isValid: Bool {
        (1...7).contains(weekdays.count) && (0..<1440).contains(startMinute) && (0..<1440).contains(endMinute)
            && startMinute != endMinute && Set(weekdays).count == weekdays.count
    }

    func window(at time: Date, calendar: Calendar) -> (end: Date?, next: Date?) {
        guard isValid, !isPaused else { return (nil, nil) }
        let today = calendar.startOfDay(for: time)
        let days = ExtensionWire.Weekday.allCases
        var end: Date?
        var next: Date?
        for offset in -1...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let weekday = calendar.component(.weekday, from: day) - 1
            guard days.indices.contains(weekday), weekdays.contains(days[weekday]) else { continue }
            let overnight = endMinute < startMinute
            guard let endDay = calendar.date(byAdding: .day, value: overnight ? 1 : 0, to: day),
                let start = boundary(startMinute, on: day, repeated: .first, calendar: calendar),
                let finish = boundary(endMinute, on: endDay, repeated: .last, calendar: calendar),
                start < finish
            else { continue }
            if start > time {
                return (end, min(next ?? start, start))
            }
            if time < finish {
                end = max(end ?? finish, finish)
                next = min(next ?? finish, finish)
            }
        }
        return (end, next)
    }

    private func boundary(
        _ minute: Int, on day: Date, repeated: Calendar.RepeatedTimePolicy, calendar: Calendar
    ) -> Date? {
        calendar.date(
            bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day,
            matchingPolicy: .nextTime, repeatedTimePolicy: repeated
        ).flatMap { calendar.isDate($0, inSameDayAs: day) ? $0 : nil }
    }
}
