import AppKit

struct AppEntry: Identifiable, Hashable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case application
        case systemSettings
        case command
        case quickAction
        case customCommand
        case snippet
        case systemAction
        case windowCommand
        case windowLayout
        case windowRoom
        case quicklink
        case appleShortcut
        case extensionCommand
        case meeting

        var descriptor: KindDescriptor {
            switch self {
            case .application:
                return KindDescriptor(
                    label: "Application", sectionTitle: "Applications",
                    openVerb: "Open Application", canHideFromSearch: true,
                    canRevealInFinder: true, canDragOut: true, isSymbolIcon: false, rankPriority: 4)
            case .systemSettings:
                return KindDescriptor(
                    label: "System Setting", sectionTitle: "System Settings",
                    openVerb: "Open System Setting", canHideFromSearch: true,
                    canRevealInFinder: true, canDragOut: false, isSymbolIcon: false, rankPriority: 1)
            case .command:
                return KindDescriptor(
                    label: "Command", sectionTitle: "Commands",
                    openVerb: "Run Command", canHideFromSearch: true,
                    canRevealInFinder: false, canDragOut: false, isSymbolIcon: true, rankPriority: 3)
            case .quickAction:
                return KindDescriptor(
                    label: "Quick Action", sectionTitle: "Quick Actions",
                    openVerb: "Run Quick Action", canHideFromSearch: true,
                    canRevealInFinder: false, canDragOut: false, isSymbolIcon: true, rankPriority: 3)
            case .customCommand:
                return KindDescriptor(
                    label: "Custom Command", sectionTitle: "Custom Commands",
                    openVerb: "Run Custom Command", canHideFromSearch: false,
                    canRevealInFinder: false, canDragOut: false, isSymbolIcon: true, rankPriority: 3)
            case .snippet:
                return KindDescriptor(
                    label: "Snippet", sectionTitle: "Snippets",
                    openVerb: "Paste Snippet", canHideFromSearch: false,
                    canRevealInFinder: true, canDragOut: false, isSymbolIcon: true, rankPriority: 3)
            case .systemAction:
                return KindDescriptor(
                    label: "System Action", sectionTitle: "System Actions",
                    openVerb: "Run System Action", canHideFromSearch: true,
                    canRevealInFinder: false, canDragOut: false, isSymbolIcon: true, rankPriority: 3)
            case .windowCommand:
                return KindDescriptor(
                    label: "Window Command", sectionTitle: "Window Management",
                    openVerb: "Move Window", canHideFromSearch: true,
                    canRevealInFinder: false, canDragOut: false, isSymbolIcon: true, rankPriority: 3)
            case .windowLayout:
                return KindDescriptor(
                    label: "Window Layout", sectionTitle: "Window Layouts",
                    openVerb: "Arrange Windows", canHideFromSearch: true,
                    canRevealInFinder: false, canDragOut: false, isSymbolIcon: true, rankPriority: 3)
            case .windowRoom:
                return KindDescriptor(
                    label: "Room", sectionTitle: "Rooms", openVerb: "Enter Room",
                    canHideFromSearch: true, canRevealInFinder: false, canDragOut: false,
                    isSymbolIcon: true, rankPriority: 3)
            case .quicklink:
                return KindDescriptor(
                    label: "Quicklink", sectionTitle: "Quicklinks",
                    openVerb: "Open Quicklink", canHideFromSearch: false,
                    canRevealInFinder: false, canDragOut: false, isSymbolIcon: true, rankPriority: 2)
            case .appleShortcut:
                // File-backed so every row draws the Shortcuts app's own icon.
                return KindDescriptor(
                    label: "Apple Shortcut", sectionTitle: "Apple Shortcuts",
                    openVerb: "Run Shortcut", canHideFromSearch: true,
                    canRevealInFinder: false, canDragOut: false, isSymbolIcon: false, rankPriority: 3)
            case .extensionCommand:
                // The label is per-entry, the owning extension's title; this is the fallback.
                return KindDescriptor(
                    label: "Extension", sectionTitle: "Extensions",
                    openVerb: "Run Command", canHideFromSearch: true,
                    canRevealInFinder: false, canDragOut: false, isSymbolIcon: true, rankPriority: 3)
            case .meeting:
                return KindDescriptor(
                    label: "Meeting", sectionTitle: "Meetings",
                    openVerb: "Join Meeting", canHideFromSearch: false,
                    canRevealInFinder: false, canDragOut: false, isSymbolIcon: true, rankPriority: 1)
            }
        }
    }

    /// Fixed per kind: a new `Kind` case fails to build until it names every field.
    struct KindDescriptor: Sendable {
        let label: LocalizedStringResource
        let sectionTitle: LocalizedStringResource
        let openVerb: LocalizedStringResource
        /// Only where Settings lists a per-item checkbox to put it back: a hide is never one-way.
        let canHideFromSearch: Bool
        let canRevealInFinder: Bool
        /// Only an application: a pane or a shortcut dropped on another app opens nothing there.
        let canDragOut: Bool
        let isSymbolIcon: Bool
        /// Breaks a full tie, apps first.
        let rankPriority: Int
    }

    let id: String  // file path (or "command:…" id) — always unique
    let name: String  // clean display name, never includes ".app"
    let url: URL
    let bundleID: String?
    let kind: Kind
    var primaryInstallationID: String?
    /// Set when a feature pane, not this entry's category pane, lists its controls and gates it.
    var settingsOwner: SettingsTab?
    /// Secondary label beside the name, for an entry whose name alone can't say what it acts on.
    var subtitle: String?
    /// Background-refresh dot for a scheduled extension command; nil everywhere else.
    var backgroundRefresh: ExtensionRefreshState?
    /// Ranked like the name: a translation, a rename, `CFBundleAlternateNames`.
    var alternateTitles: [String] = []
    /// Per-item symbol, for the one kind whose glyph is the user's choice. Nil elsewhere.
    var symbolName: String?
    /// Found by, never ranked by: a declared name, an extension's keywords.
    var keywords: [String] = []
    /// Moves when the bundle's icon changes on disk, retiring the cached bitmap. Applications only.
    var iconStamp: Int = 0
    /// Set by the feature that produced the entry when its glyph isn't derivable from `kind`.
    var iconOverride: EntryIcon?
    /// What this entry comes from — an extension's title. Labels the row; ranks as a subtitle.
    var ownerName: String?
    /// When it landed on disk, so a fresh install can be suggested before its first open.
    var installedAt: Date?
    var search = SearchProfile.unnamed

    /// Stable identity for learned ranking, favorites, and other per-entry preferences.
    var preferenceKey: String { bundleID ?? id }

    var isPrimaryInstallation: Bool { primaryInstallationID == nil || primaryInstallationID == id }

    var naming: EntryNaming.Sources {
        var sources = EntryNaming.Sources(name: name)
        sources.alternateTitles = alternateTitles
        // The subtitle a row prints wins; the owner it replaced still finds the entry.
        sources.subtitle = subtitle ?? ownerName
        sources.keywords = keywords + (subtitle == nil ? [] : [ownerName].compactMap { $0 })
        return sources
    }

    /// Built once per index change, never per keystroke; only `AppIndex.named` calls it.
    mutating func buildSearchProfile() { search = EntryNaming.profile(for: naming) }

    mutating func addAlternateTitle(_ candidate: String) {
        let existing = [name] + alternateTitles
        guard !candidate.isEmpty,
            !existing.contains(where: {
                FuzzyMatch.normalized($0) == FuzzyMatch.normalized(candidate)
            })
        else { return }
        alternateTitles.append(candidate)
    }

    var kindLabel: String { ownerName ?? kind.descriptor.label.resolved() }

    var hotKeyAction: HotKeyAction? {
        switch kind {
        case .application:
            return bundleID.map { .app(bundleID: $0) }
        case .systemSettings:
            return bundleID.map { .settingsPane(bundleID: $0) }
        case .command, .quickAction, .customCommand, .systemAction, .windowCommand, .windowLayout,
            .windowRoom, .quicklink, .appleShortcut, .snippet:
            return HotKeyAction(entryID: id)
        case .extensionCommand, .meeting:
            return nil
        }
    }

    /// Synthetic entries have no file to reveal; a destination is its record's own action.
    var canRevealInFinder: Bool { kind.descriptor.canRevealInFinder }

    var canHideFromSearch: Bool { kind.descriptor.canHideFromSearch }

    var canDragOut: Bool { kind.descriptor.canDragOut }

    /// What this row draws, and the only thing any icon path needs to ask.
    var iconSource: EntryIcon { iconOverride ?? defaultIcon }

    private var defaultIcon: EntryIcon {
        guard kind.descriptor.isSymbolIcon else { return .file(stamp: iconStamp) }
        switch kind {
        case .command:
            guard let command = CommandCatalog.command(for: self) else { return .symbol("questionmark") }
            return .tile(symbol: command.sfSymbol, tint: command.tint)
        case .quickAction:
            guard let command = CommandCatalog.command(for: self) else {
                return .tile(
                    symbol: symbolName ?? CustomQuickAction.sfSymbol, tint: SettingsTab.quickActions.tint)
            }
            return .tile(symbol: command.sfSymbol, tint: command.tint)
        case .systemAction:
            guard let action = SystemActionCatalog.action(forEntryID: id) else {
                return .symbol("questionmark")
            }
            return .tile(symbol: action.sfSymbol, tint: action.tint)
        case .windowCommand:
            let symbol =
                WindowCommandCatalog.command(forEntryID: id)?.sfSymbol ?? CustomWindowSize.sfSymbol
            return .tile(symbol: symbol, tint: SettingsTab.windowManagement.tint)
        case .windowLayout:
            return .tile(
                symbol: symbolName ?? WindowLayout.sfSymbol, tint: SettingsTab.windowManagement.tint)
        case .windowRoom: return .tile(symbol: Room.sfSymbol, tint: SettingsTab.windowManagement.tint)
        case .quicklink:
            return .tile(symbol: symbolName ?? Quicklink.sfSymbol, tint: SettingsTab.quicklinks.tint)
        case .snippet: return .tile(symbol: "text.quote", tint: SettingsTab.snippets.tint)
        case .customCommand:
            return .tile(symbol: symbolName ?? CustomCommand.sfSymbol, tint: SettingsTab.commands.tint)
        case .meeting: return .tile(symbol: symbolName ?? "video.fill", tint: SettingsTab.calendar.tint)
        case .application, .systemSettings, .appleShortcut, .extensionCommand:
            return .symbol(symbolName ?? "questionmark")
        }
    }

    /// Main-actor because it subscribes the calling view; every caller is a `body`.
    @MainActor var icon: NSImage {
        IconCache.observeStyle()
        return IconCache.icon(for: iconSource, fileURL: url)
    }

    /// Icon identity for a row's async load: re-skinning changes the glyph while `id` stays put.
    var iconKey: String { "\(id)|\(iconSource)" }
}

extension AppEntry {
    init(_ layout: WindowLayout) {
        self.init(
            id: layout.entryID, name: layout.name,
            url: URL(string: "tinycast://window-layout/" + layout.id.uuidString)!,
            bundleID: nil, kind: .windowLayout, symbolName: layout.iconSymbol)
    }

    init(_ room: Room) {
        self.init(
            id: room.entryID, name: room.name,
            url: URL(string: "tinycast://window-room/" + room.id.uuidString)!,
            bundleID: nil, kind: .windowRoom)
    }

    init(_ command: WindowCommand) {
        self.init(
            id: command.entryID, name: command.name,
            url: URL(string: "tinycast://window-command/" + command.id.rawValue)!,
            bundleID: nil, kind: .windowCommand, alternateTitles: [command.englishName])
    }

    /// A custom size shares the window commands' kind and section, as custom Quick Actions do.
    init(_ size: CustomWindowSize) {
        self.init(
            id: size.entryID, name: size.name,
            url: URL(string: "tinycast://window-size/" + size.id.uuidString)!,
            bundleID: nil, kind: .windowCommand)
    }

    init(_ action: CustomQuickAction) {
        self.init(
            id: action.entryID, name: action.name,
            url: URL(string: "tinycast://quick-action/" + action.id.uuidString)!,
            bundleID: nil, kind: .quickAction, symbolName: action.iconSymbol)
    }

    init(_ command: CustomCommand) {
        self.init(
            id: command.entryID, name: command.name,
            url: URL(string: "tinycast://custom-command/" + command.id.uuidString)!,
            bundleID: nil, kind: .customCommand, symbolName: command.iconSymbol)
    }

    init(_ quicklink: Quicklink) {
        self.init(
            id: quicklink.entryID, name: quicklink.name,
            url: URL(string: "tinycast://quicklink/" + quicklink.id.uuidString)!,
            bundleID: nil, kind: .quicklink,
            symbolName: quicklink.iconSymbol
                ?? QuicklinkDestination.detect(quicklink.link)?.defaultSymbol)
    }

    /// No bundle id: that would key every shortcut's alias and ranking to the Shortcuts app.
    init(_ shortcut: AppleShortcut, applicationURL: URL) {
        self.init(
            id: shortcut.entryID, name: shortcut.name, url: applicationURL, bundleID: nil,
            kind: .appleShortcut)
    }
}

extension AppEntry.Kind {
    private static let byCategoryName: [String: AppEntry.Kind] = {
        func table(_ names: (AppEntry.Kind) -> [String]) -> [String: AppEntry.Kind] {
            allCases.reduce(into: [:]) { table, kind in
                for name in names(kind) { table[FuzzyMatch.normalized(name)] = kind }
            }
        }
        // English wins a clash, so a translation never takes a word English already answers.
        return table(\.localizedCategoryNames).merging(table(\.englishCategoryNames)) { $1 }
    }()

    private static let categoryNames = allCases.map { kind in
        let english = kind.englishCategoryNames
        let names = english + kind.localizedCategoryNames.filter { !english.contains($0) }
        return (kind, names.map(FuzzyMatch.Candidate.init))
    }

    private var englishCategoryNames: [String] { [descriptor.sectionTitle.key, descriptor.label.key] }

    private var localizedCategoryNames: [String] {
        [descriptor.sectionTitle, descriptor.label].map { $0.resolved() }
    }

    static func named(by query: LauncherOrder.CategoryQuery) -> AppEntry.Kind? {
        byCategoryName[query.name]
    }

    static func matching(by query: LauncherOrder.CategoryQuery) -> Set<AppEntry.Kind> {
        if let kind = named(by: query) { return [kind] }
        return Set(
            categoryNames.compactMap { kind, names in
                names.contains(where: query.matches) ? kind : nil
            })
    }
}

@MainActor
@Observable
final class AppIndex {
    private(set) var apps: [AppEntry] = []
    private var searchEntries: [AppEntry] = []

    private var snippetEntries: [AppEntry] = []

    /// The launcher's rows in order, with the size of each leading section at their head.
    struct Results: Equatable {
        var entries: [AppEntry] = []
        var favoriteCount = 0
        var meetingCount = 0
        var suggestionCount = 0
        var matchCount = 0
    }

    private struct MatchKey: Equatable {
        let query: String
        let limit: Int
        let entriesRevision: Int
        let rankingRevision: Int
        let aliasRevision: Int
        let sensitivity: SearchSensitivity
    }

    private struct ResultsKey: Equatable {
        let match: MatchKey
        let visibilityRevision: Int
        let favoritesRevision: Int
        let hotKeysRevision: Int
        let showsSuggestions: Bool
        /// Suggestions and usage order age with the clock, which no revision tracks.
        let minute: Int
    }

    /// Repeated renders for the same query reuse the ranking instead of re-matching every frame.
    @ObservationIgnored private var matchMemo = Memo<MatchKey, Results>()
    @ObservationIgnored private var resultsMemo = Memo<ResultsKey, Results>()
    private var entriesRevision = 0

    private static let systemActionEntries: [AppEntry] = SystemActionCatalog.all
        .map { command in
            AppEntry(
                id: command.entryID, name: command.name,
                url: URL(string: "tinycast://system-action/" + command.id.rawValue)!,
                bundleID: nil, kind: .systemAction, alternateTitles: [command.englishName])
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

    private static let allWindowCommandEntries: [AppEntry] = WindowCommandCatalog.all
        .map(AppEntry.init)
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

    private var discoveredEntries: [AppEntry] = []
    private var customCommandEntries: [AppEntry] = []
    private var windowCommandEntries: [AppEntry] = []
    private var customWindowSizeEntries: [AppEntry] = []
    private var windowLayoutEntries: [AppEntry] = []
    private var windowRoomEntries: [AppEntry] = []
    private var quicklinkEntries: [AppEntry] = []
    private var appleShortcutEntries: [AppEntry] = []
    private var customQuickActionEntries: [AppEntry] = []
    private var extensionEntries: [AppEntry] = []
    private var meetingEntries: [AppEntry] = []
    /// The catalog's commands a disabled feature hides; the Commands slice is recomputed from it.
    private(set) var hiddenCommands: Set<CommandID> = []
    /// Kept out of launcher search by a "Show in launcher" switch, yet still runnable by shortcut.
    private(set) var unlistedCommands: Set<CommandID> = []
    private var nameCache = BundleNameCache()
    private var paneCache: SettingsPaneScanner.Cache?
    private var isRefreshing = false
    /// Set when a refresh lands mid-scan, so a scope edit is never silently dropped.
    private var refreshPending = false
    private let ranking: LauncherRankingStore
    private let aliases: AliasStore
    private let systemLanguages: () -> [String]
    private var settings: AppSettings?
    /// Fires after every scan, even unchanged: LaunchServices can trail a deletion by seconds.
    @ObservationIgnored var onScan: (() -> Void)?

    init(
        ranking: LauncherRankingStore, aliases: AliasStore,
        systemLanguages: @escaping () -> [String] = { SystemLanguages.preferred }
    ) {
        self.ranking = ranking
        self.aliases = aliases
        self.systemLanguages = systemLanguages
    }

    private var commandEntries: [AppEntry] {
        visibleCatalogEntries.filter { $0.kind == .command }
    }

    private var quickActionEntries: [AppEntry] {
        visibleCatalogEntries.filter { $0.kind == .quickAction } + customQuickActionEntries
    }

    private var visibleCatalogEntries: [AppEntry] {
        CommandCatalog.all.filter {
            guard let command = CommandCatalog.command(for: $0) else { return true }
            return !hiddenCommands.contains(command) && !unlistedCommands.contains(command)
        }
    }

    func isCommandEnabled(_ command: CommandID) -> Bool {
        !hiddenCommands.contains(command)
    }

    func setCommandsVisible(_ commands: Set<CommandID>, _ visible: Bool) {
        let updated = visible ? hiddenCommands.subtracting(commands) : hiddenCommands.union(commands)
        guard updated != hiddenCommands else { return }
        hiddenCommands = updated
        publishEntries()
    }

    /// Settings' process starts no feature, so it takes the main app's verdicts whole.
    func adoptCommands(hidden: Set<CommandID>, unlisted: Set<CommandID>) {
        guard hidden != hiddenCommands || unlisted != unlistedCommands else { return }
        hiddenCommands = hidden
        unlistedCommands = unlisted
        publishEntries()
    }

    func setCommandsListed(_ commands: Set<CommandID>, _ listed: Bool) {
        let updated =
            listed ? unlistedCommands.subtracting(commands) : unlistedCommands.union(commands)
        guard updated != unlistedCommands else { return }
        unlistedCommands = updated
        publishEntries()
    }

    /// Replaces the command slice without rescanning, so Settings edits land at once.
    func setCustomCommands(_ commands: [CustomCommand]) {
        let entries = commands.filter { $0.isEnabled && $0.showsInRootSearch }.map(AppEntry.init)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard entries != customCommandEntries else { return }
        customCommandEntries = entries
        publishEntries()
    }

    /// Replaces the custom Quick Action slice, which shares its section with the shipped four.
    func setCustomQuickActions(_ actions: [CustomQuickAction]) {
        let entries = actions.sorted(by: CustomQuickAction.precedes).map(AppEntry.init)
        guard entries != customQuickActionEntries else { return }
        customQuickActionEntries = entries
        publishEntries()
    }

    /// Replaces the quicklink slice; a toggle can't split its entries from their section.
    func setQuicklinks(_ quicklinks: [Quicklink]) {
        let entries =
            quicklinks
            .filter { $0.isEnabled && $0.showsInRootSearch }
            .sorted(by: Quicklink.precedes)
            .map(AppEntry.init)
        guard entries != quicklinkEntries else { return }
        quicklinkEntries = entries
        publishEntries()
    }

    /// Discovered from the Shortcuts app, so it arrives already built and sorted.
    func setAppleShortcuts(_ entries: [AppEntry]) {
        guard entries != appleShortcutEntries else { return }
        appleShortcutEntries = entries
        publishEntries()
    }

    /// Events move on their own, so this comes from the store's change hook, not an edit.
    func setMeetings(_ entries: [AppEntry]) {
        guard entries != meetingEntries else { return }
        meetingEntries = entries
        publishEntries()
    }

    func setExtensionCommands(_ entries: [AppEntry]) {
        guard entries != extensionEntries else { return }
        extensionEntries = entries
        publishEntries()
    }

    func setWindowCommandsVisible(_ visible: Bool) {
        let entries = visible ? Self.allWindowCommandEntries : []
        guard entries != windowCommandEntries else { return }
        windowCommandEntries = entries
        publishEntries()
    }

    /// Replaces the custom-size slice, which shares its section with the window commands.
    func setCustomWindowSizes(_ sizes: [CustomWindowSize]) {
        let entries = sizes.sorted(by: CustomWindowSize.precedes).map(AppEntry.init)
        guard entries != customWindowSizeEntries else { return }
        customWindowSizeEntries = entries
        publishEntries()
    }

    /// Replaces the layout slice; a toggle can't split its entries from their section.
    func setWindowLayouts(_ layouts: [WindowLayout]) {
        let entries = layouts.sorted(by: WindowLayout.precedes).map(AppEntry.init)
        guard entries != windowLayoutEntries else { return }
        windowLayoutEntries = entries
        publishEntries()
    }

    /// Replaces the room slice, which publishes between the layouts and the window commands.
    func setWindowRooms(_ rooms: [Room]) {
        let entries = rooms.sorted(by: Room.precedes).map(AppEntry.init)
        guard entries != windowRoomEntries else { return }
        windowRoomEntries = entries
        publishEntries()
    }

    func updateSnippets(_ records: [StoredSnippet]) {
        let entries =
            records
            .filter { $0.snippet.isEnabled }
            .map { record in
                AppEntry(
                    id: record.entryID,
                    name: record.snippet.name,
                    url: record.fileURL,
                    bundleID: nil,
                    kind: .snippet,
                    alternateTitles: [record.snippet.keyword].compactMap { $0 })
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard entries != snippetEntries else { return }
        snippetEntries = entries
        publishEntries()
    }

    /// Wires the scopes, re-indexing on edit rather than waiting for the next open.
    func start(settings: AppSettings) {
        self.settings = settings
        observeSearchScopes()
    }

    /// Fires synchronously on main before the write lands, so the task re-arms, then rescans.
    private func observeSearchScopes() {
        withObservationTracking {
            _ = settings?.searchScopes
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.observeSearchScopes()
                await self.refresh()
            }
        }
    }

    /// Re-scan on every open; reopens collapse, and an unchanged set does no UI work.
    func refresh() async {
        guard !isRefreshing else {
            refreshPending = true
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            refreshPending = false
            let scopes = settings?.searchScopes ?? SearchScopes.defaults
            let reusingPanes = paneCache
            let languages = BundleLocalization.indexedLanguages(systemLanguages())
            let reusing = BundleNameCache(reusing: nameCache, languages: languages)
            let (found, cache, panes) = await Task.detached(priority: .utility) {
                AppIndex.scan(
                    scopes: scopes, languages: languages, cache: reusing, paneCache: reusingPanes)
            }.value
            nameCache = cache
            paneCache = panes
            guard found != discoveredEntries else { continue }
            discoveredEntries = found
            publishEntries()
        } while refreshPending
        onScan?()
    }

    /// Out of the index *and* unknown to LaunchServices, so dropping a search scope isn't a delete.
    func isUninstalled(bundleID: String) -> Bool {
        !discoveredEntries.contains { $0.kind == .application && $0.bundleID == bundleID }
            && NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) == nil
    }

    nonisolated private static func scan(
        scopes: [String], languages: [String], cache: BundleNameCache,
        paneCache: SettingsPaneScanner.Cache?
    ) -> ([AppEntry], BundleNameCache, SettingsPaneScanner.Cache?) {
        Signposts.interval("AppIndex.scan") {
            var cache = cache
            var indexByBundleID: [String: Int] = [:]
            var paths = Set<String>()
            var result: [AppEntry] = []
            for url in SearchScopes.appBundles(in: scopes) {
                let path = url.resolvingSymlinksInPath().standardizedFileURL.path
                guard paths.insert(path).inserted else { continue }
                let bundle = Bundle(url: url)
                let bundleID = bundle?.bundleIdentifier
                let fileName = EntryNaming.strippingAppExtension(url.lastPathComponent)
                // Finder's rule: LaunchServices ignores a display name the file name contradicts.
                let names = cache.names(
                    for: url, base: fileName, developmentRegion: bundle?.developmentLocalization)
                // Raw: a localized strings file can swap this array for a plain name.
                let alternates = bundle?.infoDictionary?["CFBundleAlternateNames"] as? [String] ?? []
                let declared = (bundle?.infoDictionary).flatMap(AppDisplayName.inInfo)
                var entry = AppEntry(
                    id: path, name: names.first ?? fileName, url: url, bundleID: bundleID,
                    kind: .application,
                    subtitle: AppDisplayName.named(bundle?.infoDictionary?["CFBundleShortVersionString"]),
                    alternateTitles: Array(names.dropFirst()) + alternates,
                    keywords: declared.map { [$0] } ?? [], iconStamp: FileIconStamp.value(for: url),
                    installedAt: try? url.resourceValues(forKeys: [.addedToDirectoryDateKey])
                        .addedToDirectoryDate)
                entry.addAlternateTitle(fileName)
                if let bundleID {
                    if let first = indexByBundleID[bundleID] {
                        entry.primaryInstallationID = result[first].id
                        result[first].primaryInstallationID = result[first].id
                    } else {
                        indexByBundleID[bundleID] = result.count
                    }
                }
                result.append(entry)
            }
            let byName = Dictionary(grouping: result.indices) { FuzzyMatch.normalized(result[$0].name) }
            for group in byName.values {
                let byVersion = Dictionary(grouping: group) { result[$0].subtitle ?? "" }
                for index in group {
                    guard group.count > 1 || result[index].primaryInstallationID != nil else {
                        result[index].subtitle = nil
                        continue
                    }
                    if result[index].subtitle == nil
                        || (byVersion[result[index].subtitle ?? ""]?.count ?? 0) > 1
                    {
                        let folder = SearchScopes.abbreviate(
                            result[index].url.deletingLastPathComponent().path)
                        result[index].subtitle = [result[index].subtitle, folder].compactMap { $0 }
                            .joined(separator: " · ")
                    }
                }
            }
            let apps = result.sorted {
                let byName = $0.name.localizedCaseInsensitiveCompare($1.name)
                if byName != .orderedSame { return byName == .orderedAscending }
                if $0.isPrimaryInstallation != $1.isPrimaryInstallation { return $0.isPrimaryInstallation }
                return $0.id < $1.id
            }
            // Settings panes are `.appex` bundles, which carry no Spotlight alternate names.
            let (panes, panesCache) = SettingsPaneScanner.scan(languages: languages, cache: paneCache)
            // Named here, not at publish: romanizing a CJK index is ~50 ms of main-actor time.
            return (AppIndex.named(apps + panes), cache, panesCache)
        }
    }

    nonisolated private static func named(_ entries: [AppEntry]) -> [AppEntry] {
        entries.map { entry in
            var entry = entry
            entry.buildSearchProfile()
            return entry
        }
    }

    private func publishEntries() {
        // Each slice arrives in its own display order; the slice order is the section order.
        let updated =
            Self.named(meetingEntries) + discoveredEntries
            + Self.named(
                extensionEntries + quicklinkEntries + appleShortcutEntries + snippetEntries
                    + Self.systemActionEntries + windowLayoutEntries + windowRoomEntries
                    + windowCommandEntries
                    + customWindowSizeEntries + customCommandEntries + quickActionEntries
                    + commandEntries)
        guard updated != searchEntries else { return }
        searchEntries = updated
        apps = updated.filter(\.isPrimaryInstallation)
        entriesRevision &+= 1
    }

    func matches(_ query: String, limit: Int = 200) -> [AppEntry] {
        let matched = searchResults(query, limit: limit).entries
        guard matched.contains(where: { !$0.isPrimaryInstallation }) else { return matched }
        let primary = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        var seen = Set<String>()
        return matched.compactMap { entry in
            let representative = entry.primaryInstallationID.flatMap { primary[$0] } ?? entry
            return seen.insert(representative.id).inserted ? representative : nil
        }
    }

    /// Ranked matches lead so Return still opens the best one; a started category only appends.
    private func searchResults(_ query: String, limit: Int = 200) -> Results {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return Results(entries: searchEntries) }
        return matchMemo.value(for: matchKey(q, limit: limit)) {
            let category = LauncherOrder.CategoryQuery(q)
            if let kind = AppEntry.Kind.named(by: category) {
                return Results(entries: categoryListing(kind, query: category.name))
            }
            let ranked = rank(q, limit: limit)
            let listed = categoryRemainder(AppEntry.Kind.matching(by: category), excluding: ranked)
            return Results(entries: ranked + listed, matchCount: ranked.count)
        }
    }

    /// Slice order is section order, so filtering keeps sections and selection aligned.
    private func categoryListing(_ kind: AppEntry.Kind, query: String) -> [AppEntry] {
        let listed = searchEntries.filter {
            $0.kind == kind || FuzzyMatch.normalized($0.name) == query
        }
        return byUsage(listed, usage: ranking.snapshot())
    }

    private func categoryRemainder(
        _ kinds: Set<AppEntry.Kind>, excluding ranked: [AppEntry]
    ) -> [AppEntry] {
        guard !kinds.isEmpty else { return [] }
        let matched = Set(ranked.map(\.id))
        let listed = searchEntries.filter { kinds.contains($0.kind) && !matched.contains($0.id) }
        return byUsage(listed, usage: ranking.snapshot())
    }

    func orderedResults(
        query: String, visibility: VisibilityStore, favorites: FavoritesStore, hotKeys: HotKeyManager
    ) -> Results {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let showsSuggestions = settings?.launcherShowsSuggestions ?? true
        let usage = ranking.snapshot()
        let key = ResultsKey(
            match: matchKey(q, limit: 200), visibilityRevision: visibility.revision,
            favoritesRevision: favorites.revision, hotKeysRevision: hotKeys.revision,
            showsSuggestions: showsSuggestions, minute: Int(usage.now.timeIntervalSince1970 / 60))
        return resultsMemo.value(for: key) {
            // Filtering stays downstream of `matches` so that memo is never keyed on hidden state.
            let matched = searchResults(q)
            let visible = matched.entries.filter(visibility.isVisible)
            guard q.isEmpty else {
                let matchCount = matched.entries.prefix(matched.matchCount).count(where: visibility.isVisible)
                return Results(entries: visible, matchCount: matchCount)
            }
            let split = favorites.ordered(visible.filter(\.isPrimaryInstallation))
            let suggested =
                showsSuggestions ? suggestions(from: split.rest, usage: usage, hotKeys: hotKeys) : []
            let shown = Set((split.favorites + suggested).map(\.id))
            let rest = byUsage(visible.filter { !shown.contains($0.id) }, usage: usage)
            // Above Suggestions: a meeting is worth opening only until it ends.
            let meetings = rest.filter { $0.kind == .meeting }
            return Results(
                entries: split.favorites + meetings + suggested + rest.filter { $0.kind != .meeting },
                favoriteCount: split.favorites.count, meetingCount: meetings.count,
                suggestionCount: suggested.count)
        }
    }

    private var sensitivity: SearchSensitivity { settings?.rootSearchSensitivity ?? .default }

    private func matchKey(_ query: String, limit: Int) -> MatchKey {
        MatchKey(
            query: query, limit: limit, entriesRevision: entriesRevision, rankingRevision: ranking.revision,
            aliasRevision: aliases.revision, sensitivity: sensitivity)
    }

    private func rank(_ q: String, limit: Int) -> [AppEntry] {
        Signposts.interval("AppIndex.rank") {
            let usage = ranking.snapshot()
            return LauncherOrder.ranked(
                searchEntries, query: LauncherOrder.Query(q), sensitivity: sensitivity, limit: limit,
                profile: \.search, signals: { self.signals(for: $0, usage: usage) })
        }
    }

    private func byUsage(_ entries: [AppEntry], usage: LauncherRankingStore.Snapshot) -> [AppEntry] {
        var ordered: [AppEntry] = []
        ordered.reserveCapacity(entries.count)
        var start = entries.startIndex
        while start < entries.endIndex {
            let kind = entries[start].kind
            let end = entries[start...].firstIndex { $0.kind != kind } ?? entries.endIndex
            if kind == .meeting {
                ordered.append(contentsOf: entries[start..<end])
            } else {
                ordered += LauncherOrder.byUsage(
                    Array(entries[start..<end]), signals: { self.signals(for: $0, usage: usage) })
            }
            start = end
        }
        return ordered
    }

    /// Meetings keep their own card, AI is never pushed, and Tinycast opening itself goes nowhere.
    private func suggestions(
        from entries: [AppEntry], usage: LauncherRankingStore.Snapshot, hotKeys: HotKeyManager
    ) -> [AppEntry] {
        let eligible = entries.filter {
            $0.kind != .meeting && $0.settingsOwner != .ai
                && !($0.bundleID?.hasPrefix(Self.ownBundlePrefix) ?? false)
        }
        return LauncherSuggestions.select(from: eligible, now: usage.now) { entry in
            // `hotKeyAction` is nil for an extension command, whose shortcut is keyed by entry ID.
            let action: HotKeyAction? =
                entry.kind == .extensionCommand ? .extensionCommand(entryID: entry.id) : entry.hotKeyAction
            return LauncherSuggestions.Traits(
                signals: signals(for: entry, usage: usage), installedAt: entry.installedAt,
                hasHotKey: action.flatMap(hotKeys.binding(for:)) != nil,
                priority: CommandCatalog.command(for: entry)?.suggestionPriority)
        }
    }

    private static let ownBundlePrefix = "com.abueammar.tinycast"

    private func signals(
        for entry: AppEntry, usage: LauncherRankingStore.Snapshot
    ) -> LauncherOrder.Signals {
        LauncherOrder.Signals(
            alias: aliases.alias(for: entry.preferenceKey).map { SearchText($0, transliterated: false) },
            usage: usage.usage(for: entry.preferenceKey),
            priority: entry.kind.descriptor.rankPriority, title: entry.name,
            boostedTerms: CommandCatalog.command(for: entry)?.boostedTerms ?? [])
    }
}
