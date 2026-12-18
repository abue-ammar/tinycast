import Foundation
import Testing

@testable import Tinycast

extension ExtensionsSuite.Scheduling {
    @MainActor
    @Suite("Refresh", .timeLimit(.minutes(1)))
    struct ExtensionRefreshSchedulerTests {
        @MainActor
        private final class Recorder {
            let waits = ControlledWaits()
            let cancellations = AsyncStream<Void>.makeStream()
            var tolerances: [Duration] = []
            var fired: [ExtensionCommandID] = []

            func wait(_ duration: Duration, tolerance: Duration) async throws {
                tolerances.append(tolerance)
                do {
                    try await waits.suspend(for: duration)
                } catch {
                    cancellations.continuation.yield()
                    throw error
                }
            }
        }

        private static let clock = ExtensionCommandID(extensionID: "hello", command: "clock")
        private static let hourly = ExtensionManifest.Interval(seconds: 3_600)
        private static let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        private let recorder = Recorder()
        private let scratch: ScratchDirectory
        private let snapshots: ExtensionSnapshotStore
        private let scheduler: ExtensionRefreshScheduler

        init() throws {
            scratch = try ScratchDirectory("extension-refresh-scheduler")
            snapshots = ExtensionSnapshotStore(
                fileURL: scratch.url.appending(path: "extension-snapshots.json"), readOnly: true)
            scheduler = ExtensionRefreshScheduler(
                snapshots: snapshots, now: { Self.now }, wait: recorder.wait,
                fire: { [recorder] in recorder.fired.append($0) })
        }

        @Test func aScheduleRepeatsWithATenthAsToleranceUntilRemoved() async throws {
            scheduler.schedule([Self.clock: .minimum])
            for _ in 0..<2 {
                let tick = try await recorder.waits.next()
                #expect(tick.duration == .seconds(10))
                tick.release()
            }
            _ = try await recorder.waits.next()
            #expect(recorder.tolerances == [.seconds(1), .seconds(1), .seconds(1)])
            scheduler.schedule([:])
            var cancellations = recorder.cancellations.stream.makeAsyncIterator()
            try #require(await cancellations.next() != nil)
            #expect(recorder.fired == [Self.clock, Self.clock])
        }

        @Test func theFirstWaitCountsFromTheLastRefresh() async throws {
            snapshots.setLastRefresh(Self.now.addingTimeInterval(-3_000), of: Self.clock)
            scheduler.schedule([Self.clock: Self.hourly])
            let first = try await recorder.waits.next()
            #expect(first.duration == .seconds(600))
            #expect(recorder.tolerances == [.seconds(360)])
        }

        @Test func overdueSchedulesEachFireOnceAndWaitTheirFullInterval() async throws {
            let forecast = ExtensionCommandID(extensionID: "weather", command: "forecast")
            let overdue = Self.now.addingTimeInterval(-86_400)
            snapshots.setLastRefresh(overdue, of: Self.clock)
            snapshots.setLastRefresh(overdue, of: forecast)
            scheduler.schedule([Self.clock: .minimum, forecast: Self.hourly])
            let first = try await recorder.waits.next()
            let second = try await recorder.waits.next()
            #expect(first.duration == .zero)
            #expect(second.duration == .zero)
            first.release()
            second.release()
            let next = try await recorder.waits.next()
            let last = try await recorder.waits.next()
            #expect([next.duration, last.duration].sorted() == [.seconds(10), .seconds(3_600)])
            #expect(recorder.fired.sorted { $0.path < $1.path } == [Self.clock, forecast])
            #expect(snapshots.lastRefresh(of: Self.clock) == Self.now)
            #expect(snapshots.lastRefresh(of: forecast) == Self.now)
        }

        @Test func anUnchangedScheduleKeepsItsTimerAndAChangedOneStartsOver() async throws {
            scheduler.schedule([Self.clock: .minimum])
            let original = try await recorder.waits.next()
            scheduler.schedule([Self.clock: .minimum])
            original.release()
            _ = try await recorder.waits.next()
            #expect(recorder.fired == [Self.clock])
            scheduler.schedule([Self.clock: Self.hourly])
            let replacement = try await recorder.waits.next()
            #expect(replacement.duration == .seconds(3_600))
            var cancellations = recorder.cancellations.stream.makeAsyncIterator()
            try #require(await cancellations.next() != nil)
        }

        @Test func nothingWantedCancelsEveryTimer() async throws {
            let sync = ExtensionCommandID(extensionID: "hello", command: "sync")
            scheduler.schedule([Self.clock: .minimum, sync: Self.hourly])
            _ = try await recorder.waits.next()
            _ = try await recorder.waits.next()
            scheduler.schedule([:])
            var cancellations = recorder.cancellations.stream.makeAsyncIterator()
            try #require(await cancellations.next() != nil)
            try #require(await cancellations.next() != nil)
            #expect(recorder.fired.isEmpty)
        }
    }
}
