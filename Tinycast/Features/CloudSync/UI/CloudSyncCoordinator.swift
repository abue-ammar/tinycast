import AppKit
import CloudKit
import OSLog

/// iCloud Sync's action surface and lifecycle: one session while the switch is on, none while off.
@MainActor
@Observable
final class CloudSyncCoordinator {
    private static let logger = Logger(subsystem: "com.tinycast", category: "CloudSync")
    private static let changeDelay: Duration = .seconds(1)
    private static let refreshInterval: Duration = .seconds(15 * 60)

    private(set) var status: CloudSyncStatus = .off
    private(set) var counts: [SyncCategory: SyncLedger.Counts] = [:]
    private(set) var waiting: Set<SyncCategory> = []
    private(set) var setup: Set<SetupFeature> = []
    /// Why sync last turned itself off, until the switch is used again.
    private(set) var stopReason: CloudSyncStopReason?

    @ObservationIgnored private unowned let core: AppCore
    @ObservationIgnored private let store = CloudSyncStateStore()
    @ObservationIgnored private(set) lazy var devices = DeviceSyncSource(store: store)
    @ObservationIgnored private lazy var settingsSource = SettingsSyncSource(
        bindings: core.settingsBindings.bindings, commit: core.settingsBindings.commit,
        settings: core.settings)
    @ObservationIgnored private lazy var shortcutSource = EntryShortcutSyncSource(
        aliases: core.aliases, hotKeys: core.hotKeys,
        rows: { [unowned core] in
            Set(core.appIndex.apps.map(\.id))
                .union(core.quicklinks.quicklinks.map(\.entryID))
                .union(core.snippetsStore.snippets.map(\.entryID))
        }, entryKeys: { [unowned self] in self.entryKeys })
    @ObservationIgnored private lazy var sources: [any SyncSource] = makeSources()
    @ObservationIgnored private var session: CloudSyncSession?
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var pendingSources: Set<SyncSourceID> = []
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var isReady = false
    @ObservationIgnored private var wakeObserver: NotificationToken?
    @ObservationIgnored private var accountObserver: NotificationToken?

    init(core: AppCore) {
        self.core = core
    }

    var isEnabled: Bool { core.settings.iCloudSyncEnabled }

    func syncs(_ category: SyncCategory) -> Bool {
        isEnabled && includes(category)
    }

    func includes(_ category: SyncCategory) -> Bool {
        guard category.isOptional else { return true }
        return category.isOptIn
            ? core.settings.iCloudSyncOptedInCategories.contains(category)
            : !core.settings.iCloudSyncDisabledCategories.contains(category)
    }

    var syncsClipboard: Bool {
        syncs(.clipboardText) || syncs(.clipboardImages)
    }

    // MARK: Lifecycle

    /// Starts after the first app scan, so launcher records have entries to match.
    func appIndexDidScan() {
        guard !isReady else { return }
        isReady = true
        applyEnabled()
    }

    func applyEnabled() {
        guard isReady else { return }
        if isEnabled { start() } else { stop(forgetting: true) }
    }

    func setEnabled(_ enabled: Bool) {
        stopReason = nil
        core.settings.iCloudSyncEnabled = enabled
    }

    func setIncluded(_ included: Bool, for category: SyncCategory) {
        guard category.isOptional, included != includes(category) else { return }
        let settings = core.settings
        if included {
            if category.isOptIn {
                settings.iCloudSyncOptedInCategories.insert(category)
            } else {
                settings.iCloudSyncDisabledCategories.remove(category)
            }
            guard let session else { return }
            Task { await session.join() }
        } else {
            if category.isOptIn {
                settings.iCloudSyncOptedInCategories.remove(category)
            } else {
                settings.iCloudSyncDisabledCategories.insert(category)
            }
            forget(category)
            refreshCounts()
        }
    }

    private func forget(_ category: SyncCategory) {
        store.clearDeferred(in: category)
        store.update { $0.ledger.forget(category) }
    }

    func refresh() {
        guard let session else { return applyEnabled() }
        Task { await session.fetch() }
    }

    func flush() {
        store.flush()
    }

    func extensionUninstalled(_ id: String) {
        guard syncs(.installedExtensions) else { return }
        let name = SyncSourceID.installedExtensions.recordName(for: id)
        store.clearDeferred([name])
        if let session {
            session.delete(.installedExtensions, key: id)
        } else {
            store.update { _ = $0.ledger.requestDelete(name, now: .now) }
        }
        refreshCounts()
    }

    // MARK: Macs

    var otherDevices: [SyncDevice] {
        devices.others.values.sorted { $0.lastSeen > $1.lastSeen }
    }

    func renameThisMac(_ name: String) {
        devices.rename(to: name)
    }

    func removeDevice(_ id: String) {
        session?.delete(.device, key: id)
        devices.forget(id)
    }

    /// Deletes everything in iCloud; each Mac keeps its own data and turns sync off.
    func deleteCloudData() async {
        guard let session else { return }
        do {
            try await session.deleteAllData()
            setEnabled(false)
        } catch {
            core.showMessage(
                String(localized: "Couldn't delete the iCloud data. Try again later."), tone: .danger)
        }
    }

    // MARK: Session

    private func start() {
        guard session == nil, startTask == nil else { return }
        guard CloudSyncAvailability.isEntitled else {
            Self.logger.notice("Sync is unavailable: this build has no iCloud entitlement")
            status = .unavailable(.unsignedBuild)
            return
        }
        status = .syncing(initial: store.state.ledger.isEmpty)
        observeAccount()
        let container = CloudSyncAvailability.container
        startTask = Task { [weak self] in
            let unavailability = await CloudSyncAvailability.unavailability(of: container)
            guard let self else { return }
            startTask = nil
            guard isEnabled, session == nil else { return }
            if let unavailability {
                Self.logger.notice("Sync is waiting for iCloud: \(String(describing: unavailability))")
                status = .unavailable(unavailability)
                return
            }
            Self.logger.notice("Sync is starting")
            CloudSyncAvailability.registerForPushes()
            let session = CloudSyncSession(
                store: store, sources: sources,
                isEnabled: { [weak self] in self?.includes($0) ?? false },
                onEvent: { [weak self] in self?.handle($0) })
            self.session = session
            generation &+= 1
            for source in sources { observe(source, generation: generation) }
            observeFolders(generation: generation)
            observeWake()
            startRefreshing()
            forgetRebuiltClipboard()
            await session.start(database: container.privateCloudDatabase)
            refreshCounts()
        }
    }

    /// `forgetting` drops the ledger, so turning sync back on merges again instead of deleting.
    private func stop(forgetting: Bool) {
        generation &+= 1
        startTask?.cancel()
        startTask = nil
        syncTask?.cancel()
        syncTask = nil
        refreshTask?.cancel()
        refreshTask = nil
        pendingSources = []
        wakeObserver = nil
        if forgetting { accountObserver = nil }
        let retiring = session
        session = nil
        Task { await retiring?.stop() }
        if forgetting {
            store.reset()
            devices.reset()
            counts = [:]
            setup = []
            waiting = []
            status = .off
        }
    }

    private func handle(_ event: CloudSyncSession.Event) {
        switch event {
        case .status(let newStatus):
            status = newStatus
            if newStatus == .needsUpdate { stop(forgetting: false) }
        case .ledgerChanged:
            refreshCounts()
        case .stopped(let reason):
            core.showMessage(reason.message, tone: .neutral)
            stopReason = reason
            core.settings.iCloudSyncEnabled = false
        case .restartNeeded:
            stop(forgetting: true)
            start()
        }
    }

    private func refreshCounts() {
        let overview = store.state.ledger.overview()
        counts = overview.counts
        waiting = store.state.waitingCategories.filter(includes)
        var features = Set(overview.syncedSettings.flatMap { settingsSource.setup[$0] ?? [] })
        if shortcutSource.hasSyncedModifierShortcut(in: store.state.ledger) {
            features.insert(.modifierShortcuts)
        }
        for source in overview.cloudSources {
            switch source {
            case .notes: features.insert(.pane(.notes))
            case .snippets: features.insert(.pane(.snippets))
            case .quicklinks: features.insert(.pane(.quicklinks))
            case .installedExtensions: features.insert(.pane(.extensions))
            case .clipboardText, .clipboardImages: features.insert(.pane(.clipboard))
            case .chats, .chatPresets, .mcpServers: features.insert(.pane(.ai))
            case .quickActions: features.insert(.pane(.quickActions))
            case .device, .settings, .launcherLists, .launcherShortcuts: break
            }
        }
        for (name, item) in store.state.deferred where !item.isDeletion {
            guard SyncSourceID(recordName: name) == .launcherShortcuts,
                let action = HotKeyAction(entryID: item.key),
                let feature = SetupFeature.owner(of: action)
            else { continue }
            features.insert(feature)
        }
        setup = features
    }

    // MARK: Watching

    /// One-shot and fired before the write lands, so the re-read and re-arm wait for a task.
    private func observe(_ source: any SyncSource, generation: Int) {
        withObservationTracking {
            source.observe()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, generation == self.generation else { return }
                observe(source, generation: generation)
                schedule(source.id)
            }
        }
    }

    /// A new folder or a rebuilt clipboard is a different set of items, so it merges, never deletes.
    private func observeFolders(generation: Int) {
        let folders = (core.notesStore.notesDirectory, core.snippetsStore.snippetsDirectory)
        withObservationTracking {
            _ = core.notesStore.notesDirectory
            _ = core.snippetsStore.snippetsDirectory
            _ = core.clipboardStore.wasRebuilt
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, generation == self.generation, let session else { return }
                observeFolders(generation: generation)
                let notesMoved = folders.0 != self.core.notesStore.notesDirectory
                let snippetsMoved = folders.1 != self.core.snippetsStore.snippetsDirectory
                let rebuilt = forgetRebuiltClipboard()
                guard notesMoved || snippetsMoved || rebuilt else { return }
                if notesMoved { forget(.notes) }
                if snippetsMoved { forget(.snippets) }
                await session.join()
            }
        }
    }

    @discardableResult
    private func forgetRebuiltClipboard() -> Bool {
        guard core.clipboardStore.wasRebuilt else { return false }
        core.clipboardStore.wasRebuilt = false
        store.update { state in
            state.ledger.forget(.clipboardText)
            state.ledger.forget(.clipboardImages)
        }
        return true
    }

    private func schedule(_ id: SyncSourceID) {
        pendingSources.insert(id)
        guard syncTask == nil else { return }
        syncTask = Task { [weak self] in
            try? await Task.sleep(for: Self.changeDelay)
            guard let self, !Task.isCancelled else { return }
            let ids = pendingSources
            pendingSources = []
            syncTask = nil
            for id in SyncSourceID.allCases where ids.contains(id) { await session?.sync(id) }
        }
    }

    /// Pushes can be late on macOS, so a slow poll and a wake from sleep catch what they miss.
    private func startRefreshing() {
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.refreshInterval)
                guard !Task.isCancelled, let session = self?.session else { return }
                await session.syncAll()
                await session.fetch()
            }
        }
    }

    private func observeWake() {
        let center = NSWorkspace.shared.notificationCenter
        let wake = NSWorkspace.didWakeNotification
        let token = center.addObserver(forName: wake, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        wakeObserver = NotificationToken(token, center: center)
    }

    /// A sign-in after "no account" starts sync; the engine itself reports later changes.
    private func observeAccount() {
        guard accountObserver == nil else { return }
        let center = NotificationCenter.default
        let changed = Notification.Name.CKAccountChanged
        let token = center.addObserver(forName: changed, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isEnabled, self.session == nil else { return }
                self.start()
            }
        }
        accountObserver = NotificationToken(token, center: center)
    }

    private var entryKeys: SyncEntryKey {
        SyncEntryKey(
            snippetFolder: core.snippetsStore.snippetsDirectory,
            homeDirectory: FileManager.default.homeDirectoryForCurrentUser)
    }

    private func makeSources() -> [any SyncSource] {
        let core = core
        let extensions = core.extensionCoordinator
        let defaultNotes = AppPaths.contentFolder(nil, named: "Notes")
        let aiIsOn = { core.settings.aiEnabled }
        return [
            devices,
            settingsSource,
            shortcutSource,
            LauncherListSyncSource(
                favorites: core.favorites, fallbacks: core.fallbacks,
                entryKeys: { [unowned self] in self.entryKeys }),
            SnippetSyncSource(store: core.snippetsStore, syncState: store),
            NoteSyncSource(store: core.notesStore, syncState: store) { [unowned self, unowned core] in
                // A missing folder we previously synced must never look like mass deletion.
                core.settings.notesEnabled && core.settings.notesFolder == nil && syncs(.notes)
                    && core.notesStore.notesDirectory == defaultNotes
                    && !store.state.ledger.hasLocalNotes
            },
            QuicklinkSyncSource(store: core.quicklinks),
            ChatSyncSource(
                store: core.chatHistory, isActive: aiIsOn, answering: { core.aiChats.answeringIDs }),
            RecordSyncSource.chatPresets(core.chatPresets, isActive: aiIsOn),
            RecordSyncSource.customQuickActions(core.customQuickActions),
            RecordSyncSource.mcpServers(
                { core.mcpSettings.servers }, apply: { core.mcpCoordinator.applySynced($0) },
                remove: { id in (try? core.mcpCoordinator.remove(id)) != nil }),
            InstalledExtensionSyncSource(
                store: core.installedExtensions, installer: extensions.installer,
                bundles: { [unowned self, unowned core] in
                    guard syncs(.installedExtensions), core.settings.extensionsEnabled, extensions.hasScanned
                    else { return nil }
                    return extensions.bundles
                },
                index: { extensions.catalog.index },
                isRequested: { [weak self] id in
                    let name = SyncSourceID.installedExtensions.recordName(for: id)
                    return self?.store.state.ledger.entry(named: name) != nil
                },
                preferencesChanged: extensions.preferencesChanged,
                uninstall: { id in
                    await withCheckedContinuation { continuation in
                        extensions.uninstall(id, fromSync: true) {
                            continuation.resume(returning: $0 != .failure)
                        }
                    }
                }),
            ClipboardSyncSource(.text, store: core.clipboardStore) { [unowned self] in
                core.settings.clipboardEnabled && includes(.clipboardText)
            },
            ClipboardSyncSource(.image, store: core.clipboardStore) { [unowned self] in
                core.settings.clipboardEnabled && includes(.clipboardImages)
            }
        ]
    }
}
