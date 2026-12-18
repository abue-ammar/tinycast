import AppKit
import Carbon.HIToolbox
import SwiftUI

enum ASCIIKeyboardLayout {
    /// No modifiers by default: the key's base character, which is what a shortcut glyph shows.
    @MainActor static func character(for keyCode: Int, modifiers: UInt32 = 0) -> String? {
        withCurrentLayout { character(for: keyCode, modifiers: modifiers, in: $0) }
    }

    @MainActor static func baseCharacters(for keyCodes: Range<Int>) -> [Int: String] {
        withCurrentLayout { layout in
            keyCodes.reduce(into: [:]) { characters, keyCode in
                characters[keyCode] = character(for: keyCode, modifiers: 0, in: layout)
            }
        } ?? [:]
    }

    @MainActor private static func withCurrentLayout<Result>(
        _ body: (UnsafePointer<UCKeyboardLayout>) -> Result?
    ) -> Result? {
        guard
            let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?
                .takeRetainedValue(),
            let layoutDataPointer = TISGetInputSourceProperty(
                source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }

        let layoutData = unsafeBitCast(layoutDataPointer, to: CFData.self)
        // The bytes belong to `source`, which stays retained until `body` returns.
        return withExtendedLifetime(source) {
            body(
                unsafeBitCast(
                    CFDataGetBytePtr(layoutData), to: UnsafePointer<UCKeyboardLayout>.self))
        }
    }

    private static func character(
        for keyCode: Int, modifiers: UInt32, in keyLayout: UnsafePointer<UCKeyboardLayout>
    ) -> String? {
        var deadKeyState: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)

        let error = UCKeyTranslate(
            keyLayout,
            UInt16(keyCode),
            UInt16(kUCKeyActionDisplay),
            modifiers,
            UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysBit),
            &deadKeyState,
            characters.count,
            &length,
            &characters
        )
        guard error == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: characters, count: length)
    }

    /// A layout owns its Command table: "Dvorak – QWERTY ⌘" only restores ⌘K to QWERTY through it.
    @MainActor static func character(for event: NSEvent) -> String? {
        character(
            for: Int(event.keyCode),
            modifiers: event.modifierFlags.contains(.command) ? UInt32(cmdKey >> 8) : 0)
    }

    @MainActor static func shiftedCharacter(for event: NSEvent, baseKey: String) -> String? {
        let keyCode = Int(event.keyCode)
        return withCurrentLayout { layout in
            var modifiers = UInt32(shiftKey >> 8)
            if event.modifierFlags.contains(.command),
                character(for: keyCode, modifiers: 0, in: layout) != baseKey
            {
                modifiers |= UInt32(cmdKey >> 8)
            }
            return character(for: keyCode, modifiers: modifiers, in: layout)
        }
    }

    /// SwiftUI exposes the input-source character; recover the logical ASCII key from AppKit.
    @MainActor static func keyEquivalent(fallingBackTo key: KeyEquivalent) -> KeyEquivalent {
        guard let event = NSApp.currentEvent,
            !event.modifierFlags.isDisjoint(with: [.command, .control])
        else { return lowercased(key) }
        return recovered(key, layoutCharacter: character(for: event)?.lowercased().first)
    }

    static func recovered(_ key: KeyEquivalent, layoutCharacter: Character?) -> KeyEquivalent {
        guard !isNamedKey(key), let layoutCharacter,
            layoutCharacter.unicodeScalars.allSatisfy(\.isASCII)
        else { return lowercased(key) }
        return KeyEquivalent(layoutCharacter)
    }

    /// Arrows and page keys: `UCKeyTranslate` answers these with ASCII controls the test admits.
    private static func isNamedKey(_ key: KeyEquivalent) -> Bool {
        key.character.unicodeScalars.contains { (0xF700...0xF8FF).contains($0.value) }
    }

    /// Shift uppercases SwiftUI's key, but every chord spells its letter in lower case.
    private static func lowercased(_ key: KeyEquivalent) -> KeyEquivalent {
        key.character.lowercased().first.map { KeyEquivalent($0) } ?? key
    }

    @MainActor static func matches(_ key: KeyEquivalent, character: Character) -> Bool {
        keyEquivalent(fallingBackTo: key) == KeyEquivalent(character)
    }
}
