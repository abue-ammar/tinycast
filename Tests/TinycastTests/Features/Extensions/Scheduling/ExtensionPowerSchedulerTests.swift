import Foundation
import Testing

@testable import Tinycast

extension ExtensionsSuite.Scheduling {
    @MainActor
    @Suite("Power", .timeLimit(.minutes(1)))
    struct ExtensionPowerSchedulerTests {
        private final class Inputs {
            var time = Date(timeIntervalSinceReferenceDate: 818_589_600)
            var running: Set<String> = []
            var onAC = true
            var acquired: [(mode: ExtensionWire.PowerMode, owner: String)] = []
            var released: [UInt32] = []
        }

        private typealias Definition = ExtensionWire.PowerAssertion
        private static let owner = "awake"
        private static let other = "another-extension"
        private let inputs = Inputs()
        private let scratch: ScratchDirectory

        init() throws {
            scratch = try ScratchDirectory("extension-power")
        }

        @Test func overlappingWindowsUseOneAssertionUntilTheLastEnd() throws {
            inputs.time = date("2026-06-08T12:00:00Z")
            let host = scheduler()
            let first = schedule(start: 720, end: 780)
            let second = schedule(start: 750, end: 840)
            _ = try set(first, on: host)
            _ = try set(second, on: host)
            #expect(inputs.acquired.count == 1)

            inputs.time += 1800
            host.reconcile()
            #expect(
                try host.status(for: Self.owner).assertions.allSatisfy { $0.activeModes == [.idleSystem] })
            #expect(inputs.acquired.count == 1)

            inputs.time += 1800
            host.reconcile()
            #expect(inputs.released.isEmpty)
            #expect(try host.status(for: Self.owner).assertions.filter { !$0.activeModes.isEmpty }.count == 1)

            inputs.time += 3600
            host.reconcile()
            host.reconcile()
            #expect(inputs.released == [1])
        }

        @Test func automaticChangesNotifyOnlyTheAffectedOwnerOncePerTransition() throws {
            inputs.time = date("2026-06-08T12:00:00Z")
            let host = scheduler()
            var changes: [String] = []
            host.onAutomaticChange = { changes.append($0) }
            _ = try set(schedule(start: 720, end: 780), on: host)
            _ = try set(Definition(id: UUID(), reason: "Timer", trigger: .duration(seconds: 60)), on: host)
            _ = try set(
                Definition(id: UUID(), reason: "Power", acOnly: true, trigger: .manual()),
                on: host, owner: Self.other)
            #expect(changes.isEmpty)

            inputs.time += 60
            host.reconcile()
            #expect(try host.status(for: Self.owner).assertions.count == 1)
            #expect(inputs.released.isEmpty)
            #expect(changes == [Self.owner])

            inputs.onAC = false
            host.reconcile()
            inputs.time += 3540
            host.reconcile()
            host.reconcile()
            host.disable()
            host.setExtensions([Self.owner, Self.other])
            #expect(changes == [Self.owner, Self.other, Self.owner])
        }

        @Test func elapsedDurationRestoresTheSameEndAndCannotBeRenewedByAnOldRequest() throws {
            let host = scheduler()
            let timed = Definition(id: UUID(), reason: "Short hold", trigger: .duration(seconds: 60))
            let original = try host.status(for: Self.owner).generation
            let started = try host.set(timed, generation: original, for: Self.owner)
            let end = inputs.time + 60
            inputs.time += 20
            #expect(try set(timed, on: host).assertions.first?.endsAt == end)
            #expect(inputs.acquired.count == 1)
            host.stop()
            #expect(inputs.released == [1])

            let relaunched = scheduler()
            #expect(try relaunched.status(for: Self.owner).assertions.first?.endsAt == end)
            #expect(throws: ExtensionWire.HostCallError.self) {
                try relaunched.release(id: timed.id, generation: original, for: Self.owner)
            }
            inputs.time = end
            relaunched.reconcile()
            #expect(try relaunched.status(for: Self.owner).assertions.isEmpty)
            #expect(throws: ExtensionWire.HostCallError.self) {
                try relaunched.set(timed, generation: started.generation, for: Self.owner)
            }
            inputs.time -= 120
            #expect(try relaunched.status(for: Self.owner).assertions.isEmpty)
            #expect(inputs.released == [1, 2])
        }

        @Test func disableRetiresManualAndKeepsSchedulesAndUninstallRemovesTheirIntent() throws {
            inputs.time = date("2026-06-08T12:05:00Z")
            let host = scheduler()
            let manual = Definition(id: UUID(), reason: "Manual", trigger: .manual(restoreOnLaunch: true))
            let scheduled = schedule(start: 720, end: 780)
            let original = try set(manual, on: host)
            _ = try set(scheduled, on: host, owner: Self.other)
            host.disable()
            #expect(Set(inputs.released) == [1, 2])
            #expect(throws: ExtensionWire.HostCallError.permissionOff) {
                try host.status(for: Self.owner)
            }
            host.setExtensions([Self.owner, Self.other])
            #expect(try host.status(for: Self.owner).assertions.isEmpty)
            #expect(try host.status(for: Self.other).assertions.first?.activeModes == [.idleSystem])
            #expect(throws: ExtensionWire.HostCallError.self) {
                try host.set(manual, generation: original.generation, for: Self.owner)
            }

            let old = try host.status(for: Self.other).generation
            host.remove(extensionID: Self.other)
            #expect(inputs.released.contains(3))
            let reinstalled = scheduler()
            #expect(try reinstalled.status(for: Self.other).assertions.isEmpty)
            #expect(throws: ExtensionWire.HostCallError.self) {
                try reinstalled.set(scheduled, generation: old, for: Self.other)
            }
        }

        @Test(arguments: [ExtensionAPIVersion(major: 0, minor: 9), .init(major: 1, minor: 1)])
        func incompatibleBundlesPauseSchedulesUntilACompatibleRelaunch(_ api: ExtensionAPIVersion) throws {
            inputs.time = date("2026-06-08T12:05:00Z")
            let host = scheduler()
            let recurring = schedule(start: 720, end: 780)
            _ = try set(recurring, on: host)
            let manifest = ExtensionManifest(
                api: api, id: Self.owner, name: "Awake", version: "1.0.0", description: "Test",
                author: .init(name: "Test", github: "test"), categories: [],
                icon: .init(symbol: "star.fill", tint: .blue), permissions: [.powerAssertions],
                preferences: [], commands: [])
            let bundle = ExtensionBundle(
                url: scratch.url, location: scratch.url, manifest: manifest, origin: .store, iconStamp: 0)
            host.setExtensions([Self.owner: bundle], disabled: [])
            #expect(inputs.released == [1])
            #expect(throws: ExtensionWire.HostCallError.permissionOff) { try host.status(for: Self.owner) }

            let restored = try scheduler().status(for: Self.owner)
            #expect(restored.assertions.map(\.definition) == [recurring])
            #expect(restored.assertions.first?.activeModes == [.idleSystem])
        }

        @Test func disablingOneOwnerKeepsItsSchedulesAndTheOtherOwnersActive() throws {
            inputs.time = date("2026-06-08T12:05:00Z")
            let host = scheduler()
            let manual = Definition(id: UUID(), reason: "Manual", trigger: .manual(restoreOnLaunch: true))
            let recurring = schedule(start: 720, end: 780)
            _ = try set(manual, on: host)
            let original = try set(recurring, on: host)
            let other = try set(manual, on: host, owner: Self.other)
            host.setExtensions([Self.owner, Self.other], disabled: [Self.owner])
            #expect(inputs.released == [1])
            #expect(throws: ExtensionWire.HostCallError.permissionOff) { try host.status(for: Self.owner) }
            #expect(try host.status(for: Self.other) == other)
            host.setExtensions([Self.owner, Self.other])
            let resumed = try host.status(for: Self.owner)
            #expect(resumed.assertions.map(\.definition) == [recurring])
            #expect(resumed.generation != original.generation)
            #expect(try host.status(for: Self.other) == other)
        }

        @Test func appLifetimeAndPowerSourceChangesReleaseOnlyTheAffectedModes() throws {
            let host = scheduler()
            let watched = "example.watched-app"
            let whileRunning = Definition(
                id: UUID(), reason: "Watch", modes: [.idleDisplay, .idleDisk], acOnly: true,
                trigger: .whileApplication(bundleID: watched))
            let manual = Definition(id: UUID(), reason: "Manual", trigger: .manual())
            _ = try set(manual, on: host)

            #expect(throws: ExtensionWire.HostCallError.applicationUnavailable) {
                try set(whileRunning, on: host)
            }
            inputs.running.insert(watched)
            _ = try set(whileRunning, on: host)
            #expect(Set(inputs.acquired.map(\.mode)) == [.idleSystem, .idleDisplay, .idleDisk])

            inputs.onAC = false
            host.reconcile()
            #expect(Set(inputs.released) == [2, 3])
            inputs.onAC = true
            host.reconcile()
            #expect(inputs.acquired.count == 5)

            inputs.running.remove(watched)
            host.reconcile()
            #expect(Set(inputs.released) == [2, 3, 4, 5])
            inputs.running.insert(watched)
            host.reconcile()
            let status = try host.status(for: Self.owner)
            #expect(status.assertions.map(\.definition) == [manual])
            let stopped = try host.release(id: manual.id, generation: status.generation, for: Self.owner)
            #expect(stopped.assertions.isEmpty)
            #expect(
                try host.release(id: manual.id, generation: stopped.generation, for: Self.owner) == stopped)
            #expect(inputs.released.last == 1)
        }

        @Test func pausePersistsAndResumingDoesNotReplaceAnIndependentManualHold() throws {
            inputs.time = date("2026-06-08T12:05:00Z")
            let host = scheduler()
            let scheduled = schedule(start: 720, end: 780)
            _ = try set(scheduled, on: host)
            _ = try set(schedule(id: scheduled.id, start: 720, end: 780, paused: true), on: host)
            #expect(inputs.released == [1])
            host.stop()

            let relaunched = scheduler()
            #expect(try relaunched.status(for: Self.owner).assertions.first?.activeModes.isEmpty == true)
            let manual = Definition(id: UUID(), reason: "Manual", trigger: .manual())
            _ = try set(manual, on: relaunched)
            _ = try set(scheduled, on: relaunched)
            #expect(inputs.acquired.count == 2)
            let generation = try relaunched.status(for: Self.owner).generation
            _ = try relaunched.release(id: scheduled.id, generation: generation, for: Self.owner)
            #expect(inputs.released == [1])
        }

        @Test func invalidEditsPreserveExpiryAndManualRestoreRequiresOptIn() throws {
            let host = scheduler()
            let manual = Definition(id: UUID(), reason: "Manual", trigger: .manual())
            let restoredManual = Definition(
                id: UUID(), reason: "Restore", trigger: .manual(restoreOnLaunch: true))
            let end = inputs.time + 60
            let until = Definition(id: UUID(), reason: "Deadline", trigger: .until(end))
            _ = try set(manual, on: host)
            _ = try set(restoredManual, on: host)
            let current = try set(until, on: host)
            let invalid = Definition(id: until.id, reason: "Bad edit", trigger: .until(inputs.time - 1))
            #expect(throws: ExtensionWire.HostCallError.self) {
                try host.set(invalid, generation: current.generation, for: Self.owner)
            }
            #expect(try host.status(for: Self.owner) == current)
            host.stop()

            let relaunched = scheduler()
            let restored = try relaunched.status(for: Self.owner)
            #expect(restored.assertions.count == 2)
            #expect(
                restored.assertions.contains {
                    $0.definition == restoredManual && $0.activeModes == [.idleSystem]
                })
            #expect(restored.assertions.first { $0.definition == until }?.endsAt == end)
        }

        @Test func aRepeatedHourUsesTheFirstStartAndLastEnd() throws {
            let calendar = try losAngeles()
            let schedule = ExtensionWire.PowerSchedule(weekdays: [.sunday], startMinute: 75, endMinute: 105)
            let firstStart = date("2026-11-01T08:15:00Z")
            let secondEnd = date("2026-11-01T09:45:00Z")
            #expect(schedule.window(at: firstStart - 1, calendar: calendar).next == firstStart)
            #expect(schedule.window(at: firstStart, calendar: calendar).end == secondEnd)
            #expect(schedule.window(at: secondEnd - 1, calendar: calendar).end == secondEnd)
            #expect(schedule.window(at: secondEnd, calendar: calendar).end == nil)
        }

        @Test func aMissingHourMovesToTheFirstExistingTimeAndOvernightUsesItsStartDay() throws {
            let calendar = try losAngeles()
            let schedule = ExtensionWire.PowerSchedule(weekdays: [.sunday], startMinute: 135, endMinute: 225)
            let movedStart = date("2026-03-08T10:00:00Z")
            #expect(schedule.window(at: movedStart - 1, calendar: calendar).next == movedStart)
            #expect(schedule.window(at: movedStart, calendar: calendar).end == date("2026-03-08T10:45:00Z"))

            let overnight = ExtensionWire.PowerSchedule(
                weekdays: [.saturday], startMinute: 1380, endMinute: 150)
            let afterMidnight = date("2026-03-08T09:00:00Z")
            #expect(overnight.window(at: afterMidnight, calendar: calendar).end == movedStart)
            #expect(overnight.window(at: movedStart, calendar: calendar).end == nil)
        }

        private func scheduler() -> ExtensionPowerScheduler {
            let host = ExtensionPowerScheduler(
                fileURL: scratch.url.appending(path: "power.json"), now: { [inputs] in inputs.time },
                calendar: {
                    var calendar = Calendar(identifier: .gregorian)
                    calendar.timeZone = .gmt
                    return calendar
                },
                runningBundleIDs: { [inputs] in inputs.running },
                onACPower: { [inputs] in inputs.onAC },
                acquire: { [inputs] mode, owner in
                    inputs.acquired.append((mode, owner))
                    return UInt32(inputs.acquired.count)
                },
                release: { [inputs] in inputs.released.append($0) },
                observePower: { _ in nil })
            host.setExtensions([Self.owner, Self.other])
            return host
        }

        private func set(
            _ definition: Definition, on host: ExtensionPowerScheduler, owner: String = Self.owner
        ) throws -> ExtensionWire.PowerStatus {
            try host.set(definition, generation: host.status(for: owner).generation, for: owner)
        }

        private func schedule(id: UUID = UUID(), start: Int, end: Int, paused: Bool = false) -> Definition {
            .init(
                id: id, reason: "Schedule",
                trigger: .schedule(
                    .init(weekdays: [.monday], startMinute: start, endMinute: end, isPaused: paused)))
        }

        private func date(_ value: String) -> Date {
            ISO8601DateFormatter().date(from: value)!
        }

        private func losAngeles() throws -> Calendar {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
            return calendar
        }
    }
}
