import Foundation
import Testing

@testable import Tinycast

@MainActor
@Suite(.timeLimit(.minutes(1)))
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
    private let recorder = Recorder()

    @Test func aScheduleFiresEachIntervalWithATenthAsTolerance() async {
        let scheduler = scheduler(waitingFor: .milliseconds(1))
        scheduler.schedule([Self.clock: .minimum])
        await until { recorder.fired.count >= 2 }
        #expect(recorder.fired.allSatisfy { $0 == Self.clock })
        #expect(recorder.waits.first == .seconds(10))
        #expect(recorder.tolerances.first == .seconds(1))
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
