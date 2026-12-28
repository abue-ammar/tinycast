/// A Settings destination shared by the launcher, sidebar, search and history.
nonisolated struct ExtensionPage: Hashable, Codable, Sendable {
    enum Section: String, Codable, Sendable {
        case commands, preferences, about
    }

    let id: String
    var section: Section = .commands
    var command: String?
    var preference: String?
}

nonisolated extension ExtensionManifest.Command {
    var hasSettings: Bool { mode == .menuBar || interval != nil || preferences?.isEmpty == false }
}

nonisolated extension ExtensionManifest {
    var preferencesPage: ExtensionPage? {
        if !preferences.isEmpty { return ExtensionPage(id: id, section: .preferences) }
        guard let command = commands.first(where: \.hasSettings) else { return nil }
        return ExtensionPage(id: id, section: .preferences, command: command.name)
    }
}

nonisolated extension ExtensionRecord {
    func missingSettings(
        for manifest: ExtensionManifest, command: ExtensionManifest.Command, secrets: [String: String]
    ) -> ExtensionPage? {
        if lacksRequired(manifest.preferences, secrets: secrets) {
            return ExtensionPage(id: manifest.id, section: .preferences)
        }
        if lacksRequired(command.preferences ?? [], command: command.name, secrets: secrets) {
            return ExtensionPage(id: manifest.id, section: .preferences, command: command.name)
        }
        return nil
    }
}
