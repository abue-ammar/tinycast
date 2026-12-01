import AppKit
import Observation

/// What a list of custom commands asks of its owner.
@MainActor
protocol CustomCommandHandling: AnyObject {
    func editCustomCommand(_ command: CustomCommand?)
    func runCustomCommand(id: UUID, values: [String: String])
    func deleteCustomCommand(id: UUID) async
}

/// Owns custom commands: the library, the one run funnel with its gates, and a deletion's cleanup.
@MainActor
@Observable
final class CustomCommandCoordinator: CustomCommandHandling {
    private(set) var editor: CustomCommandEditorSession?
    private let store: CustomCommandStore
    private let settings: AppSettings
    private let appIndex: AppIndex
    private let paletteCoordinator: PaletteCoordinator
    private let settingsCoordinator: SettingsCoordinator
    private let hotKeys: HotKeyManager
    private let favorites: FavoritesStore
    private let visibility: VisibilityStore
    private let ranking: LauncherRankingStore
    private let aliases: AliasStore
    /// Dialog and message-HUD presentation only — never for state this type owns.
    private unowned let core: AppCore
    /// Built on first use; the window inside it waits for a run that actually shows output.
    @ObservationIgnored private lazy var outputPresenter = CommandOutputPresenter(
        activation: activationPolicy,
        rerun: { [unowned self] in self.rerunOutput(id: $0) },
        stop: { [unowned self] in self.stopOutputRun(id: $0) },
        openSettings: { [unowned self] in self.settingsCoordinator.showSettings(tab: .commands) })
    private let activationPolicy: ActivationPolicy
    /// Superseding never touches it — only the button ends a command.
    private var liveRun: (id: UUID, stop: @Sendable () -> Void)?
    /// The last fallback shell line, which has no library entry for the window's Rerun to find.
    private var lastShellCommand: (id: UUID, text: String)?

    init(
        store: CustomCommandStore,
        settings: AppSettings,
        appIndex: AppIndex,
        paletteCoordinator: PaletteCoordinator,
        settingsCoordinator: SettingsCoordinator,
        hotKeys: HotKeyManager,
        favorites: FavoritesStore,
        visibility: VisibilityStore,
        ranking: LauncherRankingStore,
        aliases: AliasStore,
        activationPolicy: ActivationPolicy,
        core: AppCore
    ) {
        self.store = store
        self.settings = settings
        self.appIndex = appIndex
        self.paletteCoordinator = paletteCoordinator
        self.settingsCoordinator = settingsCoordinator
        self.hotKeys = hotKeys
        self.favorites = favorites
        self.visibility = visibility
        self.ranking = ranking
        self.aliases = aliases
        self.activationPolicy = activationPolicy
        self.core = core
    }

    // MARK: - Feature presence

    func applyCustomCommandsPresence() {
        if !settings.customCommandsEnabled {
            if core.palette.mode == .customCommandEditor { cancelCustomCommandEditing() }
            if core.palette.mode == .customCommands {
                core.palette.prepare(mode: .launcher)
            }
        }
        let visible = settings.customCommandsEnabled && settings.customCommandsShowInLauncher
        appIndex.setCustomCommands(visible ? store.commands : [])
        let commands = Set(SettingsTab.commands.ownedCommands)
        appIndex.setCommandsVisible(commands, settings.customCommandsEnabled)
        appIndex.setCommandsListed(commands, settings.customCommandsShowInLauncher)
    }

    // MARK: - Library

    func showCustomCommands(query: String = "") {
        guard settings.customCommandsEnabled else { return }
        paletteCoordinator.togglePalette(mode: .customCommands, seeding: query.isEmpty ? nil : query)
    }

    func editCustomCommand(_ command: CustomCommand?) {
        guard settings.customCommandsEnabled else { return }
        editor = CustomCommandEditorSession(command: command)
        paletteCoordinator.showPalette(mode: .customCommandEditor)
    }

    func saveCustomCommand() {
        guard settings.customCommandsEnabled, let editor, editor.canSave else { return }
        do {
            var draft = editor.draft()
            let confirmation: String
            if editor.original == nil {
                try addCustomCommand(draft)
                confirmation = String(localized: "Command created")
            } else {
                guard let current = store.command(id: editor.id) else {
                    editor.errorMessage = String(
                        localized: "This command was deleted. Copy your changes before closing.")
                    return
                }
                draft.isEnabled = current.isEnabled
                try updateCustomCommand(draft)
                confirmation = String(localized: "Command saved")
            }
            cancelCustomCommandEditing()
            core.showMessage(confirmation)
        } catch {
            editor.errorMessage = error.localizedDescription
        }
    }

    func cancelCustomCommandEditing() {
        guard core.palette.mode == .customCommandEditor else { return }
        if !core.palette.pop(preservingSelection: true) {
            paletteCoordinator.hidePalette()
            core.palette.prepare(mode: .launcher)
        }
        editor = nil
    }

    func editorDidClose(_ editor: CustomCommandEditorSession) {
        if self.editor === editor { self.editor = nil }
    }

    func chooseWorkingDirectory() {
        guard let editor else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Choose")
        panel.message = String(localized: "Choose the folder this command runs in.")
        if !editor.workingDirectory.isEmpty {
            panel.directoryURL = URL(
                fileURLWithPath: (editor.workingDirectory as NSString).expandingTildeInPath)
        }
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url, self.editor === editor else { return }
        editor.workingDirectory = (url.path as NSString).abbreviatingWithTildeInPath
    }

    @discardableResult
    func addCustomCommand(_ draft: CustomCommand) throws -> CustomCommand {
        try store.add(draft)
    }

    func updateCustomCommand(_ draft: CustomCommand) throws {
        try store.update(draft)
    }

    /// Keeps the command and its shortcut, but takes it out of every surface that could run it.
    func setCustomCommandEnabled(_ enabled: Bool, id: UUID) {
        store.setEnabled(enabled, id: id)
    }

    func setCustomCommandShowsInRootSearch(_ shows: Bool, id: UUID) {
        store.setShowsInRootSearch(shows, id: id)
    }

    func deleteCustomCommand(id: UUID) async {
        guard let command = store.command(id: id) else { return }
        guard
            await core.confirm(
                title: String(localized: "Delete “\(command.name)”?"),
                message: String(localized: "Its shortcut, favorite slot and learned ranking go with it."),
                symbol: command.iconSymbol ?? CustomCommand.sfSymbol,
                confirmTitle: String(localized: "Delete"))
        else { return }
        if let mainApp = core.mainApp {
            mainApp.send(.deleteCustomCommand(id))
        } else {
            removeCustomCommand(id: id)
        }
    }

    func removeCustomCommand(id: UUID) {
        guard let command = store.command(id: id) else { return }
        removeCustomCommandReferences(ids: [id], entryIDs: [command.entryID])
        store.remove(id: id)
    }

    @discardableResult
    func replaceCustomCommands(_ commands: [CustomCommand]) -> Int {
        let previous = Dictionary(uniqueKeysWithValues: store.commands.map { ($0.id, $0) })
        let count = store.replace(with: commands)
        let liveIDs = Set(store.commands.map(\.id))
        let removed = Set(previous.keys).subtracting(liveIDs)
        let removedEntryIDs = Set(removed.compactMap { previous[$0]?.entryID })
        removeCustomCommandReferences(ids: removed, entryIDs: removedEntryIDs)
        return count
    }

    // MARK: - Importing

    /// Adds a folder of Raycast script commands, skipping any name already in the library.
    func importScriptDirectory() async {
        guard let directory = chooseScriptDirectory() else { return }
        let drafts = await Task.detached(priority: .userInitiated) {
            RaycastScriptImport.scan(directory: directory)
        }.value
        guard !drafts.isEmpty else {
            await core.showNotice(
                title: String(localized: "Nothing to Import"),
                message: String(localized: "No Raycast script commands were found in this folder."),
                symbol: CustomCommand.sfSymbol, tone: .neutral)
            return
        }
        guard await confirmScriptImport(count: drafts.count) else { return }
        let added = store.add(contentsOf: drafts)
        // Everything offered was already here, so say so rather than "0 imported".
        guard added > 0 else {
            await core.showNotice(
                title: String(localized: "Nothing to Import"),
                message: String(localized: "Every script in this folder is already in your library."),
                symbol: CustomCommand.sfSymbol, tone: .neutral)
            return
        }
        await core.showNotice(
            title: String(localized: "Scripts Imported"),
            message: importSummary(added: added, offered: drafts.count),
            symbol: CustomCommand.sfSymbol, tone: .success)
    }

    /// An accessory app must activate first, or the panel opens behind the frontmost app.
    private func chooseScriptDirectory() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Import")
        panel.message = String(localized: "Choose a folder of Raycast script commands.")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    /// Scripts run arbitrary code, so this warns the way a backup of custom commands does.
    private func confirmScriptImport(count: Int) async -> Bool {
        await core.confirm(
            title: String(localized: "Import \(count) scripts?"),
            message: String(
                localized: """
                    Imported commands run these files with your user account. Only import scripts you \
                    trust.
                    """),
            symbol: CustomCommand.sfSymbol, confirmTitle: String(localized: "Import"),
            confirmRole: .standard)
    }

    private func importSummary(added: Int, offered: Int) -> String {
        guard offered > added else { return String(localized: "Imported \(added) commands.") }
        return String(
            localized: """
                Imported \(added) commands. Skipped \(offered - added) already in your library.
                """)
    }

    // MARK: - Running

    /// The one funnel, so no entry point skips a required value or the confirmation.
    func runCustomCommand(id: UUID, values: [String: String] = [:]) {
        guard settings.customCommandsEnabled else { return }
        guard let command = store.command(id: id), command.isEnabled else { return }
        guard let arguments = command.positionalValues(from: values) else {
            paletteCoordinator.showArguments(of: AppEntry(command), values: values)
            return
        }
        perform(command, arguments: arguments)
    }

    /// The launcher fallback: a one-off shell line, streamed into the window every run uses.
    func runShellCommand(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if paletteCoordinator.isVisible { paletteCoordinator.hidePalette(restoreFocus: false) }
        // Its shell config is sourced: someone typing `ll` in the launcher means their own alias.
        // No working directory, which the runner reads as home — the only sane cwd for a launcher.
        let command = CustomCommand(
            name: CommandID.runShellCommand.name, command: text, loadsShellEnvironment: true,
            showsOutput: true)
        lastShellCommand = (command.id, text)
        Task { await streamOutput(of: command, arguments: []) }
    }

    /// The window's Rerun. An ad-hoc shell line is not in the store, so it is repeated from here.
    private func rerunOutput(id: UUID) {
        guard let last = lastShellCommand, last.id == id else { return runCustomCommand(id: id) }
        runShellCommand(last.text)
    }

    /// A Dock click while a command is running belongs to its window, not to a fresh launcher.
    func focusOutputWindow() -> Bool {
        outputPresenter.focusExisting()
    }

    private func perform(_ command: CustomCommand, arguments: [String]) {
        guard settings.customCommandsEnabled else { return }
        if paletteCoordinator.isVisible { paletteCoordinator.hidePalette(restoreFocus: false) }
        Task {
            if command.requiresConfirmation {
                guard
                    // Neutral, not destructive: their own command just wants a second tap.
                    await core.confirm(
                        title: command.name,
                        message: String(
                            localized: "Are you sure you want to run this command?\n\n\(command.command)"),
                        symbol: command.symbol, confirmTitle: String(localized: "Run"),
                        tone: .neutral, confirmRole: .standard)
                else { return }
            }
            guard !command.showsOutput else {
                await streamOutput(of: command, arguments: arguments)
                return
            }
            let result = await ShellCommandRunner.run(
                command.command, arguments: arguments,
                loadingShellEnvironment: command.loadsShellEnvironment,
                workingDirectory: command.workingDirectory)
            await report(command, result: result)
        }
    }

    /// Opens the window before the first byte, so a long command is visible while it works.
    private func streamOutput(of command: CustomCommand, arguments: [String]) async {
        let session = ShellCommandRunner.stream(
            command.command, arguments: arguments,
            loadingShellEnvironment: command.loadsShellEnvironment,
            workingDirectory: command.workingDirectory)
        let runID = outputPresenter.begin(
            commandID: command.id, name: command.name, commandText: command.command,
            symbol: command.symbol)
        liveRun = (runID, session.stop)
        defer { if liveRun?.id == runID { liveRun = nil } }

        for await event in session.events {
            switch event {
            case .output(let text):
                outputPresenter.append(text, to: runID)
            case .finished(let result):
                outputPresenter.finish(
                    CommandOutcome(
                        summary: summary(of: result),
                        hint: shellEnvironmentHint(command: command, result: result),
                        succeeded: result.succeeded, finishedAt: Date()),
                    for: runID)
            }
        }
    }

    private func stopOutputRun(id: UUID) {
        guard let liveRun, liveRun.id == id else { return }
        liveRun.stop()
    }

    private func removeCustomCommandReferences(ids: Set<UUID>, entryIDs: Set<String>) {
        for id in ids {
            let action = HotKeyAction.customCommand(id: id)
            if hotKeys.recordingAction == action { hotKeys.recordingAction = nil }
            hotKeys.setBinding(nil, for: action)
        }
        favorites.remove(keys: entryIDs)
        visibility.removeItemKeys(entryIDs)
        aliases.removeKeys(entryIDs)
        for entryID in entryIDs {
            ranking.reset(itemKey: entryID)
        }
    }

    // MARK: - Reporting

    /// A window that already says how the run ended must not raise a dialog saying it again.
    private func report(_ command: CustomCommand, result: ShellCommandResult) async {
        guard !result.succeeded else {
            // What the command said beats a bare "it ran"; on finish, so a slow one reports late.
            if command.showsConfirmation {
                core.showMessage(result.lastOutputLine ?? String(localized: "Ran \(command.name)"))
            }
            return
        }
        let hint = shellEnvironmentHint(command: command, result: result)
        guard
            await core.reportFailure(
                title: String(localized: "“\(command.name)” Failed"),
                message: failureMessage(command: command, result: result),
                symbol: command.symbol, recovery: hint == nil ? nil : String(localized: "Open Settings…"))
        else { return }
        settingsCoordinator.showSettings(tab: .commands)
    }

    private func summary(of result: ShellCommandResult) -> String {
        switch result.termination {
        case .launchFailed: return String(localized: "The shell could not be started.")
        case .stopped: return String(localized: "Stopped")
        case .exited(let status):
            return status == 0
                ? String(localized: "Finished successfully.")
                : String(localized: "The command exited with status \(status).")
        }
    }

    private func failureMessage(command: CustomCommand, result: ShellCommandResult) -> String {
        var parts = [summary(of: result)]
        if case .launchFailed(let detail) = result.termination { parts.append(detail) }
        if let standardError = result.standardError { parts.append(standardError) }
        if let hint = shellEnvironmentHint(command: command, result: result) { parts.append(hint) }
        return parts.joined(separator: "\n\n")
    }

    /// `127` is also a plain typo, so this is gated on the status rather than on stderr.
    private func shellEnvironmentHint(
        command: CustomCommand, result: ShellCommandResult
    ) -> String? {
        guard case .exited(status: 127) = result.termination, !command.loadsShellEnvironment else {
            return nil
        }
        return String(
            localized: """
                If this is a shell alias or function, turn on Load Shell Environment for this command.
                """)
    }
}
