import EventKit
import Foundation

nonisolated enum ExtensionReminders {
    @concurrent static func requestAccess() async throws -> Bool {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: return true
        case .notDetermined: return try await EKEventStore().requestFullAccessToReminders()
        default: return false
        }
    }

    static func requireAccess(_ status: EKAuthorizationStatus) throws {
        guard status == .fullAccess else {
            throw ExtensionWire.HostCallError.permissionOff
        }
    }

    private static func store() throws -> EKEventStore {
        try Task.checkCancellation()
        try requireAccess(EKEventStore.authorizationStatus(for: .reminder))
        return EKEventStore()
    }

    @concurrent static func lists() async throws -> [ExtensionWire.ReminderList] {
        try store().calendars(for: .reminder).map {
            .init(id: $0.calendarIdentifier, title: $0.title, isWritable: $0.allowsContentModifications)
        }
    }

    static func list(_ id: String, in store: EKEventStore, writing: Bool = false) throws -> EKCalendar {
        guard let list = store.calendar(withIdentifier: id), list.allowedEntityTypes.contains(.reminder)
        else {
            throw ExtensionWire.HostCallError.failure(message: "The reminder list is unavailable.")
        }
        guard !writing || list.allowsContentModifications else {
            throw ExtensionWire.HostCallError.permissionOff
        }
        return list
    }

    @concurrent static func reminders(in id: String) async throws -> [ExtensionWire.Reminder] {
        let store = try store()
        let predicate = store.predicateForReminders(in: [try list(id, in: store)])
        let (results, continuation) = AsyncThrowingStream<[ExtensionWire.Reminder], any Error>.makeStream()
        let fetch = store.fetchReminders(matching: predicate) { reminders in
            guard let reminders else {
                return continuation.finish(
                    throwing: ExtensionWire.HostCallError.failure(
                        message: "The reminder list is unavailable."))
            }
            guard reminders.count <= 2000 else {
                return continuation.finish(
                    throwing: ExtensionWire.HostCallError.failure(
                        message: "The reminder list exceeds 2000 items."))
            }
            continuation.yield(reminders.map(value))
            continuation.finish()
        }
        defer { if Task.isCancelled { store.cancelFetchRequest(fetch) } }
        for try await reminders in results {
            try Task.checkCancellation()
            try requireAccess(EKEventStore.authorizationStatus(for: .reminder))
            return reminders
        }
        try Task.checkCancellation()
        throw ExtensionWire.HostCallError.failure(message: "Tinycast could not read this reminder list.")
    }

    @concurrent static func create(
        in id: String, title: String, due: String?
    ) async throws -> ExtensionWire.Reminder {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, title.utf8.count <= 4096 else {
            throw ExtensionWire.HostCallError.failure(message: "Use a reminder title of 1 to 4096 bytes.")
        }
        let date = try due.map(dateComponents)
        let store = try store()
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = try list(id, in: store, writing: true)
        reminder.title = title
        reminder.dueDateComponents = date
        try Task.checkCancellation()
        try store.save(reminder, commit: true)
        return value(reminder)
    }

    @concurrent static func complete(_ id: String, in listID: String) async throws -> ExtensionWire.Reminder {
        let store = try store()
        _ = try list(listID, in: store, writing: true)
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder,
            reminder.calendar.calendarIdentifier == listID
        else {
            throw ExtensionWire.HostCallError.failure(
                message: "The reminder is no longer in the selected list.")
        }
        if !reminder.isCompleted {
            try Task.checkCancellation()
            reminder.isCompleted = true
            try store.save(reminder, commit: true)
        }
        return value(reminder)
    }

    static func dateComponents(_ day: String) throws -> DateComponents {
        let parts = day.split(separator: "-", omittingEmptySubsequences: false)
        let calendar = Calendar(identifier: .gregorian)
        guard day.utf8.count == 10, parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]),
            let d = Int(parts[2]), y > 0, String(format: "%04d-%02d-%02d", y, m, d) == day
        else {
            throw ExtensionWire.HostCallError.failure(message: "Use a date in YYYY-MM-DD format.")
        }
        let components = DateComponents(calendar: calendar, year: y, month: m, day: d)
        guard components.isValidDate(in: calendar) else {
            throw ExtensionWire.HostCallError.failure(message: "The reminder date is invalid.")
        }
        return components
    }

    private static func value(_ reminder: EKReminder) -> ExtensionWire.Reminder {
        let due = reminder.dueDateComponents.flatMap { day -> String? in
            guard let y = day.year, let m = day.month, let d = day.day else { return nil }
            return String(format: "%04d-%02d-%02d", y, m, d)
        }
        return .init(
            id: reminder.calendarItemIdentifier, title: reminder.title ?? "", due: due,
            completed: reminder.isCompleted)
    }
}
