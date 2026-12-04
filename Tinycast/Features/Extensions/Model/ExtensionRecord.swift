import Foundation

nonisolated extension ExtensionManifest {
    var hasSecrets: Bool { preferences.contains { $0.kind == .secret } }
}

/// What the user set for one extension, apart from its secrets.
nonisolated struct ExtensionRecord: Codable, Sendable, Equatable {
    var preferences: [String: ExtensionWire.Value] = [:]
    /// Don't Update.
    var isPinned = false
    var menuBarCommands: Set<String> = []
    /// Only the commands the user switched; the rest follow their mode.
    var backgroundRefresh: [String: Bool] = [:]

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
        manifest.commands.filter { $0.mode == .menuBar && self[showsInMenuBar: $0.name] }
    }

    /// A hidden menu bar command never refreshes: nothing would draw what it renders.
    func refreshIntervals(of manifest: ExtensionManifest) -> [String: ExtensionManifest.Interval] {
        manifest.commands.reduce(into: [:]) { intervals, command in
            guard let interval = command.interval, self[refreshes: command.name, mode: command.mode],
                command.mode != .menuBar || self[showsInMenuBar: command.name]
            else { return }
            intervals[command.name] = interval
        }
    }

    /// What `start` carries: the declared preferences whose value their kind still accepts.
    func values(
        for preferences: [ExtensionManifest.Preference], secrets: [String: String]
    ) -> [String: ExtensionWire.Value] {
        preferences.reduce(into: [:]) { $0[$1.name] = value(of: $1, secrets: secrets) }
    }

    /// An unset checkbox is off, so it is never missing.
    func lacksRequired(_ preferences: [ExtensionManifest.Preference], secrets: [String: String]) -> Bool {
        preferences.contains {
            $0.isRequired && $0.kind != .checkbox && value(of: $0, secrets: secrets) == nil
        }
    }

    private func value(
        of preference: ExtensionManifest.Preference, secrets: [String: String]
    ) -> ExtensionWire.Value? {
        switch (preference.kind, preferences[preference.name]) {
        case (.text, .text(let text)?) where !text.isEmpty: .text(text)
        case (.checkbox, .bool(let isOn)?): .bool(isOn)
        case (.dropdown(let options), .text(let choice)?) where options.contains(choice): .text(choice)
        case (.secret, _): secrets[preference.name].flatMap { $0.isEmpty ? nil : .text($0) }
        default: nil
        }
    }
}
