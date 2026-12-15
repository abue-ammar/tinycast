import AppKit
import Foundation

enum RaycastImportReader {
    static func read(file: URL, passphrase: String) throws -> RaycastImport.Result {
        try map(RaycastDecoder.decrypt(try Data(contentsOf: file), passphrase: passphrase))
    }

    static func map(_ decrypted: Data) throws -> RaycastImport.Result {
        guard let json = try? JSONSerialization.jsonObject(with: decrypted) as? [String: Any] else {
            throw RaycastImportError.corrupt
        }
        var backup = SettingsBackup()
        var skipped = RaycastImport.SkippedShortcuts()
        backup.settings = mapSettings(json, skipped: &skipped)
        backup.hotkeys = mapHotkeys(json, skipped: &skipped)
        backup.favoriteApps = mapFavorites(json)
        backup.launcherAliases = mapAliases(json)
        let (clipboard, missing) = RaycastClipboardImport.parse(
            json["clipboardHistory"], now: Date.init,
            fileExists: { FileManager.default.fileExists(atPath: $0) })
        let snippets = RaycastSnippetImport.parse(
            (json["snippets"] as? [String: Any])?["snippets"])
        let quicklinks = RaycastQuicklinkImport.parse(json["quicklinks"])
        return RaycastImport.Result(
            backup: backup,
            clipboard: clipboard,
            snippets: snippets,
            quicklinks: quicklinks,
            missingImages: missing, skipped: skipped)
    }

    /// Raycast's hyper key code → ours; nothing maps to `.none`, so none is cleared.
    private static let hyperKeyCodes: [String: HyperKeyPhysicalKey] = [
        "caps_lock": .capsLock,
        "left_control": .leftControl,
        "left_shift": .leftShift,
        "left_option": .leftOption,
        "left_command": .leftCommand,
        "right_control": .rightControl,
        "right_shift": .rightShift,
        "right_option": .rightOption,
        "right_command": .rightCommand
    ]

    private static func mapSettings(
        _ json: [String: Any], skipped: inout RaycastImport.SkippedShortcuts
    ) -> SettingsBackup.SettingsData? {
        let general = (json["settings"] as? [String: Any])?["general"] as? [String: Any]
        var data = SettingsBackup.SettingsData()
        var mapped = false
        if let openAtLogin = general?["openAtLogin"] as? Bool {
            data.launchAtLogin = openAtLogin
            mapped = true
        }
        if let code = general?["hyperKeyCode"] as? String, !code.isEmpty, code != "none" {
            if let key = hyperKeyCodes[code] {
                data.hyperKey = key.rawValue
                data.hyperKeyIncludesShift = general?["hyperKeyIncludeShift"] as? Bool
                mapped = true
            } else {
                skipped.unsupportedHyperKey = true
            }
        }
        if let showInMenuBar = general?["showInMenuBar"] as? Bool {
            data.showInMenuBar = showInMenuBar
            mapped = true
        }
        if let tone = mapSkinTone(json) {
            data.emojiSkinTone = tone
            mapped = true
        }
        // Exact-match only: a timeout outside our option set is skipped, not clamped.
        if let secs = general?["popToRootTimeout"] as? Int,
            let timeout = PopToRootTimeout(rawValue: secs)
        {
            data.popToRootSeconds = timeout.rawValue
            mapped = true
        }
        // Raycast's window mode is a string; we only have the compact toggle.
        if let mode = general?["windowMode"] as? String {
            data.compactMode = (mode == "compact")
            mapped = true
        }
        return mapped ? data : nil
    }

    private static let builtIns: [String: [String: CommandID]] = [
        "clipboard-history": ["history": .clipboardHistory],
        "emoji-picker": [
            "search": .searchEmoji, "emojiPicker": .searchEmoji,
            "searchEmoji": .searchEmoji, "searchEmojiAndSymbols": .searchEmoji
        ],
        "file-search": ["search": .searchFiles, "searchFiles": .searchFiles, "fileSearch": .searchFiles],
        "notes": [
            "notes": .showNotes, "showNotes": .showNotes, "toggleNotes": .showNotes,
            "createNote": .createNote, "searchNotes": .searchNotes
        ],
        "snippets": ["searchSnippets": .searchSnippets, "createSnippet": .createSnippet]
    ]

    private static let windowCommands: [String: WindowCommand.ID] = {
        var commands: [String: WindowCommand.ID] = [:]
        for id in WindowCommand.ID.allCases {
            let parts = id.rawValue.split(separator: "-")
            let name = String(parts[0]) + parts.dropFirst().map(\.capitalized).joined()
            commands[name] = id
        }
        return commands
    }()

    private static func mapHotkeys(
        _ json: [String: Any], skipped: inout RaycastImport.SkippedShortcuts
    ) -> SettingsBackup.HotkeyBackup? {
        let settings = json["settings"] as? [String: Any]
        var hotkeys = SettingsBackup.HotkeyBackup()
        var apps: [String: HotKeyBinding] = [:]
        var commands: [String: HotKeyBinding] = [:]
        var windows: [String: HotKeyBinding] = [:]
        if let general = settings?["general"] as? [String: Any],
            let raw = general["globalHotkey"], !(raw is NSNull)
        {
            hotkeys.togglePalette = binding(from: raw)
            if hotkeys.togglePalette == nil { skipped.unsupported += 1 }
        }

        func assign(_ binding: HotKeyBinding, to key: String, in group: inout [String: HotKeyBinding]) {
            guard group[key] == nil else {
                skipped.duplicates += 1
                return
            }
            group[key] = binding
        }

        for command in settings?["commands"] as? [[String: Any]] ?? [] {
            guard let raw = command["macosHotkey"], !(raw is NSNull) else { continue }
            let isWindow = command["extensionId"] as? String == "e:r:window-management"
            guard let binding = binding(from: raw), let id = command["id"] as? String,
                let owner = command["extensionId"] as? String, owner.hasPrefix("e:r:")
            else {
                skipped.recordUnsupported(window: isWindow)
                continue
            }
            let group = String(owner.dropFirst(4))
            let prefix = "c:r:\(group)::-::"
            if group == "applications" {
                guard let path = appPath(fromCommandID: id),
                    let bundleID = Bundle(url: URL(fileURLWithPath: path))?.bundleIdentifier
                else {
                    skipped.unavailableApps += 1
                    continue
                }
                assign(binding, to: bundleID, in: &apps)
                continue
            }
            guard id.hasPrefix(prefix) else {
                skipped.recordUnsupported(window: isWindow)
                continue
            }
            let name = String(id.dropFirst(prefix.count))
            if isWindow, let window = windowCommands[name] {
                assign(binding, to: window.rawValue, in: &windows)
            } else if let target = builtIns[group]?[name] {
                assign(binding, to: target.rawValue, in: &commands)
            } else {
                skipped.recordUnsupported(window: isWindow)
            }
        }
        guard hotkeys.togglePalette != nil || !apps.isEmpty || !commands.isEmpty || !windows.isEmpty
        else { return nil }
        if !apps.isEmpty { hotkeys.apps = apps }
        if !commands.isEmpty { hotkeys.commands = commands }
        if !windows.isEmpty { hotkeys.windowCommands = windows }
        return hotkeys
    }

    private static func binding(from hotkey: Any) -> HotKeyBinding? {
        guard let dict = hotkey as? [String: Any],
            dict["locality"] == nil || dict["locality"] as? String == "Global",
            let kind = dict["kind"] as? [String: Any],
            kind["type"] == nil || kind["type"] as? String == "SingleStep",
            let shortcut = kind["shortcut"] as? [String: Any],
            let key = shortcut["key"] as? [String: Any],
            key["type"] as? String == "LayoutIndependent",
            let number = key["code"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
            let code = number as? Int, (0..<128).contains(code),
            let modifiers = shortcut["modifiers"] as? [[String: Any]]
        else { return nil }

        var flags: NSEvent.ModifierFlags = []
        for entry in modifiers {
            // A narrower chord could steal an unrelated global shortcut.
            guard entry["directionality"] == nil else { return nil }
            switch entry["modifier"] as? String {
            case "Meta": flags.insert(.command)
            case "Ctrl": flags.insert(.control)
            case "Alt": flags.insert(.option)
            case "Shift": flags.insert(.shift)
            default: return nil
            }
        }
        guard let shortcut = KeyShortcut(keyCode: code, modifierFlags: flags) else { return nil }
        return .combo(shortcut)
    }

    /// Only app favorites map over, keyed by bundle ID, preserving Raycast's order.
    private static func mapFavorites(_ json: [String: Any]) -> [String]? {
        guard let commands = (json["settings"] as? [String: Any])?["commands"] as? [[String: Any]]
        else { return nil }
        let favorites =
            commands
            .compactMap { command -> (order: Int, bundleID: String)? in
                guard let order = command["favoriteOrder"] as? Int,
                    command["extensionId"] as? String == "e:r:applications",
                    let path = appPath(fromCommandID: command["id"] as? String),
                    let bundleID = Bundle(url: URL(fileURLWithPath: path))?.bundleIdentifier
                else { return nil }
                return (order, bundleID)
            }
            .sorted { $0.order < $1.order }
            .map(\.bundleID)
        return favorites.isEmpty ? nil : favorites
    }

    /// Only application aliases map over, keyed by bundle ID like the hotkeys above.
    private static func mapAliases(_ json: [String: Any]) -> [String: String]? {
        guard let commands = (json["settings"] as? [String: Any])?["commands"] as? [[String: Any]]
        else { return nil }
        var aliases: [String: String] = [:]
        for command in commands {
            guard command["extensionId"] as? String == "e:r:applications",
                let alias = (command["alias"] as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                !alias.isEmpty,
                let path = appPath(fromCommandID: command["id"] as? String),
                let bundleID = Bundle(url: URL(fileURLWithPath: path))?.bundleIdentifier
            else { continue }
            aliases[bundleID] = alias
        }
        return aliases.isEmpty ? nil : aliases
    }

    /// The launched app's path is the tail of an applications command id.
    private static func appPath(fromCommandID id: String?) -> String? {
        guard let id, let range = id.range(of: "::=::") else { return nil }
        let path = String(id[range.upperBound...])
        return path.isEmpty ? nil : path
    }

    /// A recursive search, avoiding a brittle path; the raw values line up already.
    private static func mapSkinTone(_ json: [String: Any]) -> String? {
        guard let raw = firstValue(forKey: "skinTone", in: json) as? String else { return nil }
        if raw == "default" { return EmojiSkinTone.none.rawValue }
        return EmojiSkinTone(rawValue: raw)?.rawValue
    }

    // MARK: - Helpers

    private static func firstValue(forKey key: String, in object: Any) -> Any? {
        if let dict = object as? [String: Any] {
            if let hit = dict[key] { return hit }
            for value in dict.values {
                if let hit = firstValue(forKey: key, in: value) { return hit }
            }
        } else if let array = object as? [Any] {
            for value in array {
                if let hit = firstValue(forKey: key, in: value) { return hit }
            }
        }
        return nil
    }
}
