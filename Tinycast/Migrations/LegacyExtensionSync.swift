import CloudKit
import Foundation

enum LegacyExtensionSync {
    static let catalogKey = "remove-legacy-extensions"
    private static let setting = SyncSourceID.settings.recordName(for: "extensions.showInLauncher")
    private static let favorites = "favorites"

    static func isRecord(_ name: String, key: @autoclosure () -> String? = nil) -> Bool {
        if name.hasPrefix("extensions.") { return !name.contains("/") }
        if name == setting { return true }
        guard name.hasPrefix("launcherShortcuts."), let key = key(), LegacyExtensionMigration.isEntry(key)
        else {
            return false
        }
        return name == SyncSourceID.launcherShortcuts.recordName(for: key)
    }

    static func shouldDelete(_ record: CKRecord) -> Bool {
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
        return source.recordName(for: favorites)
    }
}
