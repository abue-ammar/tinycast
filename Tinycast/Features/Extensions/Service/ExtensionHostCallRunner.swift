import AppKit

/// What an extension asks the main app to do, checked against Tinycast's permissions each time.
@MainActor
struct ExtensionHostCallRunner {
    typealias Reply = Result<ExtensionWire.Value?, ExtensionWire.HostCallError>
    typealias Dismiss = @MainActor () -> Void
    typealias PresentConfirmation = @MainActor (@escaping @MainActor (Bool) -> Void) -> Dismiss?
    typealias ConfirmationPresenter =
        @MainActor (
            _ title: String, _ message: String, _ destructiveLabel: String,
            _ onChoice: @escaping @MainActor (Bool) -> Void
        ) -> Dismiss?

    enum Outcome {
        case reply(Reply)
        case confirmation(PresentConfirmation)
    }

    let closePalette: () -> Void
    let openPermissionSettings: () -> Void
    let openSettings: (_ extensionID: String) -> Void
    /// False when no run started, such as for a command it lacks or a menu bar item it hides.
    let launch: (_ command: ExtensionCommandID, _ context: String?, _ inBackground: Bool) -> Bool
    let setSubtitle: (_ command: ExtensionCommandID, _ subtitle: String?) -> Void
    let invalidateMenuBar: (_ command: ExtensionCommandID) -> Bool
    let showMessage: (String) -> Void
    let presentConfirmation: ConfirmationPresenter
    let paste: (String) -> Void
    let selectedText: () -> String?
    var isAccessibilityTrusted: () -> Bool = Permissions.isAccessibilityTrusted

    /// `showsUI` is false for a run the user didn't start, which may not touch the screen.
    func perform(
        _ call: ExtensionWire.HostCall, from command: ExtensionCommandID, showsUI: Bool
    ) -> Outcome {
        guard showsUI || !Self.touchesScreen(call) else {
            if case .confirm = call { return .reply(.failure(.foregroundRequired)) }
            return failure("A run the user didn't start shows no UI.")
        }
        guard !Self.needsAccessibility(call) || isAccessibilityTrusted() else {
            return .reply(.failure(.permissionOff))
        }
        switch call {
        case .copy(let text):
            return Paster.copyPlainText(text)
                ? .reply(.success(nil)) : failure("The clipboard refused the text.")
        case .readClipboard:
            return .reply(
                .success(NSPasteboard.general.string(forType: .string).map(ExtensionWire.Value.text)))
        case .showHUD(let text):
            showMessage(text)
            return .reply(.success(nil))
        case .confirm(let title, let message, let destructiveLabel):
            return .confirmation { onChoice in
                presentConfirmation(title, message, destructiveLabel, onChoice)
            }
        case .open(let url):
            guard url.scheme?.lowercased() == "https" else { return failure("Only https URLs open.") }
            return NSWorkspace.shared.open(url) ? .reply(.success(nil)) : failure("The URL didn't open.")
        case .closePalette:
            closePalette()
            return .reply(.success(nil))
        case .openPermissionSettings:
            openPermissionSettings()
            return .reply(.success(nil))
        case .openSettings:
            openSettings(command.extensionID)
            return .reply(.success(nil))
        case .launch(let name, let context, let inBackground):
            let target = ExtensionCommandID(extensionID: command.extensionID, command: name)
            guard launch(target, context, inBackground) else {
                return failure("\(name) didn't start.")
            }
            return .reply(.success(nil))
        case .setSubtitle(let subtitle):
            setSubtitle(command, subtitle)
            return .reply(.success(nil))
        case .invalidateMenuBar(let name):
            let target = ExtensionCommandID(
                extensionID: command.extensionID, command: name ?? command.command)
            guard invalidateMenuBar(target) else {
                return failure("\(target.command) has no menu bar snapshot.")
            }
            return .reply(.success(nil))
        case .paste(let text):
            paste(text)
            return .reply(.success(nil))
        case .selectedText:
            return .reply(.success(selectedText().map(ExtensionWire.Value.text)))
        }
    }

    private static func touchesScreen(_ call: ExtensionWire.HostCall) -> Bool {
        switch call {
        case .paste, .showHUD, .confirm, .open, .closePalette, .openPermissionSettings, .openSettings: true
        case .launch(_, _, let inBackground): !inBackground
        case .copy, .readClipboard, .selectedText, .setSubtitle, .invalidateMenuBar: false
        }
    }

    private static func needsAccessibility(_ call: ExtensionWire.HostCall) -> Bool {
        switch call {
        case .paste, .selectedText: true
        case .copy, .readClipboard, .showHUD, .confirm, .open, .closePalette, .openPermissionSettings,
            .openSettings,
            .launch, .setSubtitle, .invalidateMenuBar:
            false
        }
    }

    /// Diagnostics for the extension, not text Tinycast shows, so they stay unlocalized.
    private func failure(_ message: String) -> Outcome {
        .reply(.failure(.failure(message: message)))
    }
}
