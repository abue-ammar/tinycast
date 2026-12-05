import Foundation

/// Extension commands: launcher rows, the run funnel, the screen, menu bar items and schedules.
@MainActor
@Observable
final class ExtensionCoordinator {
    /// The view command on the extension screen, until the screen closes.
    struct Shown {
        let id: ExtensionCommandID
        let bundle: ExtensionBundle
        let session: ExtensionSession
    }

    /// One row per command of every bundle that may run, read from manifests alone.
    private(set) var entries: [AppEntry] = []
    private(set) var bundles: [String: ExtensionBundle] = [:]
    private(set) var shown: Shown?
    /// What the user has entered, while the last render is a Form.
    private(set) var form: ExtensionFormSession? {
        didSet { palette.showsExtensionForm = form != nil }
    }

    private let settings: AppSettings
    private let appIndex: AppIndex
    private let palette: PaletteState
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore
    /// The last `ui(matching:)`, dropped whenever the tree changes.
    @ObservationIgnored private var narrowed: (query: String, ui: ExtensionUI)?
    /// The last search the session was sent.
    @ObservationIgnored private var sentSearch = ""
    /// The user ran an action and no render has come since.
    @ObservationIgnored private var awaitsActionRender = false
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var statusItems: [ExtensionCommandID: ExtensionStatusItemController] = [:]
    @ObservationIgnored private lazy var scheduler = ExtensionRefreshScheduler(
        snapshots: core.extensionSnapshots
    ) { [weak self] in self?.runScheduled($0) }

    init(
        settings: AppSettings, appIndex: AppIndex, palette: PaletteState,
        paletteCoordinator: PaletteCoordinator, core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.palette = palette
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    func name(of id: ExtensionCommandID) -> String? {
        command(for: id)?.title
    }

    func command(for id: ExtensionCommandID) -> ExtensionManifest.Command? {
        lookUp(id)?.command
    }

    // MARK: - Feature presence

    /// Off drops every row and leaves the screen; the manager has already stopped the processes.
    func applyPresence() {
        guard settings.extensionsEnabled else {
            refreshTask?.cancel()
            refreshTask = nil
            core.extensionDeadlines.disable()
            publish([])
            return
        }
        #if DEBUG
            if !isDeveloperModeOn {
                core.extensionDeadlines.setExtensions(
                    bundles.filter { $0.value.origin != .developer }.mapValues(\.manifest.name))
            }
        #endif
        refresh()
    }

    /// A newer refresh replaces one in flight, so a switch flipped meanwhile is never lost.
    @discardableResult
    func refresh() -> Task<Void, Never>? {
        guard settings.extensionsEnabled else { return nil }
        refreshTask?.cancel()
        let developerMode = isDeveloperModeOn
        let task = Task {
            let found = await Self.scan(developerMode: developerMode)
            guard !Task.isCancelled, settings.extensionsEnabled else { return }
            refreshTask = nil
            publish(found)
        }
        refreshTask = task
        return task
    }

    private var isDeveloperModeOn: Bool {
        #if DEBUG
            settings.extensionDeveloperMode
        #else
            false
        #endif
    }

    @concurrent
    private static func scan(developerMode: Bool) async -> [ExtensionBundle] {
        ExtensionBundle.available(developerMode: developerMode)
    }

    /// A screen whose extension is no longer listed is left, so it never shows a command that's gone.
    private func publish(_ found: [ExtensionBundle]) {
        let listed = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if listed != bundles { bundles = listed }
        if ProcessRole.current == .main {
            core.extensionDeadlines.setExtensions(listed.mapValues(\.manifest.name))
        }
        if let shown, bundles[shown.id.extensionID] == nil { leaveScreen() }
        publishRows()
    }

    private func publishRows() {
        let rows = bundles.values.sorted { $0.id < $1.id }.flatMap { bundle in
            bundle.manifest.commands.map { command in
                let id = ExtensionCommandID(extensionID: bundle.id, command: command.name)
                return AppEntry(bundle, command: command, subtitle: core.extensionSnapshots.subtitle(for: id))
            }
        }
        guard rows != entries else { return }
        entries = rows
        appIndex.setExtensionCommands(rows)
    }

    func setSubtitle(_ subtitle: String?, for id: ExtensionCommandID) {
        core.extensionSnapshots.setSubtitle(subtitle, for: id)
        publishRows()
    }

    /// Files first, so a bundle that can't be moved keeps its settings and shortcuts.
    func uninstall(_ id: String) throws {
        guard let bundle = bundles[id] else { return }
        core.extensions.stop(id)
        try ExtensionUninstallRunner().remove(bundle, dataFolder: bundle.dataFolder)
        core.extensionDeadlines.remove(extensionID: id)
        publish(bundles.values.filter { $0.id != id })
        // Items before snapshots, so a late render from its stopping run can't save them again.
        applyBackground()
        removeReferences(to: bundle)
        try core.installedExtensions.remove(id)
    }

    private func removeReferences(to bundle: ExtensionBundle) {
        let ids = bundle.manifest.commands.map {
            ExtensionCommandID(extensionID: bundle.id, command: $0.name)
        }
        for id in ids {
            let action = HotKeyAction.extensionCommand(id)
            if core.hotKeys.recordingAction == action { core.hotKeys.recordingAction = nil }
            core.hotKeys.setBinding(nil, for: action)
            core.launcherRanking.reset(itemKey: id.entryID)
        }
        let entryIDs = Set(ids.map(\.entryID))
        core.favorites.remove(keys: entryIDs)
        core.visibility.removeItemKeys(entryIDs)
        core.aliases.removeKeys(entryIDs)
        core.extensionSnapshots.remove(extensionID: bundle.id)
    }

    // MARK: - Running

    /// The one funnel for a launcher row, a global shortcut and a link.
    func run(_ id: ExtensionCommandID, arguments: [String: String] = [:], launchContext: String? = nil) {
        guard settings.extensionsEnabled else { return }
        // A second press of the command's shortcut closes its screen, as in every palette mode.
        if isShowingScreen(of: id) { return paletteCoordinator.hidePalette() }
        if let found = lookUp(id) {
            return start(
                id, bundle: found.bundle, command: found.command, arguments: arguments,
                launchContext: launchContext)
        }
        // A chord can name a command packed or installed since the last scan.
        guard let scan = refresh() else { return }
        Task {
            await scan.value
            guard !scan.isCancelled, settings.extensionsEnabled, let found = lookUp(id) else { return }
            start(
                id, bundle: found.bundle, command: found.command, arguments: arguments,
                launchContext: launchContext)
        }
    }

    /// Another command of the extension asked; in the background it shows no UI.
    func launch(_ id: ExtensionCommandID, context: String?, inBackground: Bool) -> Bool {
        guard settings.extensionsEnabled, let found = lookUp(id) else { return false }
        guard inBackground else {
            start(id, bundle: found.bundle, command: found.command, arguments: [:], launchContext: context)
            return true
        }
        switch found.command.mode {
        case .view:
            return false
        case .noView:
            return core.extensions.run(
                found.bundle, command: id.command, reason: .command, launchContext: context)
                != nil
        case .menuBar:
            return statusItems[id]?.refresh(.command, launchContext: context) ?? false
        }
    }

    private func start(
        _ id: ExtensionCommandID, bundle: ExtensionBundle, command: ExtensionManifest.Command,
        arguments: [String: String], launchContext: String?
    ) {
        if command.missingArgument(in: arguments) != nil {
            paletteCoordinator.showArguments(
                of: AppEntry(bundle, command: command, subtitle: nil),
                values: arguments, launchContext: launchContext)
            return
        }
        palette.clearExtensionArguments()
        if command.mode == .menuBar {
            return runMenuBarCommand(id, arguments: arguments, launchContext: launchContext)
        }
        if command.mode == .view {
            closeScreen()
        } else if paletteCoordinator.isVisible {
            paletteCoordinator.hidePalette()
        }
        guard
            let session = core.extensions.run(
                bundle, command: id.command, reason: .user, arguments: arguments, launchContext: launchContext
            )
        else { return }
        if command.mode == .view {
            if session.state != .gone { show(session, of: id, bundle: bundle) }
        } else {
            session.onUIChange = { [weak self, weak session] _ in
                guard let self, let session, session.state == .running else { return }
                closeScreen()
                show(session, of: id, bundle: bundle)
            }
        }
    }

    /// Running it from the palette shows it in the menu bar, and this run fills the item.
    private func runMenuBarCommand(
        _ id: ExtensionCommandID, arguments: [String: String], launchContext: String?
    ) {
        if paletteCoordinator.isVisible { paletteCoordinator.hidePalette() }
        if let item = statusItems[id] {
            item.refresh(.user, arguments: arguments, launchContext: launchContext)
            return
        }
        var record = core.installedExtensions.record(for: id.extensionID)
        record[showsInMenuBar: id.command] = true
        do {
            try core.installedExtensions.save(record, for: id.extensionID)
        } catch {
            return core.showMessage(String(localized: "The settings couldn't be saved."), tone: .danger)
        }
        applyBackground(skippingInitialRunOf: id)
        statusItems[id]?.refresh(.user, arguments: arguments, launchContext: launchContext)
    }

    private func isShowingScreen(of id: ExtensionCommandID) -> Bool {
        guard paletteCoordinator.isShowing(.extensionCommand), let shown else { return false }
        return shown.id == id && shown.session.state != .gone
    }

    private func show(_ session: ExtensionSession, of id: ExtensionCommandID, bundle: ExtensionBundle) {
        session.isShown = true
        session.onUIChange = { [weak self, weak session] previous in
            guard let self, let session else { return }
            uiChanged(in: session, from: previous)
        }
        shown = Shown(id: id, bundle: bundle, session: session)
        paletteCoordinator.showPalette(mode: .extensionCommand)
    }

    /// Leaving the screen any way ends its command.
    func closeScreen() {
        shown?.session.stop(.closed)
        shown = nil
        form = nil
        narrowed = nil
        sentSearch = ""
        awaitsActionRender = false
    }

    private func leaveScreen() {
        if palette.mode == .extensionCommand { palette.prepare(mode: .launcher) }
        closeScreen()
    }

    // MARK: - Menu bar and background

    func saveSettings(_ record: ExtensionRecord, secrets: [String: String], for id: String) throws {
        let installed = core.installedExtensions
        let changed =
            if let bundle = bundles[id], installed.record(for: id).preferences == record.preferences {
                try installed.secrets(for: bundle.manifest) != secrets.filter { !$0.value.isEmpty }
            } else {
                true
            }
        if changed {
            core.extensions.invalidate(id)
            core.extensionSnapshots.invalidateMenuBars(for: id)
            for (command, item) in statusItems where command.extensionID == id {
                item.clearSnapshot()
            }
        }
        try installed.save(record, secrets: secrets, for: id)
        if changed {
            applyBackground()
            for (command, item) in statusItems where command.extensionID == id {
                item.refresh(.launch)
            }
        }
    }

    func invalidateMenuBarSnapshot(_ id: ExtensionCommandID) -> Bool {
        guard command(for: id)?.mode == .menuBar else { return false }
        core.extensions.invalidate(id.extensionID, command: id.command)
        core.extensionSnapshots.invalidateMenuBar(for: id)
        statusItems[id]?.clearSnapshot()
        return true
    }

    /// Items and schedules follow the listed bundles and their switches; off leaves none.
    func applyBackground(skippingInitialRunOf userCommand: ExtensionCommandID? = nil) {
        var shown: [ExtensionCommandID: (bundle: ExtensionBundle, title: String)] = [:]
        var refreshed: [ExtensionCommandID: ExtensionManifest.Interval] = [:]
        if settings.extensionsEnabled {
            for bundle in bundles.values {
                let record = core.installedExtensions.record(for: bundle.id)
                for command in record.shownMenuBarCommands(of: bundle.manifest) {
                    shown[ExtensionCommandID(extensionID: bundle.id, command: command.name)] =
                        (bundle, command.title)
                }
                for (command, interval) in record.refreshIntervals(of: bundle.manifest) {
                    refreshed[ExtensionCommandID(extensionID: bundle.id, command: command)] = interval
                }
            }
        }
        for (id, item) in statusItems where shown[id]?.bundle != item.bundle {
            item.remove()
            statusItems[id] = nil
            core.extensions.invalidate(id.extensionID, command: id.command)
        }
        for (id, found) in shown where statusItems[id] == nil {
            let item = ExtensionStatusItemController(
                id: id, title: found.title, bundle: found.bundle, snapshots: core.extensionSnapshots,
                countdownDate: { [deadlines = core.extensionDeadlines] in
                    deadlines.date(for: $0, of: id.extensionID)
                }
            ) { [weak self] reason, arguments, context in
                self?.runWithoutScreen(id, reason: reason, arguments: arguments, launchContext: context)
            }
            statusItems[id] = item
            if id != userCommand { item.refresh(.launch) }
        }
        scheduler.schedule(refreshed)
    }

    func updateCountdowns() {
        for item in statusItems.values { item.updateCountdown() }
    }

    private func runScheduled(_ id: ExtensionCommandID) {
        if let item = statusItems[id] {
            item.refresh(.schedule)
        } else {
            runWithoutScreen(id, reason: .schedule)
        }
    }

    /// Whatever it renders is a menu bar item's to draw, or nobody's.
    @discardableResult
    private func runWithoutScreen(
        _ id: ExtensionCommandID, reason: ExtensionWire.Start.Reason,
        arguments: [String: String] = [:], launchContext: String? = nil
    ) -> ExtensionSession? {
        guard let bundle = bundles[id.extensionID] else { return nil }
        return core.extensions.run(
            bundle, command: id.command, reason: reason, arguments: arguments, launchContext: launchContext)
    }

    // MARK: - The screen

    /// The last render, or the main app's own Detail once no process is left to render.
    var ui: ExtensionUI? {
        guard let session = shown?.session, session.state != .gone else { return Self.stopped }
        return session.ui
    }

    private static var stopped: ExtensionUI {
        let title = String(localized: "This command stopped.")
        let advice = String(localized: "Run it again to reopen it.")
        return .detail(ExtensionUI.Detail(markdown: "## \(title)\n\n\(advice)"))
    }

    /// A Detail isn't searched, so its field names the command instead.
    var searchPrompt: String? {
        if case .detail? = ui { return shown.flatMap { name(of: $0.id) } }
        return ui?.searchPlaceholder
    }

    /// Filtered once per query, because the palette reads its rows many times per key press.
    func ui(matching query: String) -> ExtensionUI? {
        guard let ui else { return nil }
        if let narrowed, narrowed.query == query { return narrowed.ui }
        let result = ui.filtered(by: query)
        narrowed = (query, result)
        return result
    }

    private func uiChanged(in session: ExtensionSession, from previous: ExtensionUI?) {
        guard shown?.session === session else { return }
        narrowed = nil
        let followsAction = awaitsActionRender
        awaitsActionRender = false
        updateForm(afterAction: followsAction)
        guard palette.mode == .extensionCommand else { return }
        if let previous { moveHighlight(from: previous, afterAction: followsAction) }
        sendSearch(palette.query)
    }

    /// A submitted Form starts over; any other render keeps what the user has entered.
    private func updateForm(afterAction: Bool) {
        guard case .form(let tree)? = ui else { return form = nil }
        guard let form else { return form = ExtensionFormSession(tree) }
        if afterAction { form.reset(to: tree) } else { form.update(to: tree) }
    }

    /// The palette's selection still indexes `previous`, narrowed by the same query.
    private func moveHighlight(from previous: ExtensionUI, afterAction: Bool) {
        guard let ui, let rows = self.ui(matching: palette.query)?.rows else { return }
        if ui.isAnotherScreen(than: previous) {
            if afterAction { palette.query = "" }
            palette.selection = 0
            palette.resetToken = UUID()
            return
        }
        let previousRows = previous.filtered(by: palette.query).rows
        let index = min(max(palette.selection, 0), max(previousRows.count - 1, 0))
        // Search results start at the top.
        if ui.handlesSearch, index == 0 { return }
        let moved = ExtensionUI.highlight(index, from: previousRows, to: rows)
        guard moved != palette.selection else { return }
        palette.selection = moved
        palette.followToken = UUID()
    }

    func queryChanged(to text: String) {
        awaitsActionRender = false
        sendSearch(text)
    }

    private func sendSearch(_ text: String) {
        guard ui?.handlesSearch == true, text != sentSearch else { return }
        sentSearch = text
        send(.search(text: text))
    }

    // MARK: - Host calls

    /// The app is read before the palette hides, because hiding changes which one is in front.
    func paste(_ text: String) {
        let target = paletteCoordinator.targetApp
        if paletteCoordinator.isVisible { paletteCoordinator.hidePalette(restoreFocus: false) }
        Paster.pasteString(text, previousApp: target)
    }

    /// Nil for Tinycast's own window: reading it from here would wait on ourselves.
    var selectedText: String? {
        guard let target = paletteCoordinator.targetApp, target != .current else { return nil }
        return AccessibilityText.selection(in: target)
    }

    // MARK: - Input

    func select(_ row: String?) {
        send(.select(item: row))
    }

    /// A Form's action carries every field's value.
    func perform(_ action: String) {
        awaitsActionRender = true
        guard let form else { return send(.action(action)) }
        send(.submit(action: action, values: form.values))
    }

    /// ⌘↵ in a Form, which its focused field would otherwise take.
    func submitForm() {
        guard case .form(let tree)? = ui, let action = tree.actions.first else { return }
        perform(action.id)
    }

    /// Escape in a Form, for the same reason.
    func leaveForm() {
        switch settings.escapeKeyBehavior {
        case .navigateBackOrClose:
            if !palette.pop() { paletteCoordinator.hidePalette() }
        case .closeAndPopToRoot:
            paletteCoordinator.hidePalette()
            paletteCoordinator.popToRootNow()
        }
    }

    private func send(_ input: ExtensionWire.Input) {
        shown?.session.send(input)
    }

    private func lookUp(
        _ id: ExtensionCommandID
    ) -> (bundle: ExtensionBundle, command: ExtensionManifest.Command)? {
        guard let bundle = bundles[id.extensionID],
            let command = bundle.manifest.commands.first(where: { $0.name == id.command })
        else { return nil }
        return (bundle, command)
    }
}

private extension AppEntry {
    /// Named as the extension wrote it, under the subtitle it set or the extension's name.
    init(_ bundle: ExtensionBundle, command: ExtensionManifest.Command, subtitle: String?) {
        self.init(
            id: ExtensionCommandID(extensionID: bundle.id, command: command.name).entryID,
            name: command.title, url: bundle.url, bundleID: nil, kind: .extensionCommand,
            subtitle: subtitle ?? bundle.manifest.name,
            iconOverride: bundle.icon)
    }
}
