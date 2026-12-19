import CloudKit
import Foundation
import Testing

@testable import Tinycast

extension MigrationsSuite {
    @MainActor
    @Suite("Legacy Extension Sync")
    final class LegacyExtensionSyncTests {
        private let scratch: ScratchDirectory
        private let defaults: ScratchDefaults
        private let store: CloudSyncStateStore
        private lazy var session = makeSession(store, removal: .localAndICloud)
        private let favorites: FavoritesStore
        private let lists: LauncherListSyncSource
        private let command = "extension:weather/show"
        private let native = "extension-command:weather/show"
        private let setting = "extensions.showInLauncher"
        private let installation = "extensions.123456"
        private let listName = SyncSourceID.launcherLists.recordName(for: "favorites")

        init() throws {
            let scratch = try ScratchDirectory("extension-sync")
            let defaults = try ScratchDefaults("extension-sync")
            let favorites = FavoritesStore(defaults: defaults.defaults)
            let lists = LauncherListSyncSource(
                favorites: favorites, fallbacks: FallbackStore(defaults: defaults.defaults),
                entryKeys: { SyncEntryKey(snippetFolder: scratch.url, homeDirectory: scratch.url) })
            let store = CloudSyncStateStore(directory: scratch.url)
            self.scratch = scratch
            self.defaults = defaults
            self.favorites = favorites
            self.lists = lists
            self.store = store
        }

        isolated deinit { store.flush() }

        private func makeSession(
            _ store: CloudSyncStateStore, removal: LegacyExtensionChoice.Removal?
        ) -> CloudSyncSession {
            CloudSyncSession(
                store: store, sources: [lists], legacyExtensionRemoval: removal,
                isEnabled: { !$0.isOptional }, onEvent: { _ in })
        }

        private func record(
            _ name: String, key: String, data: Data = Data(), date: Date = .now
        ) throws -> CKRecord {
            try CloudSyncRecordCodec.record(
                named: name, systemFields: nil, key: key, payload: data, modifiedAt: date,
                assetDirectory: scratch.url)
        }

        @Test(arguments: [false, true])
        func silentUpgradeAndLocalRemovalLeaveCloudRecordsAlone(removedLocally: Bool) async throws {
            if removedLocally {
                LegacyExtensionChoice.confirmRemoval(in: defaults.defaults, includingICloud: false)
            }
            defaults.defaults.set(true, forKey: "iCloudSyncEnabled")
            let session = makeSession(
                store, removal: LegacyExtensionChoice.confirmedRemoval(in: defaults.defaults))
            let records = [
                try record(installation, key: "weather"),
                try record(SyncSourceID.launcherShortcuts.recordName(for: command), key: command),
                try record(SyncSourceID.settings.recordName(for: setting), key: setting)
            ]
            await session.receive(records, deletions: [])
            #expect(store.state.ledger.isEmpty)
            #expect(store.state.deferred.isEmpty)
        }

        @Test func unconfirmedSessionDiscardsOldDeletesButKeepsUnrelatedChanges() throws {
            let note = SyncSourceID.notes.recordName(for: "project")
            store.update { state in
                state.ledger.deleteLegacyExtension(installation)
                _ = state.ledger.record(["project": "v1"], of: .notes, now: .now) { _ in true }
            }
            store.flush()
            let reopened = CloudSyncStateStore(directory: scratch.url)
            defer { reopened.flush() }
            _ = makeSession(reopened, removal: nil)
            #expect(reopened.state.ledger.pendingChanges == [note: .save])
        }

        @Test func existingAndLateRecordsQueueOnlyTargetedDeletesAndRetryAfterReopening() async throws {
            let shortcut = SyncSourceID.launcherShortcuts.recordName(for: command)
            let preference = SyncSourceID.settings.recordName(for: setting)
            let old = [
                try record(installation, key: "weather"),
                try record(shortcut, key: command),
                try record(preference, key: setting)
            ]
            let keep = [
                try record("installedExtensions.1", key: "weather"),
                try record(SyncSourceID.launcherShortcuts.recordName(for: native), key: native),
                try record(
                    SyncSourceID.settings.recordName(for: "extensions.future"), key: "extensions.future"),
                try record(SyncSourceID.launcherShortcuts.recordName(for: "app"), key: command),
                CKRecord(
                    recordType: "Foreign",
                    recordID: CloudSyncRecordCodec.recordID(named: "extensions.foreign")),
                CKRecord(
                    recordType: CloudSyncRecordCodec.recordType,
                    recordID: CKRecord.ID(recordName: "extensions.otherZone"))
            ]
            let retired = [installation, shortcut, preference]
            let expected = Dictionary(uniqueKeysWithValues: retired.map { ($0, SyncLedger.Pending.delete) })
            await session.receive(old + keep, deletions: [])
            #expect(store.state.ledger.pendingChanges == expected)
            store.flush()
            let reopened = CloudSyncStateStore(directory: scratch.url)
            _ = makeSession(reopened, removal: .localAndICloud)
            #expect(reopened.state.ledger.pendingChanges == expected)
            await session.receive([], deletions: retired)
            #expect(store.state.ledger.pendingChanges.isEmpty)
            await session.receive(old, deletions: [])
            #expect(store.state.ledger.pendingChanges == expected)
            store.update { state in
                for name in retired { state.ledger.didDelete(name) }
            }
            #expect(store.state.ledger.pendingChanges.isEmpty)
        }

        @Test func removesDeferredPayloadsAndStaleUploadsWithoutLosingOtherItems() throws {
            let shortcut = SyncSourceID.launcherShortcuts.recordName(for: command)
            let preference = SyncSourceID.settings.recordName(for: setting)
            let note = SyncSourceID.notes.recordName(for: "project")
            for (name, key) in [
                (installation, "weather"), (shortcut, command), (preference, setting), (note, "project")
            ] {
                store.deferArrival(name, key: key, payload: Data(key.utf8))
            }
            store.update { state in
                let shortcuts = [command: "v1", native: "v2"]
                _ = state.ledger.record(shortcuts, of: .launcherShortcuts, now: .now) { _ in true }
                _ = state.ledger.record([setting: "v1"], of: .settings, now: .now) { _ in true }
            }
            store.flush()
            let reopened = CloudSyncStateStore(directory: scratch.url)
            LegacyExtensionSync.clearDeferred(in: reopened)
            reopened.flush()
            #expect(Set(reopened.state.deferred.keys) == [note])
            #expect(reopened.deferredArrivals(of: .notes)[note]?.payload == Data("project".utf8))
            #expect(
                reopened.state.ledger.pendingChanges == [
                    SyncSourceID.launcherShortcuts.recordName(for: native): .save
                ])
            for name in [installation, shortcut, preference] {
                let file = scratch.url.appending(path: "Deferred/" + name)
                #expect(!FileManager.default.fileExists(atPath: file.path))
            }
        }

        @Test func localEditsPreserveCloudOnlyFavoritesAcrossRelaunch() async throws {
            let session = makeSession(store, removal: nil)
            let old = "extension:old/run"
            let mixed = try #require(SyncPayload.encode([command, native, old]))
            await session.receive([try record(listName, key: "favorites", data: mixed)], deletions: [])
            #expect(favorites.keys == [native])
            #expect(store.state.ledger.pendingChanges.isEmpty)
            store.flush()

            let reopened = CloudSyncStateStore(directory: scratch.url)
            defer { reopened.flush() }
            let next = makeSession(reopened, removal: nil)
            let entry = try #require(reopened.state.ledger.entry(named: listName))
            favorites.replace(keys: [native, "new"])
            #expect(await next.payload(for: entry) == SyncPayload.encode([command, native, old, "new"]))
            favorites.replace(keys: [])
            #expect(await next.payload(for: entry) == SyncPayload.encode([command, old]))

            let clean = try #require(SyncPayload.encode([native]))
            await next.receive([try record(listName, key: "favorites", data: clean)], deletions: [])
            #expect(await next.payload(for: entry) == clean)
            #expect(reopened.state.ledger.pendingChanges.isEmpty)
        }

        @Test func aRefetchedMixedListFromTheOldClientDoesNotTriggerAnUpload() throws {
            let mixed = try #require(SyncPayload.encode([command, native]))
            let clean = try #require(SyncPayload.encode([native]))
            store.update { state in
                _ = state.ledger.receive(
                    listName, source: .launcherLists, key: "favorites", modifiedAt: .now,
                    changeTag: "original", systemFields: Data())
                state.ledger.didApply(listName, localVersion: SyncVersion.of(mixed))
                LegacyExtensionSync.preserveFavorites(mixed, in: &state, outcome: .unchanged)
                _ = state.ledger.record(
                    ["favorites": SyncVersion.of(clean)], of: .launcherLists, now: .now
                ) { _ in true }
            }
            #expect(store.state.ledger.pendingChanges.isEmpty)
        }

        @Test(arguments: [true, false])
        func cleansMixedFavoritesEvenWhenTheCleanListAlreadyMatchesLocally(alreadyClean: Bool) async throws {
            let keep = ["app", native, "snippet:one", "file:~/project"]
            let dirty = try #require(SyncPayload.encode([command] + keep + ["extension:old/run"]))
            let clean = try #require(SyncPayload.encode(keep))
            if alreadyClean {
                _ = await lists.apply(SyncChanges(upserts: ["favorites": clean]))
            }
            let incoming = try record(listName, key: "favorites", data: dirty)
            await session.receive([incoming], deletions: [])
            #expect(await lists.payload(for: "favorites") == clean)
            #expect(store.state.ledger.pendingChanges == [listName: .save])
            store.update { state in
                _ = state.ledger.willSend(listName)
                state.ledger.didSave(listName, systemFields: Data(), changeTag: "clean")
            }
            await session.receive([try record(listName, key: "favorites", data: clean)], deletions: [])
            #expect(store.state.ledger.pendingChanges.isEmpty)
            await session.receive([incoming], deletions: [])
            #expect(store.state.ledger.pendingChanges == [listName: .save])
            #expect(await lists.payload(for: "favorites") == clean)
        }

        @Test func allRetiredFavoritesPublishAnEmptyListAndDoNotDeleteFallbacks() async throws {
            let data = try #require(SyncPayload.encode([command]))
            favorites.replace(keys: ["previous"])
            await session.receive([try record(listName, key: "favorites", data: data)], deletions: [])
            #expect(favorites.keys.isEmpty)
            #expect(store.state.ledger.pendingChanges == [listName: .save])
            #expect(await lists.payload(for: "favorites") == SyncPayload.encode([String]()))
            var changes = SyncChanges(upserts: ["favorites": data, "fallbacks": data])
            #expect(LegacyExtensionSync.cleanFavorites(in: &changes, source: .notes) == nil)
            #expect(changes.upserts["favorites"] == data)
            #expect(LegacyExtensionSync.cleanFavorites(in: &changes, source: .launcherLists) == listName)
            #expect(changes.upserts["fallbacks"] == data)
        }

        @Test func olderCloudListCannotReplaceANewerPendingEdit() async throws {
            favorites.replace(keys: [native, "local"])
            let local = try #require(await lists.payload(for: "favorites"))
            store.update {
                let versions = ["favorites": SyncVersion.of(local)]
                _ = $0.ledger.record(versions, of: .launcherLists, now: .now) { _ in true }
            }
            let dirty = try #require(SyncPayload.encode([command, "remote"]))
            let old = try record(listName, key: "favorites", data: dirty, date: .distantPast)
            await session.receive([old], deletions: [])
            #expect(favorites.keys == [native, "local"])
            #expect(store.state.ledger.pendingChanges == [listName: .save])
        }
    }
}
