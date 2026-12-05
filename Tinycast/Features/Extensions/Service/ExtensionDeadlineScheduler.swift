import AppKit
import UserNotifications
import os

@MainActor
final class ExtensionDeadlineScheduler {
    private nonisolated struct Entry: Codable {
        let generation: UInt64
        var pending: Pending?
    }

    private nonisolated struct Pending: Codable {
        let at: Date
        let notification: String?
    }

    private typealias Entries = [String: [UUID: Entry]]

    private nonisolated static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.abueammar.tinycast", category: "Extensions")

    private let fileURL: URL
    private let now: () -> Date
    private let notify: @MainActor (_ identifier: String, _ name: String, _ message: String) -> Void
    private let onChange: () -> Void
    private var entries: Entries
    private var extensionNames: [String: String] = [:]
    private var timer: Timer?
    private var wake: NotificationCenter.ObservationToken?
    private var clockChange: NotificationCenter.ObservationToken?

    init(
        fileURL: URL = AppPaths.applicationSupport()
            .appending(path: "extension-deadlines.json", directoryHint: .notDirectory),
        now: @escaping () -> Date = Date.init,
        notify: @escaping @MainActor (String, String, String) -> Void = ExtensionDeadlineScheduler
            .postNotification,
        onChange: @escaping () -> Void
    ) {
        self.fileURL = fileURL
        self.now = now
        self.notify = notify
        self.onChange = onChange
        entries =
            (try? Data(contentsOf: fileURL))
            .flatMap { try? JSONDecoder().decode(Entries.self, from: $0) } ?? [:]
    }

    isolated deinit {
        timer?.invalidate()
        stopObservingTime()
    }

    func setExtensions(_ names: [String: String]) {
        guard extensionNames != names else { return }
        extensionNames = names
        reconcile()
    }

    func disable() {
        extensionNames = [:]
        if entries.values.contains(where: { $0.values.contains { $0.pending != nil } }) {
            discard(entries.mapValues { $0.mapValues { Entry(generation: $0.generation) } })
        }
        reconcile()
    }

    func remove(extensionID: String) {
        extensionNames[extensionID] = nil
        if entries[extensionID] != nil {
            var remaining = entries
            remaining[extensionID] = nil
            discard(remaining)
        }
        reconcile()
    }

    func schedule(_ deadline: ExtensionWire.Deadline, for extensionID: String) throws {
        guard extensionNames[extensionID] != nil else { throw ExtensionWire.HostCallError.permissionOff }
        guard deadline.at.timeIntervalSinceReferenceDate.isFinite, deadline.at <= .distantFuture else {
            throw ExtensionWire.HostCallError.failure(message: "The deadline date is out of range.")
        }
        if let previous = entries[extensionID]?[deadline.id], previous.generation >= deadline.generation {
            return
        }
        let pending = Pending(at: deadline.at, notification: deadline.notification)
        try update(
            Entry(generation: deadline.generation, pending: pending), id: deadline.id, for: extensionID)
    }

    func cancel(id: UUID, generation: UInt64, for extensionID: String) throws {
        guard extensionNames[extensionID] != nil else { throw ExtensionWire.HostCallError.permissionOff }
        if let previous = entries[extensionID]?[id],
            previous.generation > generation || (previous.generation == generation && previous.pending == nil)
        {
            return
        }
        try update(Entry(generation: generation), id: id, for: extensionID)
    }

    func date(for countdown: ExtensionUI.MenuBar.Countdown, of extensionID: String) -> Date? {
        guard extensionNames[extensionID] != nil,
            let entry = entries[extensionID]?[countdown.id], entry.generation == countdown.generation
        else { return nil }
        return entry.pending?.at
    }

    func reconcile() {
        let time = now()
        var due: [(extensionID: String, id: UUID, entry: Entry)] = []
        var next: Date?
        for extensionID in extensionNames.keys {
            guard let timers = entries[extensionID] else { continue }
            for (id, entry) in timers {
                guard let at = entry.pending?.at else { continue }
                if at <= time {
                    due.append((extensionID, id, entry))
                } else {
                    next = min(next ?? at, at)
                }
            }
        }
        if !due.isEmpty {
            var completed = entries
            for (extensionID, id, _) in due { completed[extensionID]?[id]?.pending = nil }
            do {
                try save(completed)
                for (extensionID, id, entry) in due {
                    guard let message = entry.pending?.notification, let name = extensionNames[extensionID]
                    else { continue }
                    notify("extension-deadline/\(extensionID)/\(id)/\(entry.generation)", name, message)
                }
            } catch {
                Self.logger.error(
                    "Extension deadlines couldn't be marked expired: \(error, privacy: .public)")
                let retry = time + 30
                next = min(next ?? retry, retry)
            }
        }
        arm(at: next)
        onChange()
    }

    private func update(_ entry: Entry, id: UUID, for extensionID: String) throws {
        var updated = entries
        updated[extensionID, default: [:]][id] = entry
        try save(updated)
        reconcile()
    }

    private func save(_ updated: Entries) throws {
        try JSONEncoder().encode(updated).write(to: fileURL, options: .atomic)
        entries = updated
    }

    private func discard(_ updated: Entries) {
        do {
            try save(updated)
        } catch {
            entries = updated
            Self.logger.error("Extension deadlines couldn't be removed from disk: \(error, privacy: .public)")
        }
    }

    private func arm(at date: Date?) {
        timer?.invalidate()
        timer = nil
        guard let date else { return stopObservingTime() }
        let delay = max(0, date.timeIntervalSince(now()))
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.reconcile() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        guard wake == nil else { return }
        let workspace = NSWorkspace.shared
        wake = workspace.notificationCenter.addObserver(of: workspace, for: .didWake) { [weak self] _ in
            self?.reconcile()
        }
        clockChange = NotificationCenter.default.addObserver(
            of: Date.self, for: .systemClockDidChange
        ) { [weak self] _ in
            self?.reconcile()
        }
    }

    private func stopObservingTime() {
        if let wake { NSWorkspace.shared.notificationCenter.removeObserver(wake) }
        if let clockChange { NotificationCenter.default.removeObserver(clockChange) }
        wake = nil
        clockChange = nil
    }

    private static func postNotification(identifier: String, name: String, message: String) {
        let content = UNMutableNotificationContent()
        content.title = name
        content.body = message
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        ) { error in
            guard let error, (error as? UNError)?.code != .notificationsNotAllowed else { return }
            logger.error("An extension deadline notification couldn't be posted: \(error, privacy: .public)")
        }
    }
}
