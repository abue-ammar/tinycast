import Foundation

/// One case per cause: a single "nothing selected" tells a reader to select what they selected.
enum QuickActionFailure: LocalizedError, Equatable {
    case needsAccessibility(permission: String)
    case noTarget
    /// The app answered but exposes no focused text element — Chromium before its tree is built.
    case unreadableApp(String?)
    case noSelection
    case tooLong

    var errorDescription: String? {
        switch self {
        case .needsAccessibility(let permission):
            return String(localized: "Allow Tinycast under “\(permission)” in System Settings.")
        case .noTarget:
            return String(localized: "Select text in another app first.")
        case .unreadableApp(let name?):
            return String(localized: "\(name) doesn't share its text with Tinycast.")
        case .unreadableApp(nil):
            return String(localized: "That app doesn't share its text with Tinycast.")
        case .noSelection:
            return String(localized: "Select some text first.")
        case .tooLong:
            return String(localized: "That selection is too long to work on.")
        }
    }

    /// The only failure with somewhere to send the reader, and so the only one worth a dialog.
    var opensAccessibilitySettings: Bool {
        if case .needsAccessibility = self { return true }
        return false
    }
}
