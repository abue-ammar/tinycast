import AppKit
import UserNotifications

/// What an extension asks the main app to do, checked against Tinycast's permissions each time.
@MainActor
struct ExtensionHostCallRunner {
    typealias Reply = Result<ExtensionWire.Value?, ExtensionWire.HostCallError>
    typealias Dismiss = @MainActor () -> Void
    typealias Interaction = @MainActor (@escaping @MainActor (Bool) -> Void) -> Dismiss?
    typealias ConfirmationPresenter =
        @MainActor (
            _ title: String, _ message: String, _ destructiveLabel: String,
            _ onChoice: @escaping @MainActor (Bool) -> Void
        ) -> Dismiss?

    enum Outcome {
        case reply(Reply)
        case interaction(Interaction)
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
    let deadlines: ExtensionDeadlineScheduler
    let paste: (String) -> Void
    let selectedText: () -> String?
    var isAccessibilityTrusted: () -> Bool = Permissions.isAccessibilityTrusted
    var authorizeDeadlineNotifications: @MainActor () async -> Bool = {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]))
            == true
    }

    /// `showsUI` is false for a run the user didn't start, which may not touch the screen.
    func perform(
        _ call: ExtensionWire.HostCall, from command: ExtensionCommandID, showsUI: Bool,
        allowsNotifications: Bool = false
    ) -> Outcome {
        if !showsUI, let error = Self.backgroundDenial(for: call) {
            return .reply(.failure(error))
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
            return .interaction { onChoice in
                presentConfirmation(title, message, destructiveLabel, onChoice)
            }
        case .scheduleDeadline(let deadline):
            if deadline.notification != nil, !allowsNotifications {
                return failure("Declare notifications in the extension manifest to post a deadline alert.")
            }
            return changeDeadline { try deadlines.schedule(deadline, for: command.extensionID) }
        case .cancelDeadline(let id, let generation):
            return changeDeadline {
                try deadlines.cancel(id: id, generation: generation, for: command.extensionID)
            }
        case .requestDeadlineNotifications:
            guard allowsNotifications else {
                return failure("Declare notifications in the extension manifest to request authorization.")
            }
            return .interaction { complete in
                let task = Task {
                    let allowed = await authorizeDeadlineNotifications()
                    if !Task.isCancelled { complete(allowed) }
                }
                return { task.cancel() }
            }
        case .open(let url):
            guard url.scheme?.lowercased() == "https" else { return failure("Only https URLs open.") }
            return NSWorkspace.shared.open(url) ? .reply(.success(nil)) : failure("The URL didn't open.")
        case .closePalette:
            closePalette()
            return .reply(.success(nil))
        case .navigate, .clearQuery:
            return .reply(.failure(.foregroundRequired))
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

    private static func backgroundDenial(for call: ExtensionWire.HostCall) -> ExtensionWire.HostCallError? {
        switch call {
        case .confirm, .scheduleDeadline, .cancelDeadline, .requestDeadlineNotifications, .navigate,
            .clearQuery:
            .foregroundRequired
        case .paste, .showHUD, .open, .closePalette, .openPermissionSettings, .openSettings,
            .launch(_, _, false):
            .failure(message: "A run the user didn't start shows no UI.")
        case .copy, .readClipboard, .selectedText, .setSubtitle, .invalidateMenuBar, .launch(_, _, true):
            nil
        }
    }

    private static func needsAccessibility(_ call: ExtensionWire.HostCall) -> Bool {
        switch call {
        case .paste, .selectedText: true
        case .copy, .readClipboard, .showHUD, .confirm, .open, .closePalette, .openPermissionSettings,
            .openSettings,
            .launch, .setSubtitle, .invalidateMenuBar, .scheduleDeadline, .cancelDeadline,
            .requestDeadlineNotifications, .navigate, .clearQuery:
            false
        }
    }

    private func changeDeadline(_ change: () throws -> Void) -> Outcome {
        do {
            try change()
            return .reply(.success(nil))
        } catch let error as ExtensionWire.HostCallError {
            return .reply(.failure(error))
        } catch {
            return failure("Tinycast couldn't save the deadline.")
        }
    }

    /// Diagnostics for the extension, not text Tinycast shows, so they stay unlocalized.
    private func failure(_ message: String) -> Outcome {
        .reply(.failure(.failure(message: message)))
    }
}
