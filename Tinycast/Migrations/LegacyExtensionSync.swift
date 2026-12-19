import CloudKit
import Foundation

enum LegacyExtensionSync {
    struct Favorite: Codable, Sendable {
        let index: Int
        let key: String
    }

    static let catalogKey = "remove-legacy-extensions"
    private static let setting = SyncSourceID.settings.recordName(for: "extensions.showInLauncher")
    static let favorites = "favorites"
    static let favoritesRecord = SyncSourceID.launcherLists.recordName(for: favorites)

    @MainActor
    static func prepare(_ store: CloudSyncStateStore, removeFromCloud: Bool) {
        if removeFromCloud, store.state.legacyExtensionFavorites != nil {
            store.update { $0.legacyExtensionFavorites = nil }
        }
        if !removeFromCloud, !store.state.ledger.legacyExtensionDeletes.isEmpty {
            store.update { state in
                // The engine checkpoint can also hold the queued deletions.
                state.engine = nil
                for name in state.ledger.legacyExtensionDeletes { state.ledger.didDelete(name) }
            }
        }
    }

    static func isRecord(_ name: String, key: @autoclosure () -> String? = nil) -> Bool {
        if name.hasPrefix("extensions.") { return !name.contains("/") }
        if name == setting { return true }
        guard name.hasPrefix("launcherShortcuts."), let key = key(), LegacyExtensionMigration.isEntry(key)
        else {
            return false
        }
        return name == SyncSourceID.launcherShortcuts.recordName(for: key)
    }

    static func isRecord(_ record: CKRecord) -> Bool {
        guard record.recordType == CloudSyncRecordCodec.recordType,
            record.recordID.zoneID == CloudSyncRecordCodec.zoneID
        else { return false }
        return isRecord(record.recordID.recordName, key: CloudSyncRecordCodec.key(of: record))
    }

    @MainActor
    static func clearDeferred(in store: CloudSyncStateStore) {
        let names = store.state.deferred.compactMap { name, deferred in
            isRecord(name, key: deferred.key) ? name : nil
        }
        store.clearDeferred(names)
    }

    static func cleanFavorites(in changes: inout SyncChanges, source: SyncSourceID) -> String? {
        guard source == .launcherLists, let data = changes.upserts[favorites],
            let keys = SyncPayload.decode([String].self, from: data),
            keys.contains(where: LegacyExtensionMigration.isEntry),
            let clean = SyncPayload.encode(LegacyExtensionMigration.keepingCurrent(keys))
        else { return nil }
        changes.upserts[favorites] = clean
        return favoritesRecord
    }

    static func preserveFavorites(
        _ payload: Data, in state: inout CloudSyncStateStore.State, outcome: SyncLedger.Incoming
    ) {
        guard let keys = SyncPayload.decode([String].self, from: payload) else { return }
        let retained = keys.enumerated().compactMap { index, key in
            LegacyExtensionMigration.isEntry(key) ? Favorite(index: index, key: key) : nil
        }
        state.legacyExtensionFavorites = retained.isEmpty ? nil : retained
        // An unchanged record can still have the older client's unfiltered local version.
        guard outcome == .unchanged, !retained.isEmpty,
            state.ledger.entry(named: favoritesRecord)?.version == SyncVersion.of(payload),
            let local = SyncPayload.encode(LegacyExtensionMigration.keepingCurrent(keys))
        else { return }
        state.ledger.didApply(favoritesRecord, localVersion: SyncVersion.of(local))
    }

    static func restoring(_ retained: [Favorite], to payload: Data) -> Data? {
        guard var keys = SyncPayload.decode([String].self, from: payload) else { return nil }
        for favorite in retained where favorite.index >= 0 {
            keys.insert(favorite.key, at: min(favorite.index, keys.count))
        }
        return SyncPayload.encode(keys)
    }
}
