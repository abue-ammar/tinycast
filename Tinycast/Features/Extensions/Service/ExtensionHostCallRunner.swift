import AppKit
import CoreAudio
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
    typealias ToastPresenter =
        @MainActor (
            _ toast: ExtensionWire.Toast, _ announce: Bool,
            _ onDismiss: @escaping @MainActor (_ actionSelected: Bool) -> Void
        ) -> Dismiss

    enum Outcome {
        case reply(Reply)
        case interaction(Interaction)
        case asyncReply(keepsVisible: Bool, cancellation: Reply = .success(nil), @MainActor () async -> Reply)
    }

    let closePalette: () -> Void
    let openPermissionSettings: () -> Void
    let openSettings: (_ extensionID: String) -> Void
    /// False when no run started, such as for a command it lacks or a menu bar item it hides.
    let launch:
        (
            _ command: ExtensionCommandID, _ arguments: [String: String], _ context: String?,
            _ inBackground: Bool
        ) -> Bool
    let setSubtitle: (_ command: ExtensionCommandID, _ subtitle: String?) -> Void
    let invalidateMenuBar: (_ command: ExtensionCommandID) -> Bool
    let showMessage: (String) -> Void
    let presentConfirmation: ConfirmationPresenter
    let presentToast: ToastPresenter
    let deadlines: ExtensionDeadlineScheduler
    let power: ExtensionPowerScheduler
    let authorization: ExtensionAuthorizationManager
    let files: ExtensionFileAccess
    var pasteTarget: () -> InjectionTarget?
    let paste: (String, InjectionTarget) -> Void
    var selectedText: () -> AccessibilityText.Selection
    var clipboard: ExtensionClipboard?
    var filePasteTarget: (ExtensionCommandID, UUID) -> NSRunningApplication? = { _, _ in nil }
    var postPaste: (pid_t) -> Bool = { Paster.postCommandV(toPid: $0) }
    var colorSampler = ExtensionColorSampler()
    var processes = ExtensionProcessController()
    var automationTarget: @MainActor (String, Bool) async throws -> ExtensionWire.AutomationTarget =
        { try await ExtensionAutomationAccess.target($0, requestPermission: $1) }
    var canPaste: (NSRunningApplication) -> Bool = { Paster.canSendCommand(to: $0, prompt: false) }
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
            guard permissions.contains(.clipboardRead) else {
                return failure("Declare clipboard-read in the extension manifest to read clipboard text.")
            }
            let text = clipboard?.readText()
            return .reply(.success(text.map(ExtensionWire.Value.text)))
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
        case .requestReminderAccess:
            return reminderReply(permissions, keepsVisible: true) {
                .bool(try await ExtensionReminders.requestAccess())
            }
        case .reminderLists:
            return reminderReply(permissions) { try Self.encodedValue(await ExtensionReminders.lists()) }
        case .reminders(let list):
            return reminderReply(permissions) {
                try Self.encodedValue(await ExtensionReminders.reminders(in: list))
            }
        case .createReminder(let list, let title, let due):
            return reminderReply(permissions) {
                try Self.encodedValue(await ExtensionReminders.create(in: list, title: title, due: due))
            }
        case .completeReminder(let list, let id):
            return reminderReply(permissions) {
                try Self.encodedValue(await ExtensionReminders.complete(id, in: list))
            }
        case .recognizeClipboardImage:
            guard permissions.contains(.clipboardRead), let clipboard else {
                return failure("Declare clipboard-read to recognize a clipboard image.")
            }
            return nativeReply { try await clipboard.recognizeImage().map(ExtensionWire.Value.text) }
        case .recognizeScreenRegion:
            guard permissions.contains(.screenCapture) else {
                return failure("Declare screen-capture to select a screen region.")
            }
            return nativeReply(keepsVisible: true, cancellation: .success(nil)) {
                try await ExtensionImageOperations.recognizeRegion().map(ExtensionWire.Value.text)
            }
        case .createQRCode(let text):
            guard let dataFolder else { return .reply(.failure(.fileUnavailable)) }
            return nativeReply { .text(try await ExtensionImageOperations.qrCode(text, in: dataFolder)) }
        case .convertImage(let name, let format):
            guard let dataFolder else { return .reply(.failure(.fileUnavailable)) }
            return nativeReply {
                .text(try await ExtensionImageOperations.convert(name, in: dataFolder, to: format))
            }
        case .recognizeImage(let name):
            guard let dataFolder else { return .reply(.failure(.fileUnavailable)) }
            return nativeReply { .text(try await ExtensionImageOperations.recognize(name, in: dataFolder)) }
        case .sampleColor:
            return nativeReply(keepsVisible: true, cancellation: .success(nil)) {
                try await colorSampler.sample().map(ExtensionWire.Value.text)
            }
        case .audioOutputs, .setAudioOutput:
            guard permissions.contains(.audioOutput) else {
                return failure("Declare audio-output in the extension manifest to use audio output devices.")
            }
            return nativeReply(keepsVisible: true) {
                if case .setAudioOutput(let uid) = call {
                    try await ExtensionAudioOutput.select(uid: uid)
                    return nil
                }
                return try Self.encodedValue(await ExtensionAudioOutput.devices())
            }
        case .batteryStatus:
            guard permissions.contains(.powerTelemetry) else {
                return failure("Declare power-telemetry in the extension manifest to read battery status.")
            }
            return nativeReply {
                try await ExtensionPowerSystem.batteryStatus().map(Self.encodedValue)
            }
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
        case .selectFiles(let source):
            guard permissions.contains(.fileAccess) else { return fileDisclosureFailure }
            return fileReply(keepsVisible: true) {
                try Self.encodedValue(await files.selectFiles(from: source, for: command.extensionID))
            }
        case .selectedFile(let target):
            guard permissions.contains(.fileAccess) else { return fileDisclosureFailure }
            return fileReply {
                try await files.selected(target, for: command.extensionID, command: command.command)
                    .map { .text($0.absoluteString) }
            }
        case .fileOperation(let operation, let target):
            guard permissions.contains(.fileAccess) else { return fileDisclosureFailure }
            if operation == .openWith, !permissions.contains(.openApplications) {
                return applicationDisclosureFailure
            }
            return fileReply(keepsVisible: operation == .trash || operation == .openWith) {
                .bool(
                    try await files.perform(
                        operation, on: target, for: command.extensionID, command: command.command))
            }
        case .editFiles(let operation, let folder, let names, let newName):
            guard permissions.contains(.fileAccess) else { return fileDisclosureFailure }
            return fileReply(keepsVisible: true) {
                guard
                    let results = try await files.edit(
                        operation, in: folder, names: names, newName: newName,
                        for: command.extensionID, command: command.command)
                else { return nil }
                return try Self.encodedValue(results)
            }
        case .exportFile(let stagedName, let name):
            guard permissions.contains(.fileAccess), let dataFolder else { return fileDisclosureFailure }
            return fileReply(keepsVisible: true) {
                try await files.export(stagedName, as: name, from: dataFolder).map {
                    .text($0.absoluteString)
                }
            }
        case .openInApplication(let bundleID, let target):
            guard permissions.contains(.openApplications) else { return applicationDisclosureFailure }
            if case .file = target, !permissions.contains(.fileAccess) { return fileDisclosureFailure }
            return fileReply {
                try await files.open(
                    target, in: bundleID, for: command.extensionID, command: command.command,
                    hidePalette: closePalette)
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
        case .navigate, .popScreen, .clearQuery, .returnToLauncher,
            .showToast, .updateToast, .waitForToastAction, .dismissToast:
            return .reply(.failure(.foregroundRequired))
        case .openPermissionSettings:
            openPermissionSettings()
            return .reply(.success(nil))
        case .openSettings:
            openSettings(command.extensionID)
            return .reply(.success(nil))
        case .launch(let name, let arguments, let context, let inBackground, _):
            let target = ExtensionCommandID(extensionID: command.extensionID, command: name)
            guard launch(target, arguments, context, inBackground) else {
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
            guard permissions.contains(.paste) else {
                return failure("Declare paste in the extension manifest to paste text.")
            }
            guard let target = pasteTarget() else { return .reply(.failure(.applicationUnavailable)) }
            if let app = target.externalApp {
                guard !app.isTerminated else { return .reply(.failure(.applicationUnavailable)) }
                guard canPaste(app) else { return .reply(.failure(.permissionOff)) }
            }
            paste(text, target)
            return .reply(.success(nil))
        case .pasteFile(let name, let byteCount, let action):
            guard let dataFolder, ExtensionFileBookmark.isFilename(name), name.utf8.count <= 255 else {
                return .reply(.failure(.fileUnavailable))
            }
            return pasteFile(for: command, action: action, permissions: permissions, byteCount: byteCount) {
                dataFolder.appending(path: name, directoryHint: .notDirectory)
            }
        case .pasteSelectedFile(let file, let action):
            guard permissions.contains(.fileAccess) else { return fileDisclosureFailure }
            return pasteFile(for: command, action: action, permissions: permissions) {
                try await files.selected(file, for: command.extensionID, command: command.command)
            }
        case .selectedText:
            guard permissions.contains(.accessibility) else {
                return failure("Declare accessibility in the extension manifest to read selected text.")
            }
            switch selectedText() {
            case .denied, .secure: return .reply(.failure(.permissionOff))
            case .text(let text): return .reply(.success(.text(text)))
            case .empty, .noFocusedElement: return .reply(.success(nil))
            }
        }
    }

    private static func backgroundDenial(for call: ExtensionWire.HostCall) -> ExtensionWire.HostCallError? {
        switch call {
        case .confirm, .authorize, .signOut, .scheduleDeadline, .cancelDeadline,
            .requestDeadlineNotifications, .navigate, .popScreen, .clearQuery, .returnToLauncher,
            .chooseFile, .finderSelection, .selectFiles, .fileOperation, .editFiles, .exportFile,
            .openInApplication,
            .copyFile, .copyPNG, .pasteFile, .pasteSelectedFile, .automationTarget(_, true),
            .powerApplications, .setPowerAssertion, .releasePowerAssertion, .processAction,
            .sampleColor, .audioOutputs, .setAudioOutput, .requestReminderAccess, .createReminder,
            .completeReminder, .recognizeScreenRegion, .recognizeClipboardImage, .createQRCode, .convertImage,
            .recognizeImage, .showToast, .updateToast, .waitForToastAction, .dismissToast:
            .foregroundRequired
        case .paste, .showHUD, .open, .closePalette, .openPermissionSettings, .openSettings,
            .launch(_, _, _, false, _):
            .failure(message: "A run the user didn't start shows no UI.")
        case .copy, .readClipboard, .selectedText, .setSubtitle, .invalidateMenuBar,
            .accessToken, .selectedFile, .launch(_, _, _, true, _), .automationTarget(_, false), .powerStatus,
            .batteryStatus, .reminderLists, .reminders:
            nil
        }
    }

    private func pasteFile(
        for command: ExtensionCommandID, action: UUID, permissions: [ExtensionPermission],
        byteCount: Int? = nil, source: @escaping @MainActor () async throws -> URL?
    ) -> Outcome {
        guard permissions.contains(.paste) else {
            return failure("Declare paste in the extension manifest to paste a file.")
        }
        guard let clipboard, let target = filePasteTarget(command, action), !target.isTerminated else {
            return .reply(.failure(.applicationUnavailable))
        }
        guard canPaste(target) else { return .reply(.failure(.permissionOff)) }
        let pid = target.processIdentifier
        func validateDestination() throws {
            try Task.checkCancellation()
            guard !target.isTerminated, filePasteTarget(command, action) == target,
                NSRunningApplication(processIdentifier: pid) == target
            else { throw ExtensionWire.HostCallError.applicationUnavailable }
            guard canPaste(target) else { throw ExtensionWire.HostCallError.permissionOff }
        }
        return fileReply(cancellation: .failure(.foregroundRequired)) {
            try Task.checkCancellation()
            guard let url = try await source() else { throw ExtensionWire.HostCallError.fileUnavailable }
            let paste = ExtensionClipboard.Paste(
                byteCount: byteCount,
                validate: {
                    guard try await source() == url else { throw ExtensionWire.HostCallError.fileUnavailable }
                    try validateDestination()
                },
                post: {
                    try validateDestination()
                    guard postPaste(pid) else { throw ExtensionWire.HostCallError.applicationUnavailable }
                })
            try await clipboard.copyFile(
                url.lastPathComponent, from: url.deletingLastPathComponent(), paste: paste)
            return nil
        }
    }

    nonisolated private static func encodedValue(_ value: some Encodable) throws -> ExtensionWire.Value {
        let data = try JSONEncoder().encode(value)
        guard data.count <= (ExtensionWire.maximumFrameBytes - 4096) / 2 else {
            throw ExtensionWire.HostCallError.failure(
                message: "The result is too large to send to the extension.")
        }
        return .text(String(decoding: data, as: UTF8.self))
    }

    private func reminderReply(
        _ permissions: [ExtensionPermission], keepsVisible: Bool = false,
        _ operation: @escaping @MainActor () async throws -> ExtensionWire.Value?
    ) -> Outcome {
        guard permissions.contains(.reminders) else {
            return failure("Declare reminders in the extension manifest.")
        }
        return nativeReply(keepsVisible: keepsVisible, operation)
    }

    private func nativeReply(
        keepsVisible: Bool = false,
        cancellation: Reply = .failure(.failure(message: "The request was canceled.")),
        _ operation: @escaping @MainActor () async throws -> ExtensionWire.Value?
    ) -> Outcome {
        .asyncReply(keepsVisible: keepsVisible, cancellation: cancellation) {
            do {
                try Task.checkCancellation()
                return .success(try await operation())
            } catch is CancellationError {
                return cancellation
            } catch let error as ExtensionWire.HostCallError {
                return .failure(error)
            } catch let error as AudioHardwareError {
                return .failure(ExtensionAudioOutput.failure(error))
            } catch {
                return .failure(.failure(message: "Tinycast could not complete the request."))
            }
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

    private var applicationDisclosureFailure: Outcome {
        failure("Declare open-applications in the extension manifest to open another app.")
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
