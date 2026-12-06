import Foundation

#if DEBUG
    nonisolated struct ExtensionDeveloperLog: Codable, Equatable, Sendable {
        let commandTitle: String
        let output: String
    }
#endif
