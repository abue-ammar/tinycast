import AppKit
import os

/// Every extension process: one per extension, each checked before it spawns, and none while off.
@MainActor
final class ExtensionManager {
    private struct Run {
        let bundle: ExtensionBundle
        let session: ExtensionSession
    }

    private enum LaunchFailure: Error {
        case needsNewerTinycast
        case needsNewerExtension
        case invalidSignature
    }

    private(set) var isEnabled = false
    #if DEBUG
        private(set) var isDeveloperModeOn = false
    #endif
    /// Launched, by extension id, until its process is gone.
    private var running: [String: Run] = [:]
    /// The runs of an extension still to come, in order, while its current process runs or stops.
    private var waiting: [String: [Run]] = [:]
    private var index: ExtensionIndex?
    private let verifySignature: (URL, String) throws -> Void
    private let installed: InstalledExtensionStore
    private let snapshots: ExtensionSnapshotStore
    private let hostCalls: ExtensionHostCallRunner
    private let dataFolder: (ExtensionBundle) -> URL
    private let openSettings: (ExtensionPage) -> Void
    private let showMessage: (String, DialogTone) -> Void

    init(
        installed: InstalledExtensionStore, snapshots: ExtensionSnapshotStore,
        hostCalls: ExtensionHostCallRunner,
        openSettings: @escaping (ExtensionPage) -> Void,
        showMessage: @escaping (String, DialogTone) -> Void,
        verifySignature: @escaping (URL, String) throws -> Void = ExtensionSignatureService().verify,
        dataFolder: @escaping (ExtensionBundle) -> URL = { $0.dataFolder }
    ) {
        self.installed = installed
        self.snapshots = snapshots
        self.hostCalls = hostCalls
        self.dataFolder = dataFolder
        self.openSettings = openSettings
        self.showMessage = showMessage
        self.verifySignature = verifySignature
    }

    /// Off stops every process and refuses every run.
    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        if !enabled {
            hostCalls.authorization.cancel()
            stopRuns(where: { _ in true }) { $0.invalidate(.extensionsOff) }
        }
    }

    /// Stop queued and active work even if the preference file cannot be written.
    func applyRevocations(_ index: ExtensionIndex, to bundles: [String: ExtensionBundle]) {
        self.index = index
        guard !index.file.revoked.isEmpty else { return }
        stopRuns(where: { index.revokes($0.bundle) }) { $0.invalidate(.extensionsOff) }
        for bundle in bundles.values where index.revokes(bundle) {
            let id = bundle.id
            hostCalls.authorization.cancel(for: id)
            var record = installed.record(for: id)
            guard record.isEnabled else { continue }
            snapshots.invalidateMenuBars(for: id)
            record.isEnabled = false
            do {
                try installed.save(record, for: id)
            } catch {
                Logger(
                    subsystem: Bundle.main.bundleIdentifier ?? "com.abueammar.tinycast",
                    category: "Extensions"
                )
                .error("Could not persist the disabled state of a revoked extension.")
            }
        }
    }

    func setEnabled(_ enabled: Bool, for id: String) throws {
        var record = installed.record(for: id)
        guard record.isEnabled != enabled else { return }
        record.isEnabled = enabled
        try installed.save(record, for: id)
        if !enabled {
            hostCalls.authorization.cancel(for: id)
            stopRuns(where: { $0.bundle.id == id }) { $0.invalidate(.extensionsOff) }
        }
    }

    #if DEBUG
        func setDeveloperMode(_ on: Bool) {
            guard on != isDeveloperModeOn else { return }
            isDeveloperModeOn = on
            if !on { stopRuns(where: { $0.bundle.origin == .developer }) { $0.invalidate(.closed) } }
        }

        func developerLog(for extensionID: String) -> ExtensionDeveloperLog? {
            guard isEnabled, isDeveloperModeOn, let run = running[extensionID],
                run.bundle.origin == .developer, let output = run.session.standardErrorOutput
            else { return nil }
            let command = run.session.start.command
            let title = run.bundle.manifest.commands.first { $0.name == command }?.title ?? command
            return ExtensionDeveloperLog(commandTitle: title, output: output)
        }
    #endif

    /// The user's run stops the extension's other runs; any other run queues, once per command.
    @discardableResult
    func run(
        _ bundle: ExtensionBundle, command: String, reason: ExtensionWire.Start.Reason,
        arguments: [String: String] = [:], launchContext: String? = nil
    ) -> ExtensionSession? {
        guard isEnabled, installed.record(for: bundle.id).isEnabled, index?.revokes(bundle) != true,
            let declaration = bundle.manifest.commands.first(where: { $0.name == command }),
            declaration.missingArgument(in: arguments) == nil,
            reason != .widget || (declaration.widget != nil && declaration.mode == .view)
        else { return nil }
        #if DEBUG
            if bundle.origin == .developer, !isDeveloperModeOn { return nil }
        #endif
        guard reason == .user || !isPending(command, of: bundle.id),
            let preferences = preferences(for: bundle, command: declaration, isUserRun: reason == .user)
        else { return nil }
        let session = makeSession(
            bundle, command: declaration, reason: reason, preferences: preferences,
            arguments: declaration.suppliedArguments(in: arguments), launchContext: launchContext)
        let run = Run(bundle: bundle, session: session)
        guard let current = running[bundle.id] else {
            launch(run)
            return run.session
        }
        guard reason == .user else {
            waiting[bundle.id, default: []].append(run)
            return run.session
        }
        let dropped = waiting[bundle.id] ?? []
        waiting[bundle.id] = [run]
        for queued in dropped { queued.session.stop(.anotherCommand) }
        current.session.stop(.anotherCommand)
        return run.session
    }

    private func isPending(_ command: String, of extensionID: String) -> Bool {
        if let current = running[extensionID]?.session, current.start.command == command,
            current.state != .stopping
        {
            return true
        }
        return waiting[extensionID]?.contains { $0.session.start.command == command } ?? false
    }

    var workerProcessIdentifiers: Set<pid_t> {
        Set(running.values.compactMap { $0.session.processIdentifier })
    }

    func activeSession(for id: String) -> ExtensionSession? {
        running[id]?.session
    }

    func invalidate(_ extensionID: String, command: String? = nil) {
        stopRuns(where: {
            $0.bundle.id == extensionID && (command == nil || $0.session.start.command == command)
        }) {
            $0.invalidate()
        }
    }

    /// Nil while a required one is unset, which the user's own run answers with its settings.
    private func preferences(
        for bundle: ExtensionBundle, command: ExtensionManifest.Command, isUserRun: Bool
    ) -> (extensionWide: [String: ExtensionWire.Value], command: [String: ExtensionWire.Value])? {
        let preferences = bundle.manifest.preferences
        let commandPreferences = command.preferences ?? []
        let record = installed.record(for: bundle.id)
        do {
            let hasSecrets =
                preferences.contains { $0.kind == .secret }
                || commandPreferences.contains { $0.kind == .secret }
            let secrets = hasSecrets ? try installed.secrets(for: bundle.manifest) : [:]
            if let page = record.missingSettings(for: bundle.manifest, command: command, secrets: secrets) {
                if isUserRun { openSettings(page) }
                return nil
            }
            return (
                record.values(for: preferences, secrets: secrets),
                record.values(for: commandPreferences, command: command.name, secrets: secrets)
            )
        } catch {
            if isUserRun { report(error, for: bundle) }
            return nil
        }
    }

    private func makeSession(
        _ bundle: ExtensionBundle, command: ExtensionManifest.Command, reason: ExtensionWire.Start.Reason,
        preferences: (extensionWide: [String: ExtensionWire.Value], command: [String: ExtensionWire.Value]),
        arguments: [String: String], launchContext: String?
    ) -> ExtensionSession {
        let id = ExtensionCommandID(extensionID: bundle.id, command: command.name)
        let lastSuccess =
            command.mode == .menuBar && arguments == command.suppliedArguments(in: [:])
                && launchContext == nil
            ? snapshots.menuBar(for: id)?.lastSuccess : nil
        let dataFolder = self.dataFolder(bundle)
        let start = ExtensionWire.Start(
            api: .current, command: command.name, reason: reason, preferences: preferences.extensionWide,
            dataFolder: dataFolder,
            locale: Locale.current.identifier(.bcp47),
            appearance: NSApp.effectiveAppearance.isDark ? .dark : .light,
            arguments: arguments.isEmpty ? nil : arguments, launchContext: launchContext,
            menuBarLastSuccess: lastSuccess,
            commandPreferences: preferences.command.isEmpty ? nil : preferences.command)
        let showsUI = !Self.isBackground(reason)
        let permissions = bundle.manifest.permissions
        let automationTargets = bundle.manifest.automationTargets ?? []
        let session = ExtensionSession(
            extensionID: bundle.id, executable: bundle.executableURL, start: start,
            stopTimeout: reason == .widget ? .seconds(1) : .seconds(30),
            timeLimit: reason == .user ? nil : Self.unwatchedTimeLimit,
            presentToast: showsUI ? hostCalls.presentToast : nil,
            perform: { [hostCalls] in
                hostCalls.perform(
                    $0, from: id, showsUI: showsUI, permissions: permissions, dataFolder: dataFolder,
                    automationTargets: automationTargets)
            })
        session.onFinish = { [weak self] hud in
            guard showsUI, let hud else { return }
            self?.showMessage(hud, .success)
        }
        session.onActionFailure = { [weak self] in
            guard showsUI else { return }
            self?.showMessage(String(localized: "Couldn’t complete the action."), .danger)
        }
        session.onGone = { [weak self, weak session] in
            guard let self, let session else { return }
            ended(session)
        }
        return session
    }

    /// For every run but the user's own, which may take as long as it needs.
    private static let unwatchedTimeLimit = Duration.seconds(30)

    /// Nobody watches these; a menu the user opened is theirs, so its actions may touch the screen.
    private static func isBackground(_ reason: ExtensionWire.Start.Reason) -> Bool {
        switch reason {
        case .launch, .schedule, .command, .widget: true
        case .user, .menuOpened: false
        }
    }

    private func launch(_ run: Run) {
        running[run.bundle.id] = run
        guard index?.revokes(run.bundle) != true else {
            run.session.invalidate(.extensionsOff)
            return
        }
        do {
            try check(run.bundle)
            try FileManager.default.createDirectory(
                at: run.session.start.dataFolder, withIntermediateDirectories: true)
            try run.session.launch()
        } catch {
            if run.session.start.reason == .user { report(error, for: run.bundle) }
            run.session.stop(.closed)
        }
    }

    /// Before every spawn: this build speaks its protocol, and the bundle is Tinycast's to run.
    private func check(_ bundle: ExtensionBundle) throws(LaunchFailure) {
        guard let api = bundle.manifest.api else { throw .needsNewerExtension }
        switch ExtensionIndex.compatibility(of: api, with: .current) {
        case .supported: break
        case .needsNewerTinycast: throw .needsNewerTinycast
        case .needsNewerExtension: throw .needsNewerExtension
        }
        #if DEBUG
            if bundle.origin == .developer { return }
        #endif
        do {
            try verifySignature(bundle.url, bundle.id)
        } catch {
            throw .invalidSignature
        }
    }

    private func ended(_ session: ExtensionSession) {
        let id = session.extensionID
        guard running[id]?.session === session else {
            waiting[id]?.removeAll { $0.session === session }
            if waiting[id]?.isEmpty == true { waiting[id] = nil }
            return
        }
        hostCalls.files.clearTemporarySelections(for: id)
        running[id] = nil
        guard var queue = waiting.removeValue(forKey: id), !queue.isEmpty else { return }
        let next = queue.removeFirst()
        if !queue.isEmpty { waiting[id] = queue }
        launch(next)
    }

    private func stopRuns(where matches: (Run) -> Bool, stop: (ExtensionSession) -> Void) {
        var dropped: [Run] = []
        for (id, queue) in waiting {
            dropped += queue.filter(matches)
            let kept = queue.filter { !matches($0) }
            waiting[id] = kept.isEmpty ? nil : kept
        }
        for run in dropped { stop(run.session) }
        for run in running.values where matches(run) { stop(run.session) }
    }

    private func report(_ error: Error, for bundle: ExtensionBundle) {
        let name = bundle.manifest.name
        let message =
            switch error as? LaunchFailure {
            case .needsNewerTinycast: String(localized: "\(name) needs a newer version of Tinycast.")
            case .needsNewerExtension:
                String(localized: "Update \(name) to run it in this version of Tinycast.")
            case .invalidSignature: String(localized: "\(name) can't run because its signature isn't valid.")
            case nil: String(localized: "\(name) couldn't start.")
            }
        showMessage(message, .danger)
    }
}
