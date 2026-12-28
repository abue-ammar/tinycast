import AppKit

/// Extension commands: launcher rows, the run funnel, the screen, menu bar items and schedules.
@MainActor
@Observable
final class ExtensionCoordinator {
    /// The view command on the extension screen, until the screen closes.
    struct Shown {
        let id: ExtensionCommandID
        let bundle: ExtensionBundle
        let screen: ExtensionScreenSession
    }

    private(set) var bundles: [String: ExtensionBundle] = [:]
    private(set) var shown: Shown?
    private(set) var widgets: [ExtensionCommandID: ExtensionWidgetSession] = [:]
    let remoteImages = ExtensionDataImage.RemoteCache()

    private let settings: AppSettings
    private let appIndex: AppIndex
    private let palette: PaletteState
    private let paletteCoordinator: PaletteCoordinator
    private let files: ExtensionFileAccess
    private let quickLook: PaletteQuickLookController
    private unowned let core: AppCore
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var statusItems: [ExtensionCommandID: ExtensionStatusItemController] = [:]
    @ObservationIgnored private lazy var scheduler = ExtensionRefreshScheduler(
        snapshots: core.extensionSnapshots
    ) { [weak self] in self?.runScheduled($0) }

    init(
        settings: AppSettings, appIndex: AppIndex, palette: PaletteState,
        paletteCoordinator: PaletteCoordinator, files: ExtensionFileAccess,
        quickLook: PaletteQuickLookController, core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.palette = palette
        self.paletteCoordinator = paletteCoordinator
        self.files = files
        self.quickLook = quickLook
        self.core = core
    }

    func name(of id: ExtensionCommandID) -> String? {
        command(for: id)?.title
    }

    func command(for id: ExtensionCommandID) -> ExtensionManifest.Command? {
        lookUp(id)?.command
    }

    // MARK: - Feature presence

    var listingKey: [Bool] { [settings.extensionsEnabled, isDeveloperModeOn] }

    /// Stop processes before closing their screens.
    func applySettings() {
        let enabled = settings.extensionsEnabled
        core.extensions.setEnabled(enabled)
        #if DEBUG
            core.extensions.setDeveloperMode(isDeveloperModeOn)
            if enabled, !isDeveloperModeOn {
                let storeBundles = bundles.filter { $0.value.origin != .developer }
                core.extensionDeadlines.setExtensions(storeBundles.mapValues(\.manifest.name))
                if storeBundles.count != bundles.count { applyPowerExtensions(storeBundles) }
            }
        #endif
        if enabled {
            refresh()
        } else {
            refreshTask?.cancel()
            refreshTask = nil
            core.extensionDeadlines.disable()
            core.extensionPower.disable()
            publish([])
        }
        applyBackground()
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

    func whenCommandsReady(_ perform: @escaping @MainActor () -> Void) {
        guard let scan = refreshTask else { return perform() }
        Task {
            await scan.value
            guard !scan.isCancelled, !Task.isCancelled else { return }
            perform()
        }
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
        if listed != bundles {
            if let draft = palette.extensionArgumentDraft,
                let id = ExtensionCommandID(entryID: draft.entryID),
                listed[id.extensionID] != bundles[id.extensionID]
            {
                palette.clearExtensionArguments()
            }
            remoteImages.removeAll()
            bundles = listed
        }
        if ProcessRole.current == .main {
            core.extensionDeadlines.setExtensions(listed.mapValues(\.manifest.name))
            if settings.extensionsEnabled { applyPowerExtensions(listed) }
        }
        if let shown, bundles[shown.id.extensionID] == nil { leaveScreen() }
        publishRows()
    }

    private func applyPowerExtensions(_ bundles: [String: ExtensionBundle]) {
        let eligible = bundles.values.compactMap { bundle -> String? in
            guard bundle.manifest.permissions.contains(.powerAssertions),
                let api = bundle.manifest.api, ExtensionAPIVersion.current.canRun(api)
            else { return nil }
            return bundle.id
        }
        core.extensionPower.setExtensions(Set(eligible))
    }

    func icon(for id: ExtensionCommandID) -> TileArtwork? {
        guard let target = lookUp(id) else { return nil }
        return target.bundle.icon(for: target.command, record: record(for: id.extensionID))
    }

    private func record(for id: String) -> ExtensionRecord {
        if let mainApp = core.mainApp { return mainApp.status.extensions?[id] ?? ExtensionRecord() }
        return core.installedExtensions.record(for: id)
    }

    var entries: [AppEntry] {
        bundles.values.sorted { $0.id < $1.id }.flatMap { bundle in
            let record = record(for: bundle.id)
            return bundle.manifest.commands.map { command in
                let id = ExtensionCommandID(extensionID: bundle.id, command: command.name)
                return AppEntry(
                    bundle, command: command, record: record,
                    subtitle: core.extensionSnapshots.subtitle(for: id))
            }
        }
    }

    private func publishRows() {
        appIndex.setExtensionCommands(entries)
    }

    func setSubtitle(_ subtitle: String?, for id: ExtensionCommandID) {
        core.extensionSnapshots.setSubtitle(subtitle, for: id)
        publishRows()
    }

    /// Files first, so a bundle that can't be moved keeps its settings and shortcuts.
    func uninstall(_ id: String) throws {
        guard let bundle = bundles[id] else { return }
        core.extensions.stop(id)
        try ExtensionUninstallRunner().remove(bundle, dataFolder: bundle.dataFolder) {
            core.extensionPower.remove(extensionID: id)
        }
        core.extensionAuthorization.cancel(for: id)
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
        for id in ids where settings.widgetLayout.index(of: .extensionCommand(id)) != nil {
            settings.widgetLayout.remove(.extensionCommand(id))
        }
        core.extensionSnapshots.remove(extensionID: bundle.id)
    }

    // MARK: - Running

    /// The one funnel for a launcher row, a global shortcut and a link.
    func run(_ id: ExtensionCommandID, arguments: [String: String] = [:], launchContext: String? = nil) {
        guard settings.extensionsEnabled else { return }
        // A second press of the command's shortcut closes its screen, as in every palette mode.
        if arguments.isEmpty, isShowingScreen(of: id) { return paletteCoordinator.hidePalette() }
        if let found = lookUp(id) {
            return start(
                id, bundle: found.bundle, command: found.command, arguments: arguments,
                launchContext: launchContext)
        }
        // A chord can name a command packed or installed since the last scan.
        guard arguments.isEmpty, launchContext == nil else { return }
        if refreshTask == nil { refresh() }
        whenCommandsReady { [weak self] in
            guard let self, settings.extensionsEnabled, let found = lookUp(id) else { return }
            start(id, bundle: found.bundle, command: found.command, arguments: [:], launchContext: nil)
        }
    }

    func launchTarget(
        for id: ExtensionCommandID
    ) -> (bundle: ExtensionBundle, command: ExtensionManifest.Command)? {
        guard settings.extensionsEnabled, let found = lookUp(id),
            let api = found.bundle.manifest.api, ExtensionAPIVersion.current.canRun(api)
        else { return nil }
        return found
    }

    /// Another command of the extension asked; in the background it shows no UI.
    func launch(
        _ id: ExtensionCommandID, arguments: [String: String], context: String?, inBackground: Bool
    ) -> Bool {
        guard let found = launchTarget(for: id), found.command.acceptsLaunchArguments(arguments)
        else { return false }
        guard inBackground else {
            start(
                id, bundle: found.bundle, command: found.command, arguments: arguments, launchContext: context
            )
            return true
        }
        switch found.command.mode {
        case .view:
            return false
        case .noView:
            return core.extensions.run(
                found.bundle, command: id.command, reason: .command, arguments: arguments,
                launchContext: context)
                != nil
        case .menuBar:
            return statusItems[id]?.refresh(.command, arguments: arguments, launchContext: context) ?? false
        }
    }

    private func start(
        _ id: ExtensionCommandID, bundle: ExtensionBundle, command: ExtensionManifest.Command,
        arguments: [String: String], launchContext: String?
    ) {
        if command.missingArgument(in: arguments) != nil {
            paletteCoordinator.showArguments(
                of: AppEntry(bundle, command: command, record: record(for: id.extensionID), subtitle: nil),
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
        return shown.id == id && shown.screen.run.state != .gone
    }

    private func show(_ session: ExtensionSession, of id: ExtensionCommandID, bundle: ExtensionBundle) {
        let allowsFileAccess = bundle.manifest.permissions.contains(.fileAccess)
        let quickLookSession: ExtensionQuickLookSession? =
            if allowsFileAccess {
                ExtensionQuickLookSession(
                    resolveURL: { [files] in
                        try await files.previewURL($0, for: id.extensionID, command: id.command)
                    },
                    togglePanel: { [quickLook] in quickLook.toggle($0) }, closePanel: quickLook.close,
                    showFailure: { [unowned core] in
                        core.showMessage(String(localized: "Couldn’t preview this file."), tone: .danger)
                    })
            } else {
                nil
            }
        let screen = ExtensionScreenSession(
            run: session, palette: palette, files: files,
            allowsFileAccess: allowsFileAccess, quickLook: quickLookSession)
        session.returnToLauncher = { [weak self, weak session] action, clearQuery in
            guard let self, let screen = shown?.screen, screen.run === session,
                screen.ownsAction(action)
            else { return false }
            leaveScreen(clearQuery: clearQuery)
            return true
        }
        shown = Shown(id: id, bundle: bundle, screen: screen)
        paletteCoordinator.showPalette(mode: .extensionCommand)
    }

    /// Leaving the screen any way ends its command.
    func closeScreen() {
        shown?.screen.close()
        shown = nil
    }

    private func leaveScreen(clearQuery: Bool = true) {
        if palette.mode == .extensionCommand { palette.returnToLauncher(clearQuery: clearQuery) }
        closeScreen()
    }

    // MARK: - Menu bar, launcher widgets and background

    func saveSettings(_ record: ExtensionRecord, secrets: [String: String], for id: String) throws {
        let installed = core.installedExtensions
        let previous = installed.record(for: id)
        let changed =
            if let bundle = bundles[id], previous.preferences == record.preferences,
                previous.filePreferences == record.filePreferences
            {
                try installed.secrets(for: bundle.manifest) != secrets.filter { !$0.value.isEmpty }
            } else {
                true
            }
        try installed.save(record, secrets: secrets, for: id)
        if previous.iconGlyph != record.iconGlyph || previous.iconTint != record.iconTint { publishRows() }
        guard changed else { return }
        core.extensions.invalidate(id)
        clearSnapshots(for: id)
        applyBackground()
        for (command, item) in statusItems where command.extensionID == id {
            item.refresh(.launch)
        }
    }

    func clearSnapshots(for id: String) {
        for (command, widget) in widgets where command.extensionID == id { widget.invalidate() }
        core.extensionSnapshots.invalidateMenuBars(for: id)
        for (command, item) in statusItems where command.extensionID == id { item.clearSnapshot() }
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
        applyWidgets()
    }

    var widgetIDs: [ExtensionCommandID] {
        bundles.values.sorted { $0.id < $1.id }.flatMap { bundle in
            bundle.manifest.commands.compactMap { command in
                guard command.widget != nil else { return nil }
                let id = ExtensionCommandID(extensionID: bundle.id, command: command.name)
                return widgetTarget(id) == nil ? nil : id
            }
        }
    }

    func applyWidgets() {
        let slots = settings.widgetLayout.visible
        for (id, widget) in widgets
        where !slots.contains(where: { $0.kind == .extensionCommand(id) })
            || widgetTarget(id)?.bundle != widget.bundle
        {
            widget.setVisible(false)
            widget.invalidate()
            widgets[id] = nil
        }
        for slot in slots {
            guard case .extensionCommand(let id) = slot.kind, widgets[id] == nil,
                let target = widgetTarget(id), let widget = target.command.widget
            else { continue }
            widgets[id] = ExtensionWidgetSession(
                bundle: target.bundle, interval: widget.interval
            ) { [weak self] in
                guard let self, widgetTarget(id)?.bundle == target.bundle,
                    settings.widgetLayout.visible.contains(where: { $0.kind == slot.kind })
                else { return nil }
                return runWithoutScreen(id, reason: .widget)
            }
        }
    }

    func widgetTarget(
        _ id: ExtensionCommandID
    ) -> (bundle: ExtensionBundle, command: ExtensionManifest.Command)? {
        #if DEBUG
            guard let target = launchTarget(for: id), target.command.mode == .view,
                target.command.widget != nil
            else { return nil }
            return target
        #else
            return nil
        #endif
    }

    func updateCountdowns() {
        for item in statusItems.values { item.updateCountdown() }
    }

    func refreshPowerMenus(for extensionID: String) {
        guard settings.extensionsEnabled, let bundle = bundles[extensionID] else { return }
        let record = core.installedExtensions.record(for: extensionID)
        for command in record.refreshIntervals(of: bundle.manifest).keys {
            let id = ExtensionCommandID(extensionID: extensionID, command: command)
            statusItems[id]?.refreshForPowerChange()
        }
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

    /// A Detail isn't searched, so its field names the command instead.
    var searchPrompt: String? {
        let ui = shown?.screen.ui
        if case .detail? = ui { return shown.flatMap { name(of: $0.id) } }
        return ui?.searchPlaceholder
    }

    func backOrCloseScreen() -> Bool {
        guard let screen = shown?.screen, screen.usesNavigation else { return false }
        if !screen.pop() { paletteCoordinator.hidePalette() }
        return true
    }

    // MARK: - Host calls

    func paste(_ text: String, into target: InjectionTarget) {
        Paster.pasteString(text, into: paletteCoordinator.dismissForPaste(to: target))
    }

    func filePasteTarget(for command: ExtensionCommandID, action: UUID) -> NSRunningApplication? {
        guard let shown, shown.id == command, shown.screen.ownsAction(action),
            let target = paletteCoordinator.targetApp, target != .current, target == FrontmostApp.current
        else { return nil }
        return target
    }

    /// Reading Tinycast's own window over Accessibility would wait on ourselves.
    var selectedText: AccessibilityText.Selection {
        guard let target = paletteCoordinator.targetApp, target != .current else { return .noFocusedElement }
        return AccessibilityText.read(in: target)
    }

    // MARK: - Input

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

    private func lookUp(
        _ id: ExtensionCommandID
    ) -> (bundle: ExtensionBundle, command: ExtensionManifest.Command)? {
        guard let bundle = bundles[id.extensionID],
            let command = bundle.manifest.commands.first(where: { $0.name == id.command })
        else { return nil }
        #if DEBUG
            if bundle.origin == .developer, !isDeveloperModeOn { return nil }
        #endif
        return (bundle, command)
    }
}

private extension AppEntry {
    /// A live subtitle temporarily takes the place of the manifest subtitle.
    @MainActor init(
        _ bundle: ExtensionBundle, command: ExtensionManifest.Command, record: ExtensionRecord,
        subtitle: String?
    ) {
        self.init(
            id: ExtensionCommandID(extensionID: bundle.id, command: command.name).entryID,
            name: command.title, url: bundle.url, bundleID: nil, kind: .extensionCommand,
            subtitle: subtitle ?? command.subtitle ?? bundle.manifest.name,
            keywords: (command.keywords ?? []) + [bundle.manifest.name],
            iconOverride: .tile(bundle.icon(for: command, record: record)))
    }
}
