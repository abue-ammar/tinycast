import AppKit
import Carbon.HIToolbox
import Testing

@testable import Tinycast

@MainActor
struct ExtensionHostCallTests {
    private final class Effects {
        var pasted: [String] = []
        var messages: [String] = []
        var selectionReads = 0
        var permissionSettingsOpened = 0
        var settingsOpened: [String] = []
        var launches: [(command: ExtensionCommandID, context: String?, inBackground: Bool)] = []
        var subtitles: [ExtensionCommandID: String?] = [:]
        var invalidated: [ExtensionCommandID] = []
    }

    private static let caller = ExtensionCommandID(extensionID: "hello", command: "log-run")
    private let effects = Effects()
    private let scratch: ScratchDirectory
    private let deadlines: ExtensionDeadlineScheduler
    private let power: ExtensionPowerScheduler
    private let authorization: ExtensionAuthorizationManager
    private let files: ExtensionFileAccess

    init() throws {
        scratch = try ScratchDirectory("extension-host-calls")
        deadlines = ExtensionDeadlineScheduler(
            fileURL: scratch.url.appending(path: "deadlines.json"),
            notify: { _, _, _ in Issue.record("Unexpected notification") }, onChange: {})
        deadlines.setExtensions([Self.caller.extensionID: "Hello"])
        power = ExtensionPowerScheduler(
            fileURL: scratch.url.appending(path: "power.json"), runningBundleIDs: { [] },
            acquire: { _, _ in 1 }, release: { _ in }, observePower: { _ in nil })
        power.setExtensions([Self.caller.extensionID])
        let installed = InstalledExtensionStore(
            fileURL: scratch.url.appending(path: "installed.json"),
            keychain: KeychainSecretStore(scope: UUID().uuidString))
        authorization = ExtensionAuthorizationManager(
            installed: installed,
            openBrowser: { _ in
                Issue.record("Unexpected authorization browser")
                return false
            }, onAccountChanged: { _ in })
        files = ExtensionFileAccess(
            installed: installed,
            pick: { _, _ in
                Issue.record("Unexpected file picker")
                return nil
            },
            readFinder: { throw NSError(domain: NSOSStatusErrorDomain, code: -1743) },
            confirmTrash: { _ in false })
    }

    private func runner(
        trusted: Bool, selection: String? = nil, launches: Bool = true,
        presentConfirmation: @escaping ExtensionHostCallRunner.ConfirmationPresenter = { _, _, _, _ in nil }
    ) -> ExtensionHostCallRunner {
        ExtensionHostCallRunner(
            closePalette: {},
            openPermissionSettings: { [effects] in effects.permissionSettingsOpened += 1 },
            openSettings: { [effects] in effects.settingsOpened.append($0) },
            launch: { [effects] in
                effects.launches.append(($0, $1, $2))
                return launches
            },
            setSubtitle: { [effects] in effects.subtitles[$0] = $1 },
            invalidateMenuBar: { [effects] in
                effects.invalidated.append($0)
                return $0.command == "clock"
            },
            showMessage: { [effects] in effects.messages.append($0) },
            presentConfirmation: presentConfirmation,
            deadlines: deadlines,
            power: power,
            authorization: authorization,
            files: files,
            paste: { [effects] in effects.pasted.append($0) },
            selectedText: { [effects] in
                effects.selectionReads += 1
                return selection
            },
            isAccessibilityTrusted: { trusted }, authorizeDeadlineNotifications: { false })
    }

    @Test func processControlRequiresForegroundAndDisclosure() {
        let runner = runner(trusted: false)
        let call = ExtensionWire.HostCall.processAction(.forceTerminate, targets: [])
        guard
            case .reply(.failure(.foregroundRequired)) = runner.perform(
                call, from: Self.caller, showsUI: false, permissions: [.processControl])
        else {
            Issue.record("Process control requires a foreground run")
            return
        }
        guard case .reply(.failure(.failure)) = runner.perform(call, from: Self.caller, showsUI: true)
        else {
            Issue.record("Process control requires a manifest disclosure")
            return
        }
        guard
            case .asyncReply = runner.perform(
                call, from: Self.caller, showsUI: true, permissions: [.processControl])
        else {
            Issue.record("Process control must be cancellable with its run")
            return
        }
    }

    @Test func powerChangesRequireForegroundAndEveryPowerCallRequiresDisclosure() throws {
        let runner = runner(trusted: false)
        let generation = try power.status(for: Self.caller.extensionID).generation
        let assertion = ExtensionWire.PowerAssertion(id: UUID(), reason: "Test", trigger: .manual())
        let foreground: [ExtensionWire.HostCall] = [
            .powerApplications, .setPowerAssertion(assertion, generation: generation),
            .releasePowerAssertion(id: assertion.id, generation: generation)
        ]
        for call in foreground {
            guard
                case .reply(.failure(.foregroundRequired)) = runner.perform(
                    call, from: Self.caller, showsUI: false, permissions: [.powerAssertions])
            else {
                Issue.record("A background run cannot list apps or change a power assertion")
                continue
            }
        }
        for call in foreground + [.powerStatus] {
            guard case .reply(.failure(.failure)) = runner.perform(call, from: Self.caller, showsUI: true)
            else {
                Issue.record("A power call requires the power-assertions disclosure")
                continue
            }
        }
        guard
            case .reply(.success(.text(let result))) = runner.perform(
                .powerStatus, from: Self.caller, showsUI: false, permissions: [.powerAssertions])
        else {
            Issue.record("A background run can read its own assertion status")
            return
        }
        let status = try JSONDecoder().decode(ExtensionWire.PowerStatus.self, from: Data(result.utf8))
        #expect(status.generation == generation)
        #expect(status.assertions.isEmpty)
    }

    @Test func deadlineCallsRequireAForegroundRun() {
        let deadline = ExtensionWire.Deadline(id: UUID(), generation: 1, at: .now + 60)
        let calls: [ExtensionWire.HostCall] = [
            .scheduleDeadline(deadline), .cancelDeadline(id: deadline.id, generation: deadline.generation),
            .requestDeadlineNotifications
        ]
        for call in calls {
            #expect(reply(to: call, trusted: false, showsUI: false) == .failure(.foregroundRequired))
        }
        #expect(
            deadlines.date(for: .init(id: deadline.id, generation: 1), of: Self.caller.extensionID) == nil)
    }

    @Test func accountAuthorizationChecksForegroundAndNetworkDisclosure() async {
        let account = ExtensionWire.Authorization(
            provider: "fixture", account: "primary", clientID: "desktop-client",
            authorizationEndpoint: URL(string: "https://oauth.example/authorize")!,
            tokenEndpoint: URL(string: "https://oauth.example/token")!)
        let runner = runner(trusted: false)
        for call in [ExtensionWire.HostCall.authorize(account), .signOut(account)] {
            let result = runner.perform(call, from: Self.caller, showsUI: false, permissions: [.network])
            guard case .reply(.failure(.foregroundRequired)) = result else {
                Issue.record("A background run cannot change an account grant")
                continue
            }
        }
        for call in [ExtensionWire.HostCall.authorize(account), .accessToken(account), .signOut(account)] {
            let result = runner.perform(call, from: Self.caller, showsUI: true)
            guard case .reply(.failure(.failure)) = result else {
                Issue.record("An account host call requires a network disclosure")
                continue
            }
        }
        guard
            case .asyncReply(false, _, let access) = runner.perform(
                .accessToken(account), from: Self.caller, showsUI: false, permissions: [.network])
        else {
            Issue.record("A background run can read existing credentials without showing UI")
            return
        }
        #expect(await access() == .success(nil))
    }

    @Test func notificationDenialLeavesTheCountdownUsable() async {
        let runner = runner(trusted: false)
        guard
            case .interaction(let request) = runner.perform(
                .requestDeadlineNotifications, from: Self.caller, showsUI: true, permissions: [.notifications]
            )
        else {
            Issue.record("Expected a notification authorization request")
            return
        }
        let allowed = await withCheckedContinuation { continuation in
            _ = request { continuation.resume(returning: $0) }
        }
        #expect(!allowed)
        let deadline = ExtensionWire.Deadline(id: UUID(), generation: 1, at: .now + 60)
        let countdown = ExtensionUI.MenuBar.Countdown(id: deadline.id, generation: 1)
        #expect(reply(to: .scheduleDeadline(deadline), trusted: false) == .success(nil))
        #expect(deadlines.date(for: countdown, of: Self.caller.extensionID) == deadline.at)
        #expect(reply(to: .cancelDeadline(id: deadline.id, generation: 1), trusted: false) == .success(nil))
        #expect(deadlines.date(for: countdown, of: Self.caller.extensionID) == nil)
    }

    @Test func filePickersAndExternalHandoffsRequireForegroundDisclosure() async {
        let runner = runner(trusted: false)
        let calls: [ExtensionWire.HostCall] = [
            .chooseFile(kind: .file, selection: "input"), .finderSelection(selection: "input"),
            .exportFile(stagedName: "report.txt", name: "report.txt"),
            .fileOperation(.trash, target: .init(selection: "input")),
            .openInApplication(bundleID: "com.microsoft.VSCode", target: .file(.init(selection: "input")))
        ]
        for call in calls {
            guard
                case .reply(.failure(.foregroundRequired)) = runner.perform(
                    call, from: Self.caller, showsUI: false, permissions: [.fileAccess, .openApplications])
            else { Issue.record("Background request reached a foreground file action"); continue }
            guard case .reply(.failure(.failure)) = runner.perform(call, from: Self.caller, showsUI: true)
            else { Issue.record("File action bypassed its manifest disclosure"); continue }
        }
        guard
            case .asyncReply(true, _, let readFinder) = runner.perform(
                .finderSelection(selection: "input"), from: Self.caller, showsUI: true,
                permissions: [.fileAccess])
        else { Issue.record("Expected a Finder request"); return }
        #expect(await readFinder() == .failure(.fileAccessDenied))
    }

    @Test func automationRequiresTheDisclosedBundleAndForegroundConsent() async throws {
        let bundleID = "com.example.companion"
        let check = ExtensionWire.HostCall.automationTarget(bundleID: bundleID, requestPermission: false)
        let request = ExtensionWire.HostCall.automationTarget(bundleID: bundleID, requestPermission: true)
        let target = ExtensionWire.AutomationTarget(bundleID: bundleID, processIdentifier: 42, version: "1.2")
        var runner = runner(trusted: false)
        var consentRequests: [Bool] = []
        runner.automationTarget = { requestedBundleID, requestPermission in
            #expect(requestedBundleID == bundleID)
            consentRequests.append(requestPermission)
            return target
        }
        guard
            case .reply(.failure(.failure)) = runner.perform(
                check, from: Self.caller, showsUI: true, automationTargets: ["com.example.other"]),
            case .reply(.failure(.foregroundRequired)) = runner.perform(
                request, from: Self.caller, showsUI: false, automationTargets: [bundleID]),
            case .asyncReply(false, _, let lookup) = runner.perform(
                check, from: Self.caller, showsUI: false, automationTargets: [bundleID]),
            case .asyncReply(true, _, let authorize) = runner.perform(
                request, from: Self.caller, showsUI: true, automationTargets: [bundleID])
        else {
            Issue.record("Automation access must be scoped to its disclosure and consent")
            return
        }
        #expect(consentRequests.isEmpty)
        for operation in [lookup, authorize] {
            guard case .success(.text(let text)) = await operation() else {
                Issue.record("Expected a typed Automation target")
                return
            }
            #expect(
                try JSONDecoder().decode(ExtensionWire.AutomationTarget.self, from: Data(text.utf8)) == target
            )
        }
        #expect(consentRequests == [false, true])
    }

    @Test func automationSurfacesADeclinedGrant() async {
        let bundleID = "com.example.companion"
        var runner = runner(trusted: false)
        runner.automationTarget = { _, _ in throw ExtensionWire.HostCallError.permissionOff }
        guard
            case .asyncReply(true, _, let request) = runner.perform(
                .automationTarget(bundleID: bundleID, requestPermission: true), from: Self.caller,
                showsUI: true, automationTargets: [bundleID])
        else { Issue.record("Expected a foreground permission request"); return }
        #expect(await request() == .failure(.permissionOff))
    }

    @Test func automationRejectsTinycastAsACompanion() async throws {
        let identifier = try #require(Bundle.main.bundleIdentifier)
        for bundleID in [identifier, identifier.uppercased()] {
            await #expect(throws: ExtensionWire.HostCallError.applicationUnavailable) {
                try await ExtensionAutomationAccess.target(bundleID, requestPermission: false)
            }
        }
    }

    @Test func automationFindsAMissingProcessAndHonorsCancellation() async {
        await #expect(throws: ExtensionWire.HostCallError.applicationUnavailable) {
            try await ExtensionAutomationAccess.checkPermission(to: .max, requestPermission: false)
        }
        let request = Task {
            try await ExtensionAutomationAccess.checkPermission(to: .max, requestPermission: true)
        }
        request.cancel()
        await #expect(throws: CancellationError.self) { try await request.value }
    }

    @Test func aForegroundCopyOwnsTheStagedFileAndPNG() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let cache = scratch.url.appending(path: "clipboard", directoryHint: .isDirectory)
        let alias = scratch.url.appending(path: "clipboard-alias", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: cache)
        let clipboard = ExtensionClipboard(pasteboard: board, directory: alias)
        var runner = runner(trusted: false)
        runner.clipboard = clipboard
        let stagedFile = scratch.url.appending(path: "original.gif")
        let stagedPNG = scratch.url.appending(path: "code.png")
        let png = try #require(
            Data(
                base64Encoded:
                    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=="
            ))
        let original = Data("original".utf8)
        try original.write(to: stagedFile)
        try png.write(to: stagedPNG)

        func copy(_ call: ExtensionWire.HostCall) async throws {
            guard
                case .reply(.failure(.foregroundRequired)) = runner.perform(
                    call, from: Self.caller, showsUI: false, dataFolder: scratch.url)
            else { Issue.record("The copy should require foreground"); return }
            guard
                case .asyncReply(false, _, let perform) = runner.perform(
                    call, from: Self.caller, showsUI: true, dataFolder: scratch.url)
            else { Issue.record("Expected an asynchronous clipboard copy"); return }
            try #require(await perform() == .success(nil))
        }

        try await copy(.copyFile(stagedName: "original.gif"))
        let published = try #require(PasteboardFiles.urls(on: board).first)
        #expect(published.lastPathComponent == stagedFile.lastPathComponent)
        #expect(published != stagedFile)
        try FileManager.default.removeItem(at: stagedFile)
        #expect(try Data(contentsOf: published) == original)

        PasteboardFiles.write(published.resolvingSymlinksInPath(), to: board)
        let retired = cache.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: retired, withIntermediateDirectories: false)
        for _ in 0..<60 where FileManager.default.fileExists(atPath: retired.path) {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(!FileManager.default.fileExists(atPath: retired.path))
        #expect(try Data(contentsOf: published) == original)

        try await copy(.copyPNG(stagedName: "code.png"))
        try FileManager.default.removeItem(at: stagedPNG)
        #expect(board.data(forType: .png) == png)
        #expect(NSImage(pasteboard: board)?.size == NSSize(width: 1, height: 1))
        for _ in 0..<60 where FileManager.default.fileExists(atPath: published.path) {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(!FileManager.default.fileExists(atPath: published.path))
    }

    @Test func notificationCallsRequireManifestDisclosure() {
        let deadline = ExtensionWire.Deadline(id: UUID(), generation: 1, at: .now + 60, notification: "Done")
        let calls: [ExtensionWire.HostCall] = [.requestDeadlineNotifications, .scheduleDeadline(deadline)]
        for call in calls {
            guard case .failure(.failure)? = reply(to: call, trusted: false) else {
                Issue.record("Expected a failure for an undeclared notification call")
                continue
            }
        }
        #expect(
            deadlines.date(for: .init(id: deadline.id, generation: 1), of: Self.caller.extensionID) == nil)
    }

    @Test(arguments: [ExtensionWire.HostCall.paste(text: "hi"), .selectedText])
    func aCallWhosePermissionIsOffSaysSoAndDoesNothing(_ call: ExtensionWire.HostCall) {
        let result = reply(to: call, trusted: false, selection: "text")
        #expect(result == .failure(.permissionOff))
        #expect(effects.pasted.isEmpty)
        #expect(effects.selectionReads == 0)
    }

    @Test func theSameCallWorksOnceThePermissionIsOn() {
        let call = ExtensionWire.HostCall.paste(text: "hi")
        #expect(
            reply(to: call, trusted: false) == .failure(.permissionOff)
        )
        #expect(reply(to: call, trusted: true) == .success(nil))
        #expect(effects.pasted == ["hi"])
    }

    @Test(arguments: ["text", nil])
    func selectedTextRepliesWithTheSelection(_ selection: String?) {
        let result = reply(to: .selectedText, trusted: true, selection: selection)
        #expect(result == .success(selection.map(ExtensionWire.Value.text)))
    }

    @Test func aRunTheUserDidNotStartNeverPastes() {
        let result = reply(to: .paste(text: "hi"), trusted: true, showsUI: false)
        guard case .failure(.failure)? = result else {
            Issue.record("Expected a failure, got \(result)")
            return
        }
        #expect(effects.pasted.isEmpty)
    }

    @Test func permissionSettingsOpenWithoutThePermission() {
        #expect(
            reply(to: .openPermissionSettings, trusted: false)
                == .success(nil))
        #expect(effects.permissionSettingsOpened == 1)
    }

    @Test func settingsOpenOnTheCallersPage() {
        #expect(
            reply(to: .openSettings, trusted: false) == .success(nil))
        #expect(effects.settingsOpened == ["hello"])
    }

    @Test func aLaunchNamesACommandOfTheCallersExtension() {
        let call = ExtensionWire.HostCall.launch(command: "clock", context: "{}", inBackground: true)
        #expect(reply(to: call, trusted: false, showsUI: false) == .success(nil))
        #expect(
            effects.launches.map(\.command) == [ExtensionCommandID(extensionID: "hello", command: "clock")])
        #expect(effects.launches.map(\.context) == ["{}"])
    }

    @Test func aRunTheUserDidNotStartLaunchesOnlyInTheBackground() {
        let call = ExtensionWire.HostCall.launch(command: "greet", context: nil, inBackground: false)
        let result = reply(to: call, trusted: false, showsUI: false)
        guard case .failure(.failure)? = result else {
            Issue.record("Expected a failure, got \(result)")
            return
        }
        #expect(effects.launches.isEmpty)
    }

    @Test func aLaunchThatCannotRunFails() {
        let call = ExtensionWire.HostCall.launch(command: "missing", context: nil, inBackground: true)
        let result = reply(to: call, trusted: false, launches: false)
        guard case .failure(.failure)? = result else {
            Issue.record("Expected a failure, got \(result)")
            return
        }
    }

    @Test(arguments: ["Runs: 3", nil])
    func aSubtitleIsTheCallersOwn(_ subtitle: String?) {
        let result = reply(to: .setSubtitle(subtitle), trusted: false, showsUI: false)
        #expect(result == .success(nil))
        #expect(effects.subtitles == [Self.caller: subtitle])
    }

    @Test(arguments: [nil, "clock"] as [String?])
    func invalidationTargetsTheCallersOwnExtension(_ name: String?) {
        let result = reply(to: .invalidateMenuBar(command: name), trusted: false, showsUI: false)
        #expect(
            effects.invalidated == [
                .init(extensionID: Self.caller.extensionID, command: name ?? Self.caller.command)
            ])
        if name == "clock" {
            #expect(result == .success(nil))
        } else {
            #expect(result == .failure(.failure(message: "log-run has no menu bar snapshot.")))
        }
    }

    @Test func showingAHUDStillRepliesImmediately() {
        #expect(reply(to: .showHUD("Copied"), trusted: false) == .success(nil))
        #expect(effects.messages == ["Copied"])
    }

    @Test func confirmationIsDeniedInTheBackground() {
        let call = ExtensionWire.HostCall.confirm(
            title: "Reset?", message: "Reset the counter.", destructiveLabel: "Reset")
        #expect(reply(to: call, trusted: false, showsUI: false) == .failure(.foregroundRequired))
    }

    @Test(arguments: [kVK_Escape, kVK_Return])
    func confirmationUsesTheNativeCancelPath(_ keyCode: Int) throws {
        let preferences = try ScratchDefaults("extension-dialog")
        var panel: DialogPanel?
        var visibility: [Bool] = []
        let dialogs = DialogController(
            settings: AppSettings(defaults: preferences.defaults, domain: preferences.name),
            onPresentationChanged: { visibility.append($0) },
            orderPanel: { panel = $0 })
        let runner = runner(trusted: false, presentConfirmation: dialogs.presentDestructiveConfirmation)
        let call = ExtensionWire.HostCall.confirm(
            title: "Reset?", message: "Reset the counter.", destructiveLabel: "Reset")
        guard case .interaction(let present) = runner.perform(call, from: Self.caller, showsUI: true) else {
            Issue.record("Expected a confirmation")
            return
        }

        var choices: [Bool] = []
        let firstDismiss = try #require(present { choices.append($0) })
        #expect(present { _ in Issue.record("The dialog was already busy") } == nil)
        let first = try #require(panel)
        let oldKeyHandler = first.onKey
        let characters = keyCode == kVK_Escape ? "\u{1B}" : "\r"
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: first.windowNumber, context: nil,
                characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: UInt16(keyCode)))
        first.sendEvent(event)
        #expect(choices == [false])
        #expect(first.onKey == nil)

        let secondDismiss = try #require(present { choices.append($0) })
        oldKeyHandler?(.cancel)
        firstDismiss()
        #expect(choices == [false])
        #expect(visibility == [true, false, true])
        secondDismiss()
        #expect(choices == [false, false])
        #expect(visibility == [true, false, true, false])
    }

    private func reply(
        to call: ExtensionWire.HostCall, trusted: Bool, showsUI: Bool = true,
        selection: String? = nil, launches: Bool = true
    ) -> ExtensionHostCallRunner.Reply? {
        let outcome = runner(trusted: trusted, selection: selection, launches: launches)
            .perform(call, from: Self.caller, showsUI: showsUI)
        guard case .reply(let result) = outcome else {
            Issue.record("Expected an immediate reply for \(call)")
            return nil
        }
        return result
    }
}
