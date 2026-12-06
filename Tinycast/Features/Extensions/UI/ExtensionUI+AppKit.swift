import AppKit

extension ExtensionUI.Color {
    /// Nil for a name Tinycast doesn't know, which leaves the image untinted.
    var nsColor: NSColor? {
        switch rawValue {
        case "primary": .labelColor
        case "secondary": .secondaryLabelColor
        case "red": .systemRed
        case "orange": .systemOrange
        case "yellow": .systemYellow
        case "green": .systemGreen
        case "mint": .systemMint
        case "teal": .systemTeal
        case "cyan": .systemCyan
        case "blue": .systemBlue
        case "indigo": .systemIndigo
        case "purple": .systemPurple
        case "pink": .systemPink
        case "brown": .systemBrown
        case "gray": .systemGray
        default: hexColor
        }
    }

    private var hexColor: NSColor? {
        guard rawValue.wholeMatch(of: /#[0-9A-Fa-f]{6}/) != nil,
            let value = UInt32(rawValue.dropFirst(), radix: 16)
        else { return nil }
        return NSColor(
            srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}

extension ExtensionUI.Shortcut {
    /// Nil for a key a menu item can't show, which leaves the item without a shortcut.
    var keyEquivalent: String? {
        switch key.lowercased() {
        case "return": "\r"
        case "tab": "\t"
        case "space": " "
        case "delete": "\u{8}"
        case "escape": "\u{1B}"
        case "up": Self.functionKey(NSUpArrowFunctionKey)
        case "down": Self.functionKey(NSDownArrowFunctionKey)
        case "left": Self.functionKey(NSLeftArrowFunctionKey)
        case "right": Self.functionKey(NSRightArrowFunctionKey)
        case let character where character.count == 1: character
        default: nil
        }
    }

    private static func functionKey(_ key: Int) -> String {
        String(utf16CodeUnits: [unichar(key)], count: 1)
    }

    var modifierMask: NSEvent.ModifierFlags {
        modifiers.reduce(into: []) { mask, modifier in
            switch modifier {
            case .command: mask.insert(.command)
            case .control: mask.insert(.control)
            case .option: mask.insert(.option)
            case .shift: mask.insert(.shift)
            }
        }
    }
}

nonisolated struct ExtensionActionShortcut: Hashable, Sendable {
    private static let supportedModifiers: NSEvent.ModifierFlags = [.command, .control, .option, .shift]

    private let key: String
    private let modifierBits: UInt

    init?(_ shortcut: ExtensionUI.Shortcut) {
        self.init(key: shortcut.key, modifiers: shortcut.modifierMask)
    }

    @MainActor static func candidates(for event: NSEvent) -> [Self] {
        guard !event.isARepeat,
            !event.modifierFlags.isDisjoint(with: [.command, .control]),
            let baseKey = ASCIIKeyboardLayout.character(for: event) ?? event.charactersIgnoringModifiers
        else { return [] }
        let shiftedKey =
            event.modifierFlags.contains(.shift)
            ? ASCIIKeyboardLayout.shiftedCharacter(for: event, baseKey: baseKey)
            : nil
        return candidates(baseKey: baseKey, shiftedKey: shiftedKey, modifiers: event.modifierFlags)
    }

    static func candidates(
        baseKey: String, shiftedKey: String?, modifiers: NSEvent.ModifierFlags
    ) -> [Self] {
        let modifiers = modifiers.intersection(supportedModifiers)
        guard !isReserved(baseKey.lowercased(), modifiers: modifiers) else { return [] }
        var shortcuts: [Self] = []
        if let base = Self(key: baseKey, modifiers: modifiers) { shortcuts.append(base) }
        if modifiers.contains(.shift), let shiftedKey,
            let shifted = Self(key: shiftedKey, modifiers: modifiers), shifted != shortcuts.first
        {
            shortcuts.append(shifted)
        }
        return shortcuts
    }

    init?(key: String, modifiers: NSEvent.ModifierFlags) {
        let key = key.lowercased()
        let modifiers = modifiers.intersection(Self.supportedModifiers)
        guard key.utf8.count == 1, let byte = key.utf8.first, (0x21...0x7E).contains(byte),
            !modifiers.isDisjoint(with: [.command, .control]),
            !Self.isReserved(key, modifiers: modifiers)
        else { return nil }
        self.key = key
        modifierBits = modifiers.rawValue
    }

    private static func isReserved(_ key: String, modifiers: NSEvent.ModifierFlags) -> Bool {
        if modifiers.contains(.command), key == "k" || key == "p" { return true }
        if modifiers.contains(.control), key == "n" || key == "p" { return true }
        if modifiers == .command { return "achmqvwxz,.".contains(key) }
        if modifiers == [.command, .shift], key == "z" { return true }
        if modifiers == .control { return "abdefhktuw".contains(key) }
        return false
    }

    var label: String {
        KeyShortcut.modifierSymbols(from: NSEvent.ModifierFlags(rawValue: modifierBits)).joined()
            + key.uppercased()
    }
}
