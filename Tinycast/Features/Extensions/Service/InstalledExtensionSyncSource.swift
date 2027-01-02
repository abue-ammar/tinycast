import Foundation

/// The key is a Store ID. Each Mac chooses and verifies its own release.
@MainActor
final class InstalledExtensionSyncSource: SyncSource {
    let id = SyncSourceID.installedExtensions
    private let store: InstalledExtensionStore
    private let installer: ExtensionInstaller
    private let bundles: () -> [String: ExtensionBundle]?
    private let index: () -> ExtensionIndex?
    private let isRequested: (String) -> Bool
    private let preferencesChanged: (String) -> Void
    private let uninstall: @MainActor (String) async -> Bool

    init(
        store: InstalledExtensionStore, installer: ExtensionInstaller,
        bundles: @escaping () -> [String: ExtensionBundle]?, index: @escaping () -> ExtensionIndex?,
        isRequested: @escaping (String) -> Bool, preferencesChanged: @escaping (String) -> Void,
        uninstall: @escaping @MainActor (String) async -> Bool
    ) {
        self.store = store
        self.installer = installer
        self.bundles = bundles
        self.index = index
        self.isRequested = isRequested
        self.preferencesChanged = preferencesChanged
        self.uninstall = uninstall
    }

    func observe() {
        _ = bundles()
        _ = index()
        _ = store.records
    }

    func snapshot() async -> [String: String]? {
        guard let bundles = bundles() else { return nil }
        return SyncPayload.snapshot(bundles.compactMapValues { item($0) })
    }

    func payload(for key: String) async -> Data? {
        guard let bundle = bundles()?[key], let item = item(bundle) else { return nil }
        return SyncPayload.encode(item)
    }

    private func item(_ bundle: ExtensionBundle) -> Payload? {
        guard bundle.origin == .store else { return nil }
        return Payload(store.record(for: bundle.id), manifest: bundle.manifest)
    }

    func apply(_ changes: SyncChanges) async -> Set<String> {
        var deferred = Set<String>()
        for (key, data) in changes.upserts {
            guard let payload = SyncPayload.decode(Payload.self, from: data),
                let bundles = bundles(), installer.states[key] != .removing
            else {
                deferred.insert(key)
                continue
            }
            guard let bundle = bundles[key] else {
                // Publishing the verified bundle retries the arrival with its local manifest.
                if let entry = index()?.entry(for: key) {
                    installer.restore(entry) { [isRequested] in isRequested(key) }
                }
                deferred.insert(key)
                continue
            }
            guard bundle.origin == .store else {
                deferred.insert(key)
                continue
            }
            let current = store.record(for: key)
            let updated = payload.applying(to: current, manifest: bundle.manifest)
            guard current != updated else { continue }
            do {
                try store.save(updated, for: key)
                if current.isPinned != updated.isPinned { installer.pinChanged(for: key) }
                if current.preferences != updated.preferences { preferencesChanged(key) }
            } catch {
                deferred.insert(key)
            }
        }
        for key in changes.deletions {
            guard let bundles = bundles() else {
                deferred.insert(key)
                continue
            }
            guard bundles[key]?.origin == .store else { continue }
            if !(await uninstall(key)) { deferred.insert(key) }
        }
        return deferred
    }

    private struct Payload: Codable {
        let isPinned: Bool
        let menuBarCommands: [String]
        let backgroundRefresh: [String: Bool]
        let preferences: [String: ExtensionWire.Value]

        init(_ record: ExtensionRecord, manifest: ExtensionManifest) {
            isPinned = record.isPinned
            menuBarCommands = record.menuBarCommands.sorted()
            backgroundRefresh = record.backgroundRefresh
            preferences = Self.portablePreferences(in: record, manifest: manifest)
        }

        func applying(to current: ExtensionRecord, manifest: ExtensionManifest) -> ExtensionRecord {
            var updated = current
            updated.isPinned = isPinned
            updated.menuBarCommands = Set(menuBarCommands)
            updated.backgroundRefresh = backgroundRefresh
            let incoming = ExtensionRecord(preferences: preferences)
            let validated = Self.portablePreferences(in: incoming, manifest: manifest)
            // Ignore unsupported choices from another release. Omitted values are intentional resets.
            for key in Self.portablePreferences(in: current, manifest: manifest).keys
            where preferences[key] == nil {
                updated.preferences[key] = nil
            }
            updated.preferences.merge(validated) { $1 }
            return updated
        }

        /// A preference can change kind between releases. Check both directions against this Mac's copy.
        private static func portablePreferences(
            in record: ExtensionRecord, manifest: ExtensionManifest
        ) -> [String: ExtensionWire.Value] {
            var values: [String: ExtensionWire.Value] = [:]
            func collect(_ preferences: [ExtensionManifest.Preference], command: String?) {
                for preference in preferences {
                    switch preference.kind {
                    case .secret, .file, .folder: continue
                    case .text, .application, .dropdown, .checkbox:
                        let key = ExtensionRecord.preferenceKey(preference.name, command: command)
                        if let value = record.preferences[key],
                            value == record.value(of: preference, command: command)
                        {
                            values[key] = value
                        }
                    }
                }
            }
            collect(manifest.preferences, command: nil)
            for command in manifest.commands {
                collect(command.preferences ?? [], command: command.name)
            }
            return values
        }
    }
}
