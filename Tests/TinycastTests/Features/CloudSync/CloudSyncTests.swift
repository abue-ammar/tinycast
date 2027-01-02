import Foundation
import Testing

@testable import Tinycast

@Suite("Cloud Sync")
struct CloudSyncTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    private let fields = Data([1])
    private let tag = "tag"
    private let includesAll: (String) -> Bool = { _ in true }
    private var minute: Date { start + 60 }
    private var twoMinutes: Date { start + 120 }

    @Test func recordNamesAreStableAndSourceSpecificWithoutRevealingTheKey() {
        let key = "Groceries.md"
        let record = SyncSourceID.notes.recordName(for: key)
        #expect(record == SyncSourceID.notes.recordName(for: key))
        #expect(!record.contains("Groceries"))
        #expect(SyncSourceID(recordName: record) == .notes)
        #expect(record != SyncSourceID.snippets.recordName(for: key))
    }

    @Test func clipboardCategoriesAloneRequireOptIn() {
        #expect(SyncCategory.allCases.filter(\.isOptIn) == [.clipboardText, .clipboardImages])
    }

    @Test func onlyAnExplicitUninstallDeletesAStoreRecord() {
        let source = SyncSourceID.installedExtensions
        #expect(source.category(of: "hello") == .installedExtensions)
        #expect(SyncCategory.installedExtensions.group == .content)
        #expect(SyncSettingScope.category(of: "extensions.enabled") == nil)
        #expect(SyncSettingScope.category(of: .automaticallyUpdateExtensions) == .otherSettings)
        var ledger = SyncLedger()
        ledger.join([.installedExtensions])
        let name = source.recordName(for: "hello")
        #expect(name.hasPrefix("installedExtensions."))
        let saved = ledger.record(["hello": "v1"], of: source, now: start, includes: includesAll)
        #expect(saved == [name: .save])
        _ = ledger.willSend(name)
        ledger.didSave(name, systemFields: fields, changeTag: tag)
        #expect(ledger.record([:], of: source, now: minute, includes: includesAll).isEmpty)
        #expect(ledger.pendingChanges.isEmpty)
        let queued = ledger.requestDelete(name, now: twoMinutes)
        #expect(queued)
        #expect(ledger.pendingChanges == [name: .delete])
    }

    @Test(arguments: [false, true])
    func uninstallKeepsADeleteOnlyIfTheFirstUploadStarted(_ sent: Bool) {
        var ledger = SyncLedger()
        let name = SyncSourceID.installedExtensions.recordName(for: "hello")
        _ = ledger.record(["hello": "v1"], of: .installedExtensions, now: start, includes: includesAll)
        if sent { _ = ledger.willSend(name) }
        let queued = ledger.requestDelete(name, now: minute)
        #expect(queued == sent)
        if sent {
            ledger.didSave(name, systemFields: fields, changeTag: tag)
            #expect(ledger.pendingChanges == [name: .delete])
            ledger.didDelete(name)
        }
        #expect(ledger.entry(named: name) == nil)
    }

    @Test(arguments: [
        (SyncSourceID.clipboardText, SyncCategory.clipboardText), (.clipboardImages, .clipboardImages)
    ])
    func eachClipboardSourceHasItsOwnCategory(_ source: SyncSourceID, _ category: SyncCategory) {
        #expect(source.category(of: "k") == category)
    }

    @Test func removingAnItemThatNeverUploadedCancelsItsPendingSave() {
        var ledger = joinedNotes()
        let record = SyncSourceID.notes.recordName(for: "a.md")
        #expect(
            ledger.record(["a.md": "v1"], of: .notes, now: start, includes: includesAll) == [record: .save])
        #expect(ledger.record(["a.md": "v1"], of: .notes, now: minute, includes: includesAll).isEmpty)
        #expect(ledger.record([:], of: .notes, now: minute, includes: includesAll).isEmpty)
        #expect(ledger.entry(named: record) == nil)
    }

    @Test func deletingAnUploadedItemQueuesADeleteUntilTheServerConfirmsIt() throws {
        var ledger = joinedNotes()
        let record = SyncSourceID.notes.recordName(for: "b.md")
        _ = ledger.record(["b.md": "v1"], of: .notes, now: start, includes: includesAll)
        _ = ledger.willSend(record)
        ledger.didSave(record, systemFields: fields, changeTag: tag)
        let saved = try #require(ledger.entry(named: record))
        #expect(saved.pending == nil)
        #expect(ledger.record([:], of: .notes, now: minute, includes: includesAll) == [record: .delete])
        ledger.didDelete(record)
        #expect(ledger.entry(named: record) == nil)
    }

    @Test func confirmingAnOlderSaveKeepsTheNewerEditPending() throws {
        var ledger = joinedNotes()
        let record = SyncSourceID.notes.recordName(for: "c.md")
        _ = ledger.record(["c.md": "v1"], of: .notes, now: start, includes: includesAll)
        _ = ledger.willSend(record)
        _ = ledger.record(["c.md": "v2"], of: .notes, now: minute, includes: includesAll)
        ledger.didSave(record, systemFields: fields, changeTag: tag)
        let edited = try #require(ledger.entry(named: record))
        #expect(edited.pending == .save)
    }

    @Test @MainActor func loadingSyncStateKeepsDeviceAndPendingEditsAcrossSchemaChanges() throws {
        let scratch = try ScratchDirectory("sync-state")
        let record = SyncSourceID.notes.recordName(for: "kept.md")
        let stored = Data(
            """
            {
                "deviceID": "this-mac", "devices": {}, "deferred": {}, "retiredField": [{"key": "x"}],
                "ledger": {
                    "entries": {
                        "\(record)": {
                            "source": "notes", "key": "kept.md", "modifiedAt": 0, "version": "v1", "pending": "save"
                        },
                        "retired.x": {"source": "retired", "key": "x", "modifiedAt": 0}
                    },
                    "joined": ["notes", "retired"], "retiredDeletes": ["retired.x"]
                }
            }
            """.utf8)
        try stored.write(to: scratch.url.appending(path: "state.json"))
        let state = CloudSyncStateStore(directory: scratch.url).state
        #expect(state.deviceID == "this-mac")
        let ledger = state.ledger
        let kept = try #require(ledger.entry(named: record))
        #expect(kept.key == "kept.md")
        #expect(ledger.entry(named: "retired.x") == nil)
        #expect(ledger.joined == [.notes])
        #expect(ledger.pendingChanges == [record: .save])
    }

    @Test @MainActor func unknownRecordsLeaveSyncedFavoritesInOrderWithoutAnUpload() async throws {
        let scratch = try ScratchDirectory("sync-favorites")
        let preferences = try ScratchDefaults("sync-favorites")
        let favorites = FavoritesStore(defaults: preferences.defaults)
        let source = LauncherListSyncSource(
            favorites: favorites, fallbacks: FallbackStore(defaults: preferences.defaults),
            entryKeys: { SyncEntryKey(snippetFolder: scratch.url, homeDirectory: scratch.url) })
        let store = CloudSyncStateStore(directory: scratch.url)
        let session = CloudSyncSession(
            store: store, sources: [source], isEnabled: { _ in true }, onEvent: { _ in })
        let command = ExtensionCommandID(extensionID: "hello", command: "greet")
        let keys = ["com.apple.finder", command.entryID, "com.apple.Safari"]
        let payload = try #require(SyncPayload.encode(keys))
        let name = source.id.recordName(for: "favorites")
        let list = try CloudSyncRecordCodec.record(
            named: name, systemFields: nil, key: "favorites", payload: payload, modifiedAt: start,
            assetDirectory: scratch.url)
        let unknown = try CloudSyncRecordCodec.record(
            named: "extensions.unknown", systemFields: nil, key: "hello", payload: Data(), modifiedAt: start,
            assetDirectory: scratch.url)

        await session.receive([unknown, list], deletions: [])
        store.flush()
        let restored = CloudSyncStateStore(directory: scratch.url).state
        #expect(favorites.keys == keys)
        #expect(restored.ledger.entries.count == 1)
        #expect(restored.ledger.entry(named: name)?.version == SyncVersion.of(payload))
        #expect(restored.ledger.pendingChanges.isEmpty)
        #expect(restored.deferred.isEmpty)
    }

    @Test func anEmptySnapshotDoesNotDeleteSettingsThisMacNeverHeld() {
        var ledger = SyncLedger()
        ledger.join([.otherSettings])
        let key = "emoji.gridColumns"
        let record = SyncSourceID.settings.recordName(for: key)
        _ = ledger.receive(
            record, source: .settings, key: key, modifiedAt: start, changeTag: tag,
            systemFields: fields)
        ledger.didApply(record, localVersion: nil)
        #expect(ledger.record([:], of: .settings, now: minute, includes: includesAll).isEmpty)
    }

    @Test(arguments: [false, true])
    func anExcludedSettingIsNotDeletedWhenItDisappearsFromASnapshot(_ uploaded: Bool) throws {
        var ledger = SyncLedger()
        ledger.join([.otherSettings])
        let key = "emoji.skinTone"
        let record = SyncSourceID.settings.recordName(for: key)
        _ = ledger.record([key: "v1"], of: .settings, now: start, includes: includesAll)
        if uploaded {
            _ = ledger.willSend(record)
            ledger.didSave(record, systemFields: fields, changeTag: tag)
        }
        let before = try #require(ledger.entry(named: record))
        #expect(ledger.record([:], of: .settings, now: minute, includes: { $0 != key }).isEmpty)
        #expect(ledger.entry(named: record) == before)
    }

    @Test func aDeferredRemoteDeletionKeepsTheClipFromUploadingAgain() {
        var ledger = SyncLedger()
        let clip = SyncSourceID.clipboardText.recordName(for: "clip")
        let other = SyncSourceID.clipboardText.recordName(for: "other")
        let changes = ledger.record(
            ["clip": "v1", "other": "v1"], of: .clipboardText, now: start, isDeferred: { $0 == clip },
            includes: includesAll)
        #expect(changes == [other: .save])
    }

    @Test func aDeferredRemoteArrivalStillKeepsThePreviouslySyncedClip() throws {
        var ledger = SyncLedger()
        let record = SyncSourceID.clipboardText.recordName(for: "clip")
        _ = ledger.record(["clip": "v1"], of: .clipboardText, now: minute, includes: includesAll)
        _ = ledger.willSend(record)
        ledger.didSave(record, systemFields: fields, changeTag: tag)
        let changes = ledger.record(
            [:], of: .clipboardText, now: twoMinutes, isDeferred: { $0 == record }, includes: includesAll)
        #expect(changes.isEmpty)
        let retained = try #require(ledger.entry(named: record))
        #expect(retained.version == "v1")
    }

    @Test func theLaterOfALocalEditAndRemoteCopyWins() throws {
        var ledger = joinedNotes()
        let key = "d.md"
        let record = SyncSourceID.notes.recordName(for: key)
        _ = ledger.record([key: "local"], of: .notes, now: twoMinutes, includes: includesAll)

        let older = ledger.receive(
            record, source: .notes, key: key, modifiedAt: minute, changeTag: tag, systemFields: fields)
        let before = try #require(ledger.entry(named: record))
        #expect(older == .keepLocal)
        #expect(before.pending == .save)

        let newer = ledger.receive(
            record, source: .notes, key: key, modifiedAt: twoMinutes + 1, changeTag: tag, systemFields: fields
        )
        let after = try #require(ledger.entry(named: record))
        #expect(newer == .apply)
        #expect(after.pending == nil)
    }

    @Test func aMatchingTimestampFavorsTheServerAndApplyingItDoesNotEcho() {
        var ledger = joinedNotes()
        let key = "e.md"
        let record = SyncSourceID.notes.recordName(for: key)
        _ = ledger.record([key: "local"], of: .notes, now: minute, includes: includesAll)
        let decision = ledger.receive(
            record, source: .notes, key: key, modifiedAt: minute, changeTag: tag, systemFields: fields)
        #expect(decision == .apply)
        ledger.didApply(record, localVersion: "reread")
        #expect(ledger.record([key: "reread"], of: .notes, now: twoMinutes, includes: includesAll).isEmpty)
    }

    @Test func refetchSkipsAKnownVersionAndStillComparesNewerEdits() {
        var ledger = joinedNotes()
        let key = "r.md"
        let record = SyncSourceID.notes.recordName(for: key)
        _ = ledger.record([key: "v1"], of: .notes, now: start, includes: includesAll)
        _ = ledger.willSend(record)
        ledger.didSave(record, systemFields: fields, changeTag: "saved")

        let same = ledger.receive(
            record, source: .notes, key: key, modifiedAt: start, changeTag: "saved", systemFields: fields)
        let newer = ledger.receive(
            record, source: .notes, key: key, modifiedAt: minute, changeTag: "newer", systemFields: fields)
        #expect(same == .unchanged)
        #expect(newer == .apply)

        _ = ledger.record([key: "v2"], of: .notes, now: twoMinutes, includes: includesAll)
        let refetched = ledger.receive(
            record, source: .notes, key: key, modifiedAt: minute, changeTag: "newer", systemFields: fields)
        #expect(refetched == .keepLocal)
    }

    @Test func aRemoteDeleteKeepsAnUnsyncedEditAndAppliesOnceTheItemIsSettled() throws {
        var ledger = joinedNotes()
        let key = "f.md"
        let record = SyncSourceID.notes.recordName(for: key)
        _ = ledger.record([key: "v1"], of: .notes, now: minute, includes: includesAll)
        #expect(ledger.receiveDeletion(record) == .keepLocal)
        let kept = try #require(ledger.entry(named: record))
        #expect(kept.systemFields == nil)

        _ = ledger.willSend(record)
        ledger.didSave(record, systemFields: fields, changeTag: tag)
        let deletion = ledger.receiveDeletion(record)
        if case .apply(let entry) = deletion {
            #expect(entry.key == key)
        } else {
            Issue.record("Expected a settled item to be deleted, got \(deletion)")
        }
    }

    @Test func anUnknownDeletionLeavesOtherRecordsAlone() throws {
        var ledger = joinedNotes()
        let key = "e.md"
        let record = SyncSourceID.notes.recordName(for: key)
        _ = ledger.record([key: "reread"], of: .notes, now: start, includes: includesAll)
        let before = try #require(ledger.entry(named: record))
        #expect(ledger.receiveDeletion("notes.nothing") == .ignore)
        #expect(ledger.entry(named: record) == before)
    }

    @Test func forgettingACategoryDropsItsItemsAndRequiresAnotherJoin() {
        var ledger = SyncLedger()
        let key = "Groceries.md"
        let record = SyncSourceID.notes.recordName(for: key)
        _ = ledger.receive(
            record, source: .notes, key: key, modifiedAt: start, changeTag: tag, systemFields: fields)
        ledger.join([.notes])
        ledger.forget(.notes)
        #expect(ledger.entry(named: record) == nil)
        #expect(!ledger.isJoined(.notes, key: "x.md"))
    }

    @Test @MainActor func setupIgnoresEmptySettingsAndHiddenOnlyCommands() {
        let hidden = LauncherFileFormat.json([("search-files", .init(showInLauncher: false))])
        let bound = LauncherFileFormat.json([("search-files", .init(shortcut: "cmd+f"))])
        let empty = WindowManagementFileFormat.json(commandShortcuts: [:])
        #expect(SettingsSyncSource.setupFeatures(for: .fileSearchCommands, value: hidden).isEmpty)
        #expect(
            SettingsSyncSource.setupFeatures(for: .fileSearchCommands, value: bound) == [.pane(.fileSearch)])
        let emoji = LauncherFileFormat.json([("search-emoji", .init(shortcut: "cmd+e"))])
        #expect(SettingsSyncSource.setupFeatures(for: .emojiCommands, value: emoji) == [.pane(.emoji)])
        #expect(SettingsSyncSource.setupFeatures(for: .windowShortcuts, value: empty).isEmpty)
        #expect(SettingsSyncSource.setupFeatures(for: .windowLayouts, value: .array([])).isEmpty)
        #expect(SettingsSyncSource.setupFeatures(for: .hyperKey, value: .string("none")).isEmpty)
        let windows = WindowManagementFileFormat.json(commandShortcuts: [.leftHalf: "cmd+1"])
        #expect(
            SettingsSyncSource.setupFeatures(for: .windowShortcuts, value: windows) == [
                .pane(.windowManagement)
            ]
        )
    }

    @Test @MainActor func syncedModifierShortcutsKeepTheirFeatureAndSuggestAccess() {
        let emoji = LauncherFileFormat.json([
            ("search-emoji", .init(shortcut: "double-tap shift", showInLauncher: false))
        ])
        let alias = LauncherFileFormat.json([("search-emoji", .init(alias: "globe"))])
        let windows = WindowManagementFileFormat.json(commandShortcuts: [.leftHalf: "right ctrl"])
        #expect(SettingsSyncSource.setupFeatures(for: .launcherShortcut, value: "cmd+space").isEmpty)
        #expect(
            SettingsSyncSource.setupFeatures(for: .launcherShortcut, value: "double-tap cmd") == [
                .modifierShortcuts
            ])
        #expect(
            SettingsSyncSource.setupFeatures(for: .emojiCommands, value: emoji) == [
                .pane(.emoji), .modifierShortcuts
            ])
        #expect(SettingsSyncSource.setupFeatures(for: .emojiCommands, value: alias) == [.pane(.emoji)])
        #expect(
            SettingsSyncSource.setupFeatures(for: .windowShortcuts, value: windows) == [
                .pane(.windowManagement), .modifierShortcuts
            ])
        #expect(
            SettingsSyncSource.setupFeatures(for: .windowAliases, value: windows) == [
                .pane(.windowManagement)
            ])
    }

    @Test @MainActor func shortcutSyncLeavesUnrecognizedCommandsUntouched() async throws {
        let scratch = try ScratchDefaults("command-shortcuts")
        let hotKeys = HotKeyManager(defaults: scratch.defaults, center: FakeHotKeyCenter())
        let aliases = AliasStore(defaults: scratch.defaults)
        let keys = entryKeys(home: "/Users/a", snippets: "/Users/a/Snippets")
        let command = ExtensionCommandID(extensionID: "hello", command: "greet")
        let current = command.entryID
        let unknown = "extension:hello/greet"
        let source = EntryShortcutSyncSource(
            aliases: aliases, hotKeys: hotKeys, rows: { [current] }, entryKeys: { keys })
        aliases.setAlias("old", for: unknown)
        aliases.setAlias("hello", for: current)
        let snapshot = try #require(await source.snapshot())
        #expect(Set(snapshot.keys) == [current])
        #expect(SetupFeature.owner(of: .extensionCommand(command)) == .pane(.extensions))
        #expect(SyncSourceID(recordName: "extensions.unknown") == nil)
        #expect(SyncSettingScope.category(of: "extensions.showInLauncher") == nil)

        var ledger = SyncLedger()
        ledger.join([.hotkeysAndAliases])
        let name = source.id.recordName(for: unknown)
        _ = ledger.record([unknown: "v1"], of: source.id, now: start, includes: includesAll)
        _ = ledger.willSend(name)
        ledger.didSave(name, systemFields: fields, changeTag: tag)
        let changes = ledger.record(snapshot, of: source.id, now: minute) {
            source.id.category(of: $0) == .hotkeysAndAliases
        }
        #expect(changes == [source.id.recordName(for: current): .save])
        #expect(ledger.entry(named: name)?.isSettled == true)
        _ = await source.apply(SyncChanges(deletions: [unknown]))
        #expect(aliases.alias(for: unknown) == "old")
        #expect(aliases.alias(for: current) == "hello")
    }

    @Test @MainActor func extensionShortcutWithoutAnAliasSurvivesSync() async throws {
        let scratch = try ScratchDefaults("extension-shortcut")
        let hotKeys = HotKeyManager(defaults: scratch.defaults, center: FakeHotKeyCenter())
        let aliases = AliasStore(defaults: scratch.defaults)
        let keys = entryKeys(home: "/Users/a", snippets: "/Users/a/Snippets")
        let command = ExtensionCommandID(extensionID: "hello", command: "greet")
        let action = HotKeyAction.extensionCommand(command)
        let key = command.entryID
        let source = EntryShortcutSyncSource(
            aliases: aliases, hotKeys: hotKeys, rows: { [key] }, entryKeys: { keys })

        hotKeys.setBinding(.doubleGlobe, for: action)
        let snapshot = try #require(await source.snapshot())
        #expect(Set(snapshot.keys) == [key])
        let payload = try #require(await source.payload(for: key))
        hotKeys.setBinding(nil, for: action)
        let deferred = await source.apply(SyncChanges(upserts: [key: payload]))
        #expect(deferred.isEmpty)
        #expect(hotKeys.binding(for: action) == .doubleGlobe)
        #expect(aliases.alias(for: key) == nil)
    }

    @Test @MainActor func syncedContentSuggestsAccessOnlyForSettledModifierShortcuts() async throws {
        let scratch = try ScratchDefaults("synced-modifier-shortcuts")
        let hotKeys = HotKeyManager(defaults: scratch.defaults, center: FakeHotKeyCenter())
        let aliases = AliasStore(defaults: scratch.defaults)
        let keys = entryKeys(home: "/Users/a", snippets: "/Users/a/Snippets")
        let action = HotKeyAction.snippet(id: "/Users/a/Snippets/greeting.md")
        let id = try #require(action.entryID)
        let source = EntryShortcutSyncSource(
            aliases: aliases, hotKeys: hotKeys, rows: { [id] }, entryKeys: { keys })
        hotKeys.setBinding(.doubleGlobe, for: action)
        let versions = await source.snapshot()
        let key = keys.portable(id)
        let name = source.id.recordName(for: key)
        var ledger = SyncLedger()
        _ = ledger.receive(
            name, source: source.id, key: key, modifiedAt: start, changeTag: tag, systemFields: fields)
        #expect(!source.hasSyncedModifierShortcut(in: ledger))
        ledger.didApply(name, localVersion: versions?[key])
        #expect(source.hasSyncedModifierShortcut(in: ledger))
        hotKeys.setBinding(nil, for: action)
        aliases.setAlias("globe", for: id)
        _ = await source.snapshot()
        #expect(!source.hasSyncedModifierShortcut(in: ledger))
    }

    @Test @MainActor func setupSurvivesRelaunchOnlyForSettledNonemptySettings() async throws {
        let preferences = try ScratchDefaults("setup-relaunch")
        let settings = AppSettings(defaults: preferences.defaults, domain: preferences.name)
        let key = SettingsFileKey.notesCommands
        let name = SyncSourceID.settings.recordName(for: key.rawValue)
        var ledger = SyncLedger()
        _ = ledger.receive(
            name, source: .settings, key: key.rawValue, modifiedAt: start, changeTag: tag,
            systemFields: fields)
        #expect(ledger.overview().syncedSettings.isEmpty)
        let value = LauncherFileFormat.json([("show-notes", .init(shortcut: "cmd+n"))])
        let binding = SettingsFileBinding(key, read: { value }, write: { _ in [] })
        let source = SettingsSyncSource(bindings: [binding], commit: { [] }, settings: settings)
        let versions = await source.snapshot()
        ledger.didApply(name, localVersion: versions?[key.rawValue])
        let stored = try JSONEncoder().encode(ledger)
        let restored = try JSONDecoder().decode(SyncLedger.self, from: stored)
        let received = restored.overview().syncedSettings
        #expect(received == [key.rawValue])
        #expect(received.flatMap { source.setup[$0] ?? [] } == [.pane(.notes)])
        #expect(!settings.notesEnabled)
        ledger.forget(.hotkeysAndAliases)
        #expect(ledger.overview().syncedSettings.isEmpty)
    }

    @Test @MainActor func incomingNotesCanInitializeOnlyANewDefaultFolder() async throws {
        let scratch = try ScratchDirectory("join-notes")
        let directory = scratch.url.appending(path: "Notes")
        let store = NotesStore(repository: NotesRepository(notesDirectory: directory))
        let state = CloudSyncStateStore(directory: scratch.url)
        let record = SyncSourceID.notes.recordName(for: "Work.md")
        state.update {
            _ = $0.ledger.receive(
                record, source: .notes, key: "Work.md", modifiedAt: start,
                changeTag: tag, systemFields: fields)
        }
        let unavailable = NoteSyncSource(store: store, syncState: state)
        #expect(await unavailable.snapshot() == nil)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        #expect(!state.state.ledger.hasLocalNotes)
        let source = NoteSyncSource(store: store, syncState: state) { !state.state.ledger.hasLocalNotes }
        #expect(await source.snapshot() == [:])
        let changes = SyncChanges(upserts: ["Work.md": Data("Draft".utf8)])
        #expect(await source.apply(changes).isEmpty)
        let versions = await source.snapshot()
        state.update { $0.ledger.didApply(record, localVersion: versions?["Work.md"]) }
        #expect(state.state.ledger.hasLocalNotes)
        try FileManager.default.moveItem(at: directory, to: scratch.url.appending(path: "Away"))
        #expect(await source.snapshot() == nil)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        #expect(await store.start())
        #expect(await source.snapshot() == nil)
    }

    @Test @MainActor func deferredChangesIdentifyWaitingCategoriesEvenWhenCountsMatch() {
        var state = CloudSyncStateStore.State()
        let name = SyncSourceID.notes.recordName(for: "Work.md")
        state.deferred[name] = .init(key: "Work.md", isDeletion: true)
        #expect(state.waitingCategories == [.notes])
        state.deferred.removeAll()
        #expect(state.waitingCategories.isEmpty)
    }

    @Test func countsDistinguishLocalItemsFromUploadedItems() {
        var ledger = SyncLedger()
        let record = SyncSourceID.notes.recordName(for: "g.md")
        _ = ledger.receive(
            record, source: .notes, key: "g.md", modifiedAt: start, changeTag: tag, systemFields: fields)
        ledger.didApply(record, localVersion: "v1")
        _ = ledger.record(["g.md": "v1", "h.md": "v1"], of: .notes, now: start, includes: includesAll)
        let overview = ledger.overview()
        let local = overview.counts[.notes]?.local
        let uploaded = overview.counts[.notes]?.cloud
        #expect(overview.cloudSources.contains(.notes))
        #expect(local == 2)
        #expect(uploaded == 1)
    }

    @Test(arguments: SettingsFileKey.allCases.filter { $0.name == "enabled" || $0.name == "builtInEnabled" })
    func featureSwitchesStayOnTheirMac(_ key: SettingsFileKey) {
        #expect(SyncSettingScope.category(of: key) == nil)
    }

    @Test(arguments: [
        SettingsFileKey.language, .notesFolder, .snippetsFolder, .dictationModel, .dictationMicrophone,
        .fileSearchScopes, .searchScopes
    ])
    func deviceSpecificSettingsStayOnTheirMac(_ key: SettingsFileKey) {
        #expect(SyncSettingScope.category(of: key) == nil)
    }

    @Test(arguments: [
        (SyncSettingScope.launchAtLoginKey, SyncCategory?.some(.launchAtLogin)), ("future.key", nil)
    ])
    func specialAndUnknownSettingsHaveTheirOwnScope(_ key: String, _ category: SyncCategory?) {
        #expect(SyncSettingScope.category(of: key) == category)
    }

    @Test(arguments: [SettingsFileKey.customWindowSizes, .windowLayouts, .windowRooms])
    func windowLayoutsShareOneCategory(_ key: SettingsFileKey) {
        #expect(SyncSettingScope.category(of: key) == .windowLayouts)
    }

    @Test(arguments: [
        (
            "snippet:/Users/a/Snippets/greeting.md", "snippet:greeting.md",
            "snippet:/Users/b/Dropbox/Snippets/greeting.md"
        ),
        (
            "file:///Users/a/Documents/Plan%20B.pdf", "file:~/Documents/Plan%20B.pdf",
            "file:///Users/b/Documents/Plan%20B.pdf"
        )
    ])
    func homeFilesAndSnippetsUseTheDestinationMacsFolders(
        _ local: String, _ portable: String, _ restored: String
    ) {
        let from = entryKeys(home: "/Users/a", snippets: "/Users/a/Snippets")
        let to = entryKeys(home: "/Users/b", snippets: "/Users/b/Dropbox/Snippets")
        let key = from.portable(local)
        #expect(key == portable)
        #expect(to.local(key) == restored)
    }

    @Test(arguments: ["com.apple.Safari", "snippet:/Elsewhere/x.md"])
    func bundleIDsAndSnippetsOutsideTheFolderAreUnchanged(_ key: String) {
        let keys = entryKeys(home: "/Users/a", snippets: "/Users/a/Snippets")
        #expect(keys.portable(key) == key)
    }

    @Test func deviceLastSeenRoundsToTheHour() {
        let seen = SyncDevice.seen(at: Date(timeIntervalSinceReferenceDate: 7_250))
        #expect(seen == Date(timeIntervalSinceReferenceDate: 7_200))
    }

    private func joinedNotes() -> SyncLedger {
        var ledger = SyncLedger()
        ledger.join([.notes])
        return ledger
    }

    private func entryKeys(home: String, snippets: String) -> SyncEntryKey {
        SyncEntryKey(
            snippetFolder: URL(filePath: snippets, directoryHint: .isDirectory),
            homeDirectory: URL(filePath: home, directoryHint: .isDirectory))
    }
}
