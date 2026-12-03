import Foundation
import Testing

@testable import Tinycast

struct RaycastExtensionsMigrationTests {
    private let scratch: ScratchDirectory
    private let preferences: ScratchDefaults

    init() throws {
        scratch = try ScratchDirectory("raycast-extensions-migration")
        preferences = try ScratchDefaults("raycast-extensions-migration")
    }

    private func run(settingsFile: URL? = nil) {
        RaycastExtensionsMigration.run(
            defaults: preferences.defaults, supportDirectory: scratch.url.appending(path: "support"),
            settingsFile: settingsFile)
    }

    // MARK: Preferences

    @Test(arguments: [
        "extensionsShowInLauncher", "extensionPackageManager", "extensionCustomSearchPaths",
        "extensionAppearances", "boundExtensionCommandEntryIDs",
        "hotkey.extensionCommand.extension:weather/forecast",
        "NSStatusItem Visible extension:weather/temperature",
        "NSStatusItem Preferred Position extension:weather/temperature"
    ])
    func aRetiredDefaultGoes(_ key: String) {
        preferences.defaults.set(true, forKey: key)
        run()
        #expect(preferences.defaults.object(forKey: key) == nil)
    }

    @Test(arguments: [
        "hotkey.quicklink.1", "NSStatusItem Visible Item-0", "launcherAliases", "extensionsEnabled",
        "boundExtensionCommandIDs", "hotkey.extensionCommand.hello/greet"
    ])
    func anyOtherDefaultStays(_ key: String) {
        preferences.defaults.set(true, forKey: key)
        run()
        #expect(preferences.defaults.object(forKey: key) != nil)
    }

    // MARK: settings.json

    @Test func theSettingsFileLosesOnlyTheRetiredKey() throws {
        let file = scratch.url.appending(path: "settings.json")
        let json =
            #"{"quicklinks": {"enabled": false}, "extensions": {"enabled": true, "showInLauncher": true}}"#
        try Data(json.utf8).write(to: file)
        run(settingsFile: file)
        let rewritten = try SettingsFileFormat.parse(Data(contentsOf: file))
        #expect(rewritten.issues.isEmpty)
        #expect(rewritten.values == [.quicklinksEnabled: .bool(false), .extensionsEnabled: .bool(true)])
    }

    @Test(arguments: [
        #"{"extensions": {"showInLauncher": true}, "bogus": {}}"#,
        #"{"quicklinks": {"enabled": false}, "extensions": {"enabled": true}}"#
    ])
    func aSettingsFileWithOtherProblemsOrNoRetiredKeyIsLeftAsWritten(_ json: String) {
        #expect(RaycastExtensionsMigration.strippingRetiredKey(Data(json.utf8)) == nil)
    }

    // MARK: Files

    @Test func onlyTheRuntimesOwnFilesAreRemovedHoweverOftenItRuns() throws {
        for folder in ["extensions/weather", "extension-data", "extension-support", "CloudSync"] {
            try FileManager.default.createDirectory(
                at: scratch.url.appending(path: folder), withIntermediateDirectories: true)
        }
        for file in ["extension-commands.json", "extension-versions.json", "notes.json"] {
            try Data("{}".utf8).write(to: scratch.url.appending(path: file))
        }
        for _ in 0..<2 {
            RaycastExtensionsMigration.removeFiles(in: scratch.url)
            let left = try FileManager.default.contentsOfDirectory(atPath: scratch.url.path)
            #expect(Set(left) == ["CloudSync", "notes.json"])
        }
    }

    // MARK: Launcher keys and iCloud

    @Test func onlyTheRuntimesLauncherKeysAreRetired() {
        let retired = RaycastExtensionsMigration.retiredEntries(
            in: ["extension:weather/forecast", "/Applications/Safari.app", "extension-command:hello/greet"],
            ["quicklink:1", "extension:weather/forecast", "extension:notes/new"])
        #expect(retired == ["extension:weather/forecast", "extension:notes/new"])
    }

    @Test(arguments: [
        (SyncSourceID.launcherShortcuts, "extension:weather/forecast", true),
        (.launcherShortcuts, "extension-command:hello/greet", false),
        (.notes, "extension:weather/forecast", false)
    ])
    func onlyTheRuntimesSyncedShortcutsAreRetired(_ source: SyncSourceID, _ key: String, _ isRetired: Bool) {
        #expect(RaycastExtensionsMigration.isRetiredEntry(source, key: key) == isRetired)
    }

    @Test(arguments: [
        ("extensions.0a1b2c", true),
        (SyncSourceID.settings.recordName(for: "extensions.showInLauncher"), true),
        ("notes.0a1b2c", false), ("launcherShortcuts.0a1b2c", false),
        (SyncSourceID.settings.recordName(for: "quicklinks.enabled"), false)
    ])
    func onlyTheRuntimesRecordsAreRetired(_ recordName: String, _ isRetired: Bool) {
        #expect(RaycastExtensionsMigration.isRetiredRecord(recordName) == isRetired)
    }
}
