import Testing

@testable import Tinycast

/// ⌘P targets only the current screen's header menu.
struct PaletteFilterTests {
    /// A ⌘P press: the screen it lands on, and the header menu it must open.
    struct Press: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let mode: PaletteMode
        var accessory = false
        let expected: PaletteFilterAction

        var action: PaletteFilterAction {
            PaletteFilterAction.resolve(collapsed: false, mode: mode, commandHasAccessory: accessory)
        }
    }

    @Test(arguments: [
        Press(
            testDescription: "the clipboard's type filter is what ⌘P has always opened",
            mode: .clipboard, expected: .clipboardFilter),
        Press(
            testDescription: "file search has a header filter of its own",
            mode: .fileSearch, expected: .fileSearchFilter),
        Press(
            testDescription: "the emoji picker exposes its category selector",
            mode: .emoji, expected: .emojiCategory),
        Press(
            testDescription: "the dictionary switches between dictionary and thesaurus",
            mode: .dictionary, expected: .dictionaryScope),
        Press(testDescription: "Quick AI opens its model selector", mode: .ai, expected: .aiModel),
        Press(
            testDescription: "a running command's own dropdown answers on its own screen",
            mode: .extensionCommand, accessory: true, expected: .extensionAccessory)
    ])
    func aScreenWithAHeaderMenuOpensIt(_ press: Press) {
        #expect(press.action == press.expected)
    }

    /// The regression this guards: a command's dropdown must not open over another screen's filter,
    /// and must not swallow ⌘P on a command that declared none.
    @Test(arguments: [
        Press(
            testDescription: "a stale accessory cannot replace Quick AI's model selector",
            mode: .ai, accessory: true, expected: .aiModel),
        Press(
            testDescription: "a command with no dropdown leaves ⌘P alone",
            mode: .extensionCommand, expected: .ignored),
        Press(
            testDescription: "the flag cannot reach the clipboard's own filter",
            mode: .clipboard, accessory: true, expected: .clipboardFilter),
        Press(
            testDescription: "the flag cannot reach file search's own filter",
            mode: .fileSearch, accessory: true, expected: .fileSearchFilter)
    ])
    func theAccessoryFlagCountsOnlyOnAnExtensionScreen(_ press: Press) {
        #expect(press.action == press.expected)
    }

    /// Every other mode was untouched by ⌘P before and has to stay that way.
    @Test(
        arguments: [
            PaletteMode.launcher, .aiHistory, .calculatorHistory, .quicklinks, .snippets, .schedule,
            .uninstall
        ],
        [false, true])
    func aScreenWithoutAHeaderFilterLeavesCommandPWithTheField(_ mode: PaletteMode, _ accessory: Bool) {
        #expect(
            PaletteFilterAction.resolve(collapsed: false, mode: mode, commandHasAccessory: accessory)
                == .ignored)
    }

    /// Collapsed there is no header to hang a button off, so no filter may open.
    @Test(arguments: [PaletteMode.clipboard, .fileSearch, .emoji, .ai, .extensionCommand, .launcher])
    func theCompactBarOpensNoFilter(_ mode: PaletteMode) {
        #expect(
            PaletteFilterAction.resolve(collapsed: true, mode: mode, commandHasAccessory: true)
                == .ignored)
    }
}
