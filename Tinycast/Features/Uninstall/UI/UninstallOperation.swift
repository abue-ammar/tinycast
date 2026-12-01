import Foundation

@MainActor
struct UninstallOperation {
    let confirm: @MainActor (String, String) async -> Bool
    let quit: @MainActor (String, URL) async -> Bool
    let moveToTrash: @MainActor ([UninstallCandidate]) async -> UninstallReport
    let showNotice: @MainActor (String, String) async -> Void

    func perform(
        app: AppEntry, items: [UninstallCandidate], isRunning: Bool, session: UninstallSession
    ) async -> UninstallReport? {
        let size = MeasuredSize(bytes: items.reduce(0) { $0 + ($1.size?.bytes ?? 0) }).formatted
        var message = String(
            localized: """
                \(items.count) items (\(size)) will be moved to the Trash, where you can put them \
                back.
                """)
        if isRunning { message += " " + String(localized: "\(app.name) will quit first.") }
        guard await confirm(String(localized: "Uninstall “\(app.name)”?"), message) else { return nil }

        session.setTrashing(true)
        // An app still quitting rewrites its saved state and preferences behind the trash.
        if let bundleID = app.bundleID, await !quit(bundleID, app.url) {
            session.setTrashing(false)
            await showNotice(
                String(localized: "Nothing Was Moved"),
                String(localized: "\(app.name) didn’t quit. Quit it, then try again."))
            return nil
        }
        let report = await moveToTrash(items)
        session.setTrashing(false)
        return report
    }
}
