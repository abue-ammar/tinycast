import AppKit
import Testing

@testable import Tinycast

extension ExtensionsSuite.Scheduling {
    @MainActor
    @Suite("Deadlines", .timeLimit(.minutes(1)))
    struct ExtensionDeadlineSchedulerTests {
        private final class Clock {
            var now = Date(timeIntervalSinceReferenceDate: 900_000_000)
            var notifications: [String] = []
        }

        private static let owner = "timers"
        private static let timer = UUID()
        private let clock = Clock()
        private let scratch: ScratchDirectory

        init() throws {
            scratch = try ScratchDirectory("extension-deadlines")
        }

        @Test func repeatedArmingObservesWakeOnlyOnceAndStopsBetweenSessions() {
            let center = NotificationCenter()
            var wakes = 0
            let wakeup = ExtensionTimeWakeup(now: Date.init, workspaceCenter: center) { wakes += 1 }
            for cycle in 1...3 {
                wakeup.arm(at: nil, observesChanges: true)
                wakeup.arm(at: nil, observesChanges: true)
                center.post(name: NSWorkspace.didWakeNotification, object: NSWorkspace.shared)
                #expect(wakes == cycle)
                wakeup.arm(at: nil, observesChanges: false)
                center.post(name: NSWorkspace.didWakeNotification, object: NSWorkspace.shared)
                #expect(wakes == cycle)
            }
        }

        @Test func hiddenTimerCrossesSleepAndDeliversOnlyOnceIncludingAfterRelaunch() throws {
            let host = scheduler()
            let deadline = deadline(in: 30, notification: "Timer ended")
            try host.schedule(deadline, for: Self.owner)
            clock.now += 60
            host.reconcile()
            host.reconcile()
            let relaunched = scheduler()
            try relaunched.schedule(deadline, for: Self.owner)
            #expect(clock.notifications == ["Timer ended"])
            #expect(relaunched.date(for: countdown(), of: Self.owner) == nil)
        }

        @Test func twoDueTimersDeliverOnLaunchWithAThirdStillPending() throws {
            let host = scheduler()
            try host.schedule(deadline(in: 30, notification: "First"), for: Self.owner)
            try host.schedule(deadline(id: UUID(), in: 30, notification: "Second"), for: Self.owner)
            let later = deadline(id: UUID(), in: 90, notification: "Later")
            try host.schedule(later, for: Self.owner)
            clock.now += 60

            let relaunched = scheduler()
            #expect(clock.notifications.sorted() == ["First", "Second"])
            #expect(relaunched.date(for: countdown(id: later.id), of: Self.owner) == later.at)
        }

        @Test func cancelThenRestartRejectsAnOldScheduleAndAnOldCancel() throws {
            let first = deadline(in: 20, notification: "Old")
            let host = scheduler()
            try host.schedule(first, for: Self.owner)
            try host.cancel(id: first.id, generation: first.generation, for: Self.owner)

            let relaunched = scheduler()
            try relaunched.schedule(first, for: Self.owner)
            #expect(relaunched.date(for: countdown(), of: Self.owner) == nil)
            let second = deadline(generation: 2, in: 70, notification: "New")
            try relaunched.schedule(second, for: Self.owner)
            try relaunched.cancel(id: first.id, generation: first.generation, for: Self.owner)
            clock.now += 30
            relaunched.reconcile()
            #expect(clock.notifications.isEmpty)
            #expect(relaunched.date(for: countdown(generation: 2), of: Self.owner) == second.at)
            clock.now += 60
            relaunched.reconcile()
            #expect(clock.notifications == ["New"])
        }

        @Test func editingReplacesTheDeadlineAndKeepsOtherExtensionsSeparate() throws {
            let host = scheduler()
            let first = deadline(in: 20, notification: "Old")
            let edited = deadline(generation: 2, in: 50, notification: "Edited")
            try host.schedule(first, for: Self.owner)
            try host.schedule(edited, for: Self.owner)
            try host.schedule(first, for: "pomodoro")
            #expect(host.date(for: countdown(), of: Self.owner) == nil)
            #expect(host.date(for: countdown(), of: "pomodoro") == first.at)
            #expect(host.date(for: countdown(generation: 2), of: Self.owner) == edited.at)
        }

        @Test func disableAndUninstallDiscardPendingNotifications() throws {
            let host = scheduler()
            try host.schedule(deadline(in: 30, notification: "Disabled"), for: Self.owner)
            host.disable()
            #expect(host.date(for: countdown(), of: Self.owner) == nil)
            clock.now += 60
            host.reconcile()
            let enabled = scheduler()
            try enabled.schedule(deadline(generation: 2, in: 30, notification: "Removed"), for: Self.owner)
            enabled.remove(extensionID: Self.owner)
            clock.now += 60
            enabled.reconcile()
            _ = scheduler()
            #expect(clock.notifications.isEmpty)
        }

        @Test func disablingOneExtensionRetiresOnlyItsPendingDeadlines() throws {
            let host = scheduler()
            let first = deadline(in: 30, notification: "Disabled")
            try host.schedule(first, for: Self.owner)
            try host.schedule(deadline(in: 30, notification: "Due"), for: "pomodoro")
            host.setExtensions([Self.owner: "Timers", "pomodoro": "Pomodoro"], disabled: [Self.owner])
            #expect(throws: ExtensionWire.HostCallError.permissionOff) {
                try host.schedule(first, for: Self.owner)
            }
            clock.now += 60
            host.reconcile()
            let enabled = scheduler()
            try enabled.schedule(first, for: Self.owner)
            #expect(clock.notifications == ["Due"])
        }

        @Test func countdownWithoutAnAlertStillExpires() throws {
            let host = scheduler()
            let silent = deadline(in: 30)
            try host.schedule(silent, for: Self.owner)
            #expect(host.date(for: countdown(), of: Self.owner) == silent.at)
            clock.now += 60
            host.reconcile()
            #expect(host.date(for: countdown(), of: Self.owner) == nil)
            #expect(clock.notifications.isEmpty)
        }

        @Test func expiryWaitsUntilItCanBeRecordedOnDisk() throws {
            let host = scheduler()
            try host.schedule(deadline(in: 30, notification: "Done"), for: Self.owner)
            let fileURL = scratch.url.appending(path: "deadlines.json")
            let original = try Data(contentsOf: fileURL)
            try FileManager.default.removeItem(at: fileURL)
            try FileManager.default.createDirectory(at: fileURL, withIntermediateDirectories: false)

            clock.now += 60
            host.reconcile()
            #expect(clock.notifications.isEmpty)

            try FileManager.default.removeItem(at: fileURL)
            try original.write(to: fileURL)
            host.reconcile()
            _ = scheduler()
            #expect(clock.notifications == ["Done"])
        }

        private func scheduler() -> ExtensionDeadlineScheduler {
            let host = ExtensionDeadlineScheduler(
                fileURL: scratch.url.appending(path: "deadlines.json"), now: { [clock] in clock.now },
                notify: { [clock] _, _, message in clock.notifications.append(message) }, onChange: {})
            host.setExtensions([Self.owner: "Timers", "pomodoro": "Pomodoro"])
            return host
        }

        private func deadline(
            id: UUID = Self.timer, generation: UInt64 = 1, in seconds: Double, notification: String? = nil
        ) -> ExtensionWire.Deadline {
            .init(id: id, generation: generation, at: clock.now + seconds, notification: notification)
        }

        private func countdown(id: UUID = Self.timer, generation: UInt64 = 1) -> ExtensionUI.MenuBar.Countdown
        {
            .init(id: id, generation: generation)
        }
    }
}
