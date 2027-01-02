import Foundation

/// What Settings asks the main app to change about one extension.
nonisolated enum ExtensionCall: Codable, Sendable {
    enum Outcome: Codable, Sendable {
        case success, failure, cleanupFailed
    }

    case refreshCatalog
    case checkForUpdates
    case install(id: String, version: String, sha256: String)
    case cancelInstall(id: String)
    case updateAll
    case setPinned(id: String, pinned: Bool)
    case setEnabled(id: String, enabled: Bool)
    case edit(id: String, change: ExtensionEdit)
    case uninstall(id: String)
}

nonisolated enum ExtensionInstallation: Codable, Sendable, Equatable {
    enum Failure: Error, Codable, Sendable {
        case download, invalidPackage, invalidSignature, storage, changed
    }

    case queued, downloading(fraction: Double), verifying, waitingForExit, cancelled, removing
    case installed(version: String)
    case failed(Failure)
}

nonisolated enum ExtensionEdit: Codable, Sendable {
    case text(String, String)
    case checkbox(String, Bool)
    case file(String, ExtensionRecord.FilePreference?)
    case secret(String, String)
    case menuBar(String, Bool)
    case refresh(String, Bool)
}
