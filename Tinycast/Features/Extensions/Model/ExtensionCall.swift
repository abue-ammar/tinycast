import Foundation

/// What Settings asks the main app to change about one extension.
nonisolated enum ExtensionCall: Codable, Sendable {
    case save(id: String, record: ExtensionRecord, secrets: [String: String])
    case uninstall(id: String)
}
