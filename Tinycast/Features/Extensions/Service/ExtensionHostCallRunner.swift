import AppKit

/// What an extension asks the main app to do, checked against Tinycast's permissions each time.
@MainActor
struct ExtensionHostCallRunner {
    let closePalette: () -> Void
    let openPermissionSettings: () -> Void
    let showMessage: (String) -> Void
    let paste: (String) -> Void
    let selectedText: () -> String?
    var isAccessibilityTrusted: () -> Bool = Permissions.isAccessibilityTrusted

    /// `showsUI` is false for a run the user didn't start, which may not touch the screen.
    func perform(
        _ call: ExtensionWire.HostCall, showsUI: Bool
    ) -> Result<String?, ExtensionWire.HostCallError> {
        guard showsUI || !Self.touchesScreen(call) else {
            return failure("A run the user didn't start shows no UI.")
        }
        guard !Self.needsAccessibility(call) || isAccessibilityTrusted() else {
            return .failure(.permissionOff)
        }
        switch call {
        case .copy(let text):
            return Paster.copyPlainText(text) ? .success(nil) : failure("The clipboard refused the text.")
        case .readClipboard:
            return .success(NSPasteboard.general.string(forType: .string))
        case .showHUD(let text):
            showMessage(text)
            return .success(nil)
        case .open(let url):
            guard url.scheme?.lowercased() == "https" else { return failure("Only https URLs open.") }
            return NSWorkspace.shared.open(url) ? .success(nil) : failure("The URL didn't open.")
        case .closePalette:
            closePalette()
            return .success(nil)
        case .openPermissionSettings:
            openPermissionSettings()
            return .success(nil)
        case .paste(let text):
            paste(text)
            return .success(nil)
        case .selectedText:
            return .success(selectedText())
        }
    }

    private static func touchesScreen(_ call: ExtensionWire.HostCall) -> Bool {
        switch call {
        case .paste, .showHUD, .open, .closePalette, .openPermissionSettings: true
        case .copy, .readClipboard, .selectedText: false
        }
    }

    private static func needsAccessibility(_ call: ExtensionWire.HostCall) -> Bool {
        switch call {
        case .paste, .selectedText: true
        case .copy, .readClipboard, .showHUD, .open, .closePalette, .openPermissionSettings: false
        }
    }

    /// Diagnostics for the extension, not text Tinycast shows, so they stay unlocalized.
    private func failure(_ message: String) -> Result<String?, ExtensionWire.HostCallError> {
        .failure(.failure(message: message))
    }
}
