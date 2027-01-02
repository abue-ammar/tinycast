import AppKit

/// Composition root for the main app and Settings; each resource keeps its own owner.
@MainActor
@Observable
final class AppCore {
    static let shared = AppCore()

    let launcherRanking: LauncherRankingStore
    let appIndex: AppIndex
    let customCommands = CustomCommandStore()
    let quicklinks = QuicklinkStore()
    let windowLayouts = WindowLayoutStore()
    let customWindowSizes = CustomWindowSizeStore()
    let rooms = RoomStore()
    let roomMinimums = RoomMinimumSizeStore()
    let roomParking = RoomParkingLedger(
        fileURL: AppPaths.applicationSupport().appendingPathComponent("room-parking.json"))
    let roomSession = RoomSession()
    let clipboardStore = ClipboardStore(opensDatabase: ProcessRole.current == .main)
    @ObservationIgnored private var clipboardTextIndexer: ClipboardTextIndexer?
    let clipboardManager: ClipboardManager
    let snippetsStore: SnippetsStore
    let snippetListener = SnippetKeywordListener(
        syntheticEventTag: Paster.tinycastEventTag)
    let textInjector: TextInjector
    let hotKeys = HotKeyManager()
    let dictationAudioDucker = DictationAudioDucker()
    @ObservationIgnored private(set) lazy var dictationModels =
        DictationModelStore(idleRelease: settings.dictationIdleRelease)
    @ObservationIgnored private(set) lazy var hyperKey = HyperKeyManager(
        settings: settings, hotKeys: hotKeys)
    let windowMover = WindowMover()
    let spaceSwitcher = SpaceSwitcher()
    let inputSourceSwitcher = InputSourceSwitcher()
    let settings: AppSettings
    /// Mirrors settings into settings.json; nil while the Backup pane's switch is off.
    @ObservationIgnored private var settingsFile: SettingsFileRepository?
    @ObservationIgnored private(set) lazy var settingsBindings = makeSettingsBindings()
    @ObservationIgnored private var appearanceObservation: NSKeyValueObservation?
    /// The last verdict `trackChatRoute` acted on; nil until it has read one.
    @ObservationIgnored private var chatsRunTheirOwnTools: Bool?
    @ObservationIgnored private let iconStyle = IconStyleMonitor()
    let favorites = FavoritesStore()
    let visibility = VisibilityStore()
    let aliases = AliasStore()
    let fallbacks = FallbackStore()
    let calcHistory = CalculatorHistoryStore()
    let currencyRates = CurrencyRateStore()
    let regionNumberFormat = RegionNumberFormatMonitor()
    let calendarStore: CalendarStore
    let meetingClock = MeetingClock()
    let updateChecker = UpdateCheckStore()
    let supportReminders: SupportReminderStore
    let emojiIndex = EmojiIndex()
    let frequentEmoji = FrequentEmojiStore()
    let pinnedEmoji = PinnedEmojiStore()
    let runningApps = RunningAppsMonitor()
    let palette = PaletteState()
    @ObservationIgnored private(set) lazy var widgets = WidgetCoordinator(core: self)
    let fileIndexer = FileIndexer()
    @ObservationIgnored private(set) lazy var fileSearch = FileSearchSession(index: fileIndexer.index)
    let dictionary = DictionarySession()
    let menuSearch = MenuSearchSession()
    let windowSwitch = WindowSwitchSession()
    let activationPolicy = ActivationPolicy()
    let uninstall = UninstallSession()
    let notesStore: NotesStore
    let chatHistory: ChatHistoryStore
    let aiChats: AIChatSurfacesState
    let aiSettings = AISettingsStore(
        environmentStore: .keychain,
        isAppleIntelligenceAvailable: { AppleIntelligenceProvider.status().isAvailable })
    let mcpSettings = MCPSettingsStore()
    @ObservationIgnored private(set) lazy var mcpOAuth = MCPOAuthManager()
    @ObservationIgnored private(set) lazy var mcp = MCPServerManager(oauth: mcpOAuth)
    let quickActionSettings = QuickActionSettingsStore()
    let customQuickActions = CustomQuickActionStore()
    let chatPresets: ChatPresetStore
    let chatGPTSubscription = ChatGPTSubscriptionManager()
    let installedAI = InstalledAIManager()
    let planUsage = PlanUsageMonitor()
    @ObservationIgnored private var appliedLaunchRevisions: [InstalledAIKind: Int] = [:]

    /// Settings' own process only: its line to the main app, which panes read and ask through.
    @ObservationIgnored private(set) var mainApp: MainAppLink?

    /// Set when a layout editor should open with Settings; the pane consumes it.
    var pendingWindowLayoutEdit: WindowLayoutEditRequest?

    @ObservationIgnored private(set) lazy var snippetCoordinator = SnippetCoordinator(
        store: snippetsStore, listener: snippetListener, injector: textInjector,
        clipboardStore: clipboardStore, appIndex: appIndex, settings: settings,
        windowController: windowController, paletteCoordinator: paletteCoordinator,
        palette: palette,
        showMessage: { [unowned self] in self.showMessage($0, tone: $1) }, core: self)
    @ObservationIgnored private(set) lazy var dictationCoordinator = DictationCoordinator(
        settings: settings, hotKeys: hotKeys, models: dictationModels, injector: textInjector,
        audioDucker: dictationAudioDucker,
        confirmEnable: { [unowned self] in
            await self.confirm(
                title: String(localized: "Enable Dictation?"),
                message: String(
                    localized: """
                        Dictation needs microphone access. To paste into other apps, allow Tinycast \
                        under “\(Permissions.appControlName)”. Audio is processed on this Mac.
                        """),
                symbol: "waveform", confirmTitle: String(localized: "Continue"), tone: .neutral,
                confirmRole: .standard)
        },
        showMessage: { [unowned self] in self.showMessage($0, tone: $1) })
    @ObservationIgnored private(set) lazy var quicklinkCoordinator = QuicklinkCoordinator(
        store: quicklinks, settings: settings,
        appIndex: appIndex, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases, palette: palette,
        clipboardHistory: { [unowned self] in self.snippetCoordinator.clipboardHistoryForExpansion() },
        effects: QuicklinkCoordinator.Effects(
            isPaletteVisible: { [unowned self] in self.windowController.isVisible },
            showPalette: { [unowned self] in self.paletteCoordinator.showPalette(mode: $0) },
            hidePalette: { [unowned self] in self.paletteCoordinator.hidePalette(restoreFocus: $0) },
            previousTarget: { [unowned self] in self.windowController.previousTarget },
            captureContext: { [unowned self] in
                self.textInjector.captureExpansionContext(target: $0, clipboardHistory: $1)
            },
            copySelection: { [unowned self] in await self.textInjector.copySelection(from: $0) },
            handlesDeepLink: { [unowned self] in self.deepLinkCoordinator.handles($0) },
            openDeepLink: { [unowned self] in self.deepLinkCoordinator.open($0, source: $1) },
            sendToMainApp: { [unowned self] action in
                guard let mainApp = self.mainApp else { return false }
                mainApp.send(action)
                return true
            },
            confirm: { [unowned self] title, message, symbol, confirmTitle, tone, role in
                await self.confirm(
                    title: title, message: message, symbol: symbol, confirmTitle: confirmTitle,
                    tone: tone, confirmRole: role)
            },
            showMessage: { [unowned self] in self.showMessage($0, tone: $1) },
            showNotice: { [unowned self] in
                await self.showNotice(title: $0, message: $1, symbol: $2, tone: $3)
            },
            reportFailure: { [unowned self] in
                await self.reportFailure(title: $0, message: $1, symbol: $2, recovery: $3)
            }))

    @ObservationIgnored private(set) lazy var paletteCoordinator = PaletteCoordinator(
        palette: palette, settings: settings, widgets: widgets, appIndex: appIndex,
        fileSearch: fileSearch, menuSearch: menuSearch, windowSwitch: windowSwitch,
        windowController: windowController)
    /// Its own window and lifecycle: neither coordinator shows or closes the other's surface.
    @ObservationIgnored private(set) lazy var settingsCoordinator = SettingsCoordinator(core: self)
    @ObservationIgnored private(set) lazy var onboardingCoordinator = OnboardingCoordinator(
        core: self)
    @ObservationIgnored private(set) lazy var systemActionCoordinator = SystemActionCoordinator(
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var uninstallCoordinator = UninstallCoordinator(
        session: uninstall, palette: palette, paletteCoordinator: paletteCoordinator,
        appIndex: appIndex, runningApps: runningApps, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases,
        operation: UninstallOperation(
            confirm: { [unowned self] title, message in
                await self.confirm(
                    title: title, message: message, symbol: "trash",
                    confirmTitle: String(localized: "Move to Trash"))
            },
            quit: AppLauncher.quitAwaitingExit,
            moveToTrash: UninstallRunner.moveToTrash,
            showNotice: { [unowned self] title, message in
                await self.showNotice(title: title, message: message, symbol: "trash", tone: .danger)
            },
            showMessage: { [unowned self] in self.showMessage($0) }),
        core: self)
    @ObservationIgnored private(set) lazy var windowCommandCoordinator = WindowCommandCoordinator(
        settings: settings, paletteCoordinator: paletteCoordinator, windowMover: windowMover,
        spaceSwitcher: spaceSwitcher, customSizes: customWindowSizes)
    @ObservationIgnored private(set) lazy var customWindowSizeCoordinator =
        CustomWindowSizeCoordinator(
            store: customWindowSizes, settings: settings, appIndex: appIndex, hotKeys: hotKeys,
            favorites: favorites, visibility: visibility, ranking: launcherRanking,
            aliases: aliases, core: self)
    @ObservationIgnored private(set) lazy var windowShortcutPresetCoordinator =
        WindowShortcutPresetCoordinator(hotKeys: hotKeys, core: self)
    @ObservationIgnored private(set) lazy var windowLayoutCoordinator = WindowLayoutCoordinator(
        store: windowLayouts, settings: settings, appIndex: appIndex, hotKeys: hotKeys,
        favorites: favorites, visibility: visibility, ranking: launcherRanking, aliases: aliases,
        paletteCoordinator: paletteCoordinator, settingsCoordinator: settingsCoordinator,
        core: self)
    @ObservationIgnored private(set) lazy var roomCoordinator = RoomCoordinator(
        store: rooms, minimums: roomMinimums, ledger: roomParking, session: roomSession,
        settings: settings, appIndex: appIndex, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases, palette: palette,
        paletteCoordinator: paletteCoordinator,
        hud: RoomHUDController(settings: settings, presenter: pillPresenter), core: self)
    @ObservationIgnored private(set) lazy var customCommandCoordinator = CustomCommandCoordinator(
        store: customCommands, settings: settings, appIndex: appIndex,
        paletteCoordinator: paletteCoordinator, settingsCoordinator: settingsCoordinator,
        hotKeys: hotKeys, favorites: favorites, visibility: visibility,
        ranking: launcherRanking, aliases: aliases, activationPolicy: activationPolicy, core: self)
    @ObservationIgnored private(set) lazy var appleShortcutCoordinator = AppleShortcutCoordinator(
        settings: settings, appIndex: appIndex, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases,
        paletteCoordinator: paletteCoordinator, core: self)
    /// Window state, not preferences: they ride `UserDefaults` like the active note's filename.
    private nonisolated static let noteFormattingBarKey = "notesFormattingBarExpanded"
    private nonisolated static let noteWindowFitsKey = "notesWindowFitsNote"
    @ObservationIgnored private(set) lazy var notesCoordinator = NotesCoordinator(
        store: notesStore,
        settings: settings,
        appIndex: appIndex,
        core: self,
        isFormattingBarExpanded: UserDefaults.standard.bool(forKey: Self.noteFormattingBarKey),
        saveFormattingBarExpanded: {
            UserDefaults.standard.set($0, forKey: Self.noteFormattingBarKey)
        },
        fitsWindowToNote: UserDefaults.standard.object(forKey: Self.noteWindowFitsKey) as? Bool ?? true,
        saveFitsWindowToNote: { UserDefaults.standard.set($0, forKey: Self.noteWindowFitsKey) })

    @ObservationIgnored private(set) lazy var launcherCoordinator = LauncherCoordinator(
        ranking: launcherRanking, windowController: windowController,
        paletteCoordinator: paletteCoordinator,
        settingsCoordinator: settingsCoordinator,
        customCommandCoordinator: customCommandCoordinator,
        systemActionCoordinator: systemActionCoordinator,
        quicklinkCoordinator: quicklinkCoordinator,
        windowCommandCoordinator: windowCommandCoordinator,
        windowLayoutCoordinator: windowLayoutCoordinator,
        snippetCoordinator: snippetCoordinator, fileSearchCoordinator: fileSearchCoordinator,
        menuSearchCoordinator: menuSearchCoordinator,
        windowSwitchCoordinator: windowSwitchCoordinator,
        notesCoordinator: notesCoordinator,
        calendarCoordinator: calendarCoordinator,
        core: self)
    @ObservationIgnored private(set) lazy var fallbackCoordinator = FallbackCoordinator(
        store: fallbacks, quicklinks: quicklinks, settings: settings, visibility: visibility,
        core: self)
    @ObservationIgnored private(set) lazy var clipboardCoordinator = ClipboardCoordinator(
        clipboardStore: clipboardStore, clipboardManager: clipboardManager, settings: settings,
        appIndex: appIndex, palette: palette, windowController: windowController,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var emojiCoordinator = EmojiCoordinator(
        index: emojiIndex, frequentEmoji: frequentEmoji, settings: settings, appIndex: appIndex,
        palette: palette, paletteCoordinator: paletteCoordinator)
    @ObservationIgnored private(set) lazy var calculatorCoordinator = CalculatorCoordinator(
        calcHistory: calcHistory, paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var calendarCoordinator = CalendarCoordinator(
        store: calendarStore, clock: meetingClock, appIndex: appIndex, settings: settings,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var fileSearchCoordinator = FileSearchCoordinator(
        settings: settings, appIndex: appIndex, session: fileSearch, indexer: fileIndexer,
        palette: palette, paletteCoordinator: paletteCoordinator,
        windowController: windowController, core: self)
    @ObservationIgnored private(set) lazy var menuSearchCoordinator = MenuSearchCoordinator(
        settings: settings, appIndex: appIndex, session: menuSearch, palette: palette,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var windowSwitchCoordinator = WindowSwitchCoordinator(
        settings: settings, appIndex: appIndex, session: windowSwitch, palette: palette,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var cameraCoordinator = CameraCoordinator(core: self)
    @ObservationIgnored private(set) lazy var dictionaryCoordinator = DictionaryCoordinator(
        paletteCoordinator: paletteCoordinator)
    @ObservationIgnored private(set) lazy var updateCoordinator = UpdateCoordinator(
        store: updateChecker, core: self)
    @ObservationIgnored private(set) lazy var supportCoordinator = SupportCoordinator(
        store: supportReminders, core: self)
    @ObservationIgnored private(set) lazy var quickActionCoordinator = QuickActionCoordinator(
        settings: settings, store: quickActionSettings, customActions: customQuickActions,
        injector: textInjector, appIndex: appIndex, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var cloudSyncCoordinator = CloudSyncCoordinator(core: self)
    @ObservationIgnored private(set) lazy var mcpCoordinator = MCPCoordinator(
        settings: settings, store: mcpSettings, manager: mcp, core: self)
    /// Its own window and lifecycle, like Settings; Quick AI is the palette's half of the feature.
    @ObservationIgnored private(set) lazy var aiChatCoordinator = AIChatCoordinator(
        chats: aiChats, settings: settings, appIndex: appIndex,
        paletteCoordinator: paletteCoordinator, settingsCoordinator: settingsCoordinator,
        core: self)
    @ObservationIgnored private(set) lazy var planUsageCoordinator = PlanUsageCoordinator(
        monitor: planUsage, settings: settings, aiSettings: aiSettings, installedAI: installedAI,
        subscription: chatGPTSubscription, core: self)
    @ObservationIgnored private(set) lazy var quickAICoordinator = QuickAICoordinator(
        chats: aiChats, settings: settings, palette: palette,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var deepLinkCoordinator = DeepLinkCoordinator(
        scheme: AppURLScheme.current, settings: settings, hotKeys: hotKeys,
        paletteCoordinator: paletteCoordinator, settingsCoordinator: settingsCoordinator,
        core: self)

    /// Main app only: Settings reads the records through `MainAppStatus`.
    @ObservationIgnored private(set) lazy var installedExtensions = InstalledExtensionStore()
    @ObservationIgnored private lazy var extensionFiles = ExtensionFileAccess(
        installed: installedExtensions,
        confirmTrash: { [unowned self] url in
            await dialogs.confirm(
                title: String(localized: "Move “\(url.lastPathComponent)” to Trash?"), message: url.path,
                symbol: "trash", tone: .danger, confirmTitle: String(localized: "Move to Trash"),
                confirmRole: .destructive)
        },
        confirmEdit: { [unowned self] edit, destination in
            await dialogs.confirmFileEdit(edit, destination: destination)
        },
        chooseApplication: { [unowned self] file, names, defaultIndex in
            await dialogs.chooseApplication(for: file, names: names, defaultIndex: defaultIndex)
        })
    @ObservationIgnored private(set) lazy var extensionAuthorization = ExtensionAuthorizationManager(
        installed: installedExtensions,
        presentDeviceCode: { [unowned self] code, url, onCancel in
            dialogs.presentDeviceCode(code, at: url, onCancel: onCancel)
        }
    ) { [weak self] id in
        self?.extensionCoordinator.clearSnapshots(for: id)
    }
    @ObservationIgnored private lazy var extensionClipboard = ExtensionClipboard(
        pasteboard: .general, directory: AppPaths.caches().appending(path: "ExtensionClipboard"))
    /// Main app only: Settings' process reads the switches but never runs an extension.
    @ObservationIgnored private(set) lazy var extensions: ExtensionManager = ExtensionManager(
        installed: installedExtensions,
        snapshots: extensionSnapshots,
        hostCalls: ExtensionHostCallRunner(
            closePalette: { [unowned self] in paletteCoordinator.hidePalette() },
            openPermissionSettings: { [unowned self] in
                paletteCoordinator.hidePalette(restoreFocus: false)
                settingsCoordinator.showSettings(tab: .permissions)
            },
            openSettings: { [unowned self] in openExtensionPreferences($0) },
            launch: { [unowned self] in
                extensionCoordinator.launch($0, arguments: $1, context: $2, inBackground: $3)
            },
            setSubtitle: { [unowned self] in extensionCoordinator.setSubtitle($1, for: $0) },
            invalidateMenuBar: { [unowned self] in extensionCoordinator.invalidateMenuBarSnapshot($0) },
            showMessage: { [unowned self] in showMessage($0) },
            presentConfirmation: { [unowned self] title, message, destructiveLabel, onChoice in
                dialogs.presentDestructiveConfirmation(
                    title: title, message: message, destructiveLabel: destructiveLabel, onChoice: onChoice)
            },
            presentToast: { [unowned self] toast, announce, onDismiss in
                let id = UUID()
                messageHUD.showToast(toast, id: id, announce: announce, onDismiss: onDismiss)
                return { [unowned self] in messageHUD.dismissToast(id) }
            },
            deadlines: extensionDeadlines,
            power: extensionPower,
            authorization: extensionAuthorization,
            files: extensionFiles,
            pasteTarget: { [unowned self] in paletteCoordinator.pasteTarget },
            paste: { [unowned self] in extensionCoordinator.paste($0, into: $1) },
            selectedText: { [unowned self] in extensionCoordinator.selectedText },
            clipboard: extensionClipboard,
            filePasteTarget: { [unowned self] in extensionCoordinator.filePasteTarget(for: $0, action: $1) },
            processes: ExtensionProcessController(
                protectedProcessIDs: { [weak self] in self?.extensions.workerProcessIdentifiers ?? [] },
                confirm: { [unowned self] title, targets, action in
                    await dialogs.choose(
                        title: title, message: targets, symbol: nil, tone: .danger,
                        options: [
                            DialogAction(title: action, role: .destructive),
                            DialogAction(title: String(localized: "Cancel"), role: .cancel)
                        ],
                        defaultIndex: 1) == 0
                })),
        openSettings: { [unowned self] in openExtensionSettings($0) },
        showMessage: { [unowned self] in showMessage($0, tone: $1) })
    /// Both processes read the launcher subtitles; only the main app writes.
    @ObservationIgnored private(set) lazy var extensionSnapshots = ExtensionSnapshotStore(
        readOnly: ProcessRole.current == .settings)
    @ObservationIgnored private(set) lazy var extensionDeadlines = ExtensionDeadlineScheduler { [weak self] in
        self?.extensionCoordinator.updateCountdowns()
    }
    @ObservationIgnored private(set) lazy var extensionPower: ExtensionPowerScheduler = {
        let power = ExtensionPowerScheduler(
            runningBundleIDs: { [runningApps] in runningApps.runningBundleIDs })
        power.onAutomaticChange = { [weak self] in self?.extensionCoordinator.refreshPowerMenus(for: $0) }
        runningApps.onBundleIDsChange = { [weak power] in power?.reconcile() }
        return power
    }()
    /// Both processes: Settings lists the commands, and only the main app runs them.
    @ObservationIgnored private(set) lazy var extensionCoordinator = ExtensionCoordinator(
        settings: settings, appIndex: appIndex, palette: palette,
        paletteCoordinator: paletteCoordinator, files: extensionFiles, quickLook: windowController.quickLook,
        core: self)

    @ObservationIgnored private lazy var windowController = PaletteWindowController(core: self)
    /// Every pill shares this panel, so a later one replaces the earlier rather than stacking.
    @ObservationIgnored private lazy var pillPresenter = HUDPresenter(
        anchor: .edgeInset(Theme.Size.hudEdgeOffset), dwell: Theme.Duration.messageHUD,
        screen: { [settings] in settings.openOnCursorScreen ? .underCursor : .primary })
    @ObservationIgnored private lazy var messageHUD = MessageHUDController(
        settings: settings, presenter: pillPresenter)
    private(set) var isShowingDialog = false
    /// A link that launched the app can arrive before `start` wires anything; it waits, then runs.
    @ObservationIgnored private var pendingURLs: [URL]? = []
    var isDimmingPaletteForDialog: Bool { isShowingDialog && windowController.isVisible }
    @ObservationIgnored private lazy var dialogs = DialogController(
        settings: settings,
        onPresentationChanged: { [weak self] isPresenting in
            guard let self else { return }
            isShowingDialog = isPresenting
        })
    private let healthTicker = HealthTicker()
    /// Resolved once by AppKit, so it is what this process shows until it relaunches.
    private let launchLocalization = Bundle.main.preferredLocalizations.first
    private var relaunchRequested = false

    private init() {
        let launcherRanking = LauncherRankingStore()
        let settings = AppSettings()
        let chatHistory = ChatHistoryStore(directory: AppPaths.applicationSupport())
        self.launcherRanking = launcherRanking
        self.settings = settings
        calendarStore = CalendarStore(settings: settings, readsEvents: ProcessRole.current == .main)
        chatPresets = ChatPresetStore { settings.aiEnabled }
        self.chatHistory = chatHistory
        supportReminders = SupportReminderStore(settings: settings)
        aiChats = AIChatSurfacesState(history: chatHistory)
        appIndex = AppIndex(ranking: launcherRanking, aliases: aliases)
        let clipboardManager = ClipboardManager(store: clipboardStore, settings: settings)
        self.clipboardManager = clipboardManager
        snippetsStore = SnippetsStore(repository: Self.snippetsRepository(for: settings))
        textInjector = TextInjector(
            clipboardManager: clipboardManager,
            settings: settings)
        let noteSelectionKey = "notesActiveFileName"
        notesStore = NotesStore(
            repository: Self.notesRepository(for: settings),
            loadSelection: {
                UserDefaults.standard.string(forKey: noteSelectionKey).map(NoteID.init(rawValue:))
            },
            saveSelection: { UserDefaults.standard.set($0?.rawValue, forKey: noteSelectionKey) })
    }

    func start(launchedByUser: Bool) {
        Signposts.interval("AppCore.start") {
            NSApp.setActivationPolicy(.accessory)
            dictationAudioDucker.recover()
            load()
            loadHotKeys()
            pinnedEmoji.onPersistenceFailure = { [weak self] in
                self?.showMessage(String(localized: "Couldn't save Emoji & Symbols pins"), tone: .danger)
            }

            clipboardCoordinator.applyEnabled()
            fileSearchCoordinator.applyEnabled()
            windowSwitchCoordinator.applyEnabled()
            menuSearchCoordinator.applyEnabled()
            fileSearchCoordinator.applyPolicy()
            notesCoordinator.applyEnabled()
            aiChatCoordinator.applyEnabled()
            planUsageCoordinator.applyEnabled()
            mcpCoordinator.applyEnabled()
            customQuickActions.onChange = { [weak self] _ in
                self?.quickActionCoordinator.applyCustomQuickActionsPresence()
            }
            quickActionCoordinator.applyEnabled()
            customCommands.onChange = { [weak self] _ in
                self?.customCommandCoordinator.applyCustomCommandsPresence()
            }
            customCommandCoordinator.applyCustomCommandsPresence()
            applyWindowCommandsPresence()
            customWindowSizes.onChange = { [weak self] _ in
                self?.customWindowSizeCoordinator.applyCustomWindowSizesPresence()
            }
            customWindowSizeCoordinator.applyCustomWindowSizesPresence()
            windowLayouts.onChange = { [weak self] _ in
                self?.windowLayoutCoordinator.applyWindowLayoutsPresence()
            }
            windowLayoutCoordinator.applyWindowLayoutsPresence()
            rooms.onChange = { [weak self] _ in self?.roomCoordinator.applyRoomsPresence() }
            roomCoordinator.applyRoomsPresence()
            // A crash can leave windows parked off-screen; they come home before anything else.
            roomCoordinator.recoverParkedWindows()
            quicklinks.onChange = { [weak self] _ in
                self?.quicklinkCoordinator.applyQuicklinksPresence()
            }
            quicklinkCoordinator.applyQuicklinksPresence()
            appleShortcutCoordinator.applyPresence()
            paletteCoordinator.onLauncherShown = { [weak self] in
                self?.appleShortcutCoordinator.refresh()
                self?.extensionCoordinator.refresh()
            }
            paletteCoordinator.onScreenOpening = { [weak self] mode in
                switch mode {
                case .launcher, .calculatorHistory: self?.currencyRates.prepareCache()
                case .extensionStore: self?.extensionCoordinator.refreshStore()
                case .menuSearch: self?.menuSearchCoordinator.load()
                case .switchWindows: self?.windowSwitchCoordinator.load()
                case .rooms, .roomWindows: self?.roomCoordinator.load()
                default: break
                }
            }
            updateCoordinator.applyEnabled()
            calendarCoordinator.applyEnabled()
            if settings.extensionsEnabled { extensionCoordinator.applySettings() }
            extensionClipboard.startCleanup()
            emojiCoordinator.applyEnabled()
            updateChecker.onUpdateAvailable = { [weak self] in self?.updateCoordinator.offer($0) }
            updateCoordinator.applyAutomaticChecking()
            supportReminders.onDue = { [weak self] in self?.supportCoordinator.presentIfDue() }
            supportReminders.start()

            hyperKey.healthTicker = healthTicker
            hotKeys.modifierTapMonitor.healthTicker = healthTicker
            snippetListener.healthTicker = healthTicker

            hotKeys.onTogglePalette = { [weak self] in self?.paletteCoordinator.togglePalette() }
            hotKeys.onDictationPressed = { [weak self] in self?.dictationCoordinator.pressed() }
            hotKeys.onDictationReleased = { [weak self] in self?.dictationCoordinator.released() }
            hotKeys.onDictationCancelled = { [weak self] in self?.dictationCoordinator.cancel() }
            hotKeys.onRunCommand = { [weak self] id in self?.launcherCoordinator.runCommand(id) }
            hotKeys.onRunCustomCommand = { [weak self] id in
                self?.customCommandCoordinator.runCustomCommand(id: id)
            }
            hotKeys.onRunSystemAction = { [weak self] id in
                self?.systemActionCoordinator.runSystemAction(id: id)
            }
            hotKeys.onRunWindowCommand = { [weak self] id in
                self?.windowCommandCoordinator.runWindowCommand(id: id)
            }
            hotKeys.onRunWindowLayout = { [weak self] id in
                self?.windowLayoutCoordinator.runWindowLayout(id: id)
            }
            hotKeys.onEnterRoom = { [weak self] id in self?.roomCoordinator.enterRoom(id: id) }
            hotKeys.onRunCustomWindowSize = { [weak self] id in
                self?.windowCommandCoordinator.runCustomWindowSize(id: id)
            }
            hotKeys.onOpenQuicklink = { [weak self] id in
                self?.quicklinkCoordinator.openQuicklinkFromHotKey(id: id)
            }
            hotKeys.onRunQuickAction = { [weak self] id in
                self?.quickActionCoordinator.run(id: id)
            }
            hotKeys.onRunAppleShortcut = { [weak self] id in
                self?.appleShortcutCoordinator.run(id: id)
            }
            hotKeys.onRunExtensionCommand = { [weak self] id in self?.extensionCoordinator.run(id) }
            hotKeys.onExpandSnippet = { [weak self] id in
                self?.snippetCoordinator.expandSnippetFromHotKey(id: id)
            }
            appIndex.onScan = { [weak self] in
                guard let self else { return }
                hotKeys.removeAppBindings(where: appIndex.isUninstalled)
                // After the first scan, so the file's apps and panes have entries to match.
                if settings.settingsFileEnabled, settingsFile == nil {
                    startSettingsFile(importing: true)
                } else {
                    let issues = settingsBindings.launcher.applyInstalled()
                    if settingsFile != nil { reportSettingsFileIssues(issues) }
                }
                cloudSyncCoordinator.appIndexDidScan()
            }
            hotKeys.allowsAction = { [weak self] in self?.allowsHotKeyAction($0) ?? false }
            SystemActionRunner.onAsyncFailure = { [weak self] id, failure in
                self?.systemActionCoordinator.presentSystemActionFailure(id: id, failure: failure)
            }
            hotKeys.activate()
            trackHotKeyAllowance()
            // After `hotKeys.start`: Secure Input equivalents are built from the loaded bindings.
            hyperKey.onProblem = { [weak self] in self?.showMessage($0, tone: .danger) }
            hyperKey.start()

            snippetsStore.onSnapshot = { [weak self] snapshot in
                guard let self else { return }
                self.snippetCoordinator.applySnippetsLauncherPresence()
                self.snippetListener.update(snapshot.records)
                self.hotKeys.removeSnippetBindings(keeping: snapshot.fileIDs)
            }
            // Off out of the box, so an unused feature costs no load, watcher or tap.
            if settings.snippetsEnabled { snippetCoordinator.startSnippetKeywordListener() }
            // Unconditional: a disabled feature has to take its command rows down with it.
            snippetCoordinator.applySnippetsLauncherPresence()

            observeFeatureSwitches()

            if !OnboardingState.hasOnboarded {
                onboardingCoordinator.showOnboarding()
            } else if launchedByUser {
                paletteCoordinator.showPalette(mode: .launcher)
            }
            reportInstall(updateChecker.takeInstallReport())
        }
        openPendingURLs()
    }

    /// Settings' own process: the main app's state, loaded and kept in step, no engine started.
    func startSettings() {
        guard let link = ProcessLink<SettingsWire.ToMainApp, SettingsWire.ToSettings>.standardIO()
        else { return terminate() }
        load()
        chatPresets.load()
        track({ _ = $0.aiEnabled }, reproject: { $0.chatPresets.load() })
        calendarStore.applyEnabled()
        track({ _ = $0.calendarEnabled }, reproject: { $0.calendarStore.applyEnabled() })
        track({ _ = $0.snippetsEnabled }, reproject: { $0.applySnippetsStoreEnabled() })
        let mainApp = MainAppLink(link: link, mirror: makeSharedStateMirror, core: self)
        self.mainApp = mainApp
        hotKeys.onBindingEdit = { [weak mainApp] action, binding in
            mainApp?.send(.setShortcut(action, binding))
        }
        hotKeys.reloadBindings()
        mainApp.start()
    }

    /// Stops only what Settings' process started for its panes; the main app's engines are its own.
    func prepareSettingsForTermination() {
        calendarStore.stop()
        snippetsStore.stop()
        chatGPTSubscription.stop()
        installedAI.stop()
    }

    /// Both roles: preferences applied and stores loaded; nothing here registers, taps or polls.
    private func load() {
        // Shorten AppKit's ~2–3s tooltip delay; registration domain, so a user default wins.
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 250])
        applyAppearance()
        applyMotion()
        applyIconStyle()
        observeEffectiveAppearance()
        appIndex.start(settings: settings)
        Task { await appIndex.refresh() }
        installedAI.launchSettings = { [aiSettings] in aiSettings.launch(for: $0) }
        chatGPTSubscription.launchSettings = { [aiSettings] in aiSettings.launch(for: .codex) }
        // Before `hotKeys.load` even when off: the prune reads both. docs/features/quicklinks.md
        customQuickActions.load()
        quicklinks.load()
        hotKeys.displayName = { [weak self] action in self?.hotKeyDisplayName(for: action) }
        hotKeys.dictationEnabled = settings.dictationEnabled
        hotKeys.dictationHoldToTalk = settings.dictationMode == .pushToTalk
        KeyShortcut.displayedHyperChord = { [settings] in
            guard settings.hyperKey != .none else { return nil }
            return KeyShortcut.hyperChord(includesShift: settings.hyperKeyIncludesShift)
        }
        if settings.snippetsEnabled { Task { await snippetsStore.start() } }
        observeSharedSettings()
    }

    private func loadHotKeys() {
        hotKeys.load(
            customCommandIDs: Set(customCommands.commands.map(\.id)),
            quicklinkIDs: quicklinks.isAvailable ? Set(quicklinks.quicklinks.map(\.id)) : nil,
            windowLayoutIDs: Set(windowLayouts.layouts.map(\.id)),
            windowRoomIDs: Set(rooms.rooms.map(\.id)),
            customWindowSizeIDs: Set(customWindowSizes.sizes.map(\.id)),
            quickActionIDs: customQuickActions.isAvailable ? Set(customQuickActions.actions.map(\.id)) : nil)
    }

    private func reportInstall(_ report: UpdateCheckStore.InstallReport?) {
        switch report {
        case .installed(let version):
            showMessage(String(localized: "Updated to Tinycast \(version.description)"))
        case .notInstalled(let version):
            showMessage(
                String(
                    localized: """
                        Tinycast \(version.description) could not be installed. \
                        Check for updates to try again.
                        """),
                tone: .danger)
        case nil:
            break
        }
    }

    private func openPendingURLs() {
        let waiting = pendingURLs ?? []
        pendingURLs = nil
        waiting.forEach(handleOpenURL)
    }

    func handleReopen() {
        if settingsCoordinator.focusExisting() { return }
        if aiChatCoordinator.focusExisting() { return }
        if onboardingCoordinator.focusExisting() { return }
        if supportCoordinator.focusExisting() { return }
        if customCommandCoordinator.focusOutputWindow() { return }
        paletteCoordinator.showPalette(mode: .launcher, restoreAnyMode: true)
    }

    func handleOpenURL(_ url: URL) {
        if pendingURLs != nil {
            pendingURLs?.append(url)
            return
        }
        guard deepLinkCoordinator.handles(url) else { return }
        deepLinkCoordinator.open(url)
    }

    func allowsHotKeyAction(_ action: HotKeyAction) -> Bool {
        guard visibility.allowsHotKey(action) else { return false }
        // A disabled feature drops its commands from the launcher; their shortcuts go too.
        switch action {
        case .dictation: return settings.dictationEnabled
        case .command(let id): return appIndex.isCommandEnabled(id)
        case .windowCommand, .customWindowSize, .windowLayout, .windowRoom:
            return settings.windowManagementEnabled
        case .customCommand(let id):
            return settings.customCommandsEnabled && customCommands.command(id: id)?.isEnabled == true
        // Snippets load after `start()`; observing `snippets` re-registers them once they arrive.
        case .snippet(let id):
            return settings.snippetsEnabled && snippetsStore.record(id: id)?.snippet.isEnabled == true
        case .quickAction: return settings.quickActionsEnabled && customQuickActions.isAvailable
        case .quicklink(let id):
            return settings.quicklinksEnabled && quicklinks.quicklink(id: id)?.isEnabled == true
        case .appleShortcut: return settings.appleShortcutsEnabled
        case .extensionCommand(let id): return extensionCoordinator.allowsHotKey(id)
        case .togglePalette, .app, .settingsPane, .systemAction: return true
        }
    }

    /// The store-backed half of the conflict message; `HotKeyManager` names the catalogs itself.
    private func hotKeyDisplayName(for action: HotKeyAction) -> String? {
        switch action {
        case .app(let bundleID):
            return appIndex.apps.first { $0.kind == .application && $0.bundleID == bundleID }?.name
        case .settingsPane(let bundleID):
            return appIndex.apps.first { $0.kind == .systemSettings && $0.bundleID == bundleID }?
                .name
        case .customCommand(let id):
            return customCommands.command(id: id)?.name
        case .quicklink(let id):
            return quicklinks.quicklink(id: id)?.name
        case .quickAction(let id):
            return customQuickActions.action(id: id)?.name
        case .windowLayout(let id):
            return windowLayouts.layout(id: id)?.name
        case .windowRoom(let id):
            return rooms.room(id: id)?.name
        case .customWindowSize(let id):
            return customWindowSizes.size(id: id)?.name
        case .appleShortcut(let id):
            return appleShortcutCoordinator.name(of: id)
        case .extensionCommand(let id):
            return extensionCoordinator.name(of: id)
        case .snippet(let id):
            return snippetsStore.record(id: id)?.snippet.name
        case .togglePalette, .dictation, .command, .systemAction, .windowCommand:
            return nil
        }
    }

    func flushNotesForTermination() async {
        await notesCoordinator.prepareForTermination()
    }

    func stopDictationForTermination() async {
        if settings.dictationEnabled { dictationCoordinator.prepareForTermination() }
        dictationAudioDucker.restoreImmediately()
        await dictationAudioDucker.waitForTransition()
        await dictationModels.stop()
    }

    /// Idempotent: both switches are tracked, and either one flipping re-runs the whole decision.
    func applyClipboardTextSearch() {
        guard settings.clipboardEnabled, settings.clipboardTextSearchEnabled else {
            clipboardStore.onItemsChanged = nil
            clipboardStore.onSearchResultsChanged = nil
            clipboardStore.setTextSearchEnabled(false)
            clipboardTextIndexer?.stop()
            return
        }
        guard clipboardStore.setTextSearchEnabled(true) else {
            showMessage(
                String(localized: "Couldn't enable text recognition for clipboard history."),
                tone: .danger)
            return
        }
        clipboardStore.setTextSearchActive(palette.isVisible)
        // Kept across a disable: the indexer reschedules itself once a cancelled run winds down.
        let indexer =
            clipboardTextIndexer
            ?? ClipboardTextIndexer(store: clipboardStore, canRun: { ClipboardTextIndexer.isSystemIdle })
        clipboardTextIndexer = indexer
        clipboardStore.onItemsChanged = { [weak indexer] in indexer?.schedule() }
        clipboardStore.onSearchResultsChanged = { [weak self] query, previous, current in
            self?.clipboardCoordinator.followSearchResults(query: query, previous: previous, current: current)
        }
        indexer.start()
    }

    func relaunch() {
        guard !relaunchRequested else { return }
        relaunchRequested = true
        terminate()
    }

    /// AppKit's termination loop must start outside a Swift task or dispatch callback.
    func terminate() {
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
    }

    func prepareForTermination() {
        if settings.dictationEnabled { dictationCoordinator.prepareForTermination() }
        settingsFile?.flush()
        cloudSyncCoordinator.flush()
        clipboardTextIndexer?.stop()
        emojiIndex.stop()
        // Caps Lock first: its remap is the one teardown that outlives the process.
        hyperKey.prepareForTermination()
        if settings.extensionsEnabled { extensionCoordinator.installer.stop() }
        extensionPower.stop()
        windowLayoutCoordinator.prepareForTermination()
        roomCoordinator.prepareForTermination()
        inputSourceSwitcher.endSession()
        textInjector.prepareForTermination()
        snippetListener.stop()
        snippetsStore.stop()
        aiChats.reset()
        chatGPTSubscription.stop()
        mcpOAuth.stop()
        mcp.stop()
        installedAI.stop()
        updateCoordinator.installStagedUpdate()
        if relaunchRequested { RelaunchRunner.relaunchAfterExit(Bundle.main.bundleURL) }
    }

    /// Only the tool whose own path or variables changed is checked again; the rest keep running.
    private func applyInstalledLaunches() {
        let revisions = aiSettings.launchRevisions
        let enabled =
            settings.aiEnabled || settings.quickActionsEnabled
            ? aiSettings.enabledInstalledProviders : []
        for kind in InstalledAIKind.allCases where appliedLaunchRevisions[kind] != revisions[kind] {
            guard enabled.contains(kind) else { continue }
            if kind == .codex {
                chatGPTSubscription.stop()
                chatGPTSubscription.refresh()
            } else {
                installedAI.refresh(kind: kind)
            }
        }
        appliedLaunchRevisions = revisions
    }

    @discardableResult
    func applyInstalledAILifecycle() -> Task<Void, Never> {
        let enabledKinds =
            settings.aiEnabled || settings.quickActionsEnabled
            ? aiSettings.enabledInstalledProviders : []
        var tasks: [Task<Void, Never>] = []
        if enabledKinds.contains(.codex) {
            tasks.append(
                chatGPTSubscription.phase == .idle
                    ? chatGPTSubscription.refresh()
                    : chatGPTSubscription.currentRefreshTask())
        } else {
            chatGPTSubscription.stop()
        }
        tasks.append(installedAI.ensure(enabledKinds: enabledKinds))
        return Task { for task in tasks { await task.value } }
    }

    /// Permissive guardrails: the text transformed is the reader's own, which `.default` refuses.
    func quickActionProvider(for action: QuickAction) throws -> any AIProvider {
        quickActionSettings.repairModel(
            against: aiSettings.connections, fallback: aiSettings.defaultModel)
        guard let selection = quickActionSettings.model(for: action) ?? aiSettings.defaultModel
        else {
            throw AIProviderError.unavailable(
                String(localized: "Choose a model in Settings \u{2192} Quick Actions."))
        }
        return try AIProviderFactory.make(
            selection: selection, settings: aiSettings, subscription: chatGPTSubscription,
            installedAI: installedAI,
            guardrails: .permissiveContentTransformations)
    }

    // MARK: - Feature switches

    /// Both roles: what a shown surface or a recorder's conflict check reads.
    private func observeSharedSettings() {
        track({ _ = $0.appearance }, reproject: { $0.applyAppearance() })
        track({ _ = $0.animationsEnabled }, reproject: { $0.applyMotion() })
        track({ _ = $0.iconStyle }, reproject: { $0.applyIconStyle() })
        track(
            {
                _ = $0.dictationEnabled
                _ = $0.dictationMode
            },
            reproject: {
                $0.hotKeys.dictationHoldToTalk = $0.settings.dictationMode == .pushToTalk
                $0.hotKeys.dictationEnabled = $0.settings.dictationEnabled
            })
        track({ _ = $0.snippetsFolder }, reproject: { $0.applySnippetsFolder() })
    }

    private func observeFeatureSwitches() {
        track(
            { _ = $0.automaticallyCheckForUpdates },
            reproject: { $0.updateCoordinator.applyAutomaticChecking() })
        track({ _ = $0.iCloudSyncEnabled }, reproject: { $0.cloudSyncCoordinator.applyEnabled() })
        track(
            {
                _ = $0.windowManagementEnabled
                _ = $0.windowManagementShowInLauncher
            },
            reproject: {
                $0.applyWindowCommandsPresence()
                $0.customWindowSizeCoordinator.applyCustomWindowSizesPresence()
            })
        track(
            {
                _ = $0.windowManagementEnabled
                _ = $0.windowLayoutsShowInLauncher
            }, reproject: { $0.windowLayoutCoordinator.applyWindowLayoutsPresence() })
        track(
            {
                _ = $0.windowManagementEnabled
                _ = $0.windowRoomsShowInLauncher
            }, reproject: { $0.roomCoordinator.applyEnabled() })
        track(
            {
                _ = $0.customCommandsEnabled
                _ = $0.customCommandsShowInLauncher
            }, reproject: { $0.customCommandCoordinator.applyCustomCommandsPresence() })
        track(
            {
                _ = $0.quicklinksEnabled
                _ = $0.quicklinksShowInLauncher
            }, reproject: { $0.quicklinkCoordinator.applyQuicklinksPresence() })
        track(
            { _ = $0.appleShortcutsEnabled },
            reproject: { $0.appleShortcutCoordinator.applyPresence() })
        track(
            { _ = $0.clipboardEnabled }, reproject: { $0.clipboardCoordinator.applyEnabled() })
        track(
            { _ = $0.clipboardTextSearchEnabled }, reproject: { $0.applyClipboardTextSearch() })
        track({ _ = $0.emojiEnabled }, reproject: { $0.emojiCoordinator.applyEnabled() })
        track({ _ = $0.fileSearchEnabled }, reproject: { $0.fileSearchCoordinator.applyEnabled() })
        track(
            { _ = $0.fileSearchShowInLauncher },
            reproject: { $0.fileSearchCoordinator.applyLauncherFiles() })
        // Two features, one switch: each coordinator gates only its own command and mode.
        track(
            { _ = $0.navigationEnabled },
            reproject: {
                $0.windowSwitchCoordinator.applyEnabled()
                $0.menuSearchCoordinator.applyEnabled()
            })
        track({ _ = $0.notesEnabled }, reproject: { $0.notesCoordinator.applyEnabled() })
        track(
            { _ = $0.notesShowsInMenuBar }, reproject: { $0.notesCoordinator.applyMenuBarItem() })
        track({ _ = $0.aiEnabled }, reproject: { $0.aiChatCoordinator.applyEnabled() })
        track({ _ = $0.aiEnabled }, reproject: { $0.planUsageCoordinator.applyEnabled() })
        track({ _ = $0.widgetLayout }) { core in
            core.extensionCoordinator.applyWidgets()
            core.widgets.layoutChanged()
            core.planUsageCoordinator.applyEnabled()
        }
        track(
            aiSettings, { _ = $0.usageMenuBarEnabled },
            reproject: { $0.planUsageCoordinator.applyEnabled() })
        track(
            { _ = $0.dictationIdleRelease },
            reproject: {
                $0.dictationModels.setIdleRelease($0.settings.dictationIdleRelease)
            })
        track(
            {
                _ = $0.aiEnabled
                _ = $0.mcpEnabled
            }, reproject: { $0.mcpCoordinator.applyEnabled() })
        track(
            { _ = $0.quickActionsEnabled },
            reproject: { $0.quickActionCoordinator.applyEnabled() })
        track({ _ = $0.calendarEnabled }, reproject: { $0.calendarCoordinator.applyEnabled() })
        track(
            {
                _ = $0.calendarShowInLauncher
                _ = $0.calendarLauncherLimit
            }, reproject: { $0.calendarCoordinator.publishEntries() })
        track({ _ = $0.calendarSpan }, reproject: { $0.calendarStore.reload() })
        track(
            {
                _ = $0.autoJoinMeetings
                _ = $0.menuBarEvents
                _ = $0.calendarMenuBarDisplay
                _ = $0.menuBarLinkedEventsOnly
                _ = $0.hideCurrentEvent
            }, reproject: { $0.calendarCoordinator.applyClock() })
        track(
            {
                _ = $0.fileSearchScopes
                _ = $0.fileSearchIncludesHiddenFiles
                _ = $0.fileSearchIgnorePatterns
                _ = $0.fileSearchRemovedDefaultPatterns
            }, reproject: { $0.fileSearchCoordinator.applyPolicy() })
        track({ _ = $0.snippetsEnabled }, reproject: { $0.snippetCoordinator.applySnippetsEnabled() })
        // Not a feature switch, but the same re-projection: a combo has the chord's ⇧ bit baked in.
        track({ _ = $0.hyperKeyIncludesShift }, reproject: { $0.applyHyperChord() })
        track(
            { _ = $0.snippetsShowInLauncher },
            reproject: { $0.snippetCoordinator.applySnippetsLauncherPresence() })
        track({ _ = $0.language }, reproject: { $0.offerLanguageRelaunch() })
        track({ _ = $0.interfaceSize }, reproject: { $0.windowController.applyInterfaceSize() })
        // Settings panes did these on change; settings.json can change them with no pane open.
        track(
            { _ = $0.clipboardRetention },
            reproject: { $0.clipboardCoordinator.applyRetention($0.settings.clipboardRetention) })
        track(aiSettings, { _ = $0.retention }, reproject: { $0.aiChatCoordinator.applyRetention() })
        track(aiSettings, { _ = $0.launchRevisions }, reproject: { $0.applyInstalledLaunches() })
        // Settings' process flips these, so the tools they start must follow here, not in a pane.
        track(
            {
                _ = $0.aiEnabled
                _ = $0.quickActionsEnabled
            }, reproject: { _ = $0.applyInstalledAILifecycle() })
        track(
            aiSettings, { _ = $0.enabledInstalledProviders },
            reproject: { _ = $0.applyInstalledAILifecycle() })
        track({ _ = $0.notesFolder }, reproject: { $0.applyNotesFolder() })
        track(
            extensionCoordinator, { _ = $0.listingKey },
            reproject: { $0.extensionCoordinator.applySettings() })
        track(
            { _ = $0.automaticallyUpdateExtensions },
            reproject: { $0.extensionCoordinator.applyUpdatePolicy() })
        track(
            installedExtensions, { _ = $0.records },
            reproject: { $0.extensionCoordinator.applyBackground() })
        track(
            extensionCoordinator, { _ = $0.bundles },
            reproject: { $0.extensionCoordinator.applyBackground() })
        trackChatRoute()
    }

    func openExtensionPreferences(_ id: String) {
        let page = extensionCoordinator.bundles[id]?.manifest.preferencesPage
        openExtensionSettings(page ?? ExtensionPage(id: id))
    }

    func openExtensionSettings(_ page: ExtensionPage) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        settingsCoordinator.showSettings(tab: .extensions, revealing: .installed(page))
    }

    /// `.system` resolves to `nil`, so AppKit follows macOS with nothing polling.
    private func applyAppearance() {
        NSApp.appearance = settings.appearance.nsAppearance
    }

    /// A built panel keeps the behaviour it was made with, so the live ones are re-pointed.
    private func applyMotion() {
        Motion.isEnabled = settings.animationsEnabled
        for case let panel as any AnimatedPanel in NSApp.windows {
            panel.followMotion()
        }
    }

    private func applyIconStyle() {
        IconCache.style.tilesFollowSystem = settings.iconStyle == .system
    }

    private var isLanguagePending: Bool { settings.language.rawValue != launchLocalization }

    private func offerLanguageRelaunch() {
        guard isLanguagePending else { return }
        Task {
            guard
                await confirm(
                    title: String(localized: "Relaunch Tinycast?"),
                    message: String(localized: "The new language applies after Tinycast relaunches."),
                    symbol: "globe", confirmTitle: String(localized: "Relaunch"), tone: .neutral,
                    confirmRole: .standard, dismissTitle: String(localized: "Later")),
                isLanguagePending
            else { return }
            relaunch()
        }
    }

    /// IconCache is told here, not from `applyAppearance()`, which never fires under `.system`.
    private func observeEffectiveAppearance() {
        // Synchronous on main, so no row can cache a tile under the outgoing appearance's key.
        appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.initial]) { app, _ in
            MainActor.assumeIsolated { IconCache.setDarkSurface(app.effectiveAppearance.isDark) }
        }
    }

    private func track(
        _ reads: @escaping @Sendable @MainActor (AppSettings) -> Void,
        reproject: @escaping @Sendable @MainActor (AppCore) -> Void
    ) {
        track(settings, reads, reproject: reproject)
    }

    /// Fires synchronously on main before the write lands, so the task re-arms and re-reads.
    private func track<Store: AnyObject & Sendable>(
        _ store: Store,
        _ reads: @escaping @Sendable @MainActor (Store) -> Void,
        reproject: @escaping @Sendable @MainActor (AppCore) -> Void
    ) {
        withObservationTracking {
            reads(store)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.track(store, reads, reproject: reproject)
                reproject(self)
            }
        }
    }

    /// Re-arms on whatever `allowsHotKeyAction` read: feature switches, visibility, dictation.
    private func trackHotKeyAllowance() {
        withObservationTracking {
            hotKeys.applyAllowance()
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackHotKeyAllowance() }
        }
    }

    /// A chat route that runs its own MCP client decides which servers Tinycast runs itself.
    private func trackChatRoute() {
        let runsOwnTools = withObservationTracking {
            aiChatCoordinator.everyChatRunsItsOwnTools
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackChatRoute() }
        }
        // Re-read on every streaming flush, so only a changed verdict reaches the servers.
        defer { chatsRunTheirOwnTools = runsOwnTools }
        guard let previous = chatsRunTheirOwnTools, previous != runsOwnTools else { return }
        mcpCoordinator.applyEnabled()
    }

    /// Without a Hyper key the chord means nothing, so a literal ⌃⌥⌘ combo is left as recorded.
    private func applyHyperChord() {
        guard settings.hyperKey != .none else { return }
        hotKeys.retargetHyperBindings(includesShift: settings.hyperKeyIncludesShift)
    }

    /// Settings lists snippets but never expands them, so it runs the store without the listener.
    private func applySnippetsStoreEnabled() {
        if settings.snippetsEnabled {
            Task { await snippetsStore.start() }
        } else {
            snippetsStore.stop()
        }
    }

    private func applySnippetsFolder() {
        let repository = Self.snippetsRepository(for: settings)
        Task { await snippetsStore.relocate(to: repository) }
    }

    private func applyNotesFolder() {
        let repository = Self.notesRepository(for: settings)
        Task { await notesStore.relocate(to: repository) }
    }

    private static func snippetsRepository(for settings: AppSettings) -> SnippetRepository {
        SnippetRepository(
            snippetsDirectory: AppPaths.contentFolder(settings.snippetsFolder, named: "Snippets"))
    }

    private static func notesRepository(for settings: AppSettings) -> NotesRepository {
        NotesRepository(notesDirectory: AppPaths.contentFolder(settings.notesFolder, named: "Notes"))
    }

    private func applyWindowCommandsPresence() {
        let visible = settings.windowManagementEnabled && settings.windowManagementShowInLauncher
        appIndex.setWindowCommandsVisible(visible)
    }

    // MARK: - Settings file

    /// Mirrors settings into settings.json from now on; `importing` applies the file's own first.
    func startSettingsFile(importing: Bool) {
        guard settingsFile == nil else { return }
        let file = SettingsFileRepository(
            fileURL: AppPaths.settingsFile(), bindings: settingsBindings.bindings,
            commit: settingsBindings.commit)
        file.onIssues = { [weak self] issues in self?.reportSettingsFileIssues(issues) }
        settingsFile = file
        settings.settingsFileEnabled = true
        file.start(importing: importing)
    }

    /// Stops the mirror; the file stays on disk as last written.
    func stopSettingsFile() {
        settingsFile?.flush()
        settingsFile = nil
        settings.settingsFileEnabled = false
    }

    private func makeSettingsBindings() -> SettingsBindingSet {
        let shortcuts = HotKeySettingsFile(hotKeys: hotKeys)
        let launcher = LauncherSettingsFile(
            installedEntries: { [appIndex] in appIndex.apps }, aliases: aliases, visibility: visibility,
            shortcuts: shortcuts)
        let bindings = SettingsFileSchema.bindings(
            settings: settings, ai: aiSettings, quickActions: quickActionSettings,
            shortcuts: shortcuts, launcher: launcher,
            windowManagement: WindowManagementSettingsFile(
                sizes: customWindowSizes, layouts: windowLayouts, rooms: rooms, aliases: aliases,
                shortcuts: shortcuts))
        return SettingsBindingSet(bindings: bindings, commit: shortcuts.commit, launcher: launcher)
    }

    private func reportSettingsFileIssues(_ issues: [SettingsFileIssue]) {
        guard let summary = SettingsFileIssue.summary(issues) else { return }
        showMessage(summary, tone: .danger)
    }

    // MARK: - Interruption

    var currentActivity: UpdateActivity {
        UpdateActivity(
            isExpandingSnippet: textInjector.isDelivering,

            isUninstalling: uninstall.isTrashing,
            isRecordingHotKey: hotKeys.recordingAction != nil,
            isShowingDialog: isShowingDialog,
            isPaletteVisible: paletteCoordinator.isVisible)
    }

    var canInterruptUser: Bool { UpdateReadiness.evaluate(currentActivity) == nil }

    // MARK: - Dialogs, routed here so `dialogs` stays the single owner

    func showNotice(title: String, message: String, symbol: String, tone: DialogTone) async {
        await dialogs.notice(title: title, message: message, symbol: symbol, tone: tone)
    }

    /// `tone` styles the glyph, `confirmRole` the button; separate on purpose.
    func confirm(
        title: String, message: String?, symbol: String?, confirmTitle: String,
        tone: DialogTone = .danger, confirmRole: DialogAction.Role = .destructive,
        dismissTitle: String = String(localized: "Cancel")
    ) async -> Bool {
        await dialogs.confirm(
            title: title, message: message, symbol: symbol, tone: tone, confirmTitle: confirmTitle,
            confirmRole: confirmRole, dismissTitle: dismissTitle)
    }

    /// A question with more than two answers; the returned index is into `options`.
    func choose(
        title: String, message: String?, symbol: String?, options: [DialogAction],
        defaultIndex: Int, tone: DialogTone = .neutral
    ) async -> Int {
        await dialogs.choose(
            title: title, message: message, symbol: symbol, tone: tone, options: options,
            defaultIndex: defaultIndex)
    }

    /// A failure with one usable second option; `true` when the user takes it.
    func reportFailure(
        title: String, message: String, symbol: String, recovery: String?
    ) async
        -> Bool
    {
        await dialogs.reportFailure(
            title: title, message: message, symbol: symbol, recovery: recovery)
    }

    /// The transient success/info pill, so `messageHUD` stays single-owned alongside `dialogs`.
    func showMessage(_ message: String, tone: DialogTone = .success) {
        messageHUD.show(message: message, tone: tone)
    }

    /// The same pill with a spinner, for work the reader started and cannot otherwise see running.
    func showProgress(_ message: String, onCancel: (() -> Void)? = nil) {
        messageHUD.showProgress(message: message, onCancel: onCancel)
    }

    func hideProgress() {
        messageHUD.dismiss()
    }

    func pickVolume(current: Float32) async -> Float32? {
        await dialogs.pickVolume(current: current)
    }

    func fillSnippetArguments(
        snippetName: String, arguments: [SnippetTemplateEngine.MissingArgument]
    ) async -> [String: String]? {
        await dialogs.fillSnippetArguments(snippetName: snippetName, arguments: arguments)
    }

    func editClipboardText(_ text: String) async -> String? {
        await dialogs.editClipboardText(text)
    }
}
