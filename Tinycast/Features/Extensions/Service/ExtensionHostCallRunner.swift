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
        case asyncReply(keepsVisible: Bool, cancellation: Reply = .success(nil), @MainActor () async -> Reply)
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
    let power: ExtensionPowerScheduler
    let authorization: ExtensionAuthorizationManager
    let files: ExtensionFileAccess
    let paste: (String) -> Void
    let selectedText: () -> String?
    var clipboard: ExtensionClipboard?
    var processes = ExtensionProcessController()
    var automationTarget: @MainActor (String, Bool) async throws -> ExtensionWire.AutomationTarget =
        ExtensionAutomationAccess.target
    var isAccessibilityTrusted: () -> Bool = Permissions.isAccessibilityTrusted
    var authorizeDeadlineNotifications: @MainActor () async -> Bool = {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]))
            == true
    }

    /// `showsUI` is false for a run the user didn't start, which may not touch the screen.
    func perform(
        _ call: ExtensionWire.HostCall, from command: ExtensionCommandID, showsUI: Bool,
        permissions: [ExtensionPermission] = [], dataFolder: URL? = nil, automationTargets: [String] = []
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
        case .copyFile(let name), .copyPNG(let name):
            guard let clipboard, let dataFolder else { return .reply(.failure(.fileUnavailable)) }
            return fileReply(cancellation: .failure(.failure(message: "The clipboard copy was canceled."))) {
                if case .copyFile = call {
                    try await clipboard.copyFile(name, from: dataFolder)
                } else {
                    try await clipboard.copyPNG(name, from: dataFolder)
                }
                return nil
            }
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
        case .authorize(let configuration):
            guard permissions.contains(.network) else { return authorizationDisclosureFailure }
            return .asyncReply(keepsVisible: true, cancellation: .success(.bool(false))) {
                do {
                    let accepted = try await authorization.authorize(configuration, for: command.extensionID)
                    return .success(.bool(accepted))
                } catch { return authorizationFailure(error) }
            }
        case .accessToken(let configuration):
            guard permissions.contains(.network) else { return authorizationDisclosureFailure }
            return .asyncReply(keepsVisible: false) {
                do {
                    let token = try await authorization.accessToken(
                        for: configuration, of: command.extensionID)
                    return .success(token.map(ExtensionWire.Value.text))
                } catch is CancellationError {
                    return .success(nil)
                } catch { return authorizationFailure(error) }
            }
        case .signOut(let configuration):
            guard permissions.contains(.network) else { return authorizationDisclosureFailure }
            do {
                try authorization.signOut(of: configuration, for: command.extensionID)
                return .reply(.success(nil))
            } catch { return .reply(authorizationFailure(error)) }
        case .processAction(let action, let targets):
            guard permissions.contains(.processControl) else {
                return failure(
                    "Declare process-control in the extension manifest to control running processes.")
            }
            return .asyncReply(keepsVisible: true) {
                do {
                    guard let results = try await processes.perform(action, on: targets) else {
                        return .success(nil)
                    }
                    let data = try JSONEncoder().encode(results)
                    return .success(.text(String(decoding: data, as: UTF8.self)))
                } catch is CancellationError {
                    return .success(nil)
                } catch let error as ExtensionWire.HostCallError {
                    return .failure(error)
                } catch {
                    return .failure(.failure(message: "The process action couldn't be completed."))
                }
            }
        case .powerStatus:
            return powerReply(permissions) { try power.status(for: command.extensionID) }
        case .powerApplications:
            return powerReply(permissions) {
                try power.requireEnabled(command.extensionID)
                return ExtensionPowerSystem.applications()
            }
        case .setPowerAssertion(let assertion, let generation):
            return powerReply(permissions) {
                try power.set(assertion, generation: generation, for: command.extensionID)
            }
        case .releasePowerAssertion(let id, let generation):
            return powerReply(permissions) {
                try power.release(id: id, generation: generation, for: command.extensionID)
            }
        case .scheduleDeadline(let deadline):
            if deadline.notification != nil, !permissions.contains(.notifications) {
                return failure("Declare notifications in the extension manifest to post a deadline alert.")
            }
            return changeDeadline { try deadlines.schedule(deadline, for: command.extensionID) }
        case .cancelDeadline(let id, let generation):
            return changeDeadline {
                try deadlines.cancel(id: id, generation: generation, for: command.extensionID)
            }
        case .requestDeadlineNotifications:
            guard permissions.contains(.notifications) else {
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
        case .chooseFile(let kind, let selection):
            guard permissions.contains(.fileAccess) else { return fileDisclosureFailure }
            return fileReply(keepsVisible: true) {
                try await files.choose(kind, named: selection, for: command.extensionID).map {
                    .text($0.absoluteString)
                }
            }
        case .finderSelection(let selection):
            guard permissions.contains(.fileAccess) else { return fileDisclosureFailure }
            return fileReply(keepsVisible: true) {
                try await files.finderSelection(named: selection, for: command.extensionID).map {
                    .text($0.absoluteString)
                }
            }
        case .selectedFile(let target):
            guard permissions.contains(.fileAccess) else { return fileDisclosureFailure }
            return fileReply {
                try await files.selected(target, for: command.extensionID).map { .text($0.absoluteString) }
            }
        case .fileOperation(let operation, let target):
            guard permissions.contains(.fileAccess) else { return fileDisclosureFailure }
            return fileReply(keepsVisible: operation == .trash) {
                .bool(try await files.perform(operation, on: target, for: command.extensionID))
            }
        case .exportFile(let stagedName, let name):
            guard permissions.contains(.fileAccess), let dataFolder else { return fileDisclosureFailure }
            return fileReply(keepsVisible: true) {
                try await files.export(stagedName, as: name, from: dataFolder).map {
                    .text($0.absoluteString)
                }
            }
        case .openInApplication(let bundleID, let target):
            guard permissions.contains(.openApplications) else {
                return failure("Declare open-applications in the extension manifest to open another app.")
            }
            if case .file = target, !permissions.contains(.fileAccess) { return fileDisclosureFailure }
            return fileReply {
                try await files.open(
                    target, in: bundleID, for: command.extensionID, hidePalette: closePalette)
                return nil
            }
        case .automationTarget(let bundleID, let requestPermission):
            guard automationTargets.contains(bundleID) else {
                return failure("List this app in automationTargets to use macOS Automation.")
            }
            let cancellation: Reply = .failure(.failure(message: "The Automation request was canceled."))
            return .asyncReply(keepsVisible: requestPermission, cancellation: cancellation) {
                do {
                    let target = try await automationTarget(bundleID, requestPermission)
                    let text = String(decoding: try JSONEncoder().encode(target), as: UTF8.self)
                    return .success(.text(text))
                } catch is CancellationError {
                    return cancellation
                } catch let error as ExtensionWire.HostCallError {
                    return .failure(error)
                } catch {
                    return .failure(.failure(message: "Tinycast couldn't resolve the Automation target."))
                }
            }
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
        case .confirm, .authorize, .signOut, .scheduleDeadline, .cancelDeadline,
            .requestDeadlineNotifications, .navigate, .clearQuery, .chooseFile, .finderSelection,
            .fileOperation, .exportFile, .openInApplication, .copyFile, .copyPNG, .automationTarget(_, true),
            .powerApplications, .setPowerAssertion, .releasePowerAssertion, .processAction:
            .foregroundRequired
        case .paste, .showHUD, .open, .closePalette, .openPermissionSettings, .openSettings,
            .launch(_, _, false):
            .failure(message: "A run the user didn't start shows no UI.")
        case .copy, .readClipboard, .selectedText, .setSubtitle, .invalidateMenuBar,
            .accessToken, .selectedFile, .launch(_, _, true), .automationTarget(_, false), .powerStatus:
            nil
        }
    }

    private static func needsAccessibility(_ call: ExtensionWire.HostCall) -> Bool {
        switch call {
        case .paste, .selectedText: true
        case .copy, .copyFile, .copyPNG, .readClipboard, .showHUD, .confirm, .authorize, .accessToken,
            .signOut,
            .open, .chooseFile, .finderSelection, .selectedFile, .fileOperation, .exportFile,
            .openInApplication, .closePalette, .openPermissionSettings, .openSettings,
            .launch, .setSubtitle, .invalidateMenuBar, .scheduleDeadline, .cancelDeadline,
            .requestDeadlineNotifications, .navigate, .clearQuery, .automationTarget,
            .powerStatus, .powerApplications, .setPowerAssertion, .releasePowerAssertion, .processAction:
            false
        }
    }

    private func powerReply<Value: Encodable>(
        _ permissions: [ExtensionPermission], _ perform: () throws -> Value
    ) -> Outcome {
        guard permissions.contains(.powerAssertions) else {
            return failure("Declare power-assertions in the extension manifest to manage power assertions.")
        }
        do {
            let data = try JSONEncoder().encode(perform())
            return .reply(.success(.text(String(decoding: data, as: UTF8.self))))
        } catch let error as ExtensionWire.HostCallError {
            return .reply(.failure(error))
        } catch {
            return failure("Tinycast couldn't save the power assertion.")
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

    private var authorizationDisclosureFailure: Outcome {
        failure("Declare network access in the extension manifest to use account authorization.")
    }

    private var fileDisclosureFailure: Outcome {
        failure("Declare file-access in the extension manifest to use files outside its data folder.")
    }

    private func fileReply(
        keepsVisible: Bool = false, cancellation: Reply = .success(nil),
        _ operation: @escaping @MainActor () async throws -> ExtensionWire.Value?
    ) -> Outcome {
        .asyncReply(keepsVisible: keepsVisible, cancellation: cancellation) {
            do { return .success(try await operation()) } catch is CancellationError {
                return cancellation
            } catch let error as ExtensionWire.HostCallError {
                return .failure(error)
            } catch {
                let error = error as NSError
                switch (error.domain, error.code) {
                case (NSOSStatusErrorDomain, -1743), (NSOSStatusErrorDomain, -1744),
                    (NSCocoaErrorDomain, NSFileReadNoPermissionError),
                    (NSCocoaErrorDomain, NSFileWriteNoPermissionError):
                    return .failure(.fileAccessDenied)
                case (NSCocoaErrorDomain, NSFileReadNoSuchFileError),
                    (NSCocoaErrorDomain, NSFileNoSuchFileError):
                    return .failure(.fileUnavailable)
                default:
                    return .failure(.failure(message: "Tinycast couldn't finish the file operation."))
                }
            }
        }
    }

    private func authorizationFailure(_ error: any Error) -> Reply {
        let message =
            switch error as? MCPOAuth.Failure {
            case .invalidMetadata: "The account's OAuth configuration is invalid."
            case .signInRequired: "The authorization code expired or was rejected. Sign in again."
            case .signInInProgress: "Another sign-in is still waiting. Finish it first."
            case .listenerUnavailable: "Sign-in could not open loopback port 4962. Try again."
            case .timedOut: "Sign-in timed out. Try again."
            default: "The account authorization request failed. Try again."
            }
        return .failure(.failure(message: message))
    }

    /// Diagnostics for the extension, not text Tinycast shows, so they stay unlocalized.
    private func failure(_ message: String) -> Outcome {
        .reply(.failure(.failure(message: message)))
    }
}
