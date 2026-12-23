import CalculatorEngine
import Foundation
import Testing

@testable import Tinycast

@MainActor
@Suite("Calculator")
struct CalculatorSuite {
    private let now = Date(timeIntervalSince1970: 1_783_729_080)
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }

    @Test(arguments: [
        (#"uppercase "a,b""#, "A,B"),
        ("1pm et in london, tokyo, sydney", "London 18:00, Tokyo 02:00, Sydney 03:00"),
        ("1000+250", "1250")
    ])
    func historyRetainsTheOriginalAnswerAndCopyText(_ query: String, _ copyText: String) throws {
        let directory = try ScratchDirectory()
        let file = directory.url.appending(path: "history.json")
        let history = CalculatorHistoryStore(fileURL: file)
        let answer = try #require(CalcEngine.evaluate(query, now: now, calendar: calendar))
        let entry = try #require(history.record(answer))
        #expect(history.record(answer) == entry)
        let reopened = CalculatorHistoryStore(fileURL: file)
        #expect(reopened.entries == [entry])
        #expect(answer.payload == .value(display: entry.result, copyText: copyText))
        #expect(entry.copyText == copyText)
        #expect(reopened.search(copyText) == [entry])
    }

    @Test(arguments: [false, true])
    func olderHistoryAndBackupsStillCopyUngroupedNumbers(_ backup: Bool) throws {
        let date = backup ? #""2026-07-24T00:18:00Z""# : "0"
        let decoder = backup ? BackupBundle.decoder : JSONDecoder()
        let json = """
            [{"id":"\(UUID())","createdAt":\(date),"expression":"1000+250","result":"1,250"}]
            """
        let entries = try decoder.decode([CalcHistoryEntry].self, from: Data(json.utf8))
        #expect(entries.first?.copyText == "1250")
    }

    @Test(arguments: [
        ("now to unix ms", 2), ("time in tokyo", 60), ("today", 86_400),
        ("day of year", 86_400), ("(today - 1.1.2026 + 3) / 2", 86_400)
    ])
    func repeatedCalendarQueriesUseTheNewInstant(_ query: String, _ seconds: Int) throws {
        let later = now.addingTimeInterval(TimeInterval(seconds))
        let first = try #require(
            CalcMemo.evaluate(query, rates: .init(), format: .english, now: now, calendar: calendar))
        let second = try #require(
            CalcMemo.evaluate(query, rates: .init(), format: .english, now: later, calendar: calendar))
        #expect(first.payload != second.payload)
        #expect(second == CalcEngine.evaluate(query, now: later, calendar: calendar))
    }

    @Test func changingTheTimeZoneUpdatesTheLocalClock() throws {
        var shifted = calendar
        shifted.timeZone = try #require(TimeZone(secondsFromGMT: 3600))
        let first = try #require(
            CalcMemo.evaluate("time", rates: .init(), format: .english, now: now, calendar: calendar))
        let second = try #require(
            CalcMemo.evaluate("time", rates: .init(), format: .english, now: now, calendar: shifted))
        #expect(first.payload != second.payload)
    }

    @Test func arithmeticReusesTheAnswerWithoutReadingTheClockAgain() throws {
        let first = try #require(CalcMemo.evaluate("1000+250", rates: .init(), format: .english, now: now))
        var readClock = false
        func clock() -> Date {
            readClock = true
            return now.addingTimeInterval(2)
        }
        let second = CalcMemo.evaluate("1000+250", rates: .init(), format: .english, now: clock())
        #expect(second == first)
        #expect(!readClock)
    }
}
