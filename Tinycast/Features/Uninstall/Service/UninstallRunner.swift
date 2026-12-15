import Foundation

struct UninstallFailedItem: Hashable, Sendable {
    let name: String
    let reason: String
}

struct UninstallReport: Sendable {
    let trashed: [UninstallCandidate]
    let failed: [UninstallFailedItem]

    var trashedCount: Int { trashed.count }
    var freedBytes: Int64 { trashed.reduce(0) { $0 + ($1.size?.bytes ?? 0) } }
    var hasFailures: Bool { !failed.isEmpty }
    /// Gates the reference cleanup: a leftovers-only run leaves the app installed.
    var removedBundle: Bool { trashed.contains { $0.evidence == .bundle } }
}

/// `trashItem` is the only removal call here, so an uninstall stays undoable.
enum UninstallRunner {
    @concurrent
    static func moveToTrash(_ candidates: [UninstallCandidate]) async -> UninstallReport {
        let environment = UninstallEnvironment(
            home: NSHomeDirectory(), hasFullDiskAccess: Permissions.hasFullDiskAccess())
        return moveToTrash(candidates, environment: environment) { url in
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
    }

    static func moveToTrash(
        _ candidates: [UninstallCandidate], environment: UninstallEnvironment, trash: (URL) throws -> Void
    ) -> UninstallReport {
        // A locked candidate should never have been checked; skip rather than attempt.
        let removable = candidates.filter { !$0.isLocked }
        // Bundle last, so a partial failure leaves it there to re-run from.
        let ordered =
            removable.filter { $0.evidence != .bundle } + removable.filter { $0.evidence == .bundle }

        var trashed: [UninstallCandidate] = []
        var failed: [UninstallFailedItem] = []
        for candidate in ordered {
            if !environment.hasFullDiskAccess,
                UninstallProtectionRules.isTCCProtected(path: candidate.path, home: environment.home),
                let reason = UninstallProtection.needsFullDiskAccess.lockReason
            {
                failed.append(UninstallFailedItem(name: candidate.name, reason: reason))
                continue
            }
            do {
                try trash(candidate.url)
                trashed.append(candidate)
            } catch {
                failed.append(
                    UninstallFailedItem(
                        name: candidate.name, reason: error.localizedDescription))
            }
        }
        return UninstallReport(trashed: trashed, failed: failed)
    }
}
