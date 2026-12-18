import Foundation

@MainActor
struct UninstallOperation {
    let confirm: @MainActor (String, String) async -> Bool
    let quit: @MainActor (String, URL) async -> Bool
    let moveToTrash: @MainActor ([UninstallCandidate]) async -> UninstallReport
    let showNotice: @MainActor (String, String) async -> Void
    let showMessage: @MainActor (String) -> Void

    func perform(
        app: AppEntry, items: [UninstallCandidate], isRunning: Bool, session: UninstallSession,
        onReport: @MainActor (UninstallReport) async -> Void
    ) async {
        let size = MeasuredSize(bytes: items.reduce(0) { $0 + ($1.size?.bytes ?? 0) }).formatted
        var message = String(
            localized: """
                \(items.count) items (\(size)) will be moved to the Trash, where you can put them \
                back.
                """, bundle: .tinycast)
        if isRunning { message += " " + String(localized: "\(app.name) will quit first.") }
        guard await confirm(String(localized: "Uninstall “\(app.name)”?"), message) else { return }

        session.setTrashing(true)
        // An app still quitting rewrites its saved state and preferences behind the trash.
        if let bundleID = app.bundleID, await !quit(bundleID, app.url) {
            session.setTrashing(false)
            await showNotice(
                String(localized: "Nothing Was Moved"),
                String(localized: "\(app.name) didn’t quit. Quit it, then try again."))
            return
        }
        let report = await moveToTrash(items)
        session.setTrashing(false)
        await onReport(report)
        await presentReport(report)
    }

    private func presentReport(_ report: UninstallReport) async {
        guard report.hasFailures else {
            guard report.trashedCount > 0 else { return }
            let freed = MeasuredSize(bytes: report.freedBytes).formatted
            showMessage(
                String(
                    localized: "Moved \(report.trashedCount) items to the Trash · \(freed)", bundle: .tinycast
                ))
            return
        }
        let listed = report.failed.prefix(5).map { "\($0.name) — \($0.reason)" }
        let remaining = report.failed.count - listed.count
        await showNotice(
            report.trashedCount > 0
                ? String(localized: "Some Items Weren’t Moved") : String(localized: "Nothing Was Moved"),
            listed.joined(separator: "\n")
                + (remaining > 0 ? "\n" + String(localized: "and \(remaining) more.", bundle: .tinycast) : "")
        )
    }
}
