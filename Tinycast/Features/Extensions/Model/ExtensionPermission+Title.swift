import Foundation

nonisolated extension ExtensionPermission {
    var title: String {
        switch self {
        case .network: String(localized: "Connects to the network")
        case .clipboardRead: String(localized: "Reads the clipboard")
        case .paste: String(localized: "Pastes into the frontmost app")
        case .accessibility: String(localized: "Reads selected text and controls the frontmost app")
        case .notifications: String(localized: "Posts deadline notifications")
        }
    }

    var needsAccessibility: Bool {
        switch self {
        case .paste, .accessibility: true
        case .network, .clipboardRead, .notifications: false
        }
    }
}
