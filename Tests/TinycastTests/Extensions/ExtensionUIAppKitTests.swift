import AppKit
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
        #expect(actions.matching(shortcut)?.action.id == "first")
        #expect(actions.matching(shortcut)?.preview == request)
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
