import Foundation

/// What Settings asks the main app to change about one extension.
nonisolated enum ExtensionCall: Codable, Sendable {
    case setEnabled(id: String, enabled: Bool)
    case edit(id: String, change: ExtensionEdit)
    case uninstall(id: String)
}

nonisolated enum ExtensionEdit: Codable, Sendable {
    case text(String, String)
    case checkbox(String, Bool)
    case file(String, ExtensionRecord.FilePreference?)
    case secret(String, String)
    case menuBar(String, Bool)
    case refresh(String, Bool)
}
