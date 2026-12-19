import Foundation
import Testing

@testable import Tinycast

extension WidgetsSuite {
    @Suite("Flight")
    struct FlightTests {
        private let now = Date(timeIntervalSince1970: 1_797_379_200)
        private let locale = Locale(identifier: "en_GB")

        @Test(arguments: [
            (" ba 282 ", "BA282"), ("6e1", "6E1"), ("BAW282", "BAW282"), ("BA1234a", "BA1234A"),
            ("abc1234z", "ABC1234Z"), ("123", "123"), ("A9 1", "A91")
        ])
        func nearestFlightUsesOneCanonicalPath(_ input: String, _ expected: String) throws {
            let number = try #require(FlightNumber(rawValue: input))
            #expect(number.rawValue == expected)
            #expect(
                FlightService.url(for: number)?.absoluteString
                    == "https://tinycast.dev/api/v1/flights/\(expected)")
        }

        @Test(arguments: [
            "", "   ", "A1", "BA", "BAA", "BA-1", "BA12345", "BAW1AB", "AB2?date=x", "ß1", "BA١"
        ])
        func invalidNumbersCannotBecomeRequests(_ input: String) {
            #expect(FlightNumber(rawValue: input) == nil)
        }

        @MainActor @Test func layoutAndNumberHaveIndependentStorageAndSyncScopes() throws {
            let scratch = try ScratchDefaults("flight-widget")
            let settings = AppSettings(defaults: scratch.defaults, domain: scratch.name)
            let binding = SettingsFileBinding(.widgetFlight, settings, \.widgetFlight)
            #expect(binding.read() == .null)
            #expect(binding.write(.string("ba 282")).isEmpty)
            #expect(binding.write(.string("bad")) == [.invalidValue(.widgetFlight)])
            #expect(binding.read() == .string("BA282"))
            settings.widgetLayout.add(.flightTracker)
            let reopened = AppSettings(defaults: scratch.defaults, domain: scratch.name)
            #expect(reopened.widgetFlight?.rawValue == "BA282")
            #expect(reopened.widgetLayout.visible.map(\.kind) == [.flightTracker])
            #expect(WidgetLayout(settingsJSON: reopened.widgetLayout.settingsJSON) == settings.widgetLayout)
            #expect(SyncSettingScope.category(of: .widgetFlight) == nil)
            #expect(SyncSettingScope.category(of: .widgetLayout) == .windowMode)
            #expect(binding.write(.null).isEmpty)
            #expect(scratch.defaults.string(forKey: AppSettingsKey.widgetFlight.rawValue) == nil)
            scratch.defaults.set("bad", forKey: AppSettingsKey.widgetFlight.rawValue)
            #expect(AppSettings(defaults: scratch.defaults, domain: scratch.name).widgetFlight == nil)
        }

        private func decode(
            _ json: String, status: Int = 200, retry: String? = nil
        ) throws -> FlightService.Result {
            let url = try #require(URL(string: "https://example.invalid"))
            let response = try #require(
                HTTPURLResponse(
                    url: url, statusCode: status, httpVersion: nil,
                    headerFields: retry.map { ["Retry-After": $0] }))
            return try FlightService.decode(Data(json.utf8), response: response)
        }

        @Test func foundRouteUsesAirportClocksAndRevisedTimes() throws {
            let result = try decode(
                """
                {
                  "status":"found", "route":{
                    "designator":"BA282", "status":"inFlight",
                    "origin":{"iata":"LAX","icao":"KLAX","timeZone":"America/Los_Angeles","gate":"154"},
                    "destination":{"icao":"EGLL","timeZone":"Europe/London","terminal":"5"},
                    "scheduledDeparture":"2026-12-15T23:30:00Z","revisedDeparture":"2026-12-15T23:45:00Z",
                    "scheduledArrival":"2026-12-16T10:00:00Z","revisedArrival":"2026-12-16T10:15:00Z",
                    "aircraft":{"model":"Boeing 777-300","registration":"G-TEST"},
                    "retrievedAt":"2026-12-16T02:00:00.123Z","distanceKm":8780.65,"futureField":true
                  }
                }
                """)
            let route = try #require(result.route)
            let departure = try #require(route.departure)
            let arrival = try #require(route.arrival)
            let middle = departure.addingTimeInterval(18900)
            #expect(route.phase == .inFlight)
            #expect(route.duration == 37800)
            #expect(route.delay == 900)
            #expect(route.progress(at: middle) == 0.5)
            #expect(route.progress(at: departure.addingTimeInterval(-1)) == 0)
            #expect(route.progress(at: arrival.addingTimeInterval(60)) == 1)
            #expect(route.aircraft?.registration == "G-TEST")
            #expect(route.distanceKm == 8780.65)
            #expect(route.retrievedAt != nil)
            var calendar = Calendar(identifier: .gregorian)
            calendar.locale = locale
            let number = try #require(FlightNumber(rawValue: "BA282"))
            let summary = FlightSummary(
                route: route, number: number, now: middle, calendar: calendar, locale: locale)
            #expect(summary.origin == "LAX")
            #expect(summary.destination == "EGLL")
            #expect(summary.location == "Terminal 5")
            #expect(summary.departure?.contains("15:45") == true)
            #expect(summary.arrival?.contains("10:15") == true)
            #expect(summary.remaining != nil)
            #expect(route.destination.timestamp(arrival, calendar: calendar).contains("10:15"))
            #expect(FlightPath(route: route, at: middle) == nil)
        }

        @Test func unknownPhasesAndAbsentDetailsKeepTheRoute() throws {
            let result = try decode(
                """
                {"status":"found","route":{"status":"diverted","origin":{"iata":"","icao":"KLAX"},
                  "destination":{"iata":"LHR"}}}
                """)
            let route = try #require(result.route)
            #expect(route.phase == .unknown)
            #expect(route.origin.code == "KLAX")
            #expect(route.arrival == nil)
            #expect(route.progress(at: now) == nil)
            #expect(route.delay == nil)
        }

        @Test func onlyAConfirmedMissIsNegative() throws {
            let miss = try decode(#"{"status":"not-found"}"#)
            guard case .notFound = miss else {
                Issue.record("Expected a confirmed miss")
                return
            }
            let unavailable = try decode(#"{"status":"unavailable"}"#)
            guard case .unavailable = unavailable else {
                Issue.record("Unexpected lookup result")
                return
            }
            let invalid = try decode(
                """
                {"status":"found","route":{"origin":{"iata":"LAX"},"destination":{"iata":"LAX"}}}
                """)
            guard case .unavailable = invalid else {
                Issue.record("Invalid route accepted")
                return
            }
            #expect(throws: DecodingError.self) { try decode(#"{"status":"found"}"#) }
            #expect(throws: DecodingError.self) { try decode("malformed") }
        }

        @Test(arguments: [400, 405, 502, 504])
        func errorsNeverCreateMisses(_ status: Int) throws {
            let result = try decode(#"{"status":"not-found"}"#, status: status)
            guard case .unavailable = result else {
                Issue.record("Unexpected HTTP result")
                return
            }
        }

        private func route(_ phase: FlightRoute.Phase) -> FlightRoute {
            FlightRoute(
                status: phase.rawValue,
                origin: .init(
                    iata: "AAA", terminal: "4", gate: "B9", location: .init(latitude: 0, longitude: 170)),
                destination: .init(iata: "BBB", terminal: "5", location: .init(latitude: 0, longitude: -170)),
                scheduledDeparture: now.addingTimeInterval(-4200),
                revisedDeparture: now.addingTimeInterval(-3600),
                scheduledArrival: now.addingTimeInterval(2400), revisedArrival: now.addingTimeInterval(3600))
        }

        @Test(arguments: [
            FlightRoute.Phase.scheduled, .boarding, .gateClosed, .delayed, .inFlight, .landed, .cancelled,
            .unknown
        ])
        func phasesChooseTheirOwnAirportAndDelay(_ phase: FlightRoute.Phase) throws {
            let number = try #require(FlightNumber(rawValue: "BA282"))
            let route = route(phase)
            let summary = FlightSummary(
                route: route, number: number, now: now, calendar: .current, locale: locale)
            let snapshot = FlightTracker.Snapshot(number: number, result: .found(route), now: now)
            #expect(snapshot.updateInterval(showingDetails: false) == .seconds(30))
            #expect(
                snapshot.updateInterval(showingDetails: true) == (phase == .inFlight ? .seconds(60) : nil))
            #expect(summary.number == "BA282")
            #expect(
                summary.location
                    == (phase == .inFlight || phase == .landed ? "Terminal 5" : "Gate B9 · Terminal 4"))
            #expect(summary.progress == (phase == .inFlight ? 0.5 : nil))
            #expect((summary.remaining != nil) == (phase == .inFlight))
            switch phase {
            case .landed: #expect(route.delay == 1200)
            case .inFlight, .delayed: #expect(route.delay == 600)
            default: #expect(route.delay == nil)
            }
            if phase == .gateClosed { #expect(summary.status == "Gate B9 closed") }
            if phase == .cancelled { #expect(summary.detail == "Check airline") }
        }

        @Test func landingTimeRequiresARevisedArrival() throws {
            let number = try #require(FlightNumber(rawValue: "BA282"))
            var flight = route(.landed)
            flight.revisedArrival = now
            let landed = FlightSummary(
                route: flight, number: number, now: now, calendar: .init(identifier: .gregorian),
                locale: locale)
            #expect(landed.status.hasPrefix("Landed "))
            #expect(landed.extra == "Terminal 5")
            flight.revisedArrival = nil
            let scheduledOnly = FlightSummary(
                route: flight, number: number, now: now, calendar: .init(identifier: .gregorian),
                locale: locale)
            #expect(scheduledOnly.status == "Landed")
            #expect(scheduledOnly.detail == "Terminal 5")
        }

        @Test func invalidIntervalsAndEarlyArrivalsDoNotInventProgressOrDelays() {
            var flight = route(.inFlight)
            flight.revisedArrival = flight.departure
            #expect(flight.progress(at: now) == nil)
            flight.revisedDeparture = flight.scheduledDeparture?.addingTimeInterval(59)
            #expect(flight.delay == nil)
            flight.revisedArrival = nil
            #expect(flight.arrival == flight.scheduledArrival)
            var landed = route(.landed)
            landed.revisedArrival = now
            #expect(landed.delay == nil)
            landed.revisedArrival = nil
            #expect(landed.delay == 600)
        }

        @Test func pacificRouteTakesTheShortArcAndPrefersReportedPosition() throws {
            var flight = route(.inFlight)
            let estimated = try #require(FlightPath(route: flight, at: now))
            let plane = try #require(estimated.plane)
            #expect(estimated.estimated)
            #expect(abs(abs(plane.longitude) - 180) < 0.001)
            #expect(abs(estimated.heading - 90) < 0.001)
            flight.position = .init(latitude: 7, longitude: -175, trackDegrees: 0)
            let actual = try #require(FlightPath(route: flight, at: now))
            #expect(!actual.estimated)
            #expect(actual.plane?.latitude == 7)
            #expect(actual.heading == 0)
            flight.position = .init(latitude: 91, longitude: -175)
            #expect(FlightPath(route: flight, at: now)?.estimated == true)
            #expect(FlightPath(route: route(.landed), at: now)?.plane == nil)
        }

        @MainActor @Test func foundEntriesAdvanceTheClockWithoutExtendingTheFiveMinuteCache() async throws {
            let tracker = FlightTracker()
            let number = try #require(FlightNumber(rawValue: "BA282"))
            let other = try #require(FlightNumber(rawValue: "6E1"))
            var time = now
            var calls: [FlightNumber] = []
            func check(_ code: FlightNumber, after elapsed: TimeInterval) async {
                time = now.addingTimeInterval(elapsed)
                await tracker.update(code, isCurrent: { true }, now: { time }) { request in
                    calls.append(request)
                    return .found(route(.inFlight))
                }
            }
            await check(number, after: 0)
            await check(number, after: 30)
            #expect(tracker.snapshot?.now == now.addingTimeInterval(30))
            await check(other, after: 60)
            await check(number, after: 299)
            #expect(calls == [number, other])
            #expect(tracker.snapshot?.number == number)
            await check(number, after: 300)
            #expect(calls == [number, other, number])
            tracker.refresh(number)
            await check(number, after: 301)
            #expect(calls == [number, other, number, number])
        }

        @MainActor @Test func theOldestLookupLeavesWhenTheCacheIsFull() async throws {
            let tracker = FlightTracker()
            for index in 1...129 {
                let number = try #require(FlightNumber(rawValue: "BA\(index)"))
                await tracker.update(number, isCurrent: { true }, now: { now }) { _ in .notFound }
            }
            let retained = try #require(FlightNumber(rawValue: "BA2"))
            await tracker.update(retained, isCurrent: { true }, now: { now }) { _ in
                Issue.record("The second lookup should still be cached")
                return .unavailable
            }
            let first = try #require(FlightNumber(rawValue: "BA1"))
            await tracker.update(first, isCurrent: { true }, now: { now }) { _ in .found(route(.landed)) }
            #expect(tracker.snapshot?.result.route?.phase == .landed)
        }

        @MainActor @Test func missesLastOneDayButTransportFailuresCanRetry() async throws {
            let tracker = FlightTracker()
            let number = try #require(FlightNumber(rawValue: "BA282"))
            await tracker.update(number, isCurrent: { true }, now: { now }) { _ in .notFound }
            await tracker.update(number, isCurrent: { true }, now: { now.addingTimeInterval(86399) }) { _ in
                Issue.record("A confirmed miss should still be cached")
                return .unavailable
            }
            guard case .notFound = tracker.snapshot?.result else {
                Issue.record("Expected cached miss")
                return
            }
            let nextDay = now.addingTimeInterval(86400)
            await tracker.update(number, isCurrent: { true }, now: { nextDay }) { _ in
                throw URLError(.timedOut)
            }
            guard case .unavailable = tracker.snapshot?.result else {
                Issue.record("Expected timeout")
                return
            }
            await tracker.update(number, isCurrent: { true }, now: { nextDay }) { _ in .found(route(.landed))
            }
            #expect(tracker.snapshot?.result.route?.phase == .landed)
        }

        @MainActor @Test func retryAfterAlsoAppliesToManualRefreshAndChangingNumbers() async throws {
            let tracker = FlightTracker()
            let number = try #require(FlightNumber(rawValue: "BA282"))
            let other = try #require(FlightNumber(rawValue: "6E1"))
            let limit = try decode("", status: 429, retry: "83")
            await tracker.update(number, isCurrent: { true }, now: { now }) { _ in limit }
            tracker.refresh(number)
            for code in [number, other] {
                await tracker.update(code, isCurrent: { true }, now: { now.addingTimeInterval(82) }) { _ in
                    Issue.record("A rate limit applies across all numbers")
                    return .notFound
                }
                guard case .rateLimited(let remaining) = tracker.snapshot?.result else {
                    Issue.record("Missing rate limit")
                    return
                }
                #expect(remaining == 1)
            }
            await tracker.update(other, isCurrent: { true }, now: { now.addingTimeInterval(83) }) { _ in
                .found(route(.boarding))
            }
            #expect(tracker.snapshot?.result.route?.phase == .boarding)
        }

        @MainActor @Test func changedAndCancelledLookupsNeverPublishOrPopulateTheCache() async throws {
            let tracker = FlightTracker()
            let number = try #require(FlightNumber(rawValue: "BA282"))
            var current = true
            await tracker.update(number, isCurrent: { current }, now: { now }) { _ in
                current = false
                return .found(route(.scheduled))
            }
            #expect(tracker.snapshot == nil)
            let work = Task {
                await tracker.update(number, isCurrent: { true }, now: { now }) { _ in
                    withUnsafeCurrentTask { $0?.cancel() }
                    return .notFound
                }
            }
            await work.value
            #expect(tracker.snapshot == nil)
            #expect(!tracker.loading)
            await tracker.update(number, isCurrent: { true }, now: { now }) { _ in .found(route(.boarding)) }
            #expect(tracker.snapshot?.result.route?.phase == .boarding)
        }

        @MainActor @Test func aLateResponseCannotReplaceANewerRequest() async throws {
            let tracker = FlightTracker()
            let number = try #require(FlightNumber(rawValue: "BA282"))
            let other = try #require(FlightNumber(rawValue: "6E1"))
            await tracker.update(number, isCurrent: { true }, now: { now }) { _ in
                await tracker.update(other, isCurrent: { true }, now: { now }) { _ in .found(route(.delayed))
                }
                return .notFound
            }
            #expect(tracker.snapshot?.number == other)
            #expect(tracker.snapshot?.result.route?.phase == .delayed)
            #expect(!tracker.loading)
        }
    }
}
