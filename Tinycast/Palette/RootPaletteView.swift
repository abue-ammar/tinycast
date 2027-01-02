import FileIndexing
import SwiftUI

struct RootPaletteView: View {
    @Environment(AppCore.self) private var core
    @Environment(PaletteState.self) private var vm
    @Environment(AppIndex.self) private var appIndex
    @Environment(ClipboardStore.self) private var store
    @Environment(FavoritesStore.self) private var favorites
    @Environment(VisibilityStore.self) private var visibility
    @Environment(CalculatorHistoryStore.self) private var calcHistory
    /// Observed so the card re-evaluates when a snapshot lands or consent changes.
    @Environment(CurrencyRateStore.self) private var currencyRates
    @Environment(EmojiIndex.self) private var emojiIndex
    @Environment(FrequentEmojiStore.self) private var frequentEmoji
    @Environment(FileSearchSession.self) private var fileSearch
    @Environment(DictionarySession.self) private var dictionary
    @Environment(MenuSearchSession.self) private var menuSearch
    @Environment(WindowSwitchSession.self) private var windowSwitch
    @Environment(CalendarStore.self) private var calendarStore
    /// Observed so the join card's countdown redraws on the minute boundary.
    @Environment(MeetingClock.self) private var meetingClock
    @Environment(UninstallSession.self) private var uninstall
    @Environment(QuicklinkStore.self) private var quicklinks
    @Environment(SnippetsStore.self) private var snippets
    @Environment(AppSettings.self) private var settings
    @Environment(\.metrics) private var metrics
    @Environment(\.openURL) private var openURL
    @FocusState private var searchFocused: Bool
    /// Kept apart from the search field's own focus. See docs/features/palette.md.
    @FocusState private var argumentFocused: String?
    /// Which in-window menu is open; at most one, so the state cannot disagree with itself.
    @State private var openMenu: OpenMenu?
    @State private var actionSubmenus: [String] = []
    /// Sampled once by `openActions`, so the running-only rows can't appear while the menu is up.
    @State private var selectionIsRunning = false
    @State private var widgetActions: PopoverMenuContent?
    @State private var menuSelection = 0
    /// The argument field whose choices are up, so `menuContent` can rebuild the same menu.
    @State private var argumentOptionsField: String?
    @State private var inputOptions: PopoverMenuContent?
    @State private var menuPanel = MenuPanelController()
    /// The palette's own window, reported by `WindowReader`; the menu hangs off its frame.
    @State private var hostWindow: NSWindow?
    /// The pending scroll request; modes are exclusive, so one piece of state serves all.
    @State private var scroll = ScrollIntent(kind: .top)
    @State private var compactSelection = CompactBarSelection()

    private var presentation: PalettePresentation { core.paletteCoordinator.presentation }
    private var isCollapsed: Bool { presentation != .expanded }

    private var canActOnSelection: Bool {
        switch presentation {
        case .expanded: true
        case .compactBar: false
        case .compactWidgets: vm.selection == 0 && vm.selectedWidget != nil
        }
    }

    private var screen: any PaletteScreen {
        switch vm.mode {
        case .launcher:
            return LauncherScreen(
                appIndex: appIndex, favorites: favorites, visibility: visibility,
                currencyRates: currencyRates, core: core, vm: vm, running: selectionIsRunning,
                meeting: core.calendarCoordinator.cardedMeeting, now: meetingClock.now,
                openActions: openActions, openArgumentOptions: openArgumentOptions,
                scrollToFollow: { scroll = ScrollIntent(kind: .follow) })
        case .uninstall:
            return UninstallScreen(
                session: uninstall, core: core, vm: vm, openActions: openActions)
        case .quicklinks:
            return QuicklinkListScreen(
                store: quicklinks, core: core, vm: vm, openActions: openActions,
                openArgumentOptions: openArgumentOptions)
        case .quicklinkEditor:
            return QuicklinkEditorScreen(
                coordinator: core.quicklinkCoordinator, openMenuCorner: menuCorner,
                openInputMenu: openInputOptions)
        case .snippets:
            return SnippetsScreen(
                store: snippets, core: core, vm: vm, openActions: openActions)
        case .snippetEditor:
            return SnippetEditorScreen(
                coordinator: core.snippetCoordinator, openMenuCorner: menuCorner,
                openInputMenu: openInputOptions)
        case .emoji:
            return EmojiScreen(
                index: emojiIndex, frequent: frequentEmoji, pinned: core.pinnedEmoji, core: core, vm: vm,
                tone: settings.emojiSkinTone, defaultColumns: settings.emojiGridColumns,
                openActions: openActions)
        case .fileSearch:
            return FileSearchScreen(
                session: fileSearch, core: core, vm: vm, openActions: openActions)
        case .menuSearch:
            return MenuSearchScreen(session: menuSearch, core: core)
        case .switchWindows:
            return WindowSwitchScreen(session: windowSwitch, core: core)
        case .rooms:
            return RoomsScreen(coordinator: core.roomCoordinator, session: core.roomSession, vm: vm)
        case .roomWindows:
            return RoomPickerScreen(
                coordinator: core.roomCoordinator, session: core.roomSession, vm: vm)
        case .schedule:
            return ScheduleScreen(
                store: calendarStore, clock: meetingClock, core: core, vm: vm,
                openActions: openActions)
        case .eventEditor:
            return EventEditorScreen(
                coordinator: core.calendarCoordinator, openMenuCorner: menuCorner,
                openInputMenu: openInputOptions)
        case .customCommandEditor:
            return CustomCommandEditorScreen(
                coordinator: core.customCommandCoordinator, openMenuCorner: menuCorner,
                openInputMenu: openInputOptions)
        case .customCommands:
            return CustomCommandListScreen(
                store: core.customCommands, coordinator: core.customCommandCoordinator,
                vm: vm, metrics: metrics, openActions: openActions)
        case .meetingDetails:
            return MeetingDetailsScreen(store: calendarStore, core: core)
        case .flightDetails:
            return FlightDetailsScreen(widgets: core.widgets)
        case .clipboard:
            return ClipboardScreen(
                store: store, core: core, vm: vm, openActions: openActions,
                scrollToFollow: { scroll = ScrollIntent(kind: .follow) })
        case .ai:
            return AIScreen(
                vm: vm, metrics: metrics, chat: quickAI,
                coordinator: core.quickAICoordinator, chatCoordinator: core.aiChatCoordinator,
                openAttachments: toggleAIAttachments)
        case .aiHistory:
            return ChatHistoryScreen(
                history: core.chatHistory, chat: quickAI, coordinator: core.quickAICoordinator,
                vm: vm, openActions: openActions, metrics: metrics)
        case .dictionary:
            return DictionaryScreen(session: dictionary, core: core, vm: vm)
        case .extensionCommand:
            return extensionScreen
        case .extensionStore, .storeDetails, .storePreview:
            return StorePaletteScreen(core: core, openActions: openActions)
        case .calculatorHistory:
            return CalculatorHistoryScreen(
                history: calcHistory, currencyRates: currencyRates, core: core, vm: vm,
                openActions: openActions)
        }
    }

    /// Takes a resolved screen — reaching `rows` costs a list build, so callers resolve it once.
    private func selection(in screen: any PaletteScreen) -> Int {
        vm.clampedSelection(rowCount: screen.rows.count)
    }

    private var menuOpen: Bool { openMenu != nil }

    private var extensionScreen: ExtensionScreen {
        ExtensionScreen(
            coordinator: core.extensionCoordinator, vm: vm, openMenuCorner: menuCorner,
            openInputMenu: openInputOptions, openActions: openActions,
            refreshActions: { refreshMenu(.actions) },
            scrollToFollow: followExtensionSelection)
    }

    // MARK: - Popover menu content

    /// The clipboard type filter's rows; activating one is the only way the filter changes.
    private var clipboardFilterContent: PopoverMenuContent {
        PopoverMenuContent(
            items: ClipboardFilter.allCases.enumerated().map { index, filter in
                PopoverMenuItem(
                    title: filter.title, systemImage: filter.systemImage,
                    startsSection: index == 1
                ) {
                    vm.clipboardFilter = filter
                }
            })
    }

    private var fileSearchFilterContent: PopoverMenuContent {
        PopoverMenuContent(
            items: FileSearchFilter.allCases.map { filter in
                PopoverMenuItem(title: filter.title, systemImage: filter.systemImage) {
                    vm.fileSearchFilter = filter
                }
            })
    }

    /// All Categories stays above the divider; the remaining rows match their section order.
    private var emojiCategoryContent: PopoverMenuContent {
        PopoverMenuContent(
            items: EmojiCategoryFilter.allCases.enumerated().map { index, filter in
                PopoverMenuItem(
                    title: filter.title, systemImage: filter.systemImage,
                    startsSection: index == 1
                ) {
                    vm.emojiCategoryFilter = filter
                }
            })
    }

    private var dictionaryScopeContent: PopoverMenuContent {
        PopoverMenuContent(
            items: DictionaryScope.allCases.map { scope in
                PopoverMenuItem(title: scope.title, systemImage: scope.systemImage) {
                    dictionary.select(scope)
                }
            })
    }

    private var appMenuContent: PopoverMenuContent {
        let appName = Bundle.main.appDisplayName
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let title = version.map { "\(appName) v\($0)" } ?? appName
        return PopoverMenuContent(
            header: title,
            items: [
                PopoverMenuItem(
                    title: String(localized: "Check for Updates"), systemImage: "arrow.down.circle"
                ) {
                    core.updateCoordinator.checkForUpdates()
                },
                PopoverMenuItem(
                    title: String(localized: "Changelog"),
                    systemImage: "clock.arrow.trianglehead.2.counterclockwise.rotate.90"
                ) {
                    if let url = URL(string: "https://tinycast.dev/changelog/") {
                        openURL(url)
                    }
                },
                PopoverMenuItem(
                    title: String(localized: "About Tinycast"), systemImage: "info.circle",
                    startsSection: true
                ) {
                    core.settingsCoordinator.showAbout()
                },
                PopoverMenuItem(title: String(localized: "Support Tinycast"), systemImage: "heart") {
                    core.supportCoordinator.showSupport()
                },
                PopoverMenuItem(
                    title: String(localized: "Settings"), systemImage: "gearshape", shortcut: "⌘,"
                ) {
                    core.settingsCoordinator.showSettings()
                },
                PopoverMenuItem(
                    title: String(localized: "Quit \(appName)"),
                    systemImage: "rectangle.portrait.and.arrow.right",
                    startsSection: true, isDestructive: true
                ) {
                    NSApp.terminate(nil)
                }
            ])
    }

    /// The one source every menu path addresses rows through, so none can disagree.
    private var menuContent: PaletteMenuContent? {
        switch openMenu {
        case .actions:
            if let widgetActions {
                let filtered = widgetActions.matching(ActionMenuSearchQuery(vm.menuQuery))
                return PaletteMenuContent(
                    popover: filtered.content, selection: $menuSelection,
                    search: PopoverMenu.Search(
                        placeholder: String(localized: "Search for actions…"), placement: .bottom),
                    onActivate: activateMenuItem, preferredSelection: filtered.bestMatch)
            }
            let screen = screen
            guard let content = screen.actions(at: selection(in: screen))?.submenu(at: actionSubmenus) else {
                return nil
            }
            return actionsMenu(content)
        case .app:
            return actionsMenu(appMenuContent)
        case .clipboardFilter:
            return headerMenu(
                clipboardFilterContent, width: metrics.size.clipboardFilterMenuWidth)
        case .fileSearchFilter:
            return headerMenu(fileSearchFilterContent, width: metrics.size.fileSearchFilterMenuWidth)
        case .emojiCategory:
            return headerMenu(emojiCategoryContent, width: metrics.size.emojiCategoryMenuWidth)
        case .storeCategory:
            return headerMenu(storeFilter.menu, width: metrics.size.menuWidth)
        case .dictionaryScope:
            return headerMenu(dictionaryScopeContent, width: metrics.size.fileSearchFilterMenuWidth)
        case .extensionFilter:
            guard let content = extensionScreen.filterMenu(metrics: metrics) else { return nil }
            return headerMenu(content, width: metrics.size.menuWidth)
        case .aiModel:
            return headerMenu(
                AIModelMenu.models(coordinator: core.aiChatCoordinator, chat: quickAI),
                width: metrics.size.menuWidth)
        case .aiReasoning:
            return headerMenu(
                AIModelMenu.reasoning(
                    coordinator: core.aiChatCoordinator, chat: quickAI),
                width: metrics.size.menuWidth)
        case .aiAttachments:
            guard !quickAI.pendingAttachments.isEmpty else { return nil }
            return headerMenu(
                AIModelMenu.attachments(
                    coordinator: core.aiChatCoordinator, chat: quickAI),
                width: metrics.size.menuWidth)
        case .argumentOptions:
            guard let field = argumentOptionsField,
                let popover = headerAccessory?.optionsMenu(field)
            else { return nil }
            return headerMenu(popover, width: metrics.size.menuWidth)
        case .inputOptions(let corner):
            guard let inputOptions else { return nil }
            let width: CGFloat =
                switch corner {
                case .belowControl(let frame, _): max(metrics.size.formMenuMinimumWidth, frame.width)
                default: metrics.size.formMenuMinimumWidth
                }
            return headerMenu(
                inputOptions, width: width, extraRowsHeight: metrics.size.formMenuExtraRowsHeight)
        case nil: return nil
        }
    }

    private func actionsMenu(_ content: PopoverMenuContent) -> PaletteMenuContent {
        let filtered = content.matching(ActionMenuSearchQuery(vm.menuQuery))
        return PaletteMenuContent(
            popover: filtered.content, selection: $menuSelection,
            search: PopoverMenu.Search(
                placeholder: String(localized: "Search for actions…"), placement: .bottom),
            onActivate: activateMenuItem, preferredSelection: filtered.bestMatch,
            onBack: actionSubmenus.isEmpty ? nil : { _ = leaveSubmenu() })
    }

    var body: some View {
        // Resolve the screen once per render, so the flat index can't drift from the rows.
        let screen = screen
        let count = screen.rows.count
        let bareWindow = presentation == .compactBar
        let renderingOutset = presentation.renderingOutset
        let sel = vm.clampedSelection(rowCount: count)
        let canAct = count > 0 || screen.actsWithoutRows
        let pillLabel = canAct && screen.hasPrimaryAction(at: sel) ? screen.primaryActionTitle : nil

        // One header position, so focus survives the swap. See docs/features/palette.md.
        return keyHandlers(
            stateObservers(
                Group {
                    if bareWindow {
                        Color.clear
                    } else {
                        screen.body(selection: sel, scroll: scroll)
                    }
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    header
                        .opacity(vm.mode == .storePreview ? 0 : 1)
                        .allowsHitTesting(vm.mode != .storePreview)
                        .accessibilityHidden(vm.mode == .storePreview)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !isCollapsed {
                        bottomBar(
                            pillLabel: pillLabel,
                            formPrimaryShortcut: vm.showsForm,
                            primaryActionEnabled: screen.isPrimaryActionEnabled(at: sel),
                            destructivePrimary: screen.isPrimaryActionDestructive(at: sel),
                            showActions: canAct && screen.hasActions(at: sel)
                        )
                        .opacity(vm.mode == .storePreview ? 0 : 1)
                        .allowsHitTesting(vm.mode != .storePreview)
                        .accessibilityHidden(vm.mode == .storePreview)
                    }
                }
                // No title bar, so this thin top margin is the only place left to grab the panel.
                .overlay(alignment: .topLeading) { topDragStrip }
                // The menu lives in its own window; this only reports the one to hang it from.
                .background(
                    WindowReader {
                        hostWindow = $0
                        installHeaderArrowHandler(in: $0)
                    }
                )
                // The window's frame is the size source, so the glass and clip stay matched.
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(bareWindow ? .clear : Theme.Colors.panelScrim)
                // Square, as rounded glass feathers its edge; the clip alone cuts a crisp corner.
                .background {
                    Color.clear.glassEffect(bareWindow ? .identity : .regular, in: Rectangle())
                }
                .overlay {
                    Theme.Colors.dialogDimming
                        .opacity(core.isDimmingPaletteForDialog && !bareWindow ? 1 : 0)
                        .allowsHitTesting(false)
                }
                .animation(
                    .easeOut(
                        duration: core.isDimmingPaletteForDialog
                            ? Theme.Duration.dialogEnter : Theme.Duration.dialogExit),
                    value: core.isDimmingPaletteForDialog
                )
                // Also the window's shape: without it, macOS shadows the default window outline.
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: bareWindow ? 0 : metrics.radius.panel, style: .continuous
                    )
                    .inset(by: -renderingOutset)))
        )
        .padding(renderingOutset)
        .onChange(of: widgetMenuSource(for: screen)) { old, new in
            if old != nil, widgetActions != nil, new != old { closeMenus() }
        }
        .onChange(of: menuOpen ? (screen as? StorePaletteScreen)?.menuSource : nil) { old, new in
            if old != nil, new != nil { closeMenus() }
        }
        .onChange(of: widgetNavigation(for: screen)) { old, new in
            guard let old, let new, !new.isPoppedToRoot, !old.slots.isEmpty || !new.slots.isEmpty else {
                return
            }
            if menuOpen { closeMenus() }
            let previous = vm.selection
            vm.selection = new.selection(after: old, at: previous, count: count)
            guard !old.isPoppedToRoot else { return }
            if (previous == 0 && !isCollapsed) || vm.selectedWidget != nil {
                vm.selectedWidget = new.card(after: old, selected: vm.selectedWidget)
            }
            scroll = ScrollIntent(kind: .follow)
        }
    }

    private func widgetMenuSource(for screen: any PaletteScreen) -> WidgetCoordinator.MenuSource? {
        guard widgetActions != nil, let launcher = screen as? LauncherScreen,
            vm.selection == 0, let widget = launcher.selectedWidget
        else { return nil }
        return core.widgets.menuSource(widget)
    }

    private func widgetNavigation(for screen: any PaletteScreen) -> WidgetNavigation? {
        guard vm.query.isEmpty, let launcher = screen as? LauncherScreen else { return nil }
        return launcher.widgetNavigation
    }

    /// The emoji grid's observers, split out so `stateObservers` stays within type-checker reach.
    @ViewBuilder
    private func emojiObservers(_ content: some View) -> some View {
        content
            .onChange(of: vm.emojiCategoryFilter) { land() }
            .onChange(of: core.pinnedEmoji.revision) { emojiGridChanged() }
            .onChange(of: (screen as? EmojiScreen)?.frequentlyUsed) { old, new in
                guard let old, let new else { return }
                (screen as? EmojiScreen)?.frequentlyUsedChanged(from: old, to: new)
                emojiGridChanged()
            }
            .onChange(of: vm.emojiGridColumnsOverride) { emojiGridChanged() }
            .onChange(of: settings.emojiGridColumns) { emojiGridChanged() }
            .onChange(of: vm.emojiGridZoomToken) {
                guard let zoom = vm.emojiGridZoom else { return }
                (screen as? EmojiScreen)?.zoom(zoom)
            }
    }

    /// Pins and density move cells under the selection, and can change an open Actions menu's rows.
    private func emojiGridChanged() {
        guard vm.mode == .emoji else { return }
        scroll = ScrollIntent(kind: .follow)
        refreshMenu(.actions)
    }

    /// Split from `body` for the same reason `keyHandlers` is: one chain cannot carry them all.
    @ViewBuilder
    private func stateObservers(_ content: some View) -> some View {
        emojiObservers(content)
            // Every show bumps focusToken so the search field refocuses.
            .onChange(of: vm.focusToken) {
                resetCompactSelection()
                searchFocused = !screen.hidesSearchField
            }
            .onChange(of: vm.isVisible) { resetCompactSelection() }
            .onChange(of: vm.isComposing) {
                if vm.isComposing { resetCompactSelection() }
            }
            .onChange(of: compactCommands) {
                compactSelection.reconcile(commands: compactCommands)
            }
            // A preserved screen re-summons as it was left, so a menu must end with the palette.
            .modifier(PaletteHideObserver { if menuOpen { closeMenus() } })
            .onChange(of: vm.query) {
                resetCompactSelection()
                if vm.collapseQueryLineBreaks() { return }
                land(restoringSelection: true)
                if vm.mode == .fileSearch { fileSearch.search(vm.query, filter: vm.fileSearchFilter) }
                if vm.mode == .launcher { core.fileSearchCoordinator.searchFromLauncher(vm.query) }
                if vm.mode == .dictionary { dictionary.lookUp(vm.query) }
                if vm.mode == .menuSearch { menuSearch.filter(vm.query) }
                if vm.mode == .switchWindows { windowSwitch.filter(vm.query) }
            }
            // A narrower list means the old index points at a different row, or at none.
            .onChange(of: vm.clipboardFilter) { land(restoringSelection: true) }
            .onChange(of: extensionScreen.filter) { refreshMenu(.extensionFilter) }
            // The filter is part of the query, so narrowing re-runs it rather than thinning rows.
            .onChange(of: vm.fileSearchFilter) {
                land()
                fileSearch.search(vm.query, filter: vm.fileSearchFilter)
            }
            .onChange(of: vm.mode) {
                vm.clipboardFilter = .all
                vm.fileSearchFilter = .all
                vm.emojiCategoryFilter = .all
                vm.emojiGridColumnsOverride = nil
                if menuOpen { closeMenus() }
                land(restoringSelection: true)
                searchFocused = !screen.hidesSearchField
                if vm.mode != .uninstall { uninstall.cancel() }
                // Entering with no query is the blank screen's own request for recents.
                if vm.mode == .fileSearch {
                    fileSearch.search(vm.query, filter: vm.fileSearchFilter)
                } else if vm.mode == .launcher {
                    core.fileSearchCoordinator.searchFromLauncher(vm.query)
                } else {
                    fileSearch.cancel()
                }
                if vm.mode == .dictionary {
                    dictionary.refreshScopes()
                    dictionary.lookUp(vm.query)
                } else {
                    dictionary.reset()
                }
                if vm.mode != .menuSearch { menuSearch.reset() }
                if vm.mode != .switchWindows { windowSwitch.reset() }
                if vm.mode != .meetingDetails { calendarStore.clearDetails() }
                if vm.mode != .rooms, vm.mode != .roomWindows { core.roomCoordinator.screensDidClose() }
                if vm.mode != .extensionCommand { core.extensionCoordinator.closeScreen() }
            }
            // `prepare` may change nothing else, so this still lands the list as freshly opened.
            .onChange(of: vm.resetToken) {
                if menuOpen { closeMenus() }
                land(restoringSelection: vm.mode == .extensionCommand)
            }
            // ⌘. arrives as a token rather than a key press. See `PaletteState.pinChordToken`.
            .onChange(of: vm.pinChordToken) { performShortcut(.pin) }
            .onChange(of: vm.queryRewriteToken) {
                if menuOpen { closeMenus() }
                searchFocused = true
                // Next turn, past the refocus that selects all, so typing extends the answer.
                Task { @MainActor in (hostWindow as? PalettePanel)?.moveFieldEditorCaretToEnd() }
            }
            .onChange(of: vm.favoriteSlotToken) {
                if let index = vm.favoriteSlotIndex { performShortcut(.favoriteSlot(index)) }
            }
            // One optional makes "exactly one menu" structural; this only presents it.
            .onChange(of: openMenu) {
                guard menuOpen else { return }
                syncMenuPanel(presenting: true)
            }
            // The hosted tree is its own hierarchy, so the highlight has to be pushed into it.
            .onChange(of: menuSelection) { syncMenuPanel(presenting: false) }
            .onChange(of: vm.menuQuery) { menuQueryChanged() }
            .onDisappear {
                menuPanel.hide()
                (hostWindow as? PalettePanel)?.onHeaderFieldBoundaryArrow = nil
            }
            // The first show builds this view after `prepare`, so no handler saw that reset.
            .onAppear {
                searchFocused = !screen.hidesSearchField
                land()
                focusPendingArgument()
            }
            .modifier(SearchFieldHiding(hidden: hidesSearchField, apply: applySearchFieldHiding))
            .onChange(of: presentation) {
                if widgetActions != nil { closeMenus() }
                resetCompactSelection()
                core.paletteCoordinator.syncPaletteSize()
            }
    }

    /// Split from `body`: one chain of this length is past what the type-checker will infer.
    @ViewBuilder
    private func keyHandlers(_ content: some View) -> some View {
        content
            // Repeat included: holding the key keeps stepping, as the bare-key form does.
            .onKeyPress(keys: [.downArrow], phases: [.down, .repeat]) { press in
                if let reorder = movePinnedOrFavorite(1, modifiers: press.modifiers) { return reorder }
                if menuOpen {
                    moveMenu(1)
                    return .handled
                }
                // Marked text owns these keys: an IME drives its candidate window with them.
                if vm.isComposing { return .ignored }
                if pageWidget(1, modifiers: press.modifiers) { return .handled }
                if isCollapsed {
                    if presentation == .compactBar, compactSelection.command != nil {
                        activateCompactSelection()
                        return .handled
                    }
                    vm.selection = screen.landingSelection
                    scroll = ScrollIntent(kind: .top)
                    core.paletteCoordinator.expandFromCompact()
                    return .handled
                }
                return moveVertically(1)
            }
            .onKeyPress(keys: [.upArrow], phases: [.down, .repeat]) { press in
                if let reorder = movePinnedOrFavorite(-1, modifiers: press.modifiers) { return reorder }
                if menuOpen {
                    moveMenu(-1)
                    return .handled
                }
                if vm.isComposing { return .ignored }
                if pageWidget(-1, modifiers: press.modifiers) { return .handled }
                let bare = press.modifiers.isDisjoint(with: [.command, .control, .option, .shift])
                if isCollapsed {
                    let slots = core.widgets.layout.visible
                    guard
                        WidgetNavigation.canEnter(
                            query: vm.query,
                            hasWidgets: !slots.isEmpty, bare: bare,
                            repeated: press.phase == .repeat,
                            shortcutSelected: compactSelection.command != nil)
                    else { return .ignored }
                    if presentation == .compactWidgets {
                        vm.selectedWidget = vm.selectedWidget ?? slots.first?.kind
                    } else {
                        vm.selectedWidget = nil
                        core.paletteCoordinator.expandFromCompact()
                    }
                    vm.selection = 0
                    scroll = ScrollIntent(kind: .top)
                    return .handled
                }
                if vm.mode == .launcher, vm.query.isEmpty, !core.widgets.layout.visible.isEmpty,
                    vm.selection == 1, !bare || press.phase == .repeat
                {
                    return .handled
                }
                return moveVertically(-1)
            }
            .onKeyPress(keys: [.leftArrow], phases: [.down, .repeat]) { press in
                if menuOpen {
                    if press.phase == .down { _ = leaveSubmenu() }
                    return .handled
                }
                if vm.isComposing { return .ignored }
                if moveCompactSelection(-1, modifiers: press.modifiers) { return .handled }
                return moveHorizontally(-1, modifiers: press.modifiers) ? .handled : .ignored
            }
            .onKeyPress(keys: [.rightArrow], phases: [.down, .repeat]) { press in
                if menuOpen {
                    if press.phase == .down { _ = enterHighlightedSubmenu() }
                    return .handled
                }
                if vm.isComposing { return .ignored }
                if moveCompactSelection(1, modifiers: press.modifiers) { return .handled }
                return moveHorizontally(1, modifiers: press.modifiers) ? .handled : .ignored
            }
            // Plain ↵ runs an open menu's row or the selection.
            .onKeyPress(keys: [.return, KeyEquivalent("\u{3}")], phases: .down) { press in
                let command = press.modifiers.contains(.command)
                let option = press.modifiers.contains(.option)
                if menuOpen, !command, !option {
                    activateMenuItem(menuSelection)
                    return .handled
                }
                if presentation == .compactBar, !command, !option {
                    guard !vm.isComposing else { return .ignored }
                    activateCompactSelection()
                    return .handled
                }
                if presentation == .compactWidgets, !canActOnSelection {
                    return vm.isComposing ? .ignored : .handled
                }
                if vm.showsForm { return .ignored }
                let screen = screen
                guard command || option else {
                    guard !vm.isComposing else { return .ignored }
                    // The fallback for a hidden-field screen with no control focused to answer.
                    let answersWithoutFocus = screen.hidesSearchField && screen.rows.isEmpty
                    guard searchFocused || answersWithoutFocus else { return .ignored }
                    activateSelection()
                    return .handled
                }
                let selection = selection(in: screen)
                if command, press.modifiers.contains(.control), screen.tertiary(at: selection) {
                    return .handled
                }
                if command, press.modifiers.contains(.shift),
                    screen.perform(.copyCalculation, at: selection)
                {
                    return .handled
                }
                if command { return screen.secondary(at: selection) ? .handled : .ignored }
                return screen.pasteKeepingWindowOpen(at: selection) ? .handled : .ignored
            }
            .onKeyPress(.escape) {
                if vm.mode == .storePreview {
                    vm.showStorePreview(nil)
                    return .handled
                }
                if vm.isComposing, !menuOpen { return .ignored }
                switch PaletteEscapeAction.resolve(
                    menuOpen: menuOpen, menuQuery: vm.menuQuery,
                    argumentFocused: argumentFocused != nil, query: vm.query, canGoBack: vm.canGoBack,
                    behavior: settings.escapeKeyBehavior,
                    compactRootExpanded: settings.compactMode && vm.mode == .launcher && !isCollapsed)
                {
                case .clearMenuQuery, .closeMenu:
                    escapeMenu()
                case .leaveArgumentField:
                    returnFocusToSearchField()
                case .clearQuery:
                    vm.query = ""
                case .goBack:
                    goBack()
                case .collapsePalette:
                    vm.query = ""
                    vm.forceExpanded = false
                    resetCompactSelection()
                case .hidePalette:
                    core.paletteCoordinator.hidePalette()
                    if settings.escapeKeyBehavior == .closeAndPopToRoot {
                        core.paletteCoordinator.popToRootNow()
                    }
                }
                return .handled
            }
            .onKeyPress(keys: [.tab], phases: .down) { press in
                if menuOpen { return .handled }
                if vm.isComposing { return .ignored }
                advanceTabFocus(backwards: press.modifiers.contains(.shift))
                return .handled
            }
            .onKeyPress(phases: .down) { press in
                guard press.modifiers.contains(.command),
                    ASCIIKeyboardLayout.matches(press.key, character: "k")
                else { return .ignored }
                guard canActOnSelection else { return .handled }
                let screen = screen
                guard !screen.rows.isEmpty || screen.actsWithoutRows else { return .handled }
                // ⌘K opens exactly what the footer advertises, never a menu it doesn't offer.
                guard screen.hasActions(at: selection(in: screen)) else { return .handled }
                toggleActions()
                return .handled
            }
            // The screen answers row chords; a bare backspace is intercepted in `sendEvent`.
            .onKeyPress(phases: .down) { press in
                let isDeleteKey = press.key == .delete || press.key == .deleteForward
                if isDeleteKey, menuOpen { return .handled }
                guard
                    let shortcut = PaletteShortcut.resolve(
                        command: press.modifiers.contains(.command),
                        shift: press.modifiers.contains(.shift),
                        option: press.modifiers.contains(.option),
                        control: press.modifiers.contains(.control),
                        isDeleteKey: isDeleteKey,
                        matches: { ASCIIKeyboardLayout.matches(press.key, character: $0) })
                else { return .ignored }
                guard !shortcut.requiresExpanded || !isCollapsed else { return .ignored }
                let screen = screen
                guard screen.perform(shortcut, at: selection(in: screen)) else { return .ignored }
                if shortcut.closesMenu, menuOpen { closeMenus() }
                return .handled
            }
            // Never gated on the rows: an over-narrow filter empties them, and this is the way out.
            .onKeyPress(phases: .down) { press in
                guard press.modifiers.contains(.command),
                    ASCIIKeyboardLayout.matches(press.key, character: "p")
                else { return .ignored }
                return performFilterAction() ? .handled : .ignored
            }
    }

    private var topDragStrip: some View {
        Color.clear
            // Compact, it stops at the capsule, so a button keeps its whole press.
            .frame(width: compactCapsuleWidth, height: metrics.size.headerPadding)
            .windowDraggable(settings.paletteDraggable, onBegan: beginDrag, onEnded: endDrag)
    }

    /// A header sliver nothing occupies — safe to drag; the search field handles its own.
    private func headerGutter(width: CGFloat) -> some View {
        Color.clear
            .frame(width: width)
            .windowDraggable(settings.paletteDraggable, onBegan: beginDrag, onEnded: endDrag)
    }

    private func beginDrag() { core.paletteCoordinator.beginPaletteDrag() }
    private func endDrag() { core.paletteCoordinator.endPaletteDrag() }

    /// A command can push a Form over its own list, which takes the keyboard mid-session.
    private func applySearchFieldHiding(_ hidden: Bool) {
        searchFocused = !hidden
        if hidden { vm.query = "" }
    }

    private var header: some View {
        headerBar
            // The field stops where the capsule will, so it never runs under a button.
            .frame(width: compactCapsuleWidth)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Behind the row, which a glass container would otherwise paint over.
            .background(alignment: .topLeading) {
                if presentation == .compactBar {
                    CompactBar(
                        commands: compactCommands, selection: compactSelection.command,
                        onRun: runCompactCommand, onSettled: { hostWindow?.invalidateShadow() })
                }
            }
            // Next turn, once the show's `land()` and search refocus are done, so neither undoes it.
            .onChange(of: vm.pendingArgumentEntryID) {
                Task { @MainActor in focusPendingArgument() }
            }
            .onChange(of: argumentFocused) { _, field in vm.noteEditingField(field != nil) }
            .onChange(of: quickAI.pendingAttachments.map(\.id)) { refreshMenu(.aiAttachments) }
    }

    private var compactCommands: [CommandID] {
        settings.compactBarCommands.filter(appIndex.isCommandEnabled)
    }

    private func resetCompactSelection() {
        compactSelection.command = nil
        if isCollapsed { vm.selectedWidget = nil }
    }

    private func moveCompactSelection(_ step: Int, modifiers: EventModifiers = []) -> Bool {
        guard presentation == .compactBar, vm.query.isEmpty, !vm.isComposing, !menuOpen,
            modifiers.isDisjoint(with: [.command, .control, .option, .shift])
        else { return false }
        compactSelection.move(by: step, commands: compactCommands)
        return true
    }

    private func activateCompactSelection() {
        guard let command = compactSelection.command else { return }
        runCompactCommand(command)
    }

    private func runCompactCommand(_ command: CommandID) {
        guard presentation == .compactBar, vm.isVisible, compactCommands.contains(command) else { return }
        withTransaction(\.disablesAnimations, true) {
            core.launcherCoordinator.runCommand(command)
        }
    }

    /// Where the compact capsule ends beside its buttons.
    private var compactCapsuleWidth: CGFloat? {
        guard presentation == .compactBar else { return nil }
        return CompactBarGeometry(metrics: metrics, count: compactCommands.count)
            .capsuleWidth(revealed: true)
    }

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 0) {
            // Matches the list rows and section headers' own indent below.
            headerGutter(width: metrics.spacing.md * 2)
            // Every sub-screen leaves the same way, so the slot reads the same on all of them.
            if vm.mode != .launcher {
                HeaderBackButton(help: backHelp, action: goBack)
            } else {
                Image(systemName: vm.mode.systemImage)
                    .font(metrics.typography.headerIcon)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
                    .frame(width: metrics.size.headerIconSlot)
                    .windowDraggable(settings.paletteDraggable, onBegan: beginDrag, onEnded: endDrag)
            }
            // slot + xl equals a row's icon + lg, so the query starts where the row titles do.
            headerGutter(width: metrics.spacing.xl)
            // One structural position: a field inside a branch loses first responder when it flips.
            headerField
                .simultaneousGesture(TapGesture().onEnded { resetCompactSelection() })
            if let accessory = headerAccessory {
                accessory.view
                // Given room last: at the default priority it would split it with the field.
                Spacer(minLength: 0).layoutPriority(-1)
            }
            if tabOpensChat {
                headerGutter(width: metrics.spacing.md)
                quickAITabHint
            }
            if !isCollapsed, vm.mode == .clipboard {
                headerGutter(width: metrics.spacing.md)
                ClipboardFilterButton(
                    filter: vm.clipboardFilter, isOpen: openMenu == .clipboardFilter,
                    action: toggleClipboardFilter)
            }
            if !isCollapsed, vm.mode == .fileSearch {
                headerGutter(width: metrics.spacing.md)
                HeaderMenuButton(
                    title: vm.fileSearchFilter.title, systemImage: vm.fileSearchFilter.systemImage,
                    isOpen: openMenu == .fileSearchFilter,
                    help: String(localized: "Filter by type  ⌘P"),
                    action: toggleFileSearchFilter)
            }
            if !isCollapsed, vm.mode == .emoji {
                headerGutter(width: metrics.spacing.md)
                HeaderMenuButton(
                    title: vm.emojiCategoryFilter.title,
                    systemImage: vm.emojiCategoryFilter.systemImage,
                    isOpen: openMenu == .emojiCategory,
                    help: String(localized: "Filter by category  ⌘P"),
                    action: toggleEmojiCategory)
            }
            if !isCollapsed, vm.mode == .dictionary, dictionary.hasThesaurus {
                headerGutter(width: metrics.spacing.md)
                HeaderMenuButton(
                    title: dictionary.scope.title, systemImage: dictionary.scope.systemImage,
                    isOpen: openMenu == .dictionaryScope,
                    help: String(localized: "Dictionary or thesaurus  ⌘P"),
                    action: toggleDictionaryScope)
            }
            if !isCollapsed, vm.mode == .extensionCommand {
                extensionFilterButton
            }
            if !isCollapsed, vm.mode == .extensionStore, storeFilter.isVisible {
                headerGutter(width: metrics.spacing.md)
                HeaderMenuButton(
                    title: storeFilter.title, systemImage: "square.grid.2x2", badge: storeFilter.badge,
                    isOpen: openMenu == .storeCategory, help: String(localized: "Filter extensions  ⌘P"),
                    action: toggleStoreFilter)
            }
            if !isCollapsed, vm.mode == .ai {
                headerGutter(width: metrics.spacing.md)
                AIModelButton(
                    title: core.aiChatCoordinator.selectedModelTitle(for: quickAI),
                    icon: core.aiChatCoordinator.selectedModelIcon(for: quickAI),
                    isOpen: openMenu == .aiModel,
                    action: toggleAIModel)
                if !core.aiChatCoordinator.reasoningEfforts(for: quickAI).isEmpty {
                    headerGutter(width: metrics.spacing.md)
                    AIReasoningButton(
                        title: core.aiChatCoordinator.selectedReasoningTitle(for: quickAI),
                        isOpen: openMenu == .aiReasoning,
                        action: toggleAIReasoning)
                }
            }
            if isCollapsed { UpdatePill() }
            // The slack above and below, so the pill stays concentric with the capsule.
            headerGutter(
                width: presentation == .compactBar ? metrics.size.headerPadding : metrics.spacing.md * 2)
        }
        // Identical metrics in both states, so typing can't move the search bar.
        .frame(height: metrics.size.headerHeight)
        .padding(.top, metrics.size.headerPadding)
        .padding(.bottom, presentation == .compactBar ? metrics.size.headerPadding : 0)
        .frame(maxWidth: .infinity)
    }

    /// Whichever screen offers one; the compact bar has no room for it.
    private var headerAccessory: PaletteHeaderAccessory? {
        guard !isCollapsed else { return nil }
        let screen = screen
        return screen.headerAccessory(at: selection(in: screen), focus: $argumentFocused)
    }

    /// Nothing else advertises Tab, so the launcher says where it goes.
    private var quickAITabHint: some View {
        BarButton(chrome: .rounded, action: cycleMode) {
            HStack(spacing: metrics.spacing.sm) {
                Text("Quick AI")
                    .font(metrics.typography.bar)
                    .foregroundStyle(Theme.Colors.textSecondary)
                KeyCapChip(text: "⇥", style: .outline)
                    .accessibilityHidden(true)
            }
        }
        .help("Press Tab to ask Quick AI")
    }

    /// Resolved through `PaletteTabAction`, so the hint cannot promise the wrong destination.
    private var tabOpensChat: Bool {
        guard !isCollapsed, headerAccessory?.fieldNames.isEmpty ?? true else { return false }
        return PaletteTabAction.resolve(
            mode: vm.mode, aiEnabled: settings.aiEnabled,
            clipboardEnabled: settings.clipboardEnabled) == .ask
    }

    private var hidesSearchField: Bool { !isCollapsed && screen.hidesSearchField }

    /// The field, kept mounted and hidden rather than swapped: a branch would tear its editor down.
    private var headerField: some View {
        searchField
            // A ceiling, not a size, so the row squeezes a long query before the strip overruns.
            .frame(minWidth: searchFieldFloor, maxWidth: searchFieldWidth)
            .opacity(hidesSearchField ? 0 : 1)
            .allowsHitTesting(!hidesSearchField)
            .accessibilityHidden(hidesSearchField)
    }

    /// Fixed only where something shares the row: the accessory strip, or a screen's own title.
    private var searchFieldWidth: CGFloat? {
        if hidesSearchField { return nil }
        return headerAccessory.map(searchFieldWidth)
    }

    private var searchFieldFloor: CGFloat? {
        searchFieldWidth.map { min($0, metrics.size.searchFieldMinWidth) }
    }

    /// Capped to keep the strip on screen; empty, it measures the prompt so the strip follows it.
    private func searchFieldWidth(for accessory: PaletteHeaderAccessory) -> CGFloat {
        let font = metrics.typography.searchFieldNSFont
        let text = vm.query.isEmpty ? searchPrompt : vm.query
        let typed = (text as NSString).size(withAttributes: [.font: font]).width
        let chrome = metrics.size.headerIconSlot + metrics.spacing.md * 3 + metrics.spacing.xl
        let room = metrics.size.panelWidth - accessory.width - chrome
        // +3pt so the caret sits after the last glyph rather than on top of it.
        return min(
            max(typed + metrics.scaled(3), metrics.scaled(18)),
            max(room, metrics.size.searchFieldMinWidth))
    }

    private var searchPrompt: String {
        // Squeezed to the caret, the field has no room for a prompt; beside one it keeps it.
        if headerAccessory?.placement == .afterQuery, vm.mode != .ai { return "" }
        if vm.mode == .extensionCommand, let prompt = core.extensionCoordinator.searchPrompt {
            return prompt
        }
        return vm.mode.placeholder
    }

    /// The one search field — empty it's a drag handle, and any text hands every press to editing.
    private var searchField: some View {
        PaletteSearchField(prompt: searchPrompt)
            .focused($searchFocused)
            // Never branches on query — that tore down the field editor mid-keystroke once.
            .overlay {
                if settings.paletteDraggable {
                    EmptyFieldDragHandle(
                        // Marked text leaves `query` empty, and composing it is still editing.
                        isEmpty: vm.query.isEmpty && !vm.isComposing,
                        onBegan: beginDrag, onEnded: endDrag,
                        // A press that never moved was aimed at the field the handle covers.
                        onClick: { searchFocused = true })
                }
            }
    }

    private func bottomBar(
        pillLabel: String?, formPrimaryShortcut: Bool, primaryActionEnabled: Bool,
        destructivePrimary: Bool, showActions: Bool
    ) -> some View {
        // Floating controls, no bar; the edge dissolve ghosts the rows passing beneath.
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                appMenuButton
                UpdatePill()
            }
            Spacer()
            if pillLabel != nil || showActions {
                actionGroup(
                    pillLabel: pillLabel, formPrimaryShortcut: formPrimaryShortcut,
                    primaryActionEnabled: primaryActionEnabled, destructivePrimary: destructivePrimary,
                    showActions: showActions
                )
                .fixedSize()
            }
        }
        .padding(.horizontal, metrics.spacing.md)
        .frame(height: metrics.size.bottomBarHeight)
        .frame(maxWidth: .infinity)
    }

    private var appMenuButton: some View {
        MenuCircleButton {
            if openMenu == .app { closeMenus() } else { open(.app, highlighting: 0) }
        }
        .accessibilityIdentifier("palette.menu")
    }

    private func actionGroup(
        pillLabel: String?, formPrimaryShortcut: Bool, primaryActionEnabled: Bool,
        destructivePrimary: Bool, showActions: Bool
    ) -> some View {
        HStack(spacing: 2) {
            if let pillLabel {
                BarButton(action: activateSelection) {
                    HStack(spacing: metrics.spacing.sm) {
                        Text(pillLabel)
                            .font(metrics.typography.bar)
                            .foregroundStyle(destructivePrimary ? Theme.Colors.destructive : .primary)
                        if formPrimaryShortcut {
                            HStack(spacing: metrics.spacing.xxs) {
                                KeyCapChip(text: "⌘", style: .outline)
                                KeyCapChip(text: "↵", style: .outline)
                            }
                        } else {
                            KeyCapChip(text: "↵", style: .outline)
                        }
                    }
                }
                .disabled(!primaryActionEnabled)
            }
            if showActions {
                BarButton(action: toggleActions) {
                    HStack(spacing: metrics.spacing.sm) {
                        Text("Actions")
                            .font(metrics.typography.bar)
                            .foregroundStyle(Theme.Colors.textSecondary)
                        HStack(spacing: metrics.spacing.xxs) {
                            KeyCapChip(text: "⌘", style: .outline)
                            KeyCapChip(text: "K", style: .outline)
                        }
                    }
                }
            }
        }
        .padding(metrics.spacing.xs)
        .frosted(in: Capsule())
    }

    /// The one path opening the Actions menu, sampling the state its rows depend on.
    private func openActions() {
        let launcher = screen as? LauncherScreen
        if let launcher, launcher.hasWidgets, vm.selection == 0 {
            widgetActions = launcher.actions(at: 0)
        }
        selectionIsRunning = launcher.map { $0.isRunning(at: selection(in: $0)) } ?? false
        open(.actions, highlighting: 0)
    }

    private func toggleActions() {
        if openMenu == .actions {
            closeMenus()
        } else {
            openActions()
        }
    }

    /// Opens on the active filter, so the current value is the highlighted row like a pop-up's.
    private func toggleClipboardFilter() {
        if openMenu == .clipboardFilter {
            closeMenus()
            return
        }
        let active = ClipboardFilter.allCases.firstIndex(of: vm.clipboardFilter) ?? 0
        open(.clipboardFilter, highlighting: active)
    }

    private func toggleFileSearchFilter() {
        if openMenu == .fileSearchFilter {
            closeMenus()
            return
        }
        let active = FileSearchFilter.allCases.firstIndex(of: vm.fileSearchFilter) ?? 0
        open(.fileSearchFilter, highlighting: active)
    }

    @ViewBuilder
    private var extensionFilterButton: some View {
        if let button = extensionScreen.filterButton(
            isOpen: openMenu == .extensionFilter, metrics: metrics, action: toggleExtensionFilter
        ) {
            headerGutter(width: metrics.spacing.md)
            button
        }
    }

    private func toggleExtensionFilter() {
        if openMenu == .extensionFilter {
            closeMenus()
            return
        }
        guard let active = extensionScreen.filterIndex else { return }
        open(.extensionFilter, highlighting: active)
    }

    private var storeFilter: StorePaletteFilter {
        StorePaletteFilter(
            vm: vm, index: settings.extensionsEnabled ? core.extensionCoordinator.catalog.index : nil,
            counts: core.extensionCoordinator.storeCounts)
    }

    private func toggleStoreFilter() {
        if openMenu == .storeCategory {
            closeMenus()
        } else if storeFilter.isVisible {
            open(.storeCategory, highlighting: storeFilter.selection)
        }
    }

    private func performFilterAction() -> Bool {
        switch PaletteFilterAction.resolve(
            collapsed: isCollapsed, mode: vm.mode, hasExtensionFilter: extensionScreen.filter != nil)
        {
        case .clipboardFilter: toggleClipboardFilter()
        case .fileSearchFilter: toggleFileSearchFilter()
        case .emojiCategory: toggleEmojiCategory()
        case .storeCategory:
            guard storeFilter.isVisible else { return false }
            toggleStoreFilter()
        case .dictionaryScope: toggleDictionaryScope()
        case .extensionFilter: toggleExtensionFilter()
        case .aiModel: toggleAIModel()
        case .ignored: return false
        }
        return true
    }

    private func toggleEmojiCategory() {
        if openMenu == .emojiCategory {
            closeMenus()
            return
        }
        let active = EmojiCategoryFilter.allCases.firstIndex(of: vm.emojiCategoryFilter) ?? 0
        open(.emojiCategory, highlighting: active)
    }

    private func toggleDictionaryScope() {
        if openMenu == .dictionaryScope {
            closeMenus()
            return
        }
        guard dictionary.hasThesaurus else { return }
        let active = DictionaryScope.allCases.firstIndex(of: dictionary.scope) ?? 0
        open(.dictionaryScope, highlighting: active)
    }

    private func toggleAIModel() {
        if openMenu == .aiModel {
            closeMenus()
            return
        }
        let refreshTask = core.aiChatCoordinator.prepareModelSwitcher()
        open(.aiModel, highlighting: aiModelHighlight)
        Task { @MainActor in
            await refreshTask.value
            guard openMenu == .aiModel else { return }
            menuSelection = aiModelHighlight
            syncMenuPanel(presenting: false)
        }
    }

    private var quickAI: AIChatState { core.aiChats.quickAI }

    private var aiModelHighlight: Int {
        AIModelMenu.modelHighlight(coordinator: core.aiChatCoordinator, chat: quickAI)
    }

    private func toggleAIAttachments() {
        if openMenu == .aiAttachments {
            closeMenus()
            return
        }
        open(.aiAttachments, highlighting: 0)
    }

    private func toggleAIReasoning() {
        if openMenu == .aiReasoning {
            closeMenus()
            return
        }
        open(
            .aiReasoning,
            highlighting: AIModelMenu.reasoningHighlight(
                coordinator: core.aiChatCoordinator, chat: quickAI))
    }

    /// Every header menu states its own width, so resizing one never moves another.
    private func headerMenu(
        _ popover: PopoverMenuContent, width: CGFloat, extraRowsHeight: CGFloat = 0
    ) -> PaletteMenuContent {
        let filtered = popover.matching(ActionMenuSearchQuery(vm.menuQuery))
        return PaletteMenuContent(
            popover: filtered.content, selection: $menuSelection, width: width,
            visibleRows: openMenu == .storeCategory ? Theme.Size.storeFilterRows : nil,
            search: PopoverMenu.Search(placeholder: String(localized: "Search…"), placement: .top),
            onActivate: activateMenuItem, preferredSelection: filtered.bestMatch,
            extraRowsHeight: extraRowsHeight)
    }

    /// Every open path lands here, so the highlight is always stated rather than left behind.
    private func open(_ menu: OpenMenu, highlighting row: Int) {
        vm.menuQuery = ""
        actionSubmenus = []
        menuSelection = row
        vm.noteMenuPresentation()
        openMenu = menu
        if menu == .actions, let content = menuContent {
            menuSelection = content.firstSelectable
        }
        vm.menuOpen = true
    }

    private func closeMenus() {
        menuPanel.hide()
        if openMenu == .argumentOptions, let field = argumentOptionsField {
            searchFocused = false
            argumentFocused = field
        } else if menuOpen {
            searchFocused = !screen.hidesSearchField
        }
        openMenu = nil
        actionSubmenus = []
        widgetActions = nil
        argumentOptionsField = nil
        inputOptions = nil
        vm.menuQuery = ""
        // Stated here rather than mirrored later: the window delegate reads it during this turn.
        vm.menuOpen = false
    }

    private func openInputOptions(
        _ content: PopoverMenuContent, corner: MenuPanelCorner, selection: Int
    ) {
        let menu = OpenMenu.inputOptions(corner)
        if openMenu == menu {
            guard !content.items.isEmpty else { return closeMenus() }
            inputOptions = content
            if let menuContent, !(0..<menuContent.rowCount).contains(menuSelection) {
                menuSelection = menuContent.preferredSelection ?? menuContent.firstSelectable
            }
            syncMenuPanel(presenting: false)
            return
        }
        inputOptions = content
        open(menu, highlighting: selection)
    }

    private func menuQueryChanged() {
        guard menuOpen, let content = menuContent else { return }
        let next = content.preferredSelection ?? content.firstSelectable
        if next != menuSelection { menuSelection = next }
        syncMenuPanel(presenting: false)
    }

    private func syncMenuPanel(presenting: Bool) {
        guard let content = menuContent, let corner = menuCorner else {
            menuPanel.hide()
            return
        }
        let view = content.view(corner)
        if presenting, let hostWindow {
            menuPanel.show(
                view, corner: corner, parent: hostWindow, core: core,
                onKeyDown: handleMenuPanelKey, onDismiss: closeMenus)
        } else {
            menuPanel.update(view, corner: corner, core: core)
        }
    }

    private func handleMenuPanelKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags
        let navigationModifiers = modifiers.intersection([.command, .control, .option, .shift])
        if event.charactersIgnoringModifiers == "\u{1B}" {
            escapeMenu()
            return true
        }
        if vm.showsForm,
            (hostWindow as? PalettePanel)?.onCommandShortcut?(event) == true
        {
            closeMenus()
            return true
        }
        switch event.specialKey {
        case .some(.downArrow) where navigationModifiers.isEmpty:
            moveMenu(1)
            return true
        case .some(.upArrow) where navigationModifiers.isEmpty:
            moveMenu(-1)
            return true
        case .some(.rightArrow) where navigationModifiers.isEmpty && !event.isARepeat:
            return enterHighlightedSubmenu()
        case .some(.leftArrow) where navigationModifiers.isEmpty && !event.isARepeat:
            return leaveSubmenu()
        case .some(.carriageReturn), .some(.enter):
            let screen = screen
            let selection = selection(in: screen)
            if modifiers.contains([.command, .control]), screen.tertiary(at: selection) { return true }
            if modifiers.contains([.command, .shift]),
                screen.perform(.copyCalculation, at: selection)
            {
                return true
            }
            if modifiers.contains(.command) { return screen.secondary(at: selection) }
            if modifiers.contains(.option) {
                return screen.pasteKeepingWindowOpen(at: selection)
            }
            activateMenuItem(menuSelection)
            return true
        case .some(.tab), .some(.backTab):
            return true
        default:
            break
        }

        guard !modifiers.isDisjoint(with: [.command, .control]) else { return false }
        let character =
            ASCIIKeyboardLayout.character(for: event)?.lowercased()
            ?? event.charactersIgnoringModifiers?.lowercased()
        if modifiers.contains(.control) {
            if character == "n" {
                moveMenu(1)
                return true
            }
            if character == "p" {
                moveMenu(-1)
                return true
            }
        }
        if modifiers.contains(.command), character == "k" {
            toggleActions()
            return true
        }
        if modifiers.contains(.command), character == "p", performFilterAction() { return true }
        if let shortcut = PaletteShortcut.resolve(
            command: modifiers.contains(.command), shift: modifiers.contains(.shift),
            option: modifiers.contains(.option), control: modifiers.contains(.control),
            isDeleteKey: false, matches: { character == String($0).lowercased() })
        {
            let screen = screen
            guard screen.perform(shortcut, at: selection(in: screen)) else { return false }
            if shortcut.closesMenu { closeMenus() }
            return true
        }
        if modifiers.contains(.command),
            (hostWindow as? PalettePanel)?.onCommandShortcut?(event) == true
        {
            return true
        }
        return false
    }

    private func escapeMenu() {
        if vm.menuQuery.isEmpty {
            if !leaveSubmenu() { closeMenus() }
        } else {
            vm.menuQuery = ""
        }
    }

    /// Rows are addressed by index, so a menu whose rows change under it is laid again or closed.
    private func refreshMenu(_ menu: OpenMenu) {
        guard openMenu == menu else { return }
        guard let content = menuContent else {
            closeMenus()
            return
        }
        menuSelection = min(menuSelection, max(content.rowCount - 1, 0))
        if menu == .actions, (0..<content.rowCount).contains(menuSelection),
            !content.isSelectable(menuSelection)
        {
            menuSelection = content.firstSelectable
        }
        syncMenuPanel(presenting: false)
    }

    private var menuCorner: MenuPanelCorner? {
        switch openMenu {
        case .app: .bottomLeading
        case .actions where presentation == .compactWidgets:
            .belowControl(
                CGRect(
                    x: 0, y: 0, width: metrics.size.panelWidth - metrics.spacing.md,
                    height: presentation.height(in: metrics)))
        case .actions: .bottomTrailing
        case .argumentOptions: .belowHeaderTrailing
        case .inputOptions(let corner): corner
        case .clipboardFilter, .fileSearchFilter, .emojiCategory, .storeCategory,
            .dictionaryScope,
            .extensionFilter,
            .aiModel,
            .aiReasoning, .aiAttachments:
            .belowHeaderTrailing
        case nil: nil
        }
    }

    // MARK: - Actions

    /// Every reset lands here, so handlers that fire together agree in whatever order they run.
    private func land(restoringSelection: Bool = false) {
        let screen = screen
        let restored: Int?
        if restoringSelection, let launcher = screen as? LauncherScreen {
            restored = vm.restoredLauncherSelection(in: launcher.rows)
        } else if restoringSelection, vm.mode == .extensionStore, let store = screen as? StorePaletteScreen {
            restored = store.restoredSelection
        } else {
            restored = restoringSelection ? vm.restoredSelection : nil
        }
        let landing = restored.map { min($0, max(screen.rows.count - 1, 0)) } ?? screen.landingSelection
        vm.selection = landing
        if restored != nil, vm.mode == .extensionCommand { return followExtensionSelection() }
        if restored != nil, vm.mode == .extensionStore, let id = vm.store.topID {
            scroll = ScrollIntent(kind: .restoreRow(id))
            return
        }
        let top = landing == 0 || vm.mode == .launcher
        scroll = ScrollIntent(kind: restored != nil ? .follow : top ? .top : .center)
    }

    private func followExtensionSelection() {
        let anchor = core.extensionCoordinator.shown?.screen.scrollToRestore
        if case .item(let id)? = anchor {
            scroll = ScrollIntent(kind: .restoreRow(id))
        } else {
            scroll = ScrollIntent(kind: .follow)
        }
    }

    private func move(_ delta: Int, in screen: any PaletteScreen) {
        let count = screen.rows.count
        guard count > 0 else { return }
        vm.selection = min(max(vm.clampedSelection(rowCount: count) + delta, 0), count - 1)
        scroll = ScrollIntent(kind: .follow)
    }

    private func pageWidget(_ delta: Int, modifiers: EventModifiers) -> Bool {
        guard modifiers.intersection([.command, .control, .shift, .option]) == [.command, .shift],
            vm.selection == 0, let launcher = screen as? LauncherScreen, let widget = launcher.selectedWidget
        else { return false }
        core.widgets.page(widget, by: delta)
        return true
    }

    private func moveVertically(_ delta: Int) -> KeyPress.Result {
        let screen = screen
        // A control editing with ↑/↓ keeps them; only ⇥ leaves it.
        guard !screen.ownsVerticalKeys(at: selection(in: screen)) else { return .ignored }
        // Moving off a command takes its argument fields with it, so hand focus back first.
        if argumentFocused != nil { returnFocusToSearchField() }
        guard let next = screen.move(delta, axis: .vertical, from: selection(in: screen)) else {
            move(delta, in: screen)
            return .handled
        }
        vm.selection = next
        scroll = ScrollIntent(kind: .follow)
        return .handled
    }

    /// Bare ←/→ only, on a horizontally navigating screen; ⇧⌥⌘ chords always edit the search text.
    private func moveHorizontally(_ delta: Int, modifiers: EventModifiers) -> Bool {
        guard modifiers.isDisjoint(with: [.command, .control, .option, .shift]) else { return false }
        let screen = screen
        guard let next = screen.move(delta, axis: .horizontal, from: selection(in: screen)) else {
            return false
        }
        vm.selection = next
        scroll = ScrollIntent(kind: .follow)
        return true
    }

    /// Claimed whole on the launcher and emoji grid, so a press at an end cannot reach the caret.
    private func movePinnedOrFavorite(
        _ delta: Int, modifiers: SwiftUI.EventModifiers
    ) -> KeyPress.Result? {
        guard modifiers.contains(.command), modifiers.contains(.option), !isCollapsed else {
            return nil
        }
        if let launcher = screen as? LauncherScreen {
            if launcher.moveFavorite(delta, at: selection(in: launcher)), menuOpen { closeMenus() }
            return .handled
        }
        guard let emoji = screen as? EmojiScreen else { return nil }
        emoji.movePin(delta, at: selection(in: emoji))
        return .handled
    }

    private func moveMenu(_ delta: Int) {
        guard let content = menuContent else { return }
        var row = menuSelection + delta
        while (0..<content.rowCount).contains(row) {
            if content.isSelectable(row) {
                menuSelection = row
                return
            }
            row += delta
        }
    }

    private func activateMenuItem(_ index: Int) {
        guard let content = menuContent, (0..<content.rowCount).contains(index) else { return }
        guard content.isSelectable(index) else { return }
        if let id = content.submenuID(index), openMenu == .actions {
            enterSubmenu(id)
            return
        }
        if case .inputOptions = openMenu, inputOptions?.keepsOpen == true {
            content.activate(index)
            return
        }
        // Close first: an action opening a window must find the palette key, or nothing hides it.
        let wasChoosingArgument = openMenu == .argumentOptions
        closeMenus()
        // A mouse click on a row takes the caret with it; menus close back into the field.
        if !wasChoosingArgument, argumentFocused == nil, !screen.hidesSearchField { searchFocused = true }
        content.activate(index)
    }

    private func enterHighlightedSubmenu() -> Bool {
        guard openMenu == .actions, let content = menuContent,
            (0..<content.rowCount).contains(menuSelection), content.isSelectable(menuSelection),
            let id = content.submenuID(menuSelection)
        else { return false }
        enterSubmenu(id)
        return true
    }

    private func enterSubmenu(_ id: String) {
        actionSubmenus.append(id)
        showActionMenuLevel()
    }

    private func leaveSubmenu() -> Bool {
        guard openMenu == .actions, actionSubmenus.popLast() != nil else { return false }
        showActionMenuLevel()
        return true
    }

    private func showActionMenuLevel() {
        vm.menuQuery = ""
        guard let content = menuContent else {
            closeMenus()
            return
        }
        menuSelection = content.firstSelectable
        vm.noteMenuPresentation()
        syncMenuPanel(presenting: false)
    }

    /// For the chords the panel hands over as tokens, which work while a menu is open.
    private func performShortcut(_ shortcut: PaletteShortcut) {
        let screen = screen
        _ = screen.perform(shortcut, at: selection(in: screen))
    }

    /// A ring hop leaves a step back — except the hop closing the ring on the launcher, its root.
    private func cycleMode() {
        switch PaletteTabAction.resolve(
            mode: vm.mode, aiEnabled: settings.aiEnabled,
            clipboardEnabled: settings.clipboardEnabled)
        {
        case .carryQuery(.launcher):
            vm.mode = .launcher
            vm.resetNavigation()
        case .carryQuery(let mode): vm.pushCarryingQuery(mode: mode)
        case .freshScreen(let mode): vm.push(mode: mode)
        case .ask: core.quickAICoordinator.ask(vm.query)
        }
    }

    private func advanceTabFocus(backwards: Bool) {
        let screen = screen
        if screen.tab(at: selection(in: screen), backwards: backwards) { return }
        guard let accessory = headerAccessory, !accessory.fieldNames.isEmpty else {
            return cycleMode()
        }
        // Read from the local value: a `@FocusState` set in this tick still reads back stale.
        let next = accessory.field(after: argumentFocused, backwards: backwards)
        argumentFocused = next
        searchFocused = next == nil
    }

    /// Right at an inline field's end and Left at its start continue the same ring as Tab.
    private func installHeaderArrowHandler(in window: NSWindow?) {
        guard let panel = window as? PalettePanel else { return }
        panel.onHeaderFieldBoundaryArrow = { boundary in
            if presentation == .compactBar {
                return moveCompactSelection(boundary == .leading ? -1 : 1)
            }
            guard !menuOpen, !vm.isComposing else { return false }
            if vm.mode == .launcher, vm.selection == 0, vm.query.isEmpty,
                !core.widgets.layout.visible.isEmpty
            {
                return moveHorizontally(boundary == .leading ? -1 : 1, modifiers: [])
            }
            guard let accessory = headerAccessory, !accessory.fieldNames.isEmpty
            else { return false }
            switch boundary {
            case .leading:
                // Query's left edge keeps its normal caret behavior; an argument moves back.
                guard argumentFocused != nil else { return false }
                advanceTabFocus(backwards: true)
            case .trailing:
                advanceTabFocus(backwards: false)
            }
            return true
        }
    }

    /// AppKit selects the whole query as the field editor comes back, which is the wanted reset.
    private func returnFocusToSearchField() {
        argumentFocused = nil
        searchFocused = true
    }

    /// The palette was opened to fill one row's fields, so the caret starts in the first empty one.
    private func focusPendingArgument() {
        guard vm.pendingArgumentEntryID != nil,
            let field = headerAccessory?.firstIncompleteField
        else { return }
        argumentFocused = field
        searchFocused = false
        vm.pendingArgumentEntryID = nil
    }

    /// An `options=` field is chosen from the palette's own menu, never typed into.
    private func openArgumentOptions(_ field: String) {
        guard let accessory = headerAccessory, accessory.optionsMenu(field) != nil else { return }
        argumentFocused = field
        searchFocused = false
        argumentOptionsField = field
        open(.argumentOptions, highlighting: 0)
    }

    /// Never promises a step the click does not take: a root screen closes rather than backs.
    private var backHelp: String {
        if vm.mode == .storeDetails { return String(localized: "Back to Store") }
        let canGoBack =
            if vm.mode == .extensionCommand, let screen = core.extensionCoordinator.shown?.screen,
                screen.usesNavigation
            {
                screen.canGoBack || vm.canReturnToStore
            } else {
                vm.canGoBack
            }
        return canGoBack
            ? String(localized: "Esc to go back or ⌘ Esc to go to root search")
            : String(localized: "Esc to close or ⌘ Esc to go to root search")
    }

    private func goBack() {
        if vm.mode == .extensionCommand, core.extensionCoordinator.backOrCloseScreen() { return }
        if vm.mode == .customCommandEditor {
            core.customCommandCoordinator.cancelCustomCommandEditing()
            return
        }
        if vm.mode == .eventEditor {
            core.calendarCoordinator.cancelEventEditing()
            return
        }
        if vm.mode == .quicklinkEditor {
            core.quicklinkCoordinator.cancelQuicklinkEditing()
            return
        }
        if vm.mode == .snippetEditor {
            core.snippetCoordinator.cancelSnippetEditing()
            return
        }
        if !vm.pop() { core.paletteCoordinator.hidePalette() }
    }

    private func activateSelection() {
        // An unfilled field blocks the launch; focus it instead of acting on a half-typed row.
        if let incomplete = headerAccessory?.firstIncompleteField {
            argumentFocused = incomplete
            searchFocused = false
            return
        }
        let screen = screen
        screen.activate(at: selection(in: screen))
    }

}

/// The palette's in-window menus. One optional of these is the whole "only one is open" invariant.
private enum OpenMenu: Equatable {
    case actions
    case argumentOptions
    case inputOptions(MenuPanelCorner)
    case app
    case clipboardFilter
    case fileSearchFilter
    case emojiCategory
    case storeCategory
    case dictionaryScope
    case extensionFilter
    case aiModel
    case aiReasoning
    case aiAttachments
}

/// Reads visibility in its own body, so a summon never re-renders the palette's.
private struct PaletteHideObserver: ViewModifier {
    @Environment(PaletteState.self) private var vm
    let onHide: () -> Void

    func body(content: Content) -> some View {
        content.onChange(of: vm.isVisible) { _, visible in
            if !visible { onHide() }
        }
    }
}

/// Its own modifier: the palette's body is already at the type-checker's limit.
private struct SearchFieldHiding: ViewModifier {
    let hidden: Bool
    let apply: (Bool) -> Void

    func body(content: Content) -> some View {
        content.onChange(of: hidden) { _, hidden in apply(hidden) }
    }
}

/// The footer's menu circle; hover lives here, so a sweep never re-renders the body.
private struct MenuCircleButton: View {
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.metrics) private var metrics

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Capsule().frame(width: 14, height: 1.5)
                Capsule().frame(width: 8, height: 1.5)
            }
            .foregroundStyle(Theme.Colors.textSecondary)
            .frame(width: metrics.size.menuButton, height: metrics.size.menuButton)
            .background(Circle().fill(hovered ? Theme.Colors.rowHover : Color.clear))
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .frosted(in: Circle())
    }
}

/// Hover state lives here, so lighting the chevron never re-renders the header around it.
private struct HeaderBackButton: View {
    let help: String
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.metrics) private var metrics

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(metrics.typography.headerIcon)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(hovered ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                .frame(width: metrics.size.headerIconSlot)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
        .help(help)
    }
}
