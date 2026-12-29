import AppKit
import Carbon.HIToolbox
import Testing

@testable import Tinycast

extension ExtensionsSuite.UI {
    @Suite("Action Shortcuts")
    struct ExtensionActionShortcutTests {
        @MainActor
        @Test func menuPlacesDestructiveActionsAfterToolsAndRetries() throws {
            var activated: [String] = []
            func item(_ title: String, destructive: Bool = false, shortcut: String? = nil) -> PopoverMenuItem
            {
                PopoverMenuItem(
                    title: title, systemImage: "circle", shortcut: shortcut, isDestructive: destructive
                ) { activated.append(title) }
            }
            let menu = ExtensionScreen.actionMenu([
                item("Copy"), item("Remove from History", destructive: true), item("Pick Color"),
                item("Reload", shortcut: "⌘R"), item("Clear History", destructive: true), item("Retry")
            ])
            #expect(
                menu.items.map(\.title) == [
                    "Copy", "Pick Color", "Reload", "Retry", "Remove from History", "Clear History"
                ])
            #expect(menu.items.filter(\.startsSection).map(\.title) == ["Remove from History"])
            #expect(menu.items[2].shortcut == "⌘R")
            let matches = menu.matching(ActionMenuSearchQuery("history")).content.items
            #expect(matches.map(\.title) == ["Remove from History", "Clear History"])
            let first = try #require(matches.first)
            #expect(!first.startsSection)
            first.action()
            #expect(activated == ["Remove from History"])
        }

        @MainActor
        @Test func submenuKeepsTitlesAndBindingsWhenItsFirstActionIsDestructive() {
            let menu = ExtensionScreen.actionMenu(
                [
                    PopoverMenuItem(
                        title: "Quit", icon: .symbol("stop.circle"), sectionTitle: "Process",
                        startsSection: true, shortcut: "↵", isDestructive: true),
                    PopoverMenuItem(title: "Copy PID", icon: .symbol("number")),
                    PopoverMenuItem(
                        title: "Reload", icon: .symbol("arrow.clockwise"), sectionTitle: "Tools",
                        startsSection: true),
                    PopoverMenuItem(
                        title: "Clear", icon: .symbol("trash"), isEnabled: false, isDestructive: true)
                ], header: "More")
            #expect(menu.header == "More")
            #expect(menu.items.map(\.title) == ["Copy PID", "Reload", "Quit", "Clear"])
            #expect(menu.items.map(\.sectionTitle) == ["Process", "Tools", "Process", "Tools"])
            #expect(menu.items[2].shortcut == "↵")
            #expect(!menu.items[3].isSelectable)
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
        func paletteShortcutsRecognizeShiftedCharacters(_ base: String, _ shifted: String, _ labels: [String])
        {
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
    }
}
