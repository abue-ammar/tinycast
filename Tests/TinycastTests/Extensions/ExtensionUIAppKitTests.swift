import AppKit
import Carbon.HIToolbox
import Testing

@testable import Tinycast

struct ExtensionUIAppKitTests {
    @Test(arguments: [
        ("c", "c"), ("C", "c"), ("return", "\r"), ("space", " "), ("escape", "\u{1B}"), ("up", "\u{F700}")
    ])
    func aKeyBecomesItsMenuKeyEquivalent(_ key: String, _ equivalent: String) {
        #expect(ExtensionUI.Shortcut(key: key, modifiers: []).keyEquivalent == equivalent)
    }

    @Test(arguments: ["f13", "page-up", ""])
    func aKeyAMenuCannotShowHasNone(_ key: String) {
        #expect(ExtensionUI.Shortcut(key: key, modifiers: []).keyEquivalent == nil)
    }

    @Test func modifiersBecomeTheMask() {
        let shortcut = ExtensionUI.Shortcut(key: "c", modifiers: [.command, .shift])
        #expect(shortcut.modifierMask == [.command, .shift])
    }

    @Test(arguments: [
        ExtensionUI.Shortcut(key: "k", modifiers: [.command]),
        .init(key: "p", modifiers: [.command, .shift]),
        .init(key: "w", modifiers: [.command]),
        .init(key: "c", modifiers: [.command]),
        .init(key: "z", modifiers: [.command, .shift]),
        .init(key: "n", modifiers: [.control]),
        .init(key: "f", modifiers: [.control]),
        .init(key: "return", modifiers: [.command]),
        .init(key: "left", modifiers: [.command, .option]),
        .init(key: "g", modifiers: [.option, .shift])
    ])
    func paletteShortcutsLeaveNavigationAndEditingToTheHost(_ shortcut: ExtensionUI.Shortcut) {
        #expect(ExtensionActionShortcut(shortcut) == nil)
    }

    @Test func paletteShortcutsUseTheSameNormalizedChordForMatchingAndDisplay() throws {
        let shortcut = try #require(
            ExtensionActionShortcut(.init(key: "G", modifiers: [.command, .shift])))
        #expect(shortcut.label == "⇧⌘G")
        #expect(shortcut == ExtensionActionShortcut(key: "g", modifiers: [.command, .shift, .capsLock]))
        #expect(shortcut != ExtensionActionShortcut(key: "g", modifiers: .command))
    }

    @Test(arguments: [
        ("/", "?", ["⇧⌘/", "⇧⌘?"]),
        ("=", "+", ["⇧⌘=", "⇧⌘+"]),
        ("é", "2", ["⇧⌘2"]),
        ("g", "G", ["⇧⌘G"]),
        ("k", "?", [])
    ])
    func paletteShortcutsRecognizeShiftedCharacters(_ base: String, _ shifted: String, _ labels: [String]) {
        let shortcuts = ExtensionActionShortcut.candidates(
            baseKey: base, shiftedKey: shifted, modifiers: [.command, .shift])
        #expect(shortcuts.map(\.label) == labels)
    }

    @Test func shiftedPunctuationRunsWhenNoActionClaimsTheBaseChord() {
        let shifted = ExtensionUI.Action(
            id: "shifted", title: "Shifted", shortcut: .init(key: "?", modifiers: [.command, .shift]))
        let base = ExtensionUI.Action(
            id: "base", title: "Base", shortcut: .init(key: "/", modifiers: [.command, .shift]))
        let shortcuts = ExtensionActionShortcut.candidates(
            baseKey: "/", shiftedKey: "?", modifiers: [.command, .shift])

        #expect(ExtensionScreenSession.Actions(row: [shifted]).matching(shortcuts)?.action == shifted)
        #expect(ExtensionScreenSession.Actions(row: [shifted, base]).matching(shortcuts)?.action == base)
    }

    @MainActor
    @Test(arguments: [kVK_ANSI_Slash, kVK_ANSI_Equal])
    func nativeKeyboardEventMatchesItsShiftedGlyph(_ keyCode: Int) throws {
        let keyDown = try #require(
            CGEvent(
                keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: true))
        keyDown.flags = [.maskCommand, .maskShift]
        let event = try #require(NSEvent(cgEvent: keyDown))
        guard let base = ASCIIKeyboardLayout.character(for: event),
            base == event.characters(byApplyingModifiers: []),
            ExtensionActionShortcut(key: base, modifiers: event.modifierFlags) != nil,
            let shifted = event.characters(byApplyingModifiers: [.shift]),
            let shortcut = ExtensionActionShortcut(key: shifted, modifiers: event.modifierFlags)
        else { return }

        #expect(ExtensionActionShortcut.candidates(for: event).contains(shortcut))
    }

    @Test func shortcutsFindTheFirstEnabledLeafAndKeepItsPreviewOrigin() throws {
        let request = ExtensionWire.PreviewRequest(id: UUID(), itemID: "item", query: "")
        let binding = ExtensionUI.Shortcut(key: "g", modifiers: [.command, .shift])
        let shortcut = try #require(ExtensionActionShortcut(binding))
        let actions = ExtensionScreenSession.Actions(
            row: [
                .section(
                    "Manage",
                    actions: [
                        .init(id: "disabled", title: "Disabled", shortcut: binding, isEnabled: false),
                        .submenu(
                            "Disabled submenu", id: "hidden", isEnabled: false,
                            actions: [
                                .init(id: "blocked", title: "Blocked", shortcut: binding)
                            ])
                    ])
            ],
            preview: [
                .submenu(
                    "More", id: "preview-more",
                    actions: [
                        .init(id: "first", title: "First", shortcut: binding),
                        .init(id: "second", title: "Second", shortcut: binding)
                    ])
            ], request: request)
        #expect(actions.primary?.action.id == "disabled")
        #expect(actions.primary?.action.isEnabled == false)
        #expect(actions.matching([shortcut])?.action.id == "first")
        #expect(actions.matching([shortcut])?.preview == request)
    }

    @Test func aNamedColorIsTheSystemColor() {
        #expect(ExtensionUI.Color.red.nsColor == .systemRed)
        #expect(ExtensionUI.Color.secondary.nsColor == .secondaryLabelColor)
    }

    @Test func aHexColorIsThatColor() throws {
        let color = try #require(ExtensionUI.Color(red: 255, green: 136, blue: 0).nsColor)
        #expect(color.redComponent == 1)
        #expect(abs(color.greenComponent - 136 / 255) < 0.001)
        #expect(color.blueComponent == 0)
    }

    @Test(arguments: ["chartreuse", "#FF88", "#GG0000"])
    func aColorTinycastCannotReadIsNone(_ rawValue: String) {
        #expect(ExtensionUI.Color(rawValue: rawValue).nsColor == nil)
    }
}
