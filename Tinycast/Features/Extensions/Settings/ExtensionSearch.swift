import Foundation

extension ExtensionManifest {
    /// Index declarations only. A user's values and credentials never enter Settings search.
    func settingsEntries(aliases: [String: String]) -> [SettingsSearchEntry] {
        var entries = [
            SettingsSearchEntry(
                page: ExtensionPage(id: id), title: name, parent: SettingsTab.extensions.title,
                keywords: [author.name, "commands", "extension"]),
            SettingsSearchEntry(
                page: ExtensionPage(id: id, section: .about), title: SettingsTab.about.title,
                parent: name, keywords: ["permissions", "uninstall", "version"])
        ]
        if let preferencesPage {
            entries.append(
                SettingsSearchEntry(
                    page: preferencesPage,
                    title: String(localized: "Preferences"), parent: name, keywords: ["settings"]))
        }
        func appendPreferences(_ preferences: [Preference], command: Command? = nil) {
            for preference in preferences {
                let target = ExtensionPage(
                    id: id, section: .preferences,
                    command: command?.name, preference: preference.name)
                entries.append(
                    SettingsSearchEntry(
                        page: target, title: preference.title,
                        parent: command.map { "\(name) › \($0.title)" } ?? name,
                        keywords: [preference.name]))
            }
        }
        appendPreferences(preferences)
        for command in commands {
            let entryID = ExtensionCommandID(extensionID: id, command: command.name).entryID
            var keywords = (command.keywords ?? []) + ["alias", "shortcut", "hotkey"]
            if let alias = aliases[entryID] { keywords.append(alias) }
            if command.mode == .menuBar { keywords.append(String(localized: "Menu Bar")) }
            entries.append(
                SettingsSearchEntry(
                    page: ExtensionPage(id: id, command: command.name), title: command.title,
                    parent: name, keywords: keywords))
            appendPreferences(command.preferences ?? [], command: command)
        }
        return entries
    }
}
