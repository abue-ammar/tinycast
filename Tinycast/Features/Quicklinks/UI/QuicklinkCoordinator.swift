import AppKit

@MainActor
@Observable
final class QuicklinkCoordinator {
    @MainActor
    struct Effects {
        let isPaletteVisible: @MainActor () -> Bool
        let showPalette: @MainActor (PaletteMode) -> Void
        let hidePalette: @MainActor (_ restoreFocus: Bool) -> Void
        var currentTarget: @MainActor () -> InjectionTarget? = InjectionTarget.current
        let previousTarget: @MainActor () -> InjectionTarget?
        let captureContext: @MainActor (InjectionTarget?, [String]) -> TextInjector.Expansion
        let copySelection: @MainActor (NSRunningApplication) async -> String?
        var canControl: @MainActor (NSRunningApplication) -> Bool = { Permissions.canControl($0) }
        let handlesDeepLink: @MainActor (URL) -> Bool
        let openDeepLink: @MainActor (URL, DeepLinkSource) -> Void
        var launch: @MainActor (String, String?, Bool) async throws(QuicklinkLauncher.Failure) -> Void =
            QuicklinkLauncher.open
        var copyText: @MainActor (String) -> Bool = { Paster.copyPlainText($0) }
        var reveal: @MainActor (URL) -> Void = AppLauncher.showInFinder
        let sendToMainApp: @MainActor (SettingsAction) -> Bool
        let confirm: @MainActor (String, String, String, String, DialogTone, DialogAction.Role) async -> Bool
        let showMessage: @MainActor (String, DialogTone) -> Void
        let showNotice: @MainActor (String, String, String, DialogTone) async -> Void
        let reportFailure: @MainActor (String, String, String, String) async -> Bool
    }

    private(set) var editor: QuicklinkEditorSession?
    private let store: QuicklinkStore
    private let settings: AppSettings
    private let appIndex: AppIndex
    private let hotKeys: HotKeyManager
    private let favorites: FavoritesStore
    private let visibility: VisibilityStore
    private let ranking: LauncherRankingStore
    private let aliases: AliasStore
    private let palette: PaletteState
    /// `{clipboard offset=N}` reads the history a snippet expansion does; one owner, one depth.
    private let clipboardHistory: @MainActor () -> [String]
    private let effects: Effects

    /// The quicklink whose ⌘↵ override must survive the trip to the header's argument fields.
    private var pendingDefaultAppOverride: UUID?

    init(
        store: QuicklinkStore,
        settings: AppSettings,
        appIndex: AppIndex,
        hotKeys: HotKeyManager,
        favorites: FavoritesStore,
        visibility: VisibilityStore,
        ranking: LauncherRankingStore,
        aliases: AliasStore,
        palette: PaletteState,
        clipboardHistory: @escaping @MainActor () -> [String],
        effects: Effects
    ) {
        self.store = store
        self.settings = settings
        self.appIndex = appIndex
        self.hotKeys = hotKeys
        self.favorites = favorites
        self.visibility = visibility
        self.ranking = ranking
        self.aliases = aliases
        self.palette = palette
        self.clipboardHistory = clipboardHistory
        self.effects = effects
    }

    // MARK: - Feature presence

    /// Either switch off means the feature reaches the launcher not at all — rows and commands.
    func applyQuicklinksPresence() {
        if !settings.quicklinksEnabled, palette.mode == .quicklinkEditor {
            cancelQuicklinkEditing()
        }
        let visible = settings.quicklinksEnabled && settings.quicklinksShowInLauncher
        appIndex.setQuicklinks(visible ? store.quicklinks : [])
        let commands: Set<CommandID> = [
            .createQuicklink, .searchQuicklinks, .importQuicklinks, .exportQuicklinks
        ]
        appIndex.setCommandsVisible(commands, settings.quicklinksEnabled)
        appIndex.setCommandsListed(commands, settings.quicklinksShowInLauncher)
    }

    // MARK: - Opening

    /// `values` are the header's argument fields; anything missing sends the row back to them.
    @discardableResult
    func openQuicklink(
        id: UUID, forcingDefaultApp: Bool = false, values: [String: String] = [:]
    ) -> Task<Void, Never>? {
        guard let quicklink = openableQuicklink(id: id) else { return nil }
        return open(makeAttempt(quicklink, values: values, forcingDefaultApp: forcingDefaultApp))
    }

    /// The only entry that seeds an argument from the selection.
    @discardableResult
    func openQuicklinkFromHotKey(id: UUID) -> Task<Void, Never>? {
        guard let quicklink = openableQuicklink(id: id) else { return nil }
        if isPrompting(for: quicklink) {
            effects.hidePalette(true)
            return nil
        }
        let attempt = makeAttempt(quicklink, values: [:], forcingDefaultApp: false)
        guard let argument = selectedTextArgument(for: quicklink) else { return open(attempt) }
        guard attempt.context.selection.isEmpty, let app = attempt.copySource else {
            return open(attempt.filling(argument))
        }
        return Task {
            guard let copied = await copyingSelection(into: attempt, from: app) else { return }
            await finishOpening(open(copied.filling(argument)))
        }
    }

    /// The fallback row's query, which fills the first `{argument}` the link still owes.
    func openQuicklink(id: UUID, filling seed: String) {
        guard let quicklink = store.quicklink(id: id) else { return }
        let arguments = SnippetTemplateEngine.declaredArguments(in: quicklink.link)
        guard let target = arguments.first(where: { !$0.isOptional }) ?? arguments.first else {
            openQuicklink(id: id)
            return
        }
        openQuicklink(id: id, values: [target.name: seed])
    }

    private func isPrompting(for quicklink: Quicklink) -> Bool {
        guard effects.isPaletteVisible(), palette.mode == .quicklinks else { return false }
        let rows = store.enabled(matching: palette.query)
        let selection = palette.selection
        return rows.indices.contains(selection) && rows[selection].id == quicklink.id
    }

    private func openableQuicklink(id: UUID) -> Quicklink? {
        guard settings.quicklinksEnabled, let quicklink = store.quicklink(id: id),
            quicklink.isEnabled
        else { return nil }
        return quicklink
    }

    private struct OpenAttempt {
        var quicklink: Quicklink
        var context: SnippetTemplateEngine.ExpansionContext
        /// Where a ⌘C may still read the selection from; nil once one has been tried.
        var copySource: NSRunningApplication?
        var selectionDenied: Bool
        var values: [String: String]
        var forcingDefaultApp: Bool

        func filling(_ argument: String) -> OpenAttempt {
            let text = context.selection.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return self }
            var attempt = self
            attempt.values[argument] = text
            return attempt
        }
    }

    private func makeAttempt(
        _ quicklink: Quicklink, values: [String: String], forcingDefaultApp: Bool
    ) -> OpenAttempt {
        // With the palette closed a shortcut still reads the selection from wherever the caret is.
        let target =
            effects.isPaletteVisible() ? effects.previousTarget() : effects.currentTarget()
        let captured = effects.captureContext(target, clipboardHistory())
        return OpenAttempt(
            quicklink: quicklink, context: captured.context,
            copySource: captured.copySource, selectionDenied: captured.selectionDenied,
            values: values, forcingDefaultApp: forcingDefaultApp)
    }

    private func selectedTextArgument(for quicklink: Quicklink) -> String? {
        guard settings.quicklinkPassesSelectedText,
            let first = SnippetTemplateEngine.declaredArguments(in: quicklink.link).first,
            first.options.isEmpty
        else { return nil }
        return first.name
    }

    /// Every open ends here, so neither missing values nor an empty selection can be bypassed.
    private func open(_ attempt: OpenAttempt) -> Task<Void, Never>? {
        var attempt = attempt
        let quicklink = attempt.quicklink
        let encoding: SnippetTemplateEngine.ValueEncoding =
            QuicklinkDestination.usesURLEncoding(quicklink.link) ? .percentEncoding : .none
        // The override outlives the trip through the fields, so it is honoured on the way back.
        attempt.forcingDefaultApp =
            attempt.forcingDefaultApp || pendingDefaultAppOverride == quicklink.id
        let expansion = SnippetTemplateEngine.expand(
            text: quicklink.link, context: attempt.context, userArguments: attempt.values,
            encoding: encoding)
        guard expansion.missingArguments.isEmpty else {
            pendingDefaultAppOverride = attempt.forcingDefaultApp ? quicklink.id : nil
            promptForArguments(quicklink, values: attempt.values)
            return nil
        }
        pendingDefaultAppOverride = nil
        guard expansion.readsSelection, attempt.context.selection.isEmpty else {
            return performQuicklinkOpen(
                quicklink, link: expansion.text, forcingDefaultApp: attempt.forcingDefaultApp)
        }
        // An empty `{selection}` fails rather than opening a search for nothing.
        guard let app = attempt.copySource else {
            effects.showMessage(
                attempt.selectionDenied
                    ? Permissions.appControlInstructions
                    : String(localized: "Couldn’t get the selected text"),
                .danger)
            return nil
        }
        return Task {
            guard let copied = await copyingSelection(into: attempt, from: app) else { return }
            await finishOpening(open(copied))
        }
    }

    private func copyingSelection(
        into attempt: OpenAttempt, from app: NSRunningApplication
    ) async -> OpenAttempt? {
        guard !Task.isCancelled else { return nil }
        // The palette holds key, so the ⌘C would land in its own search field.
        if effects.isPaletteVisible() { effects.hidePalette(false) }
        var attempt = attempt
        attempt.context.selection = await effects.copySelection(app) ?? ""
        attempt.copySource = nil
        guard !Task.isCancelled, let quicklink = openableQuicklink(id: attempt.quicklink.id) else {
            return nil
        }
        if attempt.context.selection.isEmpty, !app.isTerminated {
            attempt.selectionDenied = !effects.canControl(app)
        }
        attempt.quicklink = quicklink
        return attempt
    }

    /// Search Quicklinks is the one argument surface, so a shortcut missing values lands there.
    private func promptForArguments(_ quicklink: Quicklink, values: [String: String]) {
        effects.showPalette(.quicklinks)
        // After the show: `prepare` runs inside it and would clear everything set beforehand.
        palette.selection = store.enabled.firstIndex(of: quicklink) ?? 0
        for (name, value) in values {
            palette.commandArguments[PaletteState.argumentKey(quicklink.entryID, name)] = value
        }
        palette.pendingArgumentEntryID = quicklink.entryID
    }

    private func performQuicklinkOpen(
        _ quicklink: Quicklink, link: String, forcingDefaultApp: Bool
    ) -> Task<Void, Never>? {
        if effects.isPaletteVisible() { effects.hidePalette(false) }
        // Tinycast's own link stays in-process: chosen here, so it never asks or steals focus.
        if let url = URL(string: link), effects.handlesDeepLink(url) {
            effects.openDeepLink(url, .tinycast)
            return nil
        }
        let openWith = forcingDefaultApp ? nil : quicklink.openWithBundleID
        return Task {
            guard !Task.isCancelled else { return }
            do throws(QuicklinkLauncher.Failure) {
                try await effects.launch(link, openWith, settings.quicklinkOpensNewWindow)
            } catch {
                guard !Task.isCancelled else { return }
                await presentQuicklinkFailure(quicklink, link: link, failure: error)
            }
        }
    }

    private func presentQuicklinkFailure(
        _ quicklink: Quicklink, link: String, failure: QuicklinkLauncher.Failure
    ) async {
        let symbol = quicklink.iconSymbol ?? Quicklink.sfSymbol
        guard let bundleID = failure.missingApplicationBundleID else {
            await effects.showNotice(
                String(localized: "Couldn’t Open \(quicklink.name)"),
                failure.localizedDescription, symbol, .danger)
            return
        }
        // The only failure with a usable second option, so it offers it rather than dead-ending.
        let name = applicationName(forBundleID: bundleID) ?? bundleID
        guard
            await effects.reportFailure(
                String(localized: "Couldn’t Open \(quicklink.name)"),
                String(localized: "\(name) isn’t installed any more."), symbol,
                String(localized: "Open with Default")), !Task.isCancelled
        else { return }
        await finishOpening(performQuicklinkOpen(quicklink, link: link, forcingDefaultApp: true))
    }

    private func finishOpening(_ task: Task<Void, Never>?) async {
        guard let task else { return }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func applicationName(forBundleID bundleID: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .flatMap { FileManager.default.displayName(atPath: $0.path) }
    }

    // MARK: - Library

    @discardableResult
    func addQuicklink(_ draft: Quicklink) throws -> Quicklink {
        try store.add(draft)
    }

    func updateQuicklink(_ draft: Quicklink) throws {
        try store.update(draft)
    }

    func deleteQuicklink(id: UUID, alwaysConfirm: Bool = false) async {
        guard let quicklink = store.quicklink(id: id) else { return }
        if alwaysConfirm || settings.quicklinkConfirmsBeforeDelete {
            guard
                await effects.confirm(
                    String(localized: "Delete “\(quicklink.name)”?"),
                    String(localized: "Its shortcut, favorite slot and learned ranking go with it."),
                    quicklink.iconSymbol ?? Quicklink.sfSymbol, String(localized: "Delete"),
                    .danger, .destructive)
            else { return }
        }
        if !effects.sendToMainApp(.deleteQuicklink(id)) {
            await removeQuicklink(id: id)
        }
    }

    func removeQuicklink(id: UUID) async {
        guard let quicklink = store.quicklink(id: id) else { return }
        // Unwound only once the row is gone: a failed delete must not strand its references.
        do {
            try store.remove(id: id)
        } catch {
            await effects.showNotice(
                String(localized: "Couldn’t Delete “\(quicklink.name)”"), error.localizedDescription,
                quicklink.iconSymbol ?? Quicklink.sfSymbol, .danger)
            return
        }
        removeQuicklinkReferences(ids: [id], entryIDs: [quicklink.entryID])
    }

    func toggleQuicklinkPinned(id: UUID) {
        do { try store.togglePinned(id: id) } catch { report(error) }
    }

    func setQuicklinkShowsInRootSearch(_ shows: Bool, id: UUID) {
        do { try store.setShowsInRootSearch(shows, id: id) } catch { report(error) }
    }

    /// Keeps the row and its shortcut, but takes it out of every surface that could open it.
    func setQuicklinkEnabled(_ enabled: Bool, id: UUID) {
        do { try store.setEnabled(enabled, id: id) } catch { report(error) }
    }

    func copyQuicklink(id: UUID) {
        guard let quicklink = openableQuicklink(id: id) else { return }
        effects.hidePalette(false)
        guard effects.copyText(quicklink.link) else {
            effects.showMessage(String(localized: "Couldn’t copy link"), .danger)
            return
        }
        effects.showMessage(String(localized: "Link copied"), .success)
    }

    func duplicateQuicklink(id: UUID) {
        do { _ = try store.duplicate(id: id) } catch { report(error) }
    }

    /// Quicklinks are authored data, so a refused write says so rather than reading as a no-op.
    private func report(_ error: QuicklinkError) {
        Task {
            await effects.showNotice(
                String(localized: "Couldn’t Save the Change"), error.localizedDescription,
                Quicklink.sfSymbol, .danger)
        }
    }

    func editQuicklink(_ quicklink: Quicklink?) {
        guard settings.quicklinksEnabled else { return }
        editor = QuicklinkEditorSession(quicklink: quicklink)
        effects.showPalette(.quicklinkEditor)
    }

    /// A new quicklink already filled in, from a link; nothing is written until it is saved.
    func createQuicklink(name: String, link: String, openWithBundleID: String?) {
        guard settings.quicklinksEnabled else { return }
        let editor = QuicklinkEditorSession(quicklink: nil)
        editor.name = name
        editor.link = link
        editor.openWithBundleID = openWithBundleID
        self.editor = editor
        effects.showPalette(.quicklinkEditor)
    }

    func saveQuicklink() {
        guard settings.quicklinksEnabled, let editor, editor.canSave else { return }
        do {
            var draft = editor.draft(now: Date())
            let confirmation: String
            if editor.original == nil {
                try addQuicklink(draft)
                confirmation = String(localized: "Quicklink created")
            } else {
                guard let current = store.quicklink(id: draft.id) else {
                    editor.errorMessage = String(
                        localized: "This quicklink was deleted. Copy your changes before closing.")
                    return
                }
                draft.isEnabled = current.isEnabled
                try updateQuicklink(draft)
                confirmation = String(localized: "Quicklink saved")
            }
            cancelQuicklinkEditing()
            effects.showMessage(confirmation, .success)
        } catch {
            editor.errorMessage = error.localizedDescription
        }
    }

    func cancelQuicklinkEditing() {
        guard palette.mode == .quicklinkEditor else { return }
        if !palette.pop(preservingSelection: true) {
            effects.hidePalette(true)
            palette.prepare(mode: .launcher)
        }
        editor = nil
    }

    func editorDidClose(_ editor: QuicklinkEditorSession) {
        if self.editor === editor { self.editor = nil }
    }

    /// Revealing needs a real path, which a template lacks until it expands.
    static func revealablePath(of quicklink: Quicklink) -> String? {
        guard !QuicklinkDestination.containsPlaceholder(quicklink.link),
            case .path(let path)? = QuicklinkDestination.detect(quicklink.link)
        else { return nil }
        return path
    }

    /// False for a link that names no file or folder, leaving ⌘F unhandled.
    @discardableResult
    func showQuicklinkInFinder(_ quicklink: Quicklink) -> Bool {
        guard let path = Self.revealablePath(of: quicklink) else { return false }
        effects.hidePalette(false)
        effects.reveal(URL(fileURLWithPath: path))
        return true
    }

    @discardableResult
    func replaceQuicklinks(_ incoming: [Quicklink]) -> Int {
        let previous = store.quicklinks
        let count = store.replace(with: incoming)
        let liveIDs = Set(store.quicklinks.map(\.id))
        let removed = previous.filter { !liveIDs.contains($0.id) }
        removeQuicklinkReferences(
            ids: Set(removed.map(\.id)), entryIDs: Set(removed.map(\.entryID)))
        return count
    }

    private func removeQuicklinkReferences(ids: Set<UUID>, entryIDs: Set<String>) {
        for id in ids {
            let action = HotKeyAction.quicklink(id: id)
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

    // MARK: - Import & export

    func exportQuicklinks() async {
        guard !store.quicklinks.isEmpty else {
            await effects.showNotice(
                String(localized: "Nothing to Export"),
                String(localized: "You haven’t created any quicklinks yet."), Quicklink.sfSymbol, .neutral)
            return
        }
        guard let url = BackupActions.chooseSaveLocation(named: "Tinycast-Quicklinks") else {
            return
        }
        do {
            try QuicklinkArchive.encode(store.quicklinks).write(to: url, options: .atomic)
            effects.showMessage(String(localized: "Exported \(store.quicklinks.count) Quicklinks"), .success)
        } catch {
            await effects.showNotice(
                String(localized: "Export Failed"), error.localizedDescription, Quicklink.sfSymbol, .danger)
        }
    }

    /// Merges into the library the way Settings → Import does, so Raycast and JSON share one rule.
    @discardableResult
    func addImportedQuicklinks(_ incoming: [Quicklink]) -> (added: [Quicklink], skipped: Int) {
        let merge = QuicklinkArchive.merge(incoming, into: store.quicklinks)
        return (store.append(merge.additions), merge.skipped)
    }

    /// A link's batch: nothing is added until the reader agrees, and duplicates are skipped.
    func importQuicklinks(offered incoming: [Quicklink]) async {
        guard settings.quicklinksEnabled, !incoming.isEmpty else { return }
        guard
            await effects.confirm(
                String(localized: "Add \(incoming.count) quicklinks from a link?"),
                incoming.map { $0.name.isEmpty ? $0.link : "\($0.name) — \($0.link)" }
                    .joined(separator: "\n"),
                Quicklink.sfSymbol, String(localized: "Add"), .neutral, .standard)
        else { return }
        let added = addImportedQuicklinks(incoming).added
        guard !added.isEmpty else {
            return effects.showMessage(String(localized: "Nothing to Import"), .neutral)
        }
        effects.showMessage(String(localized: "Imported \(added.count) quicklinks."), .success)
    }

    func importQuicklinks() async {
        guard let url = BackupActions.chooseJSONFile() else { return }
        do {
            let incoming = try QuicklinkArchive.decode(Data(contentsOf: url))
            let added = addImportedQuicklinks(incoming).added
            // Everything offered was already here, so say so rather than "0 imported".
            guard !added.isEmpty else {
                await effects.showNotice(
                    String(localized: "Nothing to Import"),
                    String(localized: "Every quicklink in this file is already in your library."),
                    Quicklink.sfSymbol, .neutral)
                return
            }
            let skipped = incoming.count - added.count
            let summary =
                skipped == 0
                ? String(localized: "Imported \(added.count) quicklinks.")
                : String(
                    localized: """
                        Imported \(added.count) quicklinks. Skipped \(skipped) already in your library.
                        """)
            await effects.showNotice(
                String(localized: "Quicklinks Imported"), summary, Quicklink.sfSymbol, .success)
        } catch {
            await effects.showNotice(
                String(localized: "Import Failed"), error.localizedDescription, Quicklink.sfSymbol, .danger)
        }
    }
}
