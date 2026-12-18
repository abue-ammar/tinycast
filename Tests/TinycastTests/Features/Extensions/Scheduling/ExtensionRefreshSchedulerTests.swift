import Foundation
import Testing

@testable import Tinycast

extension ExtensionsSuite.Scheduling {
    @MainActor
    @Suite("Refresh", .timeLimit(.minutes(1)))
    struct ExtensionRefreshSchedulerTests {
        /// The scheduler's closures hold it, so a timer cancelled after its test can still write.
        @MainActor
        private final class Recorder {
            var waits: [Duration] = []
            var tolerances: [Duration] = []
            var cancelled = 0
            var fired: [ExtensionCommandID] = []
        }

        private static let clock = ExtensionCommandID(extensionID: "hello", command: "clock")
        private static let hourly = ExtensionManifest.Interval(seconds: 3_600)
        private static let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        private let recorder = Recorder()
        private let scratch: ScratchDirectory
        private let snapshots: ExtensionSnapshotStore

        init() throws {
            scratch = try ScratchDirectory("extension-refresh-scheduler")
            snapshots = ExtensionSnapshotStore(
                fileURL: scratch.url.appending(path: "extension-snapshots.json"))
        }

        @Test func aScheduleFiresEachIntervalWithATenthAsTolerance() async {
            let scheduler = scheduler(waitingFor: .milliseconds(1))
            scheduler.schedule([Self.clock: .minimum])
            await until { recorder.fired.count >= 2 }
            #expect(recorder.fired.allSatisfy { $0 == Self.clock })
            #expect(recorder.waits.first == .seconds(10))
            #expect(recorder.tolerances.first == .seconds(1))
        }

        @Test func theFirstWaitCountsFromTheLastRefresh() async {
            snapshots.setLastRefresh(Self.now.addingTimeInterval(-3_000), of: Self.clock)
            let scheduler = scheduler(waitingFor: .seconds(3600))
            scheduler.schedule([Self.clock: Self.hourly])
            await until { recorder.waits.count == 1 }
            #expect(recorder.waits == [.seconds(600)])
        }

        @Test func anOverdueRefreshRunsAtOnceAndIsRecorded() async {
            snapshots.setLastRefresh(Self.now.addingTimeInterval(-7_200), of: Self.clock)
            let scheduler = scheduler(waitingFor: .milliseconds(1))
            scheduler.schedule([Self.clock: Self.hourly])
            await until { !recorder.fired.isEmpty }
            scheduler.schedule([:])
            #expect(recorder.waits.first == .zero)
            #expect(snapshots.lastRefresh(of: Self.clock) == Self.now)
        }

        @Test func overdueSchedulesEachFireOnceAndWaitTheirFullInterval() async {
            let forecast = ExtensionCommandID(extensionID: "weather", command: "forecast")
            let overdue = Self.now.addingTimeInterval(-86_400)
            snapshots.setLastRefresh(overdue, of: Self.clock)
            snapshots.setLastRefresh(overdue, of: forecast)
            let scheduler = ExtensionRefreshScheduler(
                snapshots: snapshots, now: { Self.now },
                wait: { [recorder] duration, _ in
                    recorder.waits.append(duration)
                    try await Task.sleep(for: duration)
                },
                fire: { [recorder] in recorder.fired.append($0) })
            scheduler.schedule([Self.clock: .minimum, forecast: Self.hourly])
            await until { recorder.waits.count >= 4 }
            scheduler.schedule([:])
            #expect(recorder.fired.sorted { $0.path < $1.path } == [Self.clock, forecast])
            #expect(recorder.waits.sorted() == [.zero, .zero, .seconds(10), .seconds(3_600)])
        }

        @Test func aRemovedScheduleNeverFiresAgain() async throws {
            let scheduler = scheduler(waitingFor: .milliseconds(1))
            scheduler.schedule([Self.clock: .minimum])
            await until { !recorder.fired.isEmpty }
            scheduler.schedule([:])
            let count = recorder.fired.count
            try await Task.sleep(for: .milliseconds(50))
            #expect(recorder.fired.count == count)
        }

        @Test func anUnchangedScheduleKeepsItsTimerAndAChangedOneStartsOver() async {
            let scheduler = scheduler(waitingFor: .seconds(3600))
            scheduler.schedule([Self.clock: .minimum])
            await until { recorder.waits.count == 1 }
            scheduler.schedule([Self.clock: .minimum])
            scheduler.schedule([Self.clock: Self.hourly])
            await until { recorder.waits.count == 2 }
            #expect(recorder.waits == [.seconds(10), .seconds(3_600)])
            await until { recorder.cancelled == 1 }
        }

        @Test func nothingWantedCancelsEveryTimer() async {
            let scheduler = scheduler(waitingFor: .seconds(3600))
            let sync = ExtensionCommandID(extensionID: "hello", command: "sync")
            scheduler.schedule([Self.clock: .minimum, sync: Self.hourly])
            await until { recorder.waits.count == 2 }
            scheduler.schedule([:])
            await until { recorder.cancelled == 2 }
            #expect(recorder.fired.isEmpty)
        }

        private func scheduler(waitingFor delay: Duration) -> ExtensionRefreshScheduler {
            ExtensionRefreshScheduler(
                snapshots: snapshots, now: { Self.now },
                wait: { [recorder] duration, tolerance in
                    recorder.waits.append(duration)
                    recorder.tolerances.append(tolerance)
                    do {
                        try await Task.sleep(for: delay)
                    } catch {
                        recorder.cancelled += 1
                        throw error
                    }
                },
                fire: { [recorder] in recorder.fired.append($0) })
        }

        private func until(_ condition: () -> Bool) async {
            while !condition() { try? await Task.sleep(for: .milliseconds(1)) }
        }
    }
}
