import AppKit

/// What an extension asks the main app to do, checked against Tinycast's permissions each time.
@MainActor
struct ExtensionHostCallRunner {
    let closePalette: () -> Void
    let openPermissionSettings: () -> Void
    let openSettings: (_ extensionID: String) -> Void
    /// False when no run started, such as for a command it lacks or a menu bar item it hides.
    let launch: (_ command: ExtensionCommandID, _ context: String?, _ inBackground: Bool) -> Bool
    let setSubtitle: (_ command: ExtensionCommandID, _ subtitle: String?) -> Void
    let invalidateMenuBar: (_ command: ExtensionCommandID) -> Bool
    let showMessage: (String) -> Void
    let paste: (String) -> Void
    let selectedText: () -> String?
    var isAccessibilityTrusted: () -> Bool = Permissions.isAccessibilityTrusted

    /// `showsUI` is false for a run the user didn't start, which may not touch the screen.
    func perform(
        _ call: ExtensionWire.HostCall, from command: ExtensionCommandID, showsUI: Bool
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
        case .openSettings:
            openSettings(command.extensionID)
            return .success(nil)
        case .launch(let name, let context, let inBackground):
            let target = ExtensionCommandID(extensionID: command.extensionID, command: name)
            guard launch(target, context, inBackground) else {
                return failure("\(name) didn't start.")
            }
            return .success(nil)
        case .setSubtitle(let subtitle):
            setSubtitle(command, subtitle)
            return .success(nil)
        case .invalidateMenuBar(let name):
            let target = ExtensionCommandID(
                extensionID: command.extensionID, command: name ?? command.command)
            guard invalidateMenuBar(target) else {
                return failure("\(target.command) has no menu bar snapshot.")
            }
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
        case .paste, .showHUD, .open, .closePalette, .openPermissionSettings, .openSettings: true
        case .launch(_, _, let inBackground): !inBackground
        case .copy, .readClipboard, .selectedText, .setSubtitle, .invalidateMenuBar: false
        }
    }

    private static func needsAccessibility(_ call: ExtensionWire.HostCall) -> Bool {
        switch call {
        case .paste, .selectedText: true
        case .copy, .readClipboard, .showHUD, .open, .closePalette, .openPermissionSettings, .openSettings,
            .launch, .setSubtitle, .invalidateMenuBar:
            false
        }
    }

    /// Diagnostics for the extension, not text Tinycast shows, so they stay unlocalized.
    private func failure(_ message: String) -> Result<String?, ExtensionWire.HostCallError> {
        .failure(.failure(message: message))
    }
}
