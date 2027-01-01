import CoreFoundation
import Foundation
import os

@MainActor
final class ExtensionPowerScheduler {
    private nonisolated struct Entry: Codable {
        let definition: ExtensionWire.PowerAssertion
        let expiresAt: Date?

        var isRecurring: Bool {
            if case .schedule = definition.trigger { return true }
            return false
        }

        var restoresOnLaunch: Bool {
            switch definition.trigger {
            case .manual(let restore): restore
            case .duration, .until, .schedule: true
            case .whileApplication: false
            }
        }
    }

    private nonisolated struct Owner: Codable {
        var generation = UUID()
        var entries: [UUID: Entry] = [:]
    }

    private struct ActiveWindow: Equatable {
        let end: Date?
        let hasRequiredPower: Bool
    }

    var onAutomaticChange: ((String) -> Void)?

    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.abueammar.tinycast", category: "Extensions")
    private static let maximumAssertions = 64

    private let fileURL: URL
    private let now: () -> Date
    private let calendar: () -> Calendar
    private let runningBundleIDs: () -> Set<String>
    private let onACPower: @MainActor () -> Bool
    private let acquire: @MainActor (ExtensionWire.PowerMode, String) -> UInt32?
    private let release: @MainActor (UInt32) -> Void
    private let observePower: @MainActor (ExtensionPowerScheduler) -> CFRunLoopSource?

    private var owners: [String: Owner]
    private var enabled: Set<String> = []
    private var activeWindows: [String: [UUID: ActiveWindow]] = [:]
    private var held: [String: [ExtensionWire.PowerMode: UInt32]] = [:]
    private var powerSource: CFRunLoopSource?
    private lazy var wakeup = ExtensionTimeWakeup(now: now) { [weak self] in self?.reconcile() }

    init(
        fileURL: URL = AppPaths.applicationSupport()
            .appending(path: "extension-power.json", directoryHint: .notDirectory),
        now: @escaping () -> Date = Date.init,
        calendar: @escaping () -> Calendar = { .autoupdatingCurrent },
        runningBundleIDs: @escaping () -> Set<String>,
        onACPower: @escaping @MainActor () -> Bool = ExtensionPowerSystem.onACPower,
        acquire: @escaping @MainActor (ExtensionWire.PowerMode, String) -> UInt32? = ExtensionPowerSystem
            .acquire,
        release: @escaping @MainActor (UInt32) -> Void = ExtensionPowerSystem.release,
        observePower: @escaping @MainActor (ExtensionPowerScheduler) -> CFRunLoopSource? =
            ExtensionPowerSystem.observe
    ) {
        self.fileURL = fileURL
        self.now = now
        self.calendar = calendar
        self.runningBundleIDs = runningBundleIDs
        self.onACPower = onACPower
        self.acquire = acquire
        self.release = release
        self.observePower = observePower
        owners =
            (try? Data(contentsOf: fileURL))
            .flatMap { try? JSONDecoder().decode([String: Owner].self, from: $0) } ?? [:]
    }

    isolated deinit {
        if let powerSource { CFRunLoopSourceInvalidate(powerSource) }
        for modes in held.values {
            for assertion in modes.values { release(assertion) }
        }
    }

    func setExtensions(_ bundles: [String: ExtensionBundle], disabled: Set<String>) {
        var permitted: Set<String> = []
        var disabled = disabled
        for (id, bundle) in bundles where bundle.manifest.permissions.contains(.powerAssertions) {
            permitted.insert(id)
            if bundle.manifest.api.map(ExtensionAPIVersion.current.canRun) != true {
                disabled.insert(id)
            }
        }
        setExtensions(permitted, disabled: disabled)
    }

    /// Disabled owners keep recurring schedules. Removed owners keep nothing.
    func setExtensions(_ extensionIDs: Set<String>, disabled: Set<String> = []) {
        let active = extensionIDs.subtracting(disabled)
        var updated = owners
        var changed = false
        for (id, owner) in owners where !active.contains(id) {
            guard extensionIDs.contains(id) else {
                updated[id] = nil
                changed = true
                continue
            }
            let schedules = owner.entries.filter { $0.value.isRecurring }
            if schedules.count != owner.entries.count || enabled.contains(id) {
                updated[id] = Owner(entries: schedules)
                changed = true
            }
        }
        guard active != enabled || changed else { return }
        enabled = active
        if changed { discard(updated) }
        reconcile()
    }

    func disable() {
        let all = Set(owners.keys)
        setExtensions(all, disabled: all)
    }

    func stop() {
        enabled = []
        reconcile()
    }

    func remove(extensionID: String) {
        enabled.remove(extensionID)
        var updated = owners
        if updated.removeValue(forKey: extensionID) != nil { discard(updated) }
        reconcile()
    }

    func status(for extensionID: String) throws -> ExtensionWire.PowerStatus {
        try requireEnabled(extensionID)
        reconcile()
        return snapshot(for: extensionID)
    }

    func set(
        _ definition: ExtensionWire.PowerAssertion, generation: UUID, for extensionID: String
    ) throws -> ExtensionWire.PowerStatus {
        var owner = try editableOwner(extensionID, generation: generation)
        let existing = owner.entries[definition.id]
        guard existing?.definition != definition else { return snapshot(for: extensionID) }
        guard existing != nil || owner.entries.count < Self.maximumAssertions else {
            throw ExtensionWire.HostCallError.failure(
                message: "Too many power assertions for this extension.")
        }
        let entry = try newEntry(definition, at: now())
        owner.entries[definition.id] = entry
        return try update(owner, for: extensionID)
    }

    func release(
        id: UUID, generation: UUID, for extensionID: String
    ) throws -> ExtensionWire.PowerStatus {
        var owner = try editableOwner(extensionID, generation: generation)
        guard owner.entries.removeValue(forKey: id) != nil else { return snapshot(for: extensionID) }
        return try update(owner, for: extensionID)
    }

    private func newEntry(_ definition: ExtensionWire.PowerAssertion, at time: Date) throws -> Entry {
        guard definition.reason.utf8.count <= 256,
            !definition.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            (1...ExtensionWire.PowerMode.allCases.count).contains(definition.modes.count),
            Set(definition.modes).count == definition.modes.count
        else {
            throw ExtensionWire.HostCallError.failure(
                message: "Provide a short reason and distinct power modes.")
        }
        let expiry: Date?
        switch definition.trigger {
        case .duration(let seconds):
            expiry = time + Double(seconds)
        case .until(let date):
            expiry = date
        case .whileApplication(let id):
            guard id.utf8.count <= 255, runningBundleIDs().contains(id) else {
                throw ExtensionWire.HostCallError.applicationUnavailable
            }
            expiry = nil
        case .schedule(let schedule):
            guard schedule.isValid else {
                throw ExtensionWire.HostCallError.failure(message: "The power schedule is invalid.")
            }
            expiry = nil
        case .manual:
            expiry = nil
        }
        if let expiry, !(expiry > time && expiry <= .distantFuture) {
            throw ExtensionWire.HostCallError.failure(message: "The assertion must end at a future date.")
        }
        return Entry(definition: definition, expiresAt: expiry)
    }

    func requireEnabled(_ extensionID: String) throws {
        guard enabled.contains(extensionID) else { throw ExtensionWire.HostCallError.permissionOff }
    }

    private func editableOwner(_ extensionID: String, generation: UUID) throws -> Owner {
        try requireEnabled(extensionID)
        reconcile()
        guard let owner = owners[extensionID], owner.generation == generation else {
            throw ExtensionWire.HostCallError.failure(
                message: "Read the latest power assertion status and try again.")
        }
        return owner
    }

    private func snapshot(for extensionID: String) -> ExtensionWire.PowerStatus {
        if owners[extensionID] == nil { owners[extensionID] = Owner() }
        let owner = owners[extensionID, default: Owner()]
        let status = owner.entries.values.map { entry in
            let window = activeWindows[extensionID]?[entry.definition.id]
            let modes =
                window?.hasRequiredPower == true
                ? entry.definition.modes.filter { held[extensionID]?[$0] != nil } : []
            return ExtensionWire.PowerStatus.Assertion(
                definition: entry.definition, activeModes: modes, endsAt: window?.end)
        }
        return .init(
            generation: owner.generation,
            assertions: status.sorted {
                $0.definition.id.uuidString < $1.definition.id.uuidString
            })
    }

    func reconcile() {
        let time = now()
        let calendar = calendar()
        let running = runningBundleIDs()
        var updated = owners
        var windows: [String: [UUID: ActiveWindow]] = [:]
        var wanted: [String: Set<ExtensionWire.PowerMode>] = [:]
        var connected: Bool?
        var removedExpired = false
        var next: Date?
        for (id, owner) in owners where enabled.contains(id) {
            var entries = owner.entries
            windows[id] = [:]
            for (key, entry) in owner.entries {
                if isOver(entry, at: time, running: running) {
                    entries[key] = nil
                    continue
                }
                let window = window(for: entry, at: time, calendar: calendar)
                if let change = window.next { next = min(next ?? change, change) }
                if window.active {
                    if entry.definition.acOnly, connected == nil { connected = onACPower() }
                    let allowed = !entry.definition.acOnly || connected == true
                    windows[id]?[key] = ActiveWindow(end: window.end, hasRequiredPower: allowed)
                    if allowed { wanted[id, default: []].formUnion(entry.definition.modes) }
                }
            }
            if entries.count != owner.entries.count {
                updated[id] = Owner(entries: entries)
                removedExpired = true
            }
        }
        if removedExpired { discard(updated) }
        let previousHeld = held
        if !apply(wanted) {
            let retry = time + 30
            next = min(next ?? retry, retry)
        }
        if connected != nil {
            if powerSource == nil { powerSource = observePower(self) }
        } else if let powerSource {
            CFRunLoopSourceInvalidate(powerSource)
            self.powerSource = nil
        }
        wakeup.arm(at: next, observesChanges: next != nil || !wanted.isEmpty || connected != nil)
        // Overlapping windows can change the visible reason without releasing a system assertion.
        let previous = activeWindows
        activeWindows = windows
        for (id, current) in windows {
            guard let old = previous[id], old != current || previousHeld[id] != held[id] else { continue }
            onAutomaticChange?(id)
        }
    }

    private func isOver(_ entry: Entry, at time: Date, running: Set<String>) -> Bool {
        if let expiry = entry.expiresAt { return expiry <= time }
        if case .whileApplication(let id) = entry.definition.trigger { return !running.contains(id) }
        return false
    }

    private func window(
        for entry: Entry, at time: Date, calendar: Calendar
    ) -> (active: Bool, end: Date?, next: Date?) {
        if case .schedule(let schedule) = entry.definition.trigger {
            let window = schedule.window(at: time, calendar: calendar)
            return (window.end != nil, window.end, window.next)
        }
        return (true, entry.expiresAt, entry.expiresAt)
    }

    private func apply(_ wanted: [String: Set<ExtensionWire.PowerMode>]) -> Bool {
        var acquired = true
        for (id, modes) in wanted {
            for mode in modes where held[id]?[mode] == nil {
                if let assertion = acquire(mode, id) {
                    held[id, default: [:]][mode] = assertion
                } else {
                    acquired = false
                }
            }
        }
        for (id, modes) in held {
            for (mode, assertion) in modes where wanted[id]?.contains(mode) != true {
                release(assertion)
                held[id]?[mode] = nil
            }
            if held[id]?.isEmpty == true { held[id] = nil }
        }
        return acquired
    }

    private func update(_ owner: Owner, for extensionID: String) throws -> ExtensionWire.PowerStatus {
        var updated = owners
        updated[extensionID] = Owner(entries: owner.entries)
        try save(updated)
        owners = updated
        // The editing command gets the updated status directly.
        activeWindows[extensionID] = nil
        reconcile()
        return snapshot(for: extensionID)
    }

    private func save(_ updated: [String: Owner]) throws {
        let durable = updated.mapValues { owner in
            Owner(generation: owner.generation, entries: owner.entries.filter { $0.value.restoresOnLaunch })
        }.filter { !$0.value.entries.isEmpty }
        try JSONEncoder().encode(durable).write(to: fileURL, options: .atomic)
    }

    private func discard(_ updated: [String: Owner]) {
        owners = updated
        do {
            try save(updated)
        } catch {
            Self.logger.error("Failed to save extension power assertions: \(error, privacy: .public)")
        }
    }
}
