import Foundation
import Testing

@testable import Tinycast

extension MigrationsSuite {
    @MainActor
    @Suite("Legacy Extension Migration")
    struct LegacyExtensionMigrationTests {
        private let retired = "extension:weather/show"
        private let native = "extension-command:weather/show"

        @Test(arguments: [true, false, nil] as [Bool?])
        func preservesTheExtensionSwitchAcrossLaunches(enabled: Bool?) throws {
            let scratch = try ScratchDefaults("extension-switch")
            let defaults = scratch.defaults
            if let enabled { defaults.set(enabled, forKey: "extensionsEnabled") }

            LegacyExtensionMigration.removePreferences(from: defaults)
            #expect(defaults.object(forKey: "extensionsEnabled") as? Bool == enabled)
            let settings = AppSettings(defaults: defaults, domain: scratch.name)
            #expect(settings.extensionsEnabled == (enabled ?? false))

            settings.extensionsEnabled.toggle()
            LegacyExtensionMigration.removePreferences(from: defaults)
            let reopened = AppSettings(defaults: defaults, domain: scratch.name)
            #expect(reopened.extensionsEnabled == settings.extensionsEnabled)
        }

        @Test(arguments: [true, false])
        func clearsOnlyRetiredPreferencesAndLauncherState(enabled: Bool) throws {
            let scratch = try ScratchDefaults("extension-cleanup")
            let defaults = scratch.defaults
            let obsolete = [
                "extensionsShowInLauncher", "extensionPackageManager",
                "extensionCustomSearchPaths", "extensionAppearances", "raycastBackupNoticeAcknowledged",
                "boundExtensionCommandEntryIDs", "hotkey.extensionCommand." + retired,
                "NSStatusItem Preferred Position " + retired, "NSStatusItem Visible " + retired
            ]
            for key in obsolete { defaults.set(enabled, forKey: key) }
            let kept = [
                "hotkey.extensionCommand.weather/show", "NSStatusItem Preferred Position " + native,
                "extensionsEnabledForAnotherFeature", "iCloudSyncEnabled"
            ]
            for key in kept { defaults.set(true, forKey: key) }
            defaults.set([native], forKey: "boundExtensionCommandIDs")
            defaults.set(["app", retired, native], forKey: "favoriteApps")
            defaults.set([retired, native], forKey: "hiddenLauncherItems")
            defaults.set(["application", "extensionCommand"], forKey: "hiddenLauncherKinds")
            defaults.set([retired: "old", native: "new", "app": "extension:keep"], forKey: "launcherAliases")
            for key in ["iCloudSyncDisabledCategories", "iCloudSyncOptedInCategories"] {
                defaults.set(["notes", "extensions", "installedExtensions"], forKey: key)
            }

            LegacyExtensionMigration.removePreferences(from: defaults)
            LegacyExtensionMigration.removePreferences(from: defaults)

            for key in obsolete { #expect(defaults.object(forKey: key) == nil) }
            for key in kept { #expect(defaults.bool(forKey: key)) }
            #expect(defaults.stringArray(forKey: "boundExtensionCommandIDs") == [native])
            #expect(FavoritesStore(defaults: defaults).keys == ["app", native])
            let visibility = VisibilityStore(defaults: defaults)
            #expect(visibility.hiddenItemKeys == [native])
            #expect(visibility.disabledKinds == ["application"])
            #expect(AliasStore(defaults: defaults).aliases == [native: "new", "app": "extension:keep"])
            for key in ["iCloudSyncDisabledCategories", "iCloudSyncOptedInCategories"] {
                #expect(defaults.stringArray(forKey: key) == ["notes", "installedExtensions"])
            }
        }

        @Test func oldSettingsAreRemovedWithoutDiscardingUnknownSettings() throws {
            let scratch = try ScratchDirectory("extension-settings")
            let file = scratch.url.appending(path: "settings.json")
            let original = Data(
                """
                {"extensions":{"showInLauncher":true,"enabled":true,"future":"keep"},
                 "other":{"enabled":true},"future":42}
                """.utf8)
            try original.write(to: file)
            let repository = SettingsFileRepository(fileURL: file, bindings: [])
            repository.start(importing: true)
            let data = try Data(contentsOf: file)
            let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(json["extensions"] as? [String: String] == ["future": "keep"])
            #expect(json["other"] as? [String: Bool] == ["enabled": true])
            #expect(json["future"] as? Int == 42)
            #expect(LegacyExtensionMigration.cleanedSettings(data) == nil)
            #expect(LegacyExtensionMigration.cleanedSettings(Data("{".utf8)) == nil)
            let only = Data(#"{"extensions":{"showInLauncher":false}}"#.utf8)
            let stripped = try #require(LegacyExtensionMigration.cleanedSettings(only))
            let parsed = try SettingsFileFormat.parse(stripped)
            #expect(parsed.issues.isEmpty && parsed.values.isEmpty)
        }

        @Test func removesExpiredAndLiveHistoryFromDiskInOneWrite() async throws {
            let scratch = try ScratchDirectory("extension-ranking")
            let url = scratch.url.appending(path: "ranking.json")
            let live = LauncherVisit(anchor: .distantFuture, openedAt: .now, searchTerms: ["city"])
            let expired = LauncherVisit(anchor: .distantPast, openedAt: .distantPast, searchTerms: [])
            try JSONEncoder().encode([retired: expired, "extension:other/run": live, native: live]).write(
                to: url)
            let ranking = LauncherRankingStore(fileURL: url)
            #expect(ranking.visits == [native: live])
            await ranking.flush()
            let stored = try JSONDecoder().decode([String: LauncherVisit].self, from: Data(contentsOf: url))
            #expect(stored == [native: live])
        }
    }
}
