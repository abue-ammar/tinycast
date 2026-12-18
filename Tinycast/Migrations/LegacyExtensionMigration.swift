import Foundation

enum LegacyExtensionMigration {
    private static let retiredDefaults: Set<String> = [
        "extensionsShowInLauncher", "extensionPackageManager", "extensionCustomSearchPaths",
        "extensionAppearances", "boundExtensionCommandEntryIDs", "raycastBackupNoticeAcknowledged"
    ]

    static func isEntry(_ key: String) -> Bool {
        key.hasPrefix("extension:")
    }

    static func keepingCurrent(_ keys: [String]) -> [String] {
        keys.filter { !isEntry($0) }
    }

    static func keepingCurrent<Value>(_ values: [String: Value]) -> [String: Value] {
        values.filter { !isEntry($0.key) }
    }

    static func removePreferences(from defaults: UserDefaults) {
        #if DEBUG
            // A new choice in the developer pane must survive a relaunch.
            let reset = "didResetLegacyExtensionConsent"
            if !defaults.bool(forKey: reset) {
                defaults.removeObject(forKey: "extensionsEnabled")
                defaults.set(true, forKey: reset)
            }
        #else
            defaults.removeObject(forKey: "extensionsEnabled")
        #endif
        for key in defaults.dictionaryRepresentation().keys
        where retiredDefaults.contains(key) || key.hasPrefix("hotkey.extensionCommand.extension:")
            || (key.hasPrefix("NSStatusItem ") && key.contains(" extension:"))
        {
            defaults.removeObject(forKey: key)
        }
        for key in ["favoriteApps", "hiddenLauncherItems"] {
            removeValues(from: defaults, key: key, matching: isEntry)
        }
        if let aliases = defaults.dictionary(forKey: "launcherAliases"), aliases.keys.contains(where: isEntry)
        {
            defaults.set(keepingCurrent(aliases), forKey: "launcherAliases")
        }
        removeValues(from: defaults, key: "hiddenLauncherKinds") { $0 == "extensionCommand" }
        for key in ["iCloudSyncDisabledCategories", "iCloudSyncOptedInCategories"] {
            removeValues(from: defaults, key: key) { $0 == "extensions" }
        }
    }

    private static func removeValues(
        from defaults: UserDefaults, key: String, matching matches: (String) -> Bool
    ) {
        guard let values = defaults.stringArray(forKey: key), values.contains(where: matches) else { return }
        defaults.set(values.filter { !matches($0) }, forKey: key)
    }

    static func cleanedSettings(_ data: Data) -> Data? {
        guard var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            var section = root["extensions"] as? [String: Any]
        else { return nil }
        let count = section.count
        section.removeValue(forKey: "showInLauncher")
        section.removeValue(forKey: "enabled")
        guard section.count != count else { return nil }
        root["extensions"] = section.isEmpty ? nil : section
        return try? JSONSerialization.data(
            withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }
}
