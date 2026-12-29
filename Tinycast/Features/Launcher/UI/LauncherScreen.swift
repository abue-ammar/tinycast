import CalculatorEngine
import FileIndexing
import SwiftUI

/// The root search: favorites, meetings, suggestions, then one section per kind, led by any card.
struct LauncherScreen: PaletteScreen {
    let appIndex: AppIndex
    let favorites: FavoritesStore
    let visibility: VisibilityStore
    let core: AppCore
    let vm: PaletteState
    /// Sampled by `openActions`, so Restart and Quit can't move while the menu is up.
    let running: Bool
    let openActions: () -> Void
    let openArgumentOptions: (String) -> Void
    /// Called when an action reorders the list, so the highlight scrolls back into view.
    let scrollToFollow: () -> Void

    private let results: [AppEntry]
    private let leadCard: LauncherList.LeadCard?
    private let meetingID: String?
    /// Only the empty query pins favorites — a category shows its sections without one of its own.
    private let pinsFavorites: Bool
    private let pinnedFavorites: [FavoritesStore.Item]
    /// How many follow the favorites as Meetings; zero unless the field is empty.
    private let meetingCount: Int
    /// How many follow the meetings as Suggestions; zero unless the field is empty.
    private let suggestionCount: Int
    private let matchCount: Int
    private let files: [FileSearchResult]
    /// The `Use "…" with` section, below every result; empty unless something is typed.
    private let fallbacks: [(fallback: Fallback, entry: AppEntry)]
    /// Resolved in `init`: the palette indexes this several times per event, so it can't recompute.
    let rows: [Row]
    let widgetSlots: [WidgetLayout.Slot]
    var hasWidgets: Bool { !widgetSlots.isEmpty }
    private var cardIndex: Int { hasWidgets ? 1 : 0 }
    var widgetNavigation: WidgetNavigation {
        WidgetNavigation(slots: widgetSlots, meetingID: meetingID, isPoppedToRoot: vm.isPoppedToRoot)
    }
    private let entryStart: Int
    var landingSelection: Int { WidgetNavigation.landing(hasWidgets: hasWidgets, count: rows.count) }

    var selectedWidget: LauncherWidget? {
        core.paletteCoordinator.presentation.selectedWidget(vm.selectedWidget, in: widgetSlots)
    }

    func move(_ delta: Int, axis: PaletteAxis, from selection: Int) -> Int? {
        guard axis == .horizontal, selection == 0, let selectedWidget else { return nil }
        vm.selectedWidget = core.widgets.layout.adjacent(to: selectedWidget, by: delta)
        return 0
    }

    init(
        appIndex: AppIndex, favorites: FavoritesStore, visibility: VisibilityStore,
        currencyRates: CurrencyRateStore, core: AppCore, vm: PaletteState, running: Bool,
        meeting: MeetingEvent?, now: Date,
        openActions: @escaping () -> Void, openArgumentOptions: @escaping (String) -> Void,
        scrollToFollow: @escaping () -> Void
    ) {
        self.appIndex = appIndex
        self.favorites = favorites
        self.visibility = visibility
        self.core = core
        self.vm = vm
        self.running = running
        self.openActions = openActions
        self.openArgumentOptions = openArgumentOptions
        self.scrollToFollow = scrollToFollow

        // Listed even when hidden from search: the shortcut that opened it must still be answered.
        let pinned = vm.argumentEntryID.flatMap { id -> AppEntry? in
            if id.hasPrefix(ExtensionCommandID.entryIDPrefix) {
                return core.extensionCoordinator.entries.first { $0.id == id }
            }
            return core.customCommands.command(entryID: id).map(AppEntry.init)
        }.flatMap { $0.name == vm.query ? $0 : nil }
        let ordered =
            pinned.map { AppIndex.Results(entries: [$0], matchCount: 1) }
            ?? appIndex.orderedResults(
                query: vm.query, visibility: visibility, favorites: favorites, hotKeys: core.hotKeys)
        var results = ordered.entries
        var matchCount = ordered.matchCount
        // A typed web address leads: nothing the index holds answers it better.
        if pinned == nil, let browser = CommandCatalog.openInBrowser(for: vm.query),
            visibility.isVisible(browser)
        {
            results.insert(browser, at: 0)
            matchCount += 1
        }
        // No card over a pinned row: its fields hang off the selection, which must start on it.
        let calc =
            pinned == nil
            ? CalcMemo.evaluate(vm.query, rates: currencyRates.rates, format: core.calcNumberFormat) : nil
        let color = calc == nil && pinned == nil ? ColorValue.parse(vm.query) : nil
        let files = pinned == nil ? core.fileSearchCoordinator.launcherFiles(for: vm.query) : []
        let fallbacks = core.fallbackCoordinator.entries(for: vm.query)
        let pinsFavorites = vm.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let pinnedFavorites = favorites.orderedItems(
            entries: Array(results.prefix(ordered.favoriteCount)),
            files: pinsFavorites ? core.fileSearchCoordinator.favoriteFiles : [])
        results.removeFirst(ordered.favoriteCount)
        let meeting = pinsFavorites ? meeting : nil
        meetingID = meeting?.id
        self.results = results
        self.files = files
        self.fallbacks = fallbacks
        self.pinsFavorites = pinsFavorites
        self.pinnedFavorites = pinnedFavorites
        self.meetingCount = pinsFavorites ? ordered.meetingCount : 0
        self.suggestionCount = pinsFavorites ? ordered.suggestionCount : 0
        self.matchCount = matchCount
        widgetSlots = vm.query.isEmpty ? core.widgets.layout.visible : []
        if let calc {
            leadCard = .calc(calc)
        } else if let color {
            leadCard = .color(color)
        } else {
            leadCard = meeting.map { .meeting($0, now: now) }
        }
        (rows, entryStart) = Self.makeRows(
            hasWidgets: !widgetSlots.isEmpty, card: leadCard, favorites: pinnedFavorites,
            results: results, files: files, fallbacks: fallbacks)
    }

    static func makeRows(
        hasWidgets: Bool, card: LauncherList.LeadCard?, favorites: [FavoritesStore.Item],
        results: [AppEntry], files: [FileSearchResult], fallbacks: [(fallback: Fallback, entry: AppEntry)]
    ) -> (rows: [Row], entryStart: Int) {
        var rows: [Row] = []
        if hasWidgets { rows.append(.widgets) }
        switch card {
        case .calc(let result): rows.append(.calc(result))
        case .color(let color): rows.append(.color(color))
        case .meeting(let meeting, _): rows.append(.meeting(meeting))
        case nil: break
        }
        let entryStart = rows.count
        rows.append(contentsOf: favorites.lazy.map(Row.init))
        rows.append(contentsOf: results.lazy.map(Row.entry))
        rows.append(contentsOf: files.lazy.map(Row.file))
        rows.append(contentsOf: fallbacks.lazy.map { .fallback($0.fallback, $0.entry) })
        return (rows, entryStart)
    }

    /// The card is a row like any other, so the flat selection indexes `rows` with no offset.
    enum Row: Equatable, Identifiable {
        case widgets
        case calc(CalcResult)
        case meeting(MeetingEvent)
        case color(ColorValue)
        case entry(AppEntry)
        /// Prefixed, because an application's entry id is the same bundle path a file hit carries.
        case file(FileSearchResult)
        /// Prefixed, because the same command can also be a ranked hit above its own fallback row.
        case fallback(Fallback, AppEntry)

        init(_ favorite: FavoritesStore.Item) {
            switch favorite {
            case .entry(let entry): self = .entry(entry)
            case .file(let file): self = .file(file)
            }
        }

        var favoriteKey: String? {
            switch self {
            case .entry(let entry):
                CommandCatalog.isQueryDriven(entry) ? nil : entry.preferenceKey
            case .file(let file): file.favoriteKey
            default: nil
            }
        }

        var id: String {
            switch self {
            case .widgets: return "launcher-widgets"
            case .calc: return "calc-card"
            case .meeting: return "meeting-card"
            case .color: return "color-card"
            case .entry(let app): return app.id
            case .file(let result): return "file-" + result.id
            case .fallback(let fallback, _): return "fallback-" + fallback.id
            }
        }
    }

    var primaryActionTitle: String {
        switch row(at: vm.clampedSelection(rowCount: rows.count)) {
        case .widgets: return selectedWidget.map(core.widgets.primaryTitle) ?? CommandID.manageWidgets.name
        case .calc: return String(localized: "Copy Answer")
        case .color: return String(localized: "Copy Color")
        case .meeting(let meeting):
            return meeting.link == nil
                ? String(localized: "Open in Calendar") : String(localized: "Join Meeting")
        case .entry(let app): return app.kind.descriptor.openVerb.resolved()
        case .file(let result):
            return result.isDirectory ? String(localized: "Open Folder") : String(localized: "Open File")
        case .fallback(let fallback, _): return fallback.openVerb
        case nil: return String(localized: "Open Application")
        }
    }

    private func row(at selection: Int) -> Row? {
        rows.indices.contains(selection) ? rows[selection] : nil
    }

    /// What the controls are is the owning feature's business; this only forwards.
    func headerAccessory(
        at selection: Int, focus: FocusState<String?>.Binding
    )
        -> PaletteHeaderAccessory?
    {
        guard let entry = entry(at: selection) else { return nil }
        // A quicklink asks for its values in root search too, so the fallback never leaves it.
        if entry.kind == .quicklink {
            return QuicklinkArgumentsAccessory.make(
                quicklink: quicklink(for: entry), vm: vm,
                metrics: core.settings.interfaceSize.metrics, focus: focus,
                placement: .afterQuery, onOpenOptions: openArgumentOptions,
                onSubmit: { activate(at: selection) })
        }
        if entry.kind == .extensionCommand, let id = ExtensionCommandID(entryID: entry.id),
            let command = core.extensionCoordinator.command(for: id)
        {
            return ExtensionArgumentsAccessory.make(
                command: command, entryID: entry.id, vm: vm,
                metrics: core.settings.interfaceSize.metrics, focus: focus,
                onOpenOptions: openArgumentOptions,
                onSubmit: { activate(at: selection) })
        }
        guard entry.kind == .customCommand else { return nil }
        return CustomCommandArgumentsAccessory.make(
            command: core.customCommands.command(entryID: entry.id), vm: vm,
            metrics: core.settings.interfaceSize.metrics, focus: focus,
            onSubmit: { activate(at: selection) })
    }

    private func quicklink(for entry: AppEntry) -> Quicklink? {
        Quicklink.id(fromEntryID: entry.id).flatMap(core.quicklinks.quicklink)
    }

    private func entry(at selection: Int) -> AppEntry? {
        guard case .entry(let app) = row(at: selection) else { return nil }
        return app
    }

    private func file(at selection: Int) -> FileSearchResult? {
        guard case .file(let result) = row(at: selection) else { return nil }
        return result
    }

    private func isCardSelected(_ selection: Int) -> Bool {
        switch row(at: selection) {
        case .calc, .meeting, .color: return true
        case .widgets, .entry, .file, .fallback, nil: return false
        }
    }

    func hasPrimaryAction(at selection: Int) -> Bool {
        if case .widgets = row(at: selection), let selectedWidget {
            return selectedWidget.hasPrimaryAction(player: core.widgets.player)
        }
        return hasActions(at: selection)
    }

    func hasActions(at selection: Int) -> Bool {
        guard case .calc(let result) = row(at: selection) else { return true }
        return result.isActionable
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        switch row(at: selection) {
        case .widgets: return selectedWidget.map(core.widgets.actions)
        case .calc(let result):
            return result.isActionable ? CalcActionsMenu.content(result: result, core: core) : nil
        case .color(let color):
            return ColorActionsMenu.content(color: color, core: core)
        case .meeting(let meeting):
            return MeetingActionsMenu.content(meeting: meeting, core: core)
        case .entry(let app):
            return AppActionsMenu.content(
                app: app, searchQuery: vm.query, core: core, running: running,
                favorites: favoriteActions(for: .entry(app), at: selection),
                onResetRanking: {
                    core.launcherCoordinator.resetRanking(for: app)
                    // Reset can move the item; keep the highlight on the item whose action ran.
                    if let index = rows.firstIndex(of: .entry(app)) { vm.selection = index }
                },
                onHideFromSearch: { _ = hideFromSearch(at: selection) })
        case .file(let result):
            return FileSearchActionsMenu.content(
                result: result, core: core, target: vm.pasteTarget,
                favorites: favoriteActions(for: .file(result), at: selection))
        case .fallback(let fallback, let app):
            return FallbackActionsMenu.content(
                fallback: fallback, entry: app, query: vm.query, core: core)
        case nil:
            return nil
        }
    }

    func activate(at selection: Int) {
        switch row(at: selection) {
        case .widgets:
            if let selectedWidget { core.widgets.activate(selectedWidget) }
        // Error cards no-op — copyCalculatorResult only acts on value payloads.
        case .calc(let result): core.calculatorCoordinator.copyCalculatorResult(result)
        case .color(let color):
            core.clipboardCoordinator.copyColor(color, as: ColorFormat.primary(for: color))
        case .meeting(let meeting): core.calendarCoordinator.activateMeeting(id: meeting.id)
        case .entry(let app):
            core.launcherCoordinator.launch(
                app, searchQuery: vm.query, arguments: core.launcherCoordinator.argumentValues(for: app))
        case .file(let result): core.fileSearchCoordinator.open(result)
        case .fallback(let fallback, _):
            core.fallbackCoordinator.run(fallback, query: vm.query)
        case nil: break
        }
    }

    /// The card's meeting or a meeting row's; both answer the meeting menu's chords.
    private func meeting(at selection: Int) -> MeetingEvent? {
        switch row(at: selection) {
        case .meeting(let meeting): return meeting
        case .entry(let app) where app.kind == .meeting:
            return core.calendarCoordinator.meeting(entryID: app.id)
        default: return nil
        }
    }

    /// ⌘↵ — a meeting copies its link, an answer becomes the query, an entry on disk is revealed.
    func secondary(at selection: Int) -> Bool {
        if let meeting = meeting(at: selection) {
            return MeetingActionsMenu.secondary(meeting: meeting, core: core)
        }
        if case .calc(let result) = row(at: selection) {
            return core.calculatorCoordinator.putAnswerInSearchBar(result)
        }
        if let file = file(at: selection) {
            core.fileSearchCoordinator.showInFinder(file)
            return true
        }
        guard let app = entry(at: selection), app.canRevealInFinder else { return false }
        core.launcherCoordinator.showInFinder(app)
        return true
    }

    private func runningApplication(at selection: Int) -> AppEntry? {
        guard let app = entry(at: selection), app.kind == .application,
            core.runningApps.isRunning(app)
        else { return nil }
        return app
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        if case .favoriteSlot(let index) = shortcut { return launchFavorite(at: index) }
        if case .widgets = row(at: selection) {
            return shortcut == .delete || shortcut == .deleteAll || shortcut == .commandDelete
        }
        if shortcut == .toggleFavorite { return toggleFavorite(at: selection) }
        if let file = file(at: selection),
            FileSearchActionsMenu.perform(shortcut, result: file, core: core)
        {
            return true
        }
        switch shortcut {
        case .hideFromSearch: return hideFromSearch(at: selection)
        case .quit, .forceQuit: return quit(at: selection, force: shortcut == .forceQuit)
        case .restart: return restart(at: selection)
        case .edit: return editItem(at: selection)
        case .copyPath: return copyQuicklink(at: selection)
        case .copyFile: return copyDeepLink(at: selection)
        case .copyCalculation: return copyCalculation(at: selection)
        case .openInApp, .showDetails:
            guard let meeting = meeting(at: selection) else { return false }
            return MeetingActionsMenu.perform(shortcut, meeting: meeting, core: core)
        default: return false
        }
    }

    private func copyQuicklink(at selection: Int) -> Bool {
        guard let app = entry(at: selection), app.kind == .quicklink,
            let quicklink = quicklink(for: app)
        else { return false }
        core.quicklinkCoordinator.copyQuicklink(id: quicklink.id)
        return true
    }

    private func copyDeepLink(at selection: Int) -> Bool {
        guard let app = entry(at: selection),
            let deepLink = core.launcherCoordinator.deepLink(for: app)
        else { return false }
        core.launcherCoordinator.copyDeepLink(deepLink)
        return true
    }

    private func copyCalculation(at selection: Int) -> Bool {
        guard case .calc(let result) = row(at: selection), result.isActionable else { return false }
        core.calculatorCoordinator.copyCalculationWithExpression(result)
        return true
    }

    /// ⌃⇧Q or ⌃⌥⇧Q — the screen owns the chord, but only a running app has anything to quit.
    private func quit(at selection: Int, force: Bool) -> Bool {
        guard let app = runningApplication(at: selection) else { return false }
        core.launcherCoordinator.quit(app, force: force)
        return true
    }

    /// ⌘R — mirrors the Restart Application row.
    private func restart(at selection: Int) -> Bool {
        guard let app = runningApplication(at: selection) else { return false }
        core.launcherCoordinator.restart(app)
        return true
    }

    private func editItem(at selection: Int) -> Bool {
        guard let entry = entry(at: selection) else { return false }
        switch entry.kind {
        case .extensionCommand:
            guard let id = ExtensionCommandID(entryID: entry.id) else { return false }
            core.openExtensionSettings(ExtensionPage(id: id.extensionID, command: id.command))
        case .quicklink:
            guard let quicklink = quicklink(for: entry) else { return false }
            core.quicklinkCoordinator.editQuicklink(quicklink)
        case .snippet:
            guard let id = StoredSnippet.id(fromEntryID: entry.id),
                let record = core.snippetsStore.record(id: id)
            else { return false }
            core.snippetCoordinator.editSnippet(record)
        case .customCommand:
            guard let command = core.customCommands.command(entryID: entry.id) else { return false }
            core.customCommandCoordinator.editCustomCommand(command)
        default: return false
        }
        return true
    }

    /// The highlight stays in Favorites: the top on add, the neighbour above on remove.
    private func toggleFavorite(at selection: Int) -> Bool {
        guard let row = row(at: selection), row.favoriteKey != nil else { return false }
        let removed = favoriteIndex(of: row)
        switch row {
        case .entry(let entry): favorites.toggle(entry)
        case .file(let file): favorites.toggle(file)
        default: return false
        }
        // A typed query pins no favorites, so nothing moved and the highlight stays.
        guard pinsFavorites else { return true }
        selectFavorite(at: removed.map { $0 - 1 } ?? 0)
        return true
    }

    /// ⌘1–⌘9/⌘0 — launch a favorite by position, in either palette size.
    private func launchFavorite(at index: Int) -> Bool {
        guard pinnedFavorites.indices.contains(index) else { return false }
        activate(at: index + entryStart)
        return true
    }

    /// ⌥⌘↑/↓ — swap with the neighbouring favorite; the ends of the section have nowhere to go.
    func moveFavorite(_ delta: Int, at selection: Int) -> Bool {
        guard let row = row(at: selection), let index = favoriteIndex(of: row) else { return false }
        let target = index + delta
        guard pinnedFavorites.indices.contains(target) else { return false }
        favorites.exchange(pinnedFavorites[index].key, with: pinnedFavorites[target].key)
        follow(row)
        return true
    }

    /// The ends drop the move they can't run; both rows call back here, never drifting.
    private func favoriteActions(
        for row: Row, at selection: Int
    )
        -> FavoriteActions
    {
        let index = favoriteIndex(of: row)
        return FavoriteActions(
            isFavorite: row.favoriteKey.map(favorites.keys.contains) ?? false,
            canMoveUp: index.map { $0 > 0 } ?? false,
            canMoveDown: index.map { $0 < pinnedFavorites.count - 1 } ?? false,
            toggle: { _ = toggleFavorite(at: selection) },
            move: { _ = moveFavorite($0, at: selection) })
    }

    private func favoriteIndex(of row: Row) -> Int? {
        pinnedFavorites.firstIndex { $0.id == row.id }
    }

    /// ⇧⌘H — the row leaves the list for good, so the highlight takes the place it vacated.
    private func hideFromSearch(at selection: Int) -> Bool {
        guard let app = entry(at: selection), !CommandCatalog.isQueryDriven(app),
            let index = rows.firstIndex(of: .entry(app))
        else { return false }
        // Each editor's Show in root search toggle is the undo, so neither hide is one-way.
        if let id = Quicklink.id(fromEntryID: app.id) {
            core.quicklinkCoordinator.setQuicklinkShowsInRootSearch(false, id: id)
        } else if let id = CustomCommand.id(fromEntryID: app.id) {
            core.customCommandCoordinator.setCustomCommandShowsInRootSearch(false, id: id)
        } else if app.canHideFromSearch {
            visibility.setItemVisible(false, for: app)
        } else {
            return false
        }
        select(row: min(index - entryStart, max(reorderedEntryRows().count - 1, 0)))
        return true
    }

    /// The list reorders under an action; keep the highlight and the scroll on the row that moved.
    private func follow(_ row: Row) {
        guard let index = reorderedEntryRows().firstIndex(of: row) else { return }
        select(row: index)
    }

    private func selectFavorite(at index: Int) {
        let count = reorderedFavorites(in: reorderedResults()).count
        select(row: min(max(index, 0), max(count - 1, 0)))
    }

    /// Re-read the order the change just invalidated; this warms the key the next render reads.
    private func reorderedResults() -> AppIndex.Results {
        appIndex.orderedResults(
            query: vm.query, visibility: visibility, favorites: favorites, hotKeys: core.hotKeys)
    }

    private func reorderedEntryRows() -> [Row] {
        let ordered = reorderedResults()
        let pinned = reorderedFavorites(in: ordered)
        return pinned.map(Row.init) + ordered.entries.dropFirst(ordered.favoriteCount).map(Row.entry)
    }

    private func reorderedFavorites(in ordered: AppIndex.Results) -> [FavoritesStore.Item] {
        favorites.orderedItems(
            entries: Array(ordered.entries.prefix(ordered.favoriteCount)),
            files: pinsFavorites ? core.fileSearchCoordinator.favoriteFiles : [])
    }

    private func select(row index: Int) {
        vm.selection = index + entryStart
        scrollToFollow()
    }

    /// The sample `openActions` takes; only an app row can ever carry the running-only actions.
    func isRunning(at selection: Int) -> Bool {
        guard let app = entry(at: selection) else { return false }
        return core.runningApps.isRunning(app)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(content(selection: selection, scroll: scroll))
    }

    @ViewBuilder
    private func content(selection: Int, scroll: ScrollIntent) -> some View {
        LauncherList(
            results: results,
            selectedRowID: row(at: selection)?.id,
            favorites: pinnedFavorites,
            meetingCount: meetingCount,
            suggestionCount: suggestionCount,
            matchCount: matchCount,
            scroll: scroll,
            widgetsOnly: core.paletteCoordinator.presentation == .compactWidgets,
            widgetSlots: widgetSlots,
            selectedWidget: selection == 0 ? selectedWidget : nil,
            onWidgetActions: { kind in
                vm.selectedWidget = kind
                vm.selection = 0
                openActions()
            },
            card: leadCard,
            cardSelected: isCardSelected(selection),
            onActivateCard: {
                vm.selection = cardIndex
                activate(at: cardIndex)
            },
            onCardActions: {
                guard hasPrimaryAction(at: cardIndex) else { return }
                vm.selection = cardIndex
                openActions()
            },
            onActivate: {
                core.launcherCoordinator.launch(
                    $0, searchQuery: vm.query, arguments: core.launcherCoordinator.argumentValues(for: $0))
            },
            onActions: { app in
                if let index = rows.firstIndex(of: .entry(app)) { vm.selection = index }
                openActions()
            },
            onActivateFavorite: { _ = launchFavorite(at: $0) },
            onFavoriteActions: {
                vm.selection = $0 + entryStart
                openActions()
            },
            onDropped: { core.paletteCoordinator.dragLanded() },
            files: fileSection,
            fallbacks: fallbackSection
        )
    }

    private var fileSection: LauncherList.FileSection? {
        guard !files.isEmpty else { return nil }
        return LauncherList.FileSection(
            results: files,
            onActivate: { activate(at: fileRow(at: $0)) },
            onActions: {
                vm.selection = fileRow(at: $0)
                openActions()
            })
    }

    private func fileRow(at index: Int) -> Int { rows.count - fallbacks.count - files.count + index }

    /// Nil when nothing is typed, which is the one state the section has no input for.
    private var fallbackSection: LauncherList.FallbackSection? {
        guard !fallbacks.isEmpty else { return nil }
        return LauncherList.FallbackSection(
            title: Fallback.sectionTitle(query: vm.query),
            entries: fallbacks.map(\.entry),
            onActivate: { activate(at: fallbackRow(at: $0)) },
            onActions: {
                vm.selection = fallbackRow(at: $0)
                openActions()
            },
            onConfigure: core.fallbackCoordinator.showSettings)
    }

    /// Fallbacks are the tail of `rows`, so a click maps to its flat index without a search.
    private func fallbackRow(at index: Int) -> Int { rows.count - fallbacks.count + index }
}
