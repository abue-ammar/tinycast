import Foundation
import Testing

@testable import Tinycast

@Suite("Support")
struct SupportTests {
    private let anchor = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private static let interval = SupportReminderSchedule.interval

    private static let reminderWaits: [(elapsed: TimeInterval, remaining: TimeInterval)] = [
        (0, interval), (interval / 2, interval / 2), (interval - 1, 1),
        (interval, 0), (interval * 10, 0), (-1, interval), (-interval * 10, interval)
    ]

    @Test(arguments: reminderWaits)
    func remainingWaitIsClampedToOneInterval(_ elapsed: TimeInterval, _ remaining: TimeInterval) {
        #expect(SupportReminderSchedule.wait(since: anchor, now: anchor + elapsed) == remaining)
    }

    @Test(arguments: [
        (2026, "2026-11-26T05:00:00Z"), (2027, "2027-11-25T05:00:00Z"),
        (2028, "2028-11-23T05:00:00Z"), (2030, "2030-11-28T05:00:00Z")
    ])
    func givingWeekStartsOnThanksgiving(_ year: Int, _ time: String) throws {
        let start = try Date(time, strategy: .iso8601)
        #expect(SupportReminderSchedule.givingWeek(in: year).start == start)
    }

    @Test func givingWeekEndsAfterGivingTuesdayOnTheWestCoast() throws {
        let end = try Date("2026-12-02T08:00:00Z", strategy: .iso8601)
        #expect(SupportReminderSchedule.givingWeek(in: 2026).end == end)
    }

    private enum Visit: Sendable {
        case inside, before, after

        func date(in week: DateInterval) -> Date {
            switch self {
            case .inside: week.start + 3600
            case .before: week.start - 1
            case .after: week.end + 1
            }
        }
    }

    private static let givingWeekVisits: [(lastAskedFromStart: TimeInterval, visit: Visit, due: Bool)] = [
        (-interval * 2, .inside, true), (-interval / 3, .inside, false),
        (60, .inside, false), (-interval * 2, .before, false), (-interval * 2, .after, false)
    ]

    @Test(arguments: givingWeekVisits)
    private func givingWeekAsksOnlyInsideTheWeekAndAfterEnoughTime(
        _ lastAskedFromStart: TimeInterval, _ visit: Visit, _ due: Bool
    ) {
        let week = SupportReminderSchedule.givingWeek(in: 2026)
        #expect(
            SupportReminderSchedule.isGivingWeekAskDue(
                since: week.start + lastAskedFromStart, now: visit.date(in: week)) == due)
    }
}
