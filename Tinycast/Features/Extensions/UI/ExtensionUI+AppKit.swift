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
