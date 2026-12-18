import SwiftUI
import Testing

@testable import Tinycast

extension PlatformSuite {
    /// `UCKeyTranslate` answers a named key's keycode with a control character the ASCII test admits.
    @Suite("ASCII Layout")
    struct ASCIILayoutTests {
        struct Translation: CustomTestStringConvertible, Sendable {
            let testDescription: String
            let key: KeyEquivalent
            let layoutCharacter: Character

            var recovered: KeyEquivalent {
                ASCIIKeyboardLayout.recovered(key, layoutCharacter: layoutCharacter)
            }
        }

        struct Recovery: CustomTestStringConvertible, Sendable {
            let testDescription: String
            let key: KeyEquivalent
            let layoutCharacter: Character?
            let expected: KeyEquivalent

            var recovered: KeyEquivalent {
                ASCIIKeyboardLayout.recovered(key, layoutCharacter: layoutCharacter)
            }
        }

        @Test(arguments: [
            Translation(testDescription: "↑", key: .upArrow, layoutCharacter: "\u{1e}"),
            Translation(testDescription: "↓", key: .downArrow, layoutCharacter: "\u{1f}"),
            Translation(testDescription: "←", key: .leftArrow, layoutCharacter: "\u{1c}"),
            Translation(testDescription: "→", key: .rightArrow, layoutCharacter: "\u{1d}"),
            Translation(testDescription: "⌦", key: .deleteForward, layoutCharacter: "\u{7f}"),
            Translation(testDescription: "⇞", key: .pageUp, layoutCharacter: "\u{b}"),
            Translation(testDescription: "⇟", key: .pageDown, layoutCharacter: "\u{c}"),
            Translation(testDescription: "↖", key: .home, layoutCharacter: "\u{1}"),
            Translation(testDescription: "↘", key: .end, layoutCharacter: "\u{4}")
        ])
        func aNamedKeyIsNeverRecoveredFromTheLayout(_ translation: Translation) {
            #expect(translation.recovered == translation.key)
        }

        /// These agree with SwiftUI already, and must keep resolving once the arrows are excluded.
        @Test(arguments: [
            Translation(testDescription: "↩", key: .return, layoutCharacter: "\u{d}"),
            Translation(testDescription: "⌫", key: .delete, layoutCharacter: "\u{8}"),
            Translation(testDescription: "⇥", key: .tab, layoutCharacter: "\u{9}"),
            Translation(testDescription: "esc", key: .escape, layoutCharacter: "\u{1b}"),
            Translation(testDescription: "space", key: .space, layoutCharacter: " ")
        ])
        func aKeyWhoseControlCharacterIsSwiftUIsResolvesToItself(_ translation: Translation) {
            #expect(translation.recovered == translation.key)
        }

        @Test(arguments: [
            Recovery(
                testDescription: "a non-QWERTY layout recovers the logical key",
                key: KeyEquivalent("t"), layoutCharacter: "k", expected: KeyEquivalent("k")),
            Recovery(
                testDescription: "a non-ASCII layout character falls back to SwiftUI's key",
                key: KeyEquivalent("k"), layoutCharacter: "ц", expected: KeyEquivalent("k")),
            Recovery(
                testDescription: "no layout character falls back to SwiftUI's key",
                key: KeyEquivalent("k"), layoutCharacter: nil, expected: KeyEquivalent("k")),
            Recovery(
                testDescription: "a shifted letter is still spelled lower case",
                key: KeyEquivalent("C"), layoutCharacter: nil, expected: KeyEquivalent("c"))
        ])
        func aLetterIsRecoveredFromAnASCIILayout(_ recovery: Recovery) {
            #expect(recovery.recovered == recovery.expected)
        }
    }
}
