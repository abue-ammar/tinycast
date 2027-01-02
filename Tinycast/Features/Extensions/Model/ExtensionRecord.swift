import Foundation

nonisolated extension ExtensionManifest {
    var hasSecrets: Bool {
        preferences.contains { $0.kind == .secret }
            || commands.contains { $0.preferences?.contains { $0.kind == .secret } == true }
    }
}

/// What the user set for one extension, apart from its secrets.
nonisolated struct ExtensionRecord: Codable, Sendable, Equatable {
    struct FilePreference: Codable, Sendable, Equatable {
        let title: String
        let bookmark: ExtensionFileBookmark
    }

    var preferences: [String: ExtensionWire.Value] = [:]
    var filePreferences: [String: FilePreference]?
    private(set) var disabled: Bool?
    var isPinned = false
    /// Local history for the installed version. Initial installs and sync never set this.
    var lastUpdatedAt: Date?
    var menuBarCommands: Set<String> = []
    /// Only the commands the user switched; the rest follow their mode.
    var backgroundRefresh: [String: Bool] = [:]

    var isEnabled: Bool {
        get { disabled != true }
        set { disabled = newValue ? nil : true }
    }

    subscript(text preference: String) -> String {
        get {
            guard case .text(let text)? = preferences[preference] else { return "" }
            return text
        }
        set { preferences[preference] = newValue.isEmpty ? nil : .text(newValue) }
    }

    subscript(isOn preference: String) -> Bool {
        get { preferences[preference] == .bool(true) }
        set { preferences[preference] = .bool(newValue) }
    }

    subscript(showsInMenuBar command: String) -> Bool {
        get { menuBarCommands.contains(command) }
        set {
            if newValue {
                menuBarCommands.insert(command)
            } else {
                menuBarCommands.remove(command)
            }
        }
    }

    /// A menu bar command needs it to stay current; a `no-view` one would act without being asked.
    subscript(refreshes command: String, mode mode: ExtensionManifest.Command.Mode) -> Bool {
        get { backgroundRefresh[command] ?? (mode == .menuBar) }
        set { backgroundRefresh[command] = newValue }
    }

    func shownMenuBarCommands(of manifest: ExtensionManifest) -> [ExtensionManifest.Command] {
        guard isEnabled else { return [] }
        return manifest.commands.filter { $0.mode == .menuBar && self[showsInMenuBar: $0.name] }
    }

    /// A hidden menu bar command never refreshes: nothing would draw what it renders.
    func refreshIntervals(of manifest: ExtensionManifest) -> [String: ExtensionManifest.Interval] {
        guard isEnabled else { return [:] }
        return manifest.commands.reduce(into: [:]) { intervals, command in
            guard let interval = command.interval, self[refreshes: command.name, mode: command.mode],
                command.mode != .menuBar || self[showsInMenuBar: command.name]
            else { return }
            intervals[command.name] = interval
        }
    }

    static func preferenceKey(_ name: String, command: String?) -> String {
        command.map { "\($0)/\(name)" } ?? name
    }

    subscript(file key: String) -> FilePreference? {
        get { filePreferences?[key] }
        set {
            var files = filePreferences ?? [:]
            files[key] = newValue
            filePreferences = files.isEmpty ? nil : files
        }
    }

    func values(
        for preferences: [ExtensionManifest.Preference], command: String? = nil, secrets: [String: String]
    ) -> [String: ExtensionWire.Value] {
        preferences.reduce(into: [:]) { values, preference in
            values[preference.name] = value(of: preference, command: command, secrets: secrets)
        }
    }

    func lacksRequired(
        _ preferences: [ExtensionManifest.Preference], command: String? = nil, secrets: [String: String]
    ) -> Bool {
        preferences.contains {
            $0.isRequired && $0.kind != .checkbox && value(of: $0, command: command, secrets: secrets) == nil
        }
    }

    func value(
        of preference: ExtensionManifest.Preference, command: String? = nil, secrets: [String: String] = [:]
    ) -> ExtensionWire.Value? {
        let key = Self.preferenceKey(preference.name, command: command)
        switch (preference.kind, preferences[key]) {
        case (.text, .text(let text)?) where text.contains(where: { !$0.isWhitespace }): return .text(text)
        case (.checkbox, .bool(let isOn)?): return .bool(isOn)
        case (.dropdown(let options), .text(let choice)?) where options.contains(choice): return .text(choice)
        case (.application, .text(let id)?) where !id.isEmpty: return .text(id)
        case (.secret, _): return secrets[key].flatMap { $0.isEmpty ? nil : .text($0) }
        case (.file, _), (.folder, _):
            guard let bookmark = self[file: key]?.bookmark, bookmark.isFolder == (preference.kind == .folder)
            else { return nil }
            return .file(
                .init(selection: preference.name, preferenceScope: command == nil ? .extensionWide : .command)
            )
        default: return preference.defaultValue
        }
    }
}
