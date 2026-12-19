import Foundation
import Observation
import Testing

@testable import Tinycast

extension AISuite {
    @Suite("Plan Usage")
    struct PlanUsageTests {
        private let now = Date(timeIntervalSince1970: 1_795_500_000)
        private let english = Locale(identifier: "en_US")

        @Test func claudeReadsPlanWindowsAndFractionalResetTimestamps() throws {
            let payload = """
                {"subscription_type":"pro","rate_limits_available":true,"rate_limits":{\
                "five_hour":{"utilization":45,"resets_at":"2026-11-24T23:00:00.179639+00:00"},\
                "seven_day":{"utilization":75.5,"resets_at":"2026-11-25T08:00:00+00:00"},\
                "seven_day_oauth_apps":null,"seven_day_opus":null,"seven_day_sonnet":null}}
                """
            let output = #"{"type":"system","subtype":"init"}"# + "\n" + Self.claudeReply(payload)
            let usage = try #require(Self.usage(in: PlanUsage.claude(output)))
            #expect(usage.plan == "Pro")
            #expect(usage.windows.map(\.id) == ["five_hour", "seven_day"])
            #expect(usage.windows.map(\.title) == ["5-hour", "Weekly"])
            let weekly = try #require(usage.window(id: "seven_day"))
            #expect(weekly.usedPercent == 75.5)
            let short = try #require(usage.window(id: "five_hour"))
            let reset = try #require(short.resetsAt)
            #expect(abs(reset.timeIntervalSince1970 - 1_795_561_200) < 1)
            #expect(short.duration == PlanUsage.fiveHours)
            #expect(usage.resetCredit == nil)
        }

        @Test func claudeReportsUnavailableLimits() {
            let output = Self.claudeReply(#"{"rate_limits_available":false,"rate_limits":null}"#)
            #expect(PlanUsage.claude(output) == .unavailable)
        }

        @Test(arguments: [
            #"{"type":"control_response","response":{"subtype":"error","request_id":"tinycast-usage","error":"nope"}}"#
                + "\n",
            "",
            claudeReply(#"{"rate_limits_available":true}"#, id: "someone-else"),
            claudeReply(#"{"rate_limits_available":true,"rate_limits":{}}"#)
        ])
        func claudeFailsWithoutUsableLimits(_ output: String) {
            #expect(PlanUsage.claude(output) == .failed)
        }

        @Test func claudePrefersScopedModelLimitsAndIgnoresIncompleteOnes() throws {
            let payload = """
                {"rate_limits_available":true,"rate_limits":{\
                "seven_day":{"utilization":10},\
                "model_scoped":[{"display_name":"Opus","utilization":30},\
                {"display_name":" ","utilization":5},{"display_name":"Fable"}],\
                "seven_day_opus":{"utilization":99},"seven_day_sonnet":{"utilization":20}}}
                """
            let usage = try #require(Self.usage(in: PlanUsage.claude(Self.claudeReply(payload))))
            #expect(usage.windows.map(\.title) == ["Weekly", "Opus weekly", "Sonnet weekly"])
            let opus = try #require(usage.window(id: "model:opus"))
            #expect(opus.usedPercent == 30)
            #expect(usage.plan == nil)
        }

        private static let claudeAnswer = claudeReply(#"{"rate_limits_available":true}"#)

        @Test(arguments: [
            (String(claudeAnswer.dropLast(10)), false), (claudeAnswer, true),
            (#"{"type":"system"}"# + "\n", false)
        ])
        func claudeWaitsForItsCompleteReply(_ output: String, _ answered: Bool) {
            #expect(PlanUsage.claudeAnswered(output) == answered)
        }

        @Test func codexReadsPlanWindowsAndResetCredit() throws {
            let limit = """
                {"limitId":"codex","limitName":null,"planType":"plus",\
                "primary":{"usedPercent":66,"windowDurationMins":300,"resetsAt":1795558348},\
                "secondary":{"usedPercent":55,"windowDurationMins":10080,"resetsAt":1795814198}}
                """
            let response = try jsonObject(
                """
                {"rateLimits":\(limit),"rateLimitsByLimitId":{"codex":\(limit)},\
                "rateLimitResetCredits":{"availableCount":2,"credits":[
                {"id":"credit-a","status":"available","resetType":"codexRateLimits"}]}}
                """)
            let usage = try #require(PlanUsage(codex: response))
            #expect(usage.plan == "Plus")
            #expect(usage.windows.map(\.title) == ["5-hour", "Weekly"])
            #expect(usage.windows.map(\.usedPercent) == [66, 55])
            let weekly = try #require(usage.windows.dropFirst().first)
            #expect(weekly.resetsAt == Date(timeIntervalSince1970: 1_795_814_198))
            #expect(weekly.duration == PlanUsage.week)
            #expect(usage.resetCredit == PlanUsage.ResetCredit(id: "credit-a", availableCount: 2))
        }

        @Test func codexCannotChooseACreditFromTheCountAlone() throws {
            let response = try jsonObject(#"{"rateLimitResetCredits":{"availableCount":2,"credits":null}}"#)
            #expect(PlanUsage.availableResetCredit(in: response) == nil)
        }

        @Test(arguments: [
            (nil as String?, "credit-a" as String?), ("credit-b", "credit-b"),
            ("spent", nil), ("unknown", nil), ("other-account", nil)
        ])
        func codexChoosesOnlyAnAvailableCreditOfTheRightType(_ matching: String?, _ expected: String?) throws
        {
            let response = try jsonObject(
                """
                {"rateLimitResetCredits":{"availableCount":2,"credits":[
                {"id":"spent","status":"redeemed","resetType":"codexRateLimits"},
                {"id":"unknown","status":"available","resetType":"unknown"},
                {"id":"credit-a","status":"available","resetType":"codexRateLimits"},
                {"id":"credit-b","status":"available","resetType":"codexRateLimits"}]}}
                """)
            #expect(PlanUsage.availableResetCredit(in: response, matching: matching)?.id == expected)
        }

        @Test(arguments: [
            (
                """
                {"rateLimitsByLimitId":{
                "spark":{"limitName":"Spark","primary":{"usedPercent":5,"windowDurationMins":1440}},
                "codex":{"primary":{"usedPercent":1,"windowDurationMins":90},"secondary":{"usedPercent":2}}}}
                """, ["90-minute", "Secondary window", "Spark · 1-day"]
            ),
            (#"{"rateLimits":{"primary":{"usedPercent":12}}}"#, ["Primary window"])
        ])
        func codexNamesGeneralAndSpecificWindows(_ payload: String, _ titles: [String]) throws {
            let response = try jsonObject(payload)
            let usage = try #require(PlanUsage(codex: response))
            #expect(usage.windows.map(\.title) == titles)
        }

        @Test func codexWithoutWindowsHasNoUsage() throws {
            let response = try jsonObject("{}")
            #expect(PlanUsage(codex: response) == nil)
        }

        @Test(arguments: [(79.9, PlanUsage.Level.normal), (80.0, .high), (95.0, .critical)])
        func windowLevelsStartAtTheirThresholds(_ used: Double, _ level: PlanUsage.Level) {
            #expect(window(used).level == level)
        }

        @Test func windowClampsAnOvershoot() {
            #expect(window(140).usedPercent == 100)
        }

        @Test func aNegativeReadingHasZeroFraction() {
            #expect(window(-3).fraction == 0)
        }

        @Test func exhaustionProjectsFromElapsedTimeAndPace() throws {
            let week = PlanUsage.week
            let ahead = window(60, resetsIn: week * 0.6)
            let elapsed = try #require(ahead.elapsedFraction(at: now))
            let exhaustion = try #require(ahead.exhaustion(at: now))
            #expect(abs(elapsed - 0.4) < 0.000_1)
            #expect(abs(exhaustion.timeIntervalSince(now) - week * 0.4 * 40 / 60) < 1)
        }

        @Test(arguments: [(20.0, 0.5), (5.0, 0.95), (100.0, 0.5)])
        func exhaustionOmitsWindowsThatLastOrCannotBeProjected(_ used: Double, _ remaining: Double) {
            #expect(window(used, resetsIn: PlanUsage.week * remaining).exhaustion(at: now) == nil)
        }

        @Test(arguments: [(nil as Double?, 60.0 as Double?), (PlanUsage.week, nil)])
        func elapsedTimeNeedsBothTheSpanAndReset(_ duration: Double?, _ resetsIn: Double?) {
            #expect(window(50, duration: duration, resetsIn: resetsIn).elapsedFraction(at: now) == nil)
        }

        @Test func aWindowPinRoundTripsThroughPreferences() {
            let pinned = PlanUsagePin.window(.chatGPT, id: "codex/primary")
            #expect(PlanUsagePin(rawValue: pinned.rawValue) == pinned)
            #expect(PlanUsagePin.automatic.rawValue == nil)
        }

        @Test(arguments: [nil, "gemini:x"] as [String?])
        func missingOrUnknownPreferencesUseAutomaticPin(_ rawValue: String?) {
            #expect(PlanUsagePin(rawValue: rawValue) == .automatic)
        }

        @Test(arguments: [
            (PlanUsagePin.automatic, "b", PlanUsagePin.automatic),
            (.window(.claude, id: "a"), "a", .window(.claude, id: "a")),
            (.window(.chatGPT, id: "missing"), "b", .automatic)
        ])
        func effectivePinFallsBackToTheFirstFullestWindow(
            _ pin: PlanUsagePin, _ windowID: String, _ effective: PlanUsagePin
        ) throws {
            let readings = [
                PlanUsage.Provider.claude: usage(window(40, id: "a"), window(70, id: "b")),
                .chatGPT: usage(window(70, id: "c"))
            ]
            let target = try #require(pin.target(in: readings))
            #expect(target.provider == .claude)
            #expect(target.window.id == windowID)
            #expect(pin.effective(in: readings) == effective)
        }

        @Test func automaticPinHasNoTargetBeforeReadingsArrive() {
            #expect(PlanUsagePin.automatic.target(in: [:]) == nil)
        }

        @Test(arguments: [
            (nil as Double?, 97.0), (81.0, 90.0), (88.0, 60.0), (40.0, 2.0)
        ])
        func alertsRequireAThresholdCrossingOrLargeReset(_ previous: Double?, _ current: Double) {
            let old = previous.map { usage(window($0)) }
            #expect(PlanUsageAlertPolicy.alert(for: .claude, from: old, to: usage(window(current))) == nil)
        }

        @Test func anAlertComparesOnlyTheSameWindow() {
            let old = usage(window(70, id: "a"))
            let new = usage(window(90, id: "b"))
            #expect(PlanUsageAlertPolicy.alert(for: .claude, from: old, to: new) == nil)
        }

        @Test func crossingIntoHighUsageNamesTheWindowAndPercentage() throws {
            let alert = try #require(
                PlanUsageAlertPolicy.alert(for: .claude, from: usage(window(70)), to: usage(window(81))))
            #expect(alert.kind == .reached(.high))
            #expect(alert.message == "Claude w limit at 81%")
        }

        @Test func simultaneousCrossingsReportTheMostSevere() throws {
            let old = usage(window(70, id: "a"), window(90, id: "b"))
            let new = usage(window(85, id: "a"), window(96, id: "b"))
            let alert = try #require(PlanUsageAlertPolicy.alert(for: .chatGPT, from: old, to: new))
            #expect(alert.kind == .reached(.critical))
        }

        @Test func aNearlySpentWindowEmptyingReportsAReset() throws {
            let alert = try #require(
                PlanUsageAlertPolicy.alert(for: .chatGPT, from: usage(window(88)), to: usage(window(4))))
            #expect(alert.kind == .reset)
            #expect(alert.message == "ChatGPT w limit reset")
        }

        @MainActor
        @Test(.timeLimit(.minutes(1)))
        func overlappingPollsAndTurnsPublishOnlyTheNewestRead() async throws {
            let monitor = PlanUsageMonitor()
            let provider = PlanUsage.Provider.chatGPT
            let reads = AsyncStream<AsyncStream<PlanUsage.Reading>.Continuation>.makeStream()
            var requests = reads.stream.makeAsyncIterator()
            var publications: [PlanUsage] = []
            var readCount = 0
            monitor.providers = { [provider] }
            monitor.reader = { _ in
                readCount += 1
                let response = AsyncStream<PlanUsage.Reading>.makeStream()
                reads.continuation.yield(response.continuation)
                var replies = response.stream.makeAsyncIterator()
                return await replies.next() ?? .failed
            }
            monitor.onChange = { _, _, usage in publications.append(usage) }
            monitor.start()
            defer {
                monitor.stop()
                reads.continuation.finish()
            }

            let turnStarted = ContinuousClock.now
            let stale = usage(window(97))
            let turn = usage(window(4))
            monitor.refresh(provider)
            let first = try #require(await requests.next())
            monitor.apply(turn, for: provider, startedAt: .now)
            first.yield(.usage(stale))
            for await refreshing in Observations({ monitor.entries[provider]?.isRefreshing })
            where refreshing == false {
                break
            }
            #expect(publications == [turn])

            monitor.refresh(provider, force: true)
            let second = try #require(await requests.next())
            monitor.refresh(provider, force: true)
            monitor.refresh(provider, force: true)
            second.yield(.usage(stale))
            let followUp = try #require(await requests.next())
            #expect(readCount == 3)
            #expect(publications == [turn])

            let refreshed = usage(window(12))
            followUp.yield(.usage(refreshed))
            for await refreshing in Observations({ monitor.entries[provider]?.isRefreshing })
            where refreshing == false {
                break
            }
            monitor.apply(stale, for: provider, startedAt: turnStarted)
            #expect(publications == [turn, refreshed])
        }

        @Test(arguments: [
            (60.0, false, nil as PlanUsageEntry.Note?), (16 * 60.0, false, .updated(ago: 16 * 60)),
            (60.0, true, .refreshFailed)
        ])
        func usageNoteExplainsStaleOrFailedReadings(
            _ age: TimeInterval, _ failed: Bool, _ note: PlanUsageEntry.Note?
        ) {
            var entry = PlanUsageEntry(usage: usage(window(10)), updatedAt: now.addingTimeInterval(-age))
            entry.failed = failed
            #expect(entry.note(at: now) == note)
        }

        @Test func anInitialFailureHasNoUsageNote() {
            #expect(PlanUsageEntry(failed: true).note(at: now) == nil)
        }

        private static let durations: [(TimeInterval, String)] = [
            (3 * 86_400 + 3_700, "3d 1h"), (2 * 3_600 + 14 * 60, "2h 14m"), (20, "1m")
        ]

        @Test(arguments: durations)
        func durationFormatsAsDaysHoursOrMinutes(_ seconds: TimeInterval, _ expected: String) {
            #expect(PlanUsageFormat.duration(seconds, locale: english) == expected)
        }

        @Test func percentageRoundsToWholeNumbers() {
            #expect(PlanUsageFormat.percent(45.4, locale: english) == "45%")
        }

        @Test(arguments: [(3_600.0, "7:00 AM"), (3 * 86_400.0, "Fri 6:00 AM"), (20 * 86_400.0, "Dec 14")])
        func resetDateAddsTheDayOnlyWhenNeeded(_ seconds: TimeInterval, _ expected: String) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            let label = PlanUsageFormat.resetTime(
                now.addingTimeInterval(seconds), now: now, calendar: calendar, locale: english)
            #expect(label.replacingOccurrences(of: "\u{202F}", with: " ") == expected)
        }

        private static func claudeReply(_ payload: String, id: String = PlanUsage.claudeRequestID) -> String {
            #"{"type":"control_response","response":{"subtype":"success","request_id":"\#(id)","response":\#(payload)}}"#
                + "\n"
        }

        private static func usage(in reading: PlanUsage.Reading) -> PlanUsage? {
            if case .usage(let usage) = reading { usage } else { nil }
        }

        private func jsonObject(_ json: String) throws -> [String: JSONValue] {
            try #require(JSONValue(data: Data(json.utf8))?.objectValue)
        }

        private func window(
            _ used: Double, id: String = "w", duration: TimeInterval? = PlanUsage.week,
            resetsIn: TimeInterval? = nil
        ) -> PlanUsage.Window {
            PlanUsage.Window(
                id: id, title: id, usedPercent: used, duration: duration,
                resetsAt: resetsIn.map { now.addingTimeInterval($0) })
        }

        private func usage(_ windows: PlanUsage.Window...) -> PlanUsage {
            PlanUsage(plan: nil, windows: windows, resetCredit: nil)
        }
    }
}
